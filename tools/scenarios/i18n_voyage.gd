extends ScenarioBase
## Язык игры, этап Л2с (docs/adr/0013-localization.md): котолёт по-английски (voyage.gd).
##  * карточка «Сейчас» на каждом шаге: брёвна, руда и слитки для склада (у ствола — жест мыши
##    и телефона), доска и сундук, груз на склад, поручения жителей, груз собран, ядро и дуга,
##    заправка с паузой и крепостью, небо над носом, рейса нет, садись, ждём всех, красная
##    кнопка, отсчёт и полёт — текст, заголовок, строка под карточкой и счётчик по-английски,
##    текст карточки — не длиннее HUD.CARD_WORDS слов;
##  * почему мир закрыт и что держит красную кнопку (телескоп, бортовой компьютер, подсказка у
##    кнопки в кабине), ответы доски склада и кнопки — выбор цели, «построить», груза не
##    хватает: строка с подстановкой (Tr.pack), её переводит тот, кто читает; сервер одного
##    края (облёт) и соседние миры созвездия — тоже;
##  * строки всей команде — груз готов, котолёт собран, отсчёт и стоп, пауза заправки, итог
##    облёта, посадка в мире соседа — уведомлением по-английски;
##  * экран полёта и строка крепости;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"
## Сосед по созвездию. Название мира — из его карточки, это текст хозяина мира: его не переводят.
const NEAR: String = "near"
const NEAR_NAME: String = "Starfall Hill"
## Вещи рюкзака, от которых зависит шаг склада: их число ставим на каждый шаг и потом возвращаем.
const BAG_IDS: Array = [IDs.I.STORAGE, IDs.I.CHEST, IDs.I.LOG, IDs.I.COPPER_INGOT, IDs.I.COPPER_ORE]
## Ник героя на время сценария: он попадает в итог облёта, а проверка ищет кириллицу.
const NICK: String = "Murzik"

var _notes: PackedStringArray = PackedStringArray()
var _bad: PackedStringArray = PackedStringArray()
var _bag0: Dictionary = {}
var _spot: Vector2i = Vector2i(-1, -1)
var _chest: Chest = null
var _cab: RocketCabin = null
var _button: Dictionary = {}
var _built: bool = true
var _nick0: String = ""


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	await wait(0.3)
	var v: Voyage = Game.voyage
	_spot = _flat_cell()
	ok("у мира есть котолёт и ровное место для склада", v != null and _spot.x >= 0, str(_spot))
	if v == null or _spot.x < 0:
		finish()
		return
	for id in BAG_IDS:
		_bag0[id] = player.inv.count_of(id)
		# Вещи склада — уже не новинка: первая находка говорит свою строку, а во втором проходе
		# её бы не было.
		player.inv.mark_seen(id)
	ok("доска склада и сундук рядом", MachineBase.place_machine("Storage", _spot)
			and MachineBase.place_machine("Chest", _spot + Vector2i(1, 0)))
	_chest = World.machines.get(_spot + Vector2i(1, 0)) as Chest
	await wait(0.3)
	v._recount()
	ok("склад считает, цель — «Снег»", _chest != null and v.board_cell == _spot and v.target_biome() == Biomes.SNOW,
			"%s %s" % [str(v.board_cell), v.target_biome()])
	if _chest == null:
		finish()
		return
	_cab = RocketCabin.new()
	add_child(_cab)
	_cab.build_cabin(null)
	for it in _cab.items:
		if String(it["kind"]) == "button":
			_button = it
	_nick0 = player.nick
	player.nick = NICK
	Game.notification.connect(_on_note)
	var ru: Dictionary = _lines()
	ok("котолёт собрался на площадке у склада", _built)
	_check_ru(ru)
	Tr.set_language(EN, false)
	var en: Dictionary = _lines()
	_check(ru, en)
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки те же", back == ru, _diff(ru, back))
	Game.notification.disconnect(_on_note)
	player.nick = _nick0
	_cab.queue_free()
	for c in [_spot, _spot + Vector2i(1, 0)]:
		remove_machine(c)
	v.reset_world()
	finish()


