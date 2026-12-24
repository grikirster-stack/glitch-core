class_name WorkLumber
extends Workplace
## Пенёк лесоруба (docs/workers.md § 3, этап 9 хозяйства): рабочее место лесоруба. Котик идёт к
## взрослому дереву не дальше LUMBER_REACH клеток, рубит его и тут же сажает на его месте
## семечко; брёвна, лишнее семечко и спелые плоды несёт в сундук рядом — в любой не дальше
## WORK_CHEST_CELLS клеток, где есть место. Росток вырастает за 200–260 с, поэтому роща даёт
## бревно раз в смену с дерева: больше брёвен — больше деревьев, а не лесорубов.
##
##   * Рубит всё, что рубит герой и что даёт брёвна: сакуру, яблоню, пальму, ёлочку, каучуковое
##     дерево, гигантский гриб (шляпки и брёвна). Кусты, колоски, гнёзда и деревья-опоры лиан —
##     нет.
##   * Срубленное дерево плодов не даёт, пока не вырастет: сад для корзины ставят дальше
##     LUMBER_REACH клеток от пенька. Это выбор хозяина — плоды или брёвна с этого места.
##   * Бревно заказано в ящике заказа рядом (OrderBox) — лесоруб рубит только под заказ: набрали,
##     сколько просили, — деревья стоят.
## До пенька брёвна добывал только герой: хозяйство не могло ни продать бревно и дверь, ни
## собрать заказ краёв на брёвна, ни построить себе новую тележку (стенд farm_factory).
## Считает хост; у клиента дерево становится ростком по списку растений (Msg.FLORA).

const C_WOOD: Color = Color("#A86E44")
const C_WOOD_D: Color = Color("#7A4A2C")
const C_WOOD_HI: Color = Color("#D8A66C")
const C_RING: Color = Color("#E8C48A")
const C_IRON: Color = Color("#C8D0DC")
const C_IRON_D: Color = Color("#7A8496")
const C_LOG: Color = Color("#B07A48")

var _plant_i: int = -1
## Что лесоруб несёт от дерева: [[предмет, сколько], …].
var _carry: Array = []
## Последний поиск (_tree) пропустил взрослое дерево: его брёвна заказаны рядом и уже набраны.
var _order_skip: bool = false
## Дерево, которое нашёл последний work_why (−1 — нет): ходка начинается с него же, без
## второго поиска.
var _found_i: int = -1


func _init() -> void:
	super()   # слушает луч
	kind = "Lumber"
	z_index = 3


func job_key() -> String:
	return "рубит деревья у пенька"   # i18n: таблица


func place_key() -> String:
	return "пенёк"   # i18n: таблица


## Дерево i, которое рубят, стоит в досягаемости пенька: смещение его клетки от пенька
## (Vector2i(9999, 9999) — нет: далеко, не дерево или его не рубят).
func _reach(i: int) -> Vector2i:
	var pl = World.plants[i]
	if pl == null or not is_instance_valid(pl):
		return Vector2i(9999, 9999)
	var dc: Vector2i = World.world_to_cell(pl.global_position) - cell
	if absi(dc.x) > Balance.LUMBER_REACH or absi(dc.y) > Balance.LUMBER_REACH or not Game.plant_fellable(i):
		return Vector2i(9999, 9999)
	return dc


## Пеньку нужен сундук рядом и дерево в досягаемости (оно может ещё расти).
func setup_word() -> String:
	if linked_chest() == null:
		return no_chest_word()
	for i in World.plants.size():
		if _reach(i).x != 9999:
			return ""
	return Tr.word("рядом нет деревьев")


## Ближайшее взрослое дерево не дальше LUMBER_REACH клеток (номер в World.plants; −1 — нет).
## Дерево, чьи брёвна заказаны в ящике заказа рядом и уже набраны, лесоруб не трогает. Дерево,
## чьей добыче рядом нет места, — только когда другого взрослого нет (как у корзины).
func _tree() -> int:
	_order_skip = false
	var full: Dictionary = {}   # что даёт ствол → заказ на это набран (на один поиск)
	var fits: Dictionary = {}   # что даёт ствол → рядом есть куда это положить (на один поиск)
	var best: int = -1
	var best_d: int = 1 << 30
	var best_fits: bool = false
	for i in plant_scan():
		var dc: Vector2i = _reach(i)
		if dc.x == 9999 or not bool(World.plants[i].call("grown")):
			continue
		var item: int = int(Game._plant_info(i).get("log_item", IDs.I.LOG))
		if not full.has(item):
			full[item] = order_left(item) == 0
			fits[item] = chest_for(item) != null
		if bool(full[item]):
			_order_skip = true
			continue
		var d: int = dc.x * dc.x + dc.y * dc.y
		var room: bool = bool(fits[item])
		if (room and not best_fits) or (room == best_fits and d < best_d):
			best_d = d
			best = i
			best_fits = room
	return best


