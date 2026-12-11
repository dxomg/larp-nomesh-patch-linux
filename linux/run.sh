#!/usr/bin/env bash
# Launch the no-mesh LARP compatibility patch under Linux/Proton.
# Based on LarpCity's linux/run.sh, adapted for the flat no-mesh release layout
# (larp.exe, shader-replace/, D3D12/, fidelityfx/ and dittosr/ at the root).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SCRIPT_PATH="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/common.sh"

REPO_ROOT="$(larp_repo_root)"
larp_load_config "$REPO_ROOT"

DRY_RUN=0
RUN_SETUP=0
NOMESH=0
NO_TAIL=0
PRINT_ENV=0
PROFILE="release"
GAME_ARG=""
PASS_ARGS=()

usage() {
  cat <<'EOF'
Usage: linux/run.sh [options] [game_exe_or_dir] [-- extra larp args...]

Launch an Xbox Series title with the no-mesh LARP patch inside Proton (umu-run).

Options:
  --dry-run                Prepare without passing --execute to larp.exe
  --setup                  Run linux/setup.sh before launching
  --nomesh                 Force mesh/barycentric/DXR emulation switches
                           (only if the patch's automatic detection fails)
  --profile <name>         Binary profile: release (default), diag, or tracy
  --gpu <auto|nvidia|amd>  Override GPU vendor detection
  --no-tail                Do not stream play.log to stdout while running
  --print-env              Print resolved environment and command, then exit
  -h, --help               Show this help message
EOF
}

ORIG_ARGS=("$@")
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --setup)
      RUN_SETUP=1
      shift
      ;;
    --nomesh)
      NOMESH=1
      shift
      ;;
    --profile)
      if [[ $# -lt 2 ]]; then
        printf 'error: --profile requires an argument.\n' >&2
        exit 1
      fi
      PROFILE="$2"
      shift 2
      ;;
    --gpu)
      if [[ $# -lt 2 ]]; then
        printf 'error: --gpu requires auto, nvidia, or amd.\n' >&2
        exit 1
      fi
      export LARP_LINUX_GPU="$2"
      shift 2
      ;;
    --no-tail)
      NO_TAIL=1
      shift
      ;;
    --print-env)
      PRINT_ENV=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      PASS_ARGS+=("$@")
      break
      ;;
    -*)
      PASS_ARGS+=("$1")
      shift
      ;;
    *)
      if [[ -z "$GAME_ARG" ]]; then
        GAME_ARG="$1"
      else
        PASS_ARGS+=("$1")
      fi
      shift
      ;;
  esac
done

case "$PROFILE" in
  release|diag|tracy) ;;
  *)
    printf 'error: invalid profile "%s" (expected release, diag, or tracy).\n' "$PROFILE" >&2
    exit 1
    ;;
esac

if [[ "$RUN_SETUP" -eq 1 && "$PRINT_ENV" -eq 0 ]]; then
  "$SCRIPT_DIR/setup.sh"
fi

if [[ "$PRINT_ENV" -eq 0 ]] && ! command -v umu-run >/dev/null 2>&1; then
  larp_reexec_in_nix "$REPO_ROOT" "$SCRIPT_PATH" "${ORIG_ARGS[@]}" || true
  printf 'error: umu-run is required to launch larp under Proton.\n' >&2
  if [[ -f "$REPO_ROOT/flake.nix" ]]; then
    printf 'Install umu-launcher or run: nix develop "%s"\n' "$REPO_ROOT" >&2
  else
    printf 'Install umu-launcher.\n' >&2
  fi
  exit 1
fi

GAME_INPUT="${GAME_ARG:-${LARP_GAME_EXE:-}}"
if [[ -z "$GAME_INPUT" ]]; then
  printf 'error: no game executable specified.\n' >&2
  printf 'Pass /path/to/game_scarlett_master.exe or set LARP_GAME_EXE in ~/.config/larp/linux.env.\n' >&2
  exit 1
fi

