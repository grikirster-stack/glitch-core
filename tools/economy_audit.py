#!/usr/bin/env python3
"""Ревизия экономики ГЛИТЧ-КОРЕ (docs/economy.md).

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
DAY_DIG = 148.8       # секунд чистой копки в световом дне (balance_hand)
SPECIAL = {"ELYTRA": 600.0, "LOOT_BAG": 0.0}   # чёрный ящик вскрывается сам — не предмет обмена
# Редкие награды-вехи: дороже задания нарочно (элитры — за последнее задание разведчика).
RARE_REWARD = {"ELYTRA"}
ORE_TILE = {"COAL": "COAL_ORE", "COPPER_ORE": "COPPER_ORE", "IRON_ORE": "IRON_ORE", "CRYSTAL": "CRYSTAL_ORE",
            "SCRAP": "SCRAP_ORE", "SAND": "SAND", "LAMP": "LIGHT_CRYSTAL", "ICE": "ICE"}
PLANT_RU = {"sakura": "сакура", "apple": "яблоня", "bush": "куст", "palm": "пальма", "spruce": "ёлочка", "mushroom": "гигантский гриб"}
BIOME_RU = {"meadow": "Мурград", "snow": "Снег", "mushroom": "Грибной лес", "city": "Город", "mountains": "Горы", "hell": "Адский край"}


def dig(hard):
    return DIG_K * hard + 0.3


def raw_values(d, biome):
    """Цена сырья в биоме (с/ед); None — в этом биоме не добыть."""
    t = d["tiles"]
    bio = d["biomes"][biome]
    near = bio["near20"]
    v = {}
    for item, tile in ORE_TILE.items():
        cnt = bio["counts"].get(tile, 0)
        if cnt < 50 or near.get(tile, -1) < 0:   # редкое (светокристаллы на траве) — не источник
            continue
        depth = max(0, near[tile])
        shaft = CAVE_SHARE * DIG_K * (2 * 0.5 + max(0, depth - 4) * 1.4)
        v[item] = round(dig(t[tile]["hard"]) + shaft / TRIP, 2)
    v["STONE"] = round(dig(1.4), 2)
    v["CLAY"] = round(dig(0.5), 2)
    if "SAND" in v:
        v["SAND"] = round(v["SAND"] + 0.4, 2)    # песок — на берегах, к ним идти
    # Растения этого биома.
    plants = bio["plants"]
    for kind, n in plants.items():
        p = d["plants"].get(kind)
        if not p or n <= 0:
            continue
        per_shake = 3 if kind == "bush" else 2
        v[p["item"]] = min(v.get(p["item"], 1e9), round(4.0 / per_shake + 1.0, 2))   # подойти и потрясти
        if p["logs"] > 0:
            v[p["log_item"]] = min(v.get(p["log_item"], 1e9), round((p["chop"] * DIG_K + 4.0) / p["logs"], 2))
            for ex_item, ex_n in p.get("extra", []):
                v[ex_item] = min(v.get(ex_item, 1e9), round((p["chop"] * DIG_K + 4.0) / ex_n, 2))
        seeds = 1.0 + p["seed2"]
        v[p["seed"]] = min(v.get(p["seed"], 1e9), round((p["chop"] * DIG_K + 4.0) / seeds, 2))
    if "TREE" in bio["counts"]:
        v["LOG"] = min(v.get("LOG", 1e9), round(dig(1.0) + 1.0, 2))   # стебли свечников
    v["SPORE_FIBER"] = 2.5       # грядка: 12 с на волокно под белым лучом, игроку — сбор и уход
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


def main():
    d = json.load(open(sys.argv[1], encoding="utf-8"))
    items = d["items"]
    name = lambda k: items.get(k, {}).get("name", k)
    out = []
    w = out.append
    w("# Экономика: ревизия блоков, ресурсов, юнитов и технологий\n")
    w("Сгенерировано `tools/economy_audit.py` по выгрузке `--economy-dump` (сид 31337). Цена — секунды работы: копка (секундомер бота), спуск к жиле, сбор и рубка, крафт — сумма входов.\n")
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
    w(f"День — {DAY_DIG:.0f} с чистой копки. Груз собирают в биоме, откуда летят.\n")
    w("| Куда | Откуда | Цена груза | Дней | Чего там не добыть |")
    w("|---|---|---|---|---|")
    order = d["order"]
    prev_cost = 0
    for i, b in enumerate(order[1:], start=1):
        frm = order[i - 1]
        if b not in d["cargo"]:
            continue
        vv = vals.get(frm, base)
        miss = [name(k) for k in d["cargo"][b] if k not in vv]
        cost = sum(vv.get(k, base.get(k, 0)) * n for k, n in d["cargo"][b].items())
        w(f"| {BIOME_RU[b]} | {BIOME_RU[frm]} | {fmt(cost)} | {cost / DAY_DIG:.1f} | {', '.join(miss) if miss else '—'} |")
        if miss and frm in d["biomes"]:
            issues.append(f"груз в «{BIOME_RU[b]}» из «{BIOME_RU[frm]}»: не добыть {', '.join(miss)}")
        if cost < prev_cost * 0.95:
            issues.append(f"груз в «{BIOME_RU[b]}» ({fmt(cost)}) дешевле прошлого ({fmt(prev_cost)}) — цепочка должна дорожать")
        prev_cost = cost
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
    w("Рассветные рыбки — каждому живому; за задание — принёсшему, товарищам на связи — по 2 (деревня общая); за тень — тому, кто рассеял, по силе тени.\n")
    skills = e.get("skills", {})
    if skills:
        sk_total = sum(sum(v) for v in skills.values())
        first = [v[0] for v in skills.values()]
        day_min = e["day_length"] / 60.0
        w("### Навыки котика\n")
        w(f"Вторая копилка рыбок — навыки у жителей Мурграда (пауза → «Навыки котика», клавиша K): "
          f"{len(skills)} навыков по 3 уровня, всего {sk_total} рыбок. Первый уровень любого — "
          f"{min(first)}–{max(first)} рыбок (≈ 1 смена), так что учиться есть чему с первого дня.\n")
        w("| Навык | Уровни, рыбок | Всего | Смен (1 игрок) |")
        w("|---|---|---|---|")
        for sk_name, prices in skills.items():
            w(f"| {sk_name} | {' / '.join(str(p) for p in prices)} | {sum(prices)} | {sum(prices) / income_1:.1f} |")
        both = shop_total + sk_total
        w("")
        w(f"Лавка и все навыки — {both} рыбок ≈ {both / income_1:.0f} смен ≈ {both / income_1 * day_min / 60.0:.1f} ч игры "
          f"(смена {day_min:.0f} мин). Навыки — проценты, а не новые умения: без них игра проходится, "
          f"с ними — быстрее и бодрее. Рыбки и навыки — в профиле игрока, по сети хосту уходят уровни.\n")
    # --- 5. Юниты
    m = d["mobs"]
    w("## 5. Юниты: сила и награда\n")
    w(f"Герой: {m['hero']['hp']:.0f} здоровья, взмах {m['hero']['swing']:.0f}.\n")
    w("| Кто | Здоровье | Ударов | Урон | Ударов до гибели героя | Награда |")
    w("|---|---|---|---|---|---|")
    sw = m["hero"]["swing"]
    for k, p in m["phantoms"].items():
        drop = {"shade": f", {m['drops']['shade_coal']} угля", "swarm": f", {m['drops']['swarm_copper']} медной руды",
                "burrower": f", {m['drops'].get('burrower_iron', 0)} железной руды", "doppel": ", чёрный ящик"}.get(k, "")
        w(f"| тень «{k}» (с ночи {p['from_night']}) | {p['hp']:.0f} | {math.ceil(p['hp'] / sw)} | {p['dmg']:.0f} | {math.ceil(100 / p['dmg'])} | {p.get('fish', 1)} рыб.{drop} |")
    w(f"| котик-ниндзя | {m['ninja']['hp']:.0f} | {math.ceil(m['ninja']['hp'] / sw)} | {m['ninja']['dmg']:.0f} | {math.ceil(100 / m['ninja']['dmg'])} | {m['ninja']['fish']} рыбки |")
    w(f"| Большой червь | {m['worm']['hp']:.0f} | {math.ceil(m['worm']['hp'] / sw)} | {m['worm']['dmg']:.0f} | {math.ceil(100 / m['worm']['dmg'])} | {m['worm']['fish']} рыбки |")
    w(f"| ночная птица | {m['bird']['hp']:.0f} | {math.ceil(m['bird']['hp'] / sw)} | — | — | {m['bird']['fish']} рыбки, элитры {m['bird']['elytra'] * 100:.0f}% |")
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
    used = {k for _, k in refs}
    noways = [name(k) for k, v in items.items() if not v.get("legacy") and k not in used and not v.get("place") and not v.get("food")
              and not k.startswith("SEED") and k not in ("SPORE", "LOOT_BAG", "ELYTRA", "LENS")]
    w("Предметы, которые никуда не идут (не ставятся, не едятся, не в рецептах и заданиях): " + (", ".join(noways) if noways else "нет") + ".\n")
    tiles_unused = [v["name"] for k, v in d["tiles"].items() if k in ("COPPER_BLOCK", "IRON_BLOCK", "CRYSTAL_BLOCK", "AIRLOCK", "AIRLOCK_OPEN")]
    w("Блоки только из старых сохранений (не генерируются, не ставятся): " + ", ".join(tiles_unused) + ".\n")
    w("## 7. Найдено\n")
    for s in issues:
        w(f"- {s}")
    print("\n".join(out))
    print("\nISSUES=" + json.dumps(issues, ensure_ascii=False), file=sys.stderr)


if __name__ == "__main__":
    main()
