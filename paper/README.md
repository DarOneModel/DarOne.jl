# Paper figures

Scripts to reproduce figures from the DarOne methods paper. Each figure comes from one
of the [case studies](../case_studies): build and run the case study with Julia, then
plot its output with Python.

| Figure | Case study | Plot script | Approx. runtime* |
|---|---|---|---|
| 3C – bottle experiment | `bottle_experiment_{build,run}.jl` | `fig3c-bottle-experiment.py` | ~2 min build, ~3–6 min run |
| 4C – Bray-Curtis dissimilarity | `global_steadystate_{build,run}.jl` | see [`fig4c/README.md`](fig4c/README.md) | hours |
| 5 – nitrogen fixers | `nitrogen_fixers_{build,run}.jl` | `fig5-nitrogen-fixers.py` | ~2 min build, ~4 min run |

\*Measured on an Apple Silicon laptop.

Figure 4C has its own instructions; the rest of this page covers figures 3C and 5.

## Setup (Miniconda)

You need [Miniconda](https://docs.conda.io/en/latest/miniconda.html) (or any Conda) and
Julia 1.10 (for example via [juliaup](https://github.com/JuliaLang/juliaup):
`juliaup add 1.10`).

1. Create an environment with the Fortran/NetCDF toolchain for the model and Python 3.11
   for the plots. Darwin3's build tools also need Python 3.11, so keep this environment
   active while building.

   ```bash
   conda create -n darone-paper -c conda-forge \
       python=3.11 gfortran make tcsh libnetcdf netcdf-fortran
   conda activate darone-paper
   pip install -r paper/requirements.txt
   ```

2. Install the Julia dependencies from the repository root:

   ```bash
   julia +1.10 --project=. -e 'using Pkg; Pkg.instantiate()'
   ```

3. Check out Darwin3 and `dar_one_config` at the revisions in
   [`darwin-sources.env`](../darwin-sources.env), following
   [step 2 of the Figure 4C instructions](fig4c/README.md#2-locate-or-install-darwin3),
   and point DarOne at the checkout:

   ```bash
   export DARONE_MITGCM_PATH="$HOME/darwin3"
   ```

> **macOS:** if the build fails with `ld: unsupported tapi file type`, an older
> linker from another Conda environment (often Anaconda `base`) is first on your
> `PATH`. Activate `darone-paper` so the system linker is used.

## Run

Run everything from the repository root, with `darone-paper` active and
`DARONE_MITGCM_PATH` set. If Julia 1.10 is not your default, use `julia +1.10` below.

Each build script recompiles the model for its own grid size, so always run a case
study's **build** script before its **run** script, and finish one case study before
starting the next.

### Figure 3C – bottle experiment

```bash
cd case_studies
julia --project=.. bottle_experiment_build.jl
julia --project=.. bottle_experiment_run.jl
cd ..
python paper/fig3c-bottle-experiment.py
```

### Figure 5 – nitrogen fixers

```bash
cd case_studies
julia --project=.. nitrogen_fixers_build.jl
julia --project=.. nitrogen_fixers_run.jl
cd ..
python paper/fig5-nitrogen-fixers.py
```

## Outputs

By default each figure is saved next to its script (for example
`paper/fig3c-bottle-experiment.png`). Pass a path to save it elsewhere:

```bash
python paper/fig5-nitrogen-fixers.py ~/Desktop/fig5.png
```

The plot scripts read the model output from
`$DARONE_MITGCM_PATH/verification/dar_one_config/run/`, using the run names the case
studies create (`bottle-control-203-109`, `bottle-with-no3-203-109` and `n_30x30`) and
the newest `ecco_gud_*` output folder inside each.
