#!/bin/bash
# a shallow submodule checkout (F-Droid, submodules: true) has no tags for common.sh to describe
git -C vanadium describe --tags >/dev/null 2>&1 || git -C vanadium fetch --tags --quiet
source common.sh
source foss/common.sh

prebuild() {
    # git am needs a committer identity; only set one where git has none (e.g. F-Droid's buildserver)
    git config user.email >/dev/null || export GIT_COMMITTER_NAME=${GIT_COMMITTER_NAME:-github-actions[bot]} GIT_COMMITTER_EMAIL=${GIT_COMMITTER_EMAIL:-github-actions[bot]@users.noreply.github.com}
    fetch_chromium
    sed -i "s/'checkout_pgo_profiles': True/'checkout_pgo_profiles': False/" ../.gclient
    for dep in $(<$SCRIPT_DIR/foss/deps.txt); do sed -i "\|^ *'src/$dep': {\$|,/^ \{2\}},\$/d;\|^ *'src/$dep':\$|,+1d" DEPS; done
    sync_chromium
    source $SCRIPT_DIR/patch.sh
    source $SCRIPT_DIR/foss/patch.sh
    build_stubs
    cd $SCRIPT_DIR; rm -rf depot_tools chromium/src/third_party/depot_tools/.cipd*
    python3 foss/prune.py
}

build() {
    cd chromium/src

    # toolchains
    set_jdk
    set_sdk
    set_tools
    build_clang
    build_rust
    build_gn
    build_node
    build_esbuild
    build_tsgo
    build_dawn_go
    build_rollup

    # libs
    fetch_libs
    build_sidecar
    build_microg

    # tools
    fetch_r8
    fetch_turbine
    fetch_aapt2
    fetch_protoc
    fetch_kotlinc
    build_manifest_merger
    build_signflinger
    build_ijar

    # apk
    cat $SCRIPT_DIR/args.gn $SCRIPT_DIR/foss/args.gn > out/Default/args.gn
    buildtools/linux64/gn gen out/Default
    ninja -C out/Default -j$JOBS chrome_public_apk
}

[ $# = 0 ] || { "$@"; exit; }

set_keys
install_deps build-essential clang lld llvm cmake ninja-build pkg-config python3-setuptools xz-utils zstd zlib1g-dev libzstd-dev libxml2-dev libssl-dev libncurses-dev rustup golang-go golang-1.24-go gperf clang-format maven pipx openjdk-25-jdk
sudo PIPX_HOME=/opt/pipx PIPX_BIN_DIR=/usr/local/bin pipx install sdkmanager
prebuild
chromium/src/build/install-build-deps.sh --no-prompt
build
mkdir -p out/release
sign_apk out/Default/apks/ChromePublic.apk out/release/$VERSION-arm64-v8a.apk
rm -rf $SCRIPT_DIR/keys
