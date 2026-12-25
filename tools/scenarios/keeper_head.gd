extends ScenarioBase
## Голова соседа, этап К3г (docs/adr/0009-living-universe.md, § 20): сосед сам придумывает
## постройки. Службу головы (tools/server/keeper_head.py) тут изображает сам сценарий: читает
## просьбу мира из папки обмена и кладёт туда ответ.
##  * устав: prompt, sites, site, palette и rest разобраны; палитры нет — блоки его построек;
##    кривые значения — ошибки и предупреждения словами; миры созвездия читаются без замечаний;
##  * рисунок из ответа проверяет мир (KeeperHead.check): размер площадки, блоки только из
##    списка, ничего не висит, нижняя строка стоит на земле, блоков не слишком мало;
##  * папки обмена нет — головы нет; в мире никого — он ничего не затевает;
##  * отдохнул — кладёт просьбу: характер, размер площадки, блоки с названиями, пример его
##    постройки, названия прежних; ника игрока в просьбе нет; пока ждёт — второй не кладёт;
##  * ответ с чужим номером не берёт; рисунок с ошибкой возвращает с текстом ошибки и просит
##    заново — дважды, потом отдыхает;
##  * годный рисунок собирает по блоку на своей площадке: говорит готовой фразой, названия
##    из ответа в игре нет; чужой блок на площадке уносит в сундук, вне площадки не трогает,
##    сломанное чинит;
##  * вторая постройка — на второй площадке; площадки кончились — перестраивает самую старую;
##  * сохранение помнит постройки, номер просьбы и то, что он ждёт ответа;
##  * из воздуха он не строит: в просьбе названо, сколько каких блоков у него есть, рисунок не
##    по запасу мир не берёт; блоки кончились посреди стройки — оставляет её как есть;
##  * журнал мира: попросил, не подошло, принял, построил;
##  * хроника мира (Chronicle): каждая своя постройка записана; с названием — только там, где в
##    чате игры разрешён свой текст, иначе — «придумано и построено своё» числом.

const FILE: String = "res://worlds/keeper_glade.json"
const SLOT: String = "keeper_head_test"
const DIR: String = "user://keeper_head_test"
const WORLD_ID: String = "glade"
const WAIT: float = 25.0
const BUILD_WAIT: float = 600.0
const SITE: Vector2i = Vector2i(12, 8)
const PALETTE: Array = ["RUBBER", "STONE", "GLASS", "LOG"]
const PROMPT: String = "Ты весёлый котик. Любишь батуты и башенки."
## Миры созвездия, у которых сосед строит своё: файл → сколько у него площадок.
const WORLDS: Dictionary = {"murgrad": 3, "rubber_forest": 2, "clockwork_yard": 1}
## Что «придумывает» сценарий вместо службы.
const TOWER: Dictionary = {"name": "Башенка", "note": "Сложил башенку — с неё видно поляну.",
		"rows": ["..G..", ".SGS.", ".S.S.", "SSSSS"], "legend": {"S": "STONE", "G": "GLASS"}}
const SWING: Dictionary = {"name": "Качели", "note": "Качели готовы.",
		"rows": ["L...L", "LRRRL"], "legend": {"L": "LOG", "R": "RUBBER"}}
const GATE: Dictionary = {"name": "Ворота", "note": "Поставил ворота.",
		"rows": ["LLLLLLL", "L.....L", "S.....S"], "legend": {"L": "LOG", "S": "STONE"}}

var _seed0: int = 0
var _post: KeeperPost = null
var _sites: Array = []


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	var plain_hash: int = hash(World.tiles)
	_charter()
	_drawings()
	# Мир без площадок: по нему ищем два ровных свободных места, потом дописываем их в устав.
	ok("файл мира применён", WorldPack.apply_text(_src([])) == "" and WorldPack.has_keeper())
	_make()
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null:
		ok("пост соседа стоит", false)
		_restore(plain_hash)
		finish()
		return
	# Три ровных свободных места: на двух он будет строить, на третьем (без деревьев) проверим
	# правила места.
	var found: Array = _find_sites(3)
	_sites = found.slice(0, 2)
	ok("на поляне нашлись ровные свободные места под площадки", found.size() == 3, str(found))
	if found.size() < 3:
		_restore(plain_hash)
		finish()
		return
	_site_rules(int(found[2]))
	ok("устав с площадками применён к тому же миру", WorldPack.apply_text(_src(_sites)) == ""
			and (WorldPack.keeper().get("sites", []) as Array).size() == 2)
	stand_at_cell(_post.cell + Vector2i(-3, 0))
	await _no_head()
	await _asking()
	await _bad_plans()
	await _build_first()
	await _own_cells()
	await _second_and_rebuild()
	await _saving()
	await _stalled()
	_journal()
	await _snow()
	Engine.time_scale = 1.0
	_restore(plain_hash)
	clear_input()
	finish()


# ------------------------------------------------------------------ КОСМОСКЛОН

