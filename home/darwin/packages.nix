{ pkgs, ... }:

{
  home.packages = with pkgs; [
    # Apps
    bruno

    # Development
    pnpm
    opencode
    rustc
    rust-analyzer
    nodejs
    jdk21
    (google-cloud-sdk.withExtraComponents [
      google-cloud-sdk.components.cloud-firestore-emulator
    ])
    (python3.withPackages (ps: [
      ps.fonttools
      ps.brotli
    ]))
  ];
}
