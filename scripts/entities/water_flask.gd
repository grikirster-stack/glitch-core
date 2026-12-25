class_name WaterFlask
extends Node2D
## Склянка воды в полёте (#1058, #967 п. 4: «склянка воды, которую бросают: остудить лаву
## издалека и пройти по камню»). Котик бросает её из лапы (Player._throw_flask): летит дугой,
## как мячик, и разбивается о первое, что встретит, — твёрдую клетку, лаву или воду. Вода из неё
## (Balance.FLASK_WATER порций) выливается в клетку перед преградой: рядом лава — застывает
## камнем (World.pour_fluid → _quench_poured), иначе вода растекается. Полетела слишком далеко —
## разбивается сама через Balance.FLASK_LIFE секунд.
##
## Склянка зелья для розыгрыша (ADR-029 § 19) летит так же, но в ней зелье края (potion): она
## разбивается и о героя, в которого попала, — кроме того, кто её бросил, — а брызги превращают
## каждого героя не дальше Balance.PRANK_SPLASH px (Player.splashed). Вода из неё не льётся.
##
## Считает хост: склянку героя клиента бросает его прокси. Клиенту склянка идёт строкой
## звёздочки Msg.MOBS с флагом «склянка» (NetCodec.encode_mobs), что в ней — байтом цветов той же
## строки (0 — вода, иначе номер в Brew.FLASK_POTIONS плюс один); вода и камень — дельтами мира,
## превращение — байтом формы героя.
## Марионетка летит сама между строками, а когда строка пропала, звенит стеклом и брызгает там,
## где её видно, — склянка всегда кончается тем, что разбилась.

const GROUP: StringName = &"water_flask"
## Склянка — точка с запасом: столько px от середины до стекла.
const RADIUS: float = 3.0
const GRAVITY: float = 900.0
## Шаг проверки пути, px: быстрая склянка не проскакивает тонкую стенку.
const STEP: float = 4.0
## Падает не быстрее, px/с.
const MAX_FALL: float = 520.0

## Номера склянок для сети — свои, не как у звёздочек и мячиков.
static var _next_id: int = 1
## Сколько склянок разбилось, сколько воды из них вылито (порций) и где разбилась последняя
## (сценарии).
static var shattered: int = 0
static var poured: int = 0
static var last_at: Vector2 = Vector2.INF
## Сколько героев превратили брызги склянок зелья (сценарии).
static var pranked: int = 0
## Цвет воды в склянке и её брызг.
const WATER: Color = Color("#4FA3D9")

var vel: Vector2 = Vector2.ZERO
var life: float = Balance.FLASK_LIFE
var net_id: int = 0
var net_puppet: bool = false
var thrower: Node2D = null
## Что в склянке: 0 — вода, иначе зелье края (IDs.I.*_POTION) — склянка для розыгрыша.
var potion: int = 0
var _spin: float = 0.0


## Склянка из лап героя hero: из точки at в точку to (курсор) — дугой (lob). В мир её ставит
## вызывающий.
static func thrown_by(hero: Node2D, at: Vector2, to: Vector2) -> WaterFlask:
	var f: WaterFlask = WaterFlask.new()
	f.position = at
	f.vel = lob(at, to)
	f.thrower = hero
	f.net_id = _next_id
	_next_id = _next_id % 0xFFFF + 1
	return f


## Скорость броска, с которой склянка из from долетит дугой до to: время полёта — по дальности
## (Balance.FLASK_THROW px/с, от FLASK_T_MIN до FLASK_T_MAX секунд), скорость — не больше
## FLASK_THROW_MAX: дальше силы броска не хватит, склянка упадёт раньше.
static func lob(from: Vector2, to: Vector2) -> Vector2:
	var d: Vector2 = to - from
	var g: float = GRAVITY * WorldPack.gravity()
	var t: float = clampf(d.length() / Balance.FLASK_THROW, Balance.FLASK_T_MIN, Balance.FLASK_T_MAX)
	var v: Vector2 = Vector2(d.x / t, d.y / t - 0.5 * g * t)
	return v.limit_length(Balance.FLASK_THROW_MAX)


## Марионетка клиента: склянка номер id, которую считает хост.
static func puppet(at: Vector2, id: int) -> WaterFlask:
	var f: WaterFlask = WaterFlask.new()
	f.position = at
	f.net_puppet = true
	f.net_id = id
	return f


func _ready() -> void:
	add_to_group(GROUP)
	z_index = 6


func _physics_process(delta: float) -> void:
	_spin += delta * 12.0
	if net_puppet:
		# Марионетка летит сама между строками хоста, но в стену и в лаву не залетает: ждёт у
		# преграды и у жителя — там её и разобьёт пропавшая строка.
		vel.y = minf(vel.y + GRAVITY * WorldPack.gravity() * delta, MAX_FALL)
		var ahead: Vector2 = global_position + vel * delta
		if not _blocks(World.world_to_cell(ahead)) and not _on_cat(global_position):
			global_position = ahead
		queue_redraw()
		return
	life -= delta
	if life <= 0.0:
		shatter(global_position)
		return
	vel.y = minf(vel.y + GRAVITY * WorldPack.gravity() * delta, MAX_FALL)
	var move: Vector2 = vel * delta
	var steps: int = maxi(1, ceili(move.length() / STEP))
	var at: Vector2 = global_position
	for k in steps:
		var next: Vector2 = at + move / float(steps)
		if _blocks(World.world_to_cell(next)):
			shatter(at)
			return
		# Склянка зелья разбивается и о героя, в которого попала (§ 19): не о бросившего, — и о жителя (§ 25).
		if potion != 0 and (_hero_at(next) != null or _on_cat(next)):
			shatter(next)
			return
		at = next
	global_position = at
	queue_redraw()


