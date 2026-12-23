# Automatic updates (fleet.infra.autoUpdate), run on the Colmena hub.
#
# On a timer (weekly by default), as luke in the hub's clone of this repo:
#   1. git pull, then `nix flake update`
#   2. colmena build: every host must build, or the new lock is thrown away
#   3. commit flake.lock (as "colmena-hub"), then deploy one host at a time:
#      the other NixOS hosts, those tagged "dns" last so one DNS server is
#      always up (each must answer for its own name before the next starts),
#      then the hub itself (apply-local)
#   4. only if every deploy worked: push to GitHub, so the repo always
#      matches what runs
#   5. report to ntfy (the ntfyTopic topic on the ntfy host from hosts.nix)
# If a deploy fails, nothing is pushed: the update commit is kept on the
# branch auto-update/failed, main goes back to GitHub's, and the alert says
# which hosts already run the new lock. Commits pushed from elsewhere but not
# yet deployed are deployed by the next run.
#
# Try it without deploying or pushing: home-server-auto-update --dry-run
{ config, lib, pkgs, hosts, ... }:
let
  cfg = config.fleet.infra.autoUpdate;
  inherit (lib) mkEnableOption mkIf mkOption types;

  # The other NixOS hosts in deploy order: DNS servers last. Hosts marked
  # created = false in hosts.nix are skipped: neither built nor deployed, so
  # one that doesn't exist yet can't hold back the update.
  others = lib.filterAttrs
    (name: host: (host.os or "") == "nixos" && (host.created or true) && name != config.networking.hostName)
    hosts;
  isDns = host: lib.elem "dns" (host.tags or [ ]);
  order = lib.attrNames (lib.filterAttrs (_: h: !isDns h) others)
    ++ lib.attrNames (lib.filterAttrs (_: isDns) others);
  # "name ip dns|-" per host, read by the script.
  deployList = lib.concatMapStringsSep "\n"
    (name: "${name} ${others.${name}.ip} ${if isDns others.${name} then "dns" else "-"}")
    order;
  # Hosts the build step checks: those deployed, plus the hub.
  buildOn = lib.concatStringsSep "," (order ++ [ config.networking.hostName ]);

  script = pkgs.writeShellApplication {
    name = "home-server-auto-update";
    runtimeInputs = with pkgs; [ config.nix.package git openssh curl jq dnsutils coreutils ];
    text = ''
      repo=${lib.escapeShellArg cfg.repoDir}
      push_url=${lib.escapeShellArg cfg.pushUrl}
      push_key=${lib.escapeShellArg cfg.pushKeyFile}
      ntfy_url=${lib.escapeShellArg (if cfg.ntfyTopic == null then "" else "http://${hosts.ntfy.ip}/${cfg.ntfyTopic}")}
      zone=${lib.escapeShellArg cfg.dnsZone}
      state_dir=/var/lib/home-server-auto-update
      dry_run=0
      [ "''${1:-}" = --dry-run ] && dry_run=1

      # notify <title> <priority> <message>: log it, and send it to ntfy if a
      # topic is set.
      notify() {
        echo "$1: $3"
        [ -n "$ntfy_url" ] || return 0
        curl -fsS -m 20 -o /dev/null -H "Title: $1" -H "Priority: $2" \
          --data-binary "$3" "$ntfy_url" || echo "(ntfy unreachable)" >&2
      }
      fail() {
        notify "home-server update failed" high "$1"
        exit 1
      }
      colmena() { nix develop --quiet --command colmena "$@"; }
      nixpkgs_rev() { jq -r '.nodes.nixpkgs.locked.rev[0:7]'; }

      cd "$repo"
      [ -z "$(git status --porcelain)" ] ||
        fail "$repo on the hub has uncommitted changes; nothing done. Commit or discard them."
      [ "$(git rev-parse --abbrev-ref HEAD)" = main ] ||
        fail "$repo on the hub is not on main; nothing done."
      if [ "$dry_run" = 0 ] && [ ! -r "$push_key" ]; then
        fail "No GitHub deploy key at $push_key, so the update couldn't be pushed; nothing done. See the repo README, Automatic updates."
      fi
      git pull --ff-only --quiet ||
        fail "git pull failed: the hub's main has commits GitHub doesn't, or GitHub is unreachable. Nothing done."

      start=$(git rev-parse --short HEAD)
      old=$(git show HEAD:flake.lock | nixpkgs_rev)
      nix flake update 2>&1
      new=$(nixpkgs_rev < flake.lock)
      # What changed, for messages: nixpkgs, or only the other inputs.
      change="nixpkgs $old -> $new"
      [ "$old" != "$new" ] || change="flake inputs (nixpkgs still $old)"
      lock_changed=0
      git diff --quiet flake.lock || lock_changed=1
      last=$(cat "$state_dir/last-deployed" 2>/dev/null || true)
      if [ "$dry_run" = 0 ] && [ "$lock_changed" = 0 ] && [ "$start" = "$last" ]; then
        echo "No updates and nothing new on main since $last: nothing to do."
        exit 0
      fi

      echo "Building every host (nixpkgs $old -> $new)"
      if ! colmena build --on ${lib.escapeShellArg buildOn}; then
        git checkout --quiet flake.lock
        fail "Build failed with nixpkgs $new; update discarded, nothing deployed. Last good: $old."
      fi
      if [ "$dry_run" = 1 ]; then
        git checkout --quiet flake.lock
        echo "Dry run: nixpkgs $old -> $new builds on every host. Not deployed or pushed."
        exit 0
      fi

      if [ "$lock_changed" = 1 ]; then
        git -c user.name=colmena-hub -c user.email=colmena-hub@${cfg.dnsZone} \
          commit --quiet -m "flake.lock: update $change (automatic)" flake.lock
      fi
      deploying=$(git rev-parse --short HEAD)

      # deploy_failed <what>: keep the update off main and say which hosts
      # already run it.
      done_hosts=()
      deploy_failed() {
        local note=""
        if [ "$lock_changed" = 1 ]; then
          git branch --force auto-update/failed HEAD
          git reset --quiet --hard "$start"
          note=" The update (commit $deploying) is on the hub's branch auto-update/failed, not pushed."
        fi
        fail "Deploying $1 failed. Already deployed: ''${done_hosts[*]:-none}.$note Fix it and deploy by hand; the next run retries."
      }

      mapfile -t deploy_list <<'EOF'
      ${deployList}
      EOF
      for line in "''${deploy_list[@]}"; do
        [ -n "$line" ] || continue
        read -r name ip kind <<<"$line"
        echo "Deploying $name"
        colmena apply --on "$name" < /dev/null || deploy_failed "$name"
        if [ "$kind" = dns ]; then
          answer=""
          for _ in $(seq 30); do
            # Its own record must come back as its own address (dig prints
            # errors on stdout too, so anything else means it isn't answering).
            answer=$(dig +short +time=2 +tries=1 "@$ip" "$name.$zone" A 2>/dev/null || true)
            [ "$answer" = "$ip" ] && break
            sleep 2
          done
          [ "$answer" = "$ip" ] || deploy_failed "$name (deployed, but doesn't answer $name.$zone with $ip)"
        fi
        done_hosts+=("$name")
      done

      echo "Deploying the hub itself"
      colmena apply-local --sudo < /dev/null || deploy_failed "${config.networking.hostName} (the hub)"
      done_hosts+=(${config.networking.hostName})

      if [ "$lock_changed" = 1 ]; then
        export GIT_SSH_COMMAND="ssh -i $push_key -o IdentitiesOnly=yes"
        if ! git push --quiet "$push_url" HEAD:main; then
          # Someone pushed meanwhile: put the update on top and try again.
          if ! { git pull --rebase --quiet && git push --quiet "$push_url" HEAD:main; }; then
            git rebase --abort 2>/dev/null || true
            fail "Deployed $change everywhere, but pushing flake.lock to GitHub failed. Push it from the hub by hand."
          fi
        fi
        git fetch --quiet
      fi

      mkdir -p "$state_dir"
      echo "$deploying" > "$state_dir/last-deployed"
      if [ "$lock_changed" = 1 ]; then
        notify "home-server updated" default "$change on ''${done_hosts[*]}."
      else
        notify "home-server deployed" low "No updates; deployed main ($deploying) to ''${done_hosts[*]}."
      fi
    '';
  };
