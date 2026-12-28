extends ScenarioBase
## Язык игры, этап Л1и (docs/adr/0013-localization.md): ручной червь по-английски.
##  * подсказки норы (все клички, состояния и причины, снаряжение и украшения в лапе), кормушки и
##    ящика червя (каждый груз и все разом) — по-английски, без кириллицы, и влезают в плашку
##    ПК вместе с « · [X] — pick up» (тот же список, что меряет hint_fit, — HintCatalog);
##  * строка по E у норы во всех состояниях, «чего не хватает» новой норе, помощь со снаряжением,
##    что говорит ящик червя при смене груза — по-английски;
##  * клички червей и украшения норы — переводом, разные; номер в норе прежний;
##  * дикий червь: имя и подсказка края на каждом краю, «Rustling on the right», угощение
##    («… loves tasty things», «Yum! Heart 1 of 3»), слово о приручении и рецептах, набег;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"
## Ширина плашки подсказки на ПК (её же меряет hint_fit).
const PLATE_W: float = 584.0
## Постройки червя в списке подсказок HintCatalog.
const KINDS: Array = ["WormBurrow", "WormFeeder", "RequestBox"]

var hud: HUD = null
var _bad: PackedStringArray = PackedStringArray()
var _bx: int = 0
var _row: int = 0


func run() -> void:
	hud = UI.hud
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	clear_input()
	select_empty_slot()
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	var ru: Dictionary = _lines()
	ok("по-русски строки червя прежние: «%s», «%s»" % [ru.get("нора/пустая"), ru.get("кормушка/E")],
			String(ru.get("нора/пустая", "")) == "[E] — нора пуста: приручи или позови червя"
			and String(ru.get("имя/0", "")) == "Буся" and String(ru.get("дикий/meadow", "")) == "Большой червь")
	Tr.set_language(EN, false)
	_check(ru, _lines())
	_names()
	await _wild()
	await _burrow_in_world()
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки те же", back == ru, _diff(ru, back))
	finish()


## Все строки червя, что можно собрать без мира. Ключ — «что/состояние».
func _lines() -> Dictionary:
	var out: Dictionary = {}
	for kind in KINDS:
		var m: MachineBase = MachineBase.create(String(kind))
		var k: int = 0
		for h in HintCatalog.hints(String(kind), m, WormPets.uid_of(player)):
			out["%s/подсказка %d" % [kind, k]] = String(h)
			k += 1
		m.free()
	var burrow: WormBurrow = MachineBase.create("WormBurrow") as WormBurrow
	out["нора/пустая"] = burrow.logic_hint()
	out["нора/чего не хватает"] = burrow.setup_hint()
	out["нора/забрать"] = burrow.pickup_denied()
	burrow.has_worm = true
	burrow.name_i = 0
	burrow.trips = 3
	burrow.cargo_id = IDs.I.COAL
	for st in [WormBurrow.St.HOME, WormBurrow.St.AWAY, WormBurrow.St.SLEEP, WormBurrow.St.WAIT]:
		burrow.state = int(st)
		out["нора/%s/строка" % WormBurrow.St.keys()[int(st)]] = burrow.status_line()
	burrow.state = WormBurrow.St.WAIT
	for why in WormBurrow.Why.values():
		burrow.why = int(why)
		out["нора/ждёт %s/строка" % WormBurrow.Why.keys()[int(why)]] = burrow.status_line()
	out["нора/забрать с червём"] = burrow.pickup_denied()
	var help: PackedStringArray = burrow.gear_help_lines(1)
	for i in help.size():
		out["нора/снаряжение %d" % i] = help[i]
	burrow.trips = 999
	help = burrow.gear_help_lines(2)
	for i in help.size():
		out["нора/снаряжение, дорос %d" % i] = help[i]
	burrow.free()
	var feeder: WormFeeder = MachineBase.create("WormFeeder") as WormFeeder
	out["кормушка/подсказка"] = feeder.logic_hint()
	feeder.free()
	var box: RequestBox = MachineBase.create("RequestBox") as RequestBox
	out["ящик/телефон"] = box.touch_hint()
	var said: PackedStringArray = box.turned_note(player)
	for i in said.size():
		out["ящик/сменил груз %d" % i] = Tr.shown(said[i])
	box.free()
	out["кормушка/E"] = tr("Кормушка: %d из %d. Возьми в лапу %s — и E. От пирога червь носит больше.") % [0,
			Balance.PET_FEEDER_CAP, tr(WormPets.TREATS_TEXT)]
	for guard in ["light", "wall", "guard", ""]:
		out["набег/%s" % guard] = Tr.shown(WormPets.raid_saved_text(String(guard), WormPets.worm_name(1)))
	for i in WormPets.NAMES.size():
		out["имя/%d" % i] = WormPets.worm_name(i)
	for i in WormPets.DECOR.size():
		out["украшение/%d" % i] = WormBurrow.decor_hint(i)
	for biome in BiomeStyle.WORMS:
		var st: Dictionary = BiomeStyle.WORMS[biome]
		out["дикий/%s" % biome] = tr(String(st["name"]))
		out["дикий/%s/подсказка" % biome] = tr(String(st["tip"]))
	return out


