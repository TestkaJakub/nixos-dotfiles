{ inputs, config, pkgs, ... }:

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

  terminal    = "${meta.terminalPackage}/bin/${meta.terminal}";
  browser     = "${meta.browserPackage}/bin/${meta.browser}";
  fileManager = "${meta.fileManagerPackage}/bin/${meta.fileManager}";
  yazi        = "${meta.terminalRun} ${pkgs.yazi}/bin/yazi";
in
{
  services.desktopManager.cosmic.enable        = true;
  services.displayManager.cosmic-greeter.enable = true;

  home-manager.users.${user} = {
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