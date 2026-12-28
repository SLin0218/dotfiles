pkgs: {
  wechat = import ./wechat { inherit pkgs; };
  qoder-cn = import ./qoder-cn { inherit pkgs; };
  tproxy = import ./tproxy.nix { inherit pkgs; };
  t = import ./translate { inherit pkgs; };
  jar-launcher = import ./jar-launcher { inherit pkgs; };
  apifox-cli = import ./apifox-cli { inherit pkgs; };
  jbrsdk-17 = import ./jbrsdk-17.nix { inherit pkgs; };
  mvn-springboot-debug = import ./mvn-springboot-debug.nix { inherit pkgs; };
  lxgw-975-yuan = import ./lxgw-975-yuan.nix { inherit pkgs; };
  pinentry-fprint-ui = import ./pinentry-fprint-ui { inherit pkgs; };
  rassumfrassum = import ./rassumfrassum.nix { inherit pkgs; };
  vue-language-server = import ./vue-language-server { inherit pkgs; };
}
