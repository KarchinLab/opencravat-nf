process OPENCRAVAT_VCFANNO {
    tag "$meta.id"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/open-cravat:2.16.0--pyhdfd78af_0':
        'biocontainers/open-cravat:2.16.0--pyhdfd78af_0' }"

    input:
    tuple val(meta), path(vcf)

    output:
    tuple val(meta), path("*.oc.vcf.gz"), emit: vcf
    tuple val("${task.process}"), val('opencravat'), eval("oc version"), topic: versions, emit: versions_opencravat

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    oc vcfanno \\
        -t $task.cpus \\
        -o ${prefix}.oc.vcf.gz \\
        $args \\
        $vcf
    """

    stub:
    def args = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    echo $args
    touch ${prefix}.oc.vcf.gz
    """
}
