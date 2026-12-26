class_name PackReport
extends RefCounted
## Проверка и справка своего мира сервера (docs/world-packs.md) — инструменты для
## автора и для ЛЛМ (tools/worldsmith):
##   --pack-reference                 справка: ключи предметов и блоков, жители, пределы;
##   --pack-check=файл [--pack-preview=картинка.png] [--seed=N]
##                                    строит мир по файлу и печатает строку PACK_REPORT {json}:
##                                    ошибки, предупреждения, сводка мира; картинка — карта мира.


## Имена готовых схем ателье — для keeper.patches.
static func _guide_names() -> String:
	var names: PackedStringArray = PackedStringArray()
	for i in Atelier.guide_count():
		names.append(Atelier.guide_name(i))
	return ", ".join(names)


## Справка для ЛЛМ и автора: всё, на что можно сослаться в файле мира.
static func reference_data() -> Dictionary:
	var items: Array = []
	for id in DB.item_defs.keys():
		var i: int = int(id)
		if i == IDs.I.NONE or DB.item_legacy(i) or (i >= IDs.I.CUSTOM_0 and i <= IDs.I.CUSTOM_7):
			continue
		var pl: String = DB.item_place(i)
		items.append({"key": IDs.I.keys()[i], "name": DB.item_name(i), "stack": DB.item_max_stack(i),
				"kind": "блок" if pl.begins_with("tile:") else ("машина" if pl.begins_with("machine:") else
				("еда" if DB.item_food(i) > 0.0 else "предмет"))})
	var tiles: Array = []
	for t in range(1, IDs.TILE_COUNT):
		if WorldPack.tile_id(IDs.T.keys()[t]) < 0:
			continue
		var d: Dictionary = DB.tile_def(t)
		tiles.append({"key": IDs.T.keys()[t], "name": String(d.get("name", "")), "solid": bool(d.get("solid", false)),
				"light": float(d.get("light", 0.0))})
	var npcs: Array = []
	for i2 in Village.NPCS.size():
		var n: Dictionary = Village.NPCS[i2]
		var q: Array = []
		for e in n["quests"]:
			q.append([IDs.I.keys()[int(e[0])], int(e[1])])
		var rw: Array = []
		for e2 in n["rewards"]:
			rw.append([IDs.I.keys()[int(e2[0])], int(e2[1])])
		npcs.append({"i": i2, "name": n["name"], "role": n["role"], "hello": n["hello"], "quests": q,
				"rewards": rw, "look": n["look"]})
	var coats: Array = []
	for c in Avatar.CAT_COATS:
		coats.append(String(c["name"]))
	return {
		"format": WorldPack.FORMAT,
		"world": {"biome": WorldPack.BIOMES_OK, "height": "24..90 (44; море на 52 — ниже 50 будет больше воды и островов)",
				"hills": "0..3 (1)", "caves": "0..2 (1)", "tunnels": "0..8 (4)", "lava": "0..2 (1)",
				"trees": "0..3 (1, свечники луга)", "lakes": "0..3 (1)",
				"ores": "coal, copper, iron, crystal, scrap: 0..3 (1)", "plants.kinds": WorldPack.PLANT_KINDS,
				"plants.density": "0..3 (1)", "weather": WorldPack.WEATHER_OK,
				"sky": "{day:[верх,горизонт], dusk:[…], night:[…], far:[дальний,ближний]} — цвета #RRGGBB",
				"seed": "0…2147483647 — сид генератора: подберите под свои постройки (--pack-check --seed=N покажет, не «сдвинута» ли постройка деревней); нет ключа — случайный; флаг --seed= главнее"},
		"rules": {"day_length": "0.25..4 (1 = 240 с)", "night_danger": "0..3 (1)", "phantoms": "true/false",
				"mobs": WorldPack.MOBS, "fall_damage": "0..3 (1)", "gravity": "0.3..2 (1)", "jump": "0.5..2 (1)",
				"regrow": "0.25..4 (1)", "fatigue": "0..3 (1; 0 — без усталости и сна)",
				"gifts": "true/false (true; false — подарков рассвета нет)", "starter_kit": "[[\"ПРЕДМЕТ\", n], …] — вместо обычного",
				"starter_extra": "[[\"ПРЕДМЕТ\", n], …] — в добавку"},
		"blocks": {"max": DB.CUSTOM_SLOTS, "patterns": DB.CUSTOM_PATTERNS, "gen.where": WorldPack.WHERE_OK,
				"fields": "key, name, colors[1..3], pattern, hard 0.2..6, light 0..1, solid, bouncy, slippery, gen{where, chance 0..0.3}",
				"ref": "в рецептах, наборах и постройках — \"custom:<key>\""},
		"structures": {"max": WorldPack.MAX_STRUCTURES, "size": "до %d×%d" % [WorldPack.MAX_STRUCT_W, WorldPack.MAX_STRUCT_H],
				"place": ["ground", "sky", "underground"], "x": "-300..300 от лагеря (|x| < 20 + ширина/2 — нельзя)",
				"ball": "\"BALL\" или \"BASKETBALL\" — мяч площадки: раз в смену, когда рядом игрок, а мяча нет, сосед выкатывает его из своего сундука (мячи — в keeper.stock)",
				"ground": "высота земли под постройкой (клетка травы, 1..160) — для мира из прежней записи, где земля не та, что у генератора; нет ключа — берётся земля генератора",
				"legend": "символ → блок | \"chest\" | \"keep\" | машина {\"item\": КЛЮЧ, \"dir\": 0..7, \"state\": {…}}; пробел — не трогать, точка — воздух",
				# Машины в рисунке: логика на лучах и заводной котик (docs/logic.md, docs/clockwork.md).
				"machines": {"items": WorldPack.machine_keys(), "max": WorldPack.MAX_STRUCT_MACHINES,
						"dir": "поворот: огонёк — куда светит (0 вправо, 1 вниз, 2 влево, 3 вверх); мигалка, задержка — номер такта; пианино — нота 0..7; пульт — 0: котик справа и смотрит вправо, 1: слева; ворота и кольцо — 0: открыты вправо, 1: влево",
						"state": "настройки машины: огонёк — color 1, 2 или 4 (красный, зелёный, синий); пульт — tape: \"шаг шаг кругом жди\" (до %d клеток: %s; блок кончается словом «конец»: \"повтори 3 шаг конец\", \"пока шаг конец\", \"если кругом иначе шаг конец\"; N — от %d до %d), slow: true/false, want: \"COAL\" — образец груза: «возьми» берёт только такие вещи; экран — dots: [восемь чисел 0..255, строки точек сверху вниз], color 1..7: рисуй поверх, сосед рисунок не возвращает" % [Balance.CLOCKWORK_TAPE,
								ClockworkConsole.words_text(), ClockworkConsole.REP_MIN, ClockworkConsole.REP_MAX],
						"floor": "под заводным котиком нужен твёрдый блок: под машинами рисуйте ряд пола",
						"tape": "лента пульта должна кончаться там, где началась, — у пульта и лицом в ту же сторону: иначе хозяин мира будет возвращать котика"}},
		# Перфокарты хозяина мира (docs/clockwork.md): первые в «Картах этого мира» у пульта.
		"cards": {"max": ClockworkCards.PACK_MAX,
				"fields": "name — название, до %d знаков (его видят дети); tape — лента словами, как у пульта: \"повтори 6 если вверх иначе шаг конец конец\"" % ClockworkCards.NAME_MAX,
				"by": "автор карты — сосед мира (keeper.name), а нет соседа — author файла"},
		# Хранитель мира (docs/adr/0009-living-universe.md): котик, который держит постройки
		# файла и названные области в порядке.
		"keeper": {"name": "имя хранителя, до 24 знаков (обязательно)",
				"look": "[окрас 0..15, голова 4..7, одёжка 0..4, за спиной 0..3] — как у жителей",
				"x": "-300..300 от лагеря — где его пост и сундук (нет — у первой его постройки)",
				"at": "[x, y] — точная клетка поста: для мира, который живёт в сохранении",
				"keeps": "имена построек structures, которые он держит (пусто — все)",
				"library": "имена построек structures «на вырост»: в мире сначала пустая площадка, он соберёт их сам по блоку, одну за другой",
				"library_days": "1..30 (3) — через сколько смен после прошлой постройки он берётся за следующую",
				"areas": "до %d областей {name, rect: [x, y, ширина, высота]} в клетках мира, вместе не больше %d клеток: держит такими, какими застал" % [
						WorldPack.KEEPER_AREAS, WorldPack.KEEPER_AREA_CELLS],
				"pace": "0.25..4 (1) — блоков в секунду", "carry": "1..24 (8) — блоков за ходку",
				"stock": "[[\"ПРЕДМЕТ\", n], …] — стартовый запас его сундука, до 22 строк. Выдаётся один раз: бесплатного подвоза нет, дальше блоки он добывает сам — камень и глину копает в шахте под постом, за брёвнами рубит деревья; чего так не добыть (резина, стекло, машины), ждёт от игроков",
				"kit": "0..99 (0) — номер запаса: вырос — сундук в мире, который уже живёт, получает stock ещё раз; что не влезло — сосед держит у себя и докладывает",
				"phrases": "{случай: [до %d фраз]}; случаи: %s; %s во фразе — имя того, к кому он обращается, %s — что он строит (случай new); в игре он говорит эти фразы облачком и изредка строкой чата и хранителем себя не называет" % [
						WorldPack.KEEPER_PHRASES, ", ".join(PackedStringArray(WorldPack.KEEPER_CASES)), WorldPack.KEEPER_NICK, WorldPack.KEEPER_THING],
				"patches": "нашивки на грудке, которые он вышивает одну за другой, до %d: имя схемы ателье (%s) или свой рисунок — %d рядов по %d знаков, точка — пусто, цвет — цифра палитры 1…f; нет ключа — все схемы ателье по очереди, [] — без нашивки" % [
						WorldPack.KEEPER_PATCHES, _guide_names(), Atelier.H, Atelier.W],
				# Голова (ADR-009, этап К3г): что он строит сам. Работает на сервере в созвездии
				# (--links), когда там стоит служба головы; без неё эти ключи ничего не меняют.
				"prompt": "его характер и что он любит строить, до %d знаков: читает только служба головы на сервере, в игре этого текста нет" % WorldPack.KEEPER_PROMPT,
				"sites": "площадки для его собственных построек: до %d колонок от лагеря (-300..300) — середины площадок. Площадка — его клетки: чужое на ней он убирает в сундук" % WorldPack.KEEPER_SITES,
				"auto_sites": "вместо sites — сколько свободных мест у поста сосед выберет сам (1..%d). Без обоих ключей своего не строит" % WorldPack.KEEPER_SITES,
				"site": "[ширина %d..%d, высота %d..%d] площадки (%d×%d)" % [KeeperHead.SITE_MIN.x, KeeperHead.SITE_MAX.x,
						KeeperHead.SITE_MIN.y, KeeperHead.SITE_MAX.y, KeeperHead.SITE_DEF.x, KeeperHead.SITE_DEF.y],
				"palette": "блоки, из которых он строит своё, до %d ключей; нет ключа — блоки его построек structures" % WorldPack.KEEPER_PALETTE,
				"rest": "2..240 (10) — минут отдыха между своими постройками",
				# Порт котолётов (ADR-009 § 8): площадка с готовым котолётом, доской склада и
				# сундуком для билета. Летает он, когда сервер стоит в созвездии (--links).
				"port": {"x": "-300..300 от лагеря — где площадка (нет — правее поста хранителя)",
						"at": "[x, y] — точная клетка котолёта: для мира, который живёт в сохранении",
						"board": "[x, y] — точная клетка доски склада (сундук встанет справа); нет — рядом с котолётом",
						"ticket": "[[\"ПРЕДМЕТ\", n], …] — билет рейса, до %d строк; нет ключа — четверть обычного груза, [] — рейсы даром" % WorldPack.PORT_TICKET_LINES}},
		"npcs": npcs, "avatar": {"coat 0..15": coats, "head 4..7": ["ушки", "усики", "кисточки", "вислоушки"],
				"acc 0..4": Avatar.CAT_ACC_NAMES, "pack 0..3": Avatar.CAT_PACK_NAMES},
		"lore": {"intro": "до %d строк" % WorldPack.MAX_INTRO, "chapters": "до 9 глав {title, text} — журнал терминалов (2 у лагеря, 7 в руинах)"},
		"items": items, "tiles": tiles,
	}


