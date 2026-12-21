{ pkgs, lib, config, ... }:

# ── Living Worlds — animated wallpaper ─────────────────────────────────────────
# Mark Ferrari's color-cycling pixel art scenes (Living Worlds, 1990s) as the
# desktop background, with each scene's day/night palettes following the real
# sun at locale.latitude / locale.longitude.
#
#   • A different scene every day (all time-of-day scenes, in rotation)
#   • Dawn and dusk land on the real sunrise and sunset, so winter evenings get
#     dark early and summer evenings stay light
#   • Classic cycling (colors step like the 90s hardware); set blend = true for
#     the smoother BlendShift look
#   • The COSMIC theme follows the scene: background tones take its overall
#     hue, the accent its most prominent vivid colour, updated through the day
#     (at most once a minute, only when the colours change noticeably).
#     Set theme = false to keep the static Stylix theme from 6.cosmic.nix.
#
# How it runs: a small GTK program (living-worlds/living-worlds.py) places a
# WebKit view on the desktop layer of every monitor, below all windows; the
# page (living-worlds/index.html + engine.js) does the cycling on a canvas at
# the scenes' native 640×480 and scales it up with sharp pixels.
#
# Preview any scene or time in a normal window:
#   living-worlds --window "scene=desert&time=19:30"
#   living-worlds --window "speed=600"            (time-lapse, 10 min per second)
#
# Scenes: converted by github.com/aquova/colorcycle, downloaded by Nix on this
# machine at build time. The art is Mark Ferrari's — personal use. The engine
# follows Joseph Huckaby's MIT-licensed canvascycle.
#
# Restart after changes:  systemctl --user restart living-worlds
let
  user = config.profile.username;

  settings = {
    inherit (config.locale) latitude longitude;
    sceneSunrise = 7.0;     # scene hour that real sunrise maps to
    sceneSunset  = 18.75;   # scene hour that real sunset maps to
    fps          = 30;
    blend        = false;   # classic cycling
    theme        = true;    # COSMIC theme follows the scene's colours
  };

  scenesSrc = pkgs.fetchgit {
    url  = "https://github.com/aquova/colorcycle";
    rev  = "21921976daba1c52e8522449ab228638264b7284";
    hash = "sha256-0/GBuhkqL1ueTupcxXCpE3Ygai6QL82gVYbpfWgnIrk=";
  };

  settingsFile = pkgs.writeText "living-worlds-settings.json" (builtins.toJSON settings);

  page = pkgs.runCommand "living-worlds-page" { } ''
    mkdir -p $out
    cp ${./living-worlds/index.html} $out/index.html
    cp ${./living-worlds/engine.js}  $out/engine.js
    ln -s ${scenesSrc}/images/tod $out/scenes

    names=""
    for f in ${scenesSrc}/images/tod/*.json; do
      n=$(basename "$f" .json)
      names="$names\"$n\","
    done
    printf 'window.LIVING_WORLDS_CONFIG = Object.assign(%s, { scenes: [%s] });\n' \
      "$(cat ${settingsFile})" "''${names%,}" > $out/config.js
  '';

  python = pkgs.python3.withPackages (ps: [ ps.pygobject3 ps.pycairo ]);

  livingWorlds = pkgs.stdenv.mkDerivation {
    pname   = "living-worlds";
    version = "1.0";
    dontUnpack = true;

    nativeBuildInputs = [ pkgs.wrapGAppsHook3 pkgs.gobject-introspection pkgs.makeWrapper ];
    buildInputs       = [ pkgs.gtk3 pkgs.gtk-layer-shell pkgs.webkitgtk_4_1 ];

    dontWrapGApps = true;
    installPhase = ''
      install -Dm644 ${./living-worlds/living-worlds.py} $out/libexec/living-worlds.py
    '';
    # gtk-layer-shell has to load before libwayland-client, hence LD_PRELOAD
    postFixup = ''
      makeWrapper ${python.interpreter} $out/bin/living-worlds \
        "''${gappsWrapperArgs[@]}" \
        --add-flags "$out/libexec/living-worlds.py ${page}" \
        --set LD_PRELOAD ${pkgs.gtk-layer-shell}/lib/libgtk-layer-shell.so \
        --set GDK_BACKEND wayland \
        --set LIVING_WORLDS_COSMIC_CTL ${pkgs.cosmic-ext-ctl}/bin/cosmic-ctl \
        --set LIVING_WORLDS_THEME_VERSION 1
    '';
  };
in
{
  home-manager.users.${user} = {
    home.packages = [ livingWorlds ];

    systemd.user.services.living-worlds = {
      Unit = {
        Description = "Living Worlds animated wallpaper";
        PartOf      = [ "graphical-session.target" ];
        After       = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart  = "${livingWorlds}/bin/living-worlds";
        Restart    = "always";   # also how it picks up new/removed monitors
        RestartSec = 3;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
