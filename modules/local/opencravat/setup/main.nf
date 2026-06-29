process OPENCRAVAT_SETUP {
    tag "${modules.size()} OC modules"
    label 'process_single'

    conda "${moduleDir}/../environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/open-cravat:3.1.1--pyhdfd78af_0':
        'docker.io/karchinlab/opencravat:3.1.1' }"

    input:
    val modules
    path existing_modules_dir // pass [] when starting from scratch

    output:
    path "oc-modules", emit: modules_dir
    tuple val(task.process), val('opencravat'), eval('oc version'), emit: versions, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def modules_list = modules.join(' ')
    // Seed from existing dir (skips install-base) or start fresh
    def seed_cmd = existing_modules_dir
        ? "cp -rL ${existing_modules_dir} oc-modules"
        : "mkdir -p oc-modules\n    oc module install-base --md oc-modules"
    def install_cmd = modules_list ? "oc module install -y ${modules_list} --md oc-modules" : ""
    """
    ${seed_cmd}
    ${install_cmd}
    """

    stub:
    """
    mkdir -p oc-modules
    touch oc-modules/.stub
    """
}
