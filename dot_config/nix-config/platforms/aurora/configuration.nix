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
        ];
        extra-trusted-public-keys = [
          "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
          "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
        ];
      };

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
      docker-compose
      virt-manager
      qemu
      libvirt
      dnsmasq
      bridge-utils
      jar-launcher
    ];

    variables.EDITOR = "nvim";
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
    gnome.gnome-keyring.enable = true;
  };

  # TTY1 密码登录时自动解锁 gnome-keyring；关闭 login PAM 层指纹避免与 Noctalia 锁屏冲突
  security.pam.services.login = {
    enableGnomeKeyring = true;
    fprintAuth = false;
  };

  programs = {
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
