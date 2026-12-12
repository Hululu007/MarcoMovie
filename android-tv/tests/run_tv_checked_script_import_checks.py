"""Android TV .js.md5 regression with JVM-only mocked transport; no live provider access."""
from pathlib import Path
import os
import subprocess
import tempfile
from android_compile_support import SUFFIX, compile_real_android_sources, resolve_jdk_bin

ROOT = Path(__file__).resolve().parents[2]
BASE64 = """
package android.util;
public final class Base64 {
    public static final int NO_WRAP = 2;
    public static String encodeToString(byte[] input, int flags) {
        if (flags != NO_WRAP) throw new AssertionError("unwrapped header required");
        return java.util.Base64.getEncoder().encodeToString(input);
    }
}
"""

if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="tv-checked-import-") as tmp:
        work = Path(tmp)
        cp = compile_real_android_sources(
            classes_dir=work / "classes",
            work_dir=work,
            test_sources=[ROOT / "android-tv/tests/TvCheckedScriptImportChecks.java"],
            extra_runtime_stubs={"android/util/Base64.java": BASE64},
        )
        subprocess.run(
            [str(resolve_jdk_bin() / ("java" + SUFFIX)), "-cp", os.pathsep.join(map(str, cp)),
             "com.pilipala.marcomovie.TvCheckedScriptImportChecks"],
            cwd=ROOT,
            check=True,
        )
