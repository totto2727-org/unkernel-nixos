{
  description = "Minimal NixOS (aarch64-linux, full systemd) EROFS image for unkernel / unkernel-rs";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/e713fda5ec9fad59317d86214b1ee646a11896ea";
  };

  outputs =
    { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      guestSystem = "aarch64-linux";
      hostSystems = [
        "aarch64-linux"
        "x86_64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = lib.genAttrs hostSystems;

      nixpkgsRev = nixpkgs.rev or "e713fda5ec9fad59317d86214b1ee646a11896ea";
      nixpkgsRevShort = builtins.substring 0 12 (nixpkgs.shortRev or nixpkgsRev);

      mkNixosConfig =
        {
          variant,
          withNix,
          withNixosRebuild,
        }:
        assert !withNixosRebuild || withNix;
        lib.nixosSystem {
          system = guestSystem;
          modules = [
            ./nix/unkernel-module.nix
            {
              nix.enable = withNix;
              system = {
                disableInstallerTools = true;
                tools = {
                  nixos-rebuild.enable = withNixosRebuild;
                  nixos-version.enable = withNixosRebuild;
                };
                nixos = {
                  variantName = "unkernel-${variant}";
                  variant_id = "unkernel-${variant}";
                };
              };
            }
          ];
        };

      variantSpecs = {
        nixos = {
          withNix = true;
          withNixosRebuild = true;
        };
        nixos-slim = {
          withNix = true;
          withNixosRebuild = false;
        };
        nixos-minimal = {
          withNix = false;
          withNixosRebuild = false;
        };
      };

      nixosConfigurations = lib.mapAttrs (
        variant: spec: mkNixosConfig (spec // { inherit variant; })
      ) variantSpecs;

      mkErofs =
        {
          hostSystem,
          variant,
          compress ? "zstd,level=15",
        }:
        let
          pkgsHost = nixpkgs.legacyPackages.${hostSystem};
          pkgsGuest = nixpkgs.legacyPackages.${guestSystem};
          nixosCfg = nixosConfigurations.${variant};
          toplevel = nixosCfg.config.system.build.toplevel;
          withNix = nixosCfg.config.nix.enable;
          withNixosRebuild = variantSpecs.${variant}.withNixosRebuild;
          imageId = "${variant}-${lib.trivial.release}-${nixpkgsRevShort}";

          kwInit = pkgsHost.writeText "kw-init" ''
            #!${pkgsGuest.bashInteractive}/bin/bash
            export PATH=${pkgsGuest.coreutils}/bin:/usr/local/sbin:/usr/local/bin:/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin
            if [ "$$" != 1 ]; then
              echo "kw-init: must be PID 1" >&2
              exit 1
            fi

            if [ -x /usr/lib/kw/rc ]; then
              /usr/lib/kw/rc
            fi

            if [ ! -s /etc/machine-id ]; then
              read -r uuid < /proc/sys/kernel/random/uuid
              printf '%s\n' "''${uuid//-/}" > /etc/machine-id
            fi

            if [ -x /nix/var/nix/profiles/system/init ]; then
              exec /nix/var/nix/profiles/system/init "$@"
            fi
            exec "${toplevel}/init" "$@"
          '';

          starterFlakeNix = pkgsHost.writeText "etc-nixos-flake.nix" ''
            {
              inputs.nixpkgs.url = "github:NixOS/nixpkgs/${nixpkgsRev}";

              outputs = { self, nixpkgs }: {
                nixosConfigurations.nixos = nixpkgs.lib.nixosSystem {
                  system = "${guestSystem}";
                  modules = [ ./configuration.nix ];
                };
              };
            }
          '';

          starterConfigurationNix = pkgsHost.writeText "etc-nixos-configuration.nix" ''
            { pkgs, ... }:
            {
              imports = [ ./unkernel.nix ];

              # Add packages or system configuration below, then run:
              #   sudo nixos-rebuild switch --no-reexec --flake /etc/nixos#nixos
              # environment.systemPackages = with pkgs; [ vim git ];
            }
          '';

          closure = pkgsHost.closureInfo {
            rootPaths = [
              toplevel
              kwInit
            ];
          };
        in
        pkgsHost.runCommand "unkernel-${variant}-erofs"
          {
            nativeBuildInputs = [
              pkgsHost.python3
              pkgsHost.erofs-utils
            ]
            ++ lib.optionals withNix [
              pkgsHost.nix.out
              pkgsHost.sqlite.bin
            ];
          }
          ''
            set -euo pipefail
            stage="$TMPDIR/stage"
            mkdir -p \
              "$stage/bin" \
              "$stage/sbin" \
              "$stage/usr/bin" \
              "$stage/usr/lib" \
              "$stage/usr/local/sbin" \
              "$stage/etc" \
              "$stage/dev" \
              "$stage/proc" \
              "$stage/sys" \
              "$stage/run" \
              "$stage/tmp" \
              "$stage/data" \
              "$stage/mnt" \
              "$stage/root" \
              "$stage/home/user" \
              "$stage/var/empty" \
              "$stage/var/tmp" \
              "$stage/nix/var/nix/profiles"

            # System profile link + NixOS marker
            ln -s "${toplevel}" "$stage/nix/var/nix/profiles/system"
            touch "$stage/etc/NIXOS"

            # unkernel distro markers & early FHS shims (before stage-2 activate runs)
            printf '%s\n' "nixos" > "$stage/usr/lib/kw-distro"
            printf '%s\n' "${imageId}" > "$stage/usr/lib/kw-image"
            ln -s "${pkgsGuest.bashInteractive}/bin/sh" "$stage/bin/sh"
            ln -s "${pkgsGuest.coreutils}/bin/env" "$stage/usr/bin/env"

            # PID 1 entrypoint (/usr/local/sbin/kw-init -> toplevel/init)
            cp "${kwInit}" "$stage/usr/local/sbin/kw-init"
            chmod 0755 "$stage/usr/local/sbin/kw-init"
            ln -s "/usr/local/sbin/kw-init" "$stage/sbin/init"

            ${lib.optionalString withNix ''
              mkdir -p \
                "$stage/nix/var/nix/builds" \
                "$stage/nix/var/nix/daemon-socket" \
                "$stage/nix/var/nix/db" \
                "$stage/nix/var/nix/gcroots/per-user/root" \
                "$stage/nix/var/nix/gcroots/per-user/user" \
                "$stage/nix/var/nix/profiles/per-user/root" \
                "$stage/nix/var/nix/profiles/per-user/user" \
                "$stage/nix/var/nix/temproots" \
                "$stage/nix/var/nix/userpool"

              # Pre-populate Nix SQLite store DB from closureInfo registration
              nix_state="$TMPDIR/nix-state"
              mkdir -p "$nix_state/db" "$TMPDIR/empty-nix-conf"
              NIX_CONF_DIR="$TMPDIR/empty-nix-conf" NIX_STATE_DIR="$nix_state" NIX_DB_DIR="$nix_state/db" \
                nix-store --load-db < "${closure}/registration"
              sqlite3 "$nix_state/db/db.sqlite" "PRAGMA wal_checkpoint(TRUNCATE); PRAGMA journal_mode=DELETE;" >/dev/null
              cp "$nix_state/db/db.sqlite" "$stage/nix/var/nix/db/db.sqlite"
              cp "$nix_state/db/schema" "$stage/nix/var/nix/db/schema"
              chmod 0644 "$stage/nix/var/nix/db/db.sqlite" "$stage/nix/var/nix/db/schema"
            ''}

            ${lib.optionalString withNixosRebuild ''
              mkdir -p "$stage/etc/nixos"
              cp "${starterFlakeNix}" "$stage/etc/nixos/flake.nix"
              cp "${starterConfigurationNix}" "$stage/etc/nixos/configuration.nix"
              cp "${./nix/unkernel-module.nix}" "$stage/etc/nixos/unkernel.nix"
            ''}

            mkdir -p "$out"
            printf '%s\n' "${imageId}" > "$out/nixos.id"

            extra_args=()
            ${lib.optionalString withNix ''
              extra_args+=(
                --owner nix/var/nix/gcroots/per-user/user=1000:100
                --owner nix/var/nix/profiles/per-user/user=1000:100
              )
            ''}

            python3 "${./scripts/build-erofs.py}" \
              --stage "$stage" \
              --store-paths "${closure}/store-paths" \
              --output "$out/nixos.erofs" \
              --mkfs-erofs "${pkgsHost.erofs-utils}/bin/mkfs.erofs" \
              --fsck-erofs "${pkgsHost.erofs-utils}/bin/fsck.erofs" \
              --distro nixos \
              --image-id "${imageId}" \
              --compress "${compress}" \
              --store-gid ${if withNix then "30000" else "0"} \
              --mode tmp=1777 \
              --mode var/tmp=1777 \
              --mode root=0700 \
              --mode var/empty=0555 \
              --owner home/user=1000:100 \
              "''${extra_args[@]}"
          '';
    in
    {
      nixosModules.unkernel = ./nix/unkernel-module.nix;
      inherit nixosConfigurations;

      packages = forAllSystems (
        hostSystem:
        let
          allVariants = lib.concatMapAttrs (variant: _: {
            ${variant} = mkErofs {
              inherit hostSystem variant;
              compress = "zstd,level=15";
            };
            "${variant}-fast" = mkErofs {
              inherit hostSystem variant;
              compress = "zstd,level=3";
            };
          }) variantSpecs;
        in
        allVariants
        // {
          default = allVariants.nixos;
        }
      );
    };
}
