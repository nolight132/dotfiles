{ lib, pkgs, ... }:

let
  # Shows the screen of an iPhone plugged in over USB. Sound stays on the phone. It relies on the
  # usbmuxd mode and the udev rule from services/usbmuxd.nix.
  iphone-mirror = pkgs.stdenvNoCC.mkDerivation {
    pname = "iphone-mirror";
    version = "0-unstable-2026-10-25";

    # Only the capture protocol is used from here. The window is mirror.py.
    src = pkgs.fetchFromGitHub {
      owner = "Jalrux";
      repo = "iphone-control";
      rev = "2f6d7de7a8a4b011a4d884f72fa4c499b7e10582";
      hash = "sha256-+bF3F/xDEtTsHc58Ao1wgu7KHjPHTf/Q4ZGvCHtIC3E=";
    };

    nativeBuildInputs = with pkgs; [
      copyDesktopItems
      gobject-introspection
      wrapGAppsHook4
    ];

    buildInputs =
      (with pkgs; [
        gtk4
        (python3.withPackages (ps: [ ps.pygobject3 ]))
      ])
      ++ (with pkgs.gst_all_1; [
        gstreamer
        gst-plugins-base
        gst-plugins-good
        gst-plugins-bad
        gst-plugins-rs
      ]);

    dontBuild = true;

    # mirror.py runs `ios` to repair a phone that stopped answering.
    preFixup = ''
      gappsWrapperArgs+=(--prefix PATH : ${lib.makeBinPath [ pkgs.go-ios ]})
    '';

    installPhase = ''
      runHook preInstall

      share=$out/share/iphone-mirror
      install -Dm444 -t $share/iphone_control \
        LICENSE iphone_control/{__init__,screencap,usbfs,valeria}.py
      install -Dm555 ${./mirror.py} $share/mirror.py
      patchShebangs $share/mirror.py
      mkdir -p $out/bin
      ln -s $share/mirror.py $out/bin/iphone-mirror

      runHook postInstall
    '';

    desktopItems = [
      (pkgs.makeDesktopItem {
        name = "dev.nolight.IPhoneMirror";
        desktopName = "iPhone Mirror";
        comment = "Show the screen of the iPhone over USB";
        # Keeps the output in the journal, since the launcher throws it away.
        exec = "${pkgs.systemd}/bin/systemd-cat -t iphone-mirror iphone-mirror";
        icon = "phone";
        categories = [ "Utility" ];
        keywords = [
          "iOS"
          "screen"
        ];
      })
    ];

    meta = {
      description = "View-only USB screen mirroring for an iPhone";
      license = lib.licenses.mit;
      mainProgram = "iphone-mirror";
      platforms = lib.platforms.linux;
    };
  };
in
{
  environment.systemPackages = [ iphone-mirror ];
}
