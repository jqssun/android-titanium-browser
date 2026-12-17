#!/bin/bash

# tools
sed -i '/kotlinc-graalvm",/d' build/config/android/config.gni
sed -i 's|/bin/javac-graalvm|/bin/javac|' build/config/android/jdk.gni
sed -i 's|"//third_party/r8/cipd/bin/chrome_[dr]8"|"//third_party/r8/cipd/lib/r8.jar"|;/^_signflinger_binary_path =$/,+1d;/^ *_signflinger_binary_path,$/d;s|_use_turbine_binary = host_os == "linux" \&\& host_cpu == "x64"|_use_turbine_binary = false|;s|_enable_errorprone = invoker.enable_errorprone$|& \&\& use_errorprone_java_compiler|' build/config/android/internal_rules.gni
sed -i "s/platform.machine() == 'x86_64'/False/;s/platform.machine() != 'x86_64'/True/" $(grep -rlE "platform.machine\(\) [!=]= 'x86_64'" build/android)
sed -i "s|build_utils.KOTLINC_PATH,|build_utils.JAVA_PATH, '-Xmx1G', '-cp', ':'.join(f'{build_utils.KOTLIN_HOME}/lib/{jar}.jar' for jar in ('kotlin-compiler', 'kotlin-stdlib', 'kotlin-reflect', 'kotlin-script-runtime', 'kotlinx-coroutines-core-jvm', 'annotations-13.0')), 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler', '-kotlin-home', build_utils.KOTLIN_HOME, '-Xdisable-default-scripting-plugin',|;/'-J-Xmx1G',/d" build/android/gyp/compile_kt.py
sed -i -e '/^import com.android.tools.r8.\(utils.FlagFile\|utils.OneShotByteResource\|Disassemble\);$/d' -e 's/OneShotByteResource.create(/ProgramResource.fromBytes(/;s/FlagFile.expandFlagFiles(args, null)/expandFlagFiles(args)/' -e 's/Disassemble.main(.*/if (true) throw new UnsupportedOperationException("--disassemble is not available in this build");/' -e '$s/^}$/private static String[] expandFlagFiles(String[] args) throws IOException { List<String> out = new ArrayList<>(); for (String arg : args) { if (arg.startsWith("@")) { for (String line : java.nio.file.Files.readAllLines(java.nio.file.Paths.get(arg.substring(1)))) { if (!line.isEmpty()) out.add(line); } } else { out.add(arg); } } return out.toArray(new String[0]); } }/' third_party/r8/java/src/org/chromium/build/Chrome{D,R}8.java
sed -i 's/if (!use_sysroot \&\& (is_android || is_chromeos ||/if (!use_sysroot \&\& (is_chromeos ||/' base/BUILD.gn

sed -i "s/--build-id=sha1/--build-id=0x$(echo -n $(grep -oP 'chrome_public_manifest_package = "\K[^"]+' $SCRIPT_DIR/args.gn) $VERSION | sha1sum | cut -c1-40)/" build/config/compiler/BUILD.gn

# jni
sed -i '/if (defined(invoker.testonly) \&\& invoker.testonly) {/,/forward_variables_from(invoker,/s/forward_variables_from(invoker,/if (!defined(invoker.remove_uncalled_jni) \&\& !defined(remove_uncalled_jni)) { remove_uncalled_jni = true } &/' third_party/jni_zero/jni_zero.gni
sed -i 's/CustomTabsIntent.EXTRA_CONTEXT_PAGE_TITLE/"androidx.browser.customtabs.extra.CONTEXT_PAGE_TITLE"/' chrome/android/java/src/org/chromium/chrome/browser/contextmenu/ChromeContextMenuPopulator.java
sed -i 's/LayoutParams params = detailView.getLayoutParams();/View detailContainer = detailView.getParent() == view ? detailView : (View) detailView.getParent(); LayoutParams params = detailContainer.getLayoutParams();/;s/detailView.setLayoutParams(params);/detailContainer.setLayoutParams(params);/' chrome/android/java/src/org/chromium/chrome/browser/settings/MultiColumnSettings.java

# gms
sed -i 's|google_play_services_package = "//third_party/android_deps"|google_play_services_package = "//foss"|' build/config/android/config.gni
sed -i -E -e '/^ +\w+\("com_google_android_play_\w+"\) \{$/,/^ {2,4}\}$/{s|^( +)\w+(\("\w+"\)) \{$|\1java_group\2 { deps = [ "//foss:stubs_java" ] }|;t;d}' -e '/^ +\w+\("(\w*mlkit\w*|com_google_ar_impress_java)"\) \{$/,/^ {2,4}\}$/{s|^( +)\w+(\("\w+"\)) \{$|\1java_group\2 { deps = [] }|;t;d}' third_party/android_deps/BUILD.gn
sed -i 's/protected int checkGooglePlayServicesAvailable(final Context context) {/& if (true) return ConnectionResult.SERVICE_MISSING;/;s/public boolean canUseGooglePlayServices(final UserRecoverableErrorHandler errorHandler) {/& if (true) return false;/' components/externalauth/android/java/src/org/chromium/components/externalauth/ExternalAuthUtils.java
sed -i 's/apiException.getStatus().getConnectionResult();/null;/' chrome/browser/password_manager/android/java/src/org/chromium/chrome/browser/password_manager/PasswordManagerAndroidBackendUtil.java

sed -i 's/if (sUseGmsCoreLocationProvider/if (false \&\& sUseGmsCoreLocationProvider/' services/device/geolocation/android/java/src/org/chromium/device/geolocation/LocationProviderFactory.java

sed -i '/^ *sCredManSupport =$/,/PARALLEL_WITH_FIDO_2;$/{s/sCredManSupport =$/sCredManSupport = CredManSupport.FULL_UNLESS_INAPPLICABLE;/;t;d}' components/webauthn/android/java/src/org/chromium/components/webauthn/cred_man/CredManSupportProvider.java
sed -i -e '/private static final class FidoClient extends GmsClient<Interface> {/,/^ \{4\}}$/{s/private static final class FidoClient extends GmsClient<Interface> {/private abstract static class FidoClient implements Api.Client { public static class Builder extends Api.AbstractClientBuilder<FidoClient, ApiOptions.NoOptions> { Builder(String descriptor, String startServiceAction, int apiId) {} } }/;t;d}' -e '/^ *return doRead($/,/\.build());$/{s/return doRead($/args.recycle(); return com.google.android.gms.tasks.Tasks.forException(new UnsupportedOperationException("FIDO2 API not available in this build"));/;t;d}' -e 's/, new ApiExceptionMapper());/);/' components/webauthn/android/java/src/org/chromium/components/webauthn/Fido2ApiCall.java

sed -i 's/BrowserMediaRouter router = new BrowserMediaRouter(nativeMediaRouterAndroidBridge);/& if (true) return router;/' components/media_router/browser/android/java/src/org/chromium/components/media_router/BrowserMediaRouter.java

sed -i '/FaceDetectionImplGmsCore.java",\|TextDetectionImpl.java",/d' services/shape_detection/BUILD.gn
sed -i 's/new FaceDetectionImplGmsCore(options)/new FaceDetectionImpl(options)/' services/shape_detection/android/java/src/org/chromium/shape_detection/FaceDetectionProviderImpl.java
sed -i 's/TextDetectionImpl.create()/null/' services/shape_detection/android/java/src/org/chromium/shape_detection/InterfaceRegistrar.java

sed -i '/^ *xr_module_desc,$/d' chrome/android/modules/chrome_feature_modules.gni
