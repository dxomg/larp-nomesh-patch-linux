# No-mesh LARP on Linux / Proton

Unofficial Linux/Proton packaging for [cgz12345/larp-nomesh-patch](https://github.com/cgz12345/larp-nomesh-patch): compute-based mesh-shader emulation, no-barycentrics and non-RT compatibility for older D3D12 GPUs (NVIDIA Volta/Pascal, experimentally AMD RDNA 1/Polaris).

> **This is experimental.** The upstream patch is a work in progress, and this Linux packaging has not been validated on real hardware. Expect roughly 15–25 FPS on the supported older GPUs and the rendering/long-session issues listed in the upstream [README](../README.md). The binaries in a package made by `tools/package-linux.sh` are the **unmodified Windows release binaries**; only the launcher layer is Linux-specific.

## What you need

- Your own unpacked game files (`game_scarlett_master.exe`, `.rpf` archives, `data/ttdb/graphics/ttdb_graphics.ttpf`)
- Steam Proton: **Proton Experimental** or **GE-Proton 11-16+** (older Proton has a shader converter that crashes some shaders)
- `umu-launcher` (`umu-run`) and `winetricks`; `cabextract` and `sha256sum` if the prefix contains the old 2013 `d3dcompiler_47.dll`
- A Vulkan driver exposing D3D12 through vkd3d-proton (Mesa RADV for AMD, NVIDIA Vulkan driver for NVIDIA)

## Package layout

A Linux package is the complete no-mesh Windows package plus `linux/`:

```
larp-nomesh-linux/
├── larp.exe                  patched Windows binary, launched via Proton
├── shader-replace/           compiled replacement shaders (incl. no-ray/, heap-2097152/)
├── D3D12/                    Agility SDK
├── fidelityfx/               AMD FSR 3.1 runtime
├── dittosr/                  optional DittoSR upscaler / 2x frame generation
├── linux/
│   ├── common.sh             shared helpers
│   ├── setup.sh              one-time Proton prefix setup
│   ├── run.sh                launcher
│   └── config.example.env    copy to ~/.config/larp/linux.env
├── README.md                 upstream Windows guide
└── README-LINUX.md           this file
```

All `.sh` files use LF line endings. If you see `env: 'bash\r': No such file or directory`, the zip was re-packed with CRLF — re-extract the original package.

## First-time setup

```bash
cd linux
./setup.sh --check     # report GPU, Proton, prefix, d3dcompiler status
./setup.sh             # create the prefix and install native d3dcompiler_47.dll
```

Saves, settings, caches and `play.log` are **not** in this folder. They live in `~/.local/share/larp` and `~/.cache/larp` (or under `$LARP_HOME` / the XDG variables). Updating the package therefore keeps your saves. Do not delete those directories.

If the prefix already has Wine's old `d3dcompiler_47.dll` (2013), `setup.sh` replaces it with Microsoft's SDK build. A black 3D world with a working UI usually means that DLL is still the Wine stub.

## Launching

```bash
cd linux
./run.sh /path/to/your/game/game_scarlett_master.exe
# For 6-12 GB VRAM cards:
./run.sh /path/to/your/game/game_scarlett_master.exe --console series-s
```

You can also set `LARP_GAME_EXE` in `~/.config/larp/linux.env` and run `./run.sh` with no game argument. Like the upstream no-mesh launcher, `series-s` is the default; pass `--console series-x` for 16 GB+ cards (or set `LARP_CONSOLE`).

Useful options: `./run.sh --help`, `--print-env` (show the resolved environment without launching), `--dry-run`, `--gpu amd|nvidia`, `--nomesh`, `--no-tail`.

The patch detects missing mesh-shader/barycentric/DXR support by itself. Use `--nomesh` (or the matching variables in `linux.env`) **only** if that detection fails; never force emulation on a GPU with native support. Keep frame generation off until a baseline run is stable.

## Configuration

Copy `linux/config.example.env` to `~/.config/larp/linux.env`. The most useful entries:

```sh
LARP_GAME_EXE="/path/to/game/game_scarlett_master.exe"
PROTONPATH="$HOME/.local/share/Steam/steamapps/common/Proton - Experimental"
LARP_LINUX_GPU="auto"          # or nvidia / amd
LARP_LINUX_INHIBIT_IDLE="1"    # keep the screen awake while playing
LARP_PIPELINE_BLOBS="0"        # AMD RDNA 1 / RADV warm-cache corruption (#732)
LARP_RADV_TRANSFER_QUEUE="1"   # opt-in AMD RADV frame-time improvement (#498)
LARP_MESH_EMULATION="1"        # only if auto-detection fails
LARP_NO_BARYCENTRICS="1"
LARP_ALLOW_NO_RT="1"
```

Environment variables already set in your shell win over the file. In-game `F10` opens the settings overlay (upscaler, frame generation, textures).

## Troubleshooting

- **Black world, visible UI:** install the real `d3dcompiler_47.dll` with `./setup.sh`; alternatively `winetricks -q d3dcompiler_47`.
- **`larp.exe` will not start / missing `MSVCP140.dll` or `VCRUNTIME140.dll`:** install the Visual C++ 2015–2022 x64 runtime in the prefix with `winetricks -q vcrun2022`.
- **AMD RDNA 1 warm-cache corruption:** set `LARP_PIPELINE_BLOBS=0` in `linux.env`.
- **NVIDIA 12 GB card out of memory entering the world:** try `LARP_WINE_NO_SPARSE=0` for one run; switch back to `1` if you hit `intermapRegisterDmaMapping` GPU-VA mapping failures.
- **Direct `larp.exe` launch:** set `WINEDLLOVERRIDES="dxgi=n,b"` — `run.sh` does this for you.
- **`exit 78` / `host device: unsupported GPU`:** the GPU/driver/vkd3d-proton combination lacks the required D3D12 features; check `VKD3D_CONFIG` does not contain `nodxr`.
- **`Unable to read VR Path Registry ...`:** harmless on non-VR systems.

## Reporting a problem

Attach `~/.local/share/larp/play.log` (check it for personal paths first) plus your GPU, distro, Proton version, Mesa/NVIDIA driver, the release tag and exact settings to the upstream [Issues](https://github.com/cgz12345/larp-nomesh-patch/issues) or [Discussions](https://github.com/cgz12345/larp-nomesh-patch/discussions). For a device-removed crash, add `LARP_D3D12_DRED=1` and note whether the debug layer loaded; under Proton its messages come from vkd3d-proton with `VKD3D_CONFIG=fault VKD3D_DEBUG=err`.
