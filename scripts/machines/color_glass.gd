class_name ColorGlass
extends MachineBase
## Цветное стекло (docs/logic.md): пропускает только свой цвет. Белый сквозь красное
## стекло выходит красным, жёлтый (красный + зелёный) сквозь зелёное — зелёным,
## а синий в красное не проходит вовсе. Так один луч — это «три провода»: красный,
## зелёный и синий идут рядом и не мешают друг другу. E — следующий цвет стекла.
## Луч идёт дальше в ту же сторону, с любой грани. Стекло с лучом внутри светится само и видно
## ночью: из стёкол складывают цифры и буквы (docs/logic.md, «Экран из стёкол»). Мир оно при
## этом не освещает — для этого лампа.

const FILTERS: Array[int] = [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]

## Какие каналы пропускает (маска Beams).
var filter: int = Beams.R
## Цвет, который прошёл на последнем перестроении (лампочка «горит»).
var _passed: int = 0
var _passed_now: int = 0


func _init() -> void:
	kind = "ColorGlass"
	z_index = 3
	beam_passer = true
	beam_logic = true


func beam_reset_inputs() -> void:
	if _passed != _passed_now:
		_passed = _passed_now
		queue_redraw()
	_passed_now = 0


func beam_pass(in_dir: int, color: int) -> Array:
	var out: int = color & filter & 7
	if out == 0:
		return []
	_passed_now |= out
	return [[in_dir & 7, out]]


func interact(_p) -> void:
	set_filter(FILTERS[(FILTERS.find(filter) + 1) % FILTERS.size()])
	Sfx.play_at("place", global_position, -12.0, 1.4)
	Game.notify(tr("Цветное стекло: пропускает %s") % Tr.lower(tr(Beams.NAME[filter])), Beams.COLOR[filter])


func set_filter(f: int) -> void:
	if not FILTERS.has(f) or f == filter:
		return
	filter = f
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


func logic_hint() -> String:
	return tr("[E] — цвет стекла (пропускает %s)") % Tr.lower(tr(Beams.NAME[filter]))


## Цвет, что прошёл сквозь стекло на последнем перестроении (0 — темно).
func passed() -> int:
	return _passed


func _draw() -> void:
	var tint: Color = Beams.COLOR[filter]
	# Рама и цветное стекло; сквозь него прошёл луч — стекло ярче и блик горит.
	draw_rect(Rect2(-7.0, -7.0, 14.0, 14.0), C_FRAME)
	# В рюкзаке (MachineIcons) стекло нарисовано «горящим»: тёмное оно было бурым квадратом.
	var lit: bool = _passed != 0 or has_meta("icon")
	# Горящее — ровно цветом луча и белым: эти цвета ночь не гасит (Emission.glow_colors).
	# Оттенок «чуть темнее» ночью становился чёрным, и цифра из стёкол не читалась.
	draw_rect(Rect2(-6.0, -6.0, 12.0, 12.0), tint if lit else tint.darkened(0.55))
	draw_rect(Rect2(-6.0, -6.0, 12.0, 1.0), tint.lightened(0.35))
	draw_rect(Rect2(-5.0, -4.0, 1.0, 5.0), Color.WHITE if lit else tint.darkened(0.25))
	draw_rect(Rect2(3.0, 2.0, 2.0, 2.0), Color.WHITE if lit else tint.darkened(0.35))
	if _mark != null:
		_mark.queue_redraw()


## Знак цвета (ColorMarks) — своим узлом над полосой луча (луч — z 20, туман — 30): луч из
## стекла идёт от его середины и закрывал половину знака. Материал — родителя: ночью знак
## темнеет вместе со стеклом.
var _mark: Node2D = null


func _ready() -> void:
	_mark = Node2D.new()
	_mark.z_as_relative = false
	_mark.z_index = 21
	_mark.use_parent_material = true
	_mark.draw.connect(_draw_mark)
	add_child(_mark)


## Бусина цвета стекла — та же, что на луче за ним. Без настройки «Знаки цвета» — пусто.
func _draw_mark() -> void:
	if not ColorMarks.enabled():
		return
	var tint: Color = Beams.COLOR[filter]
	var lit: bool = _passed != 0 or has_meta("icon")
	ColorMarks.draw(_mark, Rect2(-4.0, -4.0, 8.0, 8.0), filter, tint.lightened(0.2) if lit else tint.darkened(0.2))


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["filter"] = filter
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	var f: int = int(d.get("filter", filter))
	filter = f if FILTERS.has(f) else Beams.R
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(filter & 7)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 1:
		return -1
	var f: int = int(b[o]) & 7
	if FILTERS.has(f) and f != filter:
		filter = f
		if World.beams != null:
			World.beams.mark_dirty()
		queue_redraw()
	return o + 1
