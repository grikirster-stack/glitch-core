class_name FarmRivalry
extends RefCounted
## Проба ярмарки (ADR-034): прудовый счёт, садовая торговля и итог двух цепочек после зарплат.
## Один мировой счёт; сравнение с прошлым рекордом или с отдельным учебным двором.

const PondPractice = preload("res://scripts/world/pond_practice.gd")
const WINDOW: int = 3
const SCORE_RULES: int = 2
const CELL_REACH: int = 3
const MAX_RODS: int = 256
const MAX_CELLS: int = MAX_RODS * 25  # 25 клеток в открытом ромбе на три шага
const AMOUNT_LIMIT: int = 9999
const POND_SCORE_LIMIT: int = 85
const FLOW_NET_LIMIT: int = 15
const FLOW_PER_FISH: int = 4
const BADGE_FIRST_CATCH: int = 1
const BADGE_SELF_FUNDED: int = 2
const BADGE_WORKING_AREA: int = 4
const BADGE_GARDEN_MARKET: int = 8
const BADGE_YARD_SURPLUS: int = 16
const POND_BADGES: int = BADGE_FIRST_CATCH | BADGE_SELF_FUNDED | BADGE_WORKING_AREA
const BADGE_MASK: int = POND_BADGES | BADGE_GARDEN_MARKET | BADGE_YARD_SURPLUS
const BADGE_AREA_CELLS: int = 30
const MARKET_BADGE_SHIFTS: int = 2
const YARD_BADGE_SHIFTS: int = 2

var day: int = -1
var received: int = 0
var fishing_pay: int = 0
## Зарплата котика на другом месте попадёт в зачёт, только если он ещё и принёс улов.
var other_pay: Dictionary = {}
var rods: Dictionary = {}
## Фактически оплаченные продажи сборщика и продавца; не часть прудового результата.
var market_today: Dictionary = {}
var samples: Array[Dictionary] = []
var result: Dictionary = {}
var best: int = 0
## Результат старого подсчёта виден как память, но не занимает место в новом.
var old_best: int = 0
## С чем сравнивали последний результат: свой рекорд до его начисления.
var target: int = 0
var badges: int = 0
var practice: PondPractice = PondPractice.new()
var practice_result: Dictionary = {}


## Одинаковые очки — одно место. ID нужен только для порядка кружков при ничьей.
static func ranked(entries: Array[Dictionary]) -> Array[Dictionary]:
	var rows: Array[Dictionary] = entries.duplicate(true)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_score: int = int(a["score"])
		var b_score: int = int(b["score"])
		return int(a["id"]) < int(b["id"]) if a_score == b_score else a_score > b_score)
	var previous: int = -1
	var rank: int = 0
	for index in rows.size():
		var score: int = int(rows[index]["score"])
		if rows.size() > 1 and score != previous and int(rows[0]["score"]) > 0:
			rank = index + 1
		rows[index]["place"] = rank
		previous = score
	return rows


func has_badge(mark: int) -> bool:
	return (badges & mark) != 0


func note_wage(paid_on: int, employee: int, at_rod: bool, amount: int) -> void:
	if day < 0 or paid_on != day or employee <= 0 or amount <= 0:
		return
	if at_rod:
		fishing_pay = mini(fishing_pay + amount, AMOUNT_LIMIT)
	else:
		other_pay[employee] = mini(int(other_pay.get(employee, 0)) + amount, AMOUNT_LIMIT)


func paid(caught_on: int, cell: Vector2i, amount: int, employee: int) -> void:
	if day < 0 or caught_on != day or amount <= 0:
		return
	# Котик может заняться рыбалкой после работы у корзины. Рыбка за смену одна.
	fishing_pay = mini(fishing_pay + int(other_pay.get(employee, 0)), AMOUNT_LIMIT)
	other_pay.erase(employee)
	received = mini(received + amount, AMOUNT_LIMIT)
	if rods.size() < MAX_RODS:
		rods[cell] = true


