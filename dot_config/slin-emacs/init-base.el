;;; init-base.el --- General edit sessions and editor base settings  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 基础编辑设置：撤销管理 (undo-fu / vundo)、备份策略、Magit Git 版本控制、
;; 最近文件 (recentf)、光标记忆 (save-place) 及环境变量同步。
;;

;;; Code:

(eval-when-compile (require 'evil))

;; 现代撤销/重做体系
(use-package undo-fu)

;; 跨会话撤销历史持久化 (轻量安全，不会像 undo-tree 那样偶发历史损坏)
(use-package undo-fu-session
  :hook (after-init . undo-fu-session-global-mode)
  :config
  (setq undo-fu-session-incompatible-files '("/COMMIT_EDITMSG\'" "/git-rebase-todo\'")))

;; 按需唤起的可视化撤销树 (轻量无侵入)
(use-package vundo
  :bind ("C-x u" . vundo)
  :config
  (setq vundo-glyph-alist vundo-unicode-symbols)
  (define-key vundo-mode-map (kbd "l") #'vundo-forward)
  (define-key vundo-mode-map (kbd "h") #'vundo-backward)
  (define-key vundo-mode-map (kbd "j") #'vundo-next)
  (define-key vundo-mode-map (kbd "k") #'vundo-previous))

;; 异步同步 Shell 环境变量 (GUI 模式)
(defun slin/exec-path-from-shell-async ()
  "Asynchronously copy GUI environment variables from the user's login shell."
  (let* ((names '("PATH" "MANPATH" "SSH_AUTH_SOCK" "GPG_TTY"))
         (shell (exec-path-from-shell--shell))
         (unset-token (md5 (format "%s%s%s" (emacs-pid) (random) (current-time))))
         (printf-bin (or (executable-find "printf") "printf"))
         (printf-str (concat "__RESULT\\000"
                             (mapconcat #'identity (make-list (length names) "%s") "\\000")
                             "\\000__RESULT"))
         (printf-command
          (concat (shell-quote-argument printf-bin)
                  " '" printf-str "' "
                  (mapconcat (lambda (name)
                               (exec-path-from-shell--double-quote
                                (format "${%s-%s}" name unset-token)))
                             names " ")))
         (shell-args (append exec-path-from-shell-arguments
                             (list "-c"
                                   (if (exec-path-from-shell--standard-shell-p shell)
                                       printf-command
                                     (concat "sh -c "
                                             (shell-quote-argument printf-command))))))
         (buf (generate-new-buffer " *slin-shell-env*")))
    (make-process
     :name "slin-shell-env"
     :buffer buf
     :command (cons shell shell-args)
     :connection-type 'pipe
     :coding 'utf-8-unix
     :noquery t
     :sentinel
     (lambda (proc _event)
       (when (memq (process-status proc) '(exit signal))
         (unwind-protect
             (when (and (eq (process-status proc) 'exit)
                        (buffer-live-p buf))
               (with-current-buffer buf
                 (goto-char (point-min))
                 (when (re-search-forward "__RESULT\0\\(.*\\)\0__RESULT" nil t)
                   (let ((values (split-string (match-string 1) "\0"))
                         (remaining names))
                     (when (= (length values) (length names))
                       (while remaining
                         (let ((name (pop remaining))
                               (value (pop values)))
                           (when (equal value unset-token)
                             (setq value nil))
                           (exec-path-from-shell-setenv name value))))))))
           (when (buffer-live-p buf)
             (kill-buffer buf))))))))

(use-package exec-path-from-shell
  :if (and (memq system-type '(darwin gnu/linux))
           (or (display-graphic-p) (daemonp)))
  :config
  (slin/exec-path-from-shell-async))

;; GPG / EPA 设置：在 Emacs Minibuffer 中直接输入 GPG 密码 (Loopback 模式)
(setq epa-pinentry-mode 'loopback)

;; Emacs 30 安全机制：仅信任 ~/Workspace/ 目录，防止 Flymake 将其语法检查作为 "untrusted content" 静默拦截
(setq trusted-content (list "~/Workspace/"
                            (file-name-as-directory (expand-file-name "~/Workspace/"))))

;; 备份与自动保存策略
(setq auto-save-default nil)    ; 关闭自动保存
(setq create-lockfiles nil)     ; 关闭锁文件
(setq delete-old-versions t)    ; 自动删除旧版本
(setq kept-new-versions 10)     ; 保留最新的 10 个版本
(setq kept-old-versions 2)      ; 保留最早的 2 个版本
(setq version-control t)        ; 开启编号备份
(setq backup-by-copying t)      ; 复制备份，保护硬链接
;; 仅启用 Git 版本控制后端，避免在非 Git 目录探测老旧 VCS 卡顿
(setq vc-handled-backends '(Git))

;; Windows 平台禁用保存时在文件末尾自动追加换行符
;; (when (eq system-type 'windows-nt)
(setq require-final-newline nil)
(setq mode-require-final-newline nil)
;; )

;; 保存前清理尾部空白 (排除当前光标行)
(defun auto-save-delete-trailing-whitespace-except-current-line ()
  "在自动保存前，删除除当前活动行以外的所有行尾空格."
  (interactive)
  (let ((begin (line-beginning-position))
        (end (point)))
    (save-excursion
      (when (< (point-min) begin)
        (save-restriction
          (narrow-to-region (point-min) (1- begin))
          (delete-trailing-whitespace)))
      (when (> (point-max) end)
        (save-restriction
          (narrow-to-region end (point-max))
          (delete-trailing-whitespace))))))

(add-hook 'before-save-hook #'auto-save-delete-trailing-whitespace-except-current-line)

;; Git 版本控制 (Magit & Diff-hl)
;; 定义按 Commit Hash 循环着色的 Face 调色板 (Catppuccin Mocha 背景色风格)
(defface my/magit-blame-c1 '((t (:background "#89b4fa" :foreground "#11111b" :extend t))) "Catppuccin Mocha Blue BG.")
(defface my/magit-blame-c2 '((t (:background "#a6e3a1" :foreground "#11111b" :extend t))) "Catppuccin Mocha Green BG.")
(defface my/magit-blame-c3 '((t (:background "#f9e2af" :foreground "#11111b" :extend t))) "Catppuccin Mocha Yellow BG.")
(defface my/magit-blame-c4 '((t (:background "#cba6f7" :foreground "#11111b" :extend t))) "Catppuccin Mocha Mauve BG.")
(defface my/magit-blame-c5 '((t (:background "#fab387" :foreground "#11111b" :extend t))) "Catppuccin Mocha Peach BG.")
(defface my/magit-blame-c6 '((t (:background "#f38ba8" :foreground "#11111b" :extend t))) "Catppuccin Mocha Pink BG.")
(defface my/magit-blame-c7 '((t (:background "#94e2d5" :foreground "#11111b" :extend t))) "Catppuccin Mocha Teal BG.")

(defvar my/magit-blame-faces
  '(my/magit-blame-c1
    my/magit-blame-c2
    my/magit-blame-c3
    my/magit-blame-c4
    my/magit-blame-c5
    my/magit-blame-c6
    my/magit-blame-c7))

(defun my/magit-blame-commit-face (rev)
  "根据 Commit REV 哈希值动态分配 Catppuccin 调色板 Face."
  (if (and rev (stringp rev) (>= (length rev) 6))
      (let ((idx (mod (string-to-number (substring rev 0 6) 16) (length my/magit-blame-faces))))
        (nth idx my/magit-blame-faces))
    'magit-blame-margin))

(defun my/magit-blame-format-string-1 (orig-fn rev revinfo format face)
  "在 Magit 格式化边栏字段后，将 Commit 专属 FACE 插入至 face 列表的最前端（顶级优先级）."
  (let* ((cface (my/magit-blame-commit-face rev))
         (str (funcall orig-fn rev revinfo format face))
         (len (length str)))
    (when (and str (stringp str))
      (dotimes (i len)
        (let ((f (get-text-property i 'font-lock-face str)))
          (put-text-property
           i (1+ i) 'font-lock-face
           (cons cface (if (listp f) f (and f (list f))))
           str))))
    str))

(use-package magit
  :defer t
  :init
  ;; 禁用 magit 自动更新模式与全局 revert，由用户手动控制或按需触发
  (setq magit-auto-revert-mode nil)
  :config
  ;; 1. 精简 status sections 钩子：移除非必需的 tags/unpushed 遍历，极大降低一次性 spawn 进程数
  (setq magit-status-sections-hook
        '(magit-insert-status-headers
          magit-insert-merge-log
          magit-insert-rebase-sequence
          magit-insert-am-sequence
          magit-insert-sequencer-sequence
          magit-insert-bisect-output
          magit-insert-bisect-rest
          magit-insert-bisect-log
          magit-insert-untracked-files
          magit-insert-unstaged-changes
          magit-insert-staged-changes
          magit-insert-stashes
          magit-insert-unpushed-to-pushremote
          magit-insert-unpushed-to-upstream-or-recent
          magit-insert-unpulled-from-pushremote
          magit-insert-unpulled-from-upstream))

  ;; 2. 禁用昂贵的 word-diff (字符级差异高亮，极耗 CPU)
  (setq magit-diff-refine-hunk nil)

  ;; 3. 避免刷新关联附属 buffer，只刷新当前 status 页面
  (setq magit-refresh-status-buffer nil)

  ;; 设置 Blame 时间格式为 yy-MM-dd HH:mm:ss
  (setq magit-blame-time-format "%y-%m-%d %H:%M:%S")

  ;; 设置 magit-blame 使用 margin 边栏样式 (格式：作者 -> 时间 -> Commit ID 放最后)
  (setq magit-blame-styles
        '((margin
           (margin-format . " %-10a %A %h ")
           (margin-width . 38)
           (margin-face . magit-blame-margin)
           (margin-body-face . nil))))

  ;; 挂载底层格式化 Advice，动态注入最优先级的 Commit Face
  (advice-add 'magit-blame--format-string-1 :around #'my/magit-blame-format-string-1)

  ;; 配合 Magit 操作（切分支、commit、merge、stage、discard 等）即时刷新对应仓库下 buffer 的 VC 状态与 diff-hl 高亮
  (defun slin/magit-update-vc-state ()
    "Update VC state and diff-hl highlights for file buffers in current Magit repo."
    (when-let* ((root (magit-toplevel)))
      (dolist (buf (buffer-list))
        (let ((file (buffer-file-name buf)))
          (when (and file
                     (not (file-remote-p file))
                     (file-in-directory-p file root))
            (with-current-buffer buf
              (vc-refresh-state)
              (when (bound-and-true-p diff-hl-mode)
                (when (fboundp 'slin/diff-hl--git-stamp)
                  (setq slin/diff-hl-git-stamp (slin/diff-hl--git-stamp file)))
                (diff-hl-update))))))))
  (add-hook 'magit-post-refresh-hook #'slin/magit-update-vc-state))

;; =============================================================================
;; 左右分屏代码对比与合并 (Ediff)
;; =============================================================================

(defvar my/ediff-last-windows nil
  "保存进入 Ediff 前的窗口布局配置。")

(defun my/ediff-save-windows ()
  "记录当前窗口布局。"
  (setq my/ediff-last-windows (current-window-configuration)))

(defun my/ediff-restore-windows ()
  "恢复进入 Ediff 前的窗口布局。"
  (when (window-configuration-p my/ediff-last-windows)
    (set-window-configuration my/ediff-last-windows)))

(defun slin/setup-ediff-faces ()
  "配置现代 IDEA 风格的 Ediff 差异对比高亮配色 (基于 Catppuccin Mocha)。"
  (interactive)
  (require 'ediff-init nil t)
  (when (featurep 'ediff-init)
    ;; 1. 当前选中的差异块 (行级柔和暗底色，保留原有语法高亮)
    (set-face-attribute 'ediff-current-diff-A nil
                        :background "#3b2229" :foreground nil :inverse-video nil :extend t)
    (set-face-attribute 'ediff-current-diff-B nil
                        :background "#1e3427" :foreground nil :inverse-video nil :extend t)
    (set-face-attribute 'ediff-current-diff-C nil
                        :background "#1e2d42" :foreground nil :inverse-video nil :extend t)
    (set-face-attribute 'ediff-current-diff-Ancestor nil
                        :background "#38301e" :foreground nil :inverse-video nil :extend t)

    ;; 2. 行内细粒度字符差异 (Fine Diff - 鲜明底色配合白字加粗，清晰分明)
    (set-face-attribute 'ediff-fine-diff-A nil
                        :background "#5c2734" :foreground "#ffffff" :weight 'bold :inverse-video nil :extend t)
    (set-face-attribute 'ediff-fine-diff-B nil
                        :background "#285338" :foreground "#ffffff" :weight 'bold :inverse-video nil :extend t)
    (set-face-attribute 'ediff-fine-diff-C nil
                        :background "#274366" :foreground "#ffffff" :weight 'bold :inverse-video nil :extend t)
    (set-face-attribute 'ediff-fine-diff-Ancestor nil
                        :background "#574825" :foreground "#ffffff" :weight 'bold :inverse-video nil :extend t)

    ;; 3. 非当前选中的其它差异块 (弱化暗底色，不抢视线，同时保留代码高亮)
    (set-face-attribute 'ediff-even-diff-A nil
                        :background "#281d22" :foreground nil :inverse-video nil :extend t)
    (set-face-attribute 'ediff-odd-diff-A nil
                        :background "#281d22" :foreground nil :inverse-video nil :extend t)
    (set-face-attribute 'ediff-even-diff-B nil
                        :background "#192620" :foreground nil :inverse-video nil :extend t)
    (set-face-attribute 'ediff-odd-diff-B nil
                        :background "#192620" :foreground nil :inverse-video nil :extend t)
    (set-face-attribute 'ediff-even-diff-C nil
                        :background "#17202b" :foreground nil :inverse-video nil :extend t)
    (set-face-attribute 'ediff-odd-diff-C nil
                        :background "#17202b" :foreground nil :inverse-video nil :extend t)
    (set-face-attribute 'ediff-even-diff-Ancestor nil
                        :background "#262217" :foreground nil :inverse-video nil :extend t)
    (set-face-attribute 'ediff-odd-diff-Ancestor nil
                        :background "#262217" :foreground nil :inverse-video nil :extend t)))

(defun my/ediff-cleanup-buffers ()
  "退出对比时，自动清理 Ediff 和 Git 生成的临时快照 Buffer。"
  (interactive)
  ;; 1. 清理当前比对会话中的临时快照 (如 foo.el.~HEAD~, {index} 等)
  (let ((session-buffers (list (and (boundp 'ediff-buffer-A) ediff-buffer-A)
                               (and (boundp 'ediff-buffer-B) ediff-buffer-B)
                               (and (boundp 'ediff-buffer-C) ediff-buffer-C)
                               (and (boundp 'ediff-ancestor-buffer) ediff-ancestor-buffer))))
    (dolist (buf session-buffers)
      (when (and (bufferp buf) (buffer-live-p buf))
        (let ((name (buffer-name buf)))
          (when (or (string-match-p "\\.~.+~\\'" name)
                    (string-match-p "\\`{index}" name)
                    (string-match-p ".~[0-9a-fA-F]+~\\'" name)
                    (and (buffer-local-value 'buffer-read-only buf)
                         (not (buffer-modified-p buf))
                         (boundp 'magit-buffer-revision)
                         (buffer-local-value 'magit-buffer-revision buf)))
            (kill-buffer buf))))))

  ;; 2. 延迟彻底清理全局残余的 Ediff 内部控制面板和辅助 buffer
  (run-at-time 0.1 nil
               (lambda ()
                 (dolist (buf (buffer-list))
                   (when (buffer-live-p buf)
                     (let ((name (buffer-name buf)))
                       (when (or (string-match-p "\\`\\*ediff-" name)
                                 (string-match-p "\\`\\*Ediff Control Panel" name)
                                 (string-match-p "\\.~.+~\\'" name))
                         (kill-buffer buf))))))))

(use-package ediff
  :ensure nil
  :hook ((ediff-before-setup . my/ediff-save-windows)
         (ediff-before-setup . slin/setup-ediff-faces)
         (ediff-mode . slin/setup-ediff-faces)
         (ediff-cleanup . my/ediff-cleanup-buffers)
         (ediff-quit . my/ediff-cleanup-buffers)
         (ediff-quit . my/ediff-restore-windows)
         (ediff-suspend . my/ediff-restore-windows))
  :config
  ;; 1. 不弹出独立的控制 frame，在同一 frame 底部显示控制面板
  (setq ediff-window-setup-function 'ediff-setup-windows-plain)

  ;; 2. 默认采用左右并排分屏（Side-by-Side）
  (setq ediff-split-window-function 'split-window-horizontally)
  (setq ediff-merge-split-window-function 'split-window-horizontally)

  ;; 3. 高亮所有差异区域
  (setq-default ediff-highlight-all-diffs t)

  ;; 4. 启动后自动跳到第一个差异处
  (add-hook 'ediff-startup-hook #'ediff-next-difference)

  ;; 5. 应用 IDEA 风格对比配色
  (slin/setup-ediff-faces)

  ;; 6. Magit Ediff 会话退出时也自动清理临时 buffer
  (with-eval-after-load 'magit-ediff
    (add-hook 'magit-ediff-quit-hook #'my/ediff-cleanup-buffers)))

(defun my/code-diff-dwim ()
  "智能左右分屏 Diff (类似 IDEA 的 Diff 对比)：
1. 若在 Magit buffer 中，光标在文件/hunk 上则执行 `magit-ediff-dwim`，
   光标不在具体文件上则呼出 `magit-ediff` 菜单；
2. 若在普通代码文件中，直接对比当前文件与 Git 最新版本 (HEAD)；
3. 其他情况提示选择两个 Buffer 进行比对。"
  (interactive)
  (cond
   ((derived-mode-p 'magit-mode)
    (if (and (fboundp 'magit-current-file) (magit-current-file))
        (magit-ediff-dwim)
      (call-interactively #'magit-ediff)))
   ((and (buffer-file-name)
         (vc-backend (buffer-file-name)))
    (require 'vc)
    (vc-ediff nil))
   (t
    (call-interactively #'ediff-buffers))))

;; =============================================================================
;; AI 辅助 Commit 注释生成 (基于 gptel)
;; =============================================================================

(use-package gptel
  :defer t
  :config
  ;; 配置网络代理（适配 Clash / v2ray 默认 7890 端口，确保 Google Gemini API 顺畅连通）
  (setenv "http_proxy" "http://127.0.0.1:7890")
  (setenv "https_proxy" "http://127.0.0.1:7890")
  (setq gptel-proxy "http://127.0.0.1:7890")

  ;; 配置 Google Gemini 模型后端
  ;; 支持从环境变量 GEMINI_API_KEY 读取，或通过 my/gemini-api-key 变量提供
  (setq gptel-model 'gemini-3.6-flash
        gptel-backend
        (gptel-make-gemini "Gemini"
          :key (lambda () (or (getenv "GEMINI_API_KEY")
                              (bound-and-true-p my/gemini-api-key)
                              "YOUR_GEMINI_API_KEY"))
          :stream t)))

(defcustom my/gemini-proxy "http://127.0.0.1:7890"
  "Gemini API 访问代理，设为 nil 则直连。"
  :type '(choice (string :tag "Proxy URL") (const :tag "Direct" nil))
  :group 'slin)

(defun my/magit-generate-commit-message ()
  "直接调用 curl 通过标准输入异步请求 Gemini API，流式生成 Commit 注释（跨平台兼容）。"
  (interactive)
  (let* ((target-buffer (current-buffer))
         (curl-bin (or (executable-find "curl")
                       (and (eq system-type 'windows-nt) (executable-find "curl.exe"))))
         (api-key (or (getenv "GEMINI_API_KEY")
                      (bound-and-true-p my/gemini-api-key)))
         ;; 1. 跨平台强制以 UTF-8 读取 Git diff，防止 Windows 下中文乱码
         (raw-diff (with-temp-buffer
                     (let ((coding-system-for-read 'utf-8-unix)
                           (coding-system-for-write 'utf-8-unix))
                       (call-process "git" nil t nil "diff" "--cached"))
                     (buffer-string)))
         ;; 过滤掉 git 的 warning/提示信息
         (clean-diff (with-temp-buffer
                       (insert raw-diff)
                       (goto-char (point-min))
                       (flush-lines "^warning: ")
                       (buffer-string)))
         (diff (if (> (length clean-diff) 4000)
                   (concat (substring clean-diff 0 4000) "\n\n... (diff truncated)")
                 clean-diff)))
    (cond
     ((null curl-bin)
      (message "未找到 curl 命令，请检查系统 PATH！"))
     ((not api-key)
      (message "未找到 Gemini API Key！请检查 init-secret.el 或 GEMINI_API_KEY 环境变量。"))
     ((string-blank-p (string-trim diff))
      (message "没有检测到已暂存的更改 (staged changes)！请先在 Magit 中暂存 (s) 文件。"))
     (t
      (message "正在调用 Gemini 流式生成 Commit Message...")
      (let* ((prompt (format "请根据以下 `git diff --cached` 内容生成一条规范的 Git Commit 提交说明。\n要求：\n1. 严格遵循 Conventional Commits 规范 (例如 feat, fix, docs, style, refactor, perf, test, chore)。\n2. 第一行：简洁明确的主题行（不超过 70 字符），使用中文（或与项目风格一致）。\n3. 如果变动内容较多，空一行后列出具体变更要点（要点式短句）。\n4. 只输出 Commit Message 正文，严禁包含任何 Markdown 格式代码块标记（如 ```），不要添加任何额外寒暄与解释。\n\nDiff 内容:\n%s" diff))
             (json-payload (json-encode
                            `((contents . [((parts . [((text . ,prompt))]))]))))
             ;; Gemini SSE 流式端点
             (url (format "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:streamGenerateContent?alt=sse&key=%s" api-key))
             (insert-marker (with-current-buffer target-buffer
                              (goto-char (point-min))
                              (copy-marker (point) t)))
             (sse-buffer "")
             (accumulated-text "")
             ;; 2. 自动检测代理配置（支持自定义与系统环境变量）
             (proxy (or my/gemini-proxy
                        (getenv "https_proxy")
                        (getenv "http_proxy")
                        (getenv "all_proxy")))
             ;; 3. 使用 stdin (@-) 传递 JSON，彻底避免 Windows 命令行参数长度限制与转义崩溃
             (curl-args (append (list "-N" "-s")
                                (when (and proxy (not (string-empty-p proxy)))
                                  (list "-x" proxy))
                                (list "-X" "POST"
                                      "-H" "Content-Type: application/json; charset=utf-8"
                                      "-d" "@-"
                                      url)))
             (proc (let ((process-connection-type nil)
                         (default-process-coding-system '(utf-8-unix . utf-8-unix)))
                     (apply #'start-process "gemini-curl" nil curl-bin curl-args))))

        (set-process-coding-system proc 'utf-8-unix 'utf-8-unix)
        ;; 进程输出过滤器：实时拦截 SSE 数据帧，解析并打字流式写入 Commit Buffer
        (set-process-filter
         proc
         (lambda (_proc string)
           (setq sse-buffer (concat sse-buffer string))
           ;; 循环解析出完整的行
           (while (string-match "\\(.*\\)[\r\n]+" sse-buffer)
             (let ((line (string-trim (match-string 1 sse-buffer))))
               (setq sse-buffer (substring sse-buffer (match-end 0)))
               (when (string-prefix-p "data: " line)
                 (let* ((json-str (string-trim (substring line 6)))
                        (json-data (ignore-errors (json-read-from-string json-str)))
                        (chunk-text (ignore-errors
                                      (let* ((candidates (alist-get 'candidates json-data))
                                             (first-cand (if (vectorp candidates) (aref candidates 0) (car candidates)))
                                             (content (alist-get 'content first-cand))
                                             (parts (alist-get 'parts content))
                                             (first-part (if (vectorp parts) (aref parts 0) (car parts))))
                                        (alist-get 'text first-part)))))
                   (when (and chunk-text (> (length chunk-text) 0))
                     (setq accumulated-text (concat accumulated-text chunk-text))
                     (when (buffer-live-p target-buffer)
                       (with-current-buffer target-buffer
                         (save-excursion
                           (goto-char insert-marker)
                           (insert chunk-text)))))))))))

        ;; 写入 stdin 并发送 EOF
        (process-send-string proc (encode-coding-string json-payload 'utf-8-unix))
        (process-send-eof proc)

        (set-process-sentinel
         proc
         (lambda (_proc event)
           (when (string-match-p "finished" event)
             (when (buffer-live-p target-buffer)
               (with-current-buffer target-buffer
                 (save-excursion
                   (goto-char insert-marker)
                   (insert "\n\n"))))
             (if (> (length accumulated-text) 0)
                 (message "Commit Message 流式生成完毕！")
               (message "生成失败: %s" sse-buffer))))))))))

;; 在提交说明编辑窗口 (git-commit-mode) 绑定快捷键
(with-eval-after-load 'git-commit
  (setq git-commit-summary-max-length 72)
  (define-key git-commit-mode-map (kbd "C-c C-a") #'my/magit-generate-commit-message)
  (with-eval-after-load 'evil
    (evil-define-key 'normal git-commit-mode-map (kbd "<leader>a") #'my/magit-generate-commit-message)))

(global-auto-revert-mode 1)

(use-package diff-hl
  :hook (((prog-mode text-mode conf-mode) . diff-hl-mode)
         (dired-mode . diff-hl-dired-mode))
  :config
  (require 'cl-lib)
  (defvar-local slin/diff-hl-git-stamp nil
    "Cached mtime/size stamp of Git metadata files for current buffer.")
  (defvar slin/diff-hl-sync-timer nil
    "Debounced idle timer for syncing diff-hl after external Git operations.")

  (defun slin/diff-hl--git-dir (file)
    "Return the .git directory path for FILE, supporting worktrees."
    (when-let* ((root (locate-dominating-file file ".git"))
                (dot-git (expand-file-name ".git" root)))
      (cond
       ((file-directory-p dot-git) dot-git)
       ((file-regular-p dot-git)
        (with-temp-buffer
          (insert-file-contents dot-git nil 0 512)
          (when (re-search-forward "^gitdir:[ \t]*\\(.+\\)$" nil t)
            (expand-file-name (match-string 1) root)))))))

  (defun slin/diff-hl--git-stamp (file)
    "Return lightweight stat stamp of Git index/HEAD/logs for FILE."
    (when-let* ((git-dir (slin/diff-hl--git-dir file)))
      (mapcar (lambda (rel)
                (when-let* ((attrs (file-attributes (expand-file-name rel git-dir))))
                  (cons (file-attribute-modification-time attrs)
                        (file-attribute-size attrs))))
              '("index" "HEAD" "logs/HEAD"))))

  (defun slin/diff-hl-init-git-stamp ()
    "Initialize Git metadata stamp when `diff-hl-mode' is enabled."
    (when (and buffer-file-name (not (file-remote-p buffer-file-name)))
      (setq slin/diff-hl-git-stamp (slin/diff-hl--git-stamp buffer-file-name))))

  (defun slin/diff-hl-sync-buffer (&optional force)
    "Refresh VC state and diff-hl if external Git metadata changed."
    (when (and (bound-and-true-p diff-hl-mode)
               buffer-file-name
               (not (file-remote-p buffer-file-name)))
      (let ((stamp (slin/diff-hl--git-stamp buffer-file-name)))
        (when (and stamp (or force (not (equal stamp slin/diff-hl-git-stamp))))
          (setq slin/diff-hl-git-stamp stamp)
          (vc-refresh-state)
          (diff-hl-update)))))

  (defun slin/diff-hl-sync-visible-buffers ()
    "Sync diff-hl for all visible local buffers whose Git metadata changed."
    (setq slin/diff-hl-sync-timer nil)
    (let (seen)
      (dolist (win (window-list nil 'no-minibuf))
        (let ((buf (window-buffer win)))
          (unless (memq buf seen)
            (push buf seen)
            (when (buffer-live-p buf)
              (with-current-buffer buf
                (slin/diff-hl-sync-buffer))))))))

  (defun slin/diff-hl-schedule-sync (&rest _)
    "Schedule a debounced diff-hl sync for visible buffers."
    (when (timerp slin/diff-hl-sync-timer)
      (cancel-timer slin/diff-hl-sync-timer))
    (setq slin/diff-hl-sync-timer
          (run-with-idle-timer 0.1 nil #'slin/diff-hl-sync-visible-buffers)))

  (defun slin/diff-hl-on-focus-change ()
    "Sync visible buffers when any Emacs frame regains focus."
    (when (cl-some #'frame-focus-state (frame-list))
      (slin/diff-hl-schedule-sync)))

  (defun slin/diff-hl-refresh-after-revert ()
    "Refresh VC state and diff-hl overlays after a buffer is reverted."
    (when (and buffer-file-name
               (not (file-remote-p buffer-file-name))
               (vc-backend buffer-file-name))
      (setq slin/diff-hl-git-stamp (slin/diff-hl--git-stamp buffer-file-name))
      (vc-refresh-state)
      (when (bound-and-true-p diff-hl-mode)
        (diff-hl-update-once))))

  (add-hook 'diff-hl-mode-on-hook #'slin/diff-hl-init-git-stamp)
  (add-hook 'after-revert-hook #'slin/diff-hl-refresh-after-revert)
  (add-hook 'window-buffer-change-functions #'slin/diff-hl-schedule-sync)
  (add-hook 'window-selection-change-functions #'slin/diff-hl-schedule-sync)
  (add-function :after after-focus-change-function #'slin/diff-hl-on-focus-change)
  (add-hook 'magit-post-refresh-hook #'diff-hl-magit-post-refresh)
  (diff-hl-flydiff-mode 1)
  (diff-hl-margin-mode 1))

;; 光标处同名符号高亮
(use-package symbol-overlay
  :bind
  ("M-i" . symbol-overlay-put)
  ("M-n" . symbol-overlay-jump-next)
  ("M-p" . symbol-overlay-jump-prev))

;; 最近打开的文件记录 (启动时即刻载入，确保文件历史立即可用且不被定时器打断)
(use-package recentf
  :ensure nil
  :custom
  (recentf-auto-cleanup 'never)
  (recentf-max-saved-items 100)
  (recentf-exclude '("/tmp/" "/ssh:" "\\.git/" "/elpa/" "eglot-jdtls-sources"))
  :init
  (recentf-mode 1))

;; 记住上次打开文件时的光标位置 (延迟加载)
(run-with-idle-timer 1 nil #'save-place-mode)

;; 网页内置浏览器与 HTML 渲染优化 (EWW / SHR)
(with-eval-after-load 'shr
  (setq shr-inhibit-images t)                   ; 默认不显示网页图片，大幅提升页面加载速度
  (setq shr-use-colors nil)                     ; 强制使用 Emacs 当前主题配色
  (setq shr-bullet "• "))                       ; 优化无序列表符号

(with-eval-after-load 'eww
  (define-key eww-mode-map (kbd "i") #'eww-toggle-images)
  (with-eval-after-load 'evil
    (evil-define-key 'normal eww-mode-map (kbd "i") #'eww-toggle-images)))

(add-hook 'eww-mode-hook
          (lambda ()
            (setq-local line-spacing 0.25)))   ; EWW 视图专属舒适行间距

(when (and (eq system-type 'gnu/linux)
           (getenv "WSL_DISTRO_NAME"))
  ;; WSLg (Wayland) 统一使用 utf-8 编码及请求类型，彻底解决从 Windows 粘贴到 Emacs 乱码的问题
  (set-clipboard-coding-system 'utf-8)
  (set-selection-coding-system 'utf-8)
  (setq selection-coding-system 'utf-8)
  (setq x-select-request-type '(text/plain\;charset=utf-8 UTF8_STRING text/plain string text))

  ;; 避免划词高亮/Visual 模式实时占用并同步 selection，触发 WSLg 焦点争夺
  (setq select-active-regions nil)
  (setq select-enable-primary nil)
  (setq select-enable-clipboard t)

  ;; 复制使用原生 Wayland 接口 (gui-select-text)，支持完整 Unicode/Emoji
  (setq interprogram-cut-function #'gui-select-text))

;; 绑定快捷键 C-c f 复制当前文件/目录路径
(global-set-key (kbd "C-c f") #'slin/copy-absolute-path)

(provide 'init-base)
;;; init-base.el ends here
