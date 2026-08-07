#!/usr/bin/env bash
#
# prepare_brca_pilot.sh
#
# Build a samplesheet.csv + per-sample VCFs for the "TCGA BRCA n=50" opencravat-nf
# pilot (OC-813), from the public MC3 pan-cancer somatic MAF.
#
# What this does NOT do: download the MC3 MAF for you. It is distributed via
# Synapse (syn7824274, "mc3.v0.2.8.PUBLIC.maf.gz") and linked from
# https://gdc.cancer.gov/about-data/publications/mc3-2017 — grab it yourself
# (a free Synapse account is enough, this file is open-access, no dbGaP needed)
# and pass its path with --maf-file.
#
# Requires on PATH:
#   - curl, python3            (cBioPortal case list + MAF filtering)
#   - maf2vcf.pl                from https://github.com/mskcc/vcf2maf
#   - samtools, tabix           (used internally by maf2vcf.pl)
#   - a GRCh37/hg19 reference FASTA, indexed with `samtools faidx`
#     (MC3 calls are on GRCh37 — check the MAF's NCBI_Build column yourself
#     before trusting this; the pipeline must then be run with --genome hg19)
#
# Usage:
#   scripts/prepare_brca_pilot.sh \
#     --maf-file /path/to/mc3.v0.2.8.PUBLIC.maf.gz \
#     --ref-fasta /path/to/Homo_sapiens.GRCh37.fa
#
# Output (default --outdir data/brca_pilot, already gitignored via /data/):
#   data/brca_pilot/selected_barcodes.txt   - the 50 chosen tumor barcodes (seeded, reproducible)
#   data/brca_pilot/subset.maf              - MC3 rows for those barcodes, FILTER=PASS only
#   data/brca_pilot/vcf/*.vcf                - one VCF per tumor sample, from maf2vcf.pl
#   data/brca_pilot/samplesheet.csv          - ready for `--input`

set -euo pipefail

# ---- defaults ----------------------------------------------------------
N=50
SEED=42
OUTDIR="data/brca_pilot"
CBIOPORTAL_STUDY="brca_tcga_pan_can_atlas_2018"
MAF_FILE=""
REF_FASTA=""

usage() { sed -n '2,32p' "$0"; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --maf-file) MAF_FILE="$2"; shift 2 ;;
    --ref-fasta) REF_FASTA="$2"; shift 2 ;;
    --n) N="$2"; shift 2 ;;
    --seed) SEED="$2"; shift 2 ;;
    --outdir) OUTDIR="$2"; shift 2 ;;
    --cbioportal-study) CBIOPORTAL_STUDY="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "Unknown argument: $1" >&2; usage ;;
  esac
done

[[ -n "$MAF_FILE" ]] || { echo "ERROR: --maf-file is required" >&2; usage; }
[[ -n "$REF_FASTA" ]] || { echo "ERROR: --ref-fasta is required" >&2; usage; }
[[ -f "$MAF_FILE" ]] || { echo "ERROR: not found: $MAF_FILE" >&2; exit 1; }
[[ -f "$REF_FASTA" ]] || { echo "ERROR: not found: $REF_FASTA" >&2; exit 1; }

for tool in curl python3 maf2vcf.pl samtools tabix; do
  command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: required tool not on PATH: $tool" >&2; exit 1; }
done
# `git clone`ing mskcc/vcf2maf does not preserve the executable bit on
# maf2vcf.pl, so a fresh checkout on PATH can resolve via `command -v`
# but still fail to exec. Fix it up if we can.
MAF2VCF_PATH="$(command -v maf2vcf.pl)"
[[ -x "$MAF2VCF_PATH" ]] || chmod +x "$MAF2VCF_PATH" 2>/dev/null || true

mkdir -p "$OUTDIR"

# ---- 1. BRCA sample list from cBioPortal (public REST API) -------------
echo "[1/5] Fetching TCGA-BRCA sample list from cBioPortal (${CBIOPORTAL_STUDY})..."
curl -sf "https://www.cbioportal.org/api/studies/${CBIOPORTAL_STUDY}/samples?pageSize=10000&pageNumber=0" \
  -o "${OUTDIR}/cbioportal_samples.json" \
  || { echo "ERROR: could not fetch samples for study '${CBIOPORTAL_STUDY}' — check --cbioportal-study" >&2; exit 1; }

python3 -c "
import json
with open('${OUTDIR}/cbioportal_samples.json') as f:
    samples = json.load(f)
sample_ids = [s['sampleId'] for s in samples]
if not sample_ids:
    raise SystemExit('ERROR: cBioPortal returned zero samples — check --cbioportal-study')
with open('${OUTDIR}/brca_sample_ids.txt', 'w') as out:
    out.write('\n'.join(sample_ids) + '\n')
print(f'  {len(sample_ids)} BRCA sample IDs')
"

# ---- 2. Intersect with MC3, pick N with a fixed seed --------------------
echo "[2/5] Scanning MC3 MAF for matching PASS barcodes (this reads the whole file, be patient)..."
python3 - "$MAF_FILE" "$OUTDIR" "$N" "$SEED" <<'PYEOF'
import csv, gzip, random, sys

maf_file, outdir, n, seed = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])

