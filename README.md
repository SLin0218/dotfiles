# Dotfiles

基于 [Chezmoi](https://www.chezmoi.io/) 与 [Nix Flakes](https://nixos.wiki/wiki/Flakes) 构建的跨平台个人开发环境配置仓库，覆盖 **NixOS**、**NixOS on Apple Silicon (Aurora)**、**NixOS-WSL**、**macOS (`nix-darwin`)** 与 **Windows**。

全局视觉风格统一采用 **Catppuccin Mocha (Lavender)**，编辑器与系统键位围绕 **Vim / Evil** 与 **CapsLock → Esc / 导航层** 的理念保持跨平台一致。

---

## 平台与主机清单

### Nix 托管主机（`dot_config/nix-config`）

| 主机名             | 平台 / 架构                    | 系统栈与核心特性                                                                       |
| :----------------- | :----------------------------- | :------------------------------------------------------------------------------------- |
| `inspiron-lin`     | NixOS (`x86_64-linux`)         | Hyprland (Lua) + Noctalia + Fcitx5 (Rime) + keyd + rEFInd + Btrfs Swapfile 休眠        |
| `aurora`           | NixOS Aurora (`aarch64-linux`) | Apple Silicon (`nixos-aurora`) + Hyprland + Noctalia + keyd + `hid_apple` Fn/Ctrl 互换 |
| `DESKTOP-I8CKT04`  | NixOS-WSL (`x86_64-linux`)     | NixOS-WSL + WSLg 原生 Wayland/Fcitx5 + Docker + Mihomo                                 |
| `wsl-home-desktop` | NixOS-WSL (`x86_64-linux`)     | NixOS-WSL + WSLg 原生 Wayland/Fcitx5 + Docker                                          |
| `fcdeMac-mini`     | macOS (`aarch64-darwin`)       | `nix-darwin` + Home Manager + Homebrew + Karabiner + Hammerspoon + Mihomo              |
| `lindeMacBook-Pro` | macOS (`aarch64-darwin`)       | `nix-darwin` + Home Manager + Homebrew + Karabiner + Hammerspoon + Mihomo              |

### Windows 环境

通过 `.chezmoiscripts/windows/` 下的自动化脚本与 `.chezmoidata/packages.yaml` 实现开箱即用的环境初始化：

- **包管理**：Scoop（`extras` / `nerd-fonts` / `versions`）+ Winget + PowerShell Gallery（`PSFzf` / `PSReadLine`）
- **窗口与界面**：GlazeWM + YASB（Catppuccin Mocha 状态栏）+ PowerToys
- **终端与 Shell**：Alacritty / Windows Terminal + PowerShell + Starship + Zellij
- **键位与输入法**：AutoHotkey v2（`CapsLock` 单按 `Esc`、自动聚焦 GPG Pinentry 弹窗）+ 小狼毫 Weasel（Rime）

---

## 核心组件

### 编辑器与 IDE

- **Emacs (`dot_config/slin-emacs`)**：模块化自建配置，兼顾 macOS (`emacs-plus`)、Linux (`emacs-pgtk`) 与 Windows：
  - 编辑与补全：Evil、Undo-fu、Magit、Vertico + Consult + Corfu
  - 开发生态：Tree-sitter、Eglot LSP、Java / JDTLS 集成、Dape 调试、代码格式化与项目会话隔离
  - 按需延迟加载模块：Org Mode、Dired、SQL / Database、DAP
  - 内置 `M-x slin/byte-compile-config` 用于批量字节编译以加速启动
- **Neovim (`dot_config/nvim`)**：基于 NvChad v2.5 与 `lazy.nvim`，支持标准模式及 VSCode Neovim 模式，内置 JDTLS 配置。
- **IdeaVim (`dot_ideavimrc`)**：在 JetBrains IDE 中保持与 Vim / Evil 一致的操作习惯。

### 终端、Shell 与复用器

- **终端模拟器**：Alacritty（主力跨平台终端），辅以 Kitty、Windows Terminal
- **终端复用**：Zellij（内置自定义剪贴板工具 `zellij-copy.c` 与自动编译钩子，以及会话切换脚本 `zellij_switch_session.py`）
- **Shell**：
  - **Zsh**（Home Manager 管理）：Vi 模式、Zinit、Powerlevel10k、fzf、zoxide、目录切换自动激活 `.venv`
  - **PowerShell**：Starship 提示符、PSFzf、PSReadLine 与 Chezmoi 自动补全
- **现代 CLI 工具集**：`eza`、`bat`、`fd`、`ripgrep`、`delta`、`lazygit`、`btop`、`fastfetch`、`httpie`、`jq`、`zoxide`

### 窗口管理与键位改造

| 平台              | 窗口管理 / 桌面                     | 键位与自动化                                                                |
| :---------------- | :---------------------------------- | :-------------------------------------------------------------------------- |
| **Linux (NixOS)** | Hyprland + Noctalia                 | `keyd`（`CapsLock` 短按 `Esc`，长按激活 `h/j/k/l` 方向与标签切换层）        |
| **macOS**         | Hammerspoon (`WinWin` / `ModalMgr`) | Karabiner-Elements（Hyper 键与应用级快捷键映射）+ Hammerspoon `IM` 自动切换 |
| **Windows**       | GlazeWM + YASB                      | AutoHotkey v2（`CapsLock` 短按 `Esc`、Pinentry 弹窗置顶聚焦）+ PowerToys    |

### 输入法与字体

- **Rime (`dot_config/rime`)**：跨平台共享同一套输入方案，包含**小鹤音形 (`xhup`)**、**雾凇拼音 (`rime_ice`)** 与**小鹤双拼 (`double_pinyin_flypy`)**，通过软链接分别对接：
  - Linux：`~/.local/share/fcitx5/rime`（Fcitx5）
  - macOS：`~/Library/Rime`（鼠须管 Squirrel）
  - Windows：`~/AppData/Roaming/Rime`（小狼毫 Weasel）
- **字体**：以 `JetBrainsMono Nerd Font Mono`、`Maple Mono NF CN` 为主等宽字体，搭配**霞鹜975圆体 (`lxgw-975-yuan`)**、**霞鹜文楷 (`LXGW WenKai`)** 与 `Noto Color Emoji`，并在 NixOS/WSL 中通过 Fontconfig 统一配置中文与 Emoji 回退链。

### 安全与 GPG 密钥

- **敏感配置加密**：使用 Chezmoi 内置 GPG 加密管理私有配置（`dot_authinfo.gpg`、`private_dot_ssh/encrypted_private_config.asc`、`dot_config/slin-emacs/encrypted_init-secret.el.asc`、`dot_config/nix/encrypted_private_access-tokens.conf.asc`、`dot_config/nix-config/platforms/encrypted_jmssub.nix.asc`）。
- **跨平台统一 Pinentry (`private_dot_gnupg/executable_pinentry-wrapper.sh`)**：按运行环境自动选择最优交互方式：
  1. JetBrains IDE 内置弹窗
  2. macOS：`pinentry-touchid`（Touch ID）→ `pinentry-mac`
  3. WSL2：PFW Relay（Windows Hello）→ Windows `pinentry.exe`
  4. Linux 桌面：`pinentry-fprint.py`（指纹 + `gnome-keyring`）→ `pinentry-qt` / GTK
  5. 终端保底：`pinentry-curses` / `pinentry-tty`

### 自定义 Nix 软件包 (`dot_config/nix-config/pkgs`)

- `jbrsdk-17`、`mvn-springboot-debug`、`jar-launcher`：Java / Spring Boot 开发与运行工具
- `lxgw-975-yuan`：霞鹜975圆体打包
- `pinentry-fprint-ui`：Linux 指纹验证 Pinentry 界面
- `tproxy`：透明代理辅助工具
- `translate` (`t`)：命令行翻译工具
- `wechat`、`qoder-cn`、`apifox-cli`：常用桌面与研发工具封装

---

## 目录结构

```text
.
├── .chezmoi.toml.tmpl           # Chezmoi 核心配置（GPG、delta diff、模板变量）
├── .chezmoiignore               # 按平台（Windows/macOS/Linux/WSL）动态忽略规则
├── .chezmoidata/                # 数据文件（Windows 软件包列表等）
├── .chezmoiscripts/windows/     # Windows 初始化与装包脚本（run_once / run_onchange）
├── AppData/ & Documents/        # Windows 应用配置与 PowerShell Profile
├── Library/                     # macOS Rime 软链接
├── dot_config/
│   ├── nix-config/              # Nix Flakes 主配置（flake / hosts / platforms / home / pkgs / overlays）
│   ├── slin-emacs/              # 模块化 Emacs 配置
│   ├── nvim/                    # Neovim (NvChad v2.5) 配置
│   ├── rime/                    # Rime 跨平台输入法配置与词库
│   ├── zsh/                     # Zsh / Powerlevel10k / Zinit / fzf 配置
│   ├── zellij/                  # Zellij 布局、键位与剪贴板工具
│   ├── alacritty/ kitty/        # 终端模拟器配置
│   ├── autohotkey/ yasb/ keyd/  # 平台专属工具配置
│   └── starship.toml fastfetch/ # 提示符与系统信息展示
├── dot_glzr/                    # Windows GlazeWM 配置
├── dot_hammerspoon/             # macOS Hammerspoon 脚本与 Spoons
├── private_dot_gnupg/           # GPG Agent 与统一 Pinentry Wrapper
└── private_dot_ssh/             # 加密 SSH 配置
```

---

## 快速开始

### 1. 前置准备（GPG 密钥）

仓库中包含由 GPG 加密的敏感配置文件。在执行 `chezmoi apply` 前，请先导入对应的 GPG 私钥：

```bash
gpg --import /path/to/private.key
```

#### 无私钥环境：跳过解密部署

如果当前机器没有 GPG 私钥（例如在临时/测试环境或参考本仓库部署），可通过 `--exclude=encrypted`（简写 `-x encrypted`）让 Chezmoi 跳过所有加密文件：

```bash
# 首次初始化并应用（跳过加密文件）
chezmoi init --apply --exclude=encrypted https://github.com/SLin0218/dotfiles.git

# 后续日常查看差异、应用或更新
chezmoi diff --exclude=encrypted
chezmoi apply --exclude=encrypted
chezmoi update --exclude=encrypted
```

被跳过的 4 个加密文件及其影响说明：

| 目标路径                                    | 用途                         | 跳过后的影响与处理                                                                      |
| :------------------------------------------ | :--------------------------- | :-------------------------------------------------------------------------------------- |
| `~/.ssh/config`                             | 私有 SSH 主机配置            | 无影响，可按需自行编写                                                                  |
| `~/.config/slin-emacs/init-secret.el`       | Emacs 私密配置（如 API Key） | 无影响，`slin-emacs.el` 会在文件不存在时自动跳过                                        |
| `~/.config/nix/access-tokens.conf`          | Nix GitHub Access Token      | 无影响，各平台均使用 `!include` 引入（缺省不报错，仅可能触发 GitHub 匿名 API 限流）     |
| `~/.config/nix-config/platforms/jmssub.nix` | Mihomo 订阅参数              | 若需执行 `nixos-rebuild` / `darwin-rebuild`，请手动创建占位文件或注释对应 `mihomo` 模块 |

如需在跳过解密的情况下构建 Nix 配置，可先创建 `jmssub.nix` 占位文件：

```bash
cat <<'EOF' > ~/.config/nix-config/platforms/jmssub.nix
{ service = ""; id = ""; }
EOF
```

> 注：`~/.authinfo.gpg` 为原样同步的加密文件，不触发 Chezmoi 解密流程，因此无需额外排除。

### 2. 初始化并应用 Chezmoi（有私钥）

```bash
# HTTPS
chezmoi init --apply https://github.com/SLin0218/dotfiles.git

# 或使用 SSH
chezmoi init --apply git@github.com:SLin0218/dotfiles.git
```

### 3. 构建系统环境

#### NixOS / NixOS-WSL / Aurora

```bash
cd ~/.config/nix-config
sudo nixos-rebuild switch --flake .#<hostname>
# 例如: .#inspiron-lin / .#aurora / .#DESKTOP-I8CKT04 / .#wsl-home-desktop
```

#### macOS (`nix-darwin`)

```bash
cd ~/.config/nix-config
sudo -H darwin-rebuild switch --flake .#<hostname>
# 例如: .#lindeMacBook-Pro / .#fcdeMac-mini
```

> 配置生效后，Zsh 中可直接进入 `~/.config/nix-config` 执行别名 `update` 完成系统重建。

#### Windows

安装 [Chezmoi](https://www.chezmoi.io/install/#windows) 并执行 `chezmoi init --apply` 后，`.chezmoiscripts/windows/` 下的脚本会按序自动执行：

1. Windows 系统基础配置（`0_config-windows.ps1`）
2. 安装 Scoop（`10_install-scoop.ps1`）与环境变量配置（`20_setup-env-vars.ps1`）
3. 安装 Scoop / Winget 软件包与 PowerShell 模块（`30_install-pkgs-*.ps1`）
4. 配置开机启动项（`30_startup.ps1`）与系统字体回退链接（`40_setup-fontlink.ps1`）

---

## 常用维护命令

```bash
# 查看配置变更差异（使用 delta 渲染）
chezmoi diff

# 应用最新配置到主目录
chezmoi apply

# 拉取远端更新并应用
chezmoi update

# 更新 Nix Flake 依赖
cd ~/.config/nix-config && nix flake update
```