## Все строки котолёта. Ключ — «что/случай». Без кадров между шагами: поля котолёта ставим
## руками, и хост не успевает пересчитать их сам (Voyage.TICK) — каждый шаг тот, что задан.
func _lines() -> Dictionary:
	var out: Dictionary = {}
	var v: Voyage = Game.voyage
	_notes.clear()
	_store_steps(v, out)
	_answers(v, out)
	_rocket_steps(v, out)
	_links(v, out)
	_lap(v, out)
	_tidy(v)
	for i in _notes.size():
		out["команде/%d" % i] = _notes[i]
	return out


## Склад до котолёта: карточка груза на складе и шаги склада по рюкзаку героя.
func _store_steps(v: Voyage, out: Dictionary) -> void:
	var card: Dictionary = v.card(true)
	_card_lines(out, "карточка/груз", card)
	var title: String = String(card.get("title", ""))
	var at: Vector2 = World.cell_to_world(_spot)
	var steps: Array = [
		["склад/доску поставить", IDs.I.STORAGE, {IDs.I.STORAGE: 1}],
		["склад/брёвна", IDs.I.STORAGE, {}],
		["склад/руда", IDs.I.STORAGE, {IDs.I.LOG: 99}],
		["склад/слиток", IDs.I.STORAGE, {IDs.I.LOG: 99, IDs.I.COPPER_ORE: 99}],
		["склад/доску сделать", IDs.I.STORAGE, {IDs.I.LOG: 99, IDs.I.COPPER_INGOT: 99}],
		["склад/сундук сделать", IDs.I.CHEST, {IDs.I.COPPER_INGOT: 99}],
		["склад/сундук поставить", IDs.I.CHEST, {IDs.I.CHEST: 1}],
	]
	for step in steps:
		_bag(step[2])
		_card_lines(out, String(step[0]), v._store_item_card(int(step[1]), at, title), false)
	_bag({})
	var tree: Plant = v._nearest_log_plant(player.global_position)
	if tree != null:
		var keep_pos: Vector2 = player.global_position
		var keep_touch: bool = UI.touch_on
		player.global_position = tree.reach_point()
		UI.touch_on = false
		_card_lines(out, "склад/у ствола", v._store_item_card(IDs.I.STORAGE, at, title), false)
		UI.touch_on = true
		_card_lines(out, "склад/у ствола, телефон", v._store_item_card(IDs.I.STORAGE, at, title), false)
		UI.touch_on = keep_touch
		player.global_position = keep_pos
	_bag(_bag0)


## Ответы доски склада и кнопки до котолёта и почему мир закрыт. Строки с подстановкой —
## Tr.pack: их переводит тот, кто читает (здесь — Tr.shown, как окно склада и уведомление).
func _answers(v: Voyage, out: Dictionary) -> void:
	out["ответ/груза не хватает"] = Tr.shown(v.build_rocket(player))
	out["ответ/цель — Снег"] = Tr.shown(v.pick_target(player, Biomes.SNOW))
	out["ответ/нельзя — по порядку"] = Tr.shown(v.pick_target(player, Biomes.HELL))
	out["закрыт/мы здесь"] = Tr.shown(v.locked_reason(Biomes.MEADOW))
	v.visited = PackedStringArray([Biomes.MEADOW, Biomes.SNOW])
	out["закрыт/помоги котикам"] = Tr.shown(v.locked_reason(Biomes.MUSHROOM))
	out["телескоп/закрыт"] = UI.telescope.status_line(Biomes.MUSHROOM)
	_card_lines(out, "карточка/поручения", v._village_card(Biomes.MUSHROOM))
	v.visited = PackedStringArray([Biomes.MEADOW])
	v.target = ""
	v._recount()
	out["бортовой компьютер/собирается"] = UI.telescope.cabin_line()
	# Груз в сундук склада: «Груз готов!» всей команде, карточка зовёт строить.
	for id in v.cargo_need:
		_chest.receive_item(int(id), int(v.cargo_need[id]))
	v._recount()
	_card_lines(out, "карточка/груз собран", v.card(true))
	var said: String = Tr.shown(v.build_rocket(player))
	_built = said == "" and v.rocket != null and _built
	if said != "":
		out["ответ/построить"] = said
	v.rocket_build = 1.0
	out["ответ/уже загружен"] = Tr.shown(v.build_rocket(player))


