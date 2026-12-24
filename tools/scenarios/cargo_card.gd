extends ScenarioBase
## Карточка «Сейчас» собирает груз котолёта (Voyage.card, #1516). Прогон начала игры 23.12.2026: семь
## минут подряд карточка стояла на «Неси груз на склад 0/7 · Бревно 0/30» и вела к доске, хотя в
## рюкзаке лежало 28 брёвен.
##  * склад стоит, груза нет — одна строка списка: «Собери груз · Бревно 4/30», стрелка к дереву;
##  * бревно в рюкзак — счёт растёт; у доски с горстью брёвен карточка нести не зовёт;
##  * копаешь камень — карточка считает камень; уголь между камнями её не сбивает, а когда камень
##    CARGO_HOLD секунд не растёт — переходит на уголь;
##  * строки хватает — «на груз хватит! Собрано N из M», один раз; карточка — о следующей;
##  * у склада с готовой строкой и с полным рюкзаком вдали — «Неси груз на склад», в строке — что положить;
##  * всё собрано — «Неси» откуда угодно; брёвна ушли на доски — снова собирать брёвна.

const NEXT: Array = [IDs.I.STONE, IDs.I.COAL]

var _v: Voyage = null
var _hud: HUD = null
var _board: Vector2i = Vector2i.ZERO
var _slots: Array = []
var _time0: float = 0.0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_v = Game.voyage
	_hud = UI.hud
	_time0 = Game.game_time
	var row: int = stand_in_corridor(2) - 1
	_board = Vector2i(World.beacon_cell.x + 3, row)
	for id in [IDs.I.LOG, IDs.I.STONE, IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.IRON_ORE, IDs.I.APPLE, IDs.I.FLOWER]:
		_slots.append([id, player.inv.count_of(id)])
		player.inv.remove_id(id, player.inv.count_of(id))
	var stood: bool = MachineBase.place_machine("Storage", _board) \
			and MachineBase.place_machine("Chest", _board + Vector2i.RIGHT)
	_v._recount()
	ok("склад стоит, груз — для «Снега»", stood and _v.board_cell == _board and _v.cargo_need.has(IDs.I.STONE)
			and not _v.store_chests().is_empty(), str(_v.cargo_need))
	_v._cargo_cheer()
	_gather()
	_follow()
	_enough()
	_carry()
	_cleanup()
	finish()


func _look() -> String:
	_hud._compute_tracker()
	return _hud.card_text


func _seen() -> String:
	return "«%s» %d/%d · %s" % [_hud.card_text, _hud.card_have, _hud.card_need, _hud.tracker_detail]


## Шаг копки: столько секунд игры прошло, столько предметов прибавилось.
func _dug(id: int, n: int, seconds: float) -> void:
	Game.game_time += seconds
	player.inv.add(id, n)


func _gather() -> void:
	player.inv.add(IDs.I.LOG, 4)
	ok("груза мало — «Собери груз · Бревно», счёт с рюкзаком", _look() == "Собери груз · Бревно"
			and _hud.card_have == 4 and _hud.card_need == int(_v.cargo_need[IDs.I.LOG]), _seen())
	var tree: Plant = _v._nearest_log_plant(player.global_position)
	ok("стрелка — к дереву, а не к доске", tree != null and _hud.card_at == tree.reach_point(), str(_hud.card_at))
	ok("в строке — как добыть и сколько собрано", _hud.tracker_detail.ends_with("собрано 0/%d" % _v.cargo_need.size())
			and _hud.tracker_detail.contains(" · "), _hud.tracker_detail)
	_far_trees()
	player.inv.add(IDs.I.LOG, 15)
	ok("срубил ещё — счёт вырос", _look() == "Собери груз · Бревно" and _hud.card_have == 19, _seen())


## Рядом всё вырублено (#1516, «Снег», 23.12.2026: до дерева 319 клеток) — карточка напоминает о
## семечке в рюкзаке; нет семечка или дерево рядом — как обычно.
func _far_trees() -> void:
	var here: Vector2i = World.world_to_cell(player.global_position)
	var cut: Array = []
	for p: Plant in World.plants:
		if is_instance_valid(p) and p.alive and World.way_steps(here, World.world_to_cell(p.global_position)) <= Voyage.FAR_TREE:
			cut.append(p)
			p.alive = false
	var seeds: Dictionary = {}
	for id in Plant.SEED_KIND:
		seeds[id] = player.inv.count_of(int(id))
		player.inv.remove_id(int(id), int(seeds[id]))
	const WORDS: String = "Деревья далеко · посади семечко"
	_look()
	ok("деревья далеко, семечка нет — как обычно", not _hud.tracker_detail.contains(WORDS), _seen())
	player.inv.add(IDs.I.SEED_BUSH, 1)
	_look()
	ok("семечко куста брёвен не даст — молчим", not _hud.tracker_detail.contains(WORDS), _seen())
	player.inv.add(IDs.I.SEED_APPLE, 1)
	_look()
	ok("деревья далеко, семечко в рюкзаке — «посади»", _hud.tracker_detail.contains(WORDS), _seen())
	_planted()
	for p: Plant in cut:
		p.alive = true
	_look()
	ok("дерево рядом — снова как обычно", cut.is_empty() or not _hud.tracker_detail.contains(WORDS), _seen())
	player.inv.remove_id(IDs.I.SEED_BUSH, 1)
	player.inv.remove_id(IDs.I.SEED_APPLE, 1)
	for id in seeds:
		if int(seeds[id]) > 0:
			player.inv.add(int(id), int(seeds[id]))


