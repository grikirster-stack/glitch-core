extends ScenarioBase
## Хранитель мира, этапы К0 и К1 (docs/adr/0009-living-universe.md): устав в файле мира и
## «лапы» — котик, который возвращает мир к уставу теми же лапами, что и игрок.
##  * устав: раздел keeper файла worlds/keeper_glade.json разобран без замечаний; кривой
##    устав (нет имени, чужая постройка, слишком большие области) — ошибки словами;
##  * пост хранителя и его сундук стоят рядом у первой его постройки, в сундуке запас,
##    забрать их нельзя; эталон — клетки построек файла, мир с ним совпадает;
##  * сломали блок — хранитель берёт такой же из сундука, идёт по дороге и ставит; говорит,
##    что чинит, и что закончил;
##  * чужой блок на его клетке снимает и уносит в сундук;
##  * поломки рядом чинит одной ходкой, по блоку;
##  * блоков нет — ждёт и говорит об этом; подвоз кладёт недостающее — чинит; положил блоки
##    игрок — чинит сразу;
##  * на голову герою блок не ставит: ждёт, пока тот уйдёт;
##  * вне эталона ничего не трогает; постройку игрока на своей клетке не трогает;
##  * здоровается с героем у поста; E у поста — чем он занят;
##  * сохранение помнит счёт и пост; мир из сохранения без поста получает его при загрузке;
##  * область устава (кусок мира, которого нет в файле) он держит такой, какой застал: землю
##    подсыпает без запаса, чужой блок уносит; трава и земля для него одно и то же; снимок
##    области живёт в сохранении;
##  * мир без устава — без хранителя.

const FILE: String = "res://worlds/keeper_glade.json"
const SLOT: String = "keeper_test"
const WAIT: float = 25.0

