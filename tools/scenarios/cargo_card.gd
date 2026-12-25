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
##  * вдали от склада с готовой строкой, а груз минуту не растёт — тоже «Неси»; прибавилось — снова собирать,
##    под землёй не отзывает, хозяйство в свой черёд показывает;
##  * фонарь, стекло и слитки делают лапками — сырьё со счётом, глубиной и стрелкой; сырья хватает —
##    «Открой рецепт», и тап открывает рецепт той вещи, которую уже можно сделать; что само нужно в
##    груз, на поделки не тратится: кристаллов на груз и на фонари — «5/9»;
##  * волокно: от тёмной грядки до урожая — коллектор, небо, поворот, ночь — словами карточки (BeamGoal);
##  * недостача лежит в своём сундуке — карточка ведёт к нему, а не в шахту; ничей, чужой и горсть — не в счёт;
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
	_own_chest()
	_gather()
	_follow()
	_enough()
	_carry()
	_craft()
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


## Игра ребёнка 24.12.2026: «Камень 60/80» — а в сундуке у дома 67 камней.
func _own_chest() -> void:
	var here: Vector2i = World.world_to_cell(player.global_position)
	var at: Vector2i = Vector2i(_board.x + Voyage.STORE_RADIUS + 12, _board.y)
	clear_cells(at, at)
	var box: Chest = put_machine("Chest", at, 0) as Chest
	box.receive_item(IDs.I.STONE, 67)
	ok("сундук ничей — карточка о нём молчит", _v.cargo_chest(IDs.I.STONE) == null)
	box.owner_uid = 777
	ok("чужой сундук — тоже", _v.cargo_chest(IDs.I.STONE) == null)
	box.owner_uid = WormPets.uid_of(player)
	var need: int = int(_v.cargo_need[IDs.I.STONE])
	player.inv.add(IDs.I.STONE, need - 20)
	var card: Dictionary = _v._cargo_card(IDs.I.STONE, "")
	ok("недостача лежит в своём сундуке — карточка ведёт к нему", card["at"] == World.cell_to_world(at) and card["have"] == need - 20
			and String(card["detail"]) == "Лежит в твоём сундуке: 67 · там кнопка «Груз на склад»", str(card))
	box.stash = true
	ok("на сундуке замочек — о кнопке молчит", String(_v._cargo_card(IDs.I.STONE, "")["detail"]).begins_with("Лежит в твоём сундуке: 67 · собрано"))
	box.stash = false
	ok("и копать ничего не надо", _v.cargo_to_dig(IDs.I.STONE) == 0)
	player.inv.remove_id(IDs.I.STONE, need - 20)
	ok("сундук закрывает часть недостачи и он рядом — тоже к нему", _v.cargo_chest(IDs.I.STONE) == box
			and _v.cargo_to_dig(IDs.I.STONE) == need - 67, "%d клеток, копать %d" % [absi(at.x - here.x), _v.cargo_to_dig(IDs.I.STONE)])
	_leave(box, 7)
	ok("горсть в сундуке — копай, как обычно", _v.cargo_chest(IDs.I.STONE) == null and not String(_v._cargo_card(IDs.I.STONE, "")["detail"]).contains("сундук"),
			str(_v._cargo_card(IDs.I.STONE, "")["detail"]))
	remove_machine(at)


func _leave(box: Chest, n: int) -> void:
	for s in box.slots:
		s.count = 0
		s.id = IDs.I.NONE
	box.receive_item(IDs.I.STONE, n)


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
	_remind()
	_send()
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


