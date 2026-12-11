# Anatomy-to-high-resolution-EPI registration (7T)

Bash scripts for registering a T1-weighted anatomical image (MPRAGE or MP2RAGE)
to a high-resolution EPI, and for bringing the anatomy and an optional
FreeSurfer segmentation into the EPI space. Registration is done with ANTs.

```
Direct mode (USE_WB_EPI=0), e.g. whole-brain high-resolution EPI:

                 1reg
ANAT (MPRAGE  ──────────►  high-resolution EPI (target space)
 or MP2RAGE)

Bridge mode (USE_WB_EPI=1), e.g. partial-coverage high-resolution EPI:

                 1reg                       2reg
ANAT (MPRAGE  ──────────►  whole-brain  ──────────►  high-resolution EPI
 or MP2RAGE)               EPI                       (target space)

3tra: the whole chain is applied in a single resampling step to
      - the anatomy (upsampled grid, e.g. 0.2 mm)
      - the FreeSurfer segmentation (optional, from 0fs)
```

**Direct mode** registers the anatomy straight to the high-resolution EPI.
It is the natural choice when the high-resolution EPI covers the whole brain.

**Bridge mode** adds a whole-brain EPI as an intermediate image. It is
useful when the high-resolution EPI covers only part of the brain: the
anatomy is first aligned to the whole-brain EPI, and the two EPIs (same
contrast) are then aligned to each other.

## Contents

| File | Purpose |
|---|---|
| `config.sh` | Template configuration: all paths and options. One copy per subject / session. |
| `common.sh` | Shared helper functions (sourced by the scripts). |
| `0fs_ReconAll.sh` | Step 0 (optional): FreeSurfer `recon-all` with a SynthStrip brain mask. Needed only for the segmentation. |
| `1reg_AnatToEPI.sh` | Step 1: anatomy → high-resolution EPI (direct mode) or → whole-brain EPI (bridge mode). Rigid → Affine → SyN with Mutual Information. |
| `2reg_WBEPItoHighResEPI.sh` | Step 2 (bridge mode only): whole-brain EPI → high-resolution EPI. Rigid → Affine (MI) → SyN (CC). |
| `3tra_ApplyTransforms.sh` | Step 3: applies the full transform chain to the anatomy and to the FreeSurfer segmentation. |

## Requirements

