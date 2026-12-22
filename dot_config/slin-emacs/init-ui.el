;;; init-ui.el --- Fonts, themes and UI appearance configurations  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 字体、主题 (catppuccin)、Doom-modeline 状态栏、Tab-line 标签栏、缩进线 (indent-bars)、
;; 窗口淡化 (dimmer) 以及界面色彩配置。
;;

;;; Code:

(eval-when-compile (require 'evil))

(global-display-line-numbers-mode 1)     ; 行号显示
(global-hl-line-mode 1)                  ; 高亮当前光标行

;; 字体设置
(defvar slin/font-family "Maple Mono NF CN"
  "默认字体族.")

(defvar slin/font-size 12
  "默认字号.")

(defconst sys/wsl-p
  (and (eq system-type 'gnu/linux)
       (getenv "WSL_DISTRO_NAME")))

(cond
 ((eq system-type 'darwin) (setq slin/font-size 16))
 (sys/wsl-p (setq slin/font-size 13))
 ((eq system-type 'windows-nt) (setq slin/font-size 11)))

(defun load-font-setup (&optional frame)
  "根据当前 FRAME 设置统一字体与 CJK 映射，确保中英文 1:2 等宽对齐."
  (let ((target-frame (or frame (selected-frame))))
    (when (display-graphic-p target-frame)
      (with-selected-frame target-frame
        ;; 1. 基础默认面与定宽面统一使用 Maple Mono
        (set-face-attribute 'default target-frame
                            :family slin/font-family
                            :height (* slin/font-size 10))
        (set-face-attribute 'fixed-pitch target-frame
                            :family slin/font-family
                            :height (* slin/font-size 10))

        ;; 2. CJK 字符与脚本映射：置顶优先走 Maple Mono，保证全角字符宽度统一
        (dolist (script '(han kana bopomofo cjk-misc))
          (set-fontset-font t script (font-spec :family slin/font-family) nil 'prepend))

        ;; 3. Windows 环境 Emoji 回退（append 后置，不影响 Maple Mono 自带符号与制表符）
        (when (eq system-type 'windows-nt)
          (setq use-default-font-for-symbols nil)
          (when (member "Segoe UI Emoji" (font-family-list))
            (set-fontset-font t 'emoji (font-spec :family "Segoe UI Emoji") nil 'append)))))))

;; Daemon / emacsclient 多 Frame 兼容：每个新建 GUI Frame 自动应用字体
(add-hook 'after-make-frame-functions #'load-font-setup)
(when (display-graphic-p)
  (load-font-setup))

;; WSL 环境专享：GUI Org 表格像素级自动对齐
;; (use-package valign
;;   :if sys/wsl-p
;;   :hook (org-mode . valign-mode))

;; 基础图标集
(use-package all-the-icons)

;; 状态栏 (挂载至 after-init，确保首屏 Frame 渲染优先，避免阻塞)
(use-package doom-modeline
  :hook (after-init . doom-modeline-mode)
  :config
  (setq doom-modeline-bar-width 0)
  (setq doom-modeline-buffer-file-name-style 'truncate-nil)
  ;; 工作区已由顶部 tab-bar 清晰展示，底部状态栏不再重复显示
  (setq doom-modeline-workspace-name nil)

  (defun slin/setup-modeline-separator ()
    "Add top border separator between buffer and mode-line matching theme in GUI."
    (let* ((sep-color (if (featurep 'catppuccin-theme)
                          (catppuccin-color 'surface0)
                        "#45475a"))
           (box `(:line-width (1 . 1) :color ,sep-color :style flat-button)))
      (set-face-attribute 'mode-line nil :box box)
      (set-face-attribute 'mode-line-inactive nil :box box)))

  (slin/setup-modeline-separator)
  (advice-add 'load-theme :after (lambda (&rest _)
                                   (slin/setup-modeline-separator)
                                   (when (fboundp 'slin/setup-ediff-faces)
                                     (slin/setup-ediff-faces)))))

;; Catppuccin 主题 (Daemon 模式下直接加载，确保 GUI/TTY 客户端均立即生效)
(use-package catppuccin-theme
  :init
  (setq catppuccin-flavor 'mocha)
  :config
  (load-theme 'catppuccin :no-confirm))

;; ---------------------------------------------------------------------------
;; 顶部第一层：项目工作区条 (内置 tab-bar，配合 tabspaces 实现单进程多项目隔离)
;; 视觉层次：最深底色 crust + 紧凑字号 0.92 + 蓝青色胶囊高亮，与下方 mantle/mauve
;; 的 tab-line 文件标签栏在明度、字号、色相与形态上形成清晰两级区分
;; ---------------------------------------------------------------------------
(use-package tab-bar
  :ensure nil
  :custom
  (tab-bar-show 1)                      ; 仅在 >=2 个工作区时显示，单项目自动隐藏
  (tab-bar-auto-width nil)              ; 禁止自动拉伸填满整行右侧
  (tab-bar-new-button-show nil)
  (tab-bar-close-button-show nil)
  (tab-bar-tab-hints nil)               ; 由自定义格式函数输出等宽编号与图标
  (tab-bar-separator " ")
  (tab-bar-format '(slin/tab-bar-format-tabs slin/tab-bar-format-tail))
  :config
  ;; 释放 tab-bar-mode 默认抢占的 C-Tab / C-S-Tab，统一交由 tab-line 切换文件标签
  ;; （项目工作区切换使用 SPC 1~9 / SPC TAB / g t / g T / SPC p w）
  (define-key tab-bar-mode-map (kbd "C-<tab>") nil)
  (define-key tab-bar-mode-map (kbd "C-S-<tab>") nil)
  (define-key tab-bar-mode-map (kbd "C-S-<iso-lefttab>") nil)

  (defun slin/tab-bar-format-tabs ()
    "去掉 `tab-bar-format-tabs' 首个标签前多余的 `sep-1' 空白，使工作区栏严格左对齐边缘。"
    (let ((items (tab-bar-format-tabs)))
      (if (and items (eq (caar items) 'sep-1))
          (cdr items)
        items)))

  (defun slin/tab-bar-format-tail ()
    "用 `tab-bar' 底色收尾，防止 Emacs 把最后一个标签的背景延伸填满到屏幕右边缘。"
    `((slin-tail menu-item ,(propertize " " 'face 'tab-bar) ignore)))

  (defun slin/tab-bar-tab-name-format (tab i)
    "以等宽紧凑胶囊格式渲染项目工作区 Tab：图标 + 编号 + 定宽项目名。"
    (let* ((current-p (eq (car tab) 'current-tab))
           (raw-name (or (alist-get 'name tab) ""))
           (name (if (> (length raw-name) 12)
                     (concat (substring raw-name 0 11) "…")
                   (format "%-12s" raw-name)))
           (icon (if current-p "󰝰" "󰉋"))
           (face (if current-p 'tab-bar-tab 'tab-bar-tab-inactive)))
      (propertize (format " %s %d %s " icon i name) 'face face)))

  (setq tab-bar-tab-name-format-function #'slin/tab-bar-tab-name-format)

  (defun slin/setup-tab-bar-faces ()
    "Catppuccin Mocha 工作区顶栏配色：用 crust 色上下外边框制造与下方 tab-line 的清晰垂直间隙。"
    (when (featurep 'catppuccin-theme)
      (let ((bg-crust    (catppuccin-color 'crust))
            (bg-surface0 (catppuccin-color 'surface0))
            (fg-active   (catppuccin-color 'crust))
            (bg-active   (catppuccin-color 'sapphire))
            (fg-inactive (catppuccin-color 'overlay1)))
        (set-face-attribute 'tab-bar nil
                            :background bg-crust
                            :foreground fg-inactive
                            :height 0.92
                            :box nil)
        ;; 关键：用与底栏同色 (crust) 的 5px 上下边框包裹标签，
        ;; 既保持标签本身紧凑不臃肿，又在上下形成真正的视觉留白间隙
        (set-face-attribute 'tab-bar-tab nil
                            :background bg-active
                            :foreground fg-active
                            :weight 'bold
                            :underline nil
                            :box `(:line-width (1 . 5) :color ,bg-crust :style nil))
        (set-face-attribute 'tab-bar-tab-inactive nil
                            :background bg-surface0
                            :foreground fg-inactive
                            :weight 'normal
                            :underline nil
                            :box `(:line-width (1 . 5) :color ,bg-crust :style nil)))))

  (slin/setup-tab-bar-faces)
  (advice-add 'load-theme :after (lambda (&rest _) (slin/setup-tab-bar-faces))))

;; ---------------------------------------------------------------------------
;; 顶栏文件标签页 (内置 tab-line，自动按当前 tabspaces 工作区过滤，顺序稳定)
;; ---------------------------------------------------------------------------
(use-package tab-line
  :ensure nil
  :hook (after-init . global-tab-line-mode)
  :custom
  (tab-line-new-button-show nil)        ; 不显示 "+" 按钮
  (tab-line-close-button-show t)        ; 显示关闭按钮
  (tab-line-separator " ")              ; 文件标签间留出轻微水平间隙，首标签仍紧贴左边缘
  (tab-line-exclude-modes
   '(treemacs-mode completion-list-mode helpful-mode help-mode
                   messages-buffer-mode special-mode magit-mode magit-status-mode
                   vterm-mode eshell-mode compilation-mode dape-repl-mode
                   clutch-result-mode clutch-record-mode clutch-plan-mode
                   clutch-describe-mode clutch-er-mode))
  :config
  (setq tab-line-close-button
        (propertize " × "
                    'keymap tab-line-tab-close-map
                    'mouse-face 'tab-line-close-highlight
                    'help-echo "Click to close file"))

  (defface slin/tab-line-modified-face
    '((t :weight bold))
    "Face for modified file indicator in tab-line."
    :group 'slin)

  ;; 维护稳定的文件 Tab 打开顺序（切换文件时不乱跳，新打开的文件追加到右侧）
  (defvar slin/tab-line-buffer-order nil
    "Ordered list of opened file buffers for stable IDEA-like tab-line display.")

  (defun slin/tab-line-file-buffer-p (buf)
    "判断 BUF 是否为应显示在文件标签栏中的已打开文件 Buffer。"
    (and (buffer-live-p buf)
         (buffer-file-name buf)
         (not (string-prefix-p " " (buffer-name buf)))))

  (defun slin/tab-line--workspace-buffers ()
    "返回当前工作区范围内的 Buffer 列表（未启用 tabspaces 时回退到全局 buffer-list）。"
    (if (and (bound-and-true-p tabspaces-mode)
             (fboundp 'tabspaces-local-buffer-list))
        (tabspaces-local-buffer-list)
      (buffer-list)))

  (defun slin/tab-line-tabs ()
    "返回当前工作区下按打开顺序排列的文件 Buffer 列表。"
    ;; 清理已关闭的 buffer
    (setq slin/tab-line-buffer-order
          (cl-remove-if-not #'slin/tab-line-file-buffer-p slin/tab-line-buffer-order))
    ;; 将新打开的文件 buffer 追加到末尾
    (dolist (buf (reverse (buffer-list)))
      (when (and (slin/tab-line-file-buffer-p buf)
                 (not (memq buf slin/tab-line-buffer-order)))
        (setq slin/tab-line-buffer-order
              (append slin/tab-line-buffer-order (list buf)))))
    ;; 仅保留当前工作区内的文件 Buffer
    (let* ((ws-bufs (slin/tab-line--workspace-buffers))
           (visible (cl-remove-if-not (lambda (b) (memq b ws-bufs))
                                      slin/tab-line-buffer-order))
           (cur (current-buffer)))
      (cond
       (visible
        (if (and (slin/tab-line-file-buffer-p cur)
                 (not (memq cur visible)))
            (append visible (list cur))
          visible))
       (t (list cur)))))

  (setq tab-line-tabs-function #'slin/tab-line-tabs)

  ;; 点击 Tab 关闭按钮直接关闭该文件 Buffer（与 IDEA 行为一致）
  (defun slin/tab-line-close-tab (event)
    "Close the file buffer corresponding to the clicked tab."
    (interactive "e")
    (let* ((posnp (event-start event))
           (window (posn-window posnp))
           (buffer (get-pos-property 1 'tab (car (posn-string posnp)))))
      (with-selected-window window
        (when (buffer-live-p buffer)
          (kill-buffer buffer)))))
  (define-key tab-line-tab-close-map [tab-line mouse-1] #'slin/tab-line-close-tab)

  ;; 关闭当前工作区内除当前文件外的所有其他文件 Tab
  (defun slin/kill-other-file-buffers ()
    "Close all opened file buffers in current workspace except the current buffer."
    (interactive)
    (let ((cur (current-buffer)))
      (dolist (buf (slin/tab-line--workspace-buffers))
        (when (and (not (eq buf cur))
                   (slin/tab-line-file-buffer-p buf))
          (kill-buffer buf)))))

  ;; 关闭当前工作区内所有未修改的文件 Tab (<leader>cu)
  (defun slin/kill-unmodified-file-buffers ()
    "Close all unmodified opened file buffers in current workspace."
    (interactive)
    (dolist (buf (slin/tab-line--workspace-buffers))
      (when (and (slin/tab-line-file-buffer-p buf)
                 (not (buffer-modified-p buf)))
        (kill-buffer buf))))

  ;; 获取文件图标（优先 nerd-icons，降级 all-the-icons）
  (defun slin/tab-line-buffer-icon (buffer)
    (let ((icon-str
           (cond
            ((and (fboundp 'nerd-icons-icon-for-buffer) (bufferp buffer) (buffer-live-p buffer))
             (with-current-buffer buffer (nerd-icons-icon-for-buffer)))
            ((and (fboundp 'all-the-icons-icon-for-buffer) (bufferp buffer) (buffer-live-p buffer))
             (with-current-buffer buffer (all-the-icons-icon-for-buffer)))
            (t nil))))
      (if (and icon-str (stringp icon-str))
          (concat icon-str " ")
        "")))

  ;; 格式化单个文件 Tab：图标 + 文件名 + 未保存指示点
  (defun slin/tab-line-tab-name (buffer &optional _buffers)
    (let* ((icon (slin/tab-line-buffer-icon buffer))
           (name (buffer-name buffer))
           (modified (and (buffer-file-name buffer) (buffer-modified-p buffer)))
           (mod-str (if modified
                        (propertize " ●" 'face 'slin/tab-line-modified-face)
                      "")))
      (format " %s%s%s " icon name mod-str)))

  (setq tab-line-tab-name-function #'slin/tab-line-tab-name)

  ;; Catppuccin Mocha 色彩美化
  (defun slin/setup-tab-line-faces ()
    "Style tab-line with Catppuccin palette matching IDEA editor tabs."
    (when (featurep 'catppuccin-theme)
      (let* ((bg-base     (catppuccin-color 'base))
             (bg-mantle   (catppuccin-color 'mantle))
             (bg-surface0 (catppuccin-color 'surface0))
             (bg-surface1 (catppuccin-color 'surface1))
             (active-fg   (catppuccin-color 'mauve))
             (inactive-fg (catppuccin-color 'subtext0))
             (modified-fg (catppuccin-color 'yellow))
             (text-fg     (catppuccin-color 'text))
             (box-spec    `(:line-width (1 . 1) :color ,bg-surface0 :style flat-button)))
        (set-face-attribute 'tab-line nil
                            :background bg-mantle
                            :foreground inactive-fg
                            :height 1.05
                            :box nil)
        (set-face-attribute 'tab-line-tab nil
                            :background bg-mantle
                            :foreground inactive-fg
                            :box box-spec)
        (set-face-attribute 'tab-line-tab-current nil
                            :background bg-base
                            :foreground active-fg
                            :weight 'bold
                            :underline (list :color active-fg :style 'line :position t)
                            :box box-spec)
        (set-face-attribute 'tab-line-tab-inactive nil
                            :background bg-mantle
                            :foreground inactive-fg
                            :weight 'normal
                            :box box-spec)
        (set-face-attribute 'tab-line-highlight nil
                            :background bg-surface1
                            :foreground text-fg
                            :box nil)
        (set-face-attribute 'slin/tab-line-modified-face nil
                            :foreground modified-fg
                            :weight 'bold)
        (set-face-attribute 'vertical-border nil
                            :foreground bg-surface0
                            :background bg-base)
        (set-face-attribute 'window-divider nil
                            :foreground bg-surface0)
        (set-face-attribute 'window-divider-first-pixel nil
                            :foreground bg-surface0)
        (set-face-attribute 'window-divider-last-pixel nil
                            :foreground bg-surface0))))

  (slin/setup-tab-line-faces)
  (advice-add 'load-theme :after (lambda (&rest _) (slin/setup-tab-line-faces))))

;; ---------------------------------------------------------------------------
;; IDEA 风格左侧项目文件树 (Treemacs + Evil + Nerd Icons)
;; ---------------------------------------------------------------------------
(use-package treemacs
  :defer t
  :custom
  (treemacs-width 64)
  (treemacs-is-never-other-window t)
  (treemacs-follow-after-init t)
  (treemacs-project-follow-cleanup t)
  (treemacs-indentation 1)
  (treemacs-collapse-dirs 3)
  (treemacs-file-event-delay 2000)
  (treemacs-show-hidden-files t)
  (treemacs-silent-refresh t)
  (treemacs-silent-filewatch t)
  (treemacs-sorting 'alphabetic-asc)
  :init
  ;; 未绑定项目的实例按 PID 隔离持久化文件；绑定项目的实例由 `slin/project-activate' 改用项目会话目录
  (setq treemacs-persist-file
        (expand-file-name (format ".cache/treemacs-persist-%d" (emacs-pid))
                          user-emacs-directory))
  :config
  (treemacs-follow-mode 1)
  (treemacs-project-follow-mode 1)
  (treemacs-filewatch-mode 1)
  (treemacs-fringe-indicator-mode 'always)
  (when (executable-find "git")
    (treemacs-git-mode 'deferred)
    (treemacs-hide-gitignored-files-mode 1))

  ;; 区分“树中光标所在行”(treemacs-hl-line-face) 与“当前编辑区活跃文件”(slin/treemacs-active-file-face)
  (defface slin/treemacs-active-file-face
    '((t :weight bold :extend t))
    "Face highlighting the currently focused editor file in Treemacs."
    :group 'slin)

  (defvar slin/treemacs--last-active-file nil
    "最近一次在编辑区聚焦的文件路径。")

  (defvar-local slin/treemacs--active-file-ov nil
    "Treemacs 中标记当前编辑区活跃文件的持久化 Overlay。")

  (defun slin/setup-treemacs-faces ()
    (when (featurep 'catppuccin-theme)
      (when (facep 'treemacs-hl-line-face)
        (set-face-attribute 'treemacs-hl-line-face nil
                            :background (catppuccin-color 'surface1)
                            :foreground 'unspecified
                            :extend t))
      (set-face-attribute 'slin/treemacs-active-file-face nil
                          :background (catppuccin-color 'surface0)
                          :foreground (catppuccin-color 'sapphire)
                          :weight 'bold
                          :extend t)))
  (slin/setup-treemacs-faces)
  (advice-add 'load-theme :after (lambda (&rest _) (slin/setup-treemacs-faces)))

  (defun slin/treemacs-update-active-file-highlight (&rest _)
    "在 Treemacs 树中用独立颜色持续标记当前编辑区聚焦的文件（光标移开也保持高亮）。"
    (when-let* ((tbuf (and (fboundp 'treemacs-get-local-buffer)
                           (treemacs-get-local-buffer))))
      (when (buffer-live-p tbuf)
        (let* ((sel-win (selected-window))
               (sel-buf (and (window-live-p sel-win) (window-buffer sel-win))))
          (when (and sel-buf
                     (not (eq sel-buf tbuf))
                     (buffer-file-name sel-buf))
            (setq slin/treemacs--last-active-file
                  (if (fboundp 'treemacs-canonical-path)
                      (treemacs-canonical-path (buffer-file-name sel-buf))
                    (expand-file-name (buffer-file-name sel-buf))))))
        (with-current-buffer tbuf
          (when (overlayp slin/treemacs--active-file-ov)
            (delete-overlay slin/treemacs--active-file-ov)
            (setq slin/treemacs--active-file-ov nil))
          (when (and slin/treemacs--last-active-file
                     (fboundp 'treemacs-find-visible-node))
            (when-let* ((btn (ignore-errors
                               (treemacs-find-visible-node slin/treemacs--last-active-file))))
              (save-excursion
                (goto-char btn)
                (let ((ov (make-overlay (line-beginning-position)
                                        (min (point-max) (1+ (line-end-position))))))
                  (overlay-put ov 'face 'slin/treemacs-active-file-face)
                  ;; 低于 hl-line(-50) 仅让位背景，前景蓝色加粗始终清晰可辨
                  (overlay-put ov 'priority -60)
                  (setq slin/treemacs--active-file-ov ov)))))))))

  (add-hook 'window-selection-change-functions #'slin/treemacs-update-active-file-highlight)
  (add-hook 'window-buffer-change-functions #'slin/treemacs-update-active-file-highlight)
  (advice-add 'treemacs--follow :after #'slin/treemacs-update-active-file-highlight)

  ;; 禁止文件树显示行号与长行折行，开启失焦保持高亮与水平截断
  (add-hook 'treemacs-mode-hook
            (lambda ()
              (display-line-numbers-mode -1)
              (when (bound-and-true-p visual-line-mode)
                (visual-line-mode -1))
              (setq-local truncate-lines t
                          truncate-partial-width-windows nil
                          word-wrap nil
                          auto-hscroll-mode nil
                          hl-line-sticky-flag t)
              (hl-line-mode 1)
              (hl-line-highlight)
              (slin/treemacs-update-active-file-highlight))))

(defun slin/treemacs-save-session-state ()
  "保存文件树是否可见到当前项目会话目录。"
  (when-let* ((root (bound-and-true-p slin/current-project-root)))
    (let* ((session-dir (slin/project-session-path root))
           (visible (and (featurep 'treemacs)
                         (fboundp 'treemacs-get-local-window)
                         (treemacs-get-local-window))))
      (with-temp-file (expand-file-name "treemacs-visible" session-dir)
        (insert (if visible "t" "nil"))))))

(defun slin/treemacs-restore-visibility ()
  "上次退出时文件树处于打开状态的话，恢复项目会话后重新显示文件树并保持编辑区焦点。"
  (when-let* ((root (bound-and-true-p slin/current-project-root))
              (file (expand-file-name "treemacs-visible"
                                      (slin/project-session-path root)))
              ((file-exists-p file))
              (visible (ignore-errors
                         (with-temp-buffer
                           (insert-file-contents file)
                           (string-trim (buffer-string))))))
    (when (equal visible "t")
      (require 'treemacs)
      (unless (treemacs-get-local-window)
        (let ((orig-window (selected-window))
              (default-directory root))
          (ignore-errors
            (treemacs-add-and-display-current-project-exclusively))
          (when (window-live-p orig-window)
            (select-window orig-window)))))))

(defun slin/treemacs-focus-editor ()
  "从 Treemacs 树窗口聚焦回最近使用的编辑窗口。"
  (interactive)
  (let* ((treemacs-win (and (fboundp 'treemacs-get-local-window)
                            (treemacs-get-local-window)))
         (target (or (let ((mru (get-mru-window nil nil t)))
                       (and (window-live-p mru) (not (eq mru treemacs-win)) mru))
                     (cl-find-if (lambda (w) (not (eq w treemacs-win)))
                                 (window-list)))))
    (when (window-live-p target)
      (select-window target))))

(defun slin/treemacs-scroll-right ()
  "在 Treemacs 窗口中向右查看溢出内容（Vim l）。"
  (interactive)
  (set-window-hscroll (selected-window) (+ (window-hscroll) 4)))

(defun slin/treemacs-scroll-left ()
  "在 Treemacs 窗口中向左回滚内容（Vim h）。"
  (interactive)
  (set-window-hscroll (selected-window) (max 0 (- (window-hscroll) 4))))

(defun slin/treemacs-scroll-reset ()
  "重置 Treemacs 水平滚动到最左侧（Vim 0）。"
  (interactive)
  (set-window-hscroll (selected-window) 0))

(defun slin/treemacs-toggle ()
  "IDEA 风格 Alt+1：树未开则打开并聚焦；树已开且焦点在编辑区则聚焦到树；焦点已在树中则关闭树。"
  (interactive)
  (require 'treemacs)
  (let ((t-win (and (eq (treemacs-current-visibility) 'visible)
                    (treemacs-get-local-window))))
    (cond
     ;; 1. 焦点已在树窗口中 -> 关闭树
     ((and t-win (eq (selected-window) t-win))
      (delete-window t-win))
     ;; 2. 树已打开但焦点在编辑区 -> 定位当前文件并聚焦到树
     (t-win
      (let ((orig-buf (current-buffer)))
        (when (and (buffer-live-p orig-buf) (buffer-file-name orig-buf))
          (ignore-errors (treemacs-find-file)))
        (when (window-live-p t-win)
          (select-window t-win))
        (when (fboundp 'slin/treemacs-update-active-file-highlight)
          (slin/treemacs-update-active-file-highlight))))
     ;; 3. 树未打开 -> 打开当前项目树、定位当前文件并聚焦到树
     (t
      (let ((orig-buf (current-buffer))
            (default-directory (or (bound-and-true-p slin/current-project-root)
                                   default-directory)))
        (if (project-current nil default-directory)
            (treemacs-add-and-display-current-project-exclusively)
          (treemacs))
        (when (and (buffer-live-p orig-buf) (buffer-file-name orig-buf))
          (with-current-buffer orig-buf
            (ignore-errors (treemacs-find-file))))
        (when-let* ((new-win (treemacs-get-local-window)))
          (select-window new-win))
        (when (fboundp 'slin/treemacs-update-active-file-highlight)
          (slin/treemacs-update-active-file-highlight)))))))

(defun slin/treemacs-preview-node ()
  "NERDTree 风格预览 (go)：在编辑区打开文件但焦点留在 Treemacs 树中。"
  (interactive)
  (let ((t-win (selected-window)))
    (treemacs-visit-node-default)
    (when (window-live-p t-win)
      (select-window t-win))))

(defun slin/treemacs-open-recursively ()
  "NERDTree 风格递归展开目录 (O)。"
  (interactive)
  (let ((current-prefix-arg '(4)))
    (call-interactively #'treemacs-TAB-action)))

(use-package treemacs-evil
  :after (treemacs evil)
  :config
  ;; NERDTree 风格快捷键模拟 + Vim 左右滚动 + ESC 回到编辑区
  (evil-define-key 'treemacs treemacs-mode-map
    ;; 水平滚动与退出聚焦
    (kbd "h")        #'slin/treemacs-scroll-left
    (kbd "l")        #'slin/treemacs-scroll-right
    (kbd "0")        #'slin/treemacs-scroll-reset
    (kbd "<escape>") #'slin/treemacs-focus-editor
    (kbd "M-1")      #'slin/treemacs-toggle
    (kbd "q")        #'slin/treemacs-toggle
    ;; 打开与分屏 (NERDTree: o / go / i / s)
    (kbd "o")        #'treemacs-RET-action
    (kbd "go")       #'slin/treemacs-preview-node
    (kbd "i")        #'treemacs-visit-node-horizontal-split
    (kbd "s")        #'treemacs-visit-node-vertical-split
    ;; 展开、折叠与目录导航 (NERDTree: O / x / X / p / P / J / K / u)
    (kbd "O")        #'slin/treemacs-open-recursively
    (kbd "x")        #'treemacs-collapse-parent-node
    (kbd "X")        #'treemacs-collapse-all-projects
    (kbd "p")        #'treemacs-goto-parent-node
    (kbd "P")        #'beginning-of-buffer
    (kbd "J")        #'treemacs-next-neighbour
    (kbd "K")        #'treemacs-previous-neighbour
    (kbd "u")        #'treemacs-root-up
    ;; 视图刷新、隐藏文件与宽度切换 (NERDTree: r / R / I / A)
    (kbd "r")        #'treemacs-refresh
    (kbd "R")        #'treemacs-refresh
    (kbd "I")        #'treemacs-toggle-show-dotfiles
    (kbd "A")        #'treemacs-extra-wide-toggle
    ;; 文件操作菜单 (NERDTree: m a/A/d/m/c/r)
    (kbd "m a")      #'treemacs-create-file
    (kbd "m A")      #'treemacs-create-dir
    (kbd "m d")      #'treemacs-delete-file
    (kbd "m m")      #'treemacs-move-file
    (kbd "m c")      #'treemacs-copy-file
    (kbd "m r")      #'treemacs-rename-file))

(use-package treemacs-nerd-icons
  :after (treemacs nerd-icons)
  :config
  (treemacs-load-theme "nerd-icons"))

;; 层级缩进线
(use-package indent-bars
  :custom
  (indent-bars-no-descend-lists t)
  (indent-bars-treesit-support t)
  (indent-bars-treesit-ignore-blank-lines-types '("module"))
  (indent-bars-treesit-scope '((python function_definition class_definition for_statement
	                                   if_statement with_statement while_statement)))
  :hook ((python-base-mode yaml-mode) . indent-bars-mode)
  :config
  (setq indent-bars-color '(highlight :face-bg t :blend 0.3)
        indent-bars-pattern " . . . . ."
        indent-bars-width-frac 0.25
        indent-bars-pad-frac 0.1))

;; 颜色高亮模式
(use-package colorful-mode
  :custom
  (colorful-use-prefix t)
  (colorful-only-strings 'only-prog)
  (css-fontify-colors nil)
  :hook ((css-mode html-mode emacs-lisp-mode) . colorful-mode)
  :config
  (add-to-list 'global-colorful-modes 'helpful-mode))

;; 非活动窗口淡化 (挂载至 after-init)
(use-package dimmer
  :custom
  (dimmer-fraction 0.4)
  :hook (after-init . dimmer-mode)
  :config
  ;; 修复使用 tab-line-switch-to-next-tab (C-<tab>) 等通过 with-selected-window
  ;; 切换 buffer 时，post-command-hook 阶段 (current-buffer) 仍指向旧 buffer，
  ;; 导致 dimmer-process-all 误将新聚焦的 (window-buffer) 淡化的问题。
  (defun slin/dimmer-process-all-in-selected-window (orig-fn &rest args)
    (if-let* ((buf (window-buffer (selected-window))))
        (with-current-buffer buf
          (apply orig-fn args))
      (apply orig-fn args)))
  (advice-add 'dimmer-process-all :around #'slin/dimmer-process-all-in-selected-window))


(provide 'init-ui)
;;; init-ui.el ends here
