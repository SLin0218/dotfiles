{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ../common.nix
    ./modules/hyprland.nix
    ./modules/browser.nix
    ./modules/noctalia.nix
    ./modules/hypr.nix
    ./modules/music.nix
    ./modules/lang.nix
  ];

  home = {
    homeDirectory = "/home/lin";
  };

  home.packages = lib.filter (p: p != null) (with pkgs; [
    # gui
    inkscape
    wechat
    antigravity-ide-fhs
    google-antigravity-cli
    qoder-cli-cn
    qoder-cn

    (if stdenv.hostPlatform.system == "x86_64-linux" then jadx else null)
    frida-tools

    # linux cli
    tproxy
    zip
    unzip
    brightnessctl
    satty
    grim
    slurp
    imagemagick
    wl-clipboard
    libnotify
    libsecret
    pinentry-qt
    pinentry-fprint-ui
  ]);

  home.sessionVariables = {
    _JAVA_AWT_WM_NONREPARENTING = "1";
    __ETC_ZSHRC_SOURCED = "1";
    # 修复 XWayland 程序在 force_zero_scaling 下的缩放
    #GDK_SCALE = "2";
    #QT_SCALE_FACTOR = "2";
    # JAVA_TOOL_OPTIONS = "-Dsun.java2d.uiScale=2.0";
  };

  programs = {
    obs-studio = {
      enable = true;
      plugins = with pkgs.obs-studio-plugins; [
        wlrobs
        obs-backgroundremoval
        obs-pipewire-audio-capture
        obs-vaapi
        obs-gstreamer
        obs-vkcapture
      ];
    };
  };

  services.hyprpolkitagent.enable = true;

  # 已改由 Noctalia 原生剪贴板历史接管
  # services.cliphist = {
  #   enable = true;
  # };

  systemd.user.startServices = "sd-switch";
}
