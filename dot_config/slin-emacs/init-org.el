;;; init-org.el --- Org-mode, GTD, and knowledge base configurations  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; Org-mode 核心设置、Org-agenda、Org-roam 双链笔记以及 LaTeX/PDF/Pandoc 导出配置。
;;

;;; Code:

(eval-when-compile (require 'evil nil t))

(defun my/current-month-agenda-files ()
  "获取当前活动的 Agenda 文件列表：
包含通用任务文件以及 logs/ 下当前月份 (YYYY-MM.org) 文件，
自动排除历史归档月份日志，避免历史日志跨月干扰。"
  (let* ((agenda-dir (expand-file-name "~/org/agenda/"))
         (cur-month (format-time-string "%Y-%m"))
         (all-files (when (file-directory-p agenda-dir)
                      (directory-files-recursively agenda-dir "\\.org\\'"))))
    (seq-filter
     (lambda (file)
       (let ((name (file-name-nondirectory file)))
         (if (string-match-p "^[0-9]\\{4\\}-[0-9]\\{2\\}\\.org$" name)
             (string-prefix-p cur-month name)
           t)))
     all-files)))

(setq org-agenda-files (my/current-month-agenda-files))
;; 禁用默认加载的第三方链接子模块，提升启动与首次加载速度
(setq org-modules nil)

;; 切换当前行/光标处图片的内联预览
(defun my/org-toggle-inline-image-at-point ()
  "Toggle inline image display for the image link on the current line."
  (let ((beg (line-beginning-position))
        (end (line-end-position)))
    (if (or (get-char-property (point) 'org-image-overlay)
            (get-char-property beg 'org-image-overlay))
        (org-remove-inline-images beg end)
      (org-display-inline-images t t beg end))))

;; 智能回车 (RET)：按链接类型分别处理 (跳转 Org / 图片预览 / 浏览器打开 URL)
(defun my/org-dwim-at-point ()
  "Smart RET in Org-mode:
- On an Org file link: jump to the corresponding Org file in current window.
- On an image link: toggle inline image preview.
- On a URL link: open in web browser.
- Otherwise: execute default RET behavior."
  (interactive)
  (let* ((context (org-element-context))
         (type (org-element-type context))
         (link (cond
                ((eq type 'link) context)
                (t (org-element-lineage context '(link) t)))))
    (if link
        (let* ((link-type (org-element-property :type link))
               (path (or (org-element-property :path link) ""))
               (raw-link (or (org-element-property :raw-link link) ""))
               (clean-path (car (split-string path "::"))))
          (cond
           ;; 1. 图片链接 -> 开启/关闭内联预览
           ((or (and (stringp clean-path)
                     (not (string-empty-p clean-path))
                     (fboundp 'image-type-from-file-name)
                     (image-type-from-file-name clean-path))
                (string-match-p "\\.\\(png\\|jpg\\|jpeg\\|gif\\|svg\\|webp\\|bmp\\)$" (downcase raw-link)))
            (my/org-toggle-inline-image-at-point))

           ;; 2. URL 链接 -> 使用默认浏览器打开
           ((or (member link-type '("http" "https" "ftp" "mailto"))
                (string-match-p "^https?://" raw-link))
            (browse-url raw-link))

           ;; 3. Org 文件链接 / 双链 -> 跳转至 Org 文件 (当前窗口打开)
           ((or (and (equal link-type "file")
                     (string-match-p "\\.org$" (downcase clean-path)))
                (member link-type '("id" "denote" "custom-id")))
            (org-open-at-point))

           ;; 4. 其他普通文件/链接 -> 默认调用 org-open-at-point
           (t (org-open-at-point))))
      ;; 非链接位置 -> 命令模式 (Normal State) 下不换行仅向下移动光标；编辑模式下正常换行
      (cond
       ((and (bound-and-true-p evil-state)
             (eq evil-state 'normal))
        (if (fboundp 'evil-next-line)
            (evil-next-line)
          (forward-line 1)))
       (t
        (call-interactively (or (command-remapping 'org-return)
                                #'org-return)))))))

;; 在顶层挂载 org-mode-hook 钩子 (确保在打开 Org 文件前已被注册)
(add-hook 'org-mode-hook
          (lambda ()
            (setq-local line-spacing 0.25)
            (local-set-key (kbd "RET") #'my/org-dwim-at-point)
            (local-set-key (kbd "<return>") #'my/org-dwim-at-point)
            (when (bound-and-true-p evil-mode)
              (evil-local-set-key 'normal (kbd "RET") #'my/org-dwim-at-point)
              (evil-local-set-key 'normal (kbd "<return>") #'my/org-dwim-at-point)
              ;; 在 Evil Normal 模式下将 TAB 绑定至 org-cycle (折叠/展开标题)
              (evil-local-set-key 'normal (kbd "<tab>") #'org-cycle)
              (evil-local-set-key 'normal (kbd "TAB") #'org-cycle)
              (evil-local-set-key 'normal (kbd "<backtab>") #'org-shifttab)
              (evil-local-set-key 'normal (kbd "S-TAB") #'org-shifttab))))

;; ----------------- Org 延时加载配置项 -----------------
(with-eval-after-load 'org
  ;; 1. 标题层级保留彩虹前景色 (保持 1.0 默认高度以实现中英文严格等宽)
  (set-face-attribute 'org-level-1 nil :weight 'bold :height 1.0 :foreground (catppuccin-color 'red))
  (let ((colors (list (catppuccin-color 'peach)
                      (catppuccin-color 'yellow)
                      (catppuccin-color 'green)
                      (catppuccin-color 'blue)
                      (catppuccin-color 'mauve))))
    (dolist (i (number-sequence 2 6))
      (set-face-attribute (intern (format "org-level-%d" i)) nil
                          :weight 'bold
                          :height 1.0
                          :foreground (nth (- i 2) colors))))

  ;; 让 org-link 继承所在的文本前景色 (如标题的彩虹色)，断开与基础 link 蓝色前景色继承
  (set-face-attribute 'org-link nil :inherit nil :foreground 'unspecified :underline t)

  ;; 设置标题行在被 hl-line 高亮时，仅高亮标题文本内容，避开前导星号、TODO 标签、优先级、末尾标签及折叠省略号 (org-ellipsis)
  (defun slin/org-hl-line-range ()
    "Compute hl-line range for `org-mode' headlines to exclude stars, TODO, tags, and ellipsis."
    (save-excursion
      (goto-char (line-beginning-position))
      (let ((eol (line-end-position)))
        (if (looking-at org-complex-heading-regexp)
            (let ((beg-title (match-beginning 4))
                  (end-title (match-end 4))
                  (end-priority (match-end 3))
                  (end-todo (match-end 2))
                  (end-stars (match-end 1)))
              (let ((beg (cond
                          (beg-title beg-title)
                          (end-priority (min eol (1+ end-priority)))
                          (end-todo (min eol (1+ end-todo)))
                          (t (min eol (1+ end-stars)))))
                    (end (cond
                          (end-title end-title)
                          (t eol))))
                (if (< beg end)
                    (cons beg end)
                  nil)))
          (cons (line-beginning-position) (line-beginning-position 2))))))

  (add-hook 'org-mode-hook
            (lambda ()
              (setq-local hl-line-range-function #'slin/org-hl-line-range)))

  (setq org-startup-indented t)         ; 开启标题缩进
  (setq org-hide-leading-stars t)       ; 隐藏标题星号
  (setq org-startup-with-inline-images t) ; 打开文件时自动渲染内联图片
  (setq org-image-actual-width '(600))    ; 限制图片内联最大显示宽度 (防止大图撑破视口)
  (setq org-src-tab-acts-natively t)    ; code按语言缩进
  (setq org-src-preserve-indentation nil)
  (setq org-blank-before-new-entry
        '((heading . auto) (plain-list-item . auto)))
  (setq org-src-fontify-natively t)     ; 代码块高亮
  (setq org-ellipsis "󱞣")

  (setq org-babel-default-header-args   ; block执行代码通用配置
        '((:session . "none")
          (:exports . "code")
          (:results . "replace")))

  (setq org-use-property-inheritance t)
  (setq org-enforce-todo-dependencies t) ; 子任务阻塞父任务
  (setq org-agenda-todo-list-sublevels t)

  (setq org-indent-indentation-per-level 2)
  (setq org-fontify-quote-and-verse-blocks t)
  (setq org-indent-mode-respect-standard-blocks t)
  (setq org-todo-keywords
        '((sequence "TODO(t)" "NEXT(n)" "PROG(p)" "WAIT(w@/!)" "|" "DONE(d!)" "SKIP(s@)")))
  (setq org-log-done 'time)
  (setq org-log-into-drawer t)          ; 日志放入 LOGBOOK drawer

  (setq org-modern-todo-faces
        `(("TODO" . (:foreground ,(catppuccin-color 'mauve)    :background ,(catppuccin-color 'surface0) :height 1.0 :box (:line-width (0 . 1) :color ,(catppuccin-color 'base) :style nil)))
          ("NEXT" . (:foreground ,(catppuccin-color 'peach)    :background ,(catppuccin-color 'surface0) :height 1.0 :box (:line-width (0 . 1) :color ,(catppuccin-color 'base) :style nil) :weight bold))
          ("PROG" . (:foreground ,(catppuccin-color 'red)      :background ,(catppuccin-color 'surface0) :height 1.0 :box (:line-width (0 . 1) :color ,(catppuccin-color 'base) :style nil) :weight bold))
          ("WAIT" . (:foreground ,(catppuccin-color 'sapphire) :background ,(catppuccin-color 'surface0) :height 1.0 :box (:line-width (0 . 1) :color ,(catppuccin-color 'base) :style nil)))
          ("DONE" . (:foreground ,(catppuccin-color 'green)    :background ,(catppuccin-color 'surface0) :height 1.0 :box (:line-width (0 . 1) :color ,(catppuccin-color 'base) :style nil)))
          ("SKIP" . (:foreground ,(catppuccin-color 'surface2) :background ,(catppuccin-color 'surface0) :height 1.0 :box (:line-width (0 . 1) :color ,(catppuccin-color 'base) :style nil) :strike-through t))))

  ;; 设置 Org 打开文件链接时在当前窗口打开 (不分屏)
  (setq org-link-frame-setup
        '((vm . vm-visit-folder)
          (vm-imap . vm-visit-imap-folder)
          (gnus . org-gnus-no-new-news)
          (file . find-file)
          (wl . wl)))

  ;; ----------------- LaTeX / PDF 导出配置 -----------------
  (setq org-latex-pdf-process
        '("xelatex -interaction nonstopmode -shell-escape -output-directory %o %f"
          "xelatex -interaction nonstopmode -shell-escape -output-directory %o %f"
          "xelatex -interaction nonstopmode -shell-escape -output-directory %o %f"))

  (setq org-latex-src-block-backend 'listings)

  (unless (boundp 'org-latex-classes)
    (setq org-latex-classes nil))

  (setq org-latex-default-class "cn-article")

  ;; 1. 中文文章模板 (ctexart)
  (add-to-list 'org-latex-classes
               '("cn-article"
                 "\\documentclass[11pt,a4paper,fontset=none]{ctexart}
  \\usepackage[utf8]{inputenc}
  \\usepackage[T1]{fontenc}
  \\usepackage{graphicx}
  \\usepackage{longtable}
  \\usepackage{float}
  \\usepackage{wrapfig}
  \\usepackage{rotating}
  \\usepackage[normalem]{ulem}
  \\usepackage{amsmath}
  \\usepackage{textcomp}
  \\usepackage{marvosym}
  \\usepackage{wasysym}
  \\usepackage{amssymb}
  \\usepackage[shortlabels]{enumitem}
  \\setlist{nosep}
  \\usepackage{color}
  \\usepackage{xcolor}
  \\usepackage{geometry}
  \\geometry{a4paper,left=2.5cm,right=2.5cm,top=2.5cm,bottom=2.5cm}
  \\usepackage{listings}
  \\definecolor{codebg}{RGB}{245,246,248}
  \\definecolor{codeborder}{RGB}{220,224,232}
  \\definecolor{codekeyword}{RGB}{30,102,245}
  \\definecolor{codecomment}{RGB}{140,143,161}
  \\definecolor{codestring}{RGB}{64,160,43}
  \\definecolor{codenumber}{RGB}{156,160,176}
  \\lstdefinestyle{mystyle}{
      backgroundcolor=\\color{codebg},
      commentstyle=\\color{codecomment}\\itshape,
      keywordstyle=\\color{codekeyword}\\bfseries,
      numberstyle=\\tiny\\color{codenumber},
      stringstyle=\\color{codestring},
      basicstyle=\\ttfamily\\small\\color{black},
      breakatwhitespace=false,
      breaklines=true,
      captionpos=b,
      keepspaces=true,
      numbers=left,
      numbersep=8pt,
      showspaces=false,
      showstringspaces=false,
      showtabs=false,
      tabsize=4,
      frame=single,
      rulecolor=\\color{codeborder},
      frameround=tttt,
      framesep=6pt,
      xleftmargin=15pt,
      xrightmargin=5pt,
      extendedchars=false
  }
  \\lstset{style=mystyle}
  \\usepackage{xeCJK}
  \\setCJKmainfont{Songti SC}
  \\setCJKsansfont{Heiti SC}
  \\setCJKmonofont{Heiti SC}
  \\ctexset{section={format=\\Large\\bfseries\\raggedright}}
  \\usepackage{fontspec}
  \\setmonofont{JetBrainsMono Nerd Font}
  \\usepackage{hyperref}
  \\hypersetup{
      colorlinks=true,
      linkcolor=blue,
      filecolor=magenta,
      urlcolor=cyan,
      pdfborder=0 0 0
  }
  \\usepackage{fancyhdr}
  \\pagestyle{fancy}
  \\fancyhf{}
  \\fancyfoot[C]{\\thepage}
  \\renewcommand{\\headrulewidth}{0pt}
  \\renewcommand{\\footrulewidth}{0pt}
  \\tolerance=1000
  [NO-DEFAULT-PACKAGES]
  [PACKAGES]
  [EXTRA]"
                 ("\\section{%s}" . "\\section*{%s}")
                 ("\\subsection{%s}" . "\\subsection*{%s}")
                 ("\\subsubsection{%s}" . "\\subsubsection*{%s}")
                 ("\\paragraph{%s}" . "\\paragraph*{%s}")
                 ("\\subparagraph{%s}" . "\\subparagraph*{%s}")))

  ;; 保留 ethz 模板
  (add-to-list 'org-latex-classes
               '("ethz"
                 "\\documentclass[a4paper,11pt,titlepage]{memoir}
  \\usepackage[utf8]{inputenc}
  \\usepackage[T1]{fontenc}
  \\usepackage{fixltx2e}
  \\usepackage{graphicx}
  \\usepackage{longtable}
  \\usepackage{float}
  \\usepackage{wrapfig}
  \\usepackage{rotating}
  \\usepackage[normalem]{ulem}
  \\usepackage{amsmath}
  \\usepackage{textcomp}
  \\usepackage{marvosym}
  \\usepackage{wasysym}
  \\usepackage{amssymb}
  \\usepackage{hyperref}
  \\usepackage{mathpazo}
  \\usepackage{color}
  \\usepackage[shortlabels]{enumitem}
  \\setlist{nosep}
  \\definecolor{bg}{rgb}{0.95,0.95,0.95}
  \\tolerance=1000
  [NO-DEFAULT-PACKAGES]
  [PACKAGES]
  [EXTRA]
  \\linespread{1.1}
  \\hypersetup{pdfborder=0 0 0}"
                 ("\\chapter{%s}" . "\\chapter*{%s}")
                 ("\\section{%s}" . "\\section*{%s}")
                 ("\\subsection{%s}" . "\\subsection*{%s}")
                 ("\\subsubsection{%s}" . "\\subsubsection*{%s}")
                 ("\\paragraph{%s}" . "\\paragraph*{%s}")
                 ("\\subparagraph{%s}" . "\\subparagraph*{%s}")))

  ;; 保留 article 模板
  (add-to-list 'org-latex-classes
               '("article"
                 "\\documentclass[11pt,a4paper]{article}
  \\usepackage[utf8]{inputenc}
  \\usepackage[T1]{fontenc}
  \\usepackage{fixltx2e}
  \\usepackage{graphicx}
  \\usepackage{longtable}
  \\usepackage{float}
  \\usepackage{wrapfig}
  \\usepackage{rotating}
  \\usepackage[normalem]{ulem}
  \\usepackage{amsmath}
  \\usepackage{textcomp}
  \\usepackage{marvosym}
  \\usepackage{wasysym}
  \\usepackage{amssymb}
  \\usepackage{hyperref}
  \\usepackage{mathpazo}
  \\usepackage{color}
  \\usepackage[shortlabels]{enumitem}
  \\setlist{nosep}
  \\definecolor{bg}{rgb}{0.95,0.95,0.95}
  \\tolerance=1000
  [NO-DEFAULT-PACKAGES]
  [PACKAGES]
  [EXTRA]
  \\linespread{1.1}
  \\hypersetup{pdfborder=0 0 0}"
                 ("\\section{%s}" . "\\section*{%s}")
                 ("\\subsection{%s}" . "\\subsection*{%s}")
                 ("\\subsubsection{%s}" . "\\subsubsection*{%s}")
                 ("\\paragraph{%s}" . "\\paragraph*{%s}")))

  ;; 保留 ebook 模板
  (add-to-list 'org-latex-classes '("ebook"
                                    "\\documentclass[11pt, oneside]{memoir}
  \\setstocksize{9in}{6in}
  \\settrimmedsize{\\stockheight}{\\stockwidth}{*}
  \\setlrmarginsandblock{2cm}{2cm}{*}
  \\setulmarginsandblock{2cm}{2cm}{*}
  \\checkandfixthelayout
  "
                                    ("\\chapter{%s}" . "\\chapter*{%s}")
                                    ("\\section{%s}" . "\\section*{%s}")
                                    ("\\subsection{%s}" . "\\subsection*{%s}"))))

;; Org Modern UI 美化
(use-package org-modern
  :hook ((org-mode . org-modern-mode)
         (org-agenda-finalize . org-modern-agenda))
  :config
  (setq org-modern-star 'fold)
  (setq org-modern-fold-stars
        '(("●" . "○")
          ("◆" . "◇")
          ("▶" . "▷")
          ("■" . "□")
          ("▲" . "△")))
  (setq org-modern-hide-stars t)
  (setq org-hide-emphasis-markers t)
  (setq org-pretty-entities t)
  ;; 确保 Tag 和 Label 保持标准定宽与 1.0 高度，避免 condensed 压缩导致字符宽度错位
  (set-face-attribute 'org-modern-label nil :height 1.0 :width 'normal)

  ;; 复选框 (- [ ]) 美化
  (setq org-modern-checkbox
        '((?X . "󰄲")   ;; 已完成勾选
          (?- . "󰡖")   ;; 部分完成/进行中
          (?\s . "󰄱"))) ;; 未勾选

  ;; 隐藏带有复选框的项目前面的列表符号 (如 "- [ ]" 前面的 "-")
  (font-lock-add-keywords
   'org-mode
   `((,(concat "^[ \t]*"
               "\\([-+*]\\)"
               "[ \t]+\\(?:\\[@\\(?:start:\\)?[0-9A-Za-z]+\\][ \t]*\\)?"
               "\\[[ X-]\\]")
      (1 '(face nil display ""))))
   'append)
  (setq org-modern-block-name
        `(("src" . (,(nerd-icons-devicon "nf-dev-codeac" :face 'nerd-icons-blue-alt)
                    ,(nerd-icons-devicon "nf-dev-codeac" :face 'org-block-end-line)))
          ("example" . (,(nerd-icons-mdicon "nf-md-information_outline" :face 'nerd-icons-blue)
                        ,(nerd-icons-mdicon "nf-md-information_outline" :face 'org-block-end-line)))
          ("quote" . (,(nerd-icons-mdicon "nf-md-comment_quote_outline" :face 'nerd-icons-orange)
                      ,(nerd-icons-mdicon "nf-md-comment_quote_outline" :face 'org-block-end-line)))
          ("comment" . (,(nerd-icons-mdicon "nf-md-comment_text_outline" :face 'nerd-icons-orange)
                        ,(nerd-icons-mdicon "nf-md-comment_text_outline" :face 'org-block-end-line)))
          ("verse" . (,(nerd-icons-mdicon "nf-md-label_outline" :face 'nerd-icons-blue)
                      ,(nerd-icons-mdicon "nf-md-label_outline" :face 'org-block-end-line)))
          ("center" . (,(nerd-icons-mdicon "nf-md-format_align_center" :face 'nerd-icons-blue)
                       ,(nerd-icons-mdicon "nf-md-format_align_center" :face 'org-block-end-line)))
          ("export" . (,(nerd-icons-mdicon "nf-md-file_export_outline" :face 'nerd-icons-blue)
                       ,(nerd-icons-mdicon "nf-md-file_export_outline" :face 'org-block-end-line)))
          ("translate" . (,(nerd-icons-mdicon "nf-md-translate" :face 'nerd-icons-blue)
                          ,(nerd-icons-mdicon "nf-md-translate" :face 'org-block-end-line))))))

;; Org Super Agenda
(use-package org-super-agenda
  :demand t
  :config
  (org-super-agenda-mode 1)
  (require 'nerd-icons nil t)
  (setq spacemacs-theme-org-agenda-height nil
        org-agenda-compact-blocks t
        org-agenda-block-separator ?─
        org-agenda-current-time-string " now ─────────────────────────────────"
        org-agenda-time-grid '((daily today require-timed)
                               (800 1000 1200 1400 1600 1800 2000)
                               "      " "┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄")
        org-agenda-time-leading-zero t
        org-agenda-skip-scheduled-if-done t
        org-agenda-skip-deadline-if-done t
        org-agenda-include-deadlines t
        calendar-view-holidays-initially t
        org-agenda-include-diary t
        org-agenda-align-tags t
        org-agenda-tags-column 100
        org-agenda-window-setup 'current-window
        org-agenda-skip-scheduled-if-deadline-is-shown t
        org-agenda-timerange-leaders '("" "")
        org-agenda-scheduled-leaders '("" "Sched.%2dx: ")
        org-agenda-prefix-format '((agenda   . "  %i %-12:c%?-12t% s")
                                   (todo     . "  %i %-12:c ")
                                   (tags     . "  %i %-12:c ")
                                   (search   . "  %i %-12:c "))
        org-agenda-start-with-log-mode t
        org-agenda-category-icon-alist (when (fboundp 'nerd-icons-mdicon)
                                         `(("work" ,(list (nerd-icons-mdicon "nf-md-laptop" :height 0.9)) nil nil :ascent center)
                                           ("diary" ,(list (nerd-icons-mdicon "nf-md-pencil" :height 0.9)) nil nil :ascent center)))))

(setq org-agenda-custom-commands
      '(("z" "Super zaen view"
         ((agenda ""
                  ((org-agenda-span 'day)
                   (org-agenda-skip-scheduled-if-done nil)
                   (org-agenda-skip-deadline-if-done nil)
                   (org-super-agenda-groups
                    '((:name "󰃶 Today"
                             :time-grid t
                             :date today
                             :scheduled today
                             :and (:anything t :not (:todo ("DONE" "SKIP")))
                             :order 1)
                      (:name "󰄲 Done Today"
                             :todo ("DONE" "SKIP")
                             :order 2)
                      (:discard (:anything t))))))
          (alltodo ""
                   ((org-agenda-overriding-header "")
                    (org-super-agenda-groups
                     '((:name "󰜡 Overdue"
                              :deadline past
                              :order 1)
                       (:name "󰜡 Overdue"
                              :and (:scheduled past :not (:deadline today) :not (:deadline future))
                              :order 1)
                       (:name " Due Today"
                              :deadline today
                              :order 2)
                       (:name "󰈸 In Progress"
                              :todo "PROG"
                              :order 4)
                       (:name " Next to do"
                              :todo "NEXT"
                              :order 5)
                       (:name "󰈸 Important"
                              :tag "Important"
                              :priority "A"
                              :order 6)
                       (:name " Due Soon"
                              :deadline future
                              :face warning
                              :order 7)
                       (:name "󰒲 Waiting"
                              :todo "WAIT"
                              :order 8)
                       (:discard (:anything t))))))))
        ("m" "Month View (当月任务全景 - 纯日期排布/无状态分组)"
         ((agenda ""
                  ((org-agenda-span 'month)
                   (org-agenda-start-day (format-time-string "%Y-%m-01"))
                   (org-agenda-overriding-header (format-time-string "󰃶 %Y年%m月 任务日程全景 (按日期排布)"))
                   ;; 关键：只保留当月，彻底消除历史跨月逾期与每天重复提醒
                   (org-deadline-warning-days 0)
                   (org-scheduled-past-days 0)
                   (org-deadline-past-days 0)
                   (org-agenda-show-all-dates nil)
                   (org-agenda-skip-scheduled-if-done nil)
                   (org-agenda-skip-deadline-if-done nil)
                   ;; 关掉月度宏观视图的时间轴网格与打卡日志
                   (org-agenda-use-time-grid nil)
                   (org-agenda-start-with-log-mode nil)
                   ;; 彻底清空状态分组，按原生自然日期排布
                   (org-super-agenda-groups nil)))))))

(defun my/org-agenda-view ()
  "直接一键呼出 Super Agenda 'z' 视图."
  (interactive)
  (org-agenda nil "z"))

(defun my/org-agenda-month-view ()
  "直接一键呼出当月所有任务全景视图."
  (interactive)
  (org-agenda nil "m"))

;; ---------------------------------------------------------------------------
;; Org Capture 快速收集入口 (一键记录任务 / 当月日志 / 灵感笔记)
;; ---------------------------------------------------------------------------
(defun slin/org-current-month-log-file ()
  "返回当月 Org 日志文件路径 ~/org/agenda/logs/YYYY-MM.org 并确保目录存在。"
  (let ((dir (expand-file-name "~/org/agenda/logs/")))
    (unless (file-directory-p dir)
      (make-directory dir t))
    (expand-file-name (format-time-string "%Y-%m.org") dir)))

(with-eval-after-load 'org-capture
  (setq org-capture-templates
        '(("t" "工作任务 (task.org)" entry
           (file "~/org/agenda/task.org")
           "** TODO %?\nSCHEDULED: %t\n"
           :empty-lines 1)
          ("l" "当月工作日志 (logs/YYYY-MM.org)" entry
           (file+olp+datetree slin/org-current-month-log-file)
           "* TODO %?\nSCHEDULED: %t\n"
           :empty-lines 1)
          ("n" "快速灵感与笔记 (index.org)" entry
           (file "~/org/index.org")
           "* %?\n%U\n"
           :empty-lines 1))))


(defun slin/setup-org-agenda-ui ()
  "美化 Agenda 视图缓冲区排版与交互体验."
  (setq-local line-spacing 0.25)
  (when (bound-and-true-p display-line-numbers-mode)
    (display-line-numbers-mode -1))
  (hl-line-mode 1))

(add-hook 'org-agenda-mode-hook #'slin/setup-org-agenda-ui)

;; Agenda 色彩定制，与 Catppuccin 主题深度融合
(with-eval-after-load 'org-agenda
  (let ((color-fg (lambda (name fallback)
                    (if (fboundp 'catppuccin-color)
                        (catppuccin-color name)
                      fallback))))
    (set-face-attribute 'org-agenda-date nil
                        :foreground (funcall color-fg 'lavender "#b4befe")
                        :weight 'bold)
    (set-face-attribute 'org-agenda-date-today nil
                        :foreground (funcall color-fg 'peach "#fab387")
                        :weight 'bold
                        :underline t)
    (set-face-attribute 'org-agenda-date-weekend nil
                        :foreground (funcall color-fg 'overlay1 "#7f849c")
                        :weight 'normal)
    (set-face-attribute 'org-agenda-structure nil
                        :foreground (funcall color-fg 'blue "#89b4fa")
                        :weight 'bold
                        :height 1.1)
    (set-face-attribute 'org-agenda-current-time nil
                        :foreground (funcall color-fg 'maroon "#eba0ac")
                        :weight 'bold)
    (set-face-attribute 'org-time-grid nil
                        :foreground (funcall color-fg 'surface2 "#585b70"))))

(with-eval-after-load 'org-super-agenda
  (let ((color-fg (lambda (name fallback)
                    (if (fboundp 'catppuccin-color)
                        (catppuccin-color name)
                      fallback))))
    (set-face-attribute 'org-super-agenda-header nil
                        :foreground (funcall color-fg 'sky "#89dceb")
                        :weight 'bold
                        :height 1.05)))

(setq diary-file "~/org/diary")
(defun slin/close-empty-diary ()
  "Close diary buffer if it's empty."
  (let ((buf (get-buffer "diary")))
    (when (and buf (eq (buffer-size buf) 0))
      (kill-buffer buf))))

(add-hook 'org-agenda-finalize-hook #'slin/close-empty-diary)

(defun slin/org-agenda-dedup-same-day ()
  "消除同一天中来自同一任务标题的重复 Agenda 项。
若同一天既有连续时间范围 (block) 又有 DEADLINE/SCHEDULED，优先保留连续时间范围项以避免同一天重复出现。"
  (require 'cl-lib)
  (save-excursion
    (goto-char (point-min))
    (let (groups)
      (while (not (eobp))
        (let* ((hd-m (get-text-property (point) 'org-hd-marker))
               (day (get-text-property (point) 'day))
               (type (get-text-property (point) 'type))
               (pos (and hd-m (marker-position hd-m))))
          (if (and pos day)
              (let* ((key (cons pos day))
                     (entry (list (line-beginning-position)
                                  (min (1+ (line-end-position)) (point-max))
                                  (equal type "block"))))
                (push entry (alist-get key groups nil nil #'equal))))
          (forward-line 1)))
      (let (to-delete)
        (dolist (item groups)
          (let ((entries (cdr item)))
            (when (> (length entries) 1)
              (let* ((has-block (cl-find-if #'caddr entries))
                     (keep (if has-block has-block (car (last entries))))
                     (discards (cl-remove keep entries)))
                (dolist (d discards)
                  (push (cons (car d) (cadr d)) to-delete))))))
        (setq to-delete (sort to-delete (lambda (a b) (> (car a) (car b)))))
        (dolist (range to-delete)
          (delete-region (car range) (cdr range)))))))

(add-hook 'org-agenda-finalize-hook #'slin/org-agenda-dedup-same-day)

;; 农历与节日
(use-package cal-china-x
  :after calendar
  :config
  (setq calendar-mark-holidays-flag t)
  (setq cal-china-x-important-holidays cal-china-x-chinese-holidays)
  (setq cal-china-x-general-holidays '((holiday-lunar 1 15 "元宵节")))
  (setq calendar-holidays
        (append cal-china-x-important-holidays
                cal-china-x-general-holidays)))

;; Org-roam 双链笔记
(use-package org-roam
  :custom
  (org-roam-directory (file-truename "~/org/docs"))
  (org-roam-db-location (file-truename (expand-file-name "org-roam.db" "~/org/docs")))
  :bind (("C-c n l" . org-roam-buffer-toggle)
         ("C-c n f" . org-roam-node-find)
         ("C-c n g" . org-roam-graph)
         ("C-c n i" . org-roam-node-insert)
         ("C-c n c" . org-roam-capture)
         ("C-c n j" . org-roam-dailies-capture-today))
  :config
  (setq org-roam-node-display-template (concat "${title:*} " (propertize "${tags:10}" 'face 'org-tag)))
  (org-roam-db-autosync-mode))

(use-package org-roam-ui
  :after org-roam)

(use-package org-roam-bibtex
  :after org-roam
  :config
  (org-roam-bibtex-mode +1))

;; Ox-pandoc 格式转换
(when (executable-find "pandoc")
  (use-package ox-pandoc
    :after org
    :defer t
    :config
    (setq org-pandoc-options-for-docx '((standalone . t)))))

;; Org-download: 剪贴板快速插入图片 & 截图粘贴
(use-package org-download
  :after org
  :defer t
  :commands (org-download-clipboard
             org-download-yank
             org-download-screenshot)
  :init
  ;; 传统 Emacs 快捷键
  (with-eval-after-load 'org
    (define-key org-mode-map (kbd "C-M-y") #'org-download-clipboard))
  ;; Evil 模式下的 Leader 快捷键: SPC m p 或 SPC m i
  (with-eval-after-load 'evil
    (evil-define-key 'normal org-mode-map (kbd "<leader>mp") #'org-download-clipboard)
    (evil-define-key 'normal org-mode-map (kbd "<leader>mi") #'org-download-clipboard))
  :config
  ;; 默认保存到当前文档同级目录下的 images 子目录
  (setq-default org-download-image-dir "./images")
  ;; 插入后立即内联渲染显示
  (setq org-download-display-inline-images t)
  ;; 文件名采用时间戳格式 (如 20261016_152500_)
  (setq org-download-timestamp "%Y%m%d_%H%M%S_")
  ;; 禁用自动生成的二级标题和注释行 (#+DOWNLOADED: ...)，保持笔记纯净
  (setq org-download-heading-lvl nil)
  (setq org-download-annotate-function (lambda (_link) ""))
  ;; 跨平台剪贴板截图抓取适配
  (cond
   ((eq system-type 'windows-nt)
    (defun my/org-download-clipboard-windows (filename)
      "Save clipboard image to FILENAME using PowerShell on Windows."
      (let* ((target-path (replace-regexp-in-string "/" "\\" (expand-file-name filename) t t))
             (ps-script
              (format "Add-Type -AssemblyName System.Windows.Forms; if ([System.Windows.Forms.Clipboard]::ContainsImage()) { [System.Windows.Forms.Clipboard]::GetImage().Save('%s', [System.Drawing.Imaging.ImageFormat]::Png) } else { exit 1 }"
                      target-path)))
        (call-process "powershell.exe" nil nil nil
                      "-NoProfile" "-NonInteractive" "-Command" ps-script)))

    (setq org-download-screenshot-method #'my/org-download-clipboard-windows)

    ;; org-download-clipboard 原生逻辑在 Windows 下硬编码了对 magick (ImageMagick) 的检查
    ;; 若本地未安装 magick，自动回退至系统原生 PowerShell，免装任何外部软件
    (advice-add 'org-download-clipboard :around
                (lambda (orig-fun &rest args)
                  (if (executable-find "magick")
                      (apply orig-fun args)
                    (let ((org-download-screenshot-method #'my/org-download-clipboard-windows))
                      (org-id-get-create)
                      (org-download-screenshot (car args)))))))
   ((eq system-type 'darwin)
    (when (executable-find "pngpaste")
      (setq org-download-screenshot-method "pngpaste %s")))
   ((eq system-type 'gnu/linux)
    (cond
     ((executable-find "wl-paste")
      (setq org-download-screenshot-method "wl-paste --type image/png > %s"))
     ((executable-find "xclip")
      (setq org-download-screenshot-method "xclip -selection clipboard -t image/png -o > %s"))))))

(provide 'init-org)
;;; init-org.el ends here
