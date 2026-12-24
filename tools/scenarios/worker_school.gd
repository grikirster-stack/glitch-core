extends ScenarioBase
## Учёба работников (docs/workers.md, § 3 «Учёба»): рыбки из копилок учат котика. Площадка в небе над
## лагерем, постройки ставит код.
##  * звезда стоит WORKER_SKILL_PRICE, плата — из нескольких копилок сразу, рыбки на рассвет каждому
##    работнику (и сторожу) остаются; второй такой же тап и чужой двор — отказ;
##  * учёный ходит быстрее, рыбак спешит, только пока рыбы больше половины;
##  * мастеру ночь под белым лучом даром, остальным — за рыбку;
##  * звёзды идут за котиком: другое место, снятое место и очередь, сохранение, запись сети (место,
##    продавец, носильщик); файл без звёзд — ноль;
##  * доска хозяйства: строка «Научить» — кнопка, учат того, у кого звёзд меньше; рыбок мало — сколько не
##    хватает; все мастера — строки нет; тап по ней учит;
##  * совет на рассвете — раз в день и пока никто не учён (учит клиент — mp_workers);
##  * карточка «Сейчас»: дело стоит пять минут, рыбок хватает — «Научи работника», тап открывает доску на
##    строке «Научить»; рыбок мало, учить некого, кто-то уже учён — не зовёт; слова влезают на всех языках.

const FLOOR_W: int = 40
const PAIL_X: int = 8

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 14)
	_clear_yard()
	stand_at_cell(_o + Vector2i(PAIL_X + 2, 0))
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.waters_key = ""
	Fishery.ensure()
	await wait(0.3)
	_prices()
	_refusals()
	_speed()
	await _moves()
	_saves()
	_net()
	_board()
	await _tap()
	_tip()
	await _card()
	await _night()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

func _clear_yard() -> void:
	for x in range(_o.x - 3, _o.x + FLOOR_W + 3):
		for y in range(_o.y - 6, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), 0)
		for y in range(_o.y + 1, _o.y + 5):
			World.set_tile(x, y, IDs.T.STONE)


func _put(kind: String, x: int, dir: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, _o + Vector2i(x, 0), dir)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	return m


func _wipe() -> void:
	for c in World.machines.keys():
		if (c as Vector2i).x >= _o.x - 3 and (c as Vector2i).x < _o.x + FLOOR_W + 3 and (c as Vector2i).y <= _o.y + 4:
			var m = World.machines[c]
			if m is Workplace:
				(m as Workplace).worker = 0
			if m is FishPail:
				(m as FishPail).fish = 0
			remove_machine(c)
	Game.workers_waiting.clear()


func _hire(w: Workplace, name_i: int, stars: int = 0) -> void:
	w.take_worker(name_i, Game.day_number, w.cell, stars)
	w.state = Workplace.St.IDLE
	w._timer = 1000.0


func _pail(x: int, fish: int) -> FishPail:
	var p: FishPail = _put("Pail", x) as FishPail
	p.fish = fish
	return p


func _uid() -> int:
	return WormPets.uid_of(player)


func _teach(w: Workplace) -> Dictionary:
	return Workers.teach(player, Workers.school_arg(w))


# ------------------------------------------------------------------ ЦЕНА И ОТКАЗЫ

func _prices() -> void:
	var one: Workplace = _put("Basket", 1) as Workplace
	_hire(one, 9)
	# Цена восемь и рыбка на рассвет: девять рыбок в двух копилках, ни в одной столько нет.
	var a: FishPail = _pail(PAIL_X, 4)
	var b: FishPail = _pail(PAIL_X + 4, 5)
	var first: Dictionary = _teach(one)
	ok("звезда: восемь рыбок из двух копилок, рыбка на рассвет осталась", bool(first["ok"]) and one.skill == 1 and a.fish + b.fish == 1,
			"%s; осталось %d" % [Tr.shown(String(first["text"])), a.fish + b.fish])
	ok("о звезде сказано по имени и сколько она даёт", Tr.shown(String(first["text"])).contains("Лапка")
			and Tr.shown(String(first["text"])).contains("15 %"), Tr.shown(String(first["text"])))
	a.fish = 30
	b.fish = 30
	var paid: Array = []
	while not one.is_master() and paid.size() < 5:
		var had: int = FishPail.treasury(_uid())
		_teach(one)
		paid.append(had - FishPail.treasury(_uid()))
	ok("дальше — пятнадцать и двадцать пять, и котик — мастер", paid == [15, 25] and one.skill == 3 and one.is_master(), str(paid))
	ok("мастера учить нечему", Workers.school_price(one) == 0 and Workers.pupil([one]) == null
			and not bool(Workers.teach(player, 9 | (4 << 4))["ok"]) and one.skill == 3)
	_wipe()


