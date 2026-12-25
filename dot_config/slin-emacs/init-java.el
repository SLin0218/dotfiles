;;; init-java.el --- Java LSP (java-analyzer) integration  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; 基于轻量化 Rust 版 `java-analyzer' 的 Java Eglot 集成：
;; - 零 JVM 常驻、自动 Lombok 合成、实时内存 javac 诊断、MyBatis XML 双向跳转
;; - 外部 JDK/Maven 源码与反编译骨架只读保护
;; - Organize Imports、项目热重载、快速新建 Java 类

;;; Code:

(eval-when-compile (require 'evil nil t))

(require 'cl-lib)

(defun my/find-java-analyzer-bin ()
  "查找 `java-analyzer' 可执行文件路径."
  (or (executable-find "java-analyzer")
      (cl-find-if #'file-executable-p
                  (list (expand-file-name "~/.local/bin/java-analyzer")
                        (expand-file-name "~/Workspace/java-analyzer/target/release/java-analyzer")))))

;; 查看 java-analyzer 导出的外部 JDK/依赖源码或反编译骨架时自动设为只读，避免误修改缓存
(defun +java/setup-analyzer-external-source-readonly ()
  "将 java-analyzer 缓存目录下的外部源码/骨架 buffer 设为只读."
  (when (and buffer-file-name
             (string-match-p "java-analyzer/\\(sources\\|jdk-sources\\|stubs\\)/"
                             (file-truename buffer-file-name)))
    (read-only-mode 1)))

(add-hook 'find-file-hook #'+java/setup-analyzer-external-source-readonly)

