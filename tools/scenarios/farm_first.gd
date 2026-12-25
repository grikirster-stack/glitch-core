extends ScenarioBase
## Карточка «Сейчас» предлагает следующую постройку хозяйства, если к складу игрок равнодушен
## (FarmGoal.first; docs/workers.md § 4, #1516). Игра ребёнка 21.12.2026: «Собери брёвна для склада»
## висела час, брёвна уходили на доски, а удочку — начало дохода рыбок — он нашёл сам на 41-й минуте;
## с удочкой, корзиной и прилавком карточка снова звала только к складу.
##  * новый мир и почти пять минут — карточка о складе; пять минут без дела — «Хозяйство»: брёвна,
##    медь, «Сделай удочку», «Поставь удочку у озера» со стрелкой к рыбному озеру;
##  * рубит и тратит те же брёвна — это не дело; собрал больше, чем было, — склад получает своё время;
##  * сырьё удочки годится и складу: пока карточка ведёт к удочке, назад она из-за него не скачет;
##  * удочка простояла пять минут — снова склад, и так по кругу; доска склада сделана — «поставь её»;
##  * начатый склад, мастерская — ничего не предлагают;
##  * удочка стоит, жители ещё не знакомы — первое поручение: оно открывает рецепт прилавка (_meet);
##  * потом прилавок (цветы и брёвна), корзина у плодового дерева, почта (песок и стекло):
##    чего ещё нет и чей рецепт открыт; всё стоит — только склад; гостю удочку не предлагают;
##  * терминалы — после удочки: сперва два лагерных со стрелкой и названием чертежа, потом руины не
##    глубже червя; все чертежи выданы или читать нечего — очередь идёт дальше (_terminals);
##  * слова шагов переведены и не длиннее шести слов.

const ROD_DX: int = 5
const BAG: Array = [IDs.I.LOG, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT, IDs.I.WORK_ROD, IDs.I.STORAGE,
		IDs.I.FLOWER, IDs.I.IRON_ORE, IDs.I.IRON_INGOT, IDs.I.SAND, IDs.I.GLASS,
		IDs.I.STALL, IDs.I.WORK_BASKET, IDs.I.MAIL_PAD]

var _row: int = 0
var _bx: int = 0
var _hud: HUD = null
var _had: Dictionary = {}
var _time0: float = 0.0
## Рыбки прежних сценариев: с ними карточка звала бы к памятнику (CatStatue).
var _purse: int = 0
var _terms: Array = []
## Слова шагов, что показала карточка хозяйства: проверяются на всех языках.
var _texts: Dictionary = {}


func run() -> void:
	Game.fish_in_scenario = false
	_purse = Game.wallet()
	Profile.spend_fish(_purse, "", Game.fish_account())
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
	# О терминалах — _terminals; остальные шаги проверяются, когда читать уже нечего.
	_terms = World.terminals.duplicate()
	World.terminals.clear()
	_store_first()
	_rod_steps()
	_round()
	_not_now()
	_next_places()
	_guest()
	_terminals()
	_words()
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
	_look()
	ok("потом — другое дело: первое поручение жителя", _hud.tracker_title == "Жители ждут помощи", _seen())
	_pass(FarmGoal.KEEP_SEC + 1.0)
	_look()
	_pass(FarmGoal.KEEP_SEC + 1.0)
	ok("и по кругу снова удочка", _look() == IDs.I.WORK_ROD, _seen())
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


