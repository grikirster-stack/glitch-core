extends ScenarioBase
## Карточка «Сейчас» ведёт хозяйство и рядом с грузом котолёта (FarmGoal.beside; docs/workers.md § 4,
## #1516). Запись игры ребёнка 23.12.2026: доску склада он поставил на первой минуте, и до конца вечера
## карточка вела только к грузу и к мастерской; копилку, сундук у корзины и прилавок нашёл сам.
##  * груз растёт — карточка о грузе, сколько бы ни прошло; стоит пять минут — постройка хозяйства,
##    через пять минут снова груз, потом другая постройка;
##  * брёвна ушли на доски — это груз не двигает, но и назад к началу счёта не отбрасывает;
##  * корзина без сундука и без работника ждёт своей очереди; работника позвали — карточка о сундуке
##    сразу, потом о копилке, потом снова о грузе;
##  * поручения жителей в новом мире уступают карточку так же, а собранное сначала отдают;
##  * мастерская (творческая) — хозяйство молчит;
##  * подсказка световой мастерской стоит на шаге пять минут — сворачивается и говорит об этом один
##    раз; «?» открывает её снова, со своими пятью минутами.

const BASKET_DX: int = -3
const CHEST_DX: int = -5
const PAIL_DX: int = -1

var _v: Voyage = null
var _hud: HUD = null
var _row: int = 0
var _bx: int = 0
var _board: Vector2i = Vector2i.ZERO
var _had: Dictionary = {}
var _seen_items: Dictionary = {}
var _time0: float = 0.0
var _terms: Array = []


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_v = Game.voyage
	_hud = UI.hud
	_time0 = Game.game_time
	_row = stand_in_corridor(2) - 1
	_bx = World.beacon_cell.x
	_board = Vector2i(_bx + 3, _row)
	Game.workers_waiting.clear()
	Game.farm.clear()
	_seen_items = player.inv.seen_items.duplicate()
	for id: int in [IDs.I.LOG, IDs.I.STONE, IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT, IDs.I.IRON_ORE,
			IDs.I.IRON_INGOT, IDs.I.CHEST, IDs.I.FISH_PAIL, IDs.I.WORK_ROD, IDs.I.STALL, IDs.I.FLOWER]:
		_had[id] = player.inv.count_of(id)
	_empty_bag()
	var stood: bool = MachineBase.place_machine("Storage", _board) \
			and MachineBase.place_machine("Chest", _board + Vector2i.RIGHT)
	_v._recount()
	ok("склад стоит, груз — для «Снега»", stood and _v.board_cell == _board and not _v.cargo_need.is_empty())
	_v._cargo_cheer()
	FarmGoal.reset()
	_terms = World.terminals.duplicate()
	_stall()
	_started()
	_guide()
	await _village()
	_cleanup()
	finish()


## Груз растёт — он и на карточке; стоит — постройка хозяйства и снова груз, по кругу.
func _stall() -> void:
	ok("склад начат — карточка о грузе", _cargo(), _seen())
	for i in 4:
		_pass(FarmGoal.KEEP_SEC - 60.0)
		player.inv.add(IDs.I.LOG, 1)
		_look()
	ok("груз растёт — двадцать минут карточка о нём", _cargo(), _seen())
	player.inv.remove_id(IDs.I.LOG, 3)
	_look()
	_pass(FarmGoal.KEEP_SEC - 60.0)
	player.inv.add(IDs.I.LOG, 2)
	ok("брёвна ушли на доски и вернулись — груз ещё не простоял своё", _cargo(), _seen())
	_pass(61.0)
	ok("груз стоит пять минут — карточка зовёт к удочке", _look() == IDs.I.WORK_ROD
			and _hud.tracker_title == "Хозяйство", _seen())
	player.inv.add(IDs.I.LOG, 3)
	ok("брёвна есть — медь: и грузу прибавка, но карточка не скачет", _look() == IDs.I.WORK_ROD
			and _hud.card_text == "Добудь медную руду", _seen())
	_pass(FarmGoal.KEEP_SEC - 1.0)
	ok("почти пять минут — ещё удочка", _look() == IDs.I.WORK_ROD, _seen())
	_pass(2.0)
	ok("не заинтересовала — снова груз", _cargo(), _seen())
	_pass(FarmGoal.KEEP_SEC - 1.0)
	ok("у груза снова свои пять минут", _cargo(), _seen())
	player.inv.mark_seen(IDs.I.STALL)
	_pass(2.0)
	_look()
	ok("потом — терминал в лагере", _hud.card_text == "Прочитай терминал", _seen())
	World.terminals.clear()
	ok("прочитаны — снова груз", _cargo(), _seen())
	_pass(FarmGoal.KEEP_SEC + 1.0)
	ok("потом — другая постройка: прилавок", _look() == IDs.I.STALL, _seen())
	Game.creative = true
	ok("в мастерской хозяйство молчит", FarmGoal.beside(player, "cargo", 0).is_empty())
	Game.creative = false
	_empty_bag()


