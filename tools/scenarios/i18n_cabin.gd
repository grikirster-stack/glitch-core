extends ScenarioBase
## Язык игры, этап Л2з (docs/adr/0013-localization.md): кабина котолёта, растения, Большой Мур,
## одёжка краёв и разделы палитры мастерской по-английски.
##  * кабина котолёта: подсказки у двери, кресла, карты миров, датчиков и красной кнопки во
##    время отсчёта; «Пристегнулся!», бак, трюм и крепость (имя уровня крепости даёт voyage.gd —
##    часть Л1 про котолёт, его здесь не сверяем);
##  * растения: названия всех видов; колоски и гнездо пыхтунов — «ещё зреют», «собрано»,
##    «гнездо не рубят»; срубленная яблоня — «Chopped: Apple tree — …»;
##  * Большой Мур: табличка, погладить, «уже доволен», во сне, сердится, обиделся, «БАМ!» и «ШШШ!»;
##  * одёжка краёв — уведомление при посадке котолёта; кланы ниндзя — строка «Ninja kitties of
##    the … clan are here»;
##  * разделы палитры мастерской: «Ground», «Ore», «Blocks», «Plants» и пояснения;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"
const NICK: String = "Murzik"
## Сид рубки: второе семечко выпадает по randf — с одним сидом строки совпадают.
const CHOP_SEED: int = 7

var _notes: PackedStringArray = PackedStringArray()
var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	player.global_position = _clearing()
	player.vel = Vector2.ZERO
	await wait(0.3)
	var v = Game.voyage
	ok("у мира есть котолёт и игрок на поляне", v != null and player.on_ground)
	if v == null:
		finish()
		return
	Game.notification.connect(_on_note)
	var ru: Dictionary = _lines()
	ok("по-русски строки прежние: «%s», «%s»" % [ru.get("кабина/кресло"), ru.get("растение/колоски ждут")],
			String(ru.get("кабина/кресло", "")) == "[E] — сесть в кресло"
			and String(ru.get("растение/колоски ждут", "")) == "Колоски: колоски ещё зреют"
			and String(ru.get("Мур/погладить", "")).begins_with("Мур-р-р! Большой Мур доволен."))
	Tr.set_language(EN, false)
	var en: Dictionary = _lines()
	_check(ru, en)
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки те же", back == ru, _diff(ru, back))
	Game.notification.disconnect(_on_note)
	v.reset_world()
	finish()


## Все строки этапа. Ключ — «что/случай».
func _lines() -> Dictionary:
	var out: Dictionary = {}
	_cabin(out)
	_plants(out)
	_mur(out)
	_biomes(out)
	var tabs: Array = EditorPalette.tabs()
	for i in tabs.size():
		out["палитра/%d" % i] = String(tabs[i]["name"])
		out["палитра/%d о чём" % i] = String(tabs[i]["about"])
	return out


## Кабина котолёта без полёта: подсказки у вещей и ответы кресла и датчиков. Отсчёт ставится
## на миг — между кадрами, чтобы котолёт не взлетел.
func _cabin(out: Dictionary) -> void:
	var v = Game.voyage
	var keep: Dictionary = {"countdown": v.countdown, "aboard_n": v.aboard_n, "alive_n": v.alive_n,
			"waiting_for": v.waiting_for, "loaded_for": v.loaded_for, "fuel": v.fuel, "fort": v.fort,
			"fort_level": v.fort_level}
	var cab: RocketCabin = RocketCabin.new()
	add_child(cab)
	cab.build_cabin(null)
	var at: Dictionary = {}
	for it in cab.items:
		at[String(it["kind"])] = it
	v.countdown = -1.0
	out["кабина/дверь"] = cab.hint_at(cab.door_spawn())
	out["кабина/кресло"] = cab.hint_at(cab.item_pos(at["seat"]))
	out["кабина/датчики"] = cab.hint_at(cab.item_pos(at["gauge"]))
	out["кабина/карта"] = cab.hint_at(cab.item_pos(at["starmap"]))
	v.countdown = 5.0
	out["кабина/дверь, отсчёт"] = cab.hint_at(cab.door_spawn())
	out["кабина/кнопка, отсчёт"] = cab.hint_at(cab.item_pos(at["button"]))
	v.countdown = -1.0
	v.aboard_n = 1
	v.alive_n = 2
	v.waiting_for = NICK
	out["кабина/пристегнулся, ждём"] = cab.interact(at["seat"], player)
	v.alive_n = 1
	out["кабина/пристегнулся, все"] = cab.interact(at["seat"], player)
	v.loaded_for = Biomes.SNOW
	v.fuel = 0.5
	v.fort = 45
	v.fort_level = 1
	out["кабина/датчик"] = cab.interact(at["gauge"], player)
	v.loaded_for = ""
	out["кабина/датчик, пусто"] = cab.interact(at["gauge"], player)
	for key in keep:
		v.set(key, keep[key])
	cab.queue_free()


