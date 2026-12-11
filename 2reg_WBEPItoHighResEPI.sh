#!/bin/bash
set -euo pipefail

########################################################################
# STEP 2 (2reg): whole-brain EPI -> high-resolution EPI
#
#   moving : WB_EPI
#   fixed  : TARGET_EPI
#
# Only needed when USE_WB_EPI=1; otherwise the script exits without
# doing anything.
#
# Same modality on both sides, so compared with step 1:
#   - SyN uses CC instead of MI
#   - histogram matching is on
# Rigid and Affine stages keep MI, which is more tolerant of the
# intensity differences between the two EPI protocols.
#
# Starts from a manually built initial matrix (INIT_MATRIX_WB_TO_TARGET,
# ITK convention; see README).
#
# Masks: the whole-brain EPI mask created in step 1 is used on the moving
# side. TARGET_MASK is used on the fixed side if it is a path; if it is
# empty or "none", the metric is evaluated over the whole fixed image.
#
# Outputs
#   XFM_DIR/<wb>_to_<target>_0GenericAffine.mat
#   XFM_DIR/<wb>_to_<target>_1Warp.nii.gz
#   XFM_DIR/<wb>_to_<target>_1InverseWarp.nii.gz
#   OUT_DIR/<wb>_to_<target>_QC.nii.gz   (WB EPI resampled to the target, QC only)
#
# CHECK before step 3: overlay the QC image on TARGET_EPI.
#
# Usage: ./2reg_WBEPItoHighResEPI.sh [config.sh]
########################################################################

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_config "${1:-}"

if [[ "${USE_WB_EPI}" == 0 ]]; then
  log "USE_WB_EPI=0: no whole-brain EPI, step 2 is not needed. Continue with step 3."
  exit 0
fi

require_cmds antsRegistration antsApplyTransforms
require_files "${WB_EPI}" "${TARGET_EPI}" "${INIT_MATRIX_WB_TO_TARGET}" "${REG1_FIXED_MASK}"
mkdir -p "${XFM_DIR}" "${OUT_DIR}"

# [fixedMask,movingMask]. An empty fixed entry means "no fixed mask".
# If your ANTs version rejects it, use the documented form "[NULL,<mask>]".
if [[ -n "${TARGET_MASK}" && "${TARGET_MASK}" != none ]]; then
  require_files "${TARGET_MASK}"
  maskArg="[${TARGET_MASK},${REG1_FIXED_MASK}]"
else
  maskArg="[,${REG1_FIXED_MASK}]"
fi

log "Registering ${WB_BASE} -> ${TARGET_BASE}"
antsRegistration --output "[${REG2_PREFIX}]" \
  --verbose 1 --dimensionality 3 --float 1 --interpolation "BSpline[5]" \
  --use-histogram-matching 1 --winsorize-image-intensities "[0.005,0.995]" \
  --initial-moving-transform "${INIT_MATRIX_WB_TO_TARGET}" \
  --transform "Rigid[0.1]" \
  --metric "MI[${TARGET_EPI},${WB_EPI},0.7,32,Regular,0.1]" \
  --convergence "[1000x500,1e-6,10]" --shrink-factors 2x1 --smoothing-sigmas 1x0vox \
  -x "${maskArg}" \
  --transform "Affine[0.1]" \
  --metric "MI[${TARGET_EPI},${WB_EPI},0.7,32,Regular,0.1]" \
  --convergence "[1000x500,1e-6,10]" --shrink-factors 2x1 --smoothing-sigmas 1x0vox \
  -x "${maskArg}" \
  --transform "SyN[0.1,2,0]" \
  --metric "CC[${TARGET_EPI},${WB_EPI},1,2]" \
  --convergence "[1000x500,1e-6,10]" --shrink-factors 2x1 --smoothing-sigmas 1x0vox \
  -x "${maskArg}"

qcImg="${OUT_DIR}/${WB_BASE}_to_${TARGET_BASE}_QC.nii.gz"
antsApplyTransforms \
  --interpolation CosineWindowedSinc -u float \
  -d 3 -i "${WB_EPI}" \
  -r "${TARGET_EPI}" \
  -t "${REG2_PREFIX}1Warp.nii.gz" \
  -t "${REG2_PREFIX}0GenericAffine.mat" \
  -o "${qcImg}"

log "Done (2reg). QC image: ${qcImg}"
log "Overlay it on ${TARGET_EPI} and check the alignment before running step 3."