## Котолёт стоит, груз в трюме: ядро, дуга, заправка, небо, садись, ждём, кнопка, отсчёт, полёт.
func _rocket_steps(v: Voyage, out: Dictionary) -> void:
	if v.rocket == null:
		return
	v.fort = 45
	v.fort_level = 1
	v.fuel = 0.0
	v.fueling = false
	v.core_near = false
	# Сколько дуг нужно, бак считает на своём такте (_tick_fuel): до него здесь лежало бы
	# число прошлого сценария того же прогона. Цель — «Снег», он ещё не открыт.
	v.arcs_need = Game.arc_need_count()
	v.arcs_have = 0
	_card_lines(out, "карточка/ядро", v.card(true))
	out["кнопка/бак пуст"] = Tr.shown(v.launch_block())
	v.core_near = true
	_card_lines(out, "карточка/дуга", v.card(true))
	v.fueling = true
	v.fuel = 0.35
	v.fuel_paused = true
	_card_lines(out, "карточка/заправка, дуги погасли", v.card(true))
	v.arcs_have = v.arcs_need
	v.rocket_hp = 12.0
	_card_lines(out, "карточка/заправка, щит", v.card(true))
	# Клиент: хост уже насчитал врага, а сам враг ещё не доехал.
	v.raiders_near = 1
	_card_lines(out, "карточка/заправка, пауза", v.card(true))
	v.raiders_near = 0
	var foe: NinjaCat = NinjaCat.create(World.cell_to_world(v.rocket_cell), 7)
	World.add_world_node(foe)
	_card_lines(out, "карточка/заправка, враг у котолёта", v.card(true))
	foe.free()
	v.rocket_hp = Voyage.ROCKET_HP
	v.fuel_paused = false
	_card_lines(out, "карточка/заправка", v.card(true))
	out["кнопка/заправляется"] = Tr.shown(v.launch_block())
	out["крепость"] = v.fort_text()
	# Ядра рядом нет — заправка встаёт на паузу: «у ядра погасли дуги!» всей команде.
	v.fuel = 0.5
	v._tick_fuel(0.0)
	v.fueling = false
	v.fuel_paused = false
	v.fuel = 1.0
	# Над носом блок — неба нет.
	var nose: Vector2i = Vector2i(v.rocket_cell.x, v.rocket_cell.y - Rocket.H_TILES)
	var was_tile: int = World.get_tile_v(nose)
	World.set_tile(nose.x, nose.y, IDs.T.STONE)
	_card_lines(out, "карточка/небо", v.card(true))
	out["кнопка/небо"] = Tr.shown(v.launch_block())
	World.set_tile(nose.x, nose.y, was_tile)
	_card_lines(out, "карточка/садись", v.card(true))
	# Свой герой в кабине (поле дома ставим на миг — без кадра): ждём друга, потом все на борту.
	player.house = v.rocket
	v.aboard_n = 1
	v.alive_n = 2
	v.waiting_for = Voyage.WAIT_ANON
	_card_lines(out, "карточка/ждём всех", v.card(true))
	out["кнопка/ждём"] = Tr.shown(v.launch_block())
	out["кабина/кнопка, ждём"] = _cab.hint_at(_cab.item_pos(_button))
	v.alive_n = 1
	_card_lines(out, "карточка/кнопка", v.card(true))
	v.countdown = 7.2
	_card_lines(out, "карточка/отсчёт", v.card(true))
	v.countdown = -1.0
	player.house = null
	# Красная кнопка: летим — отсчёт всей команде; ещё раз — стоп.
	v.aboard[1] = true
	var go: String = Tr.shown(v.request_launch(player))
	if go != "":
		out["кнопка/пуск"] = go
	v.request_launch(player)
	v.aboard.clear()
	v.flight = 1.0
	_card_lines(out, "карточка/полёт", v.card(true))
	out["экран полёта/летим"] = v.flight_line(1.0)
	v._await_snapshot = true
	out["экран полёта/садимся"] = v.flight_line(Voyage.FLIGHT_TIME + 1.0)
	v._await_snapshot = false
	v._hop = {"to": Biomes.SNOW, "after": true}
	out["экран полёта/к котику"] = v.flight_line(1.0)
	v._hop = {}
	v.flight = -1.0


