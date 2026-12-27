# modules/media/4.phone-audio.nix
{ config, ... }:

# ── Phone as wireless headphones (PipeWire → Android) ──────────────────────────
# PipeWire listens on a TCP port. When the phone connects, an output called
# "Phone" appears; whatever is routed to it plays on the phone, and from there
# on its Bluetooth headphones. The output disappears when the phone disconnects.
#
# Phone: Simple Protocol Player (com.kaytat.simpleprotocolplayer)
#   address      this PC's LAN IP, or its Tailscale name/IP
#   port         4711
#   sample rate  48000, stereo   (must match `rate` below)
#
# Notes:
#   - The stream is raw PCM (~1.5 Mbps) with no encryption or password: anyone on
#     the LAN can connect. Over Tailscale it is encrypted.
#   - tailscale0 is already a trusted interface (system/7.tailscale.nix), so
#     for Tailscale-only use the firewall line below can be deleted.
#   - Mullvad blocks LAN traffic unless:  mullvad lan set allow
#
# Apply without rebooting:
#   systemctl --user restart pipewire pipewire-pulse wireplumber
let
  port = 4711;
  rate = 48000;
in
{
  services.pipewire.extraConfig.pipewire."60-phone-audio" = {
    "context.modules" = [
      {
        name = "libpipewire-module-protocol-simple";
        args = {
          "capture"        = true;    # clients receive audio from this PC
          "playback"       = false;   # clients can't send audio to it
          "audio.rate"     = rate;
          "audio.format"   = "S16";
          "audio.channels" = 2;
          "audio.position" = [ "FL" "FR" ];
          "server.address" = [ "tcp:${toString port}" ];
          "capture.props" = {
            "media.class"      = "Audio/Sink";   # a selectable output, not a monitor
            "node.name"        = "phone_sink";
            "node.description" = "Phone";
          };
        };
      }
    ];
  };

  networking.firewall.interfaces.${config.profile.lanInterface}.allowedTCPPorts = [ port ];
}