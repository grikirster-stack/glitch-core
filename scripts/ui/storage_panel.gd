class_name StoragePanel
extends Control
## Окно склада (E у доски склада; docs/rocket.md). Крупно и по-детски:
##   * куда летим — ◀ биом ▶ (только открытые) и что там;
##   * список груза: картинка, имя, «12 / 30» и полоска; собрано — зелёная галочка;
##   * внизу — большая кнопка «ПОСТРОИТЬ КОТОЛЁТ», когда всё собрано, иначе — подсказка,
##     куда класть (сундуки не дальше 8 клеток от доски).
## Состояние — из Game.voyage (у клиента — кадр ROCKET), кнопки — команды Voyage.
## Открытое окно блокирует ввод в мир, как инвентарь (UI.blocking()).

const W: float = 560.0
const H: float = 500.0
const ROW: float = 38.0
const ICON: float = 30.0
const C_BG: Color = Color(0.07, 0.08, 0.11, 0.96)
const C_EDGE: Color = Color(0.95, 0.62, 0.32, 0.9)
const C_TEXT: Color = Color(0.96, 0.93, 0.85)
const C_DIM: Color = Color(0.62, 0.64, 0.7)
const C_OK: Color = Color(0.45, 0.9, 0.5)
const C_BAR: Color = Color(0.95, 0.75, 0.3)
const C_BTN: Color = Color(0.85, 0.32, 0.24)
const C_BTN_OFF: Color = Color(0.3, 0.3, 0.34)

var player = null
## Строка обратной связи под кнопкой (почему нельзя, что вышло).
var note: String = ""
var _note_t: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func open(p) -> void:
	player = p
	note = ""
	visible = true
	if Game.voyage != null and not Game.voyage.changed.is_connected(queue_redraw):
		Game.voyage.changed.connect(queue_redraw)
	queue_redraw()


func close() -> void:
	visible = false


func _process(delta: float) -> void:
	if not visible:
		return
	if _note_t > 0.0:
		_note_t -= delta
		if _note_t <= 0.0:
			note = ""
	# Отошёл от доски или доски нет — окно само закрывается.
	var v = Game.voyage
	if v == null or player == null or not is_instance_valid(player) or v.board_cell.x < 0 \
			or World.cell_to_world(v.board_cell).distance_to(player.global_position) > 90.0:
		close()
		return
	queue_redraw()


func _o() -> Vector2:
	return Vector2((size.x - W) * 0.5, (size.y - H) * 0.5)


func close_rect() -> Rect2:
	return Rect2(_o() + Vector2(W - 44.0, 8.0), Vector2(36.0, 36.0))


func prev_rect() -> Rect2:
	return Rect2(_o() + Vector2(16.0, 52.0), Vector2(44.0, 40.0))


func next_rect() -> Rect2:
	return Rect2(_o() + Vector2(W - 60.0, 52.0), Vector2(44.0, 40.0))


func build_rect() -> Rect2:
	return Rect2(_o() + Vector2(90.0, H - 76.0), Vector2(W - 180.0, 50.0))


func _gui_input(event: InputEvent) -> void:
	var pos: Vector2 = Vector2.INF
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		pos = (event as InputEventMouseButton).position
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		pos = (event as InputEventScreenTouch).position
	if pos != Vector2.INF:
		click(pos)
		accept_event()


## Клик или тап по окну (сценарии зовут напрямую).
func click(pos: Vector2) -> void:
	var v = Game.voyage
	if v == null:
		return
	if close_rect().has_point(pos):
		close()
		return
	if prev_rect().has_point(pos) or next_rect().has_point(pos):
		var b: String = v.cycle_target(-1 if prev_rect().has_point(pos) else 1)
		if b != "":
			_say(v.pick_target(player, b))
		Sfx.play("pickup", -12.0, 1.2)
		return
	if build_rect().has_point(pos):
		build()


## Кнопка «Построить котолёт».
func build() -> void:
	var v = Game.voyage
	if v == null:
		return
	var said: String = v.build_rocket(player)
	if said == "" and Net.is_authority() and v.is_loaded():
		close()
		return
	_say(said)


func _say(s: String) -> void:
	if s == "":
		return
	note = s
	_note_t = 4.0
	queue_redraw()


