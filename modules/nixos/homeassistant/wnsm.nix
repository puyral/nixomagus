{
  lib,
  buildHomeAssistantComponent,
  fetchFromGitHub,
  home-assistant,
}:

buildHomeAssistantComponent rec {
  owner = "DarwinsBuddy";
  domain = "wnsm";
  version = "1.9.1";

  src = fetchFromGitHub {
    inherit owner;
    repo = "WienerNetzeSmartmeter";
    tag = "v${version}";
    hash = "sha256-f0gn9eBpytTkcckbKAhAYPpWUYbvitXF8sJB2Vgyqog=";
  };

  dependencies = with home-assistant.python3Packages; [
    lxml
    python-dateutil
    requests
  ];

  meta = {
    description = "Home Assistant custom integration for Wiener Netze Smartmeter";
    homepage = "https://github.com/DarwinsBuddy/WienerNetzeSmartmeter";
    changelog = "https://github.com/DarwinsBuddy/WienerNetzeSmartmeter/releases/tag/v${version}";
    license = lib.licenses.mit;
  };
}
