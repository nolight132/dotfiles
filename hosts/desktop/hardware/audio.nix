{
  inputs,
  lib,
  pkgs,
  ...
}:

{
  imports = [ inputs.mf-cli.nixosModules.default ];

  hardware.minifuse.enable = true;

  security.rtkit.enable = true;

  users.users."nolight".extraGroups = [ "audio" ];

  security.pam.loginLimits = [
    {
      domain = "@audio";
      item = "memlock";
      type = "-";
      value = "unlimited";
    }
    {
      domain = "@audio";
      item = "rtprio";
      type = "-";
      value = "95";
    }
  ];

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  systemd.user.services = lib.genAttrs [ "pipewire" "pipewire-pulse" "wireplumber" ] (_: {
    restartIfChanged = false;
  });

  services.pipewire.extraConfig.pipewire."92-low-latency" = {
    "context.properties" = {
      "default.clock.rate" = 48000;
      "default.clock.quantum" = 128;
      "default.clock.min-quantum" = 128;
      "default.clock.max-quantum" = 1024;
      "default.clock.allowed-rates" = [
        44100
        48000
        88200
        96000
        176400
        192000
      ];
    };
  };

  # The MiniFuse 1 in pro-audio mode delivers its single mic input on both AUX0 and AUX1, and
  # PipeWire has been seen to slip AUX1 a whole quantum behind AUX0, which smears the mic in stereo.
  # This mono source reads AUX0 alone so EasyEffects gets one copy of the mic and nothing can drift.
  services.pipewire.extraConfig.pipewire."93-minifuse-mic" = {
    "context.modules" = [
      {
        name = "libpipewire-module-loopback";
        args = {
          "node.description" = "MiniFuse Mic";
          "capture.props" = {
            "node.name" = "minifuse_mic_capture";
            "target.object" = "alsa_input.usb-ARTURIA_MiniFuse_1_8831400608240498-00.pro-input-0";
            "audio.position" = [ "AUX0" ];
            "stream.dont-remix" = true;
            # EasyEffects reroutes every recording stream into its own source unless it cannot move it.
            "node.dont-move" = true;
          };
          "playback.props" = {
            "node.name" = "minifuse_mic";
            "media.class" = "Audio/Source";
            "audio.position" = [ "MONO" ];
          };
        };
      }
    ];
  };

  services.pipewire.wireplumber.extraConfig."51-disable-brio-audio" = {
    "monitor.alsa.rules" = [
      {
        matches = [
          {
            "node.name" = "~alsa_.*Brio.*";
          }
        ];

        actions = {
          update-props = {
            "node.disabled" = true;
          };
        };
      }
    ];
  };

  services.pipewire.wireplumber.extraConfig."52-minifuse-driver-priority" = {
    "monitor.alsa.rules" = [
      {
        matches = [
          {
            "node.name" = "~alsa_input\\.usb-ARTURIA_MiniFuse_1_.*";
          }
        ];

        actions = {
          update-props = {
            "priority.driver" = 1000;
          };
        };
      }
      {
        matches = [
          {
            "node.name" = "~alsa_output\\.usb-ARTURIA_MiniFuse_1_.*";
          }
        ];

        actions = {
          update-props = {
            "priority.driver" = 3000;
          };
        };
      }
    ];
  };

  environment.systemPackages = with pkgs; [
    pulseaudio # pactl and friends
    pavucontrol
    easyeffects
    playerctl
    qpwgraph
  ];
}
