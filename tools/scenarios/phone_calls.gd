extends ScenarioBase
## Зов закрытой игры на телефоне (ADR-018 § 2.6, этап В9в, #915): что игра ставит, когда её
## закрывают, — без телефона: PhoneCalls в «сухом» режиме пишет журнал вместо модуля Android.
##  * репетиция червей: пять лакомств — дело «treats», пять рейсов, на тот миг, когда червь
##    встанет; после репетиции всё как было — нора, кормушка, ящик, на земле ничего; итог тот же,
##    что у настоящего отдыха мира (Away): те же пять рейсов и голод;
##  * число «держать» — рейсы кончились раньше лакомств: не зов; место в ящике на два груза —
##    дело «full», два рейса, чешуйка, которой не нашлось места, на землю не легла; ящик вплотную
##    к горелке — о полном не зовём, о голодном зовём;
##  * червь уже спит голодным — не дело; лакомств на сутки — за 48 минут не встанет — не дело;
##    тележка с работником возит в кормушку — не прикидываем; чужой червь — не наш;
##  * росток света под горелкой: топлива хватит — дело «bloom» на миг, когда раскроется; не
##    хватит — не дело;
##  * зов выключен — ничего не ставится; включили — план CallPlan: в журнале «поставлено» с
##    задержкой до привычного часа завтра, текст от имени червя; вернулся до зова — снято, память
##    пуста; после зова — дело в памяти, о нём больше не зовём; новое дело — зовём; выключили —
##    поставленное снято; мастерская и сеть клиента — не ставят;
##  * карточка «С возвращением!»: червь сходил в рейсы и встал — «Позвать тебя, когда Буся
##    вернётся из рейсов?», две одинаковые кнопки, «Играть» спрятана, в фокусе «Не звать»;
##    «Звать» — зов включён, карточка закрыта, больше не спрашиваем; модуля нет — не предлагаем.

## Ряд стенда в небе: над ним пусто, под ним — полка травы.
const ROW: int = 30
const HOUR: int = 3600
const CHEST_DX: int = 1
const CART_DX: int = 2
const FEEDER_DX: int = 4
const BURROW_DX: int = 6
const BOX_DX: int = 8
const BURNER_DX: int = 22
const BUD_DX: int = 25
## «Сейчас» для расчёта, секунды Unix; игра началась за полчаса до него.
const T0: int = 1_800_000_000
const STARTED: int = T0 - 1800

var _x0: int = 0
var _who: String = ""


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.30
	Game.light_blooms = 1   # первый цветок мира уже был: срок обычный
	_x0 = World.W / 2 + 60
	_stand()
	await wait(0.2)
	PhoneCalls.dry = true
	PhoneCalls.path = TestEnv.file("user://calls_selftest.cfg")
	DirAccess.remove_absolute(PhoneCalls.path)
	_setup()
	_rehearsal()
	_stops()
	_full_box()
	_not_deeds()
	_cart()
	_bud()
	_calls()
	_offer()
	_cleanup()
	finish()


# ------------------------------------------------------------------ СТЕНД

func _stand() -> void:
	clear_cells(Vector2i(_x0 - 6, ROW - 14), Vector2i(_x0 + 46, ROW + 3))
	for x in range(_x0 - 6, _x0 + 47):
		World.set_tile(x, ROW + 1, IDs.T.GRASS)
		World.set_tile(x, ROW + 2, IDs.T.DIRT)
	stand_at_cell(Vector2i(_x0 + 14, ROW))


func _put(kind: String, dx: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_x0 + dx, ROW), d)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _at(dx: int) -> MachineBase:
	return World.machines.get(Vector2i(_x0 + dx, ROW)) as MachineBase


func _home() -> WormBurrow:
	return _at(BURROW_DX) as WormBurrow


func _feeder() -> WormFeeder:
	return _at(FEEDER_DX) as WormFeeder


func _box() -> RequestBox:
	return _at(BOX_DX) as RequestBox


func _setup() -> void:
	_put("WormFeeder", FEEDER_DX)
	_put("WormBurrow", BURROW_DX)
	_put("RequestBox", BOX_DX)
	_home().adopt(player, 0)
	_who = _home().worm_name()
	ok("стенд: нора с червём, кормушка, ящик запроса на уголь", _home().has_worm and _home().linked_feeder() == _feeder()
			and _home().linked_box() == _box() and _box().wanted() == IDs.I.COAL
			and AwayFarm.pets_of_world().size() == 1, _who)


