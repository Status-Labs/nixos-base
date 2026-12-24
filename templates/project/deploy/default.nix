# This project's servers, built on nixos-base. Wire it into flake.nix:
#
#   inputs.nixos-base.url = "github:Status-Labs/nixos-base";
#   outputs = { self, nixpkgs, nixos-base, ... }:
#     let servers = import ./deploy { inherit self nixos-base; }; in {
#       inherit (servers) nixosConfigurations deploy;
#       devShells = nixos-base.devShells;            # `nix develop` gives you `fleet`
#       checks = nixos-base.lib.deployChecks self.deploy;
#     };
{ self, nixos-base }:
let
  # Each host: its CPU type and SSH address. Add a server by adding a line and hosts/<name>.nix.
  hosts = {
    example = { system = "x86_64-linux"; address = "203.0.113.10"; };
  };
  admins = import ./admins.nix;

  mkHost = name: h: nixos-base.lib.mkHost {
    inherit (h) system;
    inherit admins;
    hostName = name;
    specialArgs = { inherit self nixos-base; };
    modules = [ ./hosts/${name}.nix ];
  };
in
rec {
  nixosConfigurations = builtins.mapAttrs mkHost hosts;
  deploy.nodes = builtins.mapAttrs
    (name: h: nixos-base.lib.deployNode {
      nixosConfiguration = nixosConfigurations.${name};
      hostname = h.address;
      sshUser = builtins.head (builtins.attrNames admins);
    })
    hosts;
}