func _refusals() -> void:
	var one: Workplace = _put("Basket", 1) as Workplace
	var guard: Workplace = _put("Guard", 4) as Workplace
	_hire(one, 0)
	_hire(guard, 1)
	var pail: FishPail = _pail(PAIL_X, Balance.WORKER_SKILL_PRICE[0] + 1)
	var said: Dictionary = _teach(one)
	ok("рыбка сторожу на рассвет — в запасе: одной не хватает — отказ, и рыбки целы", not bool(said["ok"]) and one.skill == 0
			and pail.fish == Balance.WORKER_SKILL_PRICE[0] + 1 and Tr.shown(String(said["text"])).contains("мало рыбок"), Tr.shown(String(said["text"])))
	pail.fish = 30
	var arg: int = Workers.school_arg(one)
	Workers.teach(player, arg)
	var again: Dictionary = Workers.teach(player, arg)
	ok("второй такой же тап вторую звезду не покупает", one.skill == 1 and not bool(again["ok"]) and pail.fish == 30 - Balance.WORKER_SKILL_PRICE[0],
			"звёзд %d, рыбок %d" % [one.skill, pail.fish])
	ok("сторож не учится", not bool(Workers.teach(player, Workers.school_arg(guard))["ok"]) and guard.skill == 0)
	one.owner_uid = _uid() + 77
	ok("чужого работника не научить", not bool(_teach(one)["ok"]) and one.skill == 1 and pail.fish == 30 - Balance.WORKER_SKILL_PRICE[0])
	_wipe()


# ------------------------------------------------------------------ БЫСТРЕЕ

func _speed() -> void:
	var basket: Workplace = _put("Basket", 1) as Workplace
	_hire(basket, 2)
	var trips: Array = []
	for stars in 4:
		basket.skill = stars
		basket._leave(13.0)
		trips.append(snappedf(basket._trip, 0.01))
	ok("ходка короче с каждой звездой: мастеру тринадцать секунд — девять", trips[0] == 13.0 and trips[1] < 12.0 and trips[2] < trips[1]
			and absf(float(trips[3]) - 9.0) < 0.1, str(trips))
	var rod: WorkRod = _put("Rod", 14) as WorkRod
	_hire(rod, 3, 3)
	rod.fish_cap = 10
	rod.fish_n = 6
	rod._leave(13.0)
	var many: float = rod._trip
	rod.fish_n = 5
	rod._leave(13.0)
	ok("рыбак спешит, только пока рыбы больше половины", absf(many - 9.0) < 0.1 and is_equal_approx(rod._trip, 13.0), "%.1f и %.1f" % [many, rod._trip])
	_wipe()


# ------------------------------------------------------------------ ЗВЁЗДЫ ИДУТ ЗА КОТИКОМ

