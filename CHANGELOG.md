# KarchinLab/opencravat: Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/)
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## v1.0.0dev - [date]

Initial release of KarchinLab/opencravat, created with the [nf-core](https://nf-co.re/) template.

### `Added`

- `--input_format sarek` — accept `variantcalled.csv` produced by nf-core/sarek directly as `--input`, resolving relative VCF paths correctly regardless of sarek's `--outdir` shape ([#OC-781](https://github.com/KarchinLab/opencravat-nf/issues/OC-781))
- `--input_format raredisease` — accept a nf-core/raredisease output directory as `--input`; case-level SNV VCFs are discovered automatically at `call_snv/genome/*_snv.vcf.gz` ([#OC-798](https://github.com/KarchinLab/opencravat-nf/issues/OC-798))
- `--input_format oncoanalyser` — accept a nf-core/oncoanalyser output directory as `--input`; somatic SNV/indel VCFs are discovered automatically at `*/purple/*.purple.somatic.vcf.gz` ([#OC-798](https://github.com/KarchinLab/opencravat-nf/issues/OC-798))
- `--modules_dir` — reuse an existing OpenCRAVAT modules directory across runs; when no new annotators are requested `OPENCRAVAT_SETUP` is skipped entirely, otherwise the directory is seeded (via `cp -rL`) before installing additional annotators on top of it ([#OC-761](https://github.com/KarchinLab/opencravat-nf/issues/OC-761))
- `--save_modules_dir` — save the assembled modules directory to `<outdir>/modules/` for future reuse with `--modules_dir` ([#OC-761](https://github.com/KarchinLab/opencravat-nf/issues/OC-761))
- Report outputs (`*.variant.tsv`, `*.vcf`, `*.xlsx`) are now declared as process outputs and published to `results/opencravat/` when `--reports` is specified
- `--splitruns` — controls whether input rows are merged into a single `oc run` invocation (default, `false`) or annotated separately as one invocation per row (`true`, the pipeline's previous default behavior). Applies uniformly across all `--input_format` modes (plain samplesheet, sarek, raredisease, oncoanalyser); has no effect in `--vcfanno` mode, which always processes files independently ([#OC-757](https://github.com/KarchinLab/opencravat-nf/issues/OC-757))
- `--outname` — output basename used for the merged annotation run when `--splitruns` is false. If unset, a single merged input keeps its own id; merging multiple inputs defaults to `combined` ([#OC-757](https://github.com/KarchinLab/opencravat-nf/issues/OC-757))
- `.pre-commit-config.yaml`: `check-added-large-files`, `check-merge-conflict`, and `seqeralabs/nf-lint-pre-commit` (lints `.nf`/`nextflow.config` files) hooks, plus a local `block-pipeline-outdir` hook (`.hooks/block_pipeline_outdir.sh`) that blocks commits containing output from local pipeline test runs ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))
- `.github/workflows/pr-comment.yml` — single privileged, `workflow_run`-triggered PR comment poster. Other workflows now run with a read-only token and upload a `pr-comment` artifact instead of posting comments directly, so untrusted PR code never runs alongside write-scoped credentials ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))
- `.github/workflows/clean-up.yml`, `download_pipeline.yml`, `fix_linting.yml` — optional nf-core template workflows (stale issue/PR closer, `nf-core pipelines download` smoke test, and comment-triggered auto-fix-lint) ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))
- `process_low_memory` label in `conf/base.config` (`1.GB * task.attempt`), matching the current nf-core standard label set ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))

### `Changed`

- **Breaking:** default behavior changed from "one `oc run` invocation per input row" to "merge all input rows into a single `oc run` invocation." When merging, all rows must resolve to the same genome assembly (`genome` column, or `--genome` if unset); the pipeline now validates this and fails with a clear error if rows disagree. Pass `--splitruns true` to restore the previous per-row behavior ([#OC-757](https://github.com/KarchinLab/opencravat-nf/issues/OC-757))
- Split the nf-test suite into a default set (`*.nf.test`) that runs on every PR and an opt-in integration set (`*.full.nf.test`) gated behind `NFT_FULL_TESTS=true`. The three tests that really invoke OpenCRAVAT were moved to the latter: their `setup` blocks run `oc module install-base`, which downloads ~980 MB from `store.opencravat.org` and unpacks to ~1.8 GB per setup. The full tests can be run on demand from the Actions tab via the `full_tests` input on the **Run nf-test** workflow ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))
- `conf/base.config`: widened the retriable exit-code range from `104 + 175` to `104 + (175..177)`, matching the current template default ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))
- `nf-test.config`: added `assets/schema_input.json`, `bin/*`, and `nextflow_schema.json` to `triggers` so changes to those files run the full nf-test suite; aligned the config DSL style with the current template ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))

### `Fixed`