var _seed0: int = 0
var _post: KeeperPost = null


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	var plain_hash: int = hash(World.tiles)
	ok("обычный мир — без хранителя", World.keeper_post() == null and not WorldPack.has_keeper())
	var src: String = FileAccess.get_file_as_string(FILE)
	_charter(src)
	ok("файл мира применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	_make()
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null:
		ok("пост хранителя стоит", false)
		_restore(plain_hash)
		finish()
		return
	_placed()
	await _fix_one()
	await _tidy()
	await _batch()
	await _supply()
	await _helping_hand()
	await _not_on_head()
	await _not_mine()
	await _talk()
	await _saving()
	await _areas(src)
	_restore(plain_hash)
	clear_input()
	finish()


# ------------------------------------------------------------------ УСТАВ

func _charter(src: String) -> void:
	var r: Dictionary = WorldPack.parse(src)
	var k: Dictionary = (r["pack"] as Dictionary).get("keeper", {})
	ok("файл мира с уставом разобран без ошибок и предупреждений", bool(r["ok"]) and (r["errors"] as Array).is_empty()
			and (r["warnings"] as Array).is_empty(), "%s %s" % [str(r["errors"]), str(r["warnings"])])
	ok("устав: имя, вид, постройки, темп, сумка, подвоз, запас и фразы на пять случаев",
			String(k.get("name", "")) == "Попрыгун" and k.get("look") == [7, 5, 1, 0]
			and k.get("keeps") == ["Беседка", "Батут"] and is_equal_approx(float(k.get("pace", 0.0)), 2.0)
			and int(k.get("carry", 0)) == 8 and is_equal_approx(float(k.get("supply", 0.0)), 12.0)
			and (k.get("stock", []) as Array).size() == 4 and (k.get("phrases", {}) as Dictionary).size() == 5, str(k.keys()))
	var j: Dictionary = JSON.parse_string(src)
	var no_name: Dictionary = j.duplicate(true)
	(no_name["keeper"] as Dictionary).erase("name")
	var foreign: Dictionary = j.duplicate(true)
	no_name["keeper"]["keeps"] = []
	foreign["keeper"]["keeps"] = ["Маяк"]
	var huge: Dictionary = j.duplicate(true)
	huge["keeper"]["areas"] = [{"name": "Всё", "rect": [0, 0, 200, 100]}]
	var e1: Array = WorldPack.parse(JSON.stringify(no_name))["errors"]
	var e2: Array = WorldPack.parse(JSON.stringify(foreign))["errors"]
	var e3: Array = WorldPack.parse(JSON.stringify(huge))["errors"]
	ok("кривой устав — ошибки словами: нет имени, чужая постройка, области больше, чем удержать",
			e1.size() == 1 and String(e1[0]).contains("имя") and e2.size() == 1 and String(e2[0]).contains("«Маяк»")
			and String(e2[0]).contains("Беседка") and e3.size() == 1 and String(e3[0]).contains("клеток"),
			"%s | %s | %s" % [str(e1), str(e2), str(e3)])
	var bare: Dictionary = j.duplicate(true)
	bare.erase("keeper")
	var plain: Dictionary = WorldPack.parse(JSON.stringify(bare))
	ok("файл без раздела keeper — мир без хранителя, без замечаний", bool(plain["ok"])
			and ((plain["pack"] as Dictionary)["keeper"] as Dictionary).is_empty() and (plain["warnings"] as Array).is_empty())
	ok("фразы: чего нет в уставе — словами по умолчанию; вид — число для Avatar",
			KeeperRules.phrases({}, "wait") == KeeperRules.DEFAULT_PHRASES["wait"]
			and KeeperRules.phrases(k, "hello").size() == 2 and KeeperRules.look(k) == Profile.Look.pack(PackedInt32Array([7, 5, 1, 0]))
			and KeeperRules.same(IDs.T.GRASS, IDs.T.DIRT) and not KeeperRules.same(IDs.T.STONE, IDs.T.DIRT)
			and KeeperRules.item_for(IDs.T.LOG) == IDs.I.LOG and KeeperRules.item_for(IDs.T.GRASS) == IDs.I.NONE)


# ------------------------------------------------------------------ ПОСТ И ЭТАЛОН

func _rect(i: int) -> Rect2i:
	return World.pack_structures[i]["rect"]


func _chest_count(id: int) -> int:
	var box: Chest = _post.chest()
	return chest_count(box, id) if box != null else -1


func _calm() -> bool:
	return _post.state == KeeperPost.St.HOME and KeeperRules.faults(_post.blueprint(), _post.cell, 1).is_empty()


func _placed() -> void:
	var box: Chest = _post.chest()
	var hut: Rect2i = _rect(0)
	ok("пост хранителя и его сундук стоят рядом, на земле у беседки", box != null and box.cell == _post.cell + Vector2i(1, 0)
			and DB.tile_solid(World.get_tile(_post.cell.x, _post.cell.y + 1)) and absi(_post.cell.x - hut.position.x) <= 12
			and not hut.has_point(_post.cell), "пост %s, беседка %s" % [str(_post.cell), str(hut)])
	ok("в сундуке — запас устава; пост и сундук забрать нельзя", _chest_count(IDs.I.LOG) == 16
			and _chest_count(IDs.I.GLASS) == 24 and _chest_count(IDs.I.STONE) == 24 and _chest_count(IDs.I.RUBBER) == 16
			and _post.permanent and box.permanent and _post.pickup_denied() != "")
	var bp: Dictionary = _post.blueprint()
	var pad: Rect2i = _rect(1)
	# Площадку порта (keeper.port, сценарий port) он держит тоже: её клетки — сверх построек.
	var dock: int = KeeperPost.port_rect().get_area() if World.port_cell.x >= 0 else 0
	ok("эталон: клетки беседки, батута и площадки порта; мир с ним совпадает",
			bp.size() == hut.get_area() - 2 + pad.get_area() + dock and dock > 0
			and int(bp[hut.position + Vector2i(0, 2)]) == IDs.T.LOG and int(bp[hut.position + Vector2i(4, 3)]) == IDs.T.AIR
			and int(bp[pad.position + Vector2i(3, 1)]) == IDs.T.RUBBER and not bp.has(hut.position)
			and KeeperRules.faults(bp, _post.cell, 8).is_empty(), "клеток %d, из них порт %d" % [bp.size(), dock])
	ok("котик-хранитель стоит у поста и зовётся по уставу", _post.keeper_name() == "Попрыгун"
			and _post.state == KeeperPost.St.HOME and _post.keeper_world_pos().distance_to(_post.global_position) < 24.0)


# ------------------------------------------------------------------ ПОЧИНКА

func _fix_one() -> void:
	var c: Vector2i = _rect(0).position + Vector2i(0, 3)
	var logs0: int = _chest_count(IDs.I.LOG)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	var went: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.GO, 6.0)
	ok("сломали бревно беседки: хранитель взял бревно из сундука и пошёл; говорит, что чинит", went
			and _post.carry_tile == IDs.T.LOG and _chest_count(IDs.I.LOG) == logs0 - 1 and _post.trip_cells == c - _post.cell
			and KeeperRules.phrases(WorldPack.keeper(), "fix").has(_post.say_text) and _post.path_cells() > 0,
			"в сундуке %d, говорит «%s», дорога %d клеток" % [_chest_count(IDs.I.LOG), _post.say_text, _post.path_cells()])
	var away: bool = await wait_until(func() -> bool:
		return _post.keeper_world_pos().distance_to(_post.global_position) > 40.0, 6.0)
	ok("идёт по земле к беседке, а не стоит у поста", away)
	var fixed: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.LOG, WAIT)
	ok("дошёл и поставил бревно на место", fixed and _post.fixed == 1 and _post.tidied == 0)
	var home: bool = await wait_until(_calm, WAIT)
	ok("вернулся к посту и сказал, что порядок", home and KeeperRules.phrases(WorldPack.keeper(), "done").has(_post.say_text)
			and _post.trips == 1 and _chest_count(IDs.I.LOG) == logs0 - 1, "«%s»" % _post.say_text)


