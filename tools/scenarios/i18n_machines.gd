extends ScenarioBase
## Язык игры, этап Л1е (docs/adr/0013-localization.md): постройки базы и логики по-английски.
##  * подсказка над хотбаром (logic_hint) у каждой постройки во всех её состояниях — по-английски,
##    без кириллицы; на телефоне хвост кнопки «Pick up» — без слов мыши;
##  * ответы построек в ленте (горелка, огонёк, цветное стекло, заслонка, мигалка, задержка,
##    накопитель, печка, бочка, опора, нейрон) — по-английски;
##  * подписи-ключи (режимы датчика, ноты пианино, состояния пресса и грядки) остаются русскими:
##    по ним постройки сверяют своё состояние, — показ переводит;
##  * слово по числу: «1 pie», «3 pies», «1 square», «12 squares»; строки табло курорта влезают в доску;
##  * подпись секунд в схеме — ключ «0,1 с» на любом языке (GhostPlan.label_ok), в плашке — «0.1 s»;
##  * снова по-русски — те же подсказки, что в начале.

const EN: String = "en"
## Постройки с подсказкой над хотбаром (logic_hint).
const HINTED: Array = ["Mirror", "ColorGlass", "Dispenser", "Ember", "Shutter", "SignalLamp", "Lever", "Button", "Plate", "Sensor",
		"Latch", "Delay", "Blinker", "Counter", "Piano", "Launcher", "Neuron", "Oven", "Barrel", "Pylon",
		"Dynamite", "AtomBomb", "Screen", "Statue"]
## Ширина строки табло курорта: доска 100 px, поля по 4 (Scoreboard.W), кегль 7.
const BOARD_ROOM: float = 92.0

var hud: HUD = null
var _row: int = 0
var _x0: int = 0
var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	hud = UI.hud
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	clear_input()
	var base: int = stand_in_corridor(3)
	_row = base - 1
	_x0 = World.beacon_cell.x + 5
	var ru: Dictionary = _hints()
	ok("по-русски подсказки построек прежние: «%s»" % String(ru.get("Lever", "")), String(ru.get("Lever", "")).begins_with("[E] — рычаг")
			and String(ru.get("Piano", "")).begins_with("Нота ДО") and Oven.pies_text(3) == "3 пирога" and Graves.cells(12) == "12 клеток")
	Tr.set_language(EN, false)
	var en: Dictionary = _hints()
	_bad = PackedStringArray()
	for kind in en:
		if has_cyrillic(String(en[kind])) or String(en[kind]) == "" or en[kind] == ru.get(kind):
			_bad.append("%s: «%s»" % [kind, en[kind]])
	ok("подсказка над хотбаром у %d построек — по-английски" % en.size(), _bad.is_empty() and en.size() == HINTED.size(),
			" | ".join(_bad))
	await _states()
	_replies()
	_keys_and_words()
	_touch()
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _hints()
	ok("снова по-русски — подсказки построек те же", back == ru, str(back))
	finish()


## Клетка стенда для i-й постройки: в ряд по коридору базы.
func _cell(i: int) -> Vector2i:
	return Vector2i(_x0 + (i % 6) * 2, _row)


