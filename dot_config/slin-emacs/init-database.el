;;; init-database.el --- Database clients and SQL editing  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 数据库开发支持：
;; 1. Clutch 数据库连接配置。
;; 2. SQL 模式与交互式查询。
;; 3. Clutch 现代化交互式数据库客户端。
;;

;;; Code:

(eval-when-compile (require 'evil nil t))

(setq clutch-connection-alist
      '(("pg-dev-rx-plm"  . (:backend pg    :profile-entry "pg/dev/rx-plm"))
        ("pg-prod-txled"  . (:backend pg    :profile-entry "pg/prod/txled"))
        ("tw-dev-yg"      . (:backend mysql :profile-entry "mysql/dev/tw-yg"))
        ("tw-prod"        . (:backend mysql :profile-entry "mysql/prod/tw"))
        ("fawa-dev-ssh"   . (:backend mysql :profile-entry "mysql/dev/fwh-ssh"))
        ("fawa-dev-local" . (:backend mysql :profile-entry "mysql/dev/fwh-local"))
        ("redis-dev"      . (:backend redis :profile-entry "redis/dev"))))

;; SQL 编辑模式
(use-package sql
  :defer t
  :bind (:map sql-mode-map
              ("C-c C-c" . sql-send-paragraph)
              ("C-c C-r" . sql-send-region)
              ("C-c C-s" . sql-show-sqli-buffer))
  :config
  (add-hook 'sql-interactive-mode-hook
            (lambda ()
              (toggle-truncate-lines t)
              (setq-local show-trailing-whitespace nil)))
  (setq sql-mysql-options '("--skip-ssl")))

(use-package sql-indent
  :hook (sql-mode . sql-indent-enable))

;; SQL / Clutch Evil 格式化快捷键
(with-eval-after-load 'evil
  (with-eval-after-load 'sql
    (evil-define-key 'normal sql-mode-map
      (kbd "<leader>fm") #'apheleia-format-buffer))
  (with-eval-after-load 'clutch
    (evil-define-key 'normal clutch-mode-map
      (kbd "<leader>fm") #'apheleia-format-buffer)))

;; Clutch 现代化交互式数据库客户端
(use-package mysql :ensure t :defer t)
(use-package pgsql :ensure t :defer t)
(use-package redis :vc (:url "https://github.com/LuciusChen/redis.el") :defer t)
(use-package clutch
  :ensure t
  :defer t
  :config
  (evil-define-key 'normal clutch-result-mode-map
    (kbd "f")         #'clutch-result-fullscreen-toggle
    (kbd "c")         #'clutch-result-view-value
    (kbd "N")         #'clutch-result-next-page
    (kbd "P")         #'clutch-result-prev-page
    (kbd "C")         #'clutch-result-goto-column
    (kbd "===")       #'clutch-result-widen-column
    (kbd "-")         #'clutch-result-narrow-column
    (kbd "<left>")    #'clutch-result-scroll-left
    (kbd "<right>")   #'clutch-result-scroll-right
    (kbd "<tab>")     #'clutch-result-next-cell
    (kbd "<backtab>") #'clutch-result-prev-cell)
  (add-hook 'clutch-result-mode-hook (lambda () (display-line-numbers-mode -1)))
  (add-hook 'clutch-record-mode-hook (lambda () (display-line-numbers-mode -1)))
  (add-hook 'clutch-describe-mode-hook (lambda () (display-line-numbers-mode -1))))

(provide 'init-database)
;;; init-database.el ends here
