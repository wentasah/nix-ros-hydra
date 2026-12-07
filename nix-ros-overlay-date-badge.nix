# NixOS module: periodically generate shields.io endpoint badges describing
# the dates of flake inputs (nixpkgs, rosdistro) pinned by nix-ros-overlay.
#
# Enable with:
#   imports = [ ./nix-ros-overlay-date-badge.nix ];
#   services.nix-ros-overlay-date-badge.enable = true;
#
# Badge JSON files are written to
#   <outputDir>/<input>-date-<branch>.json
# for each configured input (nixpkgs and rosdistro by default) and branch
# (master and develop by default), e.g. nixpkgs-date-master.json or
# rosdistro-date-develop.json.

{ config, lib, pkgs, ... }:

let
  cfg = config.services.nix-ros-overlay-date-badge;

  # The badge generator itself, wrapped with its runtime dependencies.
  badgeScript = pkgs.writeShellApplication {
    name = "nix-ros-overlay-date-badge";
    runtimeInputs = with pkgs; [ git jq coreutils ];
    text = builtins.readFile ./nix-ros-overlay-date-badge.sh;
  };

  # Runner that generates a badge for every requested input and branch,
  # reusing a single shared checkout of the overlay, fetched only once.
  runner = pkgs.writeShellApplication {
    name = "nix-ros-overlay-date-badge-all";
    runtimeInputs = [ badgeScript ];
    text = ''
      inputs=(${lib.escapeShellArgs cfg.inputs})
      branches=(${lib.escapeShellArgs cfg.branches})
      no_fetch=
      for branch in "''${branches[@]}"; do
          for input in "''${inputs[@]}"; do
              f="$input-date-$branch.json"
              INPUT="$input" \
              BRANCH="$branch" \
              REPO_DIR="${cfg.stateDir}/nix-ros-overlay" \
              OUT="${cfg.stateDir}/$f" \
              NO_FETCH="$no_fetch" \
              nix-ros-overlay-date-badge
              no_fetch=1

              # Publish badges atomically, so readers never see a half-written file.
              install -m644 "${cfg.stateDir}/$f" "${cfg.outputDir}/$f.tmp"
              mv -f "${cfg.outputDir}/$f.tmp" "${cfg.outputDir}/$f"
          done
      done
    '';
  };
in
{
  options.services.nix-ros-overlay-date-badge = {
    enable = lib.mkEnableOption "periodic nix-ros-overlay input date badge generation";

    inputs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "nixpkgs" "rosdistro" ];
      description = "nix-ros-overlay flake inputs (as named in flake.lock) to generate date badges for.";
    };

    branches = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "master" "develop" ];
      description = "nix-ros-overlay branches to generate badges for.";
    };

    stateDir = lib.mkOption {
      type = lib.types.path;
      default = "/var/lib/nix-ros-overlay-date-badge";
      description = ''
        Directory holding the nix-ros-overlay checkout. Generated badge JSON
        files are written to the <literal>www</literal> subdirectory, suitable
        for serving by a web server.
      '';
    };

    outputDir = lib.mkOption {
      type = lib.types.path;
      default = "${cfg.stateDir}/www";
      defaultText = lib.literalExpression ''"/var/lib/''${stateDirectoryName}/badges"'';
      description = ''
        Where the badge JSON files are published. Point a web server at it and
        reference the files as
        `https://img.shields.io/endpoint?url=<url of the badge JSON>`.
      '';
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "nix-ros-overlay-date-badge";
      description = "User account under which the badge generator runs.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "nix-ros-overlay-date-badge";
      description = "Group under which the badge generator runs.";
    };

    interval = lib.mkOption {
      type = lib.types.str;
      default = "hourly";
      description = "systemd OnCalendar expression controlling how often badges are regenerated.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users = lib.mkIf (cfg.user == "nix-ros-overlay-date-badge") {
      nix-ros-overlay-date-badge = {
        isSystemUser = true;
        group = cfg.group;
        home = cfg.stateDir;
      };
    };

    users.groups = lib.mkIf (cfg.group == "nix-ros-overlay-date-badge") {
      nix-ros-overlay-date-badge = { };
    };

    systemd.tmpfiles.rules = [
      "d ${cfg.stateDir} 0755 ${cfg.user} ${cfg.group} - -"
      "d ${cfg.outputDir} 0755 ${cfg.user} ${cfg.group} - -"
    ];

    systemd.services.nix-ros-overlay-date-badge = {
      description = "Generate nix-ros-overlay input date badges";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];

      serviceConfig = {
        Type = "oneshot";
        User = cfg.user;
        Group = cfg.group;
        WorkingDirectory = cfg.stateDir;
        ExecStart = "${runner}/bin/nix-ros-overlay-date-badge-all";
      };
    };

    systemd.timers.nix-ros-overlay-date-badge = {
      description = "Regenerate nix-ros-overlay input date badges periodically";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = cfg.interval;
        Persistent = true;
      };
    };
  };
}
