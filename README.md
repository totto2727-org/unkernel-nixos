# unkernel-nixos

Minimal **NixOS (`aarch64-linux`)** EROFS distro images for [`unkernel`](https://github.com/pithings/unkernel) and [`unkernel-rs`](https://github.com/NJannasch/unkernel-rs), offering both full **systemd** variants and lightweight **`kw-init`** (`RamSnapshot`-compatible) variants.

## Variants

| Package | PID 1 | `nix` | `nixos-rebuild` | `RamSnapshot` | Use case |
| --- | --- | --- | --- | --- | --- |
| `.#nixos` (`.#default`) | `systemd` | Yes (`nix-daemon`) | Yes | — | Full NixOS VM with `systemd`, `nix`, and `sudo nixos-rebuild switch` |
| `.#nixos-systemd-slim` | `systemd` | Yes (`nix-daemon`) | No | — | `systemd` + `nix` without `nixos-rebuild-ng` |
| `.#nixos-systemd-minimal` | `systemd` | No | No | — | Minimal `systemd` NixOS without `nix` |
| `.#nixos-kw-init-slim` | `kw-init` | Yes (single-user) | No | Supported | Lightweight `kw-init` with `nix` (`nix-command flakes`) and `RamSnapshot` support |
| `.#nixos-kw-init-minimal` | `kw-init` | No | No | Supported | Ultra-lightweight `kw-init` without `nix` (ideal for Caseyard / fast `RamSnapshot` sandboxes) |

All variants are compressed with `zstd,level=15` and include a default non-root `user` (`uid=1000`, `gid=100`, `HOME=/home/user`) with passwordless `sudo`.

## Highlights

- **Full `systemd` variants (`nixos`, `nixos-systemd-slim`, `nixos-systemd-minimal`)**: Standard NixOS `aarch64-linux` configurations built via `nixpkgs.lib.nixosSystem` and [`nix/unkernel-module.nix`](./nix/unkernel-module.nix) (`boot.isContainer = true` + `profiles/minimal.nix`), exposed as `nixosConfigurations.{nixos,nixos-systemd-slim,nixos-systemd-minimal}` and `nixosModules.unkernel`. Boots into real NixOS stage-2 (`systemd-journald`, `dbus`, `systemd-logind`, `systemd-tmpfiles`, `systemd-sysctl`, unkernel `kw-*` services, and socket-activated `nix-daemon` where enabled).
- **Lightweight `kw-init` variants (`nixos-kw-init-slim`, `nixos-kw-init-minimal`)**: Omit `systemd` and boot directly via `kw-init` into `/usr/bin/kwbox tty serve`, keeping the guest compatible with `unkernel-rs` cooperative `wasm_snapshot_point` (`RamSnapshot`). Includes essential POSIX/Caseyard utilities (`bash`, `coreutils` including `test` and `readlink`, `util-linux`, `procps`, `shadow`, setuid `sudo`, `linux-pam`, `glibc`, `gnugrep`, `gnused`, `gawk`, `findutils`, `diffutils`, `which`, `gzip`, `gnutar`, `tzdata`, `iana-etc`, `cacert`).
- **Built-in `nix` CLI & pre-populated store DB**:
  - `nixos` and `nixos-systemd-slim` provide `nix` (`nix-command flakes`, `sandbox = true`, `trusted-users = root @wheel`) with socket-activated `nix-daemon`. `nixos` also includes `nixos-rebuild-ng` and starter `/etc/nixos/{flake.nix,configuration.nix,unkernel.nix}`.
  - `nixos-kw-init-slim` provides single-user `nix` (`nix-command flakes`, `ssl-cert-file = /etc/ssl/certs/ca-bundle.crt`, `sandbox = fallback`, pre-populated `/nix/var/nix/db/db.sqlite`) writable by `user` and `root` without running a background daemon, so `RamSnapshot` is never blocked.
- **Native ARM64 CI & macOS Linux-builder friendly**: Builds natively on `aarch64-linux` (including GitHub Actions `ubuntu-24.04-arm`), and can also be built from `aarch64-darwin` or `x86_64-linux` when an `aarch64-linux` builder is configured.

## Download (GitHub Releases)

Prebuilt `zstd,level=15` EROFS images and SHA-256 checksums are published on [GitHub Releases](https://github.com/totto2727-org/unkernel-nixos/releases):

- `nixos.erofs`, `nixos.id` — Full image (`systemd` + `nix` + `nix-daemon` + `nixos-rebuild-ng`)
- `nixos-systemd-slim.erofs`, `nixos-systemd-slim.id` — Slim `systemd` image (`systemd` + `nix` + `nix-daemon`)
- `nixos-systemd-minimal.erofs`, `nixos-systemd-minimal.id` — Minimal `systemd` image (`systemd` only)
- `nixos-kw-init-slim.erofs`, `nixos-kw-init-slim.id` — Lightweight `kw-init` image with `nix` (`RamSnapshot` compatible)
- `nixos-kw-init-minimal.erofs`, `nixos-kw-init-minimal.id` — Ultra-lightweight `kw-init` image without `nix` (`RamSnapshot` / Caseyard compatible)
- `SHA256SUMS` — SHA-256 checksums for all release assets

```sh
# Download an image and checksums (substitute any variant name above)
curl -fLO https://github.com/totto2727-org/unkernel-nixos/releases/latest/download/nixos.erofs
curl -fLO https://github.com/totto2727-org/unkernel-nixos/releases/latest/download/SHA256SUMS

# Verify checksum
grep ' nixos\.erofs$' SHA256SUMS | shasum -a 256 -c -

# Run with unkernel-rs
unkernel-rs shell --mem 512 --distro-file ./nixos.erofs
```

## Build

```sh
# systemd variants
nix build .#default                # alias of .#nixos (systemd + nix + nixos-rebuild-ng)
nix build .#nixos-systemd-slim     # systemd + nix
nix build .#nixos-systemd-minimal  # systemd only

# kw-init (RamSnapshot-compatible) variants
nix build .#nixos-kw-init-slim     # kw-init + nix
nix build .#nixos-kw-init-minimal  # kw-init only (Caseyard compatible)
```

Artifacts are produced at `./result/nixos.erofs` and `./result/nixos.id`.

## Running `sudo nixos-rebuild switch` inside the guest

Inside the `unkernel-rs` guest (which is native `aarch64-linux`), `sudo nixos-rebuild switch` works out of the box on `.#nixos` (`.#default`) using the bundled `/etc/nixos/{flake.nix,configuration.nix,unkernel.nix}` (requires `--mem 2048 --disk <path> --net`):

```sh
unkernel-rs exec --mem 2048 --cpus 2 --net --disk ./nixos-data.img \
  --distro-file ./result/nixos.erofs -- \
  sudo nixos-rebuild switch --no-reexec --flake /etc/nixos#nixos
```

## Run

### With `unkernel` (Node/CLI)

```sh
npx --yes unkernel --distro ./result/nixos.erofs --mem 512
```

### With `unkernel-rs` (Rust/Wasmtime)

```sh
# One-shot command execution over vsock (kwbox tty serve)
unkernel-rs exec --mem 512 --distro-file ./result/nixos.erofs -- \
  /bin/sh -lc 'ps -p 1 -o pid,comm; grep PRETTY_NAME /etc/os-release'

# Interactive shell
unkernel-rs shell --mem 512 --distro-file ./result/nixos.erofs
```

## Layout

- `flake.nix` — Defines `nixosModules.unkernel`, `nixosConfigurations.{nixos,nixos-systemd-slim,nixos-systemd-minimal}`, and the 5 EROFS image packages (`nixos`, `nixos-systemd-slim`, `nixos-systemd-minimal`, `nixos-kw-init-slim`, `nixos-kw-init-minimal`, plus `default`).
- `nix/unkernel-module.nix` — Shared NixOS module for `systemd` variants (`boot.isContainer = true`, `user` + passwordless `sudo`, `kw-*` systemd services, shutdown hook, and kernel compatibility settings).
- `nix/mk-systemd-erofs.nix` — EROFS builder for the `systemd` variants (`nixos`, `nixos-systemd-slim`, `nixos-systemd-minimal`).
- `nix/mk-kw-init-erofs.nix` — EROFS builder for the lightweight `kw-init` / `RamSnapshot` variants (`nixos-kw-init-slim`, `nixos-kw-init-minimal`).
- `scripts/build-erofs.py` — Streams the staged rootfs and Nix store closure into `mkfs.erofs --tar=f -b 4096 -L kwroot`, verifies with `fsck.erofs`, and writes the `KWDISTRO` header.