## У Снежка нет заданных колонок. Берём сам курорт из стартового сохранения, как сервер
## с --world=, включая трассу, канатку, чужие блоки и порт.
func _snow() -> void:
	_wipe()
	KeeperHead.test_dir = DIR
	KeeperHead.test_id = "kosmosklon"
	_wipe()
	var src := FileAccess.get_file_as_string("res://worlds/kosmosklon.json")
	var saved := Save.decode(FileAccess.get_file_as_bytes("res://worlds/save_kosmosklon.sav"))
	var old_wins := Save.file_pack_wins
	Save.file_pack_wins = true
	var loaded := WorldPack.apply_text(src) == "" and Save.apply(saved)
	Save.file_pack_wins = old_wins
	await wait(0.4)
	_post = World.keeper_post()
	var k := WorldPack.keeper()
	ok("Космосклон из сохранения получил устав Снежка без фиксированных колонок",
			loaded and _post != null and KeeperHead.on(k) and KeeperHead.site_count(k) == 2 and k["sites"].is_empty())
	if not loaded or _post == null:
		return
	player.server_ghost = false
	player.invuln = 1.0e9
	stand_at_cell(_post.cell + Vector2i(-3, 0))
	_rested()
	_post._head_step()
	var place := _post.head_rect
	var question := _ask()
	ok("Снежок сам выбрал место и попросил у ИИ рисунок из местных блоков",
			_post.head_wait and place.has_area() and question.get("world", {}).get("id") == "kosmosklon"
			and int(question["site"]["w"]) == 8 and int(question["site"]["h"]) == 6 and question["keeper"]["name"] == "Снежок"
			and question.get("palette", []).size() == 4, str(place))
	if not _post.head_wait:
		return
	var blocked := k.duplicate(true)
	blocked["areas"] = [{"rect": [0, 0, World.W, World.H]}]
	var unavailable: Rect2i = KeeperHead.site_place(blocked, 0, _post.cell)["rect"]
	ok("нет свободной земли — не занимает охраняемый участок", not unavailable.has_area())
	var wait_state := _post._head_save()
	_post._head_load(wait_state)
	ok("просьба переживает загрузку вместе с выбранным местом",
			_post.head_wait and _post.head_rect == place and _post.head_seq == _ask_seq())
	var snow := {"name": "Снежная башенка", "rows": [".I.", "SSS", "SSS"], "legend": {"I": "ICE", "S": "SNOW"}}
	# Игрок успел занять край площадки до прихода рисунка.
	var at := Vector2i(place.end.x - 1, place.position.y)
	World.set_tile(at.x, at.y, IDs.T.STONE)
	_answer(snow, _ask_seq())
	_post._head_step()
	var moved := _post.head_rect
	ok("Снежок перенёс тот же рисунок в другое место и не захватил камень игрока",
			_post.head_busy() and moved.has_area() and not moved.has_point(at)
			and _post.head_seq == int(question["seq"]), str(moved))
	var built := await _wait_built()
	ok("Снежок получил ответ, построил башенку из снега и льда и запомнил место",
			built and _stands(0, snow) and KeeperHead.work_rect(_post.works[0]) == moved
			and World.get_tile_v(at) == IDs.T.STONE, str(moved))
	var state := _post._head_save()
	_post._head_load(state)
	ok("постройка на выбранной площадке остаётся в эталоне после загрузки", _stands(0, snow))
	_wipe()


# ------------------------------------------------------------------ УСТАВ

## Файл поляны с характером, блоками и площадками sites (колонки от центра мира).
func _src(sites: Array) -> String:
	var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	var k: Dictionary = j["keeper"]
	k["prompt"] = PROMPT
	k["site"] = [SITE.x, SITE.y]
	k["palette"] = PALETTE
	k["rest"] = 2
	if not sites.is_empty():
		k["sites"] = sites
	return JSON.stringify(j)


func _parse_keeper(change: Callable) -> Dictionary:
	var j: Dictionary = JSON.parse_string(_src([40, 60]))
	change.call(j["keeper"])
	return WorldPack.parse(JSON.stringify(j))


func _charter() -> void:
	var mixed := _parse_keeper(func(q: Dictionary) -> void: q["auto_sites"] = 1)
	var too_many := _parse_keeper(func(q: Dictionary) -> void: q.erase("sites"); q["auto_sites"] = 7)
	ok("площадки выбирает либо сосед, либо автор мира и не больше шести", not mixed["ok"] and not too_many["ok"])
	var r: Dictionary = WorldPack.parse(_src([40, 60]))
	var k: Dictionary = (r["pack"] as Dictionary).get("keeper", {})
	ok("устав головы разобран без замечаний: характер, две площадки 12×8, четыре блока, отдых две минуты",
			bool(r["ok"]) and (r["warnings"] as Array).is_empty() and String(k.get("prompt", "")) == PROMPT
			and k.get("sites") == [40, 60] and k.get("site") == [SITE.x, SITE.y] and k.get("palette") == PALETTE
			and is_equal_approx(float(k.get("rest", 0.0)), 2.0), "%s %s" % [str(r["errors"]), str(r["warnings"])])
	var plain: Dictionary = (WorldPack.parse(FileAccess.get_file_as_string(FILE))["pack"] as Dictionary)["keeper"]
	ok("без ключей головы: площадок нет, блоки — те, из которых его постройки, площадка 16×10, отдых десять минут",
			(plain.get("sites", [0]) as Array).is_empty() and plain.get("palette") == ["GLASS", "LOG", "STONE", "RUBBER"]
			and plain.get("site") == [KeeperHead.SITE_DEF.x, KeeperHead.SITE_DEF.y] and String(plain.get("prompt", "x")) == ""
			and is_equal_approx(float(plain.get("rest", 0.0)), 10.0), "%s %s" % [str(plain.get("palette")), str(plain.get("site"))])
	var e_liquid: Array = _parse_keeper(func(q: Dictionary) -> void: q["palette"] = ["STONE", "WATER"])["errors"]
	var e_block: Array = _parse_keeper(func(q: Dictionary) -> void: q["palette"] = ["ЗОЛОТО"])["errors"]
	var e_close: Array = _parse_keeper(func(q: Dictionary) -> void: q["sites"] = [40, 50])["errors"]
	var e_text: Array = _parse_keeper(func(q: Dictionary) -> void: q["sites"] = ["у реки"])["errors"]
	var e_prompt: Array = _parse_keeper(func(q: Dictionary) -> void: q["prompt"] = 5)["errors"]
	ok("кривой устав — ошибки словами: жидкость и чужой блок в списке, площадки наезжают, площадка не число, характер не текст",
			e_liquid.size() == 1 and String(e_liquid[0]).contains("«WATER»")
			and not e_block.is_empty() and String(e_block[0]).contains("«ЗОЛОТО»")
			and e_close.size() == 1 and String(e_close[0]).contains("наезжает")
			and e_text.size() == 1 and String(e_text[0]).contains("число")
			and e_prompt.size() == 1 and String(e_prompt[0]).contains("prompt"),
			"%s | %s | %s | %s | %s" % [str(e_liquid), str(e_block), str(e_close), str(e_text), str(e_prompt)])
	var long_r: Dictionary = _parse_keeper(func(q: Dictionary) -> void: q["prompt"] = "мяу ".repeat(400))
	var big_r: Dictionary = _parse_keeper(func(q: Dictionary) -> void: q["site"] = [100, 100])
	var slow_r: Dictionary = _parse_keeper(func(q: Dictionary) -> void: q["rest"] = 1000)
	var mute_r: Dictionary = _parse_keeper(func(q: Dictionary) -> void: q.erase("prompt"))
	ok("лишнее поправлено с предупреждением: характер обрезан, площадка не больше 24×16, отдых не дольше 240 минут, характера нет",
			bool(long_r["ok"]) and String(long_r["pack"]["keeper"]["prompt"]).length() == WorldPack.KEEPER_PROMPT
			and (long_r["warnings"] as Array).size() == 1
			and big_r["pack"]["keeper"]["site"] == [KeeperHead.SITE_MAX.x, KeeperHead.SITE_MAX.y] and (big_r["warnings"] as Array).size() == 1
			and is_equal_approx(float(slow_r["pack"]["keeper"]["rest"]), 240.0) and (slow_r["warnings"] as Array).size() == 1
			and bool(mute_r["ok"]) and (mute_r["warnings"] as Array).size() == 1 and String(mute_r["warnings"][0]).contains("prompt"),
			"%s | %s | %s | %s" % [str(long_r["warnings"]), str(big_r["warnings"]), str(slow_r["warnings"]), str(mute_r["warnings"])])
	var bad: Array = []
	for nm in WORLDS:
		var wr: Dictionary = WorldPack.parse(FileAccess.get_file_as_string("res://worlds/%s.json" % String(nm)))
		var wk: Dictionary = (wr["pack"] as Dictionary).get("keeper", {})
		if not bool(wr["ok"]) or not (wr["warnings"] as Array).is_empty() or (wk.get("sites", []) as Array).size() != int(WORLDS[nm]) \
				or String(wk.get("prompt", "")).length() < 40 or (wk.get("palette", []) as Array).size() < 4 \
				or (KeeperRules.phrases(wk, "idea") == KeeperRules.DEFAULT_PHRASES["idea"]):
			bad.append("%s: %s %s" % [String(nm), str(wr["errors"]), str(wr["warnings"])])
	ok("миры созвездия: файлы без замечаний, у соседа характер, площадки, блоки и своя фраза «придумал»", bad.is_empty(), str(bad))