in
{
  options.fleet.infra.autoUpdate = {
    enable = mkEnableOption "automatic updates: update flake.lock, build, deploy everything, push";

    schedule = mkOption {
      type = types.str;
      default = "Sun 04:00";
      description = "When to run (systemd OnCalendar). Missed runs happen at the next boot.";
    };

    user = mkOption {
      type = types.str;
      default = "luke";
      description = "User it runs as: owns the repo clone and the deploy key (~/.ssh/colmena).";
    };

    repoDir = mkOption {
      type = types.str;
      default = "/home/${cfg.user}/home-server";
      description = "The hub's clone of this repo. Left alone if it has uncommitted changes.";
    };

    pushUrl = mkOption {
      type = types.str;
      default = "git@github.com:Luke-2467/home-server.git";
      description = "Where updates are pushed (SSH). Pulls still use the clone's own remote.";
    };

    pushKeyFile = mkOption {
      type = types.str;
      default = "/home/${cfg.user}/.ssh/github-home-server";
      description = ''
        Private key of a GitHub deploy key with write access to this repo only
        (not ~/.ssh/colmena). Made on the hub by hand; never in the repo.
      '';
    };

    ntfyTopic = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "homelab";
      description = "ntfy topic for results, on the ntfy host from hosts.nix. null: no notifications.";
    };

    dnsZone = mkOption {
      type = types.str;
      default = "home.arpa";
      description = "Zone the DNS servers serve: each must answer for <name>.<zone> after its deploy.";
    };
  };

  config = mkIf cfg.enable {
    environment.systemPackages = [ script ];

    # GitHub's SSH host keys (from api.github.com/meta), so the push can't be
    # sent to an impostor and never asks to confirm the key.
    programs.ssh.knownHosts."github.com".publicKey =
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";

    systemd.services.home-server-auto-update = {
      description = "Update flake.lock, deploy every host, push to GitHub";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      # It deploys the hub too, which changes this unit: it must not be
      # stopped or restarted by that, or it would never push or report.
      restartIfChanged = false;
      stopIfChanged = false;
      # sudo (for apply-local) lives in /run/wrappers.
      path = [ "/run/wrappers" ];
      environment.HOME = "/home/${cfg.user}";
      serviceConfig = {
        Type = "oneshot";
        User = cfg.user;
        ExecStart = "${script}/bin/home-server-auto-update";
        StateDirectory = "home-server-auto-update";
        TimeoutStartSec = "3h";
      };
    };

    systemd.timers.home-server-auto-update = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = cfg.schedule;
        Persistent = true;
      };
    };
  };
}
