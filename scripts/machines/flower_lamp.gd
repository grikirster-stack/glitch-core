class_name FlowerLamp
extends MachineBase
## Фонарик-цветок (ADR-018 § 4, docs/light-flower.md, этап Ц2б): стеклянный фонарик, в который
## кладут лепесток цветка света, — и он светит цветом лепестка. Ни топлива, ни луча не просит:
## это украшение дома тем, что вырастил сам.
##
##   * E с лепестком в лапе — один лепесток уходит внутрь, фонарик загорается его цветом.
##     Внутри уже был лепесток — прежний возвращается в рюкзак: ничего не пропадает.
##   * E пустой лапой — что внутри и как сменить цвет.
##   * Сняли фонарик — лепесток падает рядом.
##   * Свет — ночник, как у раскрывшегося цветка (Balance.FLOWER_LAMP_LIGHT): теней не гонит.
## Считает хост; клиенту — байт цвета в хвосте net_state.

const C_GLASS: Color = Color("#3A4658")
const C_BRASS: Color = Color("#C8743A")
const C_STEM: Color = Color("#4E9A4A")

## Цвет лепестка внутри (маска Beams, 1–7, или LightBud.RAINBOW — радужный: переливается).
## 0 — фонарик пуст и не светит.
var petal: int = 0

var _light: Dictionary = {}
var _t: float = 0.0
var _interact_frame: int = -10


func _init() -> void:
	kind = "FlowerLamp"
	z_index = 3


func _exit_tree() -> void:
	_drop_light()


func _process(delta: float) -> void:
	super(delta)
	_t += delta


## Огонёк внутри дышит: рисунок живой, пока фонарик светит.
func has_time_animation() -> bool:
	return petal != 0


## Маска цвета лепестка item (0 — это не лепесток).
static func mask_of(item: int) -> int:
	return Herbarium.mask_of(item)


## Лепесток цвета mask.
static func petal_item(mask: int) -> int:
	return LightBud.petal_of(mask)


## Вложить лепесток цвета mask (0 — вынуть). Возвращает цвет, что был внутри.
func put(mask: int) -> int:
	var was: int = petal
	petal = clampi(mask, 0, LightBud.RAINBOW)
	if petal != was:
		anim = 1.0
		_relight()
		queue_redraw()
	return was


# ------------------------------------------------------------------ E И ПОДСКАЗКИ

## E (хост и одиночная; клиенту ответит его герой у хоста). Вызов идёт каждый кадр, пока E
## зажата; срабатывает один раз на нажатие.
func interact(p) -> void:
	var f: int = Engine.get_physics_frames()
	var fresh: bool = f - _interact_frame > 1
	_interact_frame = f
	if not fresh or not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	var st: ItemStack = p.inv.selected_stack()
	var mask: int = mask_of(st.id) if not st.is_empty() else 0
	if mask == 0:
		p.tell(status_pack(), _tone())
		return
	if mask == petal:
		p.tell("Такой лепесток в фонарике уже есть: он и светит этим цветом.", _tone())
		return
	# Имя — до того, как лепесток уйдёт из лапы: опустевшая ячейка своего id не помнит.
	var id: int = st.id
	p.inv.remove_at(p.inv.selected, 1)
	var was: int = put(mask)
	if was != 0:
		var left: int = p.inv.add(petal_item(was), 1)
		if left > 0:
			ItemEntity.drop(petal_item(was), left, p.global_position)
	Sfx.play_at("pickup", global_position, -8.0, 1.3)
	var shines: String = Tr.pack("Фонарик-цветок светит: %s.", [Tr.word(LightBud.BLOOM[petal])])
	if was != 0:
		shines = Tr.join([shines, Tr.word("Прежний лепесток — снова в рюкзаке.")], " ")
	p.tell(shines, DB.item_color(id))


func _tone() -> Color:
	return LightBud.tone_of(petal)


## Что с фонариком — полной строкой (E по нему) на языке игрока.
func status_line() -> String:
	return Tr.shown(status_pack())