# ------------------------------------------------------------------ ПРОВЕРКА РИСУНКА

func _check(plan: Dictionary) -> Dictionary:
	return KeeperHead.check(plan, {"site": [SITE.x, SITE.y], "palette": PALETTE})


func _drawings() -> void:
	var good: Dictionary = _check({"name": "  Башня\nс окном  ", "note": "x".repeat(300), "rows": ["S S", "SGS", "SSS"],
			"legend": {"S": "stone", "G": "GLASS"}})
	ok("годный рисунок: пробел — воздух, блок назван без оглядки на регистр, название и строка дневника вычищены",
			bool(good["ok"]) and good["rows"] == ["S.S", "SGS", "SSS"] and good["legend"] == {"S": "STONE", "G": "GLASS"}
			and int(good["blocks"]) == 8 and String(good["name"]) == "Башня с окном" and String(good["note"]).length() == KeeperHead.NOTE_MAX,
			str(good))
	var ragged: Dictionary = _check({"rows": ["S", "SSS", "SSSSS"], "legend": {"S": "STONE"}})
	var tail: Dictionary = _check({"rows": ["..S" + ".".repeat(20), "SSSSSSSSSSSS....", "SSSSSSSSSSSS"], "legend": {"S": "STONE"}})
	ok("строки разной длины выровнены воздухом справа; лишний воздух в конце строки рисунок не расширяет",
			bool(ragged["ok"]) and ragged["rows"] == ["S....", "SSS..", "SSSSS"]
			and bool(tail["ok"]) and tail["rows"] == ["..S.........", "SSSSSSSSSSSS", "SSSSSSSSSSSS"], "%s | %s" % [str(ragged["rows"]), str(tail)])
	var cases: Dictionary = {
		"rows": {"rows": "SSS", "legend": {"S": "STONE"}},
		"legend:": {"rows": ["SSS", "SSS"], "legend": ["STONE"]},
		"строк": {"rows": ["S", "S", "S", "S", "S", "S", "S", "S", "S"], "legend": {"S": "STONE"}},
		"символов": {"rows": ["SSSSSSSSSSSSS"], "legend": {"S": "STONE"}},
		"«LAVA»": {"rows": ["SSS", "SLS"], "legend": {"S": "STONE", "L": "LAVA"}},
		"без legend": {"rows": ["SSS", "SXS"], "legend": {"S": "STONE"}},
		"не меньше": {"rows": ["SS", "SS"], "legend": {"S": "STONE"}},
		"нижняя строка": {"rows": ["SSS", "SSS", "..."], "legend": {"S": "STONE"}},
		"висит": {"rows": ["S....", ".....", "SSSSS", "SSSSS"], "legend": {"S": "STONE"}},
		"один символ": {"rows": ["SSS", "SSS"], "legend": {"SS": "STONE"}},
	}
	var wrong: Array = []
	for part in cases:
		var res: Dictionary = _check(cases[part])
		if bool(res["ok"]) or not String(res["error"]).contains(String(part)):
			wrong.append("%s → «%s»" % [String(part), String(res["error"])])
	ok("кривые рисунки — отказ словами: не список, нет legend, выше и шире площадки, чужой блок, символ без legend, мало блоков, не стоит на земле, висит, ключ в два символа",
			wrong.is_empty(), str(wrong))
	# Из воздуха он не строит: блоков каждого вида в рисунке — не больше, чем у него есть.
	var keeper: Dictionary = {"site": [SITE.x, SITE.y], "palette": PALETTE}
	var wall: Dictionary = {"rows": ["SSSS", "SSSS"], "legend": {"S": "STONE"}}
	var poor: Dictionary = KeeperHead.check(wall, keeper, {"STONE": 3, "GLASS": 50})
	var enough: Dictionary = KeeperHead.check(wall, keeper, {"STONE": 8})
	var free: Dictionary = KeeperHead.check(wall, keeper, {"STONE": -1})
	ok("рисунок — по запасу: камня нужно восемь, а есть три — отказ с числами; хватает ровно или блок ставится даром — годится",
			not bool(poor["ok"]) and String(poor["error"]).contains("STONE в рисунке 8") and String(poor["error"]).contains("только 3")
			and bool(enough["ok"]) and bool(free["ok"]), String(poor["error"]))
	var arch: Dictionary = _check({"rows": ["SSSSS", "S...S", "S...S"], "legend": {"S": "STONE"}})
	var corner: Dictionary = _check({"rows": ["..S", ".S.", "S..", "SSS"], "legend": {"S": "STONE"}})
	ok("арка и лесенка углом — не «висит»: блок держится за соседа, в том числе по углу", bool(arch["ok"]) and bool(corner["ok"]),
			"%s | %s" % [String(arch["error"]), String(corner["error"])])


