{ lib, ... }:

{
  home.sessionVariables = {
    EDITOR = "vim";
    RUSTC_WRAPPER = "sccache";

    GOPATH = "$HOME/.local/share/go";
    GOBIN = lib.mkDefault "$HOME/.local/bin";
  };

  home.sessionPath = [
    "$HOME/.local/bin"
    "$HOME/.cargo/bin"
    "$HOME/.bun/bin"
  ];
}
