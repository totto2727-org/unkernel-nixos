{
  description = "Minimal NixOS (aarch64-linux, full systemd) EROFS image for unkernel / unkernel-rs";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/e713fda5ec9fad59317d86214b1ee646a11896ea";
  };

  outputs = { self, nixpkgs }:
    let
      hostSystems = [
        "aarch64-darwin"
        "x86_64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs hostSystems;

      mkImage = { hostSystem, variant ? "nixos", compress ? "zstd,level=15", withNix ? true, withNixosRebuild ? true }:
        assert !withNixosRebuild || withNix;
        let
          pkgsHost = nixpkgs.legacyPackages.${hostSystem};
          pkgsGuest = nixpkgs.legacyPackages.aarch64-linux;
          lib = pkgsHost.lib;

          nixosRelease = lib.trivial.release;
          nixosCodeName = lib.trivial.codeName;
          nixpkgsRev = nixpkgs.rev or "e713fda5ec9fad59317d86214b1ee646a11896ea";
          nixpkgsRevShort = builtins.substring 0 12 (nixpkgs.shortRev or nixpkgsRev);
          imageId = "${variant}-${nixosRelease}-${nixpkgsRevShort}";

          systemd = pkgsGuest.systemd.out;
          dbus = pkgsGuest.dbus.out;
          bash = pkgsGuest.bashInteractive.out;
          coreutils = pkgsGuest.coreutils.out;
          utilLinux = pkgsGuest.util-linux.bin;
          utilLinuxLogin = pkgsGuest.util-linux.login;
          utilLinuxMount = pkgsGuest.util-linux.mount;
          utilLinuxSwap = pkgsGuest.util-linux.swap;
          procps = pkgsGuest.procps.out;
          iproute2 = pkgsGuest.iproute2.out;
          shadow = pkgsGuest.shadow.out;
          sudo = pkgsGuest.sudo.out;
          linuxPam = pkgsGuest.linux-pam.out;
          glibcBin = pkgsGuest.glibc.bin;
          gnugrep = pkgsGuest.gnugrep.out;
          gnused = pkgsGuest.gnused.out;
          gawk = pkgsGuest.gawk.out;
          findutils = pkgsGuest.findutils.out;
          diffutils = pkgsGuest.diffutils.out;
          less = pkgsGuest.less.out;
          which = pkgsGuest.which.out;
          gzip = pkgsGuest.gzip.out;
          gnutar = pkgsGuest.gnutar.out;
          kmod = pkgsGuest.kmod.out;
          tzdata = pkgsGuest.tzdata.out;
          ianaEtc = pkgsGuest.iana-etc.out;
          cacert = pkgsGuest.cacert.out;
          nix = pkgsGuest.nix.out;
          nixosRebuild = pkgsGuest.nixos-rebuild-ng.out;

          nixBuildUsers = lib.optionals withNix (lib.range 1 8);

          guestPackages = [
            systemd
            dbus
            bash
            coreutils
            utilLinux
            utilLinuxLogin
            utilLinuxMount
            utilLinuxSwap
            procps
            iproute2
            shadow
            sudo
            glibcBin
            gnugrep
            gnused
            gawk
            findutils
            diffutils
            less
            which
            gzip
            gnutar
            kmod
            tzdata
            ianaEtc
            cacert
          ] ++ lib.optionals withNix [
            nix
          ] ++ lib.optionals withNixosRebuild [
            nixosRebuild
          ];

          # NixOS system-level profile dir (populated as symlinks to guestPackages)
          nixosSystemProfile = pkgsHost.runCommand "nixos-system-profile" { } ''
            mkdir -p $out/sw/bin $out/sw/sbin $out/sw/lib $out/sw/share $out/bin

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

            # Also expose sbin tools in sw/bin (NixOS convention)
            for item in "$out/sw/sbin"/*; do
              [ -e "$item" ] || [ -L "$item" ] || continue
              base="$(basename "$item")"
              if [ ! -e "$out/sw/bin/$base" ] && [ ! -L "$out/sw/bin/$base" ]; then
                ln -s "$item" "$out/sw/bin/$base"
              fi
            done

            # Ensure nologin is present
            if [ ! -e "$out/sw/bin/nologin" ]; then
              ln -s "${utilLinux}/bin/nologin" "$out/sw/bin/nologin"
            fi

            ln -s "${systemd}/lib/systemd/systemd" "$out/init"
          '';

          # Initial /etc/static tree (matches NixOS setup-etc.pl symlink convention so
          # `nixos-rebuild switch` can atomically replace /etc/static cleanly)
          nixosInitialEtc = pkgsHost.runCommand "nixos-initial-etc" { } ''
            mkdir -p \
              $out/dbus-1/system.d \
              $out/dbus-1/system-services \
              $out/systemd/system/sysinit.target.wants \
              $out/systemd/system/sockets.target.wants \
              $out/systemd/system/multi-user.target.wants \
              $out/systemd/system-shutdown

            cp "${dbusSystemConf}" "$out/dbus-1/system.conf"
            cp "${kwShutdown}" "$out/systemd/system-shutdown/kw-shutdown"
            chmod 0755 "$out/systemd/system-shutdown/kw-shutdown"
            ln -s "${tzdata}/share/zoneinfo" "$out/zoneinfo"

            for u in ${lib.concatMapStringsSep " " lib.escapeShellArg systemdCoreUnits}; do
              cp "${systemd}/example/systemd/system/$u" "$out/systemd/system/$u"
            done
            cp "${dbus}/etc/systemd/system/dbus.service" "$out/systemd/system/dbus.service"
            cp "${dbus}/etc/systemd/system/dbus.socket" "$out/systemd/system/dbus.socket"

            cp "${kwNetService}" "$out/systemd/system/kw-net.service"
            cp "${kwWelcomeService}" "$out/systemd/system/kw-welcome.service"
            cp "${kwTtyLoginService}" "$out/systemd/system/kw-tty-login.service"
            cp "${kwTtyServeService}" "$out/systemd/system/kw-tty-serve.service"
            ${lib.optionalString withNix ''
              cp "${nixDaemonSocket}" "$out/systemd/system/nix-daemon.socket"
              cp "${nixDaemonService}" "$out/systemd/system/nix-daemon.service"
            ''}

            ln -s multi-user.target "$out/systemd/system/default.target"

            for u in \
              systemd-journald.service \
              systemd-journal-flush.service \
              systemd-tmpfiles-setup-dev-early.service \
              systemd-tmpfiles-setup-dev.service \
              systemd-tmpfiles-setup.service \
              systemd-sysctl.service \
              systemd-random-seed.service \
              systemd-update-utmp.service; do
              ln -s "../$u" "$out/systemd/system/sysinit.target.wants/$u"
            done

            for u in \
              systemd-journald.socket \
              systemd-journald-dev-log.socket \
              dbus.socket; do
              ln -s "../$u" "$out/systemd/system/sockets.target.wants/$u"
            done
            ${lib.optionalString withNix ''
              ln -s "../nix-daemon.socket" "$out/systemd/system/sockets.target.wants/nix-daemon.socket"
            ''}

            for u in \
              dbus.service \
              systemd-logind.service \
              systemd-user-sessions.service \
              kw-net.service \
              kw-welcome.service \
              kw-tty-login.service \
              kw-tty-serve.service; do
              ln -s "../$u" "$out/systemd/system/multi-user.target.wants/$u"
            done
          '';

          # Collect all /nix/store paths needed at runtime on aarch64-linux (including system profile & /etc/static).
          closure = pkgsHost.closureInfo {
            rootPaths = guestPackages ++ [ linuxPam nixosSystemProfile nixosInitialEtc ];
          };

          # Units copied from systemd's example/systemd/system into /etc/systemd/system
          systemdCoreUnits = [
            "basic.target"
            "cryptsetup-pre.target"
            "cryptsetup.target"
            "ctrl-alt-del.target"
            "emergency.service"
            "emergency.target"
            "final.target"
            "getty-pre.target"
            "getty.target"
            "halt.target"
            "local-fs-pre.target"
            "local-fs.target"
            "machine.slice"
            "multi-user.target"
            "network-online.target"
            "network-pre.target"
            "network.target"
            "nss-lookup.target"
            "nss-user-lookup.target"
            "paths.target"
            "poweroff.target"
            "reboot.target"
            "remote-fs-pre.target"
            "remote-fs.target"
            "rescue.service"
            "rescue.target"
            "shutdown.target"
            "sigpwr.target"
            "slices.target"
            "sockets.target"
            "swap.target"
            "sysinit.target"
            "systemd-halt.service"
            "systemd-journal-flush.service"
            "systemd-journald-dev-log.socket"
            "systemd-journald.service"
            "systemd-journald.socket"
            "systemd-logind-varlink.socket"
            "systemd-logind.service"
            "systemd-poweroff.service"
            "systemd-random-seed.service"
            "systemd-reboot.service"
            "systemd-sysctl.service"
            "systemd-tmpfiles-setup-dev-early.service"
            "systemd-tmpfiles-setup-dev.service"
            "systemd-tmpfiles-setup.service"
            "systemd-update-utmp.service"
            "systemd-user-sessions.service"
            "time-set.target"
            "time-sync.target"
            "timers.target"
            "umount.target"
            "user-runtime-dir@.service"
            "user.slice"
            "user@.service"
          ];

          kwInit = pkgsHost.writeText "kw-init" ''
            #!${bash}/bin/bash
            export PATH=${coreutils}/bin:/usr/local/sbin:/usr/local/bin:/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin
            if [ "$$" != 1 ]; then
              echo "kw-init: must be PID 1" >&2
              exit 1
            fi

            # Run unkernel base early setup (cgroup2, devpts, /dev/shm, /dev/fd, hostname, devices, kwhotplug)
            if [ -x /usr/lib/kw/rc ]; then
              /usr/lib/kw/rc
            fi

            # NixOS standard /run/current-system symlink (overlay /run is a fresh tmpfs)
            ${coreutils}/bin/ln -sfn /nix/var/nix/profiles/system /run/current-system

            # Ensure /etc/machine-id exists before systemd starts so machine-id-commit never fails
            if [ ! -s /etc/machine-id ]; then
              read -r uuid < /proc/sys/kernel/random/uuid
              printf '%s\n' "''${uuid//-/}" > /etc/machine-id
            fi

            # Ensure runtime directories for dbus, journald, and NixOS setuid wrappers exist
            ${coreutils}/bin/mkdir -p /run/dbus /run/systemd /run/wrappers /var/log/journal
            if ! ${utilLinuxMount}/bin/mountpoint -q /run/wrappers; then
              ${utilLinuxMount}/bin/mount -t tmpfs -o mode=0755,nodev tmpfs /run/wrappers || true
            fi

            # Hand over PID 1 to real systemd
            exec ${systemd}/lib/systemd/systemd --system
          '';

          kwShutdown = pkgsHost.writeText "kw-shutdown" ''
            #!${bash}/bin/sh
            # Called by systemd-shutdown right before reboot(2)
            if ${utilLinuxMount}/bin/mountpoint -q /data && [ -x /usr/lib/kw/data-stop ]; then
              /usr/lib/kw/data-stop || true
            fi
            ${coreutils}/bin/sync
            exit 0
          '';

          kwNetService = pkgsHost.writeText "kw-net.service" ''
            [Unit]
            Description=unkernel Network Configuration (lo + eth0 DHCP)
            Before=network.target network-online.target
            After=local-fs.target

            [Service]
            Type=oneshot
            RemainAfterExit=yes
            ExecStart=/usr/lib/kw/net

            [Install]
            WantedBy=multi-user.target
          '';

          kwWelcomeService = pkgsHost.writeText "kw-welcome.service" ''
            [Unit]
            Description=unkernel Welcome Banner
            After=local-fs.target systemd-user-sessions.service
            Before=kw-tty-login.service

            [Service]
            Type=oneshot
            RemainAfterExit=yes
            ExecStart=/usr/lib/kw/welcome
            StandardOutput=tty
            StandardError=tty
            TTYPath=/dev/hvc0

            [Install]
            WantedBy=multi-user.target
          '';

          kwTtyLoginService = pkgsHost.writeText "kw-tty-login.service" ''
            [Unit]
            Description=unkernel Console Login on hvc0
            After=systemd-user-sessions.service kw-welcome.service
            ConditionPathExists=/dev/hvc0

            [Service]
            Type=simple
            ExecStart=/usr/bin/kwbox tty login
            Restart=always
            RestartSec=1
            StandardInput=tty
            StandardOutput=tty
            StandardError=tty
            TTYPath=/dev/hvc0
            TTYReset=yes
            TTYVHangup=yes
            KillMode=process
            IgnoreSIGPIPE=no
            SendSIGHUP=yes

            [Install]
            WantedBy=multi-user.target
          '';

          kwTtyServeService = pkgsHost.writeText "kw-tty-serve.service" ''
            [Unit]
            Description=unkernel Host TTY/Exec Server (vsock 1022)
            After=kw-net.service

            [Service]
            Type=simple
            Environment="PATH=/run/wrappers/bin:/usr/local/sbin:/usr/local/bin:/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin"
            Environment="NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
            Environment="SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
            ${lib.optionalString withNix ''Environment="NIX_REMOTE=daemon"
            ''}ExecStart=/usr/bin/kwbox tty serve
            Restart=always
            RestartSec=1

            [Install]
            WantedBy=multi-user.target
          '';

          nixConf = pkgsHost.writeText "nix.conf" ''
            build-users-group = nixbld
            experimental-features = nix-command flakes
            sandbox = true
            trusted-users = root @wheel
            auto-optimise-store = false
            ssl-cert-file = /etc/ssl/certs/ca-bundle.crt
          '';

          nixDaemonSocket = pkgsHost.writeText "nix-daemon.socket" ''
            [Unit]
            Description=Nix Daemon Socket
            Before=multi-user.target
            RequiresMountsFor=/nix/store
            ConditionPathIsReadWrite=/nix/var/nix/daemon-socket

            [Socket]
            ListenStream=/nix/var/nix/daemon-socket/socket

            [Install]
            WantedBy=sockets.target
          '';

          nixDaemonService = pkgsHost.writeText "nix-daemon.service" ''
            [Unit]
            Description=Nix Daemon
            Documentation=man:nix-daemon https://nixos.org/manual
            RequiresMountsFor=/nix/store
            RequiresMountsFor=/nix/var
            RequiresMountsFor=/nix/var/nix/db
            ConditionPathIsReadWrite=/nix/var/nix/daemon-socket

            [Service]
            Environment="NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
            Environment="SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
            Environment="PATH=/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin"
            ExecStart=@${nix}/bin/nix-daemon nix-daemon --daemon
            KillMode=process
            LimitNOFILE=1048576
            TasksMax=1048576

            [Install]
            WantedBy=multi-user.target
          '';

          dbusSystemConf = pkgsHost.writeText "dbus-system.conf" ''
            <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
             "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
            <busconfig>
              <type>system</type>
              <user>messagebus</user>
              <fork/>
              <syslog/>
              <auth>EXTERNAL</auth>
              <listen>unix:path=/run/dbus/system_bus_socket</listen>

              <policy context="default">
                <allow user="*"/>
                <deny own="*"/>
                <deny send_type="method_call"/>
                <allow send_type="signal"/>
                <allow send_requested_reply="true" send_type="method_return"/>
                <allow send_requested_reply="true" send_type="error"/>
                <allow receive_type="method_call"/>
                <allow receive_type="method_return"/>
                <allow receive_type="error"/>
                <allow receive_type="signal"/>
                <allow send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus"/>
                <allow send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus.Introspectable"/>
                <allow send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus.Properties"/>
                <deny send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus" send_member="UpdateActivationEnvironment"/>
                <deny send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus.Debug.Stats"/>
                <deny send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.systemd1.Activator"/>
              </policy>

              <policy user="root">
                <allow send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.systemd1.Activator"/>
                <allow send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus.Monitoring"/>
                <allow send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus.Debug.Stats"/>
              </policy>

              <includedir>${systemd}/share/dbus-1/system.d</includedir>
              <includedir>/etc/dbus-1/system.d</includedir>
              <servicedir>${systemd}/share/dbus-1/system-services</servicedir>
              <servicedir>/etc/dbus-1/system-services</servicedir>
            </busconfig>
          '';

          journaldConf = pkgsHost.writeText "journald.conf" ''
            [Journal]
            Storage=volatile
            RuntimeMaxUse=32M
            ForwardToConsole=no
          '';

          osRelease = pkgsHost.writeText "os-release" ''
            ANSI_COLOR="1;34"
            BUG_REPORT_URL="https://github.com/NixOS/nixpkgs/issues"
            BUILD_ID="${nixosRelease}.${nixpkgsRevShort}"
            DOCUMENTATION_URL="https://nixos.org/learn.html"
            HOME_URL="https://nixos.org/"
            ID=nixos
            LOGO="nix-snowflake"
            NAME=NixOS
            PRETTY_NAME="NixOS ${nixosRelease} (${nixosCodeName})"
            SUPPORT_URL="https://nixos.org/community.html"
            VARIANT="unkernel-${variant}"
            VARIANT_ID="unkernel-${variant}"
            VERSION="${nixosRelease} (${nixosCodeName})"
            VERSION_CODENAME="${lib.toLower nixosCodeName}"
            VERSION_ID="${nixosRelease}"
          '';

          passwdFile = pkgsHost.writeText "passwd" ''
            root:x:0:0:System administrator:/root:/run/current-system/sw/bin/bash
            messagebus:x:4:4:D-Bus system message bus:/run/dbus:/run/current-system/sw/bin/nologin
            systemd-network:x:152:152:systemd Network Management:/var/empty:/run/current-system/sw/bin/nologin
            systemd-resolve:x:153:153:systemd Resolver:/var/empty:/run/current-system/sw/bin/nologin
            systemd-timesync:x:156:156:systemd Time Synchronization:/var/empty:/run/current-system/sw/bin/nologin
            systemd-oom:x:157:157:systemd Userspace OOM Killer:/var/empty:/run/current-system/sw/bin/nologin
            user:x:1000:100:NixOS User:/home/user:/run/current-system/sw/bin/bash
            ${lib.optionalString withNix (lib.concatMapStringsSep "\n" (n: "nixbld${toString n}:x:${toString (30000 + n)}:30000:Nix build user ${toString n}:/var/empty:/run/current-system/sw/bin/nologin") nixBuildUsers + "\n")}nobody:x:65534:65534:Unprivileged account:/var/empty:/run/current-system/sw/bin/nologin
          '';

          groupFile = pkgsHost.writeText "group" ''
            root:x:0:
            wheel:x:1:user
            kmem:x:2:
            tty:x:3:
            messagebus:x:4:
            disk:x:6:
            audio:x:17:user
            video:x:26:user
            dialout:x:27:user
            utmp:x:29:
            systemd-journal:x:62:user
            systemd-network:x:152:
            systemd-resolve:x:153:
            systemd-timesync:x:156:
            systemd-oom:x:157:
            input:x:174:user
            users:x:100:user
            ${lib.optionalString withNix "nixbld:x:30000:${lib.concatMapStringsSep "," (n: "nixbld${toString n}") nixBuildUsers}\n"}nogroup:x:65534:
          '';

          shadowFile = pkgsHost.writeText "shadow" ''
            root::19000:0:99999:7:::
            messagebus:!:19000:0:99999:7:::
            systemd-network:!:19000:0:99999:7:::
            systemd-resolve:!:19000:0:99999:7:::
            systemd-timesync:!:19000:0:99999:7:::
            systemd-oom:!:19000:0:99999:7:::
            user::19000:0:99999:7:::
            ${lib.optionalString withNix (lib.concatMapStringsSep "\n" (n: "nixbld${toString n}:!:19000:0:99999:7:::") nixBuildUsers + "\n")}nobody:!:19000:0:99999:7:::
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
            Defaults env_keep += "NIX_REMOTE NIX_SSL_CERT_FILE SSL_CERT_FILE NIX_PATH NIX_PROFILES"
            Defaults secure_path="/run/wrappers/bin:/usr/local/sbin:/usr/local/bin:/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin"
            root ALL=(ALL:ALL) ALL
            %wheel ALL=(ALL:ALL) NOPASSWD: ALL
            user ALL=(ALL:ALL) NOPASSWD: ALL
            @includedir /etc/sudoers.d
          '';

          pamCommon = pkgsHost.writeText "pam-common" ''
            auth     sufficient ${linuxPam}/lib/security/pam_permit.so
            account  sufficient ${linuxPam}/lib/security/pam_permit.so
            password sufficient ${linuxPam}/lib/security/pam_permit.so
            session  required   ${linuxPam}/lib/security/pam_env.so
            session  sufficient ${linuxPam}/lib/security/pam_permit.so
          '';

          pamSystemdUser = pkgsHost.writeText "pam-systemd-user" ''
            account  required   ${linuxPam}/lib/security/pam_permit.so
            session  required   ${linuxPam}/lib/security/pam_env.so
            session  optional   ${systemd}/lib/security/pam_systemd.so
            session  required   ${linuxPam}/lib/security/pam_limits.so
            session  required   ${linuxPam}/lib/security/pam_permit.so
          '';

          profileFile = pkgsHost.writeText "etc-profile" ''
            export PATH="/run/wrappers/bin:${lib.optionalString withNix "$HOME/.nix-profile/bin:"}/usr/local/sbin:/usr/local/bin:/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin"
            ${lib.optionalString withNix ''export NIX_PROFILES="/run/current-system/sw $HOME/.nix-profile"
            export NIX_REMOTE="daemon"
            ''}export NIX_SSL_CERT_FILE="/etc/ssl/certs/ca-bundle.crt"
            export SSL_CERT_FILE="/etc/ssl/certs/ca-bundle.crt"
            export TZDIR="/etc/zoneinfo"
            export PAGER="less"
            if [ -d /etc/profile.d ]; then
              for f in /etc/profile.d/*.sh; do
                [ -r "$f" ] && . "$f"
              done
              unset f
            fi
            [ -n "$BASH_VERSION" ] && [ -r /etc/bashrc ] && . /etc/bashrc
          '';

          bashrcFile = pkgsHost.writeText "etc-bashrc" ''
            case $- in
              *i*) ;;
              *) return ;;
            esac
            export PATH="/run/wrappers/bin:${lib.optionalString withNix "$HOME/.nix-profile/bin:"}/usr/local/sbin:/usr/local/bin:/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin"
            ${lib.optionalString withNix ''export NIX_PROFILES="/run/current-system/sw $HOME/.nix-profile"
            export NIX_REMOTE="daemon"
            ''}export NIX_SSL_CERT_FILE="/etc/ssl/certs/ca-bundle.crt"
            export SSL_CERT_FILE="/etc/ssl/certs/ca-bundle.crt"
            export TZDIR="/etc/zoneinfo"
            export PAGER="less"
            [ -r /usr/lib/kw/shrc ] && . /usr/lib/kw/shrc
            PS1='\u@\h:\w\$ '
          '';

          hostsFile = pkgsHost.writeText "hosts" ''
            127.0.0.1 localhost nixos unkernel
          '';

          shellsFile = pkgsHost.writeText "shells" ''
            /bin/sh
            /run/current-system/sw/bin/sh
            /run/current-system/sw/bin/bash
          '';

          tmpfilesBase = pkgsHost.writeText "tmpfiles-nixos-base.conf" ''
            d /home/user 0755 user users -
            d /run/dbus 0755 messagebus messagebus -
            d /run/lock 1777 root root -
            d /tmp 1777 root root -
            d /var/tmp 1777 root root -
            d /var/log 0755 root root -
            d /var/log/journal 0755 root systemd-journal -
            d /var/lib/systemd 0755 root root -
            d /var/lib/dbus 0755 messagebus messagebus -
            ${lib.optionalString withNix ''d /nix/var/nix/builds 0755 root root -
            d /nix/var/nix/daemon-socket 0755 root root -
            d /nix/var/nix/db 0755 root root -
            d /nix/var/nix/gcroots/per-user/root 0755 root root -
            d /nix/var/nix/gcroots/per-user/user 0755 user users -
            d /nix/var/nix/profiles/per-user/root 0755 root root -
            d /nix/var/nix/profiles/per-user/user 0755 user users -
            d /nix/var/nix/temproots 0755 root root -
            d /nix/var/nix/userpool 0755 root root -
            ''}'';

          starterFlakeNix = pkgsHost.writeText "etc-nixos-flake.nix" ''
            {
              inputs.nixpkgs.url = "github:NixOS/nixpkgs/${nixpkgsRev}";

              outputs = { self, nixpkgs }: {
                nixosConfigurations.nixos = nixpkgs.lib.nixosSystem {
                  system = "aarch64-linux";
                  modules = [ ./configuration.nix ];
                };
              };
            }
          '';

          starterConfigurationNix = pkgsHost.writeText "etc-nixos-configuration.nix" ''
            { pkgs, lib, ... }:
            {
              boot.isContainer = true;
              system.stateVersion = "25.11";

              # unkernel's kernel rejects vm.mmap_rnd_bits=33 with EINVAL and has no netfilter/iptables
              environment.etc."sysctl.d/55-nixos-aslr-entropy.conf".enable = false;
              networking.firewall.enable = false;

              networking.hostName = "nixos";
              networking.useDHCP = false;
              networking.dhcpcd.enable = false;
              networking.resolvconf.enable = false;

              documentation.enable = false;
              documentation.man.enable = false;
              documentation.nixos.enable = false;
              documentation.info.enable = false;
              documentation.doc.enable = false;

              users.mutableUsers = true;
              users.users.user = {
                isNormalUser = true;
                uid = 1000;
                group = "users";
                extraGroups = [ "wheel" "audio" "video" "dialout" "systemd-journal" "input" ];
                initialHashedPassword = "";
              };

              security.sudo.enable = true;
              security.sudo.wheelNeedsPassword = false;

              nix.settings = {
                experimental-features = [ "nix-command" "flakes" ];
                trusted-users = [ "root" "@wheel" ];
                sandbox = true;
              };

              # Preserve unkernel integration services across nixos-rebuild switch
              systemd.services.kw-net = {
                description = "unkernel Network Configuration (lo + eth0 DHCP)";
                before = [ "network.target" "network-online.target" ];
                after = [ "local-fs.target" ];
                wantedBy = [ "multi-user.target" ];
                restartIfChanged = false;
                stopIfChanged = false;
                serviceConfig = {
                  Type = "oneshot";
                  RemainAfterExit = true;
                  ExecStart = "/usr/lib/kw/net";
                };
              };

              systemd.services.kw-welcome = {
                description = "unkernel Welcome Banner";
                after = [ "local-fs.target" "systemd-user-sessions.service" ];
                before = [ "kw-tty-login.service" ];
                wantedBy = [ "multi-user.target" ];
                restartIfChanged = false;
                stopIfChanged = false;
                serviceConfig = {
                  Type = "oneshot";
                  RemainAfterExit = true;
                  ExecStart = "/usr/lib/kw/welcome";
                  StandardOutput = "tty";
                  StandardError = "tty";
                  TTYPath = "/dev/hvc0";
                };
              };

              systemd.services.kw-tty-login = {
                description = "unkernel Console Login on hvc0";
                after = [ "systemd-user-sessions.service" "kw-welcome.service" ];
                wantedBy = [ "multi-user.target" ];
                restartIfChanged = false;
                stopIfChanged = false;
                unitConfig.ConditionPathExists = "/dev/hvc0";
                serviceConfig = {
                  Type = "simple";
                  ExecStart = "/usr/bin/kwbox tty login";
                  Restart = "always";
                  RestartSec = 1;
                  StandardInput = "tty";
                  StandardOutput = "tty";
                  StandardError = "tty";
                  TTYPath = "/dev/hvc0";
                  TTYReset = true;
                  TTYVHangup = true;
                  KillMode = "process";
                  IgnoreSIGPIPE = false;
                  SendSIGHUP = true;
                };
              };

              systemd.services.kw-tty-serve = {
                description = "unkernel Host TTY/Exec Server (vsock 1022)";
                after = [ "kw-net.service" ];
                wantedBy = [ "multi-user.target" ];
                restartIfChanged = false;
                stopIfChanged = false;
                serviceConfig = {
                  Type = "simple";
                  Environment = [
                    "PATH=/run/wrappers/bin:/usr/local/sbin:/usr/local/bin:/run/current-system/sw/sbin:/run/current-system/sw/bin:/usr/sbin:/usr/bin:/sbin:/bin"
                    "NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
                    "SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
                    "NIX_REMOTE=daemon"
                  ];
                  ExecStart = "/usr/bin/kwbox tty serve";
                  Restart = "always";
                  RestartSec = 1;
                };
              };
            }
          '';

        in
        pkgsHost.runCommand "unkernel-${variant}-erofs" {
          nativeBuildInputs = [
            pkgsHost.python3
            pkgsHost.erofs-utils
          ] ++ lib.optionals withNix [
            pkgsHost.nix.out
            pkgsHost.sqlite.bin
          ];
        } ''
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
            "$stage/etc/systemd" \
            "$stage/etc/pam.d" \
            "$stage/etc/sudoers.d" \
            "$stage/etc/tmpfiles.d" \
            "$stage/etc/sysctl.d" \
            "$stage/etc/profile.d" \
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
            "$stage/var/lib/systemd" \
            "$stage/var/lib/dbus" \
            "$stage/var/log/journal" \
            "$stage/var/tmp" \
            "$stage/nix/var/nix/profiles"

          ${lib.optionalString withNix ''
            mkdir -p \
              "$stage/etc/nix" \
              "$stage/etc/nixos" \
              "$stage/nix/var/nix/builds" \
              "$stage/nix/var/nix/daemon-socket" \
              "$stage/nix/var/nix/db" \
              "$stage/nix/var/nix/gcroots/per-user/root" \
              "$stage/nix/var/nix/gcroots/per-user/user" \
              "$stage/nix/var/nix/profiles/per-user/root" \
              "$stage/nix/var/nix/profiles/per-user/user" \
              "$stage/nix/var/nix/temproots" \
              "$stage/nix/var/nix/userpool"
          ''}

          # System profile link (/nix/var/nix/profiles/system -> nixosSystemProfile)
          ln -s "${nixosSystemProfile}" "$stage/nix/var/nix/profiles/system"

          # unkernel distro markers
          printf '%s\n' "nixos" > "$stage/usr/lib/kw-distro"
          printf '%s\n' "${imageId}" > "$stage/usr/lib/kw-image"

          # Essential FHS shims + expose sw/bin in /usr/bin for kwtty/unkernel-rs exec PATH compatibility
          ln -s "${bash}/bin/sh" "$stage/bin/sh"
          ln -s "${bash}/bin/bash" "$stage/bin/bash"
          ln -s "${coreutils}/bin/env" "$stage/usr/bin/env"
          ln -s "${systemd}/bin/systemctl" "$stage/sbin/poweroff"
          ln -s "${systemd}/bin/systemctl" "$stage/sbin/reboot"
          ln -s "${systemd}/bin/systemctl" "$stage/sbin/halt"
          for item in "${nixosSystemProfile}"/sw/bin/*; do
            [ -e "$item" ] || [ -L "$item" ] || continue
            base="$(basename "$item")"
            # Never shadow setuid sudo in /usr/local/bin or /kw/layer tools
            if [ "$base" = "sudo" ] || [ "$base" = "kwbox" ]; then
              continue
            fi
            if [ ! -e "$stage/usr/bin/$base" ] && [ ! -L "$stage/usr/bin/$base" ]; then
              ln -s "/run/current-system/sw/bin/$base" "$stage/usr/bin/$base"
            fi
          done

          # Setuid sudo binary (copy so tar stream can set mode 04755 root:root)
          cp "${sudo}/bin/sudo" "$stage/usr/local/bin/sudo"

          # PID 1 entrypoint (/usr/local/sbin/kw-init -> exec systemd)
          cp "${kwInit}" "$stage/usr/local/sbin/kw-init"
          chmod 0755 "$stage/usr/local/sbin/kw-init"
          ln -s "/usr/local/sbin/kw-init" "$stage/sbin/init"

          # /etc/static + NixOS-style symlinks so setup-etc.pl can swap /etc cleanly on nixos-rebuild switch
          ln -s "${nixosInitialEtc}" "$stage/etc/static"
          ln -s /etc/static/dbus-1 "$stage/etc/dbus-1"
          ln -s /etc/static/systemd/system "$stage/etc/systemd/system"
          ln -s /etc/static/systemd/system-shutdown "$stage/etc/systemd/system-shutdown"
          ln -s /etc/static/zoneinfo "$stage/etc/zoneinfo"

          # /etc NixOS identity & configuration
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
          cp "${bashrcFile}" "$stage/etc/bashrc"
          cp "${shellsFile}" "$stage/etc/shells"
          : > "$stage/etc/fstab"
          ln -s /proc/self/mounts "$stage/etc/mtab"
          ln -s "${ianaEtc}/etc/protocols" "$stage/etc/protocols"
          ln -s "${ianaEtc}/etc/services" "$stage/etc/services"
          ln -s "${tzdata}/share/zoneinfo/UTC" "$stage/etc/localtime"
          ln -s "${cacert}/etc/ssl/certs/ca-bundle.crt" "$stage/etc/ssl/certs/ca-bundle.crt"
          ln -s "${cacert}/etc/ssl/certs/ca-bundle.crt" "$stage/etc/ssl/certs/ca-certificates.crt"

          # PAM
          for svc in other system-auth sudo login su; do
            cp "${pamCommon}" "$stage/etc/pam.d/$svc"
          done
          cp "${pamSystemdUser}" "$stage/etc/pam.d/systemd-user"

          # journald & tmpfiles
          cp "${journaldConf}" "$stage/etc/systemd/journald.conf"
          cp "${tmpfilesBase}" "$stage/etc/tmpfiles.d/00-nixos-base.conf"

          ${lib.optionalString withNix ''
            cp "${nixConf}" "$stage/etc/nix/nix.conf"
            cp "${starterFlakeNix}" "$stage/etc/nixos/flake.nix"
            cp "${starterConfigurationNix}" "$stage/etc/nixos/configuration.nix"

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

          mkdir -p "$out"
          printf '%s\n' "${imageId}" > "$out/nixos.id"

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
            --setuid usr/local/bin/sudo \
            --mode etc/shadow=0640 \
            --mode etc/sudoers=0440 \
            --mode etc/sudoers.d=0750 \
            --mode tmp=1777 \
            --mode var/tmp=1777 \
            --mode root=0700 \
            --mode var/empty=0555 \
            --owner home/user=1000:100${lib.optionalString withNix '' \
            --owner nix/var/nix/gcroots/per-user/user=1000:100 \
            --owner nix/var/nix/profiles/per-user/user=1000:100''}
        '';
    in
    {
      packages = forAllSystems (system:
        let
          variants = {
            nixos = { withNix = true; withNixosRebuild = true; };
            nixos-slim = { withNix = true; withNixosRebuild = false; };
            nixos-minimal = { withNix = false; withNixosRebuild = false; };
          };
          mkVariantSet = name: cfg: {
            ${name} = mkImage (cfg // { hostSystem = system; variant = name; compress = "zstd,level=15"; });
            "${name}-fast" = mkImage (cfg // { hostSystem = system; variant = name; compress = "zstd,level=3"; });
          };
          allVariants = nixpkgs.lib.concatMapAttrs mkVariantSet variants;
        in
        allVariants // {
          default = allVariants.nixos;
        }
      );
    };
}