# ------------------------------------------------------------------ МИР И ПЛОЩАДКИ

func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


## Места под площадки, ближние к посту: сосед встанет ровно там, где названо (KeeperHead.
## site_place не сдвинет площадку). Первые — ровные (пол сплошной, над полом пусто): на них он
## строит. Последнее из n — без деревьев, ровным быть не обязано: на нём проверяются правила.
func _find_sites(n: int) -> Array:
	var out: Array = []
	var taken: Array = []
	var from: int = _post.cell.x - World.W / 2
	for d in range(SITE.x, 300):
		for x in [from + d, from - d]:
			if out.size() >= n:
				return out
			var k: Dictionary = {"sites": [x], "site": [SITE.x, SITE.y]}
			var rect: Rect2i = KeeperHead.site_place(k, 0, _post.cell, taken)["rect"]
			if rect.size.x <= 0 or rect != KeeperHead.site_rect(k, 0):
				continue
			# Места для стройки — ровные; место для проверки правил — без деревьев.
			if (out.size() < n - 1 and not _flat(rect)) \
					or (out.size() == n - 1 and KeeperHead.site_problem(rect, _post.cell, taken) != ""):
				continue
			out.append(x)
			taken.append(rect)
	return out


## Где сосед поставит площадку i (остальные его площадки — уже занятые).
func _place(i: int) -> Rect2i:
	var taken: Array = []
	for j in _post.works:
		if int(j) != i:
			taken.append(KeeperHead.work_rect(_post.works[j]))
	return KeeperHead.site_place(WorldPack.keeper(), i, _post.cell, taken)["rect"]


## Правила места (KeeperHead.site_problem, site_place) — на свободном ровном месте x.
func _site_rules(x: int) -> void:
	var k: Dictionary = {"sites": [x], "site": [SITE.x, SITE.y]}
	var rect: Rect2i = KeeperHead.site_place(k, 0, _post.cell)["rect"]
	# Клетка в верхнем ряду площадки: там воздух, какой бы ни был рельеф.
	var at: Vector2i = Vector2i(rect.position.x + 4, rect.position.y)
	var clean: String = KeeperHead.site_problem(rect, _post.cell)
	World.set_tile(at.x, at.y, IDs.T.LOG)
	var made: String = KeeperHead.site_problem(rect, _post.cell)
	World.set_tile(at.x, at.y, IDs.T.STONE)
	var stone: String = KeeperHead.site_problem(rect, _post.cell)
	World.set_tile(at.x, at.y, IDs.T.WATER)
	var wet: String = KeeperHead.site_problem(rect, _post.cell)
	World.set_tile(at.x, at.y, IDs.T.AIR)
	put_machine("Chest", at, 0)
	var box: String = KeeperHead.site_problem(rect, _post.cell)
	remove_machine(at)
	# Доска под полом площадки: стоять на чужом полу — тоже занять чужое.
	var under: int = World.get_tile(at.x, rect.end.y)
	World.set_tile(at.x, rect.end.y, IDs.T.ROOM_PANEL)
	var floor_made: String = KeeperHead.site_problem(rect, _post.cell)
	World.set_tile(at.x, rect.end.y, under)
	var mine: String = KeeperHead.site_problem(rect, _post.cell, [rect.grow(-2)])
	ok("место занять нельзя: чужой блок, вода, чужой сундук, чужой пол, другая его площадка; природный камень — не помеха",
			clean == "" and made.contains("чья-то постройка") and stone == "" and wet.contains("вода")
			and box.contains("чья-то постройка") and floor_made.contains("чья-то постройка") and mine.contains("другая его площадка")
			and KeeperHead.site_problem(rect, _post.cell) == "", "%s | %s | %s | %s | %s | %s | %s" % [clean, made, stone, wet, box, floor_made, mine])
	# Насыпь выше, чем оставил генератор: пол площадки уехал вверх — тут строили.
	var was: Dictionary = {}
	for cx in range(rect.position.x, rect.end.x):
		for dy in range(1, KeeperHead.FLOOR_DRIFT + 3):
			var c: Vector2i = Vector2i(cx, rect.end.y - dy)
			was[c] = World.get_tile_v(c)
			World.set_tile(c.x, c.y, IDs.T.DIRT)
	var raised: Rect2i = KeeperHead.site_rect(k, 0)
	var hill: String = KeeperHead.site_problem(raised, _post.cell)
	for c in was:
		World.set_tile((c as Vector2i).x, (c as Vector2i).y, int(was[c]))
	ok("насыпь на месте площадки — пол не там, где его оставил генератор: место не занять", raised.end.y == rect.end.y - KeeperHead.FLOOR_DRIFT - 2
			and hill.contains("перестроено") and KeeperHead.site_rect(k, 0) == rect, "%s, площадка %s вместо %s" % [hill, str(raised), str(rect)])
	# Куст не мешает, дерево — мешает: место ищется рядом, а не нашлось — годится и с деревом.
	World.add_planted("bush", rect.position.x + 2, rect.end.y, -1.0)
	var bush: String = KeeperHead.site_problem(rect, _post.cell)
	World.add_planted("apple", rect.position.x + 6, rect.end.y, -1.0)
	var tree: String = KeeperHead.site_problem(rect, _post.cell)
	var place: Dictionary = KeeperHead.site_place(k, 0, _post.cell)
	var moved: Rect2i = place["rect"]
	ok("куст на площадке не мешает; дерево — мешает: место ищется рядом, не дальше восьми колонок, а не нашлось — годится и с деревом",
			bush == "" and tree.contains("дерево") and KeeperHead.tree_in(rect) and KeeperHead.site_problem(rect, _post.cell, [], true) == ""
			and String(place["why"]).contains("дерево") and moved.size == SITE and absi(moved.position.x - rect.position.x) <= KeeperHead.SITE_SLIDE
			and (moved == rect or not KeeperHead.tree_in(moved)), "%s | %s | место %s вместо %s" % [bush, tree, str(moved), str(rect)])


