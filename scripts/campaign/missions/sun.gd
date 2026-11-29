extends Mission
## Глава 5 «Солнце» (ADR-005 § 9, #179).
##
## Утро. Коллектор даёт белый луч, призма делит его, накопитель копит синий.
## Белый в маяке открывает кристаллы в стене ствола. Ночь — пока держит запас
## синего, три волны (ADR-005 § 9.1): копатель идёт к маяку — синий мороз его
## держит; рой справа — жукам свет не страшен, их бьют рукой (один удар — жук);
## эхо слева идёт к герою — бить или встать в свет.
## Провал — маяк получил урон (мороз не удержал), постройка разрушена или герой погиб.
## Раньше ночь была один копатель, который ничего не требовал (замер campaign_nights).


const CRYSTALS: int = 3
const REVEAL: int = 5
var _crystals0: int = 0
var _night_on: bool = false
var _night_t: float = 0.0
var _dug_ok: bool = false
var _hp0: Dictionary = {}
## Копатель ночи. Сценарий читает путь и урон, не телепортируя его.
var burrower: Phantom = null
## Клеток, которые копатель прошёл от выхода до удара (или до конца ночи).
var path_cells: int = 0
var _path_from: Vector2i = Vector2i(-9999, -9999)
## Секунды от выхода до первого урона маяку (его держит мороз). −1 — удара не было.
## Жуки роя кусают и другие постройки — это ловит fail_reason, не урок мороза.
var strike_at: float = -1.0
## Волны после первого копателя: секунда ночи и кто откуда. «left» — ход у двери,
## «sky» — тёмное небо над лагерем: жук оттуда сразу видит героя (до 420 px).
const WAVES: Array = [
	{"at": 3.0, "say": "Сверху рой! Жуков свет не пугает — бей их рукой.",
		"spawn": [["swarm", "sky", 5]]},
	{"at": 7.0, "say": "Слева эхо! Бей рукой или встань в свет.",
		"spawn": [["echo", "left", 3]]},
]
## Волны этой ночи. Сценарий читает.
var waves: NightWaves = null


func _init() -> void:
	id = "sun"
	chapter = 5
	## Третья звезда — быстрее этого (ребёнок; бот-ребёнок проходит в 3–10 раз быстрее).
	par_sec = 240.0
	title = "Солнце"
	brief = "Утро. Коллектор ловит белый свет. В стене ствола спрятаны кристаллы — их покажет маяк."
	teaches = "коллектор, призма, накопитель; белый показывает руду, синий морозит"
	learned = PackedStringArray(["MIXER", "PHAROS", "COLLECTOR", "ACCUMULATOR"])
	director = false
	start_time = 0.30
	hold_time = 0.30


func kit() -> Array:
	return [[IDs.I.COLLECTOR, 1], [IDs.I.PRISM, 1], [IDs.I.ACCUMULATOR, 1], [IDs.I.MIRROR, 2]]


func build() -> void:
	CampaignBase.build(CampaignBase.Tier.STATION)
	LightLate.clear_lane()
	LightLate.dig_shaft()
	var pharos: Pharos = CampaignBase.put("Pharos", LightLate.at(LightLate.PHAROS)) as Pharos
	if pharos == null:
		push_error("sun: маяк не встал")
	_snapshot_hp()


