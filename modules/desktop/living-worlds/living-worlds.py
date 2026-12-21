"""Living Worlds wallpaper host for Wayland (COSMIC, sway, Hyprland, ...).

Puts a WebKit view showing the Living Worlds page on the desktop layer of every
monitor (wlr-layer-shell, BOTTOM layer: above the normal wallpaper, below all
windows). Clicks pass through it.

Theme sync: the page sends the scene's current colours once a minute; they are
written into COSMIC's dark theme (via cosmic-ctl) when they changed noticeably,
or when something else (e.g. a rebuild) reset the theme in the meantime.

  living-worlds PAGE_DIR                     run as the wallpaper
  living-worlds PAGE_DIR --window [QUERY]    preview in a normal window, e.g.
                                             --window "scene=desert&time=19:30"
                                             --window "speed=600" (10 min/s)
  living-worlds PAGE_DIR --window QUERY --theme
                                             same, and the preview drives the
                                             COSMIC theme (stop the wallpaper
                                             service first, or they take turns)
"""
import json
import os
import subprocess
import sys
import time

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
gi.require_version("WebKit2", "4.1")
gi.require_version("JavaScriptCore", "4.1")
gi.require_foreign("cairo")
import cairo  # noqa: E402
from gi.repository import Gdk, Gtk, GtkLayerShell, WebKit2  # noqa: E402

PAGE = sys.argv[1].rstrip("/") + "/index.html"

COSMIC_CTL = os.environ.get("LIVING_WORLDS_COSMIC_CTL")
THEME_VERSION = int(os.environ.get("LIVING_WORLDS_THEME_VERSION", "1"))
THEME_COMPONENT = "com.system76.CosmicTheme.Dark.Builder"
THEME_KEYS = ["bg_color", "primary_container_bg", "secondary_container_bg",
              "neutral_tint", "text_tint", "accent"]
WITH_ALPHA = {"bg_color", "primary_container_bg", "secondary_container_bg"}


def ron_color(key, rgb):
    fields = ", ".join(f"{name}: {value:.3f}"
                       for name, value in zip(("red", "green", "blue"), rgb))
    if key in WITH_ALPHA:
        fields += ", alpha: 1.0"
    return f"Some(({fields}))"


class ThemeSync:
    """Writes scene colours into COSMIC's theme, at most once a minute."""

    def __init__(self):
        self.applied = None
        self.applied_at = 0.0
        config_home = os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config"))
        self.accent_file = os.path.join(config_home, "cosmic", THEME_COMPONENT,
                                        f"v{THEME_VERSION}", "accent")

    def on_disk(self, entries):
        try:
            with open(self.accent_file) as f:
                return f.read().strip() == entries["accent"]
        except OSError:
            return False

    def offer(self, colors):
        if not COSMIC_CTL:
            return
        values = {k: tuple(colors[k]) for k in THEME_KEYS}
        entries = {k: ron_color(k, v) for k, v in values.items()}
        entries["window_hint"] = ron_color("window_hint", values["accent"])

        now = time.monotonic()
        if self.applied is not None:
            if now - self.applied_at < 50:
                return
            change = max(abs(a - b) for k in THEME_KEYS
                         for a, b in zip(values[k], self.applied[k]))
            if change < 0.01 and self.on_disk(entries):
                return

        ops = {"operations": [{
            "component": THEME_COMPONENT, "version": THEME_VERSION,
            "operation": "write", "xdg_directory": "config", "entries": entries,
        }]}
        path = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"),
                            "living-worlds-theme.json")
        with open(path, "w") as f:
            json.dump(ops, f)
        quiet = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL}
        subprocess.run([COSMIC_CTL, "apply", path], **quiet)
        subprocess.run([COSMIC_CTL, "build-theme"], **quiet)
        self.applied, self.applied_at = values, now


THEME = ThemeSync()


def on_theme_message(_manager, result):
    try:
        THEME.offer(json.loads(result.get_js_value().to_string()))
    except Exception as e:  # never let a bad message kill the wallpaper
        print(f"living-worlds: theme update failed: {e}", file=sys.stderr)


def web_view(query="", theme=False):
    settings = WebKit2.Settings()
    settings.set_allow_file_access_from_file_urls(True)
    settings.set_allow_universal_access_from_file_urls(True)
    settings.set_enable_developer_extras(False)
    view = WebKit2.WebView()
    view.set_settings(settings)
    view.set_background_color(Gdk.RGBA(0, 0, 0, 1))
    if theme:
        manager = view.get_user_content_manager()
        manager.register_script_message_handler("livingWorldsTheme")
        manager.connect("script-message-received::livingWorldsTheme", on_theme_message)
    view.load_uri("file://" + PAGE + ("?" + query if query else ""))
    return view


def wallpaper_window(monitor):
    win = Gtk.Window()
    GtkLayerShell.init_for_window(win)
    GtkLayerShell.set_namespace(win, "living-worlds")
    GtkLayerShell.set_layer(win, GtkLayerShell.Layer.BOTTOM)
    GtkLayerShell.set_monitor(win, monitor)
    for edge in (GtkLayerShell.Edge.TOP, GtkLayerShell.Edge.BOTTOM,
                 GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
        GtkLayerShell.set_anchor(win, edge, True)
    GtkLayerShell.set_exclusive_zone(win, -1)          # also under the panel
    GtkLayerShell.set_keyboard_mode(win, GtkLayerShell.KeyboardMode.NONE)
    win.add(web_view(theme=True))
    # Empty input region: clicks go to whatever is underneath
    win.connect("realize", lambda w: w.input_shape_combine_region(cairo.Region()))
    win.show_all()
    return win


def main():
    if "--window" in sys.argv:
        i = sys.argv.index("--window")
        rest = [a for a in sys.argv[i + 1:] if a != "--theme"]
        query = rest[0] if rest else ""
        win = Gtk.Window(title="Living Worlds preview")
        win.set_default_size(1280, 720)
        win.add(web_view(query, theme="--theme" in sys.argv))
        win.connect("destroy", Gtk.main_quit)
        win.show_all()
        Gtk.main()
        return 0

    if not GtkLayerShell.is_supported():
        print("living-worlds: the compositor has no wlr-layer-shell support", file=sys.stderr)
        return 1

    display = Gdk.Display.get_default()
    windows = [wallpaper_window(display.get_monitor(i))
               for i in range(display.get_n_monitors())]

    # Monitor plugged in or out: exit and let systemd restart us with the new layout
    def relayout(*_):
        Gtk.main_quit()
    display.connect("monitor-added", relayout)
    display.connect("monitor-removed", relayout)

    Gtk.main()
    return 0 if windows else 1


if __name__ == "__main__":
    sys.exit(main())