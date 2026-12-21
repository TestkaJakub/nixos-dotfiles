# modules/desktop/6.screenfx.nix
{ pkgs, config, ... }:
 
# ── Brightness slider ──────────────────────────────────────────────────────────
# Launcher entry "Brightness": zenity slider for the laptop backlight, or the
# desktop monitor over DDC/CI.
let
  user = config.profile.username;
 
  brightnessctl = "${pkgs.brightnessctl}/bin/brightnessctl";
  ddcutil       = "${pkgs.ddcutil}/bin/ddcutil";
 
  brightnessGui = pkgs.writeShellScriptBin "brightness-gui" ''
    if [ -n "$(ls -A /sys/class/backlight 2>/dev/null)" ]; then
      # Laptop panel
      cur=$(( $(${brightnessctl} get) * 100 / $(${brightnessctl} max) ))
      set_b() { ${brightnessctl} -q set "$1%"; }
    elif cur=$(${ddcutil} getvcp 10 --terse 2>/dev/null | cut -d' ' -f4) && [ -n "$cur" ]; then
      # Monitor over DDC/CI
      set_b() { ${ddcutil} --noverify setvcp 10 "$1"; }
    else
      ${pkgs.libnotify}/bin/notify-send "Brightness" "No backlight or DDC/CI monitor found"
      exit 1
    fi
 
    ${pkgs.zenity}/bin/zenity --scale --title=Brightness --text=Brightness \
      --value="''${cur:-100}" --print-partial \
      | while read -r v; do set_b "$v"; done
  '';
  
in
{
  hardware.i2c.enable = true;                      # DDC/CI for the desktop monitor
  users.users.${user}.extraGroups = [ "i2c" ];
  services.udev.packages = [ pkgs.brightnessctl ]; # laptop backlight via video group
 
  home-manager.users.${user} = {
    home.packages = [ brightnessGui ];
 
    xdg.desktopEntries.brightness = {
      name = "Brightness"; exec = "brightness-gui"; icon = "display-brightness";
    };
  };
}