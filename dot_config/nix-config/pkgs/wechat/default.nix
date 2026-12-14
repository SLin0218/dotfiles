{ pkgs }:

let
  # 直接复用 nixpkgs 上游基于 .deb 构建的 wechat（已包含 autoPatchelf、WMPF 补丁与 Wayland 支持），
  # 避免新版官方 AppImage 改为内嵌 wechat-payload.tar + pkexec 安装器导致在 NixOS 下无法启动
  wechat-raw = pkgs.wechat;

  appId = "com.tencent.WeChat";

  wechat-sandboxed = pkgs.writeShellScriptBin "wechat" ''
    set -euo pipefail

    APP_ID="${appId}"
    USER_NAME="''${USER:-$(${pkgs.coreutils}/bin/id -un)}"
    USER_UID="$(${pkgs.coreutils}/bin/id -u)"
    USER_GID="$(${pkgs.coreutils}/bin/id -g)"
    RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$USER_UID}"
    SANDBOX_DIR="$HOME/.local/share/wechat-sandbox"

    ${pkgs.coreutils}/bin/mkdir -p "$SANDBOX_DIR"

    # 为沙箱生成持久化的虚假 machine-id，既不泄露宿主机 machine-id，又能保持微信登录设备标识稳定
    if [ ! -s "$SANDBOX_DIR/.machine-id" ]; then
      ${pkgs.coreutils}/bin/head -c 16 /dev/urandom \
        | ${pkgs.coreutils}/bin/od -An -tx1 \
        | ${pkgs.coreutils}/bin/tr -d ' \n' > "$SANDBOX_DIR/.machine-id"
      printf '\n' >> "$SANDBOX_DIR/.machine-id"
      ${pkgs.coreutils}/bin/chmod 0444 "$SANDBOX_DIR/.machine-id"
    fi

    # 准备临时运行目录存放过滤后的 D-Bus socket、合成 passwd/group 与 Flatpak portal 实例信息
    PROXY_DIR="$(${pkgs.coreutils}/bin/mktemp -d "$RUNTIME_DIR/wechat-bwrap-XXXXXX")"
    PROXY_BUS="$PROXY_DIR/bus"
    INSTANCE_ID="wechat-$$"
    INSTANCE_DIR="$RUNTIME_DIR/.flatpak/$INSTANCE_ID"
    ${pkgs.coreutils}/bin/mkdir -p "$INSTANCE_DIR"
    PROXY_PID=""

    cleanup() {
      exec 3<&- 2>/dev/null || true
      if [ -n "$PROXY_PID" ]; then
        kill "$PROXY_PID" 2>/dev/null || true
      fi
      ${pkgs.coreutils}/bin/rm -rf "$PROXY_DIR" "$INSTANCE_DIR"
    }
    trap cleanup EXIT INT TERM

    # 生成 /.flatpak-info，配合主 bwrap 的 --info-fd 写入 bwrapinfo.json，
    # 使 xdg-desktop-portal 完整验证沙箱身份并启用 xdg-document-portal 按次授权
    FLATPAK_INFO="$PROXY_DIR/flatpak-info"
    cat > "$FLATPAK_INFO" <<EOF
[Application]
name=$APP_ID

[Instance]
instance-id=$INSTANCE_ID
EOF
    ${pkgs.coreutils}/bin/chmod 0444 "$FLATPAK_INFO"

    # 合成最小 /etc/passwd 和 /etc/group（不暴露宿主机其他账户）
    cat > "$PROXY_DIR/passwd" <<EOF
root:x:0:0:root:/root:/bin/sh
$USER_NAME:x:$USER_UID:$USER_GID:$USER_NAME:$HOME:/bin/sh
EOF
    cat > "$PROXY_DIR/group" <<EOF
