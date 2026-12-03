{ config, lib, pkgs, inputs, ... }:

# Updating without surprises, no Nix knowledge needed (see RECOVERY.md):
# - `update` changes nothing unless the new system builds and its kernel is prebuilt, then
#   installs it for the next boot, never under a running session.
# - `rollback` goes back to the previous system (or to the one picked in the boot menu).
# - after every login, update-check moves nix profile apps onto the system's nixpkgs
#   (GPU apps from another nixpkgs can't load a newer graphics driver) and reports breakage.
let
  cfg = config.custom.system.safeUpdates;

  # nixos-rebuild follows /etc/nixos/flake.nix to the repo, so the scripts do the same
  findFlake = ''
    flake="$(dirname "$(readlink -f /etc/nixos/flake.nix)")"
    if [[ ! -f "$flake/flake.lock" ]]; then
      echo "Can't find the system flake (/etc/nixos/flake.nix should link to it)." >&2
      exit 1
    fi
  '';

  update = pkgs.writeShellApplication {
    name = "update";
    runtimeInputs = with pkgs; [ coreutils git gnugrep ];
    text = ''
      ${findFlake}
      cd "$flake"
      config_attr="$flake#nixosConfigurations.$(hostname).config"

      step() { printf '\n\033[1m%s\033[0m\n' "$*"; }
      give_up() {
        git checkout -- flake.lock
        echo "$1"
        echo "Nothing was changed. Try again in a few days."
        exit 1
      }

      if ! git diff --quiet -- flake.lock; then
        echo "flake.lock in $flake has uncommitted changes."
        echo "Commit them, or undo them with: git -C $flake checkout flake.lock"
        exit 1
      fi

      step "1/5 Looking for newer versions"
      if ! nix flake update; then
        git checkout -- flake.lock
        echo "Couldn't fetch updates (no internet?). Nothing was changed."
        exit 1
      fi
      if git diff --quiet -- flake.lock; then
        echo "Already up to date."
        exit 0
      fi

      step "2/5 Checking the new kernel is prebuilt"
      broken="The new version has an error (above). If a package was removed from nixpkgs, the config needs changing first."
      kernel="$(nix eval --raw "$config_attr.boot.kernelPackages.kernel.drvPath")" || give_up "$broken"
      if ! plan="$(nix build --dry-run "$config_attr.system.build.toplevel" 2>&1)"; then
        grep -E '^\s*error:' <<<"$plan" | tail -n 3
        give_up "$broken"
      fi
      if grep -qF "$kernel" <<<"$plan"; then
        give_up "The new kernel isn't in the binary cache yet, building it here would take hours."
      fi

      step "3/5 Building the new system (nothing is installed yet)"
      new="$(nix build --no-link --print-out-paths "$config_attr.system.build.toplevel")" ||
        give_up "The new version doesn't build."
      changes="$(nix store diff-closures /run/current-system "$new" |
        grep -E '^(linux|mesa|nvidia|hyprland|quickshell|caelestia|qtbase|glibc|systemd)' || true)"
      echo "''${changes:-No notable changes.}"

      step "4/5 Installing it for the next boot (asks for your password)"
      sudo nixos-rebuild boot || give_up "Installing failed."
      git commit --quiet -m "update: newer flake inputs" -- flake.lock

      # Flatpak apps (Brave, OBS) update right away, not at the next boot
      if command -v flatpak >/dev/null; then
        step "5/5 Updating Flatpak apps (Brave, OBS, ...)"
        sudo flatpak update -y --noninteractive --system || echo "System Flatpak update failed, run 'flatpak update' later."
        flatpak update -y --noninteractive --user || echo "Flatpak update failed, run 'flatpak update' later."
      fi

      echo
      echo "Done. The new version starts after a reboot; the old one stays in the boot menu."
      echo "About a minute after you log in, a check runs and tells you if something broke."
      read -rp "Reboot now? [y/N] " answer
      if [[ "$answer" == [yY]* ]]; then
        systemctl reboot
      fi
    '';
  };

  rollback = pkgs.writeShellApplication {
    name = "rollback";
    runtimeInputs = with pkgs; [ coreutils git ];
    text = ''
      ${findFlake}
      profile=/nix/var/nix/profiles/system
      booted="$(readlink -f /run/booted-system)"

      if [[ "$(readlink -f "$profile")" != "$booted" ]]; then
        # An older generation was picked in the boot menu: keep that one as the default
        gen=""
        for link in "$profile"-*-link; do
          if [[ "$(readlink -f "$link")" == "$booted" ]]; then
            gen="''${link##*/system-}"
            gen="''${gen%-link}"
          fi
        done
        if [[ -z "$gen" ]]; then
          echo "Can't find the generation you booted." >&2
          exit 1
        fi
        echo "Making the generation you booted ($gen) the default..."
        sudo nix-env -p "$profile" --switch-generation "$gen"
        sudo /run/booted-system/bin/switch-to-configuration boot
      else
        echo "Going back to the previous system..."
        sudo nixos-rebuild switch --rollback
      fi

      # The next `update` starts from versions that worked, not from the broken ones
      if git -C "$flake" rev-parse -q --verify known-good >/dev/null; then
        git -C "$flake" checkout known-good -- flake.lock
        if ! git -C "$flake" diff --cached --quiet -- flake.lock; then
          git -C "$flake" commit --quiet -m "rollback: flake.lock from known-good" -- flake.lock
        fi
      fi

      echo "Now on $(readlink "$profile"). Reboot to be sure everything runs the old version."
      echo "Wait a few days before running 'update' again."
    '';
  };
