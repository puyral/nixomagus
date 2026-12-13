{ lib, ... }:
{
  time.timeZone = "Europe/Vienna";

  i18n = {
    defaultLocale = "en_US.UTF-8"; # for compatibility
    extraLocaleSettings = (
      lib.genAttrs' [
        "TIME"
        "NUMERIC"
        "MONETARY"
        "PAPER"
        "MEASUREMENT"
        "ADDRESS"
        "TELEPHONE"
        "NAME"
        "IDENTIFICATION"
      ] (x: lib.nameValuePair "LC_${x}" "de_AT.UTF-8")
    );
  };
}