if [[ -d "$GAME_INPUT" ]]; then
  if [[ -f "$GAME_INPUT/game_scarlett_master.exe" ]]; then
    GAME_EXE="$GAME_INPUT/game_scarlett_master.exe"
  elif [[ -f "$GAME_INPUT/game/game_scarlett_master.exe" ]]; then
    GAME_EXE="$GAME_INPUT/game/game_scarlett_master.exe"
  else
    printf 'error: could not find game_scarlett_master.exe inside directory "%s".\n' "$GAME_INPUT" >&2
    exit 1
  fi
else
  GAME_EXE="$GAME_INPUT"
fi

if [[ ! -f "$GAME_EXE" ]]; then
  printf 'error: game executable not found: %s\n' "$GAME_EXE" >&2
  exit 1
fi
GAME_EXE="$(larp_abspath "$GAME_EXE")"
GAME_DIR="$(dirname "$GAME_EXE")"
export LARP_GAME_DIR="${LARP_GAME_DIR:-$(larp_to_wine_path "$GAME_DIR")}"

LARP_EXE=""
for candidate in \
  "$REPO_ROOT/target/$PROFILE/larp.exe" \
  "$REPO_ROOT/target/x86_64-pc-windows-msvc/$PROFILE/larp.exe" \
  "$REPO_ROOT/larp/target/$PROFILE/larp.exe" \
  "$REPO_ROOT/larp.exe" \
  "$REPO_ROOT/bin/larp.exe"; do
  if [[ -f "$candidate" ]]; then
    LARP_EXE="$candidate"
    break
  fi
done
if [[ -z "$LARP_EXE" ]]; then
  printf 'error: no larp.exe found under %s\n' "$REPO_ROOT" >&2
  printf 'Use a release package (larp.exe beside linux/), or build larp.exe from source.\n' >&2
  exit 1
fi

PROTON_DIR="$(larp_find_proton || true)"
if [[ -z "$PROTON_DIR" ]]; then
  printf 'error: no Steam Proton installation found. Set PROTONPATH=/path/to/proton.\n' >&2
  exit 1
fi

if [[ ! -f "$WINEPREFIX/pfx/system.reg" ]]; then
  printf 'warning: Proton prefix %s is not initialized yet; run %s/setup.sh first for best results.\n' "$WINEPREFIX" "$SCRIPT_DIR" >&2
elif larp_has_old_d3dcompiler; then
  printf 'warning: d3dcompiler_47.dll is an outdated 2013 version; run %s/setup.sh to update it for host ray tracing.\n' "$SCRIPT_DIR" >&2
elif ! larp_has_native_d3dcompiler; then
  printf 'warning: native d3dcompiler_47.dll is not installed in %s/pfx; host ray tracing will stay disabled until %s/setup.sh runs.\n' "$WINEPREFIX" "$SCRIPT_DIR" >&2
fi

if [[ -n "${LARP_RESOLUTION:-}" ]]; then
  printf 'warning: LARP_RESOLUTION=%s is set; Xbox Series X builds allocate a fixed 64 MiB 4K backbuffer arena and can assert on lower resolutions.\n' "$LARP_RESOLUTION" >&2
fi

GPU_VENDOR="$(larp_detect_gpu)"
CPUS="$(nproc 2>/dev/null || echo 8)"
PRELOAD_DEFAULT="$(( (CPUS * 3) / 4 ))"
[[ "$PRELOAD_DEFAULT" -lt 4 ]] && PRELOAD_DEFAULT=4
[[ "$PRELOAD_DEFAULT" -gt 18 ]] && PRELOAD_DEFAULT=18

DSTORAGE_DEFAULT="$(( (CPUS * 2) / 3 ))"
[[ "$DSTORAGE_DEFAULT" -lt 4 ]] && DSTORAGE_DEFAULT=4
[[ "$DSTORAGE_DEFAULT" -gt 16 ]] && DSTORAGE_DEFAULT=16

