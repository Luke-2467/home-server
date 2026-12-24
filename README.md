# home-server
Nix and colmena setup for my home server.

NixOS hosts for the homelab, deployed with [Colmena](https://github.com/zhaofengli/colmena).
Laid out like [zer0-hour/fleet](https://github.com/zer0-hour/fleet).

## Layout

- `hosts.nix`: inventory, the one place each host's IP, login user, tags, and a
  record of its Proxmox settings (VMID, cores, memory, disk, template). Only
  `os = "nixos"` hosts become Colmena nodes. Every machine in the
  homelab is listed (DHCP ones with `ip = null`); entry names are their DNS
  names (`<name>.home.arpa`). A host's `services` list what it serves and on
  which port (e.g. `mediaserver.services.radarr = 7878`); Caddy's sites name
  them as `"mediaserver.radarr"`, so ports are written once too.
- `lib/service.nix`: looks a `"<host>.<service>"` up in `hosts.nix` and gives
  its IP, port and proxy address.
- `hosts/common.nix`: every host (deploy and luke users, sshd, nix settings,
  timezone). Imports all of `modules/`.
- `hosts/<name>/configuration.nix`: per host. Imports `../common.nix`, turns on
  the `fleet.*` modules it needs, sets `system.stateVersion`.
- `hosts/shared/`: config shared by several hosts (`technitium.nix`: the DNS
  setup of both Technitium servers; `caddy.nix`; `secrets.yaml`: secrets
  several hosts use).
- `hosts/<name>/secrets.yaml`, `.sops.yaml`: encrypted secrets (see Secrets).
- `hosts/surface.pub`, `hosts/predator.pub`: luke's login keys, one per
  device (`~/.ssh/surface.pub`, `~/.ssh/predator.pub`), for both the luke and
  deploy users. Only surface's is also a sops key.
- `modules/<category>/<service>.nix`: reusable services, each under
  `fleet.<category>.<service>` with an `enable` option.
  - `fleet.infra.colmenaHub`: the deploying host (git, passwordless sudo for
    wheel, luke as a trusted Nix user).
  - `fleet.infra.autoUpdate`: weekly update of `flake.lock`, deployed to every
    host and pushed by the hub (see Automatic updates).
  - `fleet.apps.ntfy`: self-hosted ntfy server.
  - `fleet.apps.technitium`: Technitium DNS. Builds the `home.arpa` zone from
    `hosts.nix` (an A and PTR record per host with an IP, a CNAME per alias)
    through its API on every deploy, applies `settings` (any Technitium
    setting by its API name: forwarders, recursion, block lists...), installs
    DNS apps from its App Store (`apps`, with their config; both servers run
    Query Logs (Sqlite) for the Query Logs page), and makes a random
    admin password on the CT before the first start
    (`sudo cat /var/lib/technitium-admin-password`). Runs on `technitium`
    and `technitium2`, both importing `hosts/shared/technitium.nix`.
  - `fleet.apps.caddy`: Caddy built with the DuckDNS, CrowdSec and
    geolocation plugins. `proxies` makes simple `<name>.<domain>` sites under
    one wildcard certificate; `extraConfig` takes raw site blocks. Runs on
    `caddy-internal` (LAN sites) and `caddy-external` (Jellyfin from the
    internet), both importing `hosts/shared/caddy.nix`. They replace CT 105
    and are not created yet (`created = false` in `hosts.nix`).
  - `fleet.monitoring.*` (see Monitoring): `nodeExporter` (every host, from
    `hosts/common.nix`), `prometheus`, `grafana` and `gatus` (the
    `monitoring` host). Their targets and checks come from `hosts.nix`.
- `modules/profiles/`: what kind of machine it is. `lxc.nix` is added by
  `flake.nix` to every `kind = "lxc"` host; a `vm.nix` can sit beside it.

nixpkgs follows `nixos-unstable`, locked to rev 23bf328 (2026-12-17). That is
not the rev surface's `~/.config/nixos` is locked to.

## Adding a host

1. Add it to `hosts.nix` (check the VMID and IP are free on Tiny first).
2. Create `hosts/<name>/configuration.nix` (copy `hosts/ntfy/`).
3. `git add` the new files (flakes only see tracked files).

## Adding a module

Copy `modules/apps/ntfy.nix`: options under `fleet.<category>.<service>`,
config under `mkIf cfg.enable`, then `git add` it. `modules/default.nix`
imports every `.nix` file under `modules/` by itself (except `profiles/`),
so there is no list to update.

## Templates

- Colmena hub (CT 122), built from its own config:

      nix build .#nixosConfigurations.colmena.config.system.build.image

- Every other CT starts from the generic template (common settings and the LXC
  profile only), then gets its real config from Colmena:

      nix build .#lxc-base

Upload `result/tarball/*.tar.xz` to Tiny's `local:vztmpl`, named as
`proxmox.template` in `hosts.nix`, then create the CT by hand on Tiny. Fill in
the `<…>` values from the host's entry in `hosts.nix` (gateway from `router`,
DNS from `technitium` and `technitium2`):

    nix eval --json --file hosts.nix <name>     # that host's values

    pct create <vmid> local:vztmpl/<template> \
      --hostname <name> --ostype nixos --unprivileged 1 --features nesting=1 \
      --cores <cores> --memory <memory> --swap <swap> \
      --rootfs local-lvm:<disk> \
      --net0 name=eth0,bridge=vmbr0,ip=<ip>/24,gw=<router ip> \
      --nameserver '<technitium ip> <technitium2 ip>' \
      --tags '<tags joined with ;>' \
      --cmode console --onboot 1 --start 0

NixOS CTs need `--ostype nixos`, `--unprivileged 1` and `--features nesting=1`.

## Deploying

    nix develop                 # or direnv, via .envrc
    colmena apply --on colmena  # one host
    colmena apply --on @apps    # by tag
    colmena apply-local --sudo  # on the hub, for the hub itself

## Automatic updates (`fleet.infra.autoUpdate`, on the hub)

Every Sunday at 06:00 (`schedule`, set in `hosts/colmena/configuration.nix`;
the module default is 04:00, moved to keep clear of the 03:00 PBS sync to
Wasabi), the hub runs `home-server-auto-update` as luke in `~/home-server`:

1. `git pull` and `nix flake update`.
2. `colmena build`. If any host fails to build, the update is thrown away
   and nothing is deployed.
3. Commits `flake.lock` (as `colmena-hub`), then deploys one host at a time:
   the other NixOS hosts, then those tagged `dns`, one by one. Each DNS server
   must answer for its own `<name>.home.arpa` before the next starts, so one
   is always up. The hub deploys itself last.
4. Only if every deploy worked: pushes to GitHub, so the repo matches what
   runs.
5. Sends the result to ntfy, topic `homelab` (`ntfyTopic` in
   `hosts/colmena/configuration.nix`).

**If a deploy fails,** nothing is pushed. The update commit is kept on the
hub's branch `auto-update/failed`, `main` goes back to GitHub's, and the alert
names the hosts that already run the new lock. Fix it, then deploy by hand or
wait for the next run, which retries. Commits pushed from elsewhere are
deployed by the next run too.

**It does nothing** (with an alert) if `~/home-server` on the hub has
uncommitted changes or isn't on `main`, so don't leave edits there.

### One-time setup, on the hub as luke

1. **A key that can push to this repo only** (a GitHub deploy key; not
   `~/.ssh/colmena`, which logs in to every host):

       ssh-keygen -t ed25519 -N "" -C colmena-hub-push -f ~/.ssh/github-home-server
       cat ~/.ssh/github-home-server.pub

   On GitHub: the repo's Settings > Deploy keys > Add deploy key, paste the
   `.pub` line, tick **Allow write access**.
2. **Subscribe to the results** in the ntfy app: topic `homelab` on your
   ntfy server.
3. **Deploy the hub** so it has the timer: `git pull`, then
   `nix develop -c colmena apply-local --sudo`.
4. **Try it without deploying or pushing:** `home-server-auto-update --dry-run`
   (updates the lock, builds every host, then puts the lock back).
5. **First real run by hand**, watching the log:

       sudo systemctl start --no-block home-server-auto-update
       journalctl -fu home-server-auto-update

   Every host's SSH key must already be in luke's `~/.ssh/known_hosts` on the
   hub (log in once with `ssh deploy@<ip>`), since nobody is there to confirm
   it.

Check the timer: `systemctl list-timers home-server-auto-update`. Turn it off:
`fleet.infra.autoUpdate.enable = false;` in `hosts/colmena/configuration.nix`.

## Secrets (sops-nix)

Secrets are committed **encrypted** with [sops](https://github.com/getsops/sops)
and installed by [sops-nix](https://github.com/Mic92/sops-nix), so they're safe
in a public repo:

- `hosts/<name>/secrets.yaml`: one host's own secrets, only for hosts that
  need any (none yet; ntfy's goes here once logins are on).
- `hosts/shared/secrets.yaml`: secrets several hosts use, written once (the
  DuckDNS token and CrowdSec key, used by both Caddy hosts).
- `.sops.yaml`: who can decrypt each file. luke (`hosts/surface.pub`) and the hub
  (`secrets/recipients/colmena.pub`) can open them all, with their SSH keys;
  each host can open the files it uses.

Each host decrypts its secrets itself at activation, with its SSH host key
(`/etc/ssh/ssh_host_ed25519_key`), into `/run/secrets/` (root only, never the
Nix store). Colmena only copies the encrypted files, so any machine can deploy.

    nix develop
    export SOPS_AGE_SSH_PRIVATE_KEY_FILE=~/.ssh/surface   # on the hub: ~/.ssh/colmena
    sops edit hosts/shared/secrets.yaml                   # edit, then git add

**Adding a host as a recipient** (needed before its first deploy that uses
secrets, or activation can't decrypt them):

1. Its age key, from its SSH host key: `ssh-keyscan -t ed25519 <ip> | ssh-to-age`
2. Add it under `keys:` in `.sops.yaml` and to the rule of each file it uses.
3. Re-encrypt those files for the new key list: `sops updatekeys <file>`

A new host's own file: add a rule for `hosts/<name>/secrets.yaml` in
`.sops.yaml` (copy the commented ntfy one), then `sops edit hosts/<name>/secrets.yaml`.

`secrets/edit.sh` and `secrets/*.age` are the old setup (age with Colmena
`deployment.keys`), superseded by sops; no secrets were ever stored that way,
so `secrets/edit.sh` can go. Keep `secrets/recipients/colmena.pub`: it's the
hub's public key.

### Still to do (as of 2026-12-23)

`.sops.yaml` already has the age keys of ntfy, technitium, technitium2 and the
hub (read from their SSH host keys on 2026-12-23).

1. **Fill in the Caddy secrets** (luke, with his own key; the file holds
   placeholders until then):

       export SOPS_AGE_SSH_PRIVATE_KEY_FILE=~/.ssh/surface
       sops edit hosts/shared/secrets.yaml   # duckdns_api_token, crowdsec_api_key

2. **When CTs 126 and 127 exist**, before deploying either one:

       ssh-keyscan -t ed25519 192.168.1.110 | ssh-to-age   # caddy-internal
       ssh-keyscan -t ed25519 192.168.1.111 | ssh-to-age   # caddy-external

   Put each key in `.sops.yaml` (uncomment `&caddy-internal` / `&caddy-external`
   under `keys:` and in the shared file's rule), then
   `sops updatekeys hosts/shared/secrets.yaml`. Without this the host can't
   decrypt its secrets and the deploy fails.

3. **When ntfy gets logins:** uncomment ntfy's rule in `.sops.yaml` (its key
   is already there), then `sops edit hosts/ntfy/secrets.yaml` (see ntfy below).

### ntfy

**For now ntfy has no logins** (`defaultAccess = "read-write"` in
`hosts/ntfy/configuration.nix`): anyone on the LAN or PiVPN can publish and
subscribe at `http://<ntfy ip>` (the ip from `hosts.nix`, port 80). Keep it off the internet (no public
Caddy site), use a hard-to-guess topic name, and keep that name out of this repo.

    curl -d "Backup failed on Tiny" http://<ntfy ip>/<topic>

To turn logins on later: access rules are plain Nix (`fleet.apps.ntfy.access`),
users and tokens go in `hosts/ntfy/secrets.yaml` (uncomment ntfy's rule in
`.sops.yaml` first, see above). Then set `defaultAccess = "deny-all"`.

    ntfy_auth_users: luke:<hash>:admin,phone:<hash>:user,tiny:<hash>:user
    ntfy_auth_tokens: tiny:<token>:Tiny alerts

Make each hash with `ntfy user hash` and the token with `ntfy token generate`.

### Caddy

Both Caddy hosts read `hosts/shared/secrets.yaml` (the same values as CT 105's
`/etc/caddy/.env`); it holds placeholders until filled in:

    duckdns_api_token: <token>   # both hosts
    crowdsec_api_key: <key>      # caddy-external only

caddy-internal and caddy-external aren't recipients yet (their CTs don't
exist): add their keys to `.sops.yaml` and run `sops updatekeys
hosts/shared/secrets.yaml` before deploying them.

Caddy is built with plugins (`modules/apps/caddy.nix`), pinned by a hash of
their sources. When nixpkgs moves to a new Caddy version that hash changes and
the Caddy hosts fail to build (once they're no longer `created = false`, this
also stops the weekly update). To refresh it, set `hash = lib.fakeHash;`, run
`nix build .#nixosConfigurations.caddy-internal.config.services.caddy.package`,
and paste the `got:` hash it reports.

## Monitoring

One CT, `monitoring` (`hosts/monitoring/`), runs Prometheus, Grafana and
Gatus. They're separate modules, so any of them can move to its own CT later.
It stops when Tiny does, so nothing in it can report Tiny itself being down
(see Optional below).

- **Node exporter on every NixOS host** (`fleet.monitoring.nodeExporter`, on
  in `hosts/common.nix`): port 9100, open only to hosts tagged `monitoring`.
  Includes the systemd collector, so failed units show up.
- **Prometheus** (`fleet.monitoring.prometheus`, port 9090, local only):
  scrapes every NixOS host's node exporter, plus any `hosts.nix` host with a
  `node-exporter` service (Tiny's, installed with apt; see the homelab
  README), the Proxmox exporter and Gatus. Tiny's node exporter also reports SMART
  and NVMe data (Debian's `prometheus-node-exporter-collectors`). Keeps 90
  days, at most 8 GB. A target's `instance` label is its `hosts.nix` name.
- **Proxmox exporter** (`fleet.monitoring.pveExporter`, port 9221, local
  only): every guest's state (running, stopped, locked), CPU, memory, disk
  and network, and the storage pools' usage, from Tiny's API. Runs on the
  monitoring CT, nothing on Tiny. Logs in as `prometheus@pve` (role
  `PVEAuditor`, read-only, no password) with API token `monitoring`; the
  token's value is the only secret, in `hosts/monitoring/secrets.yaml`. Off
  until that file exists.
- **Grafana** (`fleet.monitoring.grafana`, port 3000): the Prometheus data
  source and three dashboards (Node Exporter Full, Proxmox via Prometheus, Gatus) are
  provisioned from Nix, pinned by hash. First login `admin`, password made on
  the CT: `sudo cat /var/lib/grafana-secrets/admin-password`. Change it in
  the web UI; the file only sets the first one.
- **Alerts from Grafana** (`fleet.monitoring.grafana.alerts`,
  `modules/monitoring/grafana-alerts.nix`): rules on Prometheus's data, sent
  to ntfy topic `homelab` like Gatus's. Rules, the ntfy contact point and the
  notification policy are provisioned from Nix (thresholds are options):

  | Alert | Fires when | For |
  |---|---|---|
  | Guest disk nearly full | a container's disk is over 90% | 10 min |
  | Guest memory high | a running container is over 90% of its memory (not VMs: Proxmox's figure for them counts page cache) | 10 min |
  | Storage pool filling | a Proxmox storage pool is over 85% | 10 min |
  | Host disk nearly full | a filesystem with a node exporter is over 90% | 10 min |
  | NVMe hot | Tiny's NVMe (Composite sensor) is over 75 °C | 5 min |
  | SMART pending sectors growing | a disk's pending-sector count rose in the last hour | at once |
  | Failed service | a systemd unit has failed (NixOS hosts) | 5 min |
  | Exporter down | Prometheus can't scrape a target | 5 min |

  One notification when it fires, one when it clears, a reminder every 12
  hours while it stays on. Not covered: disk and memory use inside VMs (Proxmox
  can't see disk, and its memory figure counts page cache; needs a node
  exporter in the VM), and Tiny's `/mnt` disks as
  filesystems (Debian's node exporter skips `/mnt`; they're covered as
  storage pools). ntfy turns Grafana's webhook JSON into the notification
  with a message template (`?tpl=yes`).
- **Gatus** (`fleet.monitoring.gatus`, status page on port 8080): checks every
  `hosts.nix` service over HTTP(S) (up if it connects and answers with any
  status below 500), a DNS query
  to each host tagged `dns`, and the SSH port of every host (except those
  with `ssh = false` in `hosts.nix`: no SSH server, or kept stopped)
  (no ICMP ping: an unprivileged CT can't allow it for Gatus's user). Three
  failures in a row (about 3 minutes) send an alert to ntfy, topic `homelab`,
  and another when it recovers.

Hosts with `ip = null` or `created = false` are neither scraped nor checked,
and stopped guests have no `services`, so they don't alert. A new service in
`hosts.nix` is checked after the next deploy of `monitoring`.

### Bringing it up (done 2026-12-24)

1. Check the VMID and address in `hosts.nix` are free on Tiny (`pct list`,
   `qm list`, `grep -r <ip> /etc/pve/lxc /etc/pve/qemu-server`).
2. Create the CT from the template (see Templates) and start it.
3. Remove `created = false` from its `hosts.nix` entry, then
   `colmena apply --on monitoring`.
4. Deploy the node exporter to the other hosts: `colmena apply` (every host
   changes, since `hosts/common.nix` did).
5. Check Prometheus's targets: Grafana > Explore, query `up` (1 = scraped).
6. Turn on the Proxmox exporter (its token must be encrypted to CT 128's
   host key, so this waits until the CT exists):

       nix develop
       ssh-keyscan -t ed25519 <monitoring ip> | ssh-to-age     # CT 128's age key

   Add it under `keys:` in `.sops.yaml` as `&monitoring`, and uncomment the
   `hosts/monitoring/secrets.yaml` rule. Then make the token on Tiny and
   encrypt it straight into the file (it's never printed):

       ssh root@<proxmox ip> 'pveum user token add prometheus@pve monitoring --privsep 0 --output-format json' \
         | jq -r '"pve_token_value: \(.value)"' \
         | sops --encrypt --filename-override hosts/monitoring/secrets.yaml \
             --input-type yaml --output-type yaml /dev/stdin > hosts/monitoring/secrets.yaml

   `git add hosts/monitoring/secrets.yaml .sops.yaml`, commit, then
   `colmena apply --on monitoring`. In Grafana, the Proxmox via Prometheus dashboard
   fills in. (`prometheus@pve` with its `PVEAuditor` role was made on Tiny on
   2026-12-24; to remove: `pveum user delete prometheus@pve`.)
   Done 2026-12-24: token made, encrypted into `hosts/monitoring/secrets.yaml`.

### Optional: watch Tiny from the NAS (not done)

Everything above runs on Tiny, so a frozen Tiny sends no alert. A small Gatus
in Docker on the NAS (not in this repo; document it in the homelab README if
added) would close that gap. If it's added:

- Check Tiny by IP, not by name: both DNS servers run on Tiny. Give the
  container public DNS servers (`dns:` in its compose file) so its alerts
  can still be sent.
- Check more than ping: Tiny's SSH port and the Proxmox web UI (HTTPS,
  self-signed), since a half-hung host can still answer ping.
- Alert somewhere that doesn't go through Tiny (the ntfy CT is on Tiny):
  e.g. a hard-to-guess topic on ntfy.sh, Telegram, or email. Keep the topic
  or token in a mode-600 `.env`, not in the compose file.

## Plan: creating and updating CTs from `hosts.nix` (terranix, not done)

Written 2026-12-24; nothing of this exists yet. CTs are still created by hand
(the `pct create` template above), and an IP or size change in `hosts.nix`
still has to be made on Tiny with `pct set`.

**Goal:** `hosts.nix` is the one place a CT's size, IP and tags are written.
Adding a host there (plus its `hosts/<name>/configuration.nix`), or changing
one, then running `fleet-deploy apply` on the hub creates or updates the CT on
Tiny and deploys it with Colmena. Run by hand only, NixOS LXCs only (VMs
later), and it **never deletes** a CT.

**Why terranix this time:** a hand-written script calling the Proxmox API was
also considered (no state file, no new tools), but it means writing the diff
logic for every field, and much more code once VMs or mount points come in.
OpenTofu's `bpg/proxmox` provider does that diffing. The 2026-12-22 attempt
felt too complex; this plan drops flake-parts, one of its extra layers.

### Pieces

- **Flake input `terranix`** (`inputs.nixpkgs.follows = "nixpkgs"`), no
  flake-parts. New output `packages.tofu-config`: `terranix.lib.terranixConfiguration`
  over `infra/proxmox.nix`, giving `config.tf.json`.
- **`infra/proxmox.nix`**, the terranix module. It reads `hosts.nix`:
  - **Provider** `bpg/proxmox`: endpoint `https://<hosts.proxmox.ip>:8006`,
    `insecure = true` (self-signed), API token from the environment.
  - **Template**: one `proxmox_virtual_environment_file` (`vztmpl` on `local`)
    uploads `packages.lxc-base` as `nixos-lxc-base-<short hash>.tar.xz`. No
    more manual upload, and the `template` field in `hosts.nix` goes.
  - **One `proxmox_virtual_environment_container`** per `os = "nixos"`,
    `kind = "lxc"` host, except the hub (CT 122: it needs its own image, and
    shouldn't be rebooted by the tool running on it). It sets:
    - `vm_id`, `unprivileged`, `features.nesting`, OS type `nixos`
    - `cpu.cores`, `memory.dedicated` and `swap`, `disk` on `local-lvm`
    - `eth0` on `vmbr0`
    - `initialization`: hostname, `<ip>/24`, gateway from `hosts.router`, DNS
      from `technitium` and `technitium2`
    - `tags`, `start_on_boot`, `started = true`, console mode `console`
  - **`lifecycle`** on every CT: `prevent_destroy = true`, and
    `ignore_changes = [ operating_system ]` so a new `lxc-base` never forces
    an existing CT to be replaced.
  - This replaces the `pct create` template in Templates (keep that as the
    fallback).
- **OpenTofu with the bpg provider from nixpkgs**
  (`opentofu.withPlugins (p: [ p.bpg_proxmox ])`): pinned by `flake.lock`,
  added to the dev shell.
- **State**: local backend on the hub, `~luke/.local/state/fleet/`. Not in
  git; CT 122's nightly PBS backup covers it. The token is never stored in it.
- **API token**: user `fleet@pve`, token `deploy`, as a sops secret in a new
  `hosts/colmena/secrets.yaml` (add a rule in `.sops.yaml`; the hub's age key
  is already there), installed in `/run/secrets/` owned by luke. The wrapper
  reads it into `PROXMOX_VE_API_TOKEN`.
- **`fleet-deploy plan|apply [host…]`**, in a new `modules/infra/provision.nix`
  (`fleet.infra.provision`, on the hub, written like
  `modules/infra/auto-update.nix`):
  1. Build `tofu-config` and `lxc-base`, `tofu init`, `tofu plan -out`.
     `plan` stops here.
  2. **Refuse** any plan that deletes or replaces a resource (checked with
     `tofu show -json` and jq), a second guard behind `prevent_destroy`.
  3. `tofu apply` the saved plan.
  4. For new CTs and those whose IP changed: reboot the CT if its IP changed,
     wait for SSH, `ssh-keyscan` it into luke's `known_hosts`. After an IP
     change, the key at the new IP must match the one known for the old IP.
  5. `colmena apply` on those hosts. If a host was added or an IP changed,
     deploy `@dns` one server at a time, with the same "answers for its own
     name" check as `auto-update.nix`, so `home.arpa` gets the new records.
     Old records stay (the sync never deletes): the summary lists them for
     removal in the Technitium UI.
  6. Stop before Colmena for a new host that uses sops secrets but whose age
     key isn't in `.sops.yaml` yet, and print the steps (see Secrets).
  7. Refuse an IP change for the hub. When a DNS server's IP changes, warn
     that the router's DHCP DNS settings must be changed by hand.
- **Automatic updates**: `created = false` goes. The weekly run deploys only
  hosts in the tofu state, and also runs `tofu plan`: if a provider upgrade
  would change any CT, it sends an ntfy alert instead of applying.

### One-time setup

1. **On Tiny (Luke, as root):** an API user with only what it needs.

       pveum role add FleetDeploy -privs "VM.Allocate VM.Audit VM.PowerMgmt VM.Config.CPU VM.Config.Memory VM.Config.Disk VM.Config.Network VM.Config.Options Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit Sys.Audit SDN.Use"
       pveum user add fleet@pve
       pveum aclmod / -user fleet@pve -role FleetDeploy
       pveum user token add fleet@pve deploy --privsep 0

   Put the token in `hosts/colmena/secrets.yaml` with `sops edit`.
2. **On the hub:** `tofu import` the existing CTs 123 onward (IDs
   `Tiny/<vmid>`). Then `fleet-deploy plan` must show **no changes**. Fix
   `hosts.nix`, or add to `ignore_changes`, until it does, before any `apply`.

### Open risks

- **Nesting:** Proxmox may only let `root@pam` set `features.nesting`. If the
  token can't, either give the provider root's password login (a sops secret),
  or create new CTs with `pct create` over SSH and keep the token for updates.
- **IP changes:** it isn't known whether a new `net0` IP applies to a running
  NixOS CT without a restart, so the wrapper reboots it.

### Test plan

With a throwaway host `fleettest` (VMID 128, an address checked free, no
secrets):

1. `fleet-deploy apply` creates and starts it, Colmena deploys it, and
   `dig fleettest.home.arpa @<technitium ip>` answers.
2. Change its memory and IP: the plan shows an in-place update, `pct config 128`
   matches afterwards, and SSH works at the new IP.
3. Remove it from `hosts.nix`: the plan is refused (it would destroy the CT).
4. Clean up: `pct destroy 128` on Tiny, `tofu state rm` on the hub, and remove
   its DNS records in the Technitium UI.

### Later: host keys made ahead of time

A new CT makes its own SSH host key on first boot, so its age key isn't known
until it runs, and its first deploy can't decrypt secrets (step 6 above stops
there). To let those hosts go through in one run too:

1. Generate the CT's SSH host key ahead of time (`ssh-keygen -t ed25519`),
   and keep the private key encrypted with sops (never in plain text in the
   repo).
2. Put its age key (`ssh-to-age < key.pub`) in `.sops.yaml` and run
   `sops updatekeys` on the files the host uses, before the CT exists.
3. Get that key into `/etc/ssh/ssh_host_ed25519_key` before the first
   activation (e.g. Colmena `deployment.keys` with `uploadAt =
   "pre-activation"`, decrypted on the hub), so secrets work on the first
   deploy.

### References

- [jeirslab/fleetkit](https://github.com/jeirslab/fleetkit): hosts declared
  once in Nix feed both terranix and Colmena; NixOS LXCs and VMs; a framework
  (`fleetkit.lib.mkFleet`) with a `fleet` command wrapping tofu and Colmena.
  Adopting it would replace this repo's layout, so it's a reference only
  (2 stars as of 2026-12-21).
- [curtismuntz/immurtable](https://github.com/curtismuntz/immurtable): one
  `inventory.nix` to terranix and OpenTofu, VMs only.
- [numkem/terramena](https://github.com/numkem/terramena): Terraform outputs
  to Colmena.
