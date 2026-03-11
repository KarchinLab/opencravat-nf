process OPENCRAVAT_SETUP {
    tag "${modules.size()} OC modules"
    label 'process_single'

    conda "${moduleDir}/../environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/open-cravat:2.16.0--pyhdfd78af_0':
        'docker.io/karchinlab/opencravat:2.16.0' }"

    input:
    val modules

    output:
    path "oc-modules", emit: modules_dir
    path "versions.yml", emit: versions, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def modules_list = modules.join(' ')
    """
    mkdir -p oc-modules
    oc module install-base --md oc-modules
    oc module install -y ${modules_list} --md oc-modules

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        opencravat: \$(oc version)
    END_VERSIONS
    """

    stub:
    """
    mkdir -p oc-modules

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        opencravat: 2.16.0
    END_VERSIONS
    """
}
