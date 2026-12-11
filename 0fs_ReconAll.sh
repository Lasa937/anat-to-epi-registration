#!/bin/bash
set -euo pipefail

########################################################################
# STEP 0 (0fs, optional): FreeSurfer reconstruction with a SynthStrip
#                         brain mask
#
# Needed only if you want the automatic segmentation in EPI space
# (step 3). It can run before, after or in parallel with steps 1-2.
#
# recon-all with standard settings, except the skull stripping: the
# brain mask is computed with SynthStrip, which is more robust than
# FreeSurfer's default skull stripping on 7T MPRAGE and MP2RAGE images.
#
#   1. recon-all -autorecon1 -noskullstrip  (on ANAT_IMG)
#   2. mri_synthstrip on T1.mgz -> brain mask
#   3. mri_mask T1.mgz with that mask -> brainmask.auto.mgz / brainmask.mgz
#   4. recon-all -autorecon2 -autorecon3
#
# The input is ANAT_IMG, the same image registered in step 1: this is
# what makes the segmentation line up with the step-1 transforms.
#
# Output: FS_SUBJECTS_DIR/FS_SUBJECT  (standard FreeSurfer subject folder)
# Log   : FS_SUBJECTS_DIR/recon-all_synthstrip_<FS_SUBJECT>.log
#
# Usage: ./0fs_ReconAll.sh [config.sh]
########################################################################

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_config "${1:-}"

require_cmds recon-all mri_synthstrip mri_mask
require_files "${ANAT_IMG}"

subjDir="${FS_SUBJECTS_DIR}/${FS_SUBJECT}"
mriDir="${subjDir}/mri"

if [[ -d "${subjDir}" ]]; then
  if [[ "${FS_OVERWRITE}" == 1 ]]; then
    log "FS_OVERWRITE=1: deleting existing FreeSurfer subject ${subjDir}"
    rm -rf "${FS_SUBJECTS_DIR:?}/${FS_SUBJECT:?}"
  else
    die "FreeSurfer subject already exists: ${subjDir} (set FS_OVERWRITE=1 to replace it)"
  fi
fi
mkdir -p "${FS_SUBJECTS_DIR}"

reconOpts=(-s "${FS_SUBJECT}" -sd "${FS_SUBJECTS_DIR}" -openmp "${FS_NTHREADS}")
[[ "${FS_HIRES}" == 1 ]] && reconOpts+=(-hires)

logFile="${FS_SUBJECTS_DIR}/recon-all_synthstrip_${FS_SUBJECT}.log"
log "Running FreeSurfer for ${FS_SUBJECT}; full log: ${logFile}"
trap 'echo "ERROR: FreeSurfer step failed, see ${logFile}" >&2' ERR

{
  # 1. autorecon1 without FreeSurfer's own skull stripping
  recon-all -i "${ANAT_IMG}" -autorecon1 -noskullstrip "${reconOpts[@]}"

  # 2. Brain mask with SynthStrip on T1.mgz
  mri_synthstrip -i "${mriDir}/T1.mgz" -m "${mriDir}/synthstrip_mask.mgz"

  # 3. brainmask.mgz from the SynthStrip mask
  mri_mask "${mriDir}/T1.mgz" "${mriDir}/synthstrip_mask.mgz" "${mriDir}/brainmask.auto.mgz"
  cp "${mriDir}/brainmask.auto.mgz" "${mriDir}/brainmask.mgz"

  # 4. Rest of the standard pipeline
  recon-all -autorecon2 -autorecon3 "${reconOpts[@]}"
} >> "${logFile}" 2>&1

log "Done (0fs). FreeSurfer subject: ${subjDir}"
log "Check brainmask.mgz and the segmentation (e.g. in freeview) before using them in step 3."
