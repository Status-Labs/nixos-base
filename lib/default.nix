{ self, nixpkgs, sops-nix, disko, deploy-rs }:
{
  # mkHost builds a NixOS VPS from the base. A project's host file passes only what's
  # specific to it:
  #
  #   nixos-base.lib.mkHost {
  #     system = "x86_64-linux";
  #     hostName = "web1";
  #     admins.ben = [ "ssh-ed25519 AAAA... ben@laptop" ];
  #     modules = [ ./hosts/web1.nix ];
  #   }
  mkHost = { system, hostName, admins, modules ? [ ], specialArgs ? { } }:
    nixpkgs.lib.nixosSystem {
      inherit system specialArgs;
      modules = [
        sops-nix.nixosModules.sops
        disko.nixosModules.disko
        self.nixosModules.base
        self.nixosModules.vps
        { networking.hostName = hostName; base.admins = admins; }
      ] ++ modules;
    };

  # deployNode is a deploy-rs node for a host built with mkHost: it activates the new
  # system and rolls back automatically if the host stops answering afterwards.
  deployNode = { nixosConfiguration, hostname, sshUser }:
    let system = nixosConfiguration.pkgs.stdenv.hostPlatform.system; in
    {
      inherit hostname sshUser;
      user = "root";
      profiles.system.path = deploy-rs.lib.${system}.activate.nixos nixosConfiguration;
    };

  # deployChecks validates deploy-rs node definitions in `nix flake check`.
  deployChecks = deploy: builtins.mapAttrs (_: lib: lib.deployChecks deploy) deploy-rs.lib;
}
