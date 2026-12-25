class_name CatStatue
extends MachineBase
## Памятник самому себе (#1516): то, на что стоит копить рыбки. Постамент делают лапками, а фигуру
## отливают за рыбки из своего кошелька, по ступеням: маленький бронзовый котик, большой серебряный,
## золотой и радужный (METALS, цены — Balance.STATUE_COST). Дела у памятника нет — он просто твой.
##
## Почему он появился: в записи игры 24.12.2026 у ребёнка лежали 272 рыбки, а «потратил» — ноль: навыки
## выучены, лавки — в других краях, и дома рыбкам некуда деться.
##
##  * Памятник похож на хозяина: берёт его вид, а пока хозяин в игре — ещё и рисунки из ателье, и
##    переодевается вместе с ним. Сами рисунки памятник не хранит и по сети не шлёт: они уже есть у
##    героя хозяина на каждом экране, со всеми настройками показа (NetPlayers). Хозяин вышел — стоит
##    котик его цвета без рисунков.
##  * E у своего — отлить или перелить, пока есть что; потом и у чужого — потереть нос на удачу.
##    Чужое потирание хозяин узнаёт: строка и счёт в подсказке.
##  * Снял свой — рыбки вернулись в кошелёк (Game.cash_out), как из копилки. Чужой не снять.
##  * Отлитый памятник не ломается: ни тень, ни взрыв рыбок не отнимут. Пустой постамент — обычная постройка.
##
## Платит свой герой (Player._statue): кошелёк — в профиле. Ступень меняет хост (cast): отказал — рыбки
## назад. Хвост сети — ступень, вид, счёт потираний и метка хозяина.

## Команды героя клиента (InvOp.NEURON): отлить ступень arg; потереть нос.
const ACT_CAST: int = 1
const ACT_RUB: int = 2
const NET_TAIL: int = 7
## По этой группе карточка «Сейчас» находит памятники, не перебирая постройки мира.
const GROUP: StringName = &"cat_statue"
## Клеток в высоту вместе с постаментом.
const TALL: int = 4
const RUBS_MAX: int = 9999
## Подсказка E к следующей ступени, строка хозяину и строка всем.
const CAST_HINTS: Array[String] = ["[E] — отлить себя из бронзы: %s", "[E] — перелить в серебро: %s",   # i18n: таблица
		"[E] — перелить в золото: %s", "[E] — сделать радужным: %s"]   # i18n: таблица
const CAST_LINES: Array[String] = ["Памятник отлит из бронзы. Похож!", "Серебро! Памятник вырос вдвое",   # i18n: таблица
		"Золото! Блестит на весь двор", "Радужный! Ночью он светится сам"]   # i18n: таблица
const TEAM_LINES: Array[String] = ["У котика %s теперь бронзовый памятник", "У котика %s теперь серебряный памятник",   # i18n: таблица
		"У котика %s теперь золотой памятник!", "У котика %s теперь радужный памятник!"]   # i18n: таблица
const RUB_LINES: Array[String] = ["Нос тёплый. К удаче!", "Памятник подмигнул. Или показалось?", "Нос блестит ещё ярче",   # i18n: таблица
		"Говорят, теперь клюнет крупная рыбка", "Памятнику не щекотно. А тебе?"]   # i18n: таблица
const RUB_COLOR: Color = Color(1.0, 0.9, 0.55)
## Металл остывает: сразу следующую ступень не отлить — случайное второе нажатие рыбок не тратит, с.
const COOL_SEC: float = 1.5
## Чужое потирание идёт в счёт не чаще, чем раз в столько секунд; хозяину говорят ещё реже.
const RUB_SEC: float = 3.0
const RUB_TELL_SEC: float = 20.0
## Как часто памятник сверяет себя с хозяином, с.
const LOOK_SEC: float = 1.0
const NIGHT_SEC: float = 0.25

## Верх постамента от середины клетки, px.
const TOP_Y: float = -2.0
## Металлы по ступеням: тень, середина, блик.
const METALS: Array = [
	[Color("#33170F"), Color("#94501F"), Color("#D8935A")],
	[Color("#2B313C"), Color("#94A2B4"), Color("#F6FAFF")],
	[Color("#5A3208"), Color("#E0A020"), Color("#FFF3B0")],
	[Color("#30204A"), Color("#B8A8E8"), Color("#FFFFFF")],
]
## Сколько памятник светит ночью сам: золото — отблеск, радужный — в полную силу.
const GLOW: Array[float] = [0.0, 0.0, 0.45, 0.9]
const C_STONE: Color = Color("#8E8A98")
const C_STONE_D: Color = Color("#5C5868")
const C_STONE_HI: Color = Color("#B9B5C4")
const C_PLATE: Color = Color("#E0A020")
const C_PLATE_D: Color = Color("#8A5A10")

