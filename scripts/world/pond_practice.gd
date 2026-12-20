extends RefCounted
## Учебный двор Снежка: отдельный пруд и одна удочка. Ни Node, ни ресурсы мира ему не нужны.
## Считаем только целую сыгранную смену, с шагом в одну секунду и темпом времени этого мира.

const POND_WIDTH: int = 8
const POND_DEPTH: int = 2
const ROD: Vector2i = Vector2i.ZERO
const PAIL: Vector2i = Vector2i(-2, 0)

var enabled: bool = false
var measuring: bool = false
var samples: Array[Dictionary] = []
var _ran: bool = false
var stock: float = float(capacity()) * Balance.FISH_LAKE_START
var bank: int = mini(Balance.PAIL_CAP, 2 * Balance.WORKER_PAY)


static func capacity() -> int:
	return Fishery.capacity(POND_WIDTH * POND_DEPTH, false)


func reset_window() -> void:
	measuring = false
	samples.clear()


func dawn(completed: bool, window_size: int, cell_reach: int, day_scale: float = 1.0) -> void:
	if not enabled:
		return
	if measuring and completed:
		samples.append(_play_shift(cell_reach, day_scale))
		if samples.size() > window_size:
			samples.pop_front()
	else:
		samples.clear()
	measuring = true


func _play_shift(cell_reach: int, day_scale: float) -> Dictionary:
	_ran = true
	var cap: int = capacity()
	var pond: Dictionary = {"fish": stock}
	var reachable: Dictionary = FishPail.flood(PAIL, FishPail.reach_of(1), _tile_at)
	# Снежок утром забирает излишки в свой амбар: зарплата и улов идут через копилку.
	bank = mini(bank, 2 * Balance.WORKER_PAY)
	var wage: int = Balance.WORKER_PAY if bank >= Balance.WORKER_PAY and reachable.has(ROD) else 0
	bank -= wage
	var caught: int = 0
	var bite: float = INF
	var arrival: float = INF
	var ready: float = 1.0
	var carrying: bool = false
	var trip_scale: float = Balance.PLAY_LIGHT / (Balance.DAY_LENGTH * (Balance.NIGHT_START - Balance.NIGHT_END))
	var growth_step: float = Balance.DAY_LENGTH / Balance.PLAY_CYCLE
	var light_seconds: float = Balance.PLAY_LIGHT * day_scale
	var cycle_seconds: float = Balance.PLAY_CYCLE * day_scale
	for second in ceili(cycle_seconds):
		if wage > 0 and second < light_seconds:
			if second >= arrival:
				if carrying and bank < Balance.PAIL_CAP:
					caught += 1
					bank += 1
				carrying = false
				arrival = INF
				ready = second + 1.0
			if second >= bite:
				carrying = Fishery.take(pond)
				bite = INF
			if second >= ready and arrival == INF and bank < Balance.PAIL_CAP and Fishery.bites(pond):
				var trip: float = Fishery.worker_trip(float(pond["fish"])) * trip_scale
				arrival = second + trip
				bite = second + 0.5 * trip
		var fish: float = float(pond["fish"])
		var elapsed: float = minf(1.0, cycle_seconds - second)
		pond["fish"] = minf(float(cap), fish + Fishery.growth(fish, cap, growth_step * elapsed))
	# Как у WorkRod перед сном, уже вынутую из пруда рыбу относим в копилку.
	if carrying and bank < Balance.PAIL_CAP:
		caught += 1
		bank += 1
	stock = float(pond["fish"])
	return {"fish": caught, "pay": wage, "cells": _footprint(reachable, cell_reach) if caught > 0 else {}}


static func _tile_at(cell: Vector2i) -> int:
	if cell.x > 0 and cell.x <= POND_WIDTH and cell.y >= 1 and cell.y <= POND_DEPTH:
		return IDs.T.WATER
	return IDs.T.STONE if cell.y >= 1 else IDs.T.AIR


static func _footprint(reachable: Dictionary, cell_reach: int) -> Dictionary:
	var cells: Dictionary = {}
	for cell in FishPail.flood(ROD, cell_reach, _tile_at):
		if reachable.has(cell):
			cells[cell] = true
	return cells


func save_state() -> Dictionary:
	if not enabled and not _ran:
		return {}
	var packed: Array[Dictionary] = []
	for sample in samples:
		packed.append({"fish": sample["fish"], "pay": sample["pay"]})
	return {"enabled": enabled, "measuring": measuring, "ran": _ran, "stock": stock,
			"bank": bank, "samples": packed}


func load_state(raw: Variant, resume: bool, max_samples: int, cell_reach: int) -> void:
	if not raw is Dictionary:
		return
	enabled = raw.get("enabled") == true
	_ran = raw.get("ran") == true
	var saved_stock: Variant = raw.get("stock")
	if _ran and (saved_stock is float or saved_stock is int) and is_finite(float(saved_stock)):
		stock = clampf(float(saved_stock), 0.0, float(capacity()))
	var saved_bank: Variant = raw.get("bank")
	if _ran and saved_bank is int:
		bank = clampi(saved_bank, 0, Balance.PAIL_CAP)
	measuring = resume and enabled and raw.get("measuring") == true
	var saved: Variant = raw.get("samples")
	if not measuring or not _ran or not saved is Array or max_samples <= 0:
		return
	var reachable: Dictionary = FishPail.flood(PAIL, FishPail.reach_of(1), _tile_at)
	var cells: Dictionary = _footprint(reachable, cell_reach)
	for sample in saved.slice(maxi(0, saved.size() - max_samples)):
		if sample is Dictionary and sample.get("fish") is int and sample.get("pay") is int:
			var fish: int = clampi(sample["fish"], 0, Balance.PAIL_CAP)
			var pay: int = clampi(sample["pay"], 0, Balance.WORKER_PAY)
			samples.append({"fish": fish, "pay": pay, "cells": cells if fish > 0 else {}})
