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

;; 基础缩进风格
(setq-default indent-tabs-mode nil)
(setq-default tab-width 4)

;; 平台检测：WSL 环境判定（兼容 systemd user daemon 等缺少 WSL_DISTRO_NAME 的场景）
(defconst sys/wsl-p
  (and (eq system-type 'gnu/linux)
       (or (getenv "WSL_DISTRO_NAME")
           (and (boundp 'operating-system-release)
                (stringp operating-system-release)
                (string-match-p "WSL\\|microsoft" operating-system-release))
           (file-exists-p "/proc/sys/fs/binfmt_misc/WSLInterop"))
       t)
  "Non-nil when running inside WSL (including systemd daemon).")

;; M-x 命令历史保留
(savehist-mode 1)

;; 4. 核心编辑与交互体系（同步即刻载入，保障编辑器外观与键位立即可用）
;; 必须在任何包激活与安装之前设置，避免 evil 按默认值加载 evil-keybindings 触发 evil-collection 警告
(setq evil-want-integration t
      evil-want-keybinding nil)
(require 'init-package)      ; 包管理器初始化 (use-package / ELPA)
;; 加载本地或 chezmoi GPG 解密生成的敏感私密配置 (如 API Keys)
(let ((secret-file (expand-file-name "init-secret.el" (file-name-directory (or load-file-name buffer-file-name "~/.config/slin-emacs/")))))
  (when (file-exists-p secret-file)
    (load secret-file nil t)))
(require 'init-base)         ; 基础编辑策略 (Session, Undo-fu, Magit, Recentf)
(require 'init-ui)           ; 外观界面美化 (Theme, Font, Modeline, Dimmer, Tab-line)
;; 禁用 Emacs 内置输入法（使用系统外部输入法）
(setq default-input-method nil)

(require 'init-completion)   ; Minibuffer & In-buffer 补全检索 (Vertico, Consult, Corfu, Xref)
(require 'init-keybinding)   ; Evil 框架与全局 Leader 快捷键映射
(require 'init-project)      ; 项目管理、单进程后台常驻与工作区隔离
(require 'init-lang)         ; Tree-sitter 与常见语言 Major Modes
(require 'init-lsp)          ; LSP 客户端 Eglot 与服务端映射
(require 'init-java)         ; Java (java-analyzer) 集成
(require 'init-format)       ; 代码格式化、检查与折叠
(require 'init-ai-review)    ; AI 代码审计闭环 (Difftastic + Zellij 批注直投)

;; 5. 延迟/按需加载应用与扩展模块（按实际打开的模式/命令触发）
(with-eval-after-load 'org (require 'init-org))
(with-eval-after-load 'dired (require 'init-dired))
(with-eval-after-load 'sql (require 'init-database))
(with-eval-after-load 'clutch (require 'init-database))
(with-eval-after-load 'dape (require 'init-dap))

(autoload 'my/org-agenda-view "init-org" "Org agenda view" t)
(autoload 'my/org-agenda-month-view "init-org" "Org agenda month view" t)
(with-eval-after-load 'org-capture (require 'init-org))

;; 6. 加载本地自定义变量文件
(when (and custom-file (file-exists-p custom-file))
  (load custom-file nil :nomessage))

;; 7. 配置字节编译（仿 Doom build，首次部署或修改配置后执行可加速启动）
(defun slin/byte-compile-config ()
  "Byte-compile all slin-emacs config files except init-secret.el."
  (interactive)
  ;; 确保编译期已加载 evil，避免 evil-define-key 宏未被展开而编成普通函数调用
  (when (and (not (featurep 'evil)) (fboundp 'package-activate-all))
    (package-activate-all))
  (require 'evil)
  (let* ((dir (file-name-directory (or (locate-library "slin-emacs")
                                       (expand-file-name "slin-emacs" user-emacs-directory))))
         (files (directory-files dir t "\\.el$" t))
         (count 0))
    (dolist (file files)
      (unless (string= (file-name-nondirectory file) "init-secret.el")
        (byte-compile-file file)
        (setq count (1+ count))))
    (message "slin-emacs: byte-compiled %d files in %s" count dir)))

(provide 'slin-emacs)
;;; slin-emacs.el ends here
