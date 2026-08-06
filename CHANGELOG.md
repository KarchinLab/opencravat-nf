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

### `Fixed`

- Reconstructed the `tests/data/raredisease_out` and `tests/data/oncoanalyser_out` test fixtures, which were never committed due to an overly broad `data/` gitignore pattern (now narrowed to `/data/` so test fixtures under `tests/data` and `modules/.../tests/data` can be tracked)
- Replaced fragile full-outdir `snapshot(getAllFilesFromDir(...))` assertions in the default, vcfanno, raredisease, and oncoanalyser stub tests with targeted file-existence checks; the relative paths were resolved against the project root by nf-test's snapshot serializer, leaking `modules/local/opencravat/**` md5s into snapshots and breaking on any edit to that tree
- Fixed a fixture/staging name collision where an input directory named `oc-modules` shadowed the `OPENCRAVAT_SETUP` output path of the same name, causing the stub block to write through a symlink and mutate the source fixture (renamed to `tests/data/modules`)
- Lowered the nf-test `resourceLimits` in `conf/test.config` and `tests/nextflow.config` from 4 CPUs / 15 GB to 2 CPUs / 6 GB, so tasks fit a standard GitHub-hosted runner (2 CPUs / 8 GB). Nextflow rejects a task whose requirement exceeds the host before executing it, so `OPENCRAVAT_VCFANNO` (`process_medium`, 36 GB capped to 15 GB) failed CI against 7.8 GB of available memory even in stub mode ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))
- Restricted `workflow_dispatch` full-test runs to the `docker` profile and added a 90 minute job timeout; the profile matrix previously fell through to `docker, singularity, conda` for any non-PR event ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))

### `Changed`

- Split the nf-test suite into a default set (`*.nf.test`) that runs on every PR and an opt-in integration set (`*.full.nf.test`) gated behind `NFT_FULL_TESTS=true`. The three tests that really invoke OpenCRAVAT were moved to the latter: their `setup` blocks run `oc module install-base`, which downloads ~980 MB from `store.opencravat.org` and unpacks to ~1.8 GB per setup. The full tests can be run on demand from the Actions tab via the `full_tests` input on the **Run nf-test** workflow ([#OC-751](https://github.com/KarchinLab/opencravat-nf/issues/OC-751))

### `Dependencies`

- Updated nf-core template from 3.5.2 to 4.0.2

### `Deprecated`
