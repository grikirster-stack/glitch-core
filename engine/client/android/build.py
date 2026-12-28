"""APK на Linux x86_64 с Android SDK, NDK и JDK 17. Сеть не нужна."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import xml.etree.ElementTree as ET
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


def manifest(tmp, version):
    original = HERE / "AndroidManifest.xml"
    if version is None:
        return original
    # Меняется идентификатор приложения. Java и JNI остаются под прежними именами.
    code, name = version
    if not 1 <= int(code) <= 2100000000 or not name or not all(
            c.isascii() and (c.isalnum() or c in ".-") for c in name):
        raise ValueError("Неверная версия обновления")
    xml = original.read_text("utf-8")
    for before, after in (
        ('package="com.glitchcore.episode"', 'package="com.glitchcore.game"'),
        ('android:name=".Episode"', 'android:name="com.glitchcore.episode.Episode"'),
        ('android:debuggable="true"', 'android:debuggable="false"'),
        ('android:versionCode="1"', f'android:versionCode="{int(code)}"'),
        ('android:versionName="0.1"', f'android:versionName="{name}"'),
        ('android:label="Мур-Глитч на Rust"', 'android:label="Мур-Глитч"'),
    ):
        if xml.count(before) != 1:
            raise ValueError(f"Манифест изменился, проверьте {before}")
        xml = xml.replace(before, after)
    result = tmp / "AndroidManifest.xml"
    # Прежний ярлык остаётся привязан к тому же имени компонента.
    android = "http://schemas.android.com/apk/res/android"
    ET.register_namespace("android", android)
    attr = "{" + android + "}"
    root = ET.fromstring(xml)
    app = root.find("application")
    app.set(attr + "icon", "@drawable/icon")
    activity = app.find("activity")
    launcher = next(item for item in activity.findall("intent-filter")
                    if any(action.get(attr + "name") == "android.intent.action.MAIN"
                           for action in item.findall("action")))
    activity.remove(launcher)
    alias = ET.SubElement(app, "activity-alias", {
        attr + "name": "com.godot.game.GodotAppLauncher",
        attr + "targetActivity": "com.glitchcore.episode.Episode",
        attr + "exported": "true",
    })
    alias.append(launcher)
    ET.ElementTree(root).write(result, encoding="utf-8", xml_declaration=True)
    return result


def build(tmp, version=None):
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
    resources = []
    if version is not None:
        icon = tmp / "res/drawable-xxxhdpi/icon.png"
        icon.parent.mkdir(parents=True)
        icon.write_bytes((ENGINE.parent / "assets/icon/icon_192.png").read_bytes())
        resources.append(tmp / "icons.zip")
        run(tools / "aapt2", "compile", "--dir", tmp / "res", "-o", resources[0])
    run(tools / "aapt2", "link", "-I", jar, "--manifest", manifest(tmp, version),
        "-o", raw, *resources)
    with zipfile.ZipFile(raw, "a", compression=zipfile.ZIP_DEFLATED) as archive:
        archive.write(tmp / "classes.dex", "classes.dex")
        archive.write(ENGINE / "THIRD_PARTY.txt", "assets/THIRD_PARTY.txt")
        for target, (abi, compiler) in TARGETS.items():
            lib = native(tmp, ndk, target, abi, compiler)
            archive.write(lib, f"lib/{abi}/{lib.name}")

    aligned = tmp / "aligned.apk"
    run(tools / "zipalign", "-P", "16", "4", raw, aligned)
    if version is not None:
        # Обновление подписывается отдельно, после прогона на эмуляторе.
        output = OUT / "upgrade-unsigned.apk"
        output.write_bytes(aligned.read_bytes())
        return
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
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upgrade", nargs=2, metavar=("CODE", "NAME"))
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=OUT) as work:
        build(Path(work), args.upgrade)
