#!/usr/bin/env python3
"""Worldsmith — конструктор своих миров «Мур-Глитч» с помощью ЛЛМ (docs/world-packs.md).

ЛЛМ получает справку игры (ключи предметов и блоков, жители, пределы), пример мира и
просьбу («хочу пиратский архипелаг…», можно с картинками-референсами), пишет файл мира
и сама проверяет его инструментами игры: check_pack строит мир сервером игры (--pack-check) и
возвращает ошибки, предупреждения, сводку и картинку-карту; save_pack сохраняет файл.

  python tools/worldsmith/worldsmith.py "пиратский архипелаг с маяком" --ref pic.png
  python tools/worldsmith/worldsmith.py --prompt-only "ледяной замок"   # промпт для чата вручную
  python tools/worldsmith/worldsmith.py --check worlds/my.json           # только проверка

Сервер игры, mur-server, берётся из выпуска (docs/server.md) или собирается из исходников:
  cargo build --release --manifest-path engine/Cargo.toml -p mur-server

Ключ: ANTHROPIC_API_KEY (провайдер anthropic) или OPENAI_API_KEY (openai). Модель —
--model или ANTHROPIC_MODEL / OPENAI_MODEL. Без зависимостей: только стандартная библиотека.
Файл мира — только данные (никакого кода): его безопасно брать у игроков.
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORLDS = ROOT / "worlds"
EXAMPLE = WORLDS / "star_garden.json"
DOC = ROOT / "docs" / "world-packs.md"


# ----------------------------------------------------------------------------- сервер игры

def find_server(explicit: str | None) -> str:
    exe = "mur-server.exe" if os.name == "nt" else "mur-server"
    built = [str(ROOT / "engine/target" / kind / exe) for kind in ("release", "debug")]
    for c in [explicit, os.environ.get("MUR_SERVER"), *built, shutil.which("mur-server")]:
        if c and Path(c).exists():
            return c
    sys.exit("mur-server не найден: укажите --server путь или переменную MUR_SERVER, а собрать его — "
             "cargo build --release --manifest-path engine/Cargo.toml -p mur-server")


def ask_server(server: str, args: list[str], timeout: int = 300) -> str:
    r = subprocess.run([server] + args, capture_output=True, text=True, encoding="utf-8", errors="replace",
                       timeout=timeout)
    return r.stdout + r.stderr


def reference(server: str) -> dict:
    return json.loads(ask_server(server, ["--pack-reference"]))


def check_pack(server: str, pack_text: str, seed: int) -> tuple[dict, bytes | None]:
    """Проверить файл мира: (отчёт, png карты или None)."""
    with tempfile.TemporaryDirectory() as td:
        pj = Path(td) / "pack.json"
        png = Path(td) / "preview.png"
        pj.write_text(pack_text, encoding="utf-8")
        out = ask_server(server, [f"--pack-check={pj}", f"--pack-preview={png}", f"--seed={seed}"])
        rep = None
        for line in out.splitlines():
            if line.startswith("PACK_REPORT "):
                rep = json.loads(line[len("PACK_REPORT "):])
        if rep is None:
            errs = [l for l in out.splitlines() if l.strip()]
            rep = {"ok": False, "errors": errs or ["проверка не дала отчёта"], "warnings": []}
        img = png.read_bytes() if png.exists() else None
        return rep, img


# ----------------------------------------------------------------------------- промпт

SYSTEM = """Ты — конструктор миров детской игры «Мур-Глитч» (2D пиксель-арт, мир котиков Мурры:
копать, строить, задания жителей, ночью тени). Ты пишешь ФАЙЛ МИРА — JSON формата "glitch-world/1".
Игроки — дети 8–12 лет: мир добрый, интересный, с понятными целями и шутками; без жестокости.

Как работать:
1. Придумай мир по просьбе (и картинкам, если есть): идея, лор, 3–6 своих блоков, постройки,
   жители и их задания, правила (гравитация, длина суток, опасность ночи).
2. Напиши JSON строго по справке: только ключи предметов и блоков из справки или "custom:<key>"
   своих блоков. Постройки рисуй ASCII построчно сверху вниз (пробел — не трогать, точка — воздух).
