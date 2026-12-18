export DEPOT_TOOLS_UPDATE=0
GOOGLE=https://dl.google.com/dl/android/maven2
CENTRAL=https://repo1.maven.org/maven2
MICROG_LIBS="vision-common vision tasks phenotype location fido clearcut basement base auth-api-phone"
JOBS=$(awk '/^MemTotal:/ { print int($2 / 2097152) }' /proc/meminfo)
[ $JOBS -le $(nproc) ] || JOBS=$(nproc)
[ $JOBS -ge 1 ] || JOBS=1

pin() {
    curl -s https://chrome-infra-packages.appspot.com/p/chromium/third_party/$1/+/$(git show HEAD:DEPS | grep -A1 "'package': 'chromium/third_party/$1'" | grep -oP "'version': '\K[^']+") | grep -m1 -oP 'version:2@\K[^<"& ]+(?=\.\w{10})'
}

latest() {
    releases=$(curl -sfL $1/maven-metadata.xml | grep -oP '<version>\K[^<]+') || return
    for pattern in "${@:2}" '.*'; do grep -x "$pattern" <<<"$releases" | tail -n1 | grep . && return; done
}

download() {
    curl -sfL --create-dirs -o $1 $2 || exit
}

fat() {
    mvn -B -q -f $SCRIPT_DIR/foss/pom.xml -Dgoogle=$GOOGLE -Dgroup=$1 -Dartifact=$2 -Drelease=$3 -Ddir=$PWD/$4 assembly:single
}

manifest() {
    echo "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"$1\" />" > ../placeholder/AndroidManifest.xml
}

set_jdk() {
    export JAVA_HOME=$(echo /usr/lib/jvm/java-$(grep -oP "'jdk_version': '.*jdk-\K\d+" DEPS)-openjdk-*)
    export PATH=$JAVA_HOME/bin:$PATH
    cp -rs $JAVA_HOME third_party/jdk/current
    ln -s java third_party/jdk/current/bin/java.chromium
}

