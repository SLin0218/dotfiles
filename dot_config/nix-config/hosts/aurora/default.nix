{ lib, ... }:

{
  networking.hostName = "aurora";

  # 保留 Aurora 默认 GNOME/GDM 作为登录管理器和备用桌面，同时启用 Hyprland 会话
  aurora.desktop = "gnome";
  aurora.firstboot.passwordHooks = false;

  system.stateVersion = "26.05";

  # M5 Pro (j714s) 分区 UUID，由 Aurora 安装器生成，不可随意改动
  aurora.imageLayout = lib.mkForce {
    rootUUID = "d88beba4-826d-5e1e-bba8-b632ccfa92c4";
    bootUUID = "2025cecd-807c-5835-9ad4-e547cfdeb279";
    efiUUID = "64AA-96A5";
  };
}
