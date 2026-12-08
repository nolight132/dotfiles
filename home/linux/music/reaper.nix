{ lib, pkgs, ... }:

let
  reaper = pkgs.symlinkJoin {
    name = "reaper";
    paths = [ (pkgs.reaper.override { jackLibrary = pkgs.pipewire.jack; }) ];

    nativeBuildInputs = [ pkgs.makeWrapper ];

    postBuild = ''
      wrapProgram $out/bin/reaper \
        --run '${lib.getExe pkgs.yabridgectl} sync --prune >/dev/null 2>&1 || true'
    '';
  };
in
{
  home.packages = [ reaper ];
}
