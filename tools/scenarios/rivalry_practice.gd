extends "res://tools/scenarios/rivalry_pond.gd"
## Сравниваем учебный пруд с реальными выплатами рыбака игрока, без подмены счёта.


func run() -> void:
	_model_economy()
	Game.fish_in_scenario = true
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	Game.rivalry_pilot = true
	_owner = WormPets.uid_of(player)
	_make_pond()
	if _rod == null or _pail == null:
		finish()
		return
	_change_pond(4)
	# Пруд обмелел — лишняя рыба уходит не сразу; учебному сравнению нужен пруд, где её ровно на четыре места.
	_rod.body()["fish"] = minf(float(_rod.body()["fish"]), 4.0)
	_rod._look()
	ok("в маленьком пруду есть только четыре места для рыбок", _rod.body().get("cap") == 4)
	_choose_opponent()
	ok("наняли настоящего рыбака", Workers.try_hire(player, _rod.global_position).contains("ловит рыбу") and _rod.worker > 0)
	_new_day()
	ok("первый рассвет только открывает общее окно, без задних начислений", Game.rivalry.practice.measuring
			and Game.rivalry.practice.samples.is_empty())
	for shift in FarmRivalry.WINDOW:
		var opening: int = _pail.fish
		_play_full_shift()
		# В первой смене рыбак вытащил вторую рыбу до заката и сдаёт её перед сном.
		var expected: int = 2 if shift == 0 else 1
		ok("маленький пруд: улов до заката оплачен один раз в смене %d" % (shift + 1),
				Game.rivalry.received == expected and _pail.fish == opening + expected - Balance.WORKER_PAY
				and Game.rivalry.fishing_pay == Balance.WORKER_PAY, str(Game.rivalry.received))
		_new_day()
		if shift < FarmRivalry.WINDOW - 1:
			ok("неполное окно Снежка не выдаёт места", _entries().is_empty()
					and Game.rivalry.practice.samples.size() == shift + 1)
	var starting_score: int = int(Game.rivalry.result.get("score", 0))
	var target_score: int = int(Game.rivalry.practice_result.get("score", 0))
	ok("одна рыбка до зарплаты оставляет игрока вторым, а Снежок не получает награды из мира",
			starting_score > 0 and target_score > starting_score and _first_is(false)
			and Game.rivalry.result.get("net") == 0, "%d / %d" % [starting_score, target_score])
	ok("для малого пруда подсказка объясняет, почему больший пруд окупается не сразу",
			_has_text("Попробуй пруд побольше"))
	var profile: int = Profile.read_fish()
	var funds: int = _pail.fish
	var dawn_income: int = 0
	var net: int = 0
	var had_tie: bool = false
	var reached_top: bool = false
	var catch_history: PackedStringArray = []
	_change_pond(12)
	ok("расширение увеличило вместимость, но само не добавило рыбок или очков", _rod.body().get("cap") == 12
			and Fishery.count(_rod.body()) <= 4 and _first_is(false))
	for shift in FarmRivalry.WINDOW + 4:
		var before: int = _pail.fish
		var before_dawn: Array = _entries()
		_play_full_shift()
		var caught: int = Game.rivalry.received
		var pay: int = Game.rivalry.fishing_pay
		catch_history.append(str(caught))
		ok("расширенный пруд: выплата и зарплата без надбавок, смена %d" % (shift + 1),
				caught >= 1 and pay == Balance.WORKER_PAY and _pail.fish == before + caught - pay, str(caught))
		ok("улов до рассвета не переставляет кружки сам по себе", before_dawn == _entries())
		net += caught - pay
		_new_day()
		dawn_income += int(Game.dawn_paid.get(player.peer_id, 0))
		var entries: Array = _entries()
		if entries.size() == 2 and entries[0]["score"] == entries[1]["score"]:
			had_tie = had_tie or (entries[0]["place"] == 1 and entries[1]["place"] == 1)
		if _first_is(true) and Game.rivalry.has_badge(FarmRivalry.BADGE_SELF_FUNDED):
			reached_top = true
			break
	ok("при равных результатах оба получили первое место", had_tie, "уловы: %s" % ", ".join(catch_history))
	ok("устойчивый оплаченный улов поднимает игрока на первое место без приза в кошелёк",
			reached_top and int(Game.rivalry.result.get("score", 0)) > target_score
			and int(Game.rivalry.result.get("score", 0)) > int(Game.rivalry.practice_result.get("score", 0))
			and _pail.fish == funds + net and Profile.read_fish() == profile + dawn_income,
			"%s / %d; чистый улов %d; уловы: %s" % [str(Game.rivalry.result.get("score")), target_score, net, ", ".join(catch_history)])
	ok("обгон произошёл без завершения игры; личный рекорд и значок сохранены",
			Game.rivalry.best == Game.rivalry.result.get("score") and Game.rivalry.has_badge(FarmRivalry.BADGE_SELF_FUNDED))
	_check_practice_layout()
	_check_truce()
	_check_persistence()
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	finish()


