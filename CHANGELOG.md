# KarchinLab/opencravat: Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/)
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## v1.0.0dev - [date]

Initial release of KarchinLab/opencravat, created with the [nf-core](https://nf-co.re/) template.

### `Added`

- `--input_format sarek` — accept `variantcalled.csv` produced by nf-core/sarek directly as `--input`, resolving relative VCF paths correctly regardless of sarek's `--outdir` shape ([#OC-781](https://github.com/KarchinLab/opencravat-nf/issues/OC-781))
- `--input_format raredisease` — accept a nf-core/raredisease output directory as `--input`; case-level SNV VCFs are discovered automatically at `call_snv/genome/*_snv.vcf.gz` ([#OC-798](https://github.com/KarchinLab/opencravat-nf/issues/OC-798))
- `--input_format oncoanalyser` — accept a nf-core/oncoanalyser output directory as `--input`; somatic SNV/indel VCFs are discovered automatically at `*/purple/*.purple.somatic.vcf.gz` ([#OC-798](https://github.com/KarchinLab/opencravat-nf/issues/OC-798))
- `--modules_dir` — reuse an existing OpenCRAVAT modules directory across runs; when no new annotators are requested `OPENCRAVAT_SETUP` is skipped entirely, otherwise the directory is seeded before installing additional annotators on top of it ([#OC-761](https://github.com/KarchinLab/opencravat-nf/issues/OC-761))
- `--save_modules_dir` — save the assembled modules directory to `<outdir>/modules/` for future reuse with `--modules_dir` ([#OC-761](https://github.com/KarchinLab/opencravat-nf/issues/OC-761))
- Report outputs (`*.variant.tsv`, `*.vcf`, `*.xlsx`) are now declared as process outputs and published to `results/opencravat/` when `--reports` is specified
- `--splitruns` — controls whether input rows are merged into a single `oc run` invocation (default, `false`) or annotated separately as one invocation per row (`true`, the pipeline's previous default behavior). Applies uniformly across all `--input_format` modes (plain samplesheet, sarek, raredisease, oncoanalyser); has no effect in `--vcfanno` mode, which always processes files independently ([#OC-757](https://github.com/KarchinLab/opencravat-nf/issues/OC-757))
- `--outname` — output basename used for the merged annotation run when `--splitruns` is false. If unset, a single merged input keeps its own id; merging multiple inputs defaults to `combined` ([#OC-757](https://github.com/KarchinLab/opencravat-nf/issues/OC-757))
- `--report_filter` — path to an OpenCRAVAT filter JSON file, applied when generating reports (`oc run -f`); requires `--reports` and is not supported with `--vcfanno`. Ships with a worked example at `assets/report_filters/spliceai_or_coding.json` (coding-change or high-impact-SpliceAI variants), documented in `docs/usage.md` ([#OC-816](https://github.com/KarchinLab/opencravat-nf/issues/OC-816))

### `Changed`

- **Breaking:** default behavior changed from "one `oc run` invocation per input row" to "merge all input rows into a single `oc run` invocation." When merging, all rows must resolve to the same genome assembly (`genome` column, or `--genome` if unset); the pipeline now validates this and fails with a clear error if rows disagree. Pass `--splitruns true` to restore the previous per-row behavior ([#OC-757](https://github.com/KarchinLab/opencravat-nf/issues/OC-757))
- Split the nf-test suite into a default set (`*.nf.test`) that runs on every PR and an opt-in integration set (`*.full.nf.test`) gated behind `NFT_FULL_TESTS=true`. The three tests that really invoke OpenCRAVAT were moved to the latter: their `setup` blocks run `oc module install-base`, which downloads ~980 MB from `store.opencravat.org` and unpacks to ~1.8 GB per setup. The full tests can be run on demand from the Actions tab via the `full_tests` input on the **Run nf-test** workflow ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))

### `Fixed`

- Fixed `OPENCRAVAT_SETUP`'s seed step self-colliding whenever `--modules_dir` pointed at a directory named `oc-modules` — exactly what `--save_modules_dir` produces — since the staged input and the seed copy's own output shared that name, sending `cp -rL` into infinite self-recursion (`File name too long`) and corrupting the source directory. The input is now staged under a distinct name so this can't recur, and the seed step itself was switched from a full byte copy to a per-file symlink farm, so reusing a large modules directory is cheap and never mutates the original ([#OC-821](https://github.com/KarchinLab/opencravat-nf/issues/OC-821))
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

### `Dependencies`

- Updated nf-core template from 3.5.2 to 4.0.2

### `Deprecated`
