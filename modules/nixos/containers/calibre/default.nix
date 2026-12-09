{ config, pkgs, lib, ... }:

# ------------------------------------------------------------------
# services/calibre/default.nix
#
# Calibre news container: each recipe runs on its own schedule, is
# converted to EPUB and emailed to a Kindle. Recipes can be Calibre's
# built-in ones (by title) or your own files in ./recipes.
#
# Useful commands (from the host):
#   sudo nixos-container run calibre -- ebook-convert --list-recipes
#   sudo nixos-container run calibre -- systemctl list-timers 'calibre-news-*'
#   sudo nixos-container run calibre -- systemctl start calibre-news@economist
#   sudo journalctl -M calibre -u calibre-news@economist
# ------------------------------------------------------------------

let
  # Pinned so the bind-mounted state directory has the same owner on
  # the host and inside the container.
  calibreUid = 2010;
  calibreGid = 2010;

  # Calibre from the HOST's pkgs, which includes the camoufox overlay
  # (overlays/calibre-camoufox.nix, enabled for forge in flake.nix).
  # The container's own `pkgs` may not include host overlays, so use
  # this instead of pkgs.calibre inside the container.
  calibrePkg = pkgs.calibre;

  schedules = {
    # reuters                   = { at = "*-*-* 05:30:00"; };
    # bloomberg                 = { at = "*-*-* 06:00:00"; };
    # financial_times           = { at = "*-*-* 06:00:00"; }; 
    nytfeeds                  = { at = "*-*-* 06:00:00";
                                   options = [
                                    "comp:yes"                    # compress images
                                    "res:mediumThreeByTwo440"     # smaller image size
                                  ]; 
                                };
    strategist                = { at = "Mon,Wed,Fri 05:50:00";
                                options = [ "days:4" ];
                              };

    economist                 = { at = "Sat 06:10:00"; };
    bloomberg-business-week   = { at = "Sat 06:20:00"; };
    new_scientist_mag         = { at = "Sat 06:30:00"; };
    the_saturday_paper        = { at = "Sat 06:40:00"; };
    adfnews                   = { at = "Sat 06:50:00";
                                  options = [ "days:7" ];
                                };
    # nature                    = { at = "Sat 06:20:00"; };

    # Custom copy with smaller images — needs recipes/nature.recipe:
    # nature  = { at = "Thu 06:00:00"; };
  };

  isBuiltin = s: s ? builtin;

  recipeDir = ./recipes;
  haveRecipeDir = builtins.pathExists recipeDir;

  recipeFiles =
    if haveRecipeDir
    then builtins.attrNames (builtins.readDir recipeDir)
    else [ ];

  hasRecipeFile = name: builtins.elem "${name}.recipe" recipeFiles;

  # The first argument ebook-convert gets for each short name.
  # "Title.recipe" with no such file makes Calibre use the built-in.
  sourceFor = name: s:
    if isBuiltin s
    then "${s.builtin}.recipe"
    else "/etc/calibre/recipes/${name}.recipe";

  # Recipe files in ./recipes that no schedule uses.
  unusedFiles = builtins.filter
    (file:
      let m = builtins.match "(.*)\\.recipe" file;
      in m != null && (
        let n = builtins.head m;
        in !(schedules ? ${n}) || isBuiltin schedules.${n}
      ))
    recipeFiles;