func _flat(rect: Rect2i) -> bool:
	for x in range(rect.position.x, rect.end.x):
		if not DB.tile_solid(World.get_tile(x, rect.end.y)):
			return false
		for y in range(rect.position.y, rect.end.y):
			if World.get_tile(x, y) != IDs.T.AIR:
				return false
	return true


func _calm() -> bool:
	return _post.state == KeeperPost.St.HOME and KeeperRules.faults(_post.blueprint(), _post.cell, 1).is_empty()


func _chest_count(id: int) -> int:
	var box: Chest = _post.chest()
	return chest_count(box, id) if box != null else -1


# ------------------------------------------------------------------ СЛУЖБА (ЕЁ ИЗОБРАЖАЕТ СЦЕНАРИЙ)

func _ask_text() -> String:
	var path: String = KeeperHead.dir() + "ask.json"
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _ask() -> Dictionary:
	var parsed = JSON.parse_string(_ask_text()) if _ask_text() != "" else null
	return parsed if parsed is Dictionary else {}


func _ask_seq() -> int:
	return int(_ask().get("seq", 0))


func _answer(plan: Dictionary, seq: int) -> void:
	var p: Dictionary = plan.duplicate(true)
	p["v"] = KeeperHead.VERSION
	p["seq"] = seq
	p["kind"] = "build"
	p["by"] = "сценарий"
	var f: FileAccess = FileAccess.open(KeeperHead.dir() + "plan.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(p))
	f.close()


## Почему мир не взял последний рисунок (из журнала мира).
func _last_reject() -> String:
	var why: String = ""
	var path: String = KeeperHead.dir() + "log.jsonl"
	if FileAccess.file_exists(path):
		for line in FileAccess.get_file_as_string(path).split("\n", false):
			var e = JSON.parse_string(line)
			if e is Dictionary and String(e.get("event", "")) == "rejected":
				why = String(e.get("why", ""))
	return why


func _rested() -> void:
	_post.head_rest = _post.head_rest_need() + 1.0


## Дождаться, пока он достроит своё и встанет у поста.
func _wait_built() -> bool:
	Engine.time_scale = 6.0
	var done: bool = await wait_until(func() -> bool: return not _post.head_busy() and _calm(), BUILD_WAIT)
	Engine.time_scale = 1.0
	return done


## Совпал ли мир с рисунком постройки на площадке i: блоки на месте, остальное — воздух.
func _stands(i: int, plan: Dictionary) -> bool:
	if not _post.works.has(i):
		return false
	var want: Dictionary = KeeperHead.cells(_post.works[i])
	var blocks: int = 0
	for c in want:
		if not KeeperRules.same(int(want[c]), World.get_tile_v(c)):
			return false
		if int(want[c]) != IDs.T.AIR and int(want[c]) != KeeperHead.FILL_TILE:
			blocks += 1
	return blocks == KeeperHead.block_count(plan["rows"]) and (_post.works[i] as Dictionary)["rows"] == plan["rows"]


# ------------------------------------------------------------------ ГОЛОВЫ НЕТ

func _no_head() -> void:
	await wait_until(_calm, WAIT)
	KeeperHead.test_dir = ""
	_rested()
	await wait(5.0)
	ok("папки обмена нет — головы нет: отдохнул, а просьбы не кладёт и живёт, как жил", KeeperHead.dir() == ""
			and not KeeperHead.on(WorldPack.keeper()) and not _post.head_wait and _post.head_seq == 0 and _post.works.is_empty())
	KeeperHead.test_dir = DIR
	KeeperHead.test_id = WORLD_ID
	_wipe()
	ok("папка обмена названа — голова есть", KeeperHead.on(WorldPack.keeper()) and KeeperHead.dir().ends_with("keepers/%s/" % WORLD_ID))
	player.server_ghost = true
	_rested()
	await wait(5.0)
	ok("в мире никого (только герой сервера) — нового он не затевает", not _post.head_wait and _ask_text() == "")
	player.server_ghost = false
	player.visible = true   # героя сервера прячет Player._ghost_tick; обратно он сам не показывается


# ------------------------------------------------------------------ ПРОСЬБА

func _asking() -> void:
	_post.head_rest = 0.0
	await wait(5.0)
	ok("не отдохнул — не просит", not _post.head_wait and _ask_text() == "")
	var nick0: String = String(player.nick)
	player.nick = "Зюзя77"
	_rested()
	var asked: bool = await wait_until(func() -> bool: return _post.head_wait, 6.0)
	var a: Dictionary = _ask()
	var keys: Array = []
	var named: bool = true
	var has: Dictionary = {}
	for b in a.get("palette", []):
		keys.append(String(b["key"]))
		has[String(b["key"])] = int(b.get("have", -99))
		if String(b["name"]) == "" or String(b["name"]) == String(b["key"]):
			named = false
	ok("отдохнул и кого-то видит — кладёт просьбу номер 1: постройка, площадка 12×8, блоки с названиями", asked
			and int(a.get("seq", 0)) == 1 and String(a.get("kind", "")) == "build" and int(a.get("v", 0)) == KeeperHead.VERSION
			and int((a.get("site", {}) as Dictionary).get("w", 0)) == SITE.x and int((a.get("site", {}) as Dictionary).get("h", 0)) == SITE.y
			and keys == PALETTE and named and not a.has("error"), _ask_text().substr(0, 300))
	# Сколько чего у него есть: резины и стекла — что в сундуке; камня и брёвен — ещё и то, что
	# он накопает в шахте и нарубит сам.
	var rock: int = KeeperRules.mine_count(_post.cell, IDs.I.STONE, _post.blueprint(), KeeperPost.HEAD_GATHER)
	ok("в просьбе названо, сколько каких блоков у него есть: из воздуха голова не строит", int(has.get("RUBBER", -1)) == _chest_count(IDs.I.RUBBER)
			and int(has.get("GLASS", -1)) == _chest_count(IDs.I.GLASS) and int(has.get("STONE", -1)) == _chest_count(IDs.I.STONE) + rock
			and rock > 0 and int(has.get("LOG", -1)) >= _chest_count(IDs.I.LOG), str(has))
	var w: Dictionary = a.get("world", {})
	var kp: Dictionary = a.get("keeper", {})
	ok("в просьбе — кто он и где: имя, характер, название мира, край, смена, сколько игроков", String(kp.get("name", "")) == "Попрыгун"
			and String(kp.get("prompt", "")) == PROMPT and String(w.get("id", "")) == WORLD_ID
			and String(w.get("title", "")) == "Поляна Попрыгуна" and String(w.get("biome", "")) == Biomes.MEADOW
			and int(w.get("day", 0)) == Game.day_number and int(w.get("players", 0)) == 1, str(w))
	var built: Array = a.get("built", [])
	var ex: Array = a.get("examples", [])
	var pad: Dictionary = {}
	for e in ex:
		if String(e["name"]) == "Батут":
			pad = e
	ok("названия того, что уже стоит, и пример его постройки в том же формате, что ответ", built == ["Беседка", "Батут"]
			and not pad.is_empty() and pad["rows"] == ["S.......S", "SRRRRRRRS"] and pad["legend"] == {"R": "RUBBER", "S": "STONE"},
			"%s | %s" % [str(built), str(ex)])
	ok("ника игрока в просьбе нет", KeeperPost._nick_of(player) == "Зюзя77" and not _ask_text().contains("Зюзя"))
	player.nick = nick0
	await wait(5.0)
	ok("пока ждёт ответа — второй просьбы не кладёт и занят обычным делом", _post.head_wait and _post.head_seq == 1 and _ask_seq() == 1
			and _post.state == KeeperPost.St.HOME)


# ------------------------------------------------------------------ НЕ ТОТ ОТВЕТ

func _bad_plans() -> void:
	_answer(TOWER, 99)
	await wait(5.0)
	ok("ответ с чужим номером не берёт", _post.head_wait and _post.works.is_empty() and _post.head_seq == 1)
	_answer({"name": "Облако", "rows": ["SSS", "...", "SSS", "SSS"], "legend": {"S": "STONE"}}, 1)
	var again: bool = await wait_until(func() -> bool: return _post.head_seq == 2 and _ask_seq() == 2, 6.0)
	var why: String = String(_ask().get("error", ""))
	ok("рисунок висит в воздухе — не строит, а просит заново и пишет, что не так", again and _post.head_wait
			and _post.works.is_empty() and why.contains("висит") and _post.head_tries == 1, "«%s»" % why)
	_answer({"name": "Вулкан", "rows": ["SLS", "SSS"], "legend": {"S": "STONE", "L": "LAVA"}}, 2)
	var third: bool = await wait_until(func() -> bool: return _post.head_seq == 3 and _ask_seq() == 3, 6.0)
	why = String(_ask().get("error", ""))
	ok("в рисунке блок не из списка мира — снова отказ: лавы в его постройках не будет", third and why.contains("«LAVA»")
			and why.contains("STONE") and _post.head_tries == 2, "«%s»" % why)
	# Резины в рисунке больше, чем у него есть: из воздуха не строит.
	var rubber: int = _chest_count(IDs.I.RUBBER)
	_answer({"name": "Батутище", "rows": ["RRRRRRRR", "RRRRRRRR", "RRRRRRRR"], "legend": {"R": "RUBBER"}}, 3)
	var gave_up: bool = await wait_until(func() -> bool: return not _post.head_wait, 6.0)
	var last: String = _last_reject()
	ok("в третьем рисунке резины больше, чем есть в сундуке, — отказ; три рисунка подряд не подошли — отдыхает до следующего раза",
			gave_up and rubber < 24 and last.contains("RUBBER в рисунке 24") and last.contains("только %d" % rubber) and _post.head_seq == 3
			and _post.works.is_empty() and _post.head_tries == 0 and _post.head_rest < 10.0, "«%s», отдых %.1f" % [last, _post.head_rest])


# ------------------------------------------------------------------ СВОЯ ПОСТРОЙКА

func _build_first() -> void:
	var fixed0: int = _post.fixed
	var stone0: int = _chest_count(IDs.I.STONE)
	_rested()
	var asked: bool = await wait_until(func() -> bool: return _post.head_wait and _ask_seq() == 4, 6.0)
	ok("отдохнул — просит заново: номер 4, прошлая ошибка в новую просьбу не идёт", asked and not _ask().has("error")
			and _post.head_site == 0)
	_answer(TOWER, 4)
	var took: bool = await wait_until(func() -> bool: return _post.works.has(0), 6.0)
	var said: String = _post.say_text
	var rect: Rect2i = KeeperHead.work_rect(_post.works[0]) if took else Rect2i()
	var want: Rect2i = _place(0)
	ok("годный рисунок принял: площадка — первая из устава, стоит на земле, рисунок встал в эталон", took and not _post.head_wait
			and rect == want and rect.size == SITE and DB.tile_solid(World.get_tile(rect.position.x, rect.end.y))
			and _post.head_busy() and int(_post.blueprint().get(Vector2i(rect.position.x + 5, rect.end.y - 1), -1)) == IDs.T.STONE
			and int(_post.blueprint().get(rect.position, -1)) == IDs.T.AIR, "площадка %s, ждали %s" % [str(rect), str(want)])
	ok("говорит готовой фразой «придумал»: названия из ответа в игре нет — ни в облачке, ни у таблички",
			_post.say_case == WorldPack.KEEPER_CASES.find("idea") and said != "" and not said.contains("{")
			and not said.contains("Башенка") and not _post.status_line().contains("Башенка")
			and String((_post.works[0] as Dictionary)["name"]) == "Башенка", "говорит «%s»" % said)
	var going: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.GO, 6.0)
	ok("идёт строить с блоком в лапах; у таблички — «строит кое-что новое»", going and _post.carry_tile != IDs.T.AIR
			and _post.status_line().contains("строит кое-что новое"), _post.status_line())
	var built: bool = await _wait_built()
	var blocks: int = KeeperHead.block_count(TOWER["rows"])
	ok("собрал постройку сам, по блоку из сундука: рисунок стоит посреди площадки на земле, вокруг пусто", built
			and _stands(0, TOWER) and World.get_tile(rect.position.x + 5, rect.end.y - 1) == IDs.T.STONE
			and World.get_tile(rect.position.x + 5, rect.end.y - 4) == IDs.T.GLASS and _post.fixed - fixed0 == blocks
			and _chest_count(IDs.I.STONE) == stone0 - 9, "поставил %d из %d, камня в сундуке %d (было %d)" % [
			_post.fixed - fixed0, blocks, _chest_count(IDs.I.STONE), stone0])
	ok("достроил — отдыхает: отсчёт до следующей постройки пошёл заново", not _post.head_busy() and _post.head_rest < 30.0
			and _post.head_n == 1 and _post.head_names == ["Башенка"], "отдых %.1f" % _post.head_rest)
	ok("хроника мира: своя постройка записана — без названия: свой текст в чате этой игры не разрешён",
			_chron_own() == {"total": 1, "names": []} and not str(Chronicle.list).contains("Башенка")
			and Chronicle.body(Chronicle.list[Chronicle.list.size() - 1], "Попрыгун").contains("Придумано и построено своих построек: 1"),
			str(Chronicle.list))


