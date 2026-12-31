# Alerts about failing disks and failed backups.
#
# ntfy runs on this machine and only the tailnet can reach it, so no third party
# is involved. To set it up, once:
#
#   1. In Tailscale's admin console, define the service `ntfy` with port tcp:443
#      and approve chariot as its host.
#   2. In Cloudflare, add an A record that points ntfy.getthybearings.xyz at the
#      service's IPv4 address, set to "DNS only" like the other services.
#   3. In the ntfy app or a browser, subscribe to the topic `chariot` on
#      https://ntfy.getthybearings.xyz.
#   4. Send a test alert: sudo systemctl start chariot-alert@test
#
# iPhones only show alerts straight away if ntfy.sh may wake them up. That takes
# `upstream-base-url = "https://ntfy.sh"` below, which never sends it the text.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  ntfyHost = "ntfy.getthybearings.xyz";
  listenAddress = "127.0.0.1:2586";

  # Usage: send-alert <title> <message>
  sendAlert = pkgs.writeShellScript "send-alert" ''
    exec ${lib.getExe pkgs.curl} --fail --silent --show-error --output /dev/null \
      --retry 10 --retry-delay 3 --retry-connrefused \
      --header "Title: $1" --header "Priority: high" --data-raw "$2" \
      http://${listenAddress}/chariot
  '';

  # smartd runs this in place of sendmail and describes the problem in variables.
  sendDiskAlert = pkgs.writeShellScript "send-disk-alert" ''
    exec ${sendAlert} "$SMARTD_SUBJECT" "$SMARTD_MESSAGE"$'\n'"$SMARTD_DEVICEINFO"
  '';

  alertOnFailure.onFailure = [ "chariot-alert@%n.service" ];
in
{
  services.ntfy-sh = {
    enable = true;
    settings = {
      base-url = "https://${ntfyHost}";
      listen-http = listenAddress;
      behind-proxy = true;
    };
  };

  # Caddy provides the HTTPS. With an `http://` endpoint, Tailscale would answer in
  # plain HTTP on port 443, and browsers and the app report an SSL error.
  services.tailscale.serve.services.ntfy.endpoints."tcp:443" = "tcp://127.0.0.1:443";

  security.acme.certs.${ntfyHost} = {
    dnsProvider = "cloudflare";
    credentialFiles.CF_DNS_API_TOKEN_FILE = config.sops.secrets."chariot/cloudflare-dns-token".path;
  };

  services.caddy.virtualHosts.${ntfyHost} = {
    listenAddresses = [ "127.0.0.1" ];
    useACMEHost = ntfyHost;
    extraConfig = ''
      reverse_proxy ${listenAddress}
    '';
  };

  services.smartd.notifications.mail = {
    enable = true;
    mailer = sendDiskAlert;
  };

  systemd.services = {
    "chariot-alert@" = {
      description = "Alert that %i failed";
      after = [ "ntfy-sh.service" ];
      serviceConfig = {
        Type = "oneshot";
        DynamicUser = true;
        ExecStart = ''${sendAlert} "chariot: %i failed" "Details: journalctl -u %i"'';
      };
    };

    gitea-dump = alertOnFailure;
    postgresqlBackup-gitea = alertOnFailure;
    # Without smartd there would be no disk alerts either.
    smartd = alertOnFailure;
  };
}
