{
  lib,
  stdenv,
  rustPlatform,
  fetchgit,
  fetchurl,
  pkg-config,
  autoPatchelfHook,
  cmake,
  autoconf,
  automake,
  libtool,
  llvmPackages,
  perl,
  zlib,
  sqlite,
  alsa-lib,
  opus,
  soapysdr,
  wayland,
  libxkbcommon,
  libxcursor,
  vulkan-loader,
  libglvnd,
  mesa,
  nrsc5,
  fdk_aac,
  limesuite,
}:

let
  # RADE's build compiles a patched Opus (FARGAN vocoder) from the release
  # tarball. Upstream fetches it from downloads.xiph.org, which a Nix build
  # sandbox cannot reach, so prefetch it here (upstream's own
  # packaging/fetch-opus.sh mirror first, same pinned SHA-256) and hand it
  # over via SDROXIDE_OPUS_TARBALL.
  opusTarball = fetchurl {
    url = "https://github.com/dividebysandwich/sdroxide/releases/download/opus-model/opus-1.6.1.tar.gz";
    hash = "sha256:b/y1kyB76SWE3xWzJGbtZLvsmRCfAHyCIF8BlFckEaE=";
  };
in
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "sdroxide";
  version = "1.9.0";

  src = fetchgit {
    url = "https://github.com/dividebysandwich/sdroxide";
    rev = "v${finalAttrs.version}";
    hash = "sha256-3luK6WHU3fEcjw629JoKvCfzyfhPNGXRPKv8eWEMS6c=";
    # fetchgit fetches submodules by default; they are required even for a
    # minimal build (vendor/rade_c, mercury, data2g, xng, faad2, ...).
  };

  cargoHash = "sha256-A07dFADpHX1dVkGSnhoTG9bzpvx45vdLLQdLxkwWc3c=";

  # Default features minus `voili`: SoapySDR (`soapy`) and the embedded
  # rtl_433 ISM decoders (`rtl433`) are kept. `voili` pulls in Burn/CubeCL
  # (Vulkan) and downloads its model at run time; without it sdroxide falls
  # back to RNNoise, per upstream.
  cargoFeatures = [
    "soapy"
    "rtl433"
  ];

  # `cargo test` needs SDR hardware / network for many of the crates and
  # takes a long time; just build.
  doCheck = false;

  nativeBuildInputs = [
    pkg-config
    autoPatchelfHook
    cmake
    autoconf
    automake
    libtool
    llvmPackages.libclang.lib # libclang.so for bindgen
    perl
  ];

  buildInputs = [
    zlib # Data2G's CMake: use the system one instead of fetching upstream's
    sqlite # libsqlite3-sys (rusqlite, no bundled feature) via pkg-config
    alsa-lib # cpal + ALSA sequencer (MIDI)
    opus # audiopus_sys via pkg-config (avoids its vendored CMake build)
    soapysdr # vendored soapysdr crate via pkg-config
    wayland # winit Wayland backend (dlopen'd, see appendRunpaths)
    libxkbcommon # winit (dlopen'd via xkbcommon-dl)
    libxcursor # winit X11 backend (dlopen'd via xcursor)
    vulkan-loader # wgpu-hal/ash dlopen()s libvulkan.so.1
    libglvnd # wgpu-hal/glow dlopen()s libEGL.so.1 / libGL.so.1
    mesa # Vulkan/GL drivers (libvulkan_*.so, dri) for the above
    nrsc5 # HD Radio: dlopen()s libnrsc5.so (no SOVERSION; bare name)
    fdk_aac # DRM audio: vendor/dream dlopen()s libfdk-aac.so.2
    limesuite # LimeSDR: dlopen()s libLimeSuite.so (bare name first)
  ];

  # Several libraries are loaded with dlopen() at run time (winit's
  # wayland-client/xkbcommon-dl/xcursor, wgpu-hal's ash/glow, and the
  # optional libnrsc5 / libfdk-aac), so they never appear as DT_NEEDED
  # and the fixup phase's `patchelf --shrink-rpath` drops their
  # directories from the RPATH — leaving "The wayland library could not
  # be loaded", no WGPU surface, or a greyed-out HD Radio mode at
  # runtime. Append them back via autoPatchelfHook (which runs in
  # postFixup, after the shrink); plain addAutoPatchelfSearchPath would
  # only make the dirs searchable for DT_NEEDED deps, not add them to
  # the RPATH. (libperseus-sdr is dlopen'd the same way, but nixpkgs
  # has no package for it, so Perseus stays optional as upstream
  # intends.)
  appendRunpaths = [
    "${wayland}/lib"
    "${libxkbcommon}/lib"
    "${libxcursor}/lib"
    "${vulkan-loader}/lib"
    "${libglvnd}/lib"
    "${mesa}/lib"
    "${nrsc5}/lib"
    "${fdk_aac}/lib"
    "${limesuite}/lib"
  ];

  env = {
    LIBCLANG_PATH = "${llvmPackages.libclang.lib}/lib";
    # bindgen's clang does not inherit the compiler's include paths.
    BINDGEN_EXTRA_CLANG_ARGS = "-I${stdenv.cc.libc.dev}/include -I${stdenv.cc.cc}/include";
    SDROXIDE_OPUS_TARBALL = opusTarball;
    # audiopus_sys's vendored Opus CMakeLists requires < 3.5, which CMake 4
    # refuses; upstream's release workflow sets this too.
    CMAKE_POLICY_VERSION_MINIMUM = "3.5";
  };

  postInstall = ''
    # Desktop entry, icons and udev rules shipped by upstream's packaging/,
    # installed the Nix way ($out/etc/udev/rules.d is picked up by
    # services.udev.packages in the sdr module).
    install -Dm644 packaging/linux/sdroxide.desktop \
      $out/share/applications/sdroxide.desktop
    install -Dm644 packaging/icons/sdroxide.svg \
      $out/share/icons/hicolor/scalable/apps/sdroxide.svg
    for size in 16 24 32 48 64 128 256 512; do
      install -Dm644 packaging/icons/sdroxide-$size.png \
        $out/share/icons/hicolor/''${size}x''${size}/apps/sdroxide.png
    done
    install -Dm644 packaging/linux/60-sdroxide-*.rules \
      -t $out/etc/udev/rules.d

    # Spoken-announcement voice (Piper ONNX, ~60 MB). sdroxide looks for
    # voices in <exe-dir>/voices first, so put them beside the binary rather
    # than under $out/share (which it only ever checks as /usr/share).
    install -Dm644 assets/voices/en_US-hfc_female-medium.onnx \
      assets/voices/en_US-hfc_female-medium.onnx.json \
      assets/voices/en_US-hfc_female-medium.MODEL_CARD \
      -t $out/bin/voices
  '';

  meta = with lib; {
    description = "PowerSDR/Thetis-style SDR transceiver with a native GUI, browser web UI, and FT8/FT4 digital modes";
    homepage = "https://github.com/dividebysandwich/sdroxide";
    license = [
      licenses.gpl3Plus # workspace license
      licenses.agpl3Plus # DeepCW CW decoder (crates/sdroxide-deepcw)
    ];
    mainProgram = "sdroxide";
    platforms = platforms.linux;
    maintainers = [ ];
  };
})
