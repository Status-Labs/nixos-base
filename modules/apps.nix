# Apps as containers: each one a podman container managed by systemd, reachable only on
# 127.0.0.1, with Caddy serving its domain over HTTPS. Import together with caddy.nix.
#
#   base.apps.blog = {
#     image = "ghcr.io/acme/blog:sha-0123abcd";   # pin a tag or @sha256 digest
#     port = 8101;                               # on the host (127.0.0.1)
#     containerPort = 3000;                       # what the app listens on inside
#     domain = "blog.example.com";
#     environmentFiles = [ config.sops.secrets.blog_env.path ];
#     migrate = [ "migrate" ];                    # run before each start; failure blocks it
#   };
#
# Updating an app is changing `image` and deploying: the container restarts on the new image.
{ config, lib, pkgs, ... }:
let
  inherit (lib) mkOption types;
  apps = config.base.apps;
  podman = "${config.virtualisation.podman.package}/bin/podman";

  app = types.submodule ({ name, ... }: {
    options = {
      image = mkOption {
        type = types.str;
        description = "Image to run, from a registry, or the name:tag of `imageStream`.";
      };
      imageStream = mkOption {
        type = types.nullOr types.package;
        default = null;
        description = "An image built with Nix (pkgs.dockerTools.streamLayeredImage), loaded instead of pulled.";
      };
      login = {
        registry = mkOption { type = types.nullOr types.str; default = null; example = "ghcr.io"; };
        username = mkOption { type = types.nullOr types.str; default = null; };
        passwordFile = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "File with a read-only registry token, e.g. a sops secret. Only for private images.";
        };
      };
      port = mkOption { type = types.port; description = "Host port, bound to 127.0.0.1 only."; };
      containerPort = mkOption { type = types.port; default = 3000; };
      domain = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Serve the app here through Caddy. Null: reachable only on the host.";
      };
      aliases = mkOption { type = types.listOf types.str; default = [ ]; example = [ "www.example.com" ]; };
      caddyConfig = mkOption {
        type = types.lines;
        default = "";
        description = "Extra Caddy directives for the site, before the reverse_proxy.";
      };
      holdFor = mkOption {
        type = types.str;
        default = "20s";
        example = "0s";
        description = ''
          How long Caddy holds a request while the app can't be reached, such as during a
          restart, before answering 502. "0s" answers at once.
        '';
      };
      environment = mkOption { type = types.attrsOf types.str; default = { }; };
      environmentFiles = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "KEY=value files with secrets, read at start (never in the Nix store).";
      };
      cmd = mkOption { type = types.listOf types.str; default = [ ]; description = "Arguments for the image's entrypoint."; };
      migrate = mkOption {
        type = types.nullOr (types.listOf types.str);
        default = null;
        example = [ "migrate" ];
        description = "Entrypoint arguments for a one-off run of the same image before each start.";
      };
      volumes = mkOption { type = types.listOf types.str; default = [ ]; example = [ "/var/lib/blog:/data" ]; };
      hardened = mkOption {
        type = types.bool;
        default = true;
        description = "Read-only root (with a /tmp tmpfs), no capabilities, no privilege escalation.";
      };
      extraOptions = mkOption { type = types.listOf types.str; default = [ ]; description = "More `podman run` flags."; };
    };
  });

  # Flags shared by the app and its migrate run.
  runFlags = a:
    lib.optionals a.hardened [ "--read-only" "--tmpfs=/tmp" "--cap-drop=all" "--security-opt=no-new-privileges" ]
    ++ a.extraOptions;

  migrateScript = name: a: pkgs.writeShellScript "${name}-migrate" ''
    exec ${podman} run --rm --name ${name}-migrate --replace \
      ${lib.escapeShellArgs (runFlags a)} \
      ${lib.concatMapStringsSep " " (f: "--env-file ${lib.escapeShellArg f}") a.environmentFiles} \
      ${lib.concatStringsSep " " (lib.mapAttrsToList (k: v: "-e ${lib.escapeShellArg "${k}=${v}"}") a.environment)} \
      ${lib.concatMapStringsSep " " (v: "-v ${lib.escapeShellArg v}") a.volumes} \
      ${lib.escapeShellArg a.image} ${lib.escapeShellArgs a.migrate}
  '';
in
{
  options.base.apps = mkOption {
    type = types.attrsOf app;
    default = { };
    description = "Containerized apps behind Caddy.";
  };

  config = lib.mkIf (apps != { }) {
    assertions = [{
      assertion = let ports = lib.mapAttrsToList (_: a: a.port) apps; in lib.length ports == lib.length (lib.unique ports);
      message = "base.apps: two apps use the same host port";
    }];

    virtualisation.podman.enable = true;
    virtualisation.oci-containers.backend = "podman";
    virtualisation.oci-containers.containers = lib.mapAttrs (name: a: {
      inherit (a) image imageStream login cmd environment environmentFiles volumes;
      ports = [ "127.0.0.1:${toString a.port}:${toString a.containerPort}" ];
      extraOptions = runFlags a;
    }) apps;

    # Migrations run after the image is pulled or loaded (the module's own pre-start), before the app.
    systemd.services = lib.mapAttrs' (name: a: lib.nameValuePair "podman-${name}" {
      serviceConfig.ExecStartPre = lib.mkIf (a.migrate != null) (lib.mkAfter [ "${migrateScript name a}" ]);
    }) apps;

    services.caddy.virtualHosts = lib.mapAttrs' (name: a: lib.nameValuePair a.domain {
      serverAliases = a.aliases;
      extraConfig = ''
        encode zstd gzip
        ${a.caddyConfig}
        reverse_proxy 127.0.0.1:${toString a.port} {
          lb_try_duration ${a.holdFor}
          lb_try_interval 250ms
        }
      '';
    }) (lib.filterAttrs (_: a: a.domain != null) apps);
  };
}
