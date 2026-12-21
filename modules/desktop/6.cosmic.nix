{ ... }:

# ── COSMIC desktop (trial) ─────────────────────────────────────────────────────
# Floating-first Wayland desktop from System76. Appears as "COSMIC" in LightDM
# next to sway / i3. cosmic-greeter is NOT enabled: LightDM stays the DM.
#
# Trial phase: configure through COSMIC Settings (stored in ~/.config/cosmic).
# Once committed, move those settings into Nix with cosmic-manager.
# To undo: delete this file and nrs.
{
  services.desktopManager.cosmic.enable = true;
}