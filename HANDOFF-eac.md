# EAC Linux v2 / Fortnite handoff (2026-10-28)

Goal: play Fortnite on Linux and drop Windows. User is WAITING for Epic to ship it. Nothing built or changed.

## Status of the world
- Fortnite for Linux is NOT released. Epic ships it via the Epic Games Launcher once EAC Linux v2 has "a critical mass of distro maintainers". No date.
- Officially supported: Ubuntu 22.04+, Fedora 43+, Debian 12+. NixOS + custom kernel is unsupported.
- EAC v2 needs: Secure Boot, TPM 2.0, measured boot, IOMMU, kernel lockdown, signed kernel + signed modules, BPF LSM (systemd service + eBPF, no Epic kernel module).
- CachyOS PR https://github.com/CachyOS/linux-cachyos/pull/1084 (ptr1337, opened 2026-10-17, OPEN at time of writing) adds `linux-cachyos-eac`:
  - `_eac=yes` forces lockdown integrity, no hibernation, IOMMU on, module sig enforce.
  - cmdline needed: `lockdown=integrity lsm=landlock,lockdown,yama,integrity,bpf iommu.passthrough=0 intel_iommu=on module.sig_enforce=1 sysctl.kernel.kexec_load_disabled=1`
  - DKMS modules will not load; nvidia must be built in-tree with the kernel (Arch-only packages in the PR).
  - image must be signed (`_eac_sbsign_key/_cert`) with a key on Epic's well-known list; unverified whether a self-owned key is accepted.
  - PKGBUILD, so it does not install on NixOS as-is; the config + signing would need porting to the flake.

## This machine vs requirements (checked 2026-10-28)
- OK: Secure Boot enabled (user keys), TPM2 present, AMD IOMMU present (ivhd0).
- MISSING: lockdown (no /sys/kernel/security/lockdown), LSM list lacks lockdown/integrity (has landlock,yama,bpf,ima), no module.sig_enforce, kexec_load_disabled=0, no iommu.passthrough=0, nvidia modules unsigned/not built with kernel, signing key not known to be on Epic's list.
- Hardware: Ryzen 5 7535HS, RTX 3050 6GB Laptop + Radeon 680M hybrid. Kernel in use: linux-cachyos-bore-x86_64-v3 7.2.8 via flake.

## Plan when Fortnite actually ships (do NOT start before; write plan, wait for go)
1. Re-check Epic's announcement + PR 1084 state + which distros/keys are officially accepted.
2. Test first on Fedora (spare partition) or a VM before touching NixOS (per new-distro recipe).
3. Only if NixOS is still wanted: separate boot entry/specialisation, not the daily kernel; port lockdown + sig-enforce config, sign nvidia with kernel build, sort out the signing key.
4. Do not wipe Windows until Fortnite is verified working.

## Update 2026-11-18
- Fortnite for Linux still NOT released, no date (Epic post is login-walled; press coverage from Oct only).
- PR 1084 has SHIPPED: CachyOS wiki page https://wiki.cachyos.org/configuration/easy_anti_cheat/
  - Packages: linux-cachyos-eac, systemd-boot-cachyos-signed, cachyos-eac-signing-key, linux-cachyos-eac-nvidia-open (Turing+).
  - Key question answered: you keep your own SB keys and APPEND "CachyOS EAC CA" to db (`sbctl enroll-keys --append --partial db --custom --ignore-immutable`). CachyOS signs the EAC kernel + its systemd-boot; never sbctl-sign those.
  - Boot via CachyOS signed systemd-boot (or BootNext from Limine/rEFInd). GRUB is not a supported path.
  - Only modules signed at kernel build time load; DKMS dead in that entry.
- This machine now (kernel 7.3.4): SB on (user), TPM2 ok, IOMMU groups present. Still missing: lockdown [none], sig_enforce N, kexec_load_disabled 0, no iommu.passthrough=0, nvidia 595 unsigned, CachyOS EAC CA not in db.
- Realistic NixOS route: repackage CachyOS's prebuilt signed linux-cachyos-eac + nvidia-open modules + signed systemd-boot as a separate EFI entry (BootNext), not a self-built kernel (a self-built one would need our own key accepted by Epic, unknown). Still: wait for Fortnite, then plan + go.

## Update 2026-11-18 (b): Epic post read (user pasted it)
- Well-known key list (db + MOK): Canonical, Fedora SB CA, Universal Blue, Debian, openSUSE, SUSE, Rocky, AlmaLinux, Microsoft UEFI CA. **CachyOS NOT listed, NixOS has no key** -> the "repackage CachyOS EAC kernel on NixOS" idea above does not pass today.
- Only keys used in the game session's boot chain + modules must be well-known; own db keys for other entries are fine. ALL enrolled MOKs must be well-known (Fedora akmod-nvidia MOK = fail).
- Out-of-tree modules (nvidia) must be signed by an org with a well-known key: Ubuntu (Canonical-signed prebuilt nvidia) or Bazzite nvidia image (ublue-signed kmods) qualify.
- This machine: db already has Microsoft UEFI CA 2011 + 2023 -> shim-based distros boot without key changes. Boot it from its own firmware entry (BootNext), NOT chainloaded from our user-signed GRUB (would put our key in the measured chain).
- Disk: no free space (p3 = sacred GRUB + maigen-data, 13G free; / 89%; Windows "useful" 862G). A Bazzite/Ubuntu install needs ~60-100G carved from somewhere.
- Recommended route once Fortnite ships: Bazzite (nvidia) or Ubuntu on its own partition, firmware entry, no MOKs. NixOS stays daily driver.
