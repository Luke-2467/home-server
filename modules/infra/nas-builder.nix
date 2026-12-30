{ config, lib, hosts, ... }:

with lib;

let
  cfg = config.fleet.infra.nasBuilder;
in
{
  # ============================================================================
  # MODULE OPTIONS
  # ============================================================================

  options.fleet.infra.nasBuilder = {
    enable = mkEnableOption ''
      compiling on the NAS: the Nix daemon sends builds to the nixos-builder
      Docker container there (homelab README, section 3f). The same setup as
      surface's systemSettings.nasBuilder in ~/.config/nixos'';

    sshKey = mkOption {
      type = types.str;
      default = "/root/.ssh/nas-builder";
      description = ''
        Private key the Nix daemon (root) logs in to the NAS with. Made by hand
        on the host, no passphrase (the daemon uses it unattended). Its public
        half goes in the NAS's /root/.ssh/authorized_keys with the restricted
        prefix from the homelab README, section 3f.
      '';
    };

    maxJobs = mkOption {
      type = types.int;
      default = 4; # the container's cpus/cores
      description = "Builds the NAS runs at once for this host.";
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  config = mkIf cfg.enable {
    nix.distributedBuilds = true;
    nix.settings = {
      builders-use-substitutes = true; # the NAS downloads its own dependencies
      max-jobs = 1; # local jobs, for overflow and when the NAS is off
    };

    # protocol "ssh", not "ssh-ng": the NAS's forced command is
    # `nix-store --serve --write`.
    nix.buildMachines = [
      {
        hostName = "nas-builder";
        protocol = "ssh";
        sshUser = "root";
        sshKey = cfg.sshKey;
        systems = [ "x86_64-linux" ];
        maxJobs = cfg.maxJobs;
        speedFactor = 10;
        supportedFeatures = [ "big-parallel" ];
      }
    ];

    # The NAS's own sshd (the forced command runs docker exec into the
    # container). Short timeout so builds fall back to local quickly when
    # the NAS is off.
    programs.ssh = {
      extraConfig = ''
        Host nas-builder
          HostName ${hosts.nas.ip}
          IdentitiesOnly yes
          ConnectTimeout 5
      '';
      knownHosts.nas-builder = {
        hostNames = [ hosts.nas.ip ];
        publicKey = hosts.nas.sshHostKey;
      };
    };
  };
}
