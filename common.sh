# shellcheck shell=bash
# shellcheck disable=SC2034  # variables set here are used by the scripts that source this file
########################################################################
# Shared helpers, sourced by the pipeline scripts. Not meant to be run.
########################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

log() { echo "[$(date '+%H:%M:%S')] $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

require_cmds() {
  local c
  for c in "$@"; do
    command -v "${c}" >/dev/null 2>&1 || die "Required command not found in PATH: ${c}"
  done
}

require_files() {
  local f
  for f in "$@"; do
    [[ -f "${f}" ]] || die "Required file not found: ${f}"
  done
}

# File name without folder and without .nii / .nii.gz / .mgz extension
img_base() {
  local b
  b="$(basename "$1")"
  b="${b%.gz}"; b="${b%.nii}"; b="${b%.mgz}"
  echo "${b}"
}

# Create a brain mask with SynthStrip unless it already exists
make_mask() {
  local img="$1" mask="$2"
  if [[ -f "${mask}" ]]; then
    log "Mask exists, skipping SynthStrip: ${mask}"
  else
    require_cmds mri_synthstrip
    log "Creating brain mask with SynthStrip: ${mask}"
    mri_synthstrip -i "${img}" -m "${mask}"
  fi
}

# Load the config file and derive every shared path from it
load_config() {
  local cfg="${1:-${SCRIPT_DIR}/config.sh}"
  [[ -f "${cfg}" ]] || die "Config file not found: ${cfg}"
  # shellcheck source=config.sh
  source "${cfg}"
  log "Using config: ${cfg}"

  [[ -d "${DATA_DIR}" ]] || die "DATA_DIR does not exist: ${DATA_DIR} (edit the config file)"
  [[ "${USE_WB_EPI}" == 0 || "${USE_WB_EPI}" == 1 ]] || die "USE_WB_EPI must be 0 or 1"
  [[ "${SEG_GRID}" == native || "${SEG_GRID}" == upsampled ]] || die "SEG_GRID must be 'native' or 'upsampled'"

  ANAT_BASE="$(img_base "${ANAT_IMG}")"
  TARGET_BASE="$(img_base "${TARGET_EPI}")"
  ANAT_MASK="${OUT_DIR}/${ANAT_BASE}_mask.nii.gz"

  # Step 1 fixed image: whole-brain EPI (bridge) or the target directly
  WB_BASE=""
  if [[ "${USE_WB_EPI}" == 1 ]]; then
    WB_BASE="$(img_base "${WB_EPI}")"
    REG1_FIXED="${WB_EPI}"
    REG1_FIXED_MASK="${OUT_DIR}/${WB_BASE}_mask.nii.gz"
  else
    REG1_FIXED="${TARGET_EPI}"
    case "${TARGET_MASK}" in
      none) REG1_FIXED_MASK="" ;;                                       # no mask on the EPI side
      "")   REG1_FIXED_MASK="${OUT_DIR}/${TARGET_BASE}_mask.nii.gz" ;;  # created with SynthStrip
      *)    REG1_FIXED_MASK="${TARGET_MASK}" ;;                         # user-provided
    esac
  fi
  REG1_FIXED_BASE="$(img_base "${REG1_FIXED}")"

  # Transform prefixes (ANTs appends 0GenericAffine.mat, 1Warp.nii.gz, 1InverseWarp.nii.gz)
  REG1_PREFIX="${XFM_DIR}/${ANAT_BASE}_to_${REG1_FIXED_BASE}_"
  REG2_PREFIX="${XFM_DIR}/${WB_BASE}_to_${TARGET_BASE}_"
}
