extends ScenarioBase
## Карточка «Сейчас» доводит свой пруд до рыбы (FarmGoal; docs/workers.md § 4, #1516). Игра ребёнка
## 21.12.2026: пруд выкопан и налит, удочка стоит, рыбак нанят — а рыбы нет, и откуда её взять, он не
## понял. Слова у удочки были, дороги не было.
##  * ведра нет — руда, слитки, «Сделай ведро»; ведро есть — «Зачерпни ведро воды», стрелка к озеру;
##  * вода в ведре, свободной удочки у озера нет — брёвна, слиток, «Сделай удочку», «Поставь удочку у
##    озера»; удочка у рыбной воды стоит — «Поймай рыбку в ведро», стрелка к ней;
##  * рыбка в ведре — «Выпусти рыбку в пруд»; выпустил одну — карточка ведёт ко второй; две — всё;
##  * две рыбки в кошельке или в копилке — «Выпусти двух рыбок у удочки»: ведро ни к чему;
##  * пять минут на месте — снова склад; дикое озеро, чужая удочка и пруд, выловленный до последней
##    рыбки, — карточка не о пруде;
##  * слова шагов на шести языках влезают в карточку.

const ROD_DX: int = 5
const POND_DX: int = 6
const FAR_ROD_DX: int = 13
const FAR_DX: int = 14
const POND_W: int = 3
const BAG: Array = [IDs.I.LOG, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT, IDs.I.BUCKET, IDs.I.BUCKET_WATER,
		IDs.I.BUCKET_FISH, IDs.I.WORK_ROD]

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _hud: HUD = null
var _had: Dictionary = {}
var _time0: float = 0.0
var _texts: Dictionary = {}
var _purse: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_hud = UI.hud
	_time0 = Game.game_time
	Game.workers_waiting.clear()
	Game.farm.clear()
	for id in BAG:
		_had[id] = player.inv.count_of(id)
	_empty_bag()
	FarmGoal.reset()
	Game.waters_key = ""
	Fishery.ensure()
	await wait(0.3)
	ok("пруда нет — карточка о доске склада", _look() == "Собери брёвна для склада" or Game.voyage.store_step == IDs.I.STORAGE, _seen())
	_dig(POND_DX)
	var rod: WorkRod = _place(ROD_DX)
	if rod == null:
		_cleanup()
		finish()
		return
	rod._look()
	_ready_fish(rod)
	ok("пруд налит, рыбы нет", rod.fish_cap > 0 and rod.fish_n == 0, "рыб %d из %d" % [rod.fish_n, rod.fish_cap])
	_bucket()
	_rod()
	await _fry(rod)
	_limit(rod)
	_not_ours(rod)
	_words()
	_cleanup()
	finish()


## Рыбки есть в кошельке — ведро и озеро ни к чему: карточка ведёт к удочке, E выпускает двух.
## Дальше сценарий идёт без рыбок: дорога с ведром.
func _ready_fish(rod: WorkRod) -> void:
	_purse = Game.wallet()
	if _purse > 0:
		Profile.spend_fish(_purse, "", Game.fish_account())
	Profile.add_fish(Balance.FISH_RESTOCK, "", Game.fish_account())
	ok("рыбки есть — «Выпусти двух рыбок у удочки», стрелка к ней", _look() == "Выпусти двух рыбок у удочки"
			and _hud.tracker_title == "Пруд ждёт мальков" and _hud.card_at == World.cell_to_world(rod.cell), _seen())
	Profile.spend_fish(Game.wallet(), "", Game.fish_account())
	FarmGoal.reset()


## Ведро: руда → слитки → сделать; потом вода.
func _bucket() -> void:
	ok("пруд пуст, ведра нет — сначала медная руда", _look() == "Добудь медную руду" and _hud.tracker_title == "Пруд ждёт мальков"
			and _hud.card_need == 4 and Game.voyage.store_step == IDs.I.BUCKET, _seen())
	player.inv.add(IDs.I.COPPER_ORE, 4)
	ok("руды хватает — слитки", _look() == "Сделай медный слиток" and _hud.recipe_goals() == [IDs.I.COPPER_INGOT, IDs.I.BUCKET], _seen())
	for i in 2:
		InvOps.do_craft(player, DB.find_recipe_for(IDs.I.COPPER_INGOT), null)
	ok("два слитка — «Сделай ведро», рецепт помечен", _look() == "Сделай ведро" and _hud.recipe_goals() == [IDs.I.BUCKET], _seen())
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.BUCKET), null)
	var lake: Vector2i = FarmGoal._fish_lake(Vector2i(_bx + POND_DX, _base))
	ok("ведро есть — «Зачерпни ведро воды», стрелка к рыбному озеру", player.inv.count_of(IDs.I.BUCKET) == 1
			and _look() == "Зачерпни ведро воды" and lake.x >= 0 and _hud.card_at == World.cell_to_world(lake)
			and _hud.recipe_goals().is_empty(), "%s · озеро %s" % [_seen(), str(lake)])
	player.inv.remove_id(IDs.I.BUCKET, 1)
	player.inv.add(IDs.I.BUCKET_WATER, 1)


