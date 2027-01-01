"""APK на Linux x86_64 с Android SDK, NDK и JDK 17. Сеть не нужна."""
import argparse
from concurrent.futures import ThreadPoolExecutor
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
# Та же игра следующей версии: на эмуляторе до неё обновляются из самой игры.
NEXT = OUT / "mur-episode-debug-next.apk"
# Что ещё собирают кроме тестовой игры: пакет, имя на рабочем столе и файл без подписи. Одна игра встаёт на место версии
# на Godot вместе с мирами, другая — рядом с ней.
KINDS = {
    "game": ("com.glitchcore.game", "Мур-Глитч", "game-unsigned.apk"),
    "beside": ("com.glitchcore.rust", "Мур-Глитч на Rust", "beside-unsigned.apk"),
}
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
    # Общую папку cargo запирает, и процессоры собирались бы по очереди. А программу целиком каждый собирает в одно ядро.
    place = ENGINE / "target" / f"android-{abi}"
    # Путь к объекту уникален для сборки. Cargo перелинкует библиотеку и при изменении JNI.
    run("cargo", "rustc", "--lib", "--release", "--target", target, "--offline",
        "--locked", "--target-dir", place, "--",
        "-C", f"link-arg={obj}", "-C", "link-arg=-ljnigraphics", "-C", "link-arg=-Wl,-z,max-page-size=16384",
        "-C", "strip=symbols", cwd=HERE.parent, env={**os.environ, linker: str(clang)})
    return place / target / "release" / "libmur_episode.so"


def manifest(tmp, kind, version):
    """Манифест для игроков: свой пакет, имя и версия, без отладки и незашифрованной сети."""
    original = HERE / "AndroidManifest.xml"
    # Меняется идентификатор приложения. Java и JNI остаются под прежними именами.
    package, label, _ = KINDS[kind]
    code, name = version
    if not 1 <= int(code) <= 2100000000 or not name or not all(
            c.isascii() and (c.isalnum() or c in ".-") for c in name):
        raise ValueError("Неверная версия")
    xml = original.read_text("utf-8")
    for before, after in (
        ('package="com.glitchcore.episode"', f'package="{package}"'),
        ('android:name=".Episode"', 'android:name="com.glitchcore.episode.Episode"'),
        # Адрес файлов для друга свой у каждого пакета: иначе две игры рядом не встанут.
        ('android:authorities="com.glitchcore.episode.courier"', f'android:authorities="{package}.courier"'),
        ('android:debuggable="true"', 'android:debuggable="false"'),
        ('android:usesCleartextTraffic="true"', 'android:usesCleartextTraffic="false"'),
        ('android:versionCode="1"', f'android:versionCode="{int(code)}"'),
        ('android:versionName="0.1"', f'android:versionName="{name}"'),
        ('android:label="Мур-Глитч на Rust"', f'android:label="{label}"'),
    ):
        if xml.count(before) != 1:
            raise ValueError(f"Манифест изменился, проверьте {before}")
        xml = xml.replace(before, after)
    result = tmp / f"{kind}-AndroidManifest.xml"
    android = "http://schemas.android.com/apk/res/android"
    ET.register_namespace("android", android)
    attr = "{" + android + "}"
    root = ET.fromstring(xml)
    app = root.find("application")
    app.set(attr + "icon", "@drawable/icon")
    if kind == "game":
        keep_shortcut(app, attr)
    ET.ElementTree(root).write(result, encoding="utf-8", xml_declaration=True)
    return result


def keep_shortcut(app, attr):
    """Прежний ярлык версии на Godot остаётся привязан к тому же имени компонента."""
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


def pictures(tmp, tools):
    """Значок игры и значок уведомления — силуэт котика, тот же, что у версии на Godot."""
    assets = ENGINE.parent / "assets"
    found = {"drawable-xxxhdpi/icon.png": assets / "icon/icon_192.png"}
    for path in (assets / "NotificationSchedulerPlugin/android").glob("drawable-*/*.png"):
        found[f"{path.parent.name}/call.png"] = path
    for name, path in found.items():
        picture = tmp / "res" / name
        picture.parent.mkdir(parents=True, exist_ok=True)
        picture.write_bytes(path.read_bytes())
    icons = tmp / "icons.zip"
    run(tools / "aapt2", "compile", "--dir", tmp / "res", "-o", icons)
    return icons


