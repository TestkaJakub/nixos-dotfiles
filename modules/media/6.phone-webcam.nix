# modules/media/6.phone-webcam.nix
{ pkgs, config, ... }:

# ── Phone as webcam (scrcpy → v4l2loopback) ────────────────────────────────────
# v4l2loopback creates a virtual /dev/video10 ("Phone Webcam"). scrcpy captures
# the phone's camera (Android 12+) and writes frames into it, so any app sees
# a regular webcam.
#
# exclusive_caps=1 is required for Chromium/Firefox-based browsers (incl.
# LibreWolf / Brave) to detect the device as a capture source.
#
# Usage:
#   phonecam                 phone on USB
#   phonecam --wifi          wireless. If the phone is plugged in, it is switched
#                            to Wi-Fi adb first and its address is saved; unplug
#                            afterwards. Without USB, the saved address is used.
#   phonecam --wifi HOST     wireless to HOST[:PORT] (IP or Tailscale name, port 5555)
#   PHONECAM_ADDR=HOST phonecam   same as --wifi HOST
#   Ctrl+C                   stop (the device stays, it just goes blank)
#
# Wireless notes:
#   - Wi-Fi adb (adb tcpip) lasts until the phone reboots; after a reboot plug
#     it in once and run `phonecam --wifi` again.
#   - The PC connects out to the phone, so no firewall port is needed here.
#   - Mullvad blocks LAN traffic unless local network sharing is on:
#       mullvad lan set allow
#     Alternative: put the phone on Tailscale and use its tailnet name/IP.
#   - Turn Wi-Fi adb off again:  adb -s <addr> usb
#   - Bitrate is capped on Wi-Fi (default 20 Mbps, PHONECAM_WIFI_MBPS=…) and the
#     stream always uses H.265 there, for better quality per bit.
#
# Encoder limits:
#   The picker only lists modes the phone's hardware encoder can handle.
#   Limits come from the active codec XML on the phone:
#     adb shell getprop ro.media.xml_variant.codecs      → e.g. _volcano_v1
#     adb shell 'grep -A8 -E "c2.qti.(avc|hevc).encoder\"" /vendor/etc/media_codecs_volcano_v1.xml'
#   Blocks are 16x16 macroblocks. A mode is kept if its block count and
#   blocks × fps both fit. Update the four encoderMax* values for a new phone.
#
# Frame-rate hint:
#   scrcpy configures the encoder for 60 fps by default. Qualcomm encoders
#   check that against blocks-per-second, so 4K30 gets rejected as "4K60".
#   The picked fps is passed as the codec's frame-rate key to fix this.
#
# Bitrate scales with the chosen mode (~0.15 bit/pixel, 4–80 Mbps on USB).
# Above 1080p the stream uses H.265 for better quality per bit.
# Override with PHONECAM_CODEC=h264|h265|av1.
#
# Mirroring:
#   The image is flipped left↔right by default (--capture-orientation=flip0,
#   needs scrcpy ≥ 3.0). PHONECAM_MIRROR=0 phonecam   → unflipped.
let
  videoNr  = "10";
  device   = "/dev/video${videoNr}";
  wifiPort = "5555";

  # c2.qti encoder limits (media_codecs_volcano_v1.xml, SM7635 / Nothing A059P).
  # H.264 values used: slightly stricter than H.265 (34816 / 1044480),
  # so every listed mode works with either codec.
  encoderMaxW            = 4096;
  encoderMaxH            = 4096;
  encoderMaxBlocks       = 34560;
  encoderMaxBlocksPerSec = 1036800;

  adb     = "${pkgs.android-tools}/bin/adb";
  awk     = "${pkgs.gawk}/bin/awk";
  fzf     = "${pkgs.fzf}/bin/fzf";
  scrcpy  = "${pkgs.scrcpy}/bin/scrcpy";
  timeout = "${pkgs.coreutils}/bin/timeout";

  phonecam = pkgs.writeShellScriptBin "phonecam" ''
    set -o pipefail

    # scrcpy talks to the same adb server as this script
    export ADB=${adb}

    usage() {
      echo "Usage: phonecam [--wifi [HOST[:PORT]]]"
      echo "  (no args)    phone on USB"
      echo "  --wifi       saved Wi-Fi address; if plugged in, switch the phone to Wi-Fi first"
      echo "  --wifi HOST  connect to HOST (IP or Tailscale name), port ${wifiPort} by default"
      exit 1
    }

    if [ ! -e "${device}" ]; then
      echo "phonecam: ${device} missing — run: sudo modprobe v4l2loopback"
      exit 1
    fi

    # ── Connection: USB or Wi-Fi ──────────────────────────────────────────────
    wifi=0
    addr="''${PHONECAM_ADDR:-}"
    [ -n "$addr" ] && wifi=1

    case "''${1:-}" in
      "")        ;;
      -w|--wifi) wifi=1; [ -n "''${2:-}" ] && addr="$2" ;;
      *)         usage ;;
    esac

    statedir="''${XDG_STATE_HOME:-$HOME/.local/state}/phonecam"
    addrfile="$statedir/wifi-addr"

    if [ "$wifi" = 1 ]; then
      if [ -z "$addr" ]; then
        # A USB-attached phone (network serials contain ':' or '.')
        usb=$(${adb} devices | ${awk} 'NR > 1 && $2 == "device" && $1 !~ /[:.]/ { print $1; exit }')

        if [ -n "$usb" ]; then
          ip=$(${adb} -s "$usb" shell ip -f inet addr show wlan0 2>/dev/null \
                 | ${awk} '/inet / { sub(/\/.*/, "", $2); print $2; exit }')
          if [ -z "$ip" ]; then
            echo "phonecam: the phone isn't on Wi-Fi"
            exit 1
          fi
          echo "Switching phone to Wi-Fi adb ($ip:${wifiPort})..."
          ${adb} -s "$usb" tcpip ${wifiPort} >/dev/null || exit 1
          sleep 2
          addr="$ip:${wifiPort}"
          mkdir -p "$statedir"
          printf '%s\n' "$addr" > "$addrfile"
          echo "Saved — you can unplug the phone now."
        elif [ -f "$addrfile" ]; then
          addr=$(cat "$addrfile")
        else
          echo "phonecam: no saved address. Plug the phone in once and run: phonecam --wifi"
          exit 1
        fi
      fi

      case "$addr" in *:*) ;; *) addr="$addr:${wifiPort}" ;; esac

      out=$(${timeout} 10 ${adb} connect "$addr" 2>&1)
      case "$out" in
        *"connected to"*) ;;
        *)
          echo "$out"
          echo "phonecam: can't reach $addr. Check:"
          echo "  - phone and PC on the same network (or both on Tailscale)"
          echo "  - Mullvad: mullvad lan set allow"
          echo "  - phone rebooted? Plug it in and run: phonecam --wifi"
          exit 1
          ;;
      esac
      ${timeout} 10 ${adb} -s "$addr" wait-for-device || {
        echo "phonecam: $addr connected but not ready (authorize the PC on the phone?)"
        exit 1
      }

      target=(--serial="$addr")
      echo "Connected over Wi-Fi: $addr"
    else
      target=(--select-usb)
    fi

    echo "Querying phone cameras..."
    raw=$(${scrcpy} "''${target[@]}" --list-camera-sizes 2>&1) || {
      echo "$raw"
      if [ "$wifi" = 1 ]; then
        echo "phonecam: could not query the phone over Wi-Fi"
      else
        echo "phonecam: could not query the phone (connected? USB debugging on?)"
      fi
      exit 1
    }

    # ── Parse: one row per (camera, size), tab-separated ──────────────────────
    # id  w  h  fpslist  highspeed  <display text>
    rows=$(printf '%s\n' "$raw" | ${awk} \
      -v maxw=${toString encoderMaxW} -v maxh=${toString encoderMaxH} \
      -v maxblocks=${toString encoderMaxBlocks} -v maxbps=${toString encoderMaxBlocksPerSec} '
      function gcd(a, b,  t) { while (b) { t = b; b = a % b; a = t } return a }
      function ratio(w, h,  g) {
        g = gcd(w, h)
        if (w / g <= 21 && h / g <= 21) return (w / g) ":" (h / g)
        return sprintf("%.2f:1", w / h)
      }
      /--camera-id=/ {
        match($0, /--camera-id=([0-9]+)/, a); id = a[1]
        match($0, /\(([a-z]+),/, b);         facing = b[1]
        match($0, /fps=.([0-9, ]+)/, c);     fps = c[1]; gsub(/ /, "", fps)
        hs = 0; next
      }
      /High speed capture/ { hs = 1; next }
      /^[[:space:]]+- [0-9]+x[0-9]+/ {
        match($0, /([0-9]+)x([0-9]+)/, s)

        # size limit, either orientation
        big   = (s[1] > s[2]) ? s[1] : s[2]
        small = (s[1] > s[2]) ? s[2] : s[1]
        if (big > maxw || small > maxh) next

        # macroblock count limit
        blocks = int((s[1] + 15) / 16) * int((s[2] + 15) / 16)
        if (blocks > maxblocks) next

        f = fps
        if (hs) { match($0, /fps=.([0-9, ]+)/, h); f = h[1]; gsub(/ /, "", f) }

        # keep only fps values the encoder can sustain at this size
        n = split(f, arr, ","); ok = ""
        for (i = 1; i <= n; i++)
          if (blocks * arr[i] <= maxbps) ok = ok (ok == "" ? "" : ",") arr[i]
        if (ok == "") next
        f = ok

        key = id SUBSEP s[1] SUBSEP s[2] SUBSEP hs
        if (seen[key]++) next
        printf "%s\t%s\t%s\t%s\t%s\t%-6s %5sx%-5s %-8s %5.1f MP   fps %s%s\n",
          id, s[1], s[2], f, hs,
          facing, s[1], s[2], ratio(s[1], s[2]), s[1] * s[2] / 1e6,
          f, (hs ? "   [high-speed]" : "")
      }
    ')

    if [ -z "$rows" ]; then
      echo "$raw"
      echo "phonecam: no usable camera sizes (check encoder limits in the module)"
      exit 1
    fi

    # ── Pick camera + size ────────────────────────────────────────────────────
    choice=$(printf '%s\n' "$rows" | ${fzf} \
      --delimiter='\t' --with-nth=6 \
      --prompt='camera> ' \
      --header='facing  resolution  ratio  megapixels  fps' \
      --height=60% --reverse) || { echo "Cancelled."; exit 0; }

    IFS=$'\t' read -r id w h fpslist hs _ <<< "$choice"

    # ── Pick fps (auto if only one option) ────────────────────────────────────
    fpsopts=$(printf '%s\n' "$fpslist" | tr ',' '\n' | sort -rn)
    if [ "$(printf '%s\n' "$fpsopts" | wc -l)" -gt 1 ]; then
      fps=$(printf '%s\n' "$fpsopts" | ${fzf} \
        --prompt='fps> ' --height=30% --reverse) || { echo "Cancelled."; exit 0; }
    else
      fps="$fpsopts"
    fi

    # ── Derive bitrate + codec ────────────────────────────────────────────────
    maxrate=80000000
    [ "$wifi" = 1 ] && maxrate=$(( ''${PHONECAM_WIFI_MBPS:-20} * 1000000 ))

    bitrate=$(( w * h * fps * 15 / 100 ))
    [ "$bitrate" -lt 4000000 ]      && bitrate=4000000
    [ "$bitrate" -gt "$maxrate" ]   && bitrate=$maxrate

    if [ -n "$PHONECAM_CODEC" ]; then
      codec="$PHONECAM_CODEC"
    elif [ "$wifi" = 1 ] || [ $(( w * h )) -gt $(( 1920 * 1080 )) ]; then
      codec=h265
    else
      codec=h264
    fi

    extra=()
    [ "$hs" = 1 ] && extra+=(--camera-high-speed)

    # Mirror the image horizontally (on by default; PHONECAM_MIRROR=0 to disable).
    # Applied on the phone, so the v4l2 device itself carries the flipped frames.
    [ "''${PHONECAM_MIRROR:-1}" = 1 ] && extra+=(--capture-orientation=flip0)

    echo "Camera $id  ''${w}x''${h} @ ''${fps}fps  $codec  $(( bitrate / 1000000 )) Mbps  → ${device}"

    exec ${scrcpy} \
      "''${target[@]}" \
      --video-source=camera \
      --camera-id="$id" \
      --camera-size="''${w}x''${h}" \
      --camera-fps="$fps" \
      --video-codec="$codec" \
      --video-bit-rate="$bitrate" \
      --video-codec-options="frame-rate:int=$fps" \
      "''${extra[@]}" \
      --no-audio \
      --no-playback \
      --v4l2-sink=${device}
  '';
in
{
  # Uses config.boot.kernelPackages, so it follows linuxPackages_latest on desktop
  boot.extraModulePackages = [ config.boot.kernelPackages.v4l2loopback ];
  boot.kernelModules       = [ "v4l2loopback" ];
  boot.extraModprobeConfig = ''
    options v4l2loopback devices=1 video_nr=${videoNr} card_label="Phone Webcam" exclusive_caps=1
  '';

  environment.systemPackages = [
    phonecam
    pkgs.android-tools   # adb on the command line (phonecam uses its own copy)
    pkgs.v4l-utils       # v4l2-ctl --list-devices for debugging
  ];
}