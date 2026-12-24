# A container app behind Caddy: the migrate run must finish before the app starts,
# and the site must answer over HTTPS.
{ self, pkgs }:
let
  image = pkgs.dockerTools.streamLayeredImage {
    name = "hello";
    tag = "test";
    contents = [ pkgs.busybox ];
    config.Entrypoint = [ "/bin/sh" "-c" ];
  };
in
pkgs.testers.runNixOSTest {
  name = "nixos-base-apps";
  nodes.machine = { config, ... }: {
    imports = [ self.nixosModules.caddy self.nixosModules.apps ];
    virtualisation.memorySize = 1536;
    systemd.tmpfiles.rules = [ "d /var/lib/hello 0755 root root -" ];
    base.apps.hello = {
      image = "hello:test";
      imageStream = image;
      port = 8101;
      domain = "localhost";
      environment.GREETING = "migrated";
      volumes = [ "/var/lib/hello:/data" ];
      migrate = [ "echo $GREETING > /data/index.html" ];
      cmd = [ "httpd -f -p 3000 -h /data" ];
    };
  };
  testScript = ''
    machine.wait_for_unit("podman-hello.service")
    machine.wait_for_open_port(8101)
    machine.wait_for_unit("caddy.service")
    machine.wait_until_succeeds("curl -sfk https://localhost/ | grep -qx migrated")
    # Only Caddy is public: the app port is bound to loopback.
    machine.fail("ss -ltnH 'sport = :8101' | grep -v 127.0.0.1")
    machine.succeed("podman inspect hello --format '{{.HostConfig.ReadonlyRootfs}}' | grep -qx true")
  '';
}