## Червь дома и свеж (рейсов trips), в кормушке treats яблок, ящик пуст, число «держать» — keep.
func _reset(treats: int, trips: int = 0, keep: int = 0) -> void:
	var home: WormBurrow = _home()
	home.trips = trips
	home.boost = 0
	home.cargo_id = IDs.I.NONE
	home._settle()
	var feeder: WormFeeder = _feeder()
	feeder.stock.clear()
	for k in treats:
		feeder.receive_item(IDs.I.APPLE, 1)
	feeder.supplier = Vector2i.ZERO
	feeder.supplied_day = -1
	for s in _box().slots:
		s.take(s.count)
	_box().keep = keep


## Сколько предметов лежит в мире (узлы ItemEntity сцены).
func _lying() -> int:
	var n: int = 0
	for c in scene.get_children():
		if c is ItemEntity and not c.is_queued_for_deletion():
			n += 1
	return n


## Всё, что меняет репетиция, — одной строкой: по ней видно, что вернулось как было.
func _state() -> String:
	var slots: PackedStringArray = PackedStringArray()
	for s in _box().slots:
		slots.append("%d:%d" % [s.id, s.count])
	return "%s|%s|%s|%d|%d" % [str(_home().paper_take()), str(_feeder().stock), ",".join(slots), _box().dir, _lying()]


func _worm_deeds(now: int = T0) -> Array:
	return CallDeeds.worms(now)


# ------------------------------------------------------------------ РЕПЕТИЦИЯ

func _rehearsal() -> void:
	_reset(5)
	var load: int = WormPets.cargo_count(IDs.I.COAL, 1)
	var before: String = _state()
	var deeds: Array = _worm_deeds()
	var d: Dictionary = deeds[0] if deeds.size() == 1 else {}
	var wait_s: int = int(d.get("at", 0)) - T0
	var cycle: float = Balance.PET_TRIPS[0] + Balance.PET_REST
	ok("пять лакомств — одно дело: червь сходит в пять рейсов и встанет голодным", String(d.get("kind", "")) == "treats"
			and int(d.get("n", 0)) == 5 and String(d.get("who", "")) == _who
			and String(d.get("key", "")) == "treats:%d:%d:5" % [_home().cell.x, _home().cell.y], str(deeds))
	ok("срок дела — когда червь встанет: пять рейсов с отдыхом, с точностью до шага репетиции",
			float(wait_s) >= 5.0 * Balance.PET_TRIPS[0] and float(wait_s) <= 5.0 * cycle + CallDeeds.STEP,
			"через %d с" % wait_s)
	ok("после репетиции всё как было: нора, кормушка, ящик; на земле ничего, мир не на бумаге",
			_state() == before and not Game.on_paper and _home().trips == 0 and _feeder().stock.size() == 5
			and chest_count(_box(), IDs.I.COAL) == 0, _state())
	# Настоящий отдых мира — то же самое.
	_away()
	var worms: Array = (Away.got.get("farm", {}) as Dictionary).get("worms", [])
	var w: Dictionary = worms[0] if worms.size() == 1 else {}
	ok("настоящий отдых мира сходится с репетицией: пять рейсов, голод, уголь в ящике", int(w.get("trips", 0)) == 5
			and int(w.get("why", -1)) == WormBurrow.Why.HUNGRY and _home().trips == 5
			and chest_count(_box(), IDs.I.COAL) == 5 * load, str(w))


func _away(secs: int = HOUR) -> String:
	var stamp: int = T0
	Away.now_override = stamp + secs
	UI.hud.clear_notes()
	var said: String = ""
	for row in Away.welcome(stamp):
		said += String(row[0]) + " | "
	Away.now_override = -1
	return said


func _stops() -> void:
	_reset(8, 0, 10)
	ok("число «держать»: рейсы кончились раньше лакомств — червь отдыхает, как велели, зова нет",
			_worm_deeds().is_empty() and _home().trips == 0)
	_reset(0)
	_home()._try_leave()
	ok("червь уже спит голодным с пустой кормушкой — игрок это видел: не дело",
			_home().why == WormBurrow.Why.HUNGRY and _worm_deeds().is_empty())
	_reset(Balance.PET_FEEDER_CAP)
	var chest: Chest = _put("Chest", FEEDER_DX - 1) as Chest
	for s in chest.slots:
		s.id = IDs.I.APPLE
		s.count = DB.item_max_stack(IDs.I.APPLE)
	_feeder().fed_from(chest.cell)
	ok("лакомств на сутки: за 48 минут отдыха червь не встанет — звать не о чем", _feeder().stock_ahead() > 100
			and _worm_deeds().is_empty() and chest_count(chest, IDs.I.APPLE) == chest.slots.size() * DB.item_max_stack(IDs.I.APPLE))
	for s in chest.slots:
		s.take(s.count)
	remove_machine(chest.cell)


