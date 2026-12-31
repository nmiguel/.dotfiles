{
  config,
  lib,
  pkgs,
  ...
}:
let
  dataRoot = "/mnt/data";
  cloudflareDnsToken = config.sops.secrets."chariot/cloudflare-dns-token".path;
  lanInterface = "enp0s31f6";
  lanSubnet = "192.168.1.0/24";
  gitHost = "git.getthybearings.xyz";
  driveHost = "drive.getthybearings.xyz";
  jellyfinHost = "jellyfin.getthybearings.xyz";
  jellyseerrHost = "jellyseerr.getthybearings.xyz";
  # These share the Tailscale service `media`. Caddy serves them on a port of their
  # own because it picks sites by name: on port 443, anyone who can reach Jellyfin
  # could open them too, and Bazarr and Transmission have no login.
  mediaAdminPort = 8443;
  mediaAdminApps = {
    "radarr.getthybearings.xyz" = 7878;
    "sonarr.getthybearings.xyz" = 8989;
    "bazarr.getthybearings.xyz" = 6767;
    "prowlarr.getthybearings.xyz" = 9696;
    "transmission.getthybearings.xyz" = 9091;
  };
  tailscaleAuthKey = config.sops.secrets."chariot/tailscale-auth-key".path;
  tailscaleStateDir = "${dataRoot}/services/tailscale";
  sshHostKeyFiles = [
    config.sops.secrets."chariot/openssh/ssh_host_ed25519_key".path
    config.sops.secrets."chariot/openssh/ssh_host_ecdsa_key".path
    config.sops.secrets."chariot/openssh/ssh_host_rsa_key".path
  ];
  giteaStateDir = "${dataRoot}/services/gitea-native";
  giteaReady = "${giteaStateDir}/.nixos-ready";
  postgresPackage = pkgs.postgresql_17;
  postgresDataDir = "${dataRoot}/services/gitea-postgresql-${postgresPackage.psqlSchema}";
  # Present once a cluster of this major version exists. After a version bump,
  # migrate the data first: without this check PostgreSQL would create an empty
  # cluster, and Gitea would start with no users or repositories.
  postgresReady = "${postgresDataDir}/PG_VERSION";
  giteaRequiredFiles = [
    postgresReady
    "${giteaStateDir}/gitea/conf/secret_key"
    "${giteaStateDir}/gitea/conf/internal_token"
    "${giteaStateDir}/gitea/conf/oauth2_jwt_secret"
    "${giteaStateDir}/gitea/conf/lfs_jwt_secret"
  ];
  seafileRoot = "${dataRoot}/services/seafile";
  seafileDataDir = "${seafileRoot}/seafile-data";
  seafileMysqlDataDir = "${seafileRoot}/seafile-mysql/db";
  seafileSecretEnv = config.sops.secrets."chariot/seafile.env".path;
  seafileMysqlSecretEnv = config.sops.secrets."chariot/seafile-mysql.env".path;
  seafileRequiredFiles = [
    seafileMysqlSecretEnv
    seafileSecretEnv
  ];
  seafileReady = "${seafileRoot}/.nixos-ready";
  mediaStateRoot = "${dataRoot}/services/media";
  mediaReady = "${mediaStateRoot}/.nixos-ready";
  persistentDirectoriesService = "chariot-persistent-directories.service";
  seafileUnitConfig = {
    RequiresMountsFor = dataRoot;
    ConditionPathExists = seafileReady;
    ConditionPathIsDirectory = [
      seafileDataDir
      seafileMysqlDataDir
    ];
    ConditionFileNotEmpty = seafileRequiredFiles;
  };
  waitForSeafileMysql = pkgs.writeShellScript "wait-for-seafile-mysql" ''
    for _attempt in $(${pkgs.coreutils}/bin/seq 1 150); do
      status="$(${lib.getExe pkgs.docker} inspect --format='{{.State.Health.Status}}' seafile-mysql 2>/dev/null || true)"
      if [ "$status" = healthy ]; then
        exit 0
      fi
      if [ "$status" = unhealthy ]; then
        exit 1
      fi
      ${pkgs.coreutils}/bin/sleep 2
    done

    exit 1
  '';
  waitForSeafile = pkgs.writeShellScript "wait-for-seafile" ''
    for _attempt in $(${pkgs.coreutils}/bin/seq 1 180); do
      if ${lib.getExe pkgs.curl} \
        --fail \
        --silent \
        --output /dev/null \
        --max-time 2 \
        --header ${lib.escapeShellArg "Host: ${driveHost}"} \
        http://127.0.0.1:3110/; then
        exit 0
      fi
      ${pkgs.coreutils}/bin/sleep 1
    done

    exit 1
  '';
  mediaUnitConfig = {
    RequiresMountsFor = dataRoot;
    ConditionPathExists = mediaReady;
  };
