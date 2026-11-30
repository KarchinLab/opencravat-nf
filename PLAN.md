# PLAN — remaining work

_Repo: `KarchinLab/opencravat-nf` · Branch: `cv/OC-831` · Written 2026-11-30._

This file lists what is **still open** after a documentation/version cleanup, and explains each item in plain terms. If a term is unfamiliar, see the **Glossary** at the bottom.

---

## Where we are

The pipeline is functional: the full test suite passes (**49/49**) and `nf-core pipelines lint` reports **0 failures / 3 warnings**. The three warnings and the other loose ends below are what remains.

Recently completed (for context):

- Removed leftover nf-core template markers and typos from the docs, config and module metadata.
- Added a workflow ("metro map") figure and wired it into the README (see issue 6 for how to regenerate it).
- Created `CITATION.cff` (valid according to the CFF 1.2.0 schema).
- Renamed the pipeline to `KarchinLab/opencravat-nf` everywhere it is derived from `manifest.name`.
- Migrated the parameter-validation plugin from `nf-schema@2.5.1` to `nf-schema@3.1.0`, and re-installed the three nf-core helper subworkflows (`utils_nextflow_pipeline`, `utils_nfcore_pipeline`, `utils_nfschema_plugin`) at the versions that require 3.x. The 3.x migration also required dropping the positional `workflow` argument from the `paramsSummaryMap(...)` call in `subworkflows/local/utils_nfcore_opencravat_pipeline/main.nf`.

---

## Remaining issues

### 1. The "download" CI job fails installing Apptainer — **infra, decided**

**What this is.** The GitHub Actions workflow "Test successful pipeline download" installs Apptainer (a container runtime, used to test the `-profile singularity` path) and then downloads and runs the pipeline with it.

**What is happening.** That job now fails at its **Setup Apptainer** step with:

```
This package is uninstallable
Dependency is not satisfiable: libfuse3-3 (>= 3.2.3)
```

**Why.** GitHub's `ubuntu-latest` runner has rolled forward to **Ubuntu 26.04**, and the pinned Apptainer version (**1.3.4**) ships a Debian package that depends on `libfuse3-3`, which that image does not satisfy. This is unrelated to the pipeline's code — every earlier run of this job passed (most recently before the runner image changed), and the current nf-core template still pins the same Apptainer version.

**Decision.** Leave the workflow file unchanged (it is template-managed; editing it diverges from the nf-core template). This is expected to be resolved by an upstream nf-core template/workflow refresh. The pipeline's own test job (`Run nf-test`) passes.

**If it must be fixed locally before then**, the least-invasive option is to pin that job's runner in `.github/workflows/download_pipeline.yml` (`runs-on: ubuntu-latest` → `runs-on: ubuntu-24.04`). That file is **not** checked by the linter's "files unchanged" rules, so the pin would not cause a lint failure — but it would still diverge from the template.

---

### 2. `manifest.diagram` prints a warning on Nextflow older than 26.10.0 — **low**

**What this is.** To make the README figure show up in `nextflow run` logs/UI and satisfy the nf-core linter, `nextflow.config` sets:

```groovy
manifest {
    diagram = 'docs/images/metro_map.svg'
}
```

**The catch.** The `manifest.diagram` field was only added to Nextflow in version **26.10.0**. On older Nextflow (including the **26.04.4** the CI currently uses) the line is harmless but Nextflow prints:

```
WARN: Unrecognized config option 'manifest.diagram'
```

**Current state.** Left in place, because nf-core's own guidance recommends setting it, and the pipeline still runs normally.

**Options.** Keep it (accept the warning until CI moves to Nextflow ≥ 26.10.0), or remove the `diagram` line if a clean log matters more than the linter recommendation.

**Recommendation:** keep it; revisit when CI's Nextflow version is bumped.

---

### 3. nf-core naming-convention warning for the hyphen — **low, expected**

**What this is.** nf-core's linter prefers pipeline names with only lowercase letters and digits. The pipeline is named `KarchinLab/opencravat-nf`, and the `-` (hyphen) triggers a warning:

```
pipeline_name_conventions: Naming does not adhere to nf-core conventions: Contains non alphanumeric characters
```

This is a **warning, never a failure**, and it cannot be switched off in the lint config.

**Current state.** The name `opencravat-nf` matches the actual GitHub repository and README, which was the goal of the rename, so the warning is the expected cost.

**Options.** Accept it, or rename the pipeline back to `opencravat` (no `-nf`) — which would then disagree with the repository name and require re-touching the files listed in issue 5.

**Recommendation:** accept it. The warning is cosmetic.

---

### 4. Zenodo DOI and the README citation placeholder — **blocked on release**

**What this is.** The README still contains a placeholder DOI — `10.5281/zenodo.XXXXXXX` — in the badge line and in a commented-out "please cite this pipeline" block. These are intentionally unfilled until the pipeline gets a real Zenodo release DOI, which is assigned when a release is archived.

**Current state.** Deferred (by you), to be filled at release time. This accounts for two of the current lint warnings (the README Zenodo placeholder and the pipeline-citation placeholder).

**Action when releasing.** Create the Zenodo deposit, then replace the `XXXXXXX` DOI in the README badge, the README citation block, `CITATION.cff` (no DOI field there yet), and `nextflow.config`'s `manifest.doi` (currently empty). Also update `CITATION.cff`'s `version`/`date-released` (currently `1.0.0dev` / `2026-11-29`).

