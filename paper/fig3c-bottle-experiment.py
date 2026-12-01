"""Plot total biomass vs. time for the control and added-NO3 bottle experiments (Figure 3C)."""

import os
import sys
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import xarray as xr

SOURCE = Path(os.environ.get("DARONE_MITGCM_PATH", "/dar_one_docker/darwin3"))
RUNS = SOURCE / "verification" / "dar_one_config" / "run"
OUTPUT = Path(sys.argv[1]) if len(sys.argv) == 2 else Path(__file__).with_suffix(".png")
BIOMASS_VARS = [f"TRAC{i}" for i in range(21, 70)]


def total_biomass(run_name):
    """Return (days, total biomass) from the newest ecco_gud_* output of a run."""
    output_dir = sorted((RUNS / run_name / "run").glob("ecco_gud_*"))[-1]
    ds = xr.open_mfdataset(str(output_dir / "3d.*.nc"))
    biomass = sum(ds[var] for var in BIOMASS_VARS).squeeze()
    days = (ds["T"] - ds["T"][0].dt.floor("D")) / np.timedelta64(1, "D")
    return days.values, biomass.values


control_days, control = total_biomass("bottle-control-203-109")
no3_days, no3 = total_biomass("bottle-with-no3-203-109")

fig, ax = plt.subplots(figsize=(5, 5))
ax.plot(control_days, control, color="green", ls="--", lw=3, label="Control")
ax.plot(no3_days, no3, color="skyblue", lw=3, label="Added NO3")
ax.set_title("Bottle Experiment Timeseries", fontsize=16)
ax.set_xlabel("Days")
ax.set_ylabel("Total biomass (mmol C m$^{-3}$)")
ax.legend(loc="upper right")
fig.tight_layout()
fig.savefig(OUTPUT, dpi=300)
print(f"Saved {OUTPUT}")