## Сводка построенного мира и картинка-карта. Печатает PACK_REPORT {json}.
static func run(args: PackedStringArray) -> void:
	var out_png: String = ""
	var path: String = ""
	for a in args:
		if a.begins_with("--pack-preview="):
			out_png = a.substr(15)
		elif a.begins_with("--pack-check="):
			path = a.substr(13)
	var r: Dictionary = WorldPack.parse(WorldPack.text)
	var rep: Dictionary = {"ok": true, "errors": [], "warnings": r["warnings"], "title": WorldPack.title(),
			"file": path, "seed": World.world_seed, "biome": World.biome}
	rep["world"] = stats()
	if out_png != "":
		var img: Image = preview()
		var err: int = img.save_png(out_png if out_png.contains("://") or out_png.is_absolute_path() else
				ProjectSettings.globalize_path("res://").path_join(out_png))
		rep["preview"] = out_png if err == OK else "не записана: %s" % error_string(err)
	print("PACK_REPORT " + JSON.stringify(rep))


## Сводка мира: рельеф, вода, пещеры, руды, свои блоки, растения, жители, постройки.
static func stats() -> Dictionary:
	var counts: Dictionary = {}
	var under_air: int = 0
	var under_all: int = 0
	for x in World.W:
		var top: int = World.surface[x]
		for y in World.H:
			var t: int = World.get_tile(x, y)
			counts[t] = int(counts.get(t, 0)) + 1
			if y > top + 3 and y < World.H - 3:
				under_all += 1
				if t == IDs.T.AIR:
					under_air += 1
	var smin: int = World.H
	var smax: int = 0
	var ssum: int = 0
	var wet: int = 0
	for x2 in World.W:
		var s: int = World.surface[x2]
		smin = mini(smin, s)
		smax = maxi(smax, s)
		ssum += s
		if World.get_tile(x2, s - 1) == IDs.T.WATER or World.get_tile(x2, s) == IDs.T.WATER:
			wet += 1
	var ores: Dictionary = {}
	for k in ["COAL_ORE", "COPPER_ORE", "IRON_ORE", "CRYSTAL_ORE", "SCRAP_ORE", "SULFUR_ORE", "LAVA", "WATER",
			"LIGHT_CRYSTAL"]:
		ores[k] = int(counts.get(IDs.T.id_of(k), 0))
	var custom: Dictionary = {}
	if WorldPack.active():
		for k2 in (WorldPack.data["blocks"] as Array).size():
			custom[String(WorldPack.data["blocks"][k2]["key"])] = int(counts.get(IDs.T.CUSTOM_0 + k2, 0))
	var plants: Dictionary = {}
	for p in World.plants:
		plants[String(p.kind)] = int(plants.get(String(p.kind), 0)) + 1
	var npcs: Array = []
	for i in Village.count():
		npcs.append("%s (%s)" % [Village.npc_name(i), String(Village.npc(i).get("role", ""))])
	var st: Array = []
	for s2 in World.pack_structures:
		st.append({"name": s2["name"], "ok": s2["ok"], "why": s2["why"],
				"rect": [s2["rect"].position.x - World.W / 2, s2["rect"].position.y, s2["rect"].size.x, s2["rect"].size.y]})
	return {"surface": {"min": smin, "avg": ssum / World.W, "max": smax, "sea_level": World.SEA_LEVEL,
					"water_columns_pct": int(100.0 * float(wet) / float(World.W))},
			"caves_pct": int(100.0 * float(under_air) / maxf(1.0, float(under_all))),
			"tiles": ores, "custom_blocks": custom, "plants": plants, "lakes": World.lakes.size(),
			"village": World.village_cell.x >= 0, "villagers": npcs, "structures": st,
			"keeper": keeper_stats(),
			"keepout": _keepout_rel(),
			"chapters": WorldPack.data["lore"]["chapters"].size() if WorldPack.active() else 0}


