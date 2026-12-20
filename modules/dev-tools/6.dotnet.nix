{
  # ── KNI game — dev shell ─────────────────────────────────────────────────────
  # Put this flake.nix and .envrc in the solution root, then: direnv allow
  #
  # The SDK comes from the system (modules/dev-tools/6.dotnet.nix). This shell
  # only adds the libraries that KNI's prebuilt native binaries load at runtime:
  #   SDL2 head        → libSDL2 (from NuGet) needs X11/Wayland, GL, ALSA/Pulse
  #   audio            → libopenal (from NuGet)
  #   content pipeline → freetype/fontconfig for SpriteFonts, zlib, icu, openssl
  #
  # Run:
  #   dotnet run --project MyGame.DesktopGL     (or the SDL2 head's name)
  #   dotnet run --project MyGame.BlazorGL      → open the printed localhost URL
  # Web release:
  #   dotnet publish MyGame.BlazorGL -c Release → bin/Release/net8.0/publish/wwwroot
  description = "KNI game dev shell";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs   = nixpkgs.legacyPackages.${system};

      runtimeLibs = with pkgs; [
        # graphics / windowing
        libGL
        libX11          # same top-level names as in webbrowsers/6.brave-origin-nightly.nix
        libXext
        libXcursor
        libXi
        libXrandr
        libXinerama
        libXxf86vm
        wayland
        libxkbcommon
        libdecor

        # audio
        alsa-lib
        libpulseaudio
        pipewire

        # content pipeline + .NET runtime deps
        freetype
        fontconfig
        zlib
        icu
        openssl
        stdenv.cc.cc.lib
      ];
    in
    {
      devShells.${system}.default = pkgs.mkShell {
        packages = [ ];   # SDK is system-wide; add per-project tools here

        LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath runtimeLibs;

        # SDL picks Wayland under sway/Hyprland and X11 under i3 on its own.
        # Force one if the window misbehaves:  SDL_VIDEODRIVER = "x11";
      };
    };
}