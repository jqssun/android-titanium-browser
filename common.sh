export SCRIPT_DIR=$(realpath $(dirname $0))
export VERSION=$(git -C vanadium describe --tags | grep -m1 -o '^[0-9]\+\(\.[0-9]\+\)\{3\}')
export CHROMIUM_SOURCE=https://chromium.googlesource.com/chromium/src.git # https://github.com/chromium/chromium.git
export DEBIAN_FRONTEND=noninteractive

replace() {
    export org=$2 new=$3
    find $1 -type f -exec sed -i 's@'$org'@'$new'@g' {} \;
}

install_deps() {
    sudo apt-get update
    sudo apt-get install -y sudo lsb-release file nano git curl python3 python3-pillow imagemagick librsvg2-bin $@
}

fetch_chromium() {
    git clone --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git
    export PATH="$PWD/depot_tools:$PATH"
    mkdir -p chromium/src/out/Default; cd chromium/src
    git init
    git remote add origin $CHROMIUM_SOURCE
    git fetch --depth 1 $CHROMIUM_SOURCE +refs/tags/$VERSION:chromium_$VERSION
    git checkout $VERSION
    cp $SCRIPT_DIR/.gclient ../.gclient

    # https://grapheneos.org/build#browser-and-webview
    rm -rf $SCRIPT_DIR/vanadium/patches/*trichrome-{apk-build-targets,browser-apk-targets}.patch
    rm -rf $SCRIPT_DIR/vanadium/patches/*{detailed,supported}-language*.patch
    rm -rf $SCRIPT_DIR/vanadium/patches/*javascript-optimizer-{site-setting,settings-UI}.patch
    rm -rf $SCRIPT_DIR/vanadium/patches/*component-updates.patch
    rm -rf $SCRIPT_DIR/vanadium/patches/*{pdf,PDF,for-content-public,toolbar-button,configs-from-config-app,config-app-parsing,new-tab-card,predictive-back}*.patch
    # rm -rf $SCRIPT_DIR/vanadium/patches/*crashpad*.patch
    replace "$SCRIPT_DIR/vanadium/patches" "VANADIUM" "TITANIUM"
    replace "$SCRIPT_DIR/vanadium/patches" "Vanadium" "Titanium"
    replace "$SCRIPT_DIR/vanadium/patches" "vanadium" "titanium"
    git am --whitespace=nowarn --keep-non-patch $SCRIPT_DIR/vanadium/patches/*.patch
}

sync_chromium() {
    gclient sync -D --no-history --nohooks
    gclient runhooks
}

set_keys() {
    mkdir -p $SCRIPT_DIR/keys
    echo $LOCAL_TEST_JKS | base64 -d > $SCRIPT_DIR/keys/local.properties
    echo $STORE_TEST_JKS | base64 -d > $SCRIPT_DIR/keys/test.jks
    unset LOCAL_TEST_JKS
    unset STORE_TEST_JKS
}

sign_apk() {
    export apksigner=$(find $ANDROID_HOME/build-tools -name apksigner | sort | tail -n 1)
    source $SCRIPT_DIR/keys/local.properties
    $apksigner sign -verbose --alignment-preserved true -ks $SCRIPT_DIR/keys/test.jks --ks-pass pass:$storePassword --key-pass pass:$keyPassword --ks-key-alias $keyAlias --out $2 $1 || exit 1
}

sign_aab() {
    source $SCRIPT_DIR/keys/local.properties
    jarsigner -verbose -sigalg SHA256withRSA -digestalg SHA-256 -keystore $SCRIPT_DIR/keys/test.jks -storepass $storePassword -keypass $keyPassword -signedjar $2 $1 $keyAlias || exit 1
}

version_lt() {
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n1)" = "$1" ]
}
