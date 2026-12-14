extends ScenarioBase
## Пар и «пш-ш» у лавы (#1031; #967, п. 4; docs/adr/0001-core-loop.md, § 4.11): лава стала
## твёрдой клеткой — мир отвечает паром и шипением.
##  * вода на лаву: лава застывает камнем, над клеткой пар, клетка шипит — звук запущен;
##  * блок в лаву — тоже;
##  * у клиента клетка меняется тем же путём (World.net_apply_tiles) — пар поднимается и у него;
##  * далеко от камеры лава твердеет молча и не занимает место в пачке; серверу без окна
##    шипеть некому;
##  * лава утекла, стала водой или её выкопали — тишина; блок в воздух и камень на землю — тоже;
##  * десять клеток застыли разом — вслух шипят три, остальные твердеют молча; чуть позже —
##    снова слышно;
##  * пар всплывает и тает, клубов не больше предела;
##  * загрузка мира с застывшей лавой не шипит.

## Столько ванночек на полке: клетка лавы, вокруг камень, над ней воздух — лава не течёт.
const TUBS: int = 20
## Пауза, за которую пачка шипения точно начинается заново, с.
const CALM: float = 0.4

var _row: int = 0
var _x0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var fx: WorldFX = UI.world_fx
	ok("слой эффектов мира есть", fx != null)
	if fx == null:
		finish()
		return
	# Зал в глубине, замурованный в камень: своя лава и вода мира в него не затекут. Пол —
	# полка с ванночками, над ней четыре ряда воздуха.
	_x0 = World.W / 2 + 60
	_row = World.surface[_x0] + 30
	var x1: int = _x0 + TUBS * 2
	# Своя лава мира рядом, потревоженная стройкой, потекла бы и зашипела не по сценарию.
	var wild: int = _lava_cells(_x0 - 10, _row - 12, x1 + 9, _row + 9) + _lava_cells(_far(6).x - 4, _row - 4, _far(0).x + 4, _row + 4)
	ok("у зала и у дальних клеток своей лавы мира нет", wild == 0, "клеток лавы %d" % wild)
	for x in range(_x0 - 6, x1 + 5):
		for y in range(_row - 8, _row + 5):
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(_x0 - 2, x1 + 1):
		for y in range(_row - 4, _row):
			World.set_tile(x, y, IDs.T.AIR)
	# Герой — посередине полки, на камне между ванночками: вся полка рядом с камерой.
	stand_at_cell(Vector2i(_x0 + TUBS - 1, _row - 1))
	player.camera.reset_smoothing()
	await wait(CALM)
	ok("герой у полки: её края слышно, а клетку в ста двадцати клетках — нет",
			Sfx.in_earshot(World.cell_to_world(_tub(0))) and Sfx.in_earshot(World.cell_to_world(_tub(TUBS - 1)))
			and not Sfx.in_earshot(World.cell_to_world(_far(0))))
	await _water(fx)
	await wait(CALM)
	_block(fx)
	_client(fx)
	await wait(CALM)
	_distant(fx)
	await wait(CALM)
	_server(fx)
	_quiet(fx)
	await _burst(fx)
	await _rises(fx)
	await _load()
	clear_input()
	finish()


## Клетка ванночки номер n.
func _tub(n: int) -> Vector2i:
	return Vector2i(_x0 + n * 2, _row)


func _lava(n: int) -> Vector2i:
	var c: Vector2i = _tub(n)
	World.set_tile(c.x, c.y, IDs.T.LAVA)
	return c


## Клетка далеко от камеры: сто двадцать клеток в сторону лагеря, на той же глубине.
func _far(n: int) -> Vector2i:
	return Vector2i(_x0 - 120 - n * 2, _row)


## Сколько клеток лавы в прямоугольнике мира (границы включены).
func _lava_cells(x0: int, y0: int, x1: int, y1: int) -> int:
	var n: int = 0
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			if World.get_tile(x, y) == IDs.T.LAVA:
				n += 1
	return n


# ------------------------------------------------------------------ ВОДА НА ЛАВУ

