{
  inputs,
  pkgs,
  ...
}:

let
  baseNoctalia = inputs.noctalia.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # 为锁屏指纹提示文本统一加上 Nerd Font 指纹图标前缀 (󰈷)，零重编译
  noctaliaWithFprintIcon = pkgs.symlinkJoin {
    name = "${baseNoctalia.name}-fprint-icon";
    paths = [ baseNoctalia ];
    nativeBuildInputs = [
      pkgs.makeWrapper
      pkgs.python3
    ];
    postBuild = ''
      rm -rf $out/share/noctalia/assets
      mkdir -p $out/share/noctalia/assets/translations
      for item in ${baseNoctalia}/share/noctalia/assets/*; do
        name="$(basename "$item")"
        if [ "$name" != "translations" ]; then
          ln -s "$item" "$out/share/noctalia/assets/$name"
        fi
      done
      for item in ${baseNoctalia}/share/noctalia/assets/translations/*; do
        name="$(basename "$item")"
        ln -s "$item" "$out/share/noctalia/assets/translations/$name"
      done

      python3 - "$out/share/noctalia/assets/translations" <<'PY'
import json
import os
import sys

trans_dir = sys.argv[1]
prefix = "\U000f0237  "

for filename in ("en.json", "zh-Hans.json", "zh-Hant.json"):
    path = os.path.join(trans_dir, filename)
    if not os.path.exists(path):
        continue
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    fp = data.get("auth", {}).get("fingerprint")
    if isinstance(fp, dict):
        for k, v in fp.items():
            if isinstance(v, str) and not v.startswith(prefix):
                fp[k] = prefix + v
    os.unlink(path)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
PY

      rm -f $out/bin/noctalia
      makeWrapper ${baseNoctalia}/bin/noctalia $out/bin/noctalia \
        --set NOCTALIA_APP_ASSETS_DIR "$out/share/noctalia/assets"
    '';
    meta = baseNoctalia.meta;
  };
in
{
  programs.noctalia = {
    enable = true;
    package = noctaliaWithFprintIcon;
    systemd.enable = true;
    checkConfig = true;

    extraPackages = with pkgs; [
      grim
      slurp
      satty
      wl-clipboard
    ];

    settings = {
      shell = {
        corner_radius_scale = 1.0;
        launch_apps_as_systemd_services = true;
        settings_show_advanced = true;
        clipboard_enabled = true;
        clipboard_history_max_entries = 100;
        clipboard_keep_from_closed_apps = true;
        clipboard_auto_paste = "auto";
        clipboard_image_action_command = "satty -f -";
        greeter_sync.auto_sync = true;
      };

      theme = {
        mode = "dark";
        source = "builtin";
        builtin = "Catppuccin";
      };

      # 壁纸和锁屏均交由 Noctalia 原生接管（便于配合过渡动画及联网壁纸插件）
      wallpaper = {
        enabled = true;
        directory = "~/Pictures/wallpaper";
        fill_mode = "crop";
        sync_transitions = true;
        automation = {
          enabled = true;
          interval_seconds = 600;
          order = "random";
          pause_on_fullscreen = true;
          recursive = true;
        };
      };

      lockscreen = {
        enabled = true;
        fingerprint = true;
        blurred_desktop = true;
        blur_intensity = 0.5;
        lock_before_suspend = true;
        dnd = true;
      };

      lockscreen_widgets = {
        enabled = true;
        schema_version = 2;
        widget_order = [ "lockscreen-login-box@eDP-1" ];
        widget."lockscreen-login-box@eDP-1" = {
          type = "login_box";
          output = "eDP-1";
          placement_width = 1600.0;
          placement_height = 1000.0;
          cx = 800.0;
          cy = 500.0;
          box_width = 810.0;
          box_height = 196.0;
          rotation = 0.0;
          settings = {
            background_color = "surface_container";
            background_opacity = 0.88;
            background_radius = 16.0;
            center_password_text = true;
            input_opacity = 1.0;
            input_radius = 8.0;
            layout = "regular";
            show_caps_lock = true;
            show_keyboard_layout = true;
            show_login_button = true;
            show_media = true;
            show_media_controls = true;
            show_password_reveal = true;
            show_session_buttons = true;
            show_unlock_hint = true;
            show_weather = true;
          };
        };
      };

      dock = {
        enabled = false;
      };

      location = {
        auto_locate = false;
        address = "Guangzhou";
      };

      weather = {
        enabled = true;
        refresh_minutes = 30;
        unit = "celsius";
        effects = true;
      };

      notification = {
        enable_daemon = true;
        show_app_name = true;
        show_actions = true;
        keep_dismissed_in_history = true;
        group_by_app = true;
        follow_focused_output = true;
      };

      osd = {
        position = "top_right";
        follow_focused_output = true;
      };

      bar.main = {
        position = "top";
        thickness = 34;
        radius = 8;
        margin_ends = 20;
        margin_edge = 10;
        padding = 12;
        widget_spacing = 6;
        compositor_blur = true;
        reserve_space = true;

        start = [
          "workspaces"
          "active_window"
        ];
        center = [
          "clock"
          "weather"
        ];
        end = [
          "tray"
          "brightness"
          "volume"
          "battery"
          "network"
          "bluetooth"
          "notifications"
          "control-center"
        ];
      };
    };
  };
}
