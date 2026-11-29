{
  enable = false;
  os =
    { pkgs, userSettings, ... }:
    {
      systemd.services.gpg-agent-sleep = {
        description = "Clear the gpg-agent passphrase cache before system sleep";
        wantedBy = [ "sleep.target" ];
        before = [ "sleep.target" ];
        unitConfig.StopWhenUnneeded = true;
        serviceConfig.Type = "oneshot";
        script = ''
          ${pkgs.coreutils}/bin/timeout 20 ${pkgs.systemd}/bin/systemctl --user --machine=${userSettings.username}@.host start --wait gpg-agent-lock.service || true
        '';
      };
    };
  home =
    { pkgs, ... }:
    let
      gopassJsonapiWrapper = pkgs.writeShellScript "gopass-jsonapi-wrapper" ''
        if [ -t 0 ]; then
          export GPG_TTY="$(${pkgs.coreutils}/bin/tty)"
        fi
        exec ${pkgs.gopass-jsonapi}/bin/gopass-jsonapi listen "$@"
      '';
      gopassJsonapiHost = pkgs.runCommand "gopass-jsonapi-native-host" { } ''
        mkdir -p $out/lib/mozilla/native-messaging-hosts
        cat > $out/lib/mozilla/native-messaging-hosts/com.justwatch.gopass.json <<'EOF'
        {
          "name": "com.justwatch.gopass",
          "description": "gopass wrapper to search and return passwords",
          "path": "${gopassJsonapiWrapper}",
          "type": "stdio",
          "allowed_extensions": [
            "{eec37db0-22ad-4bf1-9068-5ae08df8c7e9}"
          ]
        }
        EOF
      '';
    in
    {
      home.packages = with pkgs; [
        gopass
        gopass-jsonapi
        gnupg
        pinentry-qt
        (writeShellScriptBin "gopass-lock" ''
          exec ${pkgs.systemd}/bin/systemctl --user start gpg-agent-lock.service
        '')
      ];
      services.gpg-agent = {
        enable = true;
        pinentry.package = pkgs.pinentry-qt;
        defaultCacheTtl = 300;
        maxCacheTtl = 600;
      };

      systemd.user.services.gpg-agent-lock = {
        Unit.Description = "Clear the gpg-agent passphrase cache";
        Service = {
          Type = "oneshot";
          ExecStart = "${pkgs.bash}/bin/bash -c '${pkgs.gnupg}/bin/gpgconf --kill gpg-agent || true'";
        };
      };

      systemd.user.services.gopass-secret-service = {
        Unit = {
          Description = "gopass Secret Service D-Bus daemon";
          Documentation = [
            "https://github.com/gopasspw/gopass/blob/master/docs/commands/secret-service.md"
          ];
          Wants = [ "gpg-agent.socket" ];
          After = [
            "graphical-session.target"
            "gpg-agent.socket"
          ];
          PartOf = [ "graphical-session.target" ];
        };
        Service = {
          Type = "dbus";
          BusName = "org.freedesktop.secrets";
          ExecStart = "${pkgs.gopass}/bin/gopass secret-service serve --replace";
          Restart = "on-failure";
        };
        Install.WantedBy = [ "graphical-session.target" ];
      };

      xdg.dataFile."dbus-1/services/org.freedesktop.secrets.service".text = ''
        [D-BUS Service]
        Name=org.freedesktop.secrets
        Exec=${pkgs.gopass}/bin/gopass secret-service serve --replace
        SystemdService=gopass-secret-service.service
      '';
      programs.zen-browser = {
        nativeMessagingHosts = [ gopassJsonapiHost ];
        policies.ExtensionSettings."{eec37db0-22ad-4bf1-9068-5ae08df8c7e9}" = {
          installation_mode = "force_installed";
          install_url = "https://addons.mozilla.org/firefox/downloads/latest/gopass-bridge/latest.xpi";
        };
      };
    };
}
