"""Декорации «Звёздного зёрнышка 4»: места действия из блоков игры (docs/video_star_seed_4.md).

Каждое место — свой дубль на полосе луга x 14–232: Подлужье под лугом, затопленные ходы, башня с глазом,
Вечные норы и зал Мурлита для воспоминания. Впереди — настоящие клетки мира, за героями — те же блоки
задней стеной (приказ wall, tools/video/star4_props.gd). Своих блоков у мира восемь, поэтому пакет мира у
каждого дубля свой:

    python3 tools/video/star4_sets.py          # пакеты в .work/star4/worlds/
"""
import json
import math
from pathlib import Path
import random
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import star2_director as S2  # noqa: E402

ROOT = S2.ROOT
T = S2.T
AIR, WATER, LAMP = T["AIR"], T["WATER"], T["LIGHT_CRYSTAL"]
WORLDS = ROOT / ".work" / "star4" / "worlds"
FIELD = (14, 232)                # столбцы, на которых стоят декорации
SKY_TOP, DEEP = 4, 100           # небо чистим с этого ряда, земля — до этого
CAVE = 110                       # рельеф «земли здесь нет»: в проёмах видно ночное небо

# ------------------------------------------------------------------ СВОИ БЛОКИ
# ключ → (имя, [основа, тень, блик], узор, свойства). Цвета — какими блок виден при фонарях ({"lamp"}).
BLOCKS = {
    "floor": ("Светлая плитка", ["#D9D3F1", "#A79CCB", "#F6F2FF"], "plain", {}),
    "blue": ("Голубая плитка", ["#8BA6D2", "#6680B0", "#B2CAEC"], "plain", {}),
    "lilac": ("Сиреневая плитка", ["#957BC0", "#71599C", "#B9A2DE"], "plain", {}),
    "pink": ("Розовый кирпич", ["#EA8FB0", "#B65C82", "#FFC6D8"], "bricks", {}),
    "fire": ("Красное окошко", ["#F4401F", "#7A1414", "#FF9A4A"], "glow", {"light": 0.7}),
    "step": ("Сиреневая ступень", ["#D3C6F6", "#9C8ACA", "#F3ECFF"], "plain", {}),
    "rim": ("Бортик", ["#BECDF4", "#8392C6", "#F0F6FF"], "metal", {}),
    "meadow": ("Трава Мурлуги", ["#5CC84C", "#3FA23E", "#92E272"], "dots", {}),
    "vault": ("Камень сводов", ["#6A6086", "#463E60", "#9088AE"], "bricks", {}),
    "teal": ("Бирюзовая плитка", ["#4C9C94", "#2C6864", "#86CCBE"], "tiles", {}),
    "deep": ("Тёмная бирюза", ["#235456", "#143638", "#3C7E7A"], "bricks", {}),
    "navy": ("Тёмно-синий кирпич", ["#3448A6", "#1A2566", "#5A74D4"], "bricks", {}),
    "white": ("Белый камень", ["#DDD3E8", "#B2A4C8", "#F8F2FC"], "plain", {}),
    "shell": ("Белая плитка", ["#EDE4F2", "#C6B6D8", "#FFFFFF"], "tiles", {}),
    "slate": ("Сланцевая плитка", ["#5C6688", "#2E3448", "#90A0C8"], "tiles", {}),
    "tread": ("Песчаная ступень", ["#DE8C5C", "#A25836", "#F8BC90"], "plain", {}),
    "plaster": ("Сиреневая штукатурка", ["#CDBBE8", "#A48EC8", "#E8DCFA"], "plain", {}),
    "silver": ("Серебряная кромка", ["#A8B4D8", "#6A749C", "#E4ECFF"], "metal", {}),
    "door": ("Оранжевая дверь", ["#FF8A2E", "#C04A12", "#FFC476"], "glow", {"light": 0.7}),
    "pane": ("Синее окно", ["#2E62F2", "#142E9C", "#7CA6FF"], "glow", {"light": 0.4}),
    "hill": ("Ночная трава", ["#4C9A50", "#2F6A3A", "#74BE6C"], "dots", {}),
    "chalk": ("Белый камень сада", ["#C9C4D2", "#A49CB2", "#EAE6F0"], "plain", {}),
    "pearl": ("Жемчужная плитка", ["#E6E0EE", "#C2BACE", "#F6F2FA"], "tiles", {}),
    "grey": ("Серая плитка", ["#565B57", "#8E938A", "#646A64"], "tiles", {}),
    "rose": ("Розовый камень", ["#D9779E", "#A24C74", "#F4A9C4"], "plain", {}),
    "ink": ("Чёрная плитка", ["#1E1B2C", "#121020", "#343048"], "plain", {}),
    "turf": ("Трава подземного сада", ["#4FA456", "#2F713E", "#86D07A"], "dots", {}),
    "bush": ("Кусты подземного сада", ["#357A48", "#1F5232", "#5CA864"], "stone", {}),
    "violet": ("Лиловая арка", ["#7A62C8", "#503C96", "#A48CEC"], "plain", {}),
    "loam": ("Песок Вечных нор", ["#D9A184", "#B57C66", "#F0C2A4"], "dots", {}),
    "crust": ("Золотая корочка", ["#E0B84C", "#A87A30", "#FFE08A"], "plain", {}),
    "basalt": ("Лиловый камень", ["#6A5684", "#43345C", "#9C88BC"], "stone", {}),
    "leafy": ("Зелёный огонёк", ["#4CE06A", "#186A34", "#B8FFC4"], "glow", {"light": 0.6}),
    "azure": ("Синий огонёк", ["#5A7CFF", "#1E2E9C", "#B8CCFF"], "glow", {"light": 0.6}),
    "ray": ("Белый луч", ["#FFF6DC", "#FFE9B4", "#FFFFFF"], "plain", {"light": 0.7}),
}
PACKS = {
    "under": ("floor", "blue", "lilac", "pink", "fire", "step", "rim", "meadow"),
    "sea": ("vault", "teal", "deep", "navy", "white", "shell", "fire", "rim"),
    "tower": ("slate", "tread", "plaster", "silver", "fire", "door", "pane", "hill"),
    "burrows": ("chalk", "pearl", "grey", "rose", "ink", "violet", "turf", "bush"),
    "memory": ("loam", "crust", "basalt", "leafy", "azure", "ray", "pearl", "silver"),
}


def tiles(take):
    """Свои блоки дубля: ключ → номер тайла."""
    return {key: T[f"CUSTOM_{k}"] for k, key in enumerate(PACKS[take])}


def write_pack(take):
    """Пакет мира дубля (docs/world-packs.md): только блоки, карта остаётся обычной."""
    WORLDS.mkdir(parents=True, exist_ok=True)
    blocks = [{"key": key, "name": BLOCKS[key][0], "colors": BLOCKS[key][1], "pattern": BLOCKS[key][2], **BLOCKS[key][3]}
              for key in PACKS[take]]
    pack = {"format": "glitch-world/1", "title": "Звёздное зёрнышко 4", "world": {"biome": "meadow"}, "blocks": blocks}
    path = WORLDS / f"{take}.json"
    path.write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return path


# ------------------------------------------------------------------ ИЗ ЧЕГО СТРОИМ
def fill(x0, y0, x1, y1, tile):
    return {"setup": {"fill": [x0, y0, x1, y1, tile]}}


def put(cells):
    return {"setup": {"set": [[x, y, tile] for (x, y), tile in cells.items()]}}


def relief(rows):
    """Верх земли по столбцам: ниже — тёмная стена пещеры, выше — небо."""
    return {"setup": {"relief": [[x, x, row] for x, row in rows.items()]}}


def slope(keys, x):
    """Плавный рельеф между точками (столбец, ряд)."""
    if x <= keys[0][0]:
        return keys[0][1]
    for (x0, y0), (x1, y1) in zip(keys, keys[1:]):
        if x <= x1:
            return round(y0 + (y1 - y0) * S2.smooth((x - x0) / (x1 - x0)))
    return keys[-1][1]


def rect(x0, y0, x1, y1, tile):
    return {(x, y): tile for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)}


def checker(x0, y0, x1, y1, one, two, size=1):
    return {(x, y): one if ((x - x0) // size + (y - y0) // size) % 2 == 0 else two
            for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)}


