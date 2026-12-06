{
  config,
  lib,
  pkgs,
  ...
}:
{
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    audio.enable = true;

    wireplumber.enable = true;
    pulse.enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
  };
  services.pulseaudio.enable = false;
  environment.systemPackages = [ pkgs.pipewire.jack ]; # pw-jack wrapper
}