func _full_box() -> void:
	# Ящик забит камнем, в последней ячейке угля — место на два груза. Червю одиннадцать рейсов:
	# двенадцатый принесёт чешуйку, а ей места нет — на бумаге она легла бы у норы.
	var load: int = WormPets.cargo_count(IDs.I.COAL, 1)
	_reset(6, Balance.PET_SCALE_EVERY - 1)
	var box: RequestBox = _box()
	for k in box.slots.size():
		box.slots[k].id = IDs.I.STONE if k < box.slots.size() - 1 else IDs.I.COAL
		box.slots[k].count = DB.item_max_stack(box.slots[k].id) if k < box.slots.size() - 1 \
				else DB.item_max_stack(IDs.I.COAL) - 2 * load
	var before: String = _state()
	var deeds: Array = _worm_deeds()
	var d: Dictionary = deeds[0] if deeds.size() == 1 else {}
	ok("место в ящике на два груза — дело «полон ящик», два рейса", String(d.get("kind", "")) == "full"
			and int(d.get("n", 0)) == 2, str(deeds))
	ok("чешуйка, которой не нашлось места, на репетиции на землю не легла; всё как было", _state() == before, _state())
	var burner: Burner = _put("Burner", BOX_DX + 1) as Burner
	ok("ящик вплотную к горелке: она разгружает его и без хозяина — о полном не зовём",
			CallDeeds.burns_from(box) and _worm_deeds().is_empty())
	_reset(3)
	var hungry: Array = _worm_deeds()
	ok("…а о голодном черве у того же ящика — зовём", hungry.size() == 1 and String(hungry[0]["kind"]) == "treats"
			and int(hungry[0]["n"]) == 3, str(hungry))
	remove_machine(burner.cell)


func _not_deeds() -> void:
	_reset(4)
	var owner: int = _home().owner_uid
	_home().owner_uid = 777
	ok("чужой червь в мире хоста — не наше дело", not CallDeeds.mine(777) and _worm_deeds().is_empty())
	_home().owner_uid = owner
	ok("свой — наше", CallDeeds.mine(owner) and _worm_deeds().size() == 1)


func _cart() -> void:
	_reset(2)
	var chest: Chest = _put("Chest", CHEST_DX) as Chest
	var pail: FishPail = _put("Pail", CART_DX - 3) as FishPail
	pail.fish = 12
	var cart: WorkCart = _put("Cart", CART_DX) as WorkCart
	cart.hire(player, 4)
	var touched: Dictionary = CallDeeds.crew_touched()
	ok("тележка с работником возит в кормушку: червя не прикидываем — на бумаге они ходят вместе",
			AwayFarm.crew_of_world().has(cart) and touched.has(_feeder()) and touched.has(chest)
			and _worm_deeds().is_empty(), "мест %d" % AwayFarm.crew_of_world().size())
	cart.worker = 0
	remove_machine(cart.cell)
	pail.fish = 0
	remove_machine(pail.cell)
	remove_machine(chest.cell)
	Game.workers_waiting.clear()
	ok("тележку сняли — червь снова дело", _worm_deeds().size() == 1)


# ------------------------------------------------------------------ РОСТОК СВЕТА

