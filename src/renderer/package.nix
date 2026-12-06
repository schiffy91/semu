# The shared renderer: shaders through librashader, bezels, the Semu overlay. Emulators reach it through
# libsemurendererloader at run time; the preload, window shim and Vulkan layer and stand-in link it.
{ lib, stdenv, btrcpy, librashader, writeText, rendererRoot, vulkan-headers, libglvnd, moltenvk }:

let
  rendererSource = lib.fileset.toSource {
    root = rendererRoot;
    fileset = rendererRoot;
  };
  rendererHeader = import (rendererRoot + "/semu_render_header.nix") { inherit writeText; };
in
stdenv.mkDerivation {
  pname = "semu-renderer";
  version = "3";
  src = rendererSource;
  dontConfigure = true;
  allowSubstitutes = false;  # compiled by Semu, never a cache binary
  strictDeps = true;
  nativeBuildInputs = [ btrcpy ];
  buildInputs = [ librashader vulkan-headers ] ++ lib.optionals stdenv.hostPlatform.isLinux [ libglvnd ] ++ lib.optionals stdenv.hostPlatform.isDarwin [ moltenvk ];

  # btrc's typed header reader resolves the declared native bindings before $CC
  # runs, so it needs the include paths too, not just the compile flags below.
  CPATH = lib.makeSearchPathOutput "dev" "include" ([ librashader vulkan-headers ]
    ++ lib.optionals stdenv.hostPlatform.isLinux [ libglvnd ]
    ++ lib.optionals stdenv.hostPlatform.isDarwin [ moltenvk ]);

  buildPhase = ''
    export HOME="$TMPDIR"  # btrcpy writes its cache under $HOME
    btrcpy libsemurenderer.btrc -o semu_renderer.c --strict-imports --no-cache --no-stdlib --no-dce
    $CC -c semu_renderer.c -o semu_renderer.o -std=c11 -O2 -fPIC -Wall -Wno-unused-function \
      -DLIBRA_RUNTIME_OPENGL=1 -DSTB_IMAGE_IMPLEMENTATION -DSTBI_ONLY_PNG -DSTBI_ONLY_JPEG -I${librashader}/include -I.
  '' + (if stdenv.hostPlatform.isDarwin then ''
    printf '%s\n' _semu_render_context_invalidate_gl _semu_render_game_gl _semu_render_post_ui_gl _semu_render_passthrough_gl > exports.txt
    $CC -dynamiclib -Wl,-exported_symbols_list,exports.txt -install_name "$out/lib/libsemurenderer.dylib" \
      semu_renderer.o -L${librashader}/lib -Wl,-rpath,${librashader}/lib -lrashader -lm -o libsemurenderer.dylib
    # DYLD_INSERT_LIBRARIES shim for standalone emulators: fullscreen on the frontend's Space, and an
    # OpenGL emulator (Dolphin) composed at -[NSOpenGLContext flushBuffer].
    cp ${rendererHeader} semu_renderer.h
    btrcpy preload/semu_window.btrc -o semu_window.c --strict-imports --no-cache --no-stdlib --no-dce
    $CC -c semu_window.c -o semu_window.o -std=c11 -O2 -fPIC -Wall -Wno-unused-function -Wno-incompatible-function-pointer-types -I.
    $CC -dynamiclib -Wl,-init,_semu_window_load -Wl,-exported_symbols_list,/dev/null -install_name "$out/lib/libsemuwindow.dylib" \
      semu_window.o -L. -lsemurenderer -framework AppKit -framework CoreFoundation -lobjc -o libsemuwindow.dylib
    # Stand-in for MoltenVK: Vulkan emulators compose at present (they load MoltenVK directly, never a layer).
    btrcpy vulkan/semu_vulkan_metal.btrc -o semu_vulkan_metal.c --strict-imports --no-cache --no-stdlib --no-dce
    $CC -c semu_vulkan_metal.c -o semu_vulkan_metal.o -std=c11 -O2 -fPIC -Wall -Wno-unused-function -Wno-incompatible-pointer-types \
      -Wno-incompatible-function-pointer-types -DVK_USE_PLATFORM_METAL_EXT -I.
    aliases=""
    for entry in GetInstanceProcAddr GetDeviceProcAddr CreateInstance DestroyInstance CreateDevice DestroyDevice CreateSwapchainKHR DestroySwapchainKHR QueuePresentKHR GetDeviceQueue GetDeviceQueue2; do
      aliases="$aliases -Wl,-alias,_semu_vk$entry,_vk$entry"
    done
    $CC -dynamiclib semu_vulkan_metal.o -L. -lsemurenderer $aliases -Wl,-reexport_library,${moltenvk}/lib/libMoltenVK.dylib \
      -install_name "$out/lib/semu-vulkan/libvulkan.dylib" -o libsemuvulkan.dylib
    # The same stand-in for an app that bundles its own MoltenVK (Ryujinx): placed as its libMoltenVK.dylib,
    # it re-exports the original renamed beside it. Linked against a renamed copy, so nothing is modified
    # after the linker signs it.
    cp ${moltenvk}/lib/libMoltenVK.dylib libMoltenVK.real.dylib
    chmod u+w libMoltenVK.real.dylib
    install_name_tool -id @loader_path/libMoltenVK.real.dylib libMoltenVK.real.dylib
    $CC -dynamiclib semu_vulkan_metal.o -L. -lsemurenderer $aliases -Wl,-reexport_library,libMoltenVK.real.dylib \
      -install_name @loader_path/libMoltenVK.dylib -o libsemuvulkan-beside.dylib
  '' else ''
    cat > exports.map <<'MAP'
    { global: semu_render_context_invalidate_gl; semu_render_game_gl; semu_render_post_ui_gl; semu_render_passthrough_gl; local: *; };
    MAP
    $CC -shared -Wl,-z,defs -Wl,-soname,libsemurenderer.so -Wl,--version-script=exports.map \
      semu_renderer.o -L${librashader}/lib -Wl,-rpath,${librashader}/lib -lrashader -lm -o libsemurenderer.so
    # LD_PRELOAD shim for SDL2 + OpenGL emulators: composes at SDL_GL_SwapWindow.
    cp ${rendererHeader} semu_renderer.h
    btrcpy preload/semu_preload.btrc -o semu_preload.c --strict-imports --no-cache --no-stdlib --no-dce
    $CC -c semu_preload.c -o semu_preload.o -std=c11 -O2 -fPIC -Wall -Wno-unused-function -D_GNU_SOURCE -I.
    cat > preload.map <<'MAP'
    { global: SDL_GL_SwapWindow; eglSwapBuffers; glXSwapBuffers; XIQueryPointer; local: *; };
    MAP
    $CC -shared -Wl,-soname,libsemupreload.so -Wl,--version-script=preload.map \
      semu_preload.o -L. -Wl,-rpath,$out/lib -lsemurenderer -ldl -o libsemupreload.so
    # LD_PRELOAD shim for Xcursor-themed emulators that unhide with XUndefineCursor / None (wxGTK/Cemu).
    btrcpy preload/semu_cursor_preload.btrc -o semu_cursor_preload.c --strict-imports --no-cache --no-stdlib --no-dce
    $CC -c semu_cursor_preload.c -o semu_cursor_preload.o -std=c11 -O2 -fPIC -Wall -Wno-unused-function -D_GNU_SOURCE -I.
    cat > cursor_preload.map <<'MAP'
    { global: XDefineCursor; XUndefineCursor; XIDefineCursor; XIUndefineCursor; local: *; };
    MAP
    $CC -shared -Wl,-soname,libsemucursor.so -Wl,--version-script=cursor_preload.map \
      semu_cursor_preload.o -ldl -o libsemucursor.so
    # Vulkan layer for Vulkan emulators: composes into the swapchain image at present.
    btrcpy vulkan/semu_vulkan_layer.btrc -o semu_vulkan_layer.c --strict-imports --no-cache --no-stdlib --no-dce
    $CC -c semu_vulkan_layer.c -o semu_vulkan_layer.o -std=c11 -O2 -fPIC -Wall -Wno-unused-function -Wno-incompatible-pointer-types -D_GNU_SOURCE -I. -Ipreload
    cat > vulkan.map <<'MAP'
    { global: semu_vkGetInstanceProcAddr; semu_vkGetDeviceProcAddr; semu_touch_unmap; semu_pointer_sample; local: *; };
    MAP
    $CC -shared -Wl,-soname,libsemuvulkan.so -Wl,--version-script=vulkan.map \
      semu_vulkan_layer.o -L. -Wl,-rpath,$out/lib -lsemurenderer -lEGL -ldl -o libsemuvulkan.so
  '');

  installPhase = ''
    mkdir -p "$out/include" "$out/lib"
    cp ${rendererHeader} "$out/include/semu_renderer.h"
  '' + (if stdenv.hostPlatform.isDarwin then ''
    cp libsemurenderer.dylib "$out/lib/libsemurenderer.dylib"
    cp libsemuwindow.dylib "$out/lib/libsemuwindow.dylib"
    mkdir -p "$out/lib/semu-vulkan"
    cp libsemuvulkan.dylib "$out/lib/semu-vulkan/libvulkan.dylib"
    mkdir -p "$out/lib/semu-vulkan/beside"
    cp libsemuvulkan-beside.dylib "$out/lib/semu-vulkan/beside/libMoltenVK.dylib"
    ln -s libsemurenderer.dylib "$out/lib/libsemurenderer.so"  # one SEMU_RENDERER_LIBRARY path on every platform
  '' else ''
    cp libsemurenderer.so "$out/lib/libsemurenderer.so"
    cp libsemupreload.so "$out/lib/libsemupreload.so"
    cp libsemucursor.so "$out/lib/libsemucursor.so"
    cp libsemuvulkan.so "$out/lib/libsemuvulkan.so"
    mkdir -p "$out/share/vulkan/explicit_layer.d"
    cat > "$out/share/vulkan/explicit_layer.d/semu_compositor.json" <<JSON
    {
      "file_format_version": "1.0.0",
      "layer": {
        "name": "VK_LAYER_SEMU_compositor",
        "type": "GLOBAL",
        "library_path": "$out/lib/libsemuvulkan.so",
        "api_version": "1.3.0",
        "implementation_version": "1",
        "description": "Semu bezels and shaders, drawn into the swapchain image at present",
        "functions": { "vkGetInstanceProcAddr": "semu_vkGetInstanceProcAddr", "vkGetDeviceProcAddr": "semu_vkGetDeviceProcAddr" }
      }
    }
    JSON
  '');

  doInstallCheck = true;
  installCheckPhase = ''
  '' + lib.optionalString (!stdenv.hostPlatform.isDarwin) ''
    nm -D --defined-only "$out/lib/libsemurenderer.so" | awk '{ print $3 }' | sort > actual
    printf '%s\n' semu_render_context_invalidate_gl semu_render_game_gl semu_render_post_ui_gl semu_render_passthrough_gl | sort > expected
    cmp expected actual
  '' + ''
    btrcpy loader/loader_probe.btrc -o loader_probe.c --strict-imports --no-cache --no-stdlib --no-dce  # emulators link the loader: prove it forwards
    $CC loader_probe.c -std=c11 -O1 -o loader_probe -ldl
    test "$(SEMU_RENDERER_LIBRARY="$out/lib/libsemurenderer.so" ./loader_probe)" = "-1"
    test "$(SEMU_RENDERER_LIBRARY=/nonexistent/libsemurenderer.so ./loader_probe 2>/dev/null)" = "0"
  '';

  passthru = { abi = 3; header = rendererHeader; };
  meta.description = "Semu direct in-process OpenGL renderer";
}
