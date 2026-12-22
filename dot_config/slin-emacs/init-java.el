;;; init-java.el --- Java and JDTLS integration  -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; Java/JDTLS 启动配置、Lombok、jdt:// 反编译源码协议与 Eclipse 风格 Java 命令。

;;; Code:

(eval-when-compile (require 'evil nil t))

(require 'cl-lib)

(with-eval-after-load 'eglot
  ;; 自动为 JDTLS 下载调试适配器 plugin jar
  (defun my/download-java-debug-adapter-if-missing ()
    "Download vscode-java-debug plugin jar if it is not present in cache."
    (let* ((debug-dir (expand-file-name "~/.config/emacs/.cache/java-debug"))
           (jar-pattern (expand-file-name "com.microsoft.java.debug.plugin-*.jar" debug-dir))
           (existing-jars (file-expand-wildcards jar-pattern)))
      (if existing-jars
          (car existing-jars)
        (make-directory debug-dir t)
        (let* ((version "0.53.0")
               (jar-name (format "com.microsoft.java.debug.plugin-%s.jar" version))
               (target-file (expand-file-name jar-name debug-dir))
               (url (format "https://repo1.maven.org/maven2/com/microsoft/java/com.microsoft.java.debug.plugin/%s/%s"
                            version jar-name)))
          (message "Downloading vscode-java-debug-adapter jar from maven...")
          (url-copy-file url target-file t)
          (message "Download finished: %s" target-file)
          target-file))))

  ;; 自动跨平台定位 lombok.jar
  (defun my/find-jdtls-lombok-jar ()
    "Find lombok.jar from mason or common paths cross-platform."
    (let ((candidates (list
                       (and (getenv "LOCALAPPDATA")
                            (expand-file-name "nvim-data/mason/packages/jdtls/lombok.jar" (getenv "LOCALAPPDATA")))
                       (expand-file-name "~/.local/share/nvim/mason/packages/jdtls/lombok.jar")
                       (expand-file-name "~/.config/emacs/.cache/lombok.jar"))))
      (cl-find-if (lambda (p) (and p (file-exists-p p))) candidates)))

  ;; 自动整合 Java 与 Lombok 的 JDTLS 启动定义（跨平台兼容 Windows 与 Linux）
  (add-to-list 'eglot-server-programs
               `((java-mode java-ts-mode) .
                 ,(lambda (&rest _)
                    (let* ((project-root (project-root (project-current t)))
                           (cache-dir (expand-file-name (md5 project-root)
                                                        (locate-user-emacs-file ".cache/jdtls-workspace")))
                           (debug-jar (my/download-java-debug-adapter-if-missing))
                           (lombok-jar (my/find-jdtls-lombok-jar))
                           ;; 自动兼容 Windows (.cmd / .bat) 与 Unix (无后缀) 的 jdtls 可执行文件
                           (jdtls-cmd (if (eq system-type 'windows-nt)
                                          (or (executable-find "jdtls.cmd")
                                              (executable-find "jdtls.bat")
                                              (executable-find "jdtls")
                                              "jdtls")
                                        (or (executable-find "jdtls")
                                            (let ((mason-bin (expand-file-name "~/.local/share/nvim/mason/bin/jdtls")))
                                              (and (file-executable-p mason-bin) mason-bin))
                                            "jdtls")))
                           (java-exe-name (if (eq system-type 'windows-nt) "java.exe" "java"))
                           ;; 优先使用当前项目 envrc / 环境变量提供的 JAVA_HOME，再回退到全局 nix-jbrsdk-path
                           (env-java-home (let ((jh (getenv "JAVA_HOME")))
                                            (and jh (not (string-empty-p jh)) (file-directory-p jh) jh)))
                           (java-home (or env-java-home
                                          (and (boundp 'nix-jbrsdk-path)
                                               (stringp nix-jbrsdk-path)
                                               (not (string-empty-p nix-jbrsdk-path))
                                               (if (file-directory-p nix-jbrsdk-path)
                                                   nix-jbrsdk-path
                                                 (file-name-directory (directory-file-name (file-name-directory nix-jbrsdk-path)))))))
                           (java-bin (and java-home
                                          (expand-file-name "bin" java-home)))
                           (server-java-executable
                            (cond
                             ;; 优先 1: 显式指定 Java 25 路径 (当前最新 JDTLS 强制要求 JavaSE 25)
                             ((and (boundp 'nix-openjdk25-path)
                                   (stringp nix-openjdk25-path)
                                   (not (string-empty-p nix-openjdk25-path))
                                   (file-regular-p nix-openjdk25-path))
                              nix-openjdk25-path)
                             ((and (boundp 'nix-openjdk25-path)
                                   (stringp nix-openjdk25-path)
                                   (not (string-empty-p nix-openjdk25-path))
                                   (file-directory-p nix-openjdk25-path))
                              (expand-file-name (concat "bin/" java-exe-name) nix-openjdk25-path))
                             ;; 优先 2: 自动探测系统/Nix/Windows 中的 Java 25
                             ((cl-find-if #'file-executable-p
                                          (append (file-expand-wildcards "/nix/store/*-openjdk-25*/bin/java")
                                                  (file-expand-wildcards "/nix/store/*-jetbrains-jdk-25*/bin/java")
                                                  (file-expand-wildcards "/nix/store/*-openjdk-headless-25*/bin/java")
                                                  (file-expand-wildcards "~/.jdks/jdk-25*/bin/java*")
                                                  '("C:/Users/USER/.jdks/jdk-25.0.5.0.2+1/bin/java.exe"))))
                             ;; 优先 3: 显式指定 Java 21 路径
                             ((and (boundp 'nix-openjdk21-path)
                                   (stringp nix-openjdk21-path)
                                   (not (string-empty-p nix-openjdk21-path))
                                   (file-regular-p nix-openjdk21-path))
                              nix-openjdk21-path)
                             ((and (boundp 'nix-openjdk21-path)
                                   (stringp nix-openjdk21-path)
                                   (not (string-empty-p nix-openjdk21-path))
                                   (file-directory-p nix-openjdk21-path))
                              (expand-file-name (concat "bin/" java-exe-name) nix-openjdk21-path))
                             (t nil)))
                           (server-java-is-25
                            (and server-java-executable
                                 (string-match-p "jdk-?25\\|openjdk-?25" server-java-executable))))
                      (make-directory cache-dir t)
                      (let ((process-environment (if (and java-home (not (string-empty-p java-home)))
                                                     (cons (format "JAVA_HOME=%s" java-home)
                                                           ;; 使用 path-separator 兼容 Windows (;) 与 Unix (:)
                                                           (cons (format "PATH=%s%s%s" java-bin path-separator (getenv "PATH"))
                                                                 process-environment))
                                                   process-environment))
                            (exec-path (if java-bin
                                           (cons java-bin exec-path)
                                         exec-path)))
                        `(,jdtls-cmd
                          ,@(when (and server-java-executable (file-executable-p server-java-executable))
                              `(,(concat "--java-executable=" server-java-executable)))
                          "-data" ,cache-dir
                          ,@(when lombok-jar `(,(concat "--jvm-arg=-javaagent:" lombok-jar)))
                          "--jvm-arg=-Djava.import.generatesMetadataFilesAtProjectRoot=false"
                          "--jvm-arg=-DDetectVMInstallationsJob.disabled=true"
                          "--jvm-arg=-Dfile.encoding=utf8"
                          "--jvm-arg=-XX:+UseG1GC"
                          "--jvm-arg=-XX:+UseStringDeduplication"
                          "--jvm-arg=-XX:G1PeriodicGCInterval=60000"
                          "--jvm-arg=-XX:MinHeapFreeRatio=15"
                          "--jvm-arg=-XX:MaxHeapFreeRatio=30"
                          "--jvm-arg=-XX:MaxMetaspaceSize=384m"
                          ,@(when server-java-is-25
                              '("--jvm-arg=-XX:+UseCompactObjectHeaders"))
                          "--jvm-arg=-Dsun.zip.disableMemoryMapping=true"
                          "--jvm-arg=-Dlog.level=WARNING"
                          "--jvm-arg=-Xms128m"
                          "--jvm-arg=-Xmx1536m"
                          "--jvm-arg=-Xlog:disable"
                          "--jvm-arg=-Daether.dependencyCollector.impl=bf"
                          :initializationOptions
                          (:extendedClientCapabilities (:classFileContentsSupport t)
                                                       ,@(when debug-jar `(:bundles [,debug-jar]))
                                                       :settings (:java ,(cdr (assoc :java (default-value 'eglot-workspace-configuration)))))))))))

  ;; 纯 Emacs Lisp 拦截并解析 JDTLS 的 jdt:/ 和 jdt:// 协议，支持第三方依赖 Jar 查看
  (defvar +eglot/jdtls-file-to-uri-map (make-hash-table :test 'equal)
    "Map of decompiled source file path to (uri . server).")

  (defun +eglot/jdtls-find-active-server ()
    "Find an active JDTLS server instance across all projects."
    (or (eglot-current-server)
        (cl-find-if (lambda (server)
                      (and (jsonrpc-running-p server)
                           (or (memq 'java-mode (eglot--major-modes server))
                               (memq 'java-ts-mode (eglot--major-modes server)))))
                    (apply #'append (hash-table-values eglot--servers-by-project)))))

  (defun +eglot/jdtls-clear-cache ()
    "Clear cached JDTLS decompiled source files."
    (interactive)
    (let ((source-dir (expand-file-name "eglot-jdtls-sources" (temporary-file-directory))))
      (when (file-directory-p source-dir)
        (delete-directory source-dir t)
        (clrhash +eglot/jdtls-file-to-uri-map)
        (message "Cleared JDTLS decompiled source cache."))))

  (defun +eglot/jdtls-revert-buffer-fn (&optional _ignore-auto _noconfirm)
    "Re-fetch decompiled source for current buffer from JDTLS."
    (interactive)
    (let* ((file (and buffer-file-name (file-truename buffer-file-name)))
           (entry (and file (gethash file +eglot/jdtls-file-to-uri-map)))
           (uri (or (bound-and-true-p +eglot/jdtls-source-uri)
                    (car-safe entry)))
           (server (or (bound-and-true-p +eglot/jdtls-source-server)
                       (cdr-safe entry)
                       (+eglot/jdtls-find-active-server))))
      (if (and uri server (jsonrpc-running-p server))
          (let* ((raw (jsonrpc-request server
                                       :java/classFileContents
                                       (list :uri uri)))
                 (content (replace-regexp-in-string "\r\n" "\n" (or raw "")))
                 (inhibit-read-only t))
            (with-temp-file file
              (insert content))
            (erase-buffer)
            (insert content)
            (set-buffer-modified-p nil)
            (message "Refreshed decompiled source from JDTLS for %s" (file-name-nondirectory file)))
        (if (not uri)
            (message "Unable to refresh: URI missing for this buffer. Use M-x +eglot/jdtls-clear-cache.")
          (message "Unable to refresh: No active JDTLS server running.")))))

  (defun +eglot/jdtls-uri-to-path (uri)
    "Support Eclipse jdtls `jdt:/' and `jdt://' uri scheme by fetching content."
    (let ((uri-str (cond ((stringp uri) uri)
                         ((symbolp uri) (replace-regexp-in-string "^:" "" (symbol-name uri)))
                         (t nil))))
      (when (and uri-str (string-prefix-p "jdt:" uri-str))
        (let ((server (+eglot/jdtls-find-active-server)))
          (when server
            (let* ((clean-uri (replace-regexp-in-string "\\?.*$" "" uri-str))
                   (md5-hash (md5 clean-uri))
                   (class-name (if (string-match "/\\([^/?]+\\)\\(?:\\.class\\|\\.java\\)" clean-uri)
                                   (match-string 1 clean-uri)
                                 "UnknownClass"))
                   (filename (format "%s_%s.java" class-name md5-hash))
                   (source-dir (expand-file-name "eglot-jdtls-sources" (temporary-file-directory)))
                   (source-file (expand-file-name filename source-dir))
                   (true-file (file-truename source-file)))
              (unless (file-directory-p source-dir)
                (make-directory source-dir t))
              (puthash true-file (cons uri-str server) +eglot/jdtls-file-to-uri-map)
              (unless (file-readable-p source-file)
                (let* ((raw (jsonrpc-request server
                                             :java/classFileContents
                                             (list :uri uri-str)))
                       (content (replace-regexp-in-string "\r\n" "\n" (or raw ""))))
                  (with-temp-file source-file
                    (insert content))))
              source-file))))))

  (defun +eglot/jdtls-path-to-uri (path)
    "Convert decompiled source file path back to its `jdt://' URI."
    (when (and path (stringp path))
      (let* ((true-file (file-truename path))
             (entry (gethash true-file +eglot/jdtls-file-to-uri-map)))
        (or (car-safe entry)
            (bound-and-true-p +eglot/jdtls-source-uri)))))

  (defvar-keymap +eglot/jdtls-source-mode-map
    :doc "Keymap for JDTLS decompiled source buffers."
    "r" #'revert-buffer)

  (define-minor-mode +eglot/jdtls-source-mode
    "Minor mode enabled in JDTLS decompiled source buffers."
    :init-value nil
    :lighter " JDTLS-Src"
    :keymap +eglot/jdtls-source-mode-map)

  (with-eval-after-load 'evil
    (evil-define-key '(normal motion) +eglot/jdtls-source-mode-map
      "r" #'revert-buffer))

  (defun +eglot/jdtls-setup-revert-buffer ()
    "Setup revert-buffer-function and eglot management for JDTLS decompiled files."
    (when (and buffer-file-name
               (string-prefix-p (file-truename (expand-file-name "eglot-jdtls-sources" (temporary-file-directory)))
                                (file-truename buffer-file-name)))
      (let* ((true-file (file-truename buffer-file-name))
             (entry (gethash true-file +eglot/jdtls-file-to-uri-map))
             (uri (car-safe entry))
             (server (or (cdr-safe entry) (+eglot/jdtls-find-active-server))))
        (when uri
          (setq-local +eglot/jdtls-source-uri uri))
        (when server
          (setq-local +eglot/jdtls-source-server server)
          (setq-local eglot--cached-server server)
          (puthash true-file server eglot--servers-by-xrefed-file)
          (unless (memq (current-buffer) (eglot--managed-buffers server))
            (push (current-buffer) (eglot--managed-buffers server)))))
      (setq-local revert-buffer-function #'+eglot/jdtls-revert-buffer-fn)
      (read-only-mode 1)
      (+eglot/jdtls-source-mode 1)
      (when (and (bound-and-true-p +eglot/jdtls-source-server)
                 (jsonrpc-running-p +eglot/jdtls-source-server))
        (eglot--managed-mode 1))))

  (add-hook 'find-file-hook #'+eglot/jdtls-setup-revert-buffer)

  (advice-add 'eglot-uri-to-path :around
              (lambda (orig-fn uri &rest args)
                (let ((uri-clean (if (symbolp uri) (replace-regexp-in-string "^:" "" (symbol-name uri)) uri)))
                  (or (+eglot/jdtls-uri-to-path uri-clean)
                      (apply orig-fn uri-clean args)))))

  (advice-add 'eglot-path-to-uri :around
              (lambda (orig-fn path &rest args)
                (or (+eglot/jdtls-path-to-uri path)
                    (apply orig-fn path args))))

  ;; 跨平台与大小写路径匹配修复：
  ;; JDTLS 等 LSP 服务端在 Windows 下返回大写盘符 (如 "file:///C:/...")，且在 Linux/WSL 下可能返回解析后的绝对路径。
  ;; 原生 Eglot 内部使用严格 equal 比较路径，若不一致会导致其认为当前 buffer 未打开该文件，
  ;; 进而把语法诊断放进全局缓存 (flymake-list-only-diagnostics)，不会派发到当前 buffer 的 Flymake 中。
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

  ;; 参考 Eclipse 的常用 Java 辅助交互命令 (Organize Imports, Update Project, Download Sources)
  (defun +java/organize-imports ()
    "Organize imports for current Java file using JDTLS (like Eclipse Shift+Alt+O)."
    (interactive)
    (eglot-code-actions nil nil "source.organizeImports" t))

  (defun +java/update-project-configuration ()
    "Force JDTLS to update project configuration from pom.xml or build.gradle."
    (interactive)
    (if-let* ((server (or (eglot-current-server) (+eglot/jdtls-find-active-server))))
        (let ((uri (eglot-path-to-uri default-directory)))
          (eglot-execute-command server "java.project.updateConfiguration" (vector uri))
          (message "JDTLS: Updating project configuration..."))
      (user-error "No active JDTLS server found")))

  (defun +java/download-sources ()
    "Trigger Maven/Gradle dependency source download in JDTLS."
    (interactive)
    (if-let* ((server (or (eglot-current-server) (+eglot/jdtls-find-active-server))))
        (let ((uri (eglot-path-to-uri default-directory)))
          (eglot-execute-command server "java.project.resolveClasspath" (vector uri))
          (message "JDTLS: Triggered dependency and source resolution."))
      (user-error "No active JDTLS server found")))
)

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
         ;; 支持输入 com.example.dto.UserDto 这种带有包路径的输入
         (parts (split-string name "\\."))
         (class-name (car (last parts)))
         (pkg-subdirs (butlast parts))
         (target-dir (if pkg-subdirs
                         (expand-file-name (mapconcat #'identity pkg-subdirs "/") base-dir)
                       base-dir))
         (file-path (expand-file-name (concat class-name ".java") target-dir))
         ;; 自动根据所在路径 (src/main/java/...) 计算 Java 包名
         (clean-dir (directory-file-name (file-truename target-dir)))
         (package-name
          (cond
           ((string-match "/src/\\(?:main\\|test\\)/java/\\(.*\\)$" clean-dir)
            (replace-regexp-in-string "/" "." (match-string 1 clean-dir)))
           ((string-match "/src/\\(.*\\)$" clean-dir)
            (replace-regexp-in-string "/" "." (match-string 1 clean-dir)))
           (t nil))))

    ;; 1. 若输入了深层包路径（如 dto.UserDto），自动创建缺失的子目录
    (unless (file-exists-p target-dir)
      (make-directory target-dir t))

    ;; 2. 打开/新建 Java 文件
    (find-file file-path)

    ;; 3. 如果是新文件，写入包名与类定义模板
    (when (= (buffer-size) 0)
      (when (and package-name (not (string-empty-p package-name)))
        (insert (format "package %s;\n\n" package-name)))
      (insert (format "public %s %s {\n    " type class-name))
      (save-excursion
        (insert "\n}\n")))))

;; 在 Dired 中绑定快捷键 (支持 C-c j c)
(with-eval-after-load 'dired
  (define-key dired-mode-map (kbd "C-c j c") #'my/java-create-class))

(provide 'init-java)
;;; init-java.el ends here
