import java.io.File
import java.net.URI
import java.security.MessageDigest
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Mihomo (Clash.Meta) is a pinned, checksum-verified AAR downloaded once into the build
// directory; the binary is not committed. Its GPL-3.0 license matches this app.
val mihomoVersion = "v1.19.35-mili.1"
val mihomoSha256 = "a9ad2a589786fb6708ea5d4198e3691ef80b7d1007ab29a14507ddb94273f6d9"
val mihomoAar = layout.buildDirectory.file("libs/libmihomo-android-mili-$mihomoVersion.aar")
val downloadMihomo = tasks.register("downloadMihomo") {
    description = "Downloads the pinned Mihomo Android AAR"
    inputs.property("version", mihomoVersion)
    inputs.property("sha256", mihomoSha256)
    outputs.file(mihomoAar)
    // Verify on every build; a cached file with the wrong bytes must never be packaged.
    outputs.upToDateWhen { false }
    doLast {
        val target = mihomoAar.get().asFile
        fun digest(file: File): String {
            val md = MessageDigest.getInstance("SHA-256")
            file.inputStream().use { input ->
                val buffer = ByteArray(1 shl 16)
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    md.update(buffer, 0, read)
                }
            }
            return md.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
        }
        if (target.isFile && digest(target) == mihomoSha256) return@doLast
        target.parentFile.mkdirs()
        val part = File(target.parentFile, "${target.name}.part")
        val url = "https://github.com/miladjahani/MiLi-Mihomo/releases/download/$mihomoVersion/" +
            "libmihomo-android-mili.aar"
        URI(url).toURL().openStream().use { input ->
            part.outputStream().use { output -> input.copyTo(output) }
        }
        check(digest(part) == mihomoSha256) {
            "Mihomo AAR checksum mismatch: ${digest(part)} (expected $mihomoSha256)"
        }
        if (!part.renameTo(target)) {
            target.delete()
            part.renameTo(target)
        }
    }
}

val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "com.miliconfig.vpn"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.miliconfig.vpn"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        // Pin targetSdk to 35 (Android 15) for broad One UI / S23 Ultra compatibility.
        targetSdk = 35
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["applicationLabel"] = "MiliConfig"
        // F-Droid builds pass -PfdroidBuild=true (or ORG_GRADLE_PROJECT_fdroidBuild=true):
        // the store handles updates, so install-APK is limited to API 23 and never granted.
        manifestPlaceholders["installPackagesMaxSdk"] =
            if (project.hasProperty("fdroidBuild")) "23" else "100"
    }

    signingConfigs {
        // android/key.properties + android/keystore/release.p12 (both git-ignored). The CI
        // workflow restores the same keystore from repository secrets on every release, so
        // updates keep the same Android signature.
        if (keystoreProperties.isNotEmpty()) {
            create("release") {
                val storePath = keystoreProperties.getProperty("storeFile")
                storeFile = file(storePath)
                // New releases use PKCS12; keep older JKS key.properties working.
                storeType = keystoreProperties.getProperty("storeType")
                    ?: if (storePath.endsWith(".p12", ignoreCase = true)) "PKCS12" else "JKS"
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        debug {
            if (project.findProperty("dev") == "true") {
                applicationIdSuffix = ".dev"
                manifestPlaceholders["applicationLabel"] = "MiliConfig Dev"
            }
        }
        release {
            val releaseSigning = signingConfigs.findByName("release")
            if (releaseSigning != null) {
                signingConfig = releaseSigning
            } else {
                // An official build must never be signed with the debug key by
                // accident. A local test build has to opt in explicitly.
                require(project.hasProperty("allowDebugSigning")) {
                    "key.properties is missing. Add android/key.properties, or pass " +
                        "-PallowDebugSigning=true for a local debug-signed build."
                }
                logger.warn(
                    "WARNING: key.properties is missing; signing the release with the " +
                        "debug key because -PallowDebugSigning=true was given."
                )
                signingConfig = signingConfigs.getByName("debug")
            }
        }
    }

    packaging {
        jniLibs {
            // Xray core ships as a large .so; keep it compressed in the APK.
            useLegacyPackaging = true
        }
    }
}

dependencies {
    // Xray core, built from xray/ (scripts/build_xray.sh)
    implementation(files("libs/xray.aar"))
    // MiLi-Swarm native Go engine (optional until android/app/libs/miliswarm.aar is present).
    if (file("libs/miliswarm.aar").exists()) {
        implementation(files("libs/miliswarm.aar"))
    }
    // Mihomo core (v1.19.34) for the selectable alternate engine.
    implementation(files(mihomoAar).builtBy(downloadMihomo))
    // FileProvider, for sharing exported settings files.
    implementation("androidx.core:core:1.13.1")
    testImplementation("junit:junit:4.13.2")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
