{ pkgs }:

pkgs.buildNpmPackage rec {
  pname = "vue-language-server";
  version = "3.4.5";

  src = pkgs.lib.cleanSourceWith {
    src = ./.;
    filter =
      path: _type:
      let
        base = baseNameOf path;
      in
      base == "package.json" || base == "package-lock.json";
  };

  npmDepsHash = "sha256-cvrogq6c5HaJLm5nuJ2gAn/VDlS8cxtYhy5mfc0B5OE=";

  dontNpmBuild = true;
  npmInstallFlags = [ "--omit=optional" ];

  # Keep $out/bin/vue-language-server as a direct symlink into
  # node_modules/@vue/language-server/bin/vue-language-server.js so `realpath`
  # resolves inside the `@vue/language-server` package (with sibling
  # `@vue/typescript-plugin` discoverable by rassumfrassum's `vue` preset).
  postInstall = ''
    target="$out/lib/node_modules/vue-language-server-bundle/node_modules/@vue/language-server/bin/vue-language-server.js"
    chmod +x "$target"
    patchShebangs "$target"
    mkdir -p "$out/bin"
    ln -sf "$target" "$out/bin/vue-language-server"
  '';

  meta = with pkgs.lib; {
    description = "Official Vue.js language server with @vue/typescript-plugin";
    homepage = "https://github.com/vuejs/language-tools";
    license = licenses.mit;
    mainProgram = "vue-language-server";
  };
}
