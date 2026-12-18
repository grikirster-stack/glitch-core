extends ScenarioBase
## Гель соседа (docs/adr/0009-living-universe.md, § 21; задача #908): пустоты его шахт зарастают.
##  * гель — блок мира: твёрдый, мягкий, чуть светится; игроку его не поставить, с него ничего не
##    падает, копатель его не роет;
##  * сосед помнит, что было в клетках, которые выкопал сам;
##  * делать нечего и пора — идёт засевать гелем свои пустоты: сначала самые глубокие, не больше
##    Balance.GEL_TRIP клеток за ходку, говорит об этом; ход игрока в его шахте (чужую пустоту) не
##    трогает; на голову герою гель не льёт;
##  * следующая ходка — не раньше чем через Balance.GEL_EVERY секунд; починить есть чем — сначала
##    чинит;
##  * гель выкопали — ничего не выпало, клетка снова пустая, и он засеет её ещё раз;
##  * через Balance.GEL_GROW секунд гель твердеет тем, что там было: камень — камнем, глина —
##    глиной; раньше — нет;
##  * сохранение помнит выкопанное, посеянный гель и сколько ему осталось; клиентам это не идёт;
##  * хроника мира: «посеяно геля: N»; клиенту — что он делает (хвост состояния таблички).
## Две минуты между ходками и четыре до всхода сценарий не ждёт: он переводит часы соседа
## (_sow_t, сроки в _gel) — сами сроки проверяются по записанным числам.

const FILE: String = "res://worlds/keeper_glade.json"
const SLOT: String = "keeper_gel_test"
const WAIT: float = 25.0

