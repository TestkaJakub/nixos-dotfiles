{ inputs, config, lib, pkgs, ... }:

# ── COSMIC desktop ─────────────────────────────────────────────────────────────
# Floating-first Wayland desktop from System76, the only desktop session.
# cosmic-greeter is the login screen.
#
# COSMIC settings are managed with cosmic-manager (home-manager module).
# They are written to ~/.config/cosmic on every nrs, so this file is the source
# of truth: shortcuts changed in COSMIC Settings get replaced on the next nrs.
#
# Shortcuts (same as the old sway layout):
#   Super+Q            terminal (WezTerm)      Super+E            close window
#   Super+F            launcher                Super+V            fullscreen
#   Super+N            yazi                    Super+M            maximize (default)
#   Super+Shift+N      nemo                    Super+Shift+M      minimize
#   Super+B            browser (LibreWolf)     Super+Alt+L        lock screen
#   Super+1..9         workspaces (default)
#
# Theme: emergent from the wallpaper. Stylix builds a base16 palette from
# meta/wallpapers/current.jpg; the same image becomes the COSMIC wallpaper and
# its colours become the COSMIC theme. Change both at once with `set-theme`.
#
# To undo: delete this file and nrs.
let
  user = config.profile.username;
  meta = config.meta.defaults;

  # ── RON helpers (cosmic-manager writes COSMIC's RON config from these) ──────
  enum   = variant: { __type = "enum"; inherit variant; };
  system = action:  { __type = "enum"; variant = "System"; value = [ (enum action) ]; };
  spawn  = command: { __type = "enum"; variant = "Spawn";  value = [ command ]; };

  bind = key: action: { inherit key action; };

  # Custom command; the description is what COSMIC Settings shows for it
  run = description: key: command: {
    inherit key;
    action      = spawn command;
    description = { __type = "optional"; value = description; };
  };

  # ── Stylix palette → COSMIC colours (0–255 → 0.0–1.0) ──────────────────────
  # Written as 4-decimal RON literals: plain Nix floats would print an
  # "imprecise conversion" warning on every rebuild.
  base16 = config.lib.stylix.colors;
  channel = name: c:
    let scaled = (lib.toInt base16."${name}-rgb-${c}" * 10000 + 127) / 255; in
    {
      __type = "raw";
      value  = if scaled >= 10000 then "1.0" else "0.${lib.fixedWidthNumber 4 scaled}";
    };
  rgb  = name: { red = channel name "r"; green = channel name "g"; blue = channel name "b"; };
  some = value: { __type = "optional"; inherit value; };
  color  = name: some (rgb name);                     # colour without alpha
  colorA = name: some (rgb name // { alpha = 1.0; }); # opaque colour with alpha

  terminal    = "${meta.terminalPackage}/bin/${meta.terminal}";
  browser     = "${meta.browserPackage}/bin/${meta.browser}";
  fileManager = "${meta.fileManagerPackage}/bin/${meta.fileManager}";
  yazi        = "${meta.terminalRun} ${pkgs.yazi}/bin/yazi";
in
{
  services.desktopManager.cosmic.enable        = true;
  services.displayManager.cosmic-greeter.enable = true;

  home-manager.users.${user} = hm: {
    imports = [ inputs.cosmic-manager.homeManagerModules.cosmic-manager ];

    # ── Desktop: no icons at all (no Desktop folder, drives or trash) ──────────
    programs.cosmic-files = {
      enable  = true;
      package = null;   # already installed by services.desktopManager.cosmic
      settings.desktop = {
        show_content        = false;
        show_mounted_drives = false;
        show_trash          = false;
      };
    };

    # Turn the theme builder settings above into the theme COSMIC draws with
    home.activation.buildCosmicThemeV1 = hm.lib.hm.dag.entryAfter [ "configureCosmic" ]
      "run ${pkgs.cosmic-ext-ctl}/bin/cosmic-ctl build-theme";

    wayland.desktopManager.cosmic = {
      enable = true;

      # ── Mouse and keyboard ──────────────────────────────────────────────────
      # Replaces system/6.mouse.nix (X11 libinput settings don't reach COSMIC).
      # Flat profile = no pointer acceleration, 1:1 movement. To slow the mouse
      # in software, set speed below 0 (down to -1.0); better: lower the DPI.
      compositor = {
        input_default = {
          acceleration = {
            __type = "optional";
            value  = { profile = { __type = "optional"; value = enum "Flat"; }; speed = 0.0; };
          };
          state = enum "Enabled";
        };

        xkb_config = {
          layout       = config.locale.keyboardLayout;
          variant      = "";
          model        = "pc104";
          options      = { __type = "optional"; value = null; };
          rules        = "";
          repeat_delay = 600;
          repeat_rate  = 25;
        };
      };

      # ── Panel clock: 24-hour, week starts on Monday ─────────────────────────
      applets.time.settings = {
        military_time     = true;
        first_day_of_week = 0;
      };

      # ── Wallpaper: the Stylix image, scaled to fill every screen ────────────
      wallpapers = [{
        output             = "all";
        source             = { __type = "enum"; variant = "Path"; value = [ (toString config.stylix.image) ]; };
        scaling_mode       = enum "Zoom";
        filter_by_theme    = false;
        filter_method      = enum "Lanczos";
        sampling_method    = enum "Alphanumeric";
        rotation_frequency = 0;
      }];

      # ── Theme: colours from the wallpaper's Stylix palette ──────────────────
      # base00–05 run from background to text; base08–0F are the accents.
      # When Living Worlds runs (6.living-worlds.nix) it takes over the
      # background, text and accent colours through the day; these are the
      # starting point and the fallback.
      #
      # Written directly at config version 1: that's what COSMIC 1.2 (nixos-26.05)
      # reads. cosmic-manager's appearance.theme writes version 2 for newer
      # COSMIC releases, which this COSMIC ignores. Switch back to
      # appearance.theme.dark once COSMIC here moves to version 2.
      appearance.theme.mode = "dark";
      configFile."com.system76.CosmicTheme.Dark.Builder" = {
        version = 1;
        entries = {
          bg_color               = colorA "base00";
          primary_container_bg   = colorA "base01";
          secondary_container_bg = colorA "base02";
          neutral_tint           = color "base03";
          text_tint              = color "base05";
          accent                 = color "base0D";
          window_hint            = color "base0D";
          success                = color "base0B";
          warning                = color "base0A";
          destructive            = color "base08";
        };
      };

      # ── Window buttons: minimize, maximize and close on every window ────────
      # GTK apps follow the decoration layout in desktop/6.filemanager.nix.
      appearance.toolkit = {
        show_minimize = true;
        show_maximize = true;
      };

      # What COSMIC's built-in "Terminal" / "Web browser" actions launch.
      # Super+T (COSMIC's default terminal key) opens WezTerm too.
      systemActions = {
        __type = "map";
        value = [
          { key = enum "Terminal";   value = terminal; }
          { key = enum "WebBrowser"; value = browser; }
        ];
      };

      # Custom bindings override COSMIC's defaults on the same keys
      # (e.g. Super+Q was "close", Super+F was "home folder").
      shortcuts = [
        # ── Windows ─────────────────────────────────────────────────────────
        (bind "Super+E"       (enum "Close"))
        (bind "Super+V"       (enum "Fullscreen"))
        (bind "Super+Shift+M" (enum "Minimize"))

        # ── System ──────────────────────────────────────────────────────────
        (bind "Super+Q"       (system "Terminal"))
        (bind "Super+F"       (system "Launcher"))
        (bind "Super"         (enum "Disable"))   # Super alone no longer opens the launcher
        (bind "Super+B"       (system "WebBrowser"))
        (bind "Super+Alt+L"   (system "LockScreen"))

        # ── Apps ────────────────────────────────────────────────────────────
        (run "Yazi" "Super+N"       yazi)
        (run "Nemo" "Super+Shift+N" fileManager)
      ];
    };
  };
}
