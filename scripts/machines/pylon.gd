class_name Pylon
extends MachineBase
## Опора канатки (docs/ski.md, пакет 2): решётчатая мачта в три клетки высотой, сверху —
## ролик каната. Канаты и гондолы ведёт World.cableway; здесь — мачта, E и луч.
##  * E с тросом в руке — натянуть канат к ближайшей опоре (до Balance.CABLE_RANGE клеток);
##  * E без троса — позвать гондолу этой линии к себе;
##  * луч (и тонкий луч огонька) в опору — автоматика всей линии: гондола ходит сама.

## Мачта занимает клетку опоры и две над ней: там должно быть пусто.
const MAST_CELLS: int = 3

## Луч бьёт в опору (на последнем перестроении луча).
var lit: bool = false
var _lit_now: bool = false


func _init() -> void:
	kind = "Pylon"
	z_index = 3
	beam_passer = true
	beam_logic = true


## Есть ли место под мачту: клетка опоры и две над ней — воздух без построек.
static func room_ok(c: Vector2i) -> bool:
	for k in MAST_CELLS:
		var cc: Vector2i = c - Vector2i(0, k)
		if not World.in_bounds(cc.x, cc.y) or World.get_tile_v(cc) != IDs.T.AIR:
			return false
		if k > 0 and World.machines.has(cc):
			return false
	return true


func beam_reset_inputs() -> void:
	if lit != _lit_now:
		lit = _lit_now
		queue_redraw()
		if World.cableway != null:
			World.cableway.queue_redraw()
	_lit_now = false


## Луч в опору гаснет в ней и включает автоматику линии.
func beam_pass(_in_dir: int, color: int) -> Array:
	if (color & 7) != 0:
		_lit_now = true
	return []


## E героя p (считает хост): с тросом — канат к ближайшей опоре, иначе — позвать гондолу.
func interact(p) -> void:
	var cw: Cableway = World.cableway
	if cw == null:
		return
	if p != null and p.inv.selected_stack().id == IDs.I.CABLE:
		_tie(p)
		return
	if cw.linked(cell).is_empty():
		_tell(p, Tr.word("К опоре не идёт канат: возьми трос в руку и нажми E — натянется к ближайшей опоре"))
		return
	# Гондола стоит у этой опоры, герой рядом с кабинкой: он садится сам
	# (Player._cabin_at_pylon решает у себя), звать и говорить нечего.
	var here: Dictionary = cw.cabin_on_line(cell)
	if p != null and not here.is_empty() and int(here["st"]) == Cableway.ST_STOP and cw.cabin_stop(here) == cell \
			and p.global_position.distance_to(cw.seat(here)) <= Player.PYLON_BOARD + 8.0:
		return
	_tell(p, cw.call_to(cell))
	sound_here("power", -12.0, 1.2)


## Натянуть канат к ближайшей опоре, потратив один трос героя p.
func _tie(p) -> void:
	var cw: Cableway = World.cableway
	var best: Dictionary = cw.best_link(cell)
	if not best.has("to"):
		var why: String = String(best.get("why", ""))
		_tell(p, why if why != "" else Tr.pack("Рядом нет второй опоры — поставь её не дальше %d клеток", [int(Balance.CABLE_RANGE)]))
		return
	var to: Vector2i = best["to"]
	cw.link(cell, to)
	p.inv.remove_id(IDs.I.CABLE, 1)
	var tiles: int = roundi(Cableway.station(cell).distance_to(Cableway.station(to)) / float(World.TILE))
	var length: String = Tr.join([tiles, Tr.plural(tiles, ["клетка", "клетки", "клеток"])], " ")
	_tell(p, Tr.pack("Канат натянут: %s. Теперь гондола — ПКМ ею у опоры", [length]) if cw.cabin_on_line(cell).is_empty()
			else Tr.pack("Канат натянут: %s", [length]))
	sound_here("place", -8.0, 0.8)


func _tell(p, text: String) -> void:
	if p != null and p.has_method("tell"):
		p.tell(text, Color(0.8, 0.92, 1.0))