(with-eval-after-load 'eglot
  (defun +java/find-active-server ()
    "查找当前活跃的 Java (`java-analyzer') Eglot 服务实例."
    (or (eglot-current-server)
        (cl-find-if (lambda (server)
                      (and (jsonrpc-running-p server)
                           (or (memq 'java-mode (eglot--major-modes server))
                               (memq 'java-ts-mode (eglot--major-modes server)))))
                    (apply #'append (hash-table-values eglot--servers-by-project)))))

  ;; 注册 `java-analyzer' 作为 Java Eglot 语言服务器
  (add-to-list 'eglot-server-programs
               `((java-mode java-ts-mode) .
                 ,(lambda (&rest _)
                    (let* ((env-java-home (let ((jh (getenv "JAVA_HOME")))
                                            (and jh (not (string-empty-p jh)) (file-directory-p jh) jh)))
                           (java-home (or env-java-home
                                          (and (boundp 'nix-jbrsdk-path)
                                               (stringp nix-jbrsdk-path)
                                               (not (string-empty-p nix-jbrsdk-path))
                                               (if (file-directory-p nix-jbrsdk-path)
                                                   nix-jbrsdk-path
                                                 (file-name-directory (directory-file-name (file-name-directory nix-jbrsdk-path)))))))
                           (ja-bin (or (my/find-java-analyzer-bin) "java-analyzer")))
                      `(,ja-bin
                        :initializationOptions
                        (:enableLombok t
                         :enableJavacDiagnostics t
                         :enableLiveJavac t
                         :javacIdleTimeoutSecs 300
                         :enableInlayHints t
                         :maxJavacHeapMb 256
                         :formatMaxLineLength 120
                         ,@(when (and java-home (not (string-empty-p java-home)))
                             `(:javaHome ,java-home))))))))

  ;; 跨平台与符号链接路径匹配修复：确保诊断能准确派发到当前 buffer 的 Flymake 中
  (advice-add 'eglot--find-buffer-visiting :around
              (lambda (orig-fn server abspath)
                (or (and server (ignore-errors (funcall orig-fn server abspath)))
                    (find-buffer-visiting abspath)
                    (and server
                         (cl-loop for b in (ignore-errors (eglot--managed-buffers server))
                                  when (with-current-buffer b
                                         (or (and buffer-file-name
                                                  (or (file-equal-p abspath buffer-file-name)
                                                      (string-equal-ignore-case abspath buffer-file-name)))
                                             (and (car eglot--TextDocumentIdentifier-cache)
                                                  (or (file-equal-p abspath (car eglot--TextDocumentIdentifier-cache))
                                                      (string-equal-ignore-case abspath (car eglot--TextDocumentIdentifier-cache))))))
                                  return b))
                    (cl-loop for b in (buffer-list)
                             when (with-current-buffer b
                                    (and buffer-file-name
                                         (file-equal-p abspath buffer-file-name)))
                             return b))))

  (when (eq system-type 'windows-nt)
    (advice-add 'eglot-uri-to-path :filter-return
                (lambda (path)
                  (if (and (stringp path) (string-match "\\`\\([A-Za-z]\\):" path))
                      (concat (downcase (match-string 1 path)) (substring path 1))
                    path))))

  ;; 常用 Java 辅助交互命令
  (defun +java/organize-imports ()
    "整理当前 Java 文件的 imports."
    (interactive)
    (eglot-code-actions nil nil "source.organizeImports" t))

  (defun +java/update-project-configuration ()
    "重新加载 Maven/Gradle 项目配置与依赖索引."
    (interactive)
    (if-let* ((server (+java/find-active-server)))
        (progn
          (eglot-execute server '(:command "java-analyzer.reloadProject"))
          (message "java-analyzer: Reloading project configuration & dependencies..."))
      (user-error "No active java-analyzer server found")))

  (defun +java/mybatis-jump ()
    "MyBatis 双向跳转：在 Java Mapper 中跳到 `*Mapper.xml'，在 `*Mapper.xml' 中跳回 Java Mapper 接口方法."
    (interactive)
    (if (and buffer-file-name (string-suffix-p ".xml" buffer-file-name))
        (if-let* ((server (+java/find-active-server)))
            (let* ((uri (eglot-path-to-uri buffer-file-name))
                   (line (1- (line-number-at-pos)))
                   (res (eglot-execute server
                                       (list :command "java-analyzer.mybatisJump"
                                             :arguments (vector uri line))))
                   (target-path (plist-get res :path))
                   (target-line (plist-get res :line)))
              (if (and target-path (file-exists-p target-path))
                  (progn
                    (xref-push-marker-stack)
                    (find-file target-path)
                    (goto-char (point-min))
                    (forward-line (or target-line 0))
                    (recenter))
                (message "MyBatis: 未找到对应的 Java Mapper 接口或方法")))
          (user-error "未找到正在运行的 java-analyzer Eglot 实例"))
      (call-interactively #'eglot-find-implementation)))

  (with-eval-after-load 'nxml-mode
    (define-key nxml-mode-map (kbd "C-c j m") #'+java/mybatis-jump)
    (with-eval-after-load 'evil
      (evil-define-key* 'normal nxml-mode-map
        (kbd "<leader>gd") #'+java/mybatis-jump
        (kbd "<leader>gp") #'+java/mybatis-jump
        (kbd "<leader>gm") #'+java/mybatis-jump))))

;; ---------------------------------------------------------------------------
;; 快速新建 Java 文件 (类似 IDEA 体验：自动计算包名、选类型、自动生成类骨架)
;; ---------------------------------------------------------------------------
(defun my/java-create-class (name type)
  "像 IDEA 一样在 Dired 或当前 Java 项目中快速新建类/接口/枚举/Record.
NAME 支持直接输入类名 (如 UserService) 或包含包前缀 (如 dto.UserReqDto)。
TYPE 可选 class, interface, enum, record, @interface。"
  (interactive
   (let* ((types '("class" "interface" "enum" "record" "@interface"))
          (type (completing-read "Java 结构类型 (默认 class): " types nil t nil nil "class"))
          (name (read-string (format "新建 Java %s 名称: " type))))
     (list name type)))
  (when (string-empty-p name)
    (user-error "类名不能为空！"))
  (let* ((base-dir (if (eq major-mode 'dired-mode)
                       (dired-current-directory)
                     (file-name-directory (or (buffer-file-name) default-directory))))
         (parts (split-string name "\\."))
         (class-name (car (last parts)))
         (pkg-subdirs (butlast parts))
         (target-dir (if pkg-subdirs
                         (expand-file-name (mapconcat #'identity pkg-subdirs "/") base-dir)
                       base-dir))
         (file-path (expand-file-name (concat class-name ".java") target-dir))
         (clean-dir (directory-file-name (file-truename target-dir)))
         (package-name
          (cond
           ((string-match "/src/\\(?:main\\|test\\)/java/\\(.*\\)$" clean-dir)
            (replace-regexp-in-string "/" "." (match-string 1 clean-dir)))
           ((string-match "/src/\\(.*\\)$" clean-dir)
            (replace-regexp-in-string "/" "." (match-string 1 clean-dir)))
           (t nil))))

    (unless (file-exists-p target-dir)
      (make-directory target-dir t))

    (find-file file-path)

    (when (= (buffer-size) 0)
      (when (and package-name (not (string-empty-p package-name)))
        (insert (format "package %s;\n\n" package-name)))
      (insert (format "public %s %s {\n    " type class-name))
      (save-excursion
        (insert "\n}\n")))))

(with-eval-after-load 'dired
  (define-key dired-mode-map (kbd "C-c j c") #'my/java-create-class))

(provide 'init-java)
;;; init-java.el ends here
