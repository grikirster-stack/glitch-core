"""Проба котиков и реквизита четвёртой части «Звёздного зёрнышка» в самой игре (docs/video_star_seed_4.md).

    python3 tools/video/star4_probe.py

Декорация — зал третьей части из блоков; сама серия снята в своих (star4_director.py). Два кадра ложатся в
.work/star4/stills/board/wide/. Нужен графический сеанс, озвучка не нужна.
"""
import star3_director as D3

FLOOR = D3.HALL_FLOOR

D3.CAST = "res://tools/video/star4_folk.gd"
D3.BASE = D3.ROOT / ".work" / "star4" / "run"
D3.RAW = D3.ROOT / ".work" / "star4" / "raw"
D3.LINES = {}                    # голоса и губы проверяет съёмка, здесь — только рисунки
D3.FACE_VOICES = ()
D3.SPEAKERS = {"b": "Бриндл"}
D3.ROLES = {"b": ("Бриндл", "#FF9E9E")}


def actor(name, kind, x, row, face=1, depth="front", **now):
    return {"name": name, "kind": kind, "at": D3.at(x, row), "face": face, "depth": depth, "now": now}


def probe_shots(_view):
    pool = [
        actor("Первый", "first", 73.0, FLOOR + 1, depth="back"),
        actor("Второй", "second", 77.6, FLOOR + 1, face=-1, depth="back"),
        actor("Голова", "head", 75.3, FLOOR - 3, zoom=2),
        actor("Левая лапа", "palm", 71.6, FLOOR - 2.2, zoom=1.6),
        actor("Правая лапа", "palm", 79.0, FLOOR - 2.2, zoom=1.6, pose=2),
        actor("Тим", "ward", 68.4, FLOOR, look=73),
        actor("Кир", "ward", 69.8, FLOOR, look=67),
        actor("Бриндл", "brindle", 82.0, FLOOR, face=-1),
        actor("Слушатель 1", "dweller", 83.6, FLOOR, face=-1, who=0),
        actor("Слушатель 2", "dweller", 85.2, FLOOR, face=-1, who=1),
    ]
    gallery = [
        actor("Многоустый", "mouths", 113.0, FLOOR, many=1),
        actor("Дымок", "lady", 117.2, FLOOR),
        actor("Цветы 1", "bloom", 116.0, FLOOR, kindof=0),
        actor("Цветы 2", "bloom", 118.6, FLOOR, kindof=1),
        actor("Морской кот", "seacat", 126.5, FLOOR - 7, curl=1),
        actor("Дыхание", "breath", 124.6, FLOOR - 6.6, grow=1, aim=180, long=60),
        actor("Глаз башни", "eye", 122.8, FLOOR - 3, gx=0.3, gy=0.2),
        actor("Рупор", "horn", 129.4, FLOOR - 3, out=1, wave=1, turn=25),
    ]
    away = D3.gone("Гость", "Мудрец", "Адеквит", "Лапа")
    line = {"say": {"who": "@cast:Бриндл", "text": "Меня услышат.", "t": 3.0}}
    return [
        D3.cut("бассейн", 1.4, (76.8, FLOOR - 4.4, 3.4), [D3.do(0.0, *away, *pool), (0.1, line)], board=(1.2,)),
        D3.cut("галерея", 1.4, (120.0, FLOOR - 5, 3.2), [D3.do(0.0, *away, *gallery)], board=(1.2,)),
    ]


if __name__ == "__main__":
    D3.TAKES = {"hall": probe_shots}
    D3.film("hall", "wide", "board")