## Игра ребёнка 23.12.2026: строка готова, склад далеко, груз встал — карточка о доске молчала.
func _remind() -> void:
	var x: int = _board.x + Voyage.STORE_RADIUS + 6
	player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] - 1))
	_dug(IDs.I.STONE, 1, 1.0)
	_look()
	Game.game_time += Voyage.CARGO_REMIND - 5.0
	ok("груз рос меньше минуты назад — собирать", _look().begins_with("Собери груз · "), _seen())
	Game.game_time += 6.0
	ok("минуту не растёт, уголь готов — «Неси груз на склад» и издалека", _look() == "Неси груз на склад"
			and _hud.card_at == World.cell_to_world(_board) and _hud.tracker_detail.begins_with("Открой доску · Уголь ×20"), _seen())
	var coal: int = player.inv.count_of(IDs.I.COAL)
	_dug(IDs.I.COAL, 5, 1.0)
	ok("готовой строки прибавилось — всё равно нести", _look() == "Неси груз на склад", _seen())
	player.inv.remove_id(IDs.I.COAL, 6)
	player.inv.remove_id(IDs.I.COAL, player.inv.count_of(IDs.I.COAL) - coal + 1)
	ok("уголь потрачен, нести нечего — собирать", _look().begins_with("Собери груз · "), _seen())
	player.inv.add(IDs.I.COAL, 1)
	_look()
	Game.game_time += Voyage.CARGO_REMIND + 1.0
	ok("добрал, минута прошла — снова нести", _look() == "Неси груз на склад", _seen())
	player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] + Voyage.CARGO_REMIND_DEEP + 2))
	ok("под землёй не отзывает", _look().begins_with("Собери груз · "), _seen())
	player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] - 1))
	ok("выглянул на секунду — цель не мигает", _look().begins_with("Собери груз · "), _seen())
	Game.game_time += Voyage.CARGO_REMIND_UP + 0.1
	ok("наверху — снова нести", _look() == "Неси груз на склад", _seen())
	_dug(IDs.I.STONE, 1, 1.0)
	ok("пошёл камень — снова собирать", _look() == "Собери груз · Камень", _seen())
	Game.game_time += FarmGoal.KEEP_SEC + 1.0
	_look()
	ok("пять минут стоит — черёд хозяйства", not _hud.card_text.begins_with("Собери груз"), _seen())
	player.inv.remove_id(IDs.I.STONE, 2)
	FarmGoal.reset()
	_v._cargo_moved = Game.game_time
	player.global_position = World.cell_to_world(_board + Vector2i(Voyage.STORE_RADIUS + 6, 0))


## Груз грибного леса и Города: вещи, которые делают (#1516, прогон «Снега» 24.12.2026).
## Игра ребёнка 24.12.2026: «Неси груз на склад» тринадцать раз — доска в ста клетках, а сундук под боком.
func _send() -> void:
	var here: Vector2 = player.global_position
	var x: int = _board.x + Voyage.CARGO_CHEST_NEAR + 12
	player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] - 1))
	for i in 60:   # не у двери жителя: [E] там зовёт в гости
		if _hud._hint_for(player.global_position) == "":
			break
		x += 1
		player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] - 1))
	var at: Vector2i = Vector2i(x + 2, World.surface[x] - 1)
	clear_cells(at, at)
	var box: Chest = put_machine("Chest", at, 0) as Chest
	box.receive_item(IDs.I.STONE, 1)
	_look()
	_v._cargo_moved = Game.game_time - Voyage.CARGO_REMIND - 1.0
	ok("сундук ничей — по-прежнему к доске", _look() == "Неси груз на склад", _seen())
	box.owner_uid = WormPets.uid_of(player)
	ok("доска далеко, свой сундук рядом — «Отправь груз на склад», стрелка к сундуку", _look() == "Отправь груз на склад"
			and _hud.card_at == World.cell_to_world(at), _seen())
	ok("в строке — что нажать и что уедет", _hud.tracker_detail.begins_with("Открой сундук: кнопка «Груз на склад» · Уголь ×20"),
			_hud.tracker_detail)
	ok("и под названием — тоже, прицел у сундука её не прячет", _hud._voyage_caption().ends_with("Открой сундук — там жёлтая кнопка"),
			_hud._voyage_caption())
	var hint: String = _hud._hint_for(player.global_position)
	ok("подсказка у этого сундука — про груз", hint == HUD.HINT_CHEST_CARGO, hint)
	ok("кнопка в окне — жёлтая: отсюда закрывается строка", _v.cargo_closes(box))
	_v._cargo_moved = Game.game_time
	ok("груз растёт — не отвлекает", _look().begins_with("Собери груз · "), _seen())
	hint = _hud._hint_for(player.global_position)
	ok("карточка о другом — у сундука обычная подсказка", hint == HUD.HINT_CHEST, hint)
	remove_machine(at)
	player.global_position = here


