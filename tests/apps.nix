# A container app behind Caddy: the migrate run must finish before the app starts,
# the site must answer over HTTPS,
# and requests made while the app restarts must wait for it instead of failing.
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
    # A request made while the app is down is held until it's back.
    machine.succeed("systemctl stop podman-hello.service")
    machine.succeed("systemd-run --unit=visitor -p RemainAfterExit=yes ${pkgs.curl}/bin/curl -sfk -m 30 https://localhost/ -o /tmp/held")
    machine.sleep(3)
    machine.succeed("test ! -s /tmp/held && systemctl is-active visitor.service")
    machine.succeed("systemctl start podman-hello.service")
    machine.wait_until_succeeds("grep -qx migrated /tmp/held", timeout=30)
  '';
}
