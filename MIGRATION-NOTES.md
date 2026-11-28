# Migrate to btrc's restructured standard library (Wave 10)

Semu now builds against the stdlib as btrc restructured it: ten domains, a Core prelude, `.length`, `==`, `[]`/`{}`, and `Steam` as its own package in schiffy91/steam-cli. Nothing here was built by Semu's own gate: the btrc revision that has this stdlib is not on GitHub yet, so `flake.lock` still pins the old compiler.

## What changed

**The codemod** (first commit, no hand edits): `python3 -m src.devex.migrate --in-place` over every `.btrc` file and `btrc.toml`, from btrc `a299d644c`. 152 of 201 files changed: stdlib imports moved to their new domains, the Core prelude imports (`Vector`, `Map`, `JSON`, `Bytes`, `DateTime`) removed, `.len()`/`.size()` on collections it could type became `.length`, `.equals()` became `==`, `new Vector<T>()`/`new Map<K, V>()` became `[]`/`{}`, and `JSONValue.readFile(p)` became `JSONValue.parse(Path.readAll(p))`.

**By hand:**

- **337 more `.size()` calls became `.length`.** The codemod flagged them and left them, because the receiver's type is declared in another file (`JSONValue`, `Vector` fields). They were rewritten at the positions the compiler reported.
- **`CLIArgs(argc, argv)` is private now.** `src/semu.btrc` takes `main(Vector<string> args)` and calls `CLIArgs.from(args)`. The three contract helpers that built a `char*` array to call `SemuCli` pass their words to `CLIArgs.from` instead.
- **`Console.fatal` is gone.** The contract fixture (`tests/contracts/support.btrc`, 8 sites, and one in `spec/bezel_emit.btrc`) throws the message instead. A broken fixture still stops the run.
- **`stat` and `lstat` can no longer be called from `.btrc`.** btrc's file system provider binds `struct stat` for its own module, so strict imports reject it elsewhere. `semu mods migrate` needs a path's device, and its contract an entry's inode. With btrc `a299d644c` the stdlib exposed neither, so the first pass put the two `stat(2)` reads in a header of their own. btrc's fix pass (`8525f5920`) added `FileSystem.inspect(path, followLinks)` with `FileSnapshot.device()` and `inode()`, so `SemuModMover.device` in `src/mods/move.btrc` and the `mods_migrate` contract read them through it, and that header is gone. One difference from the header: `FileSystem.inspect` returns null only when nothing is there and throws for any other failure (permission denied, a path through a regular file), where the header returned -1 for all of them. The file-type and size reads in `src/mods/move.btrc` and `tests/contracts/spec/input_delivery.btrc` use `FileSystem.stat` (`FileStatus`).
- **Steam comes from steam-cli.** `import Library.Steam.SteamShortcuts;` is `import Steam.SteamShortcuts;`. `btrc.toml` declares `Steam = { path = "build/steam-cli" }`, `flake.nix` has the `steam-cli` input (following this flake's `nixpkgs` and `btrc`), `make` links the input at `build/steam-cli`, and the two Nix builds that transpile under the root manifest (`semu_program.nix`, the `contracts` check) place it there. `btrc.lock` is regenerated for the new dependency.
- **`--no-stdlib` is dropped where a program uses the prelude.** In strict mode that flag used to do nothing; it now switches the prelude off. It is gone from the Makefile, `semu_program.nix`, the `contracts` check and the four scripts that transpile `tests/visual/virtual_pad.btrc`. The renderer libraries, the loader, the RetroArch bridge and the synthetic core keep `--no-stdlib --no-dce`: they import what they use, and with `--no-dce` a prelude would be emitted into each library.
- **`semu_program.nix` now takes `btrc.toml`, `btrc.lock` and `input_codes_abi.h`.** The program build had no manifest; it needs one for the Steam dependency.
- **`input_codes_abi.h` reads on macOS.** It included `<linux/input-event-codes.h>` unconditionally, so every transpile under the root manifest failed on macOS (with the pinned compiler too). It now includes `src/launch/semu_evdev.h` off Linux, which defines the same codes. Without this the macOS `semu-program` build would have broken as soon as it received the manifest.
- **`tests/visual` has its own `btrc.toml`.** Every program under the root manifest needs `build/steam-cli` to exist, even one that imports nothing from it. The harness programs are transpiled alone in containers and on the Deck, so their own manifest keeps them free of that dependency.

**The improved codemod** (btrc `8525f5920`, rerun over this branch): it removed the `Strings` import from 98 files, because the Core prelude supplies `Strings` too, and wrote `Path.readJSON(p)` for `JSONValue.parse(Path.readAll(p))` at 7 sites (the same call). It changed nothing under `src/renderer` or `tests/integration`, whose programs keep `--no-stdlib --no-dce` and their explicit imports.

**`.data` audit:** no file in this repository reads a collection's `.data`, `.len` or `.cap`. There was nothing to replace.

## What was checked, and how

All of it with the Python reference compiler of the new tree (`python3 -m src.compiler.python.main --strict-imports --no-cache`), on macOS aarch64: btrc `a299d644c` for the first pass, and again with btrc `8525f5920` (main plus the stdlib and codemod fix pass) after this branch moved to `FileSystem.inspect` and took the improved codemod's changes. Every result below holds for both unless it says otherwise. "linux-aarch64" below means `--target linux-aarch64` against a header sysroot assembled from glibc and linux-headers store paths that were already on this machine. It exercises the Linux providers and the real kernel headers, but it is not a Linux build.

| Program | Result |
| --- | --- |
| `src/semu.btrc` | Transpiles with no diagnostics for macOS and linux-aarch64. The macOS C compiles with `cc -std=c11` and runs. |
| `tests/contracts/main.btrc` | Transpiles with no diagnostics for macOS and linux-aarch64. The macOS C compiles and runs (see below). |
| `tests/visual/virtual_pad.btrc` | Transpiles with no diagnostics for linux-aarch64, with `build/steam-cli` absent. |
| `src/renderer`: `preload/semu_window`, `preload/semu_preload`, `loader/loader_probe`, `loader/semu_renderer_loader` | Transpile with no diagnostics under `--no-stdlib --no-dce`. |
| `src/renderer`: `libsemurenderer`, `vulkan/semu_vulkan_metal`, `vulkan/semu_vulkan_layer`, `retroarch/runtime_bridge` | Not transpiled here: librashader, Vulkan and the generated `semu_renderer.h` headers are not on this machine. The pinned compiler stops at the same header on the unmigrated tree. The codemod changed two renderer files (`action_abi.btrc`, `loader_probe.btrc`), and both are in programs that do transpile. |
| `tests/visual/render_host.btrc` | Fails the same way before and after (43 unresolved `GL_*`/librashader names, 12 warnings), with the pinned compiler and the new one. Not caused by this change, not fixed by it. |
| `tests/integration/synthetic_core.btrc` | Not transpiled: it needs `libretro.h`. The codemod did not change it. |

182 of the 197 `.btrc` files are in a program that transpiled here with no diagnostics. The other 15 are the renderer's GL, librashader and Vulkan modules, the RetroArch bridge, the synthetic core and the render host. Every stdlib import in the tree names a module that exists in the new stdlib.

**Behaviour, old against new.** The CLI was also built from the unmigrated tree with the pinned compiler (btrc `5b17cbaf`). `semu build configs` for `linux-desktop`, `steam-deck` and `macos` writes the same 63 files, byte for byte, from both binaries.

The contract tests were built twice on macOS and run with the same environment: from the unmigrated tree with the pinned compiler (plus this branch's `input_codes_abi.h`, without which that tree cannot be transpiled on macOS at all), and from this branch with the new compiler. The two runs print the same 132 lines and the same failures. A third build, from this branch with btrc `8525f5920`, prints the same lines and the same failures again; it includes the `mods_migrate` contract, whose inode checks ("each entry keeps its inode", "reverse renames all six back") now read through `FileSystem.inspect`. 11 contracts fail in both: five say that the pinned bezel tree is missing (`make bezel-tree` was not run), five more are about the DS shell and the bezel mirrors, and one reads `/proc`. Every other contract passes in both.

**Nix.** `nix eval --no-write-lock-file` resolves the new `steam-cli` input and `lib.steamPackage`, and evaluates `packages.aarch64-darwin.semu-program` and `packages.x86_64-linux.semu-program` to derivations. The edited Nix files parse. The `contracts` check was not evaluated (its evaluation did not finish here), nothing was built, and `flake.lock` was not written.

## What could not be checked on macOS

- The Linux build itself: `make build`, `make test` with the bezel tree, `nix flake check`, the headless RetroArch checks and everything on the Deck.
- The four renderer programs and the synthetic core named above.
- The contracts that need the pinned Mega Bezel tree or Linux's `/proc`.

## Remaining steps

1. Land the restructured stdlib in btrc, with the fix pass, then bump the input: `nix flake update btrc` in `src/renderer`, `config/emulators/retroarch` and `config/emulators/pcsx2`, then at the root. All four locks pin btrc.
2. Pin `steam-cli` to the head commit of its migration pull request (branch `btrc-wave10`): `nix flake lock --override-input steam-cli github:schiffy91/steam-cli/<commit>`. The first `nix` command after this change adds the input to `flake.lock` on its own, at steam-cli's `main`, which still has the old imports.
3. Regenerate the committed C: `ci/generated.sh`, then update the locks that name `src/renderer` and commit both. The new compiler's output for `loader/semu_renderer_loader.btrc` differs from the committed file (the pinned compiler reproduces it exactly), so the `generated-c` check fails until this is done.
4. If `btrc.lock` changes on the first transpile (it records the Steam package's manifest hash), commit it.
5. Run the gate: `make build && make test`, then `nix flake check` (`make nix-check`) on Linux and on the Mac.

## Merge order

1. btrc: the restructured stdlib and the fix pass.
2. schiffy91/steam-cli: its Wave 10 migration. This repository imports `Steam.SteamShortcuts` from it.
3. This branch.
4. schiffy91/nixos takes Semu as a flake input that follows its btrc, so its bump needs this branch merged.
