"""Тестовый APK на Linux x86_64 с Android SDK, NDK и JDK 17. Сеть не нужна."""
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile


HERE = Path(__file__).resolve().parent
ENGINE = HERE.parents[1]
OUT = ENGINE / "target" / "android"
APK = OUT / "mur-episode-debug.apk"
# Цель Rust — папка в APK и имя компилятора NDK.
TARGETS = {
    "aarch64-linux-android": ("arm64-v8a", "aarch64-linux-android"),
    "armv7-linux-androideabi": ("armeabi-v7a", "armv7a-linux-androideabi"),
    "x86_64-linux-android": ("x86_64", "x86_64-linux-android"),
}


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def native(tmp, ndk, target, abi, compiler):
    clang = ndk / "toolchains/llvm/prebuilt/linux-x86_64/bin" / f"{compiler}24-clang"
    obj = tmp / f"{abi}.o"
    run(clang, "-c", "-O2", "-Wall", "-Werror", "-fPIC", "-fvisibility=hidden",
        HERE / "jni.c", "-o", obj)
    linker = "CARGO_TARGET_" + target.upper().replace("-", "_") + "_LINKER"
    # Путь к объекту уникален для сборки. Cargo перелинкует библиотеку и при изменении JNI.
    run("cargo", "rustc", "--lib", "--release", "--target", target, "--offline",
        "--locked", "--target-dir", ENGINE / "target", "--",
        "-C", f"link-arg={obj}", "-C", "link-arg=-Wl,-z,max-page-size=16384",
        "-C", "strip=symbols", cwd=HERE.parent, env={**os.environ, linker: str(clang)})
    return ENGINE / "target" / target / "release" / "libmur_episode.so"


def build(tmp):
    sdk = Path(os.environ.get("ANDROID_HOME") or os.environ["ANDROID_SDK_ROOT"])
    ndk = Path(os.environ.get("ANDROID_NDK_HOME") or sdk / "ndk/28.2.13676358")
    tools = sdk / "build-tools/35.0.0"
    jar = sdk / "platforms/android-35/android.jar"
    classes = tmp / "classes"
    classes.mkdir()
    run("javac", "-encoding", "UTF-8", "-source", "8", "-target", "8",
        "-bootclasspath", jar, "-d", classes, HERE / "Episode.java")
    run(tools / "d8", "--lib", jar, "--min-api", "24", "--output", tmp,
        *sorted(classes.rglob("*.class")))
    raw = tmp / "raw.apk"
    run(tools / "aapt2", "link", "-I", jar, "--manifest", HERE / "AndroidManifest.xml",
        "-o", raw)
    with zipfile.ZipFile(raw, "a", compression=zipfile.ZIP_DEFLATED) as archive:
        archive.write(tmp / "classes.dex", "classes.dex")
        archive.write(ENGINE / "THIRD_PARTY.txt", "assets/THIRD_PARTY.txt")
        for target, (abi, compiler) in TARGETS.items():
            lib = native(tmp, ndk, target, abi, compiler)
            archive.write(lib, f"lib/{abi}/{lib.name}")

    aligned = tmp / "aligned.apk"
    run(tools / "zipalign", "-P", "16", "4", raw, aligned)
    # Отдельный ключ годится только для тестового пакета.
    key = OUT / "debug.keystore"
    if not key.exists():
        run("keytool", "-genkeypair", "-keystore", key, "-alias", "androiddebugkey",
            "-keyalg", "RSA", "-keysize", "2048", "-validity", "3650",
            "-dname", "CN=Android Debug,O=Android,C=US",
            "-storepass", "android", "-keypass", "android")
    run(tools / "apksigner", "sign", "--ks", key, "--ks-pass", "pass:android",
        "--out", APK, aligned)
    run(tools / "apksigner", "verify", APK)
    run(tools / "zipalign", "-c", "-P", "16", "4", APK)
    print(f"Готово: {APK} ({APK.stat().st_size} байт)")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=OUT) as work:
        build(Path(work))