## Хранитель мира в сводке: кто, где встал его пост, сколько клеток держит и хватит ли
## запаса сундука на одну полную починку его построек. {} — хранителя нет.
static func keeper_stats() -> Dictionary:
	var k: Dictionary = WorldPack.keeper()
	if k.is_empty():
		return {}
	var post: KeeperPost = World.keeper_post()
	if post == null:
		return {"name": k["name"], "placed": false, "why": "посту и сундуку не нашлось двух свободных клеток на ровном месте"}
	var bp: Dictionary = post.blueprint()
	# Библиотека «на вырост»: её постройки в эталон войдут позже, но запас нужен и на них.
	var library: Array = []
	var later: Dictionary = {}
	for nm in k.get("library", []):
		var cells: Dictionary = KeeperRules.structure_cells(String(nm))
		var lib_machines: int = 0
		for c0 in cells:
			later[c0] = cells[c0]
			if cells[c0] is Dictionary:
				lib_machines += 1
		library.append({"name": String(nm), "placed": not cells.is_empty(), "cells": cells.size(), "machines": lib_machines})
	# Сколько каких блоков и машин в эталоне и сколько из них лежит в сундуке.
	var need: Dictionary = {}
	var machines: int = 0
	var embers: int = 0
	for part in [bp, later]:
		for c in part:
			var item: int = IDs.I.NONE
			if part[c] is Dictionary:
				item = int((part[c] as Dictionary)["item"])
				if part == bp:
					machines += 1
				if String((part[c] as Dictionary)["kind"]) == "Ember":
					embers += 1
			else:
				item = KeeperRules.cost_item(int(part[c]))
			if item != IDs.I.NONE:
				need[item] = int(need.get(item, 0)) + 1
	if embers > 0:
		need[IDs.I.COAL] = int(need.get(IDs.I.COAL, 0)) + embers   # огонькам ночью нужен уголь
	var have: Dictionary = KeeperPost.stock_of(post.chest())
	var short: Array = []
	var gathers: Array = []
	for item in need:
		if int(have.get(item, 0)) > 0:
			continue
		# Нет в сундуке: добудет сам (шахта под постом или дерево рядом) или взять негде.
		if KeeperRules.mine_cell(post.cell, int(item), bp).x >= 0 or KeeperRules.tree_for(post.cell, int(item)) >= 0:
			gathers.append(IDs.I.keys()[int(item)])
		else:
			short.append(IDs.I.keys()[int(item)])
	# Что он может накопать сам: все его шахты, с потолками и запретами (KeeperRules.mine_stock).
	var rock: Dictionary = {}
	var dug: Dictionary = KeeperRules.mine_stock(post.cell, bp)
	for item in dug:
		rock[IDs.I.keys()[int(item)]] = int(dug[item])
	var out: Dictionary = {"name": k["name"], "placed": true, "post": [post.cell.x - World.W / 2, post.cell.y],
			"cells": bp.size(), "blocks": need.size(), "mine": rock,
			# Блоки эталона, которых в сундуке нет: not_in_stock — и добыть негде (починит, только
			# если принесут); gathers — добудет сам, как игрок.
			"not_in_stock": short, "gathers": gathers,
			# Сколько нашивок он вышьет одну за другой (0 — без нашивки).
			"patches": KeeperRules.patches(k).size(),
			# Машин в его постройках (огоньки, плитки, пульты заводных котиков…).
			"machines": machines}
	if not library.is_empty():
		# Что он построит сам и как часто берётся за новое (в сменах).
		out["library"] = library
		out["library_days"] = int(k.get("library_days", 3))
	if not WorldPack.port().is_empty():
		out["port"] = port_stats()
	var head: Dictionary = head_stats(k, post.cell)
	if not head.is_empty():
		out["head"] = head
	return out