## Вода в ведре, а удочка одна, и та у пустого пруда: вторую — к озеру.
func _rod() -> void:
	ok("удочки у озера нет — брёвна на неё", _look() == "Собери брёвна" and _hud.card_have == 0 and _hud.card_need == 3
			and Game.voyage.store_step == IDs.I.WORK_ROD, _seen())
	player.inv.add(IDs.I.LOG, 3)
	ok("брёвна есть — медь", _look() == "Добудь медную руду" and _hud.card_need == 2, _seen())
	player.inv.add(IDs.I.COPPER_INGOT, 1)
	ok("всё есть — «Сделай удочку»", _look() == "Сделай удочку" and _hud.recipe_goals() == [IDs.I.WORK_ROD], _seen())
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.WORK_ROD), null)
	ok("удочка в рюкзаке — «Поставь удочку у озера»", player.inv.count_of(IDs.I.WORK_ROD) == 1
			and _look() == "Поставь удочку у озера" and _hud.card_at != Vector2.INF, _seen())
	player.inv.remove_id(IDs.I.WORK_ROD, 1)


## Рыбка ловится в ведро у другой воды и едет в пруд — дважды.
func _fry(rod: WorkRod) -> void:
	_dig(FAR_DX)
	var far: WorkRod = _place(FAR_ROD_DX)
	if far == null:
		return
	far._look()
	far.body()["fish"] = 3.0
	far._look()
	ok("у второй воды рыба есть", far.fish_n == 3 and far.pond_anchor != rod.pond_anchor, "рыб %d" % far.fish_n)
	for k in 2:
		if k == 1:
			ok("одна рыбка в пруду — карточка ведёт ко второй", _look() == "Зачерпни ведро воды"
					and _hud.tracker_title == "Пруд ждёт мальков", _seen())
			player.inv.remove_id(IDs.I.BUCKET, player.inv.count_of(IDs.I.BUCKET))
			player.inv.add(IDs.I.BUCKET_WATER, 1)
			far.body()["fish"] = 3.0
			far._look()
		ok("вода в ведре — «Поймай рыбку в ведро» %d из 2, стрелка к удочке" % k, _look() == "Поймай рыбку в ведро"
				and _hud.card_have == k and _hud.card_need == 2 and _hud.card_at == World.cell_to_world(far.cell), _seen())
		player.global_position = World.cell_to_world(far.cell)
		player.inv.selected = slot_of(IDs.I.BUCKET_WATER)
		far.interact(player)
		far.cast = WorkRod.Cast.BITE
		far.interact(player)
		ok("рыбка в ведре — «Выпусти рыбку в пруд», стрелка к воде", player.inv.count_of(IDs.I.BUCKET_FISH) == 1
				and _look() == "Выпусти рыбку в пруд" and _hud.card_at == World.cell_to_world(rod.cell + rod.water), _seen())
		player.global_position = World.cell_to_world(rod.cell)
		player.inv.selected = slot_of(IDs.I.BUCKET_FISH)
		player._use_bucket(rod.cell + rod.water, IDs.I.BUCKET_FISH)
		rod._look()
	ok("две рыбки в пруду — снова доска склада", rod.fish_n == 2 and _look() != "" and Game.voyage.store_step == IDs.I.STORAGE,
			"рыб %d · %s" % [rod.fish_n, _seen()])
	rod.body()["fish"] = 1.0
	rod._look()
	_look()
	ok("выловлен до последней — рыба растёт сама, карточка не о пруде", rod.fish_n == 1 and Game.voyage.store_step == IDs.I.STORAGE, _seen())
	remove_machine(far.cell)
	_empty_bag()
	await wait(0.1)


