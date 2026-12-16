{
  pkgs,
  ...
}:

let
  refindBin = pkgs.fetchzip {
    url = "https://downloads.sourceforge.net/project/refind/0.14.2/refind-bin-0.14.2.zip";
    hash = "sha256-K1EtFXdUinq9q1S1oFEI6RPVFbn3s7E2f7s85ozL2t8=";
  };

  catppuccinRefind = pkgs.catppuccin.override {
    themeList = [ "refind" ];
    variant = "mocha";
  };

  # 将自定义 Catppuccin Mocha + Lavender 矢量图标在构建期精确栅格化为原生点对点分辨率
  # 遵循 rEFInd 官方比例：selection_big = big_icon_size * 9/8 (288px)，selection_small = small_icon_size * 4/3 (96px)
  customRefindIcons = pkgs.runCommand "refind-custom-icons"
    {
      nativeBuildInputs = [ pkgs.librsvg ];
    }
    ''
      mkdir -p "$out/icons"

      rsvg-convert -w 256 -h 256 ${./refind-icons/os_nixos.svg} -o "$out/icons/os_nixos.png"
      rsvg-convert -w 256 -h 256 ${./refind-icons/os_win11.svg} -o "$out/icons/os_win11.png"
      rsvg-convert -w 72 -h 72 ${./refind-icons/func_shutdown.svg} -o "$out/icons/func_shutdown.png"
      rsvg-convert -w 72 -h 72 ${./refind-icons/func_reset.svg} -o "$out/icons/func_reset.png"
      rsvg-convert -w 72 -h 72 ${./refind-icons/func_firmware.svg} -o "$out/icons/func_firmware.png"

      rsvg-convert -w 288 -h 288 ${./refind-icons/selection_big.svg} -o "$out/selection_big.png"
      rsvg-convert -w 96 -h 96 ${./refind-icons/selection_small.svg} -o "$out/selection_small.png"
    '';

  refindConf = pkgs.writeText "refind.conf" ''
    # 0 表示不自动倒计时，一直等待选择 NixOS / Windows
    timeout 0
    resolution max

    # 原生超清图标点对点显示（适配 2560x1600 高分屏，零锯齿）
    # big 256 (+ selection 288 = 9/8), small 72 (+ selection 96 = 4/3)
    big_icon_size 256
    small_icon_size 72
    font fonts/ubuntu-mono-28.png

    # 仅显示下方手工配置的启动项，避免扫出历史残留 EFI 项
    scanfor manual
    default_selection "NixOS"

    # 引入 Catppuccin Mocha 主题（暗色极简背景、图标与选中框）
    include themes/catppuccin/mocha.conf

    # 底部保留关机 / 重启 / 进入固件三个工具图标
    showtools shutdown,reboot,firmware

    menuentry "NixOS" {
      icon /EFI/refind/themes/catppuccin/assets/mocha/icons/os_nixos.png
      loader /EFI/systemd/systemd-bootx64.efi
    }

    menuentry "Windows" {
      icon /EFI/refind/themes/catppuccin/assets/mocha/icons/os_win11.png
      loader /EFI/Microsoft/Boot/bootmgfw.efi
    }
  '';
in
{
  # 底层使用 systemd-boot 维护 NixOS 多代内核，rEFInd 负责现代图形引导与双系统选择
  boot.loader = {
    limine.enable = false;
    grub.enable = false;
    efi.canTouchEfiVariables = true;
    # rEFInd 选完 NixOS 后 0 秒直达最新一代（需要回滚历史世代时，回车后按住空格键即可呼出菜单）
    timeout = 0;

    systemd-boot = {
      enable = true;
      configurationLimit = 10;
      editor = true;

      extraInstallCommands = ''
        set -euo pipefail
        export PATH="${pkgs.coreutils}/bin:${pkgs.gawk}/bin:${pkgs.gnugrep}/bin:${pkgs.util-linux}/bin:${pkgs.efibootmgr}/bin:$PATH"

        ESP="/boot"
        REFIND_DIR="$ESP/EFI/refind"
        THEME_DIR="$REFIND_DIR/themes/catppuccin"

        mkdir -p "$REFIND_DIR/icons" "$REFIND_DIR/fonts" "$THEME_DIR"

        # 1. 部署 rEFInd 主程序、基础图标与 28px 抗锯齿字体
        cp -f --no-preserve=mode,ownership "${refindBin}/refind/refind_x64.efi" "$REFIND_DIR/refind_x64.efi"
        cp -rf --no-preserve=mode,ownership "${refindBin}/refind/icons/"* "$REFIND_DIR/icons/"
        cp -f --no-preserve=mode,ownership "${refindBin}/fonts/ubuntu-mono-28.png" "$REFIND_DIR/fonts/ubuntu-mono-28.png"

        # 2. 部署 Catppuccin Mocha 主题、自定义现代高清图标与声明式 refind.conf
        rm -rf "$THEME_DIR"
        mkdir -p "$THEME_DIR"
        cp -r --no-preserve=mode,ownership "${catppuccinRefind}/refind/"* "$THEME_DIR/"
        cp -rf --no-preserve=mode,ownership "${customRefindIcons}/"* "$THEME_DIR/assets/mocha/"
        cp -f --no-preserve=mode,ownership "${refindConf}" "$REFIND_DIR/refind.conf"

        # 3. 自动确保 UEFI BootOrder 中 rEFInd 排在第一位（避免被 systemd-boot 覆盖）
        if [ -d /sys/firmware/efi/efivars ]; then
          BOOT_SRC="$(findmnt -no SOURCE "$ESP" || true)"
          if [ -n "$BOOT_SRC" ]; then
            DISK="/dev/$(lsblk -no PKNAME "$BOOT_SRC" | head -n 1)"
            PART="$(lsblk -no PARTN "$BOOT_SRC" | head -n 1)"

            REFIND_NUM="$(efibootmgr -v | awk 'tolower($0) ~ /\\efi\\refind\\refind_x64\.efi/ { sub(/^Boot/, "", $1); sub(/\*$/, "", $1); print $1; exit }')"
            if [ -z "$REFIND_NUM" ] && [ -n "$DISK" ] && [ -n "$PART" ]; then
              efibootmgr --create \
                --disk "$DISK" \
                --part "$PART" \
                --loader '\EFI\refind\refind_x64.efi' \
                --label "rEFInd Boot Manager" >/dev/null
              REFIND_NUM="$(efibootmgr -v | awk 'tolower($0) ~ /\\efi\\refind\\refind_x64\.efi/ { sub(/^Boot/, "", $1); sub(/\*$/, "", $1); print $1; exit }')"
            fi

            if [ -n "$REFIND_NUM" ]; then
              CURRENT_ORDER="$(efibootmgr | awk '/^BootOrder:/ { print $2 }')"
              FIRST_ENTRY="''${CURRENT_ORDER%%,*}"
              if [ "$FIRST_ENTRY" != "$REFIND_NUM" ]; then
                REST="$(echo "$CURRENT_ORDER" | tr ',' '\n' | grep -vx "$REFIND_NUM" | paste -sd ',' -)"
                NEW_ORDER="$REFIND_NUM''${REST:+,$REST}"
                efibootmgr --bootorder "$NEW_ORDER" >/dev/null
              fi
            fi
          fi
        fi
      '';
    };
  };
}