set_sdk() {
    export ANDROID_HOME=$SCRIPT_DIR/chromium/sdk
    sdkmanager "build-tools;$(grep -oP 'public_android_sdk_build_tools_version = "\K[^"]+' build/config/android/config.gni)" "ndk;$(grep -oP "'android_ndk_version': Str\('\d+@\K[\d.]+" DEPS)"
    platform=$(grep -oP 'public_android_sdk_platform_version = "\K[^"]+' build/config/android/config.gni)
    url=$(grep -oP "https://dl.google.com/android/repository/platform-${platform}_r\d+\.zip" ~/.cache/sdkmanager/checksums.json | sort -uV | tail -n1)
    download ../platform.zip $url
    sha256sum -c <<<"$(grep -A5 "\"$url\"" ~/.cache/sdkmanager/checksums.json | grep -oP '"sha256": "\K\w+')  ../platform.zip" || exit 1
    mkdir -p $ANDROID_HOME/platforms; (cd $ANDROID_HOME/platforms; jar xf $SCRIPT_DIR/chromium/platform.zip)
    ln -s $ANDROID_HOME third_party/android_sdk/public
    ln -s $ANDROID_HOME/ndk/* third_party/android_toolchain/ndk
    mkdir -p ../system third_party/android_system_sdk/cipd; curl -sL https://android.googlesource.com/platform/prebuilts/sdk/+archive/$(git ls-remote --tags --refs https://android.googlesource.com/platform/prebuilts/sdk 'android-[0-9]*' | cut -f2 | sort -V | tail -n1)/$platform/system.tar.gz | tar xz -C ../system android.jar data/api-versions.xml
    cp ../system/android.jar third_party/android_system_sdk/cipd/android_system.jar
    cp ../system/data/api-versions.xml third_party/android_system_sdk/cipd/api-versions_system.xml
}

set_tools() {
    mkdir -p third_party/{cpython3/host,gperf/cipd}/bin buildtools/linux64-format
    ln -s $(which python3) third_party/cpython3/host/bin/
    sed -i "s/{% include %}'ed/{%% include %%}'ed/" build/android/gyp/jinja_template.py
    ln -s /usr/bin/gperf third_party/gperf/cipd/bin/
    ln -s /usr/bin/clang-format buildtools/linux64-format/
}

build_clang() {
    sed -i -e "/^def DownloadDebianSysroot(/a\  return '/' if platform_name == 'amd64' else None" -e "s|sorted(runtimes_triples_args.keys())|sorted(k for k in runtimes_triples_args if k.startswith('x86_64') or 'android' in k)|" tools/clang/scripts/build.py
    sed -i 's|^target_link_libraries(translation_unit$|& PRIVATE|' tools/clang/translation_unit/CMakeLists.txt
    CMAKE_POLICY_VERSION_MINIMUM=3.5 python3 tools/clang/scripts/build.py --disable-asserts --host-cc=/usr/bin/clang --host-cxx=/usr/bin/clang++ --use-system-cmake --without-fuchsia --with-android --with-ml-inliner-model=
}

build_rust() {
    stage0=$(curl -s https://raw.githubusercontent.com/rust-lang/rust/$(grep -oP "^RUST_REVISION = '\K\w+" tools/rust/update_rust.py)/src/stage0 | grep -oP '^compiler_(date|version)=\K.*' | paste -sd- | sed 's/\(.*\)-beta/beta-\1/;t;s/.*-//')
    rustup toolchain install $stage0 --profile minimal
    stage0=$(rustup run $stage0 rustc --print sysroot)
    sed -i -e "s|'--without-zstd',|& '--host-cc=/usr/bin/clang', '--host-cxx=/usr/bin/clang++',|" -e "s|AddOpenSSLToEnv()$|pass|;s|path = FetchBetaPackage('cargo')|path = '$stage0'|;s|path, 'cargo', 'bin', 'cargo')|path, 'bin', 'cargo')|" tools/rust/build_rust.py
    sed -i 's/FetchNcurseswLibrary()$/None/' tools/rust/build_bindgen.py
    sed -i 's/^ENABLE_BUILDING_RS_BINDINGS_FROM_CC = True/ENABLE_BUILDING_RS_BINDINGS_FROM_CC = False/' tools/rust/build_crubit.py
    sed -i -e "/^\[build\]/arustc=\"$stage0/bin/rustc\"" -e "/^\[build\]/acargo=\"$stage0/bin/cargo\"" tools/rust/config.toml.template
    OPENSSL_LIB_DIR=/usr/lib/x86_64-linux-gnu OPENSSL_INCLUDE_DIR=/usr/include python3 tools/rust/build_rust.py --build-bindgen --build-crubit --skip-test
    mkdir -p third_party/llvm-libclang/lib
    cp third_party/rust-toolchain/lib/libclang.so third_party/llvm-libclang/lib/
    cp -r third_party/llvm/clang/bindings third_party/llvm-libclang/
}

build_gn() {
    git clone --filter=tree:0 --no-checkout https://gn.googlesource.com/gn ../gn
    git -C ../gn checkout $(grep -oP "'gn_version': 'git_revision:\K\w+" DEPS)
    (cd ../gn; CC=gcc CXX=g++ AR=ar CXXFLAGS=-Wno-comment python3 build/gen.py --allow-warnings; ninja -C out gn)
    mkdir -p buildtools/linux64; cp ../gn/out/gn buildtools/linux64/
}

build_node() {
    node=$(grep -oP '^NODE_VERSION="\K[^"]+' third_party/node/update_node_binaries)
    curl -L https://nodejs.org/dist/$node/node-$node.tar.gz | tar xz -C ..
    (cd ../node-$node; python3 configure.py --prefix=$SCRIPT_DIR/chromium/src/third_party/node/linux/node-linux-x64; make -j$JOBS install)
}

build_go() {
    git clone --depth 1 -b $(git ls-remote --tags https://github.com/golang/go | grep -oP "refs/tags/\Kgo$1(\.\d+)?$" | sort -V | tail -n1) https://github.com/golang/go ../go$1
    (cd ../go$1/src; GOROOT_BOOTSTRAP=$2 GOTOOLCHAIN=local ./make.bash)
}

build_esbuild() {
    git clone --depth 1 -b v$(grep -A1 'tools/esbuild/' third_party/devtools-frontend/src/DEPS | grep -oP 'version:\d+@\K[\d.]+(?=\.chromium)') https://github.com/evanw/esbuild ../esbuild
    (cd ../esbuild; GOTOOLCHAIN=local CGO_ENABLED=0 go build -trimpath -o ../src/third_party/devtools-frontend/src/third_party/esbuild/esbuild ./cmd/esbuild)
}

build_tsgo() {
    git clone --depth 1 -b typescript/v$(grep -A8 "'src/third_party/typescript/linux-amd64/src'" DEPS | grep -oP 'version:\d+@\K[\d.]+') https://github.com/microsoft/typescript-go ../tsgo
    go=$(grep -oP '^go \K\d+\.\d+' ../tsgo/go.mod)
    build_go 1.24 /usr/lib/go-1.24
    build_go $go $SCRIPT_DIR/chromium/go1.24
    (cd ../tsgo; PATH=$SCRIPT_DIR/chromium/go$go/bin:$PATH GOTOOLCHAIN=local CGO_ENABLED=0 go build -trimpath -tags noembed -o ../src/third_party/typescript/linux-amd64/src/lib/tsc ./cmd/tsgo)
}

build_dawn_go() {
    go=$(grep -oP '^go \K\d+\.\d+' third_party/dawn/go.mod)
    [ -d ../go$go ] || build_go $go $SCRIPT_DIR/chromium/go1.24
    rm -rf third_party/dawn/tools/golang; mkdir third_party/dawn/tools/golang; ln -s $SCRIPT_DIR/chromium/go$go third_party/dawn/tools/golang/linux-amd64
}

build_rollup() {
    git clone --depth 1 -b v$(grep -oP '"@rollup/wasm-node": "\K[^"]+' third_party/node/package.json) https://github.com/rollup/rollup ../rollup
    rustup toolchain install stable --profile minimal --target wasm32-unknown-unknown
    rustup run stable cargo install --locked wasm-bindgen-cli --version $(grep -A1 'name = "wasm-bindgen"' ../rollup/rust/Cargo.lock | grep -oP 'version = "\K[^"]+') --root $SCRIPT_DIR/chromium/wasm-bindgen
    (cd ../rollup/rust; RUSTFLAGS="-C opt-level=z" rustup run stable cargo build --locked --release --target wasm32-unknown-unknown -p bindings_wasm)
    ../wasm-bindgen/bin/wasm-bindgen --target nodejs --out-dir third_party/node/node_modules/@rollup/wasm-node/dist/wasm-node ../rollup/rust/target/wasm32-unknown-unknown/release/bindings_wasm.wasm
}

fetch_microg() {
    release=$(latest $CENTRAL/org/microg/gms/play-services-base)
    for lib in $MICROG_LIBS; do download ../microg/$lib.aar $CENTRAL/org/microg/gms/play-services-$lib/$release/play-services-$lib-$release.aar; done
}

build_stubs() {
    mkdir foss; cp -r $SCRIPT_DIR/foss/{BUILD.gn,com} foss
    fetch_microg
    python3 $SCRIPT_DIR/foss/gen_stubs.py foss third_party/android_deps/cipd/libs/com_google_android_gms_play_services_{cast,cast_framework,identity_credentials,basement,base}/*.aar --exclude ../microg/*.aar || exit
    (cd foss; find com -name '*.java' | LC_ALL=C sort > sources.txt)
    grep -rhoP '\$google_play_services_package:\K\w+' --include=*.gn --include=*.gni --exclude-dir=out . | LC_ALL=C sort -u > foss/targets.txt
}

fetch_libs() {
    mkdir ../empty ../placeholder; touch ../placeholder/R.txt; jar cf ../placeholder/classes.jar -C ../empty .
    for lib in androidx android_deps; do grep -oP '"(name|group|version)": "\K[^"]+' third_party/$lib/bill_of_materials.json | paste - - - | while read name group version; do
        file=third_party/$lib/$(grep -oP "\"(../androidx/)?\Kcipd/libs/${group//[.-]/_}_${name//[.-]/_}/[^\"/]+\.(aar|jar)(?=\")" third_party/$lib/BUILD.gn) || continue
        mkdir -p ${file%/*}
        if [[ $group =~ ^com\.google\.(android\.(gms|play|datatransport|libraries|recaptcha)|firebase|mlkit|ar)(\.|$) ]]; then
            manifest org.foss.nonfree_placeholder.${group//[.-]/_}_${name//[.-]/_}
            [[ $file = *.aar ]] && jar cfM $file -C ../placeholder . || cp ../placeholder/classes.jar $file
        else for repo in $GOOGLE $CENTRAL; do
            release=$version; [[ $version = *-SNAPSHOT ]] && { release=$(latest $repo/${group//.//}/$name "${version%-SNAPSHOT}\(-.*\)\?" '[0-9.]\+') || continue; }
            curl -sfLo $file $repo/${group//.//}/$name/$release/$name-$release.${file##*.} && break
        done; fi
    done; done
    manifest org.foss.nonfree_placeholder.com_google_ar_core
    for file in $(grep -oP 'aar_path = "\K[^"]+' third_party/arcore-android-sdk-client/BUILD.gn); do mkdir -p third_party/arcore-android-sdk-client/${file%/*}; jar cfM third_party/arcore-android-sdk-client/$file -C ../placeholder .; done
    release=$(grep -oP 'zxing_core-\K[\d.]+(?=\.jar)' third_party/zxing_core/BUILD.gn)
    download third_party/zxing_core/zxing_core-$release.jar $CENTRAL/com/google/zxing/core/$release/core-$release.jar
}

build_sidecar() {
    url=$(git show HEAD:third_party/androidx/build.gradle | grep -oP 'https://androidx.dev/snapshots/builds/\d+/artifacts/repository')/androidx/window/sidecar/sidecar/$(grep -A2 '"name": "sidecar"' third_party/androidx/bill_of_materials.json | grep -oP '"version": "\K[^"]+')
    mkdir ../sidecar; download ../sidecar.jar $url/sidecar-$(curl -s $url/maven-metadata.xml | grep -m1 -oP '<value>\K[^<]+')-sources.jar; (cd ../sidecar; jar xf ../sidecar.jar)
    javac -nowarn --release 11 -cp $(echo $ANDROID_HOME/platforms/*/android.jar):third_party/androidx/cipd/libs/androidx_annotation_annotation_jvm/annotation-jvm.jar:third_party/android_deps/cipd/libs/org_jspecify_jspecify/jspecify.jar -d ../sidecar/classes $(find ../sidecar -name '*.java')
    manifest androidx.window.sidecar
    jar cfM ../placeholder/classes.jar -C ../sidecar/classes .; jar cfM third_party/androidx/cipd/libs/androidx_window_sidecar_sidecar/sidecar.aar -C ../placeholder .
}

