;;; init-keybinding.el --- Evil and custom keybindings configuration  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 自定义 Evil 键位、Leader 前缀快捷键、Avy 快速跳转、Ace-window 等按键控制配置。
;;

;;; Code:

(eval-when-compile (require 'evil nil t))

;; macOS 修饰键定义 (Command -> Meta, Option -> Super)
(when (eq system-type 'darwin)
  (setq mac-command-modifier 'meta
        mac-option-modifier 'super))

;; Vim 模式与 Leader 键设置
(use-package evil
  :custom
  (evil-undo-system 'undo-fu)
  (evil-want-C-u-scroll t)
  :config
  (dolist (mode '(dashboard-mode
                  help-mode
                  buffer-menu-mode
                  package-menu-mode))
    (add-to-list 'evil-emacs-state-modes mode))
  (evil-set-leader '(normal visual) (kbd "SPC") nil)

  ;; File 操作
  (evil-define-key 'normal 'global (kbd "<leader>fr") 'slin/project-recent-file)
  (evil-define-key 'normal 'global (kbd "<leader>fR") 'consult-recent-file)
  (evil-define-key 'normal 'global (kbd "<leader>ff") 'find-file)
  (evil-define-key 'normal 'global (kbd "<leader>fd") 'dired)
  (evil-define-key 'normal 'global (kbd "<leader>fj") 'dired-jump)
  (evil-define-key 'normal 'global (kbd "<leader>fl") 'dired-jump)

  ;; Buffer 操作（默认限定当前 tabspaces 工作区；consult-buffer 内按 o SPC 可看全局）
  (evil-define-key 'normal 'global (kbd "<leader>bb") 'consult-buffer)
  (evil-define-key 'normal 'global (kbd "<leader>bk") 'kill-buffer)
  (evil-define-key 'normal 'global (kbd "<leader>bx") 'kill-current-buffer)
  (evil-define-key 'normal 'global (kbd "<leader>x") 'kill-current-buffer)
  (evil-define-key 'normal 'global (kbd "<leader>bs") 'save-buffer)
  (evil-define-key 'normal 'global (kbd "<leader>cu") 'slin/kill-unmodified-file-buffers)
  (evil-define-key 'normal 'global (kbd "<leader>cc") 'slin/copy-absolute-path)

  ;; IDEA 风格常用编辑/导航习惯（对齐 .ideavimrc）
  ;; 复制绝对路径
  (defun slin/copy-absolute-path ()
    "复制当前文件或目录的绝对路径到系统剪贴板（对齐 IDEA CopyAbsolutePath）。"
    (interactive)
    (let ((path (or (buffer-file-name) default-directory)))
      (if path
          (let ((abs (expand-file-name path)))
            (kill-new abs)
            (message "已复制路径: %s" abs))
        (user-error "当前 Buffer 无对应路径"))))

  ;; 当前文件结构大纲 (FileStructurePopup) 与方法上下跳转 (MethodUp/Down)
  (evil-define-key 'normal 'global (kbd "<leader>nm") 'consult-imenu)
  (evil-define-key 'normal 'global (kbd "<leader>mp") 'beginning-of-defun)
  (evil-define-key 'normal 'global (kbd "<leader>mn") 'end-of-defun)
  ;; 光标处符号上下高亮跳转 (GotoNext/PrevElementUnderCaretUsage)
  (evil-define-key 'normal 'global (kbd "<leader>nn") 'evil-search-word-forward)
  (evil-define-key 'normal 'global (kbd "<leader>np") 'evil-search-word-backward)
  ;; 数据库窗口 (ActivateDatabaseToolWindow -> Clutch)
  (evil-define-key 'normal 'global (kbd "<leader>db") 'clutch-dispatch)
  ;; C-h (帮助前缀) 与 C-l (recenter-top-bottom) 均保留给 Emacs 原生功能
  ;; 左右切分屏使用 SPC w h / SPC w l 或 C-w h / C-w l
  ;; IDEA 原生高频快捷键：Alt+Enter Code Actions / F2 下一个错误 / Ctrl+Shift+F 全局搜索 / Ctrl+/ 注释
  (global-set-key (kbd "M-RET") 'eglot-code-actions)
  (global-set-key (kbd "<f2>") 'flymake-goto-next-error)
  (global-set-key (kbd "S-<f2>") 'flymake-goto-prev-error)
  (global-set-key (kbd "C-S-f") 'consult-ripgrep)
  (global-set-key (kbd "C-S-n") 'project-find-file)
  (evil-define-key '(normal visual) 'global (kbd "C-/") 'evilnc-comment-or-uncomment-lines)

  ;; 撤销历史树可视化 (vundo)
  (evil-define-key 'normal 'global (kbd "<leader>u") 'vundo)

  ;; 搜索操作 (Fuzzy Search) 与 Embark 上下文动作
  ;; 显式覆盖 Evil Normal 下默认占用的 C-. (evil-repeat-pop)，同时提供 SPC . / SPC ; 无冲突入口
  (evil-define-key 'normal 'global (kbd "<leader>sp") 'consult-ripgrep)
  (evil-define-key 'normal 'global (kbd "<leader>ss") 'consult-line)
  (evil-define-key '(normal visual motion) 'global (kbd "C-.") 'embark-act)
  (evil-define-key '(normal visual motion) 'global (kbd "C-;") 'embark-dwim)
  (evil-define-key '(normal visual) 'global (kbd "<leader>.") 'embark-act)
  (evil-define-key '(normal visual) 'global (kbd "<leader>;") 'embark-dwim)

  ;; Avy 快速跳转
  (evil-define-key 'normal 'global (kbd "<leader>kk") 'evil-avy-goto-line-above)
  (evil-define-key 'normal 'global (kbd "<leader>jj") 'evil-avy-goto-line-below)
  (evil-define-key 'normal 'global (kbd "<leader>gg") 'evil-avy-goto-char-2)

  ;; 代码跳转 (Go to definition/implementation/typeDefinition/usages)
  (evil-define-key 'normal 'global (kbd "<leader>gd") 'xref-find-definitions)
  (evil-define-key 'normal 'global (kbd "<leader>gm") 'eglot-find-implementation)
  (evil-define-key 'normal 'global (kbd "<leader>gp") 'eglot-find-declaration)
  (evil-define-key 'normal 'global (kbd "<leader>gu") 'xref-find-references)

  ;; 重构 修改名称与导入组织
  (evil-define-key 'normal 'global (kbd "<leader>rn") 'eglot-rename)
  (evil-define-key 'normal 'global (kbd "<leader>oi") '+java/organize-imports)
  (evil-define-key 'normal 'global (kbd "<leader>oU") '+java/update-project-configuration)
  (evil-define-key 'normal 'global (kbd "<leader>oD") '+java/download-sources)
  ;; 调试 (Dape)
  (evil-define-key 'normal 'global (kbd "<leader>dd") 'dape)
  (evil-define-key 'normal 'global (kbd "<leader>dq") 'dape-quit)
  (evil-define-key 'normal 'global (kbd "<leader>dB") 'dape-breakpoint-toggle)
  (evil-define-key 'normal 'global (kbd "<leader>dc") 'dape-continue)
  (evil-define-key 'normal 'global (kbd "<leader>dn") 'dape-next)
  (evil-define-key 'normal 'global (kbd "<leader>di") 'dape-step-in)
  (evil-define-key 'normal 'global (kbd "<leader>do") 'dape-step-out)
  (evil-define-key 'normal 'global (kbd "<leader>dr") 'dape-restart)
  (evil-define-key 'normal 'global (kbd "<leader>df") 'dape-info)
  (evil-define-key 'normal 'global (kbd "<leader>dg") 'dape-repl)
  (evil-define-key 'normal 'global (kbd "<leader>dh") 'my/dape-java-hot-code-replace)
  (global-set-key (kbd "<f5>") 'dape-continue)
  (global-set-key (kbd "<f9>") 'dape-breakpoint-toggle)
  (global-set-key (kbd "<f10>") 'dape-next)
  (global-set-key (kbd "<f11>") 'dape-step-in)
  (global-set-key (kbd "<f12>") 'dape-step-out)
  ;; Org Agenda 与快速收集 (Capture)
  (evil-define-key 'normal 'global (kbd "<leader>oa") 'org-agenda)
  (evil-define-key 'normal 'global (kbd "<leader>oc") 'org-capture)
  (evil-define-key 'normal 'global (kbd "<leader>oz") 'my/org-agenda-view)
  (evil-define-key 'normal 'global (kbd "<leader>om") 'my/org-agenda-month-view)
  (global-set-key (kbd "C-c c") #'org-capture)

  ;; 内置终端 (Eat，调用 *-other-window 走 pop-to-buffer 以进入底部 popper 抽屉)
  (evil-define-key 'normal 'global (kbd "<leader>ot") 'eat-project-other-window)
  (evil-define-key 'normal 'global (kbd "<leader>oT") 'eat-other-window)

  ;; AI 助手工作流 (gptel：对话 / 菜单 / 选区就地改写 / 发送 / 加入上下文)
  (evil-define-key '(normal visual) 'global (kbd "<leader>ac") 'gptel)
  (evil-define-key '(normal visual) 'global (kbd "<leader>am") 'gptel-menu)
  (evil-define-key '(normal visual) 'global (kbd "<leader>ar") 'gptel-rewrite)
  (evil-define-key '(normal visual) 'global (kbd "<leader>as") 'gptel-send)
  (evil-define-key '(normal visual) 'global (kbd "<leader>aa") 'gptel-add)
  ;; AI 代码审计闭环 (行级批注本 + Zellij Agent Pane 直投)
  (evil-define-key '(normal visual) 'global (kbd "<leader>an") 'slin/ai-review-add-note)
  (evil-define-key 'normal 'global (kbd "<leader>av") 'slin/ai-review-open)
  (evil-define-key 'normal 'global (kbd "<leader>az") 'slin/ai-review-send-to-zellij)
  (evil-define-key 'normal 'global (kbd "<leader>aZ") 'slin/zellij-select-agent-pane)
  (evil-define-key 'normal 'global (kbd "<leader>ay") 'slin/ai-review-copy-all)
  (evil-define-key 'normal 'global (kbd "<leader>ax") 'slin/ai-review-clear)
  ;; 代码格式化与 Quickfix / Code Actions
  (evil-define-key 'normal 'global (kbd "<leader>fm") 'my/format-buffer)
  (evil-define-key 'normal 'global (kbd "<leader>da") 'eglot-code-actions)
  (evil-define-key 'normal 'global (kbd "<leader>ca") 'eglot-code-actions)
  (evil-define-key 'normal 'global (kbd "<leader>cl") 'my/eglot-events-buffer)

  ;; 注释
  (evil-define-key '(normal visual) 'global (kbd "<leader>/") 'evilnc-comment-or-uncomment-lines)

  ;; 窗口 Window 操作
  (evil-define-key 'normal 'global (kbd "<leader>ws") 'evil-window-split)
  (evil-define-key 'normal 'global (kbd "<leader>wv") 'evil-window-vsplit)
  (evil-define-key 'normal 'global (kbd "<leader>wl") 'evil-window-right)
  (evil-define-key 'normal 'global (kbd "<leader>wk") 'evil-window-up)
  (evil-define-key 'normal 'global (kbd "<leader>wj") 'evil-window-down)
  (evil-define-key 'normal 'global (kbd "<leader>wo") 'evil-window-down)
  (evil-define-key 'normal 'global (kbd "<leader>wh") 'evil-window-left)
  (evil-define-key 'normal 'global (kbd "<leader>wq") 'delete-window)
  (evil-define-key 'normal 'global (kbd "<leader>ww") 'delete-other-windows)
  (evil-define-key 'normal 'global (kbd "<leader>wu") 'winner-undo)
  (evil-define-key 'normal 'global (kbd "<leader>wU") 'winner-redo)
  (evil-define-key 'normal 'global (kbd "<leader>wp") 'popper-toggle)
  (evil-define-key 'normal 'global (kbd "<leader>wP") 'popper-cycle)

  ;; 帮助与文档查询 (Evil Leader 快捷入口，与原生 C-h 并存)
  (evil-define-key 'normal 'global (kbd "<leader>hf") 'helpful-callable)
  (evil-define-key 'normal 'global (kbd "<leader>hv") 'helpful-variable)
  (evil-define-key 'normal 'global (kbd "<leader>hk") 'helpful-key)
  (evil-define-key 'normal 'global (kbd "<leader>hh") 'helpful-at-point)
  (evil-define-key 'normal 'global (kbd "<leader>hm") 'describe-mode)
  (evil-define-key 'normal 'global (kbd "<leader>hb") 'embark-bindings)

  ;; 文件标签页 (tab-line) 与目录浏览操作
  (evil-define-key 'normal 'global (kbd "<leader>op") 'project-dired)
  (global-set-key (kbd "C-<tab>") 'tab-line-switch-to-next-tab)
  (global-set-key (kbd "C-S-<tab>") 'tab-line-switch-to-prev-tab)
  (global-set-key (kbd "<C-iso-lefttab>") 'tab-line-switch-to-prev-tab)
  (global-set-key (kbd "C-S-<iso-lefttab>") 'tab-line-switch-to-prev-tab)
  (evil-define-key '(normal insert visual) 'global (kbd "C-<tab>") 'tab-line-switch-to-next-tab)
  (evil-define-key '(normal insert visual) 'global (kbd "C-S-<tab>") 'tab-line-switch-to-prev-tab)
  (evil-define-key '(normal insert visual) 'global (kbd "<C-iso-lefttab>") 'tab-line-switch-to-prev-tab)
  (evil-define-key '(normal insert visual) 'global (kbd "C-S-<iso-lefttab>") 'tab-line-switch-to-prev-tab)
  (evil-define-key 'normal 'global (kbd "<leader>t]") 'tab-line-switch-to-next-tab)
  (evil-define-key 'normal 'global (kbd "<leader>t[") 'tab-line-switch-to-prev-tab)
  (evil-define-key 'normal 'global (kbd "<leader>tc") 'kill-current-buffer)
  (evil-define-key 'normal 'global (kbd "<leader>tq") 'kill-current-buffer)
  (evil-define-key 'normal 'global (kbd "<leader>to") 'slin/kill-other-file-buffers)

  ;; 项目与工作区 (Project.el + Tabspaces 单进程逻辑隔离)
  (evil-define-key 'normal 'global (kbd "<leader>p") project-prefix-map)
  (evil-define-key 'normal 'global (kbd "<leader>pp") 'tabspaces-open-or-create-project-and-workspace)
  (evil-define-key 'normal 'global (kbd "<leader>pP") 'project-switch-project)
  (evil-define-key 'normal 'global (kbd "<leader>pw") 'tabspaces-switch-or-create-workspace)
  (evil-define-key 'normal 'global (kbd "<leader>pq") 'tabspaces-kill-buffers-close-workspace)
  (evil-define-key 'normal 'global (kbd "<leader>p]") 'tab-bar-switch-to-next-tab)
  (evil-define-key 'normal 'global (kbd "<leader>p[") 'tab-bar-switch-to-prev-tab)
  (evil-define-key 'normal 'global (kbd "<leader>pf") 'project-find-file)
  (evil-define-key 'normal 'global (kbd "<leader>pd") 'project-dired)
  (evil-define-key 'normal 'global (kbd "<leader>pb") 'tabspaces-switch-to-buffer)
  (evil-define-key 'normal 'global (kbd "<leader>ps") 'tabspaces-save-session)
  (evil-define-key 'normal 'global (kbd "<leader>pr") 'tabspaces-restore-session)
  ;; Envrc / direnv 项目环境管理 (SPC E i/a/d/r/l)
  (evil-define-key 'normal 'global (kbd "<leader>Ei") 'slin/envrc-init)
  (evil-define-key 'normal 'global (kbd "<leader>Ea") 'envrc-allow)
  (evil-define-key 'normal 'global (kbd "<leader>Ed") 'envrc-deny)
  (evil-define-key 'normal 'global (kbd "<leader>Er") 'envrc-reload)
  (evil-define-key 'normal 'global (kbd "<leader>El") 'envrc-show-log)
  (evil-define-key 'normal 'global (kbd "<leader><tab>") 'tab-bar-switch-to-recent-tab)
  ;; SPC 1~9 按编号直达对应项目工作区
  (dotimes (i 9)
    (let ((n (1+ i)))
      (evil-define-key 'normal 'global (kbd (format "<leader>%d" n))
        (lambda ()
          (interactive)
          (tab-bar-select-tab n)))))

  ;; Daemon 客户端退出：qq 仅关闭当前窗口保持后台常驻，qQ 彻底关闭后台服务
  (evil-define-key 'normal 'global (kbd "<leader>qq") 'delete-frame)
  (evil-define-key 'normal 'global (kbd "<leader>qQ") 'save-buffers-kill-emacs)

  ;; Git diff-hl 跳转
  (evil-define-key 'normal 'global (kbd "<leader>vn") 'diff-hl-next-hunk)
  (evil-define-key 'normal 'global (kbd "<leader>vp") 'diff-hl-previous-hunk)

  ;; Flymake 错误跳转与诊断列表
  (evil-define-key 'normal 'global (kbd "<leader>en") 'flymake-goto-next-error)
  (evil-define-key 'normal 'global (kbd "<leader>ep") 'flymake-goto-prev-error)
  (evil-define-key 'normal 'global (kbd "<leader>ed") 'consult-flymake)
  (evil-define-key 'normal 'global (kbd "<leader>cx") 'consult-flymake)
  (evil-define-key 'normal 'global (kbd "<leader>eb") 'flymake-show-buffer-diagnostics)

  ;; 快捷打开 Dired & Magit
  (evil-define-key 'normal 'global (kbd "<leader>dj") 'dired-jump)
  (evil-define-key 'normal 'global (kbd "<leader>mg") 'magit)
  ;; 快速查看 blame 类似 idea Git Annotate
  (evil-define-key 'normal 'global (kbd "<leader>mb") 'magit-blame-addition)
  ;; 左右分屏代码对比 (类似 IDEA Diff) 与 AST 语义级 Diff (Difftastic)
  (evil-define-key 'normal 'global (kbd "<leader>me") 'my/code-diff-dwim)
  (evil-define-key 'normal 'global (kbd "<leader>mE") 'magit-ediff)
  (evil-define-key 'normal 'global (kbd "<leader>md") 'slin/difftastic-dwim)

  (evil-mode 1))

;; 全局按键重映射 (例如 M-v 粘贴)
(global-set-key (kbd "M-v") 'yank)

;; Evil 集合增强
(use-package evil-collection
  :after evil
  :config
  (evil-collection-init))

;; 快捷键提示 (Emacs 30 内置) 与 Leader 前缀分组命名
(use-package which-key
  :ensure nil
  :hook (after-init . which-key-mode)
  :config
  (which-key-add-key-based-replacements
    "SPC a" "+ai"
    "SPC b" "+buffer"
    "SPC c" "+code"
    "SPC d" "+debug/db"
    "SPC e" "+error"
    "SPC E" "+envrc"
    "SPC f" "+file"
    "SPC g" "+goto"
    "SPC h" "+help"
    "SPC m" "+git/magit"
    "SPC n" "+navigate"
    "SPC o" "+open/org"
    "SPC p" "+project/workspace"
    "SPC q" "+quit"
    "SPC r" "+refactor"
    "SPC s" "+search"
    "SPC t" "+tab"
    "SPC v" "+vcs-hunk"
    "SPC w" "+window"))

;; 连续按键重复模式 (内置 repeat-mode：触发一次切窗/跳错误/winner 后可单键连按)
(use-package repeat
  :ensure nil
  :hook (after-init . repeat-mode)
  :custom
  (repeat-exit-timeout 2))

;; 增强版帮助文档 (显示源码、引用位置与清晰的变量值展示)
(use-package helpful
  :defer t
  :bind (([remap describe-function] . helpful-callable)
         ([remap describe-variable] . helpful-variable)
         ([remap describe-key]      . helpful-key)
         ([remap describe-command]  . helpful-command)
         ([remap describe-symbol]   . helpful-symbol)))

;; Avy 快速跳转
(use-package avy
  :commands (evil-avy-goto-line-above evil-avy-goto-line-below evil-avy-goto-char-2 avy-goto-char avy-goto-char-2))

;; Ace-window 快速切换窗口
(use-package ace-window
  :bind (("C-x o" . ace-window)))

;; Evil 快捷注释 (延迟加载，避免启动时强拉 sgml-mode 产生 0.18s 耗时)
(use-package evil-nerd-commenter
  :commands (evilnc-comment-or-uncomment-lines
             evilnc-comment-or-uncomment-paragraphs
             evilnc-quick-comment-or-uncomment-to-the-line))

;; 多光标同步编辑 (Evil)
(use-package evil-multiedit
  :after evil
  :init
  ;; 禁用底层 iedit 默认抢占 C-;（交由 embark-dwim 使用），多光标通过 evil-multiedit 快捷键 (M-d / M-D / R) 触发
  (setq iedit-toggle-key-default nil)
  :config
  (evil-multiedit-default-keybinds))

;; 包围编辑插件 (对齐 .ideavimrc `set surround`: ysw[ / cs"( / ds" / S)
(use-package evil-surround
  :after evil
  :config
  (global-evil-surround-mode 1))

;; Tree-sitter 语义级文本对象与代码结构跳转 (函数 f / 类 c / 参数 a / 循环 l / 条件 k)
(use-package evil-textobj-tree-sitter
  :after evil
  :config
  ;; 文本对象：支持 dif/daf (函数), vic/dac (类), daa/cia (参数), dil/dal (循环), dik/dak (条件)
  (define-key evil-outer-text-objects-map "f" (evil-textobj-tree-sitter-get-textobj "function.outer"))
  (define-key evil-inner-text-objects-map "f" (evil-textobj-tree-sitter-get-textobj "function.inner"))
  (define-key evil-outer-text-objects-map "c" (evil-textobj-tree-sitter-get-textobj "class.outer"))
  (define-key evil-inner-text-objects-map "c" (evil-textobj-tree-sitter-get-textobj "class.inner"))
  (define-key evil-outer-text-objects-map "a" (evil-textobj-tree-sitter-get-textobj "parameter.outer"))
  (define-key evil-inner-text-objects-map "a" (evil-textobj-tree-sitter-get-textobj "parameter.inner"))
  (define-key evil-outer-text-objects-map "l" (evil-textobj-tree-sitter-get-textobj "loop.outer"))
  (define-key evil-inner-text-objects-map "l" (evil-textobj-tree-sitter-get-textobj "loop.inner"))
  (define-key evil-outer-text-objects-map "k" (evil-textobj-tree-sitter-get-textobj "conditional.outer"))
  (define-key evil-inner-text-objects-map "k" (evil-textobj-tree-sitter-get-textobj "conditional.inner"))

  ;; 语义结构快速跳转：]f/[f 函数, ]c/[c 类, ]a/[a 参数
  (define-key evil-normal-state-map (kbd "]f")
              (lambda () (interactive) (evil-textobj-tree-sitter-goto-textobj "function.outer")))
  (define-key evil-normal-state-map (kbd "[f")
              (lambda () (interactive) (evil-textobj-tree-sitter-goto-textobj "function.outer" t)))
  (define-key evil-normal-state-map (kbd "]F")
              (lambda () (interactive) (evil-textobj-tree-sitter-goto-textobj "function.outer" nil t)))
  (define-key evil-normal-state-map (kbd "[F")
              (lambda () (interactive) (evil-textobj-tree-sitter-goto-textobj "function.outer" t t)))
  (define-key evil-normal-state-map (kbd "]c")
              (lambda () (interactive) (evil-textobj-tree-sitter-goto-textobj "class.outer")))
  (define-key evil-normal-state-map (kbd "[c")
              (lambda () (interactive) (evil-textobj-tree-sitter-goto-textobj "class.outer" t)))
  (define-key evil-normal-state-map (kbd "]a")
              (lambda () (interactive) (evil-textobj-tree-sitter-goto-textobj "parameter.outer")))
  (define-key evil-normal-state-map (kbd "[a")
              (lambda () (interactive) (evil-textobj-tree-sitter-goto-textobj "parameter.outer" t))))

;; 滚动上下文留白（对齐 .ideavimrc scrolloff，兼顾分屏防抖动）
(setq scroll-margin 8
      scroll-conservatively 101)

(provide 'init-keybinding)
;;; init-keybinding.el ends here
