{ ... }:
{
  # Technitium DNS: everything is in ../shared/technitium.nix, the same on
  # both servers (technitium and technitium2).
  imports = [ ../common.nix ../shared/technitium.nix ];

  system.stateVersion = "27.05";
}