export GAMEID="${GAMEID:-umu-default}"
export PROTONPATH="$PROTON_DIR"
# Wine's built-in dxgi cannot satisfy larp's D3D12 interception on the first
# frame; keep an existing override (e.g. from a Steam/Lutris launch option).
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-dxgi=n,b}"
# When LARP_PIPELINE_BLOBS=0 (#732 RADV/RDNA2 workaround), avoid forcing
# vkd3d-proton's pipeline_library_app_cache unless the user set VKD3D_CONFIG.
_blobs_lower="${LARP_PIPELINE_BLOBS:-1}"
_blobs_lower="${_blobs_lower,,}"
if [[ "$_blobs_lower" != "0" && "$_blobs_lower" != "off" ]]; then
  export VKD3D_CONFIG="${VKD3D_CONFIG:-pipeline_library_app_cache}"
fi

export LARP_CACHE_DIR="${LARP_CACHE_DIR:-$(larp_to_wine_path "$LARP_LINUX_CACHE")}"
export LARP_DATA_DIR="${LARP_DATA_DIR:-$(larp_to_wine_path "$LARP_LINUX_DATA/data")}"

SHADER_REPLACE_DIR=""
for candidate in \
  "$REPO_ROOT/target/shader-replace" \
  "$REPO_ROOT/larp/target/shader-replace" \
  "$REPO_ROOT/shader-replace" \
  "$REPO_ROOT/bin/shader-replace"; do
  if [[ -d "$candidate" ]]; then
    SHADER_REPLACE_DIR="$candidate"
    break
  fi
done
if [[ -n "$SHADER_REPLACE_DIR" && -z "${LARP_SHADER_REPLACE:-}" ]]; then
  export LARP_SHADER_REPLACE
  LARP_SHADER_REPLACE="$(larp_to_wine_path "$SHADER_REPLACE_DIR")"
fi

export LARP_FRAME_RATE="${LARP_FRAME_RATE:-60}"
# Leave LARP_PRELOAD_THREADS unset unless the user chose one so larp's
# RAM- and UMA-aware worker cap protects 16 GB systems and handhelds (#456, #755).
export LARP_DSTORAGE_WORKERS="${LARP_DSTORAGE_WORKERS:-$DSTORAGE_DEFAULT}"
export LARP_DSTORAGE_STAGING_MB="${LARP_DSTORAGE_STAGING_MB:-128}"
export LARP_DSTORAGE_CACHE_GB="${LARP_DSTORAGE_CACHE_GB:-64}"

