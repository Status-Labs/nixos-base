# Tailscale as the admin network: SSH is reachable only over the tailnet, so port 22 is closed
# to the internet. Public sites (Caddy) keep working as before.
{ config, lib, ... }:
let
  cfg = config.base.tailscale;
in
{
  options.base.tailscale.authKeyFile = lib.mkOption {
    type = lib.types.nullOr lib.types.path;
    default = null;
    description = "A Tailscale auth key file (e.g. from sops-nix) to join the tailnet without logging in by hand.";
  };

  config = {
    services.tailscale = {
      enable = true;
      authKeyFile = cfg.authKeyFile;
      openFirewall = true; # UDP 41641, for direct connections
    };
    base.sshPublic = false;
    networking.firewall.trustedInterfaces = [ "tailscale0" ];
  };
}
