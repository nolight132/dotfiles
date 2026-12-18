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
}