## Свои постройки соседа в хронике мира: сколько всего и какие записаны с названием.
func _chron_own() -> Dictionary:
	var total: int = 0
	var names: Array = []
	for rec in Chronicle.list:
		for e in rec["ev"]:
			if String(e[0]) != "own":
				continue
			if String(e[1]) != "":
				names.append(String(e[1]))
				total += 1
			else:
				total += int(e[3])
	return {"total": total, "names": names}


func _own_cells() -> void:
	var rect: Rect2i = KeeperHead.work_rect(_post.works[0])
	var inside: Vector2i = Vector2i(rect.position.x + 1, rect.end.y - 1)
	var outside: Vector2i = Vector2i(rect.position.x - 2, rect.end.y - 1)
	var broken: Vector2i = Vector2i(rect.position.x + 5, rect.end.y - 4)
	var tidied0: int = _post.tidied
	var logs0: int = _chest_count(IDs.I.LOG)
	World.set_tile(inside.x, inside.y, IDs.T.LOG)
	World.set_tile(outside.x, outside.y, IDs.T.LOG)
	World.set_tile(broken.x, broken.y, IDs.T.AIR)
	Engine.time_scale = 4.0
	var fixed: bool = await wait_until(func() -> bool:
		return World.get_tile_v(inside) == IDs.T.AIR and World.get_tile_v(broken) == IDs.T.GLASS and _calm(), 120.0)
	Engine.time_scale = 1.0
	ok("площадка — его клетки: чужое бревно на ней унёс в сундук, выбитое стекло вернул; бревно рядом с площадкой не тронул",
			fixed and World.get_tile_v(outside) == IDs.T.LOG and _post.tidied == tidied0 + 1 and _chest_count(IDs.I.LOG) == logs0 + 1,
			"убрано %d, брёвен %d (было %d)" % [_post.tidied - tidied0, _chest_count(IDs.I.LOG), logs0])
	World.set_tile(outside.x, outside.y, IDs.T.AIR)


