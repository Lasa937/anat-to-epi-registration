#!/bin/bash
set -euo pipefail

########################################################################
# STEP 1 (1reg): anatomical T1w (MPRAGE or MP2RAGE UNI) -> EPI
#
#   moving : ANAT_IMG
#   fixed  : WB_EPI      if USE_WB_EPI=1 (whole-brain EPI used as bridge)
#            TARGET_EPI  if USE_WB_EPI=0 (direct registration)
#
# Rigid -> Affine -> SyN, all with Mutual Information: T1w and T2*-weighted
# EPI have different contrasts, so CC (which assumes similar intensity
# profiles) is not appropriate here.
#
# Initialisation: centre-of-mass alignment of the two brain masks (robust
# to large scanner-coordinate offsets between separately positioned
# acquisitions), or a manual matrix if INIT_MATRIX_ANAT is set.
# Brain masks are created with mri_synthstrip if they do not exist.
#
# Direct mode (USE_WB_EPI=0) with partial-coverage EPI: set
# TARGET_MASK="none" and provide INIT_MATRIX_ANAT. The centre of mass of
# a partial-coverage mask does not correspond to that of a whole-brain
# mask, so automatic initialisation would start from a wrong position.
#
# Outputs
#   XFM_DIR/<anat>_to_<fixed>_0GenericAffine.mat
#   XFM_DIR/<anat>_to_<fixed>_1Warp.nii.gz
#   XFM_DIR/<anat>_to_<fixed>_1InverseWarp.nii.gz
#   OUT_DIR/<anat>_to_<fixed>_QC.nii.gz   (anatomy resampled to the fixed image, QC only)
#
# CHECK before the next step: overlay the QC image on the fixed image.
#
# Usage: ./1reg_AnatToEPI.sh [config.sh]
########################################################################

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_config "${1:-}"

require_cmds antsRegistration antsApplyTransforms
mkdir -p "${XFM_DIR}" "${OUT_DIR}"

# ---------------------------------------------------------------------
# 0. Whole-brain EPI: collapse 4D series to a 3D mean if needed
# ---------------------------------------------------------------------
if [[ "${USE_WB_EPI}" == 1 && ! -f "${WB_EPI}" ]]; then
  [[ -n "${WB_EPI_4D:-}" && -f "${WB_EPI_4D}" ]] \
    || die "WB_EPI not found (${WB_EPI}) and no 4D series to compute it from (WB_EPI_4D)"
  require_cmds 3dTstat
  log "Computing temporal mean of ${WB_EPI_4D}"
  3dTstat -mean -prefix "${WB_EPI}" "${WB_EPI_4D}"
fi

require_files "${ANAT_IMG}" "${REG1_FIXED}"

# ---------------------------------------------------------------------
# 1. Brain masks (restrict the metric and drive the initialisation)
# ---------------------------------------------------------------------
if [[ -z "${REG1_FIXED_MASK}" ]]; then
  log "No mask on the EPI side (TARGET_MASK=none)"
elif [[ "${USE_WB_EPI}" == 0 && -n "${TARGET_MASK}" ]]; then
  require_files "${TARGET_MASK}"
else
  make_mask "${REG1_FIXED}" "${REG1_FIXED_MASK}"
fi
make_mask "${ANAT_IMG}" "${ANAT_MASK}"

# [fixedMask,movingMask]. An empty fixed entry means "no fixed mask".
# If your ANTs version rejects it, use the documented form "[NULL,<mask>]".
maskArg="[${REG1_FIXED_MASK},${ANAT_MASK}]"

if [[ -n "${INIT_MATRIX_ANAT}" ]]; then
  require_files "${INIT_MATRIX_ANAT}"
  initArg="${INIT_MATRIX_ANAT}"
  log "Initialisation: manual matrix ${INIT_MATRIX_ANAT}"
else
  [[ -n "${REG1_FIXED_MASK}" ]] \
    || die "TARGET_MASK=none needs a manual initial matrix: set INIT_MATRIX_ANAT (see README)"
  initArg="[${REG1_FIXED_MASK},${ANAT_MASK},1]"
  log "Initialisation: centre of mass of the brain masks"
fi

# ---------------------------------------------------------------------
# 2. Registration
# ---------------------------------------------------------------------
log "Registering ${ANAT_BASE} -> ${REG1_FIXED_BASE}"
antsRegistration --output "[${REG1_PREFIX}]" \
  --verbose 1 --dimensionality 3 --float 1 --interpolation "BSpline[5]" \
  --use-histogram-matching 0 --winsorize-image-intensities "[0.005,0.995]" \
  --initial-moving-transform "${initArg}" \
  --transform "Rigid[0.1]" \
  --metric "MI[${REG1_FIXED},${ANAT_IMG},0.7,32,Regular,0.1]" \
  --convergence "[1000x500,1e-6,10]" --shrink-factors 2x1 --smoothing-sigmas 1x0vox \
  -x "${maskArg}" \
  --transform "Affine[0.1]" \
  --metric "MI[${REG1_FIXED},${ANAT_IMG},0.7,32,Regular,0.1]" \
  --convergence "[1000x500,1e-6,10]" --shrink-factors 2x1 --smoothing-sigmas 1x0vox \
  -x "${maskArg}" \
  --transform "SyN[0.1,2,0]" \
  --metric "MI[${REG1_FIXED},${ANAT_IMG},0.7,32,Regular,0.1]" \
  --convergence "[1000x500,1e-6,10]" --shrink-factors 2x1 --smoothing-sigmas 1x0vox \
  -x "${maskArg}"

# ---------------------------------------------------------------------
# 3. QC image
# ---------------------------------------------------------------------
qcImg="${OUT_DIR}/${ANAT_BASE}_to_${REG1_FIXED_BASE}_QC.nii.gz"
antsApplyTransforms \
  --interpolation "BSpline[5]" -u float \
  -d 3 -i "${ANAT_IMG}" \
  -r "${REG1_FIXED}" \
  -t "${REG1_PREFIX}1Warp.nii.gz" \
  -t "${REG1_PREFIX}0GenericAffine.mat" \
  -o "${qcImg}"

log "Done (1reg). QC image: ${qcImg}"
log "Overlay it on ${REG1_FIXED} and check the alignment before running the next step."
