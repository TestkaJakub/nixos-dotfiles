{ lib, ... }:

# ── Locale ─────────────────────────────────────────────────────────────────────
# Declares localisation options used by other flakes.
{
  options.locale = {
    keyboardLayout = lib.mkOption {
      type        = lib.types.str;
      default     = "pl";
      description = "XKB keyboard layout identifier.";
    };

    consoleKeyMap = lib.mkOption {
      type        = lib.types.str;
      default     = "pl2";
      description = "Linux console keymap (loadkeys name).";
    };

    timezone = lib.mkOption {
      type        = lib.types.str;
      default     = "Europe/Warsaw";
      description = "System timezone (TZ database name).";
    };

    latitude = lib.mkOption {
      type        = lib.types.float;
      default     = 52.4;
      description = "Geographic latitude, used for sunrise/sunset (desktop/6.living-worlds.nix).";
    };

    longitude = lib.mkOption {
      type        = lib.types.float;
      default     = 17.0;
      description = "Geographic longitude, used for sunrise/sunset (desktop/6.living-worlds.nix).";
    };

    defaultLocale = lib.mkOption {
      type        = lib.types.str;
      default     = "en_US.UTF-8";
      description = "System default locale.";
    };

    extraLocales = lib.mkOption {
      type        = lib.types.listOf lib.types.str;
      default     = [ "pl_PL.UTF-8/UTF-8" "en_GB.UTF-8/UTF-8" ];
      description = "Additional locales to generate.";
    };
  };
}