func _tidy() -> void:
	var c: Vector2i = _rect(0).position + Vector2i(4, 3)
	var stone0: int = _chest_count(IDs.I.STONE)
	World.set_tile(c.x, c.y, IDs.T.STONE)
	var gone: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.AIR, WAIT)
	ok("чужой камень посреди беседки хранитель снял", gone and _post.tidied == 1)
	var home: bool = await wait_until(_calm, WAIT)
	ok("и унёс в свой сундук: камней стало на один больше", home and _chest_count(IDs.I.STONE) == stone0 + 1,
			"было %d, стало %d" % [stone0, _chest_count(IDs.I.STONE)])


func _batch() -> void:
	var hut: Rect2i = _rect(0)
	var cells: Array = []
	for dx in range(2, 7):
		cells.append(hut.position + Vector2i(dx, 0))
	var trips0: int = _post.trips
	var fixed0: int = _post.fixed
	var glass0: int = _chest_count(IDs.I.GLASS)
	for c in cells:
		World.set_tile(c.x, c.y, IDs.T.AIR)
	var whole: Callable = func() -> bool:
		for c in cells:
			if World.get_tile_v(c) != IDs.T.GLASS:
				return false
		return true
	var done: bool = await wait_until(whole, WAIT)
	var home: bool = await wait_until(_calm, WAIT)
	ok("пять стёкол крыши починил одной ходкой, по блоку", done and home and _post.trips == trips0 + 1
			and _post.fixed == fixed0 + 5 and _chest_count(IDs.I.GLASS) == glass0 - 5,
			"ходок %d, починил %d, стёкол в сундуке %d" % [_post.trips - trips0, _post.fixed - fixed0, _chest_count(IDs.I.GLASS)])