## По-английски каждая непустая строка — без кириллицы и не та, что по-русски; подсказки
## влезают в плашку ПК вместе с хвостом « · [X] — pick up».
func _check(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	var wide: PackedStringArray = PackedStringArray()
	var tail: String = tr(HUD.HINT_PICKUP_TAIL)
	var hints: int = 0
	for key in en:
		var line: String = String(en[key])
		if line == "":
			if String(ru.get(key, "")) != "":
				_bad.append("%s: пусто" % key)
			continue
		if has_cyrillic(line) or line == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, line])
		if String(key).contains("подсказка") and not String(key).begins_with("дикий"):
			hints += 1
			var full: String = line + tail
			if hud._fit_text(full, UI.FONT["body"], PLATE_W) != full:
				wide.append("«%s»" % full)
	ok("строки червя (%d) — по-английски, без кириллицы" % en.size(), _bad.is_empty() and en.size() >= 150,
			" | ".join(_bad.slice(0, 6)))
	ok("подсказки норы, кормушки и ящика (%d) влезают в плашку ПК вместе с «%s»" % [hints, tail.strip_edges()],
			wide.is_empty() and hints >= 100, " | ".join(wide.slice(0, 4)))


func _names() -> void:
	var names: Dictionary = {}
	var odd: PackedStringArray = PackedStringArray()
	for i in WormPets.NAMES.size():
		var shown: String = WormPets.worm_name(i)
		if shown == "" or has_cyrillic(shown) or names.has(shown):
			odd.append("%s → «%s»" % [WormPets.NAMES[i], shown])
		names[shown] = true
	ok("клички червей (%d) — по-английски и разные: «%s», «%s»; ключи прежние" % [names.size(), WormPets.worm_name(0),
			WormPets.worm_name(7)], odd.is_empty() and names.size() == WormPets.NAMES.size() and String(WormPets.NAMES[0]) == "Буся"
			and WormPets.worm_name(0) == "Boo", " | ".join(odd))
	var tip: String = tr(String(BiomeStyle.WORMS["snow"]["tip"]))
	var near: String = tr("%s Шуршит справа.") % tip
	ok("подсказка края и где шуршит: «%s»" % near, near.begins_with("The ice cracks") and near.ends_with("Rustling on the right.")
			and (tr("%s Шуршит слева.") % tip).ends_with("Rustling on the left."))


## Строка без кириллицы — иначе в список провалов.
func _english(what: String, line: String) -> void:
	if line == "" or has_cyrillic(line):
		_bad.append("%s: «%s»" % [what, line])


## Что сказали в ленту в ответ на action: все строки — без кириллицы.
func _notes_after(what: String, action: Callable) -> void:
	hud.notes.clear()
	action.call()
	if hud.notes.is_empty():
		_bad.append("%s: ленте ничего" % what)
		return
	for n in hud.notes:
		_english(what, String(n.get("text", "")))


## Дикий червь: угощение пустой лапой и яблоком, слово о приручении и рецептах.
func _wild() -> void:
	_bad = PackedStringArray()
	var worm: GiantWorm = GiantWorm.create(World.cell_to_world(Vector2i(_bx + 8, _row)), 7)
	var empty: String = Tr.shown(worm.feed(player))
	_english("дикий червь: пустая лапа", empty)
	player.inv.add(IDs.I.APPLE, 1)
	player.inv.selected = slot_of(IDs.I.APPLE)
	hud.notes.clear()
	var yum: String = Tr.shown(worm.feed(player))
	_english("дикий червь: яблоко", yum)
	for n in hud.notes:
		_english("слово о приручении", String(n.get("text", "")))
	worm.free()
	select_empty_slot()
	ok("дикий червь по-английски: «%s», «%s»" % [empty, yum], _bad.is_empty()
			and empty.begins_with("Big worm loves tasty things: hold an apple") and yum.begins_with("Yum"), " | ".join(_bad))
	await wait(0.1)


## Нора в мире: червь поселился — E говорит, что с ним; кормушка без лакомства в лапе.
func _burrow_in_world() -> void:
	_bad = PackedStringArray()
	var burrow: WormBurrow = put_machine("WormBurrow", Vector2i(_bx + 6, _row), 0) as WormBurrow
	burrow.adopt(player, 3)
	await wait(0.2)
	_notes_after("E у норы", func() -> void: burrow.interact(player))
	var feeder: WormFeeder = put_machine("WormFeeder", Vector2i(_bx + 8, _row), 0) as WormFeeder
	_notes_after("E у кормушки", func() -> void: feeder.interact(player))
	ok("нора и кормушка в мире отвечают по-английски", _bad.is_empty(), " | ".join(_bad.slice(0, 4)))
	burrow.has_worm = false
	remove_machine(feeder.cell)
	remove_machine(burrow.cell)
	await wait(0.1)


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
