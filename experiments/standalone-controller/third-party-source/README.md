# SPAKE2 source and rebuilding / relinking

This directory accompanies the controller source and APK. It contains the actual corresponding source archives for the LGPL-covered SPAKE2 dependency, including its native submodule. The archives remain unchanged.

## Exact source versions

- `spake2-java-2.2.1.zip`: official `MuntashirAkon/spake2-java` tag `2.2.1`, commit `7615ddd680b990e14513ebb66eac4cb0dbf82464`.
- `spake2-c-0d15933e5ba3e662cb01245a7ac0dc9fca3eac31.zip`: exact native commit recorded by that release's gitlink at `android/src/main/cpp/spake2-c`.
- `SOURCE_MANIFEST.json` and `SHA256SUMS.txt`: original URLs, pinned commits, sizes and hashes of both unchanged archives.

The Java archive retains the upstream wrapper JAR/properties/scripts, Gradle/CMake files, `.gitmodules` and LICENSE. The native archive retains its C sources/headers, Makefile and LICENSE. The official **2.2.1 tag** still says `version = '2.2.0'` in `android/build.gradle`; this has not been rewritten.

Controller source including the LibADB pairing patch is in `../src`; resources, manifest, assets and notices remain beside `../Build-Standalone.ps1`. The managed build reads fixed JAR/native inputs from the shared package described by project `dependencies.lock.json`, rather than source `../libs` or `../native`. Current packaging uses SPAKE2 JNI and Android platform TLS.

## Extract and restore the native submodule

Use shared portable PowerShell from the **standalone-controller directory**. This is a deliberate modified-library rebuild, not normal cache recovery. Run extraction/compilation inside the existing `Invoke-VivoPortableBuild` callback / Prepare lease. All working sources, outputs and TEMP/TMP belong to that project cache instance; do not extract into this corresponding-source directory or write `_env`.

Inside that callback, after resolving `$context`, the extraction fragment is:

```powershell
$controllerRoot = $sourceRoot # standalone-controller directory in the existing build callback
$sourceBundle = Join-Path $controllerRoot 'third-party-source'
$sourceWork = Join-Path $context.instanceRoot ('temp/relink-' + [Guid]::NewGuid().ToString('N'))
$sourceManifest = Get-Content -LiteralPath (Join-Path $sourceBundle 'SOURCE_MANIFEST.json') -Raw | ConvertFrom-Json
foreach ($item in $sourceManifest.archives) {
    $archivePath = Join-Path $sourceBundle $item.file
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $archivePath).Hash.ToLowerInvariant() -cne $item.sha256) {
        throw 'Corresponding-source archive hash mismatch'
    }
}
[void][IO.Directory]::CreateDirectory($sourceWork)
Expand-Archive -LiteralPath (Join-Path $sourceBundle 'spake2-java-2.2.1.zip') -DestinationPath $sourceWork
Expand-Archive -LiteralPath (Join-Path $sourceBundle 'spake2-c-0d15933e5ba3e662cb01245a7ac0dc9fca3eac31.zip') -DestinationPath $sourceWork
$spakeSource = Join-Path $sourceWork 'spake2-java-2.2.1'
$nativeSource = Join-Path $sourceWork 'spake2-c-0d15933e5ba3e662cb01245a7ac0dc9fca3eac31'
$nativeTarget = Join-Path $spakeSource 'android/src/main/cpp/spake2-c'
[void][IO.Directory]::CreateDirectory($nativeTarget)
Get-ChildItem -LiteralPath $nativeSource -Force | ForEach-Object {
    Copy-Item -LiteralPath $_.FullName -Destination $nativeTarget -Recurse
}
```

The extracted tree must contain `spake2.c` and `include/spake2/spake2.h`. Modify the extracted sources as desired. Keep the API compatible with `io.github.muntashirakon.crypto.spake2.Spake2Context` and library name `spake2`, or intentionally adapt the controller/LibADB source too.

## Build the replacement library

Normal controller builds reuse the compiled fixed SPAKE2 dependency; they do not rebuild it. A native source rebuild needs an additional NDK closure not declared by the current controller toolchain lock. Have shared maintenance receive compatible fixed NDK/build inputs before this deliberate rebuild. These instructions do not install tools, download dependencies automatically or claim a rebuild was performed.

