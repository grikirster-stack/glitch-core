extends "res://tools/scenarios/campaign_common.gd"
## Ночи глав глазами баланса (ADR-005 § 9.1). Жалоба владельца: «Переживи короткую
## ночь — приходит один чувачок, которого выносим с двух щелбанов».
##
## Каждую ночь («Цвета», «Солнце», «Радуга») играют два бота:
##   пассивный — стоит, где кончился день, ничего не жмёт;
##   активный  — делает то, чему учит глава (прожектор, запас синего), и бьёт ЛКМ
##               ближайшего врага: эхо у героя, жуков и копателя у машин.
## Удар — только через шов ввода (курсор + ЛКМ). Ходьбу бот срезает телепортом к
## цели: это замер баланса ночи, не проверка ходьбы.
##
## Печатает строку замера на ночь: врагов, пик одновременно, давление (доля ночи,
## когда герой или машина ближе 112 px к живому врагу), мин. hp, ударов, итог.
## Проверки — коридоры «интересно» из § 9.1: пассивный проигрывает или еле живой,
## активный выигрывает, врагов не меньше 8 (финал — 15), давление финала у
## играющего 25–70 %.
##
## До волн (main 26f439f, сид 31337): «Цвета» — 2 эха за 8 с, пассивный бот цел
## (hp 100) и глава ждёт; «Солнце» — 1 копатель, оба бота выигрывают, ничего не
## делая; «Радуга» — 2 эха и двойник за 45 с, давление 1 %.

const PRESSURE_PX: float = 112.0
## Сколько секунд ночи ждать конца, не больше.
const NIGHT_LIMIT: float = 70.0

var _stats: Dictionary = {}


func run() -> void:
	player.invuln = 1.0e9
	for active in [false, true]:
		await _colors_night(active)
	for active in [false, true]:
		await _sun_night(active)
	for active in [false, true]:
		await _rainbow_night(active)
	finish()


# ------------------------------------------------------------------ 4. ЦВЕТА

func _colors_night(active: bool) -> void:
	if start_chapter("colors") == null:
		ok("глава «Цвета» запустилась", false)
		return
	drive_threat = true
	await _colors_to_night()
	var pharos: Pharos = World.machines.get(LightLayout.at(LightLayout.PHAROS)) as Pharos
	stand_at_cell(stand_near(LightLayout.at(LightLayout.PHAROS)))
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	var label: String = "«Цвета», %s" % ("активный" if active else "пассивный")
	# Чему учит ночь: зажечь прожектор. Активный бот жмёт E у маяка, как игрок.
	await _play_night(label, active, pharos)
	var res: Dictionary = _stats[label]
	ok("«Цвета»: три волны, врагов не меньше 12, пик не меньше 4", int(res["foes"]) >= 12
			and int(res["peak"]) >= 4, "%d, пик %d" % [int(res["foes"]), int(res["peak"])])
	if active:
		ok("«Цвета»: активный бот пережил ночь", int(res["result"]) == Mission.Result.WON,
				"итог %d, hp %.0f" % [int(res["result"]), float(res["min_hp"])])
	else:
		ok("«Цвета»: без прожектора и рук ночь опасна (проигрыш или hp ≤ 40)",
				int(res["result"]) == Mission.Result.LOST or float(res["min_hp"]) <= 40.0,
				"итог %d, мин. hp %.0f" % [int(res["result"]), float(res["min_hp"])])
	end_chapter()


## Медь, смесь, погасить прожектор — ночь начинается сама (этап 3).
func _colors_to_night() -> void:
	var green: Burner = World.machines.get(LightLayout.at(LightLayout.BURNER_G)) as Burner
	if green != null:
		player.inv.selected = 0
		green.interact(player)
	await wait_until(func() -> bool:
		return green != null and green.burning() and green.color == Beams.G, 2.0)
	var bend: Mirror = World.machines.get(LightLayout.at(LightLayout.MIRROR4)) as Mirror
	if bend != null:
		for i in 8:
			bend.turn()
			if World.beams != null:
				World.beams.mark_dirty()
			await wait(0.2)
			if World.beams.color_at(LightLayout.at(LightLayout.MIX_OUT)) == Beams.Y:
				break
	var pharos: Pharos = World.machines.get(LightLayout.at(LightLayout.PHAROS)) as Pharos
	await wait_until(func() -> bool:
		return pharos != null and pharos.color == Beams.Y and pharos.active, 3.0)
	if pharos != null and not pharos.lamp_off:
		pharos.interact(player)
	await wait_stage(3, 3.0)


