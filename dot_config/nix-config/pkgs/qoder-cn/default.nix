{ pkgs }:

let
  pname = "qoder-cn";
  version = "0.6.6";

  src = pkgs.fetchurl {
    url = "https://qoder-app.oss-cn-beijing.aliyuncs.com/qoder-app/releases/${version}/Qoder-CN-linux-amd64.deb";
    hash = "sha256-wN51W2q4IL4/jixdeD0B29TzmUjC/Kzjdcw76CMEt9Y=";
  };

  qoder-cn-unwrapped = pkgs.stdenv.mkDerivation {
    pname = "${pname}-unwrapped";
    inherit version src;

    nativeBuildInputs = [
      pkgs.dpkg
      pkgs.python3
    ];

    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;
    dontPatchELF = true;

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      dpkg-deb -x $src $out
      # WSLg 无 zwp_linux_dmabuf_v1 时 Electron 43 的 show:false + ready-to-show 会与
      # wl_shm 软件合成器互等死锁导致永远不发 get_xdg_surface；等长替换主窗口为 show:!0 打破死锁
      python3 - "$out/opt/Qoder-CN/resources/app.asar" <<'PY'
      import re, sys
      p = sys.argv[1]
      with open(p, "rb") as f:
          data = f.read()
      patched, n = re.subn(rb"(displayName,show:!)1(,)", rb"\g<1>0\g<2>", data, count=1)
      if n == 1:
          with open(p, "wb") as f:
              f.write(patched)
          print("qoder-cn: patched main window show:!1 -> show:!0 for Wayland")
      else:
          print("qoder-cn: warning: main window show:!1 pattern not found", file=sys.stderr)
      PY
      runHook postInstall
    '';
  };
in
pkgs.buildFHSEnv {
  name = pname;

  targetPkgs =
    p:
    with p;
    [
      qoder-cn-unwrapped
      # Electron / Chromium 核心依赖
      alsa-lib
      at-spi2-atk
      at-spi2-core
      atk
      cairo
      cups
      dbus
      expat
      fontconfig
      freetype
      gdk-pixbuf
      glib
      gtk3
      libappindicator-gtk3
      libdbusmenu
      libdrm
      libgbm
      libglvnd
      libnotify
      libpulseaudio
      libsecret
      libuuid
      libxkbcommon
      mesa
      nspr
      nss
      pango
      pipewire
      stdenv.cc.cc.lib
      systemd
      vulkan-loader
      wayland
      xdg-utils
      zlib
      # X11 / XWayland 依赖
      libx11
      libxscrnsaver
      libxcomposite
      libxcursor
      libxdamage
      libxext
      libxfixes
      libxi
      libxrandr
      libxrender
      libxtst
      libxcb
      libxshmfence
      libxkbfile
      # 运行时常用工具
      bash
      coreutils
      git
      gnugrep
      nodejs
      ripgrep
    ];

  runScript = pkgs.writeShellScript "qoder-cn-runner" ''
    APP_BIN=""
    for candidate in \
      "${qoder-cn-unwrapped}/opt/Qoder-CN/qoder-cn" \
      "${qoder-cn-unwrapped}/opt/Qoder-CN/Qoder-CN" \
      "${qoder-cn-unwrapped}/usr/share/qoder-cn/qoder-cn" \
      "${qoder-cn-unwrapped}/usr/bin/qoder-cn"; do
      if [ -x "$candidate" ]; then
        APP_BIN="$candidate"
        break
      fi
    done

    if [ -z "$APP_BIN" ]; then
      APP_BIN="$(find "${qoder-cn-unwrapped}/opt" -maxdepth 2 -type f -executable -name '*qoder*' -o -name '*Qoder*' 2>/dev/null | head -n1)"
    fi

    if [ -z "$APP_BIN" ]; then
      echo "qoder-cn: failed to locate executable under ${qoder-cn-unwrapped}" >&2
      exit 1
    fi

    # 默认兼容无 SUID sandbox 环境与 gnome-keyring 凭证持久化
    # 已对 app.asar 主窗口打 show:!0 补丁打破 WSLg wl_shm 下的 ready-to-show 死锁，
    # WSLg 与原生 Linux Wayland 桌面均可直接使用 Wayland + IME
    EXTRA_ARGS=("--no-sandbox" "--password-store=gnome-libsecret")
    if [ -n "''${WAYLAND_DISPLAY:-}" ]; then
      EXTRA_ARGS+=("--ozone-platform=wayland" "--enable-wayland-ime")
    fi

    exec "$APP_BIN" "''${EXTRA_ARGS[@]}" "$@"
  '';

  extraInstallCommands = ''
    if [ -d "${qoder-cn-unwrapped}/usr/share/icons" ]; then
      mkdir -p $out/share/icons
      cp -r "${qoder-cn-unwrapped}/usr/share/icons/." "$out/share/icons/"
    fi
    if [ -d "${qoder-cn-unwrapped}/usr/share/pixmaps" ]; then
      mkdir -p $out/share/pixmaps
      cp -r "${qoder-cn-unwrapped}/usr/share/pixmaps/." "$out/share/pixmaps/"
    fi
    if [ -d "${qoder-cn-unwrapped}/usr/share/applications" ]; then
      mkdir -p $out/share/applications
      cp -r "${qoder-cn-unwrapped}/usr/share/applications/." "$out/share/applications/"
      for f in "$out"/share/applications/*.desktop; do
        if [ -f "$f" ]; then
          chmod u+w "$f"
          sed -i -E "s|^Exec=.*|Exec=$out/bin/qoder-cn %U|" "$f"
        fi
      done
    fi
  '';

  meta = with pkgs.lib; {
    description = "Qoder CN - Agentic Coding IDE (Mainland China Edition)";
    homepage = "https://qoder.cn";
    license = licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "qoder-cn";
  };
}
