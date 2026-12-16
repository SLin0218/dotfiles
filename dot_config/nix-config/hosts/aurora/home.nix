{ lib, ... }:

{
  # Aurora 使用其自带的 nixpkgs (26.11)，与 unstable home-manager 版本号略有差异
  home.enableNixpkgsReleaseCheck = false;

  # M5 Pro 14-inch (j714s) 内置屏幕为 3024x1890@120，覆写 inspiron-lin 的 2560x1600@60 配置
  wayland.windowManager.hyprland.settings.monitor = lib.mkForce [
    {
      output = "eDP-1";
      mode = "preferred";
      position = "0x0";
      scale = "2";
    }
    {
      output = "";
      mode = "preferred";
      position = "auto";
      scale = "auto";
    }
  ];
}
