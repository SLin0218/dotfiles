;;; init-lang.el --- Tree-sitter and language major modes  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; Tree-sitter 语法解析支持与常见语言 Major Modes。

;;; Code:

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

(declare-function xwidget-webkit-browse-url "xwidget" (url &optional new-session))
(declare-function xwidget-webkit-goto-uri "xwidget" (xwidget url))
(declare-function get-buffer-xwidgets "xwidget" (buffer-or-name))

(defconst slin/markdown-preview-css
  (expand-file-name "markdown-preview.css"
                    (file-name-directory (or load-file-name buffer-file-name
                                             (locate-library "slin-emacs"))))
  "Markdown 预览使用的样式表路径。")

(defvar slin/markdown--preview-file (make-temp-file "markdown-preview-" nil ".html"))
(defvar slin/markdown--preview-buffer nil)
(defvar slin/markdown--preview-source nil)

(defun slin/markdown--render-preview ()
  "用 pandoc 把当前 buffer 渲染成带样式的 HTML 到 `slin/markdown--preview-file'。"
  (let* ((src (buffer-file-name))
         (default-directory (or (and src (file-name-directory src)) default-directory))
         (in (make-temp-file "markdown-src-" nil ".md")))
    (unwind-protect
        (progn
          (let ((coding-system-for-write 'utf-8-unix))
            (write-region (point-min) (point-max) in nil 'silent))
          (with-temp-message "渲染 Markdown 预览..."
            (unless (eq 0 (call-process "pandoc" nil nil nil
                                        "-f" "gfm" "-t" "html5" "-s"
                                        "--embed-resources"
                                        "--mathml"
                                        "--css" slin/markdown-preview-css
                                        "--metadata" (concat "title=" (if src (file-name-nondirectory src) (buffer-name)))
                                        "--resource-path" default-directory
                                        "-o" slin/markdown--preview-file in))
              (user-error "Pandoc 渲染 Markdown 失败"))))
      (delete-file in))))

(defun slin/markdown--preview-refresh ()
  "保存后刷新对应的 Markdown 预览页面。"
  (when (and (eq (current-buffer) slin/markdown--preview-source)
             (buffer-live-p slin/markdown--preview-buffer)
             (get-buffer-window slin/markdown--preview-buffer t))
    (condition-case err
        (progn
          (slin/markdown--render-preview)
          (with-current-buffer slin/markdown--preview-buffer
            (when-let* ((xw (car (get-buffer-xwidgets (current-buffer)))))
              (xwidget-webkit-goto-uri
               xw (format "file://%s?t=%.3f" slin/markdown--preview-file (float-time))))))
      (error (message "Markdown 预览刷新失败: %s" (error-message-string err))))))

(defun slin/markdown-preview-xwidget ()
  "在内置 WebKit (xwidget) 中以 Typora 风格样式预览当前 Markdown。"
  (interactive)
  (require 'xwidget nil t)
  (unless (and (fboundp 'xwidget-webkit-browse-url)
               (featurep 'xwidget-internal))
    (user-error "当前 Emacs 未编译 xwidget 支持"))
  (let ((source (current-buffer)))
    (slin/markdown--render-preview)
    (xwidget-webkit-browse-url
     (format "file://%s?t=%.3f" slin/markdown--preview-file (float-time)))
    (setq slin/markdown--preview-buffer (current-buffer)
          slin/markdown--preview-source source)
    (add-hook 'after-save-hook #'slin/markdown--preview-refresh nil t)))

(defun slin/markdown-preview ()
  "预览当前 Markdown：优先使用 xwidget WebKit，不支持时回退到浏览器。"
  (interactive)
  (if (and (fboundp 'xwidget-webkit-browse-url)
           (featurep 'xwidget-internal))
      (slin/markdown-preview-xwidget)
    (markdown-preview)))

(use-package markdown-mode
  :mode (("README\\.md\\'" . gfm-mode)
         ("\\.md\\'" . gfm-mode)
         ("\\.markdown\\'" . gfm-mode))
  :bind (:map markdown-mode-map
              ("C-c C-c p" . slin/markdown-preview))
  :config
  (require 'xwidget nil t)
  (setq markdown-fontify-code-blocks-natively t
        markdown-command
        (format "pandoc -f gfm -t html5 -s --embed-resources --mathml --css %s"
                (shell-quote-argument slin/markdown-preview-css))))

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

(provide 'init-lang)
;;; init-lang.el ends here
