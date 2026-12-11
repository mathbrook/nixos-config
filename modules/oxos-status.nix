{
  pkgs,
  ...
}:
let
  # How far back the "Team" sections (others' PRs, merges, branches) look,
  # and how many items each may list. Override for one run with
  # `OXOS_STATUS_TEAM_DAYS=7 OXOS_STATUS_TEAM_MAX=60 oxos-status force`.
  teamWindowDays = 3;
  teamMaxItems = 40;

  # Daily briefing on mcx-monorepo PRs, branches and Jira, written by Claude
  # from facts the script gathers. Reports land in ~/.local/state/oxos-status.
  oxosStatus = pkgs.writeShellApplication {
    name = "oxos-status";
    runtimeInputs = with pkgs; [
      claude-code
      nodejs # claude code plugin lifecycle hooks
      gh
      git
      openssh
      jq
      libnotify
      coreutils
      findutils
      gawk
      gnugrep
      gnused
    ];
    runtimeEnv.OXOS_STATUS_PROMPT = ./oxos-status/prompt.md;
    text = ''
      : "''${OXOS_STATUS_TEAM_DAYS:=${toString teamWindowDays}}"
      : "''${OXOS_STATUS_TEAM_MAX:=${toString teamMaxItems}}"
    ''
    + builtins.readFile ./oxos-status/oxos-status.sh;
  };
in
{
  home.packages = [ oxosStatus ];

  systemd.user.services.oxos-status = {
    Unit = {
      Description = "Daily OXOS PR/branch/Jira briefing";
      After = [
        "graphical-session.target"
        "network-online.target"
      ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      # The script skips the run if today's report already exists, so the
      # login trigger and the morning trigger produce one report a day.
      ExecStart = "${oxosStatus}/bin/oxos-status run";
      TimeoutStartSec = "15min";
    };
  };

  systemd.user.timers.oxos-status = {
    Unit.Description = "OXOS briefing shortly after login and each weekday morning";
    Timer = {
      OnStartupSec = "3min";
      OnCalendar = "Mon..Fri 08:30";
      # Fire on next login if the machine was asleep at the scheduled time.
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