def arch(x0, x1, top, floor):
    """Проём со скруглённым верхом: клетки от ряда top до пола."""
    inset = {0: 2, 1: 1} if x1 - x0 >= 5 else {0: 1}
    return {(x, y) for y in range(top, floor) for x in range(x0 + inset.get(y - top, 0), x1 - inset.get(y - top, 0) + 1)}


def disc(cx, cy, r):
    """Круг из клеток; середина — в долях клетки."""
    return {(x, y) for y in range(int(cy - r) - 1, int(cy + r) + 2) for x in range(int(cx - r) - 1, int(cx + r) + 2)
            if math.hypot(x + 0.5 - cx, y + 0.5 - cy) <= r}


def runs(cells):
    """Клетки проёма → прямоугольники по рядам [x0, y, x1, y]: так их просит актёр night."""
    out = []
    for x, y in sorted(cells, key=lambda c: (c[1], c[0])):
        if out and out[-1][1] == y and out[-1][2] == x - 1:
            out[-1][2] = x
        else:
            out.append([x, y, x, y])
    return out


def night(name, cells, **now):
    """Ночное небо в проёме задней стены (актёр night, star4_props.gd)."""
    plan = runs(cells)
    return {"name": name, "kind": "night", "depth": "wall", "at": [plan[0][0] * 16, plan[0][1] * 16], "plan": plan, "now": now}


def around(cells):
    """Кромка вокруг проёма в одну клетку."""
    return {(x + dx, y + dy) for x, y in cells for dx in (-1, 0, 1) for dy in (-1, 0, 1)} - set(cells)


def wall(layer, cells, **more):
    """Приказ актёрам: задняя стена из блоков (star4_props.gd)."""
    return {"wall": {"layer": layer, "set": [[x, y, tile] for (x, y), tile in sorted(cells.items())], **more}}


def scaled(layer, cells, spot, size, **more):
    """Стена мельче обычного — даль в перспективе: cells — вокруг нуля, spot — где этот ноль, size — клетка [x, y]."""
    left, top = min(x for x, _ in cells), min(y for _, y in cells)
    order = wall(layer, {(x - left, y - top): tile for (x, y), tile in cells.items()}, **more)
    order["wall"].update({"size": [round(size[0], 4), round(size[1], 4)],
                          "from": [round(spot[0] + left * size[0], 4), round(spot[1] + top * size[1], 4)]})
    return order


def tree(x, floor, tall=5, crown=2.6):
    """Круглое дерево из коры и листвы игры."""
    cells = {(x, y): T["BARK"] for y in range(floor - tall, floor)}
    cells.update({cell: T["FOLIAGE"] for cell in disc(x + 0.5, floor - tall - 1, crown)})
    return cells


def bedrock(rows, floor, seed, grass, veins=90, near=(FIELD[0] + 2, FIELD[1] - 2)):
    """Земля под рельефом: трава, под ней земля, глубже камень с рудой, кристаллами и окаменелостями.
    near — столбцы, где жил больше всего: там, где пройдёт камера."""
    cells = {}
    for x, top in rows.items():
        for y in range(top, floor):
            cells[(x, y)] = grass if y < top + 2 + (x * 5 % 3 == 0) else T["DIRT"] if y < top + 6 + (x * 7 % 3) else T["STONE"]
    cells.update(ores({x: rows[x] + 7 for x in range(near[0], near[1] + 1)}, floor - 1, seed, veins))
    return cells


def ores(tops, bottom, seed, many):
    """Жилы в камне: руда, кристаллы, мох и окаменелости; tops — верхний ряд камня по столбцам."""
    rng = random.Random(seed)
    kinds = (["COPPER_ORE"] * 3 + ["COAL_ORE"] * 2 + ["CRYSTAL_ORE"] * 4 + ["IRON_ORE"] * 2 + ["MOSS"] * 2 + ["FOSSIL"] * 2)
    cells = {}
    for _ in range(many):
        x, kind = rng.choice(sorted(tops)), rng.choice(kinds)
        y = rng.randint(tops[x], bottom)
        for _step in range(1 if kind == "FOSSIL" else rng.randint(3, 7)):
            if tops.get(x, bottom + 1) <= y <= bottom:
                cells[(x, y)] = T[kind]
            x, y = x + rng.choice((-1, 0, 1)), y + rng.choice((0, 0, 1))
    return cells


# ------------------------------------------------------------------ ПОДЛУЖЬЕ: луг, розовый спуск и зал
UNDER_FLOOR = 70                 # верх пола
UNDER_HALL = (45, 139)           # столбцы зала
UNDER_TOP = 44                   # верхний ряд воздуха в зале
SHAFT = (74, 85)                 # спуск с луга
SHAFT_MOUTH = 24                 # ряд норы
FLIGHT = 6                       # виток лестницы, рядов
MEADOW_KEYS = ((14, 18), (40, 15), (56, 19), (66, 23), (73, 24), (87, 24), (94, 23), (104, 19), (120, 16), (140, 19), (232, 18))
# Середина зала — столбец 80.0: колодцы, бассейны и столбы стоят от неё поровну.
POOL_FIRST, POOL_SECOND, POOL_BRINDLE = (62, 69), (90, 97), (115, 129)
PITS = ((72, 74), (85, 87))      # розовые колодцы хромовых лап
STAR_WINDOW = (122.5, 63.5, 3.4)     # круглое окно-звёзды за бассейном Бриндла
UNDER_ARCHES = ((49, 56, 60), (62, 69, 61), (90, 97, 61), (103, 110, 60), (133, 138, 60))
UNDER_PIERS = (47, 59, 70, 88, 100, 112, 131)
UNDER_LAMPS = (71, 88, 60, 100, 113, 131)


def under_ground():
    return {x: slope(MEADOW_KEYS, x) for x in range(FIELD[0], FIELD[1] + 1)}


def under_window():
    return disc(*STAR_WINDOW)


def under_pools():
    return [(a, b) for a, b in (POOL_FIRST, POOL_SECOND, POOL_BRINDLE)]


def under_setup():
    t = tiles("under")
    ground = under_ground()
    x0, x1 = FIELD
    left, right = UNDER_HALL
    front = bedrock(ground, UNDER_TOP - 2, 4, t["meadow"], veins=46, near=(50, 110))
    # Спуск: розовая облицовка и ступени переднего марша.
    for y in range(SHAFT_MOUTH, UNDER_TOP - 2):
        for x in (SHAFT[0] - 2, SHAFT[0] - 1, SHAFT[1] + 1, SHAFT[1] + 2):
            front[(x, y)] = t["step"] if y == SHAFT_MOUTH else t["pink"]
    for x in range(SHAFT[0], SHAFT[1] + 1):
        for y in range(ground[x], UNDER_TOP - 2):
            front[(x, y)] = AIR
    front.update({cell: t["step"] for cell in shaft_steps(front=True)})
    # Деревья на холмах у норы.
    for x, tall, crown in ((62, 5, 2.7), (99, 6, 3.1), (107, 4, 2.2), (52, 4, 2.3)):
        front.update(tree(x, ground[x], tall, crown))
    hall = {}
    hall.update(rect(left, UNDER_TOP - 2, right, UNDER_TOP - 2, t["blue"]))
    hall.update(rect(left, UNDER_TOP - 1, right, UNDER_TOP - 1, t["rim"]))
    for y in (UNDER_TOP - 2, UNDER_TOP - 1):
        for x in range(SHAFT[0], SHAFT[1] + 1):
            hall[(x, y)] = AIR
        for x in (SHAFT[0] - 1, SHAFT[1] + 1):
            hall[(x, y)] = t["pink"]
    for x in (left - 1, right + 1):
        hall.update(rect(x, UNDER_TOP - 2, x, UNDER_FLOOR + 3, t["blue"]))
    hall.update(checker(left, UNDER_FLOOR, right, UNDER_FLOOR, t["floor"], t["lilac"]))
    hall.update(checker(left, UNDER_FLOOR + 1, right, UNDER_FLOOR + 3, t["blue"], t["lilac"], 2))
    water = {}
    for a, b in under_pools():
        hall.update(rect(a - 1, UNDER_FLOOR, b + 1, UNDER_FLOOR + 3, t["rim"]))
        water.update(rect(a, UNDER_FLOOR, b, UNDER_FLOOR + 2, WATER))
    for a, b in PITS:
        hall.update(rect(a - 1, UNDER_FLOOR, b + 1, UNDER_FLOOR + 3, t["pink"]))
        hall.update(rect(a, UNDER_FLOOR, b, UNDER_FLOOR + 2, AIR))
    hall.update({(x, 57): LAMP for x in UNDER_LAMPS})
    return [
        fill(x0, SKY_TOP, x1, DEEP, AIR),
        fill(x0, UNDER_TOP - 2, x1, DEEP, T["STONE"]),
        fill(left, UNDER_TOP, right, UNDER_FLOOR - 1, AIR),
        put({cell: tile for cell, tile in front.items() if cell[1] < UNDER_TOP - 2}),
        put(ores({x: UNDER_FLOOR + 5 for x in range(left, right + 1)}, UNDER_FLOOR + 22, 9, 90)),
        put(hall),
        put({cell: AIR for cell in water}),
        put(water),
        relief(ground),
    ]


