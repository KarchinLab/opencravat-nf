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

### `Dependencies`

- Updated nf-core template from 3.5.2 to 4.0.2

### `Deprecated`