func _second_and_rebuild() -> void:
	_rested()
	var asked: bool = await wait_until(func() -> bool: return _post.head_wait and _ask_seq() == 5, 6.0)
	ok("следующая просьба — для второй площадки; в ней названо и то, что он придумал сам", asked and _post.head_site == 1
			and _ask().get("built") == ["Беседка", "Батут", "Башенка"], str(_ask().get("built")))
	# Где встанет вторая площадка — пока на ней пусто: потом там будут его же блоки.
	var want1: Rect2i = _place(1)
	# Игра, где в чате разрешён свой текст: название его постройки пойдёт в хронику мира.
	KeeperPost.test_chat_mode = ChatRules.Mode.TEXT
	_answer(SWING, 5)
	await wait_until(func() -> bool: return _post.works.has(1), 6.0)
	var built: bool = await _wait_built()
	ok("хроника мира: там, где в чате разрешён свой текст, постройка записана с названием", _chron_own() == {"total": 2,
			"names": ["Качели"]}, str(Chronicle.list))
	# А в игре «только готовые фразы» — снова без названия.
	KeeperPost.test_chat_mode = ChatRules.Mode.PHRASES
	var r0: Rect2i = KeeperHead.work_rect(_post.works[0])
	var r1: Rect2i = KeeperHead.work_rect(_post.works.get(1, {}))
	ok("вторая постройка стоит на второй площадке, первая — на своей", built and _stands(1, SWING) and _stands(0, TOWER)
			and r1 == want1 and not r0.intersects(r1), "%s и %s, ждали %s" % [str(r0), str(r1), str(want1)])
	_rested()
	asked = await wait_until(func() -> bool: return _post.head_wait and _ask_seq() == 6, 6.0)
	ok("площадки кончились — берётся перестроить самую старую", asked and _post.head_site == 0 and _post.head_rect == r0)
	_answer(GATE, 6)
	await wait_until(func() -> bool: return int((_post.works[0] as Dictionary).get("n", 0)) == 2, 6.0)
	built = await _wait_built()
	ok("перестроил: на первой площадке новая постройка, от прежней ничего не осталось; вторая цела", built
			and _stands(0, GATE) and _stands(1, SWING) and World.get_tile(r0.position.x + 5, r0.end.y - 4) == IDs.T.AIR
			and KeeperHead.work_rect(_post.works[0]) == r0 and _post.head_n == 3
			and _post.head_names == ["Башенка", "Качели", "Ворота"], str(_post.head_names))
	KeeperPost.test_chat_mode = -1
	ok("хроника мира: «только готовые фразы» — перестроенное записано числом, названия «Ворота» в хронике нет",
			_chron_own() == {"total": 3, "names": ["Качели"]} and not str(Chronicle.list).contains("Ворота"), str(Chronicle.list))


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saving() -> void:
	_rested()
	var asked: bool = await wait_until(func() -> bool: return _post.head_wait and _ask_seq() == 7, 6.0)
	var site0: int = _post.head_site
	var rect0: Rect2i = _post.head_rect
	var works0: Dictionary = _post.works.duplicate(true)
	ok("просьба номер 7 положена, сохранение записано", asked and Save.save_game(SLOT))
	# Выбили камень из-под ворот: загрузка вернёт.
	var r0: Rect2i = KeeperHead.work_rect(_post.works[0])
	World.set_tile(r0.position.x + 2, r0.end.y - 1, IDs.T.AIR)
	ok("загрузка вернула мир", Save.load_game(SLOT))
	await wait(0.4)
	_post = World.keeper_post()
	ok("после загрузки: постройки на своих площадках и в эталоне, он помнит номер просьбы и что ждёт ответа",
			_post != null and _post.works == works0 and _post.head_seq == 7 and _post.head_wait and _post.head_site == site0
			and _post.head_rect == rect0 and _post.head_n == 3 and _post.head_names == ["Башенка", "Качели", "Ворота"]
			and _stands(0, GATE) and _stands(1, SWING) and not _post.head_busy(), str(_post.works if _post != null else {}))
	await wait(2.5)
	ok("чинить после загрузки нечего", _post != null and _calm())
	_answer(TOWER, 7)
	var took: bool = await wait_until(func() -> bool: return not _post.head_wait and _post.head_busy(), 6.0)
	var built: bool = await _wait_built()
	ok("ответ на просьбу из сохранения принял и построил", took and built and _stands(site0, TOWER) and _post.head_n == 4)
	Save.remove(SLOT)


