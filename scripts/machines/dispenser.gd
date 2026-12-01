class_name Dispenser
extends MachineBase
## Раздатчик (docs/logic.md, пакет 3): луч зажёгся — берёт один предмет из сундука рядом
## (с любой стороны, кроме передней) и выбрасывает его вперёд, куда смотрит носик (ПКМ —
## повернуть). «Встал на плитку — получил вишенку», «кнопка — выдать фонарик гостю»,
## с мигалкой — раздаёт по одному сам. Сундук пуст — щёлкает вхолостую.
##
## Предметы — у хоста: выдаёт он (клиенту предмет приходит обычным SPAWN). Луч каждый
## считает сам, фронт хост ловит у себя, звук — всем.

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]

var lit: bool = false
var _lit_now: bool = false
var _was_lit: bool = false
var _cd: float = 0.0
var _flash: float = 0.0
var _empty: bool = false
## Сколько выдано и сколько раз сундук был пуст (проверки).
var given: int = 0
var misses: int = 0


func _init() -> void:
	kind = "Dispenser"
	z_index = 3
	beam_passer = true
	beam_logic = true
	can_turn = true


func beam_reset_inputs() -> void:
	lit = _lit_now
	_lit_now = false


func beam_pass(_in_dir: int, color: int) -> Array:
	if (color & 7) != 0:
		_lit_now = true
	return []


func _process(delta: float) -> void:
	super(delta)
	_cd = maxf(0.0, _cd - delta)
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 3.0)
		queue_redraw()
	if Net.is_authority() and lit and not _was_lit and _cd <= 0.0:
		dispense()
	_was_lit = lit


## Выдать один предмет из соседнего сундука вперёд. Возвращает id (NONE — пусто).
func dispense() -> int:
	_cd = Balance.DISPENSER_COOLDOWN
	_flash = 1.0
	var front: Vector2i = NEIGHBORS[dir & 3]
	for d in NEIGHBORS:
		if d == front:
			continue
		var n = World.machines.get(cell + d)
		if not (n is Chest):
			continue
		var id: int = n.take_any()
		if id == IDs.I.NONE:
			continue
		_pop(id)
		given += 1
		_empty = false
		_sound("craft", -8.0, 1.3)
		queue_redraw()
		return id
	misses += 1
	_empty = true
	_sound("power", -14.0, 0.6)
	queue_redraw()
	return IDs.I.NONE


func _pop(id: int) -> void:
	var dv: Vector2 = Vector2(NEIGHBORS[dir & 3])
	var c: Vector2i = cell + NEIGHBORS[dir & 3]
	var at: Vector2 = World.cell_to_world(c) if not World.is_solid_cell(c) else global_position + Vector2(0.0, -6.0)
	var e: ItemEntity = ItemEntity.new()
	e.item_id = id
	e.count = 1
	e.global_position = at
	e.vel = dv * Balance.DISPENSER_TOSS + Vector2(0.0, -60.0)
	e.pickup_delay = 0.3
	e.z_index = 4
	World.add_world_node(e)


func _sound(id: String, db: float, pitch: float) -> void:
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


func interact(_p) -> void:
	turn()
	Sfx.play_at("power", global_position, -12.0, 1.1)


func _on_turned() -> void:
	super()
	queue_redraw()


func logic_hint() -> String:
	return "Раздатчик: луч зажёгся — предмет из сундука рядом летит вперёд · ПКМ или [E] — повернуть" \
			+ (" (сундук пуст)" if _empty else "")


func _draw() -> void:
	# Ящик с воронкой сверху и носиком в сторону выдачи; выдал — носик вспыхивает.
	_draw_body(BODY, true, true)
	draw_rect(Rect2(-4.0, -8.0, 8.0, 3.0), C_FRAME)
	draw_rect(Rect2(-3.0, -7.0, 6.0, 1.0), C_METAL_D)
	var dv: Vector2 = Vector2(NEIGHBORS[dir & 3])
	var nose: Vector2 = dv * 5.0
	var col: Color = C_HAZARD.lerp(Color.WHITE, _flash * 0.6)
	draw_rect(Rect2(nose.x - 2.0, nose.y - 2.0, 4.0, 4.0), C_FRAME)
	draw_rect(Rect2(nose.x - 1.0, nose.y - 1.0, 2.0, 2.0), col)
	_draw_lamp(Vector2(-4.0, 3.0), C_LAMP_OFF if _empty else (C_BIO if lit else C_SCREEN))
