class_name Kitten
extends CatMob
## Котёнок на крыше (docs/adr/0027-roof-kitten.md): малыш жителя Мурграда забрался на крышу
## своего дома и боится слезть. Герой дошёл до него — котёнок прыгает ему на спину; донёс до
## хозяина — «спасибо», малыш убегает домой. Не успел до ночи — слезет сам. Наград нет.
##
## Считает хост (и одиночная игра): когда малыш появился, у кого он на спине, донесли ли. Клиент
## ведёт марионетку по строкам Msg.MOBS; в строке у котёнка свои биты флагов — хозяин и что
## малыш делает. Новых команд нет: взять и донести — это просто оказаться рядом.
##
## Ударить котёнка нельзя: взмах, звёздочки и тени его не видят (он не в их группах).

enum St { STUCK, CARRIED, LOST, HOME }

## Биты флагов строки сети: бит 0 — CatMob.F_LEFT, как у всех; биты 1–3 — номер жителя-хозяина,
## биты 4–5 — что малыш делает (St).
const OWNER_SHIFT: int = 1
const OWNER_MASK: int = 7
const STATE_SHIFT: int = 4
const STATE_MASK: int = 3

const GROUP: StringName = &"kitten"
## Малыш меньше котика: 8×9 px против 12×22.
const BODY: Vector2 = Vector2(8.0, 9.0)
## Где он сидит на герое: за спиной, выглядывает из-за плеча (от середины тела героя, герой
## смотрит вправо). Рисуется под героем — тот его не закрывает только там, где малыш торчит.
const RIDE_AT: Vector2 = Vector2(-11.0, -9.0)
## Слой рисунка: сам по себе — поверх героя и жителей, на спине — под героем.
const Z_FREE: int = 6
const Z_RIDE: int = 4
## Мяукает раз в столько секунд и столько секунд держит рот открытым.
const MEOW_GAP: float = 3.2
const MEOW_TIME: float = 1.1
## Вслух — каждое такое «мяу» и только герою этого экрана ближе стольких px: весь день под
## окном у Бабушки Мурлыки мяуканье надоело бы.
const MEOW_LOUD: int = 3
const MEOW_NEAR: float = 320.0
## Спасённый бежит к двери с такой скоростью, px/с.
const HOME_SPEED: float = 70.0
## Половина роста героя, px (класс Player здесь не называем — цикл зависимостей).
const HERO_HALF: float = 11.0
const C_MARK: Color = Color("#FFE27A")
const C_MOUTH: Color = Color("#FF8FA8")

## Живые котята (и марионетки) — чтобы хозяин нашёл своего, не обходя дерево сцены.
static var live: Array = []

var state: int = St.STUCK
## Номер жителя-хозяина (Village.KITTENS).
var owner_i: int = 0
## Герой, на спине которого малыш едет (хост; у марионетки — ближний к месту из строки).
var carrier: Node2D = null
var look: int = 0
var _home_t: float = 0.0
var _door_x: float = 0.0
## Кому из героев уже сказано, что малыш зовёт на помощь (хост): раз на героя.
var _heard: Dictionary = {}
var _call_t: float = 0.0
var _meow_n: int = -1


static func create(at: Vector2, owner: int) -> Kitten:
	var k: Kitten = Kitten.new()
	k.kind = CatMob.Kind.KITTEN
	k.size = BODY
	k.position = at
	k.owner_i = owner
	k.look = Village.npc_look(owner)
	k.ledge_walker = true   # уронили на крыше — сядет на уступ, а не провалится сквозь дом
	k.rng.seed = 9173 * (owner + 1)
	k._init_id()
	return k


## Котёнок жителя owner, который сейчас в мире (null — его нет).
static func of_owner(owner: int) -> Kitten:
	for k in live:
		if is_instance_valid(k) and not (k as Node).is_queued_for_deletion() and (k as Kitten).owner_i == owner:
			return k
	return null


## Малыш, который ждёт помощи: сидит на крыше, едет на спине или ждёт, где его оставили
## (null — такого нет). У клиента — марионетка.
static func waiting() -> Kitten:
	for k in live:
		if is_instance_valid(k) and not (k as Node).is_queued_for_deletion() and (k as Kitten).state != St.HOME:
			return k
	return null