in
{
  options.custom.system.safeUpdates.enable =
    lib.mkEnableOption "the update/rollback commands and the after-login check" // { default = true; };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ update rollback ];

    # `nixos-version --configuration-revision` = the commit this system was built from
    system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;

    systemd.user.services.update-check = {
      description = "Check the system after login, keep nix profile apps on the system's nixpkgs";
      wantedBy = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      path = [ "/run/current-system/sw" ]
        ++ (with pkgs; [ coreutils gawk git gnugrep jq libnotify mesa-demos nix procps systemd ]);
      environment.NIXPKGS_ALLOW_UNFREE = "1";
      serviceConfig.Type = "oneshot";
      script = ''
        sleep 60 # the shell and the lock screen start first
        state="$HOME/.local/state/update-check"
        mkdir -p "$state"
        problems=()

        # Profile apps installed from nixpkgs move to the system's nixpkgs
        nixpkgs="$(jq -r '.flakes[] | select(.from.id == "nixpkgs") | .to.path // empty' /etc/nix/registry.json)"
        failed=()
        if [[ -n "$nixpkgs" ]]; then
          for name in $(nix profile list --json | jq -r --arg p "$nixpkgs" '.elements | to_entries[]
              | select(.value.originalUrl == "flake:nixpkgs" and (.value.url | contains($p) | not)) | .key'); do
            nix profile upgrade --impure "$name" >/dev/null 2>&1 || failed+=("$name")
          done
        fi
        # Tell once per new set of failures, not at every login
        if [[ "''${failed[*]}" != "$(cat "$state/profile-failed" 2>/dev/null)" ]] && (( ''${#failed[@]} )); then
          notify-send -a update-check "Some nix profile apps couldn't be updated" \
            "''${failed[*]}: removed from nixpkgs or no internet. If removed: nix profile remove <name>"
        fi
        echo "''${failed[*]}" > "$state/profile-failed"

        # Graphics driver loads
        if [[ -n "''${WAYLAND_DISPLAY:-}" ]] && ! eglinfo -p wayland -B >/dev/null 2>&1; then
          problems+=("Graphics (EGL) doesn't start")
        fi
        # Caelestia shell (also the lock screen) is running
        if command -v caelestia >/dev/null && ! pgrep -f share/caelestia-shell >/dev/null; then
          problems+=("Caelestia shell isn't running")
        fi
        # Core desktop pieces crashed since boot
        boot="@$(awk '/^btime/ { print $2 }' /proc/stat)"
        crashed="$(coredumpctl list --since "$boot" --json=short 2>/dev/null | jq -r '.[].exe' |
          xargs -rn1 basename | grep -E 'Hyprland|quickshell|Xwayland|pipewire|wireplumber|OpenTabletDriver' |
          sort -u | tr '\n' ' ' || true)"
        if [[ -n "$crashed" ]]; then
          problems+=("Crashed since boot: $crashed")
        fi
        # Hyprland updates rename options
        if [[ -n "''${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
          errors="$(hyprctl configerrors 2>/dev/null || true)"
          if [[ -n "''${errors//[[:space:]]/}" ]]; then
            problems+=("Hyprland config errors: $errors")
          fi
        fi
        # Flatpak apps (OBS) need the GL runtime of the running NVIDIA driver, which `update` can't
        # fetch before the reboot that loads the new driver
        if [[ -r /sys/module/nvidia/version ]] && command -v flatpak >/dev/null; then
          gl="org.freedesktop.Platform.GL.nvidia-$(tr . - < /sys/module/nvidia/version)"
          if ! flatpak list --runtime --columns=application | grep -qx "$gl"; then
            notify-send -a update-check "Flatpak apps need the new NVIDIA driver" \
              "Run 'flatpak update' once (a few hundred MB)."
          fi
        fi

        if (( ''${#problems[@]} )); then
          printf '%s\n' "''${problems[@]}" > "$state/last-problems"
          notify-send -u critical -a update-check "Something looks broken" \
            "$(printf '%s\n' "''${problems[@]}")
        If it started after an update, run 'rollback' in a terminal."
        else
          rm -f "$state/last-problems"
          # This system works: rollback restores flake.lock from here
          rev="$(nixos-version --configuration-revision 2>/dev/null || true)"
          flake="$(dirname "$(readlink -f /etc/nixos/flake.nix)")"
          # ponytail: a build from a dirty tree tags its HEAD, whose flake.lock may differ from what ran
          if [[ -n "$rev" && -d "$flake/.git" ]]; then
            git -C "$flake" tag -f known-good "''${rev%-dirty}" >/dev/null 2>&1 || true
          fi
        fi
      '';
    };
  };
}