## Сколько брёвен за смену даёт в среднем дерево вида info: срубленное растёт grow секунд, а
## смена — DAY_LENGTH. У гриба — брёвна ножки (extra): прилавок покупает их, а не шляпки.
static func logs_a_shift(info: Dictionary) -> float:
	var logs: int = int(info.get("logs", 0)) if int(info.get("log_item", IDs.I.LOG)) == IDs.I.LOG else 0
	for ex in info.get("extra", []):
		if int(ex[0]) == IDs.I.LOG:
			logs += int(ex[1])
	return float(logs) * minf(1.0, Balance.DAY_LENGTH / maxf(1.0, float(info.get("grow", 1.0))))


## Сколько брёвен стоит зарплата за смену: рыбку прилавок даёт за столько (Farm.GOODS).
static func pay_logs() -> float:
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.LOG:
			return float(Balance.WORKER_PAY) * float(g[1]) / float(g[2])
	return 0.0


## Сколько ещё таких же деревьев посадить, чтобы брёвна окупили рыбку за смену (0 — хватает
## или деревьев рядом нет вовсе: об этом скажет setup_word).
func trees_short() -> int:
	var logs: float = 0.0
	var trees: int = 0
	for i in World.plants.size():
		if _reach(i).x == 9999:
			continue
		logs += logs_a_shift(Game._plant_info(i))
		trees += 1
	if logs <= 0.0:
		return 0
	return ceili(maxf(0.0, pay_logs() - logs) / (logs / float(trees)))


## Роща мала: лесоруб работает, а рыбку свою не окупает. Бревно заказано в ящике рядом —
## рубит он не на продажу, и совет не нужен.
func advice() -> String:
	if order_left(IDs.I.LOG) >= 0:
		return ""
	var short: int = trees_short()
	return Tr.pack("роща мала и не окупает лесоруба — посади у пенька ещё деревьев: %d", [short]) if short > 0 else ""


## Счёт на бумаге: взрослых деревьев нет — через сколько секунд дорастёт первый росток в
## досягаемости.
func paper_wait() -> float:
	var best: float = INF
	var now: float = Game.game_time
	for i in plant_scan():
		if _reach(i).x == 9999:
			continue
		var pl = World.plants[i]
		var left: float = float(pl.born) + float(Game._plant_info(i)["grow"]) - now if float(pl.born) >= 0.0 else 0.0
		best = minf(best, maxf(0.0, left))
	return best


## Дело есть, когда рядом сундук с местом под брёвна и взрослое дерево.
func work_why() -> int:
	_found_i = -1
	if linked_chest() == null:
		return Why.NO_CHEST
	var i: int = _tree()
	_found_i = i
	if i < 0:
		# Взрослые деревья есть, но брёвна рядом заказали и уже набрали: заказ выполнен.
		return Why.DONE if _order_skip else Why.NOTHING
	if chest_for(int(Game._plant_info(i).get("log_item", IDs.I.LOG))) == null:
		return Why.CHEST_FULL
	return Why.NONE


func _not_ordered() -> bool:
	return _found_i >= 0 and order_left(int(Game._plant_info(_found_i).get("log_item", IDs.I.LOG))) < 0


func _start_trip() -> void:
	var w: int = work_why()
	if w != Why.NONE:
		_go(St.IDLE, w)
		return
	_plant_i = _found_i
	_carry = []
	# Цель — клетка у ствола: дерево стоит на земле, его точка — в твёрдой клетке под ним.
	var at: Vector2i = World.world_to_cell(World.plants[_plant_i].global_position)
	if World.is_solid_cell(at):
		at.y -= 1
	trip_cells = at - cell
	# Дерево — LUMBER_EVERY секунд; в обход стены дольше: клетка дороги — WORKER_STEP секунд.
	_leave(maxf(Balance.WORK_SHORT_JOB if Game.on_paper else Balance.LUMBER_EVERY, float(path_cells()) * 2.0 * Balance.WORKER_STEP))