func stages() -> Array:
	return [
		{"title": "Коллектор",
			"hint": "Коллектор ставят там, где над ним нет крыши",
			"say": ["Утро. Коллектор ловит солнце и бьёт белым.",
					"Поставь его на открытом месте."],
			"goals": [["Поставь коллектор под небом", func() -> Vector2i: return flag(_white_out()),
				IDs.I.COLLECTOR, func() -> Vector2: return LightLate.world_at(LightLate.COLLECTOR)]]},
		{"title": "Ствол",
			"hint": "Белый в маяке показывает руду в стене",
			"say": ["Белый есть. Направь его в маяк — в стене ствола проступят кристаллы.",
					"Зеркало над маяком смотрит вниз."],
			"goals": [["Направь белый к стволу шахты", func() -> Vector2i: return Vector2i(_revealed(), REVEAL),
				IDs.I.PHAROS, func() -> Vector2: return World.cell_to_world(LightLate.nearest_crystal())]]},
		{"title": "Кристаллы",
			"hint": "Кристалл в стене ствола копается, как уголь",
			"say": ["Руда видна. Три кристалла хватит на ночь."],
			"enter": _note_crystals,
			"goals": [["Накопай 3 кристалла", func() -> Vector2i:
				return Vector2i(_crystal_gain(), CRYSTALS),
				IDs.I.CRYSTAL, func() -> Vector2: return World.cell_to_world(LightLate.nearest_crystal())]]},
		{"title": "Запас",
			"hint": "Кристалл в горелку, синий — в накопитель",
			"say": ["Кристалл в горелке даёт синий. Его и копим на ночь.",
					"Горелка смотрит в накопитель."],
			"enter": _place_optics,
			# Сначала действие (кристалл в горелку), потом результат (запас синего): карточка
			# говорит, что делать, а не только к чему прийти (плейтест ботом, § 13).
			"goals": [
				["Положи кристалл в горелку", func() -> Vector2i: return flag(_blue_burning() or _stored_blue() > 0),
					IDs.I.CRYSTAL, func() -> Vector2: return LightLate.world_at(LightLate.BURNER),
					"Кристалл в руке и E у горелки — синий луч"],
				["Накопи синий на ночь", func() -> Vector2i: return Vector2i(_stored_blue(), int(LightLate.STORE_NEED)),
					IDs.I.ACCUMULATOR, func() -> Vector2: return LightLate.world_at(LightLate.ACCUM),
					"Синий льётся в накопитель — подожди, пока шкала заполнится"]]},
		{"title": "Ночь",
			"hint": "Накопитель сам отдаст синий, когда солнце сядет",
			"say": ["Ночь. Копатель идёт к маяку — синий мороз его держит.",
					"Следом рой справа и эхо слева. Жуков свет не пугает — бей их."],
			"enter": _begin_night,
			"goals": [["Переживи ночь", func() -> Vector2i: return flag(_night_done()),
				IDs.I.PHAROS, func() -> Vector2: return _night_mark()]]},
	]


## Запас синего в главе растёт быстрее, чем в свободной игре: этап учит копить,
## а не ждать. При 1 ед/с шкала 0 → 30 шла 30 с, и делать было нечего (бот-ребёнок,
## ADR-005 § 12.1: простой ≤ 12 с днём). Множитель — только пока синий входит.
const STORE_BOOST: float = 2.5
var _stored_prev: float = 0.0


func on_tick(delta: float) -> void:
	if stage == 3 and result == Result.RUNNING:
		_boost_store()
	if not _night_on or result != Result.RUNNING:
		return
	_night_t += delta
	_steer_burrower()
	if waves != null:
		waves.tick(_night_t, Game.player)
	_note_path()
	if _night_t >= _guard_sec():
		Game.time_of_day = Balance.NIGHT_END - 0.002
		_night_on = false


## Маяк — то, что держит мороз: урон по нему — провал урока. Остальные постройки
## может задеть копатель справа — провал, только если он её разрушил: у ребёнка
## есть несколько секунд добежать и отбить.
func fail_reason() -> String:
	if stage < 4:
		return ""
	var ph: Vector2i = LightLate.at(LightLate.PHAROS)
	for c in _hp0:
		var m = World.machines.get(c)
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
			return "Постройка разрушена."
		if c == ph and float(m.hp) < float(_hp0[c]) - 0.5:
			return "Постройка получила урон."
	var p = Game.player
	if p != null and is_instance_valid(p) and bool(p.get("dead")):
		return "Ночь победила. Жуков бей рукой, от эха прячься в свет."
	return ""


func outro() -> String:
	return "Рассвет. Синий мороз не пустил копателя к маяку, а рой ты отбил сам.\n" \
			+ "МУРЛЫКА: «Свет можно копить. Завтра соберём все цвета.»"


