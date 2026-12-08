{ computer, ... }:
{
  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot = {
    # ovh machines boot via their provider's bootloader instead
    enable = !computer.ovh;
    memtest86.enable = true;
  };
  boot.loader.efi.canTouchEfiVariables = true;
}