func _water(fx: WorldFX) -> void:
	var c: Vector2i = _lava(0)
	# Колодец над ванночкой: вода стоит над лавой, а не растекается по полке.
	World.set_tile(c.x - 1, c.y - 1, IDs.T.STONE)
	World.set_tile(c.x + 1, c.y - 1, IDs.T.STONE)
	# Повтор звука раньше Sfx.GAP_MS не звучит — промежуток считается по настоящим часам.
	var t0: int = Time.get_ticks_msec()
	await wait_until(func() -> bool: return Time.get_ticks_msec() - t0 > 150, 5.0)
	var hisses: int = World.lava_hisses
	var heard: int = World.lava_hiss_heard
	var sounds: int = World.lava_hiss_sounds
	var steams: int = fx.stat_lava_steams
	var puffs: int = fx.steams.size()
	World.set_tile(c.x, c.y - 1, IDs.T.WATER)
	var cooled: bool = await wait_until(func() -> bool: return World.get_tile(c.x, c.y) == IDs.T.STONE, 4.0)
	ok("вода на лаву: лава застыла камнем — клетка зашипела, над ней поднялся пар", cooled
			and World.lava_hisses == hisses + 1 and World.lava_hiss_heard == heard + 1 and fx.stat_lava_steams == steams + 1
			and fx.steams.size() >= puffs + WorldFX.LAVA_STEAM_PUFFS,
			"шипений %d → %d, пар %d → %d, клубов %d → %d" % [hisses, World.lava_hisses, steams, fx.stat_lava_steams, puffs,
			fx.steams.size()])
	ok("«пш-ш» в самом деле запущен: у лавы свой звук", World.lava_hiss_sounds == sounds + 1
			and Sfx.sounds.has("lava_hiss"), "звуков %d → %d" % [sounds, World.lava_hiss_sounds])
	World.set_tile(c.x, c.y - 1, IDs.T.AIR)


# ------------------------------------------------------------------ БЛОК В ЛАВУ

func _block(fx: WorldFX) -> void:
	var c: Vector2i = _lava(1)
	var hisses: int = World.lava_hisses
	var steams: int = fx.stat_lava_steams
	World.set_tile(c.x, c.y, IDs.T.STONE)
	ok("блок в лаву — тоже пар и шипение", World.lava_hisses == hisses + 1 and fx.stat_lava_steams == steams + 1)


## У клиента клетку меняет батч хоста — тем же set_tile: пар виден и ему, новых сообщений нет.
func _client(fx: WorldFX) -> void:
	var c: Vector2i = _lava(2)
	var hisses: int = World.lava_hisses
	var steams: int = fx.stat_lava_steams
	World.net_apply_tiles(PackedInt32Array([c.y * World.W + c.x]), PackedByteArray([IDs.T.STONE]))
	ok("клетка из батча хоста (путь клиента): лава стала камнем — пар поднялся", World.get_tile(c.x, c.y) == IDs.T.STONE
			and World.lava_hisses == hisses + 1 and fx.stat_lava_steams == steams + 1)


# ------------------------------------------------------------------ ДАЛЕКО И БЕЗ ОКНА

## Дальнее море застыло — у камеры тихо, а блок под лапами шипит: дальние клетки в пачку
## не идут.
func _distant(fx: WorldFX) -> void:
	var hisses: int = World.lava_hisses
	var heard: int = World.lava_hiss_heard
	var steams: int = fx.stat_lava_steams
	var n: int = World.LAVA_HISS_BURST + 2
	for k in n:
		var c: Vector2i = _far(k)
		World.set_tile(c.x, c.y, IDs.T.LAVA)
		World.set_tile(c.x, c.y, IDs.T.STONE)
	var far_quiet: bool = World.lava_hisses == hisses + n and World.lava_hiss_heard == heard and fx.stat_lava_steams == steams
	var near: Vector2i = _lava(3)
	World.set_tile(near.x, near.y, IDs.T.STONE)
	ok("далеко от камеры лава твердеет молча, а блок под лапами в тот же миг шипит", far_quiet
			and World.lava_hiss_heard == heard + 1 and fx.stat_lava_steams == steams + 1,
			"застыло %d, слышно %d, пар %d → %d" % [World.lava_hisses - hisses, World.lava_hiss_heard - heard, steams,
			fx.stat_lava_steams])


## Серверу без окна шипеть некому.
func _server(fx: WorldFX) -> void:
	var c: Vector2i = _lava(4)
	var hisses: int = World.lava_hisses
	var heard: int = World.lava_hiss_heard
	var steams: int = fx.stat_lava_steams
	var was: bool = Net.no_view
	Net.no_view = true
	World.set_tile(c.x, c.y, IDs.T.STONE)
	Net.no_view = was
	ok("сервер без окна: клетка застыла, пара и звука нет", World.lava_hisses == hisses + 1
			and World.lava_hiss_heard == heard and fx.stat_lava_steams == steams)


