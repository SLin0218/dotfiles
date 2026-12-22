;;; init-project.el --- Project management, daemon server and tabspaces  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 项目管理与单进程后台常驻架构：
;; 1. Emacs Server/Daemon 常驻支持（支持 emacs --daemon 及 GUI 自动启动 server）。
;; 2. project.el 项目根目录探测（兼容多模块 Maven/Gradle Java 项目）。
;; 3. tabspaces + 原生 tab-bar 实现单进程内按项目隔离工作区、Buffer 与 tab-line。

;;; Code:

(require 'cl-lib)

;; ---------------------------------------------------------------------------
;; 1. 单进程后台常驻 Server（支持 emacs --daemon 与 emacsclient 秒连）
;; ---------------------------------------------------------------------------
(use-package server
  :ensure nil
  :if (not noninteractive)
  :config
  (unless (or (daemonp) (server-running-p))
    (server-start)))

;; ---------------------------------------------------------------------------
;; 2. 项目管理 Project.el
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

;; ---------------------------------------------------------------------------
;; 3. 单进程项目工作区隔离 (Tabspaces + 原生 Tab-bar + Consult)
;; ---------------------------------------------------------------------------
(use-package tabspaces
  :hook (after-init . tabspaces-mode)
  :custom
  (tabspaces-use-filtered-buffers-as-default t)
  (tabspaces-default-tab "Default")
  (tabspaces-remove-to-default t)
  (tabspaces-include-buffers '("*scratch*"))
  ;; 不在项目根目录自动创建 project-todo.org，避免污染仓库
  (tabspaces-initialize-project-with-todo nil)
  ;; 在工作区的非项目 buffer（如 *scratch*）中仍可识别所属工作区项目
  (tabspaces-project-fallback-to-tab t)
  ;; C-x p p 切换项目时同样自动复用或新建对应工作区 Tab
  (tabspaces-project-switch-opens-workspace t)
  ;; 会话统一存放在 ~/.config/emacs/.cache/tabspaces，不污染项目目录
  (tabspaces-session t)
  (tabspaces-session-auto-restore nil)
  (tabspaces-session-file (expand-file-name ".cache/tabspaces/tabsession.el" user-emacs-directory))
  (tabspaces-session-project-session-store
   (expand-file-name ".cache/tabspaces/" user-emacs-directory))
  :config
  (let ((session-dir (expand-file-name ".cache/tabspaces/" user-emacs-directory)))
    (unless (file-directory-p session-dir)
      (make-directory session-dir t)))

  ;; -------------------------------------------------------------------------
  ;; 修正公共 Buffer（如 *scratch*）跨工作区共享导致 default-directory 串项目的问题：
  ;; 1. 切换工作区时同步更新 *scratch* 的 default-directory 为当前工作区项目根；
  ;; 2. 非文件 Buffer 下 Consult / recentf 过滤优先以当前 tabspaces 工作区项目根为准。
  ;; -------------------------------------------------------------------------
  (defun slin/workspace-project-root (&optional tab-name)
    "返回当前（或指定 TAB-NAME）tabspaces 工作区绑定的项目根目录，未绑定时返回 nil。"
    (when (and (bound-and-true-p tab-bar-mode)
               (boundp 'tabspaces-project-tab-map))
      (let* ((name (or tab-name (alist-get 'name (tab-bar--current-tab))))
             (root (car (rassoc name tabspaces-project-tab-map))))
        (when (and root (file-directory-p root))
          (file-name-as-directory (expand-file-name root))))))

  (defun slin/sync-scratch-directory (&rest _)
    "切换工作区时，将 *scratch* 的 `default-directory' 同步到当前工作区项目根目录。"
    (when-let* ((scratch (get-buffer "*scratch*")))
      (let ((ws-root (slin/workspace-project-root)))
        (with-current-buffer scratch
          (setq default-directory (or ws-root (expand-file-name "~/")))))))

  (add-hook 'tab-bar-tab-post-select-functions #'slin/sync-scratch-directory)

  (defun slin/consult-project-root (may-prompt)
    "供 `consult-project-function' 使用：非文件 Buffer 优先采用当前工作区项目根，避免 *scratch* 串项目。"
    (or (and (not buffer-file-name)
             (slin/workspace-project-root))
        (when-let* ((proj (project-current may-prompt)))
          (project-root proj))))

  ;; 接入 Consult 2026 原生缓冲源与项目级 Recentf 隔离：
  ;; - `consult-buffer' 默认仅显示当前工作区 Buffer + 当前项目最近文件
  ;; - 按 `o SPC' 查看其他工作区 Buffer，按 `F SPC' 查看全局所有项目最近文件
  (with-eval-after-load 'consult
    (setq consult-buffer-list-function #'tabspaces-local-buffer-list)
    (setq consult-project-function #'slin/consult-project-root)
    (defvar slin/consult-source-global-recent-file
      `(:name "Global File"
        :narrow ?F
        :hidden t
        ,@(cl-loop for (k v) on consult-source-recent-file by #'cddr
                   unless (memq k '(:name :narrow :hidden))
                   append (list k v)))
      "Hidden global recentf source for `consult-buffer' (narrow with `F SPC').")
    (setq consult-buffer-sources
          '(consult-source-buffer
            consult-source-hidden-buffer
            consult-source-modified-buffer
            consult-source-other-buffer
            consult-source-project-recent-file
            slin/consult-source-global-recent-file
            consult-source-buffer-register
            consult-source-file-register
            consult-source-bookmark
            consult-source-project-buffer-hidden
            consult-source-project-root-hidden))))

(defun slin/project-recent-file ()
  "按当前工作区/项目根目录过滤最近打开的文件；若不在项目中或无项目历史，回退到全局 `consult-recent-file'。"
  (interactive)
  (require 'consult)
  (require 'recentf)
  (let* ((root (or (and (not buffer-file-name)
                        (fboundp 'slin/workspace-project-root)
                        (slin/workspace-project-root))
                   (consult--project-root)))
         (root-expanded (and root (file-name-as-directory (expand-file-name root))))
         (ignore-case (eq system-type 'windows-nt))
         (proj-files
          (when root-expanded
            (cl-loop for f in recentf-list
                     for exp = (expand-file-name f)
                     when (string-prefix-p root-expanded exp ignore-case)
                     collect (file-relative-name exp root-expanded)))))
    (if proj-files
        (let ((default-directory root-expanded))
          (find-file
           (consult--read
            proj-files
            :prompt (format "Project recent (%s): "
                            (file-name-nondirectory (directory-file-name root-expanded)))
            :sort nil
            :require-match t
            :category 'file
            :state (consult--file-preview)
            :history 'file-name-history)))
      (consult-recent-file))))

;; 窗口标题动态显示当前工作区编号、名称与当前 Buffer（在 *scratch* 中同样明确）
(setq frame-title-format
      '(:eval
        (let* ((tab-idx (when (bound-and-true-p tab-bar-mode)
                          (1+ (or (tab-bar--current-tab-index) 0))))
               (tab-name (when (bound-and-true-p tab-bar-mode)
                           (alist-get 'name (tab-bar--current-tab))))
               (proj (and (fboundp 'project-current) (project-current nil)))
               (proj-name (when proj
                            (file-name-nondirectory
                             (directory-file-name (project-root proj)))))
               (ctx (or (and tab-name (not (string= tab-name "*scratch*")) tab-name)
                        proj-name
                        tab-name)))
          (if ctx
              (format "Emacs - [%s%s] (%s)"
                      (if tab-idx (format "%d:" tab-idx) "")
                      ctx
                      (buffer-name))
            (format "Emacs - %s" (buffer-name))))))

;; ---------------------------------------------------------------------------
;; 4. Daemon 断连/重连无缝保留工作区、Buffer 与窗口布局
;; ---------------------------------------------------------------------------
;; Emacs 的 tab-bar 与 tabspaces 绑定在 Frame 上；关闭最后一个客户端 Frame 时
;; 若不缓存，下次 `emacsclient -c` 会创建空白 Frame，导致已打开的 Buffer 与工作区
;; 被隐藏在全局 buffer-list 中看似“丢失”。这里在关闭最后一个真实客户端 Frame 时
;; 将所有工作区 Tab、Buffer 列表与分屏布局快照保存在 Daemon 内存中，重连时自动还原。
(defvar slin/daemon--saved-frame-state nil
  "Daemon 内存中缓存的最后一个客户端 Frame 的工作区与分屏状态。")

(defun slin/daemon--real-frames (&optional exclude-frame)
  "返回除 daemon 虚拟终端 Frame 与 EXCLUDE-FRAME 之外的所有存活客户端 Frame。"
  (cl-remove-if
   (lambda (f)
     (or (eq f exclude-frame)
         (not (frame-live-p f))
         (and (boundp 'terminal-frame) (eq f terminal-frame))))
   (frame-list)))

(defun slin/daemon-save-frame-tabs (frame)
  "在关闭最后一个客户端 FRAME 时，将所有 tabspaces 工作区与分屏布局缓存到 Daemon 内存。"
  (when (and (daemonp)
             (frame-live-p frame)
             (not (and (boundp 'terminal-frame) (eq frame terminal-frame)))
             (null (slin/daemon--real-frames frame)))
    (with-selected-frame frame
      (let* ((tabs (and (bound-and-true-p tab-bar-mode) (tab-bar-tabs frame)))
             (active-idx (or (and tabs (tab-bar--current-tab-index)) 0))
             (saved-tabs
              (if tabs
                  (cl-loop for tab in tabs
                           for i from 0
                           for bufs = (if (fboundp 'tabspaces--buffer-list)
                                          (tabspaces--buffer-list frame i)
                                        (frame-parameter frame 'buffer-list))
                           for live-bufs = (cl-remove-if-not #'buffer-live-p bufs)
                           for ws = (if (= i active-idx)
                                        (ignore-errors (window-state-get (frame-root-window frame)))
                                      (alist-get 'ws tab))
                           collect (list :name (alist-get 'name tab)
                                         :explicit-name (alist-get 'explicit-name tab)
                                         :buffers live-bufs
                                         :ws ws))
                (list (list :name "Default"
                            :explicit-name t
                            :buffers (cl-remove-if-not #'buffer-live-p
                                                       (frame-parameter frame 'buffer-list))
                            :ws (ignore-errors (window-state-get (frame-root-window frame))))))))
        (setq slin/daemon--saved-frame-state
              (list :active-index active-idx
                    :tabs saved-tabs))))))

(defun slin/daemon--attach-buffers-to-frame (frame bufs)
  "将 BUFS 挂载到 FRAME 的 buffer-list 中，并尽量显示首个文件 Buffer。"
  (let ((live-bufs (cl-remove-if-not #'buffer-live-p bufs)))
    (when live-bufs
      (set-frame-parameter frame 'buffer-list
                           (delete-dups (append live-bufs
                                                (frame-parameter frame 'buffer-list))))
      (when-let* ((first-file (cl-find-if #'buffer-file-name live-bufs)))
        (unless (buffer-file-name (window-buffer (frame-selected-window frame)))
          (set-window-buffer (frame-selected-window frame) first-file))))))

(defun slin/daemon-restore-frame-tabs (&optional frame)
  "在 Daemon 重连创建首个新客户端 FRAME 时，自动还原工作区、Buffer 与分屏布局。"
  (let ((target (or frame (selected-frame))))
    (when (and (daemonp)
               (frame-live-p target)
               (not (and (boundp 'terminal-frame) (eq target terminal-frame)))
               (= (length (slin/daemon--real-frames)) 1))
      (with-selected-frame target
        (let* ((requested-buf (let ((b (window-buffer (frame-selected-window target))))
                                (and (buffer-live-p b) (buffer-file-name b) b)))
               (state slin/daemon--saved-frame-state))
          (cond
           ;; 1. 有上次关闭前保存的工作区快照 -> 逐个恢复所有 Tab 与分屏
           (state
            (setq slin/daemon--saved-frame-state nil)
            (let* ((saved-tabs (plist-get state :tabs))
                   (active-idx (or (plist-get state :active-index) 0))
                   (tab-bar-new-tab-choice (lambda () (get-buffer-create "*scratch*"))))
              (cl-loop for entry in saved-tabs
                       for i from 0
                       for name = (plist-get entry :name)
                       for explicit-p = (plist-get entry :explicit-name)
                       for live-bufs = (cl-remove-if-not #'buffer-live-p (plist-get entry :buffers))
                       for ws = (plist-get entry :ws)
                       do
                       (when (> i 0)
                         (tab-bar-new-tab))
                       (when (and explicit-p name (not (string-empty-p name)))
                         (tab-bar-rename-tab name))
                       (when live-bufs
                         (set-frame-parameter target 'buffer-list live-bufs)
                         (set-frame-parameter target 'buried-buffer-list nil))
                       (unless (and ws
                                    (ignore-errors
                                      (window-state-put ws (frame-root-window target) 'safe)
                                      t))
                         (slin/daemon--attach-buffers-to-frame target live-bufs)))
              (when (and (> (length saved-tabs) 1)
                         (< active-idx (length saved-tabs)))
                (tab-bar-select-tab (1+ active-idx)))
              ;; 若本次 emacsclient 显式指定打开了某个文件，恢复完工作区后聚焦该文件
              (when (and requested-buf (buffer-live-p requested-buf))
                (switch-to-buffer requested-buf))))
           ;; 2. 兜底：无快照但 Daemon 中已有存活文件 Buffer -> 自动挂载回当前 Frame
           (t
            (let* ((local-files (cl-remove-if-not
                                 #'buffer-file-name
                                 (if (fboundp 'tabspaces-local-buffer-list)
                                     (tabspaces-local-buffer-list target)
                                   (frame-parameter target 'buffer-list))))
                   (global-files (cl-remove-if-not #'buffer-file-name (buffer-list))))
              (when (and (null local-files) global-files)
                (slin/daemon--attach-buffers-to-frame target global-files))))))))))

(add-hook 'delete-frame-functions #'slin/daemon-save-frame-tabs)
(add-hook 'server-after-make-frame-hook #'slin/daemon-restore-frame-tabs)

;; ---------------------------------------------------------------------------
;; 5. 内置高性能终端 (Eat) 与按项目环境变量隔离 (Envrc / Direnv)
;; ---------------------------------------------------------------------------
;; 纯 Elisp 终端模拟器，无需编译 C 模块，与 project.el / popper 无缝协作
(use-package eat
  :defer t
  :commands (eat eat-other-window eat-project eat-project-other-window)
  :custom
  (eat-kill-buffer-on-exit t)
  (eat-enable-yank-to-terminal t)
  :config
  (add-hook 'eat-mode-hook (lambda () (display-line-numbers-mode -1)))
  (with-eval-after-load 'eshell
    (eat-eshell-mode 1)))

;; 项目级 direnv 环境变量隔离（按项目 .envrc 自动切换 JDK/Node/Python/PATH）
;; 注意：envrc-global-mode 必须在 emacs-startup-hook 较晚阶段开启（depth 90），
;; 确保 envrc 挂载在 major-mode 钩子最前端，早于 eglot-ensure 读取项目环境变量。
(use-package envrc
  :commands (envrc-global-mode envrc-mode envrc-allow envrc-deny envrc-reload envrc-show-log)
  :custom
  (envrc-show-summary-in-minibuffer t)
  (envrc-update-on-eshell-directory-change t)
  :init
  (unless (eq system-type 'windows-nt)
    (add-hook 'emacs-startup-hook
              (lambda ()
                (when (executable-find "direnv")
                  (envrc-global-mode 1)))
              90))
  :config
  ;; 让 Org Babel 代码块执行时也自动继承当前项目的 .envrc 环境
  (with-eval-after-load 'ob-core
    (advice-add 'org-babel-execute-src-block :around #'envrc-propagate-environment)))

(defun slin/envrc--git-exclude (root)
  "将 `.envrc' 与 `.direnv/' 写入 ROOT 仓库的 `.git/info/exclude'，避免污染 git status。"
  (let* ((dot-git (expand-file-name ".git" root))
         (git-dir (cond
                   ((file-directory-p dot-git) dot-git)
                   ((file-regular-p dot-git)
                    (with-temp-buffer
                      (insert-file-contents dot-git nil 0 512)
                      (when (re-search-forward "^gitdir:[ \t]*\\(.+\\)$" nil t)
                        (expand-file-name (match-string 1) root)))))))
    (when (and git-dir (file-directory-p git-dir))
      (let* ((info-dir (expand-file-name "info" git-dir))
             (exclude-file (expand-file-name "exclude" info-dir)))
        (unless (file-directory-p info-dir)
          (make-directory info-dir t))
        (let ((existing (if (file-exists-p exclude-file)
                            (with-temp-buffer
                              (insert-file-contents exclude-file)
                              (buffer-string))
                          "")))
          (with-temp-buffer
            (insert existing)
            (goto-char (point-max))
            (unless (or (= (point-min) (point-max))
                        (eq (char-before) ?\n))
              (insert "\n"))
            (dolist (pat '(".envrc" ".direnv/"))
              (unless (string-match-p (concat "^" (regexp-quote pat) "$") existing)
                (insert pat "\n")))
            (write-region (point-min) (point-max) exclude-file nil 'silent)))))))

(defun slin/envrc--default-template (root)
  "根据 ROOT 目录特征生成基于集中式 Nix devShell 的 `.envrc' 内容。"
  (let* ((has-local-flake (file-exists-p (expand-file-name "flake.nix" root)))
         (has-java (cl-some (lambda (f) (file-exists-p (expand-file-name f root)))
                            '("pom.xml" "build.gradle" "build.gradle.kts" "settings.gradle" "settings.gradle.kts")))
         (has-py (cl-some (lambda (f) (file-exists-p (expand-file-name f root)))
                          '("pyproject.toml" "requirements.txt" ".venv")))
         (has-node (file-exists-p (expand-file-name "package.json" root)))
         (has-rust (file-exists-p (expand-file-name "Cargo.toml" root)))
         (default-shell (cond
                         (has-local-flake "local-flake")
                         (has-java "java17")
                         (has-rust "rust")
                         (has-py "python")
                         (has-node "node")
                         (t "custom")))
         (choices (delq nil
                        (list
                         (when has-local-flake "local-flake (当前项目自带 flake.nix)")
                         "java17 (Nix devShell: JBRSDK 17 + Maven)"
                         "java21 (Nix devShell: OpenJDK 21 + Maven)"
                         "java25 (Nix devShell: OpenJDK 25 + Maven)"
                         "node (Nix devShell: Node.js + pnpm)"
                         "python (Nix devShell: Python 3)"
                         "rust (Nix devShell: Rust 工具链)"
                         "custom (空白模板)")))
         (default-choice (cl-find-if (lambda (c) (string-prefix-p default-shell c)) choices))
         (picked (completing-read
                  (format "选择 .envrc 模板 (默认 %s): " default-shell)
                  choices nil t nil nil default-choice))
         (shell-name (car (split-string picked " ")))
         (lines (list "# Generated by slin-emacs (SPC E i)")))
    (cond
     ((string= shell-name "local-flake")
      (push "use flake" lines))
     ((member shell-name '("java17" "java21" "java25" "node" "python" "rust"))
      (push (format "use flake path:$HOME/.config/nix-config#%s" shell-name) lines))
     (t
      (push "# use flake path:$HOME/.config/nix-config#java21" lines)
      (push "# export KEY=\"value\"" lines)))
    (when (and has-py (file-directory-p (expand-file-name ".venv" root)))
      (push "source .venv/bin/activate" lines))
    (when has-node
      (push "PATH_add node_modules/.bin" lines))
    (concat (mapconcat #'identity (nreverse lines) "\n") "\n")))

(defun slin/envrc-init ()
  "在当前项目根目录自动探测类型生成 `.envrc'、写入 `.git/info/exclude' 并放行生效。
若 `.envrc' 已存在则直接打开编辑。"
  (interactive)
  (let* ((root (or (and (fboundp 'slin/workspace-project-root)
                        (slin/workspace-project-root))
                   (when-let* ((proj (project-current nil)))
                     (project-root proj))
                   default-directory))
         (root (file-name-as-directory (expand-file-name root)))
         (envrc-file (expand-file-name ".envrc" root)))
    (if (file-exists-p envrc-file)
        (progn
          (find-file envrc-file)
          (message "已打开现有 .envrc（修改保存后按 SPC E a / SPC E r 生效）"))
      (let ((content (slin/envrc--default-template root)))
        (with-temp-file envrc-file
          (insert content))
        (slin/envrc--git-exclude root)
        (find-file envrc-file)
        (when (and (executable-find "direnv") (fboundp 'envrc-allow))
          (envrc-allow))
        (message "已自动生成并放行 %s（同时写入 .git/info/exclude）" envrc-file)))))

(provide 'init-project)
;;; init-project.el ends here