## Имя малыша на языке игрока.
func pet_name() -> String:
	if Village.KITTENS.has(owner_i):
		return Tr.s(String(Village.KITTENS[owner_i]))
	return Tr.s("Котёнок")


## Как зовут хозяина — на языке игрока.
func owner_name() -> String:
	return Tr.s(_owner_key())


## Имена малыша и хозяина для строки другому (Tr.pack): хост говорит о малыше и герою
## клиента — имена переведёт он сам.
func pet_word() -> String:
	return Tr.word(String(Village.KITTENS[owner_i])) if Village.KITTENS.has(owner_i) else Tr.word("Котёнок")


func owner_word() -> String:
	return Tr.word(_owner_key())


func _owner_key() -> String:
	return String(Village.KITTEN_OWNERS.get(owner_i, Village.npc_name(owner_i)))


## Строка журнала о малыше, пока он ждёт помощи.
func card_line() -> String:
	if state == St.STUCK:
		return Tr.f("{kitten} сидит на крыше — {owner} просит его снять", {"kitten": pet_name(), "owner": owner_name()})
	return Tr.f("{kitten} хочет домой — {owner} ждёт его у своего дома", {"kitten": pet_name(), "owner": owner_name()})


func _enter_tree() -> void:
	live.append(self)


func _exit_tree() -> void:
	live.erase(self)


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group("cat_mob")
	z_index = Z_FREE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_net_target = global_position


func _physics_process(delta: float) -> void:
	breath += delta
	z_index = Z_RIDE if state == St.CARRIED else Z_FREE
	_meow_aloud()
	if net_puppet:
		_puppet_tick(delta)
		return
	match state:
		St.STUCK:
			if not _night_out():
				_look_at_hero()
				_call_out(delta)
				_try_pick()
		St.LOST:
			if not _night_out():
				_walk(delta, 0.0, 0.0)
				_look_at_hero()
				_try_pick()
		St.CARRIED:
			_ride()
		St.HOME:
			_run_home(delta)
	OnScreen.redraw_once(self)


## Ночь: малыш слезает сам — без упрёков. true — ушёл.
func _night_out() -> bool:
	if not Game.is_night():
		return false
	Game.kitten_gone(self)
	CatMob.puff(global_position)
	queue_free()
	return true


## Герои, которые могут взять малыша: живые, на связи, на улице (не «сервер» и не в гостях).
func _heroes() -> Array:
	var out: Array = []
	var all: Array = Game.players
	if all.is_empty() and Game.local_player != null:
		all = [Game.local_player]
	for h in all:
		if _can_carry(h):
			out.append(h)
	return out


## Герой h может нести малыша: он есть, жив, на связи и не в домике.
static func _can_carry(h) -> bool:
	return h != null and is_instance_valid(h) and h.has_method("net_targetable") and h.net_targetable()


## Мяукает вслух — у каждого игрока сам, по сети звук не идёт: слышит герой этого экрана,
## когда он рядом.
func _meow_aloud() -> void:
	var n: int = int(breath / MEOW_GAP)
	if n == _meow_n:
		return
	_meow_n = n
	if (state != St.STUCK and state != St.LOST) or n % MEOW_LOUD != 0:
		return
	var hero = UI.player
	if hero != null and is_instance_valid(hero) and (hero as Node2D).global_position.distance_to(global_position) <= MEOW_NEAR:
		Sfx.play_at("cat_meow", global_position, -15.0, 1.8)


## Герой подошёл на расстояние слышимости — ему сказано, кто зовёт на помощь (раз на героя).
func _call_out(delta: float) -> void:
	_call_t -= delta
	if _call_t > 0.0:
		return
	_call_t = 0.5
	for h in _heroes():
		var hero: Node2D = h
		var id: int = hero.get_instance_id()
		if _heard.has(id) or hero.global_position.distance_to(global_position) > Balance.KITTEN_HEAR:
			continue
		_heard[id] = true
		Game.kitten_heard(self, hero)


func _look_at_hero() -> void:
	var hero: Node2D = CatMob.nearest_hero(global_position, 260.0)
	if hero != null:
		facing = 1 if hero.global_position.x >= global_position.x else -1