func _choose_opponent() -> void:
	var journal: JournalPanel = UI.journal
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	ok("пока ярмарка закрыта, сосед не навязывается", not Game.set_rivalry_practice_enabled(true)
			and not journal._block("rivalry_practice").has_area() and not Game.rivalry.practice.enabled)
	Game.set_rivalry_enabled(true)
	_new_day()
	_new_day()  # Старая полная смена игрока не должна войти в сравнение.
	journal.refresh_board()
	var mode: Vector2 = journal._block("rivalry_practice").get_center()
	_tap_button(journal, mode, mode, true)
	ok("свайп не выбирает соперника", not Game.rivalry.practice.enabled)
	var stage: int = Game.objective_stage
	_tap_button(journal, mode, mode)
	ok("тап включает только Снежка, не сбрасывая свою строку или цель", Game.rivalry.practice.enabled
			and Game.rivalry.samples.size() == 1 and _entries().is_empty() and journal.visible and Game.objective_stage == stage)
	var saved: Dictionary = Game.save_state()
	Game.load_state(saved)
	ok("добровольный выбор до первого общего рассвета сохраняется", Game.rivalry.practice.enabled
			and not Game.rivalry.practice.measuring and Game.rivalry.practice.samples.is_empty())
	journal.close()


func _change_pond(width: int) -> void:
	# Та же удочка и тот же запас рыбок: меняем только объём воды в чаше.
	for dx in range(1, 13):
		for dy in [1, 2]:
			var cell: Vector2i = _rod.cell + Vector2i(dx, dy)
			if dx <= width:
				World.set_tile(cell.x, cell.y, IDs.T.AIR)
				World.set_fluid(cell, World.FLUID_MAX)
			else:
				World.set_fluid(cell, 0)
				World.set_tile(cell.x, cell.y, IDs.T.STONE)
	_rod._look()


func _play_full_shift() -> void:
	# Секунды смены без ожидания кадров: настоящая удочка сама отрабатывает ходки и выплаты.
	for second in int(Balance.PLAY_CYCLE):
		Game.time_of_day = Game.play_phase(float(second))
		_rod._process(1.0)
		Fishery.tick(Balance.DAY_LENGTH / Balance.PLAY_CYCLE)


func _entries() -> Array:
	return FarmBoard.build(player).get("rivalry", [])


func _first_is(own: bool) -> bool:
	var entries: Array = _entries()
	return entries.size() == 2 and bool(entries[0]["self"]) == own and entries[0]["place"] == 1 \
			and entries[1]["place"] == 2 and entries[0 if not own else 1]["name"] == Tr.s("Снежок")