# ------------------------------------------------------------------ ЗАПАС

func _empty(id: int) -> void:
	var box: Chest = _post.chest()
	for s in box.slots:
		if not s.is_empty() and s.id == id:
			s.take(s.count)


func _supply() -> void:
	var c: Vector2i = _rect(1).position + Vector2i(4, 1)
	_empty(IDs.I.RUBBER)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	var waits: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.WAIT, 6.0)
	ok("резины в сундуке нет: хранитель ждёт и говорит об этом, с места не уходит", waits
			and KeeperRules.phrases(WorldPack.keeper(), "wait").has(_post.say_text) and World.get_tile_v(c) == IDs.T.AIR
			and _post.keeper_world_pos().distance_to(_post.global_position) < 24.0 and _post.status_line().contains("ждёт подвоза"),
			"«%s»" % _post.say_text)
	var fixed: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.RUBBER, 40.0)
	var home: bool = await wait_until(_calm, WAIT)
	ok("подвоз привёз резину — батут снова целый", fixed and home)


func _helping_hand() -> void:
	var c: Vector2i = _rect(1).position + Vector2i(2, 1)
	_empty(IDs.I.RUBBER)
	# Подвоз в этом случае выключаем: чинит только то, что принёс игрок.
	(WorldPack.data["keeper"] as Dictionary)["supply"] = 0.0
	World.set_tile(c.x, c.y, IDs.T.AIR)
	var waits: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.WAIT, 6.0)
	await wait(4.0)
	var still: bool = World.get_tile_v(c) == IDs.T.AIR and _chest_count(IDs.I.RUBBER) == 0
	_post.chest().receive_item(IDs.I.RUBBER, 3)
	var fixed: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.RUBBER, WAIT)
	var home: bool = await wait_until(_calm, WAIT)
	(WorldPack.data["keeper"] as Dictionary)["supply"] = 12.0
	ok("без подвоза ждёт сколько угодно; игрок положил резину в его сундук — починил", waits and still and fixed and home
			and _chest_count(IDs.I.RUBBER) == 2, "резины осталось %d" % _chest_count(IDs.I.RUBBER))


# ------------------------------------------------------------------ ИГРОК РЯДОМ

func _not_on_head() -> void:
	var hut: Rect2i = _rect(0)
	var c: Vector2i = hut.position + Vector2i(0, 4)
	var above: Vector2i = c + Vector2i(0, -1)
	# Герой встаёт в проём двух выбитых брёвен: блок на голову ему не поставят.
	World.set_tile(c.x, c.y, IDs.T.AIR)
	World.set_tile(above.x, above.y, IDs.T.AIR)
	player.global_position = World.cell_to_world(c) + Vector2(0.0, -3.0)
	player.vel = Vector2.ZERO
	var came: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.FIX, WAIT)
	await wait(2.5)
	var spared: bool = World.get_tile_v(c) == IDs.T.AIR and World.get_tile_v(above) == IDs.T.AIR
	ok("герой стоит в выбитом проёме: хранитель пришёл, но блоки на него не ставит", came and spared,
			"герой в клетке %s" % str(World.world_to_cell(player.global_position)))
	player.global_position = World.cell_to_world(_post.cell) + Vector2(-48.0, -3.0)
	player.vel = Vector2.ZERO
	var fixed: bool = await wait_until(func() -> bool:
		return World.get_tile_v(c) == IDs.T.LOG and World.get_tile_v(above) == IDs.T.LOG, WAIT)
	var home: bool = await wait_until(_calm, WAIT)
	ok("герой ушёл — брёвна встали на место", fixed and home)