def shaft_steps(front):
    """Винтовая лестница: передний марш — клетки мира, задний — на стене позади."""
    cells = set()
    for top in range(SHAFT_MOUTH + 2, UNDER_TOP - 2, FLIGHT):
        for k in range(3):
            row = top + k if front else top + 3 + k
            x = SHAFT[0] + 4 * (k if front else 2 - k)
            if row < UNDER_TOP - 2:
                cells |= {(column, row) for column in range(x, x + 4)}
    return cells


def under_props():
    t = tiles("under")
    left, right = UNDER_HALL
    window = under_window()
    holes = set(window)
    for a, b, top in UNDER_ARCHES:
        holes |= arch(a, b, top, UNDER_FLOOR)
    back = checker(left - left % 4, UNDER_TOP, right, UNDER_FLOOR - 1, t["blue"], t["lilac"], 2)
    for x in UNDER_PIERS:
        back.update(rect(x, UNDER_TOP, x + 1, UNDER_FLOOR - 1, t["step"]))
        back.update(rect(x - 1, UNDER_TOP, x + 2, UNDER_TOP, t["rim"]))
        back.update(rect(x - 1, UNDER_FLOOR - 1, x + 2, UNDER_FLOOR - 1, t["rim"]))
    for a, b, top in UNDER_ARCHES:
        back.update({cell: t["step"] for cell in around(arch(a, b, top, UNDER_FLOOR)) if cell[1] < UNDER_FLOOR})
    back.update({cell: t["rim"] for cell in around(window)})
    back = {cell: tile for cell, tile in back.items() if cell not in holes}
    # Дно бассейнов и колодцев: та же плитка и кирпич, но в тени.
    bottom, wells = {}, {}
    for a, b in under_pools():
        bottom.update(rect(a, UNDER_FLOOR, b, UNDER_FLOOR + 2, t["blue"]))
    for a, b in PITS:
        wells.update(rect(a, UNDER_FLOOR, b, UNDER_FLOOR + 2, t["pink"]))
    shaft = rect(SHAFT[0], SHAFT_MOUTH + 1, SHAFT[1], UNDER_TOP - 1, t["pink"])
    shaft.update({cell: t["step"] for cell in shaft_steps(front=False)})
    fires, lights = {}, []
    for top in range(SHAFT_MOUTH + 3, UNDER_TOP - 5, FLIGHT):
        for x, y in ((SHAFT[0] + 9, top - 1), (SHAFT[0] + 1, top + 1)):
            fires.update(rect(x, y, x + 1, y + 1, t["fire"]))
            lights.append([x + 1, y + 1, 3.4])
    return [
        {"wall": False},
        wall("темнота", rect(left, UNDER_TOP, right, UNDER_FLOOR - 1, T["OBSIDIAN"]), tone="#6A5E9C"),
        wall("зал", back, tone="#B7B4D2"),
        wall("дно", bottom, tone="#5E78C0"),
        wall("колодцы", wells, tone="#7A4C6C"),
        wall("спуск", shaft, tone="#9C86A4"),
        wall("окошки", fires, lit=True, lights=lights, glow="#FF5A30"),
        night("Окно в звёзды", window, many=1.1),
    ]


# ------------------------------------------------------------------ МОРСКИЕ ХОДЫ: своды, ниша, колодец, белый зал
SEA_TOP = 12                     # верх земли: всё остальное вырублено в камне
TUNNEL = (20, 109)               # затопленный ход под сводами
SPAN = 15                        # пролёт свода, столбцов
VAULT_TOP, WATERLINE, TUNNEL_BED = 50, 58, 68
REEF = (112, 203)                # подводная часть: вода здесь — толщей поверх кадра (актёр murk), иначе стен не видно
REEF_TOP, REEF_BED = 46, 62
NICHE = (136, 141, 51, 57)       # тёмная ниша Морского кота: столбцы и ряды
SHADE = (152, 164, 178)          # отсюда стена всё темнее
WELL = (211, 222)                # колодец наверх
WELL_BED = 88
WELL_WATER = 47                  # до этого ряда в колодце настоящая вода белого бассейна
WELL_WINDOW = (217.0, 62.5, 4.4)     # ажурное окно в стене колодца
WHITE_HALL = (198, 231)
WHITE_TOP, WHITE_FLOOR = 18, 40
WHITE_STAIRS = 227               # отсюда вверх уходят ступени


def vault_row(x):
    """Нижний ряд свода над столбцом: полукруг между опорами."""
    far = min(1.0, abs((x - TUNNEL[0]) % SPAN + 0.5 - SPAN / 2) / (SPAN / 2 - 1))
    return VAULT_TOP + round(6.5 * (1 - math.sqrt(1 - far * far)))


def oval(x0, y0, wide, tall):
    """Окно со срезанными углами."""
    return {(x, y) for x in range(x0, x0 + wide) for y in range(y0, y0 + tall)
            if not (x in (x0, x0 + wide - 1) and y in (y0, y0 + tall - 1))}


def white_windows():
    """Два ряда проёмов белого зала: наверху ночь, внизу терракотовая глубина."""
    high, low = set(), set()
    for x in range(WHITE_HALL[0] + 2, WHITE_HALL[1] - 3, 6):
        high |= oval(x, 25, 4, 5)
        low |= oval(x, 32, 4, 6)
    return high, low


def well_window():
    """Круглое окно колодца: кольцо стёкол и спицы. → (проёмы, кромка и спицы)."""
    cx, cy, r = WELL_WINDOW
    whole = disc(cx, cy, r)
    spokes = {(x, y) for x, y in whole if int(cx) == x or int(cy) == y or abs(math.hypot(x + 0.5 - cx, y + 0.5 - cy) - r * 0.42) < 0.42}
    return whole - spokes, spokes | around(whole)


def sea_setup():
    t = tiles("sea")
    x0, x1 = FIELD
    stone = {(x, y): T["GRASS"] if y == SEA_TOP else T["DIRT"] for x in range(x0, x1 + 1) for y in range(SEA_TOP, SEA_TOP + 3)}
    stone.update(ores({x: SEA_TOP + 4 for x in range(x0, x1 + 1)}, DEEP - 2, 12, 260))
    room, water = {}, {}
    for x in range(TUNNEL[0], TUNNEL[1] + 1):
        low = vault_row(x)
        room.update(rect(x, VAULT_TOP - 6, x, low - 1, t["vault"]))
        room[(x, low - 1)] = t["rim"]
        room.update(rect(x, low, x, WATERLINE - 1, AIR))
        water.update(rect(x, WATERLINE, x, TUNNEL_BED - 1, WATER))
        room.update(rect(x, TUNNEL_BED, x, TUNNEL_BED + 1, t["vault"]))
    # Подводная часть: на дне светлая плитка, сверху и снизу — тёмный кирпич.
    room.update(rect(REEF[0], REEF_TOP - 8, REEF[1], REEF_TOP - 1, t["deep"]))
    room.update(rect(REEF[0], REEF_TOP, REEF[1], REEF_BED - 1, AIR))
    room.update(checker(REEF[0], REEF_BED, REEF[1], REEF_BED, t["shell"], t["white"], 2))
    room.update(rect(REEF[0], REEF_BED + 1, REEF[1], REEF_BED + 9, t["deep"]))
    # Колодец и белый зал над ним.
    room.update(rect(REEF[1] + 1, WHITE_FLOOR, FIELD[1], WELL_BED + 6, t["navy"]))
    room.update(rect(WELL[0], WHITE_FLOOR, WELL[1], WELL_BED, AIR))
    room.update(rect(WHITE_HALL[0] - 1, WHITE_TOP - 2, WHITE_HALL[1] + 1, WHITE_FLOOR - 1, t["white"]))
    room.update(rect(*[WHITE_HALL[0], WHITE_TOP], *[WHITE_HALL[1], WHITE_FLOOR - 1], AIR))
    room.update(checker(WHITE_HALL[0] - 1, WHITE_FLOOR, WHITE_HALL[1] + 1, WHITE_FLOOR, t["shell"], t["white"], 2))
    room.update(rect(WHITE_HALL[0] - 1, WHITE_FLOOR + 1, WHITE_HALL[1] + 1, WHITE_FLOOR + 2, t["white"]))
    for x in (WELL[0] - 1, WELL[1] + 1):
        room.update(rect(x, WHITE_FLOOR - 1, x, WHITE_FLOOR + 2, t["rim"]))
    for x in range(WHITE_STAIRS, WHITE_HALL[1] + 1):
        room.update(rect(x, WHITE_FLOOR - 1 - (x - WHITE_STAIRS), x, WHITE_FLOOR - 1, t["shell"]))
    water.update(rect(WELL[0], WHITE_FLOOR, WELL[1], WELL_WATER, WATER))
    room.update(rect(WELL[0], WELL_WATER + 1, WELL[1], WELL_WATER + 1, t["navy"]))      # вода игры течёт: держит её дно
    return [
        fill(x0, SKY_TOP, x1, SEA_TOP - 1, AIR),
        fill(x0, SEA_TOP, x1, DEEP, T["STONE"]),
        put(stone),
        put(room),
        put({cell: AIR for cell in water}),
        put(water),
        relief({x: SEA_TOP for x in range(x0, x1 + 1)}),
    ]


