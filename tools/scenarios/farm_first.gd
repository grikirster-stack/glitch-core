extends ScenarioBase
## Карточка «Сейчас» предлагает начать хозяйство с удочки, если к складу игрок равнодушен
## (FarmGoal.first; docs/workers.md § 4, #1516). Игра ребёнка 21.12.2026: «Собери брёвна для склада»
## висела час, брёвна уходили на доски, а удочку — начало дохода рыбок — он нашёл сам на 41-й минуте.
##  * новый мир и почти пять минут — карточка о складе; пять минут без дела — «Хозяйство»: брёвна,
##    медь, «Сделай удочку», «Поставь удочку у озера» со стрелкой к рыбному озеру;
##  * рубит и тратит те же брёвна — это не дело; собрал больше, чем было, — склад получает своё время;
##  * сырьё удочки годится и складу: пока карточка ведёт к удочке, назад она из-за него не скачет;
##  * удочка простояла пять минут — снова склад, и так по кругу; доска склада сделана — «поставь её»;
##  * своё место уже есть, начатый склад, мастерская — удочку не предлагают.

const ROD_DX: int = 5
const BAG: Array = [IDs.I.LOG, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT, IDs.I.WORK_ROD, IDs.I.STORAGE]

var _row: int = 0
var _bx: int = 0
var _hud: HUD = null
var _had: Dictionary = {}
var _time0: float = 0.0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_hud = UI.hud
	_time0 = Game.game_time
	Game.workers_waiting.clear()
	Game.farm.clear()
	for id in BAG:
		_had[id] = player.inv.count_of(id)
	_empty_bag()
	FarmGoal.reset()
	await wait(0.3)
	_store_first()
	_rod_steps()
	_round()
	_not_now()
	_cleanup()
	finish()


## Склад держит карточку пять минут — и брёвна, потраченные на стройку, времени ему не прибавляют.
func _store_first() -> void:
	ok("новый мир — карточка о доске склада", _look() == IDs.I.STORAGE, _seen())
	player.inv.add(IDs.I.LOG, 4)
	_look()
	_pass(FarmGoal.KEEP_SEC - 60.0)
	player.inv.remove_id(IDs.I.LOG, 4)
	_look()
	player.inv.add(IDs.I.LOG, 3)
	ok("четыре минуты, брёвна ушли на доски — ещё склад", _look() == IDs.I.STORAGE, _seen())
	_pass(61.0)
	ok("пять минут без дела — карточка предлагает удочку", _look() == IDs.I.WORK_ROD
			and _hud.tracker_title == "Хозяйство", _seen())
	FarmGoal.reset()
	_look()
	_pass(FarmGoal.KEEP_SEC - 1.0)
	player.inv.add(IDs.I.LOG, 1)
	_look()
	_pass(2.0)
	ok("брёвен стало больше, чем было, — у склада снова пять минут", _look() == IDs.I.STORAGE, _seen())
	_empty_bag()


func _rod_steps() -> void:
	_bored()
	ok("рюкзак пуст — брёвна на удочку", _look() == IDs.I.WORK_ROD and _hud.card_text == "Собери брёвна"
			and _hud.card_have == 0 and _hud.card_need == 3, _seen())
	player.inv.add(IDs.I.LOG, 3)
	ok("брёвна есть — медь, назад к складу карточка не скачет", _look() == IDs.I.WORK_ROD
			and _hud.card_text == "Добудь медную руду" and _hud.card_need == 2, _seen())
	player.inv.add(IDs.I.COPPER_ORE, 2)
	ok("руда есть — слиток, рюкзак помечает рецепты", _look() == IDs.I.WORK_ROD and _hud.card_text == "Сделай медный слиток"
			and _hud.recipe_goals() == [IDs.I.COPPER_INGOT, IDs.I.WORK_ROD], "%s %s" % [_seen(), str(_hud.recipe_goals())])
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.COPPER_INGOT), null)
	ok("слиток есть — «Сделай удочку»", _look() == IDs.I.WORK_ROD and _hud.card_text == "Сделай удочку", _seen())
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.WORK_ROD), null)
	var lake: Vector2i = FarmGoal._fish_lake(Game.base_mark_cell())
	ok("удочка сделана — «Поставь удочку у озера», стрелка к рыбному озеру", player.inv.count_of(IDs.I.WORK_ROD) == 1
			and _look() == IDs.I.WORK_ROD and _hud.card_text == "Поставь удочку у озера" and lake.x >= 0
			and _hud.card_at == World.cell_to_world(lake) and not _hud.tracker_detail.is_empty(), "%s · озеро %s" % [_seen(), str(lake)])


## Пять минут удочке, пять складу — и снова удочка.
func _round() -> void:
	_pass(FarmGoal.KEEP_SEC - 1.0)
	ok("почти пять минут — ещё удочка", _look() == IDs.I.WORK_ROD, _seen())
	_pass(2.0)
	ok("удочка простояла своё — снова склад", _look() == IDs.I.STORAGE, _seen())
	_pass(FarmGoal.KEEP_SEC - 1.0)
	ok("у склада свои пять минут", _look() == IDs.I.STORAGE, _seen())
	_pass(2.0)
	ok("и снова удочка", _look() == IDs.I.WORK_ROD, _seen())
	player.inv.add(IDs.I.STORAGE, 1)
	ok("доска склада сделана — карточка о ней", _look() == IDs.I.STORAGE, _seen())
	_empty_bag()


func _not_now() -> void:
	_bored()
	ok("снова скучно — удочка", _look() == IDs.I.WORK_ROD, _seen())
	var creative: bool = Game.creative
	Game.creative = true
	ok("в мастерской удочку не предлагают", FarmGoal.first(player).is_empty())
	Game.creative = creative
	var v: Voyage = Game.voyage
	var board: Vector2i = v.board_cell
	v.board_cell = Vector2i(_bx, _row)
	_look()
	ok("склад начат — карточка о нём", _hud.tracker_title != "Хозяйство", _seen())
	v.board_cell = board
	var m: MachineBase = put_machine("Rod", Vector2i(_bx + ROD_DX, _row), 0)
	if m == null:
		return
	m.call("stamp", player)
	_look()
	ok("своя удочка стоит — начинать заново не зовут", FarmGoal.first(player).is_empty()
			and _hud.card_text != "Собери брёвна", _seen())
	remove_machine(Vector2i(_bx + ROD_DX, _row))


## Рюкзак пуст, склад простоял свои пять минут.
func _bored() -> void:
	_empty_bag()
	FarmGoal.reset()
	_look()
	_pass(FarmGoal.KEEP_SEC + 1.0)


func _pass(sec: float) -> void:
	Game.game_time += sec


## Пересчитать карточку и сказать, к чему она ведёт.
func _look() -> int:
	_hud._compute_tracker()
	return Game.voyage.store_step


func _seen() -> String:
	return "%s %d/%d · %s · %s" % [_hud.card_text, _hud.card_have, _hud.card_need, _hud.tracker_title, _hud.tracker_detail]


func _empty_bag() -> void:
	for id in BAG:
		var n: int = player.inv.count_of(id)
		if n > 0:
			player.inv.remove_id(id, n)


func _cleanup() -> void:
	_empty_bag()
	for id in _had:
		if int(_had[id]) > 0:
			player.inv.add(id, int(_had[id]))
	Game.game_time = _time0
	FarmGoal.reset()
	Game.workers_waiting.clear()
	_hud._compute_tracker()
	UI.hud.clear_notes()
	player.invuln = 0.0
