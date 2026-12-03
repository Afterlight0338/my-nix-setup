# osu! on bare X handoff (2026-10-30)

Goal: lower osu! frametime by running with no compositor, on demand, and return to Hyprland afterwards. Compare against 0.6-0.7ms under Hyprland (user-reported) and 0.3-0.4ms on the removed Gentoo install (stable, gameplay).

## Start here

The 60 Hz fix has NOT been tested. At handoff the running system was the build before it (`n007mq34…`), and its `osu-xorg-client` has no `--rate 240`. The last run at 20:29 used the old `xrandr -s 1920x1080 -r 240`, so staying on 60 Hz says nothing about the fix.

1. Rebuild, commit 2650ce7 or later: `sudo nixos-rebuild switch --flake ~/my-nix-setup#nixos`
2. Confirm: `grep -- '--rate 240' "$(grep -oE '/nix/store/[^ ]+-client' /run/current-system/sw/bin/osu-xorg | head -1)"`
3. Ctrl+Alt+F3, log in, `osu-xorg`. The active mode prints just before the game starts, look for `240.00*`.

If it is still 60 Hz with the fix active, try this in `osuXorgConf` instead of xrandr, using the `DFP-0` name from the X log (mode name not yet confirmed):
`Section "Screen"`, `Identifier "screen"`, `Device "nvidia"`, `Option "MetaModes" "DFP-0: 1920x1080_240 +0+0"`, `EndSection`

## What exists

- `modules/gaming.nix`: `osu-xorg` (stable, runs `osu-wine-nixos`) and `lazer-xorg` (runs `osu-lazer`). Real commands, not aliases. Xorg + startx enabled with autorun off, greetd stays the login.
- X runs on display `:9` from a TTY, NVIDIA only (`PCI:1:0:0`), so only the AOC lights up, the laptop panel stays off.
- When the game closes the launcher returns to tty1 with `loginctl activate`. On failure it stays on the TTY so the error is readable.
- `~/.local/bin/osu-lazer` skips `nvidia-offload` when `OSU_XORG` is set. That file is not in this repo.
- X log: `~/.local/share/xorg/Xorg.9.log`. Ctrl+Alt+Backspace kills X.

## Results so far

- `osu-xorg` starts and the game runs, 0.4ms user-reported, at 60 Hz. Map and spot not recorded.
- Returning to Hyprland worked after the first successful run (user was back in it, not otherwise tested).
- `lazer-xorg` has never been run.

## Still to check

- Frametime at 240 Hz, same map and spot as the Hyprland reading.
- Tablet: the X log shows libinput failing on three VEIKK S640 devices (`Failed to create a device`). May be harmless if OpenTabletDriver holds them. Check that the cursor tracks and the area maps correctly, it may assume two screens.
- Audio: expected to work because PipeWire runs as the user, but not confirmed.
- Screen share and OBS capture will not see this session, so the "sub-1ms while streaming" goal is not covered.
