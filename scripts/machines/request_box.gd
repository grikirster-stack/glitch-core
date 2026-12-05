class_name RequestBox
extends Chest
## Ящик запроса (docs/worms.md): сундук с образцом. Образец выбирает ПКМ (на телефоне —
## тап в режиме стройки, как поворот): уголь → медная руда → камень → глина → песок →
## железная руда (червю нужен Каменный зуб) → кристалл (Кристальный бур) — WormPets.CARGO.
## Червь из норы рядом приносит сюда груз по образцу; E — открыть как обычный сундук.
## Раздатчик берёт из ящика, доска склада считает его складом. Ночью к ящику без защиты
## приходит дикий червь (WormRaids, набег): свет, стена или сытый пирогом сторож его берегут.

const C_WOOD: Color = Color("#A86E44")
const C_WOOD_D: Color = Color("#7A4A2C")
const C_WOOD_HI: Color = Color("#C89260")
const C_LABEL: Color = Color("#FFF2D8")


func _init() -> void:
	super()   # слоты сундука: свой _init базовый сам не зовёт
	kind = "RequestBox"
	can_turn = true
	turn_steps = WormPets.CARGO.size()


## Образец: что червь носит в этот ящик.
func wanted() -> int:
	return int(WormPets.CARGO[posmod(dir, WormPets.CARGO.size())][0])


## Влезет ли n штук предмета id.
func has_room(id: int, n: int) -> bool:
	var room: int = 0
	var top: int = DB.item_max_stack(id)
	for s in slots:
		if s.is_empty():
			room += top
		elif s.id == id:
			room += maxi(0, top - s.count)
		if room >= n:
			return true
	return false


## Пуст ли ящик (дикому червю в набеге нечего есть).
func is_bare() -> bool:
	for s in slots:
		if not s.is_empty():
			return false
	return true


## Положить n штук предмета id; возвращает, сколько не влезло.
func put(id: int, n: int) -> int:
	var left: int = n
	for k in CAP:
		if left <= 0:
			break
		var after: int = receive_item(id, left)
		if after == left:
			break
		left = after
	return left


func _on_turned() -> void:
	super()
	queue_redraw()


## Подсказка HUD у ящика (вместо «открыть сундук»).
func chest_hint() -> String:
	var layer: int = WormPets.layer_of(wanted())
	var gear: String = (" (нужен %s)" % WormPets.gear_name(layer).to_lower()) if layer > 0 else ""
	return "[E] — открыть ящик запроса · ПКМ — что носить: %s%s" % [DB.item_name(wanted()).to_lower(), gear]


## То же для телефона: одна фраза без « · » (плашка телефона режет подсказку по нему) и
## без «ПКМ» — образец там меняет тап по ящику в режиме «строить», как поворот.
func touch_hint() -> String:
	return "[E] — ящик запроса: %s. «Строить» и тап — сменить" % DB.item_name(wanted()).to_lower()


func _draw() -> void:
	# Деревянный ящик с этикеткой: на ней — образец груза.
	draw_rect(Rect2(-8.0, -6.0, 16.0, 14.0), C_WOOD_D)
	draw_rect(Rect2(-7.0, -5.0, 14.0, 12.0), C_WOOD)
	draw_rect(Rect2(-7.0, -5.0, 14.0, 1.0), C_WOOD_HI)
	draw_rect(Rect2(-7.0, 0.0, 14.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(-7.0, 5.0, 14.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(-5.0, -4.0, 10.0, 10.0), C_WOOD_D)
	draw_rect(Rect2(-4.0, -3.0, 8.0, 8.0), C_LABEL)
	var tex: Texture2D = DB.item_texture(wanted())
	if tex != null:
		draw_texture_rect(tex, Rect2(-4.0, -3.0, 8.0, 8.0), false)


## Образец — в dir базы (0…4 в два бита сети не влезает): свой байт после хвоста сундука.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(dir & 0xFF)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 1:
		return o
	var d: int = posmod(int(b[o]), WormPets.CARGO.size())
	if d != dir:
		dir = d
		queue_redraw()
	return o + 1
