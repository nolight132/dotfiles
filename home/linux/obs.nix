{ pkgs, ... }:

{
  home.packages = [ pkgs.obs-studio ];

  xdg.desktopEntries."com.obsproject.Studio" = {
    name = "OBS Studio";
    genericName = "Streaming/Recording Software";
    comment = "Free and Open Source Streaming/Recording Software";
    exec = "obs --startreplaybuffer";
    icon = "com.obsproject.Studio";
    categories = [
      "AudioVideo"
      "Recorder"
    ];
    startupNotify = true;
    settings.StartupWMClass = "obs";
  };
}
