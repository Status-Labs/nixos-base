# The network comes up from a DigitalOcean-style config drive, and nothing else in it runs.
{ self, pkgs, disko }:
let
  mac = "52:54:00:12:01:01"; # the test VM's eth1
  json = pkgs.writeText;
  drive = pkgs.runCommand "config-drive.iso" { nativeBuildInputs = [ pkgs.cdrkit ]; } ''
    mkdir -p d/openstack/latest
    cp ${json "m" (builtins.toJSON { uuid = "droplet-1"; hostname = "ubuntu"; })} d/openstack/latest/meta_data.json
    cp ${json "n" (builtins.toJSON {
      links = [{ id = "eth1"; type = "phy"; ethernet_mac_address = mac; }];
      networks = [{ id = "net0"; link = "eth1"; type = "ipv4"; ip_address = "203.0.113.10"; netmask = "255.255.255.0";
        routes = [{ network = "0.0.0.0"; netmask = "0.0.0.0"; gateway = "203.0.113.1"; }]; }];
      services = [{ type = "dns"; address = "203.0.113.53"; }];
    })} d/openstack/latest/network_data.json
    printf '#cloud-config\nruncmd: [ "touch /user-data-ran" ]\nusers: [ { name: intruder } ]\n' > d/openstack/latest/user_data
    genisoimage -quiet -J -r -V config-2 -o $out d
  '';
in
pkgs.testers.runNixOSTest {
  name = "nixos-base-cloud-init-network";
  nodes.machine = { ... }: {
    imports = [ disko.nixosModules.disko self.nixosModules.vps ];
    base.vps.network = "cloud-init";
    services.openssh.enable = true;
    virtualisation.qemu.options = [ "-cdrom ${drive}" ];
  };
  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.wait_until_succeeds("ip -4 addr show | grep -q 'inet 203.0.113.10/24'", timeout=60)
    machine.wait_until_succeeds("ip route | grep -q 'default via 203.0.113.1'", timeout=60)
    machine.succeed("resolvectl dns | grep -q 203.0.113.53")
    key = machine.succeed("cat /etc/ssh/ssh_host_ed25519_key.pub")
    # cloud-init has finished, and used the config drive.
    machine.wait_until_succeeds("test -s /run/cloud-init/result.json", timeout=60)
    machine.succeed("grep -q ConfigDrive /run/cloud-init/result.json")
    machine.fail("test -e /user-data-ran")
    machine.fail("id intruder")
    # The same after a reboot.
    machine.shutdown()
    machine.start()
    machine.wait_until_succeeds("ip -4 addr show | grep -q 'inet 203.0.113.10/24'", timeout=90)
    machine.wait_for_unit("sshd.service")
    assert key == machine.succeed("cat /etc/ssh/ssh_host_ed25519_key.pub")
  '';
}
