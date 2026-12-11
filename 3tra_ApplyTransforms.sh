#!/bin/bash
set -euo pipefail

########################################################################
# STEP 3 (3tra): bring the anatomy and the FreeSurfer segmentation into
#                the high-resolution EPI space
#
#   1. Build an upsampled grid (UPSAMPLE_MM isotropic) from TARGET_EPI
#   2. Anatomy -> target, on the upsampled grid        (BSpline)
#   3. Optional: FreeSurfer segmentation -> native anatomical space
#      (rawavg) -> target, on the grid set by SEG_GRID  (GenericLabel)
#
# The whole transform chain is applied in a single resampling step, so
# the images are interpolated only once. ANTs applies the transforms
# listed with -t from last to first:
#
#   USE_WB_EPI=1:  anat --(affine1, warp1)--> WB EPI --(affine2, warp2)--> target
#   USE_WB_EPI=0:  anat --(affine1, warp1)--> target
#
# The segmentation step requires that ANAT_IMG is the same image that was
# given to FreeSurfer (recon-all): rawavg.mgz is then in the same space as
# ANAT_IMG and the step-1 transforms apply to it. See README.
#
# Outputs (OUT_DIR)
#   <target>_<UPSAMPLE_MM>mm.nii.gz               upsampled reference grid
#   <anat>_in_<target>_<UPSAMPLE_MM>mm.nii.gz     anatomy in target space
#   <seg>_native.nii.gz                           segmentation in native anatomical space
#   <seg>_in_<target>[_<UPSAMPLE_MM>mm].nii.gz    segmentation in target space
#
# Usage: ./3tra_ApplyTransforms.sh [config.sh]
########################################################################

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_config "${1:-}"

require_cmds antsApplyTransforms ResampleImageBySpacing
mkdir -p "${OUT_DIR}"

# ---------------------------------------------------------------------
# Transform chain (order matters: last listed is applied first)
# ---------------------------------------------------------------------
xfms=()
if [[ "${USE_WB_EPI}" == 1 ]]; then
  xfms+=(-t "${REG2_PREFIX}1Warp.nii.gz" -t "${REG2_PREFIX}0GenericAffine.mat")
fi
xfms+=(-t "${REG1_PREFIX}1Warp.nii.gz" -t "${REG1_PREFIX}0GenericAffine.mat")

# Check every transform file exists (every second element is a path)
for ((i = 1; i < ${#xfms[@]}; i += 2)); do
  require_files "${xfms[i]}"
done
require_files "${ANAT_IMG}" "${TARGET_EPI}"

# ---------------------------------------------------------------------
# 1. Upsampled reference grid
# ---------------------------------------------------------------------
upGrid="${OUT_DIR}/${TARGET_BASE}_${UPSAMPLE_MM}mm.nii.gz"
log "Upsampling ${TARGET_BASE} to ${UPSAMPLE_MM} mm isotropic"
ResampleImageBySpacing 3 "${TARGET_EPI}" "${upGrid}" "${UPSAMPLE_MM}" "${UPSAMPLE_MM}" "${UPSAMPLE_MM}"

# ---------------------------------------------------------------------
# 2. Anatomy -> target (upsampled grid)
# ---------------------------------------------------------------------
anatOut="${OUT_DIR}/${ANAT_BASE}_in_${TARGET_BASE}_${UPSAMPLE_MM}mm.nii.gz"
log "Applying transform chain to ${ANAT_BASE}"
antsApplyTransforms \
  --interpolation BSpline \
  -d 3 \
  -i "${ANAT_IMG}" \
  -r "${upGrid}" \
  "${xfms[@]}" \
  -o "${anatOut}"
log "Anatomy in target space: ${anatOut}"

# ---------------------------------------------------------------------
# 3. FreeSurfer segmentation -> target (optional)
# ---------------------------------------------------------------------
if [[ -z "${FS_SEG}" || ! -f "${FS_SEG}" ]]; then
  log "No FreeSurfer segmentation found (FS_SEG='${FS_SEG}'): skipping segmentation."
  log "Done (3tra)."
  exit 0
fi

require_cmds mri_vol2vol
require_files "${FS_RAWAVG}"

segBase="$(img_base "${FS_SEG}")"
segNative="${OUT_DIR}/${segBase}_native.nii.gz"

log "Converting ${segBase} from FreeSurfer conformed space to native anatomical space"
mri_vol2vol \
  --mov "${FS_SEG}" \
  --targ "${FS_RAWAVG}" \
  --regheader --nearest \
  --o "${segNative}"

if [[ "${SEG_GRID}" == upsampled ]]; then
  segRef="${upGrid}"
  segOut="${OUT_DIR}/${segBase}_in_${TARGET_BASE}_${UPSAMPLE_MM}mm.nii.gz"
else
  segRef="${TARGET_EPI}"
  segOut="${OUT_DIR}/${segBase}_in_${TARGET_BASE}.nii.gz"
fi

log "Applying transform chain to ${segBase} (grid: ${SEG_GRID})"
antsApplyTransforms \
  --interpolation GenericLabel \
  -d 3 \
  -i "${segNative}" \
  -r "${segRef}" \
  "${xfms[@]}" \
  -o "${segOut}"

log "Done (3tra). Segmentation in target space: ${segOut}"
