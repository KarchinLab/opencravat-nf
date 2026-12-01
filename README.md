# KarchinLab/opencravat-nf

[![Open in GitHub Codespaces](https://img.shields.io/badge/Open_In_GitHub_Codespaces-black?labelColor=grey&logo=github)](https://github.com/codespaces/new/KarchinLab/opencravat-nf)
[![GitHub Actions CI Status](https://github.com/KarchinLab/opencravat-nf/actions/workflows/nf-test.yml/badge.svg)](https://github.com/KarchinLab/opencravat-nf/actions/workflows/nf-test.yml)
[![GitHub Actions Linting Status](https://github.com/KarchinLab/opencravat-nf/actions/workflows/linting.yml/badge.svg)](https://github.com/KarchinLab/opencravat-nf/actions/workflows/linting.yml)[![Cite with Zenodo](http://img.shields.io/badge/DOI-10.5281/zenodo.24677674-1073c8?labelColor=000000)](https://doi.org/10.5281/zenodo.24677674)
[![nf-test](https://img.shields.io/badge/unit_tests-nf--test-337ab7.svg)](https://www.nf-test.com)

[![Nextflow](https://img.shields.io/badge/version-%E2%89%A526.04.4-green?style=flat&logo=nextflow&logoColor=white&color=%230DC09D&link=https%3A%2F%2Fnextflow.io)](https://www.nextflow.io/)
[![nf-core template version](https://img.shields.io/badge/nf--core_template-4.2.2-green?style=flat&logo=nfcore&logoColor=white&color=%2324B064&link=https%3A%2F%2Fnf-co.re)](https://github.com/nf-core/tools/releases/tag/4.2.2)
[![run with conda](http://img.shields.io/badge/run%20with-conda-3EB049?labelColor=000000&logo=anaconda)](https://docs.conda.io/en/latest/)
[![run with docker](https://img.shields.io/badge/run%20with-docker-0db7ed?labelColor=000000&logo=docker)](https://www.docker.com/)
[![run with singularity](https://img.shields.io/badge/run%20with-singularity-1d355c.svg?labelColor=000000)](https://sylabs.io/docs/)
[![Launch on Seqera Platform](https://img.shields.io/badge/Launch%20%F0%9F%9A%80-Seqera%20Platform-%234256e7)](https://cloud.seqera.io/launch?pipeline=https://github.com/KarchinLab/opencravat-nf)

## Introduction

**KarchinLab/opencravat-nf** is a bioinformatics pipeline that analyses and annotates human genome variants

Input data can be in VCF, CRAVAT, HGVS, or ClinGen format, along with a [list of annotators](https://ocstore.opencravat.org/) to run.
The pipeline will download reference data and the selected annotators, annotate each variant, and output a SQLite database of results.
Reports in VCF, TSV, Excel, or SigProfiler TSV format can be generated with the `--reports` option.

![KarchinLab/opencravat-nf workflow](docs/images/metro_map.svg)

The pipeline processes data in the following steps:

- `OPENCRAVAT_SETUP` — downloads the selected OpenCRAVAT annotators and the reference data (genome mapper) they need.
- `OC_BATCH` (`oc run`) — annotates the input variants, in one batch or several in parallel.
- `OPENCRAVAT_MERGEREPORT` (`oc util mergesqlite` + `oc report`) — merges the batch results and writes the requested `--reports`.

With `--vcfanno`, annotation instead runs through `OPENCRAVAT_VCFANNO` (`oc vcfanno`), producing annotated VCF directly and skipping the SQLite merge and reports.

## Combining with other Nextflow pipelines

opencravat-nf is usually the **last step** in a variant-analysis chain: an upstream pipeline calls variants and opencravat-nf annotates the resulting VCFs. It can read the output of several upstream pipelines and tools directly, so you don't have to build a samplesheet by hand:

- [nf-core/sarek](https://nf-co.re/sarek) — germline and somatic variant calling. Pass its `variantcalled.csv` with `--input_format sarek`.
- [nf-core/raredisease](https://nf-co.re/raredisease) — rare-disease (germline) calling. Point `--input` at the pipeline's output directory with `--input_format raredisease`.
- [nf-core/oncoanalyser](https://nf-co.re/oncoanalyser) — somatic/cancer analysis. Point `--input` at the pipeline's output directory with `--input_format oncoanalyser`.
- [Exomiser](https://exomiser.readthedocs.io) (via [exomiser-nf](https://github.com/exomiser/exomiser-nf)) — phenotype-driven variant prioritisation. Point `--input` at the Exomiser results directory (with VCF output enabled) with `--input_format exomiser`.

See [Using nf-core/sarek output](#using-nf-coresarek-output) under [Usage](#usage) for the details, and note that each mode needs the genome translated explicitly (`--genome`), since upstream pipelines use different assembly names.

To run these back-to-back automatically — launching opencravat-nf as soon as an upstream run finishes, and then triggering whatever comes next — you can chain the pipelines with **Node-RED** and the [Seqera Node-RED integration](https://seqeralabs.github.io/node-red-seqera/), which launches and monitors pipelines through a visual, drag-and-drop flow builder. The Seqera blog post [_Simplifying Workflow Automation: Node-RED Integration for Seqera_](https://seqera.io/blog/node-red/) walks through the setup, including chaining one pipeline's completion into the next (and, from the same flow, posting results to Slack, filing tickets, and more).

## Usage

> [!NOTE]
> If you are new to Nextflow and nf-core, please refer to [this page](https://nf-co.re/docs/usage/installation) on how to set-up Nextflow. Make sure to [test your setup](https://nf-co.re/docs/usage/introduction#how-to-run-a-pipeline) with `-profile test` before running the workflow on actual data.

First, prepare a samplesheet listing your input files. By default, all rows are annotated together in a single batch and merged into one output named via `--outname` (a single merged input keeps its own id; multiple merged inputs default to `combined`). Pass `--batch_size 1` to instead annotate each row independently and in parallel; add `--merge false` to also keep each row's output separate rather than merging it back together.

`samplesheet.csv`:

```csv
input,genome,label,format
sample1.vcf,hg38,,
cohortA.vcf,hg38,cohort_run,
sample2.vcf,hg19,,vcf
```

The `genome` column specifies the assembly (`hg38`, `hg19`, or `hg18`; defaults to `hg38` via `--genome`). `label` and `format` are optional - `format` can be `vcf`, `cravat`, `oldcravat`, `clingen`, or `hgvs`.

Now, you can run the pipeline using:

```bash
nextflow run KarchinLab/opencravat-nf \
   -profile <docker/singularity/.../institute> \
   --input samplesheet.csv \
   --annotators go,mutpred2 \
   --outdir <OUTDIR>
```

### Using nf-core/sarek output

If you have run [nf-core/sarek](https://nf-co.re/sarek) for variant calling, you can pass its `variantcalled.csv` output directly as `--input` by setting `--input_format sarek`. You must also specify `--genome` explicitly, since sarek uses different assembly names (e.g. `GATK.GRCh38`) from opencravat-nf (`hg38`).

```bash
# Step 1 — run sarek
nextflow run nf-core/sarek \
   --input fastq_samplesheet.csv \
   --outdir sarek_out \
   --genome GATK.GRCh38 \
   --tools haplotypecaller \
   -profile docker

# Step 2 — annotate with opencravat-nf
nextflow run KarchinLab/opencravat-nf \
   --input sarek_out/csv/variantcalled.csv \
   --input_format sarek \
   --genome hg38 \
   --annotators go,clinvar \
   --reports tsv \
   --outdir oc_out \
   -profile docker
```

See [docs/usage.md](docs/usage.md) for full details on the sarek input format.

### Module store

OpenCRAVAT modules are downloaded from the [AWS Open Data](https://docs.opencravat.org/en/latest/AWS-OpenData.html) mirror of the OpenCRAVAT store rather than `store.opencravat.org`, which is a single origin server. The `us-east-1` mirror is used by default, or the `eu-west-2` one when the run's AWS region starts with `eu-`. Override with `--oc_store_url us|eu|default|<url>` — see [docs/usage.md](docs/usage.md#module-store).

> [!WARNING]
> Please provide pipeline parameters via the CLI or Nextflow `-params-file` option. Custom config files including those provided by the `-c` Nextflow option can be used to provide any configuration _**except for parameters**_; see [docs](https://nf-co.re/docs/usage/getting_started/configuration#custom-configuration-files).

## Pipeline Output

By default, all input files are annotated together in one batch and merged into a single SQLite file with analysis and annotations (named via `--outname`, default `combined` when merging multiple inputs). Pass `--batch_size 1 --merge false` to instead produce one SQLite file per input row. Either way, the SQLite file(s) can be viewed by uploading to the [OpenCRAVAT Server](https://run.opencravat.org/server/nocache/login.html), or in a local web GUI with `oc gui`.

Reports in VCF, TSV, Excel, or SigProfiler TSV format can be generated with the `--reports` option. The `--vcfanno` mode accepts only VCF input and outputs annotated VCF directly, skipping the SQLite step for much faster runtimes.

To see the results of an example test run with a full size dataset refer to the [output](docs/output.md) documentation.

## Managing the OpenCRAVAT modules directory

The pipeline can reuse an existing OpenCRAVAT modules directory across runs and optionally save a newly built one for future use. See [docs/usage.md](docs/usage.md#managing-the-opencravat-modules-directory) for full details and disk space guidance.

## Credits

KarchinLab/opencravat-nf was originally written by Charles Vaske.

We thank the following people for their extensive assistance in the development of this pipeline:

- Kyle Anderson
- Kyle Moad
- Rachel Karchin

## Contributions and Support

If you would like to contribute to this pipeline, please see the [contributing guidelines](docs/CONTRIBUTING.md).

## Developer Information

### Prerequisites

The following tools are required for development:

- [Nextflow](https://www.nextflow.io/docs/latest/install.html)
- [nf-core tools](https://nf-co.re/tools/#installation)
- [nf-test](https://www.nf-test.com/installation/)
- [pre-commit](https://pre-commit.com/#install)
- Docker (for running integration tests)

### Running tests

Tests use [nf-test](https://www.nf-test.com) and are split into two sets:

| Set                | Files            | Cost                                                                      | Runs in CI                             |
| ------------------ | ---------------- | ------------------------------------------------------------------------- | -------------------------------------- |
| Default            | `*.nf.test`      | Stub runs plus one real `cp`-only setup case; no OpenCRAVAT data download | Yes, on every PR                       |
| Full (integration) | `*.full.nf.test` | Really invokes `oc`; each setup downloads ~1 GB of base modules           | Only when `NFT_FULL_TESTS=true` is set |

The full tests are skipped by default (see the `ignore` list in `nf-test.config`). `oc module install-base` pulls **~980 MB** from the module store, which unpacks to **~1.8 GB on disk** — mostly the `hg38wgs` (733 MB download) and `hg38` (178 MB download / 728 MB on disk) mappers. That happens once per test setup. The full tests pull from the US AWS Open Data mirror rather than `store.opencravat.org`, which is a plain origin server; neither is behind a CDN, so throughput is not guaranteed either way.

```bash
# Default set — what CI runs on every PR
nf-test test --profile docker

# Add the full integration tests
NFT_FULL_TESTS=true nf-test test --profile docker

# Just the full tests
NFT_FULL_TESTS=true nf-test test --profile docker --tag full

# A single full test file
NFT_FULL_TESTS=true nf-test test modules/local/opencravat/vcfanno/tests/main.full.nf.test --profile docker
```

> [!IMPORTANT]
> `NFT_FULL_TESTS=true` is required even when you name a `*.full.nf.test` file explicitly on the command line. The gate is an `ignore` pattern in `nf-test.config`, which is applied before path arguments — without the variable nf-test just reports `No tests to execute`.

In CI, the full tests can be triggered from the Actions tab: run the **Run nf-test** workflow via `workflow_dispatch` with the `full_tests` input checked. That path is restricted to the `docker` profile — see the disk budget below.

Which profiles CI exercises depends on how the run was triggered:

| Trigger                                     | Profiles                         | Test set       |
| ------------------------------------------- | -------------------------------- | -------------- |
| Pull request                                | `docker`                         | Default        |
| `workflow_dispatch`, `full_tests` checked   | `docker`                         | Default + full |
| `workflow_dispatch`, `full_tests` unchecked | `docker`, `singularity`, `conda` | Default        |
| Release                                     | `docker`, `singularity`, `conda` | Default        |

So a dispatch with the box **unchecked** is how you exercise the `singularity` and `conda` profiles, which otherwise only run at release time.

The default set is sharded across four parallel runners (`nf-test --shard i/4`), so a pull request reports four checks — `nf-test | docker | shard 1/4` through `shard 4/4` — rather than one. Nearly all of the wall clock is Nextflow's ~10.5 s of JVM and pipeline startup, paid once per test case and not overlappable within a single run, so splitting the cases across machines is the only lever on it: ~8 minutes becomes ~2.5, at the cost of each runner pulling the OpenCRAVAT image. Full runs are **not** sharded; the reasoning is in a comment on the `shard` matrix axis in `.github/workflows/nf-test.yml`.

### CI resource budget

A standard GitHub-hosted `ubuntu-latest` runner on a private repository provides **2 CPUs and 8 GB RAM**. Both `conf/test.config` and `tests/nextflow.config` therefore cap `resourceLimits` at 2 CPUs / 6 GB. Nextflow refuses to launch a task whose requirement exceeds the machine, so raising these breaks CI even for stub tests — that is what the 15 GB cap used to do to `OPENCRAVAT_VCFANNO` (`process_medium`, 36 GB, capped to 15 GB, against 7.8 GB available).

Disk, not RAM, is the binding constraint, and it has bitten twice. GitHub documents 14 GB of SSD; runners in practice report a ~72 GB filesystem that is already around 90% full before your job starts. Measured on this pipeline:

- A full `NFT_FULL_TESTS=true` run completed with **6.7 GB free**. It fits, but not by much — each test setup unpacks its own ~1.8 GB module directory.
- The `conda` profile originally built a separate open-cravat environment per nf-test work directory and died with `[Errno 28] No space left on device`. `NXF_CONDA_CACHEDIR` in the workflow makes them shared, which also cut that job from ~18 minutes to under 6.

The `Report disk usage` step prints `df -h /` after every run, including failures, so this stays measured rather than assumed.

If the full tests outgrow the runner, the options in increasing order of effort are: run them on a self-hosted or larger runner; cache an unpacked modules directory with `actions/cache` and feed it in via `--modules_dir` so `install-base` runs once rather than once per setup; or keep them as a local-only pre-release check.

### How module test data works

Integration tests use an nf-test `setup` block that runs `OPENCRAVAT_SETUP` before the main process under test. This process calls `oc module install -y` inside the container to download the required OpenCRAVAT modules (hg38 genome mapper and base modules) into the Nextflow work directory, then passes the resulting directory as an input to `OPENCRAVAT` or `OPENCRAVAT_VCFANNO`.

This follows the [nf-core pattern](https://nf-co.re/docs/tutorials/tests_and_test_data/nf-test_writing_tests) for modules that require reference data: upstream setup processes generate the data rather than requiring pre-installed files on the host.

nf-test applies a test's `options "-stub"` to its `setup` block as well, so the stub tests run `OPENCRAVAT_SETUP`'s stub and download nothing. That is what makes them cheap enough for CI; only the `*.full.nf.test` cases pay the real download.

To add annotators to the test (e.g. to test annotation output), extend the module list passed to `OPENCRAVAT_SETUP` in the relevant `setup` block:

```groovy
setup {
    run("OPENCRAVAT_SETUP") {
        script "../setup/main.nf"
        process {
            """
            input[0] = [
                'hg38', 'hg38wgs',
                // base modules ...
                'clinvar', 'cosmic',  // add annotators here
            ]
            """
        }
    }
}
```

### Linting

```bash
# Run all pre-commit hooks (Prettier, trailing whitespace, EOF fixer)
pre-commit run --all-files

# nf-core pipeline lint
nf-core pipelines lint
```

## Citations

If you use KarchinLab/opencravat-nf for your analysis, please cite it using the following doi: [10.5281/zenodo.24677674](https://doi.org/10.5281/zenodo.24677674)

The full list of references for the tools used by the pipeline can be found in the [`CITATIONS.md`](CITATIONS.md) file.

This pipeline uses code and infrastructure developed and maintained by the [nf-core](https://nf-co.re) community, reused here under the [MIT license](https://github.com/nf-core/tools/blob/main/LICENSE).

> **The nf-core framework for community-curated bioinformatics pipelines.**
>
> Philip Ewels, Alexander Peltzer, Sven Fillinger, Harshil Patel, Johannes Alneberg, Andreas Wilm, Maxime Ulysse Garcia, Paolo Di Tommaso & Sven Nahnsen.
>
> _Nat Biotechnol._ 2020 Feb 13. doi: [10.1038/s41587-020-0439-x](https://dx.doi.org/10.1038/s41587-020-0439-x).
