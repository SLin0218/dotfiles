{ ... }: {
  programs.brave = {
    enable = true;

    # 命令行启动参数
    commandLineArgs = [
      "--enable-features=TouchpadMemoryPressureMonitor,TouchpadOverscrollHistoryNavigation" # 内存优化 + 触控板双指前进/后退
      "--ozone-platform-hint=auto" # Wayland 自动支持 (对 Hyprland 非常重要)
      "--force-dark-mode" # 启用深色模式
    ];

  };
}
