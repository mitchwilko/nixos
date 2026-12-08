# Calibre with Camoufox + browserforge, for recipes (e.g. Reuters)
# that use Calibre's browser automation.
inputs: final: prev:

let
  camoufox = inputs.camoufox-nix.packages.${final.stdenv.hostPlatform.system}.camoufox-bin;
  py = final.python3Packages;
in
{
  calibre = prev.calibre.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      bin="$(find ${camoufox}/ -type f -name camoufox-bin -perm -u+x | head -n1)"
      test -n "$bin" || { echo "calibre: camoufox-bin not found in ${camoufox}" >&2; exit 1; }
      dir="$(dirname "$bin")"
      substituteInPlace setup/resources.py \
        --replace-fail "if not opts.system_camoufox:" "if False:" \
        --replace-fail "parts = opts.system_camoufox.split(os.pathsep)" \
                       "parts = '$bin:$dir'.split(os.pathsep)"
    '';

    preFixup = ''
      qtWrapperArgs+=(
        --prefix PYTHONPATH : ${py.makePythonPath [ py.browserforge ]}
        --prefix LD_LIBRARY_PATH : ${final.lib.makeLibraryPath (with final; [
          gtk3 glib dbus-glib libGL alsa-lib libpulseaudio pciutils wayland
          xorg.libX11 xorg.libXcomposite xorg.libXdamage xorg.libXext
          xorg.libXfixes xorg.libXrandr xorg.libXrender xorg.libXtst
          xorg.libXi xorg.libXcursor xorg.libxcb
        ])}
      )
    '' + (old.preFixup or "");
  });
}
