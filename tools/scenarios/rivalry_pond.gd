extends ScenarioBase
## ADR-034: законченный рейс рыбака → справедливый зачёт → понятная строка в журнале.

## Языки игры и экраны проверки раскладки ярмарки: ПК, телефон лёжа и стоя.
const LANGS: Array = ["ru", "en", "es", "pt", "id", "tr"]
const FIT_SCREENS: Array = [[Vector2(1280, 720), false, 1.0], [Vector2(1600, 720), true, 1.5],
		[Vector2(720, 1600), true, 2.0]]

var _rod: WorkRod
var _pail: FishPail
var _owner: int


func run() -> void:
	_bounds_and_stability()
	_forecast_boundaries()
	_pay_and_old_record()
	_order_and_badges()
	Game.fish_in_scenario = true
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_owner = WormPets.uid_of(player)
	_check_opt_in()
	_make_pond()
	if _rod == null or _pail == null:
		finish()
		return
	_new_day()
	await _manual_catch()
	ok("нанят рыбак", Workers.try_hire(player, _rod.global_position).contains("ловит рыбу") and _rod.worker > 0)
	_pond_advice()
	var guard: WorkGuard = put_machine("Guard", _rod.cell + Vector2i.LEFT, 0) as WorkGuard
	if guard == null:
		Game.rivalry_pilot = false
		finish()
		return
	guard.hire(player, _rod.worker)
	for shift in FarmRivalry.WINDOW:
		guard.paid_day = Game.day_number - 1
		guard._try_pay()  # настоящий платёж из копилки; не надо ждать ночную смену сторожа
		var landed: bool = await _worker_catch()
		ok("смена %d: рейс котика дал одну настоящую рыбку" % (shift + 1), landed)
		if shift == 0:
			_check_real_footprint()
		_new_day()
		if shift < FarmRivalry.WINDOW - 1:
			ok("неполное окно показывает приход прошлой смены, но не итог",
					Game.rivalry.result.is_empty() and _has_text("Прошлая смена: рыбок 1"))
		if shift == 1:
			var paid_wages: int = int(Farm.ledger(_owner, Game.day_number)["was"][Farm.LED_PAY])
			ok("оба котика получают зарплату, но сторож не снижает счёт пруда", paid_wages == 2
					and Game.rivalry.samples.back()["pay"] == 1 and Game.rivalry.samples.back()["fish"] == 1,
					"казна: %d; прудовый зачёт: %d" % [paid_wages, Game.rivalry.samples.back()["pay"]])
			ok("баланс двора вычитает и зарплату сторожа, в отличие от прудового зачёта",
					Game.rivalry.yard_last() == {"pond": 1, "garden": 0, "wages": 2, "left": -1})
		if shift == 0:
			ok("первый улов работника даёт значок, не дожидаясь полного окна",
					Game.rivalry.has_badge(FarmRivalry.BADGE_FIRST_CATCH) and not Game.rivalry.has_badge(FarmRivalry.BADGE_SELF_FUNDED))
	remove_machine(guard.cell)
	var first_score: int = int(Game.rivalry.result.get("score", 0))
	ok("за три смены есть площадь и повторный улов; зарплата вошла в чистый поток", first_score > 0
			and int(Game.rivalry.result.get("area", 0)) > 0
			and int(Game.rivalry.result.get("chain", 0)) == 5
			and int(Game.rivalry.result.get("net", -1)) == 0, str(Game.rivalry.result))
	ok("первый результат становится целью следующего сравнения", Game.rivalry.best == first_score and Game.rivalry.target == 0)
	for shift in 2:
		var first: bool = await _worker_catch()
		if shift == 1:
			ok("после выплаты зарплаты первый настоящий улов даёт точный совет на ещё одну рыбку",
					first and Game.rivalry.next_flow() == {"points": 0, "extra": 1, "at_cap": false}
					and _has_text("Для прибавки — ещё 1 рыбка от работников"))
		var second: bool = await _worker_catch()
		var estimate: Dictionary = Game.rivalry.next_flow()
		ok("после наладки: две оплаченные ходки в смену %d" % (shift + 1), first and second)
		if shift == 1:
			ok("второй улов обновляет прогноз, но не двигает место до рассвета",
					second and estimate == {"points": 4, "extra": 0, "at_cap": false}
					and Game.rivalry.result["score"] == first_score and _has_text("Прогноз потока: 4 очк."))
		_new_day()
		ok("прогноз совпадает с закрытым потоком смены %d" % (shift + 1),
				estimate.get("points") == Game.rivalry.result.get("flow"))
	ok("устойчивый дополнительный улов обгоняет старый рекорд", Game.rivalry.best == first_score + 4
			and Game.rivalry.target == first_score and int(Game.rivalry.result.get("net", 0)) == 1,
			"%d → %d" % [first_score, Game.rivalry.best])
	_board_layout()
	_board_fit()
	_board_language()
	ok("двух прибыльных смен ещё мало для значка", not Game.rivalry.has_badge(FarmRivalry.BADGE_SELF_FUNDED))
	var first: bool = await _worker_catch()
	var second: bool = await _worker_catch()
	_new_day()
	ok("третья прибыльная смена открывает значок, игра не заканчивается",
			first and second and Game.rivalry.has_badge(FarmRivalry.BADGE_SELF_FUNDED) and Game.state == Game.State.PLAYING)
	_reload_and_rest()
	await _opt_out()
	var compact: int = Game.rivalry.best
	_rod.dismantle()
	_new_day()
	ok("снятое место не оставляет рабочую площадь", int(Game.rivalry.result.get("area", -1)) == 0
			and Game.rivalry.best == compact)
	ok("падение на второе место не отнимает полученный значок",
			FarmBoard.build(player)["rivalry"][1]["self"] and int(FarmBoard.build(player)["rivalry"][1]["place"]) == 2
			and Game.rivalry.has_badge(FarmRivalry.BADGE_SELF_FUNDED))
	_new_day(true)
	ok("пропуск ночи не закрывает фиктивную смену", Game.rivalry.samples.is_empty() and Game.rivalry.best == compact)
	_disabled_modes()
	Game.set_rivalry_enabled(false)
	Game.rivalry_pilot = false
	Game.rivalry = FarmRivalry.new()
	Game.fish_in_scenario = false
	UI.journal.show_page(JournalPanel.PAGE_DIARY)
	finish()