func _white_out() -> bool:
	var c: Collector = _collector()
	if c == null or not c.emitting():
		return false
	if World.beams == null:
		return false
	var step: Vector2i = Beams.DIR[c.dir & 7]
	return World.beams.color_at(c.cell + step) == Beams.W


func _collector() -> Collector:
	for m in World.machines.values():
		if m is Collector and is_instance_valid(m):
			return m
	return null


func _pharos() -> Pharos:
	return World.machines.get(LightLate.at(LightLate.PHAROS)) as Pharos


## Клеток кристалла в стене, которые белый уже открыл.
func _revealed() -> int:
	var n: int = 0
	for row in LightLate.CRYSTAL_ROWS:
		var c: Vector2i = LightLate.crystal_cell(int(row))
		if World.get_tile_v(c) == IDs.T.CRYSTAL_ORE and World.is_explored(c):
			n += 1
	return n


func _note_crystals() -> void:
	_crystals0 = heroes_have(IDs.I.CRYSTAL)


func _crystal_gain() -> int:
	var n: int = heroes_have(IDs.I.CRYSTAL) - _crystals0
	if n >= CRYSTALS:
		_dug_ok = true
	return CRYSTALS if _dug_ok else maxi(0, n)


## Призма, накопитель и горелка — на площадке. Игрок кладёт кристалл сам.
func _place_optics() -> void:
	# Призма на линии белого: игрок видит, как белый делится. Синий в запас
	# даёт горелка — кристалл кладёт игрок, носик смотрит в накопитель.
	var prism: Prism = CampaignBase.put("Prism", LightLate.at(LightLate.PRISM), {"dir": 0}) as Prism
	if prism != null:
		prism.dir = 0
	var acc: Accumulator = CampaignBase.put("Accumulator", LightLate.at(LightLate.ACCUM), {"dir": 2}) as Accumulator
	if acc != null:
		acc.dir = 2
	var burner: Burner = CampaignBase.put("Burner", LightLate.at(LightLate.BURNER), {"dir": 2}) as Burner
	if burner != null:
		burner.dir = 2
		burner.permanent = false
	_snapshot_hp()


## Горелка запаса горит синим.
func _blue_burning() -> bool:
	var b: Burner = World.machines.get(LightLate.at(LightLate.BURNER)) as Burner
	return b != null and b.burning() and b.color == Beams.B


func _boost_store() -> void:
	var acc: Accumulator = World.machines.get(LightLate.at(LightLate.ACCUM)) as Accumulator
	if acc == null or acc.color != Beams.B or acc.mode != Accumulator.MODE_STORE:
		_stored_prev = acc.stored if acc != null else 0.0
		return
	var gained: float = acc.stored - _stored_prev
	if gained > 0.0 and gained < 1.0:
		acc.stored = minf(acc.stored + gained * (STORE_BOOST - 1.0), Balance.ACCUMULATOR_CAP)
	_stored_prev = acc.stored


func _stored_blue() -> int:
	var acc: Accumulator = World.machines.get(LightLate.at(LightLate.ACCUM)) as Accumulator
	if acc == null or acc.color != Beams.B:
		return 0
	return int(floor(acc.stored))


func _begin_night() -> void:
	hold_time = -1.0
	Game.time_of_day = Balance.NIGHT_START
	_night_on = true
	_night_t = 0.0
	_arm_blue()
	_snapshot_hp()
	# Лампы лагеря и белый луч светят до самой ямы: на части сидов тёмной
	# клетки на полу нет, и копатель не выходит (#218, сид 12345).
	# Гасим лампы на ходе и кладём пол. Выход — вне мороза и в темноте.
	_carve_lane()
	var spot: Vector2i = _burrower_spot()
	var made: Array = Threat.spawn_phantom("burrower", World.cell_to_world(spot), {})
	if made.is_empty():
		return
	burrower = made[0]
	announce("НОЧЬ", "Копатель идёт к маяку — синий мороз его держит.", burrower.global_position)
	_path_from = World.world_to_cell(burrower.global_position)
	_steer_burrower()
	waves = NightWaves.new(WAVES, _wave_spot, say)
	waves.announce_fn = announce