func _model_economy() -> void:
	var practice := FarmRivalry.PondPractice.new()
	practice.enabled = true
	practice.dawn(false, FarmRivalry.WINDOW, FarmRivalry.CELL_REACH)
	var terrain: PackedByteArray = World.tiles.duplicate()
	var fish_map: Array = Game.waters.duplicate(true)
	var funds: int = Profile.read_fish()
	var sample_ok: bool = true
	for shift in 30:
		practice.dawn(true, FarmRivalry.WINDOW, FarmRivalry.CELL_REACH)
		var sample: Dictionary = practice.samples.back()
		sample_ok = sample_ok and sample["fish"] >= 1 and sample["fish"] <= 3 and sample["pay"] == Balance.WORKER_PAY \
				and practice.bank <= Balance.PAIL_CAP and practice.stock >= 1.0 and practice.stock <= float(practice.capacity())
	ok("учебный пруд платит зарплату и не истощается за 30 смен", sample_ok
			and practice.samples.size() == FarmRivalry.WINDOW and FarmRivalry.evaluate(practice.samples).get("area", 0) > 0)
	ok("учебная модель не трогает клетки, настоящие водоёмы и кошелёк", World.tiles == terrain
			and Game.waters == fish_map and Profile.read_fish() == funds)
	var short_shift := FarmRivalry.PondPractice.new()
	short_shift.enabled = true
	short_shift.dawn(false, FarmRivalry.WINDOW, FarmRivalry.CELL_REACH, 0.25)
	short_shift.dawn(true, FarmRivalry.WINDOW, FarmRivalry.CELL_REACH, 0.25)
	ok("короткие сутки мира сокращают рабочую смену и улов соперника",
			short_shift.samples.back()["fish"] == 1 and short_shift.bank == 2 and short_shift.samples.back()["pay"] == Balance.WORKER_PAY)
	practice.bank = 0
	var stock: float = practice.stock
	practice.dawn(true, FarmRivalry.WINDOW, FarmRivalry.CELL_REACH)
	ok("без зарплаты учебный рыбак не ловит, запас только растёт", practice.samples.back()["fish"] == 0
			and practice.samples.back()["pay"] == 0 and practice.samples.back()["cells"].is_empty() and practice.stock > stock)


func _check_practice_layout() -> void:
	var journal: JournalPanel = UI.journal
	var old_touch: bool = UI.touch_on
	var old_canvas: Vector2 = UI.force_canvas
	var old_scale: float = UI.ui_scale
	var old_language: String = Tr.language()
	for language in LANGS:
		Tr.set_language(language, false)
		for screen in [[Vector2(1280, 720), false, 1.0], [Vector2(1600, 720), true, 1.5],
				[Vector2(720, 1600), true, 2.0], [Vector2(960, 540), true, 2.0]]:
			UI.force_canvas = screen[0]
			UI.touch_on = screen[1]
			UI.ui_scale = screen[2]
			journal.open()
			journal.show_page(JournalPanel.PAGE_FARM)
			journal.refresh_board()
			journal._lay_key = []
			var control: Rect2 = journal._block("rivalry_practice")
			var entry: Rect2 = journal._block("rivalry_toggle")
			var list: Rect2 = journal._block("rows")
			var strip: Rect2 = journal._block("rivals")
			var title: String = Tr.s("Снежок")
			var font: Font = ThemeDB.fallback_font
			var fs: int = UI.FONT["small"]
			var mode_w: float = maxf(font.get_string_size(Tr.s("Со Снежком"), 0, -1, fs).x,
					font.get_string_size(Tr.s("С рекордом"), 0, -1, fs).x)
			var cards: Array[Dictionary] = journal.rivalry_cards()
			var rival_fits: bool = false
			for card in cards:
				if not bool(card["entry"]["self"]):
					var width: float = font.get_string_size(title + str(card["entry"]["score"]), 0, -1, fs).x
					rival_fits = card["entry"]["name"] == title and width <= (card["rect"] as Rect2).size.x - 45.0
			ok("%s %s: два читаемых места, кнопки не перекрывают строки" % [language, str(screen[0])],
					cards.size() == 2 and rival_fits and mode_w <= control.size.x - 12.0
					and control.size.y >= (44.0 if UI.touch_on else 36.0)
					and journal._pr.encloses(control) and not control.intersects(entry) and not control.intersects(list)
					and not strip.intersects(control) and not strip.intersects(entry) and not strip.intersects(list))
	journal.close()
	Tr.set_language(old_language, false)
	UI.touch_on = old_touch
	UI.force_canvas = old_canvas
	UI.ui_scale = old_scale