func _bounds_and_stability() -> void:
	var a: Vector2i = Vector2i(20, 20)
	var b: Vector2i = a + Vector2i.RIGHT
	var c: Vector2i = a + Vector2i.UP
	var stable: Array[Dictionary] = [
		{"fish": 11, "pay": 1, "cells": {a: true, b: true}},
		{"fish": 11, "pay": 1, "cells": {a: true}},
		{"fish": 11, "pay": 1, "cells": {a: true, b: true, c: true}},
	]
	var score: Dictionary = FarmRivalry.evaluate(stable)
	ok("два повторных рабочих места из трёх, общий тайл только один раз", int(score["area"]) == 2)
	ok("устойчивые 10 рыбок после зарплаты: 40 очков и 5 за цепочку", int(score["flow"]) == 40 and int(score["chain"]) == 5)
	var burst: Array[Dictionary] = [
		{"fish": 0, "pay": 0, "cells": {}},
		{"fish": 0, "pay": 0, "cells": {}},
		{"fish": 30, "pay": 0, "cells": {a: true}},
	]
	ok("один всплеск не заменяет поток, площадь или автоматизацию", int(FarmRivalry.evaluate(burst)["score"]) == 0)
	ok("сейв без полей и повреждённое поле не запускают зачёт", FarmRivalry.restore({}, 2, true).day < 0
			and FarmRivalry.restore({"day": [], "best": {}}, 2, true).best == 0)


func _forecast_boundaries() -> void:
	var trial: FarmRivalry = FarmRivalry.new()
	trial.day = 5
	trial.samples.append(_shift(20))  # Самая старая смена выпадет из окна.
	ok("прогноз не появляется раньше двух завершённых смен", trial.next_flow().is_empty())
	trial.samples.append(_shift(-1))
	trial.samples.append(_shift(6))
	trial.note_wage(5, 1, true, 2)
	ok("при убытке прогноз сперва покрывает зарплаты, не обещает очки за одну рыбку",
			trial.next_flow() == {"points": 0, "extra": 3, "at_cap": false})
	trial.samples = [_shift(20), _shift(2), _shift(4)]
	ok("выпавшая смена не завышает прогноз, до прибавки пять рыбок",
			trial.next_flow() == {"points": 8, "extra": 5, "at_cap": false})
	trial.samples = [_shift(20), _shift(3), _shift(3)]
	ok("если прошлые смены равны, всплеск сегодня не поднимет поток",
			trial.next_flow() == {"points": 12, "extra": 0, "at_cap": false})
	trial.samples = [_shift(4), _shift(15), _shift(20)]
	ok("прогноз отличает потолок от неспособности одной смены поднять очки",
			trial.next_flow() == {"points": 60, "extra": 0, "at_cap": true})
	var got: Dictionary = trial.save_state()
	var projection: Dictionary = trial.next_flow()
	ok("прогноз ничего не зачтёт и не пропадёт после восстановления смены",
			FarmRivalry.restore(got, 5, true).next_flow() == projection and trial.save_state() == got)
	_check_minimal_extra()


