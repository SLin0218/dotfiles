;;; init-format.el --- Code formatting, diagnostics and folding  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 代码格式化 (Apheleia)、Flymake 语法检查与 hideshow 折叠。

;;; Code:

;; ---------------------------------------------------------------------------
;; 4. 代码格式化 (Apheleia) 与检查机制
;; ---------------------------------------------------------------------------
(defun my/sql-get-dialect ()
  "获取当前 SQL buffer 对应的 dialect（供 sqlfluff 格式化使用）。"
  (let ((backend (and (bound-and-true-p clutch--connection-params)
                      (plist-get clutch--connection-params :backend))))
    (cond
     ((eq backend 'pg) "postgres")
     ((eq backend 'mysql) "mysql")
     ((eq backend 'sqlite) "sqlite")
     ((bound-and-true-p sql-product)
      (pcase sql-product
        ('postgres "postgres")
        ('mysql "mysql")
        ('sqlite "sqlite")
        (_ "mysql")))
     (t "mysql"))))

(use-package apheleia
  :defer t
  :init
  ;; 全局模式定义由 package-quickstart 的 autoload 提前提供，先挂上，
  ;; 等真正第一次保存需要格式化时才加载 apheleia 本体
  (apheleia-global-mode +1)
  :config
  ;; 配置 Python 格式化规则
  (setf (alist-get 'python-base-mode apheleia-mode-alist) '(isort black))
  (setf (alist-get 'python-mode apheleia-mode-alist) '(isort black))
  (setf (alist-get 'python-ts-mode apheleia-mode-alist) '(isort black))
  ;; 配置 Vue SFC 格式化规则 (Prettier)
  (setf (alist-get 'prettier-vue apheleia-formatters)
        '("apheleia-npx" "prettier" "--stdin-filepath" filepath "--parser=vue"))
  (setf (alist-get 'vue-mode apheleia-mode-alist) 'prettier-vue)
  ;; SQL 格式化规则 (sqlfluff，动态适配方言)
  (setf (alist-get 'sqlfluff apheleia-formatters)
        '("sqlfluff" "format" "--dialect" (my/sql-get-dialect) "--disable-progress-bar" "-"))
  (setf (alist-get 'sql-mode apheleia-mode-alist) 'sqlfluff)
  (setf (alist-get 'clutch-mode apheleia-mode-alist) 'sqlfluff)
  (add-hook 'sql-mode-hook #'apheleia-mode)
  (add-hook 'clutch-mode-hook #'apheleia-mode)
  ;; 模板文件 (.tmpl / .tmp) 禁用外部 CLI 格式化工具 (如 stylua)，防止解析 {{ }} 报错
  (add-to-list 'apheleia-inhibit-functions
               (lambda ()
                 (and buffer-file-name
                      (string-match-p "\\.\\(tmp\\|tmpl\\)\\'" buffer-file-name)))))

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
         (or (eglot-server-capable :documentFormattingProvider)
             (eglot-server-capable :documentRangeFormattingProvider)))
    (if (use-region-p)
        (eglot-format (region-beginning) (region-end))
      (eglot-format-buffer)))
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

(provide 'init-format)
;;; init-format.el ends here