## Удочка стоит — предлагают то, чего ещё нет, по кругу; закрытый рецепт пропускают.
func _next_places() -> void:
	var village: Array = Game.village.duplicate(true)
	var seen: Dictionary = player.inv.seen_items.duplicate()
	for entry in Game.village:
		entry[0] = 0
	for id: int in [IDs.I.STALL, IDs.I.WORK_BASKET, IDs.I.MAIL_PAD]:
		player.inv.seen_items.erase(id)
	_bored()
	_look()
	_put("Rod", ROD_DX)
	_look()
	ok("удочка поставлена — снова склад, со своими пятью минутами", _look() == IDs.I.STORAGE, _seen())
	_pass(FarmGoal.KEEP_SEC + 1.0)
	_meet()
	ok("жители знакомы — прилавок сразу, сначала брёвна", _look() == IDs.I.STALL and _hud.card_text == "Собери брёвна"
			and _hud.card_need == 6 and _hud.tracker_title == "Хозяйство", _seen())
	player.inv.add(IDs.I.LOG, 6)
	ok("брёвна есть — цветы, стрелка к цветам", _look() == IDs.I.STALL and _hud.card_text == "Собери цветы"
			and _hud.card_need == 2 and _hud.card_at != Vector2.INF, _seen())
	player.inv.add(IDs.I.FLOWER, 2)
	ok("всё собрано — «Сделай прилавок»", _look() == IDs.I.STALL and _hud.card_text == "Сделай прилавок", _seen())
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.STALL), null)
	ok("«Поставь прилавок у базы», стрелка к базе", _look() == IDs.I.STALL and _hud.card_text == "Поставь прилавок у базы"
			and _hud.card_at == World.cell_to_world(Game.base_mark_cell()), _seen())
	player.inv.remove_id(IDs.I.STALL, 1)
	_put("Stall", ROD_DX + 3)
	ok("прилавок стоит — снова склад", _look() == IDs.I.STORAGE, _seen())
	# Прилавок побывал в лапах — открылась почта; котика-ниндзя ещё нет — корзину пропускаем.
	_pass(FarmGoal.KEEP_SEC + 1.0)
	ok("корзина закрыта — почтовая площадка", _look() == IDs.I.MAIL_PAD and _hud.card_text == "Добудь железную руду", _seen())
	player.inv.add(IDs.I.IRON_INGOT, 4)
	player.inv.add(IDs.I.COPPER_INGOT, 2)
	ok("слитки есть — песок", _look() == IDs.I.MAIL_PAD and _hud.card_text == "Добудь песок", _seen())
	player.inv.add(IDs.I.SAND, 8)
	ok("песок есть — «Сделай стекло»", _look() == IDs.I.MAIL_PAD and _hud.card_text == "Сделай стекло", _seen())
	player.inv.add(IDs.I.GLASS, 2)
	ok("«Сделай почтовую площадку»", _look() == IDs.I.MAIL_PAD and _hud.card_text == "Сделай почтовую площадку", _seen())
	player.inv.add(IDs.I.MAIL_PAD, 1)
	ok("«Поставь почтовую площадку у базы»", _look() == IDs.I.MAIL_PAD and _hud.card_text == "Поставь почтовую площадку у базы", _seen())
	_empty_bag()
	player.inv.mark_seen(IDs.I.WORK_BASKET)
	_look()
	_pass(FarmGoal.KEEP_SEC + 1.0)
	_look()
	_pass(FarmGoal.KEEP_SEC + 1.0)
	var tree: Plant = FarmGoal._fruit_tree()
	ok("почта не заинтересовала — по кругу корзина", tree != null and _look() == IDs.I.WORK_BASKET, _seen())
	player.inv.add(IDs.I.LOG, 2)
	player.inv.add(IDs.I.FLOWER, 3)
	ok("«Сделай корзину»", _look() == IDs.I.WORK_BASKET and _hud.card_text == "Сделай корзину", _seen())
	player.inv.add(IDs.I.WORK_BASKET, 1)
	ok("«Поставь корзину у деревьев», стрелка к плодовому дереву", _look() == IDs.I.WORK_BASKET
			and _hud.card_text == "Поставь корзину у деревьев" and tree != null and _hud.card_at == tree.reach_point(), _seen())
	_empty_bag()
	_put("Basket", ROD_DX + 6)
	put_machine("Chest", Vector2i(_bx + ROD_DX + 7, _row), 0)
	_put("Mail", ROD_DX + 10)
	FarmGoal.reset()
	_look()
	_pass(FarmGoal.KEEP_SEC + 1.0)
	ok("всё стоит — карточка о складе", _look() == IDs.I.STORAGE, _seen())
	for dx: int in [0, 3, 6, 7, 10]:
		remove_machine(Vector2i(_bx + ROD_DX + dx, _row))
	Game.village = village
	player.inv.seen_items = seen


