# modules/others/6.solidcraft.nix
{ pkgs, ... }:

# ── SolidCraft ─────────────────────────────────────────────────────────────────
# Open-source parametric 3D CAD (github.com/tangency-labs/solidcraft).
# Official AppImage, wrapped. Upstream also has a flake, but it compiles the
# whole app from source on every update.
#
# Update: take the new version and the AppImage's SHA-256 from
# https://solidcraft.io/download/, change both below, then nrs.
#
# Runs as a native Wayland app: under XWayland it is blurry with fractional
# scaling. Dropping files onto the window doesn't work on Wayland (use
# File > Open). For one XWayland run:  SOLIDCRAFT_WAYLAND=0 solidcraft
let
  pname   = "solidcraft";
  version = "0.75.0";

  src = pkgs.fetchurl {
    url    = "https://github.com/tangency-labs/solidcraft/releases/download/v${version}/solidcraft-${version}-linux-x86_64.AppImage";
    sha256 = "af42462c73d9f02c1ff3a4478fb549414f6c31a606f820bc9acbc0073fdb7823";
  };

  contents = pkgs.appimageTools.extract { inherit pname version src; };

  solidcraft = pkgs.appimageTools.wrapType2 {
    inherit pname version src;

    extraPkgs = p: with p; [ wayland libxkbcommon vulkan-loader libGL dbus ];

    profile = ''
      export SOLIDCRAFT_WAYLAND="''${SOLIDCRAFT_WAYLAND-1}"
    '';

    # Menu entry, icons and file types from inside the AppImage
    extraInstallCommands = ''
      desktop=$(find ${contents}/ -maxdepth 1 -name '*.desktop' | head -n1)
      install -Dm644 "$desktop" $out/share/applications/solidcraft.desktop
      sed -i -E -e 's|^Exec=[^ ]+|Exec=solidcraft|' -e '/^TryExec=/d' \
        $out/share/applications/solidcraft.desktop

      for d in icons mime; do
        if [ -d ${contents}/usr/share/$d ]; then
          cp -rL --no-preserve=mode ${contents}/usr/share/$d $out/share/
        fi
      done
    '';
  };
in
{
  environment.systemPackages = [ solidcraft ];
}