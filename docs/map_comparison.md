# Comparing maps between experiments

How the harness compares one experiment's 1 km maps with another's:
how much they differ, where, and whether the spatial pattern and its
gradient hold. It covers the Rank 1 analyses of the sheet *Raster
comparison metrics: v2 vs experiments* (Metrics tab, revision 9).

- **Date:** 2026-12-10.
- **Code:** `1_code/harness/map_compare.R` (metrics, checks, tables,
  the step) and `map_plots.R` (figures).
- **Builds on:** the predict step,
  [prediction_design.md](prediction_design.md). Nothing in
  `predict_spatial.R` changed.

## 1. Running it

An experiment with prediction enabled adds one step:

```r
config <- experiment_config(
  ...,
  prediction = prediction_config(enabled = TRUE)
)
results <- run_experiment(
  config,
  steps = list(map_compare = map_compare_step())
)
```

The baseline (exp_000 by default) must have been run with prediction
enabled. The step skips, with a message, when prediction is off, there
is no baseline, or the baseline has no maps.
`map_compare_step(figures = FALSE)` writes the tables only;
`map_compare_step(stat = "mean")` compares the mean maps when both
sides ran `draws = "all"`. On existing maps it runs alone:

```r
out <- compare_map_predictions(config)  # tables
write_map_comparison_figures(config, c("AMRO", "Vicia.americana"))
```

exp_000 compares its own maps with v2's in the same way, in its step
`05_compare_maps_to_v2.R` (section 8).

## 2. What is compared

`X` is the baseline map, `Y` the experiment's, `D = Y − X` per cell,
and `N` the cells with a value in both. By default each species'
`median_draw` map for the `current` scenario. Cells are unweighted,
as Pontius assumes equal-area cells; `weights = "area"` weights by
`AreaKm2` (below 1 km² only at the provincial boundary).

### 2.1 Metrics

From Pontius (2022), *Metrics That Make a Difference*, chapters 8–9.

| Column | Definition | Reads as |
| --- | --- | --- |
| `md` | `ΣD / N` | Net difference. Positive: the experiment predicts more |
| `mad` | `Σ\|D\| / N` | Total cell-level difference, in map units |
| `quantity` | `\|md\|` | The part of MAD from the maps' totals differing |
| `allocation` | `mad − quantity` | The part of MAD from the same total placed in other cells |
| `allocation_across` | `(Σ_b \|Σ_i D_bi\| − \|ΣD\|) / N` | Allocation from moving amount between strata |
| `allocation_within` | `(Σ_b Σ_i \|D_bi\| − Σ_b \|Σ_i D_bi\|) / N` | Allocation from rearranging cells within each stratum |
| `allocation_share` | `allocation / mad` | Share of the difference that is *where*, not *how much* |
| `correlation` | Pearson r of `X` and `Y` | Whether high and low cells line up |
| `slope` | `cov(X, Y) / var(X)` | Whether the gradient holds: above 1 stretched, below 1 flattened. Not symmetric |

`quantity + allocation_across + allocation_within = mad` exactly.
Variance and covariance share one denominator, so the slope is
exact.

**Log scale.** r and the slope are also given on
`log(X + eps)`, `log(Y + eps)` (rows with `scale = "log"`), which
describe the many low-value cells of a skewed map better. MD, MAD and
the components are response-scale only. `eps` is 1% of the baseline's
mean, the same threshold the difference map greys out below
(section 7.1).

### 2.2 Strata and zones

Allocation is split two ways, each a separate set of rows
(`stratification`):

| Stratification | Strata |
| --- | --- |
| `wn_band` | `north` (`wN = 1`), `south` (`wN = 0`), `blend` (between: about 124,000 cells in Boreal and Parkland, where the north and south models are mixed) |
| `NrName` | Natural Regions |

`stratification = "none"` is the province, with one stratum, so
`allocation_across` is 0.