## Клетка выхода волны: «left» — ход у двери, «sky» — небо над маяком.
func _wave_spot(side: String, _kind: String) -> Vector2i:
	return _burrower_spot() if side == "left" else _sky_spot()


## Тёмное небо над маяком: рой оттуда пикирует на героя и горелку.
func _sky_spot() -> Vector2i:
	var ph: Vector2i = LightLate.at(LightLate.PHAROS)
	for dy in range(8, 12):
		for dx in [4, 6, 2, 8, 0]:
			var c: Vector2i = ph + Vector2i(int(dx), -dy)
			if World.in_bounds(c.x, c.y) and not World.is_solid_cell(c) and not World.machines.has(c):
				return c
	return ph + Vector2i(4, -9)


## Маркер карточки: живой жук роя, иначе маяк.
func _night_mark() -> Vector2:
	var bug: Phantom = waves.first_alive("swarm") if waves != null else null
	if bug != null:
		return bug.global_position
	return LightLate.world_at(LightLate.PHAROS)


## Сколько ночи держит запас. Без запаса — полная ночь: копатель успевает ударить.
func _guard_sec() -> float:
	var acc: Accumulator = World.machines.get(LightLate.at(LightLate.ACCUM)) as Accumulator
	if acc == null or acc.color != Beams.B or acc.stored < 1.0:
		return LightLate.NIGHT_SEC
	return minf(LightLate.NIGHT_SEC, acc.stored)


## Накопитель отдаёт, даже если вход ещё жив: ночью коллектор молчит,
## но рубильник не даёт синему застрять на грани.
func _arm_blue() -> void:
	var acc: Accumulator = World.machines.get(LightLate.at(LightLate.ACCUM)) as Accumulator
	if acc == null:
		return
	acc.set_mode(Accumulator.MODE_EMIT)


func _night_done() -> bool:
	# Ночь не длиннее запаса синего: иначе копатель бьёт маяк в ту же секунду,
	# как луч гаснет, и защита не побеждает. Запас главы — 30 с, ночь — 28.
	return _night_t >= _guard_sec() and not Game.is_night()


## Лампы на ходе (cx−11, cx−3 и всё, что ещё светит левее двери) гасим.
## Иначе на части сидов (12345) свет чужой лампы или луча держит выход
## выше порога бегства, и копатель не сдвигается.
func _dim_camp() -> void:
	var b: Vector2i = World.beacon_cell
	var door: Vector2i = CampaignBase.camp_door()
	for x in range(door.x - 14, door.x + 1):
		var c: Vector2i = Vector2i(x, b.y)
		if World.get_tile_v(c) == IDs.T.LIGHT_CRYSTAL:
			World.set_tile(c.x, c.y, IDs.T.AIR)
	# Горелка станции (cx−1) с углём бьёт красным на 24 клетки — сквозь ход.
	var burner: Burner = World.machines.get(Vector2i(b.x - 1, b.y)) as Burner
	if burner != null:
		burner.enabled = false
		burner.burn_left = 0.0
		burner.color = 0
		if World.beams != null:
			World.beams.note_machines()
			World.beams.mark_dirty()
			World.beams.rebuild()
			World._apply_beam_lights()


## Ход на ряду маяка: воздух над сталью, от тёмной клетки до башни.
## Сталь копатель не роет. Яма ствола на этом ряду закрыта полом:
## на сиде 12345 выход падал в ствол и до постройки не доходил.
## Ход длиннее окна поиска: лампа у входа пещеры светит на клетки
## у двери, тёмная лежит западнее.
func _carve_lane() -> void:
	_dim_camp()
	var ph: Vector2i = LightLate.at(LightLate.PHAROS)
	var door: Vector2i = CampaignBase.camp_door()
	var x0: int = door.x - 14
	for x in range(x0, ph.x):
		var c: Vector2i = Vector2i(x, ph.y)
		if not World.machines.has(c) and World.get_tile_v(c) != IDs.T.AIR:
			World.set_tile(c.x, c.y, IDs.T.AIR)
		var floor: Vector2i = Vector2i(x, ph.y + 1)
		if not World.machines.has(floor):
			World.set_tile(floor.x, floor.y, IDs.T.STEEL)


