;;; init-package.el --- Package manager configuration  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 包管理器初始化，配置 ELPA/NonGNU/MELPA 镜像源，确保 use-package 宏立即可用。
;;

;;; Code:

;; 仅预先声明镜像配置；package.el 本身延迟到需要安装/升级包时再加载。
;; 启动阶段不 (require 'package)，否则会加载 browse-url 并在含 Windows 挂载点的
;; PATH 上反复扫描可执行文件，单这一项就可能耗时约 1 秒。
(setq package-archives
      '(("gnu"    . "https://elpa.gnu.org/packages/")
        ("nongnu" . "https://elpa.nongnu.org/nongnu/")
        ("melpa"  . "https://melpa.org/packages/")))

;; 配合 early-init.el 中的 package-enable-at-startup nil / package-quickstart t：
;; 优先直接加载预生成并编译的 package-quickstart.elc（可在包变更后通过
;; M-x package-quickstart-refresh 重新生成）；缓存缺失时自动回退到完整激活流程。
(package-activate-all)

;; Emacs 29+ 已经原生内置 use-package，无需再通过 ELPA 动态检测与网络安装
(eval-when-compile
  (require 'use-package))

(setq use-package-always-ensure t)

;; 默认的 use-package-ensure-elpa 会在每次展开 :ensure 时 (require 'package)，
;; 即使包已由 package-quickstart 激活，也会把完整 package.el/browse-url 拉入启动流程。
;; 这里先做不加载 package.el 的快速存在性检查，只有包确实缺失时才回退到 ELPA 安装。
(defun slin/use-package-ensure (name args state &optional no-refresh)
  (let (missing)
    (dolist (ensure args)
      (let ((pkg (cond ((eq ensure t) (use-package-as-symbol name))
                       ((consp ensure) (car ensure))
                       (t ensure))))
        (when (and pkg
                   (not (memq pkg (bound-and-true-p package-activated-list)))
                   (not (and (boundp 'package--builtin-versions)
                             (assq pkg package--builtin-versions)))
                   (not (locate-library (symbol-name pkg))))
          (push pkg missing))))
    (when missing
      (unless (fboundp 'use-package-ensure-elpa)
        (require 'use-package-ensure))
      (use-package-ensure-elpa name args state no-refresh))))

(setq use-package-ensure-function #'slin/use-package-ensure)

;; ---------------------------------------------------------------------------
;; 声明式包清单同步、版本快照 (lockfile) 与安全引导工具
;; ---------------------------------------------------------------------------
(defun slin/declared-packages ()
  "扫描 `slin-emacs' 目录下的所有 `use-package' 声明，返回非内置的第三方包符号列表。"
  (require 'cl-lib)
  (let* ((dir (file-name-directory (or (locate-library "slin-emacs")
                                       (expand-file-name "~/.config/slin-emacs/slin-emacs.el"))))
         (files (directory-files dir t "\\.el\\'" t))
         pkgs)
    (dolist (file files)
      (unless (string= (file-name-nondirectory file) "init-secret.el")
        (with-temp-buffer
          (insert-file-contents file)
          (goto-char (point-min))
          (while (re-search-forward "^[ \t]*(use-package[ \t\n]+\\([a-zA-Z0-9_-]+\\)" nil t)
            (let* ((pkg (intern (match-string 1)))
                   (form-start (save-excursion (goto-char (match-beginning 0)) (skip-chars-forward " \t") (point)))
                   (form-end (ignore-errors (scan-sexps form-start 1)))
                   (form-text (and form-end (buffer-substring-no-properties form-start form-end))))
              ;; 排除 :ensure nil 的内置包与本地模块
              (unless (and form-text (string-match-p ":ensure[ \t\n]+nil\\b" form-text))
                (push pkg pkgs)))))))
    (sort (cl-delete-duplicates pkgs) #'string<)))

(defun slin/package-sync-selected ()
  "将配置中显式声明的所有第三方包同步到 `package-selected-packages'，防止 `package-autoremove' 误删。"
  (interactive)
  (require 'package)
  (let ((declared (slin/declared-packages)))
    (customize-save-variable 'package-selected-packages declared)
    (message "slin-emacs: 已同步 %d 个声明包到 package-selected-packages" (length declared))
    declared))

(defun slin/package-export-lockfile (&optional file)
  "将当前 `elpa/' 中全部已安装包的版本与 commit 信息导出为快照文件 (默认 ~/.config/emacs/package-lock.el)。"
  (interactive)
  (require 'package)
  (unless package--initialized
    (package-initialize))
  (let* ((lockfile (or file (expand-file-name "package-lock.el" user-emacs-directory)))
         (entries
          (sort
           (mapcar
            (lambda (entry)
              (let* ((name (car entry))
                     (desc (cadr entry))
                     (ver (package-desc-version desc))
                     (extras (package-desc-extras desc))
                     (commit (alist-get :commit extras))
                     (archive (package-desc-archive desc)))
                (list name
                      :version (and ver (package-version-join ver))
                      :archive archive
                      :commit commit)))
            package-alist)
           (lambda (a b) (string< (symbol-name (car a)) (symbol-name (car b)))))))
    (with-temp-file lockfile
      (insert ";;; package-lock.el --- Snapshot of installed Emacs packages  -*- lexical-binding: t; -*-\n")
      (insert (format ";; Generated: %s | Emacs %s | Total: %d\n\n"
                      (format-time-string "%Y-%m-%d %H:%M:%S")
                      emacs-version
                      (length entries)))
      (let ((print-length nil)
            (print-level nil))
        (pp entries (current-buffer))))
    (message "slin-emacs: 已导出 %d 个包快照至 %s" (length entries) lockfile)
    lockfile))

(defun slin/package-bootstrap ()
  "一键补齐配置中声明的所有缺失包、同步 `package-selected-packages'、刷新 quickstart 并导出版本快照。"
  (interactive)
  (require 'package)
  (unless package--initialized
    (package-initialize))
  (package-refresh-contents)
  ;; 安装期间临时清空 prog-mode/emacs-lisp-mode 钩子，防止 loaddefs 生成阶段触发未安装插件报错
  (let ((prog-mode-hook nil)
        (emacs-lisp-mode-hook nil)
        (declared (slin/declared-packages))
        (installed 0))
    (dolist (pkg declared)
      (unless (package-installed-p pkg)
        (cond
         ((eq pkg 'redis)
          (package-vc-install '(redis :url "https://github.com/LuciusChen/redis.el")))
         (t
          (package-install pkg)))
        (setq installed (1+ installed))))
    (slin/package-sync-selected)
    (package-quickstart-refresh)
    (slin/package-export-lockfile)
    (when (fboundp 'slin/byte-compile-config)
      (slin/byte-compile-config))
    (message "slin-emacs: bootstrap 完成（新安装 %d 个包，总声明 %d 个）"
             installed (length declared))))

(provide 'init-package)
;;; init-package.el ends here
