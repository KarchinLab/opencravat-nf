/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT MODULES / SUBWORKFLOWS / FUNCTIONS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
include { softwareVersionsToYAML } from '../subworkflows/nf-core/utils_nfcore_pipeline'

include { OPENCRAVAT_SETUP       } from '../modules/local/opencravat/setup/main'
include { OPENCRAVAT as OC_BATCH } from '../modules/local/opencravat/main'
include { OPENCRAVAT_MERGEREPORT } from '../modules/local/opencravat/mergereport/main'
include { OPENCRAVAT_VCFANNO     } from '../modules/local/opencravat/vcfanno/main'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    RUN MAIN WORKFLOW
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

// Resolve which OpenCRAVAT module store to download modules from.
//
// OpenCRAVAT's own default (https://store.opencravat.org) is a single origin
// web server. The same content is mirrored as AWS Open Data in two
// region-pinned S3 buckets, which are far faster to pull from cloud compute:
// https://docs.opencravat.org/en/latest/AWS-OpenData.html
//
// Neither mirror sits behind a CDN, so the region does matter. It is resolved
// here on the head node, from the region the run is already configured with,
// rather than probed per-task from the instance metadata service: IMDS is
// blocked under the default Docker bridge networking (hop limit 1), is served
// elsewhere entirely on Fargate, and would add a hang-then-timeout to every
// local, HPC, and non-AWS run -- a lot of failure surface for what is only a
// latency optimisation.
def resolveStoreUrl() {
    def mirrors = [
        'us'     : 'https://opencravat-store-aws.s3.us-east-1.amazonaws.com',
        'eu'     : 'https://opencravat-store-eu-west-2.s3.eu-west-2.amazonaws.com',
        'default': 'https://store.opencravat.org',
    ]
    if (params.oc_store_url) {
        // A shorthand ('us'/'eu'/'default'), else a store URL used verbatim.
        def requested = params.oc_store_url.toString()
        return mirrors.getOrDefault(requested.toLowerCase(), requested)
    }
    def region = nextflow.Nextflow.session.config.navigate('aws.region')
        ?: System.getenv('AWS_REGION')
        ?: System.getenv('AWS_DEFAULT_REGION')
        ?: ''
    return region.toString().startsWith('eu-') ? mirrors.eu : mirrors.us
}

// Map genome assembly names to the OC mapper modules they require
def genomeModules(genome) {
    def modules = [
        hg38: ['hg38', 'hg38wgs'],
        hg19: ['hg19'],
        hg18: ['hg18'],
    ]
    return modules.getOrDefault(genome, [])
}

// Error message when separately published runs would share an output name and
// so publish over each other, else null. The caller raises it: error() thrown
// from a function called inside an operator closure surfaces only as an
// InvocationTargetException, without the message.
def duplicateRunIdsError(ids, mode) {
    def duplicates = ids.countBy { id -> id }.findAll { _id, n -> n > 1 }.keySet()
    return duplicates
        ? "Cannot annotate inputs separately (${mode}): multiple runs resolve to the same " +
          "run id (${duplicates.join(', ')}), so their outputs would overwrite each other. " +
          "Give each row a unique 'label' in the samplesheet."
        : null
}

// The modules in `required` that are not installed in OC modules directory `md`
def missingModules(md, required) {
    return required.findAll { name -> !file("${md}/*/${name}/${name}.yml") }
}

