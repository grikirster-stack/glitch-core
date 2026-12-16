class_name BuildFx
extends Node2D
## Предпросмотр стройки (ADR-005 § 13): видно, что и куда встанет, ещё до клика.
##
##  * Призрак блока: в руке блок или машина (DB.item_place) — под курсором его
##    полупрозрачная иконка; рамка зелёная — сюда можно, красная — нельзя (занято,
##    далеко, мешает герой). Только мышь: на телефоне тап ставит сразу, а клетку
##    под пальцем и так обводит TouchControls. У призрака копилки — ещё и её будущая
##    зона (FishPail.draw_zone).
##  * Пунктир луча: у призрака горелки и коллектора — куда пойдёт луч (носик
##    новой постройки смотрит вправо). У уже стоящей, но не горящей горелки или
##    коллектора рядом с героем — тусклый «прицел» по носику: крути, пока пунктир
##    не упрётся куда надо, и только потом клади топливо. Работает и на телефоне.
##
## Узел лежит в корне вьюпорта, как рамка цели HUD: его трансформ — трансформ камеры.
## Перерисовка — только когда сменилась подпись (клетка, предмет, носики рядом).

## Клеток вокруг героя, где ищем стоящие горелки и коллекторы для «прицела».
const AIM_RADIUS: int = 6
## Насколько далеко рисуем пунктир, клеток (длина луча, Balance.BEAM_LEN).
const PREVIEW_LEN: int = 24
const C_OK: Color = Color(0.45, 1.0, 0.6)
const C_BAD: Color = Color(1.0, 0.4, 0.35)
const C_AIM: Color = Color(1.0, 0.92, 0.55)
## Досягаемость руки героя, px (Player.REACH; сам класс не трогаем — цикл зависимостей).
const REACH: float = 5.6 * 16.0
## Постройки с носиком: их луч можно показать заранее.
const EMITTERS: Array[String] = ["Burner", "Collector"]

var player = null   ## Player без типа — цикл зависимостей

var _sig: int = 0
## Что рисовать: {cell, item, ok} призрака (пусто — нет) и [[клетка, dir, яркость]] пунктиров.
var _ghost: Dictionary = {}
var _aims: Array = []


func _ready() -> void:
	z_index = 39
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	_collect()
	var s: int = hash([_ghost, _aims])
	if s != _sig:
		_sig = s
		queue_redraw()


func _collect() -> void:
	_ghost = {}
	_aims = []
	if player == null or not is_instance_valid(player) or bool(player.get("dead")) \
			or get_tree().paused or UI.blocking() or Game.state != Game.State.PLAYING or Game.editing:
		return   # в редакторе карты призрак блока рисует сам редактор (MapEditor)
	var here: Vector2i = World.world_to_cell(player.global_position)
	var hover: Vector2i = player.building_cell
	# Стоящие горелки и коллекторы, которые сейчас не светят, — тусклый прицел.
	for y in range(here.y - AIM_RADIUS, here.y + AIM_RADIUS + 1):
		for x in range(here.x - AIM_RADIUS, here.x + AIM_RADIUS + 1):
			var c: Vector2i = Vector2i(x, y)
			var m = World.machines.get(c)
			if m == null or not is_instance_valid(m) or not EMITTERS.has(String(m.kind)):
				continue
			if not (m.call("beam_emit") as Array).is_empty():
				continue
			_aims.append([c, int(m.dir), 1.0 if c == hover else 0.45])
	if UI.touch_on:
		return
	var stack = player.inv.selected_stack()
	if stack == null or stack.is_empty():
		return
	var place: String = DB.item_place(stack.id)
	if place == "" or World.machines.has(hover):
		return
	# Ведро не ставится: под курсором — рамка клетки, зелёная там, где оно сработает.
	if place.begins_with("bucket:") or place.begins_with("flask:"):   # и пустая склянка (#1058)
		_ghost = {"cell": hover, "item": 0, "ok": bool(player.call("can_bucket_at", hover)), "shape": -1}
		return
	# Шейпер (docs/ski.md): под курсором — контур формы, в которую превратится снег.
	if place.begins_with("shape:"):
		_ghost = {"cell": hover, "item": 0, "ok": bool(player.call("can_shape_at", hover)),
				"shape": DB.shape_next(World.get_tile_v(hover))}
		return
	var near: bool = World.cell_to_world(hover).distance_to(player.global_position) <= REACH
	var ok: bool = near and player.can_place_at(hover)
	_ghost = {"cell": hover, "item": int(stack.id), "ok": ok}
	if place == "machine:Burner" or place == "machine:Collector":
		_aims.append([hover, 0, 0.9 if ok else 0.35])


