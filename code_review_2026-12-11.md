## Code review: sdmMethodsDev

Repository: `d:\local_projects\active\sdmMethodsDev` (remote `github.com/ABbiodiversity/sdmMethodsDev`) · Commit: `1e796af` (`spatial_predictions`; uncommitted changes: yes, the `_setup` script renumbering and reference updates, 30 files)
Scope: proposed review set (entry points, every `harness/`, `methods/` and `modules/` file, and a sample of `_setup/`, `_prediction_grid/`, experiment, test and `temp_bird/` scripts); Project Structure judged on the whole repository · Reviewed: 2026-12-11
Updated: 2026-12-11, after fixes (see Fixes since review); ratings below reflect the working tree at that point
Files read: 87 of 160 code files (30,812 of 52,282 lines; `0_data/v2_scripts/` and `1_code/_scratch.R` excluded by agreement) · Executed: the `testthat` suite (`1_code/tests/run_tests.R`, all pass); no pipeline or experiment was run

### Verdict

A well-engineered, unusually well-documented R framework: every reviewed file has a full header, numbered foldable sections and roxygen docs, inputs are validated thoroughly, and results are checked against the v2 baseline and a contract test suite. The most important gap is in the committed results, not the code: exp_000's parity tables are a two-species trial marked "not gated", and exp_001's committed prediction summary still shows two mammal errors from code that has since been fixed. Ready to share with fixes: rerun the experiments and confirm visibility.

