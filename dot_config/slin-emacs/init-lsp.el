;;; init-lsp.el --- Eglot LSP client configuration  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; LSP 客户端 Eglot 集成：通用优化、Flymake 集成、连接去重、Nix/Python/Volar(TS/JS/Vue) 服务映射。

;;; Code:

(require 'cl-lib)

;; ---------------------------------------------------------------------------
;; 3. LSP 客户端 Eglot 配置与深度集成
;; ---------------------------------------------------------------------------
(defun my-eglot-ensure-safe ()
  "仅在关联了真实物理文件，且非后台高亮等临时上下文 (non-essential) 时，才启动 Eglot LSP."
  (when (and buffer-file-name
             (not non-essential)
             (not (string-match-p "\\.\\(tmp\\|tmpl\\)\\'" buffer-file-name))
             (not (string-match-p "eglot-jdtls-sources" buffer-file-name)))
    (eglot-ensure)))

(use-package eglot
  :ensure nil
  :hook
  ((python-mode python-ts-mode
                ;; java-mode / java-ts-mode 不自动启动 JDTLS，需要时手动执行 M-x eglot
                vue-mode
                js-mode js-ts-mode
                typescript-ts-mode tsx-ts-mode
                css-mode css-ts-mode scss-mode
                html-mode mhtml-mode html-ts-mode
                json-ts-mode
                lua-mode yaml-mode nix-mode) . my-eglot-ensure-safe)
  :config
  ;; 限制 Eglot 的文件监听，防止大项目下文件描述符被耗尽
  (setq eglot-ignored-server-capabilities '(:workspace/didChangeWatchedFiles))

  ;; 优化 eglot-rename 体验：自动预填当前符号，且重命名 Java 类时同步重命名 .java 文件并自动重连 LSP 消除报错
  (defun my/eglot-rename-with-initial-input (orig-fn newname)
    "Call `eglot-rename' with current symbol pre-filled, and sync Java file name if class renamed."
    (interactive
     (let* ((symbol (or (thing-at-point 'symbol t) ""))
            (newname (read-string (format "Rename `%s' to: " symbol) symbol)))
       (list newname)))
    (let ((old-symbol (thing-at-point 'symbol t)))
      (funcall orig-fn newname)
      (when (and old-symbol newname (not (string= old-symbol newname)))
        (dolist (buf (buffer-list))
          (let ((file (buffer-file-name buf)))
            (when (and file
                       (or (string-suffix-p ".java" file)
                           (with-current-buffer buf (derived-mode-p 'java-mode 'java-ts-mode))))
              (let ((base (file-name-base file)))
                (when (string= base old-symbol)
                  (let* ((dir (file-name-directory file))
                         (new-file (concat dir newname ".java")))
                    (with-current-buffer buf
                      (when (file-exists-p file)
                        (save-buffer)
                        ;; 1. 通知 LSP 服务器旧文件已关闭
                        (when (eglot-managed-p)
                          (ignore-errors (eglot--signal-textDocument/didClose)))
                        ;; 2. 磁盘文件重命名与缓冲区关联更新
                        (rename-file file new-file t)
                        (set-visited-file-name new-file t t)
                        (save-buffer)
                        ;; 3. 通知 LSP 服务器新文件已打开并自动刷新连接（消除废弃文件报错）
                        (when (eglot-managed-p)
                          (ignore-errors (eglot--signal-textDocument/didOpen))
                          (when-let* ((server (eglot-current-server)))
                            (ignore-errors (eglot-reconnect server))))
                        (message "[Java Rename] Renamed file %s.java -> %s.java" old-symbol newname))))))))))))
  (advice-add 'eglot-rename :around #'my/eglot-rename-with-initial-input)

  ;; 调高 GC 阈值至 64MB，优化大数据量 JSON 传输
  (defun my/eglot-tune-gc ()
    (setq gc-cons-threshold (* 64 1024 1024)))
  (add-hook 'eglot-managed-mode-hook #'my/eglot-tune-gc)

  ;; 防止 LSP 服务端握手未完成前调用 backend 抛出 jsonrpc-error 导致 Flymake 永久禁用该 backend
  (advice-add 'eglot-flymake-backend :around
              (lambda (orig-fn report-fn &rest args)
                (let ((server (eglot-current-server)))
                  (if (and server (jsonrpc-running-p server))
                      (apply orig-fn report-fn args)
                    (setq eglot--flymake-report-fn report-fn)
                    (funcall report-fn nil)))))

  (defun my/eglot-sync-flymake ()
    (when (bound-and-true-p eglot--managed-mode)
      (setq-local flymake-diagnostic-functions '(eglot-flymake-backend))
      (unless flymake-mode
        (flymake-mode 1))
      (when (and (bound-and-true-p flymake--state)
                 (gethash 'eglot-flymake-backend flymake--state))
        (setf (flymake--state-disabled (gethash 'eglot-flymake-backend flymake--state)) nil))
      (when (fboundp 'flymake-start)
        (flymake-start nil t))))
  (add-hook 'eglot-managed-mode-hook #'my/eglot-sync-flymake)

  ;; 当 Eglot LSP 服务端连接成功握手后，自动触发重新核验所有已打开受管 Buffer
  (add-hook 'eglot-connect-hook
            (lambda (server)
              (dolist (b (eglot--managed-buffers server))
                (when (buffer-live-p b)
                  (with-current-buffer b
                    (my/eglot-sync-flymake))))))

  ;; 避免同一项目在首个 LSP 尚未完成 initialize 时重复启动同款服务
  ;; （eglot 在握手成功前不会把 server 注册进 eglot--servers-by-project）
  (defvar my/eglot--pending-connections (make-hash-table :test #'equal))
  (defvar my/eglot--in-progress-key nil)

  (defun my/eglot--connect-key (project contact)
    (let* ((default-directory (project-root project))
           (resolved (if (functionp contact) (funcall contact) contact)))
      (list (file-truename (project-root project)) resolved)))

  (defun my/eglot--note-server-initialized (server)
    (when my/eglot--in-progress-key
      (puthash my/eglot--in-progress-key server my/eglot--pending-connections)))

  (defun my/eglot--clear-pending-for-server (server)
    (maphash (lambda (key val)
               (when (eq val server)
                 (remhash key my/eglot--pending-connections)))
             my/eglot--pending-connections))

  (defun my/eglot--dedupe-connect (orig-fn managed-modes project class contact language-ids)
    (let ((key (my/eglot--connect-key project contact)))
      (if (gethash key my/eglot--pending-connections)
          (progn
            (message "[eglot] 服务器正在启动，跳过重复连接: %s"
                     (file-name-nondirectory (directory-file-name (project-root project))))
            nil)
        (puthash key t my/eglot--pending-connections)
        (let ((my/eglot--in-progress-key key))
          (condition-case err
              (let ((server (funcall orig-fn managed-modes project class contact language-ids)))
                (when server
                  (remhash key my/eglot--pending-connections))
                server)
            (error
             (remhash key my/eglot--pending-connections)
             (signal (car err) (cdr err))))))))

  (add-hook 'eglot-server-initialized-hook #'my/eglot--note-server-initialized)
  (add-hook 'eglot-connect-hook #'my/eglot--clear-pending-for-server)
  (advice-add 'eglot--on-shutdown :before #'my/eglot--clear-pending-for-server)
  (advice-add 'eglot--connect :around #'my/eglot--dedupe-connect)

  ;; 显式配置 Nix 与 Python 的 LSP 扩展
  (add-to-list 'eglot-server-programs '(nix-mode . ("nixd")))
  (add-to-list 'eglot-server-programs `((python-mode python-ts-mode) . ("pyright-langserver" "--stdio")))

  ;; 跨平台探测 TypeScript SDK (tsdk) 路径：优先当前项目 node_modules，其次向上级目录与全局安装路径回退
  (defun my/find-typescript-tsdk ()
    "Locate TypeScript `lib' directory for Vue Language Server (Volar)."
    (let* ((project-dir (when-let* ((proj (project-current)))
                          (project-root proj)))
           (dom-dir (when default-directory
                      (locate-dominating-file default-directory "node_modules/typescript/lib")))
           (candidates
            (delq nil
                  (list
                   (and project-dir (expand-file-name "node_modules/typescript/lib" project-dir))
                   (and dom-dir (expand-file-name "node_modules/typescript/lib" dom-dir))
                   (expand-file-name "~/.local/lib/node_modules/typescript/lib")
                   (expand-file-name "~/.local/node_modules/typescript/lib")
                   (expand-file-name "~/.local/share/nvim/mason/packages/typescript-language-server/node_modules/typescript/lib")
                   (and (getenv "LOCALAPPDATA")
                        (expand-file-name "nvim-data/mason/packages/typescript-language-server/node_modules/typescript/lib"
                                          (getenv "LOCALAPPDATA")))
                   (and (getenv "APPDATA")
                        (expand-file-name "npm/node_modules/typescript/lib" (getenv "APPDATA")))))))
      (cl-find-if (lambda (dir)
                    (and (file-directory-p dir)
                         (file-exists-p (expand-file-name "typescript.js" dir))))
                  candidates)))

  ;; Vue SFC 与 TypeScript / JavaScript 统一使用 Volar (@vue/language-server)：
  ;; 单 LSP 进程同时提供 .vue 与 .ts/.js 的补全、类型检查与跳转定义
  (add-to-list 'eglot-server-programs
               `((vue-mode js-mode js-ts-mode typescript-ts-mode tsx-ts-mode) .
                 ,(lambda (&rest _)
                    (let ((vls-cmd (if (eq system-type 'windows-nt)
                                       (or (executable-find "vue-language-server.cmd")
                                           (executable-find "vue-language-server")
                                           "vue-language-server")
                                     (or (executable-find "vue-language-server")
                                         "vue-language-server")))
                          (tsdk (my/find-typescript-tsdk)))
                    `(,vls-cmd "--stdio"
                      :initializationOptions
                      (:vue (:hybridMode :json-false)
                       ,@(when tsdk `(:typescript (:tsdk ,tsdk)))))))))

  ;; 全局 LSP 工作区参数 (参考 Eclipse 与 VS Code Java 最佳实践)
  (setq-default eglot-workspace-configuration
                '((:pyright . (:python (:analysis (:completeFunctionParens t))))
                  (:java . (:autobuild (:enabled t)
                                       :maxConcurrentBuilds 2
                                       :edit (:validateAllOpenBuffersOnChanges :json-false)
                                       :import (:resourceFilters ["node_modules" "\\.git" "build" "bin" "target" "dist" ".gradle" ".metadata" ".settings" ".project" ".classpath"]
                                                                 :maven (:offline (:enabled :json-false) :downloadSources t :downloadJavadocs :json-false)
                                                                 :gradle (:offline (:enabled :json-false) :downloadSources t :downloadJavadocs :json-false))
                                       :configuration (:updateBuildConfiguration "automatic")
                                       :referencesCodeLens (:enabled :json-false)
                                       :implementationsCodeLens (:enabled :json-false)
                                       :signatureHelp (:enabled t :description (:enabled t))
                                       :quickfix (:showAt "line")
                                       :saveActions (:organizeImports :json-false)
                                       :sources (:organizeImports (:starThreshold 99 :staticStarThreshold 99))
                                       :completion (:favoriteStaticMembers ["org.junit.Assert.*"
                                                                            "org.junit.jupiter.api.Assertions.*"
                                                                            "org.mockito.Mockito.*"
                                                                            "org.assertj.core.api.Assertions.*"
                                                                            "java.util.Objects.requireNonNull"
                                                                            "java.util.Objects.requireNonNullElse"]
                                                                           :importOrder ["java" "javax" "jakarta" "org" "com" ""]
                                                                           :guessMethodArguments t
                                                                           :matchCase "off"
                                                                           :maxResults 50)
                                       :eclipse (:downloadSources t)
                                       :contentProvider (:preferred "fernflower")
                                       :decompiler (:fernflower (:bLineNumberTable "1"))))))

  (advice-add 'jsonrpc-events-buffer :filter-return
              (lambda (buf)
                (when (buffer-live-p buf)
                  (with-current-buffer buf
                    (unless (bound-and-true-p +eglot-events-init-p)
                      (setq-local +eglot-events-init-p t)
                      (unless (derived-mode-p 'special-mode)
                        (special-mode))
                      (when (bound-and-true-p evil-mode)
                        (evil-local-mode 1)
                        (evil-normal-state)))))
                buf)))


(defun my/eglot-events-buffer ()
  "打开或跳转到当前活跃的 Eglot LSP 调试与事件日志 Buffer."
  (interactive)
  (if-let* ((server (or (eglot-current-server)
                        (and (fboundp '+eglot/jdtls-find-active-server)
                             (+eglot/jdtls-find-active-server))
                        (cl-first (apply #'append (hash-table-values eglot--servers-by-project))))))
      (pop-to-buffer (jsonrpc-events-buffer server))
    (user-error "当前无活跃的 Eglot LSP 服务器")))


(provide 'init-lsp)
;;; init-lsp.el ends here
