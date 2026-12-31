;;; init-ai-review.el --- AI code audit workflow: Difftastic + Zellij bridge  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 面向「GUI Emacs + Zellij 终端 Agent」的人工代码审计闭环：
;; 1. Difftastic (AST 语义级 Diff) 接入 Magit，消除格式化/重排噪音；
;; 2. 按项目隔离的 `*ai-review:<project>*` 批注本，支持源码与 Magit diff 取精确路径与行号；
;; 3. 原生对接 Zellij 0.46+ (`list-panes --all --json` + Bracketed Paste `paste --pane-id`)，
;;    自动按当前项目目录优先匹配终端 Agent Pane，并按项目缓存绑定关系，一键直投批注。
;;

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'subr-x)

(eval-when-compile
  (require 'evil nil t))

(declare-function slin/workspace-project-root "init-project")
(declare-function project-current "project")
(declare-function project-root "project")
(declare-function vc-git-root "vc-git")
(declare-function magit-file-at-point "magit-git")
(declare-function magit-toplevel "magit-git")
(declare-function transient-append-suffix "transient")
(declare-function difftastic-magit-diff "difftastic")
(declare-function difftastic-magit-show "difftastic")
(declare-function difftastic-files "difftastic")
(declare-function difftastic-buffers "difftastic")

;; =============================================================================
;; 1. AST 语义级 Diff (Difftastic + Magit)
;; =============================================================================

(use-package difftastic
  :defer t
  :commands (difftastic-magit-diff
             difftastic-magit-show
             difftastic-files
             difftastic-buffers)
  :init
  (with-eval-after-load 'magit-diff
    (when (fboundp 'transient-append-suffix)
      (ignore-errors
        (transient-append-suffix 'magit-diff '(-1 -1)
          [("D" "Difftastic diff (dwim)" difftastic-magit-diff)
           ("S" "Difftastic show" difftastic-magit-show)])))))

(defun slin/difftastic-dwim ()
  "按当前上下文调用 Difftastic 查看 AST 语义级 Diff。
1. 在 Magit 或 Git 仓库内：直接调用 `difftastic-magit-diff'；
2. 其他情况：提示选择两个文件对比。"
  (interactive)
  (unless (executable-find "difft")
    (user-error "未找到 `difft' 可执行文件，请先重建 Nix 配置安装 difftastic"))
  (require 'difftastic)
  (cond
   ((derived-mode-p 'magit-mode)
    (call-interactively #'difftastic-magit-diff))
   ((or (and (buffer-file-name) (vc-git-root (buffer-file-name)))
        (vc-git-root default-directory))
    (require 'magit)
    (call-interactively #'difftastic-magit-diff))
   (t
    (call-interactively #'difftastic-files))))

;; =============================================================================
;; 2. 按项目隔离的 AI 审计批注本 (*ai-review:<project>*)
;; =============================================================================

(defcustom slin/ai-review-default-prompt
  "请按以下人工审计批注逐项检查并修改代码，如有设计取舍或风险请先说明："
  "投递给终端 Agent 时的默认引导语。"
  :type 'string
  :group 'slin)

(defcustom slin/zellij-default-session "main"
  "GUI Emacs 未处于 Zellij 内部时优先选用的默认 Zellij 会话名。"
  :type 'string
  :group 'slin)

(defvar slin/zellij-agent-pane-alist nil
  "按项目根目录缓存绑定的 Zellij 目标：(PROJECT-ROOT . (SESSION . PANE-ID))。")

(defun slin/ai-review--project-root ()
  "获取当前工作区或缓冲区的项目根目录（规范化目录路径）。"
  (let ((root
         (or (and (not buffer-file-name)
                  (fboundp 'slin/workspace-project-root)
                  (slin/workspace-project-root))
             (when-let* ((proj (project-current nil)))
               (project-root proj))
             (vc-git-root (or buffer-file-name default-directory))
             default-directory)))
    (file-name-as-directory (expand-file-name root))))

(defun slin/ai-review--project-name (&optional root)
  "从项目根目录 ROOT 提取简短项目名。"
  (let ((dir (directory-file-name (or root (slin/ai-review--project-root)))))
    (file-name-nondirectory dir)))

(defun slin/ai-review--buffer (&optional root create)
  "获取 ROOT 对应的审计批注 Buffer；CREATE 非 nil 时若不存在则创建。"
  (let* ((proj-root (or root (slin/ai-review--project-root)))
         (name (format "*ai-review:%s*" (slin/ai-review--project-name proj-root)))
         (buf (if create (get-buffer-create name) (get-buffer name))))
    (when (and buf create)
      (with-current-buffer buf
        (setq default-directory proj-root)
        (unless (derived-mode-p 'slin/ai-review-mode)
          (slin/ai-review-mode))))
    buf))

(defun slin/ai-review--region-bounds ()
  "返回当前选区或光标所在行的起止位置 (BEG . END)，兼容 Evil Visual Line 末尾换行。"
  (if (use-region-p)
      (let* ((beg (region-beginning))
             (raw-end (region-end))
             (end (if (and (> raw-end beg)
                           (save-excursion
                             (goto-char raw-end)
                             (bolp)))
                      (1- raw-end)
                    raw-end)))
        (cons beg end))
    (cons (line-beginning-position) (line-end-position))))

(defun slin/ai-review--location-at-point (root)
  "提取当前上下文的文件相对路径、行号范围与可选代码片段。
返回 plist: (:loc STRING :snippet STRING-OR-NIL :lang STRING)。"
  (cond
   ;; 普通源码/文本文件 Buffer
   (buffer-file-name
    (let* ((rel (file-relative-name (expand-file-name buffer-file-name) root))
           (bounds (slin/ai-review--region-bounds))
           (beg-line (line-number-at-pos (car bounds)))
           (end-line (line-number-at-pos (cdr bounds)))
           (loc (if (= beg-line end-line)
                    (format "%s:L%d" rel beg-line)
                  (format "%s:L%d-L%d" rel beg-line end-line)))
           (snippet (when (use-region-p)
                      (string-trim-right
                       (buffer-substring-no-properties
                        (save-excursion (goto-char (car bounds)) (line-beginning-position))
                        (save-excursion (goto-char (cdr bounds)) (line-end-position))))))
           (lang (or (file-name-extension buffer-file-name) "")))
      (list :loc loc :snippet snippet :lang lang)))
   ;; Magit Buffer（状态页 / Diff 页）
   ((and (derived-mode-p 'magit-mode)
         (fboundp 'magit-file-at-point)
         (magit-file-at-point))
    (let* ((mfile (magit-file-at-point))
           (top (or (and (fboundp 'magit-toplevel) (magit-toplevel)) root))
           (abs (expand-file-name mfile top))
           (rel (file-relative-name abs root)))
      (list :loc rel :snippet nil :lang (or (file-name-extension mfile) ""))))
   (t
    (user-error "当前 Buffer 无法定位文件（请在源码文件或 Magit 文件项上使用）"))))

(defvar slin/ai-review-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-c") #'slin/ai-review-send-to-zellij)
    (define-key map (kbd "C-c C-w") #'slin/ai-review-copy-all)
    (define-key map (kbd "C-c C-k") #'slin/ai-review-clear)
    (define-key map (kbd "C-c C-z") #'slin/zellij-select-agent-pane)
    map)
  "Keymap for `slin/ai-review-mode'.")

(define-derived-mode slin/ai-review-mode text-mode "AI-Review"
  "用于整理并投递人工代码审计批注的专用模式。
快捷键：
  C-c C-c  投递批注到 Zellij 终端 Agent Pane
  C-c C-w  复制全部批注到系统剪贴板
  C-c C-k  清空当前项目批注
  C-c C-z  重新选择目标 Zellij Agent Pane"
  (setq-local header-line-format
              " AI Review | C-c C-c: 发送到 Zellij | C-c C-w: 复制 | C-c C-k: 清空 | C-c C-z: 切换 Pane"))

(defun slin/ai-review-add-note (with-snippet)
  "记录当前行/选区或 Magit 文件的审计批注到当前项目的 `*ai-review*` Buffer。
带前缀参数 `C-u'（WITH-SNIPPET）时一并附带选中代码片段。"
  (interactive "P")
  (let* ((root (slin/ai-review--project-root))
         (info (slin/ai-review--location-at-point root))
         (loc (plist-get info :loc))
         (snippet (and with-snippet (plist-get info :snippet)))
         (lang (plist-get info :lang))
         (note (read-string (format "审计批注 [%s]: " loc))))
    (when (string-blank-p note)
      (user-error "批注内容为空，已取消"))
    (let* ((entry (if (and snippet (not (string-blank-p snippet)))
                      (format "- `%s`: %s\n  ```%s\n  %s\n  ```\n"
                              loc note lang
                              (replace-regexp-in-string "\n" "\n  " snippet))
                    (format "- `%s`: %s\n" loc note)))
           (buf (slin/ai-review--buffer root t)))
      (with-current-buffer buf
        (goto-char (point-max))
        (unless (or (bobp) (eq (char-before) ?\n))
          (insert "\n"))
        (insert entry))
      (cond
       ((and (fboundp 'evil-visual-state-p)
             (fboundp 'evil-exit-visual-state)
             (evil-visual-state-p))
        (evil-exit-visual-state))
       ((use-region-p)
        (deactivate-mark)))
      (message "已加入批注 [%s]（当前共 %d 条；SPC a v 查看，SPC a z 直投 Zellij）"
               loc
               (with-current-buffer buf
                 (how-many "^- `" (point-min) (point-max)))))))

(defun slin/ai-review-open ()
  "打开当前项目的 `*ai-review*` 批注本进行预览或编辑。"
  (interactive)
  (let* ((root (slin/ai-review--project-root))
         (buf (slin/ai-review--buffer root t)))
    (pop-to-buffer buf)))

(defun slin/ai-review-clear ()
  "清空当前项目的 `*ai-review*` 批注本。"
  (interactive)
  (let* ((root (slin/ai-review--project-root))
         (buf (if (derived-mode-p 'slin/ai-review-mode)
                  (current-buffer)
                (slin/ai-review--buffer root nil))))
    (if (and buf (buffer-live-p buf))
        (with-current-buffer buf
          (erase-buffer)
          (message "已清空 %s" (buffer-name buf)))
      (message "当前项目暂无审计批注"))))

(defun slin/ai-review--format-payload (buf)
  "从批注 Buffer BUF 组装发送给终端 Agent 的完整 Prompt 文本。"
  (let ((body (with-current-buffer buf
                (string-trim (buffer-string)))))
    (when (string-empty-p body)
      (user-error "%s 为空，没有可发送的批注" (buffer-name buf)))
    (if (and slin/ai-review-default-prompt
             (not (string-empty-p slin/ai-review-default-prompt)))
        (concat slin/ai-review-default-prompt "\n\n" body "\n")
      (concat body "\n"))))

(defun slin/ai-review-copy-all (&optional keep)
  "将当前项目的全部审计批注复制到剪贴板，默认复制后清空（带 `C-u' 保留内容）。"
  (interactive "P")
  (let* ((root (slin/ai-review--project-root))
         (buf (if (derived-mode-p 'slin/ai-review-mode)
                  (current-buffer)
                (slin/ai-review--buffer root nil))))
    (unless (and buf (buffer-live-p buf))
      (user-error "当前项目没有审计批注"))
    (let ((payload (slin/ai-review--format-payload buf)))
      (kill-new payload)
      (unless keep
        (with-current-buffer buf (erase-buffer)))
      (message "已复制审计批注到剪贴板%s" (if keep "（已保留清单）" "并清空清单")))))

;; =============================================================================
;; 3. GUI Emacs ↔ Zellij 0.46+ 直投桥接
;; =============================================================================

(defun slin/zellij--call (&rest args)
  "同步调用 `zellij' 命令并返回 (EXIT-CODE . STDOUT-STRING)。"
  (let ((bin (executable-find "zellij")))
    (unless bin
      (user-error "未找到 `zellij' 可执行文件，请检查 PATH"))
    (with-temp-buffer
      (let ((coding-system-for-read 'utf-8-unix)
            (coding-system-for-write 'utf-8-unix))
        (cons (apply #'call-process bin nil (list t nil) nil args)
              (buffer-string))))))

(defun slin/zellij--list-sessions ()
  "返回当前存活的 Zellij session 名称列表。"
  (let ((res (slin/zellij--call "list-sessions" "-n" "-s")))
    (if (zerop (car res))
        (cl-remove-if #'string-blank-p
                      (split-string (cdr res) "[\r\n]+" t "[ \t]+"))
      nil)))

(defun slin/zellij--pick-session (&optional force-prompt)
  "确定目标 Zellij session：优先环境/单会话/默认 `main'，多会话或 FORCE-PROMPT 时弹窗选择。"
  (let* ((env-session (getenv "ZELLIJ_SESSION_NAME"))
         (sessions (slin/zellij--list-sessions)))
    (cond
     ((null sessions)
      (user-error "未检测到运行中的 Zellij session，请先启动 Zellij"))
     ((and (not force-prompt) env-session (member env-session sessions))
      env-session)
     ((and (not force-prompt) (= (length sessions) 1))
      (car sessions))
     ((and (not force-prompt)
           slin/zellij-default-session
           (member slin/zellij-default-session sessions))
      slin/zellij-default-session)
     (t
      (completing-read "选择 Zellij Session: " sessions nil t nil nil
                       (car sessions))))))

(defun slin/zellij--path-match-p (cwd root)
  "判断 Zellij pane 的工作目录 CWD 是否属于或包含当前项目根目录 ROOT。"
  (when (and (stringp cwd) (not (string-empty-p cwd)) (stringp root))
    (let ((c (file-name-as-directory (expand-file-name cwd)))
          (r (file-name-as-directory (expand-file-name root))))
      (or (string-prefix-p r c)
          (string-prefix-p c r)))))

(defun slin/zellij--list-terminal-panes (session)
  "查询 SESSION 下所有存活的非插件终端 Pane（返回 JSON hash-table 列表）。"
  (let ((res (slin/zellij--call "-s" session "action" "list-panes" "--all" "--json")))
    (unless (zerop (car res))
      (user-error "查询 Zellij panes 失败 (session=%s): %s" session (string-trim (cdr res))))
    (let ((raw (json-parse-string (cdr res) :object-type 'hash-table :array-type 'list)))
      (cl-remove-if
       (lambda (p)
         (or (eq (gethash "is_plugin" p) t)
             (eq (gethash "exited" p) t)))
       raw))))

(defun slin/zellij-select-agent-pane (&optional choose-session)
  "为当前项目选择并绑定 Zellij 中的终端 Agent Pane。
带前缀参数 `C-u' 时可同时切换 Zellij session。"
  (interactive "P")
  (let* ((root (slin/ai-review--project-root))
         (session (slin/zellij--pick-session choose-session))
         (panes (slin/zellij--list-terminal-panes session)))
    (unless panes
      (user-error "Zellij session `%s' 中没有可用的终端 Pane" session))
    ;; 按与当前项目根目录的匹配度排序，匹配项置顶并标 ★
    (let* ((scored
            (mapcar
             (lambda (p)
               (let* ((id (format "terminal_%s" (gethash "id" p)))
                      (tab (or (gethash "tab_name" p) ""))
                      (cmd (or (gethash "terminal_command" p)
                               (gethash "pane_command" p)
                               ""))
                      (title (or (gethash "title" p) ""))
                      (cwd (or (gethash "pane_cwd" p) ""))
                      (matched (slin/zellij--path-match-p cwd root))
                      (label (format "%s%-11s [%-10s] %-14s | %s"
                                     (if matched "★ " "  ")
                                     id tab cmd title)))
                 (list (if matched 0 1) label (cons session id))))
             panes))
           (sorted (sort scored (lambda (a b) (< (car a) (car b)))))
           (candidates (mapcar (lambda (x) (cons (nth 1 x) (nth 2 x))) sorted))
           (choice (completing-read
                    (format "绑定 Agent Pane (session=%s, 项目=%s): "
                            session (slin/ai-review--project-name root))
                    candidates nil t))
           (target (cdr (assoc choice candidates))))
      (setf (alist-get root slin/zellij-agent-pane-alist nil nil #'equal) target)
      (message "已为项目 %s 绑定 Zellij Pane: %s / %s"
               (slin/ai-review--project-name root) (car target) (cdr target))
      target)))

(defun slin/ai-review-send-to-zellij (&optional reselect)
  "将当前项目的全部审计批注通过 Bracketed Paste 直投到绑定的 Zellij Agent Pane。
默认只粘贴不自动回车，确认后在 Agent 终端敲 Enter 执行；带 `C-u' 重新选择目标 Pane。"
  (interactive "P")
  (let* ((root (slin/ai-review--project-root))
         (buf (if (derived-mode-p 'slin/ai-review-mode)
                  (current-buffer)
                (slin/ai-review--buffer root nil))))
    (unless (and buf (buffer-live-p buf))
      (user-error "当前项目没有待发送的审计批注（请先用 SPC a n 记录批注）"))
    (let* ((payload (slin/ai-review--format-payload buf))
           (target (if (or reselect (null (alist-get root slin/zellij-agent-pane-alist nil nil #'equal)))
                       (slin/zellij-select-agent-pane)
                     (alist-get root slin/zellij-agent-pane-alist nil nil #'equal)))
           (session (car target))
           (pane-id (cdr target))
           (res (slin/zellij--call "-s" session "action" "paste" "--pane-id" pane-id payload)))
      (unless (zerop (car res))
        ;; 若缓存的 pane 已失效，自动触发一次重新选择并重试
        (message "原 Pane (%s/%s) 不可用，请重新选择目标 Pane..." session pane-id)
        (setq target (slin/zellij-select-agent-pane)
              session (car target)
              pane-id (cdr target)
              res (slin/zellij--call "-s" session "action" "paste" "--pane-id" pane-id payload))
        (unless (zerop (car res))
          (user-error "向 Zellij 投递批注失败: %s" (string-trim (cdr res)))))
      (kill-new payload)
      (with-current-buffer buf (erase-buffer))
      (message "已投递批注到 Zellij [%s / %s]（已粘贴未回车，同时备份至剪贴板）"
               session pane-id))))

(provide 'init-ai-review)
;;; init-ai-review.el ends here