## Посадил столько, что вырастет на всю строку, — карточка не ждёт деревья, а зовёт за следующим;
## мало посадил — по-прежнему «посади».
func _planted() -> void:
	var short: int = int(_v.cargo_need[IDs.I.LOG]) - _v._cargo_total(IDs.I.LOG)
	var per: int = Voyage._log_yield("apple")
	var want: int = ceili(float(short) / float(per))
	var saplings: Array = []
	for i in want:
		var x: int = _board.x + (i + 1) * 3
		World.add_planted("apple", x, World.surface[x], Game.game_time)
		saplings.append(World.plants.back())
		if i == want - 2:
			_look()
			ok("посажено мало — ещё о брёвнах", _hud.card_text == "Собери груз · Бревно", _seen())
	Game.game_time += Voyage.CARGO_HOLD + 1.0
	_look()
	ok("посаженного хватит — карточка о следующем", _v._growing_logs(_board) >= short
			and _hud.card_text.begins_with("Собери груз · ") and _hud.card_text != "Собери груз · Бревно", _seen())
	for p: Plant in saplings:
		p.alive = false
	_v._cargo_goal = IDs.I.LOG


func _follow() -> void:
	_dug(IDs.I.STONE, 1, 20.0)
	ok("копаешь камень — карточка считает камень", _look() == "Собери груз · Камень" and _hud.card_have == 1, _seen())
	var kept: bool = true
	for i in 6:
		_dug(IDs.I.COAL, 1, 1.0)
		kept = kept and _look() == "Собери груз · Камень"
		_dug(IDs.I.STONE, 1, 1.0)
		kept = kept and _look() == "Собери груз · Камень"
	ok("уголь между камнями цель не сбивает", kept and _hud.card_have == 7, _seen())
	_dug(IDs.I.COAL, 1, Voyage.CARGO_HOLD + 1.0)
	ok("камень перестал расти, пошёл уголь — карточка об угле", _look() == "Собери груз · Уголь"
			and _hud.card_have == 7, _seen())


func _enough() -> void:
	player.global_position = World.cell_to_world(_board + Vector2i(Voyage.STORE_RADIUS + 6, 0))
	_v._cargo_cheer()
	UI.hud.clear_notes()
	var need: int = int(_v.cargo_need[IDs.I.COAL])
	_dug(IDs.I.COAL, need - 7, 1.0)
	_v._cargo_cheer()
	ok("угля хватает — сказано сразу", note_has("на груз хватит! Собрано 1 из %d" % _v.cargo_need.size()), str(need))
	ok("и карточка — о следующей строке", _look().begins_with("Собери груз · ") and _look() != "Собери груз · Уголь", _seen())
	UI.hud.clear_notes()
	player.inv.remove_id(IDs.I.COAL, 1)
	_v._cargo_cheer()
	player.inv.add(IDs.I.COAL, 1)
	_v._cargo_cheer()
	ok("второй раз — молча", not note_has("на груз хватит"))


func _carry() -> void:
	var here: Vector2 = player.global_position
	player.global_position = World.cell_to_world(_board)
	ok("у склада, угля хватает — «Неси груз на склад»", _look() == "Неси груз на склад" and _hud.card_at == World.cell_to_world(_board), _seen())
	ok("в строке — что положить", _hud.tracker_detail == "Открой доску · Уголь ×20, Бревно ×19", _hud.tracker_detail)
	player.global_position = World.cell_to_world(_board + Vector2i(Voyage.STORE_RADIUS + 6, 0))
	ok("отошёл — снова собирать", _look().begins_with("Собери груз · "), _seen())
	var junk: int = 0
	while not player.inv.is_full():
		junk += 50 - player.inv.add(IDs.I.CLAY, 50)
	ok("рюкзак полон — нести, что есть", _look() == "Неси груз на склад", _seen())
	player.inv.remove_id(IDs.I.CLAY, junk)
	for id in _v.cargo_need:
		player.inv.add(int(id), maxi(0, int(_v.cargo_need[id]) - player.inv.count_of(int(id))))
	ok("собрано всё — нести откуда угодно", _look() == "Неси груз на склад" and _v.cargo_lines_covered() == _v.cargo_need.size(), _seen())
	player.inv.remove_id(IDs.I.LOG, 5)
	ok("брёвна ушли на доски — снова собирать брёвна", _look() == "Собери груз · Бревно"
			and _hud.card_have == int(_v.cargo_need[IDs.I.LOG]) - 5, _seen())
	player.global_position = here


func _cleanup() -> void:
	for pair in _slots:
		player.inv.remove_id(int(pair[0]), player.inv.count_of(int(pair[0])))
		if int(pair[1]) > 0:
			player.inv.add(int(pair[0]), int(pair[1]))
	for c in [_board, _board + Vector2i.RIGHT]:
		if World.machines.has(c):
			remove_machine(c)
	_v.reset_world()
	Game.game_time = _time0
	player.invuln = 0.0
