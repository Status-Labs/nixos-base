# Nightly pg_dump of chosen databases to /var/backup/postgresql (the latest and previous dump
# stay on the machine), and optionally dated copies in an S3-compatible bucket (Tigris by
# default), kept for keepDays.
{ config, lib, pkgs, ... }:
let
  cfg = config.base.backups;
in
{
  options.base.backups = {
    databases = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Postgres databases to dump nightly.";
    };
    keepDays = lib.mkOption { type = lib.types.int; default = 14; };
    s3 = {
      bucket = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Also copy dumps here, under <hostname>/. Use a bucket separate from app data.";
      };
      endpoint = lib.mkOption { type = lib.types.str; default = "https://t3.storage.dev"; };
      credentialsFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "File with AWS_ACCESS_KEY_ID=... and AWS_SECRET_ACCESS_KEY=... lines (e.g. from sops-nix).";
      };
    };
  };

  config = lib.mkIf (cfg.databases != [ ]) {
    assertions = [{
      assertion = cfg.s3.bucket == null || cfg.s3.credentialsFile != null;
      message = "base.backups.s3.credentialsFile is required when base.backups.s3.bucket is set";
    }];

    services.postgresqlBackup = {
      enable = true;
      databases = cfg.databases;
      compression = "zstd";
      startAt = "*-*-* 03:15:00";
    };

    systemd.services.backup-upload = lib.mkIf (cfg.s3.bucket != null) {
      description = "Copy database dumps off the machine";
      after = map (db: "postgresqlBackup-${db}.service") cfg.databases;
      wantedBy = map (db: "postgresqlBackup-${db}.service") cfg.databases;
      serviceConfig = {
        Type = "oneshot";
        EnvironmentFile = lib.optional (cfg.s3.credentialsFile != null) cfg.s3.credentialsFile;
        PrivateTmp = true;
        ProtectHome = true;
      };
      environment = {
        RCLONE_CONFIG_REMOTE_TYPE = "s3";
        RCLONE_CONFIG_REMOTE_PROVIDER = "Other";
        RCLONE_CONFIG_REMOTE_ENV_AUTH = "true";
        RCLONE_CONFIG_REMOTE_ENDPOINT = cfg.s3.endpoint;
        RCLONE_CONFIG_REMOTE_REGION = "auto";
      };
      script = ''
        dest="remote:${cfg.s3.bucket}/${config.networking.hostName}"
        # Dated copies, so a bad night can't overwrite the good ones.
        day=$(date -u +%F)
        ${pkgs.rclone}/bin/rclone copy /var/backup/postgresql "$dest/$day" --exclude '*.prev.*' --exclude '*.in-progress*'
        ${pkgs.rclone}/bin/rclone delete "$dest" --min-age ${toString cfg.keepDays}d
        ${pkgs.rclone}/bin/rclone rmdirs "$dest" --leave-root
      '';
    };
  };
}