build_microg() {
    fetch_microg
    for lib in $MICROG_LIBS; do (cd ../microg; jar xf $lib.aar classes.jar proguard.txt; jar xf classes.jar; [ ! -f proguard.txt ] || cat proguard.txt >> ../src/foss/microg-proguard.txt; rm -f classes.jar proguard.txt) 2>/dev/null; done
    find ../microg -type f ! -name '*.class' -delete; jar cfM foss/microg.jar -C ../microg .
    sed -i 's/^-keepattributes InnerClasses$/&,EnclosingMethod/' foss/microg-proguard.txt
}

fetch_r8() {
    release=$(curl -s "https://r8.googlesource.com/r8/+/$(pin r8)/src/main/java/com/android/tools/r8/Version.java?format=TEXT" | base64 -d | grep -oP 'LABEL = "\K[^"]+')
    release=$(latest $GOOGLE/com/android/tools/r8 "$release" "${release%.*}\..*")
    download third_party/r8/cipd/lib/r8.jar $GOOGLE/com/android/tools/r8/$release/r8-$release.jar
    for tool in d8 r8; do mkdir ../$tool; javac -nowarn -cp third_party/r8/cipd/lib/r8.jar -sourcepath third_party/r8/java/src:build/android/stacktrace/java -implicit:none -d ../$tool third_party/r8/java/src/org/chromium/build/Chrome${tool^^}.java; jar cfM third_party/r8/custom_$tool.jar -C ../$tool .; done
}

