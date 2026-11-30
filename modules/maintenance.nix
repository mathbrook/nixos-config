{
  config,
  lib,
  pkgs,
  ...
}:
let
  flakeDir = "${config.home.homeDirectory}/dev/nixos-config";

  # Threshold (percent used) at which the disk nudge fires.
  diskWarnPercent = 85;

  # Inputs worth nagging about. home-manager and nixpkgs are the ones whose
  # staleness actually matters day to day.
  watchedInputs = [
    "nixpkgs"
    "home-manager"
  ];

  # Checks how far behind the locked flake inputs are and notifies if any of
  # them has moved upstream. Deliberately read-only: it never touches
  # flake.lock and never rebuilds, so it can't break a working system.
  updateCheck = pkgs.writeShellApplication {
    name = "nixos-update-check";
    runtimeInputs = with pkgs; [
      nix
      jq
      libnotify
      coreutils
    ];
    text = ''
            set -euo pipefail
            cd "${flakeDir}" || exit 0

            stale=""
            for input in ${lib.concatStringsSep " " watchedInputs}; do
              locked=$(nix flake metadata --json 2>/dev/null \
                | jq -r --arg i "$input" '.locks.nodes[$i].locked.lastModified // empty')
              [ -n "$locked" ] || continue

              age_days=$(( ( $(date +%s) - locked ) / 86400 ))
              if [ "$age_days" -ge 7 ]; then
                stale="$stale$input: $age_days days old"$'\n'
              fi
            done

            if [ -n "$stale" ]; then
              notify-send \
                -a "NixOS" \
                -i software-update-available \
                -u normal \
                "⬆ NixOS inputs are getting stale" \
                "$stale
      Run: nix flake update && nos"
            fi
    '';
  };

  # Warns before the disk is full enough to start failing builds.
  diskCheck = pkgs.writeShellApplication {
    name = "nixos-disk-check";
    runtimeInputs = with pkgs; [
      coreutils
      libnotify
    ];
    text = ''
            set -euo pipefail

            used=$(df --output=pcent / | tail -1 | tr -dc '0-9')
            avail=$(df -h --output=avail / | tail -1 | tr -d ' ')

            if [ "$used" -ge ${toString diskWarnPercent} ]; then
              notify-send \
                -a "NixOS" \
                -i drive-harddisk \
                -u critical \
                "⚠ Disk ''${used}% full" \
                "Only ''${avail} left on /.
      Run: sudo nix-collect-garbage -d"
            fi
    '';
  };
in
{
  home.packages = [
    updateCheck
    diskCheck
  ];

  # Weekly nudge that the flake inputs have drifted. Notify-only by design:
  # this config tracks nixos-unstable with linuxPackages_latest, so an
  # unattended rebuild could break the graphical session mid-week.
  systemd.user.services.nixos-update-check = {
    Unit = {
      Description = "Check whether NixOS flake inputs are stale";
      # notify-send needs the session bus, which only exists once the
      # graphical session is up.
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${updateCheck}/bin/nixos-update-check";
    };
  };

  systemd.user.timers.nixos-update-check = {
    Unit.Description = "Weekly NixOS update nudge";
    Timer = {
      OnCalendar = "Mon 10:00";
      # Fire on next login if the machine was asleep at the scheduled time.
      Persistent = true;
      RandomizedDelaySec = "30m";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  systemd.user.services.nixos-disk-check = {
    Unit = {
      Description = "Warn when the root filesystem is nearly full";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${diskCheck}/bin/nixos-disk-check";
    };
  };

  systemd.user.timers.nixos-disk-check = {
    Unit.Description = "Daily disk usage check";
    Timer = {
      OnCalendar = "daily";
      Persistent = true;
      RandomizedDelaySec = "1h";
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
