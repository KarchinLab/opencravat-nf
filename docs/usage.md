# KarchinLab/opencravat-nf: Usage

## Introduction

The `opencravat-nf` pipeline makes variant annotation scalable from small to large tasks, and integrates with several upstream and downstream nextflow pipelines.

## Samplesheet input

You will need to create a samplesheet with information about the samples you would like to analyse before running the pipeline. Use this parameter to specify its location. It has to be a comma-separated file with a header row as shown in the examples below.

```bash
--input '[path to samplesheet file]'
```

### Full samplesheet

Only `input` is required; all other columns are optional.

```csv title="samplesheet.csv"
input,genome,label,format
sample1.vcf.gz,hg38,,
sample2.vcf.gz,hg38,oc_sample2,
sample3.hgvs.txt,hg19,sample3,hgvs
```

| Column   | Description                                                                                                                                                                                                                                                                                      |
| -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `input`  | (Required) Input variant file. Supported formats: VCF, CRAVAT, HGVS, ClinGen, old CRAVAT.                                                                                                                                                                                                        |
| `genome` | Reference genome assembly. Must be one of `hg38`, `hg19`, `hg18`. Defaults to `--genome` param.                                                                                                                                                                                                  |
| `label`  | (Optional) Names this row: its own output file base name when it isn't merged into another (`--batch_size 1 --merge false`), and the prefix used to disambiguate its samples in a merged result. If unset, the input file's basename is used, auto-uniquified against other rows if it collides. |
| `format` | (Optional) File format. Must be one of `vcf`, `cravat`, `oldcravat`, `clingen`, `hgvs`.                                                                                                                                                                                                          |

### Batching and merging runs

Input rows are grouped into batches of `--batch_size` input files each, and each batch is annotated with its own `oc run` invocation. By default (`--batch_size 0`), every row - or every file discovered via `--input_format sarek`/`raredisease`/`oncoanalyser` - lands in a single batch, so there's exactly one `oc run` invocation covering everything. Pass `--batch_size 1` to annotate every input file independently and in parallel instead (the pipeline's original, pre-v1.0.0 behavior); values greater than 1 split the samplesheet into that many files per batch. `--batch_size` has no effect in `--vcfanno` mode, which always processes each input file independently.

Because a single `oc run` invocation can only target one genome assembly, all rows in a batch must resolve to the same effective genome (a row's `genome` column, or `--genome` if unset). The pipeline validates this per batch and fails with a clear error if rows disagree - set a consistent `--genome`/`genome` column, or lower `--batch_size` so mismatched rows land in separate batches, to resolve it.

By default (`--merge true`), every batch's output is then combined with `oc util mergesqlite` into a single result named using `--outname`, and reports (`--reports`) are generated from that merged result. If `--outname` is unset: a single input keeps its own id (so a one-row samplesheet produces the same filename regardless of `--batch_size`), while merging multiple inputs falls back to `combined`. `oc util mergesqlite` correctly disambiguates samples across batches (see [Sample IDs across batches](#sample-ids-across-batches) below), so this is a genuine merge, not a lossy concatenation. Pass `--merge false` to keep each batch's output separate and reported on independently instead - with `--batch_size 1` this reproduces the pipeline's pre-v1.0.0 per-file behavior exactly.

### Sample IDs across batches

Every input file row is assigned a merge label: its `label` column value if set, or its input file's basename otherwise. If the input file basename is used, it will  auto-uniquified against every other row's label if it collides, which generates a warning. This label is what disambiguates that row's samples from every other row's once batches are merged - for a single-file batch, the merged result's `sample_id` values come out as `<label>__<original sample id>`; for a multi-file batch, OpenCRAVAT's own converter already prefixes with each file's name, so the pipeline relabels the staged inputs first (keeping their last extension, e.g. `.vcf` or `.gz` for a `.vcf.gz` input, since OpenCRAVAT needs at least that to detect gzip/file format) and the result is `<label><extension>__<original sample id>` - a small cosmetic difference from the single-file case, not a correctness one.

Setting `label` explicitly is required if you want to predict the final `sample_id` values in advance - for example, to write a `--casecontrol_cohorts` file (below). Two rows with the same explicit `label` is an error, not something the pipeline silently fixes.

### Case/control cohorts

`--casecontrol_cohorts <path>` supplies a cohorts file to the `casecontrol` postaggregator, applied to the merged result: a whitespace-delimited `sample_id case|control` file, matched against the merged result's real `base__sample_id` values. Because those values depend on `label` (see above), `--casecontrol_cohorts` requires `--batch_size 1` and `--merge true` (so every input file's label is known and actually applied at merge time) and an explicit `label` on every samplesheet row - the pipeline errors otherwise.

