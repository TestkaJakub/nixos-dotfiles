{ pkgs, config, ... }:

# ── Microsoft-compatible fonts for office suites ───────────────────────────────
#   vista-fonts  Calibri, Cambria, Candara, Consolas, Constantia, Corbel (unfree)
#   corefonts    Arial, Times New Roman, Courier New, Verdana, Georgia…
#   carlito      metric-compatible Calibri replacement (open)
#   caladea      metric-compatible Cambria replacement (open)
#
# LibreOffice picks them up through fontconfig (fonts.packages). OnlyOffice runs
# in an FHS/bwrap sandbox, can't see system fonts and won't follow symlinks, so
# real copies go to ~/.local/share/fonts/office and its font cache is cleared
# when the set changes.
let
  user = config.profile.username;
  officeFonts = with pkgs; [ vista-fonts corefonts carlito caladea ];
  joined = pkgs.symlinkJoin { name = "office-fonts"; paths = officeFonts; };
in
{
  fonts.packages = officeFonts;

  home-manager.users.${user} = { lib, ... }: {
    home.activation.officeFonts = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      dest="$HOME/.local/share/fonts/office"
      stamp="$dest/.source"
      if [ "$(cat "$stamp" 2>/dev/null)" != "${joined}" ]; then
        rm -rf "$dest"
        mkdir -p "$dest"
        find -L ${joined}/share/fonts -type f \( -iname '*.ttf' -o -iname '*.otf' \) \
          -exec cp -L --no-preserve=mode {} "$dest"/ \;
        echo "${joined}" > "$stamp"
        # OnlyOffice regenerates this on next start
        rm -rf "$HOME/.local/share/onlyoffice/desktopeditors/data/fonts"
      fi
    '';
  };
}