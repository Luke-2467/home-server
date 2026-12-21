# home-server
Nix and colmena setup for my home server.

NixOS hosts for the homelab, deployed with [Colmena](https://github.com/zhaofengli/colmena).
Laid out like [zer0-hour/fleet](https://github.com/zer0-hour/fleet).

## Layout

- `hosts.nix`: inventory, the one place each host's IP, login user, tags, and a
  record of its Proxmox settings (VMID, cores, memory, disk, template). Only
  `os = "nixos"` hosts become Colmena nodes.
- `hosts/common.nix`: every host (deploy and luke users, sshd, nix settings,
  timezone). Imports all of `modules/`.
- `hosts/<name>/configuration.nix`: per host. Imports `../common.nix`, turns on
  the `fleet.*` modules it needs, sets `system.stateVersion`.
- `hosts/luke.pub`: luke's login key (surface's `~/.ssh/surface.pub`).
- `modules/<category>/<service>.nix`: reusable services, each under
  `fleet.<category>.<service>` with an `enable` option.
  - `fleet.infra.colmenaHub`: the deploying host (git, passwordless sudo for
    wheel, luke as a trusted Nix user).
  - `fleet.apps.ntfy`: self-hosted ntfy server.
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
`proxmox.template` in `hosts.nix`, then create the CT by hand on Tiny. Keep the
values in step with the host's `proxmox` block in `hosts.nix`.

CT 122 (colmena):

    pct create 122 local:vztmpl/nixos-colmena-hub-2026-12-21.tar.xz \
      --hostname colmena --ostype nixos --unprivileged 1 --features nesting=1 \
      --cores 2 --memory 4096 --swap 2048 \
      --rootfs local-lvm:32 \
      --net0 name=eth0,bridge=vmbr0,ip=192.168.1.102/24,gw=192.168.1.1 \
      --nameserver '192.168.1.118 192.168.1.103' \
      --tags 'lxc;infra;nixos' \
      --cmode console --onboot 1 --start 0

CT 123 (ntfy, proposed; set the template name once lxc-base is uploaded):

    pct create 123 local:vztmpl/nixos-lxc-base-YYYY-MM-DD.tar.xz \
      --hostname ntfy --ostype nixos --unprivileged 1 --features nesting=1 \
      --cores 1 --memory 512 --swap 512 \
      --rootfs local-lvm:8 \
      --net0 name=eth0,bridge=vmbr0,ip=192.168.1.106/24,gw=192.168.1.1 \
      --nameserver '192.168.1.118 192.168.1.103' \
      --tags 'lxc;apps;nixos' \
      --cmode console --onboot 1 --start 0

NixOS CTs need `--ostype nixos`, `--unprivileged 1` and `--features nesting=1`.

## Deploying

    nix develop                 # or direnv, via .envrc
    colmena apply --on colmena  # one host
    colmena apply --on @apps    # by tag
    colmena apply-local --sudo  # on the hub, for the hub itself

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
subscribe at `http://192.168.1.106:2586`. Keep it off the internet (no public
Caddy site), use a hard-to-guess topic name, and keep that name out of this repo.

    curl -d "Backup failed on Tiny" http://192.168.1.106:2586/<topic>

To turn logins on later: access rules are plain Nix (`fleet.apps.ntfy.access`),
users and tokens go in `secrets/ntfy-auth.env.age`, one line each, values in
single quotes. Then set `defaultAccess = "deny-all"`.

    NTFY_AUTH_USERS='luke:<hash>:admin,phone:<hash>:user,tiny:<hash>:user'
    NTFY_AUTH_TOKENS='tiny:<token>:Tiny alerts'

Make each hash with `ntfy user hash` and the token with `ntfy token generate`.
