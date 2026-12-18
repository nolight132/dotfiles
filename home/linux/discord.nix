{ inputs, ... }:

{
  imports = [ inputs.nixcord.homeModules.nixcord ];

  programs.nixcord = {
    enable = true;

    discord.electron = {
      enable = true;
      clientMod = "equicord";
      openASAR.enable = false;
      krisp.enable = true;
    };

    # Noctalia renders rosepuccin.css into the themes directory and Equicord reloads it on every change.
    config = {
      enabledThemes = [ "rosepuccin.css" ];
      transparent = true;

      plugins = {
        fakeNitro.enable = true;
        noTrack.enable = true;
        noTypingAnimation.enable = true;
        silentTyping.enable = true;
      };
    };
  };

  # Replaces the package's entry so Discord starts through novpn and its traffic skips Proton VPN.
  xdg.desktopEntries.discord = {
    name = "Discord";
    genericName = "Instant Messenger";
    comment = "All-in-one cross-platform voice and text chat for gamers";
    icon = "discord";
    exec = "novpn discord --url -- %u";
    mimeType = [ "x-scheme-handler/discord" ];
    categories = [
      "Network"
      "InstantMessaging"
    ];
    settings.StartupWMClass = "discord";
  };
}
