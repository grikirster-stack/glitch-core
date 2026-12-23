extends ScenarioBase
## Ноль очков в соревновании соседей — с причиной и первым шагом (ADR-034, #1516). По копии сохранения
## ребёнка (21.12.2026, день 10): он в ярмарке, рыбак у пустого пруда, три смены подряд ноль, а игра
## говорила «за смену 0 очк.» и звала к пруду «дай подрасти или покорми плодом».
##  * строка рассвета: дела нет — с чего начать; в Адском краю — прилавок и почта; удочка без
##    рыбака; рыбак у пустого пруда — как завести мальков; рыба есть, рыбок нет — журнал; зарплаты
##    съели выручку — сколько пришло и сколько ушло;
##  * рассвет говорит её игроку вместо «Итоги и вызовы…», смена с очками — прежняя строка;
##  * прилавок (жалоба ребёнка, 23.12.2026): продавал только из лап или ничего не продал — так и
##    сказано; продажа из сундука без продавца — в зачёт, из лап — нет;
##  * журнал, «Рыба»: пустой пруд — «выпусти двух рыбок», одна рыба — «дай подрасти»;
##  * «До обгона» считает своими делами: без прилавка и почты их рыбок не обещает; с прилавком —
##    считает и его;
##  * строки влезают в ленту на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")

var _uid: int = 0
var _row: int = 0
var _bx: int = 0


func run() -> void:
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	Game.time_of_day = 0.3
	var base: int = stand_in_corridor(1)
	_row = base - 1
	_bx = World.beacon_cell.x
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.waters_key = ""
	await wait(0.3)
	ok("дела ещё нет — с чего начать", _said([0, 0, 0, 0]).contains("Начни с удочки у пруда и копилки рядом"), _said([0, 0, 0, 0]))
	var biome: String = World.biome
	World.biome = Biomes.HELL
	ok("в Адском краю — прилавок и почта, к пруду не зовёт", _said([0, 0, 0, 0]).contains("рыбки с прилавка и почты")
			and not _said([0, 0, 0, 0]).contains("пруд"), _said([0, 0, 0, 0]))
	World.biome = biome
	ok("зарплаты съели выручку — сколько пришло и сколько ушло", _said([2, 1, 0, 4]).contains("рыбок в зачёт — 3, а зарплат — 4"),
			_said([2, 1, 0, 4]))
	_dig_pond(base, 6, 4)
	var pail: FishPail = put_machine("Pail", Vector2i(_bx + 3, _row), 0) as FishPail
	var rod: WorkRod = put_machine("Rod", Vector2i(_bx + 5, _row), 0) as WorkRod
	if pail == null or rod == null:
		ok("копилка и удочка поставлены", false)
		finish()
		return
	pail.stamp(player)
	rod.stamp(player)
	pail.fish = 10
	rod._look()
	ok("удочка без рыбака — расколдовать котика", _said([0, 0, 0, 0]).contains("нет рыбака"), _said([0, 0, 0, 0]))
	Workers.try_hire(player, rod.global_position)
	await wait(0.2)
	ok("рыбак у пустого пруда — как завести мальков", rod.worker > 0 and rod.fish_n == 0
			and _said([0, 0, 0, 0]).contains("нет рыбы") and _said([0, 0, 0, 0]).contains("двух рыбок"), _said([0, 0, 0, 0]))
	_journal(rod)
	await _dawns(rod)
	await _stall()
	_lanes()
	_fits()
	rod.worker = 0
	pail.fish = 0
	remove_machine(rod.cell)
	remove_machine(pail.cell)
	Game.workers_waiting.clear()
	Game.waters_key = ""
	Game.waters = []
	player.invuln = 0.0
	finish()


func _said(cash: Array) -> String:
	return Tr.shown(Fair.zero_line(_uid, cash))