## Рецепт прилавка открывает первое поручение жителя (журнал говорит то же) — карточка ведёт к нему:
## собрать, отнести. Не заинтересовало — снова склад.
func _meet() -> void:
	var stall: Dictionary = DB.find_recipe_for(IDs.I.STALL)
	var ask: Dictionary = Game.voyage._village_ask()
	var item: int = int(ask["item"])
	var had: int = player.inv.count_of(item)
	player.inv.remove_id(item, had)
	ask = Game.voyage._village_ask()
	item = int(ask["item"])
	_look()
	ok("прилавок закрыт — карточка о первом поручении жителя", not DB.recipe_unlocked(stall, player)
			and _hud.tracker_title == "Жители ждут помощи" and _hud.card_text.begins_with("Собери припасы")
			and _hud.tracker_detail.contains("Откроет рецепт прилавка") and _hud.card_need == int(ask["left"]), _seen())
	_pass(FarmGoal.KEEP_SEC + 1.0)
	ok("не заинтересовало — снова склад", _look() == IDs.I.STORAGE, _seen())
	_pass(FarmGoal.KEEP_SEC + 1.0)
	_look()
	ok("другого дела нет — снова поручение", _hud.tracker_title == "Жители ждут помощи", _seen())
	player.inv.add(item, int(ask["left"]))
	_look()
	var npc: Node2D = World.village_npcs[int(ask["who"])]
	ok("собрано — «Отнеси жителям», стрелка к нему и ради чего", _hud.card_text.begins_with("Отнеси жителям")
			and _hud.card_at == npc.get("home") and _hud.tracker_detail.contains("Откроет рецепт прилавка"), _seen())
	var gift: Dictionary = Village.reward(int(ask["who"]), 0)
	Game.village_talk(player, int(ask["who"]))
	player.inv.remove_id(int(gift["item"]), int(gift["count"]))
	player.inv.add(item, had)
	ok("поручение выполнено — рецепт прилавка открыт", DB.recipe_unlocked(stall, player))


## Гость сетевой игры: озёра знает хост — удочку не предлагают, прилавок — да.
func _guest() -> void:
	var village: Array = Game.village.duplicate(true)
	Game.village[0][0] = 1
	_empty_bag()
	var role: int = Net.role
	Net.role = Net.Role.CLIENT
	FarmGoal.reset()
	FarmGoal.first(player)
	_pass(FarmGoal.KEEP_SEC + 1.0)
	var step: Dictionary = FarmGoal.first(player)
	Net.role = role
	ok("гостю — сразу прилавок, без удочки", int(step.get("item", IDs.I.NONE)) == IDs.I.STALL, str(step))
	Game.village = village


