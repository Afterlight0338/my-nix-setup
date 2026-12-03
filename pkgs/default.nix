{ inputs }:

final: prev: {
  linuwu-sense = final.callPackage ./damx/linuwu-sense.nix {
    src = inputs.linuwu-sense-src;
    linuxPackages = final.linuxPackages;
  };
  damx-daemon = final.callPackage ./damx/damx-daemon.nix { };
  damx-gui = final.callPackage ./damx/damx-gui.nix { };
  damx-suite = final.callPackage ./damx/damx-suite.nix { };
  # Plain import: callPackage's override wrapper would shadow kernel.override, which NixOS calls
  cachyos-eac = import ./cachyos-eac { inherit (final) lib pkgs stdenvNoCC fetchurl zstd kmod; };

  # Discord's 2026-11-04 rspack update breaks Vencord < 1.15.16: blank window, "i.A is not a constructor".
  # Same as nixpkgs master 19375cd025; drop this once the nixpkgs lock has vencord >= 1.15.16.
  vencord = prev.vencord.overrideAttrs (finalAttrs: old: {
    version = "1.15.16";
    src = prev.fetchFromGitHub {
      owner = "Vendicated";
      repo = "Vencord";
      tag = "v${finalAttrs.version}";
      hash = "sha256-aUJubLJpyLAZWiOezqFxPY6oVPgWVPQpajFqrJvrO9U=";
    };
    patches = [ ];
    postPatch = "";
    pnpmDeps = prev.fetchPnpmDeps {
      inherit (finalAttrs) pname src;
      pnpm = prev.pnpm_11;
      fetcherVersion = 4;
      hash = "sha256-HS8uZNepvDefjrsG3buVLFCVv7sHvazcwdpcT3EQ/78=";
    };
  });
}
