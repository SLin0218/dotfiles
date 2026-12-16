;;; init-prog.el --- Programming languages, LSP and code formatting  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 编程语言环境支持：
;; 1. 项目管理 (project.el) 与 Tree-sitter (treesit-auto)。
;; 2. LSP (Eglot) 极其深度优化 (Java/JDTLS, Python/Pyright, Nix/Nixd, Vue/Volar, TS/JS)。
;; 3. 代码格式化 (Apheleia)、Flymake 语法检查及常规 Major Modes。
;;

;;; Code:

(require 'cl-lib)

;; ---------------------------------------------------------------------------
;; 1. 项目管理 Project.el
;; ---------------------------------------------------------------------------
(use-package project
  :ensure nil
  :bind (:map project-prefix-map
              ("m" . project-compile))
  :config
  ;; 自定义项目根目录的识别标志 (.dir-locals.el 已由原生 project-vc-extra-root-markers 完美支持)
  ;; 注意：避免在此放入 pom.xml / build.gradle，否则多模块子目录会将其劫持为独立项目根
  (setq project-vc-extra-root-markers
        '("mvnw" "mvnw.cmd" "gradlew" "gradlew.bat" "settings.gradle" "settings.gradle.kts"
          "Makefile" "package.json" "go.mod" "Cargo.toml" "pyproject.toml" ".project" ".dir-locals.el"))

  ;; 多模块 Java 项目根目录探测：查找包含构建定义的最外层（最顶层）根目录，完美支持普通多模块、Monorepo 以及非 Git 目录
  (defun my/project-try-java (dir)
    "Detect the outermost project root for multi-module Java projects (Maven/Gradle)."
    (let* ((build-markers '("pom.xml" "build.gradle" "build.gradle.kts" "settings.gradle" "settings.gradle.kts"))
           (git-root (condition-case nil (vc-git-root dir) (error nil)))
           (stop-dir (or git-root (expand-file-name "~")))
           (highest-root nil)
           (curr (expand-file-name dir)))
      (while (and curr
                  (file-directory-p curr)
                  (not (equal curr (directory-file-name (file-name-directory curr)))))
        (when (cl-some (lambda (m) (file-exists-p (expand-file-name m curr))) build-markers)
          (setq highest-root curr))
        (if (and stop-dir (file-equal-p curr stop-dir))
            (setq curr nil)
          (let ((parent (file-name-directory (directory-file-name curr))))
            (setq curr (if (equal parent curr) nil parent)))))
      (when highest-root
        `(vc ,(if git-root 'Git nil) ,(file-name-as-directory highest-root)))))

  (add-hook 'project-find-functions #'my/project-try-java)

  ;; 忽略构建与依赖缓存目录
  (setq project-vc-ignores
        '("node_modules/" "elpa/" ".elp/" "target/" "dist/" "venv/" ".venv/"
          "build/" "bin/" ".gradle/" ".metadata/" ".settings/" ".idea/" ".vscode/"
          "__pycache__/" ".next/" ".nuxt/"))

  ;; 优化项目切换时的默认行为
  (setq project-switch-commands
        '((project-find-file "Find file" ?f)
          (project-find-regexp "Find regexp" ?g)
          (project-dired "Dired" ?d)
          (project-eshell "Eshell" ?e))))

;; 多实例项目管理：窗口标题显示项目名、支持独立进程与手动选目录、项目级会话自动保存与恢复
(require 'desktop)

(defvar slin/current-project-root nil
  "当前 Emacs 实例绑定的项目根目录，用于项目级会话保存与窗口标题显示。")

(defconst slin/project-session-base-dir
  (expand-file-name ".cache/project-sessions" user-emacs-directory)
  "各项目独立 desktop 会话缓存根目录（不污染项目仓库）。")

(setq desktop-save t
      desktop-load-locked-desktop 'check-pid
      desktop-restore-frames nil
      desktop-restore-eager 5
      desktop-auto-save-timeout nil
      desktop-modes-not-to-save
      '(tags-table-mode dired-mode treemacs-mode magit-mode magit-status-mode
        vterm-mode eshell-mode compilation-mode help-mode helpful-mode))

(setq frame-title-format
      '(:eval
        (let* ((proj-root (or slin/current-project-root
                              (when-let* ((proj (and (fboundp 'project-current) (project-current nil))))
                                (project-root proj))))
               (proj-name (when proj-root
                            (file-name-nondirectory (directory-file-name proj-root)))))
          (if proj-name
              (format "Emacs - %s (%s)" proj-name (buffer-name))
            (format "Emacs - %s" (buffer-name))))))

(defun slin/project-session-dir (project-root)
  "返回 PROJECT-ROOT 对应的独立会话目录并确保存在。"
  (let* ((canonical (file-name-as-directory (expand-file-name project-root)))
         (dir (expand-file-name (md5 canonical) slin/project-session-base-dir)))
    (unless (file-directory-p dir)
      (make-directory dir t))
    dir))

(defun slin/project--remember (dir)
  "将 DIR 记入 project.el 已保存项目列表（兼容无 Git 标记的普通目录）。"
  (require 'project)
  (if-let* ((proj (project-current nil dir)))
      (project-remember-project proj)
    (when (fboundp 'project--remember-dir)
      (project--remember-dir dir))))

(defun slin/project--read-saved-dir (prompt)
  "从已保存项目列表中选择目录，或通过交互方式手动浏览选择新项目路径。"
  (require 'project)
  (project--ensure-read-project-list)
  (let* ((browse-label "[+ 手动选择其他目录...]")
         (roots (cl-remove-if-not #'file-directory-p (project-known-project-roots)))
         (candidates (append roots (list browse-label)))
         (choice (completing-read prompt candidates nil nil)))
    (when (and choice (not (string-empty-p choice)))
      (let* ((raw-dir (if (string= choice browse-label)
                          (let ((default-dir (if (file-directory-p "~/Workspace/")
                                                 "~/Workspace/"
                                               "~/")))
                            (read-directory-name "Select project directory: " default-dir nil t))
                        choice))
             (expanded (file-name-as-directory (expand-file-name raw-dir))))
        (unless (file-directory-p expanded)
          (user-error "项目目录不存在: %s" expanded))
        (slin/project--remember expanded)
        expanded))))

(defun slin/project-setup-recentf (root session-dir)
  "将 `recentf' 切换到项目专属存储文件，实现多实例隔离。
首次为项目创建时，会从全局历史中自动筛选属于 ROOT 的记录作为初始列表。"
  (require 'recentf)
  (let* ((proj-recentf (expand-file-name "recentf" session-dir))
         (prev-list recentf-list))
    (setq recentf-save-file proj-recentf)
    (if (file-exists-p proj-recentf)
        (progn
          (setq recentf-list nil)
          (let ((inhibit-message t))
            (recentf-load-list)))
      (setq recentf-list
            (cl-remove-if-not
             (lambda (f)
               (string-prefix-p root (expand-file-name f)))
             prev-list)))))

(defun slin/project-save-session ()
  "保存当前实例绑定项目的窗口布局、打开的文件与项目专属 recentf。"
  (when (and slin/current-project-root
             (not noninteractive)
             (file-directory-p slin/current-project-root))
    (let ((session-dir (slin/project-session-dir slin/current-project-root)))
      (ignore-errors
        (desktop-save session-dir t))
      (when (bound-and-true-p recentf-mode)
        (ignore-errors
          (recentf-save-list))))))

(defun slin/project-activate (dir)
  "将当前 Emacs 实例绑定到项目 DIR，若有已保存会话则自动恢复，否则打开项目目录。"
  (let* ((root (file-name-as-directory (expand-file-name dir)))
         (session-dir (slin/project-session-dir root))
         (desktop-file (expand-file-name desktop-base-file-name session-dir)))
    (setq slin/current-project-root root
          default-directory root)
    (slin/project--remember root)
    (slin/project-setup-recentf root session-dir)
    (if (file-exists-p desktop-file)
        (progn
          (desktop-read session-dir)
          ;; 若旧会话中缓存了 fundamental-mode 的文件，重新按 auto-mode-alist 识别模式
          (dolist (buf (buffer-list))
            (with-current-buffer buf
              (when (and buffer-file-name (eq major-mode 'fundamental-mode))
                (normal-mode))))
          (message "已恢复项目会话: %s" (file-name-nondirectory (directory-file-name root))))
      (dired root))))

(defun slin/project-open-in-new-instance (&optional dir)
  "像 IDEA 多窗口一样，启动一个全新的独立 Emacs 进程打开已保存或手动选择的项目。"
  (interactive)
  (let ((target (or dir (slin/project--read-saved-dir "New Emacs instance for project: "))))
    (when target
      (let* ((target (file-name-as-directory (expand-file-name target)))
             (default-directory target)
             (proj-name (file-name-nondirectory (directory-file-name target)))
             (title (format "Emacs - %s" proj-name)))
        (unless (file-directory-p target)
          (user-error "项目目录不存在: %s" target))
        (if (eq system-type 'darwin)
            (start-process "emacs-instance" nil
                           "open" "-n" "-a" "Emacs" "--args" "--chdir" target target)
          (start-process "emacs-instance" nil
                         (expand-file-name invocation-name invocation-directory)
                         "--chdir" target "--title" title target))
        (message "已在新 Emacs 实例中打开项目: %s" proj-name)))))

(defun slin/startup-select-project ()
  "启动时处理项目会话：带目录参数则自动恢复该项目会话，无参数则弹出项目选择器。"
  (when (and (not noninteractive)
             (not (daemonp)))
    (cond
     ;; 1. 通过目录参数启动（例如从新实例拉起）：自动绑定并恢复该项目会话
     ((derived-mode-p 'dired-mode)
      (let ((dir (file-name-as-directory (expand-file-name default-directory))))
        (slin/project-activate dir)))
     ;; 2. 无文件/目录参数启动：弹出已保存项目选择器（支持手动浏览目录）
     ((not buffer-file-name)
      (condition-case nil
          (when-let* ((dir (slin/project--read-saved-dir "Open saved project (C-g for scratch): ")))
            (slin/project-activate dir))
        (quit nil))))))

(add-hook 'emacs-startup-hook
          (lambda ()
            (run-at-time 0.05 nil #'slin/startup-select-project)))
(add-hook 'kill-emacs-hook #'slin/project-save-session)


;; ---------------------------------------------------------------------------
;; 2. Tree-sitter 语法解析支持
;; ---------------------------------------------------------------------------
;; 在 Windows 下配置 MinGW 路径并指定 Tree-sitter 编译器
(when (eq system-type 'windows-nt)
  (let ((mingw-bin (expand-file-name "~/scoop/apps/mingw/current/bin")))
    (when (file-directory-p mingw-bin)
      (add-to-list 'exec-path mingw-bin)
      (setenv "PATH" (concat mingw-bin ";" (getenv "PATH")))))
  (setenv "CC" "gcc")
  (setenv "CXX" "g++"))

(use-package treesit-auto
  :custom
  (treesit-auto-install 'prompt)
  :config
  (treesit-auto-add-to-auto-mode-alist 'all)
  (global-treesit-auto-mode 1))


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

  ;; 跨平台探测 @vue/typescript-plugin 路径（使 typescript-language-server 在 .ts/.js 中理解 .vue 导入）
  (defun my/find-vue-typescript-plugin ()
    "Locate `@vue/typescript-plugin' directory if installed."
    (let* ((project-dir (when-let* ((proj (project-current)))
                          (project-root proj)))
           (candidates
            (delq nil
                  (list
                   (and project-dir (expand-file-name "node_modules/@vue/typescript-plugin" project-dir))
                   (expand-file-name "~/.local/lib/node_modules/@vue/typescript-plugin")
                   (expand-file-name "~/.local/node_modules/@vue/typescript-plugin")
                   (expand-file-name "~/.local/share/nvim/mason/packages/vue-language-server/node_modules/@vue/typescript-plugin")
                   (and (getenv "LOCALAPPDATA")
                        (expand-file-name "nvim-data/mason/packages/vue-language-server/node_modules/@vue/typescript-plugin"
                                          (getenv "LOCALAPPDATA")))
                   (and (getenv "APPDATA")
                        (expand-file-name "npm/node_modules/@vue/typescript-plugin" (getenv "APPDATA")))))))
      (cl-find-if #'file-directory-p candidates)))

  ;; Vue 3 (Volar / @vue/language-server 2.x) 独立模式直连 Eglot：
  ;; 单 LSP 进程同时提供 <template>、<script setup lang="ts">、<style> 补全、类型检查与跳转定义
  (add-to-list 'eglot-server-programs
               `(vue-mode .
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

  ;; TypeScript / JavaScript LSP：自动挂载 @vue/typescript-plugin 以支持在 .ts/.js 中导入与推导 .vue 组件
  (add-to-list 'eglot-server-programs
               `((js-mode js-ts-mode typescript-ts-mode tsx-ts-mode) .
                 ,(lambda (&rest _)
                    (let ((ts-cmd (if (eq system-type 'windows-nt)
                                      (or (executable-find "typescript-language-server.cmd")
                                          (executable-find "typescript-language-server")
                                          "typescript-language-server")
                                    (or (executable-find "typescript-language-server")
                                        "typescript-language-server")))
                          (vue-plugin (my/find-vue-typescript-plugin)))
                      (if vue-plugin
                          `(,ts-cmd "--stdio"
                            :initializationOptions
                            (:plugins [(:name "@vue/typescript-plugin"
                                        :location ,vue-plugin
                                        :languages ["vue"])]))
                        `(,ts-cmd "--stdio"))))))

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

  ;; 自动为 JDTLS 下载调试适配器 plugin jar
  (defun my/download-java-debug-adapter-if-missing ()
    "Download vscode-java-debug plugin jar if it is not present in cache."
    (let* ((debug-dir (expand-file-name "~/.config/emacs/.cache/java-debug"))
           (jar-pattern (expand-file-name "com.microsoft.java.debug.plugin-*.jar" debug-dir))
           (existing-jars (file-expand-wildcards jar-pattern)))
      (if existing-jars
          (car existing-jars)
        (make-directory debug-dir t)
        (let* ((version "0.53.0")
               (jar-name (format "com.microsoft.java.debug.plugin-%s.jar" version))
               (target-file (expand-file-name jar-name debug-dir))
               (url (format "https://repo1.maven.org/maven2/com/microsoft/java/com.microsoft.java.debug.plugin/%s/%s"
                            version jar-name)))
          (message "Downloading vscode-java-debug-adapter jar from maven...")
          (url-copy-file url target-file t)
          (message "Download finished: %s" target-file)
          target-file))))

  ;; 自动跨平台定位 lombok.jar
  (defun my/find-jdtls-lombok-jar ()
    "Find lombok.jar from mason or common paths cross-platform."
    (let ((candidates (list
                       (and (getenv "LOCALAPPDATA")
                            (expand-file-name "nvim-data/mason/packages/jdtls/lombok.jar" (getenv "LOCALAPPDATA")))
                       (expand-file-name "~/.local/share/nvim/mason/packages/jdtls/lombok.jar")
                       (expand-file-name "~/.config/emacs/.cache/lombok.jar"))))
      (cl-find-if (lambda (p) (and p (file-exists-p p))) candidates)))

  ;; 自动整合 Java 与 Lombok 的 JDTLS 启动定义（跨平台兼容 Windows 与 Linux）
  (add-to-list 'eglot-server-programs
               `((java-mode java-ts-mode) .
                 ,(lambda (&rest _)
                    (let* ((project-root (project-root (project-current t)))
                           (cache-dir (expand-file-name (md5 project-root)
                                                        (locate-user-emacs-file ".cache/jdtls-workspace")))
                           (debug-jar (my/download-java-debug-adapter-if-missing))
                           (lombok-jar (my/find-jdtls-lombok-jar))
                           ;; 自动兼容 Windows (.cmd / .bat) 与 Unix (无后缀) 的 jdtls 可执行文件
                           (jdtls-cmd (if (eq system-type 'windows-nt)
                                          (or (executable-find "jdtls.cmd")
                                              (executable-find "jdtls.bat")
                                              (executable-find "jdtls")
                                              "jdtls")
                                        (or (executable-find "jdtls")
                                            (let ((mason-bin (expand-file-name "~/.local/share/nvim/mason/bin/jdtls")))
                                              (and (file-executable-p mason-bin) mason-bin))
                                            "jdtls")))
                           (java-exe-name (if (eq system-type 'windows-nt) "java.exe" "java"))
                           (java-home (and (boundp 'nix-jbrsdk-path)
                                           (stringp nix-jbrsdk-path)
                                           (not (string-empty-p nix-jbrsdk-path))
                                           (if (file-directory-p nix-jbrsdk-path)
                                               nix-jbrsdk-path
                                             (file-name-directory (directory-file-name (file-name-directory nix-jbrsdk-path))))))
                           (java-bin (and java-home
                                          (expand-file-name "bin" java-home)))
                           (server-java-executable
                            (cond
                             ;; 优先 1: 显式指定 Java 25 路径 (当前最新 JDTLS 强制要求 JavaSE 25)
                             ((and (boundp 'nix-openjdk25-path)
                                   (stringp nix-openjdk25-path)
                                   (not (string-empty-p nix-openjdk25-path))
                                   (file-regular-p nix-openjdk25-path))
                              nix-openjdk25-path)
                             ((and (boundp 'nix-openjdk25-path)
                                   (stringp nix-openjdk25-path)
                                   (not (string-empty-p nix-openjdk25-path))
                                   (file-directory-p nix-openjdk25-path))
                              (expand-file-name (concat "bin/" java-exe-name) nix-openjdk25-path))
                             ;; 优先 2: 自动探测系统/Nix/Windows 中的 Java 25
                             ((cl-find-if #'file-executable-p
                                          (append (file-expand-wildcards "/nix/store/*-openjdk-25*/bin/java")
                                                  (file-expand-wildcards "/nix/store/*-jetbrains-jdk-25*/bin/java")
                                                  (file-expand-wildcards "/nix/store/*-openjdk-headless-25*/bin/java")
                                                  (file-expand-wildcards "~/.jdks/jdk-25*/bin/java*")
                                                  '("C:/Users/USER/.jdks/jdk-25.0.5.0.2+1/bin/java.exe"))))
                             ;; 优先 3: 显式指定 Java 21 路径
                             ((and (boundp 'nix-openjdk21-path)
                                   (stringp nix-openjdk21-path)
                                   (not (string-empty-p nix-openjdk21-path))
                                   (file-regular-p nix-openjdk21-path))
                              nix-openjdk21-path)
                             ((and (boundp 'nix-openjdk21-path)
                                   (stringp nix-openjdk21-path)
                                   (not (string-empty-p nix-openjdk21-path))
                                   (file-directory-p nix-openjdk21-path))
                              (expand-file-name (concat "bin/" java-exe-name) nix-openjdk21-path))
                             (t nil)))
                           (server-java-is-25
                            (and server-java-executable
                                 (string-match-p "jdk-?25\\|openjdk-?25" server-java-executable))))
                      (make-directory cache-dir t)
                      (let ((process-environment (if (and java-home (not (string-empty-p java-home)))
                                                     (cons (format "JAVA_HOME=%s" java-home)
                                                           ;; 使用 path-separator 兼容 Windows (;) 与 Unix (:)
                                                           (cons (format "PATH=%s%s%s" java-bin path-separator (getenv "PATH"))
                                                                 process-environment))
                                                   process-environment))
                            (exec-path (if java-bin
                                           (cons java-bin exec-path)
                                         exec-path)))
                        `(,jdtls-cmd
                          ,@(when (and server-java-executable (file-executable-p server-java-executable))
                              `(,(concat "--java-executable=" server-java-executable)))
                          "-data" ,cache-dir
                          ,@(when lombok-jar `(,(concat "--jvm-arg=-javaagent:" lombok-jar)))
                          "--jvm-arg=-Djava.import.generatesMetadataFilesAtProjectRoot=false"
                          "--jvm-arg=-DDetectVMInstallationsJob.disabled=true"
                          "--jvm-arg=-Dfile.encoding=utf8"
                          "--jvm-arg=-XX:+UseG1GC"
                          "--jvm-arg=-XX:+UseStringDeduplication"
                          "--jvm-arg=-XX:G1PeriodicGCInterval=60000"
                          "--jvm-arg=-XX:MinHeapFreeRatio=15"
                          "--jvm-arg=-XX:MaxHeapFreeRatio=30"
                          "--jvm-arg=-XX:MaxMetaspaceSize=384m"
                          ,@(when server-java-is-25
                              '("--jvm-arg=-XX:+UseCompactObjectHeaders"))
                          "--jvm-arg=-Dsun.zip.disableMemoryMapping=true"
                          "--jvm-arg=-Dlog.level=WARNING"
                          "--jvm-arg=-Xms128m"
                          "--jvm-arg=-Xmx1536m"
                          "--jvm-arg=-Xlog:disable"
                          "--jvm-arg=-Daether.dependencyCollector.impl=bf"
                          :initializationOptions
                          (:extendedClientCapabilities (:classFileContentsSupport t)
                                                       ,@(when debug-jar `(:bundles [,debug-jar]))
                                                       :settings (:java ,(cdr (assoc :java (default-value 'eglot-workspace-configuration)))))))))))

  ;; 纯 Emacs Lisp 拦截并解析 JDTLS 的 jdt:/ 和 jdt:// 协议，支持第三方依赖 Jar 查看
  (defvar +eglot/jdtls-file-to-uri-map (make-hash-table :test 'equal)
    "Map of decompiled source file path to (uri . server).")

  (defun +eglot/jdtls-find-active-server ()
    "Find an active JDTLS server instance across all projects."
    (or (eglot-current-server)
        (cl-find-if (lambda (server)
                      (and (jsonrpc-running-p server)
                           (or (memq 'java-mode (eglot--major-modes server))
                               (memq 'java-ts-mode (eglot--major-modes server)))))
                    (apply #'append (hash-table-values eglot--servers-by-project)))))

  (defun +eglot/jdtls-clear-cache ()
    "Clear cached JDTLS decompiled source files."
    (interactive)
    (let ((source-dir (expand-file-name "eglot-jdtls-sources" (temporary-file-directory))))
      (when (file-directory-p source-dir)
        (delete-directory source-dir t)
        (clrhash +eglot/jdtls-file-to-uri-map)
        (message "Cleared JDTLS decompiled source cache."))))

  (defun +eglot/jdtls-revert-buffer-fn (&optional _ignore-auto _noconfirm)
    "Re-fetch decompiled source for current buffer from JDTLS."
    (interactive)
    (let* ((file (and buffer-file-name (file-truename buffer-file-name)))
           (entry (and file (gethash file +eglot/jdtls-file-to-uri-map)))
           (uri (or (bound-and-true-p +eglot/jdtls-source-uri)
                    (car-safe entry)))
           (server (or (bound-and-true-p +eglot/jdtls-source-server)
                       (cdr-safe entry)
                       (+eglot/jdtls-find-active-server))))
      (if (and uri server (jsonrpc-running-p server))
          (let* ((raw (jsonrpc-request server
                                       :java/classFileContents
                                       (list :uri uri)))
                 (content (replace-regexp-in-string "\r\n" "\n" (or raw "")))
                 (inhibit-read-only t))
            (with-temp-file file
              (insert content))
            (erase-buffer)
            (insert content)
            (set-buffer-modified-p nil)
            (message "Refreshed decompiled source from JDTLS for %s" (file-name-nondirectory file)))
        (if (not uri)
            (message "Unable to refresh: URI missing for this buffer. Use M-x +eglot/jdtls-clear-cache.")
          (message "Unable to refresh: No active JDTLS server running.")))))

  (defun +eglot/jdtls-uri-to-path (uri)
    "Support Eclipse jdtls `jdt:/' and `jdt://' uri scheme by fetching content."
    (let ((uri-str (cond ((stringp uri) uri)
                         ((symbolp uri) (replace-regexp-in-string "^:" "" (symbol-name uri)))
                         (t nil))))
      (when (and uri-str (string-prefix-p "jdt:" uri-str))
        (let ((server (+eglot/jdtls-find-active-server)))
          (when server
            (let* ((clean-uri (replace-regexp-in-string "\\?.*$" "" uri-str))
                   (md5-hash (md5 clean-uri))
                   (class-name (if (string-match "/\\([^/?]+\\)\\(?:\\.class\\|\\.java\\)" clean-uri)
                                   (match-string 1 clean-uri)
                                 "UnknownClass"))
                   (filename (format "%s_%s.java" class-name md5-hash))
                   (source-dir (expand-file-name "eglot-jdtls-sources" (temporary-file-directory)))
                   (source-file (expand-file-name filename source-dir))
                   (true-file (file-truename source-file)))
              (unless (file-directory-p source-dir)
                (make-directory source-dir t))
              (puthash true-file (cons uri-str server) +eglot/jdtls-file-to-uri-map)
              (unless (file-readable-p source-file)
                (let* ((raw (jsonrpc-request server
                                             :java/classFileContents
                                             (list :uri uri-str)))
                       (content (replace-regexp-in-string "\r\n" "\n" (or raw ""))))
                  (with-temp-file source-file
                    (insert content))))
              source-file))))))

  (defun +eglot/jdtls-path-to-uri (path)
    "Convert decompiled source file path back to its `jdt://' URI."
    (when (and path (stringp path))
      (let* ((true-file (file-truename path))
             (entry (gethash true-file +eglot/jdtls-file-to-uri-map)))
        (or (car-safe entry)
            (bound-and-true-p +eglot/jdtls-source-uri)))))

  (defvar-keymap +eglot/jdtls-source-mode-map
    :doc "Keymap for JDTLS decompiled source buffers."
    "r" #'revert-buffer)

  (define-minor-mode +eglot/jdtls-source-mode
    "Minor mode enabled in JDTLS decompiled source buffers."
    :init-value nil
    :lighter " JDTLS-Src"
    :keymap +eglot/jdtls-source-mode-map)

  (with-eval-after-load 'evil
    (evil-define-key '(normal motion) +eglot/jdtls-source-mode-map
      "r" #'revert-buffer))

  (defun +eglot/jdtls-setup-revert-buffer ()
    "Setup revert-buffer-function and eglot management for JDTLS decompiled files."
    (when (and buffer-file-name
               (string-prefix-p (file-truename (expand-file-name "eglot-jdtls-sources" (temporary-file-directory)))
                                (file-truename buffer-file-name)))
      (let* ((true-file (file-truename buffer-file-name))
             (entry (gethash true-file +eglot/jdtls-file-to-uri-map))
             (uri (car-safe entry))
             (server (or (cdr-safe entry) (+eglot/jdtls-find-active-server))))
        (when uri
          (setq-local +eglot/jdtls-source-uri uri))
        (when server
          (setq-local +eglot/jdtls-source-server server)
          (setq-local eglot--cached-server server)
          (puthash true-file server eglot--servers-by-xrefed-file)
          (unless (memq (current-buffer) (eglot--managed-buffers server))
            (push (current-buffer) (eglot--managed-buffers server)))))
      (setq-local revert-buffer-function #'+eglot/jdtls-revert-buffer-fn)
      (read-only-mode 1)
      (+eglot/jdtls-source-mode 1)
      (when (and (bound-and-true-p +eglot/jdtls-source-server)
                 (jsonrpc-running-p +eglot/jdtls-source-server))
        (eglot--managed-mode 1))))

  (add-hook 'find-file-hook #'+eglot/jdtls-setup-revert-buffer)

  (advice-add 'eglot-uri-to-path :around
              (lambda (orig-fn uri &rest args)
                (let ((uri-clean (if (symbolp uri) (replace-regexp-in-string "^:" "" (symbol-name uri)) uri)))
                  (or (+eglot/jdtls-uri-to-path uri-clean)
                      (apply orig-fn uri-clean args)))))

  (advice-add 'eglot-path-to-uri :around
              (lambda (orig-fn path &rest args)
                (or (+eglot/jdtls-path-to-uri path)
                    (apply orig-fn path args))))

  ;; 跨平台与大小写路径匹配修复：
  ;; JDTLS 等 LSP 服务端在 Windows 下返回大写盘符 (如 "file:///C:/...")，且在 Linux/WSL 下可能返回解析后的绝对路径。
  ;; 原生 Eglot 内部使用严格 equal 比较路径，若不一致会导致其认为当前 buffer 未打开该文件，
  ;; 进而把语法诊断放进全局缓存 (flymake-list-only-diagnostics)，不会派发到当前 buffer 的 Flymake 中。
  (advice-add 'eglot--find-buffer-visiting :around
              (lambda (orig-fn server abspath)
                (or (and server (ignore-errors (funcall orig-fn server abspath)))
                    (find-buffer-visiting abspath)
                    (and server
                         (cl-loop for b in (ignore-errors (eglot--managed-buffers server))
                                  when (with-current-buffer b
                                         (or (and buffer-file-name
                                                  (or (file-equal-p abspath buffer-file-name)
                                                      (string-equal-ignore-case abspath buffer-file-name)))
                                             (and (car eglot--TextDocumentIdentifier-cache)
                                                  (or (file-equal-p abspath (car eglot--TextDocumentIdentifier-cache))
                                                      (string-equal-ignore-case abspath (car eglot--TextDocumentIdentifier-cache))))))
                                  return b))
                    (cl-loop for b in (buffer-list)
                             when (with-current-buffer b
                                    (and buffer-file-name
                                         (file-equal-p abspath buffer-file-name)))
                             return b))))

  (when (eq system-type 'windows-nt)
    (advice-add 'eglot-uri-to-path :filter-return
                (lambda (path)
                  (if (and (stringp path) (string-match "\\`\\([A-Za-z]\\):" path))
                      (concat (downcase (match-string 1 path)) (substring path 1))
                    path))))

  ;; 参考 Eclipse 的常用 Java 辅助交互命令 (Organize Imports, Update Project, Download Sources)
  (defun +java/organize-imports ()
    "Organize imports for current Java file using JDTLS (like Eclipse Shift+Alt+O)."
    (interactive)
    (eglot-code-actions nil nil "source.organizeImports" t))

  (defun +java/update-project-configuration ()
    "Force JDTLS to update project configuration from pom.xml or build.gradle."
    (interactive)
    (if-let* ((server (or (eglot-current-server) (+eglot/jdtls-find-active-server))))
        (let ((uri (eglot-path-to-uri default-directory)))
          (eglot-execute-command server "java.project.updateConfiguration" (vector uri))
          (message "JDTLS: Updating project configuration..."))
      (user-error "No active JDTLS server found")))

  (defun +java/download-sources ()
    "Trigger Maven/Gradle dependency source download in JDTLS."
    (interactive)
    (if-let* ((server (or (eglot-current-server) (+eglot/jdtls-find-active-server))))
        (let ((uri (eglot-path-to-uri default-directory)))
          (eglot-execute-command server "java.project.resolveClasspath" (vector uri))
          (message "JDTLS: Triggered dependency and source resolution."))
      (user-error "No active JDTLS server found")))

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


;; ---------------------------------------------------------------------------
;; 4. 代码格式化 (Apheleia) 与检查机制
;; ---------------------------------------------------------------------------
(use-package apheleia
  :config
  ;; 配置 Python 格式化规则
  (setf (alist-get 'python-base-mode apheleia-mode-alist) '(isort black))
  (setf (alist-get 'python-mode apheleia-mode-alist) '(isort black))
  (setf (alist-get 'python-ts-mode apheleia-mode-alist) '(isort black))
  ;; 配置 Vue SFC 格式化规则 (Prettier)
  (setf (alist-get 'prettier-vue apheleia-formatters)
        '("apheleia-npx" "prettier" "--stdin-filepath" filepath "--parser=vue"))
  (setf (alist-get 'vue-mode apheleia-mode-alist) 'prettier-vue)
  ;; 模板文件 (.tmpl / .tmp) 禁用外部 CLI 格式化工具 (如 stylua)，防止解析 {{ }} 报错
  (add-to-list 'apheleia-inhibit-functions
               (lambda ()
                 (and buffer-file-name
                      (string-match-p "\\.\\(tmp\\|tmpl\\)\\'" buffer-file-name))))
  (apheleia-global-mode +1))

(defun my/indent-template-region (start end)
  "对 START 到 END 之间包含 Go 模板 {{ }} 的区域进行智能缩进.
完全跳过包含 {{ }} 的行（保留原行及其缩进不变），并临时添加注释前缀，防止模板标签干扰 Major Mode 的缩进计算."
  (interactive "r")
  (save-excursion
    (save-restriction
      (narrow-to-region start end)
      (let ((c-str (string-trim (or comment-start "#")))
            (tmpl-lines (make-hash-table :test 'eq)))
        ;; 1. 记录包含 {{ 的行，并在行首插入临时注释前缀
        (goto-char (point-min))
        (while (not (eobp))
          (let ((line-str (buffer-substring-no-properties
                           (line-beginning-position)
                           (line-end-position))))
            (when (string-match-p "{{" line-str)
              (puthash (line-number-at-pos) t tmpl-lines)
              (save-excursion
                (goto-char (line-beginning-position))
                (insert c-str " "))))
          (forward-line 1))

        ;; 2. 逐行对非模板行执行 Major Mode 缩进
        (goto-char (point-min))
        (while (not (eobp))
          (unless (gethash (line-number-at-pos) tmpl-lines)
            (indent-according-to-mode))
          (forward-line 1))

        ;; 3. 还原模板行（移除临时添加的注释前缀）
        (let ((prefix (concat c-str " "))
              (prefix-len (+ (length c-str) 1)))
          (goto-char (point-min))
          (while (not (eobp))
            (when (gethash (line-number-at-pos) tmpl-lines)
              (save-excursion
                (goto-char (line-beginning-position))
                (when (looking-at (regexp-quote prefix))
                  (delete-char prefix-len))))
            (forward-line 1)))))))

(defun my/format-buffer ()
  "格式化当前 Buffer：若为模板文件 (.tmpl/.tmp) 则调用智能模板缩进 (my/indent-template-region) 跳过 {{ }} 行；.
否则若 Eglot 已启动且 LSP 服务器支持格式化则使用 Eglot，否则降级使用 Apheleia。"
  (interactive)
  (cond
   ((and buffer-file-name
         (string-match-p "\\.\\(tmp\\|tmpl\\)\\'" buffer-file-name))
    (my/indent-template-region (point-min) (point-max))
    (message "模板文件：已跳过 {{ }} 行并完成智能缩进"))
   ((and (derived-mode-p 'vue-mode)
         (fboundp 'apheleia-format-buffer))
    (call-interactively #'apheleia-format-buffer))
   ((and (bound-and-true-p eglot--managed-mode)
         (fboundp 'eglot-server-capable)
         (eglot-server-capable :formattingProvider))
    (eglot-format))
   ((fboundp 'apheleia-format-buffer)
    (call-interactively #'apheleia-format-buffer))
   (t
    (indent-region (point-min) (point-max)))))


;; ---------------------------------------------------------------------------
;; 10. 代码语法检查 (Flymake 深度集成)
;; ---------------------------------------------------------------------------
(use-package flymake
  :ensure nil
  :hook (emacs-lisp-mode . flymake-mode)
  :custom
  (flymake-fringe-indicator-position 'left-fringe)
  ;; Emacs 30 新特性：直接在代码行尾显示语法报错详情，无需手动悬停或移动光标
  (flymake-show-diagnostics-at-end-of-line t)
  (flymake-no-changes-timeout 0.3)      ; 输入停顿 0.3 秒即触发语法检查反馈
  :config
  ;; 增强 Catppuccin 主题下的波浪下划线与报错视觉辨识度
  (set-face-attribute 'flymake-error nil
                      :underline '(:style wave :color "#f38ba8"))
  (set-face-attribute 'flymake-warning nil
                      :underline '(:style wave :color "#f9e2af"))
  (set-face-attribute 'flymake-note nil
                      :underline '(:style wave :color "#89b4fa")))

;; 括号自动闭合
(electric-pair-mode 1)

;; 代码折叠 (与 Evil 模式 za/zc/zo 快捷键原生绑定)
(use-package hideshow
  :ensure nil
  :hook (prog-mode . hs-minor-mode))


;; ---------------------------------------------------------------------------
;; 5. 常见语言 Major Modes
;; ---------------------------------------------------------------------------

;; Vue SFC 与 Web 模板支持 (基于 web-mode 派生独立 vue-mode，完美兼容 Eglot 与 Apheleia)
(use-package web-mode
  :ensure t
  :defer t
  :custom
  (web-mode-markup-indent-offset 2)
  (web-mode-css-indent-offset 2)
  (web-mode-code-indent-offset 2)
  (web-mode-script-padding 0)
  (web-mode-style-padding 0)
  (web-mode-block-padding 0)
  (web-mode-enable-auto-closing t)
  (web-mode-enable-auto-pairing t)
  (web-mode-enable-auto-indentation nil)
  (web-mode-enable-css-colorization t)
  (web-mode-enable-current-element-highlight t)
  :config
  (define-derived-mode vue-mode web-mode "Vue"
    "Major mode for editing Vue Single File Components (.vue)."
    ;; 禁用局部 electric-pair-mode，避免与 web-mode 自带配对冲突导致双倍括号/引号
    (electric-pair-local-mode -1)))

(defun my/vue-mode-loader ()
  "按需加载 `web-mode' 并进入 `vue-mode'."
  (require 'web-mode)
  (vue-mode))

(add-to-list 'auto-mode-alist '("\\.vue\\'" . my/vue-mode-loader))
;; 补齐现代前端/Vue 项目常见扩展名（防止退回 fundamental-mode 导致无高亮、无法注释）
(add-to-list 'auto-mode-alist '("\\.[mc]ts\\'" . typescript-ts-mode))
(add-to-list 'auto-mode-alist '("\\.[mc]js\\'" . js-ts-mode))
(add-to-list 'auto-mode-alist '("\\.jsonc\\'" . js-ts-mode))
(add-to-list 'auto-mode-alist '("/\\.env\\(?:\\..*\\)?\\'" . conf-unix-mode))

;; 前端语言标准 2 空格缩进 (不干扰全局 tab-width 4)
(setq js-indent-level 2
      typescript-ts-mode-indent-offset 2
      css-indent-offset 2
      json-ts-mode-indent-offset 2)

(use-package markdown-mode
  :mode (("README\\.md\\'" . gfm-mode)
         ("\\.md\\'" . markdown-mode)
         ("\\.markdown\\'" . markdown-mode))
  :config
  (setq markdown-fontify-code-blocks-natively t))

(use-package nix-mode :defer t)
(use-package lua-mode :defer t)
(use-package yaml-mode :defer t)
(use-package powershell :defer t)
(use-package ini-mode :defer t)

;; XML 语法高亮与智能编辑 (nxml-mode)
(use-package nxml-mode
  :ensure nil
  :mode (("\\.xml\\'" . nxml-mode)
         ("\\.pom\\'" . nxml-mode)
         ("\\.xsd\\'" . nxml-mode)
         ("\\.xslt?\\'" . nxml-mode)
         ("\\.svg\\'" . nxml-mode)
         ("\\.plist\\'" . nxml-mode)
         ("\\.xaml\\'" . nxml-mode)
         ("\\.launch\\'" . nxml-mode))
  :custom
  (nxml-child-indent 2)
  (nxml-attribute-indent 2)
  (nxml-slash-auto-complete-flag t)       ; 输入 </ 自动闭合标签
  (nxml-auto-insert-xml-declaration-flag nil)
  :config
  (defun slin/setup-nxml-faces ()
    "将 nxml 专用 face 映射为标准 font-lock face，确保任何主题下均有丰富语法高亮."
    (dolist (spec '((nxml-element-local-name . font-lock-function-name-face)
                    (nxml-element-prefix . font-lock-type-face)
                    (nxml-tag-delimiter . font-lock-bracket-face)
                    (nxml-tag-slash . font-lock-bracket-face)
                    (nxml-attribute-local-name . font-lock-variable-name-face)
                    (nxml-attribute-value . font-lock-string-face)
                    (nxml-attribute-value-delimiter . font-lock-string-face)
                    (nxml-cdata-section-content . font-lock-string-face)
                    (nxml-cdata-section-delimiter . font-lock-keyword-face)
                    (nxml-cdata-section-CDATA . font-lock-keyword-face)
                    (nxml-prolog-keyword . font-lock-keyword-face)))
      (when (and (facep (car spec)) (facep (cdr spec)))
        (set-face-attribute (car spec) nil :inherit (cdr spec)))))

  (slin/setup-nxml-faces)
  (advice-add 'load-theme :after (lambda (&rest _) (slin/setup-nxml-faces))))
(use-package ahk-mode
  :ensure t
  :mode "\\.ahk\\'"
  :config
  (setq ahk-indent-offset 4))

;; Go Template (.tmpl / .tmp) 语法高亮 (基础语言 Major Mode + Go 模板 Minor Mode)
(defface my-go-template-delim-face
  '((t :foreground "#FF79C6" :weight bold))
  "Face for Go template delimiters {{ and }}.")

(defface my-go-template-body-face
  '((t :foreground "#F1FA8C"))
  "Face for Go template inner content.")

(defvar go-template-font-lock-keywords
  '(("\\({{-?\\)\\s-*\\([^}]*?\\)\\s-*\\(-?}}\\)"
     (1 'my-go-template-delim-face t)
     (2 'my-go-template-body-face t)
     (3 'my-go-template-delim-face t))
    ("\\({{-?\\s-*\\)\\(if\\|else\\|range\\|end\\|with\\|template\\|define\\|block\\)\\b"
     (2 'font-lock-keyword-face t))))

(define-minor-mode go-template-font-lock-mode
  "在任何模式下额外高亮 Go 模板语法 {{ ... }} ."
  :lighter " GoTmpl"
  (if go-template-font-lock-mode
      (font-lock-add-keywords nil go-template-font-lock-keywords t)
    (font-lock-remove-keywords nil go-template-font-lock-keywords))
  (font-lock-flush))

(dolist (pattern '("\\.lua\\.\\(tmp\\|tmpl\\)\\'"
                   "\\.el\\.\\(tmp\\|tmpl\\)\\'"
                   "\\.py\\.\\(tmp\\|tmpl\\)\\'"
                   "\\.nix\\.\\(tmp\\|tmpl\\)\\'"
                   "\\.ps1\\.\\(tmp\\|tmpl\\)\\'"
                   "\\.sh\\.\\(tmp\\|tmpl\\)\\'"))
  (add-to-list 'auto-mode-alist
               (cons pattern
                     (lambda ()
                       (let* ((fname (buffer-file-name))
                              (clean-name (replace-regexp-in-string "\\.\\(tmp\\|tmpl\\)\\'" "" fname))
                              (mode (cdr (seq-find (lambda (elt)
                                                     (and (stringp (car elt))
                                                          (string-match-p (car elt) clean-name)))
                                                   auto-mode-alist))))
                         (if (functionp mode)
                             (funcall mode)
                           (normal-mode)))
                       ;; 禁用 Flymake 实时语法检查（避免将 Go 模板语法 {{ }} 诊断为语法错误而报红）
                       (when (fboundp 'flymake-mode)
                         (flymake-mode -1))
                       ;; 禁用自动格式化
                       (when (fboundp 'apheleia-mode)
                         (apheleia-mode -1))
                       ;; 开启 Go 模板高亮
                       (go-template-font-lock-mode 1)))))

;; ---------------------------------------------------------------------------
;; 12. 代码折叠：基于 hideshow (hs-minor-mode) 的两行折叠显示方案 (来自 Emacs China)
;; ---------------------------------------------------------------------------
(use-package hideshow
  :ensure nil
  :hook (prog-mode . hs-minor-mode)
  :custom
  (hs-allow-nesting t)
  (hs-hide-comments-when-hiding-all nil)
  :config
  ;; 核心优化：将折叠范围调整到闭括号的前一行，使闭括号保留在独立的一行（呈现类似 VS Code 的两行折叠效果）
  (defun my-hs-set-up-overlay-two-lines (ov)
    "Adjust overlay OV so that closing delimiters remain on their own line."
    (when (eq 'code (overlay-get ov 'hs))
      (goto-char (overlay-end ov))
      (let ((end-pos (max (overlay-start ov) (1- (line-beginning-position)))))
        (move-overlay ov (overlay-start ov) end-pos))
      (overlay-put ov 'display (propertize " ... " 'face 'shadow))))

  (setq hs-set-up-overlay #'my-hs-set-up-overlay-two-lines))

(provide 'init-prog)
;;; init-prog.el ends here
