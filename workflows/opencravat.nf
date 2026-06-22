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
    switch (genome) {
        case 'hg38': return ['hg38', 'hg38wgs']
        case 'hg19': return ['hg19']
        case 'hg18': return ['hg18']
        default:     return []
    }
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
    // MODULE: Install OC modules (genome mappers + annotators)
    //
    OPENCRAVAT_SETUP(ch_oc_modules)

    //
    // MODULE: Run annotation — oc run (default) or oc vcfanno (--vcfanno)
    //
    if (params.vcfanno) {
        OPENCRAVAT_VCFANNO(ch_samplesheet, OPENCRAVAT_SETUP.out.modules_dir)
    } else {
        OC_RUN(ch_samplesheet, OPENCRAVAT_SETUP.out.modules_dir)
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
