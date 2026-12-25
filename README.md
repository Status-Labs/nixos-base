# nixos-base

A hardened NixOS base for VPSs, shared by any project. It has nothing project-specific. Each
project keeps its own servers in a `deploy/` folder and uses this repo as a flake input.

## What every server gets (`nixosModules.base`, `nixosModules.vps`)
- **Access:** admin users with SSH keys only. No passwords, no root login, and only the `wheel` group may SSH in. Admins get sudo without a password.
- **Firewall:** on, with nothing open but SSH. fail2ban guards SSH while it's public.
- **Hardening:** kernel and network sysctl hardening.
- **Housekeeping:** journald capped at 1 GB or 1 month, weekly Nix garbage collection (keeps 30 days), zram swap, UTC time.
- **Hardware and boot:**
  - Cloud VM drivers.
  - One disk laid out by disko: GPT with BIOS and UEFI boot partitions and an ext4 root.
  - GRUB that boots either way.
  - systemd-networkd with DHCP and optional static IPv6. **On DigitalOcean set `base.vps.network = "cloud-init"`**: it has no DHCP, so the server would be unreachable after the install.

## Opt-in building blocks
| Module | What it does |
| --- | --- |
| `caddy` | HTTPS with automatic certificates, HTTP/3, security headers on every site, ports 80/443 open |
| `postgres` | Local Postgres on a Unix socket only, peer authentication; major version follows `system.stateVersion` |
| `backups` | Nightly `pg_dump` (zstd) of `base.backups.databases`, plus dated copies in an S3/Tigris bucket kept `keepDays` |
| `tailscale` | Joins your tailnet; SSH only over Tailscale (port 22 closed to the internet) |
| `apps` | Containerized apps (`base.apps.<name>`): podman containers run by systemd, bound to 127.0.0.1, each served on its domain through Caddy, which holds requests while an app restarts. Optional migrate run before each start; read-only, no capabilities by default. See the comment at the top of `modules/apps.nix` |

## Using it in a project
```sh
nix flake init -t github:Status-Labs/nixos-base#project   # adds deploy/
```
Wire `deploy/` into your `flake.nix` (see the comment at the top of `deploy/default.nix`), list
admins in `deploy/admins.nix`, and describe each server in `deploy/hosts/<name>.nix`. Then use
`fleet` from `nix develop`:

| Command | What it does |
| --- | --- |
| `fleet init-admin` | Creates your age key, if you don't have one, and adds you as a secrets admin |
| `fleet edit <host>` | Edits a host's secrets, which are encrypted in git with sops |
| `fleet install <host> [ip]` | **Wipes** a fresh VPS (any provider, any Linux image) and installs NixOS with nixos-anywhere. For a `convoy:` host it creates the VM with Convoy first. It first creates the server's SSH host key, so secrets can be encrypted for it before first boot |
| `fleet deploy <host>` | Builds locally, copies, activates, and rolls back automatically if the server stops answering (deploy-rs) |
| `fleet rekey` | After adding or removing an admin or host key, regenerates `.sops.yaml` and re-encrypts |
| `fleet ssh <host>` | Opens a shell on the host |

## Creating servers with Convoy
A host's address can be `convoy:<vm name>` instead of an IP. [Convoy](https://github.com/Status-Labs/convoy)
then owns the cloud side: creating the VM, its project, cost and metrics, and deleting it.
- `fleet install <host>` (with no IP) runs `convoy create --server --nixos .#<host>`. It uses
  `base.vps.convoy` (`project`, `provider`, `size`, `region`) and the first admin as the login user.
- `fleet deploy` and `fleet ssh` look up the VM's current IP with `convoy list --json`.
- Set `CONVOY` to run a Convoy checkout instead of the installed one, e.g.
  `CONVOY="pnpm --silent --dir $HOME/src/convoy cli"` (`~` doesn't work there). A checkout reads its settings from its own `.env`.

## Secrets
- **Where they live:** encrypted in git under `deploy/secrets/<host>.yaml`. Each host's file is readable only by the admins in `deploy/keys/admins/` and by that host's own key in `deploy/keys/hosts/`.
- **Track them in git** (`git add deploy .sops.yaml`) before `fleet install` or `fleet deploy`. Nix ignores untracked files, so the server would be built without its secrets.
- **On the server:** sops-nix decrypts them at boot into `/run/secrets`, in memory, using the host's SSH key. They never enter the Nix store.
- **Your age key** is at `~/.config/sops/age/keys.txt`. Back it up. Without it, or another admin, the secrets can't be recovered.

## Keeping servers patched
- `nix flake update` in this repo, then in each project `nix flake update nixos-base nixpkgs`, then `fleet deploy <host>`.
- Kernel updates apply after a reboot (`sudo reboot`). The previous system stays in the boot menu.
- `vulnix --system` on a server lists known CVEs in what's installed.

## Postgres major upgrades
The version is tied to `system.stateVersion`, so it never changes by surprise. To upgrade, follow the
NixOS manual's "Upgrading" steps for PostgreSQL (dump and restore, or `pg_upgrade`), then set
`services.postgresql.package` to the new version.

## Checks
`nix flake check` builds an example host with every module, so a broken module can't merge, and
boots a VM with a container app (`tests/apps.nix`).

## License
[MIT](LICENSE)