## i18n: нет — код шейдера. Рисунок котика → металл: яркость цвета ложится на тень, середину и блик.
const METAL_SHADER: String = """
shader_type canvas_item;
uniform vec3 dark;
uniform vec3 mid;
uniform vec3 light;
uniform vec3 inv_amb = vec3(1.0);
uniform float glow = 0.0;
uniform float rainbow = 0.0;
uniform float shine = 1.0;
varying vec2 at;

void vertex() {
	at = VERTEX;
}

vec3 hue(float h) {
	return clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
}

void fragment() {
	vec2 p = floor(at);
	float l = pow(dot(COLOR.rgb, vec3(0.299, 0.587, 0.114)), 0.8);
	vec3 m = mid;
	vec3 hi = light;
	if (rainbow > 0.5) {
		vec3 tone = hue(fract((p.x * 0.6 - p.y) / 34.0 + TIME * 0.12 * shine));
		m = mix(vec3(0.55), tone, 0.7);
		hi = mix(vec3(1.0), tone, 0.42);
	}
	vec3 c = l < 0.5 ? mix(dark, m, l * 2.0) : mix(m, hi, l * 2.0 - 1.0);
	float band = fract((p.x - p.y * 0.5) / 120.0 - TIME * 0.22);
	c = mix(c, light, shine * 0.55 * step(0.95, band) * step(0.2, l));
	COLOR.rgb = c * mix(vec3(1.0), inv_amb, glow);
}
"""

## Ступень: 0 — пустой постамент, дальше бронза, серебро, золото, радужный.
var level: int = 0
## Каким котиком отлит (Avatar): вид хозяина, каким его видели в последний раз.
var look: int = 0
var owner_uid: int = -1
var owner_nick: String = ""
## Сколько рыбок в него вложено — столько и вернётся.
var paid: int = 0
## Сколько раз другие котики потёрли нос.
var rubs: int = 0

var _figure: Node2D = null
var _metal: ShaderMaterial = null
var _emission: Node = null
var _stitch: Array = []
var _hat: Array = []
var _drawn: Array = []
var _look_t: float = 0.0
var _night_t: float = 0.0
var _cool: float = 0.0
var _rub_t: float = 0.0
var _tell_t: float = 0.0


func _init() -> void:
	kind = "Statue"
	z_index = 3


func _enter_tree() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	_dress()


static func max_level() -> int:
	return Balance.STATUE_COST.size()


## Сколько рыбок стоит ступень lv (1…max_level()).
static func price_of(lv: int) -> int:
	return int(Balance.STATUE_COST[clampi(lv, 1, max_level()) - 1])


func next_price() -> int:
	return price_of(level + 1) if level < max_level() else 0


## Есть ли место: клетка и три над ней — воздух без построек.
static func room_ok(c: Vector2i) -> bool:
	for k in TALL:
		var at: Vector2i = c - Vector2i(0, k)
		if not World.in_bounds(at.x, at.y) or World.get_tile_v(at) != IDs.T.AIR or (k > 0 and World.machines.has(at)):
			return false
	return true


# ------------------------------------------------------------------ ЧЕЙ

func is_owner(hero) -> bool:
	var uid: int = WormPets.uid_of(hero)
	if owner_uid == uid:
		return true
	if owner_uid == 0 and WormPets.is_local(hero):
		owner_uid = uid
		return true
	return false


## Свой ли памятник герою hero. Ничей (хозяин давно ушёл, NetLapse) — ничей: перелить его нельзя.
func mine(hero) -> bool:
	if owner_uid < 0 or hero == null or not is_instance_valid(hero):
		return false
	if Net.is_authority():
		return is_owner(hero)
	return owner_uid == Chest.owner_tag(WormPets.uid_of(hero))


## Поставил герой hero: памятник его, похож на него и смотрит на него.
func stamp(hero) -> void:
	owner_uid = WormPets.uid_of(hero)
	owner_nick = String(hero.get("nick")) if hero.get("nick") != null else ""
	look = int(hero.get("look"))
	dir = 2 if hero.global_position.x < global_position.x else 0
	_dress()


