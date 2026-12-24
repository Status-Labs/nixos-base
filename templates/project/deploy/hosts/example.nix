# One server. nixos-base already gives it SSH (keys only), a firewall, fail2ban and
# sensible defaults; pick the extra building blocks it needs.
{ config, lib, self, nixos-base, ... }:
let
  secrets = ../secrets/example.yaml;
in
{
  imports = with nixos-base.nixosModules; [ caddy postgres backups ];

  base.vps.disk = "/dev/sda"; # /dev/vda on DigitalOcean or Vultr
  # base.vps.network = "cloud-init"; # needed on DigitalOcean, which has no DHCP
  base.caddy.email = null; # an address for Let's Encrypt expiry notices

  # Your app, e.g. a module your project exports:
  # imports = [ self.nixosModules.myapp ];
  # services.myapp.environmentFile = config.sops.secrets.app_env.path;
  services.caddy.virtualHosts."example.com".extraConfig = ''
    respond "hello from nixos-base"
  '';

  base.backups.databases = [ ];

  sops = lib.mkIf (builtins.pathExists secrets) {
    defaultSopsFile = secrets;
    # secrets.app_env.restartUnits = [ "myapp.service" ];
  };
}
