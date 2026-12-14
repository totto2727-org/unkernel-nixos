{
  description = "Minimal NixOS (aarch64-linux) EROFS images for unkernel / unkernel-rs";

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
      defaultCompress = "zstd,level=15";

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

      systemdVariantSpecs = {
        nixos = {
          withNix = true;
          withNixosRebuild = true;
        };
        nixos-systemd-slim = {
          withNix = true;
          withNixosRebuild = false;
        };
        nixos-systemd-minimal = {
          withNix = false;
          withNixosRebuild = false;
        };
      };

      kwInitVariantSpecs = {
        nixos-kw-init-slim = {
          withNix = true;
        };
        nixos-kw-init-minimal = {
          withNix = false;
        };
      };

      nixosConfigurations = lib.mapAttrs (
        variant: spec: mkNixosConfig (spec // { inherit variant; })
      ) systemdVariantSpecs;

      mkSystemdErofs = import ./nix/mk-systemd-erofs.nix {
        inherit
          nixpkgs
          guestSystem
          nixpkgsRev
          nixpkgsRevShort
          nixosConfigurations
          ;
      };

      mkKwInitErofs = import ./nix/mk-kw-init-erofs.nix {
        inherit
          nixpkgs
          guestSystem
          nixpkgsRevShort
          ;
      };
    in
    {
      nixosModules.unkernel = ./nix/unkernel-module.nix;
      inherit nixosConfigurations;

      packages = forAllSystems (
        hostSystem:
        let
          systemdPackages = lib.mapAttrs (
            variant: spec:
            mkSystemdErofs {
              inherit hostSystem variant;
              inherit (spec) withNixosRebuild;
              compress = defaultCompress;
            }
          ) systemdVariantSpecs;

          kwInitPackages = lib.mapAttrs (
            variant: spec:
            mkKwInitErofs {
              inherit hostSystem variant;
              inherit (spec) withNix;
              compress = defaultCompress;
            }
          ) kwInitVariantSpecs;

          allVariants = systemdPackages // kwInitPackages;
        in
        allVariants
        // {
          default = allVariants.nixos;
        }
      );
    };
}
