{
  config,
  pkgs,
  lib,
  ...
}:
{
  imports = [
    ../common.nix
    ../modules/lang.nix
  ];

  programs.brave = {
    enable = true;

    # 命令行启动参数
    commandLineArgs = [
      "--ozone-platform=wayland"
      "--enable-features=TouchpadMemoryPressureMonitor" # 内存优化
      "--force-dark-mode" # 启用深色模式
    ];

  };
  home = {
    homeDirectory = "/home/lin";
    packages = with pkgs; [
      jadx
      zip
      unzip
      wl-clipboard
      xclip
      tproxy
      antigravity-ide-fhs
      google-antigravity-cli
      qoder-cli-cn
      qoder-cn
      qqmusic
      drawio
    ];
  };

  # 使用 3lelele/wslg 补丁版 WSLg 时已启用 allow-external=true 与 text-input-v3 桥接，
  # fcitx5 可作为 Wayland 原生输入法正常运行。
  # 随 default.target 自启动，并注入 Wayland 与 Display 环境变量。
  systemd.user.services.fcitx5-daemon = {
    Unit = {
      Description = "Fcitx5 input method editor";
      PartOf = lib.mkForce [ ];
      After = lib.mkForce [ ];
    };
    Service = {
      ExecStart = lib.mkForce "${config.i18n.inputMethod.package}/bin/fcitx5";
      Environment = [
        "WAYLAND_DISPLAY=wayland-0"
        "DISPLAY=:0"
        "XDG_RUNTIME_DIR=/run/user/1000"
      ];
      Restart = "on-failure";
    };
    Install = {
      WantedBy = lib.mkForce [ "default.target" ];
    };
  };

  # WSL 没有 PAM 登录流程，gnome-keyring 不会自动启动/解锁；而 Qoder 等
  # Chromium/Electron 应用依赖 org.freedesktop.secrets 持久化登录凭证。
  # 这里以空密码创建并解锁 login keyring，随用户会话自启动。
  systemd.user.services.gnome-keyring = {
    Unit = {
      Description = "GNOME Keyring daemon (secrets)";
    };
    Service = {
      Type = "simple";
      ExecStart = pkgs.writeShellScript "gnome-keyring-daemon-start" ''
        printf '\n' | exec ${pkgs.gnome-keyring}/bin/gnome-keyring-daemon --foreground --unlock --replace --components=secrets
      '';
      Restart = "on-failure";
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };

  systemd.user.startServices = "sd-switch";
}