func _limit(rod: WorkRod) -> void:
	_dry(rod)
	FarmGoal.reset()
	_look()
	Game.game_time += FarmGoal.KEEP_SEC - 1.0
	_look()
	ok("почти пять минут — карточка ещё о пруде", _hud.tracker_title == "Пруд ждёт мальков", _seen())
	Game.game_time += 2.0
	_look()
	ok("пять минут без дела — снова доска склада", Game.voyage.store_step == IDs.I.STORAGE, _seen())
	player.inv.add(IDs.I.COPPER_ORE, 1)
	_look()
	ok("накопал руды — карточка снова о пруде", _hud.tracker_title == "Пруд ждёт мальков" and _hud.card_have == 1, _seen())
	_empty_bag()
	FarmGoal.reset()


func _not_ours(rod: WorkRod) -> void:
	_dry(rod)
	var uid: int = rod.owner_uid
	rod.owner_uid = uid + 77
	_look()
	ok("удочка чужая — карточка о складе", Game.voyage.store_step == IDs.I.STORAGE, _seen())
	rod.owner_uid = uid
	World.lakes.append([_bx + POND_DX, POND_W, _base, 2])
	_look()
	ok("дикое озеро карточка не заселяет", Game.voyage.store_step == IDs.I.STORAGE, _seen())
	World.lakes.pop_back()
	_look()
	ok("свой пустой пруд — снова о нём", _hud.tracker_title == "Пруд ждёт мальков", _seen())


## Слова шагов, что показала карточка, на всех языках: переведены и не длиннее шести слов.
func _words() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for key: String in _texts:
			var shown: String = tr(key)
			if shown.split(" ", false).size() > HUD.CARD_WORDS or (lang != "ru" and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
		var title: String = tr("Пруд ждёт мальков")
		if lang != "ru" and has_cyrillic(title):
			bad.append("%s: %s" % [lang, title])
	Tr.set_language(language, false)
	ok("слова %d шагов переведены и влезают в карточку" % _texts.size(), bad.is_empty() and _texts.size() >= 9, " | ".join(bad))


## Пересчитать карточку: её текст.
func _look() -> String:
	_hud._compute_tracker()
	if _hud.tracker_title == "Пруд ждёт мальков":
		_texts[_hud.card_text] = true
	return _hud.card_text


func _seen() -> String:
	return "%s %d/%d · %s · %s" % [_hud.card_text, _hud.card_have, _hud.card_need, _hud.tracker_title, _hud.tracker_detail]


## Пруд у удочки снова пуст.
func _dry(rod: WorkRod) -> void:
	rod.body()["fish"] = 0.0
	rod._look()


func _place(dx: int) -> WorkRod:
	var m: MachineBase = put_machine("Rod", Vector2i(_bx + dx, _row), 0)
	if m != null:
		m.call("stamp", player)
	return m as WorkRod


## Яма в полу коридора: POND_W клеток в ширину, две в глубину, полная воды.
func _dig(dx: int) -> void:
	for x in range(_bx + dx, _bx + dx + POND_W):
		for y in [_base, _base + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
		World.set_tile(x, _base + 2, IDs.T.STONE)
	for y in [_base, _base + 1]:
		World.set_tile(_bx + dx - 1, y, IDs.T.STONE)
		World.set_tile(_bx + dx + POND_W, y, IDs.T.STONE)


func _empty_bag() -> void:
	for id in BAG:
		var n: int = player.inv.count_of(id)
		if n > 0:
			player.inv.remove_id(id, n)


func _cleanup() -> void:
	for dx in [ROD_DX, FAR_ROD_DX]:
		if World.machines.has(Vector2i(_bx + dx, _row)):
			remove_machine(Vector2i(_bx + dx, _row))
	for dx in [POND_DX, FAR_DX]:
		for x in range(_bx + dx - 2, _bx + dx + POND_W + 2):
			for y in [_row, _base, _base + 1]:
				if World.get_tile(x, y) == IDs.T.WATER:
					World.set_fluid(Vector2i(x, y), 0)
	_empty_bag()
	for id in _had:
		if int(_had[id]) > 0:
			player.inv.add(id, int(_had[id]))
	if _purse > 0:
		Profile.add_fish(_purse, "", Game.fish_account())
	Game.game_time = _time0
	FarmGoal.reset()
	Game.workers_waiting.clear()
	Game.waters_key = ""
	Game.waters = []
	_hud._compute_tracker()
	UI.hud.clear_notes()
	player.invuln = 0.0
