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

(provide 'init-package)
;;; init-package.el ends here
