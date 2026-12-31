;;; init-ui.el --- Fonts, themes and UI appearance configurations  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 字体、主题 (catppuccin)、Doom-modeline 状态栏、Tab-line 标签栏、缩进线 (indent-bars)、
;; 窗口淡化 (dimmer) 以及界面色彩配置。
;;

;;; Code:

(eval-when-compile (require 'evil nil t))
(defvar sys/wsl-p)

(global-display-line-numbers-mode 1)     ; 行号显示
(global-hl-line-mode 1)                  ; 高亮当前光标行

;; 字体设置
(defvar slin/font-family "Maple Mono NF CN"
  "默认字体族.")

(defvar slin/font-size 12
  "默认字号.")

(cond
 ((eq system-type 'darwin) (setq slin/font-size 16))
 (sys/wsl-p (setq slin/font-size 18))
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

;; 统一图标集 (nerd-icons，按需加载替代旧版 all-the-icons)
(use-package nerd-icons
  :defer t)

;; 状态栏 (挂载至 after-init，确保首屏 Frame 渲染优先，避免阻塞)
(use-package doom-modeline
  :hook (after-init . doom-modeline-mode)
  :config
  (setq doom-modeline-bar-width 0)
  (setq doom-modeline-buffer-file-name-style 'auto)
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
   '(completion-list-mode helpful-mode help-mode
                          messages-buffer-mode special-mode magit-mode magit-status-mode
                          vterm-mode eat-mode eshell-mode compilation-mode dape-repl-mode
                          grep-mode occur-mode flymake-diagnostics-buffer-mode embark-collect-mode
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

;; ---------------------------------------------------------------------------
;; 窗口布局历史与底部弹窗抽屉治理 (Winner + Popper)
;; ---------------------------------------------------------------------------
;; 内置窗口布局撤销/重做 (C-c <left>/<right> 或 <leader>wu / <leader>wU)
(use-package winner
  :ensure nil
  :hook (after-init . winner-mode))

;; 统一收编临时辅助窗口（Help/Compilation/Flymake/Grep/Occur/Messages），
;; 避免随机切分主编辑区，且不干扰左侧 Treemacs 与底部 Dape 调试面板
(use-package popper
  :hook (after-init . popper-mode)
  :bind (("C-`"   . popper-toggle)
         ("M-`"   . popper-cycle)
         ("C-M-`" . popper-toggle-type))
  :custom
  (popper-window-height 0.30)
  (popper-echo-lines 1)
  (popper-echo-dispatch-actions t)
  (popper-mode-line
   '(:eval (propertize " 󱂬 POP " 'face 'slin/popper-mode-line-face)))
  (popper-reference-buffers
   '("\\*Messages\\*"
     "Output\\*$"
     "\\*Async Shell Command\\*"
     "^\\*Warnings\\*$"
     "^\\*Backtrace\\*$"
     "^\\*Compile-Log\\*$"
     "^\\*envrc\\*$"
     "^\\*ai-review.*\\*$"
     help-mode
     helpful-mode
     compilation-mode
     flymake-diagnostics-buffer-mode
     grep-mode
     occur-mode
     embark-collect-mode
     eat-mode))
  :config
  (defface slin/popper-mode-line-face
    '((t :weight bold))
    "Catppuccin styled POP badge in popup window mode-line."
    :group 'slin)

  (defun slin/setup-popper-faces ()
    "Catppuccin Mocha 配色美化 Popper 底部选项条与窗口 POP 徽章。"
    (when (featurep 'catppuccin-theme)
      (let ((crust    (catppuccin-color 'crust))
            (surface0 (catppuccin-color 'surface0))
            (surface1 (catppuccin-color 'surface1))
            (subtext0 (catppuccin-color 'subtext0))
            (peach    (catppuccin-color 'peach))
            (sapphire (catppuccin-color 'sapphire)))
        (set-face-attribute 'slin/popper-mode-line-face nil
                            :background surface1
                            :foreground peach
                            :weight 'bold)
        (when (facep 'popper-echo-area)
          (set-face-attribute 'popper-echo-area nil
                              :background peach
                              :foreground crust
                              :inverse-video nil
                              :weight 'bold))
        (when (facep 'popper-echo-area-buried)
          (set-face-attribute 'popper-echo-area-buried nil
                              :background surface0
                              :foreground subtext0
                              :weight 'normal))
        (when (facep 'popper-echo-dispatch-hint)
          (set-face-attribute 'popper-echo-dispatch-hint nil
                              :background surface0
                              :foreground sapphire
                              :weight 'bold)))))

  (defun slin/popper--format-name (buf-name)
    "清理弹窗 Buffer 名称两端的星号并配上语义 Nerd Font 图标。"
    (let* ((clean (string-trim buf-name "\\*+" "\\*+"))
           (lower (downcase clean))
           (icon (cond
                  ((string-match-p "eat\\|term\\|shell" lower) "")
                  ((string-match-p "help\\|helpful" lower)     "󰋖")
                  ((string-match-p "flymake\\|warn\\|backtrace" lower) "")
                  ((string-match-p "grep\\|occur\\|embark" lower) "󰍉")
                  ((string-match-p "compil" lower)             "󰣪")
                  ((string-match-p "message" lower)            "󰍩")
                  ((string-match-p "ai-review" lower)          "󰍡")
                  (t                                           "󱂬"))))
      (format "%s %s" icon clean)))

  (defun slin/popper-echo-pretty ()
    "以 Catppuccin 胶囊样式在 Echo Area 展示 Popper 弹出选项条。"
    (pcase-let*
        ((message-log-max nil)
         (`(,grp-symb . ,buried-bufs) (popper-echo--popup-info))
         (buried-names (mapcar #'buffer-name buried-bufs))
         (open-name (buffer-name))
         (dispatch-keys (append (cdr popper-echo-dispatch-keys)
                                (make-list (max 0 (- (length buried-names)
                                                     (1- (length popper-echo-dispatch-keys))))
                                           nil)))
         (header (propertize
                  (if grp-symb
                      (format " 󱂬 %s " (truncate-string-to-width (format "%s" grp-symb) 16 nil nil t))
                    " 󱂬 Popups ")
                  'face 'slin/popper-mode-line-face))
         (active-pill (propertize (format " %s " (slin/popper--format-name open-name))
                                  'face 'popper-echo-area))
         (buried-pills
          (cl-mapcar
           (lambda (key name)
             (let ((key-str (cond ((characterp key) (char-to-string key))
                                  ((stringp key) key)
                                  (t nil))))
               (concat
                (if key-str
                    (propertize (format " %s " key-str) 'face 'popper-echo-dispatch-hint)
                  "")
                (propertize (format "%s " (slin/popper--format-name name))
                            'face 'popper-echo-area-buried))))
           dispatch-keys buried-names))
         (line (mapconcat #'identity (cons header (cons active-pill buried-pills)) " ")))
      (message "%s" line)
      (popper-echo--activate-keymap (cons open-name buried-names) #'slin/popper-echo-pretty)))

  (popper-echo-mode 1)
  (slin/setup-popper-faces)
  (advice-add 'popper-echo :override #'slin/popper-echo-pretty)
  (advice-add 'load-theme :after (lambda (&rest _) (slin/setup-popper-faces))))


(provide 'init-ui)
;;; init-ui.el ends here