fetch_turbine() {
    release=$(latest $CENTRAL/com/google/turbine/turbine)
    download third_party/turbine/cipd/turbine.jar $CENTRAL/com/google/turbine/turbine/$release/turbine-$release-all-deps.jar
}

fetch_aapt2() {
    release=$(grep -oP "'aapt2_version': 'version:\d+@\K[^']+" DEPS)
    mkdir -p third_party/android_build_tools/aapt2/cipd; download ../aapt2.jar $GOOGLE/com/android/tools/build/aapt2/$release/aapt2-$release-linux.jar
    (cd third_party/android_build_tools/aapt2/cipd; jar xf $SCRIPT_DIR/chromium/aapt2.jar aapt2; chmod +x aapt2)
}

fetch_protoc() {
    release=4.$(git show HEAD:DEPS | grep -A4 "'src/third_party/android_build_tools/protoc/cipd'" | grep -oP 'version:\d+@v\K[\d.]+')
    download third_party/android_build_tools/protoc/cipd/protoc $CENTRAL/com/google/protobuf/protoc/$release/protoc-$release-linux-x86_64.exe
    chmod +x third_party/android_build_tools/protoc/cipd/protoc
}

fetch_kotlinc() {
    release=$(pin kotlinc); release=${release#v}
    for lib in kotlin-{compiler,stdlib,reflect,script-runtime,compose-compiler-plugin} jvm-abi-gen; do download third_party/kotlinc/current/lib/${lib/kotlin-compose/compose}.jar $CENTRAL/org/jetbrains/kotlin/$lib/$release/$lib-$release.jar; done
    download third_party/kotlinc/current/lib/annotations-13.0.jar $CENTRAL/org/jetbrains/annotations/13.0/annotations-13.0.jar
    release=$(curl -s $CENTRAL/org/jetbrains/kotlin/kotlin-compiler/$release/kotlin-compiler-$release.pom | grep -A1 kotlinx-coroutines-core-jvm | grep -oP '<version>\K[^<]+')
    download third_party/kotlinc/current/lib/kotlinx-coroutines-core-jvm.jar $CENTRAL/org/jetbrains/kotlinx/kotlinx-coroutines-core-jvm/$release/kotlinx-coroutines-core-jvm-$release.jar
}

build_manifest_merger() {
    fat com.android.tools.build manifest-merger $(pin android_build_tools/manifest_merger) third_party/android_build_tools/manifest_merger/cipd
}

build_signflinger() {
    fat com.android signflinger $(pin android_build_tools/signflinger) third_party/android_build_tools/signflinger/cipd
    javac --release 17 -cp third_party/android_build_tools/signflinger/cipd/signflinger.jar -d ../signflinger third_party/android_build_tools/signflinger/java/src/org/chromium/build/ZipBuilder.java
    jar uf third_party/android_build_tools/signflinger/cipd/signflinger.jar -C ../signflinger .
}

build_ijar() {
    git clone --depth 1 --filter=blob:none --sparse -b $(grep -oP '^Version: \K.*' third_party/android_build_tools/bazel_tools/README.chromium) https://github.com/bazelbuild/bazel ../bazel
    git -C ../bazel sparse-checkout set third_party/ijar src/main/cpp/util
    mkdir -p third_party/android_build_tools/bazel_tools/cipd
    (cd ../bazel; g++ -O2 -std=c++17 -include cstring -I. -o ../src/third_party/android_build_tools/bazel_tools/cipd/ijar third_party/ijar/{ijar,classfile,zip,mapped_file_unix,zlib_client,platform_utils}.cc src/main/cpp/util/{file,file_posix,path,path_posix,errors_posix,logging,strings,numbers}.cc -lz)
}
