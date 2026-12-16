{ lib, ... }:

{
  # Aurora 使用其自带的 nixpkgs (26.11)，与 unstable home-manager 版本号略有差异
  home.enableNixpkgsReleaseCheck = false;

  # M5 Pro 14-inch (j714s) 内置屏幕为 3024x1964@120（含 74px 刘海区，2x 缩放下逻辑分辨率 1512x982，刘海高 37px）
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

  # 启用 Noctalia 纯黑深色背景（#000000，保留 Catppuccin 前景与强调色），
  # 配合 MacBook Pro Mini-LED 屏幕让顶部状态栏与物理刘海彻底融为一体
  programs.noctalia.settings.theme.pure_black_dark = true;

  # 定义与刘海等宽的居中占位组件（14" MBP 刘海逻辑宽约 185px，留足安全余量设 210px），
  # 并限制 active_window 最大宽度，确保顶栏左右内容严格跳过物理刘海区域
  programs.noctalia.settings.widget = {
    notch_spacer = {
      type = "spacer";
      length = 210;
      interactive = false;
    };
    active_window = {
      max_length = 220.0;
    };
  };

  # 仅针对 MacBook 内置刘海屏 eDP-1 覆写顶部状态栏（外接屏与 inspiron-lin 保持悬浮圆角栏）：
  # 方案 A（纯黑通栏融刘海）：高 37px 贴顶全宽纯黑，左右内边距 20px 与窗口 gaps_out 对齐，center 用 210px 占位严格避开刘海
  programs.noctalia.settings.bar.main.monitor."eDP-1" = {
    thickness = 37;
    margin_edge = 0;
    margin_ends = 0;
    radius = 0;
    concave_edge_corners = false;
    shadow = false;
    background_opacity = 1.0;
    compositor_blur = false;
    capsule = false;
    padding = 20;
    widget_spacing = 6;
    panel_overlap = 1;
    start = [
      "workspaces"
      "active_window"
    ];
    center = [ "notch_spacer" ];
    end = [
      "weather"
      "tray"
      "brightness"
      "volume"
      "battery"
      "network"
      "bluetooth"
      "notifications"
      "clock"
      "control-center"
    ];
  };

  # 控制中心吸附在顶部状态栏正中（从纯黑刘海正下方滑出，视觉上像灵动岛展开）
  programs.noctalia.settings.shell.panel = {
    control_center_placement = "attached";
    control_center_position = "top_center";
    session_placement = "attached";
    session_position = "top_right";
    wallpaper_placement = "attached";
    wallpaper_position = "center";
  };
}