## Соседние миры созвездия (папка миров, как в сценарии port): в биомы Мурры отсюда не летают;
## мир соседа спит — рейса нет; сосед на связи — нужен билет.
func _links(v: Voyage, out: Dictionary) -> void:
	Links.forced = true
	Links.configure("user://links_i18n_voyage_%d/" % OS.get_process_id(), "glade")
	Links.wipe()
	_neighbor(Links.ALIVE_STALE + 5.0)   # карточка давняя — мир спит
	out["закрыт/соседние миры"] = Tr.shown(v.locked_reason(Biomes.SNOW))
	out["ответ/цель — мир соседа, спит"] = Tr.shown(v.pick_target(player, Voyage.LINK + NEAR))
	if v.rocket != null:
		var keep: String = v.loaded_for
		v.loaded_for = Voyage.LINK + NEAR
		out["кнопка/мир спит"] = Tr.shown(v.launch_block())
		_card_lines(out, "карточка/рейса нет", v.card(true))
		v.loaded_for = ""
		_neighbor(-600.0)
		out["кнопка/нужен билет"] = Tr.shown(v.launch_block())
		out["кабина/кнопка, нужен билет"] = _cab.hint_at(_cab.item_pos(_button))
		v.loaded_for = keep
	_neighbor(-600.0)
	out["ответ/цель — мир соседа"] = Tr.shown(v.pick_target(player, Voyage.LINK + NEAR))
	v._bag_note_said = false
	v._say_link_landing(NEAR_NAME)
	Links.wipe()
	Links.configure("", "")
	Links.forced = false
	v.target = ""
	v._recount()


## Карточка мира соседа в папке созвездия; age — сколько секунд назад он отметился живым.
func _neighbor(age: float) -> void:
	var card: Dictionary = {"id": NEAR, "name": NEAR_NAME, "biome": Biomes.SNOW, "port": 24652,
			"addrs": ["near.example.org:31337"], "t": Time.get_unix_time_from_system() - age,
			"players": 0, "max": 8, "proto": Net.PROTO}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Links.dir + "worlds"))
	var f: FileAccess = FileAccess.open(Links.dir + "worlds/%s.json" % NEAR, FileAccess.WRITE)
	f.store_string(JSON.stringify(card))
	f.close()
	Links.neighbors(true)
	Game.voyage._recount()


## Сервер одного края (выделенный, без вселенной и созвездия): котолёт облетает свою планету.
func _lap(v: Voyage, out: Dictionary) -> void:
	Net.dedicated = true
	v._recount()
	_card_lines(out, "облёт/карточка", v.card(true))
	out["облёт/закрыт"] = Tr.shown(v.locked_reason(Biomes.SNOW))
	out["облёт/цель"] = Tr.shown(v.pick_target(player, Biomes.MEADOW))
	out["облёт/экран, туда"] = v.flight_line(1.0)
	out["облёт/экран, обратно"] = v.flight_line(Voyage.SWAP_AT + 1.0)
	if v.rocket != null:
		out["облёт/кнопка, трюм пуст"] = Tr.shown(v.launch_block())
		v.loaded_for = Biomes.MEADOW
		v.aboard_n = 0
		out["облёт/кнопка, садитесь"] = Tr.shown(v.launch_block())
		v.aboard[1] = true
		var pages: Array = Tech.read_chapters.duplicate()
		v._lap_done()
		Tech.read_chapters = pages   # письмо с облёта на каждом языке одно и то же
		v.aboard.clear()
	Net.dedicated = false
	v.target = ""
	v._recount()


