{ pkgs, ... }:

# Acer Nitro V 15 (ANV15-41): Ryzen 5 7535HS + RTX 3050, dual-booting CachyOS's GRUB.
# The rest of my setup lives in personal.nix.
{
  imports = [
    ./hardware-configuration.nix
    ./boot-bridge.nix
    ./personal.nix
    ./study-lock.nix
    ./eac.nix
  ];

  networking.hostName = "nixos";

  custom.hardware = {
    nvidia.enable = true;
    # 0000:75:00.0 and 0000:01:00.0 in lspci
    nvidia.prime.amdBusId = "PCI:117:0:0";
    nvidia.prime.nvidiaBusId = "PCI:1:0:0";
    laptop = {
      enable = true;
      damx = true;
      linuwuSense = true;
    };
  };

  boot.kernelParams = [ "amd_pstate=active" ];

  # No disk swap (btrfs, disk near full); compressed swap in RAM as an OOM safety net
  zramSwap.enable = true;

  # Same btrfs fs for / /home /nix; zstd:1 compresses new writes (existing data stays as is)
  fileSystems."/".options = [ "compress=zstd:1" ];
  fileSystems."/home".options = [ "compress=zstd:1" ];
  fileSystems."/nix".options = [ "compress=zstd:1" ];

  # Cap logs and crash dumps (journal was 1.2G, coredumps 612M)
  services.journald.settings.Journal.SystemMaxUse = "500M";
  systemd.coredump.settings.Coredump.MaxUse = "500M";

  # Monthly btrfs checksum scrub; / /home /nix are one fs, so scrub it once
  services.btrfs.autoScrub = { enable = true; fileSystems = [ "/" ]; };

  # iPad / iPhone file access over USB (AstroDX charts)
  services.usbmuxd.enable = true;
  # anki-bin: the official release; the source build broke on 2026-11-07 (uv resolves offline)
  environment.systemPackages = [ pkgs.libimobiledevice pkgs.ifuse pkgs.anki-bin ];

  # Load the iGPU in the initrd so the boot splash shows at native resolution right away
  boot.initrd.kernelModules = [ "amdgpu" ];

  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="cpu", ATTR{cpufreq/energy_performance_preference}="performance"
    # Stable names for the two GPUs; ~/.config/uwsm/env-hyprland picks one at login
    KERNEL=="card*", KERNELS=="0000:01:00.0", SUBSYSTEM=="drm", SUBSYSTEMS=="pci", SYMLINK+="dri/nvidia-dgpu"
    KERNEL=="card*", KERNELS=="0000:75:00.0", SUBSYSTEM=="drm", SUBSYSTEMS=="pci", SYMLINK+="dri/amd-igpu"
  '';

  system.stateVersion = "26.05";
}