| Software | Used for | Needed |
|---|---|---|
| [ANTs](https://github.com/ANTsX/ANTs) | `antsRegistration`, `antsApplyTransforms`, `ResampleImageBySpacing` | always |
| [FreeSurfer](https://surfer.nmr.mgh.harvard.edu/) (includes SynthStrip) | `mri_synthstrip` (brain masks); `recon-all`, `mri_mask` (step 0); `mri_vol2vol` (step 3 segmentation) | always (SynthStrip); steps 0 and 3 for the segmentation |
| [AFNI](https://afni.nimh.nih.gov/) | `3dTstat` (temporal mean of a 4D EPI) | only if the whole-brain EPI is given as a 4D series |
| [ITK-SNAP](http://www.itksnap.org/) or similar | manual initial matrices | bridge mode, and direct mode with partial-coverage EPI |

All commands must be in your `PATH`. The scripts check this at start-up and
stop with a clear message if something is missing.

### Tested with

| Software | Version |
|---|---|
| ANTs | 2.6.3 |
| FreeSurfer (incl. SynthStrip) | 7.4.1 |
| AFNI | 25.2.07 |
| ITK-SNAP | `<version>` |
| OS | Ubuntu 26.04 LTS, bash 5.3 |

## Inputs

| Input | Description |
|---|---|
| Anatomical image | MPRAGE **or** MP2RAGE (UNI image), NIfTI. The scripts work the same way on both. |
| High-resolution EPI | 3D reference of the functional data (e.g. temporal mean), NIfTI. This is the final space. |
| Whole-brain EPI *(bridge mode)* | 3D image (e.g. temporal mean), or the 4D series from which the mean is computed. |
| Initial matrices *(when needed)* | Manual starting alignment in ITK format. See [Initial matrices](#initial-matrices). |

File names are free: every path is set in the configuration file.

## Usage

1. Make the scripts executable (needed after downloading them from GitHub):

   ```bash
   chmod +x *.sh
   ```

2. Copy the template and edit the paths:

   ```bash
   cp config.sh config_S01_sess01.sh
   # edit config_S01_sess01.sh
   ```

3. Run the steps in order, checking the result of each registration
   before the next one:

   ```bash
   ./0fs_ReconAll.sh           config_S01_sess01.sh   # optional, for the segmentation

   ./1reg_AnatToEPI.sh         config_S01_sess01.sh
   # QC: overlay derivatives/<anat>_to_<fixed>_QC.nii.gz on the fixed image

   ./2reg_WBEPItoHighResEPI.sh config_S01_sess01.sh   # does nothing if USE_WB_EPI=0
   # QC: overlay derivatives/<wb>_to_<target>_QC.nii.gz on the high-resolution EPI

   ./3tra_ApplyTransforms.sh   config_S01_sess01.sh
   ```

   Without an argument, each script reads `config.sh` from its own folder.
   Several subjects can be processed with one config file each:

   ```bash
   for cfg in configs/config_*.sh; do
     ./0fs_ReconAll.sh "${cfg}"
   done
   ```

### Main options (`config.sh`)

| Variable | Meaning |
|---|---|
| `USE_WB_EPI` | `0` = direct mode (default); `1` = bridge mode with a whole-brain EPI. |
| `TARGET_MASK` | Brain mask of the high-resolution EPI. `""` = created with SynthStrip in direct mode (fine for whole-brain EPI); `"none"` = no mask on the EPI side; or a path to your own mask. |
| `INIT_MATRIX_ANAT` | Manual initial matrix for step 1. Empty = automatic centre-of-mass alignment of the brain masks. Required when `TARGET_MASK="none"` in direct mode. |
| `UPSAMPLE_MM` | Voxel size of the upsampled output grid (default 0.2 mm). |
| `SEG_GRID` | Grid of the output segmentation: `native` (grid of the high-resolution EPI, matches the functional voxels) or `upsampled` (same grid as the output anatomy). |
| `FS_*` | FreeSurfer subject folder, subject ID, threads, `-hires` on/off, overwrite on/off, and the label volume used in step 3. |

### Which settings for which data

| High-resolution EPI coverage | Whole-brain EPI available | Settings |
|---|---|---|
| Whole brain | – | `USE_WB_EPI=0`, `TARGET_MASK=""`, `INIT_MATRIX_ANAT=""` (fully automatic) |
| Partial | yes | `USE_WB_EPI=1`, manual `INIT_MATRIX_WB_TO_TARGET` |
| Partial | no | `USE_WB_EPI=0`, `TARGET_MASK="none"`, manual `INIT_MATRIX_ANAT` |

With partial coverage, the automatic initialisation is not reliable: the
centre of mass of a partial brain mask does not match that of a
whole-brain mask, and SynthStrip is not designed for partial-coverage
images.

### Outputs

Transforms are written to `XFM_DIR`, all images to `OUT_DIR`:

| File | Content |
|---|---|
| `<anat>_to_<fixed>_0GenericAffine.mat`, `_1Warp.nii.gz`, `_1InverseWarp.nii.gz` | Step 1 transforms |
| `<wb>_to_<target>_0GenericAffine.mat`, `_1Warp.nii.gz`, `_1InverseWarp.nii.gz` | Step 2 transforms (bridge mode) |
| `*_mask.nii.gz` | SynthStrip brain masks |
| `*_QC.nii.gz` | Images for visual quality control of steps 1 and 2 |
| `<target>_<res>mm.nii.gz` | Upsampled reference grid |
| `<anat>_in_<target>_<res>mm.nii.gz` | Anatomy in high-resolution EPI space |
| `<seg>_native.nii.gz` | Segmentation in native anatomical space |
| `<seg>_in_<target>[_<res>mm].nii.gz` | Segmentation in high-resolution EPI space |

## FreeSurfer segmentation (optional)

To obtain an automatic segmentation in EPI space, run `0fs_ReconAll.sh`
before step 3. It runs `recon-all` with standard settings, except the
skull stripping:

1. `recon-all -autorecon1 -noskullstrip` on `ANAT_IMG`
2. brain mask with SynthStrip on `T1.mgz`
3. `brainmask.mgz` built from that mask with `mri_mask`
4. `recon-all -autorecon2 -autorecon3`

SynthStrip gives more robust brain masks than FreeSurfer's default skull
stripping on 7T MPRAGE and MP2RAGE images. `-hires` is on by default
(`FS_HIRES=1`) for sub-millimetre data.

The reconstruction must use **the same anatomical file** that is
registered in step 1 (`ANAT_IMG`; the script does this automatically).
Step 3 maps the segmentation to the native space of that file through
`rawavg.mgz`, and then applies the step-1 transforms, which were
estimated on `ANAT_IMG`. If you use an existing FreeSurfer subject that
was reconstructed from a different file (another contrast, a cropped or
reoriented copy), the segmentation will be misaligned.

An existing FreeSurfer subject is never deleted unless `FS_OVERWRITE=1`.

If `FS_SEG` is empty or the file does not exist, step 3 transforms only
the anatomy.

## Initial matrices

Initial matrices are needed in bridge mode (`INIT_MATRIX_WB_TO_TARGET`)
and in direct mode with partial-coverage EPI (`INIT_MATRIX_ANAT`).

The matrices used during development were made with **ITK-SNAP**:

1. Load the **fixed** image as the main image (the high-resolution EPI,
   or the whole-brain EPI for `INIT_MATRIX_ANAT` in bridge mode).
2. Load the **moving** image as an additional image.
3. *Tools → Registration*, *Manual* tab: align the moving image by eye.
4. Save the transform in **ITK** format (`.txt`).

Any other tool can be used, as long as the final matrix is in the
convention ANTs expects for `--initial-moving-transform`: an ITK transform
file in physical LPS coordinates, with the same fixed/moving roles as in
the script. Matrices in other conventions must be converted first, for
example with `c3d_affine_tool` (from Convert3D):

```bash
# RAS matrix (e.g. Convert3D / ITK-SNAP "C3D" format) -> ITK
c3d_affine_tool matrix_ras.mat -oitk initial_matrix.txt

# FSL FLIRT matrix -> ITK
c3d_affine_tool -ref fixed.nii.gz -src moving.nii.gz flirt.mat -fsl2ras -oitk initial_matrix.txt
```

**Check the matrix before running the registration** by applying it alone
and overlaying the result on the fixed image:

```bash
antsApplyTransforms -d 3 -i moving.nii.gz -r fixed.nii.gz \
  -t initial_matrix.txt -o moving_init_check.nii.gz
```

## Notes

- Steps 1 and 2 must be checked visually before moving on: a poor
  registration propagates to every output of step 3.
- Step 3 applies all transforms in a single resampling, so each output is
  interpolated only once (BSpline for the anatomy, GenericLabel for the
  segmentation).
- The pipeline does not include dedicated EPI distortion correction. If
  your data need it, apply it to the EPI images before running the
  pipeline.
- Imaging data are not part of this repository. Do not commit subject data:
  anatomical images can contain identifiable features (e.g. the face), and
  subject codes or folder names can identify participants. The provided
  `.gitignore` excludes NIfTI/MGZ files, transforms, FreeSurfer outputs
  and subject-specific configuration files.

## Citation

If you use these scripts, please cite the tools they rely on: ANTs,
FreeSurfer, SynthStrip, AFNI (if used) and ITK-SNAP (if used).

## License

See [LICENSE](LICENSE).