## Имя хозяина. Клиенту хост имени не шлёт — оно у героя хозяина, пока тот в игре.
func name_pack() -> String:
	if owner_nick == "":
		var hero: Node2D = owner_hero()
		if hero != null and hero.get("nick") != null:
			owner_nick = String(hero.get("nick"))
	return owner_nick if owner_nick != "" else Tr.word("другого игрока")


## Герой хозяина на этом экране, если он в игре (null — нет): у него берём вид и рисунки.
func owner_hero() -> Node2D:
	if owner_uid < 0:
		return null
	if mine(Game.local_player):
		return Game.local_player
	if Net.is_authority():
		for hero in Game.players:
			if is_instance_valid(hero) and is_owner(hero):
				return hero
		return null
	for id in Net.peers:
		if int((Net.peers[id] as Dictionary).get("otag", -1)) != owner_uid:
			continue
		var scene: Node = get_tree().current_scene
		var crowd = scene.get("net_players") if scene != null else null
		var hero = (crowd.heroes as Dictionary).get(id) if crowd != null else null
		return hero if hero != null and is_instance_valid(hero) else null
	return null


# ------------------------------------------------------------------ ОТЛИТЬ И ПОТЕРЕТЬ НОС

## Отлить следующую ступень lv (хост и одиночная игра); fish — сколько за неё заплачено из кошелька.
## false — не его, не та ступень или металл ещё не остыл: плата возвращается.
func cast(hero, lv: int, fish: int) -> bool:
	if not Net.is_authority() or not is_owner(hero) or lv != level + 1 or lv > max_level() or _cool > 0.0:
		return false
	level = lv
	paid += maxi(0, fish)
	look = int(hero.get("look"))
	_cool = COOL_SEC
	sound_here("coin", -5.0, 0.7)
	_dress()
	_sparkle()
	answer(hero, CAST_LINES[lv - 1], RUB_COLOR, IDs.I.STATUE)
	if Net.is_host():
		NetCoop.team_notify(Tr.pack(TEAM_LINES[lv - 1], [name_pack()]), RUB_COLOR)
	return true


## Команда героя клиента: отлить (стоимость считает хост, а не верит числу).
func net_cast(hero, lv: int) -> bool:
	return cast(hero, lv, 0 if Game.creative else price_of(lv))


func net_cmd(p, act: int, _arg: int) -> String:
	if act == ACT_RUB:
		rub(p)
	return ""


## Потереть нос (хост и одиночная игра). Чужие лапы считаются.
func rub(p) -> void:
	if level <= 0:
		answer(p, Tr.pack("Пустой постамент: %s ещё копит рыбки на памятник", [name_pack()]))
		return
	sound_here("coin", -12.0, 1.5)
	answer(p, RUB_LINES[randi() % RUB_LINES.size()], RUB_COLOR)
	_sparkle()
	if is_owner(p) or _rub_t > 0.0:
		return
	_rub_t = RUB_SEC
	rubs = mini(rubs + 1, RUBS_MAX)
	var owner_h: Node2D = owner_hero()
	if owner_h != null and _tell_t <= 0.0:
		_tell_t = RUB_TELL_SEC
		answer(owner_h, Tr.pack("%s трёт нос твоему памятнику — на удачу. Уже %d!", [String(p.get("nick")), rubs]), RUB_COLOR, IDs.I.STATUE)


func _sparkle() -> void:
	if UI.world_fx == null or level <= 0:
		return
	var tint: Color = METALS[level - 1][2]
	for k in 3:
		UI.world_fx.spawn_burst(nose(), tint, Vector2(float(k - 1) * 30.0, -45.0))


## Нос памятника в мире: искры и прицел сценариев.
func nose() -> Vector2:
	return global_position + Vector2(4.0 * float(facing()), TOP_Y - 15.0 * size_now())


func facing() -> int:
	return -1 if dir == 2 else 1


## Во сколько раз фигура крупнее котика: бронзовая — в рост, дальше вдвое.
func size_now() -> float:
	return 1.0 if level <= 1 else 2.0


# ------------------------------------------------------------------ ПОДСКАЗКА И СНЯТИЕ

