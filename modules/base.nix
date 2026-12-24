# The baseline every server gets: admin users with SSH keys only, a closed firewall,
# fail2ban, sensible Nix and journald settings, and automatic cleanup.
{ config, lib, pkgs, ... }:
let
  cfg = config.base;
in
{
  options.base = {
    admins = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = { ben = [ "ssh-ed25519 AAAA... ben@laptop" ]; };
      description = "Admin users and their SSH public keys. They get sudo without a password (there are no passwords).";
    };
    sshPublic = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Allow SSH from the internet. The tailscale module turns this off.";
    };
  };

  config = {
    assertions = [{
      assertion = cfg.admins != { } && lib.all (keys: keys != [ ]) (lib.attrValues cfg.admins);
      message = "base.admins needs at least one user with an SSH key, or nobody can log in";
    }];

    users.mutableUsers = false;
    users.users = lib.mapAttrs
      (_: keys: {
        isNormalUser = true;
        extraGroups = [ "wheel" "systemd-journal" ];
        openssh.authorizedKeys.keys = keys;
      })
      cfg.admins;
    security.sudo.wheelNeedsPassword = false;
    security.sudo.execWheelOnly = true;

    services.openssh = {
      enable = true;
      openFirewall = cfg.sshPublic;
      settings = {
        PermitRootLogin = "no";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        AllowGroups = [ "wheel" ];
        X11Forwarding = false;
        MaxAuthTries = 3;
      };
    };
    services.fail2ban = {
      enable = cfg.sshPublic;
      maxretry = 5;
      bantime-increment.enable = true;
    };

    networking.firewall = {
      enable = true;
      allowPing = true;
      logRefusedConnections = false; # keeps the journal readable on a public IP
    };

    # Deploys copy pre-built systems from an admin's machine, so admins must be trusted.
    nix.settings = {
      experimental-features = [ "nix-command" "flakes" ];
      trusted-users = [ "@wheel" ];
      auto-optimise-store = true;
    };
    nix.gc = { automatic = true; dates = "weekly"; options = "--delete-older-than 30d"; };
    boot.loader.grub.configurationLimit = lib.mkDefault 20;

    services.journald.settings.Journal = { SystemMaxUse = "1G"; MaxRetentionSec = "1month"; };
    services.timesyncd.enable = lib.mkDefault true;
    time.timeZone = lib.mkDefault "UTC";
    zramSwap.enable = true;

    # Kernel and network hardening that doesn't get in the way of normal services.
    boot.kernel.sysctl = {
      "kernel.kptr_restrict" = 2;
      "kernel.dmesg_restrict" = 1;
      "net.ipv4.conf.all.rp_filter" = 1;
      "net.ipv4.conf.all.accept_redirects" = 0;
      "net.ipv6.conf.all.accept_redirects" = 0;
      "net.ipv4.conf.all.send_redirects" = 0;
      "net.ipv4.tcp_syncookies" = 1;
    };

    environment.systemPackages = with pkgs; [ vim htop curl jq git ];
    programs.command-not-found.enable = false;
    documentation.nixos.enable = false;

    system.stateVersion = lib.mkDefault "26.11";
  };
}