in
{
  sops = {
    age = {
      keyFile = "/home/nomig/.config/sops/age/keys.txt";
      generateKey = false;
    };

    secrets = {
      "chariot/cloudflare-dns-token" = {
        sopsFile = ../../secrets/chariot/cloudflare-dns-token.sops;
        format = "binary";
        mode = "0400";
      };
      "chariot/tailscale-auth-key" = {
        sopsFile = ../../secrets/chariot/tailscale-auth-key.sops;
        format = "binary";
        mode = "0400";
      };
      "chariot/seafile.env" = {
        sopsFile = ../../secrets/chariot/seafile.env.sops;
        format = "binary";
        mode = "0400";
      };
      "chariot/seafile-mysql.env" = {
        sopsFile = ../../secrets/chariot/seafile-mysql.env.sops;
        format = "binary";
        mode = "0400";
      };
      "chariot/openssh/ssh_host_ed25519_key" = {
        sopsFile = ../../secrets/chariot/ssh-host-ed25519-key.sops;
        format = "binary";
        mode = "0400";
      };
      "chariot/openssh/ssh_host_ecdsa_key" = {
        sopsFile = ../../secrets/chariot/ssh-host-ecdsa-key.sops;
        format = "binary";
        mode = "0400";
      };
      "chariot/openssh/ssh_host_rsa_key" = {
        sopsFile = ../../secrets/chariot/ssh-host-rsa-key.sops;
        format = "binary";
        mode = "0400";
      };
    };
  };

  systemSettings = {
    fish.enable = true;
    jellyfin = {
      enable = true;
      openFirewall = false;
      stateRoot = mediaStateRoot;
      libraryDirectories = [
        "${dataRoot}/Media"
        "${dataRoot}/Media/Movies"
        "${dataRoot}/Media/Shows"
      ];
    };
    openrgb = {
      enable = true;
      startupProfile = "all-off";
    };
  };

  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = 10;
  };
  boot.loader.efi.canTouchEfiVariables = true;

  networking = {
    hostName = "chariot";
    networkmanager.enable = true;
    nftables.enable = true;

    firewall = {
      enable = true;
      backend = "nftables";

      # Tailscale remains the remote-access path, but trusted LAN clients can
      # reach SSH and the user-facing service ports directly.
      extraInputRules = ''
        ip saddr ${lanSubnet} tcp dport { 22, 631, 3000, 3100, 5055, 6767, 7878, 8096, 8920, 8989, 9091, 9696 } accept
        ip saddr ${lanSubnet} udp dport 5353 accept
      '';
    };
  };

  time.timeZone = "UTC";
  i18n.defaultLocale = "en_US.UTF-8";

  # Keep local recovery possible without waiting for an interactive login.
  services.getty.autologinUser = "nomig";

  nixpkgs.config.allowUnfree = true;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  users.users.nomig = {
    isNormalUser = true;
    description = "Nuno Ramos";
    uid = 1000;
    extraGroups = [
      "docker"
      "lpadmin"
      "networkmanager"
      "wheel"
    ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINfSc6o1n3wa2I1lmEuEleV+jfZBJU2uuFXTLes/PFXP home-server"
    ];
  };
  # Keep persistent Gitea ownership stable across root-disk reinstalls.
  users.users.gitea.uid = 989;
  users.groups.gitea.gid = 989;

  services.openssh = {
    enable = true;
    generateHostKeys = false;
    openFirewall = false;
    hostKeys = [
      {
        path = config.sops.secrets."chariot/openssh/ssh_host_ed25519_key".path;
        type = "ed25519";
      }
      {
        path = config.sops.secrets."chariot/openssh/ssh_host_ecdsa_key".path;
        type = "ecdsa";
      }
      {
        path = config.sops.secrets."chariot/openssh/ssh_host_rsa_key".path;
        type = "rsa";
        bits = 3072;
      }
    ];
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  # Tailscale Services give every application a stable MagicDNS name and
  # tailnet-only HTTPS endpoint while keeping the real listeners local.
  services.tailscale = {
    enable = true;
    openFirewall = true;
    authKeyFile = tailscaleAuthKey;
    extraUpFlags = [ "--advertise-tags=tag:server" ];
    extraDaemonFlags = [ "--state=${tailscaleStateDir}/tailscaled.state" ];

    serve = {
      enable = true;
      services = {
        git = {
          advertised = true;
          endpoints."tcp:443" = "tcp://127.0.0.1:443";
        };
        drive = {
          advertised = true;
          endpoints."tcp:443" = "tcp://127.0.0.1:443";
        };
        jellyfin = {
          advertised = true;
          endpoints."tcp:443" = "tcp://127.0.0.1:443";
        };
        jellyseerr = {
          advertised = true;
          endpoints."tcp:443" = "tcp://127.0.0.1:443";
        };
        media = {
          advertised = true;
          endpoints."tcp:443" = "tcp://127.0.0.1:${toString mediaAdminPort}";
        };
        printer = {
          advertised = true;
          endpoints."tcp:631" = "tcp://127.0.0.1:631";
        };
        ssh.endpoints."tcp:22" = "tcp://127.0.0.1:22";
      };
    };
  };

  security.acme = {
    acceptTerms = true;
    defaults.email = "nmiguel123@gmail.com";
    certs =
      lib.genAttrs
        (
          [
            driveHost
            gitHost
            jellyfinHost
            jellyseerrHost
          ]
          ++ lib.attrNames mediaAdminApps
        )
        (_host: {
          dnsProvider = "cloudflare";
          credentialFiles.CF_DNS_API_TOKEN_FILE = cloudflareDnsToken;
        });
  };

  services.caddy = {
    enable = true;
    dataDir = "${dataRoot}/services/caddy";
    openFirewall = false;

    virtualHosts = {
      ${gitHost} = {
        listenAddresses = [ "127.0.0.1" ];
        useACMEHost = gitHost;
        extraConfig = ''
          reverse_proxy 127.0.0.1:3000
        '';
      };
      ${driveHost} = {
        listenAddresses = [ "127.0.0.1" ];
        useACMEHost = driveHost;
        extraConfig = ''
          reverse_proxy 127.0.0.1:3100 {
            header_up Host {host}
            header_up X-Real-IP {remote_host}
            flush_interval -1
          }
        '';
      };
      ${jellyfinHost} = {
        listenAddresses = [ "127.0.0.1" ];
        useACMEHost = jellyfinHost;
        extraConfig = ''
          reverse_proxy 127.0.0.1:8096
        '';
      };
      ${jellyseerrHost} = {
        listenAddresses = [ "127.0.0.1" ];
        useACMEHost = jellyseerrHost;
        extraConfig = ''
          reverse_proxy 127.0.0.1:5055
        '';
      };
    }
    // lib.mapAttrs' (
      host: port:
      lib.nameValuePair "${host}:${toString mediaAdminPort}" {
        listenAddresses = [ "127.0.0.1" ];
        useACMEHost = host;
        extraConfig = ''
          reverse_proxy 127.0.0.1:${toString port}
        '';
      }
    ) mediaAdminApps;
  };

  # Transcode on the RTX 3060. Without `forceEncodingConfig` this only applies to
  # a new Jellyfin; with it, changes on the dashboard's transcoding page are
  # overwritten at the next start.
  services.jellyfin = {
    forceEncodingConfig = true;
    hardwareAcceleration = {
      enable = true;
      type = "nvenc";
      device = "/dev/nvidia0";
    };
    transcoding = {
      enableHardwareEncoding = true;
      # What the GPU decodes; the CPU takes the rest.
      hardwareDecodingCodecs = {
        av1 = true;
        h264 = true;
        hevc = true;
        hevc10bit = true;
        vc1 = true;
        vp8 = true;
        vp9 = true;
      };
    };
  };

  services.gitea = {
    enable = true;
    package = pkgs.gitea;
    appName = "Gitea";
    stateDir = giteaStateDir;
    customDir = "${giteaStateDir}/gitea";
    repositoryRoot = "${giteaStateDir}/git/repositories";

    database = {
      type = "postgres";
      createDatabase = true;
    };

    lfs = {
      enable = true;
      contentDir = "${giteaStateDir}/git/lfs";
    };

    dump = {
      enable = true;
      interval = "daily";
      backupDir = "${dataRoot}/backups/gitea";
      type = "tar.zst";
    };

    settings = {
      server = {
        APP_DATA_PATH = "${giteaStateDir}/gitea";
        HTTP_ADDR = "0.0.0.0";
        HTTP_PORT = 3000;
        ROOT_URL = "https://${gitHost}/";
        DISABLE_SSH = true;
        START_SSH_SERVER = false;
        OFFLINE_MODE = true;
      };

      "repository.local".LOCAL_COPY_PATH = "${giteaStateDir}/gitea/tmp/local-repo";
      "repository.upload".TEMP_PATH = "${giteaStateDir}/gitea/uploads";
      indexer.ISSUE_INDEXER_PATH = "${giteaStateDir}/gitea/indexers/issues.bleve";
      session = {
        # Direct LAN access uses HTTP; the source-restricted firewall rule is
        # the security boundary for that path.
        COOKIE_SECURE = false;
        PROVIDER = "file";
        PROVIDER_CONFIG = "${giteaStateDir}/gitea/sessions";
      };
      picture = {
        AVATAR_UPLOAD_PATH = "${giteaStateDir}/gitea/avatars";
        REPOSITORY_AVATAR_UPLOAD_PATH = "${giteaStateDir}/gitea/repo-avatars";
      };
      attachment.PATH = "${giteaStateDir}/gitea/attachments";
      log = {
        MODE = "console";
        LEVEL = "Info";
        ROOT_PATH = "${giteaStateDir}/gitea/log";
      };
      security = {
        REVERSE_PROXY_LIMIT = 1;
        PASSWORD_HASH_ALGO = "pbkdf2";
      };
      service = {
        DISABLE_REGISTRATION = true;
        REQUIRE_SIGNIN_VIEW = false;
        REGISTER_EMAIL_CONFIRM = false;
        ENABLE_NOTIFY_MAIL = false;
        ALLOW_ONLY_EXTERNAL_REGISTRATION = false;
        ENABLE_CAPTCHA = false;
        DEFAULT_KEEP_EMAIL_PRIVATE = false;
        DEFAULT_ALLOW_CREATE_ORGANIZATION = true;
        DEFAULT_ENABLE_TIMETRACKING = true;
        NO_REPLY_ADDRESS = "noreply.localhost";
      };
      openid = {
        ENABLE_OPENID_SIGNIN = true;
        # DISABLE_REGISTRATION does not cover sign-ups through OpenID.
        ENABLE_OPENID_SIGNUP = false;
      };
      "repository.pull-request".DEFAULT_MERGE_STYLE = "merge";
      "repository.signing".DEFAULT_TRUST_MODEL = "committer";
    };
  };

  services.postgresql = {
    package = postgresPackage;
    dataDir = postgresDataDir;
  };

  services.postgresqlBackup = {
    enable = true;
    backupAll = false;
    databases = [ "gitea" ];
    location = "${dataRoot}/backups/postgresql";
    compression = "zstd";
  };

  # Seafile was removed from nixpkgs as unmaintained. Keep the upstream stack
  # declarative and pin every image to its last known pre-migration digest.
  virtualisation.oci-containers = {
    backend = "docker";
    containers = {
      seafile-mysql = {
        image = "docker.io/library/mariadb@sha256:4045aba619003d93b5dc834e89e6815ba078d2cb3ff0a26f316ab5d7eab35093";
        environmentFiles = [ seafileMysqlSecretEnv ];
        environment = {
          MYSQL_LOG_CONSOLE = "true";
          MARIADB_AUTO_UPGRADE = "1";
        };
        volumes = [ "${seafileMysqlDataDir}:/var/lib/mysql" ];
        networks = [ "seafile-net" ];
        extraOptions = [
          "--network-alias=seafile-db"
          "--health-cmd=/usr/local/bin/healthcheck.sh --connect --mariadbupgrade --innodb_initialized"
          "--health-interval=20s"
          "--health-start-period=30s"
          "--health-timeout=5s"
          "--health-retries=10"
        ];
      };

      seafile-memcached = {
        image = "docker.io/library/memcached@sha256:56a39bd5c2d5c0a656d0aca25ad5b0d8cd40b7050d2805b58a04194a16d3953b";
        entrypoint = "memcached";
        cmd = [
          "-m"
          "256"
        ];
        networks = [ "seafile-net" ];
        extraOptions = [ "--network-alias=memcached" ];
      };

      seafile = {
        image = "docker.io/seafileltd/seafile-mc@sha256:8d0dd6b682c12cb0e1d4f1f73ba223b0176e9e3d43805408a2f631706e9c10e8";
        dependsOn = [
          "seafile-mysql"
          "seafile-memcached"
        ];
        environmentFiles = [ seafileSecretEnv ];
        environment = {
          DB_HOST = "seafile-db";
          DB_PORT = "3306";
          DB_USER = "seafile";
          SEAFILE_MYSQL_DB_CCNET_DB_NAME = "ccnet_db";
          SEAFILE_MYSQL_DB_SEAFILE_DB_NAME = "seafile_db";
          SEAFILE_MYSQL_DB_SEAHUB_DB_NAME = "seahub_db";
          TIME_ZONE = "Etc/UTC";
          SEAFILE_SERVER_HOSTNAME = driveHost;
          SEAFILE_SERVER_PROTOCOL = "https";
          SITE_ROOT = "/";
          NON_ROOT = "false";
          SEAFILE_LOG_TO_STDOUT = "false";
          ENABLE_SEADOC = "false";
          SEADOC_SERVER_URL = "https://${driveHost}/sdoc-server";
        };
        ports = [ "127.0.0.1:3110:80" ];
        volumes = [ "${seafileDataDir}:/shared" ];
        networks = [ "seafile-net" ];
      };
    };
  };

  systemd.services.seafile-network = {
    description = "Create the Seafile container network";
    wantedBy = [ "multi-user.target" ];
    before = [
      "docker-seafile-mysql.service"
      "docker-seafile-memcached.service"
      "docker-seafile.service"
    ];
    after = [ "docker.service" ];
    requires = [ "docker.service" ];
    script = ''
      if ! ${pkgs.docker}/bin/docker network inspect seafile-net >/dev/null 2>&1; then
        ${pkgs.docker}/bin/docker network create seafile-net
      fi
    '';
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
  };

  # Keep Docker's published port private. The socket proxy makes Seafile's LAN
  # traffic pass through the host input firewall before reaching the container.
  systemd.sockets.seafile-lan-proxy = {
    description = "Seafile LAN proxy socket";
    wantedBy = [ "sockets.target" ];
    listenStreams = [ "0.0.0.0:3100" ];
  };

  systemd.services = {
    chariot-persistent-directories = {
      description = "Create Chariot directories on the persistent data disk";
      wantedBy = [ "multi-user.target" ];
      before = [
        "caddy.service"
        "gitea.service"
        "postgresql.service"
        "sshd.service"
        "jellyfin.service"
        "seerr.service"
        "radarr.service"
        "prowlarr.service"
        "bazarr.service"
        "transmission.service"
        "sonarr.service"
        "flaresolverr.service"
        "tailscaled.service"
        "tailscaled-autoconnect.service"
        "tailscale-serve.service"
      ];
      unitConfig.RequiresMountsFor = dataRoot;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        ${pkgs.coreutils}/bin/install -d -m 0755 -o root -g root ${dataRoot}/services
        ${pkgs.coreutils}/bin/install -d -m 0750 -o caddy -g caddy ${dataRoot}/services/caddy
        ${pkgs.coreutils}/bin/install -d -m 0700 -o root -g root ${tailscaleStateDir}
        ${pkgs.coreutils}/bin/install -d -m 0700 -o postgres -g postgres ${postgresDataDir}
        ${pkgs.coreutils}/bin/install -d -m 0750 -o gitea -g gitea ${giteaStateDir} ${giteaStateDir}/git
        ${pkgs.coreutils}/bin/install -d -m 0755 -o root -g root ${mediaStateRoot}
        ${pkgs.coreutils}/bin/install -d -m 0700 -o root -g root ${mediaStateRoot}/prowlarr
        ${pkgs.coreutils}/bin/install -d -m 0711 -o root -g root ${dataRoot}/backups
        ${pkgs.coreutils}/bin/install -d -m 0750 -o gitea -g gitea ${dataRoot}/backups/gitea
        ${pkgs.coreutils}/bin/install -d -m 0700 -o postgres -g postgres ${dataRoot}/backups/postgresql
      '';
    };

    sshd = {
      unitConfig.ConditionFileNotEmpty = sshHostKeyFiles;
    };
    caddy = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig.RequiresMountsFor = dataRoot;
    };
    tailscaled = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig.RequiresMountsFor = dataRoot;
    };
    tailscaled-autoconnect = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig = {
        RequiresMountsFor = dataRoot;
        ConditionFileNotEmpty = tailscaleAuthKey;
      };
    };
    tailscale-serve = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig.RequiresMountsFor = dataRoot;
      # Tailscale remembers the previous settings and refuses to change the type of
      # a port, such as from http to tcp. Start from an empty configuration instead.
      serviceConfig.ExecStartPre = "${lib.getExe config.services.tailscale.package} serve reset";
    };
    gitea = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig = {
        RequiresMountsFor = dataRoot;
        ConditionPathExists = giteaReady;
        ConditionFileNotEmpty = giteaRequiredFiles;
      };
    };
    postgresql = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig.ConditionPathExists = postgresReady;
    };
    postgresql-setup.unitConfig.ConditionPathExists = postgresReady;
    gitea-dump.unitConfig = {
      RequiresMountsFor = dataRoot;
      ConditionPathExists = giteaReady;
    };
    postgresqlBackup-gitea.unitConfig = {
      RequiresMountsFor = dataRoot;
      ConditionPathExists = [
        giteaReady
        postgresReady
      ];
    };

    jellyfin = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig = mediaUnitConfig;
      # NVENC also needs these; the module only allows /dev/nvidia0.
      serviceConfig.DeviceAllow = [
        "char-nvidiactl rw"
        "char-nvidia-uvm rw"
      ];
    };
    seerr = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig = mediaUnitConfig;
    };
    radarr = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig = mediaUnitConfig;
    };
    prowlarr = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig = mediaUnitConfig;
    };
    bazarr = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig = mediaUnitConfig;
    };
    transmission = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig = mediaUnitConfig;
    };
    sonarr = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig = mediaUnitConfig;
    };
    flaresolverr = {
      after = [ persistentDirectoriesService ];
      requires = [ persistentDirectoriesService ];
      unitConfig = mediaUnitConfig;
    };

    docker-seafile-mysql = {
      after = [ "seafile-network.service" ];
      requires = [ "seafile-network.service" ];
      unitConfig = seafileUnitConfig;
      serviceConfig.Restart = lib.mkForce "always";
    };
    docker-seafile-memcached = {
      after = [ "seafile-network.service" ];
      requires = [ "seafile-network.service" ];
      unitConfig = seafileUnitConfig;
      serviceConfig.Restart = lib.mkForce "always";
    };
    docker-seafile = {
      after = [ "seafile-network.service" ];
      requires = [ "seafile-network.service" ];
      unitConfig = seafileUnitConfig;
      serviceConfig = {
        ExecStartPre = lib.mkAfter [ waitForSeafileMysql ];
        ExecStartPost = [ waitForSeafile ];
        Restart = lib.mkForce "always";
      };
    };
    seafile-lan-proxy = {
      description = "Proxy LAN connections to Seafile's loopback listener";
      after = [ "docker-seafile.service" ];
      requires = [ "docker-seafile.service" ];
      serviceConfig = {
        ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd 127.0.0.1:3110";
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
      };
    };
  };

  services.avahi = {
    enable = true;
    openFirewall = false;
    settings = {
      server = {
        allow-interfaces = [ lanInterface ];
        use-ipv6 = false;
      };
      publish = {
        disable-publishing = false;
        disable-user-service-publishing = false;
        publish-addresses = true;
      };
    };
  };

  services.printing = {
    enable = true;
    drivers = [ pkgs.hplipWithPlugin ];
    listenAddresses = [ "*:631" ];
    # Network access is restricted by nftables and the Tailscale Service ACL.
    allowFrom = [ "all" ];
    browsing = true;
    browsed.enable = false;
    defaultShared = true;
    openFirewall = false;
    extraConf = ''
      ServerAlias printer.heron-kingsnake.ts.net
    '';
  };

  hardware.printers.ensurePrinters = [
    {
      name = "HP_LaserJet_MFP_M28-M31";
      description = "HP LaserJet MFP M28-M31";
      deviceUri = "usb://HP/LaserJet%20MFP%20M28-M31?serial=VNC6305593";
      model = "drv:///hp/hpcups.drv/hp-laserjet_mfp_m28-m31.ppd";
    }
  ];

  services.fstrim.enable = true;
  services.smartd = {
    enable = true;
    autodetect = true;
  };

  environment.systemPackages = with pkgs; [
    borgbackup
    dmidecode
    git
    smartmontools
    vim
    wget
  ];

  system.stateVersion = "26.05";
}
