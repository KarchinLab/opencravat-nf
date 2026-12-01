# KarchinLab/opencravat-nf: Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/)
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## v1.0.0dev - [2026-11-30]

### `Added`

- Pipeline DOI [10.5281/zenodo.24677674](https://doi.org/10.5281/zenodo.24677674), now cited in `README.md`, `CITATION.cff` and the `nextflow.config` manifest

### `Changed`

- Bumped the pipeline version from `0.9.0` to `1.0.0dev`

## v0.9.0 - [2026-11-30]

Initial release of KarchinLab/opencravat-nf, created with the [nf-core](https://nf-co.re/) template.

### `Added`

- Annotate human genome variants (hg38 / hg19 / hg18) with any set of OpenCRAVAT annotators, from VCF, CRAVAT, HGVS, or ClinGen input
- `--input_format sarek` / `raredisease` / `oncoanalyser` / `exomiser` — read [nf-core/sarek](https://nf-co.re/sarek), [nf-core/raredisease](https://nf-co.re/raredisease), [nf-core/oncoanalyser](https://nf-co.re/oncoanalyser) or [Exomiser](https://exomiser.readthedocs.io) output directly as `--input`
- `--annotator_lock_file` — install the exact OpenCRAVAT module versions listed in an `oc module freeze` JSON file, and run exactly those annotators
- `--modules_dir` / `--save_modules_dir` — reuse an existing OpenCRAVAT modules directory across runs, or save the assembled one for later
- `--batch_size` / `--merge` / `--outname` — annotate inputs in a single batch or several in parallel, then merge the results into one output or keep them separate
- `--reports` — generate `vcf`, `tsv`, `excel` or `sigprofiler` reports; `--report_filter` restricts the reported variants
- `--vcfanno` — fast VCF-only annotation mode, writing annotated VCF directly and skipping the SQLite intermediate
- Output is an OpenCRAVAT SQLite database (viewable with `oc gui` or the OpenCRAVAT Server), with optional reports