def sea_props():
    t = tiles("sea")
    # Ход: кирпич под сводами, опоры и красные окна между ними.
    back = rect(TUNNEL[0], VAULT_TOP - 1, TUNNEL[1], TUNNEL_BED - 1, t["vault"])
    piers, fires, lights = {}, {}, []
    for x in range(TUNNEL[0], TUNNEL[1] + 1, SPAN):
        piers.update(rect(x - 1, VAULT_TOP - 1, x + 1, TUNNEL_BED - 1, t["rim"]))
        for side in (3, 9):
            fires.update(rect(x + side + 1, 53, x + side + 2, 55, t["fire"]))
            lights.append([x + side + 2, 54.5, 4.2])
    reef = rect(REEF[0], REEF_TOP, REEF[1], REEF_BED - 1, t["teal"])
    for y in (REEF_TOP, REEF_BED - 1):
        reef.update(rect(REEF[0], y, REEF[1], y, t["deep"]))
    for x in range(REEF[0] + 5, REEF[1], 18):
        reef.update(rect(x, REEF_TOP, x + 1, REEF_BED - 1, t["deep"]))
    a, b, top, low = NICHE
    niche = rect(a, top, b, low, T["OBSIDIAN"])
    reef.update({cell: t["rim"] for cell in around(niche)})
    reef = {cell: tile for cell, tile in reef.items() if cell not in niche}
    weeds = {}
    for k, x in enumerate(range(REEF[0] + 2, SHADE[1], 5)):
        spot = x + (k * 7) % 4
        if not a - 2 <= spot <= b + 2:
            weeds.update(rect(spot, REEF_BED - 1 - (k * 5) % 3, spot, REEF_BED - 1, T["FOLIAGE"] if k % 3 else T["MOSS"]))
    shades = [(REEF[0], SHADE[0] - 1, "#B8D4CC"), (SHADE[0], SHADE[1] - 1, "#6C8E98"), (SHADE[1], SHADE[2] - 1, "#3A5068"),
              (SHADE[2], REEF[1], "#18223C")]
    glass, frame = well_window()
    well = rect(WELL[0], WHITE_FLOOR, WELL[1], WELL_BED, t["navy"])
    for y in range(WELL_BED - 6, WELL_WATER, -8):
        well.update(rect(WELL[0], y, WELL[1], y, t["vault"]))
    well = {cell: tile for cell, tile in well.items() if cell not in glass}
    high, low_row = white_windows()
    white = rect(WHITE_HALL[0], WHITE_TOP, WHITE_HALL[1], WHITE_FLOOR - 1, t["shell"])
    for y in (WHITE_TOP, 31, WHITE_FLOOR - 1):
        white.update(rect(WHITE_HALL[0], y, WHITE_HALL[1], y, t["white"]))
    white.update({cell: t["white"] for cell in around(high | low_row) if WHITE_HALL[0] <= cell[0] <= WHITE_HALL[1]})
    white = {cell: tile for cell, tile in white.items() if cell not in high | low_row}
    columns = {}
    for x in range(WHITE_HALL[0] + 6, WHITE_HALL[1], 12):
        columns.update(rect(x, WHITE_TOP, x + 1, WHITE_FLOOR - 1, t["white"]))
        for y in (31, WHITE_FLOOR - 1):
            columns.update(rect(x - 1, y, x + 2, y, t["shell"]))
    return [
        {"wall": False},
        wall("своды", back, tone="#8C82A8"),
        wall("опоры", piers, tone="#7C80AC"),
        wall("огни", fires, lit=True, lights=lights, glow="#FF4A2C"),
        *[wall(f"плитка {k}", {cell: tile for cell, tile in reef.items() if one <= cell[0] <= two}, tone=tone)
          for k, (one, two, tone) in enumerate(shades)],
        wall("ниша", niche, tone="#4A4A7C"),
        wall("водоросли", weeds, tone="#8CC0A4"),
        wall("колодец", well, tone="#8088B8"),
        wall("переплёт", {cell: t["rim"] for cell in frame if WELL[0] <= cell[0] <= WELL[1]}, tone="#8890C4"),
        night("Окно колодца", glass, many=1.2),
        wall("глубина", {cell: t["white"] for cell in low_row}, tone="#B2503C"),
        wall("белый зал", white, tone="#B9AFC8"),
        wall("колонны", columns, tone="#E4DCEC"),
        night("Ночь", high, many=0.8),
    ]


# ------------------------------------------------------------------ БАШНЯ: винтовая лестница, холм с глазом, терраса
SPIRAL = (48.0, 22.0)            # винтовая лестница: середина и радиус, столбцов
SPIRAL_ROWS = (12, 86)           # её колодец, рядов
SPIRAL_LOW, SPIRAL_TURN = 78, 22    # откуда начинается и сколько рядов в витке
HILL_KEYS = ((78, 82), (98, 76), (112, 70), (125, 63), (156, 63), (166, 66), (173, 68), (232, 68))
PATH = (99, 129)                 # ступени по склону
TOWER = (130, 63)                # левый столбец башни и ряд, на котором она стоит
EYE = (TOWER[0] + 5.0, TOWER[1] - 25.5)      # глаз в кубе
TERRACE, TERRACE_FLOOR = (174, 231), 44
BIG_WALL = 198                   # левый край вогнутой стены
LOW_WALL = 194                   # и её подножия


def spiral_row(x, turn, front=True):
    """Ряд ступени над столбцом x: винт сбоку. Передняя половина витка идёт вверх направо, задняя — налево."""
    middle, radius = SPIRAL
    part = math.acos(max(-1.0, min(1.0, (middle - x - 0.5) / radius))) / math.pi
    return round(SPIRAL_LOW - SPIRAL_TURN * (turn + (part / 2 if front else 1 - part / 2)))


def spiral_columns():
    return range(int(SPIRAL[0] - SPIRAL[1]), int(SPIRAL[0] + SPIRAL[1]))


def hill_row(x):
    return slope(HILL_KEYS, x)