## Голова в сводке ({} — площадок нет): где встанут площадки его собственных построек (ok —
## место нашлось, why — что мешает там, где названо: тогда площадка сдвинута или её нет),
## размер площадки, блоки, отдых и есть ли у него характер.
static func head_stats(k: Dictionary, post_cell: Vector2i) -> Dictionary:
	var sites: Array = k.get("sites", [])
	if KeeperHead.site_count(k) == 0:
		return {}
	var size: Vector2i = KeeperHead.site_size(k)
	var list: Array = []
	var taken: Array = []
	for i in KeeperHead.site_count(k):
		# Место — как его найдёт сосед: названное, а занято — рядом. why — что мешает на названном.
		var place: Dictionary = KeeperHead.site_place(k, i, post_cell, taken)
		var rect: Rect2i = place["rect"]
		var found: bool = rect.size.x > 0
		if found:
			taken.append(rect)
		else:
			rect = KeeperHead.site_rect(k, i)
		var x: int = int(sites[i]) if i < sites.size() else rect.get_center().x - World.W / 2
		list.append({"x": x, "ok": found, "why": String(place["why"]),
				"rect": [rect.position.x - World.W / 2, rect.position.y, rect.size.x, rect.size.y]})
	return {"sites": list, "site": [size.x, size.y], "palette": k.get("palette", []),
			"rest_min": float(k.get("rest", 10.0)), "prompt": String(k.get("prompt", "")) != ""}