# ------------------------------------------------------------------ БЛОКИ КОНЧИЛИСЬ

func _empty(id: int) -> void:
	for s in _post.chest().slots:
		if not s.is_empty() and s.id == id:
			s.take(s.count)


## Резину унесли из его сундука посреди стройки: добыть её он не может, из воздуха не берёт.
func _stalled() -> void:
	var mat: Dictionary = {"name": "Коврик", "rows": ["RRRRRR", "SSSSSS"], "legend": {"R": "RUBBER", "S": "STONE"}}
	_rested()
	var asked: bool = await wait_until(func() -> bool: return _post.head_wait and _ask_seq() == 8, 6.0)
	var site: int = _post.head_site
	var n0: int = _post.head_n
	_answer(mat, 8)
	var took: bool = await wait_until(func() -> bool: return _post.head_n == n0 + 1, 6.0)
	_empty(IDs.I.RUBBER)
	Engine.time_scale = 6.0
	var waits: bool = await wait_until(func() -> bool:
		return _post.state == KeeperPost.St.WAIT and World.get_tile(KeeperHead.work_rect(_post.works[site]).position.x + 3,
				KeeperHead.work_rect(_post.works[site]).end.y - 1) == IDs.T.STONE, 120.0)
	var line: String = _post.status_line()
	var left: bool = await wait_until(func() -> bool: return not _post.head_busy(), KeeperPost.HEAD_STALL + 60.0)
	# На месте резины стояло бревно прежней постройки: теперь там по рисунку пусто — уберёт.
	var tidy: bool = await wait_until(_calm, 60.0)
	Engine.time_scale = 1.0
	var w: Dictionary = _post.works.get(site, {})
	ok("резины в сундуке не стало посреди стройки: камень положил, а резину ждёт — её не накопать и из воздуха не взять",
			asked and took and waits and line.contains("добыть их негде") and _chest_count(IDs.I.RUBBER) == 0, line)
	ok("ждать вечно не стал: оставил постройку такой, какая вышла, — рисунок обрезан до того, что стоит, площадка в порядке",
			left and tidy and w.get("rows") == ["......", "SSSSSS"] and KeeperRules.faults(KeeperHead.cells(w), _post.cell, 1).is_empty(),
			"%s, оставил %s, поломки %s" % [str(w.get("rows")), str(left), str(KeeperRules.faults(KeeperHead.cells(w), _post.cell, 3))])
	_post.chest().receive_item(IDs.I.RUBBER, 16)


# ------------------------------------------------------------------ ЖУРНАЛ

func _journal() -> void:
	var path: String = KeeperHead.dir() + "log.jsonl"
	var count: Dictionary = {}
	var notes: Array = []
	var bad: int = 0
	if FileAccess.file_exists(path):
		for line in FileAccess.get_file_as_string(path).split("\n", false):
			var e = JSON.parse_string(line)
			if not (e is Dictionary) or not e.has("t") or not e.has("day"):
				bad += 1
				continue
			count[String(e["event"])] = int(count.get(String(e["event"]), 0)) + 1
			if String(e["event"]) == "accepted":
				notes.append("%s: %s" % [String(e["name"]), String(e["note"])])
	ok("журнал мира для взрослого: восемь просьб, три отказа с причиной, пять принятых рисунков с названием и строкой дневника, четыре постройки и одна недостроенная",
			bad == 0 and int(count.get("ask", 0)) == 8 and int(count.get("rejected", 0)) == 3 and int(count.get("accepted", 0)) == 5
			and int(count.get("built", 0)) == 4 and int(count.get("trimmed", 0)) == 1
			and notes.has("Башенка: Сложил башенку — с неё видно поляну."), "%s, кривых строк %d" % [str(count), bad])
	ok("хроника мира помнит все пять его построек — и после загрузки, и ту, что осталась недостроенной",
			_chron_own() == {"total": 5, "names": ["Качели"]}, str(Chronicle.list))


# ------------------------------------------------------------------ УБОРКА

func _wipe() -> void:
	var folder: String = KeeperHead.dir()
	if folder == "":
		return
	for nm in ["ask.json", "plan.json", "log.jsonl", "ask.json.tmp"]:
		if FileAccess.file_exists(folder + nm):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(folder + nm))


func _restore(plain_hash: int) -> void:
	_wipe()
	KeeperHead.test_dir = ""
	KeeperHead.test_id = ""
	KeeperPost.test_chat_mode = -1
	player.server_ghost = false
	WorldPack.clear()
	_make()
	ok("файл мира снят — обычный мир без соседа и без головы", not WorldPack.active() and hash(World.tiles) == plain_hash
			and World.keeper_post() == null and KeeperHead.dir() == "")