## Котолёт прочь, склад пуст, рюкзак как был: следующий проход начинает с того же места.
func _tidy(v: Voyage) -> void:
	v.rocket_cell = Vector2i(-1, -1)
	v._sync_rocket_node()
	v.loaded_for = ""
	v.target = ""
	v.fuel = 0.0
	v.fueling = false
	v.fuel_paused = false
	v.rocket_hp = Voyage.ROCKET_HP
	v.countdown = -1.0
	v.flight = -1.0
	v.aboard.clear()
	v.aboard_n = 0
	v.alive_n = 1
	v.waiting_for = ""
	v.fort = 0
	v.fort_level = 0
	v.visited = PackedStringArray([Biomes.MEADOW])
	for s in _chest.slots:
		if not s.is_empty():
			s.take(s.count)
	_bag(_bag0)
	v._recount()


## Строки карточки шага: текст и заголовок — как их покажет HUD (tr), строка под карточкой и
## счётчик HUD показывает как есть.
func _card_lines(out: Dictionary, key: String, card: Dictionary, with_title: bool = true) -> void:
	out[key] = tr(String(card.get("text", "")))
	if with_title and String(card.get("title", "")) != "":
		out[key + ", заголовок"] = tr(String(card.get("title", "")))
	if String(card.get("detail", "")) != "":
		out[key + ", строка"] = String(card.get("detail", ""))
	if String(card.get("counter", "")) != "":
		out[key + ", счётчик"] = String(card.get("counter", ""))


## Рюкзак героя: сколько каких вещей склада в нём лежит (остальные из BAG_IDS — ноль).
func _bag(counts: Dictionary) -> void:
	for id in BAG_IDS:
		var have: int = player.inv.count_of(id)
		var want: int = int(counts.get(id, 0))
		if have > want:
			player.inv.remove_id(id, have - want)
		elif want > have:
			player.inv.add(id, want - have)


## По-русски — те же строки, что были до перевода.
func _check_ru(ru: Dictionary) -> void:
	ok("по-русски строки прежние: «%s», «%s»" % [ru.get("ответ/нельзя — по порядку"), ru.get("кнопка/ждём")],
			String(ru.get("карточка/груз", "")) == "Собери груз · Бревно"
			and String(ru.get("ответ/нельзя — по порядку", "")) == "Туда пока нельзя: сначала открой края по порядку."
			and String(ru.get("ответ/цель — Снег", "")).begins_with("Летим в «Снег»! Груз: бревно ")
			and String(ru.get("кнопка/ждём", "")) == "На борту 1 из 2 — ждём: друга."
			and String(ru.get("кнопка/мир спит", "")) == "Мир «%s» сейчас спит — рейса пока нет." % NEAR_NAME
			and String(ru.get("карточка/заправка, пауза, строка", "")) == "заправка 35% — пауза! · крепость 45 — Деревянный форт")