func _bud() -> void:
	var burner: Burner = _put("Burner", BURNER_DX) as Burner
	var bud: LightBud = _put("LightBud", BUD_DX) as LightBud
	burner.add_fuel(IDs.I.COAL, 10)
	World.beams.note_machines()
	World.beams.rebuild()
	var need: float = bud.seconds_left()
	ok("росток под красным лучом горелки: расти восемь минут, угля — на 220 секунд", bud.lit == Beams.R
			and is_equal_approx(need, LightBud.seconds_for(Beams.R)) and is_equal_approx(CallDeeds.fuel_seconds(burner), 220.0),
			"луч %d, нужно %.0f с, топлива %.0f с" % [bud.lit, need, CallDeeds.fuel_seconds(burner)])
	ok("топлива не хватит — цветка не обещаем", CallDeeds.bud(bud, T0).is_empty())
	var chest: Chest = _put("Chest", BURNER_DX - 1) as Chest
	chest.receive_item(IDs.I.COAL, 20)
	var d: Dictionary = CallDeeds.bud(bud, T0)
	ok("сундук с углём вплотную — горелка берёт сама: хватит, дело «раскрылся» в тот миг, когда раскроется",
			String(d.get("kind", "")) == "bloom" and int(d.get("at", 0)) == T0 + ceili(need)
			and String(d.get("key", "")) == "bloom:%d:%d:0" % [bud.cell.x, bud.cell.y]
			and CallDeeds.fuel_seconds(burner) >= need, str(d))
	var all: Array = CallDeeds.of_world(T0)
	ok("дела мира — червь и росток по порядку времени", all.size() == 2 and int(all[0]["at"]) <= int(all[1]["at"]),
			str(all))
	for s in chest.slots:
		s.take(s.count)
	remove_machine(chest.cell)
	remove_machine(bud.cell)
	burner.fuel.clear()
	burner.burn_left = 0.0
	remove_machine(burner.cell)
	World.beams.note_machines()
	World.beams.rebuild()


# ------------------------------------------------------------------ ЗОВ

func _scheduled() -> Array:
	return PhoneCalls.dry_log.filter(func(e: Dictionary) -> bool: return String(e["op"]) == "schedule")


func _calls() -> void:
	_reset(5)
	PhoneCalls.dry_log.clear()
	PhoneCalls.game_started(STARTED)
	ok("модуль есть (сухой режим), зов выключен, о нём ещё не спрашивали — предложить можно",
			PhoneCalls.available() and not PhoneCalls.is_on() and PhoneCalls.should_ask())
	var calls: Array = PhoneCalls.leaving(T0)
	ok("зов выключен — ничего не ставится, даже когда есть дело", calls.is_empty() and _scheduled().is_empty()
			and _worm_deeds().size() == 1)
	PhoneCalls.set_on(true)
	ok("включили — в профиле: включён и спрашивали; больше не предлагаем", PhoneCalls.is_on()
			and bool(PhoneCalls.memo()["asked"]) and not PhoneCalls.should_ask())
	var before: String = _state()
	calls = PhoneCalls.leaving(T0)
	var want: Array = CallPlan.plan(STARTED, T0, PhoneCalls.bias(), CallDeeds.of_world(T0), PhoneCalls.memo())
	var log: Array = _scheduled()
	var e: Dictionary = log[0] if log.size() == 1 else {}
	var c: Dictionary = calls[0] if calls.size() == 1 else {}
	ok("ушли — поставлено одно уведомление по плану CallPlan: завтра в привычный час, не раньше восьми часов",
			calls.size() == 1 and want.size() == 1 and int(c.get("at", 0)) == int(want[0]["at"])
			and int(e.get("id", 0)) == PhoneCalls.ID_BASE and int(e.get("delay", 0)) == int(c.get("at", 0)) - T0
			and int(e.get("delay", 0)) >= Balance.CALL_GAP_HOURS * 3600, "%s; %s" % [str(log), str(calls)])
	ok("текст — от имени червя и по делу: «%s сходил в 5 рейсов и ждёт лакомств.»" % _who,
			String(e.get("title", "")) == CallPlan.TITLE
			and String(e.get("text", "")) == "%s сходил в 5 рейсов и ждёт лакомств." % _who, str(e))
	ok("план — в профиле; мир после расчёта — как был", (PhoneCalls.memo()["plan"] as Array).size() == 1
			and _state() == before)
	# Вернулся раньше зова — снято, ничего не прозвучало.
	PhoneCalls.dry_log.clear()
	PhoneCalls.returned(T0 + HOUR)
	var m: Dictionary = PhoneCalls.memo()
	ok("вернулся до зова — уведомление снято, память пуста", (m["plan"] as Array).is_empty()
			and (m["told"] as Array).is_empty() and PhoneCalls.dry_log.size() == 1
			and String(PhoneCalls.dry_log[0]["op"]) == "cancel" and bool(m["on"]), str(PhoneCalls.dry_log))
	# Ушёл снова и вернулся после зова — дело в памяти.
	calls = PhoneCalls.leaving(T0)
	var key: String = String((calls[0]["keys"] as Array)[0]) if calls.size() == 1 else ""
	PhoneCalls.returned(int(calls[0]["at"]) + 60 if calls.size() == 1 else T0)
	m = PhoneCalls.memo()
	ok("вернулся после зова — дело в памяти «уже звали», текст запомнен", key != "" and (m["told"] as Array).has(key)
			and int((m["last"] as Dictionary).get("treats", -1)) == 0 and (m["plan"] as Array).is_empty(), str(m))
	PhoneCalls.dry_log.clear()
	ok("о том же деле второй раз не зовём", PhoneCalls.leaving(T0).is_empty() and _scheduled().is_empty())
	_reset(3)
	calls = PhoneCalls.leaving(T0)
	ok("новое дело — зовём, и другим текстом", calls.size() == 1 and int(calls[0]["pick"]) == 1
			and String(calls[0]["text"]) == "%s вернулся из рейсов и проголодался." % _who, str(calls))
	PhoneCalls.dry_log.clear()
	PhoneCalls.set_on(false)
	ok("выключили — поставленное снято, план пуст", not PhoneCalls.is_on() and (PhoneCalls.memo()["plan"] as Array).is_empty()
			and PhoneCalls.dry_log.size() == 1 and String(PhoneCalls.dry_log[0]["op"]) == "cancel")
	ok("выключено — уходим без уведомлений", PhoneCalls.leaving(T0).is_empty())
	PhoneCalls.set_on(true)
	Game.creative = true
	var in_workshop: Array = PhoneCalls.leaving(T0)
	Game.creative = false
	ok("мастерская не зовёт: там всё есть и так", in_workshop.is_empty())
	PhoneCalls.set_on(false)