func logic_hint() -> String:
	var me = Game.player
	if not mine(me):
		if level <= 0:
			return tr("Пустой постамент · %s ещё копит") % Tr.shown(name_pack()) if owner_uid >= 0 else tr("Пустой постамент")
		return tr("Котик %s · [E] — потереть нос") % Tr.shown(name_pack())
	if level < max_level():
		return tr(CAST_HINTS[level]) % FishPail.fishes(next_price())
	return tr("[E] — потереть себе нос · гости тёрли: %d") % rubs


func pickup_denied_for(hero) -> String:
	if owner_uid >= 0 and hero != null and is_instance_valid(hero) and not mine(hero):
		return Tr.pack("Это памятник котика %s", [name_pack()])
	return super(hero)


## Ничей памятник снимает герой hero (хост): рыбки из него — ему, как из ничьей копилки.
func loot(hero) -> void:
	if owner_uid < 0 and Net.is_authority():
		_refund(hero)


func _refund(hero) -> void:
	if paid > 0 and hero != null:
		Game.cash_out(hero, paid, "statue_%d" % NetCodec.cell_idx(cell))
		answer(hero, Tr.pack("Памятник переплавлен: %s — снова в кошельке", [FishPail.fishes_word(paid)]), RUB_COLOR)
	paid = 0


func _on_destroyed() -> void:
	if Net.is_authority():
		_refund(owner_hero())
	super()


## Металл не ломается: рыбки хозяина не пропадут ни от тени, ни от взрыва.
func take_damage(amount: float) -> void:
	if level <= 0:
		super(amount)


# ------------------------------------------------------------------ РИСУНОК

func _process(delta: float) -> void:
	super(delta)
	_cool = maxf(0.0, _cool - delta)
	_rub_t = maxf(0.0, _rub_t - delta)
	_tell_t = maxf(0.0, _tell_t - delta)
	_look_t -= delta
	if _look_t <= 0.0:
		_look_t = LOOK_SEC
		_dress()
	_night_t -= delta
	if _night_t <= 0.0 and _metal != null and level > 0:
		_night_t = NIGHT_SEC
		_light()


## Сверить фигуру с хозяином: вид, рисунки, ступень. Изменилось — перерисовать.
func _dress() -> void:
	if not is_inside_tree() or has_meta("icon"):
		return
	var hero: Node2D = owner_hero() if level > 0 else null
	if hero != null:
		look = int(hero.get("look"))
	_stitch = hero.get("_chest_runs") if hero != null else []
	_hat = hero.get("_hat_runs") if hero != null else []
	# Полоски — свой массив у каждого наряда: сменился рисунок — сменился и массив.
	var key: Array = [level, look, dir, _stitch, _hat]
	if key == _drawn:
		return
	_drawn = [level, look, dir, _stitch.duplicate(), _hat.duplicate()]
	queue_redraw()
	if level <= 0 or Net.dedicated:
		if _figure != null:
			_figure.visible = false
		return
	if _figure == null:
		_metal = ShaderMaterial.new()
		_metal.shader = _shader()
		_figure = Node2D.new()
		_figure.name = "Figure"
		_figure.material = _metal
		_figure.show_behind_parent = true
		_figure.draw.connect(_draw_figure)
		add_child(_figure)
	_figure.visible = true
	_figure.scale = Vector2.ONE * size_now()
	_figure.position = Vector2(0.0, TOP_Y - Avatar.SIZE.y * 0.5 * size_now())
	var metal: Array = METALS[level - 1]
	for k in 3:
		_metal.set_shader_parameter(["dark", "mid", "light"][k], Vector3(metal[k].r, metal[k].g, metal[k].b))
	_metal.set_shader_parameter("rainbow", 1.0 if level == max_level() else 0.0)
	_metal.set_shader_parameter("glow", GLOW[level - 1])
	_light()
	_figure.queue_redraw()


static var _code: Shader = null


static func _shader() -> Shader:
	if _code == null:
		_code = Shader.new()
		_code.code = METAL_SHADER
	return _code


## Ночь гасит мир (CanvasModulate), а золото и радуга светят сами — как кристаллы (Emission).
func _light() -> void:
	_metal.set_shader_parameter("shine", 0.0 if GlitchFx.calm else 1.0)
	if GLOW[level - 1] <= 0.0:
		return
	if _emission == null or not is_instance_valid(_emission):
		_emission = get_tree().get_first_node_in_group("emission")
	if _emission != null and _emission.tile_material != null:
		var inv = _emission.tile_material.get_shader_parameter("inv_amb")
		_metal.set_shader_parameter("inv_amb", inv if inv is Vector3 else Vector3.ONE)


