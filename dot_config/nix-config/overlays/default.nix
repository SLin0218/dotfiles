{ inputs }:

[
  (final: prev:
    let
      isLinux = prev.stdenv.hostPlatform.isLinux;
      isX86Linux = prev.stdenv.hostPlatform.system == "x86_64-linux";
      localPkgs = import ../pkgs prev;

      # Linux 专属包和重载
      linuxOverlays = {
        google-antigravity-cli = if inputs ? antigravity-nix && inputs.antigravity-nix.packages ? ${prev.stdenv.hostPlatform.system}
                                 then inputs.antigravity-nix.packages.${prev.stdenv.hostPlatform.system}.google-antigravity-cli
                                 else null;
        antigravity-ide-fhs = if inputs ? antigravity-nix && inputs.antigravity-nix.packages ? ${prev.stdenv.hostPlatform.system}
                              then inputs.antigravity-nix.packages.${prev.stdenv.hostPlatform.system}.google-antigravity-ide
                              else (prev.antigravity-ide-fhs or null);
        inherit (localPkgs) tproxy pinentry-fprint-ui;
        wechat = if isX86Linux then localPkgs.wechat else null;
        qoder-cn = if isX86Linux then localPkgs.qoder-cn else null;
        joker = prev.joker.overrideAttrs (oldAttrs: {
          proxyVendor = true;
          vendorHash = "sha256-4wPiuX3SsLAkvKevptgVAKdg7MR2QdouqiB+FKqdZPM=";
        });
      };

      # 跨平台通用包和重载
      commonOverlays = {
        inherit (localPkgs)
          t
          jar-launcher
          apifox-cli
          jbrsdk-17
          mvn-springboot-debug
          lxgw-975-yuan
          rassumfrassum
          vue-language-server
          ;
        qoder-cli-cn = if inputs ? llm-agents && inputs.llm-agents.packages ? ${prev.stdenv.hostPlatform.system}
                       then inputs.llm-agents.packages.${prev.stdenv.hostPlatform.system}.qoder-cli-cn
                       else null;
        herdr = if inputs ? llm-agents && inputs.llm-agents.packages ? ${prev.stdenv.hostPlatform.system}
                then inputs.llm-agents.packages.${prev.stdenv.hostPlatform.system}.herdr
                else null;
        java-analyzer = if inputs ? java-analyzer && inputs.java-analyzer.packages ? ${prev.stdenv.hostPlatform.system}
                        then inputs.java-analyzer.packages.${prev.stdenv.hostPlatform.system}.default
                        else null;
      };
    in
    commonOverlays // (if isLinux then linuxOverlays else {})
  )
]