func _shift(net: int) -> Dictionary:
	return {"fish": maxi(0, net), "pay": maxi(0, -net), "cells": {}}


func _check_minimal_extra() -> void:
	var trial: FarmRivalry = FarmRivalry.new()
	trial.day = 4
	var mismatches: int = 0
	var cases: int = 0
	var nets: Array[int] = [-6, -1, 0, 2, 3, 14, 15, 17, 23]
	for before in nets:
		for last in nets:
			trial.samples = [_shift(42), _shift(before), _shift(last)]
			for today in nets:
				trial.received = maxi(0, today)
				trial.fishing_pay = maxi(0, -today)
				var estimate: Dictionary = trial.next_flow()
				var closing: Array[Dictionary] = [_shift(before), _shift(last), _shift(today)]
				var now: int = FarmRivalry.evaluate(closing)["flow"]
				var found: int = 0
				for extra in range(1, 16 - mini(0, today) + 1):
					closing[2] = _shift(today + extra)
					if int(FarmRivalry.evaluate(closing)["flow"]) > now:
						found = extra
						break
				if int(estimate["points"]) != now or int(estimate["extra"]) != found:
					mismatches += 1
				cases += 1
	ok("прогноз и минимальная прибавка совпали с расчётом окна: %d наборов" % cases,
			mismatches == 0 and cases == 729, "расхождений: %d" % mismatches)


func _pay_and_old_record() -> void:
	var trial: FarmRivalry = FarmRivalry.new()
	trial.day = 2
	trial.note_wage(2, 1, false, 1)
	trial.note_wage(2, 2, true, 1)
	trial.note_wage(2, 3, false, 1)
	trial.note_wage(2, 4, true, 1)  # рыбак без улова тоже расход пруда
	var resumed: FarmRivalry = FarmRivalry.restore(trial.save_state(), 2, true)
	ok("после загрузки известны расходы рыбаков и выплата за работу в другом месте",
			resumed.fishing_pay == 2 and resumed.other_pay.size() == 2)
	resumed.paid(2, Vector2i(22, 22), 1, 1)
	resumed.paid(2, Vector2i(22, 22), 1, 1)
	resumed.paid(2, Vector2i(23, 22), 1, 2)
	resumed.dawn(3, _owner)
	ok("переход с корзины к удочке переносит зарплату один раз; чистый улов без прибыли",
			resumed.samples.back()["fish"] == 3 and resumed.samples.back()["pay"] == 3 and resumed.other_pay.is_empty())
	var old: Dictionary = {"day": 2, "fish": 6, "best": 34, "badges": FarmRivalry.BADGE_FIRST_CATCH}
	resumed = FarmRivalry.restore(old, 2, true)
	resumed = FarmRivalry.restore(resumed.save_state(), 2, true)
	ok("старый результат сохранён отдельно, награда остаётся, несопоставимое окно не продолжается",
			resumed.day < 0 and resumed.old_best == 34 and resumed.best == 0 and resumed.samples.is_empty()
			and resumed.has_badge(FarmRivalry.BADGE_FIRST_CATCH))