# ------------------------------------------------------------------ КОГДА ТИХО

func _quiet(fx: WorldFX) -> void:
	var hisses: int = World.lava_hisses
	var steams: int = fx.stat_lava_steams
	var gone: Vector2i = _lava(5)
	World.set_tile(gone.x, gone.y, IDs.T.AIR)          # лаву выкопали или она утекла
	var wet: Vector2i = _lava(6)
	World.set_tile(wet.x, wet.y, IDs.T.WATER)          # клетку залила вода
	var plain: Vector2i = _tub(7)
	World.set_tile(plain.x, plain.y, IDs.T.DIRT)       # камень сменили землёй
	World.set_tile(plain.x, plain.y - 1, IDs.T.STONE)  # блок в воздух
	World.set_tile(plain.x, plain.y - 1, IDs.T.AIR)
	ok("лава утекла или стала водой, блок в воздух, камень на землю — тишина", World.lava_hisses == hisses
			and fx.stat_lava_steams == steams, "шипений %d → %d" % [hisses, World.lava_hisses])
	World.set_tile(wet.x, wet.y, IDs.T.STONE)
	World.set_tile(gone.x, gone.y, IDs.T.STONE)


# ------------------------------------------------------------------ МОРЕ ЗАСТЫЛО РАЗОМ

func _burst(fx: WorldFX) -> void:
	await wait(CALM)
	var cells: Array = []
	for n in range(8, 18):
		cells.append(_lava(n))
	var hisses: int = World.lava_hisses
	var heard: int = World.lava_hiss_heard
	var steams: int = fx.stat_lava_steams
	for c in cells:
		World.set_tile((c as Vector2i).x, (c as Vector2i).y, IDs.T.STONE)
	ok("десять клеток застыли разом — вслух шипят три, остальные твердеют молча", World.lava_hisses == hisses + 10
			and World.lava_hiss_heard == heard + World.LAVA_HISS_BURST and fx.stat_lava_steams == steams + World.LAVA_HISS_BURST
			and World.LAVA_HISS_BURST == 3, "застыло %d, слышно %d" % [World.lava_hisses - hisses, World.lava_hiss_heard - heard])
	await wait(CALM)
	heard = World.lava_hiss_heard
	var late: Vector2i = _lava(18)
	World.set_tile(late.x, late.y, IDs.T.STONE)
	ok("чуть позже — снова слышно", World.lava_hiss_heard == heard + 1)


# ------------------------------------------------------------------ ПАР ВСПЛЫВАЕТ И ТАЕТ

func _rises(fx: WorldFX) -> void:
	await wait(WorldFX.STEAM_LIFE + 0.8)
	ok("пар рассеялся", fx.steams.is_empty(), "клубов %d" % fx.steams.size())
	var c: Vector2i = _lava(19)
	World.set_tile(c.x, c.y, IDs.T.STONE)
	var top: float = World.cell_to_world(c).y - float(World.TILE) * 0.5
	var born: int = fx.steams.size()
	var from: float = _highest(fx)
	await wait(0.5)
	var up: float = _highest(fx)
	ok("клубы пара рождаются над клеткой и всплывают", born == WorldFX.LAVA_STEAM_PUFFS and from <= top + 2.0
			and from >= top - 6.0 and up < from - 6.0, "клубов %d, верх %.1f → %.1f, грань клетки %.1f" % [born, from, up, top])
	await wait(WorldFX.STEAM_LIFE + 0.5)
	ok("пар тает, клубов не было больше предела", fx.steams.is_empty() and fx.peak_steams <= WorldFX.MAX_STEAM,
			"пик %d из %d" % [fx.peak_steams, WorldFX.MAX_STEAM])


## Самый высокий клуб пара (мировой y; INF — пара нет).
func _highest(fx: WorldFX) -> float:
	var y: float = INF
	for p in fx.steams:
		y = minf(y, (p["pos"] as Vector2).y)
	return y


# ------------------------------------------------------------------ ЗАГРУЗКА

func _load() -> void:
	var hisses: int = World.lava_hisses
	var c: Vector2i = _tub(1)
	var data: Dictionary = Save.decode(Save.encode(Save.gather()))
	var applied: bool = Save.apply(data)
	await wait(0.3)
	ok("загрузка мира с застывшей лавой не шипит", applied and World.lava_hisses == hisses
			and World.get_tile(c.x, c.y) == IDs.T.STONE, "шипений %d → %d" % [hisses, World.lava_hisses])