def tower_setup():
    t = tiles("tower")
    x0, x1 = FIELD
    top, low = SPIRAL_ROWS
    left, right = spiral_columns()[0], spiral_columns()[-1]
    ground = {x: top - 4 if x <= right + 6 else TERRACE_FLOOR if x >= TERRACE[0] else hill_row(x) for x in range(x0, x1 + 1)}
    earth = bedrock({x: row for x, row in ground.items() if right + 6 < x < TERRACE[0]}, DEEP - 6, 21, t["hill"], veins=60, near=(90, 170))
    earth.update({(x, y): T["DIRT"] for x in range(x0, right + 7) for y in range(top - 4, top)})
    for x in range(PATH[0], PATH[1] + 1):
        earth[(x, ground[x])] = t["tread"]
    room = rect(left - 6, top, right + 6, low + 6, t["slate"])
    room.update(rect(left, top, right, low, AIR))
    room.update(rect(left, low + 1, right, low + 1, t["tread"]))
    # Передние половины витков — клетки мира: ступень, под ней сланец и серебряная кромка.
    for turn in range(3):
        for x in spiral_columns():
            row = spiral_row(x, turn)
            for y, tile in ((row, t["tread"]), (row + 1, t["slate"]), (row + 2, t["silver"])):
                if top <= y <= low:
                    room[(x, y)] = tile
    # Терраса: пол, под ним красные решётки.
    a, b = TERRACE
    room.update(rect(a, TERRACE_FLOOR, b, TERRACE_FLOOR + 24, t["plaster"]))
    for x in range(a + 4, b - 6, 11):
        room.update(rect(x, TERRACE_FLOOR + 5, x + 6, TERRACE_FLOOR + 9, AIR))
    # Ступени справа от башни.
    for k in range(4):
        room.update(rect(TOWER[0] + 16 + k, TOWER[1] - 4 + k, TOWER[0] + 16 + k, TOWER[1] - 1, t["plaster"]))
    return [
        fill(x0, SKY_TOP, x1, DEEP, AIR),
        fill(x0, DEEP - 5, x1, DEEP, T["STONE"]),
        put(earth),
        put(room),
        relief(ground),
    ]


def lattice(x0, y0, x1, y1):
    """Окно башни: верхние углы срезаны."""
    return {(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)} - {(x0, y0), (x1, y0)}


def tower_props():
    t = tiles("tower")
    top, low = SPIRAL_ROWS
    middle, radius = SPIRAL
    # Стена колодца — круглая: к краям темнее.
    rings = [(0.0, 9.0, "#8E98BC"), (9.0, 15.0, "#747EA2"), (15.0, 19.5, "#565F80"), (19.5, 30.0, "#3C4460")]
    drum = rect(spiral_columns()[0], top, spiral_columns()[-1], low, t["slate"])
    flights, doors, panes, holes, sills, lights = {}, {}, {}, {}, {}, []
    for turn in range(-1, 3):
        for x in spiral_columns():
            row = spiral_row(x, turn, front=False)
            for y, tile in ((row, t["tread"]), (row + 1, t["slate"]), (row + 2, t["silver"])):
                if top <= y <= low:
                    flights[(x, y)] = tile
        for k, x in enumerate(range(int(middle - radius) + 5, int(middle + radius) - 5, 6)):
            row = min(spiral_row(x, turn, front=False), spiral_row(x + 1, turn, front=False))
            if row - 9 < top or row > low:
                continue
            if (k + turn) % 3 == 0:
                panes.update(rect(x, row - 6, x + 1, row - 5, t["pane"]))
                holes.update(rect(x + 3, row - 7, x + 4, row - 5, T["OBSIDIAN"]))
            else:
                doors.update(rect(x, row - 4, x + 1, row - 1, t["door"]))
                holes.update(rect(x, row - 8, x + 1, row - 7, T["OBSIDIAN"]))
                lights.append([x + 1, row - 2, 3.4])
        # Между маршами витка — стрельчатые синие окна в серебряной кромке.
        for x in (31, 37, 43, 49, 55):
            high, deep = spiral_row(x, turn, front=False) + 3, spiral_row(x, turn)
            if turn < 0 or deep - high < 6:
                continue
            y = (high + deep) // 2 - 2
            sills.update({cell: t["silver"] for cell in around(rect(x, y, x + 1, y + 2, AIR))})
            sills[(x - 1, y - 1)] = sills[(x + 2, y - 1)] = t["slate"]
            panes.update(rect(x, y, x + 1, y + 2, t["pane"]))
            lights.append([x + 1, y + 1.5, 2.6])
    # Башня: шар сбоку, тело, основание и куб с глазом.
    left, floor = TOWER
    ball = {cell: t["plaster"] for cell in disc(left - 1.4, floor - 26.0, 3.0)}
    body = rect(left, floor - 21, left + 7, floor - 7, t["plaster"])
    for k, more in enumerate((1, 1, 2, 3, 5)):
        body.update(rect(left + 8, floor - 12 + k, left + 7 + more, floor - 12 + k, t["plaster"]))
    base = rect(left, floor - 7, left + 15, floor - 1, t["plaster"])
    cube = rect(left - 1, floor - 31, left + 10, floor - 21, t["plaster"])
    edges = rect(left, floor - 20, left, floor - 8, t["plaster"])
    edges.update(rect(left - 1, floor - 21, left + 10, floor - 21, t["plaster"]))
    edges.update(rect(left + 10, floor - 30, left + 10, floor - 21, t["plaster"]))
    edges.update(rect(left + 15, floor - 6, left + 15, floor - 1, t["plaster"]))
    grids = {cell: t["fire"] for cell in lattice(left + 6, floor - 6, left + 12, floor - 2) | lattice(left + 3, floor - 17, left + 5, floor - 15)}
    grids.update({(left, y): t["fire"] for y in (floor - 18, floor - 17, floor - 11, floor - 10, floor - 5, floor - 4)})
    # Внизу, в долине, — такие же башни поменьше, с огоньками.
    valley, sparks = {}, {}
    for x, tall in ((86, 9), (95, 13), (104, 8), (113, 11), (152, 12), (163, 15), (170, 10)):
        base_row = 84
        head = base_row - 12 - tall
        valley.update(rect(x, head, x + 2, base_row, t["plaster"]))
        valley.update(rect(x - 1, head - 4, x + 3, head - 1, t["plaster"]))
        sparks.update({(x + 1, head - 3): t["fire"], (x + 1, head + 3): t["door"], (x, head + 7): t["door"]})
    # Терраса: низкая стенка плавно переходит в высокую.
    big = {}
    for y in range(SKY_TOP + 4, TERRACE_FLOOR):
        bend = max(0.0, (y - (TERRACE_FLOOR - 12)) / 8.0)
        edge = LOW_WALL if y >= TERRACE_FLOOR - 4 else BIG_WALL - round((BIG_WALL - LOW_WALL) * min(1.0, bend * bend))
        big.update(rect(edge, y, FIELD[1], y, t["plaster"]))
    brink = {(min(x for x, row in big if row == y), y): t["plaster"] for y in range(SKY_TOP + 4, TERRACE_FLOOR)}
    cellar, bars = {}, []
    for x in range(TERRACE[0] + 4, TERRACE[1] - 6, 11):
        cellar.update({cell: t["fire"] for cell in lattice(x, TERRACE_FLOOR + 5, x + 6, TERRACE_FLOOR + 9)})
        cellar.update({(x + k, TERRACE_FLOOR + 5): T["OBSIDIAN"] for k in (0, 6)})
        bars.append([x + 3.5, TERRACE_FLOOR + 7.5, 5.0])
    return [
        {"wall": False},
        *[wall(f"сланец {k}", {cell: tile for cell, tile in drum.items() if near <= abs(cell[0] + 0.5 - middle) < far}, tone=tone)
          for k, (near, far, tone) in enumerate(rings)],
        wall("проёмы", holes, tone="#5A5A86"),
        wall("кромки", sills, tone="#8E98C4"),
        wall("марши", flights, tone="#8A86A6"),
        wall("двери", doors, lit=True, lights=lights, glow="#FF7A2C"),
        wall("синие окна", panes, lit=True, tone="#9CB4FF"),
        wall("долина", valley, tone="#403A7C"),
        wall("огни долины", sparks, tone="#C08A8A", lit=True),
        wall("шар", ball, tone="#7E6BA6"),
        wall("основание", base, tone="#B9A5DC"),
        wall("тело", body, tone="#A793CC"),
        wall("куб", cube, tone="#C6B2E6"),
        wall("рёбра", edges, tone="#7F6CA8"),
        wall("решётки", grids, lit=True, lights=[[left + 9.5, floor - 3.5, 4.6]], glow="#FF4A2C"),
        wall("большая стена", big, tone="#9C88C2"),
        wall("край стены", brink, tone="#C2AEE2"),
        wall("подвал", cellar, lit=True, lights=bars, glow="#FF4A2C"),
        {"name": "Глаз", "kind": "eye", "depth": "wall", "at": [EYE[0] * 16, EYE[1] * 16], "now": {"zoom": 2, "big": 0, "gx": -0.3, "gy": 0.3}},
    ]