func _moves() -> void:
	_pail(PAIL_X, 20)
	var a: Workplace = _put("Basket", 1) as Workplace
	var b: Workplace = _put("Basket", 4) as Workplace
	_hire(a, 4, 2)
	a.send_worker(b)
	ok("ушёл на другое место — звёзды с ним", a.skill == 0 and b.worker == 5 and b.skill == 2, "%d и %d" % [a.skill, b.skill])
	ok("табличка у учёного — со звёздами, у места без котика их нет", b.tag_name() == "%s ★★" % b.worker_name(), b.tag_name())
	var spare: Workplace = _put("Basket", 12) as Workplace
	b.dismantle()
	var moved: Workplace = spare if spare.worker > 0 else a
	ok("место сняли — перешёл на свободное, звёзды с ним", moved.worker == 5 and moved.skill == 2, moved.tag_name())
	(spare if moved == a else a).dismantle()
	moved.dismantle()
	await wait(0.2)
	ok("свободных мест нет — ждёт со звёздами", Workers.waiting_of(_uid()) == [[4, Game.day_number, 2]], str(Workers.waiting_of(_uid())))
	var file: Dictionary = Game.save_state()
	Game.load_state(file)
	ok("очередь со звёздами — в сохранении", Workers.waiting_of(_uid()) == [[4, Game.day_number, 2]], str(Workers.waiting_of(_uid())))
	var fresh: Workplace = _put("Basket", 1) as Workplace
	ok("новое место — пришёл со звёздами", fresh.worker == 5 and fresh.skill == 2 and Workers.waiting_of(_uid()).is_empty(), fresh.tag_name())
	fresh.lapse()
	ok("хозяин пропал — звёзды ждут его вместе с котиком", Workers.waiting_of(_uid()) == [[4, fresh.paid_day, 2]] and fresh.skill == 0,
			str(Workers.waiting_of(_uid())))
	Game.workers_waiting.clear()
	fresh.hire(player, 7)
	ok("новичок — без звёзд", fresh.worker == 8 and fresh.skill == 0)
	_wipe()


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func _saves() -> void:
	var w: Workplace = _put("Basket", 1) as Workplace
	_hire(w, 15, 3)
	var kept: Dictionary = w.save_state()
	w._release()
	w.load_state(kept)
	var back: bool = w.worker == 16 and w.skill == 3
	var old: Dictionary = kept.duplicate(true)
	(old["worker"] as Dictionary).erase("skill")
	w.load_state(old)
	var none: bool = w.worker == 16 and w.skill == 0
	(old["worker"] as Dictionary)["skill"] = 99
	w.load_state(old)
	ok("место: звёзды в сохранении; файл без них — ноль, кривое число — в пределах", back and none and w.skill == 3)
	var stall: Stall = _put("Stall", 14) as Stall
	var box: OrderBox = _put("OrderBox", 20) as OrderBox
	_hire(stall.seller, 1, 1)
	_hire(box.carrier, 2, 2)
	var s_kept: Dictionary = stall.seller.seller_save()
	var c_kept: Dictionary = box.carrier.carrier_save()
	stall.seller.seller_load({})
	box.carrier.carrier_load({})
	var empty: bool = stall.seller.skill == 0 and box.carrier.skill == 0
	stall.seller.seller_load(s_kept)
	box.carrier.carrier_load(c_kept)
	ok("продавец и носильщик: звёзды в сохранении", empty and stall.seller.skill == 1 and box.carrier.skill == 2,
			"%d и %d" % [stall.seller.skill, box.carrier.skill])
	_wipe()


func _net() -> void:
	var bad: Array = []
	var w: Workplace = _put("Basket", 1) as Workplace
	for name_i in [0, 15]:
		for stars in 4:
			_hire(w, name_i, stars)
			var b: PackedByteArray = w.net_state()
			w.worker = 0
			w.skill = 0
			w.apply_net_state(b)
			if w.worker != name_i + 1 or w.skill != stars:
				bad.append([name_i, stars, w.worker, w.skill])
	w._release()
	w.apply_net_state(w.net_state())
	if w.worker != 0 or w.skill != 0:
		bad.append("свободное место")
	ok("запись сети несёт имя и звёзды одним байтом", bad.is_empty(), str(bad))
	w.owner_uid = _uid()
	var stall: Stall = _put("Stall", 14) as Stall
	var box: OrderBox = _put("OrderBox", 20) as OrderBox
	_hire(stall.seller, 15, 3)
	_hire(box.carrier, 0, 1)
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(16)
	stall.seller.seller_net(bytes, 0)
	box.carrier.carrier_net(bytes, 8)
	stall.seller._release()
	box.carrier._release()
	stall.seller.seller_apply(bytes, 0)
	box.carrier.carrier_apply(bytes, 8)
	ok("запись сети продавца и носильщика — тоже", stall.seller.worker == 16 and stall.seller.skill == 3
			and box.carrier.worker == 1 and box.carrier.skill == 1)
	_wipe()


# ------------------------------------------------------------------ ДОСКА ХОЗЯЙСТВА

func _rows() -> Array:
	var mine: Array = Workers.places().filter(func(w) -> bool: return (w as Workplace).owner_uid == _uid())
	return FarmBoard._workers(mine, mine.size(), 4)["rows"]


func _school_row() -> Dictionary:
	for r in _rows():
		if String(r["name"]).contains("→"):
			return r
	return {}


