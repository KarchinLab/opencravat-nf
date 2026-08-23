process OPENCRAVAT_MERGEREPORT {
    tag "$meta.id"
    label 'process_single'

    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/open-cravat:3.1.1--pyhdfd78af_0':
        'docker.io/karchinlab/opencravat:3.1.1' }"

    input:
    // sqlites/labels: one entry per upstream OC_BATCH output being finalized
    // together. A single entry means nothing needs merging (either
    // --merge false, one batch per call, or --batch_size produced only one
    // batch overall) - 'oc util mergesqlite' itself refuses fewer than 2
    // paths, so that case skips straight to reporting. A label is only
    // non-null for a batch that held exactly one input file (see
    // OPENCRAVAT's own relabeling for multi-file batches) and becomes that
    // db's 'path:label' suffix, so sample_id collisions across batches are
    // caught and disambiguated at merge time.
    tuple val(meta), path(sqlites, stageAs: 'batches/*'), val(labels)
    path modules_dir // optional: pre-installed OC modules directory; pass [] to use container default
    path report_filter // optional: OpenCRAVAT filter JSON DSL file, applied when generating reports; pass [] to disable
    path casecontrol_cohorts // optional: cohorts file for the casecontrol postaggregator's module option; pass [] to disable

    output:
    // No merge happened (single input db): the sqlite was already
    // published by OC_BATCH, so this process doesn't re-emit/re-publish a
    // redundant copy - only report files come out of it in that case.
    tuple val(meta), path("*.sqlite"), optional: true, emit: sqlite
    tuple val(meta), path("*.variant.tsv"), optional: true, emit: tsv_reports
    tuple val(meta), path("*.vcf"), optional: true, emit: vcf_reports
    tuple val(meta), path("*.xlsx"), optional: true, emit: excel_reports
    tuple val(task.process), val('opencravat'), eval('oc version'), emit: versions, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    // Nextflow collapses a single-element `path(...)` channel value down to
    // a bare Path rather than a one-element List -- and Path.size() is file
    // byte size, not list length, so sqlites.size() alone can't tell a
    // singleton apart from a real multi-file list. Normalize both parallel
    // inputs to real Lists first so the rest of the script can rely on
    // ordinary List semantics (.size(), .transpose(), indexing).
    def sqlite_list = sqlites instanceof List ? sqlites : [sqlites]
    def label_list = labels instanceof List ? labels : [labels]
    def args = task.ext.args ?: '' // report types, e.g. "-t vcf tsv" - built in conf/modules.config from --reports
    def prefix = task.ext.prefix ?: "${meta.id}"
    def md_env = modules_dir ? "export OPENCRAVAT_MD=\$PWD/${modules_dir}" : ""
    def do_merge = sqlite_list.size() > 1
    def merge_paths = [sqlite_list, label_list]
        .transpose()
        .collect { db, label -> label ? "${db}:${label}" : "${db}" }
        .join(' ')
    def cohorts_opt = casecontrol_cohorts ? "--module-option casecontrol.cohorts=${casecontrol_cohorts}" : ''
    def merge_cmd = do_merge
        ? "oc util mergesqlite ${merge_paths} -o ${prefix}.sqlite ${cohorts_opt}"
        : ''
    // Single-db case: postaggregators were already computed by OC_BATCH
    // (it only ever defers them when a real merge is going to follow), so
    // there's nothing left to do here but report directly against that
    // staged db.
    def report_db = do_merge ? "${prefix}.sqlite" : sqlite_list[0]
    def filter_arg = report_filter ? "-f ${report_filter}" : ''
    def report_cmd = args
        ? "oc report ${report_db} ${args} ${filter_arg} -d ."
        : ''
    """
    ${md_env}
    ${merge_cmd}
    ${report_cmd}
    """

    stub:
    def sqlite_list = sqlites instanceof List ? sqlites : [sqlites]
    def prefix = task.ext.prefix ?: "${meta.id}"
    def do_merge = sqlite_list.size() > 1
    """
    ${do_merge ? "touch ${prefix}.sqlite" : ''}
    """
}
