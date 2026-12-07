{ lib, ... }:
let
  mkSeagate = _: {
    manufacturer = "Seagate";
    role = "zfs array";
    capacity = "4TB";
  };
  mkToshiba = _: {
    manufacturer = "Toshiba";
    role = "zfs array";
    capacity = "3TB";
  };

  seagatesList = [
    "wwn-0x5000c500e8fb38c1"
    "wwn-0x5000c500e8fb3c9a"
    "wwn-0x5000c500e8fb44a1"
    "wwn-0x5000c500e8fb8de4"
    "wwn-0x5000c500e95106dc"
    "wwn-0x5000c5011515497e"
  ];
  toshibasList = [
    "wwn-0x5000039fc0c49a69"
    "wwn-0x5000039fc0c4836a"
    "wwn-0x5000039fc0c49909"
  ];

  toshibas = lib.genAttrs toshibasList mkToshiba;
  seagates = lib.updateManyAttrsByPath [
    {
      path = [ "wwn-0x5000c500e95106dc" ];
      update = old: old // { other = "old spare"; };
    }
    {
      path = [ "wwn-0x5000c5011515497e" ];
      update =
        old:
        old
        // {
          role = "zfs hot spare";
          friendlyName = "Seagate 4TB 497e (spare)";
        };
    }
  ] (lib.genAttrs seagatesList mkSeagate);

in
{
  disks = {
    "nvme-SAMSUNG_MZVLB256HAHQ-00000_S444NB0K507384" = {
      capacity = "250GB";
      role = "boot";
      friendlyName = "Boot SSD";
      manufacturer = "Samsung";
    };
    "wwn-0x500a0751e608b583" = {
      capacity = "240GB";
      role = "incus";
      friendlyName = "nixos-sandbox SSD";
      manufacturer = "Crucial";
    };
    "nvme-eui.0025385991b0d6e9" = {
      capacity = "512GB";
      role = "L2ARC";
      friendlyName = "L2ARC";
      manufacturer = "Samsung";
    };
    "nvme-eui.5cd2e4e8e6520100" = {
      registerToSMART = false;
      capacity = "16GB";
      role = "SLOG";
      friendlyName = "Optane SLOG";
      manufacturer = "Intel";
    };
  }
  // toshibas
  // seagates;
}
