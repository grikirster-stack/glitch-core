#!/usr/bin/env python3
"""Ревизия экономики «Мур-Глитч» (docs/economy.md).

  godot --headless --path . -- --economy-dump=.work/economy.json --seed=31337
  python tools/economy_audit.py .work/economy.json > docs/economy.md

Цена предмета — секунды работы ребёнка: копка (секундомер бота balance_hand:
~1,45 с на единицу твёрдости), спуск к жиле (шахта до 20-й ближайшей клетки руды
у лагеря, пополам с пещерами, на поход ~25 единиц), сбор плодов и рубка; крафт —
сумма входов. Дальше: задания (что просят против того, что дают), груз котолёта
(сколько дней копки), лавка (сколько дней рыбок), мобы (сколько ударов и сколько
живёт герой), и что лишнее или недостижимо в каком биоме.
"""
import json
import math
import sys
from collections import defaultdict

DIG_K = 1.45          # с на единицу твёрдости (balance_hand: железо 3,58 с при 2,6)
TRIP = 25.0           # единиц руды на один спуск
CAVE_SHARE = 0.6      # доля шахты, которую копать (остальное — пещеры, тоннели)
TILE_PX = 16.0
HERO_SPEED = 168.0    # px/с (Player.SPEED); переопределяется выгрузкой
SPECIAL = {"ELYTRA": 600.0, "LOOT_BAG": 0.0}   # шкатулка теней открывается сама — не предмет обмена
# Редкие награды-вехи: дороже задания нарочно (элитры — за последнее задание разведчика).
RARE_REWARD = {"ELYTRA"}
ORE_TILE = {"COAL": "COAL_ORE", "COPPER_ORE": "COPPER_ORE", "IRON_ORE": "IRON_ORE", "CRYSTAL": "CRYSTAL_ORE",
            "SCRAP": "SCRAP_ORE", "SAND": "SAND", "LAMP": "LIGHT_CRYSTAL", "ICE": "ICE", "SULFUR": "SULFUR_ORE",
            "BONE": "FOSSIL", "OBSIDIAN": "OBSIDIAN"}
PLANT_RU = {"sakura": "сакура", "apple": "яблоня", "bush": "куст", "palm": "пальма", "spruce": "ёлочка", "mushroom": "гигантский гриб",
            "rubber": "каучуковое дерево", "wheat": "колоски", "nest": "гнездо пыхтунов", "cow": "коровка-котик"}
BIOME_RU = {"meadow": "Мурград", "snow": "Снег", "mushroom": "Грибной лес", "city": "Город", "mountains": "Горы", "hell": "Адский край",
            "forest": "Ёлочный лес", "bones": "Костяной край"}


def dig(hard):
    return DIG_K * hard + 0.3


def raw_values(d, biome):
    """Цена сырья в биоме (с/ед); None — в этом биоме не добыть."""
    t = d["tiles"]
    bio = d["biomes"][biome]
    near = bio["near20"]
    v = {}
    walk = bio.get("walk20", {})
    for item, tile in ORE_TILE.items():
        cnt = bio["counts"].get(tile, 0)
        if cnt < 50:   # редкое (светокристаллы на траве) — не источник
            continue
        if near.get(tile, -1) < 0:
            # На поверхности, но далеко от лагеря (песок у озёр): дорога туда и обратно
            # на поход TRIP единиц.
            dx = walk.get(tile, -1)
            if dx < 0:
                continue
            road = 2.0 * dx * TILE_PX / HERO_SPEED
            v[item] = round(dig(t[tile]["hard"]) + road / TRIP, 2)
            continue
        depth = max(0, near[tile])
        shaft = CAVE_SHARE * DIG_K * (2 * 0.5 + max(0, depth - 4) * 1.4)
        v[item] = round(dig(t[tile]["hard"]) + shaft / TRIP, 2)
    v["STONE"] = round(dig(1.4), 2)
    v["CLAY"] = round(dig(0.5), 2)
    if "SAND" in v and near.get("SAND", -1) >= 0:
        v["SAND"] = round(v["SAND"] + 0.4, 2)    # песок — на берегах, к ним идти
    # Растения этого биома.
    plants = bio["plants"]
    for kind, n in plants.items():
        p = d["plants"].get(kind)
        if not p or n <= 0:
            continue
        # Колоски и гнездо пыхтунов (pick) отдают весь урожай за одно E, как куст — цветы.
        per_shake = 3 if kind == "bush" else (p["max"] if p.get("pick") else 2)
        v[p["item"]] = min(v.get(p["item"], 1e9), round(4.0 / per_shake + 1.0, 2))   # подойти и потрясти
        if p["logs"] > 0:
            v[p["log_item"]] = min(v.get(p["log_item"], 1e9), round((p["chop"] * DIG_K + 4.0) / p["logs"], 2))
            for ex_item, ex_n in p.get("extra", []):
                v[ex_item] = min(v.get(ex_item, 1e9), round((p["chop"] * DIG_K + 4.0) / ex_n, 2))
        if p["seed"] == "NONE" or p.get("fixed"):
            continue   # гнездо пыхтунов не рубят: семечка у него нет
        seeds = 1.0 + p["seed2"]
        v[p["seed"]] = min(v.get(p["seed"], 1e9), round((p["chop"] * DIG_K + 4.0) / seeds, 2))
    if "TREE" in bio["counts"]:
        v["LOG"] = min(v.get("LOG", 1e9), round(dig(1.0) + 1.0, 2))   # стебли свечников
    v["SPORE_FIBER"] = 2.5       # грядка: 12 с на волокно под белым лучом, игроку — сбор и уход
    # Чешуйка червя: побочный груз каждого scale_every-го рейса — цена лакомств на эти рейсы
    # (там, где лакомства растут).
    wp = d["econ"].get("worm_pet", {})
    treats = [v[t] for t in wp.get("treats", []) if t in v]
    if treats and wp.get("scale"):
        v[wp["scale"]] = round(min(treats) * wp["scale_every"], 2)
    v.update(SPECIAL)
    return v


def item_values(d, raw):
    """Цена всех предметов: сырьё + рецепты (минимум по рецептам), до сходимости."""
    v = dict(raw)
    for _ in range(12):
        changed = False
        for r in d["recipes"]:
            if not all(k in v for k in r["in"]):
                continue
            c = round(sum(v[k] * n for k, n in r["in"].items()) / r["amount"], 2)
            if c < v.get(r["out"], 1e9):
                v[r["out"]] = c
                changed = True
        if not changed:
            break
    return v


def fmt(s):
    return f"{s:.0f} с" if s < 120 else f"{s / 60:.1f} мин"


def item_uses(d):
    """Только конечные действия и рецепты, ведущие к ним. Находка сама по себе не цель."""
    items, e = d["items"], d["econ"]
    sinks = defaultdict(set)
    for bio in d["biomes"].values():
        for npc in bio["quests"]:
            for q in npc["quests"]:
                sinks[q["item"]].add("задание")
    for cg in d["cargo"].values():
        for k in cg:
            sinks[k].add("груз")
    for k, v2 in items.items():
        if v2.get("food"):
            sinks[k].add("еда")
        if v2.get("fuel"):
            sinks[k].add("топливо")
        if v2.get("place"):
            sinks[k].add("ставится")
    if e.get("worm_pet", {}).get("scale"):
        sinks[e["worm_pet"]["scale"]].add("украшение норы")
    for p in d["plants"].values():
        if p["seed"] != "NONE":
            sinks[p["seed"]].add("сажают")   # семечко (и колосок) сажают — вырастет новое растение
    for rows in e.get("stall", {}).get("goods", {}).values():
        for row in rows:
            sinks[row[0]].add("прилавок")
    # Предметы с отдельной командой или автоматическим действием вне поля place.
    for k, action in {
        "BLACK_BOX": "записка и кристаллы", "LOOT_BAG": "возврат вещей",
        "CABLE": "соединение опор", "LENS": "усиление маяка", "NET": "ловля птиц",
        "FLASHLIGHT": "свет в пещере", "ELYTRA": "полёт", "FIREWORK": "салют и взлёт",
    }.items():
        sinks[k].add(action)
    for k in ("SKIS", "SLED", "SNOWBOARD"):
        sinks[k].add("спуск")
        sinks["RENT_" + k].add("спуск напрокат")
    for k, speed in e["picks"]["k"]:
        if speed > 1:
            sinks[k].add("ускорение копки")
    for k in e["worm_pet"]["gear"]:
        sinks[k].add("снаряжение червя")
    for k in e["worm_pet"]["favorites"].values():
        sinks[k].add("угощение червя")
    for _, k in e["light_bud"]["petal_items"]:
        sinks[k].add("гербарий и нитки света")
    sinks[e["light_bud"]["rainbow_petal"]].add("гербарий и нитки света")

    # Идём от полезного результата к сырью. Цикл A → B → A без выхода не засчитывается.
    active = {k for k, v in items.items() if not v.get("legacy")}
    useful = active.intersection(sinks)
    while True:
        before = len(useful)
        for r in d["recipes"]:
            if r["out"] in useful and active.issuperset(r["in"]):
                for k in r["in"]:
                    sinks[k].add("рецепт")
                    useful.add(k)
        if len(useful) == before:
            return sinks, sorted(active - useful)