def build(tmp, kinds=(), version=None, is_test=True):
    """Тестовая игра с отладочным ключом и игры для игроков без подписи. Библиотеки у них одни и те же: на эмуляторе
    проверен тот же код, который уйдёт игрокам."""
    sdk = Path(os.environ.get("ANDROID_HOME") or os.environ["ANDROID_SDK_ROOT"])
    ndk = Path(os.environ.get("ANDROID_NDK_HOME") or sdk / "ndk/28.2.13676358")
    tools = sdk / "build-tools/35.0.0"
    jar = sdk / "platforms/android-35/android.jar"
    classes = tmp / "classes"
    classes.mkdir()
    run("javac", "-encoding", "UTF-8", "-source", "8", "-target", "8",
        "-bootclasspath", jar, "-d", classes, *sorted(HERE.glob("*.java")))
    run(tools / "d8", "--lib", jar, "--min-api", "24", "--output", tmp,
        *sorted(classes.rglob("*.class")))
    with ThreadPoolExecutor() as pool:
        jobs = {abi: pool.submit(native, tmp, ndk, target, abi, compiler)
                for target, (abi, compiler) in TARGETS.items()}
    libs = {abi: job.result() for abi, job in jobs.items()}

    def pack(name, manifest_file, *resources):
        raw, aligned = tmp / f"{name}-raw.apk", tmp / f"{name}-aligned.apk"
        run(tools / "aapt2", "link", "-I", jar, "--manifest", manifest_file, "-o", raw, *resources)
        with zipfile.ZipFile(raw, "a", compression=zipfile.ZIP_DEFLATED) as archive:
            archive.write(tmp / "classes.dex", "classes.dex")
            archive.write(ENGINE / "THIRD_PARTY.txt", "assets/THIRD_PARTY.txt")
            for abi, lib in libs.items():
                archive.write(lib, f"lib/{abi}/{lib.name}")
        run(tools / "zipalign", "-P", "16", "4", raw, aligned)
        return aligned

    icons = pictures(tmp, tools)
    for kind in kinds:
        # Подписывают их отдельно, после прогона на эмуляторе.
        unsigned = OUT / KINDS[kind][2]
        unsigned.write_bytes(pack(kind, manifest(tmp, kind, version), icons).read_bytes())
        print(f"Готово без подписи: {unsigned} ({unsigned.stat().st_size} байт)")
    if not is_test:
        return
    newer = tmp / "next-AndroidManifest.xml"
    newer.write_text((HERE / "AndroidManifest.xml").read_text("utf-8").replace(
        'android:versionCode="1" android:versionName="0.1"', 'android:versionCode="2" android:versionName="0.2"'), "utf-8")
    # Отдельный ключ годится только для тестового пакета.
    key = OUT / "debug.keystore"
    if not key.exists():
        run("keytool", "-genkeypair", "-keystore", key, "-alias", "androiddebugkey",
            "-keyalg", "RSA", "-keysize", "2048", "-validity", "3650",
            "-dname", "CN=Android Debug,O=Android,C=US",
            "-storepass", "android", "-keypass", "android")
    for apk, manifest_file in (APK, HERE / "AndroidManifest.xml"), (NEXT, newer):
        run(tools / "apksigner", "sign", "--ks", key, "--ks-pass", "pass:android",
            "--out", apk, pack(apk.stem, manifest_file, icons))
        run(tools / "apksigner", "verify", apk)
        run(tools / "zipalign", "-c", "-P", "16", "4", apk)
        print(f"Готово: {apk} ({apk.stat().st_size} байт)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    version = ("CODE", "NAME")
    choice = parser.add_mutually_exclusive_group()
    choice.add_argument("--release", nargs=2, metavar=version, help="тестовая игра и обе игры выпуска")
    choice.add_argument("--upgrade", nargs=2, metavar=version, help="только игра на место версии на Godot")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=OUT) as work:
        if args.upgrade:
            build(Path(work), ["game"], args.upgrade, is_test=False)
        else:
            build(Path(work), KINDS if args.release else (), args.release)