Zonal summaries (`map_comparison_zonal.csv`) give, per zone of
`NrName`, `NsrName` and `LufName`: the zone's own `md_zone` and
`mad_zone`, and its `md_contribution` and `mad_contribution`, its
sums over the province's `N`. Contributions add up to the provincial
MD and MAD, so they show which zones drive the provincial value;
`mad_zone` shows where the maps differ most per cell.

## 3. Alignment checks

Two maps are compared only when they were made alike, so the
difference is the method change. `check_map_alignment()` lists every
problem at once; a species that fails is a row with
`status = "misaligned"` and the problems in `note`.

| Check | Read from |
| --- | --- |
| Grid version (not the folder it was read from) | `grid` in the map file |
| Scenario, statistic | the map file |
| Extent, `caps_from` | `settings` |
| `regions` rule | `settings`; another rule maps other regions, which would read as allocation |
| Draw rule | `settings$draws` |
| Cells | `LinkID`: the same set, in any order |

A different number of fitted draws (from each side's
`prediction_summary.csv`) is a warning, noted in `note`. Other
statuses: `no candidate map`, `no baseline map`. Each row also
carries both sides' draw counts, chosen draws, final-cap quantiles,
and maximum values (the map files keep the cap's quantile, not its
value; the maximum shows the value applied).

## 4. Outputs

In the experiment's `3_output/<id>/`:

| File | One row per | Tracked |
| --- | --- | --- |
| `tables/map_comparison.csv` | species × scenario × stratification × scale | Yes |
| `tables/map_comparison_zonal.csv` | species × scenario × zone variable × zone | Yes (about 60 KB for 10 species) |
| `tables/map_comparison_summary.csv` | taxon × stratification × scale × metric: median and range across species | Yes |
| `figures/map_compare/` | the figures below | No |

The log-scale row appears once per species, with the province:
strata do not change r or the slope.

## 5. Figures

| # | File | Shows | Look for |
| --- | --- | --- | --- |
| 14 | `<species>__histogram.png` | Distribution of D, axis symmetric about 0, lines at 0 and MD | A shifted peak (level), a long tail or second hump (some cells changed a lot) |
| 17 | `<species>__difference_map.png` | D per cell; red where the experiment is higher, blue lower, grey below 1% of the baseline mean | Regional blocks (where the species lives changed) or fine speckle (local habitat response changed) |
| 24 | `<species>__scatter.png` | Experiment against baseline, binned counts, one panel per `wn_band`; dashed 1:1, solid least-squares line; MD, MAD, r, slope per panel | Tight on 1:1: agree. Tight but off it: same ranking, other level or contrast. Wide: disagree on which cells are good. Flat rows and edges at the top: caps |
| 26 | `components.png` | MAD stacked as quantity, allocation across and within strata, one bar per experiment that has a `map_comparison.csv` | Which kind of difference dominates |
| 27 | `zonal_NrName.png` | Each Natural Region's contribution to the provincial MD | Which regions drive the net change |

`write_map_comparison_figures(limits = )` takes a colour range per
species, so every experiment's difference map of a species can share
one scale. Colours are the data-visualization guide's reference
palette: a blue–red diverging pair with a grey midpoint, a single
blue ramp for counts, and its first three categorical slots for the
components (they pass its colour-vision checks for every pair).

The scatter draws hexagons when the `hexbin` package is installed and
square bins otherwise.

## 6. Not reported, on purpose

- **No p-values or significance.** The grid is a census of cells,
  not a sample, and neighbouring cells are not independent.
- **No RMSE, R², Nash–Sutcliffe E, Willmott's d or kappa.** They
  blend quantity and allocation, or are hard to read (Pontius 2022);
  MD, MAD and its components cover the same ground and add up.
- **Rank 2 and 3 analyses** of the sheet, including scale-dependent
  agreement and spatial autocorrelation of D.

## 7. Decisions and findings

### 7.1 Log-scale offset changed (2026-12-10)

