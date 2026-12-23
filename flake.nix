{
  description = "Homelab NixOS hosts, deployed with Colmena";

  inputs = {
    # Locked to rev 23bf328 (2026-12-17), which is not the rev surface's
    # ~/.config/nixos is locked to.
    nixpkgs.url = "nixpkgs/nixos-unstable";

    colmena = {
      url = "github:zhaofengli/colmena";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.stable.follows = "nixpkgs";
    };

    # Secrets: each host decrypts its own at activation, with its SSH host key.
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { self, nixpkgs, colmena, sops-nix, ... }:
    let
      system = "x86_64-linux";
      lib = nixpkgs.lib;
      pkgs = nixpkgs.legacyPackages.${system};
      hosts = import ./hosts.nix;

      # Hosts Colmena manages. Others stay in hosts.nix as inventory only.
      nixosHosts = lib.filterAttrs (_: host: host.os == "nixos") hosts;

      # One Colmena node per NixOS host (fleet's mkHost): where to deploy from
      # hosts.nix, the profile for its kind, and its hosts/<name>/configuration.nix.
      mkHost = name: host: {
        imports = [
          ./hosts/${name}/configuration.nix
          sops-nix.nixosModules.sops # sops.* options (secrets); only Colmena nodes use them
        ] ++ lib.optional (host.kind == "lxc") ./modules/profiles/lxc.nix;

        networking.hostName = name;

        # Every module can take `host` (this host's hosts.nix entry) and `hosts`
        # (all of them) as arguments, so IPs are only ever written in hosts.nix.
        _module.args = {
          inherit host hosts;
          # The same colmena as the dev shell, for the hub (fleet.infra.colmenaHub).
          colmenaPackage = colmena.packages.${system}.colmena;
        };

        deployment = {
          targetHost = host.ip;
          targetUser = host.user;
          tags = host.tags;
        };
      };
    in
    {
      colmenaHive = colmena.lib.makeHive (
        {
          meta = {
            nixpkgs = import nixpkgs { inherit system; };
          };

        }
        // lib.mapAttrs mkHost nixosHosts
      );

      nixosConfigurations = self.colmenaHive.nodes;

      # Generic LXC template: hosts/common.nix and the LXC profile, no services.
      # New CTs start from it, then Colmena deploys their real config.
      packages.${system}.lxc-base =
        (lib.nixosSystem {
          inherit system;
          modules = [
            ./hosts/common.nix
            ./modules/profiles/lxc.nix
            {
              system.stateVersion = "27.05";
              _module.args.hosts = hosts; # hosts/common.nix reads the DNS servers from it
            }
          ];
        }).config.system.build.image;

      devShells.${system}.default = pkgs.mkShell {
        packages = [
          colmena.packages.${system}.colmena
          pkgs.sops # sops edit / sops updatekeys (see README, Secrets)
          pkgs.ssh-to-age # a host's age key from its SSH host key
          pkgs.age # the old secrets/edit.sh (superseded by sops)
          pkgs.ntfy-sh # ntfy user hash, ntfy token generate
        ];
      };
    };
}