with open(f"{outdir}/brca_sample_ids.txt") as f:
    # cBioPortal sample IDs look like TCGA-A1-A0SB-01; MC3 barcodes carry extra
    # plate/center suffix (TCGA-A1-A0SB-01A-11D-A142-09). Match on the shared
    # patient+sample prefix (first 15 chars).
    wanted_prefixes = {line.strip()[:15] for line in f if line.strip()}

opener = gzip.open if maf_file.endswith(".gz") else open
header = None
build_seen = set()
by_prefix = {}  # prefix -> full Tumor_Sample_Barcode (first PASS occurrence)

with opener(maf_file, "rt") as f:
    # MC3 has a few '#'-prefixed comment lines before the real header
    pos = f.tell()
    line = f.readline()
    while line.startswith("#"):
        pos = f.tell()
        line = f.readline()
    header = line.rstrip("\n").split("\t")
    idx = {name: i for i, name in enumerate(header)}
    for col in ("Tumor_Sample_Barcode", "FILTER", "NCBI_Build"):
        if col not in idx:
            sys.exit(f"ERROR: expected column '{col}' not found in MAF header")

    reader = csv.reader(f, delimiter="\t")
    for row in reader:
        if not row or len(row) <= idx["Tumor_Sample_Barcode"]:
            continue
        build_seen.add(row[idx["NCBI_Build"]])
        if row[idx["FILTER"]] != "PASS":
            continue
        barcode = row[idx["Tumor_Sample_Barcode"]]
        prefix = barcode[:15]
        if prefix in wanted_prefixes and prefix not in by_prefix:
            by_prefix[prefix] = barcode

if build_seen - {"GRCh37"}:
    print(f"  WARNING: MAF NCBI_Build column contains {build_seen}, not just GRCh37 — "
          f"verify genome build before using --genome hg19", file=sys.stderr)

available = sorted(by_prefix.values())
print(f"  {len(available)} BRCA barcodes with >=1 PASS call found in MAF")
if len(available) < n:
    sys.exit(f"ERROR: only {len(available)} available, need {n}")

random.seed(seed)
selected = sorted(random.sample(available, n))

with open(f"{outdir}/selected_barcodes.txt", "w") as out:
    out.write("\n".join(selected) + "\n")
print(f"  wrote {n} selected barcodes (seed={seed}) to {outdir}/selected_barcodes.txt")
PYEOF

# ---- 3. Extract the PASS rows for just the selected barcodes ------------
echo "[3/5] Extracting PASS rows for selected barcodes into subset.maf..."
python3 - "$MAF_FILE" "$OUTDIR" <<'PYEOF'
import csv, gzip, sys

maf_file, outdir = sys.argv[1], sys.argv[2]

with open(f"{outdir}/selected_barcodes.txt") as f:
    selected = {line.strip() for line in f if line.strip()}

opener = gzip.open if maf_file.endswith(".gz") else open
with opener(maf_file, "rt") as fin, open(f"{outdir}/subset.maf", "w", newline="") as fout:
    line = fin.readline()
    while line.startswith("#"):
        line = fin.readline()
    header = line.rstrip("\n").split("\t")
    idx = {name: i for i, name in enumerate(header)}
    writer = csv.writer(fout, delimiter="\t", lineterminator="\n")
    writer.writerow(header)

    reader = csv.reader(fin, delimiter="\t")
    n_written = 0
    for row in reader:
        if not row or len(row) <= idx["Tumor_Sample_Barcode"]:
            continue
        if row[idx["FILTER"]] != "PASS":
            continue
        if row[idx["Tumor_Sample_Barcode"]] in selected:
            writer.writerow(row)
            n_written += 1
    print(f"  wrote {n_written} variant rows to {outdir}/subset.maf")
PYEOF

# ---- 4. MAF -> per-sample VCFs -------------------------------------------
echo "[4/5] Converting subset.maf to per-sample VCFs (maf2vcf.pl)..."
rm -rf "${OUTDIR}/vcf"
mkdir -p "${OUTDIR}/vcf"
maf2vcf.pl \
  --input-maf "${OUTDIR}/subset.maf" \
  --output-dir "${OUTDIR}/vcf" \
  --ref-fasta "$REF_FASTA" \
  --per-tn-vcfs

# ---- 5. samplesheet.csv --------------------------------------------------
echo "[5/5] Writing samplesheet.csv..."
{
  echo "input,genome,runname,format"
  # maf2vcf.pl --per-tn-vcfs also writes one merged multi-sample VCF named
  # after the input MAF (subset.vcf) alongside the per-pair ones — skip it.
  find "${OUTDIR}/vcf" -maxdepth 1 -name '*_vs_*.vcf' | sort | while read -r vcf; do
    runname="$(basename "$vcf" .vcf)"
    echo "$(realpath "$vcf"),hg19,${runname},vcf"
  done
} > "${OUTDIR}/samplesheet.csv"

n_rows=$(($(wc -l < "${OUTDIR}/samplesheet.csv") - 1))
echo ""
echo "Done. ${n_rows} samples in ${OUTDIR}/samplesheet.csv"
echo ""
echo "Next:"
echo "  nextflow run main.nf -stub -profile docker --input ${OUTDIR}/samplesheet.csv --genome hg19 --outdir results/brca_pilot_stub"
echo "  nextflow run main.nf -profile docker --input ${OUTDIR}/samplesheet.csv --genome hg19 \\"
echo "    --annotators clinvar,cosmic,cgc,dbsnp,gnomad --reports vcf,tsv,excel --outdir results/brca_pilot"
