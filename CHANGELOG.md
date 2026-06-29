# KarchinLab/opencravat: Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/)
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## v1.0.0dev - [date]

Initial release of KarchinLab/opencravat, created with the [nf-core](https://nf-co.re/) template.

### `Added`

- `--input_format sarek` — accept `variantcalled.csv` produced by nf-core/sarek directly as `--input`, resolving relative VCF paths correctly regardless of sarek's `--outdir` shape ([#OC-781](https://github.com/KarchinLab/opencravat-nf/issues/OC-781))
- `--input_format raredisease` — accept a nf-core/raredisease output directory as `--input`; case-level SNV VCFs are discovered automatically at `call_snv/genome/*_snv.vcf.gz` ([#OC-798](https://github.com/KarchinLab/opencravat-nf/issues/OC-798))
- `--input_format oncoanalyser` — accept a nf-core/oncoanalyser output directory as `--input`; somatic SNV/indel VCFs are discovered automatically at `*/purple/*.purple.somatic.vcf.gz` ([#OC-798](https://github.com/KarchinLab/opencravat-nf/issues/OC-798))
- Report outputs (`*.variant.tsv`, `*.vcf`, `*.xlsx`) are now declared as process outputs and published to `results/opencravat/` when `--reports` is specified

### `Fixed`

### `Dependencies`

- Updated nf-core template from 3.5.2 to 4.0.2

### `Deprecated`
