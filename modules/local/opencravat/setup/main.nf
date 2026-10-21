process OPENCRAVAT_SETUP {
    tag "${modules.size()} OC modules"
    label 'process_single'

    conda "${moduleDir}/../environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/open-cravat:3.2.3--pyhdfd78af_0':
        'docker.io/karchinlab/opencravat:3.2.3' }"

    input:
    val modules
    path existing_modules_dir, stageAs: 'existing-oc-modules' // pass [] when starting from scratch
    val store_url // OpenCRAVAT module store to download from; pass null/'' for the container default
    path lock_file // `oc module freeze` JSON of module versions to install; pass [] for none

    output:
    path "oc-modules", emit: modules_dir
    path "oc-modules.lock.json", emit: lock
    tuple val(task.process), val('opencravat'), eval('oc version'), emit: versions, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def modules_list = modules.join(' ')
    // OpenCRAVAT resolves its module store from `store_url` in the system
    // config file; there is no CLI flag and no env var for that key alone.
    // OPENCRAVAT_SYSTEM_CONF_PATH does point `oc` at an alternative system
    // config, so derive one in the task work directory instead of mutating the
    // container's own copy. The container's config is copied wholesale rather
    // than writing a single-key file: cravat.constants only defines its
    // `default_<x>_dir` fallbacks for keys its own config file leaves unset,
    // so a config missing modules_dir/work_dir/jobs_dir/log_dir makes every
    // `oc` invocation die with an AttributeError. Resolving the config path
    // has to happen before the export, since it imports cravat -- which reads
    // the system config at import time. --md below still governs where
    // modules land.
    def store_cmd = store_url
        ? """oc_sys_conf=\$(python3 -c 'import cravat.constants; print(cravat.constants.system_conf_path)')
    grep -v '^store_url:' "\$oc_sys_conf" > cravat-system.yml
    printf 'store_url: %s\\n' ${nextflow.util.Escape.cli(store_url.toString())} >> cravat-system.yml
    export OPENCRAVAT_SYSTEM_CONF_PATH=\$PWD/cravat-system.yml"""
        : ""
    // Seed from existing dir (skips install-base) or start fresh. The seed
    // is a file-level symlink farm rather than a byte copy or hard-link
    // farm: existing_modules_dir can reach hundreds of GB, and
    // `oc module install` below is a per-module no-op when the requested
    // version is already present, so most seeded runs touch none of this
    // data. Symlinks (not hard links) because existing_modules_dir and the
    // task work directory are not guaranteed to share a filesystem -- hard
    // links fail across mount boundaries. `readlink -f` resolves the
    // staged input to its real path first, so the links point directly at
    // existing_modules_dir's real files and stay valid after this task's
    // work directory is cleaned up, rather than at the (ephemeral) staged
    // input name.
    //
    // Symlinking is done per-file, not per-directory: `oc module install`
    // only ever replaces a module wholesale, by removing its existing
    // files and moving new ones in (never editing a file in place). A
    // per-file symlink farm keeps every module directory a real directory,
    // so that removal only unlinks our copy's symlink and never touches
    // the original file in existing_modules_dir. A directory-level symlink
    // (e.g. symlinking a whole module's folder) would not be safe here --
    // `oc module install` would list and delete through the symlink into
    // the original directory.
    def seed_cmd = existing_modules_dir
        ? "cp -rsL \"\$(readlink -f ${existing_modules_dir})\" oc-modules"
        : "mkdir -p oc-modules\n    oc module install-base --md oc-modules"
    def install_cmd = modules_list ? "oc module install -y ${modules_list} --md oc-modules" : ""
    // Runs after install_cmd so the locked versions win over anything it pulled in.
    def lock_cmd = lock_file ? "oc module install-freeze -y ${lock_file} --md oc-modules" : ""
    """
    ${store_cmd}
    ${seed_cmd}
    ${install_cmd}
    ${lock_cmd}
    oc module freeze --md oc-modules > oc-modules.lock.json
    """

    stub:
    """
    mkdir -p oc-modules
    touch oc-modules/.stub
    echo '[]' > oc-modules.lock.json
    """
}
