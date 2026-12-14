{
  pkgs,
  lib,
  config,
  ...
}:

{
  catppuccin = {
    enable = true; # 默认为所有支持的应用开启
    autoEnable = true;
    flavor = "mocha"; # latte, frappe, macchiato, mocha
    accent = "lavender"; # blue, flamingo, green, pink, etc.
    eza.enable = true;
    bat.enable = true;
    fzf.enable = true;
    lazygit.enable = true;
    fcitx5 = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      enable = true;
      enableRounded = true;
    };
    kvantum = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      enable = true;
      apply = true;
    };
  };

  qt = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    enable = true;
    platformTheme.name = "gtk3";
    style.name = "kvantum";
  };
  gtk = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    enable = true;
    theme = {
      name = "catppuccin-mocha-lavender-standard";
      package = pkgs.catppuccin-gtk.override {
        accents = [ "lavender" ];
        variant = "mocha";
        size = "standard";
      };
    };
    gtk4.theme = config.gtk.theme;

    #iconTheme = {
    #  name = "Papirus-Dark";
    #  package = pkgs.catppuccin-papirus-folders.override {
    #    flavor = "macchiato";
    #    accent = "lavender";
    #  };
    #};

    #cursorTheme = {
    #  name = "catppuccin-mocha-lavender-cursors";
    #  package = pkgs.catppuccin-cursors.mochaLavender;
    #};
    gtk3.extraConfig.gtk-application-prefer-dark-theme = 1;
    gtk4.extraConfig.gtk-application-prefer-dark-theme = 1;
  };

  home.pointerCursor = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    enable = true;
    name = "catppuccin-mocha-lavender-cursors";
    package = pkgs.catppuccin-cursors.mochaLavender;
    size = 24;
    gtk.enable = true;
    x11.enable = true;
    hyprcursor.enable = true;
  };

  dconf.settings = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    "org/gnome/desktop/interface" = {
      color-scheme = "prefer-dark";
      gtk-theme = "catppuccin-mocha-lavender-standard";
    };
  };

  home.sessionVariables = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    GTK_THEME = "catppuccin-mocha-lavender-standard:dark";
  };
}