func _craft() -> void:
	var here: Vector2 = player.global_position
	var need0: Dictionary = _v.cargo_need
	var cell: Vector2i = World.world_to_cell(here)
	player.global_position = World.cell_to_world(Vector2i(cell.x, World.surface[cell.x] - 1))
	var bag: Array = []
	for id in [IDs.I.COAL, IDs.I.CRYSTAL, IDs.I.SAND, IDs.I.GLASS, IDs.I.LAMP, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT,
			IDs.I.SPORE_FIBER, IDs.I.PANEL]:
		bag.append([id, player.inv.count_of(id)])
		player.inv.remove_id(id, player.inv.count_of(id))
	_v.cargo_need = {IDs.I.LAMP: 4}
	var line: String = String(_v._cargo_card(IDs.I.LAMP, "")["detail"])
	ok("фонарь: сперва уголь — он ближе к траве", line.begins_with("%s 0/4 · " % DB.item_name(IDs.I.COAL))
			and line.contains(OreGoal.words(player, IDs.I.COAL).substr(1)), line)
	player.inv.add(IDs.I.COAL, 4)
	player.inv.add(IDs.I.CRYSTAL, 1)
	line = String(_v._cargo_card(IDs.I.LAMP, "")["detail"])
	ok("угля хватает — кристалл, со счётом", line.begins_with("%s 1/4 · " % DB.item_name(IDs.I.CRYSTAL)), line)
	player.inv.add(IDs.I.CRYSTAL, 3)
	_show(IDs.I.LAMP)
	ok("сырья хватает — «Открой рецепт», тап ведёт на фонарь", _hud.tracker_detail.begins_with("Открой рецепт на карточке")
			and _hud._card_recipe and _hud.recipe_goals().has(IDs.I.LAMP), "%s %s" % [_seen(), _hud.recipe_goals()])
	player.inv.add(IDs.I.LAMP, 1)
	player.inv.remove_id(IDs.I.CRYSTAL, 1)
	_show(IDs.I.LAMP)
	ok("один сделан — на остальные три сырья хватает", _hud._card_recipe and _hud.card_have == 1, _seen())
	_keep()
	_v.cargo_need = {IDs.I.GLASS: 3}
	var card: Dictionary = _v._cargo_card(IDs.I.GLASS, "")
	var per: int = int(ItemNotes.recipe_of(IDs.I.GLASS)["in"][IDs.I.SAND])
	ok("стекло: песок со счётом и глубиной карманов", String(card["detail"]).begins_with("Песок 0/%d · " % (3 * per))
			and (card["at"] != Vector2.INF or String(card["detail"]).contains("на глубине 4–14, ты на 0")), str(card))
	_v.cargo_need = {IDs.I.PANEL: 4}
	line = String(_v._cargo_card(IDs.I.PANEL, "")["detail"])
	ok("панель разобрана до сырья", not line.contains("Сделай лапками"), line)
	_fiber()
	for pair in bag:
		player.inv.remove_id(int(pair[0]), player.inv.count_of(int(pair[0])))
		if int(pair[1]) > 0:
			player.inv.add(int(pair[0]), int(pair[1]))
	_v.cargo_need = need0
	player.global_position = here


## Кристаллы нужны и сами, и на фонари: карточка не велит тратить на фонари отложенное.
func _keep() -> void:
	var had: Dictionary = _v.cargo_have.duplicate()
	for id in [IDs.I.LAMP, IDs.I.CRYSTAL, IDs.I.COAL]:
		player.inv.remove_id(id, player.inv.count_of(id))
	_v.cargo_have = {}
	_v.cargo_need = {IDs.I.LAMP: 4, IDs.I.CRYSTAL: 5}
	player.inv.add(IDs.I.COAL, 4)
	player.inv.add(IDs.I.CRYSTAL, 5)
	var line: String = String(_v._cargo_card(IDs.I.LAMP, "")["detail"])
	ok("кристаллы отложены на груз — на фонари нужны ещё", line.begins_with("%s 5/9 · " % DB.item_name(IDs.I.CRYSTAL)), line)
	player.inv.add(IDs.I.CRYSTAL, 4)
	line = String(_v._cargo_card(IDs.I.LAMP, "")["detail"])
	ok("хватает и на груз, и на фонари — «Открой рецепт»", line.begins_with("Открой рецепт на карточке"), line)
	player.inv.remove_id(IDs.I.CRYSTAL, 9)
	player.inv.add(IDs.I.CRYSTAL, 4)
	_v.cargo_have = {IDs.I.CRYSTAL: 5}
	line = String(_v._cargo_card(IDs.I.LAMP, "")["detail"])
	ok("кристаллы груза уже на складе — остальные можно тратить", line.begins_with("Открой рецепт на карточке"), line)
	_v.cargo_have = had


