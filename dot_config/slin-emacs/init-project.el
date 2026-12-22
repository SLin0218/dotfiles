;;; init-project.el --- Project management and per-project sessions  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 项目管理与多实例会话隔离：
;; project.el 配置、项目根目录探测、desktop 会话保存/恢复、窗口布局与启动项目选择。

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

(defun slin/project-session-path (project-root)
  "返回 PROJECT-ROOT 对应的会话目录路径（不创建目录）。"
  (expand-file-name (md5 (file-name-as-directory (expand-file-name project-root)))
                    slin/project-session-base-dir))

(defun slin/project-session-dir (project-root)
  "返回 PROJECT-ROOT 对应的独立会话目录并确保存在。"
  (let ((dir (slin/project-session-path project-root)))
    (unless (file-directory-p dir)
      (make-directory dir t))
    dir))

(defun slin/project-last-opened (root)
  "返回 ROOT 项目最近一次打开的时间值，无记录时返回 nil。"
  (let ((file (expand-file-name "last-opened" (slin/project-session-path root))))
    (when (file-exists-p file)
      (ignore-errors
        (seconds-to-time
         (string-to-number
          (with-temp-buffer (insert-file-contents file) (buffer-string))))))))

(defun slin/project--known-roots-by-recency ()
  "返回已知项目根目录，按最近打开时间倒序，并过滤掉 Emacs 自身的数据目录。"
  (let ((user-dir (file-name-as-directory user-emacs-directory)))
    (sort (cl-remove-if-not
           (lambda (root) (and (file-directory-p root)
                               (not (string-prefix-p user-dir root))))
           (project-known-project-roots))
          (lambda (a b)
            (time-less-p (or (slin/project-last-opened b) 0)
                         (or (slin/project-last-opened a) 0))))))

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
  (require 'consult)
  (project--ensure-read-project-list)
  (let* ((browse-label "[+ 手动选择其他目录...]")
         (candidates (append (slin/project--known-roots-by-recency) (list browse-label)))
         (choice (consult--read candidates
                                :prompt prompt
                                :sort nil
                                :annotate
                                (lambda (cand)
                                  (when-let* ((time (slin/project-last-opened cand)))
                                    (format "上次打开 %s"
                                            (format-time-string "%Y-%m-%d %H:%M" time)))))))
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

(defun slin/project-save-window-state (session-dir)
  "将当前帧编辑区的分屏布局（不含 treemacs 侧边窗口）写入会话目录。"
  (let ((state (window-state-get (window-main-window (selected-frame)) t)))
    (with-temp-file (expand-file-name "window-state" session-dir)
      (let ((print-length nil)
            (print-level nil))
        (prin1 state (current-buffer))))))

(defun slin/project-restore-window-state (session-dir)
  "从会话目录恢复编辑区分屏布局，记录中引用的缓冲区不存在时跳过。"
  (let ((file (expand-file-name "window-state" session-dir)))
    (when (file-exists-p file)
      (let ((state (ignore-errors
                     (with-temp-buffer
                       (insert-file-contents file)
                       (read (current-buffer))))))
        (when (and (consp state)
                   (cl-every #'get-buffer (window-state-buffers state)))
          (ignore-errors
            (window-state-put state (window-main-window) 'safe)))))))

(defun slin/project-save-session ()
  "保存当前实例绑定项目的窗口布局、打开的文件与项目专属 recentf。"
  (when (and slin/current-project-root
             (not noninteractive)
             (file-directory-p slin/current-project-root))
    (let ((session-dir (slin/project-session-dir slin/current-project-root)))
      (ignore-errors
        (desktop-save session-dir t))
      (ignore-errors
        (slin/project-save-window-state session-dir))
      (when (fboundp 'slin/treemacs-save-session-state)
        (ignore-errors
          (slin/treemacs-save-session-state)))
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
    ;; treemacs 工作区持久化文件按项目隔离，首次加载 treemacs 时读取该变量
    (setq treemacs-persist-file (expand-file-name "treemacs-persist" session-dir))
    (with-temp-file (expand-file-name "last-opened" session-dir)
      (insert (format-time-string "%s")))
    (if (file-exists-p desktop-file)
        (progn
          (desktop-read session-dir)
          ;; 若旧会话中缓存了 fundamental-mode 的文件，重新按 auto-mode-alist 识别模式
          (dolist (buf (buffer-list))
            (with-current-buffer buf
              (when (and buffer-file-name (eq major-mode 'fundamental-mode))
                (normal-mode))))
          (slin/project-restore-window-state session-dir)
          ;; 退出前文件树是打开的就重新显示（desktop 不保存 treemacs 窗口）
          (when (fboundp 'slin/treemacs-restore-visibility)
            (slin/treemacs-restore-visibility))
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
        (cond
         ((eq system-type 'darwin)
          (start-process "emacs-instance" nil
                         "open" "-n" "-a" "Emacs" "--args" "--chdir" target target))
         ((eq system-type 'windows-nt)
          (let* ((exe (expand-file-name invocation-name invocation-directory))
                 (runemacs (expand-file-name "runemacs.exe" (file-name-directory exe)))
                 (program (cond ((file-exists-p runemacs) runemacs)
                                ((file-exists-p (concat exe ".exe")) (concat exe ".exe"))
                                (t exe))))
            (start-process "emacs-instance" nil
                           program "--chdir" target "--title" title target)))
         (t
          ;; setsid -f 让新实例脱离当前 Emacs 的进程组和会话，
          ;; 避免关闭当前实例时子进程被一起杀掉
          (call-process "setsid" nil nil nil "-f"
                        (expand-file-name invocation-name invocation-directory)
                        "--chdir" target "--title" title target)))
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
;; 按项目环境变量隔离 (Envrc / Direnv)
;; ---------------------------------------------------------------------------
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
