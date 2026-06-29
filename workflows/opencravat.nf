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
        OPENCRAVAT_SETUP(ch_oc_modules, ch_seed)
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
        OC_RUN(ch_samplesheet, ch_modules_dir)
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
