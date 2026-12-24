{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ../fonts.nix
    ../nautilus-portal.nix
  ];

  wsl = {
    enable = true;
    defaultUser = "lin";
    startMenuLaunchers = true;
    wslConf = {
      network = {
        generateResolvConf = true;
      };
    };
  };

  nixpkgs.config.allowUnfree = true;

  time.timeZone = "Asia/Shanghai";

  nix =
    let
      flakeInputs = lib.filterAttrs (_: lib.isType "flake") inputs;
    in
    {
      settings = {
        experimental-features = [ "nix-command" "flakes" ];
        flake-registry = "";
        nix-path = config.nix.nixPath;
        trusted-users = [ "lin" ];

        auto-optimise-store = true;

        substituters = [
          "https://mirrors.tuna.tsinghua.edu.cn/nix-channels/store"
          "https://cache.nixos.org"
          "https://hyprland.cachix.org"
        ];
        trusted-public-keys = [
          "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
          "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
        ];
      };

      extraOptions = ''
        !include /home/lin/.config/nix/access-tokens.conf
      '';

      channel.enable = false;

      registry = lib.mapAttrs (_: flake: { inherit flake; }) flakeInputs;
      nixPath = lib.mapAttrsToList (n: _: "${n}=flake:${n}") flakeInputs;
      gc = {
        automatic = true;
        dates = "weekly";
        options = "--delete-older-than 7d";
      };
    };

  environment = {
    systemPackages = with pkgs; [
      git
      neovim
      wget
      docker-compose
      jar-launcher
      openvpn
      xclock
      xeyes
      gsettings-desktop-schemas
      fcitx5-gtk
      hicolor-icon-theme

      # WSLg 匹配窗口图标依据 Wayland app_id ("jetbrains-idea")，而 nixpkgs 原生只提供 "intellij-idea.desktop"
      # 提供软链接兼容包以供 WSLg rdprail-shell 识别并显示 IDEA 图标
      (pkgs.runCommand "jetbrains-idea-wslg-compat" {} ''
        mkdir -p $out/share/applications
        mkdir -p $out/share/icons/hicolor/128x128/apps
        mkdir -p $out/share/icons/hicolor/scalable/apps

        ln -s ${pkgs.intellij-idea}/share/applications/intellij-idea.desktop $out/share/applications/jetbrains-idea.desktop
        ln -s ${pkgs.intellij-idea}/share/icons/hicolor/128x128/apps/intellij-idea.png $out/share/icons/hicolor/128x128/apps/jetbrains-idea.png
        ln -s ${pkgs.intellij-idea}/share/icons/hicolor/scalable/apps/intellij-idea.svg $out/share/icons/hicolor/scalable/apps/jetbrains-idea.svg
      '')
    ];


    sessionVariables = {
      NIXOS_OZONE_WL = "1";
      XDG_SESSION_TYPE = "wayland";
    };

    variables = {
      EDITOR = "nvim";
      TERM = "xterm-256color";
      COLORTERM = "truecolor";
      GTK_THEME = "catppuccin-mocha-lavender-standard:dark";
      # GTK_IM_MODULE 不在 Wayland 环境下设置，让 GTK 应用原生走 Wayland text-input-v3 以统一 Fcitx5 皮肤
      QT_IM_MODULE = "fcitx";
      XMODIFIERS = "@im=fcitx";
      _JAVA_AWT_WM_NONREPARENTING = "1";
      LC_CTYPE = "zh_CN.UTF-8";
    };

    # 限制 WSL2 下 systemd-udevd 的 worker 数量，避免默认按高核数常驻数十个 udev-worker 占用内存
    etc."udev/udev.conf".text = ''
      children_max=4
    '';
  };

  virtualisation = {
    docker.enable = true;
  };

  users.users = {
    lin = {
      isNormalUser = true;
      extraGroups = [
        "wheel"
        "docker"
        "video"
        "render"
      ];
      linger = true;
      shell = pkgs.zsh;
    };
  };

  # 自动桥接 WSLg 的 Wayland socket 到用户运行时目录
  systemd.user.tmpfiles.rules = [
    "L+ %t/wayland-0 - - - - /mnt/wslg/runtime-dir/wayland-0"
    "L+ %t/wayland-0.lock - - - - /mnt/wslg/runtime-dir/wayland-0.lock"
  ];

  # WSLg 不会主动拉起 graphical-session.target，导致依赖它的 xdg-desktop-portal 启动失败；
  # 同时将 WSLg 的 Wayland/X11 环境变量同步给 systemd --user 与 D-Bus 激活环境，
  # 使 Nautilus / xdg-desktop-portal 等按需拉起的服务能够正常连接 WSLg 显示并支持小数缩放。
  systemd.user.services.wslg-graphical-session = {
    description = "WSLg graphical session environment";
    after = [
      "systemd-tmpfiles-setup.service"
      "dbus.socket"
    ];
    before = [
      "graphical-session-pre.target"
      "graphical-session.target"
    ];
    wants = [ "graphical-session.target" ];
    wantedBy = [ "default.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.dbus}/bin/dbus-update-activation-environment --systemd WAYLAND_DISPLAY=wayland-0 DISPLAY=:0 XDG_SESSION_TYPE=wayland XDG_CURRENT_DESKTOP=WSL";
    };
  };

  # 保留 WSL /init 提供的 wslinfo / mount.drvfs 软链，避免 usr-merge 迁移 /bin 后缺失导致 PFW 等工具无法识别运行中的 WSL VM
  system.activationScripts.wslBinLinks = {
    deps = [ "populateBin" ];
    text = ''
      ln -sf /init /bin/wslinfo
      ln -sf /init /bin/mount.drvfs
    '';
  };

  programs = {
    zsh.enable = true;
    dconf.enable = true;
    nix-ld = {
      enable = true;
      libraries = with pkgs; [
        stdenv.cc.cc.lib
        zlib
        glibc
      ];
    };
  };

  services = {
    pcscd.enable = true;
    openssh.enable = true;
  };

  i18n = {
    extraLocaleSettings = {
      LC_TIME = "en_US.UTF-8";
      LC_CTYPE = "zh_CN.UTF-8";
    };
    supportedLocales = [
      "zh_CN.UTF-8/UTF-8"
      "en_US.UTF-8/UTF-8"
    ];
  };



  # networking.nameservers = [
  #   "223.5.5.5"
  #   "223.6.6.6"
  # ];

  system.stateVersion = "24.11";
}
