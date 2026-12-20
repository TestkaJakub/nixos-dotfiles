{ pkgs, config, ... }:
 
# ── .NET — KNI / XNA game development ──────────────────────────────────────────
# SDK system-wide, so `dotnet` works in every terminal and in VSCodium/Rider.
# Native libraries the KNI NuGet packages dlopen (SDL2, OpenAL, freetype…) are
# NOT set here — they live in each game project's flake.nix devShell
# (LD_LIBRARY_PATH), loaded by direnv. A global LD_LIBRARY_PATH would leak into
# every program on the system.
#
# Why .NET 8: KNI's templates (nkast.Kni.Templates) target net8.0.
# .NET 8 went EOL in Nov 2026. If a nixpkgs update ever marks sdk_8_0 insecure,
# switch to: dotnetCorePackages.combinePackages [ sdk_10_0 runtime_8_0 ]
#
# Templates are installed once on activation (needs network; skipped if
# already present):
#   dotnet new list kni
#   dotnet new kni-multiplatform -n MyGame     # Blazor + SDL2 + Android heads
#   dotnet new kni-blazor-gl     -n MyGame     # web only
#   dotnet new kni-sdl2-gl       -n MyGame     # desktop only
#
# Workloads (`dotnet workload install wasm-tools`) don't work here: the SDK is
# in the read-only store. Plain Blazor builds don't need them — only AOT does.
#
# Prefix 6 = workstation + desktop.
let
  user = config.profile.username;
  sdk  = pkgs.dotnetCorePackages.sdk_8_0;
in
{
  environment.systemPackages = [ sdk ];
 
  environment.sessionVariables = {
    DOTNET_ROOT                 = "${sdk}/share/dotnet";
    DOTNET_CLI_TELEMETRY_OPTOUT = "1";
    DOTNET_NOLOGO               = "1";
  };
 
  home-manager.users.${user} = { lib, ... }: {
    # `dotnet tool install -g …` lands here
    home.sessionPath = [ "$HOME/.dotnet/tools" ];
 
    home.activation.kniTemplates =
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        export DOTNET_ROOT="${sdk}/share/dotnet"
        export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
        if ! ${sdk}/bin/dotnet new list kni 2>/dev/null | ${pkgs.gnugrep}/bin/grep -q kni-blazor-gl; then
          echo "Installing KNI templates..."
          ${sdk}/bin/dotnet new install nkast.Kni.Templates >/dev/null 2>&1 \
            || echo "WARNING: KNI templates not installed (offline?) — run: dotnet new install nkast.Kni.Templates"
        fi
      '';
  };
}
 