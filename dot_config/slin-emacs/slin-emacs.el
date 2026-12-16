;;; slin-emacs.el --- Main Emacs configuration entry  -*- lexical-binding: t; -*-

;;; Commentary:
;;;
;;; 个人 Emacs 配置主入口：设置系统 PATH 环境变量，按逻辑清晰加载各大分步模块。
;;;

;;; Code:

;; 1. 提升进程输出读取上限，优化 LSP (eglot)
(setq read-process-output-max (* 1024 1024))

;; 2. 备份文件统一存放位置
(setq backup-directory-alist `((".*" . ,(expand-file-name "backups" user-emacs-directory))))

;; 3. 全局 PATH 与 exec-path 设置
(defconst my-paths
  (cond
   ((eq system-type 'darwin)
    '("~/.nix-profile/bin"
      "/etc/profiles/per-user/lin/bin"
      "/run/current-system/sw/bin"
      "/opt/homebrew/bin"
      "/usr/local/bin"
      "~/.local/share/nvim/mason/bin/"
      "~/.local/bin/"
      "/Library/TeX/texbin/"))
   ((eq system-type 'gnu/linux)
    '("~/.nix-profile/bin"
      "/etc/profiles/per-user/lin/bin"
      "/run/current-system/sw/bin"
      "/usr/local/bin"
      "~/.local/share/nvim/mason/bin/"
      "~/.local/bin/"))
   ((eq system-type 'windows-nt)
    '("~/AppData/Local/nvim-data/mason/bin"
      "~/scoop/apps/msys2/current/mingw64/bin"
      "~/.local/bin/"))
   (t nil)))

(when my-paths
  (let ((expanded-paths (mapcar #'expand-file-name my-paths)))
    (setenv "PATH" (concat (string-join expanded-paths path-separator)
                           path-separator
                           (getenv "PATH")))
    (setq exec-path (append expanded-paths exec-path))))

;; 注入 Nix / MSYS2 安装的 librime 路径供编译与动态加载使用 (内置输入法已禁用)
;; (when (bound-and-true-p nix-librime-path)
;;   (let ((sep (if (eq system-type 'windows-nt) ";" ":"))
;;         (bin-dir (expand-file-name "bin" nix-librime-path)))
;;     (when (file-directory-p bin-dir)
;;       (add-to-list 'exec-path bin-dir)
;;       (setenv "PATH" (concat bin-dir path-separator (getenv "PATH"))))
;;     (setenv "LIBRARY_PATH" (concat (expand-file-name "lib" nix-librime-path) sep (getenv "LIBRARY_PATH")))
;;     (setenv "CPATH" (concat (expand-file-name "include" nix-librime-path) (if (getenv "CPATH") (concat sep (getenv "CPATH")) "")))))

;; 基础缩进风格
(setq-default indent-tabs-mode nil)
(setq-default tab-width 4)

;; M-x 命令历史保留
(savehist-mode 1)

;; 4. 核心编辑与交互体系（同步即刻载入，保障编辑器外观与键位立即可用）
;; 必须在任何包激活与安装（如 init-ui 中 treemacs-evil 安装编译时提前 require evil）之前设置，
;; 否则 evil 会按默认值加载 evil-keybindings 并触发 evil-collection 警告
(setq evil-want-integration t
      evil-want-keybinding nil)
(require 'init-package)      ; 包管理器初始化 (use-package / ELPA)
;; 加载本地或 chezmoi GPG 解密生成的敏感私密配置 (如 API Keys)
(let ((secret-file (expand-file-name "init-secret.el" (file-name-directory (or load-file-name buffer-file-name "~/.config/slin-emacs/")))))
  (when (file-exists-p secret-file)
    (load secret-file nil t)))
(require 'init-base)         ; 基础编辑策略 (Session, Undo-fu, Magit, Recentf)
(require 'init-ui)           ; 外观界面美化 (Theme, Font, Modeline, Dimmer, Tab-bar)
;; 禁用 Emacs 内置输入法（使用系统外部输入法）
(setq default-input-method nil)
;; (require 'init-input)        ; 中文输入法 (emacs-rime/Rime) 与按键修饰符

(require 'init-completion)   ; Minibuffer & In-buffer 补全检索 (Vertico, Consult, Corfu, Xref)
(require 'init-keybinding)   ; Evil 框架与全局 Leader 快捷键映射
(require 'init-prog)         ; 编程语言服务 (Eglot, Treesit, Apheleia, Project)

;; 5. 延迟/按需加载应用与扩展模块（大幅削减冷启动耗时）
;; 针对 CLI 直接打开特定类型文件时的即时加载保障
(with-eval-after-load 'org (require 'init-org))
(with-eval-after-load 'dired (require 'init-dired))

;; 注册命令级自动加载 (Autoload)，按需瞬时触发
(autoload 'dape "init-dap" "Dape debugger" t)
(autoload 'clutch "init-database" "Clutch database UI" t)

;; 次要重型模块统一安排在启动后空闲时静默载入（或用户首次对应操作时触发）
(run-with-idle-timer 0.1 nil
  (lambda ()
    (require 'init-dired)
    (require 'init-org)
    (require 'init-dap)
    (require 'init-database)))

;; 6. 加载本地自定义变量文件
(when (and custom-file (file-exists-p custom-file))
  (load custom-file nil :nomessage))

(provide 'slin-emacs)
;;; slin-emacs.el ends here