dlss_symlinks=()
case "$GPU_VENDOR" in
  nvidia)
    export PROTON_FORCE_NVAPI="${PROTON_FORCE_NVAPI:-1}"
    export VKD3D_FILTER_DEVICE_NAME="${VKD3D_FILTER_DEVICE_NAME:-NVIDIA}"
    export DXVK_FILTER_DEVICE_NAME="${DXVK_FILTER_DEVICE_NAME:-NVIDIA}"
    export __GL_SHADER_DISK_CACHE="${__GL_SHADER_DISK_CACHE:-1}"
    export __GL_SHADER_DISK_CACHE_SKIP_CLEANUP="${__GL_SHADER_DISK_CACHE_SKIP_CLEANUP:-1}"
    export __GL_SHADER_DISK_CACHE_PATH="${__GL_SHADER_DISK_CACHE_PATH:-$LARP_LINUX_CACHE/gl-shader-cache}"

    if [[ -e "$LARP_LINUX_DLSS_DIR/nvngx_dlss.dll" ]]; then
      export LARP_DLSS_PATH="${LARP_DLSS_PATH:-$(larp_to_wine_path "$LARP_LINUX_DLSS_DIR")}"
      export LARP_UPSCALER="${LARP_UPSCALER:-dlss}"
      export LARP_UPSCALER_SCALE="${LARP_UPSCALER_SCALE:-balanced}"
      export LARP_REFLEX="${LARP_REFLEX:-boost}"
      dlss_symlinks+=("$LARP_LINUX_DLSS_DIR/nvngx_dlss.dll")
      if [[ -e "$LARP_LINUX_DLSS_DIR/nvngx_dlssg.dll" ]]; then
        export LARP_FRAME_GENERATION="${LARP_FRAME_GENERATION:-2x}"
        export LARP_FRAME_GENERATOR="${LARP_FRAME_GENERATOR:-dlss}"
        dlss_symlinks+=("$LARP_LINUX_DLSS_DIR/nvngx_dlssg.dll")
      fi
      if [[ -e "$LARP_LINUX_DLSS_DIR/nvngx_dlssd.dll" ]]; then
        dlss_symlinks+=("$LARP_LINUX_DLSS_DIR/nvngx_dlssd.dll")
      fi
    fi
    ;;
  amd)
    export AMD_VULKAN_ICD="${AMD_VULKAN_ICD:-RADV}"
    # The glass prepass is left out for AMD's Windows compiler (amdxc64), which
    # RADV is not: keep it.
    export LARP_AMD_GLASS_PREPASS="${LARP_AMD_GLASS_PREPASS:-1}"
    # FSR 4 in place of FSR 3.1, when this Proton can (larp_proton_has_fsr4).
    if larp_proton_has_fsr4 "$PROTON_DIR"; then
      export PROTON_FSR4_UPGRADE="${PROTON_FSR4_UPGRADE:-1}"
    fi
    if [[ -z "${LARP_FSR_PATH:-}" && -f "$LARP_LINUX_FSR_DIR/amd_fidelityfx_loader_dx12.dll" ]]; then
      LARP_FSR_PATH="$(larp_to_wine_path "$LARP_LINUX_FSR_DIR")"
      export LARP_FSR_PATH
    elif [[ -z "${LARP_FSR_PATH:-}" && -f "$REPO_ROOT/fidelityfx/amd_fidelityfx_loader_dx12.dll" ]]; then
      # No-mesh release package: AMD FidelityFX lives in fidelityfx/.
      LARP_FSR_PATH="$(larp_to_wine_path "$REPO_ROOT/fidelityfx")"
      export LARP_FSR_PATH
    elif [[ -z "${LARP_FSR_PATH:-}" && -f "$REPO_ROOT/bin/fsr/amd_fidelityfx_loader_dx12.dll" ]]; then
      # LarpCity-style package layout.
      LARP_FSR_PATH="$(larp_to_wine_path "$REPO_ROOT/bin/fsr")"
      export LARP_FSR_PATH
    fi
    if [[ "${LARP_RADV_TRANSFER_QUEUE:-0}" == "1" ]]; then
      case ",${RADV_EXPERIMENTAL:-}," in
        *,transfer_queue,*) ;;
        ,,) export RADV_EXPERIMENTAL="transfer_queue" ;;
        *) export RADV_EXPERIMENTAL="${RADV_EXPERIMENTAL},transfer_queue" ;;
      esac
    fi
    if [[ -n "${LARP_FSR_PATH:-}" ]]; then
      export LARP_UPSCALER="${LARP_UPSCALER:-fsr}"
      export LARP_UPSCALER_SCALE="${LARP_UPSCALER_SCALE:-balanced}"
    fi
    ;;
esac

# Defaults from the upstream no-mesh Windows launcher.
export LARP_ALLOW_NO_RT="${LARP_ALLOW_NO_RT:-1}"
export LARP_DSP_REVERB="${LARP_DSP_REVERB:-0}"
export LARP_SKIP_SHADOW_MESH="${LARP_SKIP_SHADOW_MESH:-0}"
export LARP_PROMPTS="${LARP_PROMPTS:-auto}"

# The no-mesh package ships DittoSR separately from AMD FSR.
if [[ -z "${LARP_DITTOSR_PATH:-}" && -f "$REPO_ROOT/dittosr/amd_fidelityfx_dx12.dll" ]]; then
  export LARP_DITTOSR_PATH="$(larp_to_wine_path "$REPO_ROOT/dittosr")"
fi
# The upstream launcher wires fidelityfx/ for every GPU, not only AMD.
if [[ -z "${LARP_FSR_PATH:-}" && -f "$REPO_ROOT/fidelityfx/amd_fidelityfx_loader_dx12.dll" ]]; then
  export LARP_FSR_PATH="$(larp_to_wine_path "$REPO_ROOT/fidelityfx")"
fi

