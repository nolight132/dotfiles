{ pkgs, ... }:

let
  neural-amp-modeler-lv2 = pkgs.neural-amp-modeler-lv2.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      find . -name CMakeLists.txt -exec sed -i -E \
        '/source_group\(TREE/!s/source_group\(([^ ]+) \$\{CMAKE_CURRENT_SOURCE_DIR\} FILES/source_group(\1 FILES/' {} +
    '';
  });
in
{
  home.packages = with pkgs; [
    ratatouille-lv2
    neural-amp-modeler-lv2
    neuralrack
    calf
    guitarix-vst
  ];
}