The upstream route uses AGP 8.9.2, its Gradle 9.0.0 wrapper, platform 35, Build Tools 35.0.0, NDK and CMake. Preserve that released source combination. Receive its declared offline closure first, set `sdk.dir` only in the extracted cache repository and run `:android:assembleRelease` with the compatible fixed Gradle. Its output is `android/build/outputs/aar/android-release.aar`; extract `classes.jar` and `jni/arm64-v8a/libspake2.so` into the same cache work tree. Do not use this upstream wrapper as a fallback for the managed controller build.

For a smaller direct build, resolve JDK/SDK through `Resolve-VivoAndroidToolchain`, fixed CMake/Ninja through the shared portable entry, and use the received pinned NDK r28+ root. Keep the existing native process helper rather than launching unmanaged compiler children. The direct commands/arguments to pass through that helper are:

1. `javac.exe -encoding UTF-8 --release 8 -classpath <android.jar;annotation-1.9.1.jar;kotlin-stdlib-2.0.21.jar> -d <sourceWork/wrapper-classes> <all android/src/main/java/*.java recursively>`.
2. `jar.exe --create --file <sourceWork/spake2-2.2.1.jar> -C <sourceWork/wrapper-classes> .`.
3. CMake configure with `-S <spakeSource/android/src/main/cpp> -B <sourceWork/native-build> -G Ninja`, `-DCMAKE_MAKE_PROGRAM=<fixed ninja>`, `-DCMAKE_TOOLCHAIN_FILE=<pinned NDK/build/cmake/android.toolchain.cmake>`, `-DANDROID_ABI=arm64-v8a`, `-DANDROID_PLATFORM=android-27`, `-DANDROID_STL=c++_static`, `-DCMAKE_BUILD_TYPE=Release`, `-DCMAKE_LIBRARY_OUTPUT_DIRECTORY=<sourceWork/native-output>` and `-DCMAKE_SHARED_LINKER_FLAGS=-Wl,-z,max-page-size=16384`.
4. CMake `--build <sourceWork/native-build> --config Release`. The native result must be `<sourceWork/native-output/libspake2.so>`.

Use the resolved shared SDK platform `android-37.0/android.jar` and shared fixed-input `experiments/standalone-controller/libs/annotation-1.9.1.jar` and `kotlin-stdlib-2.0.21.jar`. No user AppData SDK/JDK, global or Codex-private tool fallback is required. NDK r28+ and the explicit linker option provide the required 16 KB ELF page alignment.

## Relink with the replacement library

`Build-Standalone.ps1` consumes the SPAKE2 JAR and `libspake2.so` directly from the pinned shared package. Replacing only an AAR does not affect packaging. Do not overwrite shared fixed inputs to try a modification.

For a private relink, keep both replacement files under the selected instance cache. Make a deliberate local source edit inside the existing build callback: after the `$libs` array is populated, replace `$libs[1]` with the full cache path to the replacement JAR; replace the `Copy-Item` source for `libspake2.so` with the replacement native file's full cache path. Keep the Prepare lease, Windows Job helper, output roots and license packing. This allows a modified compatible library without altering shared packages. Preserve/update matching notices and modification descriptions. An adopted shared replacement goes to shared maintenance with its source/license materials and identity for a distinct fixed package and coordinated lock update.

Run the modified `Build-Standalone.ps1 -InstanceId main -Unsigned` with shared portable PowerShell. Current R8 processes the controller source and replacement library; the native file is packaged with the accepted core JAR. The candidate is `build/candidates/standalone-controller/vivo-camera-standalone-2.0.apk` beneath the selected cache instance. `-Unsigned` leaves signing to a separately authorized step; otherwise development signing uses a disposable cache key. This audit did not rebuild a library or APK.

## Installing a relinked build

Use Android's ordinary package installer or an explicitly authorized ADB connection with the correctly signed candidate. An in-place update requires the same app-signing key. A different key requires uninstalling the previous package, which removes that application's private pairing state and requires pairing/permission setup again. Do not uninstall merely to test rebuilding. The development build does not read the user's formal signing key or wireless ADB pairing identity.

There is no library integrity check rejecting a modified, compatible SPAKE2 library. Android still enforces APK signing, native ABI and installation rules. No device security or listener behavior change is needed.

## Distribution contents

Keep this directory, both unchanged archives, controller source/resources/assets/manifest, build entry, dependency lock and notices together. The managed workspace reads fixed binaries from `_env`. A standalone public source/relinking export must also include its fixed binary inputs, corresponding build adapter and full corresponding-source/license materials through the existing maintainer export. Archives remain outside the APK to avoid duplicating the whole source project inside assets. Exclude personal keys, pairing identity, real diagnostics, cache working trees and local Git history from public exports.
