"""Run the production HDR and first-frame decisions with offline JVM doubles."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


source = Path("android/app/src/main/kotlin/com/example/piliplus")
output = (source / "TvVideoOutput.kt").read_text(encoding="utf-8")
hdr = (source / "TvHdrSupport.kt").read_text(encoding="utf-8")
template = Path("test/tv_hdr/Playback.kt.in").read_text(encoding="utf-8")

# Bind unqualified Android and Media3 names to the doubles in the template.
decisions = output[output.index("        private fun retryHardware()"):
                   output.index("        override fun run()", output.index("private fun retryHardware()"))]
board = next(line for line in output.splitlines() if "private val hisense =" in line)
rates = output[output.index("    private fun decoderRates("):output.index("    private fun rotation(")]
program = template.replace("// SESSION", board + "\n" + decisions)
program = program.replace("// RATES", rates)
program = program.replace("// HDR", hdr[hdr.index("internal object TvHdrSupport"):])

java = shutil.which("java") or Path.home() / "AppData/Local/Programs/Android Studio/jbr/bin/java.exe"
compiler = next(Path("build/tv-tooling/gradle/wrapper/dists").glob(
    "**/lib/kotlin-compiler-embeddable-*.jar"))
stdlib = next(compiler.parent.glob("kotlin-stdlib-[0-9]*.jar"))
with tempfile.TemporaryDirectory(dir="build/tv-qa") as folder:
    file = Path(folder) / "Playback.kt"
    file.write_text(program, encoding="utf-8")
    subprocess.run([
        java, "-cp", compiler.parent / "*", "org.jetbrains.kotlin.cli.jvm.K2JVMCompiler",
        "-no-stdlib", "-no-reflect", "-classpath", stdlib, "-d", folder, file,
    ], check=True)
    subprocess.run([java, "-cp", os.pathsep.join([folder, str(stdlib)]), "PlaybackKt"], check=True)
