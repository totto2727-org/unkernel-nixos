# unkernel-nixos

Minimal `aarch64-linux` NixOS EROFS distro images for `unkernel` and `unkernel-rs`. Consumer download and usage instructions belong in [README.md](./README.md).

## Variants policy

Maintain five `zstd,level=15` EROFS image packages in `flake.nix`, all with a passwordless-sudo `user` (`uid=1000`, `gid=100`):

- **`systemd` variants** (`nixos`/`default`, `nixos-systemd-slim`, `nixos-systemd-minimal`): built via `nix/unkernel-module.nix` and `nix/mk-systemd-erofs.nix` (`boot.isContainer = true`).
- **`kw-init` variants** (`nixos-kw-init-slim`, `nixos-kw-init-minimal`): built via `nix/mk-kw-init-erofs.nix`; omit `systemd` and background daemons so `RamSnapshot` (`wasm_snapshot_point`) stays compatible.

## Build and verification

Run from the repository root (`aarch64-linux` native or configured remote builder):

- `python3 -m py_compile scripts/build-erofs.py` — syntax-check the EROFS image builder script.
- `nix flake check --no-build` — evaluate all flake outputs and modules.
- `nix build .#<variant>` — build a specific variant (`nixos`, `nixos-systemd-slim`, `nixos-systemd-minimal`, `nixos-kw-init-slim`, `nixos-kw-init-minimal`), producing `./result/nixos.erofs` and `./result/nixos.id`.
