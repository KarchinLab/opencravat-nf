process OPENCRAVAT {
    tag "$meta.id"
    label 'process_single'

    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/open-cravat:3.2.3--pyhdfd78af_0':
        'docker.io/karchinlab/opencravat:3.2.3' }"

    input:
    // Staged under input/, not the work dir directly: `oc run -d .` writes
    // its output sqlite there by run name, and a same-named input would be
    // overwritten through the symlink otherwise.
    tuple val(meta), path(vcfs, stageAs: 'input/*'), val(labels)
    path modules_dir // optional: pre-installed OC modules directory; pass [] to use container default

    output:
    tuple val(meta), path("*.sqlite"), emit: sqlite
    tuple val(task.process), val('opencravat'), eval('oc version'), emit: versions, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    // Nextflow can collapse a single-element path(...) value to a bare Path
    // instead of a List (seen in nf-test unit tests). Normalize so
    // .size()/.transpose()/.join() below are safe either way.
    def vcf_list = vcfs instanceof List ? vcfs : [vcfs]
    def label_list = labels instanceof List ? labels : [labels]
    def args = task.ext.args ?: ''
    // meta.id (and therefore prefix, when not overridden by task.ext.prefix) comes
    // from the samplesheet's runname column or an input filename's basename -- a
    // plain string, not a `path`-typed input, so it never gets Nextflow's automatic
    // interpolation escaping. Escape.cli() guards -n against the same
    // space/shell-metacharacter breakage that input_files below guards against.
    def prefix = nextflow.util.Escape.cli(task.ext.prefix ?: "${meta.id}")
    def md_env = modules_dir ? "export OPENCRAVAT_MD=\$PWD/${modules_dir}" : ""
    // Reports run downstream in OPENCRAVAT_MERGEREPORT; this process only
    // produces sqlite. Postaggregators defer there too, but only when a
    // real merge (>=2 dbs) follows (meta.skip_postaggregator) - otherwise they run here.
    def skip_arg = meta.skip_postaggregator ? '--skip postaggregator' : ''
    // OpenCRAVAT prefixes sample_id by each file's OS basename when a batch
    // has >1 file (cravat_convert.py) - collision-prone across directories,
    // so inputs are relabeled first. The extension is kept because oc run only
    // decompresses inputs ending in .gz, and the workflow's single-file
    // merge_label appends the same extension so both batch kinds name a row's
    // samples '<label>.<ext>__<sample id>'.
    def multi_file = vcf_list.size() > 1
    def relabeled = multi_file
        ? [vcf_list, label_list].transpose().collect { vcf, label ->
            // vcf.name includes the staged "input/" prefix here, unlike
            // vcf.baseName -- don't reconstruct the extension via substring.
            def ext = ".${vcf.extension}"
            "relabeled/${label}${ext}"
          }
        : vcf_list
    def relabel_cmds = multi_file
        ? (['mkdir -p relabeled'] + [vcf_list, relabeled].transpose().collect { vcf, staged ->
            "ln -s \"\$PWD/${vcf}\" \"${staged}\""
          }).join('\n    ')
        : ''
    // relabeled is either vcf_list itself (single-file batch: real Path objects,
    // built into the command string by hand so it skips Nextflow's automatic
    // interpolation escaping -- Escape.path() replaces that) or our own
    // already-quoted "relabeled/..." strings (multi-file batch).
    def input_files = multi_file
        ? relabeled.join(' ')
        : relabeled.collect { nextflow.util.Escape.path(it) }.join(' ')
    """
    ${md_env}
    ${relabel_cmds}
    oc run -d . \\
        $args \\
        $skip_arg \\
        --mp $task.cpus \\
        -n ${prefix} \\
        $input_files
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}.sqlite
    """
}
