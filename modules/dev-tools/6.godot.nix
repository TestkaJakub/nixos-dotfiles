{ pkgs, ... }:

# ── Godot 4 ────────────────────────────────────────────────────────────────────
# Runs as a native Wayland app (nixpkgs builds Godot with Wayland support).
# If the editor misbehaves, change "--display-driver wayland" to "x11".
{
  environment.systemPackages = [
    (pkgs.symlinkJoin {
      name = "godot4";
      paths = [ pkgs.godot_4 ];
      buildInputs = [ pkgs.makeWrapper ];
      postBuild = ''
        wrapProgram $out/bin/godot4 --add-flags "--display-driver wayland"
      '';
    })
  ];
}