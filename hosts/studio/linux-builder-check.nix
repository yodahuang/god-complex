# Health check for nix.linux-builder. Every 10 minutes, open a real Nix
# connection to the builder the way remote builds do (a bare TCP check is not
# enough: QEMU's port forward accepts even when the guest's sshd refuses).
# On failure, restart the VM once; if it is still unreachable, send a Telegram
# message. Messages go out only when the state changes.
#
# Telegram credentials come from secrets/telegram.age. The check also logs to
# /var/log/linux-builder-check.log.
{
  config,
  pkgs,
  ...
}: let
  check = pkgs.writeShellScript "linux-builder-check" ''
    set -u
    state_file=/var/db/linux-builder-check.state
    env_file=${config.age.secrets.telegram.path}

    log() { echo "$(/bin/date '+%F %T') $*"; }

    notify() {
      log "$1"
      [ -r "$env_file" ] || return 0
      # shellcheck disable=SC1090
      . "$env_file"
      ${pkgs.curl}/bin/curl -fsS --max-time 20 -o /dev/null \
        --data-urlencode "chat_id=$TELEGRAM_CHAT_ID" \
        --data-urlencode "text=$1" \
        "https://api.telegram.org/bot$TELEGRAM_BOT_TOKEN/sendMessage" \
        || log "telegram send failed"
    }

    probe() {
      host_key=$(${pkgs.gawk}/bin/awk '$1 ~ /linux-builder/ { print $8; exit }' /etc/nix/machines)
      NIX_SSHOPTS="-o BatchMode=yes -o ConnectTimeout=20" \
        ${pkgs.coreutils}/bin/timeout 90 /run/current-system/sw/bin/nix store info \
          --store "ssh-ng://builder@linux-builder?ssh-key=/etc/nix/builder_ed25519&base64-ssh-public-host-key=$host_key" \
        >/dev/null 2>&1
    }

    previous=$(cat "$state_file" 2>/dev/null || echo ok)

    if probe; then
      current=ok
    else
      log "builder unreachable; restarting org.nixos.linux-builder"
      /bin/launchctl kickstart -k system/org.nixos.linux-builder
      current=down
      # The VM takes a while to boot; give it up to 3 minutes.
      for _ in 1 2 3 4 5 6; do
        /bin/sleep 30
        if probe; then current=recovered; break; fi
      done
    fi

    case "$previous:$current" in
      ok:down) notify "Studio: linux-builder is down and a restart did not bring it back. aarch64-linux builds (deploy .#EarlGrey) will fail." ;;
      down:ok | down:recovered) notify "Studio: linux-builder is reachable again." ;;
      *:recovered) notify "Studio: linux-builder was unreachable; restarting it fixed it." ;;
    esac

    [ "$current" = down ] && echo down > "$state_file" || echo ok > "$state_file"
  '';
in {
  age.secrets.telegram.file = ../../secrets/telegram.age;

  launchd.daemons.linux-builder-check.serviceConfig = {
    ProgramArguments = ["${check}"];
    StartInterval = 600;
    RunAtLoad = true;
    StandardOutPath = "/var/log/linux-builder-check.log";
    StandardErrorPath = "/var/log/linux-builder-check.log";
  };
}
