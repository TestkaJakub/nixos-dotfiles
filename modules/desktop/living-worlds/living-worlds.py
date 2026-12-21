"""Living Worlds wallpaper host for Wayland (COSMIC, sway, Hyprland, ...).

Puts a WebKit view showing the Living Worlds page on the desktop layer of every
monitor (wlr-layer-shell, BOTTOM layer: above the normal wallpaper, below all
windows). Clicks pass through it.

  living-worlds PAGE_DIR                     run as the wallpaper
  living-worlds PAGE_DIR --window [QUERY]    preview in a normal window, e.g.
                                             --window "scene=desert&time=19:30"
                                             --window "speed=600" (10 min/s)
"""
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
gi.require_version("WebKit2", "4.1")
gi.require_foreign("cairo")
import cairo  # noqa: E402
from gi.repository import Gdk, Gtk, GtkLayerShell, WebKit2  # noqa: E402

PAGE = sys.argv[1].rstrip("/") + "/index.html"


def web_view(query=""):
    settings = WebKit2.Settings()
    settings.set_allow_file_access_from_file_urls(True)
    settings.set_allow_universal_access_from_file_urls(True)
    settings.set_enable_developer_extras(False)
    view = WebKit2.WebView()
    view.set_settings(settings)
    view.set_background_color(Gdk.RGBA(0, 0, 0, 1))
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
    win.add(web_view())
    # Empty input region: clicks go to whatever is underneath
    win.connect("realize", lambda w: w.input_shape_combine_region(cairo.Region()))
    win.show_all()
    return win


def main():
    if "--window" in sys.argv:
        i = sys.argv.index("--window")
        query = sys.argv[i + 1] if len(sys.argv) > i + 1 else ""
        win = Gtk.Window(title="Living Worlds preview")
        win.set_default_size(1280, 720)
        win.add(web_view(query))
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