# ------------------------------------------------------------------ ВЕЧНЫЕ НОРЫ: сад, рупор, слушатели, аркада, красный сад
BURROW_FLOOR = 52
GARDEN = (14, 67)                # сад на уступах
TERRACES = ((14, 31, 36), (48, 67, 39), (19, 40, 45), (46, 67, 48))      # столбцы и верх уступов
FAR_TERRACES = ((28, 51, 33), (38, 53, 42))                              # такие же позади
POND = (33, 45)
GARDEN_SKY = (36, 44, 21, 33)    # окно в синее небо: столбцы и ряды
NICHE_ROWS, NICHE_STEP = (18, 25, 32, 39, 46), 7     # этажи красных ниш и через сколько столбцов они идут
HORN_WALL = (68, 95)
HORN = (81.0, 44.0)              # рупор в серой стене
CHAPEL_WALL = (96, 127)
CHAPEL = (110.5, 49.5, 6.8)      # чёрная арка слушателей: середина и радиус проёма
CHAPEL_STEPS = ((99, 105, 50), (106, 108, 51), (112, 114, 51), (115, 121, 50))
CHAPEL_HORN = (110.5, 45.8)
ARCADE = (128, 176)
VANISH = (152.0, 45.0)           # точка схода аркады
ARCADE_NEAR, ARCADE_STEP = 0.72, 1.4     # глубина ближней арки и во сколько раз дальше следующая
ARCADE_HALF, ARCADE_LOW = 11, 7  # на глубине 1: полуширина прохода и пол под точкой схода
ARCADE_DEEP = 66                 # до этого ряда уходит под ноги пол аркады
ARCADE_HORN = (163.2, 41.0)
RED_GARDEN = (177, 232)
LADY_X = 206.0
GARDEN_HORN = (198.5, 45.6)


def terrace(x0, x1, top, grass, stone):
    """Уступ сада: трава в каменном бортике, низ скруглён."""
    cells = {}
    for k, inset in enumerate((0, 0, 1, 3)):
        a = x0 + (inset if x0 > GARDEN[0] else 0)
        b = x1 - (inset if x1 < GARDEN[1] else 0)
        cells.update(rect(a, top + k, b, top + k, stone))
    cells.update(rect(x0 + (x0 > GARDEN[0]), top, x1 - (x1 < GARDEN[1]), top, grass))
    return cells


def palm(x, floor, tall=5):
    """Пальма: ствол из коры и листья дугами."""
    cells = {(x, y): T["BARK"] for y in range(floor - tall, floor)}
    for dx, dy in ((0, -2), (-1, -2), (1, -2), (0, -1), (-1, -1), (1, -1), (-2, -1), (2, -1), (-3, -1), (3, -1), (-3, 0), (3, 0), (-4, 0), (4, 0),
                   (-4, 1), (4, 1), (-1, 0), (1, 0), (-2, 1), (2, 1), (-2, 0), (2, 0)):
        cells[(x + dx, floor - tall + dy)] = T["FOLIAGE"]
    return cells


def hedge(x0, x1, floor, low, high, seed, leaf=T["FOLIAGE"]):
    """Живая изгородь: листва с неровным верхом."""
    rng = random.Random(seed)
    cells, top = {}, floor - (low + high) // 2
    for x in range(x0, x1 + 1):
        top = max(floor - high, min(floor - low, top + rng.choice((-1, 0, 0, 1))))
        cells.update(rect(x, top, x, floor - 1, leaf))
    return cells


def garden_niches():
    """Красные ниши этажами: в каждой живут; где окно в небо — их нет."""
    a, b, _top, low = GARDEN_SKY
    out = []
    for k, top in enumerate(NICHE_ROWS):
        for x in range(GARDEN[0] + 1 + 3 * (k % 2), GARDEN[1] - 3, NICHE_STEP):
            if top > low or x + 3 < a - 1 or x > b + 1:
                out.append(arch(x, x + 3, top, top + 5))
    return out


def arcade_plan(t):
    """Арка вокруг точки схода на глубине 1: → (ребро, изнанка, простенок, окна). Дальние — те же, но мельче."""
    rib, inner, side, light = {}, {}, {}, {}
    for y in range(-30, ARCADE_LOW):
        for x in range(-30, 30):
            dx, dy = abs(x + 0.5), y + 0.5
            gap = dx - ARCADE_HALF if dy > -5 else math.hypot(dx, dy + 5) - ARCADE_HALF
            if gap < 0 or gap > 8.5:
                continue
            if gap < 1.6:
                rib[(x, y)] = t["violet"]
            elif gap < 2.4:
                inner[(x, y)] = t["rose"]
            elif 3.0 <= gap < 4.6 and -9 <= y < 2:
                light[(x, y)] = t["pearl"]
            else:
                side[(x, y)] = t["violet"]
    return rib, inner, side, light


def arcade_depths():
    """Глубины арок от дальней к ближней."""
    return [ARCADE_NEAR * ARCADE_STEP ** k for k in range(8, -1, -1)]


def dim(tone, part):
    """Тон потемнее: part — сколько света осталось."""
    return "#" + "".join(f"{round(int(tone[k:k + 2], 16) * part):02X}" for k in (1, 3, 5))


def tub(x0, x1, tall, t):
    """Розовая кадка: края скруглены, внутри трава и кусты. Ноль — на полу."""
    cells = {}
    for y in range(-tall, 0):
        inset = 1 if y in (-1,) else 0
        cells.update(rect(x0 + inset, y, x1 - inset, y, t["rose"]))
    for x in range(x0 + 1, x1):
        if (x * 7 + x0) % 3:
            cells[(x, -tall - 1)] = T["FOLIAGE"] if (x * 5 + x0) % 4 else T["MOSS"]
    return cells


def shifted(cells, x, y):
    return {(cx + x, cy + y): tile for (cx, cy), tile in cells.items()}


def burrows_setup():
    t = tiles("burrows")
    x0, x1 = FIELD
    floor = BURROW_FLOOR
    front = {}
    ground = rect(GARDEN[0], floor, GARDEN[1], floor, t["turf"])
    ground.update(rect(GARDEN[0], floor + 1, GARDEN[1], floor + 3, T["DIRT"]))
    ground.update(rect(HORN_WALL[0], floor, HORN_WALL[1], floor + 3, t["grey"]))
    ground.update(rect(CHAPEL_WALL[0], floor, CHAPEL_WALL[1], floor + 3, t["rose"]))
    for a, b, top in CHAPEL_STEPS:
        ground.update(rect(a, top, b, floor - 1, t["rose"]))
    ground.update(rect(RED_GARDEN[0], floor, RED_GARDEN[1], floor, t["turf"]))
    ground.update(rect(RED_GARDEN[0], floor + 1, RED_GARDEN[1], floor + 3, T["DIRT"]))
    ground.update(rect(ARCADE[0], floor, ARCADE[1], ARCADE_DEEP - 1, AIR))
    a, b = POND
    ground.update(rect(a - 1, floor, b + 1, floor + 3, t["chalk"]))
    water = rect(a, floor, b, floor + 1, WATER)
    # Кадки аркады на переднем плане.
    for x, y, wide, tall in ((131, floor + 1, 11, 3), (162, floor + 1, 12, 3), (134, floor + 10, 12, 4), (159, floor + 12, 14, 5)):
        front.update(shifted(tub(0, wide, tall, t), x, y))
    front.update(tree(136, floor - 3, 5, 3.1))
    front.update(tree(168, floor - 3, 6, 3.3))
    # Красный сад: деревья по краям.
    for x, tall, crown in ((192, 5, 3.0), (219, 6, 3.3), (186, 4, 2.6), (227, 4, 2.4)):
        front.update(tree(x, floor, tall, crown))
    ground_row = {x: ARCADE_DEEP if ARCADE[0] <= x <= ARCADE[1] else floor for x in range(x0, x1 + 1)}
    return [
        fill(x0, SKY_TOP, x1, DEEP, AIR),
        fill(x0, floor + 4, x1, DEEP, T["STONE"]),
        put(ground),
        put(front),
        put({cell: AIR for cell in water}),
        put(water),
        relief(ground_row),
    ]


def far_garden(t):
    """Дальние деревья и кусты сада."""
    cells = {}
    for x, row, tall, crown in ((31, 33, 3, 2.5), (48, 33, 4, 2.9), (51, 42, 4, 2.4), (40, 42, 2, 2.0)):
        cells.update(tree(x, row, tall, crown))
    for u, v, row in FAR_TERRACES:
        cells.update(hedge(u + 1, v - 1, row, 1, 2, u, t["bush"]))
    return cells


