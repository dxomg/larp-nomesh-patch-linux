# larp-nomesh-patch — Linux / Proton build

This package lets you run the **NoMesh compatibility patch for LARP** on Linux
or SteamOS. It is **not a native Linux binary**: LARP is a D3D12 program, and
the `bin/larp.exe` in this package is a Windows executable that runs inside
**Steam Proton (vkd3d-proton)**. The patch's compute mesh-shader emulation,
no-barycentrics lowering and non-RT fallbacks apply as they do on Windows.

Tested expectations are the same as the Windows build: Volta (V100 / Titan V),
Pascal (GTX 10xx) and experimentally AMD RDNA 1 (RX 5000). Performance under
Proton depends on the Vulkan driver (NVIDIA proprietary, RADV) and Proton
version. This is an experimental package: keep a working installation and your
saves as a fallback.

## Requirements

- Steam Proton **Experimental** or **GE-Proton 11-16+** (older versions can
  fail to compile some shaders), with `umu-run` from `umu-launcher`.
- A Vulkan driver for your GPU (NVIDIA driver or Mesa RADV).
- `wine`, `winetricks` are used by `linux/setup.sh` to install Microsoft's
  real `d3dcompiler_47.dll`; Proton's built-in stub can leave the world black.
- Steam's Proton prefix is reused. It is stored outside this folder under
  `~/.local/share/larp` by default (XDG directories are respected).

## Install and launch

1. Extract the whole zip into a folder, for example `~/larp-nomesh/`. Keep
   `bin/`, `linux/`, `docs/`, `patches/` and `tools/` together.
2. One-time setup:

   ```bash
   cd ~/larp-nomesh/linux
   ./setup.sh
   ```

   `./setup.sh --check` reports the detected Proton, prefix and compiler
   without changing anything.
3. Launch (the script handles Proton, the prefix, paths and `play.log`):

   ```bash
   ./run.sh /path/to/your/game/game_scarlett_master.exe
   ```

   For lower VRAM pressure use Series S:

   ```bash
   ./run.sh /path/to/your/game/game_scarlett_master.exe --console series-s
   ```

   `./run.sh --print-env <game-exe>` shows the resolved environment without
   launching, and `./run.sh --dry-run <game-exe>` prepares everything but does
   not pass `--execute` to LARP. `./run.sh --gpu nvidia|amd` overrides GPU
   detection.

The in-game F10 menu works as on Windows. Start with frame generation off and
the default upscaler; change one setting per run.

## NoMesh settings on Linux

Copy `linux/config.example.env` to `~/.config/larp/linux.env` and edit it.
That file already contains a commented **NoMesh** section with the important
variables. Most are auto-detected; uncomment them only when diagnosing a GPU
whose capabilities Proton/vkd3d-proton reports incorrectly:

| Variable | Effect when set to `1` |
| --- | --- |
| `LARP_MESH_EMULATION` | Force compute mesh-shader emulation instead of hardware mesh shaders. |
| `LARP_NO_BARYCENTRICS` | Disable `SV_Barycentrics` / `attributeAtVertex`. |
| `LARP_ALLOW_NO_RT` | Allow running without hardware DXR Tier 1.1. |
| `LARP_RT_MISS` | Lower ray queries as clean misses (default `1` on non-DXR GPUs). |
| `LARP_SKIP_SHADOW_MESH` | `far` / `keep=2` / `keep=1` / `1` to skip shadow mesh cascades. |
| `LARP_MESH_EMU_MB` | Scratch buffer per emulation slot (MB); leave unset by default. |

`LARP_LOOP_EXIT` / `LARP_JOIN_EDGES` and `LARP_WINE_NO_SPARSE` already default
to their Wine-safe values under Proton — do not override them unless you are
testing a specific workaround. The full variable reference is in
`docs/environment-variables.md` (in the `docs/` folder) and in the upstream
[environment variable docs](https://github.com/larpcity/larp/blob/main/docs/environment-variables.md).

`patches/` contains the source patch series used to build `bin/larp.exe`, and
`tools/` contains the benchmark/diagnostic helpers. They need the matching
upstream LARP source tree; players do not need them to run the game.

## Troubleshooting

- **Black world/models but working UI**: Proton's stub `d3dcompiler_47.dll`.
  Re-run `linux/setup.sh` (or `winetricks -q d3dcompiler_47`) to install the
  real compiler.
- **No Proton found**: install `umu-launcher` and Proton, or set `PROTONPATH`
  in `~/.config/larp/linux.env`.
- **Shader cache corruption after an update**: LARP rebuilds its cache; let
  the first launch finish. Move the cache dir aside only if the game fails
  after an update (`LARP_LINUX_CACHE` in `linux.env`).
- **Crashes / device removal**: capture a log with the same variables the
  Windows build uses (`LARP_D3D12_DEBUG=1`, optionally `LARP_D3D12_DRED=1`)
  exported in the shell before `./run.sh`, then attach `play.log`.

Report problems with your GPU, distro, Proton version, Vulkan driver version,
the exact command line and `play.log`. Remove personal paths from the log
before sharing. The upstream issue tracker is
<https://github.com/cgz12345/larp-nomesh-patch/issues>.

The bundled `linux/` scripts come from upstream LarpCity at pinned commit
`877d6945eb158fb23b30b9b38a66d3dea2989383`; they are GPL-3.0-or-later, like
the rest of LARP. The bundled MSVC runtime DLLs are Microsoft redistributable
files copied from the upstream LarpCity Linux release.
