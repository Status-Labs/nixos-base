# A typical cloud VM (Hetzner, DigitalOcean, Vultr, Linode, EC2...): virtio drivers, one disk
# laid out by disko (used by nixos-anywhere to install), GRUB that boots on BIOS and UEFI,
# and networking from DHCP (with optional static IPv6) or cloud-init (DigitalOcean).
{ config, lib, modulesPath, ... }:
let
  cfg = config.base.vps;
in
{
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

  options.base.vps = {
    disk = lib.mkOption {
      type = lib.types.str;
      default = "/dev/sda";
      description = "The disk to install to: /dev/sda on Hetzner, /dev/vda on DigitalOcean and Vultr, /dev/nvme0n1 on EC2.";
    };
    # Read by `fleet install` when the host's address is "convoy:<vm name>": the server is then
    # created with Convoy (github.com/Status-Labs/convoy) before NixOS is installed on it.
    # Nothing on the server uses these.
    convoy = {
      project = lib.mkOption { type = lib.types.nullOr lib.types.str; default = null; };
      provider = lib.mkOption { type = lib.types.nullOr lib.types.str; default = null; example = "digitalocean"; };
      size = lib.mkOption { type = lib.types.nullOr lib.types.str; default = null; example = "s-2vcpu-4gb"; };
      region = lib.mkOption { type = lib.types.nullOr lib.types.str; default = null; example = "nyc3"; };
    };
    network = lib.mkOption {
      type = lib.types.enum [ "dhcp" "cloud-init" ];
      default = "dhcp";
      description = ''
        Where the server gets its addresses. DigitalOcean needs "cloud-init": it doesn't offer
        DHCP, so with "dhcp" a droplet is unreachable after the install.
      '';
    };
    ipv6 = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "2a01:4f8:c17:1234::1/64";
      description = "Static IPv6 address, for providers that don't hand it out by DHCP or RA (e.g. Hetzner).";
    };
  };

  config = {
    assertions = [{
      assertion = cfg.network == "dhcp" || cfg.ipv6 == null;
      message = "base.vps.ipv6 only works with base.vps.network = \"dhcp\"; cloud-init sets IPv6 itself";
    }];

    disko.devices.disk.main = {
      type = "disk";
      device = cfg.disk;
      content = {
        type = "gpt";
        partitions = {
          bios = { size = "1M"; type = "EF02"; }; # GRUB on BIOS-booted VMs
          esp = {
            size = "512M";
            type = "EF00";
            content = { type = "filesystem"; format = "vfat"; mountpoint = "/boot"; mountOptions = [ "umask=0077" ]; };
          };
          root = {
            size = "100%";
            content = { type = "filesystem"; format = "ext4"; mountpoint = "/"; };
          };
        };
      };
    };

    boot.loader.grub = {
      enable = true;
      efiSupport = true;
      efiInstallAsRemovable = true; # works without writable EFI variables
    };

    networking.useNetworkd = true;
    networking.useDHCP = false;
    systemd.network.networks."10-uplink" = lib.mkIf (cfg.network == "dhcp") {
      matchConfig.Type = "ether";
      networkConfig = { DHCP = "ipv4"; IPv6AcceptRA = true; };
      address = lib.optional (cfg.ipv6 != null) cfg.ipv6;
      routes = lib.optional (cfg.ipv6 != null) { Gateway = "fe80::1"; };
    };

    # cloud-init only sets up the network. Its other steps are off, so user data written for the
    # image NixOS replaced (users, first-boot scripts) doesn't run again.
    services.cloud-init = lib.mkIf (cfg.network == "cloud-init") {
      enable = true;
      network.enable = true;
      settings = {
        datasource_list = [ "ConfigDrive" "DigitalOcean" ];
        ssh_deletekeys = false; # secrets are encrypted for the host key made at install
        cloud_init_modules = lib.mkForce [ ];
        cloud_config_modules = lib.mkForce [ ];
        cloud_final_modules = lib.mkForce [ ];
      };
    };
  };
}