## Порт котолётов для отчёта: где встал котолёт, есть ли доска, какой билет.
static func port_stats() -> Dictionary:
	if World.port_cell.x < 0:
		return {"placed": false, "why": "площадке не нашлось ровного сухого места — задайте keeper.port.at"}
	var ticket = WorldPack.port().get("ticket")
	var bill: Array = []
	if ticket is Array:
		for e in ticket:
			bill.append([IDs.I.keys()[int(e[0])], int(e[1])])
	return {"placed": true, "rocket": [World.port_cell.x - World.W / 2, World.port_cell.y],
			"board": World.port_board.x >= 0,
			# Билет: список из файла; "default" — четверть обычного груза для мира назначения.
			"ticket": bill if ticket is Array else "default"}


## Где постройки не встают (x от центра лагеря): лагерь и деревня этого сида.
static func _keepout_rel() -> Array:
	var out: Array = []
	for z in World._pack_keepout():
		out.append([int(z.x) - World.W / 2, int(z.y) - World.W / 2])
	return out


## Карта мира 640×180 клеток → картинка ×2: небо, порода цветами блоков, вода, лава,
## растения точками, дома деревни, постройки файла — рамкой, лагерь — белой меткой.
static func preview() -> Image:
	var k: int = 2
	var img: Image = Image.create_empty(World.W * k, World.H * k, false, Image.FORMAT_RGBA8)
	var sky: Dictionary = WorldPack.sky()
	var sky_top: Color = sky["day"][0] if not sky.is_empty() else Color("#D8B6A8")
	var sky_hor: Color = sky["day"][1] if not sky.is_empty() else Color("#F3E2C8")
	for x in World.W:
		var top: int = World.surface[x]
		for y in World.H:
			var t: int = World.get_tile(x, y)
			var c: Color
			if t == IDs.T.AIR:
				c = sky_top.lerp(sky_hor, clampf(float(y) / float(World.SEA_LEVEL), 0.0, 1.0)) if y < top \
						else Color("#2A2230")
			elif t == IDs.T.WATER:
				c = Color("#4A8FD0")
			elif t == IDs.T.LAVA:
				c = Color("#FF7A30")
			else:
				c = DB.tile_color(t)
			img.fill_rect(Rect2i(x * k, y * k, k, k), c)
	for p in World.plants:
		var cx: int = int(p.global_position.x / float(World.TILE))
		var cy: int = int(p.global_position.y / float(World.TILE))
		img.fill_rect(Rect2i(cx * k - 1, (cy - 4) * k, 3, 4 * k), Color("#3FA34A"))
	for h in World.village_houses:
		if is_instance_valid(h):
			var hx: int = int(h.floor_left.x / float(World.TILE))
			var hy: int = int(h.floor_left.y / float(World.TILE))
			img.fill_rect(Rect2i(hx * k, (hy - 5) * k, 6 * k, 5 * k), Color("#FFD866"))
	for s in World.pack_structures:
		var rc: Rect2i = s["rect"]
		var col: Color = Color("#FF3A6A") if bool(s["ok"]) else Color("#FF0000")
		_frame(img, Rect2i(rc.position * k - Vector2i(1, 1), rc.size * k + Vector2i(2, 2)), col)
	# Площадки для собственных построек соседа — голубой рамкой (красной — занять нельзя).
	var post: KeeperPost = World.keeper_post()
	if post != null:
		var taken: Array = []
		for i in KeeperHead.site_count(WorldPack.keeper()):
			var site: Rect2i = KeeperHead.site_place(WorldPack.keeper(), i, post.cell, taken)["rect"]
			var free: bool = site.size.x > 0
			if free:
				taken.append(site)
			else:
				site = KeeperHead.site_rect(WorldPack.keeper(), i)
			if site.size.x > 0:
				_frame(img, Rect2i(site.position * k - Vector2i(1, 1), site.size * k + Vector2i(2, 2)),
						Color("#3AC6FF") if free else Color("#FF0000"))
	var sp: Vector2i = World.world_to_cell(World.spawn_point)
	img.fill_rect(Rect2i(sp.x * k - 2, (sp.y - 3) * k, 5, 6), Color.WHITE)
	return img


static func _frame(img: Image, r: Rect2i, c: Color) -> void:
	var b: Rect2i = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	if b.size.x <= 0 or b.size.y <= 0:
		return
	img.fill_rect(Rect2i(b.position.x, b.position.y, b.size.x, 1), c)
	img.fill_rect(Rect2i(b.position.x, b.end.y - 1, b.size.x, 1), c)
	img.fill_rect(Rect2i(b.position.x, b.position.y, 1, b.size.y), c)
	img.fill_rect(Rect2i(b.end.x - 1, b.position.y, 1, b.size.y), c)