## Герой дошёл до малыша — тот прыгает ему на спину.
func _try_pick() -> void:
	for h in _heroes():
		var hero: Node2D = h
		var d: Vector2 = hero.global_position - global_position
		if absf(d.x) <= Balance.KITTEN_PICK and absf(d.y) <= Balance.KITTEN_PICK + 8.0:
			carrier = hero
			state = St.CARRIED
			on_ledge = false
			on_slope = false
			vel = Vector2.ZERO
			_sound("cat_meow", -8.0, 1.7)
			Game.kitten_picked(self, hero)
			return


## Едет на спине героя; донёс до хозяина — дома. Герой пропал, погиб, потерял связь или ушёл
## в гости — малыш остаётся ждать там, где был.
func _ride() -> void:
	var hero: Node2D = carrier
	if not _can_carry(hero):
		if hero != null and is_instance_valid(hero) and hero.has_method("street_pos"):
			global_position = hero.street_pos() + Vector2(0.0, -6.0)
		carrier = null
		state = St.LOST
		vel = Vector2.ZERO
		on_ground = false
		_ledge_from = -INF
		return
	facing = int(hero.get("facing")) if hero.get("facing") != null else facing
	global_position = ride_point(hero)
	var npc: Node2D = _owner_cat()
	if npc == null or not bool(hero.get("on_ground")):
		return
	var home: Vector2 = npc.get("home")
	if absf(hero.global_position.x - home.x) <= Balance.KITTEN_HOME and absf(hero.global_position.y - home.y) <= 30.0:
		_delivered(hero)


## Где малыш сидит на герое hero (мировые px).
static func ride_point(hero: Node2D) -> Vector2:
	var f: float = float(int(hero.get("facing"))) if hero.get("facing") != null else 1.0
	return hero.global_position + Vector2(RIDE_AT.x * f, RIDE_AT.y)


func _owner_cat() -> Node2D:
	if owner_i < 0 or owner_i >= World.village_npcs.size():
		return null
	var npc = World.village_npcs[owner_i]
	return npc if npc != null and is_instance_valid(npc) else null


func _delivered(hero: Node2D) -> void:
	state = St.HOME
	carrier = null
	_home_t = 0.0
	# С плеч — на землю у лап героя (тело героя — 22 px, малыша — 9).
	global_position = hero.global_position + Vector2(0.0, HERO_HALF - BODY.y * 0.5 - 0.5)
	vel = Vector2.ZERO
	on_ground = false
	_ledge_from = -INF
	var house: VillageHouse = World.house_of(owner_i)
	_door_x = house.door_pos().x if house != null else global_position.x
	_sound("cat_meow", -6.0, 1.9)
	Game.kitten_saved(self, hero)


## Спасён: бежит к двери своего дома и скрывается в ней.
func _run_home(delta: float) -> void:
	_home_t += delta
	var dx: float = _door_x - global_position.x
	facing = 1 if dx >= 0.0 else -1
	ledge_want = 0
	_walk(delta, signf(dx) * HOME_SPEED if absf(dx) > 4.0 else 0.0, -220.0)
	if _home_t >= Balance.KITTEN_BYE:
		queue_free()


# ------------------------------------------------------------------ СЕТЬ

func net_row() -> Dictionary:
	var bits: int = (F_LEFT if facing < 0 else 0) | ((owner_i & OWNER_MASK) << OWNER_SHIFT) | ((state & STATE_MASK) << STATE_SHIFT)
	return {"kind": kind, "id": net_id, "pos": global_position, "flags": bits}


## Марионетка: строка хоста — хозяин, что делает, куда смотрит, где сидит.
func net_apply(row: Dictionary) -> void:
	var f: int = int(row["flags"])
	flags = f
	facing = -1 if (f & F_LEFT) != 0 else 1
	var owner: int = (f >> OWNER_SHIFT) & OWNER_MASK
	if owner != owner_i:
		owner_i = owner
		look = Village.npc_look(owner)
	state = (f >> STATE_SHIFT) & STATE_MASK
	_net_target = row["pos"]


