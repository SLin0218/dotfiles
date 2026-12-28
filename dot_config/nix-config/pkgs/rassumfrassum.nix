{ pkgs }:

pkgs.rassumfrassum.overrideAttrs (_old: {
  version = "0.3.5-unstable-2026-12-28";

  src = pkgs.fetchFromGitHub {
    owner = "joaotavora";
    repo = "rassumfrassum";
    rev = "4a362fe50b375c04672e295434fabc48f699df7c";
    hash = "sha256-Y8v+2EQT1LTcbqvpfm7QkfcsHxC2IhX9Kk95B2SquE8=";
  };
})
