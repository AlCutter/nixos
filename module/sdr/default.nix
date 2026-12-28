{ config, lib, pkgs, inputs, ...}:

{
  hardware.rtl-sdr.enable = true;

  # Enable SDRplay API service
  services = {
    sdrplayApi.enable = true;
    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      jack.enable = true;   # useful for patchbay routing via qjackctl
      extraConfig.pipewire = {
        "91-loopback" = {
          "context.modules" = [
            {
              name = "libpipewire-module-loopback";
              args = {
                "audio.position" = "FL,FR";
                "capture.props" = {
                  "media.class" = "Audio/Sink";
                  "node.name" = "loopback-sink";
                  "node.description" = "Loopback Virtual Sink";
                  # Make it selectable in desktop audio controls
                  "device.description" = "Loopback Virtual Sink";
                  "device.class" = "sound";
                  "device.icon-name" = "audio-card";
                  "node.virtual" = false;
                };
                "playback.props" = {
                  "node.name" = "loopback-sink.output";
                  "node.passive" = true;
                };
              };
            }
            {
              name = "libpipewire-module-loopback";
              args = {
                "audio.position" = "FL,FR";
                "capture.props" = {
                  "media.class" = "Audio/Sink";
                  "node.name" = "loopback-sink-2";
                  "node.description" = "Loopback Virtual Sink 2";
                  # Make it selectable in desktop audio controls
                  "device.description" = "Loopback Virtual Sink 2";
                  "device.class" = "sound";
                  "device.icon-name" = "audio-card";
                  "node.virtual" = false;
                };
                "playback.props" = {
                  "node.name" = "loopback-sink-2.output";
                  "node.passive" = true;
                };
              };
            }
          ];
        };
      };
    };
  };

  security.rtkit.enable = true;

  # Grant non-root USB access
  users.users.al.extraGroups = [ "plugdev" ];

  # sdroxide's udev rules (RTL-SDR, RX-888, Airspy, HackRF, ...), shipped in
  # the package under $out/etc/udev/rules.d.
  services.udev.packages = [ pkgs.sdroxide ];

  nixpkgs.overlays = [
    (self: super: {
      soapysdr-with-plugins = super.soapysdr.override {
        extraPackages = [ self.soapyrtlsdr self.soapysdrplay ];
      };

      sdroxide = self.callPackage ../../pkgs/sdroxide/package.nix { };
    })
  ];

  programs.onair = {
    enable = true;
    users = [ "al" ];
  };

  # SDR applications available in nixpkgs
  environment.systemPackages = with pkgs; [
    limesuite
    sdrpp        # Cross-platform SDR software
    gqrx         # SDR receiver
    rtl-sdr      # RTL2832U utilities
    soapysdr-with-plugins     # Hardware abstraction layer
    soapyremote
    sdroxide          # SDR transceiver (SoapySDR + native USB drivers)
    wsjtx
    wsjtz
  ];

  nixpkgs.config.allowUnfree = true;

}
