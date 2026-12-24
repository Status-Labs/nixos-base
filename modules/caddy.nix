# Caddy as the only public entry point: automatic HTTPS, security headers on every site.
# Projects add sites with services.caddy.virtualHosts."<domain>".extraConfig.
{ config, lib, ... }:
{
  options.base.caddy.email = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    description = "Contact address for Let's Encrypt expiry notices.";
  };

  # Extend every site so it imports the shared security headers.
  options.services.caddy.virtualHosts = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule {
      config.extraConfig = lib.mkBefore "import headers";
    });
  };

  config = {
    services.caddy = {
      enable = true;
      email = config.base.caddy.email;
      globalConfig = ''
        servers {
          protocols h1 h2 h3
        }
      '';
      # Imported by every site via `import headers` (added automatically above).
      extraConfig = ''
        (headers) {
          header {
            Strict-Transport-Security "max-age=31536000; includeSubDomains"
            X-Content-Type-Options nosniff
            Referrer-Policy strict-origin-when-cross-origin
            -Server
          }
        }
      '';
    };
    networking.firewall.allowedTCPPorts = [ 80 443 ];
    networking.firewall.allowedUDPPorts = [ 443 ]; # HTTP/3
  };
}