## Терминалы в очереди: до сигнала к ним не вело ничего, и чертежи оставались непрочитанными.
func _terminals() -> void:
	var prints: PackedStringArray = Game.blueprints.duplicate()
	var done0: int = Game.tasks_done
	World.terminals.assign(_terms)
	_bored()
	ok("первая — всё ещё удочка", _look() == IDs.I.WORK_ROD, _seen())
	_pass(FarmGoal.KEEP_SEC + 1.0)
	_look()
	_pass(FarmGoal.KEEP_SEC + 1.0)
	var camp: Array = _terms.filter(func(cell: Vector2i) -> bool: return _chapter(cell) < Lore.BASE_TERMINALS)
	var shallow: Array = _terms.filter(func(cell: Vector2i) -> bool:
		return _chapter(cell) >= Lore.BASE_TERMINALS and FarmGoal._depth(cell) <= Balance.WORM_DEPTH)
	_look()
	ok("потом терминал лагеря: стрелка к нему и какой чертёж даст", camp.size() == Lore.BASE_TERMINALS and _reads(camp)
			and _hud.tracker_detail.contains(tr(DB.item_name(IDs.I.id_of(Game.next_blueprint_name())))), _seen())
	_texts[_hud.card_text] = true
	for cell: Vector2i in camp:
		_pass(FarmGoal.KEEP_SEC - 1.0)
		_look()
		ok("терминал ждёт свои пять минут", _reads(camp), _seen())
		_read(World.world_to_cell(_hud.card_at))
		_look()
	ok("оба прочитаны — снова склад", _look() == IDs.I.STORAGE, _seen())
	var ruin: Dictionary = FarmGoal._first_step(player, FarmGoal.RUIN_TERMINAL)
	ok("лагерные прочитаны — руина не глубже червя", (ruin.is_empty() and shallow.is_empty())
			or shallow.has(World.world_to_cell(ruin.get("at", Vector2.ZERO))), "%s · мелких %d" % [str(ruin), shallow.size()])
	World.terminals.assign(_terms.filter(func(cell: Vector2i) -> bool: return not camp.has(cell) and not shallow.has(cell)))
	ok("остались глубокие — карточка туда не зовёт", FarmGoal._first_step(player, FarmGoal.RUIN_TERMINAL).is_empty())
	World.terminals.assign(_terms)
	Game.blueprints = Game.blueprint_order().duplicate()
	ok("все чертежи выданы — терминалы не предлагает", FarmGoal._first_step(player, FarmGoal.CAMP_TERMINAL).is_empty())
	Game.blueprints = prints
	Game.tasks_done = done0


func _chapter(cell: Vector2i) -> int:
	return int(World.terminal_chapters.get(cell, -1))


func _reads(cells: Array) -> bool:
	return _hud.card_text == "Прочитай терминал" and _hud.tracker_title == "Терминал хранит чертёж" \
			and cells.has(World.world_to_cell(_hud.card_at))


## Прочитан: как в Player._read_terminal, без подарка на полу.
func _read(cell: Vector2i) -> void:
	World.terminals.erase(cell)
	Game.tasks_done += 1
	Game.give_next_blueprint()


func _put(kind: String, dx: int) -> void:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null:
		m.call("stamp", player)


## Слова шагов на всех языках: переведены и не длиннее шести слов.
func _words() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for key: String in _texts:
			var shown: String = tr(key)
			if shown.split(" ", false).size() > HUD.CARD_WORDS or (lang != "ru" and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("слова %d шагов переведены и влезают в карточку" % _texts.size(), bad.is_empty() and _texts.size() >= 14, " | ".join(bad))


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
	if _hud.tracker_title == "Хозяйство":
		_texts[_hud.card_text] = true
	return Game.voyage.store_step


func _seen() -> String:
	return "%s %d/%d · %s · %s" % [_hud.card_text, _hud.card_have, _hud.card_need, _hud.tracker_title, _hud.tracker_detail]


func _empty_bag() -> void:
	for id in BAG:
		var n: int = player.inv.count_of(id)
		if n > 0:
			player.inv.remove_id(id, n)


func _cleanup() -> void:
	Profile.add_fish(_purse, "", Game.fish_account())
	_empty_bag()
	for id in _had:
		if int(_had[id]) > 0:
			player.inv.add(id, int(_had[id]))
	Game.game_time = _time0
	World.terminals.assign(_terms)
	FarmGoal.reset()
	Game.workers_waiting.clear()
	_hud._compute_tracker()
	UI.hud.clear_notes()
	player.invuln = 0.0