---

### 5. Files that must change together whenever the pipeline name changes — **reference / caution**

**What this is.** `manifest.name` in `nextflow.config` is not just cosmetic — nf-core's tooling and the test suite derive other things from it. When the name was changed to `KarchinLab/opencravat-nf`, all of the following had to change with it, and would have to again if the name ever changes:

- `nextflow_schema.json` and `assets/schema_input.json` — the `$id` and `title` fields.
- `assets/email_template.html`, `assets/email_template.txt`, `.github/ISSUE_TEMPLATE/feature_request.yml`, `.github/ISSUE_TEMPLATE/bug_report.yml`.
- Every `tests/*.nf.test.snap` file — these store the pipeline name inside the `versions.yml` they compare against; a name change makes them mismatch and fail.
- `modules.json`, `ro-crate-metadata.json`.
- `.nf-core.yml` — the logo filenames (e.g. `assets/nf-core-opencravat-nf_logo_light.png`) inside the lint `files_exist`/`files_unchanged` lists.
- Assorted comments/headers in `main.nf`, `conf/*.config`, docs.

**Why it matters.** Forgetting any of these produces confusing lint failures or test-snapshot mismatches rather than a clear error.

---

### 6. The workflow figure must be regenerated when the workflow changes — **housekeeping**

**What this is.** `docs/images/metro_map.svg` is a rendered image. Its editable source is `assets/metro_map.mmd`. If the pipeline's steps change, the SVG must be re-rendered from the source (the linter does not check that they are in sync).

**How to regenerate** (requires Python ≥ 3.11; `uv` handles that automatically):

```bash
uvx nf-metro render assets/metro_map.mmd -o docs/images/metro_map.svg
```

Other useful commands: `uvx nf-metro validate assets/metro_map.mmd` (check the source), `uvx nf-metro info assets/metro_map.mmd` (list lines/stations).

**Related:** `ro-crate-metadata.json` embeds a copy of the README. If the README changes, that file can drift out of sync; it is normally refreshed by nf-core tooling (`nf-core pipelines lint` reports a `rocrate_readme_sync` check for this).

---

### 7. `included_configs` lint-config warning — **benign, for awareness**

**What this is.** Running `nf-core pipelines lint` prints:

```
WARNING  Found unrecognised test name 'included_configs' in pipeline lint config
```

This is **not** one of the counted warnings and does not affect anything. It happens because `.nf-core.yml` sets `lint: included_configs: false`, but nf-core only registers that check when lint is run in **release mode**; outside release mode the tool doesn't recognise the name. The setting is valid and intentionally disables a release-time check the pipeline opts out of.

**Action.** None needed.

---

### 8. Local development: Nextflow version — **environment note**

**What this is.** `nextflow.config` declares `nextflowVersion = '!>=26.04.4'`, meaning the pipeline refuses to run on older Nextflow. A machine with an older Nextflow (e.g. the 25.10.4 found here) gets:

```
Nextflow version 25.10.4 does not match workflow required version: >=26.04.4
```

and every test fails. The CI pins 26.04.4.

**How to run tests locally against the required version** (without changing the installed Nextflow):

```bash
export NXF_VER=26.04.4
nf-test test --profile docker
```

`NXF_VER` makes the Nextflow launcher fetch and use that exact version.

---

## Glossary

- **nf-core pipeline template** — the standard project skeleton nf-core generates pipelines from. This repo is on template **4.1.0**.
- **nft / nf-test** — the test framework used here (`nf-test test`). Tests are defined in `*.nf.test` files; their expected outputs are stored in `*.nf.test.snap` ("snapshots").
- **snapshot** — a saved expected result. If the actual result differs, the test fails until the snapshot is updated. The version snapshots contain the pipeline name, which is why a rename touched them.
- **lint / linter** — `nf-core pipelines lint`: a static check of the project against nf-core conventions. It reports _failures_ (must fix) and _warnings_ (advisory). Configured via `.nf-core.yml`.
- **plugin (`nf-schema`)** — a Nextflow extension that validates parameters and parses the samplesheet. The version is pinned in `nextflow.config` (`plugins { id 'nf-schema@3.1.0' }`). Its function signatures differ between major versions (2.x vs 3.x).
- **subworkflow** — a reusable group of pipeline steps. The `subworkflows/nf-core/*` ones are vendored from nf-core and carry a version the linter tracks.
- **manifest** — the metadata block in `nextflow.config` (name, version, home page, DOI, diagram). nf-core tooling reads `manifest.name` and derives other values from it.
- **metro map** — the styled workflow diagram nf-core READMEs use, generated here by the `nf-metro` tool from `assets/metro_map.mmd`.
- **`NXF_VER`** — an environment variable that tells the Nextflow launcher which Nextflow version to use for a run.

---

## Quick reference — commands

```bash
# Lint the project (expect 0 failures, ~3 warnings)
nf-core pipelines lint

# Run the full default test suite at the version CI uses
export NXF_VER=26.04.4
nf-test test --profile docker

# Regenerate the workflow figure after changing assets/metro_map.mmd
uvx nf-metro render assets/metro_map.mmd -o docs/images/metro_map.svg
```
