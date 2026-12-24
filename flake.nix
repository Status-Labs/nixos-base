{
  description = "nixos-base: a hardened, reusable NixOS base for VPSs, shared by projects";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    sops-nix = { url = "github:Mic92/sops-nix"; inputs.nixpkgs.follows = "nixpkgs"; };
    disko = { url = "github:nix-community/disko"; inputs.nixpkgs.follows = "nixpkgs"; };
    deploy-rs = { url = "github:serokell/deploy-rs"; inputs.nixpkgs.follows = "nixpkgs"; };
  };

  outputs = { self, nixpkgs, sops-nix, disko, deploy-rs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      nixosModules = {
        base = ./modules/base.nix; # always: SSH, admins, firewall, updates, logs
        vps = ./modules/vps.nix; # cloud VM hardware, boot loader and disk layout (disko)
        caddy = ./modules/caddy.nix; # HTTPS reverse proxy
        postgres = ./modules/postgres.nix; # local Postgres on a Unix socket only
        backups = ./modules/backups.nix; # nightly pg_dump, optionally copied to S3/Tigris
        tailscale = ./modules/tailscale.nix; # private admin network; SSH only over it
        apps = ./modules/apps.nix; # containerized apps (podman) behind Caddy
      };

      lib = import ./lib { inherit self nixpkgs sops-nix disko deploy-rs; };

      templates.project = {
        path = ./templates/project;
        description = "deploy/ folder for a project: one host, secrets, deploy-rs";
      };

      # `fleet`: install, deploy and manage secrets for a project's hosts (scripts/fleet.sh).
      packages = forAll (pkgs: rec {
        fleet = pkgs.writeShellApplication {
          name = "fleet";
          runtimeInputs = with pkgs; [ sops age ssh-to-age nixos-anywhere openssh coreutils jq
            deploy-rs.packages.${pkgs.stdenv.hostPlatform.system}.deploy-rs ];
          text = builtins.readFile ./scripts/fleet.sh;
        };
        default = fleet;
      });

      # Tools for whoever manages the servers: `nix develop` in a project that uses this base.
      devShells = forAll (pkgs: {
        default = pkgs.mkShell {
          packages = [ self.packages.${pkgs.stdenv.hostPlatform.system}.fleet ] ++ (with pkgs; [
            sops age ssh-to-age nixos-anywhere vulnix
            deploy-rs.packages.${pkgs.stdenv.hostPlatform.system}.deploy-rs
          ]);
        };
      });

      # `nix flake check` builds an example host so module changes can't break evaluation.
      checks = forAll (pkgs: {
        # Boots a VM running a Nix-built container app with a migrate step, behind Caddy.
        apps = import ./tests/apps.nix { inherit self pkgs; };
        # A server gets its network from a DigitalOcean-style config drive, and runs nothing else in it.
        cloud-init-network = import ./tests/cloud-init-network.nix { inherit self pkgs disko; };
        example-host = (self.lib.mkHost {
          system = pkgs.stdenv.hostPlatform.system;
          hostName = "example";
          admins.alice = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleKeyDoNotUseExampleKeyDoNotUseExam alice" ];
          modules = [
            self.nixosModules.caddy
            self.nixosModules.postgres
            self.nixosModules.backups
            { base.backups.databases = [ "example" ]; services.postgresql.ensureDatabases = [ "example" ]; }
          ];
        }).config.system.build.toplevel;
      });
    };
}
