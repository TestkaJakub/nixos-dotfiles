{ pkgs, lib, ... }:

# ── Watt Toolkit (Steam++ / SteamTools) ────────────────────────────────────────
# Official Linux tarball from github.com/BeyondDimension/SteamTools, not in
# nixpkgs. It ships its own .NET 10 runtime, so nothing is patched: every ELF
# in it (dotnet host, Steam++.Accelerator) runs through nix-ld (system/7.nix.nix).
# Steam++.Accelerator is a .NET single-file bundle — patchelf/strip would
# corrupt it, hence nix-ld instead of autoPatchelfHook.
#
# Data:   ~/.local/share/Steam++   (settings, accounts, authenticators)
# Logs:   ~/.cache/Steam++/Logs
# Update: bump `version` + `sha256` (nix-prefetch-url <url>), then nrs.
#         The in-app updater can't write to the store — ignore its prompts.
#
# ── Accelerator ("Hosts routing mode") ────────────────────────────────────────
# On other distros it runs `pkexec setcap` on its own binary and edits
# /etc/hosts with sudo. Neither works on NixOS out of the box:
#   * the binary lives in the read-only store → no setcap. Instead unprivileged
#     processes may bind 443 (sysctl below). Nothing else on the desktop uses 443.
#   * /etc/hosts is a store symlink → made a real root-owned file instead.
#     nrs rewrites it from networking.hosts; Watt re-adds its lines on start.
# Start acceleration BEFORE Steam — Steam's sandbox sees /etc/hosts at launch.
# "PAC proxy mode" needs a desktop-wide proxy setting that i3/sway don't have.
#
# ── Certificate ───────────────────────────────────────────────────────────────
# Watt generates its own root CA. It imports it into ~/.pki/nssdb itself
# (Steam's web views use that). The system bundle (/etc/ssl/certs) is
# declarative, so add it once after the first acceleration:
#   Accelerator → Certificate settings → Export the certificate file, then
#     f=~/nixos-dotfiles/modules/gaming/watt-toolkit-ca.pem
#     openssl x509 -inform DER -in <exported>.cer -out $f 2>/dev/null \
#       || openssl x509 -in <exported>.cer -out $f
#     nrs
# It's picked up automatically once the file exists. Its private key sits in
# ~/.local/share/Steam++ — delete the .pem if you stop using Watt.
let
  version = "3.1.0";

  src = pkgs.fetchurl {
    url    = "https://github.com/BeyondDimension/SteamTools/releases/download/${version}/Steam++_v${version}_linux_x64.tgz";
    sha256 = "fb99bcd4fa6ac649228700f908819fe19a16cc29a866ad43d2873e504a41783f";
  };

  # Loaded by the dotnet host, CoreCLR, SkiaSharp and Avalonia (mostly dlopen)
  runtimeLibs = with pkgs; [
    stdenv.cc.cc.lib   # libstdc++, libgcc_s
    zlib
    icu
    openssl
    krb5
    fontconfig
    freetype
    libGL
    libX11
    libXcursor
    libXext
    libXi
    libXrandr
    libXrender
    libICE
    libSM
    libxcb
  ];

  # Tools it shells out to: certutil (nssdb), zenity, xdg-open
  runtimeBins = with pkgs; [ nss.tools zenity xdg-utils coreutils ];

  libPath = lib.makeLibraryPath runtimeLibs;

  desktopItem = pkgs.makeDesktopItem {
    name        = "watt-toolkit";
    desktopName = "Watt Toolkit";
    comment     = "Steam toolbox (accelerator, accounts, authenticator)";
    exec        = "watt-toolkit";
    icon        = "watt-toolkit";
    categories  = [ "Game" "Utility" ];
  };

  watt-toolkit = pkgs.stdenvNoCC.mkDerivation {
    pname = "watt-toolkit";
    inherit version src;

    sourceRoot = ".";   # tarball has no top-level folder

    nativeBuildInputs = [ pkgs.makeWrapper ];

    dontConfigure = true;
    dontBuild     = true;
    dontStrip     = true;   # would break the .NET single-file bundle
    dontPatchELF  = true;

    installPhase = ''
      runHook preInstall

      app=$out/opt/watt-toolkit
      mkdir -p $app $out/bin
      cp -r assemblies dotnet modules native Icons $app/
      chmod -R u+w,a+rX $app
      chmod +x $app/dotnet/dotnet $app/modules/Accelerator/Steam++.Accelerator

      # Steam++.sh creates this link at every start (fails in the store);
      # it only gives the process its name.
      ln -s dotnet/dotnet $app/Steam++

      makeWrapper $app/Steam++ $out/bin/watt-toolkit \
        --add-flags "$app/assemblies/Steam++.dll" \
        --set DOTNET_ROOT "$app/dotnet" \
        --set DOTNET_CLI_TELEMETRY_OPTOUT 1 \
        --set NIX_LD_LIBRARY_PATH "${libPath}" \
        --prefix LD_LIBRARY_PATH : "${libPath}" \
        --suffix PATH : "${lib.makeBinPath runtimeBins}"

      install -Dm644 Icons/Watt-Toolkit.png \
        $out/share/icons/hicolor/512x512/apps/watt-toolkit.png
      install -Dm644 ${desktopItem}/share/applications/*.desktop \
        -t $out/share/applications

      runHook postInstall
    '';

    meta = {
      description = "Watt Toolkit (Steam++) — open-source multi-purpose Steam toolbox";
      homepage    = "https://github.com/BeyondDimension/SteamTools";
      license     = lib.licenses.gpl3Only;
      platforms   = [ "x86_64-linux" ];
      mainProgram = "watt-toolkit";
    };
  };

  cert = ./watt-toolkit-ca.pem;
in
{
  environment.systemPackages = [ watt-toolkit ];

  # Runs the bundled ELFs (already on for non-server roles; explicit here)
  programs.nix-ld.enable = true;

  # Accelerator: bind 443 without setcap
  boot.kernel.sysctl."net.ipv4.ip_unprivileged_port_start" = 443;

  # Accelerator: real file instead of a store symlink, so `sudo` can edit it
  environment.etc.hosts.mode = "0644";

  security.pki.certificateFiles = lib.optional (builtins.pathExists cert) cert;
}