# The patch normally detects missing mesh/barycentric/DXR support itself.
# --nomesh (or the same values in linux.env) is an explicit opt-in for cards
# where that detection fails; it never replaces native support.
if [[ "$NOMESH" -eq 1 ]]; then
  export LARP_MESH_EMULATION="${LARP_MESH_EMULATION:-1}"
  export LARP_NO_BARYCENTRICS="${LARP_NO_BARYCENTRICS:-1}"
  export LARP_ALLOW_NO_RT="${LARP_ALLOW_NO_RT:-1}"
fi

PV_RW="$(larp_collect_pv_paths \
  "$REPO_ROOT" \
  "$GAME_DIR" \
  "$LARP_LINUX_DATA" \
  "$LARP_LINUX_CACHE" \
  "$WINEPREFIX" \
  "$LARP_LINUX_DLSS_DIR" \
  "${dlss_symlinks[@]}")"
if [[ -n "$PV_RW" ]]; then
  export PRESSURE_VESSEL_FILESYSTEMS_RW="$PV_RW"
fi

LARP_EXE_WIN="$(larp_to_wine_path "$LARP_EXE")"
GAME_EXE_WIN="$(larp_to_wine_path "$GAME_EXE")"
LOG_WIN="$(larp_to_wine_path "$LARP_LINUX_LOG")"

RUN_ARGS=("run" "$GAME_EXE_WIN")
if [[ "$DRY_RUN" -eq 0 ]]; then
  RUN_ARGS+=("--execute")
fi

# The upstream no-mesh Windows launcher defaults to Series S; only add it when
# the caller has not supplied their own --console.
has_console=0
for arg in "${PASS_ARGS[@]}"; do
  [[ "$arg" == "--console" ]] && has_console=1
done
if [[ "$has_console" -eq 0 ]]; then
  RUN_ARGS+=("--console" "${LARP_CONSOLE:-series-s}")
fi
RUN_ARGS+=("${PASS_ARGS[@]}")

if [[ "$PRINT_ENV" -eq 1 ]]; then
  cat <<EOF
GPU vendor:                   $GPU_VENDOR
PROTONPATH:                   $PROTONPATH
WINEPREFIX:                   $WINEPREFIX
LARP_LINUX_DATA:              $LARP_LINUX_DATA
LARP_LINUX_CACHE:             $LARP_LINUX_CACHE
PRESSURE_VESSEL_FILESYSTEMS_RW=${PRESSURE_VESSEL_FILESYSTEMS_RW:-}
LARP_CACHE_DIR:               $LARP_CACHE_DIR
LARP_DATA_DIR:                $LARP_DATA_DIR
LARP_SHADER_REPLACE:          ${LARP_SHADER_REPLACE:-}
LARP_FSR_PATH:                ${LARP_FSR_PATH:-}
LARP_DLSS_PATH:               ${LARP_DLSS_PATH:-}
LARP_UPSCALER:                ${LARP_UPSCALER:-}
LARP_UPSCALER_SCALE:          ${LARP_UPSCALER_SCALE:-}
LARP_FRAME_GENERATION:        ${LARP_FRAME_GENERATION:-}
LARP_FRAME_GENERATOR:         ${LARP_FRAME_GENERATOR:-}
LARP_REFLEX:                  ${LARP_REFLEX:-}
LARP_DITTOSR_PATH:            ${LARP_DITTOSR_PATH:-}
LARP_MESH_EMULATION:          ${LARP_MESH_EMULATION:-}
LARP_NO_BARYCENTRICS:         ${LARP_NO_BARYCENTRICS:-}
LARP_ALLOW_NO_RT:             ${LARP_ALLOW_NO_RT:-}
LARP_SKIP_SHADOW_MESH:        ${LARP_SKIP_SHADOW_MESH:-}
LARP_DSP_REVERB:              ${LARP_DSP_REVERB:-}
LARP_PROMPTS:                 ${LARP_PROMPTS:-}
LARP_GAME_DIR:                ${LARP_GAME_DIR:-}
LARP_DISPLAY_MODE:            ${LARP_DISPLAY_MODE:-}
LARP_PRELOAD_THREADS:         ${LARP_PRELOAD_THREADS:-}
LARP_DSTORAGE_WORKERS:        ${LARP_DSTORAGE_WORKERS:-}
LARP_EXE_WIN:                 $LARP_EXE_WIN
GAME_EXE_WIN:                 $GAME_EXE_WIN
LOG_WIN:                      $LOG_WIN
RUN_ARGS:                     ${RUN_ARGS[*]}
EOF
  exit 0
