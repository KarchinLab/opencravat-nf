# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is `KarchinLab/opencravat-nf`, a Nextflow DSL2 bioinformatics pipeline for annotating human genome variants using [OpenCRAVAT](https://opencravat.org/). Built on the nf-core template (v3.5.2). The pipeline is versioned as v1.0.0dev, but OpenCRAVAT annotation is already implemented: `workflows/opencravat.nf` installs the required OC modules (`OPENCRAVAT_SETUP`, i.e. `oc module install-base` / `oc module install`) and runs annotation via either `OPENCRAVAT` (`oc run`, default — emits SQLite + optional TSV/VCF/Excel reports) or `OPENCRAVAT_VCFANNO` (`oc vcfanno`, fast VCF-only mode via `--vcfanno`).

## Commands

### Running the pipeline

```bash
nextflow run KarchinLab/opencravat-nf \
  -profile docker \
  --input samplesheet.csv \
  --annotators go,mutpred2 \
  --outdir ./results
```

With a local checkout:

```bash
nextflow run main.nf -profile docker --input samplesheet.csv --outdir ./results
```

### Running tests

```bash
# Run all tests
nf-test test

# Run single test file
nf-test test tests/default.nf.test

# Run with specific profile
nf-test test --profile docker

# Include the *.full.nf.test integration tests. These are skipped by default:
# each setup downloads ~1 GB of OpenCRAVAT base modules (~1.8 GB unpacked).
# The variable is required even when naming a .full.nf.test file explicitly.
NFT_FULL_TESTS=true nf-test test --profile docker
```

The test profile (`-profile test`) provides all required parameters automatically — no additional params needed.

### Linting

```bash
# Format with pre-commit hooks (Prettier, trailing whitespace, EOF fixer)
pre-commit run --all-files

# nf-core pipeline linting
nf-core pipelines lint
```

### Resume a failed run

```bash
nextflow run ... -resume
```

## Architecture

### Entry point and workflow hierarchy

```
main.nf
├── PIPELINE_INITIALISATION  (subworkflows/local/utils_nfcore_opencravat_pipeline/main.nf)
│   ├── Validates params against nextflow_schema.json
│   ├── Parses samplesheet via assets/schema_input.json
│   └── Emits ch_samplesheet channel
├── KARCHINLAB_OPENCRAVAT → OPENCRAVAT  (workflows/opencravat.nf)
│   ├── OPENCRAVAT_SETUP     (modules/local/opencravat/setup/main.nf)   — installs/seeds OC modules dir
│   ├── OPENCRAVAT (OC_RUN)  (modules/local/opencravat/main.nf)         — `oc run`, default annotation path
│   ├── OPENCRAVAT_VCFANNO   (modules/local/opencravat/vcfanno/main.nf) — `oc vcfanno`, used when --vcfanno set
│   └── Collects software versions → pipeline_info/
└── PIPELINE_COMPLETION  (subworkflows/local/utils_nfcore_opencravat_pipeline/main.nf)
    └── Email/webhook notifications on finish
```

### Key files

| File                                                          | Purpose                                                                  |
| ------------------------------------------------------------- | ------------------------------------------------------------------------ |
| `main.nf`                                                     | Entry point; wires initialisation, main workflow, and completion         |
| `workflows/opencravat.nf`                                     | Wires OC module setup and annotation (`OC_RUN`/`OPENCRAVAT_VCFANNO`)     |
| `modules/local/opencravat/`                                   | The three OpenCRAVAT processes: `setup/`, top-level `OC_RUN`, `vcfanno/` |
| `subworkflows/local/utils_nfcore_opencravat_pipeline/main.nf` | Samplesheet parsing, param validation, completion handlers               |
| `nextflow.config`                                             | Profiles (docker/singularity/conda/etc.), resource limits, plugins       |
| `nextflow_schema.json`                                        | All pipeline parameter definitions and validation rules                  |
| `assets/schema_input.json`                                    | Samplesheet column schema                                                |
| `conf/base.config`                                            | Default process resource labels                                          |
| `conf/modules.config`                                         | Per-module `ext.args`                                                    |
| `tests/default.nf.test`                                       | Integration test using nf-test snapshot testing                          |

### Samplesheet format

```csv
input,genome,label,format
sample1.vcf.gz,hg38,my_run,vcf
sample2.vcf,hg19,,
```

- `input`: variant file (VCF, CRAVAT, HGVS, etc.)
- `genome`: `hg38`, `hg19`, or `hg18`
- `label`: optional - names this row's output when it isn't merged, and prefixes its sample IDs (`<label>.<ext>__<id>`) whenever its result holds samples from more than one file
- `format`: optional — `vcf`, `cravat`, `oldcravat`, `clingen`, `hgvs`

### Pipeline parameters of note

| Parameter               | Description                                                                                        |
| ----------------------- | -------------------------------------------------------------------------------------------------- |
| `--annotators`          | Comma-separated OpenCRAVAT annotator list                                                          |
| `--annotator_lock_file` | Pin exact module versions with an `oc module freeze` JSON (mutually exclusive with `--annotators`) |
| `--reports`             | Report formats to generate: `vcf`, `tsv`, `excel`                                                  |
| `--vcfanno`             | Fast VCF-only mode (no SQLite output); requires VCF input                                          |
| `--batch_size`          | Input files per `oc run` invocation; `0` (default) = one batch, `1` = independent/parallel         |
| `--merge`               | Combine all batch outputs into one result (default `true`)                                         |

### Process resource labels (`conf/base.config`)

Processes are tagged with labels like `process_single`, `process_low`, `process_medium`, `process_high`, `process_long`, `process_high_memory`. Resources scale automatically on retry.

### nf-core conventions to follow

- New processes belong in `modules/local/` or are imported from `modules/nf-core/`
- Outputs are published with workflow outputs: emit the channel up to the entry workflow in `main.nf`, add it to `publish:`, and give it a target in the `output {}` block. Do not add `publishDir`
- Software versions must be emitted via the `versions` channel topic (`Channel.topic("versions")`)
- Parameters must be declared in `nextflow_schema.json` to be validated
- Boolean and integer parameters must also be typed in the `params {}` block in `main.nf`, or command-line values arrive as strings (`--merge false` would be truthy). Defaults stay in `nextflow.config`
- Use `-c` only for resource/infrastructure config, never for pipeline parameters