func _order_and_badges() -> void:
	var entries: Array[Dictionary] = [{"id": 3, "score": 31}, {"id": 1, "score": 35}, {"id": 2, "score": 35}]
	var ranks: Array[Dictionary] = FarmRivalry.ranked(entries)
	ok("равные очки дают места 1, 1, 3 и не меняют исходные данные",
			int(ranks[0]["id"]) == 1 and int(ranks[0]["place"]) == 1 and int(ranks[1]["place"]) == 1
			and int(ranks[2]["place"]) == 3 and not entries[0].has("place"))
	var zeros: Array[Dictionary] = [{"id": 1, "score": 0}, {"id": 2, "score": 0}]
	ok("при нулях нет лидера", FarmRivalry.ranked(zeros)[0]["place"] == 0)
	var cells: Dictionary = {}
	for x in FarmRivalry.BADGE_AREA_CELLS:
		cells[Vector2i(x, 2)] = true
	var trial: FarmRivalry = FarmRivalry.new()
	for shift in FarmRivalry.WINDOW:
		trial.samples.append({"fish": 2, "pay": 1, "cells": cells.duplicate()})
	trial._update_result()
	var earned_score: int = int(trial.result["score"])
	ok("покрытие и прибыль дают значки, но не добавляют баллы сами по себе",
			trial.has_badge(FarmRivalry.BADGE_WORKING_AREA) and trial.has_badge(FarmRivalry.BADGE_SELF_FUNDED)
			and earned_score == 15)
	trial.samples.back()["cells"] = {}
	trial._update_result()
	ok("после спада значок остаётся в сохранении", trial.has_badge(FarmRivalry.BADGE_WORKING_AREA)
			and FarmRivalry.restore(trial.save_state(), 2, false).badges == trial.badges)


func _make_pond() -> void:
	var floor_y: int = stand_in_corridor(1)
	var x_base: int = World.beacon_cell.x
	# Вокруг пруда — камень без воды: на иных сидах рядом пещерное озеро, и вторая удочка берёт его.
	for x in range(x_base - 4, x_base + 30):
		for y in range(floor_y, floor_y + 12):
			World.set_fluid(Vector2i(x, y), 0)
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(x_base + 6, x_base + 18):
		for y in [floor_y, floor_y + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
		World.set_tile(x, floor_y + 2, IDs.T.STONE)
	for y in [floor_y, floor_y + 1]:
		World.set_tile(x_base + 5, y, IDs.T.STONE)
		World.set_tile(x_base + 18, y, IDs.T.STONE)
	_rod = put_machine("Rod", Vector2i(x_base + 5, floor_y - 1), 0) as WorkRod
	_pail = put_machine("Pail", Vector2i(x_base + 3, floor_y - 1), 0) as FishPail
	if _rod == null or _pail == null:
		return
	_rod.stamp(player)
	_pail.stamp(player)
	_pail.fish = 8
	_rod._look()
	var seeded: int = Fishery.add(_rod.body(), 24)
	_rod._look()
	ok("у удочки есть пруд с мальками и своя копилка", seeded >= 8 and _rod.linked_pail() == _pail)


func _pond_advice() -> void:
	var bx: int = World.beacon_cell.x
	var y: int = _rod.cell.y
	var idle: WorkRod = put_machine("Rod", Vector2i(bx + 1, y), 0) as WorkRod
	var second: WorkRod = put_machine("Rod", Vector2i(bx + 18, y), 0) as WorkRod
	if idle == null or second == null:
		return
	idle.stamp(player)
	second.hire(player, _rod.worker)
	second._look()
	var direction: Dictionary = FarmBoard._rivalry_route(FarmBoard.own(player)["places"])
	ok("пустая удочка не заслоняет работающую, а рыбак вне зоны не считается перегрузкой пруда",
			second.linked_pail() == null and direction.get("cell") == second.cell
			and _has_text("Поставь копилку ближе") and not _has_text("Рыбаки делят один запас"))
	var bank: FishPail = put_machine("Pail", second.cell + Vector2i.UP, 0) as FishPail
	if bank == null:
		return
	bank.stamp(player)
	ok("две подключённые удочки на разных берегах видят один пруд и советуют разделить рыбаков",
			second.linked_pail() == bank and second.pond_anchor == _rod.pond_anchor and _has_text("Рыбаки делят один запас"))
	var why_before: int = second.why
	var paid_before: int = second.paid_day
	var first_balance: int = _pail.fish
	second.paid_day = Game.day_number - 1
	_pail.fish = 0
	second.why = Workplace.Why.NO_PAY
	ok("реальный затор с оплатой важнее улучшения общего пруда", _has_text("Положи рыбок в копилку на смену")
			and not _has_text("Рыбаки делят один запас"))
	_pail.fish = first_balance
	ok("после пополнения казны не просим докладывать рыбки до следующей проверки котика",
			not _has_text("Положи рыбок в копилку на смену") and _has_text("Рыбаки делят один запас"))
	second.why = why_before
	second.paid_day = paid_before
	remove_machine(bank.cell)
	remove_machine(second.cell)
	ok("у одного рыбака нет предупреждения о конкуренции за тот же пруд",
			not _has_text("Рыбаки делят один запас") and _has_text("Подкорми рыбу"))
	# Копилка полна, а рыбак ещё не сходил с уловом (вечер, ночь, утро до первой ходки): удочка не
	# сказала «копилка полна», но совет всё равно — освободить копилку, и дорога к ней, а не «подкорми
	# рыбу» при полном пруде. Итог смены с нулём очков игрок читает как раз на рассвете.
	var fish_before: int = _pail.fish
	var why_before_full: int = _rod.why
	_pail.fish = Balance.PAIL_CAP
	_rod.why = Workplace.Why.NONE
	var to_bank: Dictionary = FarmBoard._rivalry_route(FarmBoard.own(player)["places"])
	ok("копилка полна, рыбак ещё не ходил: совет — освободить копилку, дорога — к ней",
			_has_text("Освободи место в копилке для улова") and not _has_text("Подкорми рыбу")
			and to_bank.get("cell") == _pail.cell, "дорога к %s, копилка %s" % [to_bank.get("cell"), _pail.cell])
	_pail.fish = fish_before
	_rod.why = why_before_full
	ok("освободили копилку — снова совет про пруд", _has_text("Подкорми рыбу")
			and not _has_text("Освободи место в копилке"))
	var slot: int = player.inv.selected
	var before: ItemStack = player.inv.slots[slot]
	player.inv.slots[slot] = ItemStack.new(IDs.I.APPLE, 1)
	_rod.interact(player)
	ok("после реальной подкормки не советуем тратить второе яблоко",
			_rod.fed and player.inv.get_slot(slot).is_empty() and _has_text("Пруд уже подкормлен"))
	player.inv.slots[slot] = before
	_rod.body()["fed"] = 0.0
	_rod._look()
	remove_machine(idle.cell)


func _new_day(skipped: bool = false) -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001, skipped)