func _board() -> void:
	var a: Workplace = _put("Basket", 1) as Workplace
	var b: Workplace = _put("Basket", 4) as Workplace
	_hire(a, 9, 1)
	_hire(b, 12)
	ok("копилки нет — про учёбу молчит", _school_row().is_empty())
	var pail: FishPail = _pail(PAIL_X, 9)
	var few: Dictionary = _school_row()
	ok("рыбок мало — сколько есть и сколько нужно, кнопки нет", String(few.get("text", "")).contains("9 из 10") and not few.has("action"), str(few))
	pail.fish = 10
	var row: Dictionary = _school_row()
	ok("хватает — кнопка «Научить»: тот, у кого звёзд меньше", String(row.get("name", "")).contains(b.worker_name()) and row.get("action", {}) == {"teach": 12 | (1 << 4)},
			str(row))
	ok("цена и польза — в строке", String(row.get("text", "")).contains("8 рыбок") and String(row.get("text", "")).contains("15 %"), String(row.get("text", "")))
	var named: bool = false
	for r in _rows():
		named = named or String(r["name"]).contains("%s ★" % a.worker_name())
	ok("в строке учёного работника — звёзды", named)
	a.skill = 2
	b.skill = 2
	pail.fish = 30
	ok("последняя звезда — сказано, чем хорош мастер", String(_school_row().get("text", "")).contains("мастер"), str(_school_row()))
	for x in [12, 16, 20, 24]:
		_hire(_put("Basket", x) as Workplace, x % 8, 3)
	ok("в одну копилку столько не влезет — просит вторую", String(_school_row().get("text", "")).contains("ещё одну копилку")
			and not _school_row().has("action"), str(_school_row()))
	a.skill = 3
	b.skill = 3
	ok("все мастера — строки нет", _school_row().is_empty())
	_wipe()


func _tap() -> void:
	var w: Workplace = _put("Basket", 1) as Workplace
	_hire(w, 9)
	var pail: FishPail = _pail(PAIL_X, 30)
	var journal: JournalPanel = UI.journal
	journal.open()
	journal.page = JournalPanel.PAGE_FARM
	journal.refresh_board()
	await wait(0.2)
	var at: Vector2 = Vector2.INF
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			if line["kind"] == "row" and (line["row"] as Dictionary).get("action", {}).has("teach"):
				at = (placed["rect"] as Rect2).get_center()
		if at != Vector2.INF:
			break
	ok("строка «Научить» есть в журнале", at != Vector2.INF)
	if at != Vector2.INF:
		for pressed in [true, false]:
			var mouse: InputEventMouseButton = InputEventMouseButton.new()
			mouse.button_index = MOUSE_BUTTON_LEFT
			mouse.position = at
			mouse.pressed = pressed
			journal._gui_input(mouse)
	ok("тап по ней учит работника, журнал открыт", w.skill == 1 and pail.fish == 30 - Balance.WORKER_SKILL_PRICE[0] and journal.visible,
			"звёзд %d, рыбок %d" % [w.skill, pail.fish])
	journal.close()
	_wipe()


# ------------------------------------------------------------------ СОВЕТ И НОЧЬ

func _tip() -> void:
	for key in ["school_tips", "school_tip_day"]:
		if player.has_meta(key):
			player.remove_meta(key)
	var w: Workplace = _put("Basket", 1) as Workplace
	_hire(w, 9)
	var pail: FishPail = _pail(PAIL_X, Balance.WORKER_SKILL_PRICE[0] + 3)
	var said: Array = []
	for case in ["мало", "хватает", "тот же день", "учён"]:
		UI.hud.clear_notes()
		w.paid_day = -1
		if case == "учён":
			player.set_meta("school_tip_day", -1)
			w.skill = 1
			pail.fish = 20
		if case == "мало":
			pail.fish = Balance.WORKER_SKILL_PRICE[0] + 2
		else:
			pail.fish = maxi(pail.fish, Balance.WORKER_SKILL_PRICE[0] + 4)
		w._try_pay()
		said.append(note_has("Научи работника"))
	ok("совет на рассвете: рыбок с запасом, раз в день и пока никто не учён", said == [false, true, false, false], str(said))
	_wipe()