fi

mkdir -p "$(dirname "$LARP_LINUX_LOG")" "$LARP_LINUX_DATA/data" "$LARP_LINUX_CACHE/gl-shader-cache"
: > "$LARP_LINUX_LOG"

BATCH_ARGS=()
for arg in "${RUN_ARGS[@]}"; do
  # Quote any argument that contains spaces for cmd.exe.
  if [[ "$arg" == *[[:space:]]* ]]; then
    BATCH_ARGS+=("\"$arg\"")
  else
    BATCH_ARGS+=("$arg")
  fi
done

BATCH_FILE="$(mktemp -p "$LARP_LINUX_CACHE" larp-launch.XXXXXX.cmd)"
BATCH_WIN="$(larp_to_wine_path "$BATCH_FILE")"

cat > "$BATCH_FILE" <<EOF
@echo off
"$LARP_EXE_WIN" ${BATCH_ARGS[*]} > "$LOG_WIN" 2>&1
set LARP_RC=%ERRORLEVEL%
echo [larp exited with code %LARP_RC%] >> "$LOG_WIN"
exit /b %LARP_RC%
EOF

TAIL_PID=""
cleanup() {
  larp_inhibit_idle_stop
  if [[ -n "$TAIL_PID" ]]; then
    kill "$TAIL_PID" 2>/dev/null || true
    wait "$TAIL_PID" 2>/dev/null || true
  fi
  rm -f "$BATCH_FILE"
}
trap cleanup EXIT

if [[ "$NO_TAIL" -eq 0 ]]; then
  tail -n +1 -f "$LARP_LINUX_LOG" &
  TAIL_PID=$!
fi

if [[ "$DRY_RUN" -eq 0 ]]; then
  larp_inhibit_idle_start || true
fi

# AMD's FidelityFX frame generation reads the Windows build and does not start on a Windows 10
# build, which is what a Proton prefix reports ("the context could not be made (FidelityFX 6)").
# Report Windows 11 to larp.exe only (Wine's per-program setting), once per prefix.
# LARP_WIN11=0 leaves the prefix as it is.
if [[ "$DRY_RUN" -eq 0 && "$GPU_VENDOR" == "amd" && -n "${LARP_FSR_PATH:-}" && "${LARP_WIN11:-1}" != "0" ]]     && ! larp_has_win11_appdefault "$WINEPREFIX/pfx/user.reg"; then
  printf 'Reporting Windows 11 to larp.exe for FSR frame generation (LARP_WIN11=0 skips this)...\n'
  if ! umu-run reg add 'HKCU\Software\Wine\AppDefaults\larp.exe' /v Version /t REG_SZ /d win11 /f >/dev/null 2>&1; then
    printf 'warning: could not set Windows 11 for larp.exe: FSR frame generation may not start.\n' >&2
  fi
fi

set +e
umu-run cmd /c "$BATCH_WIN"
UMU_RC=$?
set -e

sleep 0.2
LARP_RC="$(sed -n 's/^\[larp exited with code \([0-9-]*\)\].*/\1/p' "$LARP_LINUX_LOG" | tail -n 1 | tr -d '\r')"

# A run that ended before its first frame (#4000): say what is known and which
# Proton to try, whatever the exit status was.
larp_no_first_frame_hint "$LARP_LINUX_LOG" "$PROTON_DIR"

if [[ "$UMU_RC" -ne 0 ]]; then
  exit "$UMU_RC"
fi
if [[ -n "$LARP_RC" && "$LARP_RC" -ne 0 ]]; then
  exit "$LARP_RC"
fi
