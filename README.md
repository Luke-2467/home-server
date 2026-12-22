# home-server
Nix and colmena setup for my home server.

NixOS hosts for the homelab, deployed with [Colmena](https://github.com/zhaofengli/colmena).
Laid out like [zer0-hour/fleet](https://github.com/zer0-hour/fleet).

## Layout

- `hosts.nix`: inventory, the one place each host's IP, login user, tags, and a
  record of its Proxmox settings (VMID, cores, memory, disk, template). Only
  `os = "nixos"` hosts become Colmena nodes. Every machine in the
  homelab is listed (DHCP ones with `ip = null`); entry names are their DNS
  names (`<name>.home.arpa`).
- `hosts/common.nix`: every host (deploy and luke users, sshd, nix settings,
  timezone). Imports all of `modules/`.
- `hosts/<name>/configuration.nix`: per host. Imports `../common.nix`, turns on
  the `fleet.*` modules it needs, sets `system.stateVersion`.
- `hosts/shared/`: config shared by several hosts (`technitium.nix`: the DNS
  setup of both Technitium servers).
- `hosts/luke.pub`: luke's login key (surface's `~/.ssh/surface.pub`).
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
config under `mkIf cfg.enable`. List it in `modules/default.nix`.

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

Every Sunday at 04:00 (`schedule`), the hub runs `home-server-auto-update`
as luke in `~/home-server`:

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

## Secrets (Colmena deployment.keys)

Secrets are committed **encrypted** with [age](https://age-encryption.org) in
`secrets/*.age`, so they're safe in a public repo. They're encrypted to SSH
public keys: luke's (`hosts/luke.pub`) and the hub's (`secrets/recipients/colmena.pub`).

On `colmena apply`, the deploying machine decrypts each secret listed in a
host's `deployment.keys` and uploads it to `/var/lib/colmena-keys/` on that
host (root-only, on disk, so it survives reboots). Hosts never hold a
decryption key. Deploying from the Surface: `AGE_IDENTITY=~/.ssh/surface colmena apply …`.

    nix develop
    secrets/edit.sh ntfy-auth.env.age      # create or edit, then git add
    secrets/edit.sh -r ntfy-auth.env.age   # re-encrypt after changing recipients

### ntfy

**For now ntfy has no logins** (`defaultAccess = "read-write"` in
`hosts/ntfy/configuration.nix`): anyone on the LAN or PiVPN can publish and
subscribe at `http://<ntfy ip>` (the ip from `hosts.nix`, port 80). Keep it off the internet (no public
Caddy site), use a hard-to-guess topic name, and keep that name out of this repo.

    curl -d "Backup failed on Tiny" http://<ntfy ip>/<topic>

To turn logins on later: access rules are plain Nix (`fleet.apps.ntfy.access`),
users and tokens go in `secrets/ntfy-auth.env.age`, one line each, values in
single quotes. Then set `defaultAccess = "deny-all"`.

    NTFY_AUTH_USERS='luke:<hash>:admin,phone:<hash>:user,tiny:<hash>:user'
    NTFY_AUTH_TOKENS='tiny:<token>:Tiny alerts'

Make each hash with `ntfy user hash` and the token with `ntfy token generate`.

## Later: creating CTs and VMs from `hosts.nix`

CTs and VMs are created by hand for now (the `pct create` template above). To
have them created from `hosts.nix` as well, the closest existing project is
[jeirslab/fleetkit](https://github.com/jeirslab/fleetkit):

- Hosts are declared once in Nix, and that one definition feeds both terranix
  (OpenTofu config for Proxmox) and Colmena.
- It handles NixOS LXC containers and VMs, and builds NixOS LXC templates.
- It's a framework imported into your own repo (`fleetkit.lib.mkFleet`, with a
  `minimal` template), with a `fleet` command wrapping tofu and Colmena.
- Secrets use sops-nix; OpenTofu state goes to S3 by default (Postgres or local
  also work).

Adopting it would replace this repo's own host layout and its
`deployment.keys` secrets, so it's a reference for now, not a dependency.
It's a small project (2 stars as of 2026-12-21).