workflow OPENCRAVAT {

    take:
    ch_samplesheet // channel: [ val(meta), path(input) ]
    main:

    //
    // Build the list of OC modules to install
    //
    def reporterModules = params.reports && !params.vcfanno
        ? params.reports.tokenize(',').collect { "${it}reporter" }
        : []

    def ch_oc_modules = ch_samplesheet
        .map { meta, _input -> genomeModules(meta.genome ?: params.genome) }
        .flatten()
        .unique()
        .mix(
            params.annotators
                ? Channel.fromList(params.annotators.tokenize(','))
                : Channel.empty()
        )
        .mix(
            reporterModules
                ? Channel.fromList(reporterModules)
                : Channel.empty()
        )
        .unique()
        .toList()

    ch_oc_modules.subscribe { modules ->
        if (modules.isEmpty()) {
            log.warn 'No OpenCRAVAT modules resolved to install (check --annotators, --reports, --genome) -- OPENCRAVAT_SETUP will only fetch the base module set.'
        }
    }

    //
    // Resolve the modules directory:
    //   - no existing dir                         → run setup from scratch
    //   - existing dir + annotators or lock file  → seed setup from existing dir
    //   - existing dir otherwise                  → use it directly, unless a required
    //                                               genome/reporter module is missing,
    //                                               in which case seed and install just those
    //
    def existing_modules_dir = params.modules_dir ? file(params.modules_dir) : null
    def reuse_modules_dir = existing_modules_dir && !params.annotators && !params.annotator_lock_file
    def ch_install = ch_oc_modules
        .map { mods -> reuse_modules_dir ? missingModules(existing_modules_dir, mods) : mods }
        .filter { mods -> !reuse_modules_dir || mods }

    def store_url = resolveStoreUrl()
    log.info("OpenCRAVAT module store: ${store_url}")
    OPENCRAVAT_SETUP(
        ch_install,
        existing_modules_dir ?: [],
        store_url,
        params.annotator_lock_file ? file(params.annotator_lock_file) : []
    )
    def ch_modules_dir = existing_modules_dir
        ? OPENCRAVAT_SETUP.out.modules_dir.ifEmpty(existing_modules_dir).first()
        : OPENCRAVAT_SETUP.out.modules_dir

    //
    // MODULE: Run annotation — oc run (default) or oc vcfanno (--vcfanno)
    //
    def ch_annotations
    if (params.vcfanno) {
        def ch_vcfanno_input = ch_samplesheet
            .toList()
            .flatMap { rows ->
                def duplicate_error = duplicateRunIdsError(rows.collect { row -> row[0].id }, '--vcfanno')
                if (duplicate_error) {
                    error(duplicate_error)
                }
                rows
            }
        OPENCRAVAT_VCFANNO(ch_vcfanno_input, ch_modules_dir)
        ch_annotations = OPENCRAVAT_VCFANNO.out.vcf
    } else {
        //
        // Compute one merge-label per row (samplesheet 'label' column, or an
        // auto-uniquified input basename), then group rows into --batch_size
        // batches. Every row passes through this single .toList().flatMap()
        // pass -- same validate-inside-the-channel-closure style the logic
        // it replaces already used.
        //
        def ch_batches = ch_samplesheet
            .toList()
            .flatMap { rows ->
                if (rows.isEmpty()) {
                    error(
                        "No input rows found in the samplesheet. Provide at least one input file."
                    )
                }

                // label = explicit samplesheet 'label' column (must be globally
                // unique -- a repeat is a user typo, not ours to silently fix), or
                // the input file's basename, auto-suffixed against every label
                // already claimed until unique (never a hard error -- this is the
                // fallback path precisely because the user didn't ask for a
                // specific name).
                def claimed = [] as Set
                def dupes = [] as Set
                rows.each { meta, _input ->
                    if (meta.label && !claimed.add(meta.label)) dupes << meta.label
                }
                if (dupes) {
                    error(
                        "Duplicate 'label' value(s) in the samplesheet: ${dupes.join(', ')}. " +
                        "Each row's label must be unique."
                    )
                }
                def labeled_rows = rows.collect { meta, input ->
                    def label = meta.label
                    if (!label) {
                        def base = file(input).baseName
                        // Nextflow's script DSL doesn't support `while`, so the search for a
                        // free "<base>-<n>" suffix is a bounded findResult instead: at most
                        // rows.size() rows can ever be claimed, so at most rows.size() distinct
                        // suffixes are ever needed to find one that's free (pigeonhole).
                        label = claimed.contains(base)
                            ? (2..(rows.size() + 1)).findResult { n ->
                                claimed.contains("${base}-${n}") ? null : "${base}-${n}"
                              }
                            : base
                        claimed.add(label)
                        if (label != base) {
                            log.warn(
                                "No 'label' set for input '${input}'; auto-assigned '${label}' " +
                                "(its basename '${base}' collided with another row's label) to keep " +
                                "merged sample IDs unique. Set the samplesheet 'label' column to control this."
                            )
                        }
                    }
                    [ meta + [label: label], input ]
                }

                // --outname names the single final result. Left unset, a
                // single-input samplesheet keeps its own id (indistinguishable
                // from a one-row --batch_size 1 run); only an actual multi-input
                // merge falls back to "combined".
                def final_id = params.outname ?: (rows.size() == 1 ? rows[0][0].id : 'combined')

                def batch_size = params.batch_size ?: labeled_rows.size()
                def batches = labeled_rows.collate(batch_size)
                def multi_batch = batches.size() > 1

                def batch_tuples = batches.withIndex(1).collect { batch, idx ->
                    def genomes = batch.collect { it[0].genome ?: params.genome }.unique()
                    if (genomes.size() > 1) {
                        error(
                            "Cannot batch these inputs into a single OpenCRAVAT run: input rows resolve " +
                            "to different genome assemblies (${genomes.join(', ')}). Make sure --genome " +
                            "and/or the samplesheet's per-row 'genome' column agree so every row in a " +
                            "batch shares one assembly, or lower --batch_size so mismatched rows land in " +
                            "separate batches."
                        )
                    }
                    // An unset format is its own value: oc run would auto-detect it, which
                    // can disagree with rows that force a format.
                    def formats = batch.collect { row -> row[0].format }.unique()
                    if (formats.size() > 1) {
                        error(
                            "Cannot batch these inputs into a single OpenCRAVAT run: input rows have " +
                            "different input formats (${formats.collect { format -> format ?: 'unset' }.join(', ')}). " +
                            "Make sure the samplesheet's per-row 'format' column agrees so every row in a " +
                            "batch shares one format, or lower --batch_size so mismatched rows land in " +
                            "separate batches."
                        )
                    }
                    def batch_meta = [
                        // Not merged (just one batch overall): keep the single final id.
                        // A single-file batch keeps that row's own id (matches the
                        // pipeline's pre-v1.0.0 per-file behavior at --batch_size 1). Only
                        // a genuine multi-file batch has no natural per-row id to reuse.
                        id: !multi_batch ? final_id : (batch.size() == 1 ? batch[0][0].id : "batch${idx}"),
                        final_id: final_id,
                        // A batch's own postaggregators (tagsampler, casecontrol, varmeta,
                        // vcfinfo) can only be deferred to OPENCRAVAT_MERGEREPORT when a real
                        // multi-database merge is actually going to follow -- 'oc util
                        // mergesqlite' refuses fewer than 2 input databases, so a lone batch
                        // (multi_batch false) has nowhere else to compute them.
                        skip_postaggregator: multi_batch && params.merge,
                        // Only meaningful (non-null) for a single-file batch: the label
                        // OPENCRAVAT_MERGEREPORT passes as mergesqlite's 'path:label' suffix.
                        // Multi-file batches already disambiguated internally (OPENCRAVAT's
                        // own per-file relabeling), so they need no label at merge time.
                        // Carries the input's last extension so it matches the
                        // '<label>.<ext>' prefix a multi-file batch's oc run produces --
                        // a row gets the same sample IDs whichever kind of batch it lands in.
                        merge_label: batch.size() == 1 ? "${batch[0][0].label}.${file(batch[0][1]).extension}" : null,
                    ]
                    if (genomes[0]) batch_meta.genome = genomes[0]
                    if (formats[0]) batch_meta.format = formats[0]
                    def labels = batch.collect { it[0].label }
                    [ batch_meta, batch.collect { it[1] }, labels ]
                }
                // With --merge false each batch is published under its own id.
                if (multi_batch && !params.merge) {
                    def duplicate_error = duplicateRunIdsError(batch_tuples.collect { tuple -> tuple[0].id }, '--merge false')
                    if (duplicate_error) {
                        error(duplicate_error)
                    }
                }
                batch_tuples
            }

        OC_BATCH(ch_batches, ch_modules_dir)

        //
        // Finalize: merge every batch's output into one result (--merge true,
        // default) or report on each batch independently (--merge false).
        // Either way, OPENCRAVAT_MERGEREPORT is what actually generates
        // reports now -- OC_BATCH only ever produces sqlite.
        //
        def ch_merged_sqlite = OC_BATCH.out.sqlite
            .map { meta, sqlite -> [ meta.final_id, sqlite, meta.merge_label ] }
            .toList()
            .map { rows -> [ [id: rows[0][0]], rows.collect { it[1] }, rows.collect { it[2] } ] }
        def ch_percall_sqlite = OC_BATCH.out.sqlite
            .map { meta, sqlite -> [ meta, [ sqlite ], [ meta.merge_label ] ] }
        def ch_mergereport_input = params.merge ? ch_merged_sqlite : ch_percall_sqlite

        def ch_report_filter = params.report_filter
            ? Channel.value(file(params.report_filter))
            : Channel.value([])

        OPENCRAVAT_MERGEREPORT(ch_mergereport_input, ch_modules_dir, ch_report_filter)

        // A batch's own sqlite is superseded by the merged result when a real
        // multi-database merge follows (meta.skip_postaggregator), so it isn't published.
        ch_annotations = OC_BATCH.out.sqlite
            .filter { meta, _sqlite -> !meta.skip_postaggregator }
            .mix(
                OPENCRAVAT_MERGEREPORT.out.sqlite,
                OPENCRAVAT_MERGEREPORT.out.tsv_reports,
                OPENCRAVAT_MERGEREPORT.out.vcf_reports,
                OPENCRAVAT_MERGEREPORT.out.excel_reports
            )
    }

    //
    // Collate and save software versions
    //
    Channel.topic("versions")
        .distinct()
        .map { process, tool, version ->
            [ process[process.lastIndexOf(':')+1..-1], "  ${tool}: ${version}" ]
        }
        .groupTuple(by:0)
        .map { process, tool_versions ->
            tool_versions.unique().sort()
            "${process}:\n${tool_versions.join('\n')}"
        }
        .mix(softwareVersionsToYAML(Channel.empty()))
        .collectFile(
            name: 'opencravat_software_versions.yml',
            sort: true,
            newLine: true
        ).set { ch_collated_versions }


    emit:
    annotations = ch_annotations                       // channel: [ val(meta), path(sqlite/report/vcf) ]
    modules_dir = OPENCRAVAT_SETUP.out.modules_dir     // channel: path(oc-modules)
    module_lock = OPENCRAVAT_SETUP.out.lock            // channel: path(oc-modules.lock.json)
    versions    = ch_collated_versions                 // channel: path(versions.yml)

}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    THE END
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
