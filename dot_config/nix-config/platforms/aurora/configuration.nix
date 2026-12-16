{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ../nixos/modules/mihomo.nix
    ../nixos/modules/keyd.nix
    ../fonts.nix
  ];

  nixpkgs.config.allowUnfree = true;

  environment.sessionVariables = {
    # 告诉应用在 Wayland 下运行，避免回退到 Xwayland 导致协商失败
    NIXOS_OZONE_WL = "1";
    GDK_BACKEND = "wayland";
  };

  networking = {
    networkmanager.enable = true;
    nftables.enable = true;
    firewall.allowedTCPPorts = [ 22 ];
  };

  time.timeZone = "Asia/Shanghai";

  nix =
    let
      flakeInputs = lib.filterAttrs (n: v: n != "nixpkgs" && lib.isType "flake" v) inputs;
    in
    {
      settings = {
        experimental-features = [ "nix-command" "flakes" ];
        trusted-users = [ "lin" ];
        auto-optimise-store = true;

        # 使用 extra-* 保留 Aurora 默认的 aurorasilicon.org 二进制缓存
        extra-substituters = [
          "https://mirrors.tuna.tsinghua.edu.cn/nix-channels/store"
          "https://hyprland.cachix.org"
          "https://noctalia.cachix.org"
          "https://eval-exec.cachix.org"
          "https://nix-wpe-webkit.cachix.org"
        ];
        extra-trusted-public-keys = [
          "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
          "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
          "eval-exec.cachix.org-1:xvopUI7X7+Vt1gaSsWJ0PQFPP66vs8v5iIaz6boxf64="
          "nix-wpe-webkit.cachix.org-1:ItCjHkz1Y5QcwqI9cTGNWHzcox4EqcXqKvOygxpwYHE="
        ];
      };

      extraOptions = ''
        !include /home/lin/.config/nix/access-tokens.conf
      '';

      registry = lib.mapAttrs (_: flake: { inherit flake; }) flakeInputs;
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
      mihomo
      tproxy
      keyd
      libinput
      docker-compose
      virt-manager
      qemu
      libvirt
      dnsmasq
      bridge-utils
      jar-launcher
    ];

    variables.EDITOR = "nvim";

    # 修复 keyd 虚拟键盘导致 libinput 打字防误触 (DWT) 失效，并收紧 Apple MTP 掌托防误触阈值
    # 使用 lib.mkForce 覆盖 nixos-aurora 默认仅面向 j700 的软链（下方同时保留 j700 原规则）
    etc."libinput/local-overrides.quirks" = lib.mkForce {
      text = ''
        [Keyd Virtual Keyboard]
        MatchUdevType=keyboard
        MatchName=keyd virtual keyboard
        AttrKeyboardIntegration=internal

        [Apple MacBook Pro 14 MTP Touchpad]
        MatchUdevType=touchpad
        MatchName=Apple*MTP*
        MatchVendor=0x05AC
        AttrSizeHint=130x80
        AttrTouchSizeRange=150:130
        AttrPalmSizeThreshold=800

        [Apple MacBook Neo Touchpad]
        MatchUdevType=touchpad
        MatchName=Apple*MTP*
        MatchVendor=0x05AC
        MatchDeviceTree=*j700*
        AttrPalmSizeThreshold=0
      '';
    };
  };

  virtualisation = {
    docker.enable = true;
    libvirtd.enable = true;
  };

  users.users.lin = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "video"
      "networkmanager"
      "audio"
      "docker"
      "keyd"
      "input"
      "libvirtd"
    ];
    shell = pkgs.zsh;
  };

  services = {
    openssh.enable = true;
    gvfs.enable = true;
    udisks2.enable = true;
    power-profiles-daemon.enable = true;
    gnome.gnome-keyring.enable = true;

    # Noctalia 原生 Wayland 登录界面（基于 greetd，复用 login PAM 自动解锁 gnome-keyring）
    displayManager.noctalia-greeter = {
      enable = true;
      passwordlessSyncUsers = [ "lin" ];
      cursorTheme = {
        package = pkgs.catppuccin-cursors.mochaLavender;
        name = "catppuccin-mocha-lavender-cursors";
      };
      settings = {
        user.default = "lin";
        appearance = {
          scheme = "Synced";
          theme_mode = "dark";
          corner_radius_scale = 1.0;
        };
        keyboard.layout = "us";
      };
    };
  };

  # 规避 nixos-aurora boot-splash.nix 在 aurora.desktop = "minimal" (关闭 plymouth) 时
  # 仍生成无 ExecStart 的空 plymouth-start.service 导致 nixos-rebuild switch 失败 (exit 4)
  systemd.services.plymouth-start.enable = false;
  boot.initrd.systemd.services.plymouth-start.enable = false;

  # 密码登录时自动解锁 gnome-keyring；关闭 login PAM 层指纹避免与 Noctalia 锁屏冲突
  security.pam.services.login = {
    enableGnomeKeyring = true;
    fprintAuth = false;
  };

  programs = {
    dconf.enable = true;
    hyprland = {
      enable = true;
      package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
      portalPackage =
        inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
    };
    zsh.enable = true;
    nix-ld = {
      enable = true;
      libraries = with pkgs; [
        stdenv.cc.cc.lib
        zlib
        glibc
      ];
    };
  };

  xdg.portal = {
    enable = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
    ];
  };

  i18n = {
    extraLocaleSettings = {
      LC_TIME = "en_US.UTF-8";
    };
    supportedLocales = [
      "zh_CN.UTF-8/UTF-8"
      "en_US.UTF-8/UTF-8"
    ];
  };
}
