// TODO nf-core: If in doubt look at other nf-core/modules to see how we are doing things! :)
//               https://github.com/nf-core/modules/tree/master/modules/nf-core/
//               You can also ask for help via your pull request or on the #modules channel on the nf-core Slack workspace:
//               https://nf-co.re/join
// TODO nf-core: A module file SHOULD only define input and output files as command-line parameters.
//               All other parameters MUST be provided using the "task.ext" directive, see here:
//               https://www.nextflow.io/docs/latest/process.html#ext
//               where "task.ext" is a string.
//               Any parameters that need to be evaluated in the context of a particular sample
//               e.g. single-end/paired-end data MUST also be defined and evaluated appropriately.
// TODO nf-core: Software that can be piped together SHOULD be added to separate module files
//               unless there is a run-time, storage advantage in implementing in this way
//               e.g. it's ok to have a single module for bwa to output BAM instead of SAM:
//                 bwa mem | samtools view -B -T ref.fasta
// TODO nf-core: Optional inputs are not currently supported by Nextflow. However, using an empty
//               list (`[]`) instead of a file can be used to work around this issue.

process OPENCRAVAT {
    tag "$meta.id"
    label 'process_single'

    // TODO nf-core: See section in main README for further information regarding finding and adding container addresses to the section below.
    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/open-cravat:3.2.3--pyhdfd78af_0':
        'docker.io/karchinlab/opencravat:3.2.3' }"

    input:
    // Inputs are staged under input/ rather than directly into the work dir.
    // `oc run -d .` writes its reports (e.g. <prefix>.vcf from vcfreporter)
    // into the current directory using the run name; if an input file were
    // staged there under a colliding name, that write would go straight
    // through the symlink into the source file. Keeping inputs in their own
    // subdirectory rules that out regardless of run/prefix naming.
    tuple val(meta), path(vcfs, stageAs: 'input/*')
    path modules_dir // optional: pre-installed OC modules directory; pass [] to use container default
    path report_filter // optional: OpenCRAVAT filter JSON DSL file, applied when generating reports; pass [] to disable

    output:
    tuple val(meta), path("*.sqlite"),      emit: sqlite
    tuple val(meta), path("*.variant.tsv"), optional: true, emit: tsv_reports
    tuple val(meta), path("*.vcf"),         optional: true, emit: vcf_reports
    tuple val(meta), path("*.xlsx"),        optional: true, emit: excel_reports
    tuple val(task.process), val('opencravat'), eval('oc version'), emit: versions, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    // meta.id (and therefore prefix, when not overridden by task.ext.prefix) comes
    // from the samplesheet's runname column or an input filename's basename -- a
    // plain string, not a `path`-typed input, so it never gets Nextflow's automatic
    // interpolation escaping. Escape.cli() guards -n against the same
    // space/shell-metacharacter breakage that input_files below guards against.
    def prefix = nextflow.util.Escape.cli(task.ext.prefix ?: "${meta.id}")
    def md_env = modules_dir ? "export OPENCRAVAT_MD=\$PWD/${modules_dir}" : ""
    // Nextflow collapses a single-element List<Path> input to a scalar Path when
    // binding it to the script variable. Path implements Iterable<Path> over its
    // own path segments, so vcfs.join(' ') on a lone file silently joined "input"
    // and the filename as two bogus tokens instead of one real path -- oc run then
    // got handed a bare directory and a nonexistent top-level filename, produced
    // an empty result, and still exited 0. Force list semantics unconditionally.
    // Escape.path() (the same escaping Nextflow applies automatically when a path
    // variable is interpolated directly, e.g. bare "$vcf") guards against that same
    // gap reappearing for filenames containing spaces or other shell metacharacters
    // now that we've built a plain string ourselves via join().
    def input_files = (vcfs instanceof List ? vcfs : [vcfs]).collect { nextflow.util.Escape.path(it) }.join(' ')
    def filter_arg = report_filter ? "-f ${report_filter}" : ''
    """
    ${md_env}
    oc run -d . \\
        $args \\
        $filter_arg \\
        --mp $task.cpus \\
        -n ${prefix} \\
        $input_files
    """

    stub:
    def args = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}.sqlite
    """
}
