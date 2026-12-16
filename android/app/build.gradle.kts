import com.android.build.gradle.internal.api.ApkVariantOutputImpl
import java.util.Base64
import org.jetbrains.kotlin.konan.properties.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val agpMajorVersion = com.android.Version.ANDROID_GRADLE_PLUGIN_VERSION
    .substringBefore('.')
    .toInt()
val builtInKotlinProperty = providers.gradleProperty("android.builtInKotlin").orNull
val isBuiltInKotlinEnabled = agpMajorVersion >= 9 &&
        (builtInKotlinProperty == null || builtInKotlinProperty.toBoolean())
if (!isBuiltInKotlinEnabled) {
    apply(plugin = "org.jetbrains.kotlin.android")
}

android {
    namespace = "com.example.piliplus"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    val unsignedTvRelease = project.hasProperty("unsignedTvRelease")
    defaultConfig {
        applicationId = if (unsignedTvRelease) "io.github.gwenmaxinestacy.player114514.tv" else "com.example.piliplus"
        minSdk = flutter.minSdkVersion
        targetSdk = 37
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packagingOptions.jniLibs.useLegacyPackaging = true
    val tvDefine = Base64.getEncoder().encodeToString("pili.tv=true".toByteArray())
    val tvBuild = tvDefine in providers.gradleProperty("dart-defines").orNull.orEmpty().split(',')
    defaultConfig.buildConfigField("boolean", "TV_BUILD", tvBuild.toString())
    if (tvBuild) {
        packaging.jniLibs.excludes.addAll(listOf("**/libmpv.so", "**/libmedia_kit_native_event_loop.so", "**/libmediakitandroidhelper.so"))

        // Flutter also generates registrations for plugins used by other targets.
        // Filter a build-local copy so switching targets never edits Flutter's inputs.
        configurations.configureEach {
            exclude(module = "media_kit_video")
            exclude(module = "media_kit_libs_android_video")
        }
        val tvJavaDir = layout.buildDirectory.dir("generated/tvJava")
        val tvJava = tasks.register<Sync>("prepareTvJava") {
            from("src/main/java")
            into(tvJavaDir)
            filesMatching("io/flutter/plugins/GeneratedPluginRegistrant.java") {
                filter { line: String ->
                    if (line.contains("com.alexmercerind.media_kit_")) null else line
                }
            }
        }
        sourceSets.getByName("main").java.setSrcDirs(listOf(tvJavaDir))
        tasks.named("preBuild").configure { dependsOn(tvJava) }

        // Clean this module once before a TV build. The root build directory
        // also contains the local Flutter SDK and device verification files.
        // Android's clean depends on native clean tasks, so ordering every
        // native task after it would introduce a cycle.
        val cleanApp = project.tasks.register<Delete>("cleanTvOutputs") {
            delete(layout.buildDirectory)
        }
        project.tasks.configureEach {
            if (name != "cleanTvOutputs") mustRunAfter(cleanApp)
            if (name.startsWith("assemble") || name.startsWith("bundle")) {
                dependsOn(cleanApp)
            }
        }
    }

    val keyProperties = Properties().also {
        val properties = rootProject.file("key.properties")
        if (properties.exists())
            it.load(properties.inputStream())
    }

    val config = keyProperties.getProperty("storeFile")?.let {
        signingConfigs.create("release") {
            storeFile = file(it)
            storePassword = keyProperties.getProperty("storePassword")
            keyAlias = keyProperties.getProperty("keyAlias")
            keyPassword = keyProperties.getProperty("keyPassword")
            enableV1Signing = true
            enableV2Signing = true
        }
    }

    buildFeatures {
        buildConfig = true
        if (project.hasProperty("dev")) {
            resValues = true
        }
    }

    buildTypes {
        all {
            signingConfig = config ?: signingConfigs["debug"]
        }
        release {
            if (unsignedTvRelease) {
                require(tvBuild && !project.hasProperty("dev"))
                signingConfig = null
            }
            if (project.hasProperty("dev")) {
                applicationIdSuffix = ".dev"
                resValue(
                    type = "string",
                    name = "app_name",
                    value = "114514Player",
                )
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        debug {
            applicationIdSuffix = ".debug"
        }
    }

    applicationVariants.all {
        val variant = this
        variant.outputs.forEach { output ->
            (output as ApkVariantOutputImpl).versionCodeOverride = flutter.versionCode
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.media3:media3-exoplayer:1.10.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.10.1")
}