func _night() -> void:
	var pail: FishPail = _pail(PAIL_X, 1)
	var w: Workplace = _put("Bench", 4) as Workplace
	var chest: Chest = _put("Chest", 5) as Chest
	chest.slots[0] = ItemStack.new(IDs.I.GLASS, 60)
	chest.slots[1] = ItemStack.new(IDs.I.COPPER_INGOT, 60)
	chest.slots[2] = ItemStack.new(IDs.I.STONE, 60)
	(w as WorkBench)._set_queue([IDs.I.SENSOR])
	var acc: Accumulator = _put("Accumulator", 0) as Accumulator
	acc.color = Beams.W
	acc.stored = Balance.ACCUMULATOR_CAP
	acc.mode = Accumulator.MODE_EMIT
	_hire(w, 9, 2)
	w._timer = 0.1
	await wait(1.0)
	Game.time_of_day = Balance.NIGHT_START + 0.02
	await wait(Balance.WORKER_PAY_CHECK + 1.5)
	var asleep: bool = w.state == Workplace.St.SLEEP and pail.fish == 1
	w.skill = 3
	var up: bool = await wait_until(func() -> bool: return w.night_on() and w.state == Workplace.St.WORK, Balance.WORKER_PAY_CHECK + 4.0)
	ok("рыбка одна, на рассвет: недоучка спит, мастер работает ночью даром", asleep and up and pail.fish == 1,
			"%s, рыбок %d" % [w.status_line(), pail.fish])
	Game.time_of_day = 0.3
	await wait(0.5)
	_wipe()


## Карточка пути ведёт к первой звезде: в записи 24.12.2026 на неё копили пятнадцать дней и не купили.
func _card() -> void:
	var hud: HUD = UI.hud
	var time0: float = Game.game_time
	var w: Workplace = _put("Basket", 1) as Workplace
	_put("Chest", 2)
	var pail: FishPail = _pail(PAIL_X, 40)
	var calls: Array = [FarmGoal._school_step(player).is_empty()]
	_hire(w, 9)
	pail.fish = Balance.WORKER_SKILL_PRICE[0]
	calls.append(FarmGoal._school_step(player).is_empty())
	ok("учить некого или рыбок мало на рассвет — карточка не зовёт", calls == [true, true], str(calls))
	pail.fish += Workers.wages(_uid())
	FarmGoal.reset()
	FarmGoal._offer_turn = FarmGoal.START.find(FarmGoal.SCHOOL)
	hud._compute_tracker()
	ok("дело не стоит — карточка о нём", hud._card_board == "", "%s · %s" % [hud.card_text, hud.tracker_title])
	Game.game_time += FarmGoal.KEEP_SEC + 1.0
	hud._compute_tracker()
	ok("рыбок хватает — «Научи работника»: кто, что даст и сколько стоит", hud.card_text == "Научи работника"
			and hud.tracker_detail.contains("Нажми на карточку") and hud.tracker_detail.contains(w.worker_name())
			and hud.tracker_detail.contains("8 рыбок") and hud._guide_card_action() == "Хозяйство",
			"%s · %s · %s" % [hud.card_text, hud.tracker_title, hud.tracker_detail])
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	hud._on_card_input(click)
	await wait(0.2)
	var journal: JournalPanel = UI.journal
	var seen: bool = journal.farm_placed().any(func(placed) -> bool:
		var line: Dictionary = journal._farm_lines[placed["i"]]
		return line["kind"] == "row" and (line["row"] as Dictionary).get("action", {}).has("teach"))
	ok("тап открывает журнал, строка «Научить» видна", journal.visible and journal.page == JournalPanel.PAGE_FARM and seen,
			"прокрутка %d из %d" % [journal.farm_scroll, journal.farm_max_scroll()])
	journal.close()
	_teach(w)
	hud._compute_tracker()
	ok("научен — карточка вернулась к своему делу", w.skill == 1 and hud._card_board == "", "%s · %s" % [hud.card_text, hud.tracker_title])
	pail.fish = 40
	ok("один уже учён — больше не зовёт", FarmGoal._school_step(player).is_empty())
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for key: String in ["Научи работника", "Рыбок хватает на учёбу", "Нажми на карточку", "%s станет быстрее: %d %s из копилок"]:
			var shown: String = tr(key)
			if (key == "Научи работника" and shown.split(" ", false).size() > HUD.CARD_WORDS) or (lang != "ru" and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("слова карточки переведены и влезают", bad.is_empty(), " | ".join(bad))
	Game.game_time = time0
	FarmGoal.reset()
	_wipe()
	hud._compute_tracker()


func _cleanup() -> void:
	_wipe()
	Game.farm.clear()
	Game.waters_key = ""