var _seed0: int = 0
var _post: KeeperPost = null
## Камера в правой шахте: клетки по рядам (верх, середина, низ) и колонкам (лево, середина, право).
var _room: Array = []
## Чужая пустота в его шахте: ход игрока, которого он не копал.
var _tunnel: Vector2i = Vector2i(-1, -1)


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	var plain_hash: int = hash(World.tiles)
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("файл мира с соседом применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	_make()
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null or _post.chest() == null:
		ok("табличка соседа и его сундук стоят", false)
		_restore(plain_hash)
		finish()
		return
	_tile()
	await _remembers()
	_build_room()
	await _first_sowing()
	await _hero_digs_gel()
	await _fix_first()
	await _saving()
	await _growing()
	_chronicle()
	_restore(plain_hash)
	clear_input()
	finish()


# ------------------------------------------------------------------ БЛОК

func _tile() -> void:
	var gel: int = IDs.T.GEL
	ok("гель — блок мира: твёрдый, мягкий, чуть светится; с него ничего не падает, игроку его не поставить, копатель его не роет",
			DB.tile_solid(gel) and DB.tile_hard(gel) < 1.0 and float(DB.tile_def(gel).get("light", 0.0)) > 0.0
			and DB.tile_drop(gel) == IDs.I.NONE and KeeperRules.item_for(gel) == IDs.I.NONE and not DB.tile_diggable(gel)
			and DB.tile_name(gel) == "Гель", "%s, твёрдость %.1f" % [DB.tile_name(gel), DB.tile_hard(gel)])
	ok("числа геля: три клетки за ходку, ходка раз в две минуты, всход через четыре — девять клеток за день",
			Balance.GEL_TRIP == 3 and is_equal_approx(Balance.GEL_EVERY, 120.0) and is_equal_approx(Balance.GEL_GROW, 240.0)
			and is_equal_approx(Balance.GEL_TRIP * Game.cycle_seconds() / Balance.GEL_EVERY, 9.0),
			"день %.0f с" % Game.cycle_seconds())


# ------------------------------------------------------------------ ВЫКОПАЛ — ЗАПОМНИЛ

func _remembers() -> void:
	_empty(IDs.I.STONE)
	var holes: Array = [_rect(0).position + Vector2i(2, 5), _rect(0).position + Vector2i(4, 5),
			_rect(0).position + Vector2i(6, 5)]
	var dug0: int = _post.dug
	for c in holes:
		World.set_tile((c as Vector2i).x, (c as Vector2i).y, IDs.T.AIR)
	var went: bool = await wait_until(_digging, 8.0)
	var fixed: bool = await wait_until(func() -> bool:
		for c in holes:
			if World.get_tile_v(c) != IDs.T.STONE:
				return false
		return true, 90.0)
	var home: bool = await wait_until(_calm, WAIT)
	var stones: int = 0
	var empty: int = 0
	for c in _post._dug:
		stones += 1 if int(_post._dug[c]) == IDs.T.STONE else 0
		empty += 1 if World.get_tile_v(c) == IDs.T.AIR else 0
	ok("три блока пола он накопал в шахте и запомнил, что было в выкопанных клетках: камень",
			went and fixed and home and _post.dug == dug0 + 3 and _post._dug.size() == 3 and stones == 3 and empty == 3,
			"выкопано %d, помнит %s" % [_post.dug - dug0, str(_post._dug)])


# ------------------------------------------------------------------ ПОСЕВ

## Камера 3 × 3 в правой шахте, будто выкопанная им (нижняя левая клетка была глиной), а справа
## за стенкой — ход игрока, которого он не копал.
func _build_room() -> void:
	var r1: Rect2i = KeeperRules.mine_rect(_post.cell, 1)
	var x0: int = r1.position.x + 1
	var y0: int = r1.position.y + 8
	for y in range(y0 - 1, y0 + 4):
		for x in range(x0 - 1, x0 + 6):
			World.set_tile(x, y, IDs.T.STONE)
	_room.clear()
	for row in 3:
		var line: Array = []
		for col in 3:
			var c: Vector2i = Vector2i(x0 + col, y0 + row)
			World.set_tile(c.x, c.y, IDs.T.AIR)
			_post._note_dug(c, IDs.T.DIRT if row == 2 and col == 0 else IDs.T.STONE)
			line.append(c)
		_room.append(line)
	_tunnel = Vector2i(x0 + 4, y0 + 2)
	World.set_tile(_tunnel.x, _tunnel.y, IDs.T.AIR)


func _first_sowing() -> void:
	var bottom: Array = _room[2]
	var middle: Array = _room[1]
	stand_at_cell(bottom[1])
	await wait(0.5)
	var sown0: int = _post.sown
	_post._sow_t = 0.0   # как будто две минуты прошли
	var went: bool = await wait_until(func() -> bool: return _post.job == KeeperPost.Job.SOW and _post.state != KeeperPost.St.HOME, 8.0)
	var said: String = _post.say_text
	var line: String = _post.status_line()
	var copy: KeeperPost = KeeperPost.new()
	var read: int = copy.apply_net_state(_post.net_state())
	var client_job: int = copy.job
	var client_line: String = copy.now_line()
	copy.free()
	var done: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.HOME, 30.0)
	var due: float = float(_post._gel.get(bottom[0], 0.0)) - _post._clock
	ok("делать нечего и пора — засевает гелем свои пустоты: говорит об этом, клиенту в хвосте — «засевает гелем»",
			went and KeeperRules.phrases(WorldPack.keeper(), "sow").has(said) and line.contains("засевает гелем")
			and read > 0 and client_job == KeeperPost.Job.SOW and client_line == "засевает гелем пустоты своей шахты",
			"«%s» | %s | клиент: %d «%s»" % [said, line, client_job, client_line])
	ok("за ходку — три клетки, сначала самые глубокие; где стоит герой — не льёт; всход — через четыре минуты",
			done and _post.sown == sown0 + 3 and World.get_tile_v(bottom[0]) == IDs.T.GEL
			and World.get_tile_v(bottom[2]) == IDs.T.GEL and World.get_tile_v(middle[0]) == IDs.T.GEL
			and World.get_tile_v(bottom[1]) == IDs.T.AIR and World.get_tile_v(middle[1]) == IDs.T.AIR
			and _post._gel.size() == 3 and due > Balance.GEL_GROW - 30.0 and due <= Balance.GEL_GROW,
			"посеяно %d, до всхода %.0f с" % [_post.sown - sown0, due])
	ok("ход игрока в его шахте он не трогает: эту пустоту копал не он", World.get_tile_v(_tunnel) == IDs.T.AIR
			and not _post._dug.has(_tunnel))
	# Следующая ходка — не раньше чем через две минуты, хотя пустоты ещё есть.
	await wait(8.0)
	ok("следующая ходка с гелем — не раньше чем через две минуты", _post.sown == sown0 + 3
			and _post.state == KeeperPost.St.HOME and _post._sow_t > Balance.GEL_EVERY - 40.0,
			"до ходки %.0f с" % _post._sow_t)