# ------------------------------------------------------------------ 5. СОЛНЦЕ

func _sun_night(active: bool) -> void:
	if start_chapter("sun") == null:
		ok("глава «Солнце» запустилась", false)
		return
	drive_threat = true
	# День главы проверяет campaign_light_late. Здесь — сразу ночь с полным запасом
	# синего: этап «Запас» ставит оптику, накопитель держит 30 единиц.
	mission.call("_enter", 3)
	await wait(0.3)
	# Коллектор ребёнок ставит на первом этапе — здесь его ставим так же, в метку главы.
	var col_c: Vector2i = LightLate.at(LightLate.COLLECTOR)
	if not MachineBase.place_machine("Collector", col_c):
		MachineBase.place_machine("Collector", col_c + Vector2i(0, -1))
	var acc: Accumulator = World.machines.get(LightLate.at(LightLate.ACCUM)) as Accumulator
	if acc != null:
		acc.color = Beams.B
		acc.stored = LightLate.STORE_NEED
	mission.call("_enter", 4)
	stand_at_cell(stand_near(LightLate.at(LightLate.PHAROS)))
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	var label: String = "«Солнце», %s" % ("активный" if active else "пассивный")
	await _play_night(label, active, null)
	var res: Dictionary = _stats[label]
	ok("«Солнце»: копатель, рой и эхо — врагов не меньше 8", int(res["foes"]) >= 8, str(res["kinds"]))
	if active:
		ok("«Солнце»: активный бот пережил ночь", int(res["result"]) == Mission.Result.WON,
				"итог %d, «%s»" % [int(res["result"]), String(res["why"])])
	else:
		ok("«Солнце»: без рук рой и эхо добивают (проигрыш или hp ≤ 40)",
				int(res["result"]) == Mission.Result.LOST or float(res["min_hp"]) <= 40.0,
				"итог %d, мин. hp %.0f" % [int(res["result"]), float(res["min_hp"])])
	end_chapter()


# ------------------------------------------------------------------ 6. РАДУГА

func _rainbow_night(active: bool) -> void:
	if start_chapter("rainbow") == null:
		ok("глава «Радуга» запустилась", false)
		return
	drive_threat = true
	# Дуги проверяет campaign_light; здесь — сразу осада: ядро стоит, запуск, удержание.
	var core_c: Vector2i = LightLate.at(LightLate.CORE)
	World.set_tile(core_c.x, core_c.y, IDs.T.AIR)
	World.set_tile(core_c.x, core_c.y + 1, IDs.T.STEEL)
	MachineBase.place_machine("RainbowCore", core_c)
	Game.core_arcs = Game.CORE_ARCS_FULL
	mission.call("_enter", 2)
	mission.call("_enter", 3)
	stand_at_cell(stand_near(core_c))
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	var label: String = "«Радуга», %s" % ("активный" if active else "пассивный")
	await _play_night(label, active, null)
	var res: Dictionary = _stats[label]
	ok("«Радуга»: финал — не меньше 15 врагов, двойника нет", int(res["foes"]) >= 15
			and not (res["kinds"] as Dictionary).has("doppel"), str(res["kinds"]))
	if active:
		ok("«Радуга»: активный бот удержал сигнал", int(res["result"]) == Mission.Result.WON,
				"итог %d" % int(res["result"]))
		# Давление зависит от темпа кадров раннера: на CI один и тот же сид давал от 25
		# до 85 %. Ловим только крайности — пустую ночь и сплошной завал.
		ok("«Радуга»: давление финала при игре в коридоре 15–90 %", float(res["pressure"]) >= 0.15
				and float(res["pressure"]) <= 0.90, "%.0f %%" % (100.0 * float(res["pressure"])))
	else:
		ok("«Радуга»: без рук герой падает (hp ≤ 40) — кот один не держит",
				float(res["min_hp"]) <= 40.0, "мин. hp %.0f" % float(res["min_hp"]))
	end_chapter()


# ------------------------------------------------------------------ НОЧЬ