func _put(kind: String, i: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, _cell(i), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Подсказка каждой постройки в начальном состоянии.
func _hints() -> Dictionary:
	var out: Dictionary = {}
	for kind in HINTED:
		var m: MachineBase = _put(String(kind))
		if m == null:
			continue
		out[kind] = String(m.logic_hint())
		remove_machine(m.cell)
	return out


## Строка без кириллицы — иначе в список провалов.
func _english(what: String, text: String) -> void:
	if text == "" or has_cyrillic(text):
		_bad.append("%s: «%s»" % [what, text])


# ------------------------------------------------------------------ СОСТОЯНИЯ

func _states() -> void:
	_bad = PackedStringArray()
	var count: int = 0
	var sensor: MachineBase = _put("Sensor")
	for d in BeamSensor.MODES.size():
		sensor.dir = d
		_english("датчик %d" % d, sensor.logic_hint())
		count += 1
	remove_machine(sensor.cell)
	var piano: MachineBase = _put("Piano")
	for d in 8:
		piano.dir = d
		_english("пианино %d" % d, piano.logic_hint())
		count += 1
	remove_machine(piano.cell)
	for kind in ["Mirror", "Shutter", "Lever", "Latch", "Delay", "Blinker", "ColorGlass", "Counter"]:
		var m: MachineBase = _put(kind)
		for k in 2:
			m.interact(player)
			await wait(0.05)
			_english("%s после E" % kind, m.logic_hint())
			count += 1
		remove_machine(m.cell)
	var lamp: SignalLamp = _put("SignalLamp") as SignalLamp
	lamp.lit_color = Beams.R
	_english("лампа горит", lamp.logic_hint())
	remove_machine(lamp.cell)
	var neuron: Neuron = _put("Neuron") as Neuron
	neuron.firing = true
	_english("нейрон горит", neuron.logic_hint())
	remove_machine(neuron.cell)
	# Огонёк и раздатчик собирают строку статически — все сочетания.
	for beam in [Beams.R, Beams.G, Beams.B]:
		for sun in [false, true]:
			for paw in [false, true]:
				_english("огонёк", Ember.hint_for(beam, 3, sun, paw))
				count += 1
	for empty in [false, true]:
		for waits in [false, true]:
			_english("раздатчик", Dispenser.hint_for(empty, waits, IDs.I.COAL if waits else IDs.I.NONE))
			_english("раздатчик ждёт", Dispenser.hint_for(false, true, IDs.I.NONE))
			count += 2
	var barrel: RainBarrel = _put("Barrel") as RainBarrel
	for state in [[false, 0.0], [true, 0.0], [true, 3.0]]:
		barrel.sky = state[0]
		barrel.water = state[1]
		_english("бочка", barrel.logic_hint())
		_english("бочка, строка", barrel.status_line())
		count += 2
	remove_machine(barrel.cell)
	var oven: Oven = _put("Oven") as Oven
	_english("печка", oven.logic_hint())
	oven.raid_stopped = true
	_english("печка после налёта", oven.logic_hint())
	oven.raid_stopped = false
	oven.baking = true
	_english("печка печёт", oven.logic_hint())
	oven.baking = false
	remove_machine(oven.cell)
	ok("подсказки построек во всех состояниях (%d) — по-английски" % count, _bad.is_empty() and count >= 40,
			" | ".join(_bad.slice(0, 6)))


# ------------------------------------------------------------------ ОТВЕТЫ В ЛЕНТЕ

## Что постройка сказала в ленту, нажатая сейчас: все строки — без кириллицы. Ленту читаем сразу:
## постройка отвечает тут же, а следом мир может сказать своё («Свет не дотянулся» — не её строка).
func _notes_after(what: String, action: Callable) -> void:
	hud.notes.clear()
	action.call()
	if hud.notes.is_empty():
		_bad.append("%s: ленте ничего" % what)
		return
	for n in hud.notes:
		_english(what, String(n.get("text", "")))


func _replies() -> void:
	_bad = PackedStringArray()
	var burner: Burner = _put("Burner") as Burner
	player.inv.add(IDs.I.COAL, 3)
	player.inv.selected = slot_of(IDs.I.COAL)
	_notes_after("горелка: топливо", func() -> void: burner._on_interact(player))
	player.inv.add(IDs.I.STONE, 1)
	player.inv.selected = slot_of(IDs.I.STONE)
	_notes_after("горелка: не топливо", func() -> void: burner._on_interact(player))
	select_empty_slot()
	_notes_after("горелка: рубильник", func() -> void: burner._on_interact(player))
	remove_machine(burner.cell)
	var ember: Ember = _put("Ember") as Ember
	_notes_after("огонёк: цвет", func() -> void: ember.interact(player))
	remove_machine(ember.cell)
	for kind in ["Mirror", "ColorGlass", "Shutter", "Blinker", "Delay"]:
		var m: MachineBase = _put(kind)
		_notes_after(kind, func() -> void: m.interact(player))
		remove_machine(m.cell)
	var acc: MachineBase = _put("Accumulator")
	_notes_after("накопитель", func() -> void: acc.interact(player))
	remove_machine(acc.cell)
	var oven: Oven = _put("Oven") as Oven
	_notes_after("печка без припасов", func() -> void: oven.interact(player))
	remove_machine(oven.cell)
	var barrel: RainBarrel = _put("Barrel") as RainBarrel
	_notes_after("бочка пустая", func() -> void: barrel.interact(player))
	remove_machine(barrel.cell)
	var pylon: MachineBase = _put("Pylon")
	_notes_after("опора без каната", func() -> void: pylon.interact(player))
	remove_machine(pylon.cell)
	var neuron: Neuron = _put("Neuron") as Neuron
	_english("нейрон: урок", Tr.shown(neuron.teach(true)))
	_english("нейрон: ошибка", Tr.shown(neuron.teach(not neuron.firing)))
	neuron.reset_learning()
	_english("нейрон: забыл", Tr.shown(neuron.last_note))
	remove_machine(neuron.cell)
	ok("ответы построек в ленте и в окне нейрона — по-английски", _bad.is_empty(), " | ".join(_bad.slice(0, 6)))


# ------------------------------------------------------------------ КЛЮЧИ И СЛОВА

func _keys_and_words() -> void:
	ok("состояния пресса и грядки — русские ключи, показ переводит: «%s», «%s»" % [tr(Press.ST_FULL), tr(SporeBed.ST_GROW)],
			Press.ST_FULL == "Выход полон" and tr(Press.ST_FULL) == "Output is full" and tr(SporeBed.ST_GROW) == "Growing"
			and tr(Press.ST_WAIT) == "Waiting for fiber")
	ok("слово по числу: «%s», «%s», «%s», «%s»" % [Oven.pies_text(1), Oven.pies_text(3), Graves.cells(1), Graves.cells(12)],
			Oven.pies_text(1) == "1 pie" and Oven.pies_text(3) == "3 pies" and Graves.cells(1) == "1 square"
			and Graves.cells(12) == "12 squares")
	ok("печка: что нужно и где взять — по-английски: «%s»" % Oven.lack_line([[IDs.I.FLOUR, 1], [IDs.I.EGG, 1]]),
			not has_cyrillic(Oven.lack_line([[IDs.I.FLOUR, 1], [IDs.I.EGG, 1]])) and Oven.needs_text().contains(" and "))
	var font: Font = ThemeDB.fallback_font
	var wide: PackedStringArray = PackedStringArray()
	for line in [tr("КУРОРТ «МУР-ГЛИТЧ»"), tr("ПРЫЖОК  %d м · %s") % [42, "Murzik"], tr("СКОРОСТЬ  %d км/ч · %s") % [88, "Murzik"],
			tr("ЖДЁМ ПЕРВЫЙ ЗАЕЗД!"), tr("БУМ! %s · %d м") % ["MURZIK", 42], tr("ПОСЛЕДНИЙ %d км/ч · %s") % [88, "Murzik"]]:
		if has_cyrillic(String(line)) or font.get_string_size(String(line), HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x > BOARD_ROOM:
			wide.append("«%s» %.0f px" % [line, font.get_string_size(String(line), HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x])
	ok("строки табло курорта по-английски влезают в доску (%.0f px)" % BOARD_ROOM, wide.is_empty(), " | ".join(wide))
	# Подпись секунд в схеме — ключ «0,1 с» на любом языке: схему сверяет label_ok, когда она
	# приходит другу кодом или из тетради мира; показ — «0.5 s».
	var delay: BeamDelay = _put("Delay") as BeamDelay
	var blinker: BeamBlinker = _put("Blinker", 1) as BeamBlinker
	var keys: Array = [GhostPlan.label_of(delay), GhostPlan.label_of(blinker)]
	ok("подпись секунд в схеме — прежний ключ «%s», «%s», в плашке — «%s»" % [keys[0], keys[1], delay.seconds_text()],
			String(keys[0]) == ("%.1f с" % delay.seconds()).replace(".", ",") and GhostPlan.label_ok(String(keys[0]))
			and GhostPlan.label_ok(String(keys[1])) and delay.seconds_text() == "%.1f s" % delay.seconds())
	remove_machine(delay.cell)
	remove_machine(blinker.cell)


# ------------------------------------------------------------------ ТЕЛЕФОН

func _touch() -> void:
	var blinker: MachineBase = _put("Blinker")
	var hint: String = blinker.logic_hint()
	var tail: String = HUD.touch_tail(hint)
	UI.touch_on = true
	var plate: String = hud._touch_hint(hud._pickup_with(hint, blinker))
	UI.touch_on = false
	ok("телефон: хвост кнопки «Pick up» у мигалки — без слов мыши: «%s»" % plate,
			tail != "" and not tail.to_lower().contains("click") and plate.begins_with("Pick up: Blinker") and not has_cyrillic(plate))
	remove_machine(blinker.cell)
