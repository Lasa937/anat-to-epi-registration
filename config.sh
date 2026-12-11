# shellcheck shell=bash
# shellcheck disable=SC2034  # variables are used by the scripts that source this file
########################################################################
# Pipeline configuration -- one copy per subject / session
#
# Copy this file (e.g. config_S01_sess01.sh), edit the paths, and pass
# it to every step:
#
#   ./0fs_ReconAll.sh              config_S01_sess01.sh   (optional)
#   ./1reg_AnatToEPI.sh            config_S01_sess01.sh
#   ./2reg_WBEPItoHighResEPI.sh    config_S01_sess01.sh   (only if USE_WB_EPI=1)
#   ./3tra_ApplyTransforms.sh      config_S01_sess01.sh
#
# If no argument is given, the scripts read config.sh from their own folder.
# Use absolute paths.
########################################################################

# ---------------------------------------------------------------------
# Folders
# ---------------------------------------------------------------------
DATA_DIR="/path/to/S01"                  # subject folder holding the input images
XFM_DIR="${DATA_DIR}/transforms"         # registration transforms are written here
OUT_DIR="${DATA_DIR}/derivatives"        # masks, QC images and final images are written here

# ---------------------------------------------------------------------
# Anatomical image (moving image of step 1)
# Either an MPRAGE or an MP2RAGE (UNI image) can be used.
# This is also the input of the FreeSurfer reconstruction (step 0).
# ---------------------------------------------------------------------
ANAT_IMG="${DATA_DIR}/MPRAGE.nii.gz"

# ---------------------------------------------------------------------
# Target: high-resolution EPI (final space), 3D (e.g. temporal mean)
# ---------------------------------------------------------------------
TARGET_EPI="${DATA_DIR}/EPI_highres_mean.nii.gz"

# Brain mask of TARGET_EPI:
#   ""     = step 1 (direct mode) creates one with mri_synthstrip;
#            step 2 uses no fixed mask. Fine for whole-brain EPI.
#   "none" = no mask on the EPI side. Use this for partial-coverage EPI,
#            where SynthStrip and centre-of-mass initialisation are not
#            reliable (INIT_MATRIX_ANAT is then required in direct mode).
#   a path = use this mask.
TARGET_MASK=""

# ---------------------------------------------------------------------
# Optional whole-brain EPI ("bridge" image)
#
# USE_WB_EPI=0 : the anatomy is registered directly to TARGET_EPI and
#                step 2 is skipped. Typical when TARGET_EPI covers the
#                whole brain.
# USE_WB_EPI=1 : you also have a whole-brain EPI. The anatomy is first
#                registered to it (step 1), and it is then registered to
#                TARGET_EPI (step 2). Recommended when TARGET_EPI covers
#                only part of the brain.
#
# WB_EPI is a 3D image (e.g. the temporal mean). If it does not exist
# and WB_EPI_4D is given, it is computed from the 4D series (AFNI 3dTstat).
# ---------------------------------------------------------------------
USE_WB_EPI=0
WB_EPI="${DATA_DIR}/EPI_WB_mean.nii.gz"
WB_EPI_4D=""                                     # optional 4D series, e.g. "${DATA_DIR}/EPI_WB.nii.gz"

# Manual initial transform WB EPI -> TARGET_EPI, ITK format
# (only used when USE_WB_EPI=1; see README, "Initial matrices").
INIT_MATRIX_WB_TO_TARGET="${DATA_DIR}/initial_matrix_wb_to_target.txt"

# ---------------------------------------------------------------------
# Step 1 initialisation
# ""     = automatic centre-of-mass alignment of the two brain masks.
# a path = manual initial transform anatomy -> step-1 fixed image (ITK format).
#          Required when the step-1 fixed image has no mask
#          (TARGET_MASK="none" in direct mode).
# ---------------------------------------------------------------------
INIT_MATRIX_ANAT=""

# ---------------------------------------------------------------------
# FreeSurfer (optional): step 0 runs recon-all, step 3 uses its output
# ---------------------------------------------------------------------
FS_SUBJECTS_DIR="${DATA_DIR}/freesurfer"   # FreeSurfer SUBJECTS_DIR
FS_SUBJECT="S01"                           # FreeSurfer subject ID
FS_NTHREADS=8                              # OpenMP threads for recon-all
FS_HIRES=1                                 # 1 = add -hires (sub-millimetre data)
FS_OVERWRITE=0                             # 1 = delete an existing FreeSurfer subject before running

# Label volume and native-space reference used by step 3.
# Any FreeSurfer label volume works (aseg, aparc+aseg, aparc.a2009s+aseg, ...).
# Set FS_SEG="" to skip the segmentation in step 3.
FS_SEG="${FS_SUBJECTS_DIR}/${FS_SUBJECT}/mri/aparc.a2009s+aseg.mgz"
FS_RAWAVG="${FS_SUBJECTS_DIR}/${FS_SUBJECT}/mri/rawavg.mgz"

# ---------------------------------------------------------------------
# Step 3 options
# ---------------------------------------------------------------------
UPSAMPLE_MM=0.2        # isotropic voxel size (mm) of the upsampled output grid

# Grid for the transformed segmentation:
#   "native"    = grid of TARGET_EPI (matches the functional voxels)
#   "upsampled" = the UPSAMPLE_MM grid (same grid as the transformed anatomy)
SEG_GRID="native"