## Выход вне мороза (Чебышёв до маяка ≥ 6) и в темноте (свет ≤ порога).
## Ближе стан обнуляет скорость — копатель не сдвигается (сид 12345).
## Светлой клетки не берём: гасим лампы на ходе и ищем дальше по ходу.
func _burrower_spot() -> Vector2i:
	var door: Vector2i = CampaignBase.camp_door()
	var flee: float = float(Balance.PHANTOMS["burrower"]["light_flee"])
	var ph: Vector2i = LightLate.at(LightLate.PHAROS)
	var best: Vector2i = Vector2i(-1, -1)
	var bd: int = 1 << 30
	var y: int = ph.y
	for x in range(door.x - 12, ph.x - 5):
		var c: Vector2i = Vector2i(x, y)
		if not _walkable(c) or World.light_at(c) > flee:
			continue
		if maxi(absi(c.x - ph.x), absi(c.y - ph.y)) < 6:
			continue
		var d: int = absi(c.x - ph.x) + absi(c.y - ph.y)
		if d < bd:
			bd = d
			best = c
	if best.x >= 0:
		return best
	# Темноты на окне нет — гасим оставшийся свет хода и ищем ещё раз.
	_dim_lane_lights(door, ph)
	for x in range(door.x - 12, ph.x - 5):
		var c2: Vector2i = Vector2i(x, y)
		if not _walkable(c2) or World.light_at(c2) > flee:
			continue
		return c2
	return Vector2i(ph.x - 6, ph.y)


## Лампы и кристаллы на самом ходе: их свет держит выход выше порога.
func _dim_lane_lights(door: Vector2i, ph: Vector2i) -> void:
	for x in range(door.x - 14, ph.x):
		for dy in [-1, 0, 1]:
			var c: Vector2i = Vector2i(x, ph.y + dy)
			if World.get_tile_v(c) == IDs.T.LIGHT_CRYSTAL:
				World.set_tile(c.x, c.y, IDs.T.AIR)


func _walkable(c: Vector2i) -> bool:
	if not World.in_bounds(c.x, c.y) or World.machines.has(c):
		return false
	if World.is_solid_cell(c):
		return false
	return World.is_solid_cell(c + Vector2i(0, 1))


## Цель осады — маяк. Пока он стоит, копатель идёт к нему сквозь свет луча.
func _steer_burrower() -> void:
	if burrower == null or not is_instance_valid(burrower) or not burrower.alive:
		return
	var pharos: Pharos = _pharos()
	if pharos == null or not is_instance_valid(pharos):
		return
	if burrower.siege_target == pharos:
		return
	burrower.siege(pharos)


func _note_path() -> void:
	if burrower == null or not is_instance_valid(burrower):
		return
	var here: Vector2i = World.world_to_cell(burrower.global_position)
	if _path_from.x < -1000:
		_path_from = here
		return
	path_cells = maxi(path_cells, absi(here.x - _path_from.x) + absi(here.y - _path_from.y))
	if strike_at < 0.0 and _pharos_hurt():
		strike_at = _night_t


func _pharos_hurt() -> bool:
	var c: Vector2i = LightLate.at(LightLate.PHAROS)
	if not _hp0.has(c):
		return false
	var m = World.machines.get(c)
	if m == null or not is_instance_valid(m):
		return true
	return float(m.hp) < float(_hp0[c]) - 0.5


func _building_hurt() -> bool:
	for c in _hp0:
		var m = World.machines.get(c)
		if m == null or not is_instance_valid(m):
			return true
		if float(m.hp) < float(_hp0[c]) - 0.5:
			return true
	return false


func _snapshot_hp() -> void:
	_hp0.clear()
	for c in World.machines:
		var m = World.machines[c]
		if is_instance_valid(m) and not m.is_queued_for_deletion():
			_hp0[c] = float(m.hp)