## У дерева: срубить и посадить семечко (Game.plant_fell). Дерево успел срубить герой или оно
## ещё росток — лесоруб вернётся с пустыми лапами.
func _midway() -> void:
	_carry = Game.plant_fell(_plant_i)
	if not _carry.is_empty():
		_sound("mine", -10.0, 0.75)


## У пенька: брёвна, семечко и плоды — в сундуки рядом, ближние первыми.
func _finish_trip() -> void:
	_unload()


## Положить ношу: что не влезло или сундуки сняли — на землю у пенька. В счёт «за смену» идут
## брёвна (или шляпки гриба) — то, ради чего дерево рубили.
func _unload() -> void:
	if _carry.is_empty():
		return
	var logs: int = int(_carry[0][1])
	for row in _carry:
		var left: int = stow_near(int(row[0]), int(row[1]))
		if left > 0:
			put_out(int(row[0]), left, global_position + Vector2(0.0, -6.0))
	_carry = []
	_count(logs)


## Ходку прервали на обратном пути (ночь, нет рыбки за смену): ноша не пропадает.
func _go(s: int, w: int) -> void:
	if state == St.WORK and s != St.WORK and not _carry.is_empty() and Net.is_authority():
		_unload()
	super(s, w)


func _on_destroyed() -> void:
	if Net.is_authority():
		for row in _carry:
			put_out(int(row[0]), int(row[1]), global_position + Vector2(0.0, -6.0))
	_carry = []
	super()


func _why_word() -> String:
	if why == Why.NOTHING:
		return Tr.word("ждёт: деревья ещё растут")
	# Рядом только ящик заказа, а бревно в нём не заказано (или ящик забит): сундука нет.
	if why == Why.CHEST_FULL and only_order_boxes():
		return Tr.word("ждёт: ящик не берёт — поставь сундук рядом")
	return super()


func _work_word() -> String:
	return Tr.word("рубит дерево")


func count_text() -> String:
	return tr("брёвен за смену %d") % moved if moved > 0 else ""


func why_short() -> String:
	if state == St.IDLE and why == Why.NOTHING:
		return tr("деревья растут")
	if state == St.IDLE and why == Why.CHEST_FULL and only_order_boxes():
		return tr("ящик не берёт")
	return super()


func _draw() -> void:
	# Пенёк с годовыми кольцами на срезе и топор, воткнутый в него; в значке и после первой
	# ходки рядом лежит полено.
	draw_rect(Rect2(-6.0, 2.0, 12.0, 6.0), C_WOOD_D)
	draw_rect(Rect2(-5.0, 2.0, 10.0, 5.0), C_WOOD)
	draw_rect(Rect2(-7.0, 7.0, 3.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(4.0, 7.0, 3.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(-3.0, 3.0, 1.0, 4.0), C_WOOD_D)
	draw_rect(Rect2(2.0, 4.0, 1.0, 3.0), C_WOOD_D)
	draw_rect(Rect2(-6.0, 0.0, 12.0, 2.0), C_WOOD_HI)
	draw_rect(Rect2(-4.0, 0.0, 8.0, 1.0), C_RING)
	draw_rect(Rect2(-2.0, 1.0, 4.0, 1.0), C_RING)
	# Топор: топорище наискось, лезвие в срезе.
	for k in 6:
		draw_rect(Rect2(-1.0 + float(k), -1.0 - float(k), 2.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(-4.0, -3.0, 4.0, 3.0), C_IRON)
	draw_rect(Rect2(-4.0, -1.0, 4.0, 1.0), C_IRON_D)
	draw_rect(Rect2(-5.0, -2.0, 1.0, 2.0), C_IRON)
	if has_meta("icon") or moved > 0:
		draw_rect(Rect2(5.0, 5.0, 3.0, 3.0), C_LOG)
		draw_rect(Rect2(5.0, 5.0, 3.0, 1.0), C_WOOD_HI)
	if has_meta("icon"):
		return
	# Котик: у пенька или на дороге к дереву и обратно (на обратном пути — с бревном).
	var spot: Dictionary = worker_spot()
	_draw_worker(spot["at"], int(spot["face"]), C_LOG if _returning() and state == St.WORK else Color(0, 0, 0, 0))