## Журнал: строка о воде у удочки — пустой пруд и пруд с одной рыбой.
func _journal(rod: WorkRod) -> void:
	rod._look()
	var row: Dictionary = _water_row()
	ok("журнал у пустого пруда зовёт завести мальков, а не ждать", int(row.get("mark", -1)) == FarmBoard.Mark.ASK
			and String(row["text"]).contains("выпусти двух рыбок") and not String(row["text"]).contains("подрасти"), str(row.get("text")))
	rod.body()["fish"] = 1.2
	rod._look()
	row = _water_row()
	ok("одна рыба в пруду — «дай подрасти», как раньше", String(row.get("text", "")).contains("дай подрасти"), str(row.get("text")))
	ok("рыба есть, а рыбок нет — строка ведёт в журнал", _said([0, 0, 0, 0]).contains("в журнале хозяйства"), _said([0, 0, 0, 0]))
	rod.body()["fish"] = 0.0
	rod._look()


func _water_row() -> Dictionary:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["name"]) == Tr.s("Вода у удочки"):
				return row
	return {}


## Рассвет: ноль очков — причина; с очками — прежняя строка.
func _dawns(rod: WorkRod) -> void:
	ok("двор в соревновании", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	_dawn()   # разминка до рассвета очков не даёт
	rod._look()
	UI.hud.clear_notes()
	_dawn()
	await wait(0.1)
	ok("рассвет называет причину нуля", note_has("0 очк. за смену: в воде нет рыбы") and not note_has("Итоги и вызовы"),
			" | ".join(PackedStringArray(note_texts())))
	UI.hud.clear_notes()
	Game.fair.record(_uid, "fish", 2)
	_dawn()
	await wait(0.1)
	ok("смена с очками — прежняя строка", note_has("за смену 6 очк. Итоги и вызовы"), " | ".join(PackedStringArray(note_texts())))


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001, false)


## Прилавок без продавца: из сундука — в зачёт, из лап — нет, и ноль называет настоящую причину.
func _stall() -> void:
	var at: Vector2i = Vector2i(_bx + 9, _row)
	var shop: Stall = put_machine("Stall", at, 0) as Stall
	var box: Chest = put_machine("Chest", at + Vector2i.RIGHT, 0) as Chest
	if shop == null or box == null:
		ok("прилавок и сундук поставлены", false)
		return
	shop.stamp(player)
	Game.time_of_day = 0.3
	player.global_position = World.cell_to_world(at + Vector2i.LEFT)
	player.vel = Vector2.ZERO
	await wait(0.6)
	var hired: int = 0
	for m in World.machines.values():
		if m is WorkRod and int(m.worker) > 0:
			hired = int(m.worker)
			m.worker = 0
	ok("прилавок без единой продажи — положить заказ в сундук", _said([0, 0, 0, 0]).contains("прилавок ничего не продал"),
			_said([0, 0, 0, 0]))
	var before: int = int(Game.fair.view(player)["cash"][1])
	if player.inv.count_of(IDs.I.APPLE) == 0:
		player.inv.add(IDs.I.APPLE, 1)
	shop.queue.clear()
	shop._arrive(IDs.I.APPLE, 1, 2)
	shop.interact(player)
	var by_hand: int = int(Game.fair.view(player)["cash"][1])
	ok("продажа из лап в зачёт не идёт", Farm.stall_on(_uid, Game.day_number) == 2 and by_hand == before, str([Farm.stall_on(_uid, Game.day_number), before, by_hand]))
	Game.day_number += 1
	ok("ноль за смену: рыбки есть, но проданы из лап", _said([0, 0, 0, 0]).contains("рыбок с прилавка — 2, но проданы из лап"),
			_said([0, 0, 0, 0]))
	Game.day_number -= 1
	shop.queue.clear()
	Workplace.stow(box, IDs.I.APPLE, 1)
	var order: Dictionary = shop._arrive(IDs.I.APPLE, 1, 3)
	order["st"] = Stall.Cs.WAIT
	Game.fish_in_scenario = true
	shop._slow_t = 0.0
	shop._serve_t = 0.0
	await wait_until(func() -> bool: return int(order["st"]) == Stall.Cs.HAPPY, Balance.STALL_SERVE + 4.0)
	ok("покупатель взял товар из сундука сам, без продавца, — рыбки в зачёт", int(order["st"]) == Stall.Cs.HAPPY
			and int(Game.fair.view(player)["cash"][1]) == before + 3, "касса %s, покупатель %s, прилавок: %d, далеко %s" % [str(Game.fair.view(player)["cash"]), str(order), shop.why, str(shop.remote)])
	Game.fish_in_scenario = false
	remove_machine(shop.cell)
	remove_machine(box.cell)
	for m in World.machines.values():
		if m is WorkRod and hired > 0:
			m.worker = hired