## Подсказки опоры (все — в плашку ПК целиком: сценарий hint_fit).
const HINT_CABLE: String = "[E] — натянуть канат к ближайшей опоре"   # i18n: таблица
const HINT_BARE: String = "Опора без каната: [E] с тросом в лапе"   # i18n: таблица
const HINT_NO_CABIN: String = "Канат готов: ПКМ гондолой у опоры — повесить"   # i18n: таблица
const HINT_CALL: String = "[E] — позвать гондолу"   # i18n: таблица
const HINT_CALL_LIT: String = "[E] — позвать гондолу · луч: едет сама"   # i18n: таблица


## Гондола линии везёт груз what («уголь ×12 +8»): его и показываем. Коротко: с самым длинным
## именем вещи и хвостом « · [X] — забрать» строка должна войти в плашку ПК (сценарий hint_fit).
static func hint_cargo(what: String) -> String:
	return Tr.s("[E] — позвать · груз: %s") % what


func logic_hint() -> String:
	var cw: Cableway = World.cableway
	var who = Game.player
	if who != null and is_instance_valid(who) and who.inv.selected_stack().id == IDs.I.CABLE:
		return tr(HINT_CABLE)
	if cw == null or cw.linked(cell).is_empty():
		return tr(HINT_BARE)
	var cab: Dictionary = cw.cabin_on_line(cell)
	if cab.is_empty():
		return tr(HINT_NO_CABIN)
	if Cableway.cargo_count(cab) > 0:
		return hint_cargo(Cableway.cargo_brief(cab))
	return tr(HINT_CALL_LIT if lit else HINT_CALL)


## Сняли или сломали: канаты возвращаются тросом, гондолы — предметом.
func _on_destroyed() -> void:
	var cw: Cableway = World.cableway
	if cw == null or not Net.is_authority():
		return
	var dropped: Array = []
	var n: int = cw.unlink_all(cell, dropped)
	if n > 0:
		ItemEntity.drop(IDs.I.CABLE, n, global_position + Vector2(0.0, -4.0))
	for at in dropped:
		ItemEntity.drop(IDs.I.GONDOLA, 1, Vector2(at) + Vector2(0.0, -8.0))


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	if has_meta("icon"):
		_draw_icon()
		return
	var top: float = -36.0   # верх мачты = канат (Cableway.ATTACH от пола станции)
	var steel: Color = Color("#7E8CA4")
	var dark: Color = Color("#5E6B78")
	# Основание на полу клетки.
	draw_rect(Rect2(-6.0, 5.0, 12.0, 3.0), C_FRAME)
	draw_rect(Rect2(-6.0, 5.0, 12.0, 1.0), C_METAL_D)
	# Две стойки и раскосы-лесенка до верха.
	draw_rect(Rect2(-4.0, top + 2.0, 2.0, 5.0 - top - 2.0), steel)
	draw_rect(Rect2(2.0, top + 2.0, 2.0, 5.0 - top - 2.0), dark)
	var y: float = 2.0
	while y > top + 3.0:
		draw_rect(Rect2(-2.0, y, 4.0, 1.0), steel.lightened(0.15))
		y -= 5.0
	# Перекладина и ролик каната; жёлтая разметка; лампа автоматики.
	draw_rect(Rect2(-7.0, top, 14.0, 2.0), dark)
	draw_rect(Rect2(-2.0, top - 3.0, 4.0, 3.0), C_HAZARD)
	draw_rect(Rect2(-1.0, top - 2.0, 2.0, 1.0), C_FRAME)
	_draw_lamp(Vector2(0.0, top + 5.0), C_BIO if lit else C_SCREEN)


## Иконка (MachineIcons): та же мачта, уменьшенная в клетку.
func _draw_icon() -> void:
	var steel: Color = Color("#7E8CA4")
	var dark: Color = Color("#5E6B78")
	draw_rect(Rect2(-6.0, 6.0, 12.0, 2.0), C_FRAME)
	draw_rect(Rect2(-3.0, -4.0, 2.0, 10.0), steel)
	draw_rect(Rect2(1.0, -4.0, 2.0, 10.0), dark)
	for k in 3:
		draw_rect(Rect2(-1.0, -2.0 + float(k) * 3.0, 2.0, 1.0), steel.lightened(0.15))
	draw_rect(Rect2(-6.0, -6.0, 12.0, 2.0), dark)
	draw_rect(Rect2(-2.0, -8.0, 4.0, 2.0), C_HAZARD)
	draw_rect(Rect2(-8.0, -7.0, 16.0, 1.0), Color("#3A3F4A"))
