extends ScenarioBase
## Свой пруд ожил (docs/workers.md § 4, «Свой пруд», #1413): рыбок в нём видно.
##  * пустой пруд — рыбок нет; выпустил двух мальков — две рыбки, и плавают они в воде пруда;
##  * лапками рыбку пруда не поймать: E рядом не ловит, подсказки нет, запас прежний;
##  * пруд подрос — рыбок больше, но не больше пяти; удочка выловила — меньше;
##  * воду вычерпали — рыбок нет; живность диких озёр не меняется;
##  * запас пруда без записи у того, кто считает мир, — с удочки (так видит пруд клиент).

## Пруд A — яма 6 × 2 (12 клеток воды, рыбе место на шесть), пруд B — яма 4 × 2 с удочкой.
const A_DX: int = 2
const A_W: int = 6
const B_DX: int = 11
const B_W: int = 4
const ROD_DX: int = 16

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _wl: WaterLife = null


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_base = stand_in_corridor(8)
	_row = _base - 1
	_bx = World.beacon_cell.x
	Game.waters_key = ""
	await wait(0.3)
	_wl = World.water_life
	ok("живность у мира есть", _wl != null and is_instance_valid(_wl))
	if _wl == null or not is_instance_valid(_wl):
		finish()
		return
	var wild0: int = _wild()
	_pit(A_DX, A_W)
	_pit(B_DX, B_W)
	await _grow()
	await _paws()
	await _rod_pond()
	await _drain()
	ok("живность диких озёр та же: рыбки и рачки на месте", _wild() == wild0, "%d → %d" % [wild0, _wild()])
	_cleanup()
	finish()


## Яма w × 2 в полу коридора, полная воды, по бокам — камень.
func _pit(dx: int, w: int) -> void:
	for x in range(_bx + dx, _bx + dx + w):
		for y in [_base, _base + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
		World.set_tile(x, _base + 2, IDs.T.STONE)
	for y in [_base, _base + 1]:
		World.set_tile(_bx + dx - 1, y, IDs.T.STONE)
		World.set_tile(_bx + dx + w, y, IDs.T.STONE)


func _cell(dx: int) -> Vector2i:
	return Vector2i(_bx + dx, _base + 1)


## Сверка рыбок прудов с запасом идёт раз в секунду.
func _sync() -> void:
	await wait(WaterLife.POND_SYNC + 0.3)


## Сколько видно живности диких озёр и лужи двора.
func _wild() -> int:
	var n: int = 0
	for c in _wl.critters:
		if not c.has("pond"):
			n += 1
	return n


## Рыбки прудов: сколько их в пруду с левым краем dx шириной w (в его воде).
func _in_pit(dx: int, w: int) -> int:
	var n: int = 0
	for c in _wl.critters:
		if not c.has("pond") or float(c["gone"]) > 0.0:
			continue
		var at: Vector2i = World.world_to_cell(c["pos"])
		if at.x >= _bx + dx and at.x < _bx + dx + w and (at.y == _base or at.y == _base + 1) \
				and World.get_tile_v(at) == IDs.T.WATER:
			n += 1
	return n


func _grow() -> void:
	var body: Dictionary = Fishery.body_at(_cell(A_DX + 1))
	await _sync()
	ok("пустой пруд — рыбок не видно", _wl.pond_fish() == 0 and int(body.get("cap", 0)) == 6, str(body))
	# Пустой пруд записи не стоит: раз в две секунды Fishery.tick её убирает, а малька выпускают
	# в пруд, узнанный заново (ведро, WorkRod). Прежнюю запись держать нельзя: на CI такт пришёлся
	# на ожидание выше, и мальки ушли в запись, которой в Game.waters уже не было.
	Fishery.tick(0.01)
	body = Fishery.body_at(_cell(A_DX + 1))
	Fishery.add(body, 2)
	await _sync()
	ok("выпустил двух мальков — две рыбки, обе в воде пруда", _wl.pond_fish() == 2 and _in_pit(A_DX, A_W) == 2,
			"видно %d, в пруду %d" % [_wl.pond_fish(), _in_pit(A_DX, A_W)])
	await wait(1.5)
	ok("рыбки плавают и из пруда не уходят", _in_pit(A_DX, A_W) == 2 and _wl.pond_fish() == 2)
	body["fish"] = 6.0   # подрос (сам запас растёт и между проверками — ставим ровно)
	await _sync()
	ok("пруд подрос до шести рыб — видно пять, не больше", Fishery.count(body) == 6 and _wl.pond_fish() == WaterLife.POND_SHOWN
			and _in_pit(A_DX, A_W) == WaterLife.POND_SHOWN, "в запасе %d, видно %d" % [Fishery.count(body), _wl.pond_fish()])
	for _k in 3:
		Fishery.take(body)
	await _sync()
	ok("удочка выловила трёх — рыбок три", Fishery.count(body) == 3 and _wl.pond_fish() == 3, "видно %d" % _wl.pond_fish())


## Лапками рыбку пруда не ловят: свой пруд ловит удочка.
func _paws() -> void:
	var body: Dictionary = Fishery.body_at(_cell(A_DX + 1))
	var fish: Dictionary = {}
	for c in _wl.critters:
		if c.has("pond") and float(c["gone"]) <= 0.0:
			fish = c
			break
	if fish.is_empty():
		ok("рыбка пруда есть", false)
		return
	var near: int = _wl.near(fish["pos"], 40.0)
	ok("рыбка пруда — не цель E", near < 0 or not (_wl.critters[near] as Dictionary).has("pond"), "near %d" % near)
	player.global_position = Vector2(fish["pos"]) + Vector2(0.0, -2.0)
	player.vel = Vector2.ZERO
	select_empty_slot()
	await wait(0.1)
	var hint: String = String(UI.hud.hint_text)
	var count0: int = Fishery.count(body)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.3)
	ok("E рядом с рыбкой пруда — не ловит: подсказки нет, запас прежний", not hint.contains("поймать")
			and Fishery.count(body) == count0 and not note_has("Рыбка поймана"), "«%s», запас %d → %d" % [hint, count0, Fishery.count(body)])
	player.global_position = World.cell_to_world(Vector2i(_bx + 9, _row))
	player.vel = Vector2.ZERO