## Споровое волокно растёт только на грядке: нет её — карточка о ней, стоит — стрелка к ней.
func _fiber() -> void:
	var beds: int = player.inv.count_of(IDs.I.SPORE_BED)
	player.inv.remove_id(IDs.I.SPORE_BED, beds)
	var bed_name: String = DB.item_name(IDs.I.SPORE_BED)
	_v.cargo_need = {IDs.I.SPORE_FIBER: 4}
	if _v._bed() == null:
		var line: String = String(_v._cargo_card(IDs.I.SPORE_FIBER, "")["detail"])
		ok("грядки нет — карточка о грядке", line.begins_with(bed_name + ": "), line)
		player.inv.add(IDs.I.SPORE_BED, 1)
		line = String(_v._cargo_card(IDs.I.SPORE_FIBER, "")["detail"])
		ok("грядка в рюкзаке — под белый луч", line.begins_with(bed_name + ": под белым лучом"), line)
		player.inv.remove_id(IDs.I.SPORE_BED, 1)
		var cell: Vector2i = _board + Vector2i.LEFT
		MachineBase.place_machine("SporeBed", cell)
		var plans: Array = Game.blueprints.duplicate()
		var suns: int = player.inv.count_of(IDs.I.COLLECTOR)
		player.inv.remove_id(IDs.I.COLLECTOR, suns)
		Game.blueprints.erase("COLLECTOR")
		line = String(_v._cargo_card(IDs.I.SPORE_FIBER, "")["detail"])
		ok("чертежа коллектора нет — сказано, где его взять", line.begins_with("%s: нужен чертёж" % DB.item_name(IDs.I.COLLECTOR))
				and line.contains(" · Нет белого луча"), line)
		Game.blueprints.append("COLLECTOR")   # у новичка он в стартовом наборе, у сценария — нет
		var card: Dictionary = _v._cargo_card(IDs.I.SPORE_FIBER, "")
		ok("грядка стоит без света, коллектора нет — «Нет белого луча», и из чего его сделать", _v._bed() != null
				and String(card["detail"]).begins_with("%s: " % DB.item_name(IDs.I.COLLECTOR))
				and String(card["detail"]).contains(" · Нет белого луча · "), str(card))
		_beam(cell)
		Game.blueprints = plans
		player.inv.add(IDs.I.COLLECTOR, suns)
		remove_machine(cell)
	player.inv.add(IDs.I.SPORE_BED, beds)


## От тёмной грядки до волокна — только словами карточки груза, без «?» (новичок, 24.12.2026).
func _beam(cell: Vector2i) -> void:
	var bed: SporeBed = _v._bed()
	var steps: Array = []
	var say: Callable = func() -> String:
		var card: Dictionary = _v._cargo_card(IDs.I.SPORE_FIBER, "")
		steps.append(card)
		return String(card["detail"])
	var kept: int = player.inv.count_of(IDs.I.COLLECTOR)
	player.inv.remove_id(IDs.I.COLLECTOR, kept)
	var need: Dictionary = ItemNotes.recipe_of(IDs.I.COLLECTOR)["in"]
	for id in need:
		player.inv.add(int(id), int(need[id]))
	var line: String = say.call()
	ok("сырьё есть — «Сделай лапками: коллектор», и тап откроет его рецепт", line.begins_with("Сделай лапками: коллектор ×1 · Нет белого луча")
			and int(steps.back().get("make", 0)) == IDs.I.COLLECTOR, line)
	for id in need:
		player.inv.remove_id(int(id), int(need[id]))
	player.inv.add(IDs.I.COLLECTOR, 1)
	line = say.call()
	ok("коллектор в рюкзаке — куда поставить", line.begins_with("Поставь коллектор у грядки · На уровне грядки, под открытым небом")
			and steps.back()["at"] == bed.global_position, line)
	player.inv.remove_id(IDs.I.COLLECTOR, 1)
	var at: Vector2i = cell + Vector2i.LEFT * 2
	var was: int = World.get_tile_v(at)
	World.set_tile(at.x, at.y, IDs.T.AIR)
	ok("коллектор поставлен", MachineBase.place_machine("Collector", at), str(at))
	var sun: Collector = World.machines.get(at) as Collector
	if sun != null:
		sun.sky_open = false
		line = say.call()
		ok("над ним крыша — открыть небо, стрелка к нему", line.begins_with("Открой небо над коллектором")
				and steps.back()["at"] == sun.global_position, line)
		sun.sky_open = true
		sun.dir = 2
		line = say.call()
		ok("смотрит мимо — повернуть и как", line.begins_with("Поверни коллектор к грядке · Правая кнопка мыши"), line)
		sun.dir = 0
		var time: float = Game.time_of_day
		Game.time_of_day = Balance.NIGHT_START + 0.02
		line = say.call()
		ok("ночью — подождать света", line.begins_with("%s: ночь: свет гаснет" % DB.item_name(IDs.I.SPORE_BED)), line)
		Game.time_of_day = time
		bed.lit = true
		line = say.call()
		ok("свет есть — «Грядка растёт под белым лучом»", line.begins_with("Грядка растёт под белым лучом"), line)
		bed.tray = 1
		line = say.call()
		ok("волокно готово — «Забери волокно» и стрелка к грядке", line.begins_with("Забери волокно: [E] у грядки")
				and steps.back()["at"] == bed.global_position, line)
		bed.tray = 0
		bed.lit = false
		remove_machine(at)
	World.set_tile(at.x, at.y, was)
	player.inv.add(IDs.I.COLLECTOR, kept)


## Карточка о строке item — на экран, как её показывает HUD.
func _show(item: int) -> void:
	_v.cargo_need = {item: 4}
	_v._cargo_goal = item
	_look()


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