def garden_walls(t):
    """Подземный сад: этажи красных ниш, окно в небо, уступы с деревьями — дальние темнее."""
    a, b = GARDEN
    floor = BURROW_FLOOR
    niches = garden_niches()
    x0, x1, top, low = GARDEN_SKY
    sky = arch(x0, x1, top, low + 1)
    holes = set(sky).union(*niches)
    face = {cell: t["pearl"] for cell in rect(a, 16, b, floor - 1, 0) if cell not in holes}
    # Ниша светится снизу: чем выше, тем темнее.
    glow = [{}, {}, {}]
    plants, rims, lights = {}, {}, []
    for k, niche in enumerate(niches):
        left, head = min(x for x, _ in niche), min(y for _, y in niche)
        for x, y in niche:
            glow[0 if y < head + 2 else 1 if y < head + 4 else 2][(x, y)] = t["rose"]
        rims.update({cell: t["chalk"] for cell in around(niche) if cell not in holes and cell[1] < head + 3})
        for dx, tall in enumerate(((1, 2, 2, 0), (0, 1, 2, 1), (2, 1, 0, 1))[k % 3]):
            plants.update(rect(left + dx, head + 5 - tall, left + dx, head + 4, t["bush"]))
        lights.append([left + 2.0, head + 4.2, 3.4])
    far, near, grass, trees, bushes, vines = ({} for _ in range(6))
    for u, v, row in FAR_TERRACES:
        far.update(terrace(u, v, row, t["turf"], t["chalk"]))
    for u, v, row in TERRACES:
        near.update(terrace(u, v, row, t["chalk"], t["chalk"]))
        grass.update(rect(u + (u > a), row, v - (v < b), row, t["turf"]))
    for x, row, tall, crown in ((27, 36, 3, 2.7), (52, 39, 5, 3.4), (22, 45, 2, 1.9), (37, 45, 4, 2.7), (64, 48, 3, 2.4), (22, floor, 4, 2.5)):
        trees.update(tree(x, row, tall, crown))
    for x, row, tall in ((17, 36, 5), (62, 39, 6), (50, 48, 4)):
        trees.update(palm(x, row, tall))
    for u, v, row, seed in ((14, 24, 36, 3), (55, 60, 39, 4), (24, 30, 45, 6), (52, 58, 48, 7), (14, 31, floor, 9), (47, 67, floor, 11)):
        bushes.update(hedge(u, v, row, 0, 2, seed, t["bush"]))
    for x, row, long in ((16, 40, 2), (21, 40, 3), (29, 38, 2), (50, 41, 2), (58, 43, 3), (65, 43, 2), (22, 48, 2), (27, 49, 2), (36, 48, 2), (49, 51, 1), (60, 52, 1),
                         (32, 36, 3), (45, 36, 2), (50, 35, 2)):
        vines.update(rect(x, row, x, min(floor - 1, row + long - 1), T["FOLIAGE"]))
    posts = {}
    for x, row in ((34, 36), (35, 36), (45, 45), (46, 45)):
        posts.update(rect(x, row, x, floor - 1, t["pearl"]))
    ceiling = rect(a, 8, b, 15, T["OBSIDIAN"])
    bulbs = [[x + 0.5, y + 0.5, 1.6, 0.22] for k, x in enumerate(range(a + 2, b, 4)) for y in (11 + k % 3 * 2,)]
    return [
        wall("потолок", ceiling, tone="#2A2A48", lights=bulbs, glow="#FFE2B0"),
        *[wall(f"ниши {k}", cells, lit=True, tone=tone) for k, (cells, tone) in enumerate(zip(glow, ("#8E2A28", "#C83A2C", "#FF5A34")))],
        wall("зелень ниш", plants, tone="#243E30"),
        wall("стена сада", face, tone="#7C789E"),
        wall("кромки ниш", rims, tone="#A69EC4", lights=lights, glow="#FF4A2C"),
        wall("столбы сада", posts, tone="#6C6A92"),
        wall("дальние деревья", far_garden(t), tone="#4C7468"),
        wall("дальние уступы", far, tone="#8E8CAE"),
        wall("деревья уступов", trees, tone="#7CBC82"),
        wall("кусты уступов", bushes, tone="#E8F4E0"),
        wall("уступы", near, tone="#DCD6EA"),
        wall("трава уступов", grass, tone="#FFFFFF"),
        wall("лозы", vines, tone="#5C9A6C"),
        wall("дно пруда", rect(POND[0], floor, POND[1], floor + 1, t["pearl"]), tone="#5E7CB0"),
    ]


def horn_wall(t):
    """Серая плитка: у рупора светлее, к краям кадра темнее."""
    a, b = HORN_WALL
    cells = rect(a, 26, b, BURROW_FLOOR - 1, t["grey"])
    rings = ((0.0, 3.4, "#F2F2EA"), (3.4, 4.8, "#D2D4CE"), (4.8, 6.6, "#ACB0AE"), (6.6, 9.0, "#848A8E"), (9.0, 60.0, "#5C626C"))
    out = []
    for k, (near, far, tone) in enumerate(rings):
        ring = {(x, y): tile for (x, y), tile in cells.items() if near <= math.hypot(x + 0.5 - HORN[0], (y + 0.5 - HORN[1]) * 1.15) < far}
        out.append(wall(f"плитка рупора {k}", ring, tone=tone))
    return out


def chapel_walls(t):
    """Розовая стена с чёрной аркой, в ней — столб с рупором."""
    a, b = CHAPEL_WALL
    cx, cy, r = CHAPEL
    flat, ring, inner, dark = {}, {}, {}, {}
    for (x, y), _tile in rect(a, 26, b, BURROW_FLOOR - 1, 0).items():
        far = math.hypot(x + 0.5 - cx, min(0.0, y + 0.5 - cy)) if y + 0.5 < cy else abs(x + 0.5 - cx)
        (dark if far <= r else inner if far <= r + 0.9 else ring if far <= r + 2.0 else flat)[(x, y)] = t["ink"] if far <= r else t["rose"]
    windows = set()
    for x in (99, 104, 115, 120):
        windows.update(oval(x, 32, 3, 4))
    post = rect(int(CHAPEL_HORN[0]), int(CHAPEL_HORN[1]), int(CHAPEL_HORN[0]), BURROW_FLOOR - 1, t["pearl"])
    return [
        wall("тьма арки", dark, tone="#241C38"),
        wall("розовая стена", flat, tone="#B878A0"),
        wall("ребро арки", ring, tone="#F0B4D0"),
        wall("изнанка арки", inner, tone="#8E3A3C"),
        wall("окна арки", {cell: t["rose"] for cell in windows}, lit=True, tone="#FF5A34",
             lights=[[x + 1.5, 34.0, 3.6] for x in (99, 104, 115, 120)], glow="#FF5A48"),
        wall("столб арки", post, tone="#7C6E9C"),
    ]


