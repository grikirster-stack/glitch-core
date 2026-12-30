"""Студия Rust-клиента: игра «Мур-Глитч» без окна, которую снимают по кадрам.

Клиент из `engine/client` умеет жить без окна: `App` принимает клавиши и мышь и рисует кадр в память. Скрипт копирует его
исходники в `.work/rust-story/engine/client`, кладёт рядом `rust_story_app.txt` и `rust_story_scene.txt` (это код на Rust,
они сняты с расширения, чтобы сборка игры их не видела) и собирает программу `studio`. Сам код игры не меняется.

    python3 tools/video/rust_story_studio.py build      собрать студию
    python3 tools/video/rust_story_studio.py smoke      открыть игру, сыграть минуту и сохранить кадры

`Studio` из этого файла ведёт программу: по строке команды в каждую сторону.
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / ".work" / "rust-story"
CLIENT = WORK / "engine" / "client"
TARGET = WORK / "target"
BINARY = TARGET / "release" / "studio"
RUST = ROOT / ".tools" / "rust"
FFMPEG = ROOT / ".tools" / "ffmpeg"

CARGO = f"""[package]
name = "mur-episode"
version = "0.1.0"
edition = "2021"
publish = false

[lib]
crate-type = ["rlib"]

[[bin]]
name = "studio"
path = "src/bin/studio.rs"

[dependencies]
mur-glitch-core = {{ path = "{ROOT}/engine" }}
mur-glitch-net = {{ path = "{ROOT}/engine/net" }}

[profile.release]
opt-level = 3
debug = false
incremental = true
codegen-units = 16

[workspace]
"""

# Правки копии: часы съёмки вместо настоящих и две двери для камеры. Игра в engine/ остаётся как есть.
PATCHES = [
    ("lib.rs", "mod update;\n", "pub mod studio;\nmod update;\n"),
    ("scene.rs", "mod street;\n", "mod street;\npub(crate) mod studio;\n"),
    ("audio.rs", "let now = self.born.elapsed().as_millis() as u64;", "let now = (crate::studio::seconds() * 1000.) as u64;"),
    ("audio.rs", "    born: Instant,\n", ""),
    ("audio.rs", "            born: Instant::now(),\n", ""),
    ("audio.rs", "use std::time::Instant;\n", ""),
    ("scene/interference.rs", "let now = self.since.elapsed().as_millis() as f64 * 0.001;", "let now = crate::studio::seconds();"),
    ("scene/interference.rs", "    since: Instant,\n", ""),
    ("scene/interference.rs", "            since: Instant::now(),\n", ""),
    ("scene/interference.rs", "use std::time::{Instant, SystemTime, UNIX_EPOCH};\n", ""),
    ("scene/interference.rs", """        let seed = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default();
""", ""),
    ("scene/interference.rs", "Glitch::new(seed.as_nanos() as u64)", "Glitch::new(20261229)"),
    ("scene/now.rs", "    /// Дело могло смениться: посмотреть сразу.\n", """    /// Камере съёмки: смотреть сюда столько секунд.
    pub(super) fn show(&mut self, at: Vec2, seconds: f64) {
        self.look = Some((at, seconds));
    }

    /// Дело могло смениться: посмотреть сразу.
"""),
    ("scene/zoom.rs", "    /// Небо нарисовано под размер кадра", """    /// Камере съёмки: сразу встать на такое приближение.
    pub(super) fn zoom_to(&mut self, zoom: f64) {
        self.zoom.intro = None;
        (self.zoom.now, self.zoom.target) = (zoom, zoom);
        self.look_with(zoom);
        self.camera = self.aim();
    }

    /// Небо нарисовано под размер кадра"""),
]


def environment() -> dict[str, str]:
    """Окружение сборки: Rust и ffmpeg из `.tools`, а если их там нет — те, что стоят в системе."""
    env = dict(os.environ)
    if RUST.is_dir():
        env["RUSTUP_HOME"] = str(RUST / "rustup")
        env["CARGO_HOME"] = str(RUST / "cargo")
    env["CARGO_TARGET_DIR"] = str(TARGET)
    env["PATH"] = f"{RUST / 'cargo' / 'bin'}:{FFMPEG}:{env.get('PATH', '')}"
    return env


def link(place: Path, to: Path) -> None:
    """Ссылка на папку или файл проекта: сборка клиента читает соседей по относительным путям."""
    place.parent.mkdir(parents=True, exist_ok=True)
    if place.is_symlink():
        place.unlink()
    if not place.exists():
        place.symlink_to(to)


def refresh(place: Path, text: str) -> None:
    """Записать файл, только если он изменился: иначе cargo пересобирал бы всё заново."""
    if place.exists() and place.read_text(encoding="utf-8") == text:
        return
    place.parent.mkdir(parents=True, exist_ok=True)
    place.write_text(text, encoding="utf-8")


def walk_source() -> str:
    """Перемотка сюжета: тот же котик, который в `engine/tests/story.rs` проверяет, что историю можно пройти до конца."""
    text = (ROOT / "engine" / "tests" / "story.rs").read_text(encoding="utf-8")
    end = text.index("/// Сперва все имена, потом все письма")
    text = text[:end].replace("println!", "eprintln!").replace('const NICK: &str = "Мура";', 'const NICK: &str = "Тим";')
    return "#![allow(dead_code)]\n" + text.replace("//! ", "// ")