func _manual_catch() -> void:
	var before: int = Profile.read_fish()
	select_empty_slot()
	_rod.interact(player)
	_rod._cast_t = 0.05
	var bit: bool = await wait_until(func() -> bool: return _rod.cast == WorkRod.Cast.BITE, 2.0)
	if bit:
		_rod.interact(player)
	ok("рыбалка руками пополняет кошелёк, но не зачёт", bit and Profile.read_fish() == before + 1
			and Game.rivalry.received == 0)
	_pail.put(2)
	ok("вклад в копилку не выручка", Game.rivalry.received == 0)


func _worker_catch() -> bool:
	var fish: int = Game.rivalry.received
	var counted: bool = Game.rivalry_active() and Game.rivalry.day == Game.day_number
	var balance: int = _pail.fish
	var already_paid: bool = _rod.paid_day == Game.day_number
	var working: bool = await wait_until(func() -> bool: return _rod.state == Workplace.St.WORK, 5.0)
	if not working:
		return false
	var moved: int = _rod.moved
	_rod._timer = 0.04
	var landed: bool = await wait_until(func() -> bool: return _rod.moved == moved + 1, 2.0)
	# И зачёт, и отказ от него оставляют тот же платёж и ту же зарплату в экономике.
	return landed and _pail.fish == balance + 1 - (0 if already_paid else Balance.WORKER_PAY) \
			and Game.rivalry.received == fish + (1 if counted else 0)


func _check_real_footprint() -> void:
	var wall: Vector2i = _rod.cell + Vector2i.UP
	var before: int = World.get_tile_v(wall)
	World.set_tile(wall.x, wall.y, IDs.T.AIR)
	var open_area: Dictionary = Game.rivalry._footprint(_owner)
	World.set_tile(wall.x, wall.y, IDs.T.STONE)
	var closed_area: Dictionary = Game.rivalry._footprint(_owner)
	World.set_tile(wall.x, wall.y, before)
	ok("реальные стены меняют рабочее покрытие, а не только рисунок зоны",
			open_area.has(wall) and not closed_area.has(wall) and open_area.size() > closed_area.size())


func _has_text(fragment: String) -> bool:
	return (_section().get("rows", []) as Array).any(func(row) -> bool:
		return String(row.get("text", "")).contains(fragment))


func _section() -> Dictionary:
	for section in FarmBoard.build(player)["sections"]:
		if String(section["title"]) == Tr.s("ПРОБА ЯРМАРКИ: ПРУД"):
			return section
	return {}