## Корзина без сундука: без работника ждёт, с работником — сразу.
func _started() -> void:
	World.terminals.assign(_terms)
	FarmGoal.reset()
	var basket: Workplace = _place("Basket", BASKET_DX) as Workplace
	ok("корзина поставлена", basket != null)
	if basket == null:
		return
	# Сундук склада рядом корзине не сундук: он дальше WORK_CHEST_CELLS.
	ok("у корзины сундука нет", basket.linked_chest() == null, str(basket.cell))
	ok("работника нет — карточка о грузе", _cargo(), _seen())
	_pass(FarmGoal.KEEP_SEC + 1.0)
	ok("груз стоит — сначала начатое: корзина ждёт сундук", _look() == IDs.I.CHEST
			and _hud.tracker_title == "Корзина ждёт сундук", _seen())
	_pass(FarmGoal.KEEP_SEC + 1.0)
	ok("и сундук не заинтересовал — снова груз", _cargo(), _seen())
	FarmGoal.reset()
	ok("счёт заново — груз", _cargo(), _seen())
	basket.worker = 1
	ok("работника позвали — «Корзина ждёт сундук» сразу", _look() == IDs.I.CHEST
			and _hud.tracker_title == "Корзина ждёт сундук", _seen())
	_place("Chest", CHEST_DX)
	ok("сундук стоит — сразу копилка", _look() == IDs.I.FISH_PAIL
			and _hud.tracker_title == "Работники ждут копилку", _seen())
	_place("Pail", PAIL_DX)
	ok("всего хватает — снова груз", _cargo(), _seen())
	basket.worker = 0
	for dx: int in [BASKET_DX, CHEST_DX, PAIL_DX]:
		remove_machine(Vector2i(_bx + dx, _row))


## «Поставь панель у лагеря»: ребёнок задел «?», и подсказка простояла тридцать шесть минут.
func _guide() -> void:
	FarmGoal.reset()
	var said: Array = []
	var hear: Callable = func(text: String, _color: Color) -> void:
		said.append(text)
	Game.notification.connect(hear)
	_hud._on_guide_help()
	_guide_look()
	var step: String = _hud.card_text
	ok("«?» — на карточке шаг мастерской", step == _hud.guide_line and step != "" and not Game.help_hidden, step)
	_pass(HUD.GUIDE_KEEP_SEC - 1.0)
	_guide_look()
	ok("почти пять минут — шаг ещё на карточке", _hud.card_text == step and not Game.help_hidden, _seen())
	_pass(2.0)
	_guide_look()
	var rest: Array = said.filter(func(line: String) -> bool: return line.contains("«?»"))
	ok("пять минут на одном шаге — подсказка свернулась, карточка о грузе", Game.help_hidden and _cargo(), _seen())
	ok("о кнопке «?» сказано один раз", rest.size() == 1, str(said))
	_hud._on_guide_help()
	_guide_look()
	_pass(HUD.GUIDE_KEEP_SEC - 1.0)
	_guide_look()
	ok("открыл снова — снова пять минут", _hud.card_text == step and not Game.help_hidden, _seen())
	_hud._on_guide_hide()
	Game.notification.disconnect(hear)


## Новый мир: карточку держат поручения.
func _village() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.SNOW, seed0)
	await wait(0.2)
	_empty_bag()
	FarmGoal.reset()
	_look()
	var ask: Dictionary = _v._village_ask()
	var text: String = _hud.card_text
	ok("в новом мире карточка о поручениях", text.begins_with("Собери припасы") and not ask["ready"], _seen())
	_pass(FarmGoal.KEEP_SEC + 1.0)
	ok("поручения стоят — постройка хозяйства", _look() != IDs.I.NONE and _hud.tracker_title == "Хозяйство", _seen())
	player.inv.add(int(ask["item"]), int(ask["left"]))
	_look()
	ok("собрал на поручение — «Отнеси жителям»", _hud.card_text.begins_with("Отнеси жителям"), _seen())
	player.inv.remove_id(int(ask["item"]), int(ask["left"]))
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)


func _cargo() -> bool:
	_look()
	return _hud.card_text.begins_with("Собери груз · ")


func _look() -> int:
	_hud._compute_tracker()
	return _v.store_step


func _guide_look() -> void:
	_hud._note_guide_facts()
	_hud._compute_tracker()


func _pass(sec: float) -> void:
	Game.game_time += sec


func _seen() -> String:
	return "%s %d/%d · %s · %s" % [_hud.card_text, _hud.card_have, _hud.card_need, _hud.tracker_title, _hud.tracker_detail]


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	return m


func _empty_bag() -> void:
	for id in _had:
		var n: int = player.inv.count_of(id)
		if n > 0:
			player.inv.remove_id(id, n)


func _cleanup() -> void:
	for at: Vector2i in [_board, _board + Vector2i.RIGHT]:
		remove_machine(at)
	_v._recount()
	_empty_bag()
	for id in _had:
		if int(_had[id]) > 0:
			player.inv.add(id, int(_had[id]))
	player.inv.seen_items = _seen_items
	Game.game_time = _time0
	FarmGoal.reset()
	Game.workers_waiting.clear()
	_hud._compute_tracker()
	UI.hud.clear_notes()
	player.invuln = 0.0
