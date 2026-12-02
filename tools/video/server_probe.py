"""Зайти ботом-клиентом на живой сервер и снять мир (только чтение): тайлы, постройки,
канатка — в .work/kosmo/server_world.json (kosmo_director сверяет с ним копию карты).

    python tools/video/server_probe.py 147.185.221.217:29350

Версия бота должна совпадать с сервером («версии разные: хост 0.13.23, у вас dev»):
сборка из исходников — «dev», для входа на релизный сервер номер версии можно временно
подменить файлом override.cfg в корне проекта ([application] config/version="0.13.23"),
если сетевой код между версиями не менялся. Файл после входа удалить.
"""
import json
from pathlib import Path
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/video"))
import coop_director as CD  # noqa: E402

ADDR = sys.argv[1] if len(sys.argv) > 1 else "147.185.221.217:29350"
BASE = ROOT / ".work" / "kosmo"
cat = CD.Cat("kir", "Кир", BASE / "kir", "client")
cat.start([f"--join={ADDR}", "--look=67", "--real-files"], {"APPDATA": str(BASE / "app_kir")})
try:
    cat.wait_ready(240)
    st = {}
    for _ in range(40):
        time.sleep(0.5)
        st = cat.status()
        if (st.get("game") or {}).get("time", 0) > 0:
            break
    out = {"status": st}
    print("герой:", st.get("player", {}).get("cell"), "игра:", {k: (st.get("game") or {}).get(k) for k in ("time", "day")})
    print("игроки:", [(p.get("nick"), p.get("cell")) for p in (st.get("diag") or {}).get("players", [])])
    print("канатка:", json.dumps(st.get("cable"), ensure_ascii=False)[:600])
    # Весь мир полосами по 30 рядов: тайлы и постройки.
    rows = []
    for y0 in range(0, 180, 30):
        ack = cat.act([{"setup": {"probe": [0, y0, 639, min(179, y0 + 29)]}}], timeout=120)
        rows += (ack.get("probe") or {}).get("rows") or []
    ack = cat.act([{"setup": {"mprobe": [0, 0, 639, 179]}}], timeout=120)
    out["tiles"] = rows
    out["machines"] = ack.get("mprobe")
    print("рядов:", len(rows), "построек:", len(out["machines"] or []))
    (BASE / "server_world.json").write_text(json.dumps(out, ensure_ascii=False), encoding="utf-8")
finally:
    cat.quit()
