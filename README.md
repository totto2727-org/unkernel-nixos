# unkernel-nixos

Minimal **NixOS (`aarch64-linux`)** EROFS distro images with full **systemd** (PID 1) for [`unkernel`](https://github.com/pithings/unkernel) and [`unkernel-rs`](https://github.com/NJannasch/unkernel-rs).

## Variants

| Package | Fast build (`zstd,level=3`) | Contents | Size (`zstd,level=15`) | Size (`-fast`) |
| --- | --- | --- | ---: | ---: |
| `.#nixos` (`.#default`) | `.#nixos-fast` | `systemd` + default `user` (passwordless `sudo`) + `nix` + `nix-daemon` + `nixos-rebuild-ng` | ~171 MiB (171.36 MiB) | ~182 MiB (182.24 MiB) |
| `.#nixos-slim` | `.#nixos-slim-fast` | `systemd` + default `user` (passwordless `sudo`) + `nix` + `nix-daemon` (no `nixos-rebuild-ng`) | ~112 MiB (111.81 MiB) | ~120 MiB (120.25 MiB) |
| `.#nixos-minimal` | `.#nixos-minimal-fast` | Minimal `systemd` + default `user` (passwordless `sudo`) (no `nix` / `nix-daemon`) | ~82 MiB (82.33 MiB) | ~89 MiB (88.57 MiB) |

## Highlights

- **Real `nixpkgs.lib.nixosSystem` module build**: Each variant is a standard NixOS `aarch64-linux` configuration built from [`nix/unkernel-module.nix`](./nix/unkernel-module.nix) (`boot.isContainer = true` + `profiles/minimal.nix`), exposed as both `nixosConfigurations.{nixos,nixos-slim,nixos-minimal}` and `nixosModules.unkernel`.
- **Native ARM64 CI & macOS Linux-builder friendly**: Builds natively on `aarch64-linux` (including GitHub Actions `ubuntu-24.04-arm`), and can also be built from `aarch64-darwin` or `x86_64-linux` when an `aarch64-linux` builder is configured.
- **Full systemd PID 1**: Boots via `kw-init` (`/usr/lib/kw/rc`) into real NixOS stage-2 `toplevel/init` (`activate` + `systemd`) with `systemd-journald`, `dbus`, `systemd-logind`, `systemd-tmpfiles`, `systemd-sysctl`, and unkernel services (`kw-net`, `kw-welcome`, `kw-tty-login`, `kw-tty-serve`), plus socket-activated `nix-daemon` on `nixos` and `nixos-slim`.
- **Built-in `nix` CLI, daemon & `nixos-rebuild-ng`** (`nixos` / `nixos-slim`): Includes `nix` with `experimental-features = nix-command flakes`, `sandbox = true`, `trusted-users = root @wheel`, and a pre-populated `/nix/var/nix/db/db.sqlite` store database. `nixos` (`.#default`) also preinstalls `nixos-rebuild` (`nixos-rebuild-ng`) and starter `/etc/nixos/{flake.nix,configuration.nix,unkernel.nix}`.
- **Default non-root `user` + passwordless `sudo`**: Boots and executes as `user` (`uid=1000`, `gid=100`, `HOME=/home/user`, `wheel` group) across `unkernel`, `unkernel-rs exec`, and `unkernel-rs shell`, with passwordless `sudo` via NixOS `security.sudo` and `/run/wrappers`.
- **Both `unkernel` and `unkernel-rs` compatible**: Supports interactive console (`hvc0` via `kwbox tty login`), host `exec` / vsock port 1022 (`kwbox tty serve`), passwordless `sudo` for `user`, and clean `/data` shutdown hook.

## Download (GitHub Releases)

Prebuilt `zstd,level=15` EROFS images and SHA-256 checksums are published on [GitHub Releases](https://github.com/totto2727-org/unkernel-nixos/releases):

- `nixos.erofs`, `nixos.id` — Full image (`systemd` + `nix` + `nix-daemon` + `nixos-rebuild-ng`)
- `nixos-slim.erofs`, `nixos-slim.id` — Slim image (`systemd` + `nix` + `nix-daemon`)
- `nixos-minimal.erofs`, `nixos-minimal.id` — Minimal image (`systemd` only)
- `SHA256SUMS` — SHA-256 checksums for all release assets

```sh
# Download the default image and checksums (replace nixos.erofs with nixos-slim.erofs or nixos-minimal.erofs if preferred)
curl -fLO https://github.com/totto2727-org/unkernel-nixos/releases/latest/download/nixos.erofs
curl -fLO https://github.com/totto2727-org/unkernel-nixos/releases/latest/download/SHA256SUMS

# Verify checksum
grep ' nixos\.erofs$' SHA256SUMS | shasum -a 256 -c -

# Run with unkernel or unkernel-rs
unkernel-rs shell --mem 512 --distro-file ./nixos.erofs
```

## Build

```sh
# Default full image with nix + nix-daemon + nixos-rebuild-ng (zstd level 15, ~171 MiB)
nix build .#default          # alias of .#nixos

# Slim image with nix + nix-daemon, without nixos-rebuild-ng (zstd level 15, ~112 MiB)
nix build .#nixos-slim

# Minimal image without nix / nix-daemon (zstd level 15, ~82 MiB)
nix build .#nixos-minimal

# Faster builds for iteration (zstd level 3)
nix build .#nixos-fast
nix build .#nixos-slim-fast
nix build .#nixos-minimal-fast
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
# One-shot command execution over vsock (kwtty serve)
unkernel-rs exec --mem 512 --distro-file ./result/nixos.erofs -- \
  /bin/sh -lc 'ps -p 1 -o pid,comm; systemctl is-system-running; grep PRETTY_NAME /etc/os-release'

# Interactive shell
unkernel-rs shell --mem 512 --distro-file ./result/nixos.erofs
```

## Layout

- `flake.nix` — Defines `nixosModules.unkernel`, `nixosConfigurations.{nixos,nixos-slim,nixos-minimal}`, and the EROFS image packages (`nixos`, `nixos-slim`, `nixos-minimal`, plus `-fast` variants).
- `nix/unkernel-module.nix` — Shared NixOS module for unkernel (`boot.isContainer = true`, `user` + passwordless `sudo`, `kw-*` systemd services, shutdown hook, and kernel compatibility settings).
- `scripts/build-erofs.py` — Streams the staged rootfs and Nix store closure into `mkfs.erofs --tar=f -b 4096 -L kwroot`, verifies with `fsck.erofs`, and writes the `KWDISTRO` header.
