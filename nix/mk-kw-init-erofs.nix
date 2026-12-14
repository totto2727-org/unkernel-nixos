{
  nixpkgs,
  guestSystem,
  nixpkgsRevShort,
}:
{
  hostSystem,
  variant,
  withNix,
  compress ? "zstd,level=15",
  extraPackages ? [ ],
}:
let
  lib = nixpkgs.lib;
  pkgsHost = nixpkgs.legacyPackages.${hostSystem};
  pkgsGuest = nixpkgs.legacyPackages.${guestSystem};

  nixosRelease = lib.trivial.release;
  nixosCodeName = lib.trivial.codeName;
  imageId = "${variant}-${nixosRelease}-${nixpkgsRevShort}";

  bash = pkgsGuest.bashInteractive.out;
  coreutils = pkgsGuest.coreutils.out;
  utilLinux = pkgsGuest.util-linux.bin;
  utilLinuxLogin = pkgsGuest.util-linux.login;
  utilLinuxMount = pkgsGuest.util-linux.mount;
  procps = pkgsGuest.procps.out;
  shadow = pkgsGuest.shadow.out;
  sudo = pkgsGuest.sudo.out;
  linuxPam = pkgsGuest.linux-pam.out;
  glibcBin = pkgsGuest.glibc.bin;
  gnugrep = pkgsGuest.gnugrep.out;
  gnused = pkgsGuest.gnused.out;
  gawk = pkgsGuest.gawk.out;
  findutils = pkgsGuest.findutils.out;
  diffutils = pkgsGuest.diffutils.out;
  which = pkgsGuest.which.out;
  gzip = pkgsGuest.gzip.out;
  gnutar = pkgsGuest.gnutar.out;
  tzdata = pkgsGuest.tzdata.out;
  ianaEtc = pkgsGuest.iana-etc.out;
  cacert = pkgsGuest.cacert.out;

  guestPackages = [
    bash
    coreutils
    utilLinux
    utilLinuxLogin
    utilLinuxMount
    procps
    shadow
    sudo
    glibcBin
    gnugrep
    gnused
    gawk
    findutils
    diffutils
    which
    gzip
    gnutar
    tzdata
    ianaEtc
    cacert
  ]
  ++ lib.optionals withNix [
    pkgsGuest.nix.out
  ]
  ++ extraPackages;

  nixosSystemProfile = pkgsHost.runCommand "unkernel-${variant}-system-profile" { } ''
    mkdir -p $out/sw/bin $out/sw/sbin $out/sw/lib $out/sw/share

    for pkg in ${lib.concatMapStringsSep " " (p: "${p}") guestPackages}; do
      for sub in bin sbin; do
        if [ -d "$pkg/$sub" ]; then
          for item in "$pkg/$sub"/*; do
            [ -e "$item" ] || [ -L "$item" ] || continue
            base="$(basename "$item")"
            if [ ! -e "$out/sw/$sub/$base" ] && [ ! -L "$out/sw/$sub/$base" ]; then
              ln -s "$item" "$out/sw/$sub/$base"
            fi
          done
        fi
      done
    done

    for item in "$out/sw/sbin"/*; do
      [ -e "$item" ] || [ -L "$item" ] || continue
      base="$(basename "$item")"
      if [ ! -e "$out/sw/bin/$base" ] && [ ! -L "$out/sw/bin/$base" ]; then
        ln -s "$item" "$out/sw/bin/$base"
      fi
    done

    if [ ! -e "$out/sw/bin/nologin" ]; then
      ln -s "${utilLinux}/bin/nologin" "$out/sw/bin/nologin"
    fi
  '';

  closure = pkgsHost.closureInfo {
    rootPaths = guestPackages ++ [
      linuxPam
      nixosSystemProfile
    ];
  };

  # Lightweight PID 1 compatible with unkernel-rs cooperative wasm_snapshot_point (RamSnapshot).
  kwInit = pkgsHost.writeText "kw-init" ''
    #!${bash}/bin/bash
    export PATH=/usr/local/sbin:/usr/local/bin:/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin
    export NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt
    export SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt
    export TZDIR=/etc/zoneinfo
    ${lib.optionalString withNix ''
      export NIX_PROFILES="/nix/var/nix/profiles/default /run/current-system/sw"
    ''}

    if [ "$$" != 1 ]; then
      echo "kw-init: must be PID 1" >&2
      exit 1
    fi

    if [ -x /usr/lib/kw/rc ]; then
      /usr/lib/kw/rc
    fi

    if [ -d /sys/class/net/eth0 ] && [ -x /usr/lib/kw/net ]; then
      /usr/lib/kw/net || true
    fi

    ${coreutils}/bin/ln -sfn /nix/var/nix/profiles/system /run/current-system
    ${coreutils}/bin/mkdir -p /run /tmp /var/tmp /home/user
    ${coreutils}/bin/chmod 1777 /tmp /var/tmp
    ${coreutils}/bin/chown 1000:100 /home/user

    if [ ! -s /etc/machine-id ]; then
      read -r uuid < /proc/sys/kernel/random/uuid
      printf '%s\n' "''${uuid//-/}" > /etc/machine-id
    fi

    exec /usr/bin/kwbox tty serve
  '';

  osRelease = pkgsHost.writeText "os-release" ''
    ID=nixos
    NAME=NixOS
    PRETTY_NAME="NixOS ${nixosRelease} (${nixosCodeName})"
    VARIANT="unkernel-${variant}"
    VARIANT_ID="unkernel-${variant}"
    VERSION="${nixosRelease} (${nixosCodeName})"
    VERSION_CODENAME="${lib.toLower nixosCodeName}"
    VERSION_ID="${nixosRelease}"
  '';

  passwdFile = pkgsHost.writeText "passwd" ''
    root:x:0:0:System administrator:/root:/run/current-system/sw/bin/bash
    user:x:1000:100:User:/home/user:/run/current-system/sw/bin/bash
    nobody:x:65534:65534:Unprivileged account:/var/empty:/run/current-system/sw/bin/nologin
  '';

  groupFile = pkgsHost.writeText "group" ''
    root:x:0:
    wheel:x:1:user
    tty:x:5:
    users:x:100:user
    nogroup:x:65534:
  '';

  shadowFile = pkgsHost.writeText "shadow" ''
    root:!:19000:0:99999:7:::
    user:!:19000:0:99999:7:::
    nobody:!:19000:0:99999:7:::
  '';

  nsswitchConf = pkgsHost.writeText "nsswitch.conf" ''
    passwd:    files
    group:     files
    shadow:    files
    hosts:     files dns
    networks:  files
    ethers:    files
    services:  files
    protocols: files
    rpc:       files
  '';

  sudoersFile = pkgsHost.writeText "sudoers" ''
    Defaults env_reset
    Defaults env_keep += "NIX_SSL_CERT_FILE SSL_CERT_FILE NIX_PATH NIX_PROFILES"
    Defaults secure_path="/usr/local/sbin:/usr/local/bin:/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin"
    root ALL=(ALL:ALL) ALL
    %wheel ALL=(ALL:ALL) NOPASSWD: ALL
    user ALL=(ALL:ALL) NOPASSWD: ALL
  '';

  pamCommon = pkgsHost.writeText "pam-common" ''
    auth     sufficient ${linuxPam}/lib/security/pam_permit.so
    account  sufficient ${linuxPam}/lib/security/pam_permit.so
    password sufficient ${linuxPam}/lib/security/pam_permit.so
    session  required   ${linuxPam}/lib/security/pam_env.so
    session  sufficient ${linuxPam}/lib/security/pam_permit.so
  '';

  profileFile = pkgsHost.writeText "etc-profile" ''
    export PATH="/usr/local/sbin:/usr/local/bin:/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin"
    export NIX_SSL_CERT_FILE="/etc/ssl/certs/ca-bundle.crt"
    export SSL_CERT_FILE="/etc/ssl/certs/ca-bundle.crt"
    export TZDIR="/etc/zoneinfo"
    ${lib.optionalString withNix ''
      export NIX_PROFILES="/nix/var/nix/profiles/default /run/current-system/sw"
    ''}
  '';

  hostsFile = pkgsHost.writeText "hosts" ''
    127.0.0.1 localhost nixos unkernel
  '';

  shellsFile = pkgsHost.writeText "shells" ''
    /bin/sh
    /run/current-system/sw/bin/sh
    /run/current-system/sw/bin/bash
  '';

  nixConf = pkgsHost.writeText "nix.conf" ''
    experimental-features = nix-command flakes
    ssl-cert-file = /etc/ssl/certs/ca-bundle.crt
    sandbox = fallback
    auto-optimise-store = false
    build-users-group =
  '';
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
      "$stage/usr/sbin" \
      "$stage/usr/local/bin" \
      "$stage/usr/local/sbin" \
      "$stage/usr/lib" \
      "$stage/etc/pam.d" \
      "$stage/etc/ssl/certs" \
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

    ln -s "${nixosSystemProfile}" "$stage/nix/var/nix/profiles/system"

    printf '%s\n' "nixos" > "$stage/usr/lib/kw-distro"
    printf '%s\n' "${imageId}" > "$stage/usr/lib/kw-image"

    ln -s "${bash}/bin/sh" "$stage/bin/sh"
    ln -s "${bash}/bin/bash" "$stage/bin/bash"
    ln -s "${coreutils}/bin/env" "$stage/usr/bin/env"

    for item in "${nixosSystemProfile}"/sw/bin/*; do
      [ -e "$item" ] || [ -L "$item" ] || continue
      base="$(basename "$item")"
      if [ "$base" = "sudo" ] || [ "$base" = "kwbox" ]; then
        continue
      fi
      if [ ! -e "$stage/usr/bin/$base" ] && [ ! -L "$stage/usr/bin/$base" ]; then
        ln -s "/run/current-system/sw/bin/$base" "$stage/usr/bin/$base"
      fi
    done

    cp "${sudo}/bin/sudo" "$stage/usr/local/bin/sudo"

    cp "${kwInit}" "$stage/usr/local/sbin/kw-init"
    chmod 0755 "$stage/usr/local/sbin/kw-init"
    ln -s "/usr/local/sbin/kw-init" "$stage/sbin/init"

    touch "$stage/etc/NIXOS"
    cp "${osRelease}" "$stage/etc/os-release"
    ln -s /etc/os-release "$stage/usr/lib/os-release"
    printf '%s\n' "nixos" > "$stage/etc/hostname"
    cp "${hostsFile}" "$stage/etc/hosts"
    cp "${passwdFile}" "$stage/etc/passwd"
    cp "${groupFile}" "$stage/etc/group"
    cp "${shadowFile}" "$stage/etc/shadow"
    cp "${nsswitchConf}" "$stage/etc/nsswitch.conf"
    cp "${sudoersFile}" "$stage/etc/sudoers"
    cp "${profileFile}" "$stage/etc/profile"
    cp "${shellsFile}" "$stage/etc/shells"
    : > "$stage/etc/fstab"
    ln -s /proc/self/mounts "$stage/etc/mtab"
    ln -s "${ianaEtc}/etc/protocols" "$stage/etc/protocols"
    ln -s "${ianaEtc}/etc/services" "$stage/etc/services"
    ln -s "${tzdata}/share/zoneinfo" "$stage/etc/zoneinfo"
    ln -s "${tzdata}/share/zoneinfo/UTC" "$stage/etc/localtime"
    ln -s "${cacert}/etc/ssl/certs/ca-bundle.crt" "$stage/etc/ssl/certs/ca-bundle.crt"
    ln -s "${cacert}/etc/ssl/certs/ca-bundle.crt" "$stage/etc/ssl/certs/ca-certificates.crt"

    for svc in other system-auth sudo login su; do
      cp "${pamCommon}" "$stage/etc/pam.d/$svc"
    done

    ${lib.optionalString withNix ''
      mkdir -p \
        "$stage/etc/nix" \
        "$stage/nix/var/nix/builds" \
        "$stage/nix/var/nix/db" \
        "$stage/nix/var/nix/gcroots/per-user/root" \
        "$stage/nix/var/nix/gcroots/per-user/user" \
        "$stage/nix/var/nix/profiles/per-user/root" \
        "$stage/nix/var/nix/profiles/per-user/user" \
        "$stage/nix/var/nix/temproots"

      cp "${nixConf}" "$stage/etc/nix/nix.conf"

      # Pre-populate Nix SQLite store DB from closureInfo registration
      nix_state="$TMPDIR/nix-state"
      mkdir -p "$nix_state/db" "$TMPDIR/empty-nix-conf"
      NIX_CONF_DIR="$TMPDIR/empty-nix-conf" NIX_STATE_DIR="$nix_state" NIX_DB_DIR="$nix_state/db" \
        nix-store --load-db < "${closure}/registration"
      sqlite3 "$nix_state/db/db.sqlite" "PRAGMA wal_checkpoint(TRUNCATE); PRAGMA journal_mode=DELETE;" >/dev/null
      cp "$nix_state/db/db.sqlite" "$stage/nix/var/nix/db/db.sqlite"
      cp "$nix_state/db/schema" "$stage/nix/var/nix/db/schema"
      chmod 0664 "$stage/nix/var/nix/db/db.sqlite"
      chmod 0644 "$stage/nix/var/nix/db/schema"
    ''}

    mkdir -p "$out"
    printf '%s\n' "${imageId}" > "$out/nixos.id"

    extra_args=()
    ${lib.optionalString withNix ''
      extra_args+=(
        --owner nix/var/nix/db=1000:100
        --mode nix/var/nix/db=2775
        --mode nix/var/nix/db/db.sqlite=0664
        --mode nix/var/nix/db/schema=0644
        --owner nix/var/nix/gcroots/per-user/user=1000:100
        --owner nix/var/nix/profiles/per-user/user=1000:100
        --owner nix/var/nix/temproots=0:100
        --mode nix/var/nix/temproots=1775
        --owner nix/var/nix/builds=0:100
        --mode nix/var/nix/builds=1775
      )
    ''}

    python3 "${../scripts/build-erofs.py}" \
      --stage "$stage" \
      --store-paths "${closure}/store-paths" \
      --output "$out/nixos.erofs" \
      --mkfs-erofs "${pkgsHost.erofs-utils}/bin/mkfs.erofs" \
      --fsck-erofs "${pkgsHost.erofs-utils}/bin/fsck.erofs" \
      --distro nixos \
      --image-id "${imageId}" \
      --compress "${compress}" \
      --store-gid ${if withNix then "100" else "0"} \
      --setuid usr/local/bin/sudo \
      --mode etc/shadow=0640 \
      --mode etc/sudoers=0440 \
      --mode tmp=1777 \
      --mode var/tmp=1777 \
      --mode root=0700 \
      --mode var/empty=0555 \
      --owner home/user=1000:100 \
      "''${extra_args[@]}"
  ''