# ------------------------------------------------------------------ КАРТОЧКА

func _offer() -> void:
	DirAccess.remove_absolute(PhoneCalls.path)
	_reset(5)
	_away()
	var ask: String = PhoneCalls.offer(Away.got)
	ok("хозяйство впервые позвало без игрока — предлагаем: «Позвать тебя, когда %s вернётся из рейсов?»" % _who,
			ask == "Позвать тебя, когда %s вернётся из рейсов?" % _who, ask)
	var shown: bool = UI.pause.show_away(Away.report)
	var pm: PauseMenu = UI.pause
	var yes_size: Vector2 = pm.calls_yes.get_combined_minimum_size()
	var no_size: Vector2 = pm.calls_no.get_combined_minimum_size()
	ok("на карточке — вопрос, пояснение и две одинаковые кнопки; «Играть» спрятана, в фокусе «Не звать»",
			shown and pm.calls_box.is_visible_in_tree() and pm.calls_label.text == ask and not pm.away_button.visible
			and pm.calls_yes.text == "Звать" and pm.calls_no.text == "Не звать" and yes_size.is_equal_approx(no_size)
			and pm.calls_no.has_focus() and get_tree().paused, "%s / %s" % [str(yes_size), str(no_size)])
	pm.calls_yes.pressed.emit()
	ok("«Звать» — зов включён, карточка закрыта, игра идёт", PhoneCalls.is_on() and not pm.visible
			and not get_tree().paused)
	ok("спросили — больше не предлагаем", PhoneCalls.offer(Away.got) == "")
	PhoneCalls.set_on(false)
	shown = UI.pause.show_away(Away.report)
	ok("без вопроса карточка прежняя: «Играть» на месте", shown and pm.away_button.visible and not pm.calls_box.visible)
	pm.close(true)
	DirAccess.remove_absolute(PhoneCalls.path)
	PhoneCalls.dry = false
	ok("модуля нет (ПК) — не предлагаем и не ставим", not PhoneCalls.available() and PhoneCalls.offer(Away.got) == ""
			and PhoneCalls.leaving(T0).is_empty() and not PhoneCalls.should_ask())


func _cleanup() -> void:
	_home().clear()
	for c in World.machines.keys():
		var cell: Vector2i = c
		if cell.x >= _x0 - 6 and cell.x <= _x0 + 46 and cell.y >= ROW - 14 and cell.y <= ROW + 3:
			remove_machine(cell)
	clear_cells(Vector2i(_x0 - 6, ROW - 14), Vector2i(_x0 + 46, ROW + 3))
	PhoneCalls.dry = false
	PhoneCalls.dry_log.clear()
	DirAccess.remove_absolute(PhoneCalls.path)
	PhoneCalls.path = ""
	PhoneCalls.started = -1
	Away.now_override = -1