func _draw() -> void:
	var v = Game.voyage
	if v == null:
		return
	var o: Vector2 = _o()
	var font: Font = ThemeDB.fallback_font
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	draw_rect(Rect2(o, Vector2(W, H)), C_BG)
	draw_rect(Rect2(o, Vector2(W, H)), C_EDGE, false, 2.0)
	draw_string(font, o + Vector2(16, 32), "СКЛАД — груз для котолёта", HORIZONTAL_ALIGNMENT_LEFT, -1,
			UI.FONT["title"] - 6, C_TEXT)
	var cr: Rect2 = close_rect()
	draw_rect(cr, Color(0.16, 0.14, 0.12))
	draw_rect(cr, C_EDGE, false, 1.0)
	draw_line(cr.position + Vector2(10, 10), cr.end - Vector2(10, 10), C_TEXT, 3.0)
	draw_line(Vector2(cr.end.x - 10, cr.position.y + 10), Vector2(cr.position.x + 10, cr.end.y - 10), C_TEXT, 3.0)
	# Куда летим.
	var tb: String = v.target_biome()
	for r in [prev_rect(), next_rect()]:
		draw_rect(r, Color(0.18, 0.18, 0.22))
		draw_rect(r, C_EDGE, false, 1.0)
	_arrow(prev_rect(), -1)
	_arrow(next_rect(), 1)
	var mid: Rect2 = Rect2(prev_rect().end.x + 8.0, prev_rect().position.y, next_rect().position.x - prev_rect().end.x - 16.0, 40.0)
	if tb != "":
		draw_rect(Rect2(mid.position + Vector2(0, 8), Vector2(24, 24)), Biomes.COLORS.get(tb, Color.WHITE))
		draw_string(font, mid.position + Vector2(32, 22), "Летим в «%s»%s" % [Biomes.name_of(tb),
				"  (маршрут открыт)" if v.visited.has(tb) else ""], HORIZONTAL_ALIGNMENT_LEFT, mid.size.x - 32, fb, C_TEXT)
		draw_string(font, mid.position + Vector2(32, 38), String(Biomes.BLURBS.get(tb, "")),
				HORIZONTAL_ALIGNMENT_LEFT, mid.size.x - 32, fs, C_DIM)
	else:
		draw_string(font, mid.position + Vector2(0, 26), "Лететь пока некуда", HORIZONTAL_ALIGNMENT_LEFT, -1, fb, C_DIM)
	# Груз.
	var y: float = o.y + 104.0
	var ids: Array = v.cargo_need.keys()
	for id in ids:
		var need: int = int(v.cargo_need[id])
		var have: int = mini(int(v.cargo_have.get(id, 0)), need)
		var done: bool = have >= need
		var tex: ImageTexture = DB.item_texture(int(id))
		if tex:
			draw_texture_rect(tex, Rect2(Vector2(o.x + 20.0, y + 2.0), Vector2(ICON, ICON)), false)
		draw_string(font, Vector2(o.x + 60.0, y + 24.0), DB.item_name(int(id)), HORIZONTAL_ALIGNMENT_LEFT, 200, fb,
				C_OK if done else C_TEXT)
		var bar: Rect2 = Rect2(o.x + 270.0, y + 10.0, 170.0, 14.0)
		draw_rect(bar, Color(0.18, 0.17, 0.16))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(have) / float(maxi(need, 1)), bar.size.y)),
				C_OK if done else C_BAR)
		draw_string(font, Vector2(o.x + 450.0, y + 24.0), ("✓ " if done else "") + "%d / %d" % [have, need],
				HORIZONTAL_ALIGNMENT_LEFT, 96, fb, C_OK if done else C_TEXT)
		y += ROW
	# Кнопка и подсказка.
	var br: Rect2 = build_rect()
	var can: bool = bool(v.cargo_ready) and not v.is_loaded()
	var caption: String = "ЗАГРУЗИТЬ КОТОЛЁТ!" if v.rocket_cell.x >= 0 else "ПОСТРОИТЬ КОТОЛЁТ!"
	var hint: String = "Клади груз в сундуки рядом с доской (до %d клеток). Носите вместе!" % Voyage.STORE_RADIUS
	if v.is_loaded():
		caption = "ГРУЗ В ТРЮМЕ"
		hint = "Заправь котолёт (Радужное ядро рядом), потом все на борт — и красная кнопка."
		can = false
	elif v.store_chests().is_empty() and Net.is_authority():
		hint = "Поставь сундуки рядом с доской — это и есть склад."
	if UI.touch_on:
		hint = hint.replace("[E]", "кнопка E")
	draw_rect(br, C_BTN if can else C_BTN_OFF)
	draw_rect(br, Color(1, 1, 1, 0.5) if can else Color(1, 1, 1, 0.15), false, 2.0)
	draw_string(font, br.position + Vector2(0, 33), caption, HORIZONTAL_ALIGNMENT_CENTER, br.size.x, fb + 2,
			Color.WHITE if can else C_DIM)
	draw_string(font, Vector2(o.x + 16.0, br.position.y - 10.0), note if note != "" else hint,
			HORIZONTAL_ALIGNMENT_LEFT, W - 32.0, fs, Color(1.0, 0.85, 0.55) if note != "" else C_DIM)
	draw_string(font, o + Vector2(16, H - 8), "Тап по стрелкам — куда летим   × — закрыть" if UI.touch_on
			else "ЛКМ по стрелкам — куда летим   E/ESC — закрыть", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_DIM)


func _arrow(r: Rect2, dir: int) -> void:
	var c: Vector2 = r.get_center()
	var pts: PackedVector2Array = PackedVector2Array([c + Vector2(8.0 * dir, 0.0), c + Vector2(-6.0 * dir, -10.0),
			c + Vector2(-6.0 * dir, 10.0)])
	draw_colored_polygon(pts, C_TEXT)