## То же для строки герою: ключ или Tr.pack — E жмёт и герой клиента, переведёт он сам.
func status_pack() -> String:
	if raid_stopped:
		return "Фонарик помят после налёта. Почини камнем или хламом."   # i18n: таблица
	if petal != 0:
		return Tr.pack("Фонарик-цветок светит: %s. Возьми в лапу другой лепесток и нажми E — сменишь цвет.",
				[Tr.word(LightBud.BLOOM[petal])])
	return "Фонарик-цветок пуст. Возьми в лапу лепесток цветка света и нажми E — засветится его цветом."   # i18n: таблица


## Подсказка над хотбаром (вместе с хвостом про «забрать» — не длиннее плашки).
func logic_hint() -> String:
	if petal != 0:
		return Tr.s("Светит: %s. [E] с лепестком — сменить") % Tr.s(LightBud.BLOOM[petal])
	return Tr.s("Фонарик пуст: [E] с лепестком — засветится")


## Сняли фонарик: лепесток падает рядом.
func _on_destroyed() -> void:
	if petal != 0:
		ItemEntity.drop(petal_item(petal), 1, global_position + Vector2(0.0, -4.0))
		petal = 0
	_drop_light()


# ------------------------------------------------------------------ СВЕТ

func _drop_light() -> void:
	if not _light.is_empty():
		World.remove_light_source(_light)
		_light = {}


func _relight() -> void:
	_drop_light()
	if petal != 0 and is_inside_tree() and not has_meta("icon"):
		_light = World.add_light_source(global_position, Balance.FLOWER_LAMP_RADIUS * float(World.TILE),
				Balance.FLOWER_LAMP_LIGHT)


func _ready() -> void:
	_relight()


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	var icon: bool = has_meta("icon")
	var mask: int = Beams.Y if icon else petal
	var col: Color = C_GLASS
	if mask == LightBud.RAINBOW:
		col = LightBud.rainbow_color(_t)
	elif mask != 0:
		col = Beams.COLOR[mask]
	# Всё — в пределах клетки: значок в рюкзаке рисуется этим же кодом.
	# Ножка с листком и латунное донце.
	draw_rect(Rect2(-1.0, 5.0, 2.0, 3.0), C_STEM)
	draw_rect(Rect2(1.0, 6.0, 3.0, 1.0), C_STEM.lightened(0.15))
	draw_rect(Rect2(-5.0, 3.0, 10.0, 2.0), C_FRAME)
	draw_rect(Rect2(-4.0, 3.0, 8.0, 1.0), C_BRASS)
	# Ореол: фонарик светит сам.
	if mask != 0 and not icon:
		var glow: float = 0.20 + 0.06 * sin(_t * 2.2)
		draw_circle(Vector2(0.0, -2.0), 12.0, Color(col, glow * 0.5))
		draw_circle(Vector2(0.0, -2.0), 8.0, Color(col, glow))
	# Стеклянный бутон: узкий сверху и снизу, с брюшком посередине.
	draw_rect(Rect2(-4.0, -6.0, 8.0, 9.0), C_FRAME)
	draw_rect(Rect2(-5.0, -4.0, 10.0, 5.0), C_FRAME)
	draw_rect(Rect2(-3.0, -5.0, 6.0, 7.0), col if mask != 0 else C_GLASS)
	draw_rect(Rect2(-4.0, -3.0, 8.0, 3.0), col if mask != 0 else C_GLASS)
	if mask != 0:
		draw_rect(Rect2(-1.0, -3.0, 2.0, 3.0), col.lightened(0.55))
		draw_rect(Rect2(-3.0, -4.0, 1.0, 3.0), col.lightened(0.35))
		draw_rect(Rect2(2.0, -1.0, 2.0, 2.0), col.darkened(0.18))
	else:
		draw_rect(Rect2(-3.0, -4.0, 1.0, 3.0), Color("#5E6B78"))
	# Латунная шапочка.
	draw_rect(Rect2(-2.0, -8.0, 4.0, 2.0), C_BRASS)
	draw_rect(Rect2(-2.0, -8.0, 4.0, 1.0), C_FRAME)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["petal"] = petal
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	petal = clampi(int(d.get("petal", 0)), 0, LightBud.RAINBOW)
	_relight()
	queue_redraw()


# ------------------------------------------------------------------ СЕТЬ (ADR-002)

## Хвост: цвет лепестка u8.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(petal & 15)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 1:
		return -1
	var next: int = mini(int(b[o]) & 15, LightBud.RAINBOW)
	if next != petal:
		petal = next
		_relight()
		queue_redraw()
	return o + 1