## «До обгона»: прибавка — своими делами.
func _lanes() -> void:
	var focus: Array = ["Пруд", "Прилавок", "Почта"]
	var me: Dictionary = {"history": [0, 0, 0], "cash": [0, 0, 0, 0], "focus": 0, "phase": Fair.Phase.FREE, "invited": false}
	var far: Array[Dictionary] = [{"self": false, "count": 3, "score": 16}]
	var near: Array[Dictionary] = [{"self": false, "count": 3, "score": 3}]
	var line: String = FarmBoard._fair_rank_hint(me, far, focus, null, null)
	ok("один пруд соперника с 16 очками за смену не обгонит — рыбок с прилавка и почты не обещает",
			line.contains("Своими делами") and not line.contains("Прилавок") and not line.contains("Почта"), line)
	line = FarmBoard._fair_rank_hint(me, near, focus, null, null)
	ok("хватит пруда — прибавка только по нему", line.contains("Пруд +") and not line.contains("Прилавок"), line)
	me["cash"] = [0, 1, 0, 0]
	line = FarmBoard._fair_rank_hint(me, far, focus, null, null)
	ok("рыбки с прилавка сегодня уже пришли — он тоже в счёте", FarmBoard._fair_own_lanes(me["cash"], null, null)
			== Fair.POND_LANE | Fair.STALL_LANE and not line.contains("Почта"), line)


func _fits() -> void:
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	var lines: Array = [
		Fair.zero_line(_uid, [0, 0, 0, 0]),
		Fair.zero_line(_uid, [6, 6, 6, 18]),
		Fair.zero_line(-77, [0, 0, 0, 0]),
		Tr.word("Ярмарка · 0 очк. за смену: зачёт дают рыбки с прилавка и почты. Начни с них."),
		Tr.word("Ярмарка · 0 очк. за смену: у удочки нет рыбака. Расколдуй ночью котика — он будет ловить сам."),
		Tr.word("Ярмарка · 0 очк. за смену: рыбок не пришло. Что мешает — строки с «?» в журнале хозяйства."),
		Tr.word("Ярмарка · 0 очк. за смену: прилавок ничего не продал. Положи заказ в сундук рядом с ним."),
		Tr.pack("Ярмарка · 0 очк. за смену: рыбок с прилавка — %d, но проданы из лап. Клади товар в сундук рядом.", [24]),
	]
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for said in lines:
			var shown: String = Tr.shown(said)
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("строки переведены и влезают в ленту на шести языках", wide.is_empty(), " | ".join(wide))


## Пруд в полу коридора: w клеток в ширину, две в глубину, полный воды, рыбы в нём нет.
func _dig_pond(base: int, dx: int, w: int) -> void:
	for x in range(_bx + dx, _bx + dx + w):
		for y in [base, base + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
		World.set_tile(x, base + 2, IDs.T.STONE)
	for y in [base, base + 1]:
		World.set_tile(_bx + dx - 1, y, IDs.T.STONE)
		World.set_tile(_bx + dx + w, y, IDs.T.STONE)