## По-английски каждая строка — без кириллицы и не та, что по-русски; текст карточки влезает в
## HUD.CARD_WORDS слов.
func _check(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, line])
	ok("котолёт (%d строк) — по-английски, без кириллицы" % en.size(), _bad.is_empty() and en.size() >= 60 and en.size() == ru.size(),
			" | ".join(_bad.slice(0, 6)))
	var long: PackedStringArray = PackedStringArray()
	for key in en:
		var k: String = String(key)
		if (k.begins_with("карточка/") or k.begins_with("склад/") or k.begins_with("облёт/карточка")) and not k.contains(", "):
			if String(en[key]).split(" ", false).size() > HUD.CARD_WORDS:
				long.append("%s: «%s»" % [k, en[key]])
	ok("текст карточки по-английски — не длиннее %d слов" % HUD.CARD_WORDS, long.is_empty(), " | ".join(long))
	ok("причины: «%s», «%s»" % [en.get("ответ/нельзя — по порядку"), en.get("кнопка/мир спит")],
			String(en.get("ответ/нельзя — по порядку", "")) == "Can't go there yet: open the lands in order first."
			and String(en.get("кнопка/мир спит", "")) == "No flight to world “%s” right now (asleep)." % NEAR_NAME
			and String(en.get("кнопка/ждём", "")) == "1 of 2 aboard — waiting for: a friend."
			and String(en.get("кабина/кнопка, ждём", "")) == "1 of 2 aboard — waiting for: a friend."
			and String(en.get("закрыт/помоги котикам", "")) == "help the kitties of this land: tasks 0/%d" % Biomes.TASKS_TO_OPEN)
	ok("ответ доски: «%s»" % en.get("ответ/цель — мир соседа, спит"),
			String(en.get("ответ/цель — Снег", "")).begins_with("Flying to “Snow”! Cargo: log ")
			and String(en.get("ответ/цель — мир соседа, спит", "")).begins_with("Flying to world “%s”! Ticket: " % NEAR_NAME)
			and String(en.get("ответ/цель — мир соседа, спит", "")).ends_with(". No flight right now (asleep).")
			and String(en.get("ответ/груза не хватает", "")).begins_with("Not enough cargo: log 0/"))
	ok("карточка: «%s», «%s» — «%s»" % [en.get("карточка/дуга"), en.get("карточка/заправка, пауза"), en.get("карточка/заправка, пауза, строка")],
			String(en.get("карточка/груз", "")) == "Gather cargo · Log"
			and String(en.get("карточка/заправка, пауза", "")) == "Defend the catcopter!"
			and String(en.get("карточка/заправка, пауза, строка", "")) == "refuelling 35% — paused! · fortress 45 — Wooden Fort"
			and String(en.get("карточка/заправка, щит", "")) == "The catcopter shield is growing"
			and String(en.get("карточка/заправка, враг у котолёта", "")) == "Shoo everyone away from the catcopter!"
			and String(en.get("карточка/заправка, враг у котолёта, строка", "")) == "refuelling 35% — paused! · shield 12/100"
			and String(en.get("карточка/дуга", "")) == "Craft a burner"
			and String(en.get("карточка/полёт", "")) == "Catcopter in flight"
			and String(en.get("карточка/груз, заголовок", "")) == "Catcopter → “Snow”"
			and String(en.get("облёт/карточка, заголовок", "")) == "Catcopter: flight around the planet")
	ok("экран полёта и крепость: «%s», «%s»" % [en.get("экран полёта/летим"), en.get("крепость")],
			String(en.get("экран полёта/летим", "")) == "Flying to “Snow”…"
			and String(en.get("экран полёта/садимся", "")) == "Landing…"
			and String(en.get("облёт/экран, обратно", "")) == "Heading back home…"
			and String(en.get("крепость", "")) == "fortress 45 — Wooden Fort")
	var notes: PackedStringArray = PackedStringArray()
	for key in en:
		if String(key).begins_with("команде/"):
			notes.append(String(en[key]))
	ok("всей команде: %d строк — «%s»" % [notes.size(), " | ".join(notes.slice(0, 3))], notes.has("Countdown stopped.")
			and notes.has("Flying to “Snow”! 10… 9… 8…")
			and notes.has("Refuelling paused: the core's arcs went out!")
			and notes.has("Landing! This is world “%s”: meadows, cherry blossoms and Murgrad." % NEAR_NAME)
			and _has_prefix(notes, "The flight around the planet is over! Aboard were: ")
			and _has_prefix(notes, "The cargo is ready! Go to the storage board"))


func _has_prefix(lines: PackedStringArray, prefix: String) -> bool:
	for line in lines:
		if line.begins_with(prefix):
			return true
	return false


## Ровное место для склада и площадки котолёта (как в сценарии rocket).
func _flat_cell() -> Vector2i:
	var bx: int = World.beacon_cell.x
	for dx in range(20, 120):
		for side in [1, -1]:
			var x: int = bx + side * dx
			var g: int = World.surface[x]
			var flat: bool = true
			for c in range(x - 3, x + 8):
				if World.surface[clampi(c, 0, World.W - 1)] != g:
					flat = false
					break
			if not flat:
				continue
			var ok_air: bool = true
			for c in range(x - 3, x + 8):
				for dy in range(1, 16):
					if World.get_tile(c, g - dy) != IDs.T.AIR or World.machines.has(Vector2i(c, g - dy)):
						ok_air = false
			if ok_air and World.is_solid_cell(Vector2i(x, g)):
				return Vector2i(x, g - 1)
	return Vector2i(-1, -1)


func _on_note(note: String, _color: Color) -> void:
	_notes.append(note)


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	for key in b:
		if not a.has(key):
			out.append("%s: нет → «%s»" % [key, b[key]])
	return " | ".join(out.slice(0, 4))