## Пруд без записи у того, кто считает мир, — с удочки: её запас (WorkRod.fish_n) приходит
## клиенту по сети, и рыбок у пруда с удочкой видно и у него.
func _rod_pond() -> void:
	var rod: WorkRod = put_machine("Rod", Vector2i(_bx + ROD_DX, _row), 0) as WorkRod
	if rod == null:
		return
	rod.set_process(false)
	rod.water = Vector2i(B_DX + 1 - ROD_DX, 1)
	rod.fish_n = 3
	rod.fish_cap = 4
	await _sync()
	ok("пруд с удочкой: рыбок столько, сколько у неё в запасе", _in_pit(B_DX, B_W) == 3, "в пруду B %d" % _in_pit(B_DX, B_W))
	rod.fish_n = 0
	await _sync()
	ok("у удочки рыбы нет — и в пруду никого", _in_pit(B_DX, B_W) == 0)
	remove_machine(Vector2i(_bx + ROD_DX, _row))


func _drain() -> void:
	var shown: int = _in_pit(A_DX, A_W)
	for x in range(_bx + A_DX, _bx + A_DX + A_W):
		for y in [_base, _base + 1]:
			World.set_fluid(Vector2i(x, y), 0)
	await _sync()
	ok("воду вычерпали — рыбок в пруду нет", shown == 3 and _wl.pond_fish() == 0, "было %d, видно %d" % [shown, _wl.pond_fish()])


func _cleanup() -> void:
	for dx in [A_DX, B_DX]:
		for x in range(_bx + dx, _bx + dx + (A_W if dx == A_DX else B_W)):
			for y in [_base, _base + 1]:
				World.set_fluid(Vector2i(x, y), 0)
				World.set_tile(x, y, IDs.T.STONE)
	Game.waters_key = ""
	Game.waters = []
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
