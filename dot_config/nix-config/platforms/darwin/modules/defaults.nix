{ ... }:

{
  # 声明式接管 macOS 系统底层行为（对应 `defaults write`）
  # 修改后通过 `sudo darwin-rebuild switch --flake ~/.config/nix-config` 生效
  system.defaults = {
    NSGlobalDomain = {
      # 主题外观
      AppleInterfaceStyle = "Dark";

      # 键盘手感（面向 Vim / Emacs / 终端）
      ApplePressAndHoldEnabled = false; # 禁用长按出重音符号弹窗，允许持续连按
      KeyRepeat = 2; # 极速按键重复（30ms）
      InitialKeyRepeat = 15; # 缩短首次触发重复的等待时间（225ms）
      AppleKeyboardUIMode = 2; # Sonoma+ 开启全键盘控制（Tab 可在所有控件间切换）

      # 关闭会干扰代码与中英文混排的自动纠错/替换
      NSAutomaticCapitalizationEnabled = false;
      NSAutomaticDashSubstitutionEnabled = false;
      NSAutomaticPeriodSubstitutionEnabled = false;
      NSAutomaticQuoteSubstitutionEnabled = false;
      NSAutomaticSpellingCorrectionEnabled = false;

      # 窗口操作与去动画（类 Linux WM 手感）
      NSWindowShouldDragOnGesture = true; # 按住 Ctrl + Cmd 可拖拽窗口任意区域移动
      NSAutomaticWindowAnimationsEnabled = false; # 关闭窗口打开/关闭弹性动画
      NSWindowResizeTime = 0.001; # 窗口/弹窗缩放瞬时完成

      # 文件与对话框细节
      AppleShowAllExtensions = true; # 始终显示所有文件扩展名
      NSDocumentSaveNewDocumentsToCloud = false; # 默认保存到本地磁盘而非 iCloud
      NSNavPanelExpandedStateForSaveMode = true; # 默认展开保存对话框
      NSNavPanelExpandedStateForSaveMode2 = true;
      PMPrintingExpandedStateForPrint = true; # 默认展开打印对话框
      PMPrintingExpandedStateForPrint2 = true;

      # 保持原生顶部菜单栏常显
      _HIHideMenuBar = false;
    };

    dock = {
      # 极简、零延迟隐藏 Dock
      autohide = true;
      autohide-delay = 0.0;
      autohide-time-modifier = 0.0;
      show-recents = false;
      launchanim = false;
      mineffect = "scale";
      expose-animation-duration = 0.1;
      tilesize = 44;
      magnification = false;

      # 为多工作区和平铺 WM（AeroSpace / yabai）铺路
      mru-spaces = false; # 禁止系统按最近使用自动打乱 Spaces 顺序
      expose-group-apps = true; # Mission Control 按应用分组（AeroSpace 推荐）

      # 如需彻底清空 Dock 常驻图标（全靠 Raycast 启动），取消下方注释：
      # persistent-apps = [ ];
    };

    finder = {
      AppleShowAllExtensions = true;
      AppleShowAllFiles = true; # 显示隐藏文件（dotfiles）
      ShowPathbar = true; # 显示底部路径栏
      ShowStatusBar = true; # 显示底部状态栏
      _FXShowPosixPathInTitle = true; # 标题栏显示完整 POSIX 路径
      _FXSortFoldersFirst = true; # 文件夹始终排在前面
      FXDefaultSearchScope = "SCcf"; # 搜索默认限定当前目录
      FXEnableExtensionChangeWarning = false; # 修改扩展名时不弹警告
      FXPreferredViewStyle = "Nlsv"; # 默认列表视图（"clmv" 为分栏，"icnv" 为图标）
      QuitMenuItem = true; # 允许 Cmd+Q 彻底退出 Finder

      # 如需隐藏桌面所有图标，取消下方注释：
      # CreateDesktop = false;
    };

    spaces = {
      # 每个显示器拥有独立工作区（多屏与平铺 WM 必备）
      spans-displays = false;
    };

    WindowManager = {
      GloballyEnabled = false; # 关闭台前调度（Stage Manager）
      EnableStandardClickToShowDesktop = false; # 禁止点击壁纸自动弹开所有窗口
      EnableTiledWindowMargins = false; # 移除原生分屏时的多余边距
    };

    screencapture = {
      disable-shadow = true; # 窗口截图去除巨大阴影
      type = "png";
      # 如需统一截图目录，先创建目录后取消注释：
      # location = "~/Pictures/Screenshots";
    };

    desktopservices = {
      # 禁止在网络共享目录与外置 USB 磁盘写入 .DS_Store
      DSDontWriteNetworkStores = true;
      DSDontWriteUSBStores = true;
    };

    # 用于写入 nix-darwin 未内置的任意 defaults 键值
    CustomUserPreferences = {
      "com.apple.AdLib" = {
        allowApplePersonalizedAdvertising = false;
      };
    };
  };
}
