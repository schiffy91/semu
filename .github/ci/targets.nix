# What CI and `make cache` build, and where the cache lives. Adding a system or an
# attribute here is the whole change: the Makefile and the cache workflow read this file.
#
# Licensing rule (packaging/LICENSES.md, config/assets/NOTICE.md):
# - `systems` lists only cleared code attributes that CI may cache or publish as artifacts.
#   Third-party artwork packages (`bezel-layers`, `visual-assets`) and composed bundles
#   (`semu`, `release`, `release-tree`) are personal-installation outputs and never appear here.
# - `local` lists personal-installation outputs built only on a machine of your own (`make cache-all`).
{
  cache = {
    name = "semu-cache-1";  # the signing key's name; its secret never leaves the machine that signs
    publicKey = "semu-cache-1:GAvdDO5fCGcTJsr1yyVLgnVn7TTyFYnfEkb7fd2zUew=";
    cachix = "";  # a Cachix cache name; CI pushes there only when this and CACHIX_AUTH_TOKEN are set
  };

  # Each entry becomes one CI job per attribute, so a job's disk holds one closure.
  # Only attributes cleared for public binary caching belong here.
  systems = [
    {
      system = "x86_64-linux";
      runner = "ubuntu-24.04";
      attrs = [ "semu-cli" "semu-renderer" "es-de" "retroarch" ];
    }
    {
      system = "aarch64-darwin";
      runner = "macos-15";
      # Cleared Darwin code packages wait on Darwin-cached nixpkgs (issue #1); artwork outputs
      # (`bezel-layers`, `visual-assets`) are personal-installation only and stay in `local`.
      attrs = [ ];
    }
  ];

  # Personal-installation outputs built and cached only on a machine of your own (`make cache-all`).
  # Never published to GitHub Releases or a public Nix cache.
  local = [ "bezel-layers" "visual-assets" "semu" "release" ];
}
