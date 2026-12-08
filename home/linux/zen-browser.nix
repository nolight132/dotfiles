{ pkgs, inputs, ... }:

let
  system = pkgs.stdenv.hostPlatform.system;

  zenBrowser = pkgs.symlinkJoin {
    name = "zen-browser";
    paths = [ inputs.zen-browser.packages.${system}.default ];

    nativeBuildInputs = [ pkgs.makeWrapper ];

    postBuild = ''
      wrapProgram $out/bin/zen \
        --set MOZ_GTK_TITLEBAR_DECORATION none
    '';
  };
in
{
  home.packages = [ zenBrowser ];
}
