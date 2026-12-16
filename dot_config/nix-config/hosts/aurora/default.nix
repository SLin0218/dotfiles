{ lib, ... }:

{
  networking.hostName = "aurora";

  # 仅保留 Aurora 硬件底座（移除 GNOME/GDM），由 Hyprland + noctalia-greeter 提供桌面与登录
  aurora.desktop = "minimal";
  aurora.firstboot.passwordHooks = false;

  system.stateVersion = "26.05";

  # 仅当前 Mac (aurora) 调换物理 Fn 与左 Ctrl 键位（hid_apple 内核模块参数）
  boot.extraModprobeConfig = ''
    options hid_apple swap_fn_leftctrl=1
  '';
  boot.kernelParams = [ "hid_apple.swap_fn_leftctrl=1" ];
  systemd.tmpfiles.rules = [
    "w /sys/module/hid_apple/parameters/swap_fn_leftctrl - - - - 1"
  ];

  # M5 Pro (j714s) 分区 UUID，由 Aurora 安装器生成，不可随意改动
  aurora.imageLayout = lib.mkForce {
    rootUUID = "d88beba4-826d-5e1e-bba8-b632ccfa92c4";
    bootUUID = "2025cecd-807c-5835-9ad4-e547cfdeb279";
    efiUUID = "64AA-96A5";
  };
}
