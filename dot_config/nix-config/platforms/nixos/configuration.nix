{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ./modules/mihomo.nix
    ./modules/keyd.nix
    ./modules/refind.nix
    ../fonts.nix
  ];

  nixpkgs.config.allowUnfree = true;

  # 加载 Dell 专用的内核模块
  boot.kernelPackages = pkgs.linuxPackages_latest;
  boot.kernelModules = [
    "coretemp"
    "dell_smm_hwmon"
  ];
  # 为模块添加参数以强制启用（部分 Dell 机型需要）
  boot.extraModprobeConfig = ''
    options dell_smm_hwmon ignore_dmi=1

    # 允许 Intel HDA 音频控制器进入低功耗 D3 状态，避免阻塞 Alder Lake s2idle (S0ix) 深度待机
    options snd-hda-intel power_save=1 power_save_controller=Y
  '';

  environment.sessionVariables = {
    # 告诉应用在 Wayland 下运行，避免回退到 Xwayland 导致协商失败
    NIXOS_OZONE_WL = "1";
    GDK_BACKEND = "wayland";
    QT_QPA_PLATFORM = "wayland;xcb";
    QT_WAYLAND_DISABLE_WINDOWDECORATION = "1";
    LIBVA_DRIVER_NAME = "iHD";
  };

  # 开启硬件绘图支持
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver # 核心：适用于 Broadwell 及以后的 iHD 驱动
      vpl-gpu-rt # 适用于 Alder Lake+ 的 QuickSync 视频处理
      libvdpau-va-gl # 可选：让 VDPAU 应用也能用 VA-API
    ];
  };

  networking = {
    networkmanager = {
      enable = true;
    };

    nftables = {
      enable = true;
    };
  };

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
          "https://noctalia.cachix.org"
          "https://eval-exec.cachix.org"
          "https://nix-wpe-webkit.cachix.org"
        ];
        trusted-public-keys = [
          "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
          "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
          "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
          "eval-exec.cachix.org-1:xvopUI7X7+Vt1gaSsWJ0PQFPP66vs8v5iIaz6boxf64="
          "nix-wpe-webkit.cachix.org-1:ItCjHkz1Y5QcwqI9cTGNWHzcox4EqcXqKvOygxpwYHE="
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
      # sing-box
      mihomo
      tproxy
      keyd
      lm_sensors # 传感器驱动

      docker-compose

      virt-manager # 图形化虚拟机管理器
      qemu # QEMU 模拟器后端
      libvirt # 虚拟化 API
      dnsmasq # 默认网络 NAT 所需的依赖
      bridge-utils # 网桥工具包

      jar-launcher
    ];

    variables.EDITOR = "nvim";
  };

  virtualisation = {
    docker.enable = true;
    libvirtd = {
      enable = true;
      # 可选：如果希望 libvirt 使用 qemu-bridge-helper 启用网桥联网，需额外配置
      # qemu.vhostUserPackages = [ pkgs.qemu ];
    };
  };

  users.users = {
    lin = {
      isNormalUser = true;
      extraGroups = [
        "wheel"
        "video"
        "networkmanager"
        "audio"
        "docker"
        "etc"
        "keyd"
        "input"
        "libvirtd"
      ];
      shell = pkgs.zsh;
    };
  };

  hardware.bluetooth.enable = true;

  # 叠加高优先级 zram 压缩内存，降低日常内存峰值卡顿与 SSD 写入（不影响 /swap/swapfile 磁盘休眠）
  zramSwap = {
    enable = true;
    memoryPercent = 25;
    priority = 100;
  };

  services = {
    openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };
    thermald.enable = true;
    fwupd.enable = true;
    gvfs.enable = true;
    udisks2.enable = true;
    btrfs.autoScrub = {
      enable = true;
      interval = "monthly";
      fileSystems = [ "/" ];
    };
    upower.enable = true;
    power-profiles-daemon.enable = true;
    fprintd.enable = true;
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

    # 显式配置合盖与电源键策略：先 s2idle 快速挂起，超时后自动转入 0 耗电磁盘休眠 (Hibernate)
    logind.settings.Login = {
      HandleLidSwitch = "suspend-then-hibernate";
      HandleLidSwitchExternalPower = "suspend-then-hibernate";
      HandleLidSwitchDocked = "ignore";
      HandlePowerKey = "suspend-then-hibernate";
      HandlePowerKeyLongPress = "poweroff";
    };
  };

  systemd.sleep.settings.Sleep = {
    AllowSuspend = "yes";
    AllowHibernation = "yes";
    AllowSuspendThenHibernate = "yes";
    HibernateDelaySec = "30m";
  };

  # TTY1 密码登录时自动解锁 gnome-keyring；关闭 login 指纹避免绕过密码导致 keyring 保持锁定，
  # 同时 Noctalia 锁屏的密码认证也走 login PAM，关闭 PAM 层 fprintAuth 可避免与 Noctalia 原生并行指纹冲突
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
    gpu-screen-recorder.enable = true;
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
      LC_TIME = "en_US.UTF-8"; # 或者 "zh_CN.UTF-8"
    };
    supportedLocales = [
      "zh_CN.UTF-8/UTF-8"
      "en_US.UTF-8/UTF-8"
    ];
  };

  system.stateVersion = "24.11";
}
