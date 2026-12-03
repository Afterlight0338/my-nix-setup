{ config, lib, pkgs, ... }:

# Steam, GameMode and osu! (lazer with a Discord audio bridge, stable through wine-osu).
let
  cfg = config.custom.gaming;

  osuLazerScript = pkgs.writeShellScriptBin "osu-lazer" ''
    #!/usr/bin/env bash

    export SDL_VIDEODRIVER=WAYLAND
    export SDL_AUDIODRIVER=pulseaudio
    export PIPEWIRE_LATENCY="256/48000"

    (
        sleep 3
        wid="$(${pkgs.xdotool}/bin/xdotool search --all --class 'osu!' 2>/dev/null | head -n1 || true)"
        [ -n "$wid" ] &&
            ${pkgs.xprop}/bin/xprop -id "$wid" -f WM_NAME 8s -set WM_NAME 'osu!' 2>/dev/null || true

        # Link osu! audio into Discord's voice input so calls hear the game
        for _ in {1..6}; do
            osu_fl="$(${pkgs.pipewire}/bin/pw-link -o 2>/dev/null | grep -iE '(osu|ALSA)' | grep -E '_FL$' | head -n1 || true)"
            osu_fr="$(${pkgs.pipewire}/bin/pw-link -o 2>/dev/null | grep -iE '(osu|ALSA)' | grep -E '_FR$' | head -n1 || true)"
            if [ -n "$osu_fl" ] && [ -n "$osu_fr" ]; then
                ${pkgs.pipewire}/bin/pw-link "$osu_fl" "WEBRTC VoiceEngine:input_FL" 2>/dev/null || true
                ${pkgs.pipewire}/bin/pw-link "$osu_fr" "WEBRTC VoiceEngine:input_FR" 2>/dev/null || true
                break
            fi
            sleep 2
        done
    ) >/dev/null 2>&1 &

    COMMAND=()

    if command -v gamemoderun >/dev/null 2>&1; then
        COMMAND+=(gamemoderun)
    fi

    if command -v prime-run >/dev/null 2>&1; then
        COMMAND+=(prime-run)
    elif command -v nvidia-offload >/dev/null 2>&1; then
        COMMAND+=(nvidia-offload)
    fi

    COMMAND+=("${pkgs.osu-lazer-bin}/bin/osu!")

    exec "''${COMMAND[@]}" "$@"
  '';

  osuWineNixosScript = pkgs.writeShellScriptBin "osu-wine-nixos" ''
    #!/usr/bin/env bash
    set -euo pipefail

    AUDIO_FHS="$HOME/.local/share/osuconfig/steam-run-audio"
    WROOT="$HOME/.local/share/osuconfig/wine-osu"
    WINEPREFIX="$HOME/.local/share/wineprefixes/osu-wineprefix"
    OSUPATH_FILE="$HOME/.local/share/osuconfig/osupath"

    if [[ -x "$AUDIO_FHS/bin/steam-run" ]]; then
      STEAM_RUN_BIN="$AUDIO_FHS/bin/steam-run"
    elif command -v steam-run >/dev/null 2>&1; then
      STEAM_RUN_BIN="$(command -v steam-run)"
    elif [ -x "${pkgs.steam-run}/bin/steam-run" ]; then
      STEAM_RUN_BIN="${pkgs.steam-run}/bin/steam-run"
    else
      echo "Audio Steam environment (steam-run) is missing."
      exit 1
    fi

    if [[ ! -x "$WROOT/bin/wine" ]]; then
      echo "Normal wine-osu build is missing from $WROOT/bin/wine"
      echo "If you have not set up osu-winello yet, please run the osu-winello setup script."
      exit 1
    fi

    if [[ -r "$OSUPATH_FILE" ]]; then
      OSUPATH="$(<"$OSUPATH_FILE")"
    else
      OSUPATH="/mnt/useless/osu!"
    fi

    "$STEAM_RUN_BIN" env \
      WROOT="$WROOT" \
      WINEPREFIX="$WINEPREFIX" \
      OSUPATH="$OSUPATH" \
      PULSE_SERVER="unix:$XDG_RUNTIME_DIR/pulse/native" \
      WINEDLLOVERRIDES="winemenubuilder.exe=;" \
      bash -c '
        export LD_LIBRARY_PATH="$WROOT/lib/wine/x86_64-unix:''${LD_LIBRARY_PATH:-}"

        cd "$OSUPATH" || exit 1

        "$WROOT/bin/wine" "osu!.exe" "$@"
      ' bash "$@"
  '';

  # Bare X for osu! with no compositor: NVIDIA only, so just the monitor wired to it lights up.
  osuXorgConf = pkgs.writeText "osu-xorg.conf" ''
    Section "Files"
      ModulePath "${pkgs.xorg-server}/lib/xorg/modules"
      ModulePath "${config.hardware.nvidia.package.bin}/lib/xorg/modules"
      ModulePath "${pkgs.xf86-input-libinput}/lib/xorg/modules"
    EndSection

    Section "ServerFlags"
      Option "AutoAddGPU" "off"
    EndSection

    Section "Device"
      Identifier "nvidia"
      Driver "nvidia"
      BusID "${config.custom.hardware.nvidia.prime.nvidiaBusId}"
    EndSection
  '';

  # Runs from a TTY, Xorg cannot take the screen from inside Hyprland's session.
  mkOsuXorg = name: launcher: let
    client = pkgs.writeShellScript "${name}-client" ''
      xrandr=${pkgs.xrandr}/bin/xrandr
      output="$($xrandr | ${pkgs.gawk}/bin/awk '/ connected/ { print $1; exit }')"
      $xrandr --output "$output" --mode 1920x1080 --rate 240
      # * marks the active mode, kept in the terminal output and handy if it stays at 60
      $xrandr | grep '\*'
      export OSU_XORG=1
      exec ${launcher}
    '';
  in pkgs.writeShellScriptBin name ''
    if [[ "$(tty)" != /dev/tty* ]]; then
      echo "${name} has to start from a TTY: press Ctrl+Alt+F3, log in, run ${name}"
      exit 1
    fi
    dgpu="$(basename "$(readlink -f /dev/dri/nvidia-dgpu)")"
    if ! grep -qx connected /sys/class/drm/"$dgpu"-*/status 2>/dev/null; then
      echo "No monitor on the NVIDIA GPU, this session only drives that one"
      exit 1
    fi
    ${pkgs.xinit}/bin/xinit ${client} -- ${pkgs.xorg-server}/bin/X :9 "vt$XDG_VTNR" \
      -config ${osuXorgConf} -xkbdir ${config.services.xserver.xkb.dir} -nolisten tcp || {
      echo "${name}: X or the game failed, staying here so the error stays readable"
      exit 1
    }
    # Back to Hyprland when the game closes
    session="$(loginctl list-sessions --no-legend | awk '$7 == "tty1" { print $1; exit }')"
    [ -n "$session" ] && loginctl activate "$session"
  '';

  osuLazerDesktopItem = pkgs.makeDesktopItem {
    name = "osu-lazer";
    desktopName = "osu! (Lazer)";
    comment = "osu! Lazer with Discord audio bridge & low-latency Wayland optimization";
    exec = "osu-lazer %U";
    icon = "osu";
    terminal = false;
    type = "Application";
    categories = [ "Game" ];
    startupWMClass = "osu!";
  };

  osuWineDesktopItem = pkgs.makeDesktopItem {
    name = "osu-wine-nixos";
    desktopName = "osu! (Stable / Wine FHS)";
    comment = "osu! stable running with wine-osu in Steam FHS environment";
    exec = "osu-wine-nixos %U";
    icon = "osu";
    terminal = false;
    type = "Application";
    categories = [ "Game" ];
    startupWMClass = "osu!.exe";
  };