def main():
    global HERO_SPEED
    d = json.load(open(sys.argv[1], encoding="utf-8"))
    HERO_SPEED = float(d["econ"].get("hero_speed", HERO_SPEED))
    # Для копки оставляем ясный день. На сумерки закладываем возвращение с грузом.
    econ = d["econ"]
    day_dig = econ.get("day_dig", econ["day_length"] * (econ["night_start"] - econ["night_end"]))
    items = d["items"]
    name = lambda k: items.get(k, {}).get("name", k)
    out = []
    w = out.append
    w("# Экономика: ревизия блоков, ресурсов, юнитов и технологий\n")
    w("Сгенерировано `tools/economy_audit.py` по выгрузке `--economy-dump` (сид 31337). Цена — секунды работы: копка (секундомер бота), спуск к жиле или дорога к песку, сбор и рубка, крафт — сумма входов. "
      "Метрики баланса (§ 7) проверяет CI на сидах 31337, 4242 и 12345 (`--check`): метрика вне цели — красная сборка.\n")
    vals = {}
    for b in d["biomes"]:
        vals[b] = item_values(d, raw_values(d, b))
    base = vals["meadow"]

    # --- 1. Цены
    w("## 1. Цена предметов (Мурград)\n")
    w("| Предмет | Цена | Откуда цена |")
    w("|---|---|---|")
    rec_of = {}
    for r in d["recipes"]:
        rec_of.setdefault(r["out"], r)
    for k in sorted(base, key=lambda k: base[k]):
        if items.get(k, {}).get("legacy"):
            continue
        how = "рецепт: " + " + ".join(f"{n} {name(i)}" for i, n in rec_of[k]["in"].items()) + (f" → {rec_of[k]['amount']}" if rec_of[k]["amount"] > 1 else "") if k in rec_of and base[k] < raw_values(d, "meadow").get(k, 1e9) else "добыча"
        w(f"| {name(k)} | {fmt(base[k])} | {how} |")
    w("")
    # --- 2. Задания
    w("## 2. Задания жителей: что просят и что дают\n")
    w("Честно — награда стоит от 0,7 до 3 цен задания (сверх — ещё рыбки). ⚠ — недостижимо в биоме или перекос.\n")
    issues = []
    for b, bio in d["biomes"].items():
        w(f"### {BIOME_RU[b]}\n")
        w("| Житель | Ур. | Просит | Цена | Награда | Цена | Награда/цена |")
        w("|---|---|---|---|---|---|---|")
        for npc in bio["quests"]:
            for lvl, q in enumerate(npc["quests"]):
                cost = vals[b].get(q["item"])
                rv = vals[b].get(q["reward"], base.get(q["reward"]))
                ratio = (rv * q["rcount"]) / (cost * q["need"]) if cost and rv else None
                flag = ""
                if cost is None:
                    flag = "⚠ не добыть"
                    issues.append(f"{BIOME_RU[b]}: {npc['name']} просит «{name(q['item'])}» — в этом биоме не добыть")
                elif ratio is not None and (ratio < 0.7 or ratio > 3.0) and q["reward"] not in RARE_REWARD:
                    flag = "⚠"
                    if b == "meadow":
                        issues.append(f"{npc['name']} ур.{lvl + 1}: {q['need']} {name(q['item'])} ({fmt(cost * q['need'])}) → {q['rcount']} {name(q['reward'])} ({fmt(rv * q['rcount'])}), ×{ratio:.1f}")
                w(f"| {npc['name']} | {lvl + 1} | {q['need']} {name(q['item'])} | {fmt(cost * q['need']) if cost else '—'} | {q['rcount']} {name(q['reward'])} | {fmt(rv * q['rcount']) if rv else '—'} | {('×%.1f' % ratio) if ratio else '—'} {flag} |")
        w("")
    # --- 3. Груз котолёта
    w("## 3. Груз котолёта: сколько дней копки\n")
    w(f"День — {day_dig:.0f} с чистой копки. Груз собирают в биоме, откуда летят.\n")
    w("| Куда | Откуда | Цена груза | Дней | Чего там не добыть |")
    w("|---|---|---|---|---|")
    order = d["order"]
    prev_cost = 0
    max_flight_cost = 0.0
    for i, b in enumerate(order[1:], start=1):
        frm = order[i - 1]
        if b not in d["cargo"]:
            continue
        vv = vals.get(frm, base)
        miss = [name(k) for k in d["cargo"][b] if k not in vv]
        cost = sum(vv.get(k, base.get(k, 0)) * n for k, n in d["cargo"][b].items())
        if not miss:
            max_flight_cost = max(max_flight_cost, cost)
        w(f"| {BIOME_RU[b]} | {BIOME_RU[frm]} | {fmt(cost)} | {cost / day_dig:.1f} | {', '.join(miss) if miss else '—'} |")
        if miss and frm in d["biomes"]:
            issues.append(f"груз в «{BIOME_RU[b]}» из «{BIOME_RU[frm]}»: не добыть {', '.join(miss)}")
        if cost < prev_cost * 0.95:
            issues.append(f"груз в «{BIOME_RU[b]}» ({fmt(cost)}) дешевле прошлого ({fmt(prev_cost)}) — цепочка должна дорожать")
        prev_cost = cost
    w("")
    # Созвездие миров (ADR-009 § 8): рейс в мир соседнего сервера стоит билет — четверть списка.
    if d.get("tickets"):
        w("Рейс между мирами созвездия ([ADR-009](adr/0009-living-universe.md) § 8) стоит **билет** — четверть того же "
          "списка, и собирают его в мире, откуда летят. Билет из мира-луга (порт мира может назначить свой — "
          "`keeper.port.ticket` в файле мира):\n")
        w("| Биом мира назначения | Билет | Цена билета |")
        w("|---|---|---|")
        for b in order:
            bill = d["tickets"].get(b)
            if not bill:
                continue
            cost = sum(base.get(k, 0) * n for k, n in bill.items())
            w(f"| {BIOME_RU[b]} | {', '.join(f'{n} {name(k)}' for k, n in bill.items())} | {fmt(cost)} |")
        w("")
    # --- 4. Лавка и рыбки
    e = d["econ"]
    shop_total = sum(sum(v) for v in e["shop"].values())
    f = e["fish"]
    ph = d["mobs"]["phantoms"]
    fish_per_budget = sum(p.get("fish", 1) / p["cost"] for p in ph.values() if p.get("fish", 1) > 0) / max(1, sum(1 for p in ph.values() if p.get("fish", 1) > 0))
    w("## 4. Лавка и рыбки\n")
    w(f"Вся лавка — {shop_total} рыбок, самое дорогое — 60. Доход за смену на игрока (ночь 3, бюджет теней 1 + 2·3 = 7):\n")
    w("| Игроков | Рассвет | Задания | Тени | Ниндзя | Птицы | Всего | Вся лавка, смен |")
    w("|---|---|---|---|---|---|---|---|")
    income_1 = 0.0
    for n in (1, 2, 4):
        dawn = f["dawn"]
        quests = 1.5 * n ** 0.7                         # больше рук — больше заданий за смену
        q_fish = quests * (f["quest"] + (n - 1) * e.get("quest_team", 2)) / n
        budget = 7 * (1 + e["mp_budget_per_player"] * (n - 1))
        p_fish = budget * fish_per_budget * 0.8 / n     # 80 % теней рассеивают герои
        ninja = 0.5 * (2 + (n - 1)) * d["mobs"]["ninja"]["fish"] / n
        birds = d["mobs"]["bird"]["night_chance"] * 4 * 0.5 * d["mobs"]["bird"]["fish"] / n
        total = dawn + q_fish + p_fish + ninja + birds
        if n == 1:
            income_1 = total
        w(f"| {n} | {dawn} | {q_fish:.1f} | {p_fish:.1f} | {ninja:.1f} | {birds:.1f} | {total:.0f} | {shop_total / total:.0f} |")
    w("")
    w("За пережитую ночь получает каждый живой герой. За задание платят принёсшему, ещё по 2 получают активные товарищи. Для следующей доли снова нужно действовать в игре. За тень получает тот, кто её рассеял, по силе тени.\n")
    skills = e.get("skills", {})
    if skills:
        master_name = e.get("worm_pet", {}).get("master", "")
        usual = {k: v for k, v in skills.items() if k != master_name}
        sk_total = sum(sum(v) for v in usual.values())
        first = [v[0] for v in usual.values()]
        day_min = e["day_length"] / 60.0
        w("### Навыки котика\n")
        w(f"Вторая копилка рыбок — навыки у жителей Мурграда (пауза → «Навыки котика», клавиша K): "
          f"{len(usual)} навыков по 3 уровня, всего {sk_total} рыбок. Первый уровень любого — "
          f"{min(first)}–{max(first)} рыбок (≈ 1 смена), так что учиться есть чему с первого дня.\n")
        w("| Навык | Уровни, рыбок | Всего | Смен (1 игрок) |")
        w("|---|---|---|---|")
        for sk_name, prices in skills.items():
            w(f"| {sk_name} | {' / '.join(str(p) for p in prices)} | {sum(prices)} | {sum(prices) / income_1:.1f} |")
        both = shop_total + sk_total
        w("")
        w(f"Лавка и навыки — {both} рыбок ≈ {both / income_1:.0f} смен ≈ {both / income_1 * day_min / 60.0:.1f} ч игры "
          f"(смена {day_min:.0f} мин). Навыки — проценты, а не новые умения: без них игра проходится, "
          f"с ними — быстрее и бодрее. Рыбки и навыки — в профиле игрока, по сети хосту уходят уровни.\n")
        if master_name in skills:
            mp = skills[master_name]
            w(f"«{master_name}» — отдельная, долгая цель: {' / '.join(str(p) for p in mp)} рыбок за 2, 3 и 5 червей "
              f"(всего {sum(mp)} ≈ {sum(mp) / income_1:.0f} смен ≈ {sum(mp) / income_1 * day_min / 60.0:.1f} ч) — "
              f"на неё рыбки идут, когда остальное уже выучено. Кроме рыбок, нужны рейсы своих червей (§ 7).\n")
    # Ателье (docs/adr/0010-atelier.md): нитки за рыбки — третий сток, силы не даёт.
    at = e.get("atelier", {})
    at_total = 0
    at_first_guide = 0
    if at:
        at_prices = at["prices"]
        at_total = sum(at_prices)
        day_min = e["day_length"] / 60.0
        w("### Ателье\n")
        w(f"Третья копилка рыбок — свой рисунок на грудке котика (меню, кнопка «Свой рисунок»): холст "
          f"{at['cells']} клеток, одна нитка — одна клетка. Первая катушка ({at['gift']} ниток) — в подарок, "
          f"дальше катушки по {at['spool']} ниток, и каждая дороже прежней. Перекрасить клетку — даром, "
          f"распороть — нитка возвращается, рыбки — нет.\n")
        w("| Катушка | Цена, рыбок | Ниток всего | Смен на неё (1 игрок) |")
        w("|---|---|---|---|")
        w(f"| подарок | 0 | {at['gift']} | — |")
        for i, price in enumerate(at_prices):
            w(f"| {i + 1} | {price} | {at['gift'] + at['spool'] * (i + 1)} | {price / income_1:.1f} |")
        w("")
        w(f"Весь холст — {at_total} рыбок ≈ {at_total / income_1:.0f} смен ≈ {at_total / income_1 * day_min / 60.0:.1f} ч игры. "
          f"Нитки ничего не дают, кроме вида: это рыбки тех, кто нужное уже купил.\n")
        w("Схемы для вышивки — канва из точек на холсте: ни ниток, ни рыбок сама не берёт. Сколько рыбок уйдёт, "
          "чтобы вышить схему с пустого холста:\n")
        w("| Схема | Ниток | Катушек докупить | Рыбок | Смен (1 игрок) |")
        w("|---|---|---|---|---|")
        for gi, (g_name, g_threads) in enumerate(at.get("guides", [])):
            need = max(0, math.ceil((g_threads - at["gift"]) / at["spool"]))
            cost = sum(at_prices[:need])
            if gi == 0:
                at_first_guide = cost
            w(f"| {g_name} | {g_threads} | {need} | {cost} | {cost / income_1:.1f} |")
        w("")
        # Наряды про запас (ADR-010, А3б; #1335): второй и третий рисунок за рыбки, нитки общие —
        # катушки продаются, пока ниток меньше, чем клеток во всех открытых нарядах.
        if at.get("outfits") and at.get("wardrobe"):
            wardrobe = at["wardrobe"]
            # Сколько катушек покрывает k + 1 холстов (подарок — не катушка).
            covered = [max(0, math.ceil(((k + 1) * at["cells"] - at["gift"]) / at["spool"])) for k in range(len(at["outfits"]))]
            w("Наряды про запас: в ателье до трёх рисунков, носится один. Второй наряд открывается за "
              f"{at['outfits'][1]} рыбок, третий — за {at['outfits'][2]}. Нитки общие, поэтому новый наряд просит "
              "и новых катушек — цена катушек растёт дальше.\n")
            w("| Наряд | Открыть | Катушки | Всего, рыбок | Смен (1 игрок) |")
            w("|---|---|---|---|---|")
            for k, slot in enumerate(at["outfits"]):
                spools = sum(wardrobe[(covered[k - 1] if k > 0 else 0):covered[k]])
                w(f"| {k + 1} | {slot} | {spools} | {slot + spools} | {(slot + spools) / income_1:.1f} |")
            at_wardrobe = sum(at["outfits"]) + sum(wardrobe)
            w(f"\nВсе три наряда целиком — {at_wardrobe} рыбок ≈ {at_wardrobe / income_1:.0f} смен ≈ "
              f"{at_wardrobe / income_1 * day_min / 60.0:.1f} ч игры: долгая цель, как «Мастер червей».\n")
        # Шапка (ADR-010, А4, § 7д): второй холст над головой, одна на все наряды; её клетки просят
        # ещё катушек — следующих по счёту, поэтому цена зависит от того, когда её шить.
        if at.get("hat_first"):
            hat_first = at["hat_first"]
            hat_last = at.get("hat_last", [])
            w(f"Шапка — второй холст над головой котика, одна на все наряды, нитки те же; клеток на ней — {at['hat_cells']}. "
              f"Они просят ещё {len(hat_first)} катушки — следующие по счёту: сразу после первого наряда "
              f"{' + '.join(str(p) for p in hat_first)} = {sum(hat_first)} рыбок ≈ {sum(hat_first) / income_1:.0f} смен, "
              f"после всех трёх нарядов — {sum(hat_last)} рыбок.\n")
        # Блестящие нитки (ADR-010, А3б, § 7б; #1340): нитка на три цвета — клетки этих цветов
        # блестят. Цена растёт с числом купленных, в любом порядке.
        if at.get("shine"):
            shine = at["shine"]
            w("Блестящие нитки — редкие цвета за рыбки (кнопка с блёсткой у котика): нитка на три цвета палитры, "
              "клетки этих цветов блестят — пробегает блик, вспыхивают искорки. Цена растёт с числом купленных, "
              "какую нитку ни бери первой.\n")
            w("| По счёту | Цена, рыбок | Всего | Смен на неё (1 игрок) |")
            w("|---|---|---|---|")
            for i, price in enumerate(shine):
                w(f"| {i + 1} | {price} | {sum(shine[:i + 1])} | {price / income_1:.1f} |")
            names = at.get("shine_names", [])
            if names:
                w("\nНитки: " + "; ".join(f"{n} — {c}" for n, c in names) + ".\n")
            w(f"Все блестящие нитки — {sum(shine)} рыбок ≈ {sum(shine) / income_1:.0f} смен ≈ "
              f"{sum(shine) / income_1 * day_min / 60.0:.1f} ч игры.\n")
    # Памятник самому себе (#1872): рыбки не тратятся, а лежат в нём — в стоки (§ 7) он не входит.
    statue = e.get("statue", [])
    if statue:
        day_min = e["day_length"] / 60.0
        w("### Памятник самому себе\n")
        w("Ещё одна копилка — памятник у базы: постамент делают лапками, а фигуру отливают за рыбки из кошелька, "
          "по ступеням. Силы он не даёт. Снял — рыбки вернулись: это не трата, поэтому в метрики стоков (§ 7) "
          "памятник не входит.\n")
        w("| Ступень | Цена, рыбок | Всего | Смен на неё (1 игрок) |")
        w("|---|---|---|---|")
        for i, price in enumerate(statue):
            stage = ("бронза", "серебро", "золото", "радуга")[i]
            w(f"| {stage} | {price} | {sum(statue[:i + 1])} | {price / income_1:.1f} |")
        w(f"\nВесь памятник — {sum(statue)} рыбок ≈ {sum(statue) / income_1:.0f} смен ≈ "
          f"{sum(statue) / income_1 * day_min / 60.0:.1f} ч игры.\n")
    # --- 5. Юниты
    m = d["mobs"]
    w("## 5. Юниты: сила и награда\n")
    w(f"Герой: {m['hero']['hp']:.0f} здоровья, взмах {m['hero']['swing']:.0f}.\n")
    w("| Кто | Здоровье | Ударов | Урон | Ударов до гибели героя | Награда |")
    w("|---|---|---|---|---|---|")
    sw = m["hero"]["swing"]
    for k, p in m["phantoms"].items():
        drop = {"shade": f", {m['drops']['shade_coal']} угля", "swarm": f", {m['drops']['swarm_copper']} медной руды",
                "burrower": f", {m['drops'].get('burrower_iron', 0)} железной руды", "doppel": ", шкатулка"}.get(k, "")
        w(f"| тень «{k}» (с ночи {p['from_night']}) | {p['hp']:.0f} | {math.ceil(p['hp'] / sw)} | {p['dmg']:.0f} | {math.ceil(100 / p['dmg'])} | {p.get('fish', 1)} рыб.{drop} |")
    w(f"| котик-ниндзя | {m['ninja']['hp']:.0f} | {math.ceil(m['ninja']['hp'] / sw)} | {m['ninja']['dmg']:.0f} | {math.ceil(100 / m['ninja']['dmg'])} | {m['ninja']['fish']} рыбки |")
    wp = m["worm"]["hp"] * (1.0 + m["worm"].get("party", 0.0))   # вдвоём крепче (WORM_PARTY_HP)
    w(f"| Большой червь (вдвоём — {wp:.0f}, {math.ceil(wp / sw)} ударов) | {m['worm']['hp']:.0f} | {math.ceil(m['worm']['hp'] / sw)} | {m['worm']['dmg']:.0f} | {math.ceil(100 / m['worm']['dmg'])} | {m['worm']['fish']} рыбки |")
    # Перо ночной птицы (ADR-025): с каждой сбитой птицы; взмахнул — летаешь птичкой.
    feather = ""
    if m["bird"].get("feathers", 0):
        sewn = f"; {m['bird']['elytra_feathers']} перьев — элитры" if m["bird"].get("elytra_feathers") else ""
        feather = f"перо ({m['bird']['feather_s']:.0f} с полёта птичкой{sewn}), "
    w(f"| ночная птица | {m['bird']['hp']:.0f} | {math.ceil(m['bird']['hp'] / sw)} | — | — | {m['bird']['fish']} рыбки, {feather}элитры {m['bird']['elytra'] * 100:.0f}% |")
    w(f"| Большой Мур (обиженный) | — | — | {m['giant']['dmg']:.0f} | {math.ceil(100 / m['giant']['dmg'])} | погладить: +{m['giant']['heal']:.0f} здоровья |")
    w("")
    # --- 6. Лишнее
    w("## 6. Лишнее и недостижимое\n")
    legacy = {k for k, v in items.items() if v.get("legacy")}
    refs = []
    for role, arr in d["loot"]["ruin"].items():
        refs += [(f"тайник «{role}»", e2[0]) for e2 in arr]
    refs += [("небесный тайник", k) for k in d["loot"]["sky"]]
    refs += [("подарок терминала", e2[0]) for e2 in d["loot"]["terminal"]]
    for r in d["recipes"]:
        refs += [(f"рецепт {name(r['out'])}", k) for k in r["in"]] + [("рецепт", r["out"])]
    for b2, bio in d["biomes"].items():
        for npc in bio["quests"]:
            for q in npc["quests"]:
                refs += [(f"задание {npc['name']}", q["item"]), (f"награда {npc['name']}", q["reward"])]
    for b3, cg in d["cargo"].items():
        refs += [(f"груз {BIOME_RU[b3]}", k) for k in cg]
    bad = sorted({f"{where}: {name(k)}" for where, k in refs if k in legacy})
    w("Снятые предметы старой фабрики в тайниках, рецептах, заданиях, грузе: " + ("; ".join(bad) if bad else "нет") + ".\n")
    sinks, unused = item_uses(d)
    active_count = len(items) - len(legacy)
    w("Предметы без применения — " + (", ".join(map(name, unused)) if unused else "нет") + ". "
      "Получение из тайника, награда и изготовление сами по себе не считаются целью. "
      "Учитываются действия с вещью и цепочки изготовления, которые ведут к такому действию. "
      "Например, шкатулка открывается сама и даёт запись в дневник и кристаллы.\n")
    bud_econ = d["econ"]["light_bud"]
    petal_names = [name(p) for _m, p in bud_econ["petal_items"]] + [name(bud_econ["rainbow_petal"])]
    if petal_names:
        w(f"Лепестки цветка света ({len(petal_names)} цветов) идут в гербарий журнала, в фонарик-цветок и в нитки света — краску ателье (ADR-018, § 4.9; счёт — § 7).\n")
    tiles_unused = [v["name"] for k, v in d["tiles"].items() if k in ("COPPER_BLOCK", "IRON_BLOCK", "CRYSTAL_BLOCK", "AIRLOCK", "AIRLOCK_OPEN")]
    w("Блоки только из старых сохранений (не генерируются, не ставятся): " + ", ".join(tiles_unused) + ".\n")
    # --- 7. Метрики баланса (лучшие практики: источники и стоки, кривая прогрессии,
    # темп наград). Каждая — формула, цель и факт; вне цели — в «Критические проблемы».
    w("## 7. Метрики баланса\n")
    w("Методика: экономика «источники → стоки» и цепочки ценности (Daniel Cook, Lostgarden), "
      "соотношение стоков и источников и время до цели (Machinations, GDC «Sustainable Game Economies»), "
      "S-кривая прогрессии: награды часто в начале, ровный ритм потом (Ian Schreiber, «Game Balance»). "
      "Для 10-летнего: первая награда — в первую минуту работы, следующая цель — не дальше двух смен.\n")
    w("| Метрика | Формула | Цель | Факт | |")
    w("|---|---|---|---|---|")
    crit = []

    def metric(title, formula, target, fact, good, why=""):
        w(f"| {title} | {formula} | {target} | {fact} | {'✅' if good else '❌'} |")
        if not good:
            crit.append(f"{title}: {fact} (цель {target}){' — ' + why if why else ''}")

    metric("Предметы с назначением", "есть действие или путь к нему по рецептам", "все действующие",
           f"{active_count - len(unused)} из {active_count}", not unused, ", ".join(map(name, unused)))

    # 7.1 Первая награда: самое лёгкое и самое тяжёлое первое задание жителей Мурграда.
    first = []
    for npc in d["biomes"]["meadow"]["quests"]:
        q = npc["quests"][0]
        c = base.get(q["item"])
        if c:
            first.append((c * q["need"], npc["name"]))
    first.sort()
    metric("Первая награда", "мин. цена 1-го задания жителя", "≤ 60 с работы",
           f"{fmt(first[0][0])} ({first[0][1]})", first[0][0] <= 60.0)
    metric("Любое первое задание", "макс. цена 1-го задания", "≤ 2 мин",
           f"{fmt(first[-1][0])} ({first[-1][1]})", first[-1][0] <= 120.0)
    # 7.2 Честность наград: доля заданий с наградой 0,7–3 цены задания (все биомы).
    fair = total_q = 0
    unfair = []
    for b, bio in d["biomes"].items():
        for npc in bio["quests"]:
            for lvl, q in enumerate(npc["quests"]):
                cost = vals[b].get(q["item"])
                rv = vals[b].get(q["reward"], base.get(q["reward"]))
                if not cost or not rv or q["reward"] in RARE_REWARD:
                    continue
                total_q += 1
                ratio = rv * q["rcount"] / (cost * q["need"])
                if 0.7 <= ratio <= 3.0:
                    fair += 1
                else:
                    unfair.append(f"{BIOME_RU[b]}: {npc['name']} ур.{lvl + 1} ×{ratio:.1f}")
    share = fair / max(1, total_q)
    metric("Честные награды", "доля заданий с наградой 0,7–3 цены", "≥ 90 %", f"{share * 100:.0f} % из {total_q}",
           share >= 0.9, "; ".join(unfair[:6]))
    # 7.3 Лестница заданий: следующий уровень не легче прошлого вдвое и не тяжелее втрое.
    jumps = []
    for npc in d["biomes"]["meadow"]["quests"]:
        prev = None
        for lvl, q in enumerate(npc["quests"]):
            c = base.get(q["item"])
            if not c:
                prev = None
                continue
            cost = c * q["need"]
            if prev and (cost < prev * 0.5 or cost > prev * 3.0):
                jumps.append(f"{npc['name']} {lvl}→{lvl + 1}: {fmt(prev)} → {fmt(cost)}")
            prev = cost
    metric("Лестница заданий", "цена ур. n+1 / ур. n", "0,5–3", "ровно" if not jumps else "; ".join(jumps[:4]),
           not jumps)
    # 7.4 Рыбки: время до первой покупки, до самой дорогой, все стоки.
    # «Мастер червей» — долгая цель со своей метрикой (7.10): в «самую дорогую цель» и
    # «стоки рыбок» не входит.
    master = e.get("worm_pet", {}).get("master", "")
    plain = {k2: v2 for k2, v2 in skills.items() if k2 != master}
    prices = [p for v2 in e["shop"].values() for p in v2 if p > 0] + [p for v2 in plain.values() for p in v2]
    cheapest = min([v2[0] for v2 in plain.values()] + [p for v2 in e["shop"].values() for p in v2 if p > 0])
    metric("Первая покупка", "мин. цена / доход за смену", "≤ 1,5 смены", f"{cheapest / income_1:.1f} смены",
           cheapest / income_1 <= 1.5)
    metric("Самая дорогая цель", "макс. цена / доход за смену", "≤ 5 смен", f"{max(prices) / income_1:.1f} смены",
           max(prices) / income_1 <= 5.0)
    hours = (shop_total + sum(sum(v2) for v2 in plain.values()) + at_total) / income_1 * e["day_length"] / 3600.0
    metric("Стоки рыбок", "(лавка + навыки без «Мастера червей» + нитки ателье) / доход в час", "3–8 ч", f"{hours:.1f} ч", 3.0 <= hours <= 8.0,
           "мало — рыбки копятся без цели; много — цели недостижимы")
    # 7.4в Все стоки вместе (ADR-016, В5; #1356): лавка, все навыки с «Мастером червей», три наряда ателье
    # с катушками на все холсты и блестящие нитки — всё, на что рыбки уходят насовсем. Цель —
    # «рыбки нужны и через десять часов»: раньше (аудит линий, декабрь 2026) было меньше.
    at_all = e.get("atelier", {})
    all_sinks = shop_total + sum(sum(v2) for v2 in skills.values())
    if at_all:
        all_sinks += sum(at_all.get("outfits", [])) + sum(at_all.get("wardrobe", at_all["prices"])) + sum(at_all.get("shine", []))
        all_sinks += sum(at_all.get("hat_last", []))
    all_hours = all_sinks / income_1 * e["day_length"] / 3600.0
    metric("Стоки вместе", "(лавка + все навыки + три наряда ателье и шапка с катушками + блестящие нитки) / доход в час", "≥ 10 ч",
           f"{all_hours:.1f} ч ({all_sinks} рыбок)", all_hours >= 10.0,
           "меньше — через несколько вечеров рыбкам снова некуда уходить (ADR-016, В5)")
    # 7.4б Памятник (#1872): бронза — за первый вечер, весь памятник — цель на несколько вечеров.
    statue = e.get("statue", [])
    if statue:
        metric("Памятник: бронза", "цена первой ступени / доход за смену", "1–3 смены", f"{statue[0] / income_1:.1f} смены",
               1.0 <= statue[0] / income_1 <= 3.0, "дешевле — не цель; дороже — новичок до неё не доиграет")
        metric("Весь памятник", "все ступени / доход за смену", "20–50 смен", f"{sum(statue) / income_1:.0f} смен",
               20.0 <= sum(statue) / income_1 <= 50.0, "мало — рыбкам снова некуда деться; много — радугу никто не увидит")
    # 7.4а Ателье: первая катушка — в первую же смену, первая схема — за вечер, весь холст —
    # цель на несколько вечеров, но не на месяц.
    if at:
        first_spool = at["prices"][0] / income_1
        metric("Первая катушка ателье", "цена первой катушки / доход за смену", "≤ 1 смены", f"{first_spool:.1f} смены",
               first_spool <= 1.0, "ателье должно открываться рисунком, а не ценой")
        guide_shifts = at_first_guide / income_1
        metric("Первая схема ателье", "рыбок на первую схему с пустого холста / доход за смену", "1–4 смены",
               f"{guide_shifts:.1f} смены", 1.0 <= guide_shifts <= 4.0, "сердечко — цель на один вечер")
        canvas_shifts = at_total / income_1
        metric("Весь холст ателье", "все катушки / доход за смену", "4–12 смен", f"{canvas_shifts:.1f} смены",
               4.0 <= canvas_shifts <= 12.0, "мало — рыбкам снова некуда уходить; много — рисунок недостижим")
        if at.get("outfits") and at.get("wardrobe"):
            all_shifts = (sum(at["outfits"]) + sum(at["wardrobe"])) / income_1
            metric("Три наряда ателье — цель на недели", "(наряды + все катушки на три холста) / доход за смену",
                   "40–100 смен", f"{all_shifts:.0f} смен", 40.0 <= all_shifts <= 100.0,
                   "меньше — долгой цели нет; больше — третий наряд никто не увидит")
        # 7.4г Шапка (А4, § 7д): её катушки сразу после первого наряда — цель на несколько вечеров,
        # как весь холст.
        if at.get("hat_first"):
            hat_shifts = sum(at["hat_first"]) / income_1
            metric("Шапка ателье", "катушки на шапку после первого наряда / доход за смену", "4–12 смен",
                   f"{hat_shifts:.1f} смены", 4.0 <= hat_shifts <= 12.0, "мало — шапка у всех в первый вечер; много — до неё не дотянут")
        # 7.4б Блестящие нитки: первая — цель на вечер-другой, все пять — на пару недель, но
        # дешевле трёх нарядов: блеск — украшение, а не главная копилка.
        if at.get("shine"):
            first_shine = at["shine"][0] / income_1
            metric("Первая блестящая нитка", "цена первой / доход за смену", "2–4 смены", f"{first_shine:.1f} смены",
                   2.0 <= first_shine <= 4.0, "дешевле — редкий цвет не редкость; дороже — до первой не дотянут")
            shine_shifts = sum(at["shine"]) / income_1
            metric("Все блестящие нитки", "все пять / доход за смену", "15–40 смен", f"{shine_shifts:.0f} смен",
                   15.0 <= shine_shifts <= 40.0, "меньше — блеск у всех в первую неделю; больше — его никто не увидит")
    # 7.5 Цепочка котолёта: каждый рейс не дешевле прошлого и не дороже в 1,35 раза;
    # одна вещь — не больше 60 % цены груза (иначе гринд одного ресурса).
    costs = []
    heavy = []
    for i2, b in enumerate(order[1:], start=1):
        frm = order[i2 - 1]
        vv = vals.get(frm, base)
        parts = {k: vv.get(k, base.get(k, 0)) * n for k, n in d["cargo"].get(b, {}).items()}
        tot = sum(parts.values())
        costs.append((b, tot))
        if parts:
            top_k = max(parts, key=parts.get)
            if parts[top_k] / tot > 0.6:
                heavy.append(f"{BIOME_RU[b]}: {name(top_k)} {parts[top_k] / tot * 100:.0f} %")
    steps = [costs[k][1] / costs[k - 1][1] for k in range(1, len(costs))]
    bad_steps = [f"{BIOME_RU[costs[k][0]]} ×{steps[k - 1]:.2f}" for k in range(1, len(costs)) if not 0.95 <= steps[k - 1] <= 1.35]
    metric("Рост груза по цепочке", "цена рейса n / рейса n−1", "0,95–1,35",
           " → ".join(f"×{s:.2f}" for s in steps), not bad_steps, "; ".join(bad_steps))
    metric("Груз без гринда", "доля самой дорогой вещи в грузе", "≤ 60 %", "; ".join(heavy) if heavy else "везде ≤ 60 %",
           not heavy)
    # 7.6 Стоки ресурсов: у сырья не меньше двух применений (рецепты, задания, груз, еда, топливо,
    # прилавок: покупатели уносят товар за рыбки).
    raw_keys = [k for k in raw_values(d, "meadow") if k not in SPECIAL and not items.get(k, {}).get("legacy")]
    thin = [f"{name(k)} ({', '.join(sorted(sinks[k])) or 'никуда'})" for k in raw_keys
            if len(sinks[k]) < 2 and not k.startswith("SEED") and k != "SPORE"]
    metric("Применений у сырья", "стоков у ресурса", "≥ 2", "у всех" if not thin else "; ".join(thin), not thin)
    # 7.7 Усталость: смешанная игра (половина — работа, 80 % — на ходу) до «устал» и до
    # «валится с ног» в сменах.
    fz = e.get("fatigue")
    if fz:
        rate = fz["base"] + fz["move"] * 0.8 + fz["work"] * 0.5
        tired = fz["tired"] / rate / e["day_length"]
        drop = fz["max"] / rate / e["day_length"]
        metric("Усталость: до «устал»", "70 / скорость усталости", "1–2,5 смены", f"{tired:.1f} смены", 1.0 <= tired <= 2.5)
        metric("Усталость: до «валится»", "100 / скорость усталости", "1,5–3 смены", f"{drop:.1f} смены", 1.5 <= drop <= 3.0)
    # 7.8 Бой: ранние враги (до 3-й ночи) убивают героя не быстрее чем за 4 удара.
    fast = [f"{k}: {math.ceil(100 / p['dmg'])}" for k, p in m["phantoms"].items() if p["from_night"] <= 3 and math.ceil(100 / p["dmg"]) < 4]
    metric("Ранние враги", "ударов до гибели героя", "≥ 4", "везде ≥ 4" if not fast else "; ".join(fast), not fast)
    # 7.9 Песок и стекло: стекло просят в заданиях и грузе — песок у лагеря не дальше 120 колонок.
    far_sand = []
    for b, bio in d["biomes"].items():
        if bio["near20"].get("SAND", -1) < 0:
            dx = bio.get("walk20", {}).get("SAND", -1)
            if dx < 0 or dx > 120:
                far_sand.append(f"{BIOME_RU[b]}: {dx if dx >= 0 else 'нет'}")
    metric("Песок для стекла", "колонок до 20-й клетки песка", "≤ 120", "везде рядом" if not far_sand else "; ".join(far_sand),
           not far_sand)
    # 7.9a Песка у лагеря хватает на стекольные задания (#1615): Мурград и улицы Города срезают
    # карманы, и мир досыпает песок до World.SAND_NEAR_MIN клеток в 200 колонках от лагеря —
    # столько просят стекольные задания трёх жителей и поручение ратуши.
    sand_need = int(e.get("sand_near_min", 64))
    sand_min, sand_b = min((bio["counts"].get("SAND", 0), b) for b, bio in d["biomes"].items())
    metric("Песок у лагеря", f"клеток песка в {int(e.get('sand_near_cols', 200))} колонках от лагеря, меньше всего — по краям",
           f"≥ {sand_need}", f"{sand_min} ({BIOME_RU[sand_b]})", sand_min >= sand_need,
           "меньше — на стекло для заданий жителей песка у лагеря не хватит")
    # 7.9b Песок под рукой (#1615): из них в 80 колонках — на первое стекольное задание жителя.
    # Деревня или улицы могут съесть карманы с одной стороны, а остальные лечь у края 200 колонок.
    if "sand_close_min" in e:
        close_need = int(e["sand_close_min"])
        close_min, close_b = min((int(bio.get("sand_close", 0)), b) for b, bio in d["biomes"].items())
        metric("Песок под рукой", f"клеток песка в {int(e.get('sand_close_cols', 80))} колонках от лагеря, меньше всего — по краям",
               f"≥ {close_need}", f"{close_min} ({BIOME_RU[close_b]})", close_min >= close_need,
               "меньше — за первым стеклом идти за край экрана")
    # 7.10 Ручной червь (docs/worms.md): один червь приносит заметную, но не главную долю дня
    # копки, а еда стоит не больше трети принесённого. Считаем по каждому краю, образцу и
    # уровню: слой открывается снаряжением, а оно впору с уровня gear_level.
    wp = e.get("worm_pet")
    if wp:
        per_shift = [e["day_length"] / (t + wp["rest"]) for t in wp["trips"]]
        young, adult, feeds, hungry, pies = [], [], [], [], []
        for b in d["biomes"]:
            vv = vals[b]
            treat = min([vv[t] for t in wp["treats"] if t in vv], default=None)
            if treat is None:
                hungry.append(BIOME_RU[b])
            for item, layer, *counts in wp["cargo"]:
                if item not in vv:
                    continue
                where = f"{BIOME_RU[b]}, {name(item)}"
                first = counts[wp["gear_level"][layer] - 1]     # штук на уровне, с которого слой доступен
                young.append((per_shift[layer] * vv[item] * first / day_dig, where))
                adult.append((per_shift[layer] * vv[item] * counts[-1] / day_dig, where))
                if treat is not None:
                    feeds.append((treat / (vv[item] * first), where))
                if "PIE" in vv:
                    extra = sum(math.floor(n * wp["pie_k"]) - n for n in counts) / len(counts) * vv[item] * wp["pie_trips"]
                    pies.append((extra / vv["PIE"], where))
        for lst in (young, adult, feeds, pies):
            lst.sort()
        layers_ru = ["верхний слой", "средние пещеры", "глубина"]
        w(f"\nРучной червь: рейс " + ", ".join(f"{t:.0f} с ({layers_ru[i]})" for i, t in enumerate(wp["trips"]))
          + f" и {wp['rest']:.0f} с отдыха — {per_shift[0]:.1f}, {per_shift[1]:.1f} и {per_shift[2]:.1f} рейса за смену. "
          f"Груз за рейс на уровнях 1 / 2 / 3: "
          + ", ".join(f"{name(i)} × {a}/{b2}/{c}" for i, _, a, b2, c in wp["cargo"]) + ". "
          f"Уровень — с {wp['level_trips'][0]} и {wp['level_trips'][1]} рейсов; каждый {wp['scale_every']}-й рейс — чешуйка."
          + (f" Лакомства не растут: {', '.join(hungry)} — туда их привозят." if hungry else "") + "\n")
        gear = [(g, vals["meadow"].get(g)) for g in wp["gear"]]
        if all(c for _, c in gear):
            iron = next(r for r in wp["cargo"] if r[1] == 1)
            gem = next(r for r in wp["cargo"] if r[1] == 2)
            pay = [gear[0][1] / (base[iron[0]] * iron[3]), gear[1][1] / (base[gem[0]] * gem[4])]
            w(f"Снаряжение: {name(gear[0][0])} — {fmt(gear[0][1])} работы, окупается за {pay[0]:.0f} рейсов в средние пещеры; "
              f"{name(gear[1][0])} — {fmt(gear[1][1])}, за {pay[1]:.0f} рейсов в глубину. "
              f"Пять взрослых червей приносят за смену до {adult[-1][0] * wp['limits'][-1] * 100:.0f} % дня копки героя — "
              f"и съедают {per_shift[0] * wp['limits'][-1]:.0f} лакомств.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        metric("Червь: польза за смену", "рейсов × цена груза / день копки (уровень, с которого слой открыт)", "15–50 %",
               f"{young[0][0] * 100:.0f}–{young[-1][0] * 100:.0f} % ({young[0][1]} — {young[-1][1]})",
               young[0][0] >= 0.15 and young[-1][0] <= 0.5, "мало — червь не нужен; много — копать самому незачем")
        metric("Взрослый червь", "то же на третьем уровне", "≤ 75 %",
               f"до {adult[-1][0] * 100:.0f} % ({adult[-1][1]})", adult[-1][0] <= 0.75,
               "один червь не должен копать за героя")
        if feeds:
            metric("Червь: цена еды", "цена лакомства / цена груза за рейс", "≤ 33 %",
                   f"до {feeds[-1][0] * 100:.0f} % ({feeds[-1][1]})", feeds[-1][0] <= 0.334)
        if pies:
            metric("Пирог червю", "прибавка груза за рейсы с пирогом / цена пирога", "0,5–3",
                   f"×{pies[0][0]:.1f}–×{pies[-1][0]:.1f} ({pies[0][1]} — {pies[-1][1]})",
                   pies[0][0] >= 0.5 and pies[-1][0] <= 3.0, "пирог ещё и сторожит ящик: не обязан окупаться грузом")
        loss = wp["raid_chance"] * 0.5
        metric("Набег без защиты", "шанс набега × половина ящика", "≤ 25 % добычи за смену", f"{loss * 100:.0f} %",
               loss <= 0.25, "набег — повод поставить фонарь, а не потеря всего")
        mp = skills.get(wp.get("master", ""), [])
        if mp:
            # Сколько смен до каждого уровня: рыбки (весь доход — на него) и рейсы своих червей.
            fish_shifts, trip_shifts, done, shift = [], [], 0.0, 0.0
            for lv, need in enumerate(wp["master_trips"]):
                shift += max(0.0, need - done) / (per_shift[0] * wp["limits"][lv])
                done = max(done, need)
                trip_shifts.append(shift)
                fish_shifts.append(sum(mp[:lv + 1]) / income_1)
            metric("Мастер червей: второй червь", "цена 1-го уровня / доход за смену; рейсы одного червя", "≤ 12 смен",
                   f"{fish_shifts[0]:.0f} смен рыбок, {trip_shifts[0]:.0f} смен рейсов",
                   max(fish_shifts[0], trip_shifts[0]) <= 12.0)
            metric("Мастер червей: пять червей", "все уровни / доход за смену", "40–100 смен",
                   f"{fish_shifts[-1]:.0f} смен рыбок, {trip_shifts[-1]:.0f} смен рейсов",
                   40.0 <= fish_shifts[-1] <= 100.0 and trip_shifts[-1] <= fish_shifts[-1],
                   "долгая цель: дорого, но рейсы не должны держать дольше рыбок")
    # 7.11 Прилавок (docs/workers.md § 8): рыбка — примерно за 15 с труда в товаре, доход за
    # смену — прибавка, а не замена обычного дохода, звёзды — цель на десяток смен.
    st = e.get("stall")
    if st:
        per_fish, missing = [], []
        for b, rows in st["goods"].items():
            vv = vals[b]
            for item, count, price, star in rows:
                if item not in vv:
                    missing.append(f"{BIOME_RU[b]}: {name(item)}")
                    continue
                per_fish.append((vv[item] * count / price, f"{BIOME_RU[b]}, {name(item)} × {count}"))
        per_fish.sort()
        sums = [sum(p) for p in st["plans"]]
        top = max(sums)
        hearts_day = st["day"]
        to_five = st["star_hearts"][-1] / hearts_day
        meadow = ", ".join(f"{name(i)} × {c} — {p}" for i, c, p, s2 in st["goods"]["meadow"])
        w(f"\nПрилавок: {st['day']} покупателя за день, раз в {st['every'][0]:.0f}–{st['every'][1]:.0f} с, терпение "
          f"{st['patience'][0]:.0f}–{st['patience'][1]:.0f} с. Заказы дня по звёздам — "
          + ", ".join(str(s2) for s2 in sums) + f" рыбок; серия {st['streak'][0]} довольных подряд — в полтора раза, "
          f"{st['streak'][1]} — вдвое при личной продаже. У продавца предел ×{st['seller_max']:g}. Звёзды — с {', '.join(str(h) for h in st['star_hearts'][1:])} сердечек; "
          f"работников — {st['workers']}, со звёзд {', '.join(str(s2) for s2 in st['worker_stars'])} — ещё по одному. "
          f"Товары Мурграда (штук — рыбок): {meadow}.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        if per_fish:
            metric("Прилавок: труд за рыбку", "цена товара в заказе / рыбок за заказ, по всем краям", "8–25 с",
                   f"{per_fish[0][0]:.0f}–{per_fish[-1][0]:.0f} с ({per_fish[0][1]} — {per_fish[-1][1]})",
                   per_fish[0][0] >= 8.0 and per_fish[-1][0] <= 25.0,
                   "дешевле — рыбки даром; дороже — продавать незачем")
        metric("Прилавок: товар растёт в краю", "товары, которых в краю не добыть", "нет",
               "все добываются" if not missing else "; ".join(missing), not missing)
        metric("Прилавок без серии", "заказы дня на пятой звезде / доход за смену", "≤ 40 %",
               f"{top} рыбок, {top / income_1 * 100:.0f} %", top / income_1 <= 0.40)
        metric("Прилавок с серией", "то же вдвое / доход за смену", "≤ 75 %",
               f"{top * 2} рыбок, {top * 2 / income_1 * 100:.0f} %", top * 2 / income_1 <= 0.75,
               "прилавок — прибавка к игре, а не её замена")
        seller_income = top * st["seller_max"]
        metric("Продавец с серией", "лучший план × множитель продавца / доход за смену", "≤ 60 %",
               f"{seller_income:g} рыбок, {seller_income / income_1 * 100:.0f} %", seller_income / income_1 <= 0.60)
        metric("Первая звезда прилавка", "сердечек до второй звезды / покупателей за день", "≤ 2 смен",
               f"{st['star_hearts'][1] / hearts_day:.0f} смена", st["star_hearts"][1] / hearts_day <= 2.0)
        metric("Пять звёзд прилавка", "сердечек до пятой звезды / покупателей за день", "6–20 смен",
               f"{to_five:.0f} смен без ошибок", 6.0 <= to_five <= 20.0)
    # 7.12 Рыбалка (docs/workers.md § 4): озеро — запас с логистическим ростом. Один рыбак —
    # заметная прибавка, второй ничего не добавляет, третий губит озеро; пустое оживает.
    fz2 = e.get("fishing")
    if fz2:
        r, share, low = fz2["growth"], fz2["share"], fz2["min"]

        def steady(cap, n):
            """Запас и улов за смену в равновесии: n рыбаков на озере в cap рыб."""
            stock = cap * (1.0 - share * n / r)
            if stock < low:        # ниже — не клюёт: ловят ровно прирост у порога
                return low, r * low * (1.0 - low / cap)
            return stock, share * n * stock

        lake = fz2["lake_cap"]
        one, two, three = steady(lake, 1), steady(lake, 2), steady(lake, 3)
        pond = steady(fz2["pond_cap"], 1)
        stock, shifts = low - 1.0, 0
        while stock < lake / 2.0 and shifts < 50:
            stock += r * stock * (1.0 - stock / lake)
            shifts += 1
        burst = lake * fz2["start"] - (low - 1.0)
        w(f"\nРыбалка: в диком озере до {lake} рыб, в новом мире — {lake * fz2['start']:.0f}; свой пруд — рыба на "
          f"{fz2['cells_per']} клетки воды, не больше {fz2['pond_cap']}, мельче {fz2['pond_min']} клеток рыбу не держит. "
          f"Прирост за смену — {r:g} × рыб × (1 − рыб / предел); рыбак берёт за день {share * 100:.0f} % запаса, "
          f"меньше {low:g} рыб — не клюёт. У героя клюёт через {fz2['bite_k']:g} / рыб секунд "
          f"({fz2['bite'][0]:g}–{fz2['bite'][1]:g} с). Рыбаков на озере 1 / 2 / 3: запас {one[0]:.0f} / {two[0]:.0f} / "
          f"{three[0]:.0f}, улов за смену {one[1]:.1f} / {two[1]:.1f} / {three[1]:.1f}.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        metric("Рыбалка: одно озеро", "улов одного рыбака в равновесии / доход за смену", "≤ 25 %",
               f"{one[1]:.1f} рыбки, {one[1] / income_1 * 100:.0f} %", one[1] / income_1 <= 0.25)
        metric("Рыбак окупается", "улов одного рыбака / зарплата", "≥ 2", f"×{one[1] / fz2['pay']:.1f}",
               one[1] / fz2["pay"] >= 2.0)
        metric("Второй рыбак", "улов двоих / улов одного", "≤ 1,05", f"×{two[1] / one[1]:.2f}", two[1] / one[1] <= 1.05,
               "второй рыбак на том же озере не должен прибавлять")
        metric("Третий рыбак", "улов на рыбака при троих / зарплата", "< 1", f"×{three[1] / 3 / fz2['pay']:.2f}",
               three[1] / 3 / fz2["pay"] < 1.0, "жадность должна быть убыточной")
        metric("Свой пруд", "улов рыбака на самом большом пруду / доход за смену", "≤ 45 %",
               f"{pond[1]:.1f} рыбки, {pond[1] / income_1 * 100:.0f} %", pond[1] / income_1 <= 0.45)
        metric("Все озёра мира", "озёр × улов одного рыбака / доход за смену", "≤ 75 %",
               f"{fz2['lakes']} озера, {fz2['lakes'] * one[1] / income_1 * 100:.0f} %",
               fz2["lakes"] * one[1] / income_1 <= 0.75)
        metric("Выловил всё сразу", "рыбок из нового озера за один заход / доход за смену", "≤ 50 %",
               f"{burst:.0f} рыбок, {burst / income_1 * 100:.0f} %", burst / income_1 <= 0.5,
               "жадный заход — разовая прибавка, не способ жить")
        metric("Пустое озеро оживает", "смен от последней рыбы до половины озера", "2–5 смен", f"{shifts} смены",
               2 <= shifts <= 5)
        if "skill" in fz2:
            # Учёба работника: первая звезда — цель первых рассветов, все — трата для запаса казны.
            school = sum(fz2["skill"])
            gain = one[1] - fz2["pay"]
            w(f"\nУчёба работника: звёзды по {' / '.join(str(n) for n in fz2['skill'])} рыбок из копилок, каждая — ходка "
              f"быстрее на {fz2['skill_speed'] * 100:.0f} %; мастеру ночь под белым лучом даром. Один мастер — {school} рыбок, "
              f"четверо — {school * 4}.\n")
            w("| Метрика | Формула | Цель | Факт | |")
            w("|---|---|---|---|---|")
            metric("Первая звезда рядом", "цена первой звезды / (улов одного рыбака − зарплата)", "≤ 4 смен",
                   f"{fz2['skill'][0] / gain:.1f} смены", fz2["skill"][0] / gain <= 4.0)
            metric("Запасу казны есть дело", "четыре мастера / доход за смену", "8–14 смен",
                   f"{school * 4} рыбок, {school * 4 / income_1:.1f} смены", 8.0 <= school * 4 / income_1 <= 14.0,
                   "меньше — рыбки снова лежат без дела, больше — мастера никто не увидит")
        if "feed_k" in fz2:
            # Свой пруд: корм ускоряет рост, бочка наливает его вдали от озера.
            big = fz2["pond_cap"]
            fed_stock = big * (1.0 - share / (r * fz2["feed_k"]))
            fed_catch = share * fed_stock
            first_pond = fz2["pond_min"] / fz2["barrel"]
            w(f"\nСвой пруд: ведро носит клетку воды; дождевая бочка даёт {fz2['barrel']:g} ведро за смену (до "
              f"{fz2['barrel_cap']}); плод рыбе — рост в {fz2['feed_k']:g} раза на смену. Самый большой пруд — "
              f"{big * fz2['cells_per']} вёдер воды.\n")
            w("| Метрика | Формула | Цель | Факт | |")
            w("|---|---|---|---|---|")
            metric("Пруд с кормом", "улов рыбака на самом большом пруду с кормом каждую смену / доход за смену", "≤ 55 %",
                   f"{fed_catch:.1f} рыбки, {fed_catch / income_1 * 100:.0f} %", fed_catch / income_1 <= 0.55)
            metric("Корм окупается", "прибавка улова за смену / один плод", "≥ 1 рыбки",
                   f"+{fed_catch - pond[1]:.1f} рыбки", fed_catch - pond[1] >= 1.0)
            metric("Первый пруд из бочки", "клеток воды для пруда / вёдер бочки за смену", "≤ 8 смен",
                   f"{first_pond:.0f} смен", first_pond <= 8.0)
            # Путь ребёнка (#1516): два малька и рыбак с первого дня. Пруд, что кормит только рыбака,
            # журнал называет сам (Fishery.buckets_short) — здесь та же граница.
            low_cap = int(fz2["pond_min"] / fz2["cells_per"])
            paying = low_cap
            while paying < big and steady(paying, 1)[1] < fz2["pay"] + 0.999:
                paying += 1

            def from_fry(cap, shifts):
                """Улов рыбака по сменам: в пруду на cap рыб — два малька и никого больше."""
                light, stock, trip, out = 0.62, 2.0, 0.0, []
                for _ in range(shifts):
                    caught = 0
                    for step in range(480):
                        stock += r * stock * (1.0 - stock / cap) / 480.0
                        if step < 480 * light and stock >= low:
                            trip += share * stock / (480.0 * light)
                            if trip >= 1.0:
                                trip, stock, caught = 0.0, stock - 1.0, caught + 1
                    out.append(caught)
                return out

            fry = from_fry(paying, 12)
            paid_back = next((i + 1 for i in range(12) if sum(fry[:i + 1]) - fz2["pay"] * (i + 1) >= 1), 99)
            w(f"\nСамый мелкий пруд ({fz2['pond_min']} клеток, {low_cap} рыбы) даёт рыбаку {steady(low_cap, 1)[1]:.1f} рыбки за "
              f"смену — ровно его зарплату. Прибыль начинается с {paying * fz2['cells_per']} клеток. Два малька в таком пруду, "
              f"улов по сменам: {', '.join(map(str, fry[:6]))}.\n")
            w("| Метрика | Формула | Цель | Факт | |")
            w("|---|---|---|---|---|")
            metric("Пруд с прибылью", "клеток воды, с которых рыбак оставляет хозяину рыбку за смену сверх зарплаты", "≤ 16 клеток",
                   f"{paying * fz2['cells_per']} клеток", paying * fz2["cells_per"] <= 16,
                   "ребёнок носит воду вёдрами: дальше — пруд без награды")
            metric("Два малька окупаются", "смен до первой рыбки сверх зарплаты рыбака в самом мелком прибыльном пруду", "≤ 5 смен",
                   f"{paid_back} смен", paid_back <= 5)
    # 7.13 Почтовая ракета (docs/workers.md § 5): торговля с другими краями. Рыбка — за те же
    # ~15 с труда, что и у прилавка; все три заказа каждый день — прибавка порядка обычного
    # дохода, но руками её не собрать: нужна цепочка.
    ml = e.get("mail")
    if ml:
        per_fish, missing, labor_day = [], [], []
        for here, rows in ml["goods"].items():
            vv = vals[here]
            best = []
            for to, item, count, price in rows:
                if item not in vv:
                    missing.append(f"{BIOME_RU[here]}: {name(item)} для края «{BIOME_RU[to]}»")
                    continue
                per_fish.append((vv[item] * count / price, f"{BIOME_RU[here]} → {BIOME_RU[to]}, {name(item)} × {count}"))
                best.append(vv[item] * count)
            best.sort()
            if len(best) >= ml["orders"]:
                labor_day.append((sum(best[-ml["orders"]:]), BIOME_RU[here]))
        per_fish.sort()
        labor_day.sort()
        k_top = ml["trust_k"][-1]
        base_price = max(p for rows in ml["goods"].values() for _, _, _, p in rows)
        top_day = math.floor(base_price * k_top) * ml["orders"]
        fuel_cost = base.get(ml["fuel_item"], 0) * ml["fuel"]
        one_order = min(vals["meadow"].get(i, 0) * c for _, i, c, _ in ml["goods"]["meadow"])
        steady = 1.0
        for _ in range(60):
            steady = max(ml["min"], steady * ml["drop"])
        every_third = 1.0
        for day in range(60):
            every_third = max(ml["min"], every_third * ml["drop"]) if day % 3 == 0 else min(ml["max"], every_third + ml["rise"])
        w(f"\nПочтовая ракета: {ml['orders']} заказа в день от трёх других краёв, старт — {ml['fuel']} угля, рыбки — на "
          f"следующем рассвете. Спрос: привоз — ×{ml['drop']:g} (не ниже {ml['min']:g}), день без привоза — +{ml['rise']:g} "
          f"(не выше {ml['max']:g}). Доверие края: с {ml['trust'][0]} и {ml['trust'][1]} заказов — заказы и плата в "
          f"{ml['trust_k'][1]:g} и {ml['trust_k'][2]:g} раза больше.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        if per_fish:
            metric("Почта: труд за рыбку", "цена товара в заказе / рыбок за заказ, по всем краям-источникам", "8–25 с",
                   f"{per_fish[0][0]:.0f}–{per_fish[-1][0]:.0f} с ({per_fish[0][1]} — {per_fish[-1][1]})",
                   per_fish[0][0] >= 8.0 and per_fish[-1][0] <= 25.0)
        metric("Почта: товар добывается в мире", "заказы, которые в мире-источнике не собрать", "нет",
               "все собираются" if not missing else "; ".join(missing[:4]), not missing)
        # Заказы настоящих миров созвездия (ADR-009 § 7, этап К5): везут из того края, где товар
        # дешевле всего, — цена та же, ~15 с труда за рыбку, и товар добывается хоть где-то.
        wg = ml.get("world_goods", [])
        if wg:
            world_fish, world_missing = [], []
            for item, count, price in wg:
                costs = [vals[b][item] for b in vals if item in vals[b]]
                if not costs:
                    world_missing.append(name(item))
                    continue
                world_fish.append((min(costs) * count / price, f"{name(item)} × {count}"))
            world_fish.sort()
            if world_fish:
                metric("Почта: заказы миров — труд за рыбку", "цена товара в самом дешёвом краю / рыбок за заказ", "8–25 с",
                       f"{world_fish[0][0]:.0f}–{world_fish[-1][0]:.0f} с ({world_fish[0][1]} — {world_fish[-1][1]})",
                       world_fish[0][0] >= 8.0 and world_fish[-1][0] <= 25.0)
            metric("Почта: заказ мира где-то добывается", "товары заказов миров, которых не собрать ни в одном краю", "нет",
                   "все собираются" if not world_missing else "; ".join(world_missing), not world_missing)
            # Обмен излишками (ADR-009 § 7, #1078): долю рыбок заказа мира сосед того мира платит
            # излишком по цене почты. Целым числом вещей цену точно не набрать — излишек, который
            # ошибся бы больше barter_slack, не платит (Mail.barter_n); сверяем все товары и доли.
            share = ml.get("barter_share")
            slack = ml.get("barter_slack")
            if share and slack is not None:
                top_fish = math.floor(max(p for _, _, p in wg) * ml["trust_k"][-1])
                barter = []
                for item, count, price in wg:
                    for part in range(1, math.floor(top_fish * share) + 1):
                        exact = count * part / price
                        n = math.floor(exact + 0.5)
                        if n >= 1 and abs(n - exact) <= exact * slack:
                            barter.append((n / exact, f"{name(item)} × {n} за {part}"))
                barter.sort()
                if barter:
                    metric("Почта: обмен излишком — по цене почты", "цена излишка по почте / рыбки, которые он заменяет, по всем товарам и долям",
                           "75–125 %", f"{barter[0][0] * 100:.0f}–{barter[-1][0] * 100:.0f} % ({barter[0][1]} — {barter[-1][1]})",
                           barter[0][0] >= 0.75 and barter[-1][0] <= 1.25, "излишек не дороже и не дешевле рыбок, которые он заменяет")
        metric("Почта: все три заказа", "плата за три заказа при полном доверии / доход за смену", "≤ 110 %",
               f"{top_day} рыбок, {top_day / income_1 * 100:.0f} %", top_day / income_1 <= 1.10)
        if labor_day:
            metric("Почта руками не собирается", "труд на три заказа за день / день копки", "≥ 100 %",
                   f"{labor_day[0][0] / day_dig * 100:.0f}–{labor_day[-1][0] / day_dig * 100:.0f} % ({labor_day[0][1]} — {labor_day[-1][1]})",
                   labor_day[0][0] / day_dig >= 1.0, "три заказа в день — работа для цепочки, а не для лап")
        metric("Спрос: один товар каждый день", "цена после долгой череды привозов", "≤ 60 %",
               f"{steady * 100:.0f} %", steady <= 0.601)
        metric("Спрос: товар раз в три дня", "цена в установившемся ритме", "85–110 %", f"{every_third * 100:.0f} %",
               0.85 <= every_third <= 1.10)
        if one_order:
            metric("Старт ракеты", "цена угля на старт / цена самого дешёвого заказа", "≤ 25 %",
                   f"{fuel_cost / one_order * 100:.0f} %", fuel_cost / one_order <= 0.25)
    # 7.13а Двор целиком: каждый доход выше меряется отдельно от «рук», а развитый двор получает их все
    # сразу. Сумма говорит, во сколько раз двор сильнее лап и надолго ли ему хватит трат.
    if fz2 and st and ml and "feast" in fz2:
        parts = {"озёра": fz2["lakes"] * one[1], "свой пруд": pond[1], "прилавок с продавцом": seller_income, "почта": top_day}
        crew = fz2["workers_max"] * fz2["pay"]
        yard = sum(parts.values()) - crew
        whole = yard + income_1
        school_all = fz2["workers_max"] * sum(fz2.get("skill", []))
        yard_hours = (all_sinks + school_all) / whole * e["day_length"] / 3600.0
        w("\nДвор целиком — потолок, а не обычный двор: все озёра мира, свой пруд, пятая звезда прилавка и три заказа "
          "почты в день. " + ", ".join(f"{k} {v:.0f}" for k, v in parts.items()) + f", зарплата {fz2['workers_max']} работникам −{crew}: "
          f"{yard:.0f} рыбок за смену, вместе с руками {whole:.0f}. Разовых трат (лавка, навыки, ателье, учёба работников — "
          f"{all_sinks + school_all} рыбок) такому двору — {yard_hours:.1f} ч, дальше остаётся праздник двора: {fz2['feast']} рыбок раз в смену.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        metric("Двор целиком", "все доходы двора разом − зарплата / доход рук за смену", "100–300 %",
               f"{yard:.0f} рыбок, {yard / income_1 * 100:.0f} %", 1.0 <= yard / income_1 <= 3.0,
               "меньше — хозяйство незачем строить; больше — руки героя уже ничего не значат")
        metric("Траты развитого двора", "все разовые траты / (двор целиком + руки) в час", "≥ 6 ч", f"{yard_hours:.1f} ч", yard_hours >= 6.0,
               "меньше — богатый двор скупает всё за пару вечеров")
        metric("Праздник двора", "цена праздника / (двор целиком + руки) за смену", "25–50 %",
               f"{fz2['feast']} рыбок, {fz2['feast'] / whole * 100:.0f} %", 0.25 <= fz2["feast"] / whole <= 0.50,
               "меньше — рыбки всё равно копятся; больше — праздник не по карману даже богатому двору")
    # 7.14 Верстак (docs/workers.md § 3): мастер делает вещь по образцу. Лапками вещь делается
    # мгновенно, поэтому верстак бережёт не время, а внимание хозяина; меряем, хватает ли одного
    # мастера на заказы: на день прилавка — да, на самый крупный заказ почты — нет, нужен второй.
    bn = e.get("bench")
    if bn and st and ml:
        made = {r["out"]: r["amount"] for r in d["recipes"]}
        light = e["day_length"] * (e["night_start"] - e["night_end"])
        per_day = light / (bn["every"] + bn["rest"])
        stall_need = sorted(
            (math.ceil(count / made[item]), f"{name(item)} × {count}")
            for rows in st["goods"].values() for item, count, _price, _star in rows if item in made)
        mail_need = sorted(
            (math.ceil(count * ml["trust_k"][-1] / made[item]), f"{name(item)} × {math.ceil(count * ml['trust_k'][-1])}")
            for rows in ml["goods"].values() for _to, item, count, _price in rows if item in made)
        w(f"\nВерстак: одна вещь — {bn['every']:g} с и {bn['rest']:g} с передышки; световой день — {light:.0f} с.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        metric("Верстак: вещей за день", "световой день / (вещь + передышка)", "10–20", f"{per_day:.0f}",
               10.0 <= per_day <= 20.0)
        if stall_need:
            metric("Заказ прилавка — одному мастеру", "вещей в самом крупном заказе прилавка / вещей за день", "≤ 50 %",
                   f"{stall_need[-1][0] / per_day * 100:.0f} % ({stall_need[-1][1]})", stall_need[-1][0] / per_day <= 0.5,
                   "мастер успевает сделать два заказа за день")
        if mail_need:
            metric("Крупный заказ почты — двум мастерам", "вещей в самом крупном заказе почты при полном доверии / вещей за день",
                   "100–300 %", f"{mail_need[-1][0] / per_day * 100:.0f} % ({mail_need[-1][1]})",
                   1.0 <= mail_need[-1][0] / per_day <= 3.0, "один мастер за день не успевает: растёт заказ — растёт бригада")
    # 7.15 Пост сторожа (docs/workers.md § 3): ночная смена. Пост бережёт хозяйство, но не купол:
    # между звонами тени успевают подойти, а круг меньше, чем у сирены.
    gd = e.get("guard")
    if gd:
        cover = gd["flee"] / (gd["every"] + gd["rest"])
        w(f"\nПост сторожа: звон раз в {gd['every'] + gd['rest']:g} с, тени ближе {gd['radius']} клеток бегут {gd['flee']:g} с; "
          f"зарплата — {gd['pay']} рыбка за смену, сторож занимает место одного из работников.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        metric("Сторож: тени бегут", "время бегства / время между звонами", "40–70 %", f"{cover * 100:.0f} %",
               0.40 <= cover <= 0.70, "меньше — пост бесполезен, больше — купол: свет и маяк не нужны")
        metric("Сторож слабее сирены", "круг поста / круг сирены; бегство / бегство от сирены", "≤ 80 % и ≤ 60 %",
               f"{gd['radius'] / gd['siren_radius'] * 100:.0f} % и {gd['flee'] / gd['siren_time'] * 100:.0f} %",
               gd["radius"] / gd["siren_radius"] <= 0.80 and gd["flee"] / gd["siren_time"] <= 0.60)
        w(f"\nНочная кража: с {gd['shade_night']}-й ночи тень таскает рыбки из копилки — до {gd['carry']} на тень и до "
          f"{gd['night_loss']} за ночь из одной копилки. Прогнал или рассеял тень — рыбки вернулись.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        metric("Кража без защиты", "предел кражи за ночь / доход за смену", "10–30 %",
               f"{gd['night_loss']} рыбок, {gd['night_loss'] / income_1 * 100:.0f} %",
               0.10 <= gd["night_loss"] / income_1 <= 0.30, "заметно, но хозяйство не разоряет")
        metric("Сторож окупается", "предел кражи за ночь / зарплата сторожа", "≥ 3", f"{gd['night_loss'] / gd['pay']:.0f}",
               gd["night_loss"] / gd["pay"] >= 3.0)
    # 7.15а Налёт теней на базу (ADR-006 § 4): тень доходит за пару секунд и грызёт постройку. Раньше
    # ломала касанием — в игре ребёнка семь налётов из семи, и ни взмах, ни сторож не успевали.
    # Хозяин дома должен успевать с запасом на «заметил и добежал», а без хозяина и сторожа
    # постройка ломается: иначе оборона не нужна.
    br = e.get("base_raid")
    if br:
        claw_s = math.ceil(br["hp"] / br["claw"]) * br["claw_cd"]
        tower_s = math.ceil(br["hp"] / br["tower"]) * br["tower_cd"]
        spare = br["gnaw"] - claw_s
        home = (br["warn"] + br["horn"] + spare) * br["run"]
        w(f"\nНалёт теней на базу: предупреждение за {br['warn']:g} с, гудок {br['horn']:g} с, дошедшая тень грызёт постройку "
          f"{br['gnaw']:g} с и только потом ломает. Рассеять её — {math.ceil(br['hp'] / br['claw'])} взмаха ({claw_s:.1f} с) "
          f"или красный маяк ({tower_s:.1f} с); прогнали и за {br['stall']:g} с не вернулась — тоже отбит. "
          f"Отбил — {br['scrap']} хлама и {br['fish']} рыбки тому, кто был не дальше {br['near']} клеток; сломали — награды нет.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        metric("Налёт: хозяин во дворе отбивает", "сколько тень грызёт − время взмахов", "4–10 с", f"{spare:.1f} с",
               4.0 <= spare <= 10.0, "меньше — заметить и добежать некогда; больше — налёт не угроза")
        metric("Налёт: успеть домой", "(предупреждение + гудок + запас) × бег героя", "≥ 100 клеток", f"{home:.0f} клеток",
               home >= 100.0, "предупреждение должно что-то менять, даже если герой ушёл далеко")
        metric("Налёт: красный маяк справляется", "время маяка / сколько тень грызёт", "≤ 75 %",
               f"{tower_s / br['gnaw'] * 100:.0f} %", tower_s <= br["gnaw"] * 0.75, "иначе маяк у базы — украшение")
        prize = br["fish"] + br["echo_fish"]
        dawn = e["fish"]["dawn"]
        metric("Налёт: отбивать выгодно, но не заработок", "(рыбки за налёт + за тень) / рыбки за рассвет", "50–100 %",
               f"{prize} из {dawn}, {prize / dawn * 100:.0f} %", 0.5 <= prize / dawn <= 1.0,
               "меньше — незачем возвращаться; больше — ночь дороже самого рассвета")
        if gd:
            ring = gd["every"] + gd["rest"]
            metric("Налёт: сторож успевает прозвонить", "сколько тень грызёт / время между звонами", "≥ 75 %",
                   f"{br['gnaw'] / ring * 100:.0f} %", br["gnaw"] / ring >= 0.75, "иначе зарплата сторожа от налёта не спасает")
    # 7.15б Ярмарка соседей (docs/adr/0034-neighbor-rivalry.md): очки двора — рыбки работников за
    # смену по делам (пруд, прилавок, почта) минус зарплаты. Бонус дела должен браться первым же
    # работником и не решать всё один; потолок дела — не давать расти одним прудом. Налёт
    # переносит рыбки из чужой копилки в свою: он не должен кормить лучше дела и пугать сильнее
    # теней, а худшая ночь без защиты — съедать половину смены.
    fr = e.get("fair")
    if fr and fz2 and gd:
        cap, ppf, raid = fr["income_cap"], fr["points_per_fish"], fr["raid_max"]
        fisher, best = one[1], pond[1]                    # улов одного рыбака: дикое озеро и самый большой свой пруд
        one_shift = (min(cap, fisher) - fr["pay"]) * ppf + fr["focus_points"]
        full = (3 * cap - 3 * fr["pay"]) * ppf + fr["focus_points"]
        w(f"\nЯрмарка соседей: в зачёт идёт до {cap} рыбок с дела за смену (пруд, прилавок, почта) минус зарплаты, "
          f"рыбка — {ppf} очка; дело на завтра с выручкой от {fr['focus_min']} рыбок — ещё {fr['focus_points']} очков. "
          f"Один рыбак на диком озере — {fisher:.1f} рыбки и {one_shift:.0f} очков за смену; три дела на потолке, "
          f"по работнику на каждом, — {full:.0f}. Вражда — до двух побед из {fr['window']} смен, приз — флажок. "
          f"Налёт — только по согласию обоих дворов и на того, кого нет в сети: до {raid} рыбок, в копилках хозяина "
          f"остаётся не меньше {fr['raid_reserve']}.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        metric("Бонус дела — одному работнику", "рыбок на бонус / улов одного рыбака", "≤ 100 %",
               f"{fr['focus_min']} из {fisher:.1f}, {fr['focus_min'] / fisher * 100:.0f} %", fr["focus_min"] <= fisher,
               "бонус должен браться первым же рыбаком")
        metric("Бонус дела — не вся смена", "очки бонуса / очки смены одного рыбака", "25–50 %",
               f"{fr['focus_points']} из {one_shift:.0f}, {fr['focus_points'] / one_shift * 100:.0f} %",
               0.25 <= fr["focus_points"] / one_shift <= 0.50, "меньше — выбор дела ничего не решает, больше — решает только он")
        metric("Потолок дела", "улов одного рыбака ≤ потолок дела ≤ улов на самом большом пруду", "между",
               f"{fisher:.1f} ≤ {cap} ≤ {best:.1f}", fisher <= cap <= best,
               "ниже улова одного рыбака — расти некуда; выше лучшего пруда — второе дело не нужно")
        metric("Три дела против одного", "очки трёх дел на потолке / очки одного рыбака", "2–4",
               f"×{full / one_shift:.1f} ({full:.0f} против {one_shift:.0f})", 2.0 <= full / one_shift <= 4.0,
               "меньше — расти незачем, больше — новичку не догнать за вечер-другой")
        metric("Налёт — не заработок", "рыбок за налёт / доход за смену", "≤ 20 %",
               f"{raid} за налёт, {raid / income_1 * 100:.0f} %", raid / income_1 <= 0.20, "больше — выгоднее грабить, чем растить двор")
        metric("Налёт не страшнее теней", "рыбок за налёт / предел ночной кражи теней", "≤ 100 %",
               f"{raid} из {gd['night_loss']}, {raid / gd['night_loss'] * 100:.0f} %", raid <= gd["night_loss"],
               "игрок не должен быть опаснее теней")
        worst = raid + gd["night_loss"]
        metric("Худшая ночь без защиты", "(налёт + предел кражи теней) / доход за смену", "≤ 50 %",
               f"{raid} + {gd['night_loss']}, {worst / income_1 * 100:.0f} %", worst / income_1 <= 0.50, "хозяйство должно пережить и такую ночь")
        # 7.15в Путь к ярмарке: сколько смен ребёнку с нуля до первой выигранной вражды. Работники —
        # расколдованные котики-ниндзя (docs/workers.md): отряд приходит с from_night-й ночи, в нём
        # squad котиков. Место ждёт первого работника — отряд придёт этой же ночью
        # (Game.ninjas_tonight; сторожит сценарий first_worker), места нет — решает жребий chance.
        # Постройки двора дешёвые; держит путь ночь отряда.
        nj = d["mobs"].get("ninja", {})
        st_f = e.get("stall")
        if nj and st_f and all(base.get(k) for k in ("FISH_PAIL", "WORK_ROD", "CHEST", "STALL", "MAIL_PAD")):
            first_night = nj["from_night"]                                      # двор ждёт работника — наверняка
            by_lot = nj["from_night"] + (1.0 - nj["chance"]) / nj["chance"]     # двора нет — жребий, в среднем
            yard_cost = base["FISH_PAIL"] + base["WORK_ROD"] + base["CHEST"] + base["STALL"]
            mail_cost = base["MAIL_PAD"]
            seller = sum(st_f["plans"][0])               # заказы дня на первой звезде прилавка
            two = (min(cap, fisher) + min(cap, seller) - 2 * fr["pay"]) * ppf + fr["focus_points"]
            # Отряд пришёл ночью first_night — первая смена с рыбаком и продавцом следующая; вызов в
            # ней, раунды — две следующие смены, 2–0 закрывает вражду.
            first_win = first_night + 1 + 2
            day_min = econ["day_length"] / 60.0
            w(f"\nПуть к ярмарке: рабочее место ждёт первого котика — отряд ниндзя придёт уже во {first_night}-ю ночь; "
              f"места ещё нет — решает жребий ({nj['chance'] * 100:.0f} % на ночь), в среднем к {by_lot:.0f}-й. "
              f"В отряде {nj['squad']} котика — рыбак и продавец. "
              f"Копилка, удочка, сундук и прилавок — {fmt(yard_cost)} работы, почтовая площадка — ещё {fmt(mail_cost)}. "
              f"Двор с прудом и прилавком на первой звезде — {two:.0f} очков за смену против {one_shift:.0f} у одного "
              f"рыбака, как у Снежка в начале. Первая выигранная вражда — к {first_win}-й смене, около "
              f"{first_win * day_min:.0f} минут игры.\n")
            w("| Метрика | Формула | Цель | Факт | |")
            w("|---|---|---|---|---|")
            metric("Первые работники — к третьей-четвёртой ночи", "ночь первого отряда: место готово / места нет, в среднем; котиков в отряде",
                   "≤ 4 ночей и ≥ 2 котиков", f"{first_night}-я / {by_lot:.1f}, {nj['squad']} котика",
                   by_lot <= 4.0 and nj["squad"] >= 2, "позже — ярмарка стоит без дела; меньше двоих — второе дело ждёт ещё ночь")
            ready = (yard_cost + mail_cost) / (day_dig * first_night)
            metric("Двор готов к приходу работников", "копилка, удочка, сундук, прилавок и почта / копка до первого отряда",
                   "≤ 50 %", f"{fmt(yard_cost + mail_cost)} из {fmt(day_dig * first_night)}, {ready * 100:.0f} %", ready <= 0.50,
                   "дороже — котики придут, а работать им негде")
            metric("Второе дело обгоняет Снежка", "очки двора с прудом и прилавком на первой звезде / очки одного рыбака",
                   "×1,2–2", f"×{two / one_shift:.1f} ({two:.0f} против {one_shift:.0f})", 1.2 <= two / one_shift <= 2.0,
                   "меньше — второе дело не нужно, больше — Снежок не соперник даже новичку")
            metric("Первая выигранная вражда — в первый вечер", "смена: отряд + смена с двумя работниками + два раунда",
                   "4–8 смен", f"{first_win} смен, {first_win * day_min:.0f} мин", 4 <= first_win <= 8,
                   "раньше — флажок без хозяйства, позже — ребёнок уйдёт, не дождавшись")
    # 7.16 Кирка-коготь (docs/cats.md): лежит в рюкзаке — копка быстрее. Ступень должна
    # окупаться за день-другой копки (дороже — её не делают, дешевле — это не цель), самая
    # быстрая копка — не мгновенная, а ручной червь нужен и хозяину лучшей кирки. Цены выше
    # считают копку без кирки и навыка: так копает новичок.
    pk = e.get("picks")
    if pk and all(base.get(item) for item, _k in pk["k"]):
        steps = []
        prev_cost, prev_k = 0.0, 1.0
        for item, k in pk["k"]:
            cost = base[item]
            saved = day_dig * (1.0 / prev_k - 1.0 / k)      # секунд копки в день бережёт ступень
            steps.append((name(item), k, cost, (cost - prev_cost) / saved))
            prev_cost, prev_k = cost, k
        k_max = pk["k"][-1][1]
        fastest = pk["stone"] / (pk["skill_max"] * k_max)
        w("\nКирка-коготь: " + "; ".join(
            f"{n} — копка ×{k:g}, {fmt(cost)} работы, окупается за {pay:.1f} дня копки" for n, k, cost, pay in steps)
          + f". Каждая следующая делается из предыдущей. С навыком «Острые коготки» (×{pk['skill_max']:g}) лучшая кирка "
          f"копает ×{pk['skill_max'] * k_max:.2f}: камень — {fastest:.2f} с вместо {pk['stone']:g} с.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        pays = [pay for _n, _k, _c, pay in steps]
        metric("Кирка окупается", "цена ступени / секунд копки, что она бережёт за день", "0,5–3 дня копки",
               "; ".join(f"{n}: {pay:.1f}" for n, _k, _c, pay in steps), 0.5 <= min(pays) and max(pays) <= 3.0,
               "дороже — кирку не делают, дешевле — это не цель, а подарок")
        metric("Самая быстрая копка", "твёрдость камня / (навык × лучшая кирка)", "≥ 0,4 с", f"{fastest:.2f} с",
               fastest >= 0.4, "быстрее — копка перестаёт быть работой, шахта роется сама")
        wp2 = e.get("worm_pet")
        if wp2:
            shifts = [e["day_length"] / (t + wp2["rest"]) for t in wp2["trips"]]
            shares = []
            for b in d["biomes"]:
                for item, layer, *counts in wp2["cargo"]:
                    if item in vals[b]:
                        first = counts[wp2["gear_level"][layer] - 1]
                        shares.append(shifts[layer] * vals[b][item] * first / (day_dig * k_max))
            if shares:
                metric("Червь нужен и с лучшей киркой", "польза червя за смену / день копки × лучшая кирка", "≥ 10 %",
                       f"{min(shares) * 100:.0f}–{max(shares) * 100:.0f} %", min(shares) >= 0.10,
                       "меньше — с киркой выгоднее копать самому, и червя не заводят")
    # 7.17 Пенёк лесоруба и самоходное хозяйство (docs/workers.md § 3; стенд farm_factory). До
    # пенька брёвна рубил только герой: хозяйство не могло ни продать бревно и дверь, ни собрать
    # заказ краёв на брёвна, ни построить себе новую тележку. Меряем: роща у одного пенька кормит
    # лесоруба, заказ почты на брёвна — дело двух-трёх рядов рощи, а из всех предметов игры
    # хозяйство само (черви, корзины, лесорубы, грядка, мастера и печка) делает большинство.
    lm = e.get("lumber")
    if lm and st and ml and e.get("worm_pet"):
        light = e["day_length"] * (e["night_start"] - e["night_end"])
        per_day = light / (lm["every"] + lm["rest"])
        row_trees = (2 * lm["reach"]) // lm["gap"] + 1
        # Лепестки цветка света срывает только хозяин (docs/light-flower.md): это награда, а не
        # сырьё цепочек, в счёт «хозяйство делает само» они не идут.
        trophies = {p for _m, p in e.get("light_bud", {}).get("petal_items", [])}
        if e.get("light_bud", {}).get("rainbow_petal"):
            trophies.add(e["light_bud"]["rainbow_petal"])
        # Зелья краёв варит только герой: котёл не берёт даров у работников (ADR-029). Это сила на
        # полминуты, а не сырьё цепочек — в счёт «хозяйство делает само» они не идут, как лепестки.
        trophies |= set(e.get("potion", {}).get("items", []))
        # Склянки зелий для розыгрыша (ADR-029 § 19) — то же зелье, перелитое в склянку.
        trophies |= set(e.get("potion", {}).get("flasks", []))
        # Атомное стекло (ADR-035) — след взрыва бомбы, которую поджигает герой: трофей, как лепестки.
        if e.get("blast", {}).get("trophy"):
            trophies.add(e["blast"]["trophy"])
        live = [k for k, v in items.items() if not v.get("legacy") and k not in trophies]
        logs_shift, pays, mail_rows, auto = {}, {}, {}, {}
        left_home = []
        for b, bio in d["biomes"].items():
            trees = [d["plants"][k] for k in bio["plants"] if d["plants"][k]["logs"] > 0 and not d["plants"][k].get("fixed")]
            if not trees:
                continue
            # Брёвен с дерева: само бревно или то, что ствол даёт сверх шляпок (гигантский гриб).
            def logs_of(p):
                return (p["logs"] if p["log_item"] == "LOG" else 0) + sum(n for i, n in p.get("extra", []) if i == "LOG")
            best = max(trees, key=lambda p: logs_of(p) * min(1.0, e["day_length"] / p["grow"]))
            per_tree = logs_of(best) * min(1.0, e["day_length"] / best["grow"])
            logs_shift[b] = per_tree * row_trees
            log_price = min((price / count for rows in [st["goods"].get(b, [])] for item, count, price, _star in rows if item == "LOG"),
                            default=None)
            if log_price:
                pays[b] = logs_shift[b] * log_price / lm["pay"]
            big = max((math.ceil(count * ml["trust_k"][-1]) for _to, item, count, _price in ml["goods"].get(b, []) if item == "LOG"),
                      default=0)
            if big and per_tree > 0:
                mail_rows[b] = big / per_tree / row_trees
            # Что хозяйство добывает само в этом краю: груз червя, плоды корзины, брёвна, семечки и
            # плоды лесоруба, волокно грядки; остальное — рецепты лапками и печка.
            have = {row[0] for row in e["worm_pet"]["cargo"]} | {e["worm_pet"]["scale"], lm["fiber"]}
            for k in bio["plants"]:
                p = d["plants"][k]
                have.add(p["item"])
                if p["logs"] > 0 and not p.get("fixed"):
                    have |= {p["log_item"], p["seed"]} | {i for i, _n in p.get("extra", [])}
            grown = True
            while grown:
                grown = False
                for r in d["recipes"]:
                    if r["out"] not in have and all(i in have for i in r["in"]):
                        have.add(r["out"])
                        grown = True
            auto[b] = sum(1 for k in live if k in have) / len(live)
            if b == "meadow":
                left_home = [name(k) for k in live if k not in have]
        w(f"\nПенёк лесоруба: дерево — {lm['every']:g} с и {lm['rest']:g} с передышки, не дальше {lm['reach']} клеток; на месте дерева лесоруб "
          f"сажает семечко, росток растёт {min(p['grow'] for p in d['plants'].values() if p['logs'] > 0):g}–"
          f"{max(p['grow'] for p in d['plants'].values() if p['logs'] > 0):g} с. Роща в один ряд у пенька — {row_trees} деревьев "
          f"(сажают не ближе {lm['gap']} клеток), брёвен за смену — "
          + ", ".join(f"{BIOME_RU[b]} {v:.0f}" for b, v in logs_shift.items()) + ".\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        metric("Лесоруб: деревьев за день", "световой день / (дерево + передышка)", "10–20", f"{per_day:.0f}", 10.0 <= per_day <= 20.0)
        metric("Лесоруб успевает за рощей", "деревьев в ряду у пенька / деревьев за день", "≤ 60 %", f"{row_trees / per_day * 100:.0f} %",
               row_trees / per_day <= 0.60, "один лесоруб должен успевать срубить и второй ряд, на уступе выше")
        if pays:
            lo, hi = min(pays, key=pays.get), max(pays, key=pays.get)
            metric("Лесоруб окупается", "брёвна с ряда рощи за смену по цене прилавка / зарплата", "1,2–4",
                   f"×{pays[lo]:.1f}–×{pays[hi]:.1f} ({BIOME_RU[lo]} — {BIOME_RU[hi]})", 1.2 <= pays[lo] and pays[hi] <= 4.0,
                   "меньше — пенёк не ставят, больше — брёвна дешевле труда")
        # Маленькое хозяйство: с одного-двух деревьев лесоруб в минусе. Сколько деревьев посадить,
        # чтобы он окупал рыбку, — то же число игра называет хозяину (WorkLumber.trees_short).
        if pays:
            grove = {b: math.ceil(row_trees / v - 1e-9) for b, v in pays.items()}
            lo, hi = min(grove, key=grove.get), max(grove, key=grove.get)
            metric("Роща, с которой лесоруб в плюсе", "зарплата / (брёвна дерева за смену по цене прилавка), вверх до целого", "2–4 дерева",
                   f"{grove[lo]}–{grove[hi]} ({BIOME_RU[lo]} — {BIOME_RU[hi]})", 2 <= grove[lo] and grove[hi] <= 4,
                   "меньше — роща не нужна, больше — ребёнок не дождётся прибыли; о нехватке говорит журнал")
        # Корзина: плод зреет раз в regrow секунд круглые сутки, сборщик забирает накопленное.
        fruit = {}
        for b, bio in d["biomes"].items():
            sold = {item: price / count for item, count, price, _star in st["goods"].get(b, [])}
            rows = [e["day_length"] / d["plants"][k]["regrow"] * sold[d["plants"][k]["item"]] / lm["pay"]
                    for k in bio["plants"] if d["plants"][k]["item"] in sold and d["plants"][k].get("max", 1) > 0]
            if rows:
                fruit[b] = math.ceil(1.0 / max(rows) - 1e-9)
        if fruit:
            lo, hi = min(fruit, key=fruit.get), max(fruit, key=fruit.get)
            metric("Сад, с которого корзина в плюсе", "зарплата / (плоды лучшего растения края за смену по цене прилавка), вверх до целого",
                   "1–2 растения",
                   f"{fruit[lo]} во всех краях" if fruit[lo] == fruit[hi] else f"{fruit[lo]}–{fruit[hi]} ({BIOME_RU[lo]} — {BIOME_RU[hi]})",
                   1 <= fruit[lo] and fruit[hi] <= 2,
                   "корзина — первое рабочее место: окупаться должна с пары кустов")
        if mail_rows:
            lo, hi = min(mail_rows, key=mail_rows.get), max(mail_rows, key=mail_rows.get)
            metric("Заказ почты на брёвна — роще", "деревьев на самый крупный заказ брёвен / деревьев в ряду у пенька", "1–4 ряда",
                   f"{mail_rows[lo]:.1f}–{mail_rows[hi]:.1f} ({BIOME_RU[lo]} — {BIOME_RU[hi]})",
                   1.0 <= mail_rows[lo] and mail_rows[hi] <= 4.0, "заказ краёв — повод вырастить рощу, а не один ряд у дома")
        if auto:
            lo, hi = min(auto, key=auto.get), max(auto, key=auto.get)
            w(f"\nСамоходное хозяйство: из {len(live)} предметов игры черви, корзины, лесорубы, грядка, мастера и печка сами делают "
              f"{auto[lo] * 100:.0f}–{auto[hi] * 100:.0f} % ({BIOME_RU[lo]} — {BIOME_RU[hi]}); лепестки цветка света, зелья краёв и "
              "атомное стекло — награда, сила на время и след взрыва, их в счёт не берём. В Мурграде без лап героя не сделать: "
              + ", ".join(left_home) + ".\n")
            w("| Метрика | Формула | Цель | Факт | |")
            w("|---|---|---|---|---|")
            metric("Хозяйство делает само", "предметы, которые работники добывают и делают без героя / все предметы, по краям", "≥ 75 %",
                   f"{auto[lo] * 100:.0f}–{auto[hi] * 100:.0f} % ({BIOME_RU[lo]} — {BIOME_RU[hi]})", auto[lo] >= 0.75,
                   "ниже — в цепочках дыра: сырьё, которое носит только герой")
    # 7.18 Цветок света (ADR-018 § 4, docs/light-flower.md): росток растёт только под лучом и
    # берёт его цвет. Меряем, что новой дороги к рыбкам нет (лепестки не продают и не везут
    # почтой, их не едят и не жгут, и ни один рецепт не делает из них товар), что первый цветок
    # раскрывается за смену, что один червь первого уровня держит одну горелку и что самый
    # долгий цветок под бесплатным солнцем — дело нескольких дней, а не одного.
    lb = e.get("light_bud")
    if lb:
        petals = {p for _m, p in lb["petal_items"]}
        if lb.get("rainbow_petal"):
            petals.add(lb["rainbow_petal"])
        secs = lb["seconds"]
        color_ru = ["", "красный", "зелёный", "жёлтый", "синий", "пурпурный", "голубой", "белый"]
        fuel_of = {int(c): (item, items[item]["fuel"]) for item, c in lb["fuel_color"].items()}
        daylight = e["day_length"] * (e["night_start"] - e["night_end"])
        w(f"\nЦветок света: {name(lb['item'])} растёт только под лучом и берёт его цвет; раскрылся — лепестки этого цвета "
          f"({lb['petals']} шт.), и снова бутон. Свет — луч горелки (цвет — от топлива) или коллектора: днём он светит белым без "
          f"топлива, {daylight:.0f} с за смену. Самый первый цветок мира растёт в {lb['first_k']:g} раза быстрее.\n")
        w("| Цветок | Света | Топливо горелок | Цена топлива (Мурград) | Под солнцем, смен |")
        w("|---|---|---|---|---|")
        for mask, petal in lb["petal_items"]:
            parts = [c for c in (1, 2, 4) if mask & c]
            need = secs[len(parts) - 1]     # по числу основных цветов в луче: один, два, три
            bill = {fuel_of[c][0]: math.ceil(need / fuel_of[c][1]) for c in parts}
            cost = sum(base.get(item, 0.0) * n for item, n in bill.items())
            w(f"| {color_ru[mask]} | {need / 60:.0f} мин | " + ", ".join(f"{name(item).lower()} × {n}" for item, n in bill.items())
              + f" | {fmt(cost)} | {need / daylight:.1f} |")
        if lb.get("rainbow_petal"):
            w(f"| радужный | от {secs[0] / 60:.0f} мин | три разных луча по очереди, каждый — не меньше четверти роста | как у его цветов | — |")
        w("")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        sold = set()
        for rows in (st["goods"].values() if st else []):
            sold |= {row[0] for row in rows}
        for rows in (ml["goods"].values() if ml else []):
            sold |= {row[1] for row in rows}
        leaks = [name(p) for p in sorted(petals) if p in sold or items[p]["food"] > 0 or items[p]["fuel"] > 0]
        leaks += [f"{name(r['out'])} из лепестков" for r in d["recipes"] if petals & set(r["in"]) and r["out"] in sold]
        metric("Лепестки не дают рыбок", "лепестки на прилавке, в заказах почты, в еде, в топливе и в рецептах товаров", "0",
               f"{len(leaks)}" + (": " + ", ".join(leaks) if leaks else ""), not leaks,
               "лепестки — награда, а не товар: новой дороги к рыбкам у цветка быть не должно")
        first_shifts = secs[0] / lb["first_k"] / e["day_length"]
        metric("Первый цветок — за смену", "секунд луча на первый цветок мира / длина смены", "≤ 1", f"{first_shifts:.2f}",
               first_shifts <= 1.0, "первый результат ребёнок должен увидеть, пока он рядом")
        wp3 = e.get("worm_pet")
        coal = next((row for row in wp3["cargo"] if row[0] == fuel_of[1][0]), None) if wp3 else None
        if coal:
            held = coal[2] * fuel_of[1][1] / (wp3["trips"][coal[1]] + wp3["rest"])
            metric("Один червь держит одну горелку", "секунд красного луча с рейса червя первого уровня / рейс с отдыхом", "1–2",
                   f"{held:.2f}", 1.0 <= held <= 2.0, "меньше — фармилка не кормит цветок, больше — уголь перестаёт быть заботой")
        sun_shifts = secs[2] / daylight
        metric("Белый цветок под солнцем", "секунд луча на белый цветок / светлых секунд в смене", "3–10 смен", f"{sun_shifts:.1f}",
               3.0 <= sun_shifts <= 10.0, "солнце бесплатно: быстрее — горелки не нужны, дольше — ждать скучно")
        # Нитки света (ADR-018 § 4.9): лепестки — краска ателье. Шесть лепестков цвета вшивают в
        # нашивку нитку: клетки её цветов ночью не темнеют. Меряем, что нитка стоит возвращения к
        # цветку (не меньше двух цветков) и что все восемь — цель на недели, а не на вечер и не на год.
        if lb.get("thread_petals"):
            per = lb["petals"]
            rows = []     # [имя, лепестков, цветков, секунд света]
            for mask, _petal in lb["petal_items"]:
                flowers = math.ceil(lb["thread_petals"] / per)
                rows.append([color_ru[mask], lb["thread_petals"], flowers, flowers * secs[len([c for c in (1, 2, 4) if mask & c]) - 1]])
            if lb.get("rainbow_petal"):
                flowers = math.ceil(lb["thread_rainbow"] / per)
                rows.append(["радужный", lb["thread_rainbow"], flowers, flowers * secs[0]])
            all_petals = sum(r[1] for r in rows)
            all_flowers = sum(r[2] for r in rows)
            all_secs = sum(r[3] for r in rows)
            w(f"\nНитки света: {lb['thread_petals']} лепестков одного цвета (радужных — {lb['thread_rainbow']}) вшивают в нашивку ателье нитку — "
              f"клетки её цветов ночью не темнеют. Лепестки тратятся насовсем; рыбок нитка не стоит и не даёт.\n")
            w("| Лепестки | На нитку | Цветков | Света |")
            w("|---|---|---|---|")
            for r in rows:
                w(f"| {r[0]} | {r[1]} | {r[2]} | {'от ' if r[0] == 'радужный' else ''}{r[3] / 60:.0f} мин |")
            w(f"| **все {len(rows)} ниток** | **{all_petals}** | **{all_flowers}** | **{all_secs / 3600:.1f} ч света (смен: {all_secs / e['day_length']:.0f})** |")
            w("")
            w("| Метрика | Формула | Цель | Факт | |")
            w("|---|---|---|---|---|")
            per_thread = lb["thread_petals"] / per
            metric("Нитка света — не один цветок", "лепестков на нитку / лепестков с цветка", "2–4", f"{per_thread:g}",
                   2.0 <= per_thread <= 4.0, "один цветок — нитка даром, больше четырёх — до первой нитки не дойдут")
            metric("Все нитки света — цель на недели", "часов света на все нитки", "2–6 ч", f"{all_secs / 3600:.1f}",
                   2.0 <= all_secs / 3600 <= 6.0, "меньше — цель кончится за вечер, больше — радужную никто не увидит")
    # 7.19 Лавки Города котиков (docs/city.md, ADR-020): за рыбки продают вещи. Меряем, что
    # лавка — сток, а не источник: товар втрое дороже своего труда (рыбка у прилавка игрока —
    # около 15 с труда) и вдвое дороже того, что за него дают покупатели и почта, — перепродать
    # с выгодой нельзя; и что покупка остаётся мелочью, а не целью на несколько смен.
    cs = e.get("city_shop")
    if cs:
        per_fish, unknown, resale, table = [], [], [], []
        best_buyer = {}
        for rows in (st["goods"].values() if st else []):
            for item, count, price, _star in rows:
                best_buyer[item] = max(best_buyer.get(item, 0.0), price * 2.0 / count)
        for rows in (ml["goods"].values() if ml else []):
            for _to, item, count, price in rows:
                best_buyer[item] = max(best_buyer.get(item, 0.0), price * ml["max"] / count)
        top_price = 0
        # Редкости (ADR-020 § 6) — те же правила цены, что у товара дня. Лавка курорта у кузнеца
        # Снега (#1328) и лавка разведчика в Мурграде — тоже, только труд их товара — по своему краю (where).
        where = cs.get("where", {})
        rows_all = [(item, count, price, False, where.get(kind, "city")) for kind, goods in cs["goods"].items()
                    for item, count, price in goods]
        rows_all += [(item, count, price, True, where.get(kind, "city")) for kind, (item, count, price) in cs.get("rare", {}).items()]
        for item, count, price, rare, shop_biome in rows_all:
            top_price = max(top_price, price)
            # Труд — по краю лавки; чего там не добыть (шишка, спора в Городе) — по самому дешёвому краю.
            known = [vals[b][item] for b in vals if item in vals[b]]
            labor = vals.get(shop_biome, vals["city"]).get(item, min(known) if known else None)
            if labor is None:
                unknown.append(name(item))
                continue
            per_fish.append((labor * count / price, f"{name(item)} × {count} за {price}"))
            sell = best_buyer.get(item, 0.0)
            if sell and price / count < sell * cs["resale_markup"]:
                resale.append(f"{name(item)}: {price / count:.1f} в лавке, {sell:.1f} у покупателя")
            mark = " (редкость)" if rare else (f" ({BIOME_RU.get(shop_biome, shop_biome)})" if shop_biome != "city" else "")
            table.append((name(item) + mark, count, price, labor * count))
        per_fish.sort()
        limit = cs["fish_seconds"] / cs["labor_markup"]
        rare_note = (f" Раз в {cs['rare_every']} смены одна лавка вместо товара дня кладёт редкость — по кругу лавок."
                     if cs.get("rare") else "")
        if any(b != "city" for b in where.values()):
            rare_note += " Лавка курорта у кузнеца Снега — так же, только труд её товара — по Снегу. Лавка разведчика в Мурграде — тоже, труд — по Мурграду."
        w(f"\nЛавки Города котиков продают за рыбки товар дня — по кругу, смена за сменой.{rare_note} Рыбки в лавках только уходят. "
          f"Правило цены: не меньше {cs['labor_markup']:g} цен труда (рыбка — {cs['fish_seconds']:g} с труда, то есть не больше "
          f"{limit:g} с труда за рыбку) и не меньше {cs['resale_markup']} цен, которые дают покупатели у прилавка игрока и почта.\n")
        w("| Товар | Штук | Рыбок | Труд | Труда за рыбку |")
        w("|---|---|---|---|---|")
        for title, count, price, labor in table:
            w(f"| {title} | {count} | {price} | {fmt(labor)} | {labor / price:.1f} с |")
        w("")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        if per_fish:
            metric("Лавка дороже труда", "цена труда в товаре / цена в рыбках", f"≤ {limit:g} с",
                   f"{per_fish[0][0]:.1f}–{per_fish[-1][0]:.1f} с ({per_fish[0][1]} — {per_fish[-1][1]})",
                   per_fish[-1][0] <= limit, "дешевле — проще купить, чем добыть: лавка заменяет игру")
        metric("Лавка: труд товара известен", "товары, которых не добыть ни в одном краю", "нет",
               "все добываются" if not unknown else "; ".join(unknown), not unknown)
        metric("Лавка: перепродажа в убыток", "цена в лавке / лучшая цена покупателя и почты", f"≥ {cs['resale_markup']}",
               "выгодной нет" if not resale else "; ".join(resale), not resale, "иначе лавка печатает рыбки")
        metric("Лавка: покупка — мелочь", "самый дорогой товар / доход за смену", "≤ 50 %",
               f"{top_price} рыбок, {top_price / income_1 * 100:.0f} %", top_price / income_1 <= 0.5,
               "цели на несколько смен — лавка героя, навыки и ателье")
    # 7.19а Детали схем за рыбки (docs/logic.md, «Детали за рыбки»; ADR-020 § 8): те же два правила цены, что
    # у лавок, — труд по Мурграду, родному краю: там деталям и место. И проверка назначения: ребёнок
    # 23.12.2026 заработал 155 рыбок и потратил 0 — первая схема пруда должна быть по карману за смену.
    kit = e.get("scheme_kit")
    if cs and kit:
        limit = cs["fish_seconds"] / cs["labor_markup"]
        rows, unknown, resale = [], [], []
        for item, price in kit["prices"].items():
            labor = base.get(item)
            if labor is None:
                unknown.append(name(item))
                continue
            rows.append((labor / price, name(item), price, labor))
            sell = best_buyer.get(item, 0.0)
            if sell and price < sell * cs["resale_markup"]:
                resale.append(f"{name(item)}: {price} у кузнеца, {sell:.1f} у покупателя")
        w("\nДетали схем из тетради Рыжик-кузнец присылает за рыбки: кнопка «Детали за …» на странице схемы. Правило цены — "
          f"как у лавок: не больше {limit:g} с труда за рыбку (труд — по Мурграду) и вдвое дороже покупателей.\n")
        w("| Деталь | Рыбок | Труд | Труда за рыбку |")
        w("|---|---|---|---|")
        for per, title, price, labor in rows:
            w(f"| {title} | {price} | {fmt(labor)} | {per:.1f} с |")
        w("")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        rows.sort()
        metric("Детали дороже труда", "цена труда детали / цена в рыбках", f"≤ {limit:g} с",
               f"{rows[0][0]:.1f}–{rows[-1][0]:.1f} с ({rows[0][1]} — {rows[-1][1]})", rows[-1][0] <= limit,
               "дешевле — схему проще купить, чем собрать: рецепты и руда не нужны")
        metric("Детали: труд известен", "детали, которых не сделать в Мурграде", "нет",
               "все делаются" if not unknown else "; ".join(unknown), not unknown)
        metric("Детали: перепродажа в убыток", "цена у кузнеца / лучшая цена покупателя и почты", f"≥ {cs['resale_markup']}",
               "выгодной нет" if not resale else "; ".join(resale), not resale, "иначе заказ печатает рыбки")
        pond = kit["pages"].get("Пруд дышит", 0)
        metric("Первая схема двора — по карману", "детали «Пруд дышит» / доход за смену", "10–50 %",
               f"{pond} рыбок, {pond / income_1 * 100:.0f} %", 0.1 <= pond / income_1 <= 0.5,
               "дороже — копят и бросают, дешевле — рыбкам снова некуда деться")
    # 7.19а′ Груз котолёта за рыбки (docs/rocket.md, «Докупить груз»; #1875): кнопка с ценой у неполной строки
    # склада. Правила цены — те же; труд — по самому дорогому краю, где вещь добывают: груз собирают
    # в любом мире. Посылка одна за смену, поэтому рейс за рыбки — несколько смен, а не один щелчок.
    parcel = e.get("cargo_buy")
    if cs and parcel:
        limit = cs["fish_seconds"] / cs["labor_markup"]
        rows, unknown, resale = [], [], []
        for item, ten in parcel["prices"].items():
            known = [vals[b][item] for b in vals if item in vals[b]] + ([base[item]] if item in base else [])
            if not known:
                unknown.append(name(item))
                continue
            rows.append((max(known) * 10 / ten, name(item), ten, max(known)))
            sell = best_buyer.get(item, 0.0)
            if sell and ten / 10 < sell * cs["resale_markup"]:
                resale.append(f"{name(item)}: {ten / 10:.1f} посылкой, {sell:.1f} у покупателя")
        w("\nГруз котолёта докупают за рыбки у доски склада: кнопка с ценой у неполной строки, одна посылка за смену на мир. "
          f"Правило цены — как у лавок: не больше {limit:g} с труда за рыбку (труд — по самому дорогому краю) и вдвое дороже покупателей.\n")
        w("| Груз | Рыбок за 10 шт. | Труд штуки | Труда за рыбку |")
        w("|---|---|---|---|")
        for per, title, ten, labor in rows:
            w(f"| {title} | {ten} | {fmt(labor)} | {per:.1f} с |")
        w("")
        lines, whole, lost = [], [], []
        for b, cg in d["cargo"].items():
            total = 0
            for item, n in cg.items():
                if item not in parcel["prices"]:
                    lost.append(f"{name(item)} ({BIOME_RU.get(b, b)})")
                    continue
                price = math.ceil(n * parcel["prices"][item] / 10)
                total += price
                lines.append((price, f"{name(item)} × {n} — {BIOME_RU.get(b, b)}"))
            whole.append((total, BIOME_RU.get(b, b)))
        lines.sort()
        whole.sort()
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        rows.sort()
        metric("Груз дороже труда", "цена труда штуки / цена в рыбках", f"≤ {limit:g} с",
               f"{rows[0][0]:.1f}–{rows[-1][0]:.1f} с ({rows[0][1]} — {rows[-1][1]})", rows[-1][0] <= limit,
               "дешевле — рейс проще купить, чем собрать")
        metric("Груз: всё есть в прайсе", "строки груза без цены или без известного труда", "нет",
               "у всех" if not unknown and not lost else "; ".join(unknown + lost), not unknown and not lost)
        metric("Груз: перепродажа в убыток", "цена посылкой / лучшая цена покупателя и почты", f"≥ {cs['resale_markup']}",
               "выгодной нет" if not resale else "; ".join(resale), not resale, "иначе склад печатает рыбки")
        metric("Груз: рейс целиком за рыбки", "весь список края / доход за смену", "≥ 4 смен",
               f"{whole[0][0]} ({whole[0][1]}) — {whole[-1][0]} ({whole[-1][1]}) рыбок, {whole[0][0] / income_1:.1f}–{whole[-1][0] / income_1:.1f} смены",
               whole[0][0] / income_1 >= 4.0, "дешевле — котолёт покупают, а не строят")
        metric("Груз: самая дорогая строка", "цена строки / предел цены посылки", f"≤ {parcel['cost_max']}",
               f"{lines[-1][0]} рыбок ({lines[-1][1]}), {lines[-1][0] / income_1:.1f} смены", lines[-1][0] <= parcel["cost_max"])
    # 7.19б Котёл и зелья краёв (ADR-029, § 4; этап К3 — зелья как товар между мирами; § 14 —
    # «Огненное зелье» Адского края): зелье не даёт ни вещей, ни рыбок. Меряем его цену труда —
    # три дара края из кладовой — и что скупки нет: трюм котолёта возит его в другой мир (#1078),
    # но ни прилавок, ни товары почты краёв, ни заказы миров зелья не берут. Продают его только
    # по редкому заказу зелья на почте (§ 20, решение владельца 19.12 по #908): по цене труда,
    # как любой товар, и малой долей дохода — перевозка зелья не заработок.
    po = e.get("potion")
    if po and cs:
        fish_s = cs["fish_seconds"]
        costs = []
        for b, larder in po["larders"].items():
            v = vals.get(b, {})
            gifts = sorted(v[g] for g in larder if g in v)
            if len(gifts) >= po["parts"]:
                costs.append((sum(gifts[:po["parts"]]), sum(gifts[-po["parts"]:]), BIOME_RU.get(b, b)))
        potions = po.get("items") or [po["item"]]
        flasks = po.get("flasks", [])   # склянки зелий для розыгрыша (§ 19): их тоже никто не покупает
        # Заказ зелья края на почте (ADR-029 § 20) — отдельный и редкий: в товарах краёв зелий нет.
        buyers = set()
        for rows in (st["goods"].values() if st else []):
            for row in rows:
                if row[0] in potions or row[0] in flasks:
                    buyers.add("прилавок")
        for rows in (ml["goods"].values() if ml else []):
            for row in rows:
                if row[1] in potions or row[1] in flasks:
                    buyers.add("товары почты краёв")
        for row in (ml.get("world_goods", []) if ml else []):
            if row[0] in potions or row[0] in flasks:
                buyers.add("заказы миров")
        pord = ml.get("potion_order") if ml else None
        if costs:
            lo = min(c[0] for c in costs)
            hi = max(c[1] for c in costs)
            cheap = min(costs)
            dear = max(costs, key=lambda c: c[1])
            titles = ", ".join(f"«{name(p)}»" for p in potions)
            w(f"\nКотёл: {titles} — {po['parts']} разных дара из кладовой края, варка {po['brew']:g} с ожидания. "
              f"Рыбка — {fish_s:g} с труда.\n")
            w("| Метрика | Формула | Цель | Факт | |")
            w("|---|---|---|---|---|")
            metric("Зелье по цене труда", "три дара края: самые дешёвые — самые дорогие из кладовой, по краям", "≤ 1 рыбки",
                   f"{fmt(lo)}–{fmt(hi)} труда, {lo / fish_s:.1f}–{hi / fish_s:.1f} рыбки ({cheap[2]} — {dear[2]})",
                   hi / fish_s <= 1.0, "дороже — зелье стало бы ценностью, которую возят ради выгоды")
            metric("Зелье без заказа не покупают", "кто покупает зелья краёв, кроме заказа зелья на почте: прилавок, товары почты краёв, заказы миров", "никто",
                   "никто" if not buyers else ", ".join(sorted(buyers)), not buyers,
                   "трюм возит зелье в другой мир, но скупки зелий нет: продают только по редкому заказу почты")
            if pord:
                # Заказ зелья (ADR-029 § 20): труд зелья — три дара края и варка, которую герой ждёт у котла.
                lo_s = (lo + po["brew"]) * pord["count"] / pord["fish"]
                hi_s = (hi + po["brew"]) * pord["count"] / pord["fish"]
                metric("Почта: заказ зелья — труд за рыбку", "(три дара + варка) × зелий в заказе / рыбок за заказ", "8–25 с",
                       f"{lo_s:.0f}–{hi_s:.0f} с ({pord['count']} зелья за {pord['fish']} рыбки)", lo_s >= 8.0 and hi_s <= 25.0,
                       "зелье по почте — по цене труда, как любой товар: около рыбки за зелье")
                per_day = pord["fish"] / pord["every"]
                metric("Почта: заказ зелья — не заработок", "рыбок за заказ зелья / дней между ними / доход за смену", "≤ 10 %",
                       f"раз в {pord['every']} дня, {per_day:.1f} рыбки в день, {per_day / income_1 * 100:.0f} %",
                       per_day / income_1 <= 0.10, "зелья не скупают: повод летать за рецептами остаётся")
    # 7.20 Поручение города (docs/city.md, «Доска ратуши»; ADR-028): раз в смену ратуша меняет
    # то, что растёт и копается в Городе, на то, что в городе делают. Поручение повторяется
    # каждую смену, поэтому оно не должно быть заработком: награда стоит меньше труда, чем то,
    # что просят, и её не продать покупателям дороже сданного. А чтобы за него брались, оно
    # по силам за часть дня.
    cb = e.get("city_board")
    if cb:
        city = vals["city"]
        buyer = {}
        for rows in (st["goods"].values() if st else []):
            for item, count, price, _star in rows:
                buyer[item] = max(buyer.get(item, 0.0), price * 2.0 / count)
        for rows in (ml["goods"].values() if ml else []):
            for _to, item, count, price in rows:
                buyer[item] = max(buyer.get(item, 0.0), price * ml["max"] / count)
        ratios, missing, resale_cb, table_cb = [], [], [], []
        for ask, ask_n, give, give_n in cb["orders"]:
            if ask not in city or give not in city:
                missing.append(name(ask if ask not in city else give))
                continue
            cost = city[ask] * ask_n
            gain = city[give] * give_n
            deal = f"{name(ask)} × {ask_n} → {name(give)} × {give_n}"
            ratios.append((gain / cost, cost, deal))
            paid = buyer.get(ask, 0.0) * ask_n
            got = buyer.get(give, 0.0) * give_n
            if paid and got > paid + 1e-6:
                resale_cb.append(f"{deal}: сдал на {paid:.1f} рыбки, награду продал за {got:.1f}")
            table_cb.append((name(ask), ask_n, cost, name(give), give_n, gain))
        w("\nПоручение города: каждую смену на доске ратуши одно — по кругу, у каждого мира со своего места. "
          "Принёс к столу с печатью, что просят, — получил, что дают; сверх вещей — печать в счёт города и салют вечером. "
          "Цена — труд в Городе.\n")
        w("| Просят | Цена | Дают | Цена | Награда/цена |")
        w("|---|---|---|---|---|")
        for ask_name, ask_n, cost, give_name, give_n, gain in table_cb:
            w(f"| {ask_n} {ask_name} | {fmt(cost)} | {give_n} {give_name} | {fmt(gain)} | ×{gain / cost:.2f} |")
        w("")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        if ratios:
            ratios.sort()
            # Цель держит доску целиком, а не худшую пару (#1615). На 14 мирах середина восьми поручений —
            # ×0,79–0,81, а худшая пара гуляет от 0,55 до 0,76: медь или песок в этом мире далеко, и
            # «Медный слиток × 4 → Фонарь × 2» или «Стекло × 9 → Фонарь × 2» дешевеют. Одна граница по
            # худшей паре (0,6, потом 0,55) срывалась на одном мире из шести-семи, хотя модель копки
            # ошибается на ~0,1 этого отношения. Поэтому середина — не ниже 0,6, а худшая пара — не ниже
            # 0,5 (0,6 минус погрешность).
            mid = (ratios[(len(ratios) - 1) // 2][0] + ratios[len(ratios) // 2][0]) / 2.0
            metric("Поручение города — не заработок", "цена награды / цена того, что просят", "0,5–1,0, в середине ≥ 0,6",
                   f"×{ratios[0][0]:.2f}–×{ratios[-1][0]:.2f}, в середине ×{mid:.2f} ({ratios[0][2]} — {ratios[-1][2]})",
                   ratios[0][0] >= 0.5 and ratios[-1][0] <= 1.0 and mid >= 0.6,
                   "больше единицы — каждая смена печатает вещи; в середине меньше 0,6 или худшее меньше 0,5 — за поручения не возьмутся")
            heavy = max(ratios, key=lambda r: r[1])
            metric("Поручение города по силам", "цена самого тяжёлого поручения / день копки", "≤ 25 %",
                   f"{fmt(heavy[1])}, {heavy[1] / day_dig * 100:.0f} % ({heavy[2]})", heavy[1] / day_dig <= 0.25,
                   "поручение — дело на часть дня, а не на всю смену")
        metric("Поручение города: всё есть в Городе", "вещи, которых в Городе не добыть и не сделать", "нет",
               "все добываются" if not missing else "; ".join(missing), not missing)
        metric("Поручение города: награду не перепродать", "рыбок за награду / рыбок за сданное у покупателей и почты", "≤ 1",
               "выгодной нет" if not resale_cb else "; ".join(resale_cb), not resale_cb, "иначе ратуша печатает рыбки")
    # 7.21 Элитры из перьев (ADR-025, § 10): дюжина перьев ночных птиц — элитры лапками. Верный
    # путь к крыльям не должен быть дешевле среднего везения (элитры с птицы) и не должен быть
    # делом одного вечера. А раз перо — это ещё и полёт птичкой, выбор «лететь или копить» должен
    # быть настоящим: дюжина перьев стоит около смены полёта.
    bird = d["mobs"]["bird"]
    sew = bird.get("elytra_feathers", 0)
    if sew and bird.get("feathers", 0) and bird.get("elytra", 0) > 0:
        flock = (bird.get("flock_min", 3) + bird.get("flock_max", 5)) / 2.0
        per_shift = bird["night_chance"] * flock * bird["feathers"]      # сбил всю стаю
        birds_sew = sew / bird["feathers"]                               # птиц на рецепт
        luck = 1.0 / bird["elytra"]                                     # птиц на элитры по удаче
        unlucky = (1.0 - bird["elytra"]) ** birds_sew                   # кому удача за это время не улыбнулась
        both = (1.0 - unlucky) / bird["elytra"]                         # птиц в среднем, когда есть оба пути
        scout = ""
        for npc in d["biomes"].get("meadow", {}).get("quests", []):
            labour = 0.0
            for q in npc["quests"]:
                labour += base.get(q["item"], 0.0) * q["need"]
                if q["reward"] == "ELYTRA":
                    scout = (f" У жителя ({npc['name']}) элитры — награда последнего задания круга: {fmt(labour)} труда на весь круг — "
                             "этот путь короче, рецепт его не обесценивает: он для тех, кто охотится ночью, а не копает вглубь.")
                    break
        w(f"\nЭлитры из перьев: {sew} перьев ночных птиц — элитры лапками. Стая в {bird.get('flock_min', 3)}–{bird.get('flock_max', 5)} птиц "
          f"прилетает в {bird['night_chance'] * 100:.0f} % ночей: это {per_shift:.1f} пера за смену, если сбить всех, и {per_shift * 0.5:.1f} — "
          f"если половину (как в доходе рыбок, § 4). По удаче элитры падают с одной птицы из {luck:.0f}; без рецепта после {birds_sew:.0f} птиц "
          f"без крыльев оставались {unlucky * 100:.0f} % героев. С рецептом до элитр в среднем {both:.1f} птицы и никогда не больше {birds_sew:.0f}."
          + scout + "\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        k_luck = birds_sew / luck
        metric("Элитры из перьев — не дешевле удачи", "птиц на рецепт / птиц на элитры по удаче", "1–1,5", f"×{k_luck:.1f}",
               1.0 <= k_luck <= 1.5, "меньше единицы — рецепт обгоняет удачу, и перо становится сырьём, а не полётом; "
               "больше полутора — до рецепта почти никто не дойдёт")
        shifts_sew = sew / (per_shift * 0.5)
        metric("Перья на элитры — цель на много смен", "перьев на рецепт / перьев за смену, если сбивать половину птиц", "10–30 смен",
               f"{shifts_sew:.0f} смен", 10.0 <= shifts_sew <= 30.0, "меньше — крылья без срока за один вечер; больше — цель не видна")
        flight = sew * bird["feather_s"] / e["day_length"]
        metric("Лететь или копить", "перьев на рецепт × секунд птичкой / длина смены", "0,5–2 смены полёта", f"{flight:.1f}",
               0.5 <= flight <= 2.0, "меньше — перо только сырьё; больше — копить никто не станет")
    # 7.22 Гель соседа (ADR-009 § 21): пустоты его шахт зарастают гелем, в геле прорастает
    # прежняя порода. Это возврат его собственного запаса, а не новый источник блоков: гель
    # растёт во много раз медленнее, чем копает он сам и чем копает игрок, — ломать его постройки
    # ради блоков незачем, накопать самому быстрее. А шахта под постом всё же успевает зарасти
    # за несколько часов: живой мир не пустеет навсегда.
    kg = e.get("keeper_gel")
    if kg:
        regrow = kg["trip"] * e["day_length"] / kg["every"]                    # клеток за смену
        stone_h = d["tiles"]["STONE"]["hard"]
        keeper_dig = e["day_length"] / (stone_h * kg["dig_slow"])           # если копать всю смену
        hero_dig = day_dig / dig(stone_h)                                     # чистая копка за день
        mine_h = kg["mine_cells"] / regrow * e["day_length"] / 3600.0
        w(f"\nГель соседа: {kg['trip']} клетки за ходку, ходка раз в {kg['every']:.0f} с, гель твердеет через {kg['grow']:.0f} с — "
          f"{regrow:.0f} клеток за смену. Засевает он только то, что выкопал сам. Копает он камень по "
          f"{stone_h * kg['dig_slow']:.1f} с, игрок — по {dig(stone_h):.1f} с.\n")
        w("| Метрика | Формула | Цель | Факт | |")
        w("|---|---|---|---|---|")
        k_keeper = regrow / keeper_dig
        metric("Гель — не шахта", "клеток геля за смену / камня, что сосед накопал бы за смену", "≤ 10 %",
               f"{k_keeper * 100:.0f} %", k_keeper <= 0.10, "больше — гель заменяет копку, и шахта соседа не кончается")
        k_hero = regrow / hero_dig
        metric("Гель — не ферма", "клеток геля за смену / камня, что игрок накопает за день копки", "≤ 10 %",
               f"{k_hero * 100:.0f} %", k_hero <= 0.10,
               "больше — ломать постройки соседа и ждать гель выгоднее, чем копать самому")
        metric("Шахта зарастает", "клеток в шахте под постом / клеток геля за смену", "2–12 ч", f"{mine_h:.1f} ч",
               2.0 <= mine_h <= 12.0, "быстрее — шахта соседа становится общим складом; медленнее — гель ничего не меняет")
    # 7.23 Взрывы (ADR-035, docs/adr/0035-blast.md): динамит и атомная бомба. Просьба детей — «очень
    # дорогой динамит и крайне дорогая бомба», рамка владельца — без халявы: цена выше любой выгоды
    # от находок. Верхняя оценка выгоды — как если бы весь круг был из самой дорогой породы,
    # которую берёт взрыв (то, что мир кладёт сам: блок, поставленный игроком, возвращает не
    # больше, чем в него вложено), а весь оплавленный край — из находок.
    bl = e.get("blast")
    if bl:
        dyn_k, bomb_k = bl["dynamite"], bl["bomb"]
        dyn_ratio, bomb_ratio, dig_ratio = {}, {}, {}
        # Вторая выгода бомбы — вырытый объём: пролом лапами пришлось бы копать. Верхняя оценка —
        # весь пролом в камне (самая крепкая порода, которую волна отрывает) и без кирки. Чаша
        # воронки берёт пустоту из того же предела (Blast._void_spent), так что предел — вся пустота.
        torn = max(bl.get("bomb_rockfall", 0), bl.get("bomb_wide_rockfall", 0))
        dig_breach = torn * dig(d["tiles"]["STONE"]["hard"])
        for b in d["biomes"]:
            raw_b = raw_values(d, b)
            dyn_price, bomb_price = vals[b].get(dyn_k), vals[b].get(bomb_k)
            if not dyn_price or not bomb_price:
                continue
            # Самая дорогая порода края, которую берёт взрыв: цена её предмета как сырья.
            rock = max((raw_b[d["tiles"][t]["drop"]] for t in bl["soft_tiles"] if d["tiles"][t]["drop"] in raw_b), default=0.0)
            dyn_ratio[b] = bl["dynamite_drops"] * rock / dyn_price
            # Находки бомбы: жилы кристалла и обсидиан — сколько положено, остальной край — стекло,
            # но не больше общего предела стекла: Blast.aftermath держит его при любом размере взрыва
            # (у сетевого круга кольцо шире предела). Атомное стекло — трофей без цены.
            crystal = vals[b].get(d["tiles"]["CRYSTAL_ORE"]["drop"], dig(d["tiles"]["CRYSTAL_ORE"]["hard"]))
            obsidian = vals[b].get(d["tiles"]["OBSIDIAN"]["drop"], dig(d["tiles"]["OBSIDIAN"]["hard"]))
            glass = vals[b].get(d["tiles"]["GLASS"]["drop"], 0.0)
            rest = bl["bomb_ring"] - bl["trophies"] - bl["crystals"] - bl["obsidian"]
            max_glass = min(max(0, rest), bl["bomb_wide_glass"])
            finds = bl["crystals"] * crystal + bl["obsidian"] * obsidian + max_glass * glass
            bomb_ratio[b] = finds / bomb_price
            dig_ratio[b] = (dig_breach + finds) / bomb_price
        dyn_home, bomb_home = base.get(dyn_k), base.get(bomb_k)
        if dyn_home and bomb_home and dyn_ratio:
            # Самая дорогая из остальных вещей: всё, у чего есть цена, кроме самих зарядов.
            others = {k: v for k, v in base.items() if k not in (dyn_k, bomb_k) and not items.get(k, {}).get("legacy")}
            top = max(others, key=others.get)
            w(f"\nВзрывы: {name(dyn_k)} — {fmt(dyn_home)} работы, круг {bl['dynamite_cells']} клеток, предмет падает с каждой "
              f"{bl['drop_every']}-й выбитой клетки — не больше {bl['dynamite_drops']}. {name(bomb_k)} — {fmt(bomb_home)}, пролом и завалы без выпадения предметов: "
              f"область {bl['bomb_cells']} клеток в сети, до {bl['bomb_wide_cells']} клеток (ширина {bl['bomb_wide_width']}) в своём мире. "
              f"Край: до {bl['trophies']} клеток «{name(bl['trophy'])}» (трофей, цены нет), до {bl['crystals']} жил кристалла, "
              f"до {bl['obsidian']} клеток обсидиана и до {bl['bomb_wide_glass']} клеток стекла из песка. Лава остаётся в лунках, это не добыча. "
              f"Динамит берёт блоки мягче {bl['hard_max']:g}; постройки и жители целы."
              + (f" Пролом бомбы вместе с чашей воронки — до {bl['bomb_rockfall']} блоков пустоты в сети и до {bl['bomb_wide_rockfall']} в своём мире "
                 f"(чаше — не больше двух третей, остальной вынутый грунт ложится на вал); "
                 f"в тесноте из {bl['bomb_press']} блоков один ложится на дно. Вырыть такую пустоту лапами в камне — {fmt(dig_breach)}."
                 if torn else "") + "\n")
            w("| Метрика | Формула | Цель | Факт | |")
            w("|---|---|---|---|---|")
            lo, hi = min(dyn_ratio, key=dyn_ratio.get), max(dyn_ratio, key=dyn_ratio.get)
            metric("Динамит без халявы", "предметов со взрыва × самая дорогая порода края / цена динамита, по краям", "≤ 80 %",
                   f"{dyn_ratio[lo] * 100:.0f}–{dyn_ratio[hi] * 100:.0f} % ({BIOME_RU[lo]} — {BIOME_RU[hi]})", dyn_ratio[hi] <= 0.80,
                   "больше — взрывать жилу выгоднее, чем копать её лапами")
            lo, hi = min(bomb_ratio, key=bomb_ratio.get), max(bomb_ratio, key=bomb_ratio.get)
            metric("Атомная бомба без халявы", "находки оплавленного края (кристаллы, обсидиан, остальное — стекло) / цена бомбы, по краям", "≤ 50 %",
                   f"{bomb_ratio[lo] * 100:.0f}–{bomb_ratio[hi] * 100:.0f} % ({BIOME_RU[lo]} — {BIOME_RU[hi]})", bomb_ratio[hi] <= 0.50,
                   "больше — бомба становится фабрикой кристаллов и стекла")
            if torn:
                lo, hi = min(dig_ratio, key=dig_ratio.get), max(dig_ratio, key=dig_ratio.get)
                metric("Бомба не экскаватор", "копка самой большой пустоты (пролом и чаша) лапами в камне + находки / цена бомбы, по краям", "≤ 80 %",
                       f"{dig_ratio[lo] * 100:.0f}–{dig_ratio[hi] * 100:.0f} % ({BIOME_RU[lo]} — {BIOME_RU[hi]})", dig_ratio[hi] <= 0.80,
                       "больше — бомбой дешевле копать, чем лапами: растить пролом можно только вместе с ценой")
            metric("Бомба — самая дорогая вещь", "цена бомбы / самая дорогая из остальных вещей", "≥ 1",
                   f"×{bomb_home / others[top]:.2f} ({name(top)})", bomb_home >= others[top],
                   "меньше — «крайне дорогая» бомба дешевле чего-то обычного")
            if max_flight_cost > 0:
                metric("Бомба дороже перелёта", "цена бомбы в Мурграде / самый дорогой полный груз котолёта", "≥ 1,25",
                       f"×{bomb_home / max_flight_cost:.2f} ({fmt(bomb_home)} против {fmt(max_flight_cost)})",
                       bomb_home >= 1.25 * max_flight_cost,
                       "меньше — одноразовый атомный заряд слишком доступен рядом с открытием нового края")
            metric("Заряды — цель на дни копки", "цена динамита и цена бомбы / день копки", "0,4–1,5 и 2–6 дней",
                   f"{dyn_home / day_dig:.1f} и {bomb_home / day_dig:.1f} дня", 0.4 <= dyn_home / day_dig <= 1.5 and 2.0 <= bomb_home / day_dig <= 6.0,
                   "дешевле — взрывы на каждом шагу; дороже — до бомбы никто не дойдёт")
    w("")
    w("## 8. Критические проблемы\n")
    if not crit and not issues:
        w("Нет: все метрики в цели.\n")
    for s in crit + issues:
        w(f"- {s}")
    w("")
    print("\n".join(out))
    print("\nISSUES=" + json.dumps(crit + issues, ensure_ascii=False), file=sys.stderr)
    if "--check" in sys.argv and (crit or issues):
        sys.exit(1)


if __name__ == "__main__":
    main()