func note_market_sale(sold_on: int, amount: int, from_garden: bool) -> void:
	if day < 0 or sold_on != day or amount <= 0:
		return
	var key: String = "sales" if from_garden else "outside"
	market_today[key] = mini(int(market_today.get(key, 0)) + 1, AMOUNT_LIMIT)
	if from_garden:
		market_today["fish"] = mini(int(market_today.get("fish", 0)) + amount, AMOUNT_LIMIT)


func market_shifts() -> int:
	var count: int = 0
	for shift in samples:
		var market: Dictionary = shift.get("market", {})
		if int(market.get("sales", 0)) > 0:
			count += 1
	return count


## Для хозяина: известный автоматический приход пруда и сада минус все уже выплаченные зарплаты.
## Не используем как счёт Снежка и не считаем неизвестную зарплату старых срезов нулём.
func yard_now(all_wages: int) -> Dictionary:
	if day < 0:
		return {}
	return _yard_balance(received, int(market_today.get("fish", 0)), all_wages)


func yard_last() -> Dictionary:
	return {} if samples.is_empty() else _yard_after(samples.back())


## Сад и пруд оба принесли рыбки; зарплаты действительно платили, и после них что-то осталось.
func yard_shifts() -> int:
	var count: int = 0
	for shift in samples:
		var balance: Dictionary = _yard_after(shift)
		if not balance.is_empty() and balance["pond"] > 0 and balance["garden"] > 0 \
				and balance["wages"] > 0 and balance["left"] > 0:
			count += 1
	return count


static func _yard_after(shift: Dictionary) -> Dictionary:
	var market: Dictionary = shift.get("market", {})
	return _yard_balance(int(shift["fish"]), int(market.get("fish", 0)), int(shift.get("yard_pay", -1)))


static func _yard_balance(pond: int, garden: int, wages: int) -> Dictionary:
	if wages < 0 or (pond == 0 and garden == 0 and wages == 0):
		return {}
	return {"pond": pond, "garden": garden, "wages": wages, "left": pond + garden - wages}


func remove_rod(cell: Vector2i) -> void:
	rods.erase(cell)


func dawn(next_day: int, owner: int, skipped: bool = false, yard_pay: int = -1) -> void:
	if next_day <= day:
		return
	var completed: bool = day >= 0 and next_day == day + 1 and not skipped
	if completed:
		var sample: Dictionary = {"fish": received, "pay": fishing_pay, "cells": _footprint(owner)}
		if not market_today.is_empty():
			sample["market"] = market_today.duplicate()
		if yard_pay >= 0:
			sample["yard_pay"] = mini(yard_pay, AMOUNT_LIMIT)
		samples.append(sample)
		if samples.size() > WINDOW:
			samples.pop_front()
		if received > 0:
			badges |= BADGE_FIRST_CATCH
		if not has_badge(BADGE_GARDEN_MARKET) and market_shifts() >= MARKET_BADGE_SHIFTS:
			badges |= BADGE_GARDEN_MARKET
		if not has_badge(BADGE_YARD_SURPLUS) and yard_shifts() >= YARD_BADGE_SHIFTS:
			badges |= BADGE_YARD_SURPLUS
		if samples.size() == WINDOW:
			_update_result()
	else:
		samples.clear()
		result.clear()
	practice.dawn(completed, WINDOW, CELL_REACH, WorldPack.day_length())
	practice_result = evaluate(practice.samples)
	day = next_day
	_clear_shift()


func _clear_shift() -> void:
	received = 0
	fishing_pay = 0
	other_pay.clear()
	rods.clear()
	market_today.clear()


## Не сшиваем смены до и после паузы. Успехи этого двора остаются в сохранении.
func stop_measurement() -> void:
	day = -1
	_clear_shift()
	samples.clear()
	result.clear()
	target = 0
	set_practice_enabled(false)


