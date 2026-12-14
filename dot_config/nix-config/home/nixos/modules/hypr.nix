{ ... }: {
  services.hypridle = {
    enable = true;
    settings = {
      general = {
        # 锁屏交由 Noctalia 原生接管；挂起前锁屏由 Noctalia lockscreen.lock_before_suspend 负责，避免双重 sleep inhibit 冲突
        lock_cmd = "noctalia msg session lock";
        # 使用 Noctalia 原生 Wayland 输出电源控制（严格幂等，不会误触发 toggle）
        after_sleep_cmd = "noctalia msg dpms-on";
      };

      listener = [
        {
          timeout = 600; # 10 分钟无操作自动锁屏
          on-timeout = "loginctl lock-session";
        }
        {
          timeout = 630; # 10.5 分钟关闭屏幕
          on-timeout = "noctalia msg dpms-off";
          on-resume = "noctalia msg dpms-on";
        }
        {
          timeout = 1800; # 30 分钟无操作自动挂起（30 分钟后自动转入磁盘休眠）
          on-timeout = "systemctl suspend-then-hibernate";
        }
      ];
    };
  };
}