## Растения: названия всех видов; колоски, гнездо и яблоня — свежие, посаженные рядом с первым
## живым растением мира (у каждого прогона свои, строки от этого не зависят).
func _plants(out: Dictionary) -> void:
	for kind in Plant.KINDS:
		out["растение/%s" % kind] = tr(String(Plant.KINDS[kind]["name"]))
	var wheat: int = _plant("wheat")
	out["растение/колоски ждут"] = Game.plant_pick(player, wheat)
	Game.flora[wheat] = 3
	out["растение/колоски собраны"] = Game.plant_pick(player, wheat)
	var nest: int = _plant("nest")
	out["растение/гнездо ждёт"] = Game.plant_pick(player, nest)
	out["растение/гнездо не рубят"] = Game.chop_plant(player, nest)
	var apple: int = _plant("apple")
	seed(CHOP_SEED)
	out["растение/яблоня срублена"] = Game.chop_plant(player, apple)


## Посадить взрослое растение вида kind там, где растёт первое живое растение мира; номер в
## списке растений.
func _plant(kind: String) -> int:
	var ref: Plant = null
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive:
			ref = p
			break
	var x: int = int(floor(ref.position.x / float(World.TILE)))
	var ground: int = int(round(ref.position.y / float(World.TILE)))
	World.add_planted(kind, x, ground, -1.0e6)
	Game.note_planted()
	return World.plants.size() - 1


## Большой Мур рядом с героем: табличка, погладить спокойного и спящего, сердитого, обида.
func _mur(out: Dictionary) -> void:
	var at: Vector2 = player.global_position + Vector2(40.0, -10.0)
	var g: GiantCat = GiantCat.create(at, 5)
	World.add_world_node(g)
	g.global_position = at
	g.set_physics_process(false)
	out["Мур/табличка"] = tr(GiantCat.NAME)
	g.state = GiantCat.St.WANDER
	out["Мур/погладить"] = g.pet(player)
	out["Мур/уже доволен"] = g.pet(player)
	g._pet_at.clear()
	g.state = GiantCat.St.NAP
	out["Мур/во сне"] = g.pet(player)
	select_empty_slot()
	g.state = GiantCat.St.ANGRY
	out["Мур/сердится"] = g.pet(player)
	g.state = GiantCat.St.WANDER
	_notes.clear()
	g.provoke(player)
	out["Мур/обиделся"] = _last_note()
	out["Мур/бам"] = tr("БАМ!")
	out["Мур/шшш"] = tr("ШШШ!")
	g.queue_free()


## Одёжка краёв — как её говорит посадка котолёта (Game.notify), и строка про клан ниндзя.
func _biomes(out: Dictionary) -> void:
	for b in BiomeStyle.OUTFITS:
		_notes.clear()
		Game.notify(String(BiomeStyle.outfit(b)["why"]))
		out["одёжка/%s" % b] = _last_note()
	for b in BiomeStyle.NINJA:
		out["клан/%s" % b] = tr(String(BiomeStyle.NINJA[b]["clan"]))
	_notes.clear()
	var squad: Array = Game.spawn_ninja_squad(321)
	out["клан/строка"] = _last_note() if not squad.is_empty() else ""
	for n in squad:
		if is_instance_valid(n):
			n.queue_free()


