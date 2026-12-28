# Shared by every host.
{ lib, hosts, ... }:
let
  readKey = file: lib.removeSuffix "\n" (builtins.readFile file);

  # luke's login keys, one per device (never surface's -pve key).
  # surface.pub is also luke's sops key (.sops.yaml).
  lukeKeys = map readKey (builtins.filter builtins.pathExists [
    ./surface.pub # surface's ~/.ssh/surface.pub
    ./predator.pub # predator's ~/.ssh/predator.pub
  ]);

  # The hub's deploy key (~/.ssh/colmena.pub on CT 122). Same file the
  # secrets are encrypted to.
  hubKey = ../secrets/recipients/colmena.pub;
in
{
  # ============================================================================
  # IMPORTS
  # ============================================================================

  # Every fleet.* module; each does nothing until its enable option is set.
  imports = [ ../modules ];

  # ============================================================================
  # USERS
  # ============================================================================

  # Colmena logs in as deploy: from the hub (its key) or from surface or
  # predator (luke's keys). deploy has passwordless sudo (below), so only deploying
  # machines' keys belong here.
  users.users.deploy = {
    isNormalUser = true;
    openssh.authorizedKeys.keys = map readKey (builtins.filter builtins.pathExists [ hubKey ]) ++ lukeKeys;
  };

  # luke logs in from the laptops (per-device keys). sudo needs a password,
  # except where a module (e.g. fleet.infra.colmenaHub) turns that off.
  users.users.luke = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = lukeKeys;
  };

  warnings = lib.optional (lukeKeys == [ ]) "hosts/surface.pub and hosts/predator.pub are missing: luke has no SSH key.";

  # ============================================================================
  # SECURITY
  # ============================================================================

  security.sudo.extraRules = [
    {
      users = [ "deploy" ];
      commands = [
        {
          command = "ALL";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  # ============================================================================
  # NIX
  # ============================================================================

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    trusted-users = [ "deploy" ];
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # ============================================================================
  # SERVICES
  # ============================================================================

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  # Metrics for Prometheus on the monitoring host (fleet.monitoring.prometheus).
  # Port 9100, open only to hosts tagged "monitoring" in hosts.nix.
  fleet.monitoring.nodeExporter.enable = true;

  # ============================================================================
  # PACKAGES
  # ============================================================================

  # An editor on every host.
  programs.vim.enable = true;

  # ============================================================================
  # LOCALISATION
  # ============================================================================

  time.timeZone = "Australia/Sydney";

  # DNS: the two Technitium servers (on the old AdGuard addresses), like every
  # other LAN machine. Proxmox's --nameserver never reaches a NixOS CT, so
  # without this systemd-resolved fell back to public resolvers and bypassed
  # the LAN DNS. (CTs take their address from hosts.nix: modules/profiles/lxc.nix.)
  networking.nameservers = [ hosts.technitium.ip hosts.technitium2.ip ];
}
