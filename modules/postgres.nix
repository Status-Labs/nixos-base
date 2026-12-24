# Postgres for services on the same machine: Unix socket only (no TCP, nothing to firewall)
# and peer authentication by system user. The major version follows system.stateVersion, so
# it only changes when you change that deliberately (which needs a data migration).
{ lib, ... }:
{
  services.postgresql = {
    enable = true;
    enableTCPIP = false;
    authentication = lib.mkForce ''
      local all all peer
    '';
    settings = {
      shared_buffers = lib.mkDefault "256MB";
      log_min_duration_statement = lib.mkDefault 500; # log queries slower than 500 ms
      log_connections = false;
    };
  };
}