**Update:** since the review, `renv.lock` was added, the `_setup` renumbering was committed, `compare_experiments()` now warns about unmatched species and metrics, the documentation typos and `temp/` folder were cleaned up, multi-line error strings now use `\n`, and `md_table()` is defined once. Three of the eight priority fixes remain; the rerun of exp_000 and exp_001 (#1) is still the most important.

### Scorecard

| Section | Meets | Needs Improvement | Not Met | N/A | Not assessed |
|---|---|---|---|---|---|
| Code Formatting | 5 | 0 | 0 | 0 | 0 |
| Project Structure | 7 | 0 | 0 | 1 | 1 |
| Functional Correctness | 7 | 1 | 0 | 0 | 0 |
| Efficiency | 6 | 0 | 0 | 0 | 0 |
| Intelligibility | 6 | 1 | 0 | 0 | 0 |
| **Total** | **31** | **2** | **0** | **1** | **1** |

At review: 28 Meets and 5 Needs Improvement (PS8, FC2, FC3, FC7, IN3). PS8, FC2 and FC3 moved to Meets after the fixes below.

### Strengths

- **IN1, IN7, CF5:** all 109 R files under `1_code/` parse, and every reviewed file follows the template: header (title, author, created, inputs, outputs, notes), `# 1. Setup ----`, numbered `----` sections with a purpose comment, and `# End of script ----`.
- **FC1, FC8:** validation collects every problem before failing (`experiment_config()`, `validate_spec()`, `check_spatial_spec()`), loaders name the missing file, column or species (`harness/data_load.R:81-97, 184-194, 230-240`), and each run writes `run_log.csv` and `run_record.md` with commit, data versions and package versions.
- **FC6:** 15 `testthat` files, a store comparison script (`tests/compare_stores.R`), a dataset validation tally (`_setup/04`), grid QA (`_prediction_grid/02`), and a cell-by-cell parity check against v2 (exp_000).
- **FC3 (partly), EF1:** randomness is deliberate and reproducible: per-species seeds from a stable hash, with the caller's random state restored (`harness/resample.R:59-123`); reads are column-selective and cached (`harness/cache.R`).
- **EF4, EF5, EF6:** one harness runs every taxon from a spec, methods are looked up in a registry, species run in parallel (`workers`), and four plant taxa share one spec builder (`modules/_shared/plant_group.R`).

### Priority fixes

| # | Standard | Where | Problem | Fix | Effort (S/M/L) | Status |
|---|---|---|---|---|---|---|
| 1 | FC7 | `3_output/exp_001_xgboost/tables/prediction_summary.csv` rows 58-59; `3_output/exp_000_parity_v2/tables/parity_summary.csv` | exp_001's committed outputs show Coyote and Moose as `error, subscript out of bounds` (fixed in `1e796af`, not rerun); exp_000's parity tables are a trial (1-2 species per taxon, verdict "not gated (trial run)") | Refit exp_001 with prediction on; run exp_000 on its full species list so the parity verdict is gated; commit the new tables | L | Partly open: exp_000 rerun on 2026-12-11 (commit `fbc7cc0`, clean tree) reproduced, but on the same 14-species trial set, so parity is still not gated; exp_001 not yet refit |
| 2 | FC3, PS8 | repository root; `README.md`; `docs/getting_started.md:50` | No `renv.lock` or dependency list; the code uses about 20 packages (data.table, Matrix, arm, MuMIn, mgcv, xgboost, terra, sf, sciSpatialR, ggplot2, pROC, testthat, ...), and setup documents only "R 4.4 or later" | Add `renv` (`renv::init()`, commit `renv.lock`), or at least a package table with versions in the getting-started guide | S-M | Fixed in `3b38461`: `renv.lock` (R 4.5.0, 159 packages), install steps in `README.md` and `docs/getting_started.md` |
| 3 | FC2 | `1_code/harness/compare.R:151-154` | `compare_experiments()` inner-joins baseline and candidate, so a species that failed or was dropped in one experiment silently leaves the comparison | Before the merge, list species present in only one experiment and `warning()` with their names and count | S | Fixed (uncommitted): `warn_unmatched()` names species only one side holds; a second check names metrics only one side holds; 2 new tests |
| 4 | PS2 | `1_code/_setup/` | The renumbering to run order (and 30 reference updates) is uncommitted, so the committed tree and the README disagree with the working tree | Commit the renaming as one commit | S | Fixed in `364ac21` |
| 5 | IN3 | `harness/experiment.R` (`experiment_config`, 299 lines), `harness/spec.R` (`validate_spec`, 230), `harness/run_model.R` (`run_one_draw`, 184); `harness/predict_spatial.R` (2,253 lines); `_setup/01_harmonize_model_ready_v2.R` (2,505 lines) | 35 of 400 functions exceed 100 lines; two files exceed 2,000 lines | Split the longest functions into named steps; move `_setup/01`'s ten section-2 helpers to `_setup/utils/`; split `predict_spatial.R` by stage (jobs, draws, writing) | L | Open |
| 6 | PS9 | GitHub settings; `git tag` | Visibility not checked (`gh` not installed); no release tags; repo name `sdmMethodsDev` is camelCase where the policy asks for CamelCase | Confirm the repo is private during development; tag `v0.1.0` at the first stable release; consider the name at transfer or release | S | Open |
| 7 | IN5 | `README.md:40, 51, 117`; `docs/getting_started.md:73`; top-level `temp/` | Typos ("accross", "toxon", "coeefients", "VPN.0000"); `temp/` (two tracked design notes) is not in the README's structure tree | Fix the typos; move `temp/*.md` into `docs/` or list `temp/` in the tree | S | Fixed (uncommitted): typos corrected; `temp/*.md` moved to `docs/` with `git mv`, `temp/` removed |
| 8 | CF2, EF6 | `harness/data_load.R:51-56` (6 strings), `harness/experiment.R` (1); `_prediction_grid/02_qa_prediction_grid.R:502` vs `harness/run_record.R:81` | String literals spanning lines instead of `\n`; `md_table()` defined twice | Use `\n` escapes; source `run_record.R`'s `md_table()` in the QA script or move it to a shared helper | S | Fixed (uncommitted): 3 error messages use `\n` (`data_load.R` 2, `experiment.R` 1); the QA script sources `harness/run_record.R` for `md_table()`, which now escapes `\|` in cells |

### Fixes since review

| Standard | Change | Where | Verified |
|---|---|---|---|
| FC3, PS8 | Added `renv`: `renv.lock` pins R 4.5.0 and 159 packages (`sciSpatialR` at its GitHub commit; `hexbin` ignored so figures do not change); `.renvignore` keeps data, pipeline, output and frozen v2 folders out of the scan; parallel workers inherit the project library via `load_worker()`; `data.table` header versions updated to 1.18.0; install steps documented | `renv.lock`, `renv/`, `.Rprofile`, `.renvignore`, `harness/run_model.R`, `harness/predict_spatial.R`, `README.md`, `docs/getting_started.md` (commit `3b38461`) | Test suite passes inside the renv library; `renv::status()` consistent |
| PS2 | `_setup` renumbering to match run order committed | `1_code/_setup/` (commit `364ac21`) | Rerun of `_setup` gave byte-identical outputs (962 files) |
| FC2 | `compare_experiments()` warns, with names and counts, about species and about metrics that only one experiment holds, before the inner join drops them | `harness/compare.R` (§2.2 `warn_unmatched()` and the metric check in §3); `tests/testthat/test-results.R` | 2 new tests pass; exp_001 vs exp_000 raises neither warning |
| IN5 | Fixed typos ("accross", "toxon", "coeefients", "VPN.0000"); moved `temp/experiment_config_design.md` and `temp/experiment_config_inventory.md` to `docs/` and updated the link between them | `README.md:40, 51, 119`; `docs/getting_started.md:97`; `docs/` | n/a |
| CF2, EF6 | Error messages typed across lines now use `\n` escapes, printing the same text; the QA script's copy of `md_table()` was removed and it sources `harness/run_record.R` instead; the shared `md_table()` now escapes `\|` inside cells, which only the QA copy did | `harness/data_load.R` (`dataset_manifest()`, factor-level check), `harness/experiment.R` (`script_step()`), `harness/run_record.R` §2.2, `_prediction_grid/02_qa_prediction_grid.R` §1.2, §7.2 | Test suite passes; old and new `md_table()` give identical output on QA-style tables; QA script not rerun |

### Re-review: exp_000 rerun (2026-12-11)

exp_000 was rerun at commit `fbc7cc0` with no uncommitted code, on its unchanged `run.R` (the 14 species in `species.csv`, 100 draws, seed 20260909, prediction on). Read: `run_log.csv`, `report.md`, `run_record.md`, `parity_summary.csv`, `parity_terms.csv`, `prediction_summary.csv`, `prediction_parity_summary.csv` and `map_comparison_v2_summary.csv`, each compared with the 2026-11-20 run in git.

| Check | Result |
|---|---|
| Runs without errors (FC4) | 2,800 of 2,800 draws `ok`; all 84 prediction rows `ok`; every step wrote its outputs |
| Reproducible (FC3, FC6) | Bit-identical to the 2026-11-20 run: the report and run record differ only in timestamps, commit and one corrected script name, and `prediction_summary.csv` only in its `seconds` column. That run had 3 uncommitted files under `1_code/`; this one had none, so the refactors since then left results unchanged |
| Coefficient parity | Every reachable term is in band for every taxon, region and stage (24 of 24 rows, indicative verdict `pass`); birds and mammals match v2 exactly (median absolute difference 0) |
| Map parity | 8 of 11 compared species meet the target; YEWA (bird, 0.89 times v2's total) and both lichens are `not met (total)`, with *Cladonia chlorophaea* at 1.68 times v2's total and 10.3% of cells within 20% despite Pearson 0.983 |
| Gated (FC7) | No: still the trial set, `not gated (trial run)` |

Findings:

1. **Still a trial (FC7, priority fix #1).** `run.R` still reads `species.csv`; set `species = NULL` for the full run that gates parity.
2. **Two trial slots have no v2 reference.** `Bryum.All` (any stage) and `Trhypochthonius.tectorum` (north habitat) are not in ABMIexploreR, as the experiment README notes, so bryophyte parity rests on 1 species and mite north habitat on 1. The report's "What this run's comparison could not reach" says every taxon and region had a reference, which is true per taxon but hides the per-species gap. Not a code error; for the next trial, swap them for published species (the README names `Pylaisia.polyantha` for bryophytes) or have the report list species with no reference.
3. **Lichen map totals.** Both lichens miss the map total target, *C. chlorophaea* by 68%, although their coefficients pass. The map comparison is not gated, but this is the one result here that warrants a look before the full run (`docs/map_comparison.md`). Not investigated in this review.
4. **Stale step number, fixed.** The experiment README said "`08` back-transforms" and "`08` relabels"; both are done by `_setup/07_harmonize_abmiexplorer_results.R`. Corrected (uncommitted). This came from an earlier renumbering (`9ceec7f`), not the 2026-12-11 one.
5. **Minor, beyond the rubric:**
   - `run_record.md`'s `packages` lists only `data.table`, because it reads the main session's loaded packages and the models are fitted in worker sessions (`run_record.R:219-222`); `arm`, `MuMIn` and `xgboost` are never recorded. `renv.lock` at the recorded commit now covers this.
   - `run_record.md`'s `written_at` is UTC (`run_record.R:232`) and the report's `Generated` is local time, with neither labelled (17:18:16 and 10:18:16 for the same run).
   - `prediction_summary.csv` is committed with a `seconds` timing column, so every rerun shows a diff even when the maps are identical.

### Confidence

Moderate. The test suite was run and the run logs read, but no experiment or pipeline was executed in this review; about 31,000 of 52,000 lines were in scope, and much of that was assessed through the scanner, `lintr`, `styler` (dry run), parse data and sampled reading rather than line by line.

### Assumptions and limits

- **Purpose** inferred from `README.md`: an internal R&D framework that reruns each taxon's v2.0 model as configuration and compares methods against a v2 parity baseline. It does not produce release products, so release practice (PS9) is judged against "during development".
- **Documented departures not penalized:** code grouped by role (`harness/`, `methods/`, `modules/`, `experiments/`, `_setup/`) rather than by language; outputs under `3_output/<exp_id>/` rather than version folders; `0_data/test_dataset/` in place of `processed/`; verbatim v2 formulas over 70 characters in `harness/model_sets.R` (header lines 12-14); v2 transcriptions that keep v2's names and helpers (`experiments/exp_000_parity_v2/utils/v2_map_transcription.R`).
- **Line-length standard:** the repository's own `AGENTS.md` sets 70 characters, stricter than the rubric's example of 80; lines were counted against both.
- **Not checked:** repository visibility (`gh` not installed: please confirm); whether outputs are correct beyond the parity tables; the 49 frozen v2 scripts in `0_data/v2_scripts/` (reference only, never run).
- **Independence:** the reviewer also wrote, earlier in this session, the prediction-step fixes now in `1e796af` (`harness/predict_spatial.R`, `run_model.R`, `experiment.R`) and the uncommitted `_setup` renumbering. Those files were rated on the same evidence as the rest, but a second reviewer would be worth having for them.
- **Local clutter (beyond the rubric):** `2_pipeline/` holds stale folders (`exp_001_gbm`, `refactor_baseline`/`refactor_after`, `temp_bird`) and `0_data/` holds two dated copies of the test dataset; all are gitignored, so they affect only the local disk.

## Rubric

| ID | Section | Standard | Meets | Needs Improvement | Not Met | Comments |
|---|---|---|---|---|---|---|
| CF1 | Code Formatting | Styled according to a standard guide (e.g., tidyverse style guide) | X | | | Tidyverse style throughout; `lintr` (tidyverse defaults) finds no spacing, assignment or brace lints across 87 files. `styler` (dry run) would change 63 of 87 files, but only hanging-indent layout (e.g. 443 of 2,253 lines in `predict_spatial.R`), which the guide allows either way. |
| CF2 | | Consistent indentation, spacing, and line length (e.g., 80-character limit) | X | | | Two-space indentation, no tabs; 58 lines over the repository's 70-character limit in 2 files (57 in `harness/model_sets.R`, documented verbatim v2 formulas; 1 in `_setup/run.R`); 19 `lintr` hanging-indent lints, 8 in `predict_spatial.R`. |
| CF3 | | Variable and function names are concise, descriptive, and consistently named | X | | | `snake_case` throughout; 52 of 65 `object_name_linter` hits are in `v2_map_transcription.R`, which keeps v2's names on purpose (header lines 15-18); the other 10 are in `_prediction_grid/02_qa_prediction_grid.R`. |
| CF4 | | Code is free of commented-out, unused, or duplicate lines | X | | | All 34 `commented_code_linter` hits are header input lists or usage examples in templates (`experiments/_template/run.R:45-150`); `lintr` reports no unused local variables. |
| CF5 | | Functions and code blocks are ordered logically, with consistent structure across files | X | | | Every reviewed file: header, `# 1. Setup ----` with packages, numbered sections, `# End of script ----`; framework load order documented and enforced in `harness/harness.R:35-69`. |
| PS1 | Project Structure | File names follow a consistent naming convention (e.g., snake_case, camelCase, kebab-case) | X | | | `1_code/` is `snake_case` throughout; `test-*.R` follows the `testthat` convention; the scanner's mixed, kebab and space-containing names are all in the frozen `0_data/v2_scripts/` snapshots. |
| PS2 | | File names describe their purpose and use numeric prefixes (e.g., 01_clean_data.R) | X | | | Run-order scripts are prefixed (`_setup/00-08`, `_prediction_grid/01-03`, `exp_000_parity_v2/01-05`); library files sourced by `load_framework()` are unprefixed. The `_setup` renumbering to match run order was committed in `364ac21`. |
| PS3 | | Data is organized in a `0_data/` folder with clear subfolders such as `external/` and `processed/` | X | | | `0_data/` holds `external/`, `test_dataset/` (processed), `v2_results/` and `v2_scripts/`, described in the README tree and gitignored except `v2_scripts/`; runs read published, versioned copies (`harness/data_source.R:36-43`). |
| PS4 | | Code is stored in 1_code/, grouped by language if needed (e.g., r_scripts/, python_scripts/) | X | | | All project code is in `1_code/` (R only), grouped by role, as documented in the README; code outside it is the documented, never-run v2 reference snapshots in `0_data/v2_scripts/`. |
| PS5 | | Intermediate or temporary files (e.g., transformed data, intermediate rasters, logs, checkpoints) are stored in `2_pipeline/` | X | | | Result stores, saved models, predictions, caches and logs go to `2_pipeline/<exp_id>/` (`harness/predict_spatial.R` header; `exp_002_soilgrids/01_extract_soilgrids_covariates.R:11-17`). |
| PS6 | | Outputs are in 3_output/ and organized into subfolders (e.g., figures/, models/, tables/, maps/) | X | | | `3_output/<exp_id>/` with `tables/`, `figures/`, `maps/`, `run_record.md` (per-experiment rather than version folders, documented in the README); `3_output/exp_002_soilgrids/` is empty. |
| PS7 | | Manuscripts and reports are stored in 4_writing/ | | | | N/A: no manuscripts or reports yet; project documentation is a Quarto site in `docs/`, and exp_000's generated report sits with its outputs. |
| PS8 | | Includes a README.md that explains the project structure, setup steps, and dependencies | X | | | `README.md` gives the structure tree (now including `renv/` and `.renvignore`) and links to setup; `docs/getting_started.md` covers R 4.5, `renv::restore()` and data access. Updated: was Needs Improvement (no package list or lockfile). |
| PS9 | | Repository visibility follows ABMI policy (private during development, public when appropriate) | | | | Not assessed: `gh` is not installed; the remote is in the ABbiodiversity organization and the README marks it for internal use. No release tags; no committed credentials or site coordinates found. |
| FC1 | Functional Correctness | Inputs are validated for type, length, and missing values | X | | | Config and specs are checked before anything runs, collecting every problem (`experiment_config()`, `validate_spec()`, `check_prediction_config()`, `check_spatial_spec()`); loaders check files, columns and species (`data_load.R:81-97, 184-194, 230-240`). |
| FC2 | | Input edge cases (e.g., nulls, empty, extreme values) are handled appropriately | X | | | NULL, empty and single-region cases are handled (`split_stages()`, `combine_regions()`, `species_seed()`); `compare_experiments()` now warns with the species and metrics only one experiment holds before its inner join. Updated: was Needs Improvement (silent drop). |
| FC3 | | Environment and dependencies are reproducible and documented | X | | | Seeds are stable and per-species (`resample.R:35-123`); `renv.lock` pins R 4.5.0 and 159 packages, parallel workers use the project library, and `run_record.md` records package versions. Updated: was Needs Improvement (no lockfile). |
| FC4 | | Code runs without runtime errors | X | | | The `testthat` suite ran clean in this session; the `_setup` run log for 2026-12-11 shows every step `done`. exp_000 was rerun on 2026-12-11 at a clean commit: 2,800 of 2,800 draws and 84 of 84 prediction rows `ok` (run by the author, read here). exp_001 not rerun. |
| FC5 | | Logic is sound and does what's intended | X | | | Sections match their headers and docs; exp_000 reproduces v2's coefficients (climate stages in band, 100%). Six prediction-step defects found earlier this session were fixed in `1e796af`, with tests. |
| FC6 | | Outputs are validated against expected results | X | | | 15 `testthat` files; `tests/compare_stores.R`; `_setup/04` validation tally; `_prediction_grid/02` QA; exp_000's parity tables and map comparison against v2. |
| FC7 | | Outputs are logically correct given the inputs | | X | | exp_000 rerun on 2026-12-11 reproduced the earlier run exactly and every reachable term is in band, but it is still the 14-species trial ("not gated (trial run)"), with 2 trial species lacking a v2 reference; exp_001's `prediction_summary.csv` rows 58-59 still hold errors from pre-fix code. Run exp_000 on every species, refit exp_001, and commit the new tables. |
| FC8 | | Logging and error handling support debugging and provide informative messages | X | | | Per-draw status in `run_log.csv`; `tryCatch` turns failures into status rows with the message; `stop()` messages name the file, column or setting and the fix; the `_setup` runner logs timings. |
| EF1 | Efficiency | Avoids redundant computations | X | | | Cached reads (`harness/cache.R`); province stages fitted once per draw (`run_model.R`, `province_fits`); prediction reruns from stores without refitting. One documented double read in `_setup/01` (header TODO). |
| EF2 | | Uses appropriate data structures for the task (e.g., data frames, lists, matrices, rasters) | X | | | `data.table` for tables; sparse `CsparseMatrix` land cover for cell mixing (`predict_spatial.R`, `prediction_context()`); `terra` rasters for map output. |
| EF3 | | The code can scale with larger datasets without significant performance issues | X | | | Column-selective reads of the 218 MB covariate table (`data_load.R:20-26`); prediction in `chunk_cells` chunks; saved models slimmed to the predictor. |
| EF4 | | Uses parallel processing when appropriate | X | | | Species fit in parallel (`workers`, `run_model.R`); prediction jobs run in parallel; workers reload the framework from `sdm.project_root` (`harness.R:166-167`). |
| EF5 | | Uses batch processing when appropriate | X | | | Species queues and `spatial_jobs()` iterate over species and taxa; one spec per taxon, not one script per species. |
| EF6 | | Reuses existing code or functions instead of duplicating code | X | | | Method registry and a shared plant spec builder; v2 helpers repeated in `v2_map_transcription.R` are deliberate transcriptions. The `md_table()` duplicate noted at review was removed: the QA script now sources `harness/run_record.R`. |
| IN1 | Intelligibility | Code has a commented header with the following components: Title, Author, Date, Inputs, Outputs, and Notes | X | | | All reviewed files have the full header (title, author, created, inputs, outputs, notes); functions carry roxygen with `@param`, `@return` and `@example`. |
| IN2 | | Code is easy to read and understand | X | | | Descriptive names, `Step n:` comments inside functions, median function length 25 lines across 400 functions. |
| IN3 | | Code is modular, with each part serving a clear, single purpose | | X | | 35 of 400 functions exceed 100 lines (`experiment_config` 299, `validate_spec` 230, `run_one_draw` 184); `_setup/01` is 2,505 lines and `predict_spatial.R` 2,253. Split the longest functions and files by stage. |
| IN4 | | Includes comments that explain why, not just what | X | | | Comments give reasons, e.g. why seeds are per species (`resample.R:43-48`), why missing season keys become empty strings (`compare.R:112-113`), why a draw mismatch warns (`compare.R:181-182`). |
| IN5 | | Documentation (README, headers, inline comments) is complete and helpful | X | | | Root and 13 folder READMEs, a Quarto docs site, design docs per feature. The typos and the undocumented `temp/` folder noted at review have been fixed (design notes moved to `docs/`). |
| IN6 | | Code is located in the appropriate file, folder, or package | X | | | Shared functions in `harness/`, `methods/` and `modules/`; experiment code in its own folder; tests in `tests/`. `_setup/01` defines ten helpers inline, acceptable for a standalone build script. |
| IN7 | | The overall flow of the code is logical and easy to follow, with descriptive, numbered section headers that guide the reader | X | | | Numbered `----` sections in every reviewed non-test file (e.g. 60 in `_setup/01`, 55 in `predict_spatial.R`), each with a purpose comment; runners call steps in documented order. |