## По-английски каждая строка — без кириллицы и не та, что по-русски. Имя уровня крепости в
## строке датчика — из voyage.gd (Л1, котолёт): его вычитаем.
func _check(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	var level: String = tr(Voyage.level_name(1))
	for key in en:
		var line: String = String(en[key]).replace(level, "") if String(key).begins_with("кабина/датчик") else String(en[key])
		if line == "" or has_cyrillic(line) or String(en[key]) == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, en[key]])
	ok("кабина, растения, Мур, одёжка и палитра (%d строк) — по-английски, без кириллицы" % en.size(),
			_bad.is_empty() and en.size() >= 45, " | ".join(_bad.slice(0, 6)))
	ok("кабина: «%s», «%s»" % [en.get("кабина/дверь"), en.get("кабина/пристегнулся, ждём")],
			String(en.get("кабина/дверь", "")) == "[E] — get out of the catcopter"
			and String(en.get("кабина/кнопка, отсчёт", "")) == "[E] — stop! Countdown: 5"
			and String(en.get("кабина/карта", "")).begins_with("[E] — world map: where we fly")
			and String(en.get("кабина/пристегнулся, ждём", "")) == "Buckled up! 1 of 2 aboard — waiting for: Murzik."
			and String(en.get("кабина/датчик", "")).begins_with("Tank: 50%. Hold: cargo for “Snow”. Fortress: 45 — ")
			and String(en.get("кабина/датчик, пусто", "")).contains("Hold: empty."))
	var chopped: RegEx = RegEx.create_from_string(
			"^Chopped: Apple tree — seeds: [12] and logs: 3\\. Plant a seed \\(right click\\) and a new one will grow!$")
	ok("растения: «%s», «%s»" % [en.get("растение/колоски собраны"), en.get("растение/яблоня срублена")],
			String(en.get("растение/колоски ждут", "")) == "Wheat: still ripening"
			and String(en.get("растение/колоски собраны", "")) == "Picked: wheat × 3. Three wheat make flour"
			and String(en.get("растение/гнездо не рубят", "")).begins_with("Puffer nest: don't chop it")
			and chopped.search(String(en.get("растение/яблоня срублена", ""))) != null)
	ok("Большой Мур: «%s», «%s»" % [en.get("Мур/погладить"), en.get("Мур/обиделся")],
			String(en.get("Мур/табличка", "")) == "Big Mur"
			and String(en.get("Мур/погладить", "")).begins_with("Purr! Big Mur is happy. +")
			and String(en.get("Мур/обиделся", "")).begins_with("HISS! Big Mur is upset!"))
	ok("одёжка и клан: «%s», «%s»" % [en.get("одёжка/snow"), en.get("клан/строка")],
			String(en.get("одёжка/snow", "")) == "It's cold in the Snow — kitties wear fur hats, mittens and felt boots!"
			and String(en.get("клан/строка", "")).begins_with("Ninja kitties of the Shadow clan are here"))
	ok("палитра мастерской: «%s», «%s»" % [en.get("палитра/0"), en.get("палитра/0 о чём")],
			String(en.get("палитра/0", "")) == "Ground" and String(en.get("палитра/1", "")) == "Ore"
			and String(en.get("палитра/2", "")) == "Blocks")


## Поляна для отряда ниндзя: им нужна земля по бокам от героя (как в сценарии cat_mobs).
func _clearing() -> Vector2:
	var x: int = World.beacon_cell.x - 55
	var row: int = World.surface[x]
	for c in range(x - 26, x + 27):
		World.set_tile(c, row, IDs.T.STONE)
		for y in range(row - 4, row):
			World.set_tile(c, y, IDs.T.AIR)
	return Vector2(World.cell_to_world(Vector2i(x, row)).x, row * World.TILE - Player.SIZE.y * 0.5)


func _on_note(note: String, _color: Color) -> void:
	_notes.append(note)


func _last_note() -> String:
	return _notes[_notes.size() - 1] if not _notes.is_empty() else ""


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
