class_name AtomBomb
extends Dynamite
## Атомная бомба (docs/adr/0035-blast.md, #1527): тот же заряд с фитилём, что динамит, но круг
## взрыва большой (Balance.BOMB_RADIUS), из воронки ничего не падает, а её край оплавляется
## (Blast.aftermath): песок — в стекло, на дне — атомное стекло, в породе — кристаллы глитча и
## обсидиан. Никого не ранит и не ломает постройки, как и динамит.

const C_CORE: Color = Color("#7FE6D2")
const C_CORE_HI: Color = Color("#E8FFF8")


func _init() -> void:
	super()
	kind = "AtomBomb"


func radius() -> int:
	return Balance.BOMB_RADIUS


func fuse_time() -> float:
	return Balance.BOMB_FUSE


func atomic() -> bool:
	return true


func lit_note() -> String:
	return Tr.pack("Фитиль горит! Беги подальше: взрыв через %d с.", [int(fuse_time())])


func _draw() -> void:
	# Пузатая кремовая капсула на двух лапках: окошко с бирюзовым ядром, жёлтая полоса, фитиль.
	var rows: Array = [3, 5, 6, 6, 6, 6, 6, 6, 5, 4]
	for i in rows.size():
		var half: float = float(rows[i])
		var y: float = -4.0 + float(i)
		draw_rect(Rect2(-half, y, half * 2.0, 1.0), C_METAL_D)
		draw_rect(Rect2(-half + 1.0, y, half * 2.0 - 2.0, 1.0), C_METAL)
		draw_rect(Rect2(-half + 1.0, y, 1.0, 1.0), C_METAL_HI)
	draw_rect(Rect2(-5.0, 3.0, 10.0, 1.0), C_HAZARD)
	draw_rect(Rect2(-5.0, 6.0, 2.0, 2.0), C_FRAME)
	draw_rect(Rect2(3.0, 6.0, 2.0, 2.0), C_FRAME)
	draw_rect(Rect2(-3.0, -2.0, 6.0, 4.0), C_FRAME)
	# Ядро в окошке: пока горит фитиль — мерцает.
	var glow: bool = lit() and not has_meta("icon") \
			and (GlitchFx.calm or fmod(float(Time.get_ticks_msec()) * 0.001, 0.3) < 0.15)
	draw_rect(Rect2(-2.0, -1.0, 4.0, 2.0), C_CORE_HI if glow else C_CORE)
	draw_rect(Rect2(-2.0, -1.0, 1.0, 1.0), C_CORE_HI)
	_draw_fuse(Vector2(0.0, -4.0))
