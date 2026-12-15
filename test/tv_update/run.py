"""Offline JVM and Flutter update simulations. Run from the project root."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


TEST = Path("test/tv_update")
TOOLS = Path("build/tv-tooling")
INSTALLER = Path("android/app/src/main/kotlin/com/example/piliplus/TvUpdateInstaller.kt")


def native(temp):
    java = shutil.which("java") or Path.home() / "AppData/Local/Programs/Android Studio/jbr/bin/java.exe"
    compiler = next((TOOLS / "gradle/wrapper/dists").glob("**/lib/kotlin-compiler-embeddable-*.jar"))
    lib = compiler.parent
    stdlib = next(lib.glob("kotlin-stdlib-[0-9]*.jar"))
    print("Kotlin", compiler.name, flush=True)
    subprocess.run([
        java, "-cp", lib / "*", "org.jetbrains.kotlin.cli.jvm.K2JVMCompiler",
        "-no-stdlib", "-no-reflect", "-classpath", stdlib, "-d", temp,
        INSTALLER, *sorted(TEST.glob("*.kt")),
    ], check=True)
    subprocess.run([java, "-cp", os.pathsep.join(map(str, [temp, stdlib])),
                    "com.example.piliplus.InstallerTestKt"], check=True)


def flutter(temp):
    source = Path("lib/utils/tv_update.dart").read_text(encoding="utf-8")
    # Only replace platform boundaries. Keep Dio, hashing and file operations.
    for original, replacement in [
        ("Abi.current()", "testAbi"),
        ("import 'package:path_provider/path_provider.dart';", ""),
        ("import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';", ""),
    ]:
        if source.count(original) != 1:
            raise ValueError(f"Unexpected update source: {original}")
        source = source.replace(original, replacement)
    template = (TEST / "flow.dart.in").read_text(encoding="utf-8")
    flow = temp / "flow_test.dart"
    flow.write_text(template.replace("// UPDATE_SOURCE", source), encoding="utf-8")
    env = dict(os.environ, PUB_CACHE=str((TOOLS / "pub").resolve()),
               APPDATA=str((TOOLS / "test-appdata").resolve()), FLUTTER_SUPPRESS_ANALYTICS="true")
    subprocess.run([
        TOOLS / "flutter/bin/flutter.bat", "--no-version-check", "test", "--no-pub",
        "--dart-define=pili.name=1.0.0", "--reporter", "expanded", "--concurrency=1",
        "test/tv_update_test.dart", flow,
    ], env=env, check=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir="build/tv-qa", prefix="update-test-") as directory:
        {"native": native, "flutter": flutter}[sys.argv[1]](Path(directory))
