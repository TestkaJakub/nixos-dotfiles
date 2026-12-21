{ pkgs, config, lib, ... }:

# ── Graphics ───────────────────────────────────────────────────────────────────
# Base Mesa (OpenGL + Vulkan) for every graphical machine.
# Desktop additionally drives a discrete AMD Radeon RX 9070 XT (RDNA 4 / gfx1201).
let
  isDesktop = config.profile.isRole [ "desktop" ];
in
{
  hardware = {
    graphics = {
      enable      = true;
      enable32Bit = true;
      extraPackages = lib.optionals isDesktop (with pkgs; [
        libva-vdpau-driver
        libvdpau-va-gl
      ]);
    };

    enableRedistributableFirmware = lib.mkIf isDesktop true;
    amdgpu.initrd.enable          = lib.mkIf isDesktop true;
  };

  boot = lib.mkIf isDesktop {
    kernelPackages = pkgs.linuxPackages_latest;
    kernelParams   = [ "amdgpu.ppfeaturemask=0xffffffff" ];
  };

  environment = lib.mkIf isDesktop {
    systemPackages = with pkgs; [
      nvtopPackages.amd
      libva-utils
      vulkan-tools
    ];

    sessionVariables = {
      LIBVA_DRIVER_NAME = "radeonsi";
    };

    etc."ld.so.conf.d/nixos-opengl.conf".text = ''
      /run/opengl-driver/lib
      /run/opengl-driver-32/lib
    '';
  };

  services.lact.enable = lib.mkIf isDesktop true;

  systemd.services.ldconfig-steam = lib.mkIf isDesktop {
    description = "Generate ldconfig cache for Steam/pressure-vessel";
    wantedBy    = [ "multi-user.target" ];
    after       = [ "systemd-tmpfiles-setup.service" ];
    serviceConfig = {
      Type            = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "ldconfig-steam" ''
        ${pkgs.glibc.bin}/bin/ldconfig -C /etc/ld.so.cache
      '';
    };
  };
}