func _tap_button(journal: JournalPanel, press: Vector2, release: Vector2, swipe: bool = false) -> void:
	var at: InputEventMouseButton = InputEventMouseButton.new()
	at.button_index = MOUSE_BUTTON_LEFT
	at.position = press
	at.pressed = true
	journal._gui_input(at)
	if swipe:
		var drag: InputEventScreenDrag = InputEventScreenDrag.new()
		drag.position = release
		drag.relative = Vector2(0, -36)
		journal._gui_input(drag)
	at.pressed = false
	at.position = release
	journal._gui_input(at)


func _check_opt_in() -> void:
	var baseline: Dictionary = FarmBoard.build(player)
	var journal: JournalPanel = UI.journal
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	ok("обычная игра: ярмарка доступна, без записи нет результатов", not Game.rivalry_active() and _section().is_empty()
			and not Game.save_state().has("rivalry_pond") and not Game.save_state().has("rivalry_pond_enabled")
			and journal._block("rivalry_toggle").has_area() and not baseline.get("rivalry_enabled", true))
	Game.rivalry_pilot = true
	journal.refresh_board()
	var toggle: Rect2 = journal._block("rivalry_toggle")
	var with_button: Dictionary = FarmBoard.build(player)
	baseline.erase("rivalry_enabled")
	with_button.erase("rivalry_enabled")
	ok("флаг добавляет только кнопку: те же разделы, хозяйство и зовущие", toggle.has_area()
			and not bool(journal.board.get("rivalry_enabled", true)) and with_button == baseline
			and not Game.rivalry_active() and journal.rivalry_cards().is_empty())
	_new_day()
	ok("без согласия даже рассвет не открывает замер", Game.rivalry.day < 0 and _section().is_empty())
	var tap: Vector2 = toggle.get_center()
	_tap_button(journal, tap, tap, true)
	_tap_button(journal, Vector2(toggle.position.x - 2.0, tap.y), Vector2(toggle.position.x + 2.0, tap.y))
	ok("свайп и движение пальца через край кнопки не считаются согласием", not Game.rivalry_enabled)
	var stage: int = Game.objective_stage
	_tap_button(journal, tap, tap)
	ok("тап в хозяйстве включает ярмарку до следующего рассвета, не меняет цель и не закрывает окно",
			Game.rivalry_active() and Game.rivalry.day < 0 and not _section().is_empty()
			and Game.objective_stage == stage and journal.visible)
	journal.close()


func _opt_out() -> void:
	var active_snapshot: Dictionary = Game.save_state()
	var trial: FarmRivalry = Game.rivalry
	var best: int = trial.best
	var badges: int = trial.badges
	var journal: JournalPanel = UI.journal
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	var tap: Vector2 = journal._block("rivalry_toggle").get_center()
	var active_farm: Dictionary = FarmBoard.build(player)
	var balance: int = _pail.fish
	var worker: int = _rod.worker
	var stage: int = Game.objective_stage
	var position: Vector2 = player.global_position
	_tap_button(journal, tap, tap)
	var quiet_farm: Dictionary = FarmBoard.build(player)
	var active_sections: Array = active_farm["sections"]
	ok("выход сразу убирает места, значки и баланс, не меняет обычные строки",
			not quiet_farm.has("rivalry") and journal.rivalry_cards().is_empty()
			and active_sections[2]["title"] == "РЫБКИ: ПРУД И САД"
			and quiet_farm["sections"] == active_sections.slice(3)
			and quiet_farm["calls"] == active_farm["calls"] and Game.objective_stage == stage
			and journal.visible and player.global_position == position)
	ok("выход не трогает копилку, работника, запись о рекорде и значки", _pail.fish == balance
			and _rod.worker == worker and trial.best == best and trial.badges == badges)
	journal.close()
	var landed: bool = await _worker_catch()
	_new_day()
	ok("после выхода рыбак приносит улов без замера, окно не накапливается",
			landed and trial.day < 0 and trial.received == 0 and trial.samples.is_empty() and trial.result.is_empty())
	var state: Dictionary = Game.save_state()
	ok("согласие снято в сохранении, значки и рекорд в нём остаются",
			not state.has("rivalry_pond_enabled") and state.get("rivalry_pond", {}).get("best", 0) == best)
	Game.load_state(state)
	ok("загрузка после выхода оставляет двор вне ярмарки", not Game.rivalry_active() and _section().is_empty()
			and Game.rivalry.best == best and Game.rivalry.badges == badges)
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	tap = journal._block("rivalry_toggle").get_center()
	_tap_button(journal, tap, tap)
	ok("повторный вход показывает значки и рекорд, но не выдаёт старое место за новое",
			Game.rivalry_active() and Game.rivalry.day < 0 and journal.rivalry_cards().is_empty()
			and _has_text("Личный рекорд:") and Game.rivalry.badges == badges)
	journal.close()
	# Остальная часть прогона проверяет спад места и пропуск ночи в прежнем активном окне.
	Game.load_state(active_snapshot)


