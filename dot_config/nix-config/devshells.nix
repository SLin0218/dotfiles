# 集中式项目开发 Shell 模板库 (供 direnv + nix-direnv + Emacs envrc 使用)
# 在任意项目根目录的 .envrc 中写入一行即可（或按 SPC E i 自动生成）：
#   use flake path:$HOME/.config/nix-config#java21
{ nixpkgs, overlays }:
let
  systems = [
    "x86_64-linux"
    "aarch64-linux"
    "aarch64-darwin"
  ];

  forAllSystems =
    f:
    nixpkgs.lib.genAttrs systems (
      system:
      f (
        import nixpkgs {
          inherit system overlays;
          config.allowUnfree = true;
        }
      )
    );

  mkJavaShell =
    pkgs: jdk:
    let
      javaHome = jdk.home or jdk;
    in
    pkgs.mkShellNoCC {
      packages = [
        jdk
        pkgs.maven
        pkgs.mvn-springboot-debug
        pkgs.java-analyzer
      ];
      JAVA_HOME = "${javaHome}";
      shellHook = ''
        export JAVA_HOME="${javaHome}"
      '';
    };
in
forAllSystems (pkgs: {
  java17 = mkJavaShell pkgs pkgs.jbrsdk-17;
  java21 = mkJavaShell pkgs pkgs.openjdk21;
  java25 = mkJavaShell pkgs pkgs.openjdk25;

  node = pkgs.mkShellNoCC {
    packages = [
      pkgs.nodejs
      pkgs.pnpm
    ];
  };

  python = pkgs.mkShellNoCC {
    packages = [
      pkgs.python3
    ];
  };

  rust = pkgs.mkShell {
    packages = [
      pkgs.rustc
      pkgs.cargo
      pkgs.clippy
      pkgs.rustfmt
      pkgs.rust-analyzer
    ];
  };
})