3. Вызови check_pack. Исправь все errors, подумай над warnings, посмотри на карту-превью и сводку
   (постройки встали? свои блоки нашлись в мире? задания выполнимы — предметы добываются?).
4. Когда всё хорошо — save_pack. Потом коротко расскажи, что получилось.

Формат (кратко; полная справка ниже):
{"format":"glitch-world/1","id","title","author","description",
 "lore":{"intro":[строки при входе],"chapters":[{"title","text"} ×до 9 — журнал терминалов]},
 "world":{"biome":"meadow|snow|mushroom|city|mountains|hell|forest|bones","height":24..90,"hills":0..3,"caves":0..2,"tunnels":0..8,
          "lava":0..2,"trees":0..3,"lakes":0..3,"ores":{"coal","copper","iron","crystal","scrap","sulfur":0..3},
          "plants":{"density":0..3,"kinds":[...]},"weather":"auto|none|snow|spores",
          "sky":{"day":[верх,горизонт],"dusk":[..],"night":[..],"far":[..]}},
 "rules":{"day_length","night_danger","phantoms","mobs":{"ninja","worm","birds","giant"},
          "fall_damage","gravity","jump","regrow","fatigue","gifts":true|false,"starter_kit"|"starter_extra":[["ПРЕДМЕТ",n]]},
 "blocks":[{"key","name","colors":["#осн","#тень","#блик"],"pattern","hard","light","solid",
           "bouncy","slippery","gen":{"where":"none|surface|ground|cave|deep","chance":0..0.3}}],
 "recipes":[{"out":"КЛЮЧ","count":n,"in":[["КЛЮЧ",n],...]}],
 "npcs":[{"i":0..5,"name","role","hello","thanks","quests":[[...]],"rewards":[[...]],"look":[окрас,голова 4..7,одёжка,за спиной]}],
 "structures":[{"name","x":-300..300,"place":"ground|sky|underground","depth","rows":[...],"legend":{"символ":"КЛЮЧ"|"chest"|"keep"},"chest":[[...]]}]}

Советы: x построек — от лагеря (центр); лагерь и деревня заняты — постройку сдвинет к свободному
месту (смотри rect и why в сводке). Задания жителей — из предметов, которые реально добыть в этом
мире (жилы своих блоков gen.where, рецепты). Свой блок без gen и без рецепта не достать.
Цвета — #RRGGBB. Тексты — по-русски, коротко и тепло."""


def build_system(ref: dict) -> str:
    example = EXAMPLE.read_text(encoding="utf-8") if EXAMPLE.exists() else "{}"
    return (SYSTEM + "\n\nСПРАВКА ИГРЫ (JSON):\n" + json.dumps(ref, ensure_ascii=False)
            + "\n\nПРИМЕР ГОТОВОГО МИРА:\n" + example)


TOOLS = [
    {"name": "check_pack",
     "description": "Построить мир по файлу в игре и вернуть отчёт: ok, errors, warnings, сводку мира "
                    "(рельеф, руды, свои блоки, растения, жители, постройки) и картинку-карту мира.",
     "schema": {"type": "object", "properties": {"pack_json": {"type": "string", "description": "весь файл мира JSON"}},
                "required": ["pack_json"]}},
    {"name": "save_pack",
     "description": "Сохранить готовый файл мира в worlds/<filename>.json (только после check_pack без ошибок).",
     "schema": {"type": "object", "properties": {"pack_json": {"type": "string"},
                                                 "filename": {"type": "string", "description": "латиница, без .json"}},
                "required": ["pack_json", "filename"]}},
]


# ----------------------------------------------------------------------------- провайдеры

def http_json(url: str, headers: dict, body: dict) -> dict:
    req = urllib.request.Request(url, data=json.dumps(body).encode("utf-8"),
                                 headers={**headers, "content-type": "application/json"}, method="POST")
    with urllib.request.urlopen(req, timeout=600) as r:
        return json.loads(r.read().decode("utf-8"))