## Смена соперника не стирает личный рекорд, улов, зарплату или значки.
func set_practice_enabled(enabled: bool) -> void:
	practice.enabled = enabled
	practice.reset_window()
	practice_result.clear()


func _update_result() -> void:
	result = evaluate(samples)
	target = best
	best = maxi(best, int(result["score"]))
	if int(result["profitable"]) == WINDOW:
		badges |= BADGE_SELF_FUNDED
	if int(result["area"]) >= BADGE_AREA_CELLS:
		badges |= BADGE_WORKING_AREA


func _footprint(owner: int) -> Dictionary:
	var cells: Dictionary = {}
	for location in rods:
		var rod: WorkRod = World.machines.get(location) as WorkRod
		if not is_instance_valid(rod) or rod.is_queued_for_deletion() or rod.owner_uid != owner:
			continue
		var pail: FishPail = rod.linked_pail()
		if pail == null or pail.owner_uid != owner:
			continue
		var zone: Dictionary = pail.zone()
		for cell in FishPail.flood(rod.cell, CELL_REACH):
			if World.in_bounds(cell.x, cell.y) and zone.has(cell):
				cells[cell] = true
	return cells


## Если бы текущая смена закрылась с уже выплаченными уловом и зарплатами.
## Только про поток: будущее покрытие, улов и зарплаты не обещаем, книгу не меняем.
func next_flow() -> Dictionary:
	if day < 0 or samples.size() < WINDOW - 1:
		return {}
	var a: int = _net(samples[samples.size() - 2])
	var b: int = _net(samples.back())
	var today: int = received - fishing_pay
	var high: int = maxi(a, b)
	var typical: int = clampi(today, mini(a, b), high)
	var points: int = _flow_points(typical)
	var possible_net: int = mini(high, AMOUNT_LIMIT - fishing_pay)
	var extra: int = maxi(0, typical) + 1 - today if points < _flow_points(possible_net) else 0
	return {"points": points, "extra": extra, "at_cap": points == _flow_points(FLOW_NET_LIMIT)}


static func _net(shift: Dictionary) -> int:
	return int(shift["fish"]) - int(shift["pay"])


static func _flow_points(net: int) -> int:
	return FLOW_PER_FISH * clampi(net, 0, FLOW_NET_LIMIT)


## Результат трёх полных смен. Предел автоматизации в пробе — только 5 за рыбака;
## не выдаём неотслеживаемые прилавок и почту за нулевые результаты полного зачёта.
static func evaluate(window: Array[Dictionary]) -> Dictionary:
	if window.size() != WINDOW:
		return {}
	var net: Array[int] = []
	var ran: int = 0
	var profitable: int = 0
	for shift in window:
		var remainder: int = _net(shift)
		net.append(remainder)
		if remainder > 0:
			profitable += 1
		if int(shift["fish"]) > 0:
			ran += 1
	net.sort()
	var area: int = 0
	var older: Dictionary = window[0]["cells"]
	var previous: Dictionary = window[1]["cells"]
	for cell in window[2]["cells"]:
		if older.has(cell) or previous.has(cell):
			area += 1
	var flow: int = _flow_points(net[1])
	var coverage: int = mini(20, floori(float(area) / 5.0))
	var chain: int = 5 if ran >= 2 else 0
	return {"net": net[1], "flow": flow, "area": area, "coverage": coverage, "ran": ran,
			"profitable": profitable, "chain": chain, "score": flow + coverage + chain}


func save_state() -> Dictionary:
	var opponent: Dictionary = practice.save_state()
	if day < 0 and best == 0 and old_best == 0 and badges == 0 and opponent.is_empty():
		return {}
	var data: Dictionary = {"rules": SCORE_RULES, "day": day, "fish": received, "fishing_pay": fishing_pay,
			"other_pay": other_pay.duplicate(), "rods": rods.keys(), "samples": samples.duplicate(true),
			"best": best, "old_best": old_best, "target": target, "badges": badges}
	if not market_today.is_empty():
		data["market_today"] = market_today.duplicate()
	if not opponent.is_empty():
		data["practice"] = opponent
	return data