func _draw() -> void:
	var t: float = float(World.TILE)
	for a in _aims:
		_draw_aim(a[0], int(a[1]), float(a[2]))
	if _ghost.is_empty():
		return
	var cell: Vector2i = _ghost["cell"]
	var r: Rect2 = Rect2(Vector2(cell) * t, Vector2(t, t))
	var col: Color = C_OK if bool(_ghost["ok"]) else C_BAD
	if _ghost.has("shape"):
		var nxt: int = int(_ghost["shape"])
		if nxt >= 0:
			_draw_shape(r, DB.tile_slope(nxt), Color(1, 1, 1, 0.55 if bool(_ghost["ok"]) else 0.25))
		draw_rect(r.grow(1.0), Color(col, 0.9), false, 1.5)
		return
	var tex: ImageTexture = DB.item_texture(int(_ghost["item"]))
	if tex != null:
		draw_texture_rect(tex, r, false, Color(1, 1, 1, 0.55 if bool(_ghost["ok"]) else 0.3))
	draw_rect(r.grow(1.0), Color(col, 0.9), false, 1.5)
	# Копилка в лапе: вокруг призрака — её будущая зона (течёт по клеткам, FishPail.preview).
	# Зоны стоящих копилок в это время тоже горят (FishPail._zone_wanted): видно, где между
	# ними щель и куда дотечёт новая.
	if int(_ghost["item"]) == IDs.I.FISH_PAIL:
		FishPail.draw_zone(self, r.get_center(), FishPail.zone_shapes(FishPail.preview(cell), cell), col)


## Контур снежной формы в клетке r: блок, горка ◢ / ◣ или полублок.
func _draw_shape(r: Rect2, kind: int, c: Color) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	match kind:
		DB.SLOPE_R:
			pts = PackedVector2Array([r.end, Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y)])
		DB.SLOPE_L:
			pts = PackedVector2Array([Vector2(r.position.x, r.end.y), r.position, r.end])
		DB.SLOPE_HALF:
			pts = PackedVector2Array([Vector2(r.position.x, r.get_center().y), Vector2(r.end.x, r.get_center().y),
					r.end, Vector2(r.position.x, r.end.y)])
		_:
			pts = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	draw_colored_polygon(pts, c)


## Пунктир из носика: по клеткам воздуха, до первой твёрдой клетки или постройки.
## Упёрся в постройку — у неё уголок-метка: «луч придёт сюда».
func _draw_aim(from: Vector2i, dir: int, bright: float) -> void:
	var t: float = float(World.TILE)
	var step: Vector2i = Beams.DIR[dir & 7]
	var c: Vector2i = from
	for i in PREVIEW_LEN:
		c += step
		if World.machines.has(c):
			var hit: Rect2 = Rect2(Vector2(c) * t, Vector2(t, t)).grow(-2.0)
			draw_rect(hit, Color(C_AIM, 0.75 * bright), false, 1.5)
			return
		if World.get_tile_v(c) != IDs.T.AIR:
			return
		# Точка в центре клетки; дальние — тусклее, как сам луч.
		var fade: float = 1.0 - float(i) / float(PREVIEW_LEN) * 0.6
		var p: Vector2 = (Vector2(c) + Vector2(0.5, 0.5)) * t
		draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3, 3)), Color(C_AIM, 0.8 * bright * fade))
