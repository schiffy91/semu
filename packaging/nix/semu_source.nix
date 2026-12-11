# The immutable declarative configuration payload.
{ lib, stdenvNoCC }:

let
  repositoryRoot = ../..;
  runtimeSource = lib.fileset.toSource {
    root = repositoryRoot;
    fileset = lib.fileset.unions [
      (repositoryRoot + "/config")
      (repositoryRoot + "/ui")
    ];
  };
in
stdenvNoCC.mkDerivation {
  pname = "semu-source";
  version = "0.2.0";
  src = runtimeSource;
  dontBuild = true;

  installPhase = ''
    mkdir -p "$out/share/semu"
    cp -r config "$out/share/semu/config"
    cp -r ui "$out/share/semu/ui"
  '';

  meta = {
    description = "Semu declarative configuration and assets";
    license = with lib.licenses; [ mit isc gpl2Plus gpl3Plus mpl20 ];
  };
}
