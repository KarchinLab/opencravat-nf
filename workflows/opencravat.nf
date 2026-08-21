/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT MODULES / SUBWORKFLOWS / FUNCTIONS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
include { paramsSummaryMap       } from 'plugin/nf-schema'
include { softwareVersionsToYAML } from '../subworkflows/nf-core/utils_nfcore_pipeline'
include { methodsDescriptionText } from '../subworkflows/local/utils_nfcore_opencravat_pipeline'

include { OPENCRAVAT_SETUP   } from '../modules/local/opencravat/setup/main'
include { OPENCRAVAT as OC_RUN } from '../modules/local/opencravat/main'
include { OPENCRAVAT_VCFANNO } from '../modules/local/opencravat/vcfanno/main'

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

    //
    // Resolve the modules directory:
    //   - existing dir + no new annotators → use it directly, skip setup
    //   - existing dir + new annotators    → seed setup from existing dir
    //   - no existing dir                  → run setup from scratch
    //
    def run_setup = !params.modules_dir || params.annotators || params.annotator_lock_file
    def ch_modules_dir

    if (run_setup) {
        def ch_seed = params.modules_dir
            ? Channel.value(file(params.modules_dir))
            : Channel.value([])
        def store_url = resolveStoreUrl()
        log.info("OpenCRAVAT module store: ${store_url}")
        OPENCRAVAT_SETUP(ch_oc_modules, ch_seed, Channel.value(store_url))
        ch_modules_dir = OPENCRAVAT_SETUP.out.modules_dir
    } else {
        ch_modules_dir = Channel.value(file(params.modules_dir))
    }

    //
    // MODULE: Run annotation — oc run (default) or oc vcfanno (--vcfanno)
    //
    if (params.vcfanno) {
        OPENCRAVAT_VCFANNO(ch_samplesheet, ch_modules_dir)
    } else {
        //
        // Build the oc-run input channel. oc run natively accepts multiple input
        // files in a single invocation, so by default (--splitruns false) every
        // row is combined into one merged run named by --outname. Pass
        // --splitruns to instead annotate each row separately, as its own
        // parallel oc-run invocation (the pipeline's original behavior).
        //
        def ch_oc_input = params.splitruns
            ? ch_samplesheet.map { meta, input -> [ meta, [ input ] ] }
            : ch_samplesheet
                .toList()
                .map { rows ->
                    if (rows.isEmpty()) {
                        error(
                            "No input rows found in the samplesheet. Provide at least one input file."
                        )
                    }
                    def genomes = rows.collect { it[0].genome ?: params.genome }.unique()
                    if (genomes.size() > 1) {
                        error(
                            "Cannot merge inputs into a single OpenCRAVAT run (--splitruns is false, the default): " +
                            "input rows resolve to different genome assemblies (${genomes.join(', ')}). " +
                            "Make sure --genome and/or the samplesheet's per-row 'genome' column agree so all " +
                            "rows share one assembly, or pass --splitruns true to annotate each input file separately."
                        )
                    }
                    // --outname names the merged run explicitly. Left unset, a single merged
                    // input keeps its own id (indistinguishable from --splitruns for one file);
                    // only an actual multi-file merge falls back to "combined".
                    def id = params.outname ?: (rows.size() == 1 ? rows[0][0].id : 'combined')
                    def merged_meta = [ id: id ]
                    if (genomes[0]) merged_meta.genome = genomes[0]
                    [ merged_meta, rows.collect { it[1] } ]
                }

        def ch_report_filter = params.report_filter
            ? Channel.value(file(params.report_filter))
            : Channel.value([])

        OC_RUN(ch_oc_input, ch_modules_dir, ch_report_filter)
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
            storeDir: "${params.outdir}/pipeline_info",
            name:  'opencravat_software_'  + 'versions.yml',
            sort: true,
            newLine: true
        ).set { ch_collated_versions }


    emit:
    versions       = ch_collated_versions        // channel: [ path(versions.yml) ]

}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    THE END
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