static func _read_cells(raw: Variant, limit: int) -> Dictionary:
	var cells: Dictionary = {}
	if not (raw is Array or raw is Dictionary):
		return cells
	for cell in raw:
		if cells.size() >= limit:
			break
		if cell is Vector2i and World.in_bounds(cell.x, cell.y):
			cells[cell] = true
	return cells


static func _saved_amount(raw: Dictionary, key: String, limit: int) -> int:
	var value: Variant = raw.get(key)
	return clampi(value, 0, limit) if value is int else 0


static func _read_market(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var sales: int = _saved_amount(raw, "sales", AMOUNT_LIMIT)
	var fish: int = _saved_amount(raw, "fish", AMOUNT_LIMIT)
	var outside: int = _saved_amount(raw, "outside", AMOUNT_LIMIT)
	var valid: Dictionary = {}
	if sales > 0 and fish >= sales:
		valid["sales"] = sales
		valid["fish"] = fish
	if outside > 0:
		valid["outside"] = outside
	return valid


static func restore(raw: Variant, today: int, resume: bool) -> FarmRivalry:
	var trial: FarmRivalry = FarmRivalry.new()
	if not raw is Dictionary:
		return trial
	var saved_badges: Variant = raw.get("badges")
	if saved_badges is int and saved_badges >= 0:
		trial.badges = saved_badges & BADGE_MASK
	trial.old_best = _saved_amount(raw, "old_best", POND_SCORE_LIMIT)
	if raw.get("rules") != SCORE_RULES:
		trial.badges &= POND_BADGES
		trial.old_best = maxi(trial.old_best, _saved_amount(raw, "best", POND_SCORE_LIMIT))
		return trial
	trial.best = _saved_amount(raw, "best", POND_SCORE_LIMIT)
	var saved_day: Variant = raw.get("day")
	if not resume or not saved_day is int or saved_day != today or today <= 0:
		trial.practice.load_state(raw.get("practice"), false, 0, CELL_REACH)
		return trial
	trial.day = today
	trial.received = _saved_amount(raw, "fish", AMOUNT_LIMIT)
	trial.fishing_pay = _saved_amount(raw, "fishing_pay", AMOUNT_LIMIT)
	trial.market_today = _read_market(raw.get("market_today"))
	var elsewhere: Variant = raw.get("other_pay")
	if elsewhere is Dictionary:
		for employee in range(1, Workers.NAMES.size() + 1):
			var amount: Variant = elsewhere.get(employee)
			if amount is int and amount > 0:
				trial.other_pay[employee] = mini(amount, AMOUNT_LIMIT)
	trial.rods = _read_cells(raw.get("rods"), MAX_RODS)
	var saved: Variant = raw.get("samples")
	if saved is Array:
		for shift in saved.slice(maxi(0, saved.size() - WINDOW)):
			if shift is Dictionary:
				var sample: Dictionary = {"fish": _saved_amount(shift, "fish", AMOUNT_LIMIT),
						"pay": _saved_amount(shift, "pay", AMOUNT_LIMIT),
						"cells": _read_cells(shift.get("cells"), MAX_CELLS)}
				var market: Dictionary = _read_market(shift.get("market"))
				if not market.is_empty():
					sample["market"] = market
				var pay: Variant = shift.get("yard_pay")
				if pay is int and pay >= 0:
					sample["yard_pay"] = mini(int(pay), AMOUNT_LIMIT)
				trial.samples.append(sample)
	trial.result = evaluate(trial.samples)
	trial.target = _saved_amount(raw, "target", trial.best)
	trial.practice.load_state(raw.get("practice"), true, trial.samples.size(), CELL_REACH)
	trial.practice_result = evaluate(trial.practice.samples)
	return trial
