process OPENCRAVAT_VCFANNO {
    tag "$meta.id"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/open-cravat:2.16.0--pyhdfd78af_0':
        'docker.io/karchinlab/opencravat:2.16.0' }"

    input:
    tuple val(meta), path(vcf)
    path modules_dir // optional: pre-installed OC modules directory; pass [] to use container default

    output:
    tuple val(meta), path("*.oc.vcf.gz"), emit: vcf
    path "versions.yml", emit: versions, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    def md_env = modules_dir ? "export OPENCRAVAT_MD=\$PWD/${modules_dir}" : ""
    """
    ${md_env}
    oc vcfanno \\
        -t $task.cpus \\
        -o ${prefix}.oc.vcf.gz \\
        $args \\
        $vcf

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        opencravat: \$(oc version)
    END_VERSIONS
    """

    stub:
    def args = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf "##fileformat=VCFv4.1\\n" | gzip -c > ${prefix}.oc.vcf.gz

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        opencravat: 2.16.0
    END_VERSIONS
    """
}