in
{
  options.custom.gaming = {
    enable = lib.mkEnableOption "Steam, GameMode and mod managers" // { default = true; };
    osu = {
      enable = lib.mkEnableOption "osu!";
      # Launcher that routes osu! audio into Discord calls and runs it on the dGPU
      lazer = lib.mkEnableOption "osu!lazer" // { default = true; };
      # osu! stable through wine-osu inside steam-run (set up with osu-winello first)
      wine = lib.mkEnableOption "osu! stable via wine-osu";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      # Firewall ports for Remote Play, game servers and LAN transfers
      programs.steam = {
        enable = true;
        remotePlay.openFirewall = true;
        dedicatedServer.openFirewall = true;
        localNetworkGameTransfers.openFirewall = true;
      };

      programs.gamemode.enable = true;

      environment.systemPackages = with pkgs; [
        protonplus
        r2modman
      ];
    })

    (lib.mkIf cfg.osu.enable {
      # Only for xinit from a TTY, greetd + Hyprland stay the normal login
      services.xserver.enable = true;
      services.xserver.autorun = false;
      services.xserver.displayManager.startx.enable = true;
      services.xserver.excludePackages = [ pkgs.xterm ];
    })

    (lib.mkIf (cfg.osu.enable && cfg.osu.lazer) {
      environment.systemPackages = with pkgs; [
        (mkOsuXorg "lazer-xorg" "osu-lazer")
        osu-lazer-bin
        osuLazerScript
        osuLazerDesktopItem
        pipewire
        xdotool
        xprop
      ];
    })

    (lib.mkIf (cfg.osu.enable && cfg.osu.wine) {
      environment.systemPackages = with pkgs; [
        (mkOsuXorg "osu-xorg" "osu-wine-nixos")
        steam-run
        zenity
        wget
        unzip
        cabextract
        libnotify
        xdg-desktop-portal-gtk
        xdotool
        xprop
        osuWineNixosScript
        osuWineDesktopItem
      ];
    })
  ];
}