def img_b64(path: Path) -> tuple[str, str]:
    mt = {"jpg": "image/jpeg", "jpeg": "image/jpeg", "webp": "image/webp", "gif": "image/gif"}.get(
        path.suffix.lower().lstrip("."), "image/png")
    return mt, base64.b64encode(path.read_bytes()).decode("ascii")


class Session:
    def __init__(self, args):
        self.args = args
        self.server = find_server(args.server)
        self.saved: Path | None = None
        self.last_ok_pack: str | None = None

    def run_tool(self, name: str, inp: dict) -> tuple[str, bytes | None]:
        if name == "check_pack":
            rep, img = check_pack(self.server, inp.get("pack_json", ""), self.args.seed)
            if rep.get("ok"):
                self.last_ok_pack = inp.get("pack_json", "")
            print(f"  check_pack: ok={rep.get('ok')} ошибок={len(rep.get('errors', []))} предупреждений={len(rep.get('warnings', []))}")
            return json.dumps(rep, ensure_ascii=False), img
        if name == "save_pack":
            text = inp.get("pack_json", "")
            rep, _ = check_pack(self.server, text, self.args.seed)
            if not rep.get("ok"):
                return json.dumps({"saved": False, "errors": rep.get("errors")}, ensure_ascii=False), None
            fn = re.sub(r"[^a-z0-9_]+", "_", inp.get("filename", "world").lower()).strip("_") or "world"
            out = Path(self.args.out) if self.args.out else WORLDS / f"{fn}.json"
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_text(json.dumps(json.loads(text), ensure_ascii=False, indent=2), encoding="utf-8")
            self.saved = out
            print(f"  save_pack: {out}")
            return json.dumps({"saved": True, "path": str(out)}, ensure_ascii=False), None
        return json.dumps({"error": "нет такого инструмента"}), None


def run_anthropic(s: Session, system: str, user_blocks: list) -> None:
    key = os.environ.get("ANTHROPIC_API_KEY") or sys.exit("нет ANTHROPIC_API_KEY")
    model = s.args.model or os.environ.get("ANTHROPIC_MODEL") or sys.exit("укажите --model или ANTHROPIC_MODEL")
    tools = [{"name": t["name"], "description": t["description"], "input_schema": t["schema"]} for t in TOOLS]
    msgs = [{"role": "user", "content": user_blocks}]
    for rnd in range(s.args.rounds):
        resp = http_json("https://api.anthropic.com/v1/messages",
                         {"x-api-key": key, "anthropic-version": "2023-06-01"},
                         {"model": model, "max_tokens": 16000, "system": system, "tools": tools, "messages": msgs})
        msgs.append({"role": "assistant", "content": resp["content"]})
        for b in resp["content"]:
            if b.get("type") == "text" and b.get("text", "").strip():
                print(b["text"])
        uses = [b for b in resp["content"] if b.get("type") == "tool_use"]
        if not uses:
            return
        results = []
        for u in uses:
            txt, img = s.run_tool(u["name"], u["input"])
            content = [{"type": "text", "text": txt}]
            if img:
                content.append({"type": "image", "source": {"type": "base64", "media_type": "image/png",
                                                            "data": base64.b64encode(img).decode("ascii")}})
            results.append({"type": "tool_result", "tool_use_id": u["id"], "content": content})
        msgs.append({"role": "user", "content": results})