root:x:0:
users:x:$USER_GID:$USER_NAME
EOF

    # 在带 /.flatpak-info 的轻量 bwrap 中启动 xdg-dbus-proxy，
    # 这样 xdg-desktop-portal 能准确识别 AppID (com.tencent.WeChat) 并启用 document-portal 按次授权，
    # 同时彻底阻断对宿主机其他 D-Bus 服务（Hyprland、keyring、systemd 等）的访问
    if [ -S "$RUNTIME_DIR/bus" ]; then
      exec 3< <(
        exec ${pkgs.bubblewrap}/bin/bwrap \
          --unshare-all \
          --die-with-parent \
          --new-session \
          --cap-drop ALL \
          --clearenv \
          --proc /proc \
          --dev /dev \
          --ro-bind /nix/store /nix/store \
          --ro-bind "$FLATPAK_INFO" /.flatpak-info \
          --perms 0700 --dir "$RUNTIME_DIR" \
          --bind "$RUNTIME_DIR/bus" "$RUNTIME_DIR/bus" \
          --bind "$PROXY_DIR" "$PROXY_DIR" \
          ${pkgs.xdg-dbus-proxy}/bin/xdg-dbus-proxy \
            "unix:path=$RUNTIME_DIR/bus" \
            "$PROXY_BUS" \
            --fd=1 \
            --filter \
            --talk=org.freedesktop.portal.Desktop \
            --talk=org.freedesktop.portal.Documents \
            --talk=org.freedesktop.Notifications \
            --talk=org.kde.StatusNotifierWatcher \
            --own="$APP_ID" \
            --own="$APP_ID.*"
      )
      PROXY_PID=$!
      # 等待 xdg-dbus-proxy 就绪并写入 1 字节同步信号；保持 fd 3 打开直到微信退出，
      # 否则 xdg-dbus-proxy 会在 fd 关闭时自动终止
      IFS= read -r -n 1 -u 3 _ || true
    fi

    # 仅放行 GPU 与摄像头设备及其对应的最小 sysfs 子树（不暴露 /sys/block、DMI、网卡 MAC 或任何磁盘）
    EXTRA_ARGS=()

    if [ -d /dev/dri ]; then
      EXTRA_ARGS+=(--dev-bind /dev/dri /dev/dri)
    fi
    if [ -d /sys/dev/char ]; then
      EXTRA_ARGS+=(--ro-bind /sys/dev/char /sys/dev/char)
    fi
    if [ -d /sys/class/drm ]; then
      EXTRA_ARGS+=(--ro-bind /sys/class/drm /sys/class/drm)
    fi
    if [ -d /sys/class/video4linux ]; then
      EXTRA_ARGS+=(--ro-bind /sys/class/video4linux /sys/class/video4linux)
    fi

    declare -A SEEN_SYS=()
    add_sys_dir() {
      local dir="$1"
      if [ -d "$dir" ] && [ -z "''${SEEN_SYS[$dir]:-}" ]; then
        SEEN_SYS["$dir"]=1
        EXTRA_ARGS+=(--ro-bind "$dir" "$dir")
      fi
    }

    for node in /sys/class/drm/card* /sys/class/drm/renderD*; do
      [ -e "$node" ] || continue
      real="$(${pkgs.coreutils}/bin/readlink -f "$node" 2>/dev/null || true)"
      # 仅挂载该显卡对应的 PCI 设备目录（如 /sys/devices/pci0000:00/0000:00:02.0）
      if [[ "$real" == /sys/devices/*/drm/* ]]; then
        add_sys_dir "''${real%/drm/*}"
      fi
    done

    for dev in /dev/video* /dev/media*; do
      [ -e "$dev" ] || continue
      EXTRA_ARGS+=(--dev-bind "$dev" "$dev")
    done

    for node in /sys/class/video4linux/video*; do
      [ -e "$node" ] || continue
      real="$(${pkgs.coreutils}/bin/readlink -f "$node" 2>/dev/null || true)"
      if [[ "$real" == /sys/devices/*/video4linux/* ]]; then
        iface_dir="''${real%/video4linux/*}"
        add_sys_dir "$iface_dir"
        # USB 摄像头需要上级设备目录以读取产品名/VID/PID
        usb_parent="$(${pkgs.coreutils}/bin/dirname "$iface_dir")"
        if [[ "$usb_parent" == /sys/devices/*/usb*/* ]]; then
          add_sys_dir "$usb_parent"
        fi
      fi
    done

    # 按需挂载 Wayland 显示 socket（纯 Wayland 模式下不暴露 X11 socket）
    if [ -n "''${WAYLAND_DISPLAY:-}" ] && [ -S "$RUNTIME_DIR/$WAYLAND_DISPLAY" ]; then
      EXTRA_ARGS+=(
        --bind "$RUNTIME_DIR/$WAYLAND_DISPLAY" "$RUNTIME_DIR/$WAYLAND_DISPLAY"
        --setenv WAYLAND_DISPLAY "$WAYLAND_DISPLAY"
        --setenv XDG_SESSION_TYPE wayland
      )
    elif [ -n "''${DISPLAY:-}" ]; then
      EXTRA_ARGS+=(
        --ro-bind-try /tmp/.X11-unix /tmp/.X11-unix
        --ro-bind-try "$HOME/.Xauthority" "$HOME/.Xauthority"
        --setenv DISPLAY "$DISPLAY"
      )
    fi

    # 音频（语音消息与音视频通话）：仅放行客户端 socket，不放行 pipewire-0-manager
    if [ -S "$RUNTIME_DIR/pipewire-0" ]; then
      EXTRA_ARGS+=(--bind "$RUNTIME_DIR/pipewire-0" "$RUNTIME_DIR/pipewire-0")
    fi
    if [ -S "$RUNTIME_DIR/pulse/native" ]; then
      EXTRA_ARGS+=(
        --perms 0700 --dir "$RUNTIME_DIR/pulse"
        --bind "$RUNTIME_DIR/pulse/native" "$RUNTIME_DIR/pulse/native"
        --setenv PULSE_SERVER "unix:$RUNTIME_DIR/pulse/native"
      )
    fi

    # 过滤后的 Session D-Bus
    if [ -S "$PROXY_BUS" ]; then
      EXTRA_ARGS+=(
        --bind "$PROXY_BUS" "$RUNTIME_DIR/bus"
        --setenv DBUS_SESSION_BUS_ADDRESS "unix:path=$RUNTIME_DIR/bus"
      )
    fi

    # Document Portal 按次授权目录：仅挂载分配给 com.tencent.WeChat 的专属 FUSE 视图
    if [ -d "$RUNTIME_DIR/doc/by-app/$APP_ID" ]; then
      EXTRA_ARGS+=(--bind "$RUNTIME_DIR/doc/by-app/$APP_ID" "$RUNTIME_DIR/doc")
    fi

    # 图标与指针主题路径（只读）
    for icon_dir in \
      "/etc/profiles/per-user/$USER_NAME/share/icons" \
      "/run/current-system/sw/share/icons" \
      "/run/current-system/sw/share/fonts"; do
      if [ -d "$icon_dir" ]; then
        EXTRA_ARGS+=(--ro-bind "$icon_dir" "$icon_dir")
      fi
    done

    # 白名单极简沙箱：默认空白根目录，彻底隔离宿主机磁盘、挂载点、进程列表、/tmp 与敏感 runtime socket
    "${pkgs.bubblewrap}/bin/bwrap" \
      --info-fd 4 \
      --unshare-all \
      --share-net \
      --hostname wechat-sandbox \
      --die-with-parent \
      --new-session \
      --cap-drop ALL \
      --clearenv \
      --proc /proc \
      --dev /dev \
      --tmpfs /tmp \
      --tmpfs /run \
      --tmpfs /var/tmp \
      --ro-bind /nix/store /nix/store \
      --ro-bind "$FLATPAK_INFO" /.flatpak-info \
      --symlink "${pkgs.bash}/bin/sh" /bin/sh \
      --symlink "${pkgs.coreutils}/bin/env" /usr/bin/env \
      --ro-bind "$PROXY_DIR/passwd" /etc/passwd \
      --ro-bind "$PROXY_DIR/group" /etc/group \
      --ro-bind "$SANDBOX_DIR/.machine-id" /etc/machine-id \
      --ro-bind "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt" /etc/ssl/certs/ca-certificates.crt \
      --ro-bind "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt" /etc/ssl/certs/ca-bundle.crt \
      --ro-bind-try /etc/fonts /etc/fonts \
      --ro-bind-try /var/cache/fontconfig /var/cache/fontconfig \
      --ro-bind-try /etc/resolv.conf /etc/resolv.conf \
      --ro-bind-try /etc/hosts /etc/hosts \
      --ro-bind-try /etc/nsswitch.conf /etc/nsswitch.conf \
      --ro-bind-try /etc/localtime /etc/localtime \
      --ro-bind-try /etc/zoneinfo /etc/zoneinfo \
      --ro-bind-try /etc/os-release /etc/os-release \
      --ro-bind-try /run/opengl-driver /run/opengl-driver \
      --perms 0700 --dir "$RUNTIME_DIR" \
      --bind "$SANDBOX_DIR" "$HOME" \
      --chdir "$HOME" \
      --setenv HOME "$HOME" \
      --setenv USER "$USER_NAME" \
      --setenv LOGNAME "$USER_NAME" \
      --setenv PATH "/usr/bin:/bin" \
      --setenv LANG "''${LANG:-zh_CN.UTF-8}" \
      --setenv LC_CTYPE "''${LC_CTYPE:-zh_CN.UTF-8}" \
      --setenv XDG_RUNTIME_DIR "$RUNTIME_DIR" \
      --setenv XDG_CURRENT_DESKTOP "''${XDG_CURRENT_DESKTOP:-Hyprland}" \
      --setenv XCURSOR_THEME "''${XCURSOR_THEME:-catppuccin-mocha-lavender-cursors}" \
      --setenv XCURSOR_SIZE "''${XCURSOR_SIZE:-32}" \
      --setenv XCURSOR_PATH "/etc/profiles/per-user/$USER_NAME/share/icons:/run/current-system/sw/share/icons" \
      --setenv XMODIFIERS "@im=fcitx" \
      --setenv GTK_USE_PORTAL 1 \
      "''${EXTRA_ARGS[@]}" \
      "${wechat-raw}/bin/wechat" "$@" 3<&- 4> "$INSTANCE_DIR/bwrapinfo.json"
  '';
in
pkgs.symlinkJoin {
  name = "wechat-sandboxed-${wechat-raw.version}";
  paths = [
    wechat-sandboxed
    wechat-raw
  ];
  postBuild = ''
    # 展开只读软链接目录以便安全覆盖 desktop 文件
    if [ -L "$out/share" ]; then
      rm "$out/share"
      mkdir -p "$out/share"
      for item in "${wechat-raw}"/share/*; do
        ln -s "$item" "$out/share/$(basename "$item")"
      done
    fi
    if [ -L "$out/share/applications" ]; then
      rm "$out/share/applications"
      mkdir -p "$out/share/applications"
      for item in "${wechat-raw}"/share/applications/*; do
        ln -s "$item" "$out/share/applications/$(basename "$item")"
      done
    fi

    # 覆盖 desktop 文件，指向沙箱包装脚本
    if [ -e "$out/share/applications/wechat.desktop" ]; then
      rm -f "$out/share/applications/wechat.desktop"
      cp "${wechat-raw}/share/applications/wechat.desktop" "$out/share/applications/wechat.desktop"
      chmod u+w "$out/share/applications/wechat.desktop"
      substituteInPlace "$out/share/applications/wechat.desktop" \
        --replace-fail "Exec=wechat" "Exec=$out/bin/wechat"
    fi
  '';

  meta = wechat-raw.meta // {
    description = "WeChat (Linux) with hardened whitelist bubblewrap + xdg-dbus-proxy sandbox";
    platforms = [ "x86_64-linux" ];
    mainProgram = "wechat";
  };
}
