{ ... }:

# ── Electron/Chromium Wayland (Ozone) ──────────────────────────────────────────
# Pushes Electron and Chromium apps (Discord, VSCodium, browsers) onto native
# Wayland instead of XWayland. This avoids fractional-scale blur and lets these
# apps be seen/shared through the Wayland screencast portal.
{
  environment.sessionVariables.NIXOS_OZONE_WL = "1";
}