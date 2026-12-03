# Updating and recovering

## Updating

Open a terminal and run:

```
update
```

It looks for newer versions, builds them, and installs them for the next boot. If anything fails
on the way it puts everything back and says so; nothing changes. It never updates the system
you're currently using, so you can keep working and reboot when it suits you.

About a minute after logging in, a check runs. You only hear from it if something is wrong:
a notification lists what broke.

Not urgent? Updating every week or two is plenty.

## Something broke after an update

You can still log in: open a terminal and run

```
rollback
```

then reboot. You're back on the version from before the update. Wait a few days before
running `update` again; broken updates usually get fixed upstream quickly.

## You can't log in, or the screen stays black

1. Reboot (hold the power button if needed).
2. In the boot menu, open **NixOS generations** and pick the second entry (the one below the
   newest). Older entries are older versions; any of them can be booted.
3. Log in, open a terminal, run `rollback`. It keeps the version you just booted as the default.

No desktop at all? Press `Ctrl+Alt+F3` for a text login, log in, run `rollback`, then `reboot`.

## Good to know

- Apps installed with `nix profile add nixpkgs#<app>` are moved to the system's versions by the
  after-login check. If one was removed from nixpkgs, the check tells you; remove it with
  `nix profile remove <app>`.
- `update` also updates Flatpak apps (Brave, OBS). After an NVIDIA driver update, the login
  check asks you to run `flatpak update` once more (OBS needs the matching driver inside Flatpak).
- The weekly cleanup keeps the last 5 versions in the boot menu.
