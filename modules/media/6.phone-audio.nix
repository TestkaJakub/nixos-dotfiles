# modules/media/4.phone-audio.nix
{ config, ... }:

# ── Phone as wireless headphones (PipeWire → Android) ──────────────────────────
# Adds a permanent virtual output called "Phone". Whatever is routed to it is
# served over TCP to the phone, and from there to its Bluetooth headphones.
#
#   apps → "Phone" (null sink) → its monitor → protocol-simple → TCP → phone
#
# Why a null sink: Simple Protocol Player gives up after ~5 s without data
# ("Unable to stream"). A null sink's monitor delivers silence when nothing is
# playing, so the connection stays open.
#
# While no phone is connected, audio sent to "Phone" goes nowhere — switch the
# output back to the speakers.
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
#   - Mullvad, when connected, blocks LAN traffic unless:  mullvad lan set allow
#
# Apply without rebooting:
#   systemctl --user restart pipewire pipewire-pulse wireplumber
let
  port     = 4711;
  rate     = 48000;
  sinkName = "phone_sink";
in
{
  services.pipewire.extraConfig.pipewire."60-phone-audio" = {
    # ── The "Phone" output ────────────────────────────────────────────────────
    "context.objects" = [
      {
        factory = "adapter";
        args = {
          "factory.name"            = "support.null-audio-sink";
          "node.name"               = sinkName;
          "node.description"        = "Phone";
          "media.class"             = "Audio/Sink";
          "audio.rate"              = rate;
          "audio.position"          = [ "FL" "FR" ];
          "monitor.channel-volumes" = true;   # the volume slider affects the phone
        };
      }
    ];

    # ── TCP server: each client gets a capture of that output's monitor ───────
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
            "node.name"           = "phone_stream";
            "node.description"    = "Phone stream";
            "stream.capture.sink" = true;       # capture a sink's monitor…
            "target.object"       = sinkName;   # …namely the "Phone" sink
          };
        };
      }
    ];
  };

  networking.firewall.interfaces.${config.profile.lanInterface}.allowedTCPPorts = [ port ];
}