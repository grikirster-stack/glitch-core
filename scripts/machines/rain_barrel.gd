class_name RainBarrel
extends MachineBase
## Дождевая бочка (docs/workers.md § 4, «Свой пруд»): под открытым небом копит воду —
## BARREL_PER_SHIFT вёдер за смену, в Снегу вдвое (снег тает), в Адском краю — ничего. E с
## пустым ведром в рюкзаке — набрать ведро воды. Так пруд можно налить и вдали от озера.
## Считает хост; клиенту — два байта: сколько вёдер и видно ли небо.

const NET_TAIL: int = 2
const C_WOOD: Color = Color("#A86E44")
const C_WOOD_D: Color = Color("#7A4A2A")
const C_WOOD_HI: Color = Color("#C89460")
const C_HOOP: Color = Color("#6B7486")
const C_WATER: Color = Color("#6FA7B0")
const C_WATER_HI: Color = Color("#C4E6E0")

## Сколько воды, вёдер (копится дробно).
var water: float = 0.0
## Над бочкой открытое небо.
var sky: bool = true
var _sky_t: float = 0.0


func _init() -> void:
	kind = "Barrel"
	z_index = 3


## Вёдер за смену в краю biome.
static func rate(biome: String) -> float:
	match biome:
		Biomes.SNOW:
			return Balance.BARREL_PER_SHIFT * 2.0
		Biomes.HELL:
			return 0.0
	return Balance.BARREL_PER_SHIFT


func buckets() -> int:
	return int(floor(water + 0.0001))


## Датчику вплотную (ADR-036): полна ли бочка и нет ли в ней даже ведра.
func sense_full() -> bool:
	return buckets() >= Balance.BARREL_CAP


func sense_low() -> bool:
	return buckets() <= 0


## Над бочкой BARREL_SKY_CELLS пустых клеток: дождю есть куда падать.
func _open_sky() -> bool:
	for dy in range(1, Balance.BARREL_SKY_CELLS + 1):
		var c: Vector2i = cell + Vector2i(0, -dy)
		if c.y < 0:
			break
		if World.get_tile_v(c) != IDs.T.AIR or World.machines.has(c):
			return false
	return true


## Игрока не было sec секунд (Away): под открытым небом бочка набирала воду всё это время.
## Возвращает, сколько целых вёдер прибавилось.
func rest(sec: float) -> int:
	sky = _open_sky()
	if not sky or sec <= 0.0:
		return 0
	var was: int = buckets()
	water = minf(float(Balance.BARREL_CAP), water + rate(World.biome) * sec / Balance.DAY_LENGTH)
	queue_redraw()
	return buckets() - was


func _process(delta: float) -> void:
	super(delta)
	if not Net.is_authority():
		return
	_sky_t -= delta
	if _sky_t <= 0.0:
		_sky_t = 3.0
		var open: bool = _open_sky()
		if open != sky:
			sky = open
			queue_redraw()
	if sky and water < float(Balance.BARREL_CAP):
		var was: int = buckets()
		water = minf(float(Balance.BARREL_CAP), water + rate(World.biome) * delta / Game.cycle_seconds())
		if buckets() != was:
			queue_redraw()


## E у бочки (хост и одиночная): набрать ведро воды в пустое ведро из рюкзака.
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	if buckets() <= 0:
		p.tell(status_pack(), Color(0.85, 0.9, 1.0))
		return
	if int(p.inv.count_of(IDs.I.BUCKET)) <= 0:
		p.tell("Нужно пустое ведро: два медных слитка — и оно в рюкзаке.", Color(1.0, 0.85, 0.6))
		return
	p.inv.remove_id(IDs.I.BUCKET, 1)
	var left: int = p.inv.add(IDs.I.BUCKET_WATER, 1)
	if left > 0:
		ItemEntity.drop(IDs.I.BUCKET_WATER, left, p.global_position)
	water -= 1.0
	Sfx.play_at("pickup", global_position, -10.0, 0.8)
	p.tell(Tr.pack("Ведро воды набрано. В бочке осталось: %d из %d.", [buckets(), Balance.BARREL_CAP]), Color(0.75, 0.95, 1.0))
	queue_redraw()


## Что с бочкой — полной строкой на языке игрока.
func status_line() -> String:
	return Tr.shown(status_pack())


## То же для строки герою (E у бочки): ключ или Tr.pack — переведёт тот, кто прочтёт; E жмёт и
## герой клиента.
func status_pack() -> String:
	if not sky:
		return Tr.pack("Бочке нужно открытое небо: над ней %d пустых клеток — тогда в неё попадёт дождь.", [Balance.BARREL_SKY_CELLS])
	if rate(World.biome) <= 0.0:
		return "В этом краю дождя не бывает: бочка останется пустой. Воду сюда привозят вёдрами."   # i18n: таблица
	if buckets() <= 0:
		var often: String = Tr.word("полдня") if rate(World.biome) > Balance.BARREL_PER_SHIFT else Tr.word("день")
		return Tr.pack("Бочка копит дождь: ведро воды — раз в %s. Загляни позже с пустым ведром.", [often])
	return Tr.pack("В бочке воды на %d из %d вёдер. Подойди с пустым ведром — наберёшь.", [buckets(), Balance.BARREL_CAP])


## Подсказка над хотбаром (вместе с хвостом про разбор — не длиннее плашки).
func logic_hint() -> String:
	if not sky:
		return tr("Бочке нужно открытое небо")
	if rate(World.biome) <= 0.0:
		return tr("В этом краю дождя нет")
	if buckets() <= 0:
		return tr("Бочка копит дождь: 0 из %d вёдер") % Balance.BARREL_CAP
	return tr("[E] — набрать ведро: воды %d из %d") % [buckets(), Balance.BARREL_CAP]


func _draw() -> void:
	# Бочка из клёпок с двумя обручами; сверху видна вода — чем её больше, тем выше гладь.
	draw_rect(Rect2(-6.0, -6.0, 12.0, 14.0), C_WOOD_D)
	draw_rect(Rect2(-5.0, -5.0, 10.0, 12.0), C_WOOD)
	for k in 3:
		draw_rect(Rect2(-3.0 + float(k) * 3.0, -5.0, 1.0, 12.0), C_WOOD_D)
	draw_rect(Rect2(-5.0, -5.0, 2.0, 12.0), C_WOOD_HI)
	draw_rect(Rect2(-7.0, -3.0, 14.0, 2.0), C_HOOP)
	draw_rect(Rect2(-7.0, 4.0, 14.0, 2.0), C_HOOP)
	draw_rect(Rect2(-5.0, -7.0, 10.0, 2.0), C_WOOD_D)
	var n: int = 2 if has_meta("icon") else buckets()
	if n > 0:
		draw_rect(Rect2(-4.0, -7.0, 8.0, 2.0), C_WATER)
		draw_rect(Rect2(-4.0, -7.0, float(mini(8, 2 * n)), 1.0), C_WATER_HI)
	else:
		draw_rect(Rect2(-4.0, -7.0, 8.0, 2.0), Color("#3A2A22"))


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["water"] = water
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	water = clampf(float(d.get("water", 0.0)), 0.0, float(Balance.BARREL_CAP))
	queue_redraw()


## Хвост после базы: вёдер u8 · небо u8.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = clampi(buckets(), 0, 255)
	b[o + 1] = 1 if sky else 0
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var n: int = int(b[o])
	var open: bool = int(b[o + 1]) != 0
	if n != buckets() or open != sky:
		water = float(n)
		sky = open
		queue_redraw()
	return o + NET_TAIL