def arcade_walls(t):
    """Аркада уходит в глубину: одинаковые арки всё мельче и темнее, пол шашкой, цепочка красных ламп."""
    rib, inner, side, light = arcade_plan(t)
    walls = [wall("глубина", rect(ARCADE[0], 14, ARCADE[1], ARCADE_DEEP - 1, t["ink"]), tone="#16122C")]
    # Пол: полоски плитки, чем дальше — тем уже и ниже.
    near, step, wide = 0.36, 0.12, 2.2
    count = 34
    for k in range(count - 1, -1, -1):
        z0, z1 = near + k * step, near + (k + 1) * step
        top, low = VANISH[1] + ARCADE_LOW / z1, VANISH[1] + ARCADE_LOW / z0
        size = (wide / ((z0 + z1) / 2), low - top)
        row = {(x, 0): t["pearl"] if (x + k) % 2 == 0 else t["ink"] for x in range(-6, 6)}
        light_left = max(0.16, min(1.0, 1.12 - 0.27 * z0))
        walls.append(scaled(f"пол {k}", row, (VANISH[0], top), size, tone=dim("#D8D2F4", light_left)))
    for k, z in enumerate(arcade_depths()):
        glow = max(0.13, min(1.0, 1.18 - 0.23 * z))
        for name, cells, tone in (("простенок", side, "#5A54B4"), ("свет", light, "#7C9CF8"), ("изнанка", inner, "#D47CB4"), ("ребро", rib, "#C4BCFF")):
            walls.append(scaled(f"{name} {k}", cells, VANISH, (1 / z, 1 / z), tone=dim(tone, glow * (1.0 if name != "изнанка" else 0.8))))
        # Кадки с деревьями вдоль прохода — на своей глубине.
        if 0.9 < z < 5.0:
            pots = {}
            for a, b, tall, crown in ((-10, -6, 4, 2.4), (6, 10, 5, 2.6)):
                pots.update(shifted(tub(a, b, 2, t), 0, ARCADE_LOW))
                pots.update(tree((a + b) // 2, ARCADE_LOW - 2, tall, crown))
            walls.append(scaled(f"кадки {k}", pots, VANISH, (1 / (z * 1.12), 1 / (z * 1.12)), tone=dim("#B4AEDC", glow)))
    lamps, z = [], 0.86
    while z < 12:
        lamps.append([VANISH[0], round(VANISH[1] - 14.4 / z, 3), round(1.9 / z + 0.25, 3), round(max(0.09, 0.62 / z), 3)])
        z *= 1.19
    walls.append(wall("свет в конце", {}, lights=[[VANISH[0], VANISH[1] - 0.3, r] for r in (4.4, 3.1, 1.7)], glow="#2C3CB4"))
    walls.append(wall("лампы аркады", {}, lights=lamps, glow="#FF3A22"))
    walls.append(wall("блик на полу", {}, lights=[[VANISH[0], 53.6, 3.4], [VANISH[0], 51.0, 1.8]], glow="#8CA0FF"))
    return walls


def red_garden_walls(t):
    """Синий задник, изгородь в три ряда и столбик с рупором."""
    a, b = RED_GARDEN
    floor = BURROW_FLOOR
    back = rect(a, 30, b, floor - 1, t["pearl"])
    roof = rect(a, 14, b, 29, t["chalk"])
    far = {cell: tile for cell, tile in hedge(a, b, floor, 4, 8, 5).items()}
    mid = {cell: tile for cell, tile in hedge(a, b, floor, 2, 6, 8).items() if abs(cell[0] + 0.5 - LADY_X) > 3 or cell[1] > floor - 3}
    near = {cell: tile for cell, tile in hedge(a, b, floor, 1, 3, 13).items() if abs(cell[0] + 0.5 - LADY_X) > 5 or cell[1] > floor - 2}
    trunks = {}
    for x, tall, crown in ((199, 8, 2.8), (213, 9, 3.0), (189, 9, 3.2), (223, 8, 2.8)):
        trunks.update(tree(x, floor, tall, crown))
    post = rect(int(GARDEN_HORN[0]), int(GARDEN_HORN[1]), int(GARDEN_HORN[0]), floor - 1, t["chalk"])
    return [
        wall("синий задник", back, tone="#33439E"),
        wall("свод сада", roof, tone="#5C5470", lights=[[x + 0.5, 27.5, 3.0, 0.5] for x in range(a + 5, b, 9)], glow="#FFE2B0"),
        wall("деревья сада", trunks, tone="#2F4E66"),
        wall("изгородь дальняя", far, tone="#2C5458"),
        wall("изгородь средняя", mid, tone="#3F6E5C"),
        wall("столбик рупора", post, tone="#A8A0C4"),
        wall("изгородь ближняя", near, tone="#5A8C66"),
    ]


def burrows_props():
    t = tiles("burrows")
    floor = BURROW_FLOOR
    horns = [{"name": name, "kind": "horn", "depth": "wall", "at": [x * 16, y * 16], "face": face,
              "now": {"out": out, "turn": 200, "wave": 0, "zoom": zoom}}
             for name, (x, y), zoom, face, out in (("Рупор", HORN, 1, 1, 0), ("Рупор арки", CHAPEL_HORN, 0.6, 1, 1),
                                                   ("Рупор аркады", ARCADE_HORN, 0.8, 1, 1), ("Рупор сада", GARDEN_HORN, 0.7, 1, 1))]
    rng = random.Random(4)
    flowers = []
    for k in range(18):
        side = -1 if k % 2 else 1
        x = LADY_X + side * (2.6 + (k // 2) * 1.35 + rng.uniform(-0.3, 0.3))
        flowers.append({"name": f"Цветок {k}", "kind": "bloom", "depth": "back", "at": [round(x * 16), floor * 16],
                        "face": side, "now": {"kindof": k % 3, "zoom": round(rng.uniform(0.9, 1.35), 2)}})
    a, b, top, low = GARDEN_SKY
    ledges = set().union(*[terrace(u, v, row, 0, 0) for u, v, row in FAR_TERRACES])
    sky = night("Небо сада", arch(a, b, top, low + 1) - set(far_garden(t)) - ledges, many=0.8)
    return [{"wall": False}, *garden_walls(t), *horn_wall(t), *chapel_walls(t), *arcade_walls(t), *red_garden_walls(t), sky, *horns, *flowers]


# ------------------------------------------------------------------ ВОСПОМИНАНИЕ: зал Мурлита из первой части
MEMORY_AXIS, MEMORY_FLOOR = 100, 60      # ось каменной головы и пол зала
MEMORY_HALL = (84, 132, 34)              # столбцы и свод


def memory_head():
    """Мурлит — той же головой, что в первой части (tools/video/star_director.py)."""
    import star_director as S1

    return {(x - S1.HEAD_CX + MEMORY_AXIS, y - S1.FLOOR + MEMORY_FLOOR): tile for (x, y), tile in S1.head_tiles().items()}


def memory_setup():
    t = tiles("memory")
    x0, x1 = FIELD
    left, right, top = MEMORY_HALL
    floor, axis = MEMORY_FLOOR, MEMORY_AXIS
    room = rect(left - 6, floor, right + 6, floor, t["crust"])
    room.update(rect(left - 6, floor + 1, right + 6, floor + 3, t["loam"]))
    for x in range(left - 6, right + 7):
        room.update(rect(x, floor + 3 - (x > axis + 6) - (x > axis + 12), x, floor + 9, t["basalt"]))
    head = memory_head()
    eye_row = min(y for (x, y), tile in head.items() if x == axis - 4 and tile == T["STEEL_WALL"] and y > floor - 14)
    head[(axis - 3, eye_row)], head[(axis + 3, eye_row)] = t["leafy"], t["azure"]
    lamps = {(x, y): LAMP for x, y in ((left + 1, floor - 8), (left + 1, floor - 1), (left + 2, floor - 1), (axis + 14, top), (axis + 24, top), (axis - 10, top))}
    return [
        fill(x0, SKY_TOP, x1, DEEP, AIR),
        fill(x0, 14, x1, DEEP, T["STONE"]),
        fill(left, top, right, floor - 1, AIR),
        put(room),
        put(head),
        put(lamps),
        relief({x: 14 for x in range(x0, x1 + 1)}),
    ]


def memory_props():
    t = tiles("memory")
    axis, floor = MEMORY_AXIS, MEMORY_FLOOR
    slit = {cell: T["OBSIDIAN"] for cell, tile in memory_head().items() if tile == AIR}
    return [
        {"wall": False},
        wall("тьма щели", slit, tone="#5A4A6E"),
        scaled("луч", rect(0, 0, 0, 15, t["ray"]), (axis + 0.33, floor - 16), (0.34, 1.0), lit=True, tone="#FFFFFF"),
        wall("свет Мурлита", {}, lights=[[axis + 0.5, floor - 1.0, 4.6], [axis - 2.5, floor - 11.5, 2.4], [axis + 3.5, floor - 11.5, 2.4],
                                         [MEMORY_HALL[0] + 1.5, floor - 6.0, 4.5]], glow="#FFE2A0"),
    ]


SETUP = {"under": under_setup, "sea": sea_setup, "tower": tower_setup, "burrows": burrows_setup, "memory": memory_setup}
PROPS = {"under": under_props, "sea": sea_props, "tower": tower_props, "burrows": burrows_props, "memory": memory_props}


def setup(take):
    """Партии setup: полоса луга становится декорацией дубля."""
    return SETUP[take]()


def props(take):
    """Приказы актёрам: задние стены и реквизит, что стоит весь дубль."""
    return PROPS[take]()


if __name__ == "__main__":
    for name in PACKS:
        print(write_pack(name))