def prepare() -> None:
    """Скопировать клиент и вставить в него студию."""
    source = ROOT / "engine" / "client"
    texts: dict[Path, str] = {}
    for path in sorted((source / "src").rglob("*")):
        if path.is_file() and path.name != "main.rs":
            texts[path.relative_to(source / "src")] = path.read_text(encoding="utf-8")
    for name, old, new in PATCHES:
        text = texts[Path(name)]
        if old not in text:
            raise SystemExit(f"Правка не легла: {name}: {old.strip()[:70]!r}. Клиент изменился, поправь PATCHES")
        texts[Path(name)] = text.replace(old, new, 1)
    tools = Path(__file__).resolve().parent
    texts[Path("studio.rs")] = (tools / "rust_story_app.txt").read_text(encoding="utf-8")
    texts[Path("scene/studio.rs")] = (tools / "rust_story_scene.txt").read_text(encoding="utf-8")
    texts[Path("scene/studio/walk.rs")] = walk_source() + (tools / "rust_story_walk.txt").read_text(encoding="utf-8")
    texts[Path("bin/studio.rs")] = "fn main() {\n    mur_episode::studio::run().unwrap();\n}\n"
    for name, text in texts.items():
        refresh(CLIENT / "src" / name, text)
    for path in sorted((source / "i18n").rglob("*")):
        if path.is_file():
            refresh(CLIENT / "i18n" / path.relative_to(source / "i18n"), path.read_text(encoding="utf-8"))
    for name in ("build.rs", "resources.rs"):
        refresh(CLIENT / name, (source / name).read_text(encoding="utf-8"))
    refresh(CLIENT / "Cargo.toml", CARGO)
    for name in ("i18n", "assets", "tools", "worlds"):
        link(WORK / name, ROOT / name)
    for path in (ROOT / "engine").iterdir():
        if path.name not in ("client", "target"):
            link(WORK / "engine" / path.name, path)


def build() -> None:
    """Собрать программу."""
    prepare()
    done = subprocess.run(["cargo", "build", "--release", "--bin", "studio", "-j", "4"], cwd=CLIENT, env=environment())
    if done.returncode:
        raise SystemExit(done.returncode)
    print("готово:", BINARY)


class Refused(RuntimeError):
    """Студия не выполнила команду."""


class Studio:
    """Одна открытая игра. Команды — методами, лишнее — через `ask`."""

    def __init__(self, home: Path, look: int = 73, nick: str = "Тим", calm: bool = False) -> None:
        home.mkdir(parents=True, exist_ok=True)
        self.home = home
        self.process = subprocess.Popen(
            [str(BINARY)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf-8", env=environment())
        self.ask(f"open {home}")
        self.ask(f"look {look}")
        self.ask(f"nick {nick}")
        self.ask(f"calm {int(calm)}")

    def ask(self, line: str) -> str:
        """Послать команду и дождаться ответа."""
        self.process.stdin.write(line + "\n")
        self.process.stdin.flush()
        reply = self.process.stdout.readline()
        if not reply:
            raise Refused(f"студия закрылась на команде: {line}")
        word, _, rest = reply.rstrip("\n").partition(" ")
        if word != "ok":
            raise Refused(f"{line}: {rest}")
        return rest

    def go(self, frames: int = 1) -> dict:
        """Снять столько кадров и рассказать, что вышло."""
        return json.loads(self.ask(f"go {int(frames)}"))

    def state(self) -> dict:
        """Всё, что известно о мире."""
        return json.loads(self.ask("state"))

    def key(self, name: str, down: bool) -> None:
        self.ask(f"key {name} {int(down)}")

    def tap(self, name: str, hold: int = 5, after: int = 0) -> dict:
        """Нажать и отпустить клавишу."""
        self.key(name, True)
        self.go(hold)
        self.key(name, False)
        return self.go(max(after, 1))

    def mouse(self, x: float, y: float) -> None:
        self.ask(f"mouse {round(x)} {round(y)}")

    def click(self, x: float | None = None, y: float | None = None, second: bool = False, hold: int = 5, after: int = 1) -> dict:
        """Щёлкнуть мышью в точке кадра 640×360."""
        if x is not None:
            self.mouse(x, y)
        self.ask(f"button {int(second)} 1")
        self.go(hold)
        self.ask(f"button {int(second)} 0")
        return self.go(after)

    def shot(self, path: Path) -> Path:
        """Кадр в PNG."""
        from PIL import Image

        raw = path.with_suffix(".ppm")
        self.ask(f"shot {raw}")
        Image.open(raw).save(path)
        raw.unlink()
        return path

    def film(self, path: Path) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        self.ask(f"film {path}")

    def cut(self) -> int:
        return int(self.ask("cut"))

    def close(self) -> None:
        if self.process.poll() is None:
            self.process.stdin.close()
            self.process.wait(timeout=60)


def smoke() -> None:
    """Проверка: меню, начало новой игры, минута жизни."""
    shots = WORK / "smoke"
    shots.mkdir(parents=True, exist_ok=True)
    studio = Studio(WORK / "home" / "smoke")
    studio.go(30)
    studio.shot(shots / "menu.png")
    studio.ask("begin 31337 0")
    for number in range(8):
        studio.go(60)
        studio.shot(shots / f"begin_{number}.png")
    print(json.dumps(studio.state(), ensure_ascii=False)[:3000])
    studio.close()


if __name__ == "__main__":
    {"build": build, "smoke": smoke, "prepare": prepare}[sys.argv[1] if len(sys.argv) > 1 else "build"]()
