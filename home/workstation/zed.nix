{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs.stdenv.hostPlatform) isLinux isDarwin;
  repo = "${config.home.homeDirectory}/Dotfiles/home/workstation/zed";

  # On macOS the cli opens the bundle it ships in, which is not the copy Home Manager installs.
  # When that copy is already running, the cli never gets its handshake and hangs.
  darwinApp = "${config.home.homeDirectory}/${config.targets.darwin.copyApps.directory}/Zed.app";
  darwinZed = pkgs.symlinkJoin {
    inherit (pkgs.zed-editor) name meta;
    paths = [ pkgs.zed-editor ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/zeditor --add-flag --zed --add-flag "${darwinApp}"
    '';
  };
in
{
  home.packages = [
    (if isDarwin then darwinZed else pkgs.zed-editor)
    pkgs.nixd
    pkgs.nixfmt
  ]
  ++ lib.optionals isLinux [ pkgs.clang-tools ];

  home.sessionVariables.VISUAL = "zeditor";
  programs.fish.shellAliases.zed = "zeditor .";

  xdg.configFile = {
    "zed/settings.json".source = config.lib.file.mkOutOfStoreSymlink "${repo}/settings.json";
    "zed/keymap.json".source = config.lib.file.mkOutOfStoreSymlink "${repo}/keymap.json";
  };
}