# ------------------------------------------------------------------ ГЕЛЬ ВЫКОПАЛИ

func _hero_digs_gel() -> void:
	var bottom: Array = _room[2]
	var target: Vector2i = bottom[2]
	var bag0: int = _bag_total()
	var ground0: int = _ground_items()
	select_empty_slot()
	aim(World.cell_to_world(target))
	press_mouse(MOUSE_BUTTON_LEFT)
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(target) == IDs.T.AIR, 6.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(1.5)
	ok("герой выкопал гель: ничего не выпало, клетка снова пустая — и сосед её помнит", broke
			and _bag_total() == bag0 and _ground_items() == ground0 and _post._dug.has(target)
			and not _post._gel.has(target), "в рюкзаке %d → %d, на земле %d → %d" % [bag0, _bag_total(), ground0, _ground_items()])
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	await wait(0.5)


# ------------------------------------------------------------------ СНАЧАЛА ЧИНИТ

func _fix_first() -> void:
	var bottom: Array = _room[2]
	_post.chest().receive_item(IDs.I.STONE, 1)
	var floor_cell: Vector2i = _rect(0).position + Vector2i(3, 5)
	World.set_tile(floor_cell.x, floor_cell.y, IDs.T.AIR)
	_post._sow_t = 0.0
	var jobs: Array = []
	var fixed: bool = await wait_until(func() -> bool:
		if _post.state != KeeperPost.St.HOME and (jobs.is_empty() or int(jobs[jobs.size() - 1]) != _post.job):
			jobs.append(_post.job)
		return World.get_tile_v(floor_cell) == IDs.T.STONE, WAIT)
	var sowed: bool = await wait_until(func() -> bool:
		if _post.state != KeeperPost.St.HOME and (jobs.is_empty() or int(jobs[jobs.size() - 1]) != _post.job):
			jobs.append(_post.job)
		return World.get_tile_v(bottom[1]) == IDs.T.GEL and World.get_tile_v(bottom[2]) == IDs.T.GEL, 40.0)
	await wait_until(func() -> bool: return _post.state == KeeperPost.St.HOME, 30.0)
	ok("пол пробит, камень в сундуке есть: сначала чинит, потом сеет — и засевает выкопанную героем клетку ещё раз",
			fixed and sowed and jobs.size() >= 2 and int(jobs[0]) == KeeperPost.Job.FIX and jobs.has(KeeperPost.Job.SOW),
			"занятия %s" % str(jobs))


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saving() -> void:
	var rec: Dictionary = _post.save_state()
	var gel: Dictionary = rec.get("gel", {})
	var dug_n: int = _post._dug.size()
	var gel_n: int = _post._gel.size()
	var counts: Array = [_post.sown, _post.grown]
	ok("в записи таблички — выкопанное одной строкой, посеянный гель со сроками и счёт; клиентам это не идёт",
			gel.get("dug") is String and (gel.get("grow", []) as Array).size() == gel_n and gel.get("n") == counts
			and not MachineBase.for_client(rec.duplicate(true)).has("gel"), str(gel.keys()))
	ok("сохранение записано", Save.save_game(SLOT))
	_post._dug.clear()
	_post._gel.clear()
	ok("загрузка вернула мир", Save.load_game(SLOT))
	await wait(0.3)
	_post = World.keeper_post()
	var left: float = 0.0
	if _post != null and not _post._gel.is_empty():
		left = float(_post._gel.values()[0]) - _post._clock
	ok("после загрузки он помнит выкопанное, гель и сроки", _post != null and _post._dug.size() == dug_n
			and _post._gel.size() == gel_n and [_post.sown, _post.grown] == counts and left > 0.0 and left <= Balance.GEL_GROW
			and int(_post._dug.get(_room[2][0], 0)) == IDs.T.DIRT,
			"помнит %d из %d, гель %d из %d, до всхода %.0f с" % [_post._dug.size() if _post != null else -1, dug_n,
			_post._gel.size() if _post != null else -1, gel_n, left])
	Save.remove(SLOT)