def run_openai(s: Session, system: str, user_blocks: list) -> None:
    key = os.environ.get("OPENAI_API_KEY") or sys.exit("нет OPENAI_API_KEY")
    model = s.args.model or os.environ.get("OPENAI_MODEL") or sys.exit("укажите --model или OPENAI_MODEL")
    base = os.environ.get("OPENAI_BASE_URL", "https://api.openai.com/v1")
    tools = [{"type": "function", "function": {"name": t["name"], "description": t["description"],
                                                "parameters": t["schema"]}} for t in TOOLS]
    content = []
    for b in user_blocks:
        if b["type"] == "text":
            content.append({"type": "text", "text": b["text"]})
        else:
            src = b["source"]
            content.append({"type": "image_url", "image_url": {"url": f"data:{src['media_type']};base64,{src['data']}"}})
    msgs = [{"role": "system", "content": system}, {"role": "user", "content": content}]
    for rnd in range(s.args.rounds):
        resp = http_json(f"{base}/chat/completions", {"authorization": f"Bearer {key}"},
                         {"model": model, "messages": msgs, "tools": tools})
        m = resp["choices"][0]["message"]
        msgs.append(m)
        if m.get("content"):
            print(m["content"])
        calls = m.get("tool_calls") or []
        if not calls:
            return
        pics = []
        for c in calls:
            txt, img = s.run_tool(c["function"]["name"], json.loads(c["function"]["arguments"] or "{}"))
            msgs.append({"role": "tool", "tool_call_id": c["id"], "content": txt})
            if img:
                pics.append({"type": "image_url", "image_url": {"url": "data:image/png;base64," + base64.b64encode(img).decode("ascii")}})
        if pics:
            msgs.append({"role": "user", "content": [{"type": "text", "text": "Карта мира после check_pack:"}] + pics})


# ----------------------------------------------------------------------------- main

def main() -> None:
    ap = argparse.ArgumentParser(description="Конструктор своих миров «Мур-Глитч» с ЛЛМ")
    ap.add_argument("request", nargs="?", default="", help="какой мир хотим (по-русски)")
    ap.add_argument("--ref", action="append", default=[], help="картинка-референс (можно несколько)")
    ap.add_argument("--provider", choices=["anthropic", "openai"], default=os.environ.get("WORLDSMITH_PROVIDER", "anthropic"))
    ap.add_argument("--model", default=None)
    ap.add_argument("--server", default=None, help="путь к mur-server")
    ap.add_argument("--seed", type=int, default=31337)
    ap.add_argument("--rounds", type=int, default=8, help="сколько ходов ЛЛМ максимум")
    ap.add_argument("--out", default=None, help="куда сохранить (по умолчанию worlds/<имя>.json)")
    ap.add_argument("--prompt-only", action="store_true", help="не звать ЛЛМ: записать промпт в worlds/_prompt.md")
    ap.add_argument("--check", default=None, help="только проверить файл мира и записать превью рядом")
    a = ap.parse_args()

    if a.check:
        rep, img = check_pack(find_server(a.server), Path(a.check).read_text(encoding="utf-8"), a.seed)
        print(json.dumps(rep, ensure_ascii=False, indent=1))
        if img:
            out = Path(a.check).with_suffix(".preview.png")
            out.write_bytes(img)
            print(f"карта: {out}")
        sys.exit(0 if rep.get("ok") else 1)

    if not a.request:
        ap.error("опишите мир: worldsmith.py \"какой мир хотим\"")
    s = Session(a)
    system = build_system(reference(s.server))
    user = [{"type": "text", "text": "Просьба: " + a.request + ("\nКартинки — референсы настроения и построек." if a.ref else "")}]
    for r in a.ref:
        mt, data = img_b64(Path(r))
        user.append({"type": "image", "source": {"type": "base64", "media_type": mt, "data": data}})

    if a.prompt_only:
        WORLDS.mkdir(exist_ok=True)
        out = WORLDS / "_prompt.md"
        out.write_text("# Промпт для ЛЛМ (вставьте в чат целиком)\n\n" + system + "\n\n---\n\n" + user[0]["text"]
                       + "\n\nВерни только JSON файла мира.\n", encoding="utf-8")
        print(f"промпт: {out}\nОтвет ЛЛМ сохраните в worlds/<имя>.json и проверьте: worldsmith.py --check worlds/<имя>.json")
        return

    (run_anthropic if a.provider == "anthropic" else run_openai)(s, system, user)
    if s.saved:
        print(f"\nГотово: {s.saved}\nСервер: mur-server --world={s.saved}")
    elif s.last_ok_pack:
        out = Path(a.out) if a.out else WORLDS / "draft.json"
        out.write_text(s.last_ok_pack, encoding="utf-8")
        print(f"\nЛЛМ не сохранила, последний верный вариант: {out}")


if __name__ == "__main__":
    main()
