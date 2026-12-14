{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}:
{
  imports = [
    "${modulesPath}/profiles/minimal.nix"
  ];

  boot.isContainer = true;
  system.stateVersion = lib.mkDefault "25.11";

  # unkernel's kernel rejects vm.mmap_rnd_bits=33 with EINVAL and has no netfilter/iptables
  environment.etc."sysctl.d/55-nixos-aslr-entropy.conf".enable = false;

  networking = {
    hostName = lib.mkDefault "nixos";
    firewall.enable = false;
    useDHCP = false;
    dhcpcd.enable = false;
    resolvconf.enable = false;
    useHostResolvConf = false;
  };

  users = {
    mutableUsers = lib.mkDefault true;
    users.root.initialHashedPassword = lib.mkDefault "";
    users.user = {
      isNormalUser = true;
      uid = 1000;
      group = "users";
      home = "/home/user";
      extraGroups = [
        "wheel"
        "audio"
        "video"
        "dialout"
        "systemd-journal"
        "input"
      ];
      initialHashedPassword = lib.mkDefault "";
    };
  };

  security.sudo = {
    enable = true;
    wheelNeedsPassword = false;
    extraConfig = ''
      Defaults env_keep += "NIX_REMOTE NIX_SSL_CERT_FILE SSL_CERT_FILE NIX_PATH NIX_PROFILES"
    '';
  };

  nix.settings = lib.mkIf config.nix.enable {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [
      "root"
      "@wheel"
    ];
    sandbox = true;
    auto-optimise-store = false;
  };

  programs.bash.interactiveShellInit = ''
    [ -r /usr/lib/kw/shrc ] && . /usr/lib/kw/shrc
  '';

  services.journald.settings.Journal = {
    Storage = "volatile";
    RuntimeMaxUse = "32M";
    ForwardToConsole = "no";
  };

  # kw-tty-login owns /dev/hvc0; disable conflicting getty units
  systemd.services = {
    console-getty.enable = false;
    "serial-getty@hvc0".enable = false;
    "getty@tty1".enable = false;

    kw-net = {
      description = "unkernel Network Configuration (lo + eth0 DHCP)";
      before = [
        "network.target"
        "network-online.target"
      ];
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

    kw-welcome = {
      description = "unkernel Welcome Banner";
      after = [
        "local-fs.target"
        "systemd-user-sessions.service"
      ];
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

    kw-tty-login = {
      description = "unkernel Console Login on hvc0";
      after = [
        "systemd-user-sessions.service"
        "kw-welcome.service"
      ];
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

    kw-tty-serve = {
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
        ]
        ++ lib.optional config.nix.enable "NIX_REMOTE=daemon";
        ExecStart = "/usr/bin/kwbox tty serve";
        Restart = "always";
        RestartSec = 1;
      };
    };
  };

  environment.etc."systemd/system-shutdown/kw-shutdown" = {
    mode = "0755";
    source = pkgs.writeShellScript "kw-shutdown" ''
      if ${pkgs.util-linux}/bin/mountpoint -q /data && [ -x /usr/lib/kw/data-stop ]; then
        /usr/lib/kw/data-stop || true
      fi
      ${pkgs.coreutils}/bin/sync
      exit 0
    '';
  };
}
