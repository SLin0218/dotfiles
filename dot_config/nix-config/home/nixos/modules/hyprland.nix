{ inputs, pkgs, lib, ...}:
let
  hyprlandPkg = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;

  toggleApp = pkgs.writeShellScript "toggle-app" ''
    HYPRCTL="${hyprlandPkg}/bin/hyprctl"
    GREP="${pkgs.gnugrep}/bin/grep"
    APP_CLASS="$1"
    LAUNCH_CMD="$2"

    if "$HYPRCTL" clients | "$GREP" -q "class: $APP_CLASS"; then
        "$HYPRCTL" dispatch "hl.dsp.focus({ window = 'class:$APP_CLASS' })"
    else
        "$HYPRCTL" dispatch "hl.dsp.exec_cmd('$LAUNCH_CMD')"
    fi
  '';

  screenshotRegion = pkgs.writeShellScript "screenshot-region" ''
    set -euo pipefail
    OUT_DIR="$HOME/Pictures/Screenshots"
    mkdir -p "$OUT_DIR"
    GEOM="$(${pkgs.slurp}/bin/slurp)" || exit 0
    [ -n "$GEOM" ] || exit 0
    ${pkgs.grim}/bin/grim -g "$GEOM" -t ppm - | ${pkgs.satty}/bin/satty -f - -o "$OUT_DIR/$(date +%Y-%m-%d_%H-%M-%S).png"
  '';

  toLua = x: lib.generators.mkLuaInline (lib.generators.toLua {} x);
