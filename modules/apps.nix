{ config, lib, pkgs, ... }:

# Everyday desktop apps, Flatpak, OBS virtual camera.
let
  cfg = config.custom.apps;
in
{
  options.custom.apps = {
    enable = lib.mkEnableOption "the desktop apps" // { default = true; };
    flatpak.enable = lib.mkEnableOption "Flatpak" // { default = true; };
    obsVirtualCam.enable = lib.mkEnableOption "the OBS virtual camera" // { default = true; };
    devTools.enable = lib.mkEnableOption "dotnet, JDK, scrcpy, ani-cli, qemu";
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      environment.systemPackages = with pkgs; [
        (discord.override {
          withOpenASAR = true; # faster startup
          withVencord = true;
        })
        whatsapp-electron
        loupe kdePackages.kate
        mpv vlc yt-dlp easyeffects
        qbittorrent gparted ntfs3g
        tty-clock lavat cavasik
      ];
    }

    (lib.mkIf cfg.flatpak.enable {
      services.flatpak.enable = true;
      # nixpkgs dropped Brave (2026-11-07); Brave's own Flathub build updates through `update`.
      # Install once: flatpak install --user flathub com.brave.Browser
      environment.systemPackages = [
        (pkgs.writeShellScriptBin "brave" ''exec flatpak run com.brave.Browser "$@"'')
      ];
    })

    (lib.mkIf cfg.obsVirtualCam.enable {
      boot.extraModulePackages = [ config.boot.kernelPackages.v4l2loopback ];
      boot.kernelModules = [ "v4l2loopback" ];
      boot.extraModprobeConfig = ''
        options v4l2loopback devices=1 video_nr=10 card_label="OBS Virtual Camera" exclusive_caps=1
      '';
      environment.systemPackages = [ pkgs.v4l-utils ];
    })

    (lib.mkIf cfg.devTools.enable {
      environment.systemPackages = with pkgs; [
        dotnet-sdk_8 jdk jdt-language-server zed-editor
        scrcpy ani-cli qemu ghidra
      ];
      # Stable paths for the REA MCP (GHIDRA_INSTALL_DIR / JAVA_HOME); Ghidra 12.2 needs JDK 25.
      environment.etc."rea/ghidra".source = "${pkgs.ghidra}/lib/ghidra";
      environment.etc."rea/jdk".source = pkgs.jdk25;
    })
  ]);
}