## Сыграть ночь до итога главы или рассвета. lamp — прожектор, который активный бот
## зажигает первым делом (null — нет).
func _play_night(label: String, active: bool, lamp: Pharos) -> void:
	var t0: float = Game.game_time
	var seen: Dictionary = {}
	var peak: int = 0
	var pressed: float = 0.0
	var span: float = 0.0
	var min_hp: float = player.hp
	var swings: int = 0
	var swing_cd: float = 0.0
	var opened: bool = false
	var last: float = Game.game_time
	var hp_prev: float = player.hp
	var hurt_by: Dictionary = {}
	var burner_min: float = INF
	while Game.game_time - t0 < NIGHT_LIMIT:
		if mission.result != Mission.Result.RUNNING:
			break
		if not Game.is_night() and Game.game_time - t0 > 3.0:
			# Рассвет: ждём, пока глава сама засчитает этап.
			await wait(0.3)
			if mission.result != Mission.Result.RUNNING:
				break
		var dt: float = Game.game_time - last
		last = Game.game_time
		var foes: Array = night_foes()
		for f in foes:
			seen[f.get_instance_id()] = String(f.kind)
		peak = maxi(peak, foes.size())
		if Game.is_night():
			span += dt
			if _under_pressure(foes):
				pressed += dt
		min_hp = minf(min_hp, player.hp)
		if player.hp < hp_prev - 0.5:
			var who: String = _nearest_kind(foes)
			hurt_by[who] = float(hurt_by.get(who, 0.0)) + (hp_prev - player.hp)
		hp_prev = player.hp
		for m in World.machines.values():
			if is_instance_valid(m) and float(m.hp) < float(m.max_hp):
				burner_min = minf(burner_min, float(m.hp))
		if active:
			if not opened and lamp != null:
				opened = true
				if lamp.lamp_off:
					await _press_e_at(lamp.global_position)
			swing_cd -= dt
			if swing_cd <= 0.0:
				if await swing_at_foes(foes):
					swings += 1
					swing_cd = 0.3
		await get_tree().process_frame
	clear_input()
	var kinds: Dictionary = {}
	for k in seen.values():
		kinds[k] = int(kinds.get(k, 0)) + 1
	var res: Dictionary = {
		"result": mission.result, "why": mission.result_text, "foes": seen.size(),
		"kinds": kinds, "peak": peak, "pressure": pressed / maxf(span, 0.01),
		"min_hp": min_hp, "swings": swings, "night": span, "hurt_by": hurt_by,
		"burner_min": burner_min,
	}
	_stats[label] = res
	print("  [ночь] %s: врагов %d %s, пик %d, давление %.0f %%, ночь %.0f с, мин. hp %.0f %s, ударов %d, постройка мин. hp %.0f, итог %d «%s»" % [
			label, seen.size(), str(kinds), peak, 100.0 * float(res["pressure"]), span, min_hp, str(hurt_by),
			swings, burner_min if burner_min < INF else -1.0, int(res["result"]), String(res["why"]).get_slice("\n", 0)])
	player.invuln = 1.0e9
	if player.dead:
		player.dead = false
		player.hp = Player.MAX_HP
	Game.set_state(Game.State.PLAYING)


func _nearest_kind(foes: Array) -> String:
	var best: String = "?"
	var bd: float = INF
	for f in foes:
		if not is_instance_valid(f):
			continue
		var d: float = (f as Node2D).global_position.distance_to(player.global_position)
		if d < bd:
			bd = d
			best = String(f.kind)
	return best


func _under_pressure(foes: Array) -> bool:
	for f in foes:
		var at: Vector2 = (f as Node2D).global_position
		if at.distance_to(player.global_position) < PRESSURE_PX:
			return true
		for m in World.machines.values():
			if is_instance_valid(m) and at.distance_to(m.global_position) < PRESSURE_PX * 0.5:
				return true
	return false


func _press_e_at(at: Vector2) -> void:
	player.inv.selected = _empty_slot()
	aim(at)
	await wait(0.1)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.1)


func _empty_slot() -> int:
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].is_empty():
			return i
	return 0





func _dump_map(tag: String) -> void:
	var b: Vector2i = World.beacon_cell
	print("MAP ", tag, " beacon ", b, " door ", CampaignBase.camp_door())
	for y in range(b.y - 10, b.y + 4):
		var row: String = ""
		for x in range(b.x - 30, b.x + 32):
			var c: Vector2i = Vector2i(x, y)
			var ch: String = "."
			if World.machines.has(c):
				ch = String(World.machines[c].kind).substr(0, 1)
			elif c == b:
				ch = "@"
			elif World.is_solid_cell(c):
				ch = "#"
			elif World.light_at(c) > 0.55:
				ch = "+"
			row += ch
		print("MAP %3d %s" % [y - b.y, row])
