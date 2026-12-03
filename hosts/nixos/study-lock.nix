{ pkgs, ... }:

# Study lock: 20:00-07:00, games/Discord/osu and /mnt/useless are blocked until the
# "Japanese" deck in Anki shows 0 new / 0 learn / 0 due. Brave and everything else untouched.
# Done-state is latched per night (stamp file) so Anki's 4am rollover doesn't re-lock.
# Remove the import in default.nix to turn it off.
let
  user = "afterlight";
  deck = "Japanese";
  # Reviews in these decks (and subdecks) also count toward the 10 min path.
  extraDecks = [ "Chinese::TMC401" ];
  deckJq = builtins.concatStringsSep " or " (map (d: ". == \"${d}\" or startswith(\"${d}::\")") ([ deck ] ++ extraDecks));
  lock = pkgs.writeShellApplication {
    name = "study-lock";
    runtimeInputs = with pkgs; [ coreutils curl jq procps util-linux libnotify gnugrep gawk ];
    text = ''
      hour=$((10#$(date +%H)))
      if [ "$hour" -lt 7 ]; then night=$(date -d yesterday +%F); else night=$(date +%F); fi
      stamp=/var/lib/study-lock/done-$night
      uid=$(id -u ${user})

      notify() {
        runuser -u ${user} -- env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"$uid"/bus \
          notify-send -a "Study lock" -i anki "$@" || true
      }
      unlock() {
        if grep -q '^study-lock /mnt/useless ' /proc/mounts; then umount /mnt/useless; fi
      }

      if { [ "$hour" -ge 7 ] && [ "$hour" -lt 20 ]; } || [ -e "$stamp" ]; then unlock; exit 0; fi

      # Anki must be open to finish the lesson, so AnkiConnect is the only source we need.
      left=$(curl -s -m 3 127.0.0.1:8765 \
        -d '{"action":"getDeckStats","version":6,"params":{"decks":["${deck}"]}}' \
        | jq '[.result[] | .new_count + .learn_count + .review_count] | add // empty' 2>/dev/null || true)

      # Or: >=10 min reviewing ${deck} (or ${builtins.concatStringsSep ", " extraDecks}) since tonight's 20:00, at 2-30 s/card (no mashing, no idling).
      # cardReviews is per exact deck, so ask for ${deck} and every subdeck. Row field 7 = duration ms.
      since=$(date -d "$night 20:00" +%s)000
      ac() { curl -s -m 3 127.0.0.1:8765 -d "$1"; }
      durs=$(ac '{"action":"deckNames","version":6}' \
        | jq -r '.result[] | select(${deckJq})' 2>/dev/null \
        | while read -r d; do
            ac "$(jq -cn --arg d "$d" --argjson s "$since" '{action:"cardReviews",version:6,params:{deck:$d,startID:$s}}')" \
              | jq -r '.result[]?[7]'
          done || true)
      read -r n ms < <(printf '%s\n' "$durs" | awk 'NF {n++; s+=$1} END {print n+0, s+0}')
      mins=$((ms / 60000))
      pace_ok=0
      if [ "$n" -gt 0 ] && [ $((ms / n)) -ge 2000 ] && [ $((ms / n)) -le 30000 ]; then pace_ok=1; fi

      if [ "$left" = 0 ] || { [ "$ms" -ge 600000 ] && [ "$pace_ok" = 1 ]; }; then
        touch "$stamp"
        unlock
        notify "Lesson done" "Everything unlocked until 20:00 tomorrow. お疲れ様!"
        exit 0
      fi

      if ! grep -q '^study-lock /mnt/useless ' /proc/mounts; then
        mount -t tmpfs -o ro,size=4k,mode=0555 study-lock /mnt/useless
      fi
      # ponytail: name/cmdline match, add patterns here when a new game shows up
      names='\.?[Dd]iscord.*|osu!.*|steam|steamwebhelper'
      cmds='steamapps/common|net\.minecraft\.client|[Pp]rism[Ll]auncher|ATLauncher'
      # No mercy: SIGKILL straight away (also gets Discord, which is PID 1 in its bwrap sandbox)
      killed=$(
        { pkill -KILL -e -u ${user} -x "$names" || true
          pkill -KILL -e -u ${user} -f "$cmds" || true
        } | wc -l)
      if [ "$killed" -gt 0 ]; then
        msg="Open Anki and finish ${deck} first."
        [ -n "$left" ] && msg="${deck}: $mins/10 min tonight ($n cards). Or clear the $left left."
        for i in $(seq 1 10); do notify -u critical "Anki first! ($i/10)" "$msg"; done
      fi
    '';
  };
in
{
  environment.systemPackages = [ lock ];

  systemd.services.study-lock = {
    description = "Block games until today's Anki lesson is done (20:00-07:00)";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${lock}/bin/study-lock";
      StateDirectory = "study-lock";
    };
  };
  systemd.timers.study-lock = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*:*:0/15";
      AccuracySec = "1s";
    };
  };
}