func _not_mine() -> void:
	var hut: Rect2i = _rect(0)
	var out_c: Vector2i = Vector2i(hut.end.x + 2, hut.end.y - 2)
	var in_c: Vector2i = hut.position + Vector2i(2, 4)
	var trips0: int = _post.trips
	World.set_tile(out_c.x, out_c.y, IDs.T.STONE)
	var lamp: bool = MachineBase.place_machine("Chest", in_c)
	await wait(SCAN * 2.5)
	ok("блок игрока рядом с беседкой и его сундук внутри неё хранитель не трогает", lamp and _post.trips == trips0
			and World.get_tile_v(out_c) == IDs.T.STONE and World.machines.get(in_c) is Chest and _post.state == KeeperPost.St.HOME)
	World.set_tile(out_c.x, out_c.y, IDs.T.AIR)
	remove_machine(in_c)


const SCAN: float = KeeperPost.SCAN_EVERY


func _talk() -> void:
	_post._hello_t = 0.0
	_post.say_t = 0.0
	player.global_position = World.cell_to_world(_post.cell) + Vector2(-24.0, -3.0)
	player.vel = Vector2.ZERO
	var hello: bool = await wait_until(func() -> bool:
		return KeeperRules.phrases(WorldPack.keeper(), "hello").has(_post.say_text) and _post.say_t > 0.0, 5.0)
	ok("герой подошёл к посту — хранитель здоровается фразой устава", hello, "«%s»" % _post.say_text)
	var said: String = _post.say_text
	await wait(1.0)
	ok("и не повторяет приветствие каждую секунду", _post.say_text == said and _post._hello_t > 10.0)
	ok("E у поста — чем он занят и сколько сделал", _post.status_line().contains("Попрыгун")
			and _post.status_line().contains("Починил блоков: %d" % _post.fixed), _post.status_line())


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saving() -> void:
	var fixed0: int = _post.fixed
	var tidied0: int = _post.tidied
	var trips0: int = _post.trips
	var cell0: Vector2i = _post.cell
	var c: Vector2i = _rect(0).position + Vector2i(8, 2)
	ok("сохранение записано", Save.save_game(SLOT))
	World.set_tile(c.x, c.y, IDs.T.AIR)
	ok("загрузка вернула мир", Save.load_game(SLOT))
	await wait(0.3)
	_post = World.keeper_post()
	ok("после загрузки пост на месте, счёт цел, беседка цела", _post != null and _post.cell == cell0 and _post.fixed == fixed0
			and _post.tidied == tidied0 and _post.trips == trips0 and World.get_tile_v(c) == IDs.T.LOG
			and _post.chest() != null and _post.chest().permanent)
	# Сохранение мира, в котором хранителя ещё не было: устав дописали позже.
	if _post != null:
		var box: Vector2i = _post.cell + Vector2i(1, 0)
		remove_machine(_post.cell)
		remove_machine(box)
		World.keeper_cell = Vector2i(-1, -1)
	ok("старое сохранение записано без поста", World.keeper_post() == null and Save.save_game(SLOT))
	ok("загрузка поставила пост: устав в файле мира есть", Save.load_game(SLOT) and World.keeper_post() != null
			and World.keeper_post().chest() != null)
	await wait(0.2)
	_post = World.keeper_post()
	Save.remove(SLOT)


# ------------------------------------------------------------------ ОБЛАСТИ