func _check_truce() -> void:
	var neighbour: Node2D = World.yard_neighbour
	ok("у Пушка доступен разговор", is_instance_valid(neighbour))
	if not is_instance_valid(neighbour):
		return
	player.global_position = neighbour.global_position
	player.vel = Vector2.ZERO
	Game.neighbour_talk(player)
	player.inv.add(IDs.I.APPLE, 1)
	Game.neighbour_talk(player)
	Game.set_yard_truce_enabled(true)
	var standing: Array = _entries()
	var model: Dictionary = Game.rivalry.save_state()
	var board: PackedByteArray = World.tiles.duplicate()
	var balance: int = _pail.fish
	player.inv.add(IDs.I.LOG, Game.YardTruce.REPAIR_LOGS)
	var started: bool = Game.yard_truce_action("reserve") and Game.yard_truce_action("flip")
	ok("ссора не рвёт обещание и не меняет работающий пруд или места", started and Game.yard_truce.reserved
			and _entries() == standing and Game.rivalry.save_state() == model and World.tiles == board and _pail.fish == balance)
	ok("и после ремонта у Пушка места те же", Game.yard_truce_action("settle") and _entries() == standing)


func _check_persistence() -> void:
	var trial: Dictionary = Game.rivalry.save_state()
	var saved: Dictionary = Save.decode(Save.encode({"game": Game.save_state()}))
	if not saved.has("game"):
		ok("сохранение читается", false)
		return
	Game.load_state(saved["game"])
	ok("сохранение вернуло место, запас пруда, зарплаты и общий замер", Game.rivalry.save_state() == trial and _first_is(true))
	Away.apply(Balance.DAY_LENGTH)
	Game.rivalry.dawn(Game.day_number, _owner)
	ok("отдых и повтор рассвета ничего не начисляют", Game.rivalry.save_state() == trial)
	var old_role: int = Net.role
	Net.role = Net.Role.HOST
	ok("в сети не храним и не показываем учебного соседа", _entries().is_empty()
			and not Game.save_state().has("rivalry_pond") and not Game.set_rivalry_practice_enabled(false))
	Net.role = old_role
	Game.rivalry_pilot = false
	Game.load_state(saved["game"])
	ok("без флага окно не возобновляется и сохраняется только выбор и хозяйство соседа", _entries().is_empty()
			and Game.rivalry.practice.enabled and not Game.rivalry.practice.measuring
			and Game.rivalry.practice.samples.is_empty() and Game.rivalry.practice.stock == trial["practice"]["stock"])
	Game.rivalry_pilot = true
	Game.load_state(saved["game"])
	var best: int = Game.rivalry.best
	_new_day(true)
	ok("перемотка убирает места, не меняя личного рекорда или запаса соседа", _entries().is_empty()
			and Game.rivalry.practice.samples.is_empty() and Game.rivalry.best == best
			and Game.rivalry.practice.stock == trial["practice"]["stock"])
	Game.load_state(saved["game"])
	var switched: bool = Game.set_rivalry_practice_enabled(false)
	var entries: Array = _entries()
	ok("возврат к рекорду мгновенный, без потери своей статистики", switched and entries.size() == 2
			and Game.rivalry.best == best and Game.rivalry.samples.size() == FarmRivalry.WINDOW
			and entries.any(func(entry: Dictionary) -> bool: return entry["name"] == Tr.s("Рекорд")))
	Game.set_rivalry_practice_enabled(true)
	ok("повторный выбор не возвращает старого места и не переселяет рыбу", _entries().is_empty()
			and Game.rivalry.practice.stock == trial["practice"]["stock"])
	Game.set_rivalry_enabled(false)
	ok("выход из ярмарки скрывает соседа и снимает согласие на новый замер", not Game.rivalry.practice.enabled
			and not FarmBoard.build(player).has("rivalry_practice"))