## Марионетка едет на том герое, что ближе к месту из строки: так малыш не отстаёт от своего
## героя на шаг сети.
func _puppet_tick(delta: float) -> void:
	if state == St.CARRIED:
		var hero: Node2D = CatMob.nearest_hero(_net_target, 48.0)
		if hero != null:
			carrier = hero
			global_position = ride_point(hero)
			queue_redraw()
			return
	carrier = null
	if state == St.HOME:
		_home_t += delta
	global_position = global_position.lerp(_net_target, minf(1.0, delta * 12.0))
	queue_redraw()


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	var coat: Dictionary = Avatar.cat_coat(look)
	var base: Color = coat["base"]
	var p1: Color = coat["p1"]
	var p2: Color = coat["p2"]
	var out: Color = Avatar.OUTLINE
	var f: float = float(facing)
	var meow: bool = (state == St.STUCK or state == St.LOST) and fmod(breath, MEOW_GAP) < MEOW_TIME
	var bob: float = -1.0 if meow or fmod(breath, 1.6) < 0.8 else 0.0
	var hx: float = f   # голова чуть вперёд
	# Хвост торчит за спиной.
	draw_rect(Rect2(-f * 4.0 - (1.0 if f > 0.0 else 0.0), -3.0, 2.0, 6.0), out)
	draw_rect(Rect2(-f * 4.0 - (0.5 if f > 0.0 else 0.5), -2.0, 1.0, 4.0), p1)
	# Тельце.
	draw_rect(Rect2(-4.0, -1.0, 8.0, 5.5), out)
	draw_rect(Rect2(-3.0, 0.0, 6.0, 3.5), base)
	if String(coat.get("pat", "solid")) != "solid":
		draw_rect(Rect2(-2.0 * f - (1.0 if f < 0.0 else 0.0), 0.0, 2.0, 2.0), p1)
	draw_rect(Rect2(1.0 if f > 0.0 else -3.0, 2.5, 2.0, 1.0), p2)
	# Голова с ушками.
	draw_rect(Rect2(hx - 4.0, -7.0 + bob, 8.0, 7.0), out)
	draw_rect(Rect2(hx - 4.0, -9.0 + bob, 3.0, 3.0), out)
	draw_rect(Rect2(hx + 1.0, -9.0 + bob, 3.0, 3.0), out)
	draw_rect(Rect2(hx - 3.0, -6.0 + bob, 6.0, 5.0), base)
	draw_rect(Rect2(hx - 3.0, -8.0 + bob, 1.0, 2.0), p1)
	draw_rect(Rect2(hx + 2.0, -8.0 + bob, 1.0, 2.0), p1)
	# Глаза и рот: мяукает — рот открыт.
	var eye: Color = coat.get("iris", out)
	draw_rect(Rect2(hx - 2.0 + (1.0 if f > 0.0 else 0.0), -4.0 + bob, 1.0, 2.0), eye)
	draw_rect(Rect2(hx + 1.0 + (1.0 if f > 0.0 else 0.0) - 1.0, -4.0 + bob, 1.0, 2.0), eye)
	if meow:
		draw_rect(Rect2(hx + (0.0 if f > 0.0 else -1.0), -2.0 + bob, 1.0, 1.0), C_MOUTH)
	if state == St.HOME:
		_heart(Vector2(-3.0, -18.0 - _home_t * 6.0).round())
		return
	if state == St.CARRIED:
		return
	# Зовёт на помощь: «Мяу!» и знак над головой — его видно с улицы.
	var font: Font = ThemeDB.fallback_font
	var top: float = -13.0 + roundf(sin(breath * 3.0))
	var mark: String = "!"
	var mw: float = font.get_string_size(mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var mp: Vector2 = Vector2(-mw * 0.5, top)
	for o in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		draw_string(font, mp + o, mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.13, 0.10, 0.13))
	draw_string(font, mp, mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_MARK)
	if meow:
		var word: String = Tr.s("мяу!")
		var ww: float = font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		var wp: Vector2 = Vector2(-ww * 0.5 + f * 12.0, top - 9.0)
		draw_rect(Rect2(wp.x - 2.0, wp.y - 7.0, ww + 4.0, 9.0), Color(0.13, 0.10, 0.13, 0.75))
		draw_string(font, wp, word, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(1.0, 0.95, 0.8))