func _board_layout() -> void:
	var journal: JournalPanel = UI.journal
	var was_touch: bool = UI.touch_on
	var was_canvas: Vector2 = UI.force_canvas
	var was_scale: float = UI.ui_scale
	for screen in [[Vector2(1280, 720), false, 1.0], [Vector2(1600, 720), true, 1.5],
			[Vector2(720, 1600), true, 2.0]]:
		UI.force_canvas = screen[0]
		UI.touch_on = screen[1]
		UI.ui_scale = screen[2]
		journal.open()
		journal.show_page(JournalPanel.PAGE_FARM)
		journal.refresh_board()
		journal._lay_key = []
		journal._layout()
		var linked: bool = false
		var sees_score: bool = false
		var sees_forecast: bool = false
		var region: Rect2 = journal._block("rows")
		var strip: Rect2 = journal._block("rivals")
		var toggle: Rect2 = journal._block("rivalry_toggle")
		var label_w: float = ThemeDB.fallback_font.get_string_size(Tr.s("Выключить ярмарку"),
				HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"]).x
		ok("на экране %s кнопка читается и не перекрывает места и строки" % str(screen[0]),
				journal._pr.encloses(toggle) and label_w <= toggle.size.x - 12.0
				and not toggle.intersects(region) and not toggle.intersects(strip) and toggle.size.y >= (44.0 if UI.touch_on else 36.0))
		var cards: Array[Dictionary] = journal.rivalry_cards()
		ok("на экране %s места закреплены отдельной полоской" % str(screen[0]),
				cards.size() == 2 and not strip.intersects(region) and is_equal_approx(strip.size.y, JournalPanel.FARM_RIVALS_H)
				and strip.encloses(cards[0]["rect"]) and strip.encloses(cards[1]["rect"])
				and not (cards[0]["rect"] as Rect2).intersects(cards[1]["rect"])
				and cards[0]["entry"]["self"] and int(cards[0]["entry"]["place"]) == 1)
		for scroll in range(journal.farm_max_scroll() + 1):
			journal.farm_scroll = scroll
			for placed in journal.farm_placed():
				var rect: Rect2 = placed["rect"]
				var line: Dictionary = journal._farm_lines[placed["i"]]
				if String(line["kind"]) == "hint":
					var hint: String = line["row"]["text"]
					if hint.begins_with("Новый рекорд:"):
						sees_score = sees_score or region.grow(0.5).encloses(rect)
					if hint.begins_with("Прогноз потока:"):
						sees_forecast = sees_forecast or region.grow(0.5).encloses(rect)
				var hit: Dictionary = journal.farm_row_at(rect.get_center())
				if String(hit.get("name", "")) == "К удочке" and hit.get("cell") == _rod.cell:
					linked = region.grow(0.5).encloses(rect)
		ok("видны рекорд, прогноз и строка пути на экране %s" % str(screen[0]), sees_score and sees_forecast and linked)
	journal.close()
	journal.show_page(JournalPanel.PAGE_DIARY)
	UI.touch_on = was_touch
	UI.ui_scale = was_scale
	UI.force_canvas = was_canvas


## Ярмарка на всех языках игры и трёх экранах (ПК, телефон лёжа и стоя): надпись кнопки — в
## кнопке, заголовок раздела с пометкой — в одну строку колонки, имя в кружке места — до очков.
func _board_fit() -> void:
	var journal: JournalPanel = UI.journal
	var font: Font = ThemeDB.fallback_font
	var fs: int = UI.FONT["small"]
	var was_touch: bool = UI.touch_on
	var was_canvas: Vector2 = UI.force_canvas
	var was_scale: float = UI.ui_scale
	var original: String = Tr.language()
	var problems: Array[String] = []
	var layouts: int = 0
	for code in LANGS:
		Tr.set_language(code, false)
		for screen in FIT_SCREENS:
			UI.force_canvas = screen[0]
			UI.touch_on = screen[1]
			UI.ui_scale = screen[2]
			journal.open()
			journal.show_page(JournalPanel.PAGE_FARM)
			journal.refresh_board()
			journal._lay_key = []
			journal._layout()
			layouts += 1
			var where: String = "%s %s" % [code, str(screen[0])]
			var room: float = journal._block("rivalry_toggle").size.x - 12.0
			for label in [Tr.s("Включить ярмарку"), Tr.s("Выключить ярмарку")]:
				var label_w: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				if label_w > room:
					problems.append("%s: кнопка «%s» %.0f > %.0f px" % [where, label, label_w, room])
			var rows: Rect2 = journal._block("rows")
			var cols: int = journal._farm_cols
			var col_w: float = floorf((rows.size.x - JournalPanel.COL_GAP * float(cols - 1)) / float(cols))
			for line in journal._farm_lines:
				if String(line["kind"]) != "head":
					continue
				var head: String = String(line["title"])
				var head_w: float = font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				if String(line["note"]) != "":
					head += " " + String(line["note"])
					head_w += 10.0 + font.get_string_size(String(line["note"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				if head_w > col_w:
					problems.append("%s: заголовок «%s» %.0f > %.0f px" % [where, head, head_w, col_w])
			for card in journal.rivalry_cards():
				var entry: Dictionary = card["entry"]
				var score_w: float = font.get_string_size(str(int(entry["score"])), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var name_room: float = (card["rect"] as Rect2).size.x - 45.0 - score_w
				var name_w: float = font.get_string_size(String(entry["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				if name_w > name_room:
					problems.append("%s: кружок «%s» %.0f > %.0f px" % [where, String(entry["name"]), name_w, name_room])
	Tr.set_language(original, false)
	journal.close()
	journal.show_page(JournalPanel.PAGE_DIARY)
	UI.touch_on = was_touch
	UI.ui_scale = was_scale
	UI.force_canvas = was_canvas
	ok("ярмарка на %d языках и %d экранах: кнопка, заголовки разделов и кружки мест в своих рамках (%d раскладок)" % [
			LANGS.size(), FIT_SCREENS.size(), layouts], problems.is_empty() and layouts == LANGS.size() * FIT_SCREENS.size(),
			" / ".join(problems.slice(0, 6)))

func _board_language() -> void:
	var original: String = Tr.language()
	Tr.set_language("en", false)
	var board: Dictionary = FarmBoard.build(player)
	var entries: Array = board.get("rivalry", [])
	var sections: Array = board["sections"]
	var example: Dictionary = FarmBoard._rivalry_forecast({"points": 0, "extra": 1, "at_cap": false})
	ok("английский прогноз сохраняет число рыбок и условие про зарплату",
			String(example["text"]).begins_with("Flow forecast: 0 pts.")
			and String(example["text"]).contains("1 fish") and String(example["text"]).contains("wages"))
	ok("ярмарка: названия мест, значков и сам переключатель по-английски",
			entries.size() == 2 and entries[0]["name"] == "You" and entries[1]["name"] == "Record"
			and sections[0]["title"] == "FAIR TRIAL: POND" and sections[1]["title"] == "FARM BADGES"
			and Tr.s("Включить ярмарку") == "Join the fair" and Tr.s("Выключить ярмарку") == "Leave the fair")
	Tr.set_language(original, false)


func _reload_and_rest() -> void:
	var snapshot: Dictionary = Game.rivalry.save_state()
	var state: Dictionary = Save.decode(Save.encode({"game": Game.save_state()}))
	ok("зачёт сериализуется в снимок мира", state.has("game"))
	if not state.has("game"):
		return
	Game.rivalry = FarmRivalry.new()
	Game.load_state(state["game"])
	ok("сейв вернул согласие, окно и рекорд без повтора смены", Game.rivalry_active() and Game.rivalry.save_state() == snapshot)
	Game.rivalry.dawn(Game.day_number, _owner)
	ok("повтор того же рассвета ничего не меняет", Game.rivalry.save_state() == snapshot)
	Away.apply(Balance.DAY_LENGTH)
	ok("отдых мира не двигает окно и не даёт очки", Game.rivalry.save_state() == snapshot)


func _disabled_modes() -> void:
	Game.creative = true
	ok("в мастерской нет кнопки или зачёта", not Game.rivalry_available() and _section().is_empty()
			and not Game.set_rivalry_enabled(true))
	Game.creative = false
	var backup_role: int = Net.role
	Net.role = Net.Role.HOST
	ok("в сетевой игре нет кнопки, зачёта и согласия в снимке", not Game.rivalry_available()
			and not Game.save_state().has("rivalry_pond") and not Game.save_state().has("rivalry_pond_enabled"))
	Net.role = backup_role