in
{
  # ------------------------------------------------------------
  # Host side
  # ------------------------------------------------------------

  systemd.tmpfiles.rules = [
    "d /var/lib/calibre         0750 ${toString calibreUid} ${toString calibreGid} -"
    "d /var/lib/calibre-secrets 0700 root root -"
  ];

  containers.calibre = {
    autoStart = true;

    privateNetwork = true;

    hostAddress = "192.168.100.1";
    localAddress = "192.168.100.7";

    bindMounts = {
      "/var/lib/calibre" = {
        hostPath = "/var/lib/calibre";
        isReadOnly = false;
      };

      "/run/secrets/calibre-smtp.env" = {
        hostPath = "/var/lib/calibre-secrets/smtp.env";
        isReadOnly = true;
      };

      "/run/secrets/calibre-recipes.env" = {
        hostPath = "/var/lib/calibre-secrets/recipes.env";
        isReadOnly = true;
      };
    };

    config = { config, pkgs, lib, ... }: {

      # ------------------------------------------------------------
      # Sanity checks
      #
      # A custom schedule with no recipe file fails the build.
      # Unused recipe files only warn.
      # ------------------------------------------------------------

      assertions = lib.mapAttrsToList
        (name: s: {
          assertion = isBuiltin s || hasRecipeFile name;
          message = "calibre: schedule '${name}' has no builtin title and no recipes/${name}.recipe";
        })
        schedules;

      warnings = map
        (file: "calibre: recipes/${file} is not used by any custom schedule")
        unusedFiles;

      # ------------------------------------------------------------
      # Recipes
      #
      # /etc/calibre/recipes  -> your ./recipes folder (if it exists)
      # /etc/calibre/sources/<name> -> what ebook-convert should run
      # ------------------------------------------------------------

      environment.etc =
        lib.optionalAttrs haveRecipeDir {
          "calibre/recipes".source = recipeDir;
        }
        // lib.mapAttrs'
          (name: s: lib.nameValuePair "calibre/sources/${name}" {
            text = sourceFor name s;
          })
          schedules
        # One recipe-specific option per line (empty if none).
        // lib.mapAttrs'
          (name: s: lib.nameValuePair "calibre/options/${name}" {
            text = lib.concatMapStrings (o: o + "\n") (s.options or [ ]);
          })
          schedules;

      environment.systemPackages = [
        calibrePkg
      ];

      # ------------------------------------------------------------
      # Camoufox support
      #
      # Recipes that use Calibre's browser automation (e.g. Reuters)
      # make Calibre download a generic-Linux Camoufox (Firefox) into
      # ~/.local/share/calibre-dbin. nix-ld lets that binary start on
      # NixOS; these are the libraries Firefox loads. If the log says
      # a .so is missing, add the package that provides it.
      # ------------------------------------------------------------

      programs.nix-ld = {
        enable = true;
        libraries = with pkgs; [
          stdenv.cc.cc.lib zlib
          glib gtk3 dbus dbus-glib atk cairo pango gdk-pixbuf
          freetype fontconfig expat
          libGL mesa libdrm libxkbcommon wayland
          alsa-lib libpulseaudio pciutils
          xorg.libX11 xorg.libXcomposite xorg.libXdamage xorg.libXext
          xorg.libXfixes xorg.libXrandr xorg.libXrender xorg.libXtst
          xorg.libXi xorg.libXcursor xorg.libxcb
        ];
      };

      # Headless Firefox still needs at least one font to render pages.
      fonts.packages = [ pkgs.dejavu_fonts ];

      # ------------------------------------------------------------
      # User
      # ------------------------------------------------------------

      users.groups.calibre.gid = calibreGid;

      users.users.calibre = {
        isSystemUser = true;
        uid = calibreUid;
        group = "calibre";
        home = "/var/lib/calibre";
        createHome = false; # bind mount + host tmpfiles own this
      };

      # ------------------------------------------------------------
      # News download + delivery (template unit)
      #
      # calibre-news@<name>.service fetches and sends one recipe.
      #
      # Idempotent per day:
      #   - the issue is only converted if today's EPUB doesn't exist
      #   - it is only emailed if there's no matching .sent marker
      # so re-running after a partial failure only redoes what failed.
      # ------------------------------------------------------------

      systemd.services."calibre-news@" = {
        description = "Download and deliver Calibre news: %i";

        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];

        path = [ calibrePkg pkgs.coreutils pkgs.findutils pkgs.gnugrep pkgs.gnused ];

        environment = {
          HOME = "/var/lib/calibre";
          XDG_CACHE_HOME = "/var/lib/calibre/.cache";
          XDG_CONFIG_HOME = "/var/lib/calibre/.config";
          # Calibre is a Qt app; no display in the container.
          QT_QPA_PLATFORM = "offscreen";

          # Let the Camoufox (Firefox) that Calibre downloads run via
          # nix-ld. Services don't read login-shell variables, so the
          # values programs.nix-ld sets are repeated here.
          NIX_LD = "/run/current-system/sw/share/nix-ld/lib/ld.so";
          NIX_LD_LIBRARY_PATH = "/run/current-system/sw/share/nix-ld/lib";
        };

        scriptArgs = "%i";

        serviceConfig = {
          Type = "oneshot";
          User = "calibre";
          Group = "calibre";
          EnvironmentFile = [
            "/run/secrets/calibre-smtp.env"
            # Leading "-" = optional; the service still starts if absent.
            "-/run/secrets/calibre-recipes.env"
          ];

          # Run from an empty directory so a stray file can never
          # shadow a built-in "Title.recipe".
          WorkingDirectory = "/var/empty";

          # Some recipes (Economist, Bloomberg) are slow.
          TimeoutStartSec = "1h";

          # Light hardening.
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ReadWritePaths = [ "/var/lib/calibre" ];
        };

        script = ''
          set -euo pipefail

          name="$1"
          source_file="/etc/calibre/sources/$name"

          if [ ! -f "$source_file" ]; then
            echo "!! '$name' is not in schedules" >&2
            exit 1
          fi

          source="$(cat "$source_file")"

          case "$source" in
            /*)
              echo "==> $name: custom recipe $source"
              ;;
            *)
              title="''${source%.recipe}"
              echo "==> $name: built-in recipe '$title'"
              # Catch typos early with a helpful hint. Non-fatal:
              # ebook-convert gives the final verdict. The list is
              # captured first so grep -q can't break the pipe.
              recipe_list="$(ebook-convert --list-recipes 2>/dev/null \
                | sed 's/^[[:space:]]*//')" || true
              if ! grep -Fxq -- "$title" <<<"$recipe_list"; then
                echo "!! '$title' not found in --list-recipes. Close matches:" >&2
                grep -iF -- "$(printf '%s' "$title" | sed 's/^The //' | cut -d' ' -f1)" \
                  <<<"$recipe_list" | head -n 10 >&2 || true
              fi
              ;;
          esac

          # Recipe-specific options from schedules.<name>.options.
          opts=()
          if [ -f "/etc/calibre/options/$name" ]; then
            while IFS= read -r opt; do
              [ -n "$opt" ] || continue
              echo "==> $name: option $opt"
              opts+=(--recipe-specific-option "$opt")
            done < "/etc/calibre/options/$name"
          fi

          today="$(date +%F)"
          issues=/var/lib/calibre/issues
          output="$issues/$name-$today.epub"
          mkdir -p "$issues"

          # Look up <NAME>_USERNAME / <NAME>_PASSWORD for this recipe.
          prefix="$(printf '%s' "$name" | tr '[:lower:]-' '[:upper:]_')"
          user_var="''${prefix}_USERNAME"
          pass_var="''${prefix}_PASSWORD"
          auth=()
          if [ -n "''${!user_var:-}" ]; then
            auth=(--username "''${!user_var}" --password "''${!pass_var:-}")
          fi

          if [ ! -s "$output" ]; then
            echo "==> Fetching $name''${auth:+ (with login)}"
            # Write to a temp name so a killed run never leaves a
            # half-written EPUB that looks finished.
            rm -f "$output.part.epub"
            if ! ebook-convert "$source" "$output.part.epub" \
                --output-profile kindle "''${auth[@]}" "''${opts[@]}"; then
              rm -f "$output.part.epub"
              echo "!! $name: ebook-convert failed" >&2
              exit 1
            fi
            mv "$output.part.epub" "$output"
          fi

          if [ ! -e "$output.sent" ]; then
            echo "==> Sending $name"
            calibre-smtp \
              --relay "$SMTP_RELAY" \
              --port "$SMTP_PORT" \
              --encryption-method TLS \
              --username "$SMTP_USER" \
              --password "$SMTP_PASSWORD" \
              --attachment "$output" \
              --subject "$name - $today" \
              "$SMTP_FROM" \
              "$KINDLE_EMAIL" \
              "Your latest news edition."
            touch "$output.sent"
          fi

          # Keep 30 days of this recipe's issues. The [0-9] stops
          # "ap" from matching another recipe like "ap-sport".
          find "$issues" -maxdepth 1 -type f -name "$name-[0-9]*" -mtime +30 -delete
        '';
      };

      # ------------------------------------------------------------
      # One timer per schedule entry.
      # ------------------------------------------------------------

      systemd.timers = lib.mapAttrs'
        (name: s: lib.nameValuePair "calibre-news-${name}" {
          description = "Calibre news schedule: ${name}";
          wantedBy = [ "timers.target" ];

          timerConfig = {
            Unit = "calibre-news@${name}.service";
            OnCalendar = s.at;
            # Run on next boot if the container was down at the time.
            Persistent = true;
            # Spread out recipes that share a time.
            RandomizedDelaySec = "10m";
          };
        })
        schedules;

      time.timeZone = "Australia/Sydney";

      # ------------------------------------------------------------
      # Networking
      #
      # Outbound only (recipe sites + SMTP). Nothing listens.
      # ------------------------------------------------------------

      networking.nftables.enable = true;

      networking.firewall = {
        enable = true;
        allowedTCPPorts = [ ];
      };

      networking.nameservers = [
        "1.1.1.1"
        "9.9.9.9"
      ];

      networking.useHostResolvConf = lib.mkForce false;

      system.stateVersion = "26.05";
    };
  };
}