The plan set `eps` to half the smallest positive value across both
maps. The first real run (exp_001 against exp_000) showed why that
fails: about 11,000 cells (1.7%) sit at 2.2e-16, the floor of the
logit inverse, in exp_000, and are exactly 0 in exp_001 (the classes
xgboost predicts nothing for). With `eps` near 1e-16 both maps put
those cells near log −36, far from every other cell (about −2 to
−7), so that one cluster set the log-scale r to 0.92–0.999 for every
species. AMRO's was 0.945; without those cells, 0.52. `eps` is now
1% of the baseline's mean, which puts them near the low end of the
data (AMRO 0.69). A test pins this.

### 7.2 Draw 1 is the full-data fit

For plants and mammals the median-draw rule picks draw 1 in both
exp_000 and exp_001. That is not a fault of the rule: draw 1 of the
`spatial_block` bootstrap is the complete data, as in v2
(`methods/resampling/spatial_block.R`), and a fit to all the data
sits near the centre of its bootstraps. Birds replay v2's own draws,
so they map a bootstrap draw.

So for plants both experiments map their full-data fit, a clean
comparison of methods. For birds the two sides map different
bootstrap draws (AMRO 41 and 79), so a bird difference mixes the
method with resampling noise. A noise floor (two draws of one
experiment, the sheet's unranked #31) would size that.

### 7.3 Engines without coefficients map differently

xgboost maps are made on the engine path
([prediction_design.md](prediction_design.md) §2.6): pure-stand rows
per habitat class at each cell's climate, mixed by land cover. That
path has known gaps (bird matrices have no rows for linear features
or wellsites; plant rows have no stand ages), so part of an
experiment-vs-exp_000 difference can come from the map-making, not
the model.

**Mammals with xgboost cannot be mapped yet**, and in exp_001 Moose
and Coyote are `no candidate map` (the predict step logs "subscript
out of bounds"). The mammal map is v2's hurdle formula, which needs
each region's presence and abundance tables to carry a `Climate`
slope and, in the south, `pAspen` slopes. With GLMs the mammal
module's post-process (`modules/mammals/hurdle.R`) builds v2's
tables, slopes included. `replace_stage_method()` removes that
post-process for other engines, so an xgboost hurdle stores only
the generic hurdle's output (`methods/selection/hurdle.R`): each
half's prediction for each pure habitat type (45 coarse types in
the north, 20 in the south) at fixed climate and `pAspen`, with no
slopes. The engine path does not rescue it: fitted objects are
saved only for stages without coefficient tables, so the hurdle's
two models were not kept, and the path handles only
`combine = "mixture"`. Mapping them needs the hurdle's two halves
saved and an engine path for the hurdle, both changes to the
harness.

## 8. exp_000 against v2

exp_000's step 05 compares its maps with the map of v2's published
coefficients through the same predict step (layer B of
`04_compare_predictions.R`), with v2 as the baseline. Its tables are
`map_comparison_v2*.csv`, apart from the experiment tables, and its
figures are in `figures/map_compare_v2/`. v2's own map files are not
in the repository. For birds and plants the published coefficients
are term-by-term medians over v2's draws, which need not form a
model any draw resembles (prediction_design.md §10).

## 9. First results (2026-12-10)

Median-draw maps, `current`, unweighted, allocation by `wn_band`.

| Comparison | r | Allocation share | Reading |
| --- | --- | --- | --- |
| exp_000 against v2 (11 species) | 0.98–1.00 | under 0.1 for 8 of 11 | The pattern is v2's; differences are mostly level. Mammals agree to 1e-15. For Cladonia exp_000 is higher almost everywhere, most in the north (MD 0.14, slope 1.63): the published-median construction |
| exp_001 (xgboost) against exp_000 (10 species) | plants 0.62–0.96; AMRO 0.38, YEWA 0.73 | 0.36–0.99 | Plants: the pattern holds and xgboost rearranges cells within strata. AMRO moves into Grassland and Parkland; YEWA rises everywhere (MD +41% of its mean) |

The harness reproduces v2's pattern closely, so exp_001's larger
departures are the method's, with the cautions of 7.2 and 7.3. Which
map is nearer the truth needs independent field data.

## References

Pontius Jr, R. G. (2022). *Metrics That Make a Difference: How to
Analyze Change and Error*. Springer.
https://doi.org/10.1007/978-3-030-70765-1