in
{

  wayland.windowManager.hyprland = {
    enable = true;
    configType = "lua";
    # set the flake package
    package = hyprlandPkg;
    portalPackage = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
    settings = {

      mod._var = "SUPER";

      monitor = [
        {
          output = "eDP-1";
          mode = "2560x1600@60";
          position = "0x0";
          scale = "1.6";
        }
        {
          output = "HDMI-A-1";
          mode = "preferred";
          position = "0x-1440";
          scale = "auto";
        }
      ];

      config = [
        {
          input = {
            kb_layout  = "us";
            touchpad = {
              natural_scroll = true;
              scroll_factor = 0.5;
              clickfinger_behavior = true;
              disable_while_typing = true;
              tap_to_click = false;
              tap_and_drag = false;
            };
            natural_scroll = false;
          };
        }
        {
          general = {
            gaps_in = 5;
            gaps_out = 20;
            border_size = 2;
            col = {
              active_border = (lib.generators.mkLuaInline "colors.lavender");
              inactive_border = "rgba(595959aa)";
            };
            resize_on_border = false;
            allow_tearing = false;
            layout = "dwindle";
          };
        }
        {
          decoration = {
             rounding = 5;
             rounding_power = 2;
             active_opacity = 1.0;
             inactive_opacity = 1.0;
             shadow = {
                 enabled = true;
                 range = 4;
                 render_power = 3;
                 color = "rgba(1a1a1aee)";
             };
             blur = {
                 enabled = true;
                 size = 3;
                 passes = 1;
                 vibrancy = 0.1696;
             };
          };
        }
        {
          dwindle = {
            preserve_split = true;
          };
        }
        {
          master = {
            new_status = "master";
          };
        }
        {
          misc = {
            force_default_wallpaper = -1;
            disable_hyprland_logo = true;
            key_press_enables_dpms = true;
            mouse_move_enables_dpms = true;
          };
        }
        {
          gestures = {
            workspace_swipe_distance = 320;
            workspace_swipe_cancel_ratio = 0.25;
            workspace_swipe_min_speed_to_force = 15;
            workspace_swipe_invert = true;
          };
        }
        {
          xwayland = {
            force_zero_scaling = true;
          };
        }
      ];

      gesture = [
        # 三指左右滑：1:1 跟手切换工作区
        {
          fingers = 3;
          direction = "horizontal";
          action = "workspace";
        }
        # 三指上滑：打开 Noctalia 启动器
        {
          fingers = 3;
          direction = "up";
          action = lib.generators.mkLuaInline "function() hl.exec_cmd('noctalia msg panel-toggle launcher') end";
        }
        # 三指下滑：切换当前窗口伪全屏（最大化，保留顶部状态栏避免遮挡刘海）
        {
          fingers = 3;
          direction = "down";
          action = "fullscreen";
          mode = "maximized";
        }
        # 四指上滑：打开 Noctalia 控制中心
        {
          fingers = 4;
          direction = "up";
          action = lib.generators.mkLuaInline "function() hl.exec_cmd('noctalia msg panel-toggle control-center') end";
        }
        # 四指下滑：切换当前窗口浮动
        {
          fingers = 4;
          direction = "down";
          action = "float";
        }
        # 三指捏合：光标缩放
        {
          fingers = 3;
          direction = "pinch";
          action = "cursor_zoom";
        }
      ];

      curve = [
        # 原生物理弹簧（Hyprland 0.57+）：类 macOS / iOS 阻尼质感
        { _args = [ "macSpring"          (toLua { type = "spring"; mass = 1; stiffness = 380; damping = 34; }) ]; }
        { _args = [ "macSpringMove"      (toLua { type = "spring"; mass = 1; stiffness = 440; damping = 38; }) ]; }
        { _args = [ "macSpringWorkspace" (toLua { type = "spring"; mass = 1; stiffness = 320; damping = 34; }) ]; }

        # 辅助贝塞尔曲线：用于退场、淡入淡出、边框与图层
        { _args = [ "easeOutExpo"        (toLua { type = "bezier"; points = [ [0.16 1] [0.30 1] ]; }) ]; }
        { _args = [ "easeOutQuart"       (toLua { type = "bezier"; points = [ [0.25 1] [0.50 1] ]; }) ]; }
        { _args = [ "macOut"             (toLua { type = "bezier"; points = [ [0.22 1] [0.36 1] ]; }) ]; }
      ];

      animation = [
        { _args = [ (toLua { leaf =           "global"; enabled = true; speed =  10; bezier =            "default"; }) ]; }
        { _args = [ (toLua { leaf =           "border"; enabled = true; speed =   4; bezier =        "easeOutExpo"; }) ]; }

        # 窗口：打开/重排用物理弹簧轻盈落位，关闭用干脆的贝塞尔微缩淡出
        { _args = [ (toLua { leaf =          "windows"; enabled = true; speed =   4; spring =          "macSpring"; }) ]; }
        { _args = [ (toLua { leaf =        "windowsIn"; enabled = true; speed = 3.8; spring =          "macSpring"; style = "popin 85%"; }) ]; }
        { _args = [ (toLua { leaf =       "windowsOut"; enabled = true; speed = 2.2; bezier =             "macOut"; style = "popin 85%"; }) ]; }
        { _args = [ (toLua { leaf =      "windowsMove"; enabled = true; speed = 3.5; spring =      "macSpringMove"; }) ]; }

        # 透明度与焦点切换过渡
        { _args = [ (toLua { leaf =             "fade"; enabled = true; speed =   3; bezier =       "easeOutQuart"; }) ]; }
        { _args = [ (toLua { leaf =           "fadeIn"; enabled = true; speed = 2.4; bezier =       "easeOutQuart"; }) ]; }
        { _args = [ (toLua { leaf =          "fadeOut"; enabled = true; speed = 1.8; bezier =             "macOut"; }) ]; }
        { _args = [ (toLua { leaf =       "fadeSwitch"; enabled = true; speed = 2.5; bezier =       "easeOutQuart"; }) ]; }
        { _args = [ (toLua { leaf =       "fadeShadow"; enabled = true; speed = 2.5; bezier =       "easeOutQuart"; }) ]; }

        # 非 Noctalia 图层（Noctalia 已通过 layer_rule 交由自身动画处理）
        { _args = [ (toLua { leaf =           "layers"; enabled = true; speed =   3; bezier =        "easeOutExpo"; }) ]; }
        { _args = [ (toLua { leaf =         "layersIn"; enabled = true; speed =   3; bezier =        "easeOutExpo"; style = "fade"; }) ]; }
        { _args = [ (toLua { leaf =        "layersOut"; enabled = true; speed = 1.8; bezier =             "macOut"; style = "fade"; }) ]; }
        { _args = [ (toLua { leaf =     "fadeLayersIn"; enabled = true; speed = 2.2; bezier =       "easeOutQuart"; }) ]; }
        { _args = [ (toLua { leaf =    "fadeLayersOut"; enabled = true; speed = 1.6; bezier =             "macOut"; }) ]; }

        # 工作区：改用高初速度的 Ease-Out 贝塞尔曲线（macOut），松手瞬间平滑承接手指惯性，避免 spring 从初速度 0 起跑导致的顿挫
        { _args = [ (toLua { leaf =       "workspaces"; enabled = true; speed = 3.5; bezier = "macOut"; style = "slide"; }) ]; }
        { _args = [ (toLua { leaf =     "workspacesIn"; enabled = true; speed = 3.5; bezier = "macOut"; style = "slide"; }) ]; }
        { _args = [ (toLua { leaf =    "workspacesOut"; enabled = true; speed = 3.5; bezier = "macOut"; style = "slide"; }) ]; }
        { _args = [ (toLua { leaf = "specialWorkspace"; enabled = true; speed = 3.6; spring = "macSpringWorkspace"; style = "slidevert"; }) ]; }

        { _args = [ (toLua { leaf =       "zoomFactor"; enabled = true; speed =   4; spring =      "macSpringMove"; }) ]; }
      ];


      bind = [
        { _args = [ "SUPER + I" (lib.generators.mkLuaInline "hl.dsp.exec_cmd(\"${toggleApp} Alacritty alacritty\")") ]; }
        { _args = [ "SUPER + G" (lib.generators.mkLuaInline "hl.dsp.exec_cmd(\"${toggleApp} brave-browser brave\")") ]; }
        { _args = [ "SUPER + U" (lib.generators.mkLuaInline "hl.dsp.exec_cmd(\"${toggleApp} wechat wechat\")") ]; }
        { _args = [ "SUPER + Y" (lib.generators.mkLuaInline "hl.dsp.exec_cmd(\"${toggleApp} qqmusic qqmusic\")") ]; }
        { _args = [ "SUPER + M" (lib.generators.mkLuaInline "hl.dsp.exec_cmd(\"${toggleApp} neomacs neomacs\")") ]; }

        { _args = [ "SUPER + Q" (lib.generators.mkLuaInline "hl.dsp.window.close({ window = 'activewindow' })") ]; }
        { _args = [ "SUPER + K" (lib.generators.mkLuaInline "hl.dsp.focus({ direction = 'u' })") ]; }
        { _args = [ "SUPER + J" (lib.generators.mkLuaInline "hl.dsp.focus({ direction = 'd' })") ]; }
        { _args = [ "SUPER + H" (lib.generators.mkLuaInline "hl.dsp.focus({ direction = 'l' })") ]; }
        { _args = [ "SUPER + L" (lib.generators.mkLuaInline "hl.dsp.focus({ direction = 'r' })") ]; }

        { _args = [ "SUPER + SHIFT + K" (lib.generators.mkLuaInline "hl.dsp.window.move({ x =   0, y = -50, relative = true, window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + J" (lib.generators.mkLuaInline "hl.dsp.window.move({ x =   0, y =  50, relative = true, window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + H" (lib.generators.mkLuaInline "hl.dsp.window.move({ x = -50, y =   0, relative = true, window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + L" (lib.generators.mkLuaInline "hl.dsp.window.move({ x =  50, y =   0, relative = true, window = 'activewindow' })") ]; }

        { _args = [ "SHIFT + ALT + K" (lib.generators.mkLuaInline "hl.dsp.window.resize({ x =   0, y = -50, relative = true, window = 'activewindow' })") ]; }
        { _args = [ "SHIFT + ALT + J" (lib.generators.mkLuaInline "hl.dsp.window.resize({ x =   0, y =  50, relative = true, window = 'activewindow' })") ]; }
        { _args = [ "SHIFT + ALT + H" (lib.generators.mkLuaInline "hl.dsp.window.resize({ x = -50, y =   0, relative = true, window = 'activewindow' })") ]; }
        { _args = [ "SHIFT + ALT + L" (lib.generators.mkLuaInline "hl.dsp.window.resize({ x =  50, y =   0, relative = true, window = 'activewindow' })") ]; }


        { _args = [ "SUPER + F" (lib.generators.mkLuaInline "hl.dsp.window.fullscreen({ window = 'activewindow', mode = 'maximized', action = 'toggle' })") ]; }
        { _args = [ "SUPER + SHIFT + F" (lib.generators.mkLuaInline "hl.dsp.window.fullscreen({ window = 'activewindow', mode = 'fullscreen', action = 'toggle' })") ]; }
        { _args = [ "SUPER + SPACE" (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg panel-toggle launcher')") ]; }
        { _args = [ "CTRL + SHIFT + V" (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg panel-toggle clipboard')") ]; }
        { _args = [ "SUPER + S" (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg panel-toggle control-center')") ]; }
        { _args = [ "SUPER + COMMA" (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg settings-toggle')") ]; }

        { _args = [ "SUPER + SHIFT + A" (lib.generators.mkLuaInline "hl.dsp.exec_cmd('${screenshotRegion}')") ]; }
        { _args = [ "SUPER + ESCAPE" (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg session lock')") ]; }
        { _args = [ "SUPER + SHIFT + Q" (lib.generators.mkLuaInline "hl.dsp.exit()") ]; }

        { _args = [ "SUPER + 1" (lib.generators.mkLuaInline "hl.dsp.focus({ workspace = '1' })") ]; }
        { _args = [ "SUPER + 2" (lib.generators.mkLuaInline "hl.dsp.focus({ workspace = '2' })") ]; }
        { _args = [ "SUPER + 3" (lib.generators.mkLuaInline "hl.dsp.focus({ workspace = '3' })") ]; }
        { _args = [ "SUPER + 4" (lib.generators.mkLuaInline "hl.dsp.focus({ workspace = '4' })") ]; }
        { _args = [ "SUPER + 5" (lib.generators.mkLuaInline "hl.dsp.focus({ workspace = '5' })") ]; }
        { _args = [ "SUPER + 6" (lib.generators.mkLuaInline "hl.dsp.focus({ workspace = '6' })") ]; }
        { _args = [ "SUPER + 7" (lib.generators.mkLuaInline "hl.dsp.focus({ workspace = '7' })") ]; }
        { _args = [ "SUPER + 8" (lib.generators.mkLuaInline "hl.dsp.focus({ workspace = '8' })") ]; }
        { _args = [ "SUPER + 9" (lib.generators.mkLuaInline "hl.dsp.focus({ workspace = '9' })") ]; }
        { _args = [ "SUPER + 0" (lib.generators.mkLuaInline "hl.dsp.focus({ workspace = '10' })") ]; }

        { _args = [ "SUPER + SHIFT + 1" (lib.generators.mkLuaInline "hl.dsp.window.move({ workspace = '1', window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + 2" (lib.generators.mkLuaInline "hl.dsp.window.move({ workspace = '2', window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + 3" (lib.generators.mkLuaInline "hl.dsp.window.move({ workspace = '3', window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + 4" (lib.generators.mkLuaInline "hl.dsp.window.move({ workspace = '4', window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + 5" (lib.generators.mkLuaInline "hl.dsp.window.move({ workspace = '5', window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + 6" (lib.generators.mkLuaInline "hl.dsp.window.move({ workspace = '6', window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + 7" (lib.generators.mkLuaInline "hl.dsp.window.move({ workspace = '7', window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + 8" (lib.generators.mkLuaInline "hl.dsp.window.move({ workspace = '8', window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + 9" (lib.generators.mkLuaInline "hl.dsp.window.move({ workspace = '9', window = 'activewindow' })") ]; }
        { _args = [ "SUPER + SHIFT + 0" (lib.generators.mkLuaInline "hl.dsp.window.move({ workspace = '10', window = 'activewindow' })") ]; }

        { _args = [
            "XF86AudioRaiseVolume"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg volume-up')")
            { repeating = true; locked = true; }
          ];
        }
        {
          _args = [
            "XF86AudioLowerVolume"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg volume-down')")
            { repeating = true; locked = true; }
          ];
        }
        {
          _args = [
            "XF86AudioMute"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg volume-mute')")
            { repeating = true; locked = true; }
          ];
        }
        {
          _args = [
            "XF86AudioMicMute"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg mic-mute')")
            { repeating = true; locked = true; }
          ];
        }
        {
          _args = [
            "XF86MonBrightnessUp"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg brightness-up')")
            { repeating = true; locked = true; }
          ];
        }
        {
          _args = [
            "XF86MonBrightnessDown"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd('noctalia msg brightness-down')")
            { repeating = true; locked = true; }
          ];
        }

        # LMB -> 272
        # RMB -> 273
        # MMB -> 274
        { _args = [ "ALT + mouse:272" (lib.generators.mkLuaInline "hl.dsp.window.drag()") { mouse = true; } ]; }

      ];

      on = {
        _args = [
          "hyprland.start"
          (lib.generators.mkLuaInline ''
            function()
              hl.exec_cmd("echo 'Xft.dpi: 160' | ${pkgs.xrdb}/bin/xrdb -merge")
              hl.exec_cmd("keyd-application-mapper -d")
              hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE")
              hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE")
            end
          '')
        ];
      };

      workspace_rule = [
        {
          workspace = 1;
          monitor = "eDP-1";
          default = true;
          persistent = true;
        }
        {
          workspace = 2;
          monitor = "eDP-1";
          persistent = true;
        }
        {
          workspace = 3;
          monitor = "eDP-1";
          persistent = true;
        }
        {
          workspace = 4;
          monitor = "eDP-1";
          persistent = true;
        }
        {
          workspace = 5;
          monitor = "eDP-1";
          persistent = true;
        }
        {
          workspace = 6;
          monitor = "HDMI-A-1";
          default = true;
          persistent = true;
        }
        {
          workspace = 7;
          monitor = "HDMI-A-1";
          persistent = true;
        }
        {
          workspace = 8;
          monitor = "HDMI-A-1";
          persistent = true;
        }
        {
          workspace = 9;
          monitor = "HDMI-A-1";
          persistent = true;
        }
        {
          workspace = 10;
          monitor = "HDMI-A-1";
          persistent = true;
        }
        # 伪全屏（maximized）时去掉边距，让窗口贴满顶栏下方整个区域
        {
          workspace = "f[1]";
          gaps_out = 0;
          gaps_in = 0;
        }
      ];

      window_rule = [
        {
          name = "Xwayland Float no blur";
          match = {
            xwayland = true;
            float = true;
          };
          no_blur = true;
          border_size = 0;
        }
        {
          name = "Wehchat Photos Float";
          match = {
            xwayland = true;
            title = "Photos and Videos";
          };
          float = true;
        }
        {
          name = "Nautilus Float";
          match = {
            class = "org.gnome.Nautilus";
          };
          float = true;
        }
        {
          name = "Noctalia Settings Float";
          match = {
            class = "dev.noctalia.Noctalia";
          };
          float = true;
          size = "monitor_w*0.5625 monitor_h*0.85";
        }
        {
          name = "Maximized no border and rounding";
          match = {
            float = false;
            workspace = "f[1]";
          };
          border_size = 0;
          rounding = 0;
        }
      ];

      layer_rule = [
        {
          name = "noctalia-no-anim";
          match = {
            namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$";
          };
          no_anim = true;
        }
        {
          name = "noctalia-blur";
          match = {
            namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$";
          };
          ignore_alpha = 0.5;
          blur = true;
          blur_popups = true;
        }
        {
          name = "gpg-fprint-prompt-no-anim";
          match = {
            namespace = "^gpg-fprint-prompt$";
          };
          no_anim = true;
        }
        {
          name = "gpg-fprint-prompt-blur";
          match = {
            namespace = "^gpg-fprint-prompt$";
          };
          ignore_alpha = 0.5;
          blur = true;
        }
      ];

    };

    # 单屏且当前工作区仅 1 个窗口时关闭高亮边框，仅在多屏或多窗口需要区分焦点时高亮
    extraConfig = ''
      do
        local inactive_border = "rgba(595959aa)"
        local last_highlighted = nil
        local pending = false

        local function update_active_border()
          pending = false
          local ok_m, monitors = pcall(hl.get_monitors)
          if not ok_m or type(monitors) ~= "table" then return end

          local should_highlight = #monitors > 1
          if not should_highlight then
            local ok_ws, ws = pcall(hl.get_active_workspace)
            if ok_ws and ws then
              local selector = ws.name or tostring(ws.id)
              local ok_w, wins = pcall(hl.get_workspace_windows, selector)
              local count = (ok_w and type(wins) == "table") and #wins or 0

              local ok_sws, sws = pcall(hl.get_active_special_workspace)
              if ok_sws and sws then
                local ssel = sws.name or tostring(sws.id)
                local ok_sw, swins = pcall(hl.get_workspace_windows, ssel)
                if ok_sw and type(swins) == "table" then
                  count = count + #swins
                end
              end

              should_highlight = count > 1
            end
          end

          if should_highlight ~= last_highlighted then
            last_highlighted = should_highlight
            hl.config({
              general = {
                col = {
                  active_border = should_highlight and colors.lavender or inactive_border,
                },
              },
            })
          end
        end

        local function schedule_update()
          if pending then return end
          pending = true
          hl.timer(update_active_border, { timeout = 150, type = "oneshot" })
        end

        for _, ev in ipairs({
          "hyprland.start",
          "monitor.added",
          "monitor.removed",
          "workspace.active",
          "workspace.special_active",
          "window.open",
          "window.close",
          "window.destroy",
          "window.move_to_workspace",
          "window.active",
        }) do
          hl.on(ev, schedule_update)
        end
      end
    '';
  };
}
