extends ScenarioBase
## Сосед растёт после проигранной вражды (#1516, ADR-034 «Соперник растёт»). Раньше Снежок и Ириска
## достраивались, только когда чей-то двор две смены подряд был впереди по среднему. Замер
## fair_yard_balance: двор с одним рыбаком и кормом набирает столько же, сколько Снежок (16,3 против
## 16,5), улов у обоих чередуется, и три раунда вражды попадали то на свои сильные смены, то на
## чужие — вызвал на смену позже, и три победы из трёх, а Снежок не рос: по среднему его не обгоняли.
##  * герой выиграл вражду 2–1, ни разу не пробыв впереди две смены подряд, — сосед растёт на том
##    же рассвете, строка «Снежок не сдаётся…» идёт следом за итогом вражды;
##  * строить негде (под чашей пруда камень) — отметка «проиграл» ждёт в книге двора и в файле мира;
##    камень убрали — растёт на следующем рассвете, отметка снята;
##  * вторая проигранная вражда — Снежок ставит почту, третья — вторую удочку со схемой; дальше расти некуда, ничего не ломается;
##  * проигранная героем вражда, ничья и мир соседа не растят;
##  * Ириска после проигранной вражды сажает сад, после второй — собирает заводную пекарню, дальше не растёт; кривую отметку из файла не берём.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
## Выручка смены по очкам: удочка, прилавок, почта, зарплаты (Fair.points; у Ириски 30 при любом деле).
const PAY: Dictionary = {0: [0, 0, 0, 0], 15: [4, 0, 0, 1], 18: [5, 0, 0, 1], 21: [6, 0, 0, 1],
		27: [6, 2, 0, 1], 30: [6, 3, 0, 1], 33: [6, 4, 0, 1]}
## Ириска ставит на прилавок или почту: с такой выручкой очки те же при любом её деле.
const IRISKA: Dictionary = {0: [0, 0, 0, 0], 18: [0, 3, 3, 2], 30: [0, 5, 5, 2]}

