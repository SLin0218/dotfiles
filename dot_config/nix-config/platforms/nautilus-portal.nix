{ pkgs, ... }:

let
  # GNOME 47+ / Nautilus 51 直接在 org.gnome.Nautilus 上实现了 org.freedesktop.impl.portal.FileChooser，
  # 无需引入依赖 gnome-shell/mutter 的 xdg-desktop-portal-gnome，即可在 WSLg / Hyprland 下使用 GTK4 Nautilus 文件选择器
  nautilusPortal = pkgs.runCommandLocal "nautilus-portal" { } ''
    mkdir -p $out/share/xdg-desktop-portal/portals
    cat > $out/share/xdg-desktop-portal/portals/nautilus.portal <<'EOF'
    [portal]
    DBusName=org.gnome.Nautilus
    Interfaces=org.freedesktop.impl.portal.FileChooser;
    EOF
  '';
in
{
  xdg.portal = {
    enable = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
      pkgs.nautilus
      nautilusPortal
    ];
    config.common = {
      default = [ "gtk" ];
      "org.freedesktop.impl.portal.FileChooser" = [
        "nautilus"
        "gtk"
      ];
    };
  };
}
