# Returns all Nix module paths in a directory, skipping default.nix and underscore-prefixed helpers.
dir:

let
  entries = builtins.readDir dir;

  isModule =
    name:
    name != "default.nix"
    && builtins.substring 0 1 name != "_"
    && (
      (entries.${name} == "regular" && builtins.match ".*\\.nix" name != null)
      || (entries.${name} == "directory" && builtins.pathExists (dir + "/${name}/default.nix"))
    );
in
map (name: dir + "/${name}") (builtins.filter isModule (builtins.attrNames entries))
