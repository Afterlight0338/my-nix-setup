{ pkgs, ... }:

# Everything about my setup that isn't tied to the Acer laptop's hardware. hosts/nixos pulls
# this in with the laptop bits, and `./setup` (afterlight mode) pulls it into other machines.
{
  imports = [
    ./drives.nix
    ./drive-script.nix
    ./kali-net.nix
    ./uxplay.nix
  ];

  custom = {
    user.name = "afterlight";
    user.description = "Afterlight";

    desktop = {
      splash.enable = true;
      autologin.enable = true;
    };

    hardware = {
      cachyosKernel.enable = true;
      opentabletdriver.enable = true;
      webhid.enable = true;
    };

    gaming.osu = {
      enable = true;
      wine = true;
    };

    apps.devTools.enable = true;
  };

  programs.kdeconnect.enable = true; # also opens 1714-1764 TCP/UDP

  boot.kernelParams = [
    "usb-storage.quirks=152d:0583:u" # external SSD enclosure misbehaves with UAS
  ];

  networking.firewall.allowedTCPPorts = [ 32764 8788 25565 19132 ]; # 25565 Minecraft Java, 19132 Geyser NetherNet signaling
  networking.firewall.allowedUDPPorts = [ 32764 7654 19132 19133 ]; # 19132 Bedrock RakNet, 19133 Geyser NetherNet

  users.users.afterlight.extraGroups = [ "input" ]; # ~/key-checker reads the Sayo pad via evdev

  # Here instead of hand-made links into old generations, which the weekly cleanup deletes
  environment.systemPackages = [
    pkgs.ffmpeg
    pkgs.electron # ~/.local/bin/whatsapp (~/.config/whatsapp-custom)
    # Sandbox for the osu!lazer AppImage that ~/.local/bin/osu-lazer extracts from ~/Downloads;
    # built with the system so its libraries always match the graphics driver.
    (pkgs.buildFHSEnv {
      name = "osu-fhs-runner";
      targetPkgs = p: (p.appimageTools.defaultFhsEnvArgs.targetPkgs p) ++ [ p.icu p.zlib ];
      multiPkgs = pkgs.appimageTools.defaultFhsEnvArgs.multiPkgs;
      # No extra /etc/egl bind: since 26.11 buildFHSEnv links host /etc/egl itself, and binding
      # onto that symlink makes bwrap abort ("Can't mount on symlink destination").
      runScript = "bash";
    })
  ];
}