- Reconstructed the `tests/data/raredisease_out` and `tests/data/oncoanalyser_out` test fixtures, which were never committed due to an overly broad `data/` gitignore pattern (now narrowed to `/data/` so test fixtures under `tests/data` and `modules/.../tests/data` can be tracked)
- Replaced fragile full-outdir `snapshot(getAllFilesFromDir(...))` assertions in the default, vcfanno, raredisease, and oncoanalyser stub tests with targeted file-existence checks; the relative paths were resolved against the project root by nf-test's snapshot serializer, leaking `modules/local/opencravat/**` md5s into snapshots and breaking on any edit to that tree
- Fixed a fixture/staging name collision where an input directory named `oc-modules` shadowed the `OPENCRAVAT_SETUP` output path of the same name, causing the stub block to write through a symlink and mutate the source fixture (renamed to `tests/data/modules`)
- Lowered the nf-test `resourceLimits` in `conf/test.config` and `tests/nextflow.config` from 4 CPUs / 15 GB to 2 CPUs / 6 GB, so tasks fit a standard GitHub-hosted runner (2 CPUs / 8 GB). Nextflow rejects a task whose requirement exceeds the host before executing it, so `OPENCRAVAT_VCFANNO` (`process_medium`, 36 GB capped to 15 GB) failed CI against 7.8 GB of available memory even in stub mode ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))
- Restricted `workflow_dispatch` full-test runs to the `docker` profile and added a 90 minute job timeout; the profile matrix previously fell through to `docker, singularity, conda` for any non-PR event ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))
- Fixed the `singularity` CI profile, which failed every test with `Missing Singularity library directory`. `NXF_SINGULARITY_LIBRARYDIR` is treated by Nextflow as a pre-populated image library and must exist, but nothing created it; the workflow now creates the container and environment cache directories up front ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))
- Removed Anaconda's channels from CI: `setup-miniconda` installed Miniconda, whose defaults are `repo.anaconda.com/pkgs/{main,r}`, so bootstrapping it made CI accept the Anaconda Terms of Service. It now installs Miniforge with an explicit `conda-forge,bioconda` channel list and `conda-remove-defaults` ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))
- Added the missing `conda.channels = ['conda-forge', 'bioconda']` to the `mamba` profile, which otherwise fell back to whatever channels the host `.condarc` supplied; the `conda` profile already set it
- Set `NXF_CONDA_CACHEDIR` so the `conda` CI profile reuses one environment instead of building a full open-cravat environment per nf-test work directory; 15 separate builds exhausted the runner's disk (`[Errno 28] No space left on device`) ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))
- Updated the actions in `.github/workflows/nf-test.yml` off the deprecated Node 20 runtime and pinned them to full SHAs, matching the other workflows: `actions/checkout` v4 to v6, `nf-core/setup-nextflow` v2 to v3, `nf-core/setup-nf-test` v1 to v2.1.0 (which also drops the internal `actions/setup-java` step), and `conda-incubator/setup-miniconda` v3 to v4.0.1. `eWaterCycle/setup-apptainer` remains on Node 20; the action is unmaintained and its newest tag is older than `main` ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))
- Fixed `nf-core pipelines lint` crashing outright under nf-core/tools 4.1.0: a stale `~/.nextflow/nf-core` config cache, left over from before the tool upgrade, held config data in the pre-4.1.0 flat-key format, which the upgraded tool misread as an empty `manifest.name` and crashed on (`IndexError` in the `files_exist` check). This was local machine state, not a repo issue, but clearing it surfaced two real gaps: a missing `.github/workflows/pr-comment.yml` and a stale `.github/workflows/linting.yml` ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))
- Removed `.github/workflows/linting_comment.yml`; it duplicated the new `pr-comment.yml`'s job with a different sticky-comment identifier, which would have posted two separate lint-result comments on every PR ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))
- Removed the stale, unmaintained `.github/CONTRIBUTING.md` (still referenced the old `KarchinLab/opencravat` name and out-of-date test commands); `docs/CONTRIBUTING.md` is the canonical, up-to-date copy ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))
- Adapted the new `.github/workflows/fix_linting.yml`'s repo guard, which checks the pipeline's logical name (`KarchinLab/opencravat`) rather than the actual GitHub repo (`KarchinLab/opencravat-nf`) in the upstream template, and swapped the nf-core-org-only `secrets.nf_core_bot_auth_token` for `secrets.GITHUB_TOKEN` — the same fix already applied to `template-version-comment.yml` ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))
- Updated `subworkflows/nf-core/utils_nextflow_pipeline`, which had drifted one commit behind, and restored a missing `utils_nfcore_pipeline` test fixture pair (`main.workflow.nf.test`/`.snap`) ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))
- Removed a duplicate `.github/CONTRIBUTING.md` entry from `.nf-core.yml`'s `files_unchanged` ignore list (and the file itself, see above)

### `Dependencies`

- Updated nf-core template from 3.5.2 to 4.0.2
- Updated nf-core template from 4.0.2 to 4.1.0 ([#OC-823](https://github.com/KarchinLab/opencravat-nf/issues/OC-823))

### `Deprecated`