func _draw_figure() -> void:
	Avatar.draw(_figure, Avatar.layout(look, facing(), 0.0, 0.0, 0.0, false, false), look,
			{"stitch": _stitch, "hat_stitch": _hat, "shadow": false})


func _draw() -> void:
	if has_meta("icon"):
		_draw_icon()
		return
	# Плита, тумба с табличкой и цоколь.
	draw_rect(Rect2(-8.0, TOP_Y, 16.0, 3.0), C_STONE)
	draw_rect(Rect2(-8.0, TOP_Y, 16.0, 1.0), C_STONE_HI)
	draw_rect(Rect2(-7.0, TOP_Y + 3.0, 14.0, 5.0), C_STONE_D)
	draw_rect(Rect2(-6.0, TOP_Y + 3.0, 12.0, 5.0), C_STONE)
	draw_rect(Rect2(-8.0, TOP_Y + 8.0, 16.0, 2.0), C_STONE_D)
	var plate: Color = METALS[level - 1][1] if level > 0 else C_STONE_D
	draw_rect(Rect2(-4.0, TOP_Y + 4.0, 8.0, 3.0), plate)
	if level > 0:
		draw_rect(Rect2(-3.0, TOP_Y + 5.0, 6.0, 1.0), METALS[level - 1][0])


## Иконка 16×16: постамент и золотой котик.
func _draw_icon() -> void:
	draw_rect(Rect2(-7.0, 3.0, 14.0, 2.0), C_STONE_HI)
	draw_rect(Rect2(-6.0, 5.0, 12.0, 2.0), C_STONE)
	draw_rect(Rect2(-7.0, 6.0, 14.0, 1.0), C_STONE_D)
	draw_rect(Rect2(-3.0, -1.0, 6.0, 4.0), C_PLATE)
	draw_rect(Rect2(-3.0, 1.0, 6.0, 2.0), C_PLATE_D)
	draw_rect(Rect2(-4.0, -5.0, 8.0, 5.0), C_PLATE)
	draw_rect(Rect2(-4.0, -7.0, 2.0, 2.0), C_PLATE)
	draw_rect(Rect2(2.0, -7.0, 2.0, 2.0), C_PLATE)
	draw_rect(Rect2(-3.0, -5.0, 6.0, 1.0), Color("#FFF3B0"))
	draw_rect(Rect2(-2.0, -3.0, 1.0, 1.0), Color("#5A3208"))
	draw_rect(Rect2(1.0, -3.0, 1.0, 1.0), Color("#5A3208"))
	draw_rect(Rect2(4.0, -1.0, 1.0, 3.0), C_PLATE_D)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["level"] = level
	d["look"] = look
	d["owner_nick"] = owner_nick
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	if paid > 0:
		d["statue_paid"] = paid
	if rubs > 0:
		d["rubs"] = rubs
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	level = clampi(int(d.get("level", 0)), 0, max_level())
	look = int(d.get("look", 0)) & 0xFFFF
	owner_nick = String(d.get("owner_nick", "")).substr(0, 24)
	owner_uid = int(d.get("owner_uid", -1))
	paid = clampi(int(d.get("statue_paid", 0)), 0, total_price())
	rubs = clampi(int(d.get("rubs", 0)), 0, RUBS_MAX)
	_dress()


## Сколько стоит весь памятник, от бронзы до радуги.
static func total_price() -> int:
	var sum: int = 0
	for cost in Balance.STATUE_COST:
		sum += int(cost)
	return sum


## Хвост после базы: ступень u8 · вид u16 · потирания u16 · метка хозяина u16 (0xFFFF — ничей).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = level
	b.encode_u16(o + 1, look & 0xFFFF)
	b.encode_u16(o + 3, rubs)
	b.encode_u16(o + 5, 0xFFFF if owner_uid < 0 else Chest.owner_tag(owner_uid))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var was: int = level
	level = clampi(int(b[o]), 0, max_level())
	look = b.decode_u16(o + 1)
	rubs = b.decode_u16(o + 3)
	var tag: int = b.decode_u16(o + 5)
	owner_uid = -1 if tag == 0xFFFF else tag
	_dress()
	if level > was:
		_sparkle()
	return o + NET_TAIL