`--batch_size 1` specifically (not `0`, not larger) is required, not just recommended: it's the only mode where `label` produces the clean `<label>__<original_sample_id>` form, applied by `mergesqlite`'s `path:label` at merge time. Any other batch size either never merges at all (`0`, so `casecontrol.cohorts` would never actually reach a command) or annotates multiple files together per batch, where OpenCRAVAT's own converter - not this pipeline - prefixes sample IDs from the batch's _file names_, producing a less predictable `<label><extension>__<original_sample_id>` shape instead. Restricting to `--batch_size 1` keeps one clean ID convention and one place (`OPENCRAVAT_MERGEREPORT`) that ever applies `casecontrol.cohorts`, rather than duplicating that logic into `OC_BATCH` for other batch sizes.

### Additional options

| Option                | Description                                                                                                                                                                                                 |
| --------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| --annotators          | comma separated list of annotators. See the [store](https://run.opencravat.org/submit/nocache/index.html?store) for a list of potential modules                                                             |
| --annotator-lock-file | annotator version file, to specify exact annotator configuration. Mutually exclusive with the `--annotators` option.                                                                                        |
| --reports             | comma separated list of reports to generate from sqlite: `tsv`, `vcf`, `excel`                                                                                                                              |
| --report_filter       | path to an OpenCRAVAT filter JSON file, applied when generating reports (requires `--reports`; not supported with `--vcfanno`). See [Filtering report output](#filtering-report-output)                     |
| --vcfanno             | output only VCF, without SQLite output. Requires VCF input                                                                                                                                                  |
| --batch_size          | number of input files per `oc run` invocation (batch); default `0` puts every input in one batch, `1` annotates each independently and in parallel                                                          |
| --merge               | combine all batch outputs into one merged result (default `true`); `false` keeps each batch's output separate                                                                                               |
| --outname             | output basename for the merged result when `--merge` is true; if unset, a single input keeps its own id, multiple inputs default to `combined`                                                              |
| --casecontrol_cohorts | path to a case/control cohorts file for the `casecontrol` postaggregator; requires `--batch_size 1`, `--merge true`, and an explicit `label` on every row. See [Case/control cohorts](#casecontrol-cohorts) |
| --input_format        | set to `sarek`, `raredisease`, or `oncoanalyser` to accept output from those nf-core pipelines (see below)                                                                                                  |
| --modules_dir         | path to an existing OpenCRAVAT modules directory to reuse across runs                                                                                                                                       |
| --save_modules_dir    | save the modules directory to `<outdir>/modules/` for future reuse                                                                                                                                          |
| --oc_store_url        | OpenCRAVAT module store to download from: `us` (default), `eu`, `default`, or a store URL. See [Module store](#module-store)                                                                                |

## Module store

OpenCRAVAT modules (base modules, mappers, annotators, reporters) are
downloaded once per run by `OPENCRAVAT_SETUP`. OpenCRAVAT's own default store,
`https://store.opencravat.org`, is a single origin web server. The same content
is mirrored as [AWS Open Data](https://docs.opencravat.org/en/latest/AWS-OpenData.html)
in two region-pinned S3 buckets, which are much faster to pull from cloud
compute — a from-scratch setup downloads roughly 1 GB.

This pipeline uses the mirrors by default. With `--oc_store_url` unset it picks:

- the **EU** mirror (`eu-west-2`) when the run's AWS region starts with `eu-`,
- the **US** mirror (`us-east-1`) otherwise.

The region is read from `aws.region` in the Nextflow config (which a Seqera
Platform compute environment sets for you), falling back to `$AWS_REGION` /
`$AWS_DEFAULT_REGION` on the machine running Nextflow. It is resolved once on
the head node — no task queries the EC2 instance metadata service, which is
unreachable under default Docker bridge networking and absent outside AWS
anyway. The chosen store is logged at the start of the run.

Set it explicitly to override:

```bash
--oc_store_url eu                          # EU mirror (eu-west-2)
--oc_store_url us                          # US mirror (us-east-1)
--oc_store_url default                     # OpenCRAVAT's own store.opencravat.org
--oc_store_url https://oc.example.org/store  # any other mirror, used verbatim
```

The store only affects where modules are downloaded from; annotation results
are identical. A run that reuses an existing `--modules_dir` and installs
nothing new never contacts a store at all.

## Filtering report output

OpenCRAVAT filtering is a post-annotation step: `oc run` always annotates every
input variant into the SQLite result database first, then applies the filter
when generating reports (`--reports`) from that database. The SQLite output
itself is left unfiltered — only the report files (`tsv`/`vcf`/`excel`)
reflect the filter. Use `--report_filter` to point at a filter file:

```bash
--report_filter '[path to filter JSON file]'
```

`--report_filter` requires `--reports` (there is nothing to filter without a
report format) and is not supported together with `--vcfanno`, which produces
no SQLite result to filter from.

The filter file is a JSON DSL of nested `and`/`or` rule groups over
annotation columns, evaluated as SQL against the result database
(`cravat/cravat_filter.py` in OpenCRAVAT). The rule tree must be nested under
a top-level `"variant"` key — a filter with `operator`/`rules` (or a bare
`column`/`test`/`value` rule) at the document root is silently ignored
(OpenCRAVAT finds no `"variant"` entry to filter on and passes every row
through unfiltered):

```json
{
  "variant": {
    "operator": "or",
    "rules": [/* ... */]
  }
}
```

Any column referenced in the filter must actually be present in the result —
i.e. its annotator must be included in `--annotators` (or already present via
`--annotator_lock_file`), or filtering will fail because the column doesn't
exist.

### Example: coding-change or splice-impactful variants

A common use case is cutting a WGS callset down to variants that are either a
protein-altering coding change, or intronic with a high-impact
[SpliceAI](https://github.com/KarchinLab/open-cravat-modules-karchinlab/tree/master/annotators/spliceai)
score. This keeps a variant if either:

- it's a coding-change variant (missense, stop-gain/loss, frameshift,
  in-frame indel, start-lost, exon-loss, etc. — `base__so` in the
  protein-altering set `MIS, STG, STL, FSD, FSI, INI, IND, MLO, EXL, TAB, CSS`;
  deliberately not including `SYN` (synonymous)), **or**
- it's intronic (`base__so == "INT"`) **and** has an impactful SpliceAI
  score — any of the four SpliceAI delta scores (acceptor/donor gain/loss)
  at or above 0.5, Illumina's recommended cutoff for "splice-altering"
  (0.2 = high recall, 0.8 = high precision).

```json title="spliceai_or_coding.json"
{
  "variant": {
    "operator": "or",
    "rules": [
      {
        "column": "base__so",
        "test": "in",
        "value": ["MIS", "STG", "STL", "FSD", "FSI", "INI", "IND", "MLO", "EXL", "TAB", "CSS"]
      },
      {
        "operator": "and",
        "rules": [
          { "column": "base__so", "test": "equals", "value": "INT" },
          {
            "operator": "or",
            "rules": [
              { "column": "spliceai__ds_ag", "test": "greaterThanEq", "value": 0.5 },
              { "column": "spliceai__ds_al", "test": "greaterThanEq", "value": 0.5 },
              { "column": "spliceai__ds_dg", "test": "greaterThanEq", "value": 0.5 },
              { "column": "spliceai__ds_dl", "test": "greaterThanEq", "value": 0.5 }
            ]
          }
        ]
      }
    ]
  }
}
```

A copy of this file ships with the pipeline at
`assets/report_filters/spliceai_or_coding.json`. Since `spliceai__*` columns
only exist when the `spliceai` annotator ran, it must be included in
`--annotators`:

```bash
nextflow run KarchinLab/opencravat-nf \
   --input samplesheet.csv \
   --genome hg38 \
   --annotators go,spliceai \
   --reports vcf,tsv \
   --report_filter assets/report_filters/spliceai_or_coding.json \
   --outdir ./results \
   -profile docker
```

To use a different SpliceAI threshold, copy the file and edit the four
`0.5` values together — they should stay in sync since they're all the same
"X" cutoff applied to the four SpliceAI delta scores.

## Using nf-core/sarek output

[nf-core/sarek](https://nf-co.re/sarek) writes a `variantcalled.csv` file to `<outdir>/csv/` after variant calling. You can pass this file directly to opencravat-nf using `--input_format sarek`, skipping the need to write a separate samplesheet.

```bash
nextflow run KarchinLab/opencravat-nf \
   --input sarek_out/csv/variantcalled.csv \
   --input_format sarek \
   --genome hg38 \
   --annotators go,clinvar \
   --reports tsv \
   --outdir oc_out \
   -profile docker
```

### Genome name translation

Sarek uses iGenomes assembly names (e.g. `GATK.GRCh38`, `GRCh37`) while opencravat-nf uses OpenCRAVAT assembly names. You must translate manually with `--genome`:

| Sarek `--genome` | opencravat-nf `--genome` |
| ---------------- | ------------------------ |
| `GATK.GRCh38`    | `hg38`                   |
| `GRCh37`         | `hg19`                   |

### What sarek's CSV looks like

Sarek writes VCF paths in the CSV relative to the directory from which sarek was launched, not relative to the CSV file itself:

```csv
patient,sample,variantcaller,vcf
HG002,HG002,haplotypecaller,sarek_out/variant_calling/haplotypecaller/HG002/HG002.haplotypecaller.filtered.vcf.gz
```

opencravat-nf resolves these paths automatically regardless of whether `--outdir` was a relative path, a nested path, or an absolute path. Absolute paths and cloud URIs (e.g. `s3://`) are passed through unchanged.

### Per-sample genome assignment

In sarek mode, all samples use the genome specified by `--genome`. There is no per-sample genome column in sarek's CSV. If you have a mixed-genome run (unusual), use the standard opencravat-nf samplesheet instead.

## Using nf-core/raredisease output

[nf-core/raredisease](https://nf-co.re/raredisease) does not produce a CSV manifest. Instead, point `--input` at the raredisease **output directory** and set `--input_format raredisease`. The pipeline discovers the case-level SNV VCFs at `call_snv/genome/*_snv.vcf.gz` automatically.

```bash
nextflow run KarchinLab/opencravat-nf \
   --input raredisease_out \
   --input_format raredisease \
   --genome hg38 \
   --annotators go,clinvar \
   --reports tsv \
   --outdir oc_out \
   -profile docker
```

### Genome name translation

raredisease uses Ensembl/GATK assembly names. You must translate manually with `--genome`, which is required in this mode:

| raredisease genome | opencravat-nf `--genome` |
| ------------------ | ------------------------ |
| `GRCh38`           | `hg38`                   |
| `GRCh37`           | `hg19`                   |

### Notes

- raredisease joint-genotypes trios, so annotation happens at the **case level** (one VCF per case/family), not per individual. `meta.id` is derived from the case id in the filename (`<case_id>_snv.vcf.gz`).
- The VCF chosen (`call_snv/genome/*_snv.vcf.gz`) is the clean, bcftools-normalized, pre-ranking VCF. The ranked VCFs under `rank_and_filter/` are already VEP-annotated; the clean VCF is a better base for OpenCRAVAT re-annotation.
- All cases use the single genome given by `--genome`.

## Using nf-core/oncoanalyser output

[nf-core/oncoanalyser](https://nf-co.re/oncoanalyser) does not produce a CSV manifest either. Point `--input` at the oncoanalyser **output directory** and set `--input_format oncoanalyser`. The pipeline discovers the best somatic SNV/indel VCFs at `*/purple/*.purple.somatic.vcf.gz` automatically.

```bash
nextflow run KarchinLab/opencravat-nf \
   --input oncoanalyser_out \
   --input_format oncoanalyser \
   --genome hg38 \
   --annotators go,clinvar,cosmic \
   --reports tsv \
   --outdir oc_out \
   -profile docker
```

### Genome name translation

oncoanalyser uses short assembly version names. Translate manually with `--genome`, which is required in this mode:

| oncoanalyser genome | opencravat-nf `--genome` |
| ------------------- | ------------------------ |
| `38`                | `hg38`                   |
| `37`                | `hg19`                   |

### Notes

- Only somatic SNVs/indels (`purple.somatic.vcf.gz`) are imported. Structural variants and copy-number calls are not suitable for OpenCRAVAT and are not supported. Germline VCFs (`purple.germline.vcf.gz`) are out of scope; point a standard samplesheet at them manually if needed.
- `meta.id` is derived from the tumor DNA id in the filename (`<tumor_dna_id>.purple.somatic.vcf.gz`), not the group/directory id.
- OpenCRAVAT cancer annotators (e.g. COSMIC, ClinVar) are particularly valuable for this somatic use case.
- All samples use the single genome given by `--genome`.

## Managing the OpenCRAVAT modules directory

OpenCRAVAT annotators and genome mappers are stored in a modules directory that can reach several gigabytes. The pipeline gives you full control over where this directory comes from and whether it is kept after a run.

### How it works

By default, the pipeline downloads a fresh modules directory into the Nextflow work directory for each run and discards it when the work directory is cleaned up. Use `--modules_dir` and `--save_modules_dir` to change this behaviour.

| Scenario                                                | Parameters                                                                     |
| ------------------------------------------------------- | ------------------------------------------------------------------------------ |
| No existing directory, discard after run (default)      | _(none)_                                                                       |
| No existing directory, save for future reuse            | `--save_modules_dir`                                                           |
| Existing directory has all needed annotators            | `--modules_dir /path/to/modules`                                               |
| Existing directory, add new annotators (discard result) | `--modules_dir /path/to/modules --annotators new_annotator`                    |
| Existing directory, add new annotators, save result     | `--modules_dir /path/to/modules --annotators new_annotator --save_modules_dir` |

When `--save_modules_dir` is set, the modules directory is written to `<outdir>/modules/`.

### How seeding an existing directory works

Any run where `--modules_dir` is set together with `--annotators` or `--annotator_lock_file` needs to install something on top of the existing directory. Rather than mutating that directory in place, the pipeline builds a new `oc-modules` directory in the Nextflow work directory: it seeds it from the existing one, then runs `oc module install` on top.

The seed step itself is a per-file symlink farm (`cp -rs`), not a byte copy: it recreates the real directory structure and, for each file, links to the same on-disk data instead of duplicating content. Symlinks rather than hard links, because `--modules_dir` and the Nextflow work directory are not guaranteed to be on the same filesystem -- hard links fail outright ("Invalid cross-device link") whenever they cross a mount boundary, which is common with network storage, most cloud executors, or simply a `--modules_dir` mounted from a different volume than `-work-dir`. Symlinks have no such restriction. What the seed step costs in practice depends on how Nextflow staged `--modules_dir` into the task in the first place:

- **Default local staging** (`-profile docker`/`singularity`/local or shared-filesystem HPC executors, no remote `-work-dir`): Nextflow stages `--modules_dir` into the task's work directory as a symlink back to the original location -- no data movement. The seed step resolves that staged path to its real, absolute location first (so its own symlinks point directly at the original files and stay valid after this task's work directory is cleaned up) and is then effectively free, even for a directory that reaches hundreds of GB, because it's just adding directory entries.
- **Remote-storage-backed staging** (e.g. `-work-dir s3://...`, or any setup where `--modules_dir` and the work directory aren't on the same filesystem): Nextflow must first download/materialize the directory into the task's local scratch space before the task runs. That transfer is Nextflow's own input staging and happens regardless of what the pipeline does afterward -- it isn't avoided by anything described here. The seed step still avoids paying for a _second_ local copy on top of that download.

The symlinks are per-file rather than per-directory, and that granularity matters for correctness, not just cost: `oc module install` never edits a module's files in place, only replaces a module wholesale (removes its existing files, moves new ones in). Because every module directory in the seeded copy is a real directory containing symlinked files, that removal only unlinks the copy's own symlinks -- the original file in `--modules_dir` is never touched. Symlinking a whole module directory instead of its individual files would not have this property: `oc module install` would list and delete straight through the directory symlink into the original.

### Using a lock file with an existing directory

`--annotator_lock_file` can be combined with `--modules_dir`. The pipeline seeds `oc-modules` from the existing directory (see [How seeding an existing directory works](#how-seeding-an-existing-directory-works) above) and installs the locked annotator versions on top of it. This is useful when you want a reproducible, pinned set of annotators but already have a base directory with genome mappers and other large modules pre-installed.

### Disk space guidance

The modules directory is always assembled in the Nextflow work directory first -- seeded via symlink (see above), so that step itself adds negligible local disk usage beyond whatever staging `--modules_dir` already required -- then published to `<outdir>/modules/` if `--save_modules_dir` is set. Publishing makes a real, independent copy so the saved directory doesn't depend on the work directory surviving `-resume` or `nextflow clean` -- this is where disk usage actually doubles. If that's a concern, use `--publish_dir_mode link` (hard links, so this does require the output directory and work directory to share a filesystem) or `--publish_dir_mode move` (no duplication, but breaks `-resume`).

The recommended workflow for shared or HPC environments is to build the directory once:

```bash
nextflow run KarchinLab/opencravat-nf \
  -profile docker \
  --input samplesheet.csv \
  --annotators go,mutpred2 \
  --save_modules_dir \
  --publish_dir_mode link \
  --outdir ./results
```

Then reuse it on subsequent runs:

```bash
nextflow run KarchinLab/opencravat-nf \
  -profile docker \
  --input samplesheet.csv \
  --modules_dir ./results/modules \
  --outdir ./results2
```

OpenCRAVAT run options not available in the pipeline:

| Option                 | Reason                                                                                                                                                      |
| ---------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| -A ANNOTATORS_REPLACE  | doesn't make sense with our module directory setup                                                                                                          |
| -e EXCLUDES            | skipping packages too                                                                                                                                       |
| -d OUTPUT_DIR          | nextflow constraints this                                                                                                                                   |
| --startat              | fixed pipeline for nextflow                                                                                                                                 |
| --endat                | fixed pipeline for nextflow                                                                                                                                 |
| --skip                 | fixed pipeline for nextflow                                                                                                                                 |
| -c CONF                | extra complication for nextflow                                                                                                                             |
| --cs CONFS             | extra complication for nextflow                                                                                                                             |
| -v                     | no need in nextflow                                                                                                                                         |
| -x                     | no need in nextflow                                                                                                                                         |
| --newlog               | no need in nextflow                                                                                                                                         |
| --note NOTE            | no need in nextflow                                                                                                                                         |
| --mp                   | add this later as a run option                                                                                                                              |
| --temp-files           | no need for nextflow                                                                                                                                        |
| --writeadmindb         | no need for nextflow                                                                                                                                        |
| --jobid JOBID          | no need for nextflow                                                                                                                                        |
| --version              | no need for nextflow                                                                                                                                        |
| --separatesample       | TODO: get feedback on exclusion                                                                                                                             |
| --primary-transcript   | too complicated? TODO: get feedback                                                                                                                         |
| --cleanrun             | no need for nextflow                                                                                                                                        |
| --do-not-change-status | no need for nextflow                                                                                                                                        |
| --module-option        | too complex in general; narrowly exposed as `--casecontrol_cohorts` for the one case this pipeline needs (see [Case/control cohorts](#casecontrol-cohorts)) |
| --system-option        | too complex?                                                                                                                                                |
| --user-email           | TODO: get feedback on how to handle this                                                                                                                    |
| --user-email-opt-out   | TODO: get feedback on how to handle this                                                                                                                    |
| --silent               | no need in nextflow                                                                                                                                         |
| --concise-report       | no need in nextflow                                                                                                                                         |
| --package              | too complicated?                                                                                                                                            |
| --filtersql            | too complicated?                                                                                                                                            |
| --includesample        | too complicated?                                                                                                                                            |
| --excludesample        | too complicated?                                                                                                                                            |
| --md MD                | no need for nextflow                                                                                                                                        |
| -m MAPPER_NAME         | TODO: get feedback. not many of these?                                                                                                                      |
| -p POSTAGGREGATORS     | not exposed; `oc util mergesqlite`'s own default postaggregator set (tagsampler, casecontrol, varmeta, vcfinfo) always runs at merge/report time            |

## Running the pipeline

The typical command for running the pipeline is as follows:

```bash
nextflow run KarchinLab/opencravat-nf --input ./samplesheet.csv --outdir ./results --annotators oc,mutpred2 -profile docker
```

This will launch the pipeline with the `docker` configuration profile. See below for more information about profiles.

Note that the pipeline will create the following files in your working directory:

```bash
work                # Directory containing the nextflow working files
<OUTDIR>            # Finished results in specified location (defined with --outdir)
.nextflow_log       # Log file from Nextflow
# Other nextflow hidden files, eg. history of pipeline runs and old logs.
```

If you wish to repeatedly use the same parameters for multiple runs, rather than specifying each flag in the command, you can specify these in a params file.

Pipeline settings can be provided in a `yaml` or `json` file via `-params-file <file>`.

> [!WARNING]
> Do not use `-c <file>` to specify parameters as this will result in errors. Custom config files specified with `-c` must only be used for [tuning process resource specifications](https://nf-co.re/docs/usage/configuration#tuning-workflow-resources), other infrastructural tweaks (such as output directories), or module arguments (args).

The above pipeline run specified with a params file in yaml format:

```bash
nextflow run KarchinLab/opencravat-nf -profile docker -params-file params.yaml
```

with:

```yaml title="params.yaml"
input: './samplesheet.csv'
outdir: './results/'
annotators: 'oc,mutpred2'
<...>
```

You can also generate such `YAML`/`JSON` files via [nf-core/launch](https://nf-co.re/launch).

### Updating the pipeline

When you run the above command, Nextflow automatically pulls the pipeline code from GitHub and stores it as a cached version. When running the pipeline after this, it will always use the cached version if available - even if the pipeline has been updated since. To make sure that you're running the latest version of the pipeline, make sure that you regularly update the cached version of the pipeline:

```bash
nextflow pull KarchinLab/opencravat-nf
```

### Reproducibility

It is a good idea to specify the pipeline version when running the pipeline on your data. This ensures that a specific version of the pipeline code and software are used when you run your pipeline. If you keep using the same tag, you'll be running the same version of the pipeline, even if there have been changes to the code since.

First, go to the [KarchinLab/opencravat-nf releases page](https://github.com/KarchinLab/opencravat-nf/releases) and find the latest pipeline version - numeric only (eg. `1.3.1`). Then specify this when running the pipeline with `-r` (one hyphen) - eg. `-r 1.3.1`. Of course, you can switch to another version by changing the number after the `-r` flag.

This version number will be logged in reports when you run the pipeline, so that you'll know what you used when you look back in the future.

To further assist in reproducibility, you can use share and reuse [parameter files](#running-the-pipeline) to repeat pipeline runs with the same settings without having to write out a command with every single parameter.

> [!TIP]
> If you wish to share such profile (such as upload as supplementary material for academic publications), make sure to NOT include cluster specific paths to files, nor institutional specific profiles.

## Core Nextflow arguments

> [!NOTE]
> These options are part of Nextflow and use a _single_ hyphen (pipeline parameters use a double-hyphen)

### `-profile`

Use this parameter to choose a configuration profile. Profiles can give configuration presets for different compute environments.

Several generic profiles are bundled with the pipeline which instruct the pipeline to use software packaged using different methods (Docker, Singularity, Podman, Shifter, Charliecloud, Apptainer, Conda) - see below.

> [!IMPORTANT]
> We highly recommend the use of Docker or Singularity containers for full pipeline reproducibility, however when this is not possible, Conda is also supported.

The pipeline also dynamically loads configurations from [https://github.com/nf-core/configs](https://github.com/nf-core/configs) when it runs, making multiple config profiles for various institutional clusters available at run time. For more information and to check if your system is supported, please see the [nf-core/configs documentation](https://github.com/nf-core/configs#documentation).

Note that multiple profiles can be loaded, for example: `-profile test,docker` - the order of arguments is important!
They are loaded in sequence, so later profiles can overwrite earlier profiles.

If `-profile` is not specified, the pipeline will run locally and expect all software to be installed and available on the `PATH`. This is _not_ recommended, since it can lead to different results on different machines dependent on the computer environment.

- `test`
  - A profile with a complete configuration for automated testing
  - Includes links to test data so needs no other parameters
- `docker`
  - A generic configuration profile to be used with [Docker](https://docker.com/)
- `singularity`
  - A generic configuration profile to be used with [Singularity](https://sylabs.io/docs/)
- `podman`
  - A generic configuration profile to be used with [Podman](https://podman.io/)
- `shifter`
  - A generic configuration profile to be used with [Shifter](https://nersc.gitlab.io/development/shifter/how-to-use/)
- `charliecloud`
  - A generic configuration profile to be used with [Charliecloud](https://charliecloud.io/)
- `apptainer`
  - A generic configuration profile to be used with [Apptainer](https://apptainer.org/)
- `wave`
  - A generic configuration profile to enable [Wave](https://seqera.io/wave/) containers. Use together with one of the above (requires Nextflow `24.03.0-edge` or later).
- `conda`
  - A generic configuration profile to be used with [Conda](https://conda.io/docs/). Please only use Conda as a last resort i.e. when it's not possible to run the pipeline with Docker, Singularity, Podman, Shifter, Charliecloud, or Apptainer.

### `-resume`

Specify this when restarting a pipeline. Nextflow will use cached results from any pipeline steps where the inputs are the same, continuing from where it got to previously. For input to be considered the same, not only the names must be identical but the files' contents as well. For more info about this parameter, see [this blog post](https://www.nextflow.io/blog/2019/demystifying-nextflow-resume.html).

You can also supply a run name to resume a specific run: `-resume [run-name]`. Use the `nextflow log` command to show previous run names.

### `-c`

Specify the path to a specific config file (this is a core Nextflow command). See the [nf-core website documentation](https://nf-co.re/usage/configuration) for more information.

## Custom configuration

### Resource requests

Whilst the default requirements set within the pipeline will hopefully work for most people and with most input data, you may find that you want to customise the compute resources that the pipeline requests. Each step in the pipeline has a default set of requirements for number of CPUs, memory and time. For most of the pipeline steps, if the job exits with any of the error codes specified [here](https://github.com/nf-core/rnaseq/blob/4c27ef5610c87db00c3c5a3eed10b1d161abf575/conf/base.config#L18) it will automatically be resubmitted with higher resources request (2 x original, then 3 x original). If it still fails after the third attempt then the pipeline execution is stopped.

To change the resource requests, please see the [max resources](https://nf-co.re/docs/usage/configuration#max-resources) and [tuning workflow resources](https://nf-co.re/docs/usage/configuration#tuning-workflow-resources) section of the nf-core website.

### Custom Containers

In some cases, you may wish to change the container or conda environment used by a pipeline steps for a particular tool. By default, nf-core pipelines use containers and software from the [biocontainers](https://biocontainers.pro/) or [bioconda](https://bioconda.github.io/) projects. However, in some cases the pipeline specified version maybe out of date.

To use a different container from the default container or conda environment specified in a pipeline, please see the [updating tool versions](https://nf-co.re/docs/usage/configuration#updating-tool-versions) section of the nf-core website.

### Custom Tool Arguments

A pipeline might not always support every possible argument or option of a particular tool used in pipeline. Fortunately, nf-core pipelines provide some freedom to users to insert additional parameters that the pipeline does not include by default.

To learn how to provide additional arguments to a particular tool of the pipeline, please see the [customising tool arguments](https://nf-co.re/docs/usage/configuration#customising-tool-arguments) section of the nf-core website.

### nf-core/configs

In most cases, you will only need to create a custom config as a one-off but if you and others within your organisation are likely to be running nf-core pipelines regularly and need to use the same settings regularly it may be a good idea to request that your custom config file is uploaded to the `nf-core/configs` git repository. Before you do this please can you test that the config file works with your pipeline of choice using the `-c` parameter. You can then create a pull request to the `nf-core/configs` repository with the addition of your config file, associated documentation file (see examples in [`nf-core/configs/docs`](https://github.com/nf-core/configs/tree/master/docs)), and amending [`nfcore_custom.config`](https://github.com/nf-core/configs/blob/master/nfcore_custom.config) to include your custom profile.

See the main [Nextflow documentation](https://www.nextflow.io/docs/latest/config.html) for more information about creating your own configuration files.

If you have any questions or issues please send us a message on [Slack](https://nf-co.re/join/slack) on the [`#configs` channel](https://nfcore.slack.com/channels/configs).

## Running in the background

Nextflow handles job submissions and supervises the running jobs. The Nextflow process must run until the pipeline is finished.

The Nextflow `-bg` flag launches Nextflow in the background, detached from your terminal so that the workflow does not stop if you log out of your session. The logs are saved to a file.

Alternatively, you can use `screen` / `tmux` or similar tool to create a detached session which you can log back into at a later time.
Some HPC setups also allow you to run nextflow within a cluster job submitted your job scheduler (from where it submits more jobs).

## Nextflow memory requirements

In some cases, the Nextflow Java virtual machines can start to request a large amount of memory.
We recommend adding the following line to your environment to limit this (typically in `~/.bashrc` or `~./bash_profile`):

```bash
NXF_OPTS='-Xms1g -Xmx4g'
```
