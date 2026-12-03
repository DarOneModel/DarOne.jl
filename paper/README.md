# Paper figures

Scripts to reproduce figures from the DarOne methods paper. Each figure comes from one
of the [case studies](../case_studies): build and run the case study with Julia, then
plot its output with Python.

| Figure | Case study | Plot script | Approx. runtime* |
|---|---|---|---|
| 3C – bottle experiment | `bottle_experiment_{build,run}.jl` | `fig3c-bottle-experiment.py` | ~2 min build, ~3–6 min run |
| 4C – Bray-Curtis dissimilarity | `global_steadystate_{build,run}.jl` | `fig4c/plot_bray_curtis.py` | hours |
| 5 – nitrogen fixers | `nitrogen_fixers_{build,run}.jl` | `fig5-nitrogen-fixers.py` | ~2 min build, ~4 min run |

\*Measured on an Apple Silicon laptop.

## Quick start with Docker (recommended)

The DarOne Docker image already contains Julia 1.10, the Fortran/NetCDF toolchain,
Darwin3 with `dar_one_config`, and the Python packages in
[`paper-requirements.txt`](paper-requirements.txt). Build it from the repository root
and start a container with a host folder mounted for the figures:

```bash
docker build --platform=linux/amd64 -t darone:local .
mkdir -p darone-figures
docker run -it -v "$PWD/darone-figures:/figures" darone:local
```

Inside the container, run the case studies and plots from the repository copy:

```bash
cd /dar_one_docker/DarOne.jl

# Figure 3C
(cd case_studies && julia bottle_experiment_build.jl && julia bottle_experiment_run.jl) && \
python paper/fig3c-bottle-experiment.py /figures/fig3c-bottle-experiment.png

# Figure 5
(cd case_studies && julia nitrogen_fixers_build.jl && julia nitrogen_fixers_run.jl) && \
python paper/fig5-nitrogen-fixers.py /figures/fig5-nitrogen-fixers.png

# Figure 4C (takes hours)
julia case_studies/global_steadystate_build.jl && \
DARONE_EXAMPLE_ITERATIONS=28800 JULIA_NUM_THREADS=4 \
  bash paper/fig4c/run_bray_curtis_tiles.sh /figures/fig4c && \
python paper/fig4c/plot_bray_curtis.py /figures/fig4c
```

The figures are written to `darone-figures/` on the host. See [Run](#run) for details
on each figure. To run without Docker, follow the setup below.


### Figure 3C – bottle experiment

```bash
cd case_studies
julia --project=.. bottle_experiment_build.jl
julia --project=.. bottle_experiment_run.jl
cd ..
python paper/fig3c-bottle-experiment.py
```

### Figure 4C – Bray-Curtis dissimilarity

Figure 4C uses 16 independent 90 x 40 simulations initialized with the bundled Darwin
annual-mean reference fields. Each tile runs for ten years (28,800 iterations). The
analysis compares the average of the final two annual outputs with the reference
community, using 45 non-diazotroph biomass tracers (21-29 and 35-70).

The simulations are initialized from the Darwin reference fields in
[`data/darwin`](../data/darwin) (`surface_tracers.nc`, `surface_temperature.nc`, and
`par_upper4.nc`), which the scripts read by default. To use other Darwin output
instead, set `DARONE_DATA_DIR` to a directory containing files with those three names.

Build the 90 x 40 executable once, then run all 16 tiles and plot the final
annual-mean Bray-Curtis field:

```bash
julia --project=. case_studies/global_steadystate_build.jl && \
DARONE_EXAMPLE_ITERATIONS=28800 JULIA_NUM_THREADS=4 \
  bash paper/fig4c/run_bray_curtis_tiles.sh "$HOME/darone-fig4c" && \
python paper/fig4c/plot_bray_curtis.py "$HOME/darone-fig4c"
```

The `&&` operators stop the sequence if the build or any tile simulation fails, so
plotting only starts once the simulations succeed. The launcher runs up to
`JULIA_NUM_THREADS` independent, single-threaded processes; alternatively, set
`DARONE_GLOBAL_WORKERS` to choose the worker count.

This ten-year manuscript reproduction is separate from routine GitHub Actions
integration tests, which run shorter simulations.

### Figure 5 – nitrogen fixers

```bash
cd case_studies
julia --project=.. nitrogen_fixers_build.jl
julia --project=.. nitrogen_fixers_run.jl
cd ..
python paper/fig5-nitrogen-fixers.py
```

## Outputs

### Figures 3C and 5

By default each figure is saved next to its script (for example
`paper/fig3c-bottle-experiment.png`). Pass a path to save it elsewhere:

```bash
python paper/fig5-nitrogen-fixers.py ~/Desktop/fig5.png
```

The plot scripts read the model output from
`$DARONE_MITGCM_PATH/verification/dar_one_config/run/`, using the run names the case
studies create (`bottle-control-203-109`, `bottle-with-no3-203-109` and `n_30x30`) and
the newest `ecco_gud_*` output folder inside each.

### Figure 4C

The figure and calculated field are saved as `~/darone-fig4c/Fig_Bray_Curtis.png` and
`~/darone-fig4c/Fig_Bray_Curtis.nc`. Per-tile logs are written to
`~/darone-fig4c/logs/`. The 16 simulation directories remain in
`$DARONE_MITGCM_PATH/verification/dar_one_config/run/`.
