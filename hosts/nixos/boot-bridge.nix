{ config, lib, pkgs, ... }:

let
  grubDirectScript = pkgs.writeShellScript "generate-grub-direct" ''
    set -euo pipefail
    shopt -s nullglob
    export PATH=${pkgs.coreutils}/bin:${pkgs.diffutils}/bin:${pkgs.findutils}/bin:${pkgs.gnused}/bin

    # Secure Boot: GRUB hands kernels to the firmware, so each kernel must carry
    # our sbctl signature. Initrds are not checked. Fail the rebuild rather than
    # leave an unbootable default entry.
    db_cert=/var/lib/sbctl/keys/db/db.pem
    if [ ! -f "$db_cert" ]; then
      echo "boot-bridge: sbctl keys missing in /var/lib/sbctl, cannot sign kernels" >&2
      exit 1
    fi
    for kernel in /boot/EFI/nixos/*-bzImage.efi; do
      ${pkgs.sbsigntool}/bin/sbverify --cert "$db_cert" "$kernel" >/dev/null 2>&1 && continue
      # The eac specialisation's kernel must keep CachyOS's signature only (eac.nix)
      ${pkgs.sbsigntool}/bin/sbverify --cert ${pkgs.cachyos-eac.signingKey}/cachyos-eac-ca.crt "$kernel" >/dev/null 2>&1 && continue
      ${pkgs.sbctl}/bin/sbctl sign "$kernel"
      ${pkgs.sbsigntool}/bin/sbverify --cert "$db_cert" "$kernel" >/dev/null
    done

    # CachyOS in @cachyos on p3 (.boot-rework/cachyos-install.sh): sign its kernels in place.
    # Its own sbctl hook re-signs linux-cachyos after pacman updates; this covers the rest.
    # Never the EAC kernel: it must carry only CachyOS's signature. Warn only.
    for kernel in /mnt/linux-nvme0/@cachyos/boot/vmlinuz-*; do
      case "$kernel" in *-eac*) continue ;; esac
      ${pkgs.sbsigntool}/bin/sbverify --cert "$db_cert" "$kernel" >/dev/null 2>&1 && continue
      ${pkgs.sbctl}/bin/sbctl sign "$kernel" || echo "boot-bridge: could not sign $kernel" >&2
    done

    # systemd-boot's GC deletes every unknown file in EFI/nixos (grub-direct.cfg too)
    # before this runs. If generating fails, put the last good menu back so GRUB
    # still lists NixOS. Subdirectories are not GC'd.
    esp=''${ESP:-/boot}
    last_good=$esp/EFI/nixos/.last-good/grub-direct.cfg
    if ! ${pkgs.bash}/bin/bash ${./generate-grub-direct.sh}; then
      if [ -f "$last_good" ]; then
        cp "$last_good" "$esp/EFI/nixos/grub-direct.cfg"
        echo "boot-bridge: generation failed, restored last good grub-direct.cfg" >&2
      fi
      exit 1
    fi
    install -Dm0644 "$esp/EFI/nixos/grub-direct.cfg" "$last_good"

    # bootctl may put systemd-boot at the fallback path; keep it the signed CachyOS GRUB.
    if [ -f /boot/EFI/cachyos/grubx64.efi ] &&
       ! cmp -s /boot/EFI/cachyos/grubx64.efi /boot/EFI/BOOT/BOOTX64.EFI; then
      install -Dm0644 /boot/EFI/cachyos/grubx64.efi /boot/EFI/BOOT/BOOTX64.EFI
    fi
  '';
in
{
  boot.loader.grub.enable = lib.mkForce false;

  boot.loader.systemd-boot = {
    enable = lib.mkForce true;
    configurationLimit = lib.mkForce 10;
    # systemd 262 bootctl reports "skipped foreign BOOTX64.EFI" (our GRUB) as ESRCH
    # and fails the switch; graceful ignores ESRCH/ESTALE (bootctl-install.c:884).
    graceful = true;
    extraInstallCommands = lib.mkForce ''
      ${grubDirectScript}
    '';
  };

  boot.loader.efi = {
    canTouchEfiVariables = lib.mkForce false;
    efiSysMountPoint = lib.mkForce "/boot";
  };

  boot.loader.timeout = lib.mkForce 10;

  environment.systemPackages = [ pkgs.sbctl ];
}
