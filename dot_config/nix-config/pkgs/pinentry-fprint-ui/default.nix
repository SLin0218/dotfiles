{ pkgs }:

pkgs.stdenvNoCC.mkDerivation {
  pname = "pinentry-fprint-ui";
  version = "1.0.0";

  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin $out/share/pinentry-fprint-ui
    cp ${./shell.qml} $out/share/pinentry-fprint-ui/shell.qml

    cat > $out/bin/pinentry-fprint-ui <<'EOF'
#!${pkgs.bash}/bin/bash
set -euo pipefail

DESC=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --desc)
      DESC="''${2:-}"
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done

export FPRINT_PROMPT_DESC="$DESC"
exec ${pkgs.quickshell}/bin/quickshell --path "@out@/share/pinentry-fprint-ui/shell.qml"
EOF

    substituteInPlace $out/bin/pinentry-fprint-ui \
      --replace-fail "@out@" "$out"
    chmod +x $out/bin/pinentry-fprint-ui
    runHook postInstall
  '';

  meta = {
    description = "Quickshell QML animated centered fingerprint prompt for GPG pinentry";
    mainProgram = "pinentry-fprint-ui";
  };
}