var _uid: int = 0
var _own: int = 0
var _saved: Dictionary = {}
var _lake: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.rivalry_pilot = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	ok("записался на ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	if Game.fair.view(player).is_empty():
		finish()
		return
	_own = Game.fair.view(player)["id"]
	_saved = Game.fair.save_state()
	_lake = Game.fair.sites.lots[Fair.ANGLER]
	var sites = Game.fair.sites
	ok("очки смен в замере", Fair.points(PAY[15], 0) == 15 and Fair.points(PAY[18], 0) == 18 and Fair.points(PAY[21], 0) == 21
			and Fair.points(PAY[27], 0) == 27 and Fair.points(PAY[30], 0) == 30 and Fair.points(PAY[33], 0) == 33
			and Fair.points(IRISKA[30], 1) == 30 and Fair.points(IRISKA[30], 2) == 30
			and Fair.points(IRISKA[18], 1) == 18 and Fair.points(IRISKA[18], 2) == 18)

	# --- Строить негде: проиграл, но под чашей камень.
	var block := _lake + Vector2i(6, Fair.Sites.FLOOR + 1)
	World.set_tile(block.x, block.y, IDs.T.STONE)
	_fixture(18)
	UI.hud.clear_notes()
	var behind: int = _feud_won(Fair.ANGLER, 18)
	ok("герой выиграл вражду у Снежка 2–1, не пробыв впереди две смены подряд", _flags() == 1 and behind < Fair.GROW_AFTER
			and note_has("Вражда выиграна!"), "подряд впереди %d" % behind)
	ok("под чашей камень — Снежок не строит, отметка «проиграл» ждёт в книге двора", sites.fisher_level() == 0
			and _book(Fair.ANGLER).get("beaten") == true and World.get_tile_v(block) == IDs.T.STONE
			and not note_has("Снежок не сдаётся"))
	var world: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("отметка — в файле мира: после загрузки та же", Save.apply(world) and _book(Fair.ANGLER).get("beaten") == true
			and sites.fisher_level() == 0)
	World.set_tile(block.x, block.y, IDs.T.AIR)
	UI.hud.clear_notes()
	_shift(18, 18)
	ok("камень убрали — на следующем рассвете Снежок углубил пруд, хотя впереди его никто не был",
			sites.fisher_level() == 1 and sites.pond_deep() and not _book(Fair.ANGLER).has("beaten")
			and note_has("Снежок не сдаётся: углубил пруд"), " | ".join(note_texts()))

	# --- Сразу: вторая проигранная вражда — почта на том же рассвете, строка следом за итогом.
	_fixture(18)
	UI.hud.clear_notes()
	behind = _feud_won(Fair.ANGLER, 18)
	var notes: Array = note_texts()
	var won_at: int = _note_index(notes, "Вражда выиграна!")
	var grew_at: int = _note_index(notes, "Снежок не сдаётся: поставил почту")
	ok("вторая проигранная вражда — Снежок ставит почту на том же рассвете", sites.fisher_level() == 2
			and behind < Fair.GROW_AFTER and not _book(Fair.ANGLER).has("beaten"), "шаг %d" % sites.fisher_level())
	ok("строка о росте идёт следом за итогом вражды", won_at >= 0 and grew_at > won_at, " | ".join(notes))
	_fixture(18)
	_feud_won(Fair.ANGLER, 18)
	ok("третья проигранная вражда — вторая удочка под световой схемой", sites.fisher_level() == 3)
	var machines: int = World.machines.size()
	_fixture(18)
	_feud_won(Fair.ANGLER, 18)
	_shift(18, 18)
	ok("выросшему до конца Снежку расти некуда: новых построек нет", sites.fisher_level() == 3
			and World.machines.size() == machines)

	# --- Не растят: проигранная героем вражда, ничья и мир.
	_fixture(30)
	_start_feud(Fair.MERCHANT)
	_shift(27, 30)
	_shift(33, 30)
	_shift(27, 30)
	ok("герой проиграл Ириске 1–2 — она не растёт, отметки нет", int(Game.fair.view(player)["result"]) == Fair.Result.LOST
			and not sites.shop_grown() and not _book(Fair.MERCHANT).has("beaten"))
	_fixture(30)
	_start_feud(Fair.MERCHANT)
	_shift(33, 30)
	ok("мир при счёте 1–0 — Ириска не растёт", Game.fair.command(player, Fair.Act.PEACE, Fair.MERCHANT)["ok"]
			and int(Game.fair.view(player)["result"]) == Fair.Result.PEACE and not _book(Fair.MERCHANT).has("beaten"))
	_shift(27, 30)
	ok("и на следующем рассвете сада нет", not sites.shop_grown())

	# --- Ириска после проигранной вражды сажает сад.
	_fixture(30)
	UI.hud.clear_notes()
	behind = _feud_won(Fair.MERCHANT, 30)
	ok("герой выиграл вражду у Ириски 2–1 — она сажает сад на том же рассвете", _flags() == 1 and sites.shop_grown()
			and behind < Fair.GROW_AFTER and note_has("Ириска не сдаётся"), "подряд впереди %d" % behind)
	_fixture(30)
	UI.hud.clear_notes()
	_feud_won(Fair.MERCHANT, 30)
	ok("вторая проигранная вражда — Ириска собирает заводную пекарню", sites.shop_level() == 2 and note_has("завела пекарню"),
			"шаг %d" % sites.shop_level())
	machines = World.machines.size()
	_fixture(30)
	_feud_won(Fair.MERCHANT, 30)
	_shift(30, 30)
	ok("выросшей до конца Ириске расти некуда", sites.shop_level() == 2 and World.machines.size() == machines)

	var book: Dictionary = _book(Fair.ANGLER).duplicate(true)
	var marked: Dictionary = book.duplicate(true)
	marked["beaten"] = true
	var broken: Dictionary = book.duplicate(true)
	broken["beaten"] = "да"
	ok("кривую отметку из файла не берём", Fair._valid(book) and Fair._valid(marked) and not Fair._valid(broken))
	# Строки о росте не оставляем следующим сценариям: fair_rival_grows ждёт, что их ещё не было.
	UI.hud.clear_notes()
	Workers.local_crew = []
	Game.fair.depart(player)
	player.invuln = 0.0
	finish()


## Вражда с соседом target, выигранная 2–1: победа, поражение, победа — на три очка выше, ниже и
## снова выше ровного счёта level, который держат оба соседа. Возвращает, сколько смен подряд сосед
## был позади по среднему к концу вражды (по прежнему правилу он рос при двух).
func _feud_won(target: int, level: int) -> int:
	_start_feud(target)
	_shift(level + 3, level)
	_shift(level - 3, level)
	var before: int = int(_book(target).get("behind", 0))
	_shift(level + 3, level)
	return before + 1


## Вызов, согласие и рассвет: вражда началась, первый раунд — следующая смена.
func _start_feud(target: int) -> void:
	Game.fair.command(player, Fair.Act.INVITE, target)
	Game.fair.command(player, Fair.Act.ACCEPT, target)
	var level: int = int(Game.fair.view(player)["history"].back())
	_shift(level, level)


## Ярмарка из записи при входе: у героя и обоих соседей по три ровные смены на level очков, все
## свободны, флажков нет; соседи сами не зовут (передышка у героя).
func _fixture(level: int) -> void:
	var fixture: Dictionary = _saved.duplicate(true)
	fixture["invited"] = []
	fixture["day"] = Game.day_number
	for yard in fixture["yards"]:
		yard["history"] = [level, level]
		yard["cash"] = [0, 0, 0, 0]
		yard["ready"] = true
		yard["phase"] = Fair.Phase.FREE
		yard["target"] = 0
		yard["rounds"] = 0
		yard["wins"] = 0
		yard["losses"] = 0
		yard["result"] = Fair.Result.NONE
		yard["flags"] = 0
		for key in ["best", "called", "beat", "drill", "behind", "beaten"]:
			yard.erase(key)
		yard["calm"] = Game.day_number + 1000
	Game.fair.restore(fixture)
	_shift(level, level)


## Смена: у героя mine очков, у обоих соседей — по level; и рассвет.
func _shift(mine: int, level: int) -> void:
	for row in [[_uid, PAY[mine]], [Fair.Sites.FISHER_UID, PAY[level]], [Fair.Sites.TRADER_UID, IRISKA[level]]]:
		var cash: Array = row[1]
		for lane in 4:
			if int(cash[lane]) > 0:
				Game.fair.record(row[0], Fair.LANES[lane], int(cash[lane]))
	Game.fair._yards[_own]["calm"] = Game.day_number + 1000
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


func _book(id: int) -> Dictionary:
	return Game.fair._yards[id]


func _flags() -> int:
	return int(Game.fair.view(player)["flags"])


func _note_index(notes: Array, part: String) -> int:
	for i in notes.size():
		if String(notes[i]).contains(part):
			return i
	return -1
