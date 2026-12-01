//
// Subworkflow with functionality specific to the KarchinLab/opencravat-nf pipeline
//

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT FUNCTIONS / MODULES / SUBWORKFLOWS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

include { UTILS_NFSCHEMA_PLUGIN     } from '../../nf-core/utils_nfschema_plugin'
include { paramsSummaryMap          } from 'plugin/nf-schema'
include { samplesheetToList         } from 'plugin/nf-schema'
include { completionEmail           } from '../../nf-core/utils_nfcore_pipeline'
include { completionSummary         } from '../../nf-core/utils_nfcore_pipeline'
include { UTILS_NFCORE_PIPELINE     } from '../../nf-core/utils_nfcore_pipeline'
include { UTILS_NEXTFLOW_PIPELINE   } from '../../nf-core/utils_nextflow_pipeline'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    SUBWORKFLOW TO INITIALISE PIPELINE
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow PIPELINE_INITIALISATION {

    take:
    version           // boolean: Display version and exit
    validate_params   // boolean: Boolean whether to validate parameters against the schema at runtime
    monochrome_logs   // boolean: Do not use coloured log outputs
    nextflow_cli_args //   array: List of positional nextflow CLI args
    outdir            //  string: The output directory where the results will be saved
    input             //  string: Path to input samplesheet
    help              // boolean: Display help message and exit
    help_full         // boolean: Show the full help message
    show_hidden       // boolean: Show hidden parameters in the help message

    main:

    ch_versions = channel.empty()

    //
    // Print version and exit if required and dump pipeline parameters to JSON file
    //
    UTILS_NEXTFLOW_PIPELINE (
        version,
        true,
        outdir,
        workflow.profile.tokenize(',').intersect(['conda', 'mamba']).size() >= 1
    )

    //
    // Validate parameters and generate parameter summary to stdout
    //
    command = "nextflow run ${workflow.manifest.name} -profile <docker/singularity/.../institute> --input samplesheet.csv --outdir <OUTDIR>"

    UTILS_NFSCHEMA_PLUGIN (
        workflow,
        validate_params,
        null,
        help,
        help_full,
        show_hidden,
        "",
        "",
        command,
        null
    )

    //
    // Check config provided to the pipeline
    //
    UTILS_NFCORE_PIPELINE (
        nextflow_cli_args
    )

    //
    // Custom validation for pipeline parameters
    //
    validateInputParameters()

    //
    // Create channel from input file provided through params.input
    //

    if (params.input_format == 'sarek') {
        // sarek writes VCF paths as "${params.outdir}/variant_calling/..." (the raw
        // outdir string from the sarek run, which may be relative or absolute). The CSV
        // lives at "${params.outdir}/csv/variantcalled.csv", so both paths share the same
        // outdir prefix. We recover the absolute outdir via file(params.input).parent.parent,
        // then strip the outdir prefix from the VCF path by finding "/variant_calling/"
        // and resolving the remainder against abs_outdir.
        def abs_outdir = file(params.input).toAbsolutePath().normalize().parent.parent
        channel
            .fromPath(params.input)
            .splitCsv(header: true)
            .map { row ->
                // variantcalled.csv has one row per (sample, variantcaller), so the caller
                // must be part of the id or --splitruns outputs would overwrite each other.
                def sample_id = (row.patient == row.sample) ? row.sample : "${row.patient}_${row.sample}"
                def id = "${sample_id}_${row.variantcaller}"
                def vcf
                if (row.vcf.startsWith('/') || row.vcf.contains('://')) {
                    vcf = file(row.vcf, checkIfExists: true)
                } else {
                    def idx = row.vcf.indexOf('/variant_calling/')
                    if (idx < 0) error "Cannot resolve sarek VCF path (no '/variant_calling/' component): ${row.vcf}"
                    vcf = file(abs_outdir.resolve(row.vcf.substring(idx + 1)), checkIfExists: true)
                }
                def meta = [id: id, format: 'vcf']
                [ meta, vcf ]
            }
            .set { ch_samplesheet }
    } else if (params.input_format == 'raredisease') {
        // nf-core/raredisease writes one case-level (joint-genotyped) SNV VCF per
        // case at call_snv/genome/<case_id>_snv.vcf.gz. --input is the outdir.
        channel
            .fromPath("${params.input}/call_snv/genome/*_snv.vcf.gz", checkIfExists: true)
            .map { vcf ->
                def case_id = vcf.name.replaceAll('_snv\\.vcf\\.gz$', '')
                [ [id: case_id, format: 'vcf'], vcf ]
            }
            .set { ch_samplesheet }
    } else if (params.input_format == 'oncoanalyser') {
        // nf-core/oncoanalyser writes the best somatic SNV/indel VCF per group at
        // <group_id>/purple/<tumor_dna_id>.purple.somatic.vcf.gz. --input is the outdir.
        channel
            .fromPath("${params.input}/*/purple/*.purple.somatic.vcf.gz", checkIfExists: true)
            .map { vcf ->
                def tumor_id = vcf.name.replaceAll('\\.purple\\.somatic\\.vcf\\.gz$', '')
                [ [id: tumor_id, format: 'vcf'], vcf ]
            }
            .set { ch_samplesheet }
    } else if (params.input_format == 'exomiser') {
        // Exomiser writes one prioritised VCF per sample to its results directory as
        // <outputFileName>.vcf.gz (tabix-indexed) when the analysis enables VCF output
        // (outputFormats: [VCF]). --input is that results directory. Exomiser's default
        // outputFileName is "<input-vcf-name>-exomiser", so a trailing "-exomiser" is
        // stripped from the id to keep output names clean.
        channel
            .fromPath("${params.input}/*.vcf.gz", checkIfExists: true)
            .map { vcf ->
                def id = vcf.name.replaceAll('(-exomiser)?\\.vcf\\.gz$', '')
                [ [id: id, format: 'vcf'], vcf ]
            }
            .set { ch_samplesheet }
    } else {
        channel
            .fromList(samplesheetToList(params.input, "${projectDir}/assets/schema_input.json"))
            .map { row ->
                def input_file = row[0]
                def genome     = row[1]
                def label      = row[2]
                def format     = row[3]
                // Strip a trailing .gz before the extension, so s.vcf.gz becomes s (not s.vcf)
                // while test.hg38.vcf still becomes test.hg38.
                def id = label ?: file(input_file).name.replaceFirst(/\.gz$/, '').replaceFirst(/\.[^.]*$/, '')
                def meta = [id: id]
                if (genome) meta.genome = genome
                if (label) meta.label = label
                if (format) meta.format = format
                [ meta, file(input_file) ]
            }
            .set { ch_samplesheet }
    }

    emit:
    samplesheet = ch_samplesheet
    versions    = ch_versions
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    SUBWORKFLOW FOR PIPELINE COMPLETION
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow PIPELINE_COMPLETION {

    take:
    email           //  string: email address
    email_on_fail   //  string: email address sent on pipeline failure
    plaintext_email // boolean: Send plain-text email instead of HTML
    outdir          //    path: Path to output directory where results will be published
    monochrome_logs // boolean: Disable ANSI colour codes in log output
    hook_url        //  string: hook URL for notifications

    main:
    summary_params = paramsSummaryMap(parameters_schema: "nextflow_schema.json")

    //
    // Completion email and summary
    //
    workflow.onComplete {
        if (email || email_on_fail) {
            completionEmail(
                summary_params,
                email,
                email_on_fail,
                plaintext_email,
                outdir,
                monochrome_logs,
                []
            )
        }

        completionSummary(monochrome_logs)
    }

    workflow.onError {
        log.error "Pipeline failed. Please refer to troubleshooting docs: https://nf-co.re/docs/usage/troubleshooting"
    }
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    FUNCTIONS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
//
// Check and validate pipeline parameters
//
def validateInputParameters() {
    if (params.annotators && params.annotator_lock_file) {
        error("--annotators and --annotator_lock_file are mutually exclusive. Please provide only one.")
    }
    if (params.annotator_lock_file) {
        def lock = file(params.annotator_lock_file)
        def entries
        try {
            entries = new groovy.json.JsonSlurper().parseText(lock.text)
        } catch (Exception e) {
            error("--annotator_lock_file ${lock} is not valid JSON: ${e.message}")
        }
        if (!(entries instanceof List) || !entries.every { m -> m instanceof Map && m.name && m.version }) {
            error("--annotator_lock_file ${lock} must be a JSON array of {name, version, type} objects, as written by `oc module freeze`.")
        }
        if (!entries.any { m -> m.type == 'annotator' }) {
            error("--annotator_lock_file ${lock} lists no modules of type 'annotator'.")
        }
    }
    if (params.report_filter && !params.reports) {
        error("--report_filter requires --reports: the filter is applied when reports are generated from the annotated result.")
    }
    if (params.report_filter && params.vcfanno) {
        error("--report_filter is not supported with --vcfanno (fast VCF-only mode produces no SQLite result to filter reports from).")
    }
    if (params.reports && params.vcfanno) {
        error("--reports is not supported with --vcfanno (fast VCF-only mode produces no SQLite result to generate reports from).")
    }
    if (params.input_format in ['raredisease', 'oncoanalyser', 'exomiser']) {
        if (!file(params.input).isDirectory()) {
            error("--input must be the pipeline output directory when --input_format is '${params.input_format}'")
        }
    }
    if (params.batch_size < 0) {
        error("--batch_size must be 0 (single batch) or a positive integer.")
    }
}