## Область устава: кусок мира, которого нет в файле (трассу строили руками), хранитель
## держит таким, каким застал. Тут — полоска земли слева от поста: ряд воздуха и ряд травы.
func _areas(src: String) -> void:
	var post_cell: Vector2i = _post.cell
	var rect: Rect2i = Rect2i(post_cell.x - 7, post_cell.y, 4, 2)
	var j: Dictionary = JSON.parse_string(src)
	j["keeper"]["areas"] = [{"name": "Лужайка", "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y]}]
	j["keeper"]["supply"] = 0
	var r: Dictionary = WorldPack.parse(JSON.stringify(j))
	ok("устав с областью разобран", bool(r["ok"]) and (r["warnings"] as Array).is_empty()
			and ((r["pack"]["keeper"]["areas"]) as Array).size() == 1, "%s %s" % [str(r["errors"]), str(r["warnings"])])
	ok("мир с областью применён", WorldPack.apply_text(JSON.stringify(j)) == "")
	_make()
	# Лужайка ровная на любом сиде: ряд воздуха над рядом травы. Хранитель снимет её такой.
	for x in range(rect.position.x, rect.end.x):
		World.set_tile(x, rect.position.y, IDs.T.AIR)
		World.set_tile(x, rect.position.y + 1, IDs.T.GRASS)
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null or _post.cell != post_cell:
		ok("пост хранителя на прежнем месте", false, str(_post.cell if _post != null else Vector2i(-1, -1)))
		return
	var bp: Dictionary = _post.blueprint()
	var air_c: Vector2i = rect.position + Vector2i(1, 0)
	var soil_c: Vector2i = rect.position + Vector2i(2, 1)
	ok("область в эталоне: хранитель запомнил её такой, какой застал", bp.has(air_c) and int(bp[air_c]) == IDs.T.AIR
			and bp.has(soil_c) and KeeperRules.SOIL.has(int(bp[soil_c])) and _post.area_shots.size() == 1
			and (_post.area_shots[0] as PackedByteArray).size() == rect.get_area(), "клеток в эталоне %d" % bp.size())
	# Игрок выкопал землю и поставил камень на лужайке: землю хранитель подсыплет без запаса,
	# камень унесёт.
	var stone0: int = _chest_count(IDs.I.STONE)
	World.set_tile(soil_c.x, soil_c.y, IDs.T.AIR)
	World.set_tile(air_c.x, air_c.y, IDs.T.STONE)
	var back: bool = await wait_until(func() -> bool:
		return KeeperRules.SOIL.has(World.get_tile_v(soil_c)) and World.get_tile_v(air_c) == IDs.T.AIR, WAIT)
	var home: bool = await wait_until(_calm, WAIT)
	ok("выкопанную землю подсыпал даром, чужой камень унёс в сундук", back and home
			and _chest_count(IDs.I.STONE) == stone0 + 1, "камней %d → %d" % [stone0, _chest_count(IDs.I.STONE)])
	# Трава на земле выросла или вытоптана — для хранителя это одно и то же.
	var trips0: int = _post.trips
	World.set_tile(soil_c.x, soil_c.y, IDs.T.DIRT if World.get_tile_v(soil_c) == IDs.T.GRASS else IDs.T.GRASS)
	await wait(SCAN * 2.5)
	ok("трава вместо земли и земля вместо травы — не поломка", _post.trips == trips0 and _post.state == KeeperPost.St.HOME)
	# Снимок области живёт в сохранении: после загрузки эталон прежний, а не «как сейчас».
	ok("сохранение мира с областью записано", Save.save_game(SLOT))
	World.set_tile(air_c.x, air_c.y, IDs.T.STONE)
	World.set_tile(air_c.x + 1, air_c.y, IDs.T.STONE)
	ok("загрузка вернула мир с областью", Save.load_game(SLOT))
	await wait(0.3)
	_post = World.keeper_post()
	var kept: bool = _post != null and _post.area_shots.size() == 1 and int(_post.blueprint().get(air_c, -1)) == IDs.T.AIR
	World.set_tile(air_c.x, air_c.y, IDs.T.STONE)
	var cleared: bool = await wait_until(func() -> bool: return World.get_tile_v(air_c) == IDs.T.AIR, WAIT)
	ok("после загрузки область та же, что он запомнил: камень с неё снова убран", kept and cleared)
	await wait_until(_calm, WAIT)
	Save.remove(SLOT)


# ------------------------------------------------------------------ МИР

func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _restore(plain_hash: int) -> void:
	WorldPack.clear()
	_make()
	ok("файл мира снят — обычный мир без хранителя", not WorldPack.active() and hash(World.tiles) == plain_hash
			and World.keeper_post() == null and World.keeper_cell.x < 0)
