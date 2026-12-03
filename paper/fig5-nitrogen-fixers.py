"""Plot nitrogen-fixer biomass across the N x P grid from case_studies/nitrogen_fixers_run.jl (Figure 5)."""

import os
import sys
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import xarray as xr

SOURCE = Path(os.environ.get("DARONE_MITGCM_PATH", "/dar_one_docker/darwin3"))
# Newest ecco_gud_* output folder of the n_30x30 run
RUN_DIR = sorted((SOURCE / "verification" / "dar_one_config" / "run" / "n_30x30" / "run").glob("ecco_gud_*"))[-1]
OUTPUT = Path(sys.argv[1]) if len(sys.argv) == 2 else Path(__file__).with_suffix(".png")

# Initial nutrient gradients, matching nitrogen_fixers_run.jl
N_X = 30
NO3_VALUES = np.linspace(0, 0.1, N_X)   # n_init_list, varies along x
PO4_VALUES = np.linspace(0, 0.05, N_X)  # p_init_list, varies along y


def sum_n_fixers(ds):
    """Return TRAC30, the smallest diazotroph (widen the range to sum more diazotrophs)."""
    return sum(ds[f"TRAC{i}"] for i in range(30, 31))


last_file = sorted(RUN_DIR.glob("3d.*.nc"))[-1]
ds = xr.open_dataset(last_file)
n_fixers = sum_n_fixers(ds).isel(T=-1, Zmd000001=0)

# Scale colors to the cells visible below Y_MAX (a cell shows if its lower edge is below Y_MAX)
Y_MAX = 0.012
half_cell = (PO4_VALUES[1] - PO4_VALUES[0]) / 2
visible_rows = PO4_VALUES - half_cell < Y_MAX
v_max = n_fixers.values[visible_rows, :].max()

# Growth parameters (Monod): P-limited and N-limited
MU_P = 7.1756e-6   # PCMAX, s^-1 (~0.620 d^-1)
KAPPA_P = 0.0024125  # KSATPO4, uM
MU_N = 2.2534e-5   # PCMAX, s^-1 (~1.947 d^-1)
KAPPA_N = 0.12122  # KSATNO3, uM


def equal_growth_po4(r_n):
    """PO4 at which P-limited growth (MU_P, KAPPA_P) equals N-limited growth (MU_N, KAPPA_N)."""
    ratio = MU_P / MU_N
    denominator = ratio * KAPPA_N - r_n * (1 - ratio)
    # No solution once the denominator reaches zero (curve goes to infinity)
    return np.where(denominator > 0, r_n * KAPPA_P / np.where(denominator > 0, denominator, 1), np.nan)


R_N = np.linspace(0, NO3_VALUES[-1], 1000)

fig, ax = plt.subplots(figsize=(6, 5))
mesh = ax.pcolormesh(NO3_VALUES, PO4_VALUES, n_fixers.values, shading="nearest", vmin=0, vmax=v_max)
fig.colorbar(mesh, ax=ax, label="N fixer biomass (mmol C m$^{-3}$)")
ax.plot(NO3_VALUES, NO3_VALUES / 16, color="green", lw=2, label="Redfield N:P")
ax.plot(R_N, equal_growth_po4(R_N), color="red", ls="--", lw=2, label="Predicted")
R_N_STAR = MU_P * KAPPA_N / (MU_N - MU_P)  # NO3 where the equal-growth curve goes to infinity
ax.axvline(R_N_STAR, color="yellow", ls=":", lw=2, label="Max DIN")
ax.set_ylim(0, Y_MAX)
ax.legend(loc="upper right")
ax.set_title("Nitrogen Fixers")
ax.set_xlabel("NO3 (mmol N m$^{-3}$)")
ax.set_ylabel("PO4 (mmol P m$^{-3}$)")
fig.tight_layout()
fig.savefig(OUTPUT, dpi=300)
print(f"Saved {OUTPUT}")