# ------------------------------------------------------------------ ВСХОД

func _growing() -> void:
	if _post == null:
		return
	var bottom: Array = _room[2]
	var middle: Array = _room[1]
	await wait(3.0)
	var early: bool = World.get_tile_v(bottom[0]) == IDs.T.GEL and _post.grown == 0
	var grown0: int = _post.grown
	var gel_n: int = _post._gel.size()
	for c in _post._gel.keys():
		_post._gel[c] = _post._clock   # как будто четыре минуты прошли
	var grew: bool = await wait_until(func() -> bool: return _post._gel.is_empty(), 4.0)
	ok("раньше срока гель не твердеет; в срок — твердеет тем, что было: глина — глиной, камень — камнем",
			early and grew and _post.grown == grown0 + gel_n and World.get_tile_v(bottom[0]) == IDs.T.DIRT
			and World.get_tile_v(bottom[1]) == IDs.T.STONE and World.get_tile_v(bottom[2]) == IDs.T.STONE
			and World.get_tile_v(middle[0]) == IDs.T.STONE, "проросло %d из %d, внизу слева %s" % [_post.grown - grown0, gel_n,
			DB.tile_name(World.get_tile_v(bottom[0]))])
	ok("проросшие клетки он больше не помнит — копать их снова может кто угодно; ход игрока по-прежнему пуст",
			not _post._dug.has(bottom[0]) and not _post._dug.has(bottom[2]) and _post._dug.has(_room[0][1])
			and World.get_tile_v(_room[0][1]) == IDs.T.AIR and World.get_tile_v(_tunnel) == IDs.T.AIR)


# ------------------------------------------------------------------ ХРОНИКА

func _chronicle() -> void:
	var counts: Dictionary = Chronicle._counts_now()
	var told: String = Chronicle.body({"a": 5, "b": 5, "who": [], "n": {"sow": 4}, "ev": []}, "Попрыгун")
	ok("хроника мира считает посеянный гель: «посеяно геля: 4»", int(counts.get("sow", -1)) == _post.sown
			and told.contains("посеяно геля: 4"), told)


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _restore(plain_hash: int) -> void:
	WorldPack.clear()
	_make()
	ok("файл мира снят — обычный мир без соседа", not WorldPack.active() and hash(World.tiles) == plain_hash
			and World.keeper_post() == null)


func _rect(i: int) -> Rect2i:
	return World.pack_structures[i]["rect"]


func _calm() -> bool:
	return _post.state == KeeperPost.St.HOME and KeeperRules.faults(_post.blueprint(), _post.cell, 1).is_empty()


func _digging() -> bool:
	return _post.job == KeeperPost.Job.DIG and _post.state != KeeperPost.St.HOME


## Убрать из сундука соседа весь предмет id.
func _empty(id: int) -> void:
	for s in _post.chest().slots:
		if not s.is_empty() and s.id == id:
			s.take(s.count)


## Сколько всего вещей в рюкзаке героя.
func _bag_total() -> int:
	var n: int = 0
	for s in player.inv.slots:
		if not s.is_empty():
			n += s.count
	return n


## Сколько кучек вещей лежит в мире.
func _ground_items() -> int:
	var n: int = 0
	for host in [get_tree().current_scene, World]:
		for c in host.get_children():
			if c is ItemEntity and not c.is_queued_for_deletion():
				n += 1
	return n