## Клетка c останавливает склянку: твёрдая, лава или вода.
static func _blocks(c: Vector2i) -> bool:
	if not World.in_bounds(c.x, c.y):
		return true
	var t: int = World.get_tile_v(c)
	return t == IDs.T.LAVA or t == IDs.T.WATER or World.is_solid_cell(c)


## Разбилась в точке at (последняя свободная точка пути): вода — в клетку под ней, а если туда
## не налить (постройка, край мира), — в соседнюю свободную. Склянка зелья не льёт, а брызгает:
## превращает героев рядом (_splash). Звон стекла и брызги видят все.
func shatter(at: Vector2) -> void:
	if is_queued_for_deletion():
		return
	var got: int = 0
	if potion != 0:
		_splash(at)
	else:
		var c: Vector2i = World.world_to_cell(at)
		for d in [Vector2i.ZERO, Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			got = World.pour_fluid(c + d, Balance.FLASK_WATER)
			if got > 0:
				break
	shattered += 1
	poured += got
	last_at = at
	burst(at, liquid())
	queue_free()


## Герои, которых может задеть склянка зелья: все герои сессии (в одиночной — свой), кроме того,
## кто её бросил; живые и не в гостях.
func _targets() -> Array:
	var out: Array = []
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h) or not (h is Player) or h == thrower:
			continue
		var p: Player = h as Player
		if p.dead or p.indoors() or p.editing:
			continue
		out.append(p)
	return out


## Герой, в коробку которого попала точка at (null — ни в кого).
func _hero_at(at: Vector2) -> Player:
	for p in _targets():
		if Player.box_of(p).has_point(at):
			return p
	return null


## Склянка зелья попала в жителя или горожанина (§ 25).
func _on_cat(at: Vector2) -> bool:
	return potion != 0 and NpcSpell.cat_at(at) != null


## Брызги склянки зелья в точке at: каждый герой не дальше Balance.PRANK_SPLASH px от неё
## заколдован (Player.splashed); уже превращённому зелье достаётся наполовину — смесь (ADR-029 § 24). Жителей рядом
## они превращают тоже (NpcSpell).
func _splash(at: Vector2) -> void:
	for p in _targets():
		if Player.box_of(p).grow(Balance.PRANK_SPLASH).has_point(at) and (p as Player).splashed(potion, thrower):
			pranked += 1
	NpcSpell.splash(at, potion, net_id)


## Цвет того, что в склянке: вода или зелье края.
func liquid() -> Color:
	return WATER if potion == 0 else DB.item_color(potion)


## Звон и брызги в точке at — у каждого свои: у хоста — когда разбилась, у клиента — когда
## пропала её марионетка (строки склянки в Msg.MOBS больше нет). Брызги — цвета того, что было
## в склянке (liquid).
static func burst(at: Vector2, liquid_color: Color = WATER) -> void:
	Sfx.play_at("glass", at, -4.0, randf_range(0.92, 1.08))
	UI.spawn_burst(at, liquid_color.lerp(Color.WHITE, 0.3), Vector2(0.0, -60.0))
	UI.spawn_burst(at, liquid_color.lerp(Color.WHITE, 0.8), Vector2(0.0, -30.0))


func _draw() -> void:
	# Склянка 6 × 8: круглое донце, горлышко с пробкой; крутится в полёте.
	draw_set_transform(Vector2.ZERO, sin(_spin) * 0.6, Vector2.ONE)
	var rim: Color = Color("#3F6E7E")
	draw_rect(Rect2(-3.0, -1.0, 6.0, 5.0), rim)
	draw_rect(Rect2(-2.0, 0.0, 4.0, 3.0), liquid())
	draw_rect(Rect2(-2.0, 0.0, 1.0, 1.0), Color.WHITE)
	draw_rect(Rect2(-1.0, -4.0, 2.0, 3.0), rim)
	draw_rect(Rect2(-1.0, -5.0, 2.0, 1.0), Color("#B07A4A"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ------------------------------------------------------------------ СЕТЬ

## Строка Msg.MOBS: склянка идёт строкой звёздочки с флагом «склянка».
func net_row() -> Dictionary:
	return {"id": net_id, "pos": global_position, "vel": vel, "flask": true, "paint": paint_of(potion)}


func net_apply(row: Dictionary) -> void:
	var to: Vector2 = row["pos"]
	global_position = to if global_position.distance_to(to) > 48.0 else global_position.lerp(to, 0.6)
	vel = row["vel"]
	potion = potion_of_paint(int(row.get("paint", 0)))
	queue_redraw()


## Байт склянки в строке Msg.MOBS: 0 — вода, иначе номер зелья в Brew.FLASK_POTIONS плюс один.
static func paint_of(id: int) -> int:
	return Brew.FLASK_POTIONS.find(id) + 1 if id != 0 else 0


static func potion_of_paint(paint: int) -> int:
	return int(Brew.FLASK_POTIONS[paint - 1]) if paint >= 1 and paint <= Brew.FLASK_POTIONS.size() else 0
