# Every fleet.* module. Imported by hosts/common.nix, so each host only
# sets the enable options it wants. (Profiles in ./profiles are picked by
# kind in flake.nix, not imported here.)
{
  imports = [
    ./infra/colmena-hub.nix
    ./infra/auto-update.nix
    ./apps/ntfy.nix
    ./apps/technitium.nix
    ./apps/caddy.nix
  ];
}
