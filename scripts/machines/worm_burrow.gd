class_name WormBurrow
extends MachineBase
## Нора ручного червя (docs/worms.md, этап 1). Дом одного червя: отсюда он уходит в рейс
## под землю и сюда возвращается с грузом. Пока червь в рейсе, в мире его нет — ни пути,
## ни строки в сети; дома он выглядывает из норы (рисует сама нора).
##
## Рейс: рядом (PET_LINK_CELLS) нужны кормушка с лакомством и ящик запроса, где есть
## место. Червь съедает одно лакомство, уходит на PET_TRIP секунд и кладёт в ящик груз
## по образцу ящика. Нет еды — спит, не пропадает; нет ящика или он полон — ждёт.
##
## Червя и его счёт рейсов хранит нора: сохранение и сеть — общим путём машин. Нору с
## червём не разобрать и не сломать; переезд — E по своей пустой норе («позвать»).
## Считает хост; клиент рисует по состоянию из net_state.

enum St { EMPTY, HOME, AWAY, SLEEP, WAIT }
## Почему червь не уходит в рейс (подсказка и значок над норой).
enum Why { NONE, NO_FEEDER, HUNGRY, NO_BOX, BOX_FULL }

const C_EARTH: Color = Color("#8A6A50")
const C_EARTH_HI: Color = Color("#A8845F")
const C_EARTH_D: Color = Color("#5E4636")
const C_HOLE: Color = Color("#2A1E24")
const C_OUT: Color = Color("#2A1E24")
const C_HEART: Color = Color("#FF6A8A")
const NET_TAIL: int = 7

## Хозяин: uid профиля героя (одиночная игра — 0); -1 — ничья (поставлена не игроком).
## У клиента здесь метка хоста (Chest.owner_tag), как у сундука.
var owner_uid: int = -1
var owner_nick: String = ""
## Окрас хозяина (Avatar.CAT_COATS) — цвет бантика червя.
var coat: int = 0
var has_worm: bool = false
var name_i: int = 0
## Рейсов сделано: рост червя и мастерство хозяина (этап 2).
var trips: int = 0
var state: int = St.EMPTY
var why: int = Why.NONE
## Что несёт из рейса.
var cargo_id: int = IDs.I.NONE
## Хост: до конца рейса или до следующей попытки уйти, с.
var _timer: float = 0.0
var _t: float = 0.0
var _pet_t: float = 0.0
var _hungry_said: bool = false


func _init() -> void:
	kind = "WormBurrow"
	z_index = 3


func has_time_animation() -> bool:
	return has_worm or _pet_t > 0.0


func worm_name() -> String:
	return WormPets.worm_name(name_i)


## Своя ли нора герою с таким uid (у клиента в owner_uid — метка хоста; ничья — своя всем).
func owned_by(uid: int) -> bool:
	if owner_uid < 0:
		return true
	return owner_uid == uid or (Net.is_client() and owner_uid == Chest.owner_tag(uid))


## Хозяин ли hero — для того, кто считает нору (хост, одиночная). Нора из одиночной игры
## (хозяин 0) — героя этого компьютера: в сетевой игре у него свой uid, и нора
## переписывается на него, иначе свой червь стал бы чужим.
func is_owner(hero) -> bool:
	var uid: int = WormPets.uid_of(hero)
	if owner_uid == uid:
		return true
	if owner_uid == 0 and WormPets.is_local(hero):
		owner_uid = uid
		return true
	return false


## Игрок поставил нору: она помнит, чья.
func stamp(hero) -> void:
	owner_uid = WormPets.uid_of(hero)
	owner_nick = String(hero.get("nick")) if hero != null and hero.get("nick") != null else ""
	coat = _coat_of(hero)
	queue_redraw()


static func _coat_of(hero) -> int:
	if hero == null or hero.get("look") == null:
		return 0
	return clampi(Avatar.resolve(int(hero.get("look")), Profile.Look.COLOR), 0, Avatar.CAT_COATS.size() - 1)


## Приручённый червь заселяется (хост): хозяин — hero, имя — по seed.
func adopt(hero, seed: int) -> void:
	stamp(hero)
	has_worm = true
	name_i = posmod(seed, WormPets.NAMES.size())
	trips = 0
	cargo_id = IDs.I.NONE
	_hungry_said = false
	_settle()
	_pet_t = 1.6


## Червь переезжает сюда из другой норы того же хозяина (хост).
func move_in(from: WormBurrow) -> void:
	owner_uid = from.owner_uid
	owner_nick = from.owner_nick
	coat = from.coat
	has_worm = true
	name_i = from.name_i
	trips = from.trips
	cargo_id = IDs.I.NONE
	_hungry_said = false
	from.clear()
	_settle()
	_pet_t = 1.6


## Нора опустела: червь переехал.
func clear() -> void:
	has_worm = false
	trips = 0
	cargo_id = IDs.I.NONE
	progress = 0.0
	_go(St.EMPTY, Why.NONE)


func _settle() -> void:
	progress = 0.0
	_timer = Balance.PET_REST
	_go(St.HOME, Why.NONE)


func _go(s: int, w: int) -> void:
	if s == state and w == why:
		return
	state = s
	why = w
	queue_redraw()


func _process(delta: float) -> void:
	super(delta)
	_t += delta
	_pet_t = maxf(0.0, _pet_t - delta)
	if not has_worm or not Net.is_authority():
		return
	_timer -= delta
	if state == St.AWAY:
		progress = clampf(1.0 - _timer / Balance.PET_TRIP, 0.0, 1.0)
		if _timer <= 0.0:
			_come_back()
	elif _timer <= 0.0:
		_timer = 1.0
		_try_leave()


## Уйти в рейс, если есть куда нести и что есть.
func _try_leave() -> void:
	var box: RequestBox = linked_box()
	if box == null:
		_go(St.WAIT, Why.NO_BOX)
		return
	var want: int = box.wanted()
	if not box.has_room(want, WormPets.cargo_count(want)):
		_go(St.WAIT, Why.BOX_FULL)
		return
	var feeder: WormFeeder = linked_feeder()
	if feeder == null:
		_go(St.WAIT, Why.NO_FEEDER)
		return
	if not feeder.eat_one():
		_go(St.SLEEP, Why.HUNGRY)
		if not _hungry_said:
			_hungry_said = true
			_tell_owner("%s проголодался и уснул. Положи лакомство в кормушку у норы." % worm_name(),
					Color(1.0, 0.8, 0.6))
		return
	_hungry_said = false
	cargo_id = want
	_timer = Balance.PET_TRIP
	progress = 0.0
	_go(St.AWAY, Why.NONE)
	_sound("pickup", -10.0, 0.7)


## Вернулся: груз — в ящик запроса (не влезло или ящик сняли — у норы на земле).
func _come_back() -> void:
	var n: int = WormPets.cargo_count(cargo_id)
	var left: int = n
	var box: RequestBox = linked_box()
	if box != null:
		left = box.put(cargo_id, n)
	if left > 0:
		ItemEntity.drop(cargo_id, left, global_position + Vector2(0.0, -6.0))
	trips += 1
	if trips == 1:
		_tell_owner("%s вернулся из первого рейса: %s × %d. Загляни в ящик запроса!"
				% [worm_name(), DB.item_name(cargo_id), n], Color(0.75, 1.0, 0.7))
	cargo_id = IDs.I.NONE
	_settle()
	_sound("pickup", -8.0, 1.2)


## Ближайшая кормушка не дальше PET_LINK_CELLS клеток.
func linked_feeder() -> WormFeeder:
	return _linked(true) as WormFeeder


## Ближайший ящик запроса не дальше PET_LINK_CELLS клеток.
func linked_box() -> RequestBox:
	return _linked(false) as RequestBox


func _linked(feeder: bool) -> MachineBase:
	var best: MachineBase = null
	var best_d: int = 1 << 30
	var r: int = Balance.PET_LINK_CELLS
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var m = World.machines.get(cell + Vector2i(dx, dy))
			if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
				continue
			if (feeder and not (m is WormFeeder)) or (not feeder and not (m is RequestBox)):
				continue
			var d: int = dx * dx + dy * dy
			if d < best_d:
				best_d = d
				best = m
	return best


func _owner_hero() -> Node2D:
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and is_owner(h):
			return h
	return null


func _tell_owner(text: String, color: Color) -> void:
	var h: Node2D = _owner_hero()
	if h != null and h.has_method("tell"):
		h.tell(text, color)


func _sound(id: String, db: float, pitch: float) -> void:
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


# ------------------------------------------------------------------ ИГРОК

## E у норы (хост и одиночная): погладить своего червя, позвать его в пустую нору.
func interact(p) -> void:
	if p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	if not has_worm:
		if owner_uid >= 0 and not is_owner(p):
			p.tell("Это нора другого котика%s." % (" — %s" % owner_nick if owner_nick != "" else ""),
					Color(1.0, 0.8, 0.6))
			return
		var from: WormBurrow = WormPets.home_of(p)
		if from == null:
			p.tell("Нора пуста. Найди червя в глубине и угости его три раза — он поселится здесь.",
					Color(0.85, 0.9, 1.0))
			return
		if from.state == St.AWAY:
			p.tell("%s в рейсе. Позови его, когда вернётся." % from.worm_name(), Color(1.0, 0.8, 0.6))
			return
		move_in(from)
		_sound("pickup", -8.0, 1.2)
		p.tell("%s переехал в эту нору!" % worm_name(), Color(0.75, 1.0, 0.7))
		return
	if not is_owner(p):
		p.tell("Здесь живёт %s — червь котика %s." % [worm_name(), owner_nick if owner_nick != "" else "по соседству"],
				Color(0.85, 0.9, 1.0))
		return
	_pet_t = 1.2
	_sound("cat_meow", -12.0, 1.6)
	p.tell(status_line(), Color(1.0, 0.85, 0.9))


## Что сейчас делает червь — одной фразой хозяину.
func status_line() -> String:
	var who: String = worm_name()
	match state:
		St.AWAY:
			return "%s в рейсе: несёт %s. Вернётся через %d с." % [who, DB.item_name(cargo_id).to_lower(),
					int(ceil(maxf(0.0, _timer)))]
		St.SLEEP:
			return "%s голоден и спит. Положи лакомство в кормушку у норы." % who
		St.WAIT:
			return "%s ждёт: %s." % [who, _why_text()]
	return "Мур! %s доволен. Рейсов: %d." % [who, trips]


func _why_text() -> String:
	match why:
		Why.NO_FEEDER:
			return "рядом нет кормушки"
		Why.NO_BOX:
			return "рядом нет ящика запроса"
		Why.BOX_FULL:
			return "ящик запроса полон"
	return "кормушка пуста"


## Подсказка HUD (ET_LOGIC): читает и клиент — только то, что ходит по сети.
func logic_hint() -> String:
	# Кто считает нору, знает хозяина точно; клиент сверяет метку хоста.
	var mine: bool = owner_uid < 0
	if not mine:
		mine = is_owner(UI.player) if Net.is_authority() else owned_by(WormPets.uid_of(UI.player))
	if not has_worm:
		return "[E] — нора пуста: приручи червя или позови своего" if mine else "Нора другого котика"
	if not mine:
		return "Здесь живёт %s — червь другого котика" % worm_name()
	var tail: String = "дома, рейсов: %d" % trips
	match state:
		St.AWAY:
			tail = "в рейсе, ещё %d с" % int(ceil((1.0 - progress) * Balance.PET_TRIP))
		St.SLEEP:
			tail = "спит: кормушка пуста"
		St.WAIT:
			tail = "ждёт: %s" % _why_text()
	return "[E] — погладить: %s · %s" % [worm_name(), tail]


## Нору с червём не забрать: сначала переезд.
func pickup_denied() -> String:
	return "В норе живёт %s. Позови его в другую нору — тогда эту можно забрать." % worm_name() if has_worm else ""


## Червя в норе не достать: тени и налёт её не ломают.
func take_damage(amount: float) -> void:
	if has_worm:
		return
	super(amount)


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	var icon: bool = has_meta("icon")
	# Тёмный вход с брёвнышками по бокам; холмик спереди рисуется поверх головы червя.
	draw_rect(Rect2(-5.0, -3.0, 10.0, 9.0), C_HOLE)
	draw_rect(Rect2(-4.0, -4.0, 8.0, 1.0), C_HOLE)
	draw_rect(Rect2(-3.0, -5.0, 6.0, 1.0), C_HOLE)
	draw_rect(Rect2(-6.0, -3.0, 1.0, 9.0), C_EARTH_D)
	draw_rect(Rect2(5.0, -3.0, 1.0, 9.0), C_EARTH_D)
	if icon:
		_draw_head(Vector2(0.0, -2.0), BiomeStyle.WORMS["meadow"], Avatar.CAT_COATS[0]["base"], false)
		_draw_mound()
		return
	if not has_worm or state == St.AWAY:
		_draw_mound()
		if has_worm:
			_draw_progress(-9.0)   # в рейсе: полоска «скоро вернётся»
		return
	var style: Dictionary = BiomeStyle.worm(World.biome)
	var bow: Color = Avatar.CAT_COATS[clampi(coat, 0, Avatar.CAT_COATS.size() - 1)]["base"]
	var asleep: bool = state == St.SLEEP
	var bob: float = 3.0 if asleep else roundf(sin(_t * 2.4) * 1.0)
	_draw_head(Vector2(0.0, -3.0 + bob), style, bow, asleep)
	_draw_mound()
	var font: Font = ThemeDB.fallback_font
	if asleep:
		var ph: float = fmod(_t * 0.5, 1.0)
		draw_string(font, Vector2(7.0, -5.0 - roundf(ph * 6.0)), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
				Color(0.85, 0.9, 1.0, 1.0 - ph))
	elif state == St.WAIT:
		draw_string(font, Vector2(7.0, -6.0), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#FFD84A"))
	# Имя на тёмной плашке над норой.
	var label: String = worm_name()
	var lw: float = ceilf(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x)
	draw_rect(Rect2(-roundf(lw * 0.5) - 3.0, -25.0, lw + 6.0, 11.0), Color(0.12, 0.09, 0.14, 0.75))
	draw_string(font, Vector2(-roundf(lw * 0.5), -16.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#FFF2D8"))
	if _pet_t > 0.0:
		var up: float = roundf((1.0 - _pet_t / 1.6) * 8.0)
		_heart(Vector2(-3.0, -33.0 - up))


## Холмик земли у входа: закрывает низ головы — червь выглядывает из норы.
func _draw_mound() -> void:
	draw_rect(Rect2(-8.0, 3.0, 16.0, 5.0), C_EARTH_D)
	draw_rect(Rect2(-7.0, 2.0, 14.0, 5.0), C_EARTH)
	draw_rect(Rect2(-6.0, 2.0, 12.0, 1.0), C_EARTH_HI)
	draw_rect(Rect2(-4.0, 5.0, 3.0, 1.0), C_EARTH_D)
	draw_rect(Rect2(2.0, 4.0, 2.0, 1.0), C_EARTH_D)


## Голова ручного червя: круглое колечко, как у дикого, брюшко, усики с огоньками, бантик.
## Он слепой — глазки зажмурены: дома улыбается, во сне — ровные чёрточки.
func _draw_head(at: Vector2, style: Dictionary, bow: Color, asleep: bool) -> void:
	var body: Color = style.get("body", Color("#C9779E"))
	var belly: Color = style.get("belly", Color("#E8A7C2"))
	var dark: Color = style.get("dark", Color("#8E4A72"))
	var spot: Color = style.get("spot", Color("#7FE6D2"))
	# Усики — за головой.
	var wig: float = 0.0 if asleep else roundf(sin(_t * 5.0) * 1.0)
	for s in [-1.0, 1.0]:
		var root: Vector2 = at + Vector2(2.0 * s - (1.0 if s < 0.0 else 0.0), -7.0)
		draw_rect(Rect2(root, Vector2(1.0, 3.0)), C_OUT)
		draw_rect(Rect2(root + Vector2(s + wig * s - (1.0 if s < 0.0 else 0.0), -2.0), Vector2(2.0, 2.0)), spot)
	# Круглая голова: контур и колечко тремя прямоугольниками.
	for r in [Rect2(-3.0, -6.0, 7.0, 11.0), Rect2(-4.0, -5.0, 9.0, 9.0), Rect2(-5.0, -4.0, 11.0, 7.0)]:
		draw_rect(Rect2(at + (r as Rect2).position, (r as Rect2).size), C_OUT)
	for r2 in [Rect2(-2.0, -5.0, 5.0, 9.0), Rect2(-3.0, -4.0, 7.0, 7.0), Rect2(-4.0, -3.0, 9.0, 5.0)]:
		draw_rect(Rect2(at + (r2 as Rect2).position, (r2 as Rect2).size), body)
	draw_rect(Rect2(at + Vector2(-3.0, 0.0), Vector2(7.0, 2.0)), belly)
	draw_rect(Rect2(at + Vector2(-2.0, 2.0), Vector2(5.0, 1.0)), belly)
	draw_rect(Rect2(at + Vector2(-2.0, -5.0), Vector2(3.0, 1.0)), body.lightened(0.25))
	# Зажмуренные глазки и рот.
	for ex in [-3.0, 1.0]:
		if asleep:
			draw_rect(Rect2(at + Vector2(ex, -2.0), Vector2(3.0, 1.0)), C_OUT)
		else:
			draw_rect(Rect2(at + Vector2(ex, -2.0), Vector2(1.0, 1.0)), C_OUT)
			draw_rect(Rect2(at + Vector2(ex + 1.0, -3.0), Vector2(1.0, 1.0)), C_OUT)
			draw_rect(Rect2(at + Vector2(ex + 2.0, -2.0), Vector2(1.0, 1.0)), C_OUT)
	draw_rect(Rect2(at + Vector2(-1.0, 0.0), Vector2(3.0, 1.0)), dark)
	# Бантик цвета хозяина — сбоку.
	draw_rect(Rect2(at + Vector2(4.0, -6.0), Vector2(5.0, 4.0)), C_OUT)
	draw_rect(Rect2(at + Vector2(5.0, -5.0), Vector2(1.0, 2.0)), bow)
	draw_rect(Rect2(at + Vector2(7.0, -5.0), Vector2(1.0, 2.0)), bow)
	draw_rect(Rect2(at + Vector2(6.0, -5.0), Vector2(1.0, 1.0)), bow.darkened(0.3))


func _heart(p: Vector2) -> void:
	draw_rect(Rect2(p + Vector2(0, 0), Vector2(2, 1)), C_HEART)
	draw_rect(Rect2(p + Vector2(3, 0), Vector2(2, 1)), C_HEART)
	draw_rect(Rect2(p + Vector2(-1, 1), Vector2(7, 2)), C_HEART)
	draw_rect(Rect2(p + Vector2(0, 3), Vector2(5, 1)), C_HEART)
	draw_rect(Rect2(p + Vector2(1, 4), Vector2(3, 1)), C_HEART)
	draw_rect(Rect2(p + Vector2(2, 5), Vector2(1, 1)), C_HEART)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	# -1 не пишем: нора без ключа — ничья (как сундук).
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	d["owner_nick"] = owner_nick
	d["coat"] = coat
	if has_worm:
		d["worm"] = {"name": name_i, "trips": trips, "state": state, "why": why, "cargo": cargo_id,
				"timer": _timer}
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	owner_uid = int(d.get("owner_uid", -1))
	owner_nick = String(d.get("owner_nick", "")).substr(0, 24)
	coat = clampi(int(d.get("coat", 0)), 0, Avatar.CAT_COATS.size() - 1)
	var w = d.get("worm")
	has_worm = w is Dictionary
	if has_worm:
		name_i = posmod(int(w.get("name", 0)), WormPets.NAMES.size())
		trips = maxi(0, int(w.get("trips", 0)))
		state = clampi(int(w.get("state", St.HOME)), St.HOME, St.WAIT)
		why = clampi(int(w.get("why", Why.NONE)), Why.NONE, Why.BOX_FULL)
		cargo_id = int(w.get("cargo", IDs.I.NONE))
		_timer = clampf(float(w.get("timer", 0.0)), 0.0, Balance.PET_TRIP)
		if state == St.AWAY and WormPets.cargo_count(cargo_id) <= 0:
			state = St.HOME   # груз из другой версии игры: рейс заново
	else:
		state = St.EMPTY
		why = Why.NONE
	queue_redraw()


# ------------------------------------------------------------------ СЕТЬ
## Хвост после базы (NET_TAIL): состояние u8 (биты 0–2 — St, бит 3 — червь есть, биты
## 4–6 — Why, бит 7 — сердечко: погладили или заселился) · имя u8 · окрас хозяина u8 ·
## метка хозяина u16 (0xFFFF — ничья) · рейсы u16. Доля рейса идёт в progress базы.

func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = (state & 7) | (8 if has_worm else 0) | ((why & 7) << 4) | (0x80 if _pet_t > 0.4 else 0)
	b[o + 1] = name_i & 0xFF
	b[o + 2] = coat & 0xFF
	b.encode_u16(o + 3, 0xFFFF if owner_uid < 0 else Chest.owner_tag(owner_uid))
	b.encode_u16(o + 5, clampi(trips, 0, 0xFFFF))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	has_worm = (b[o] & 8) != 0
	state = clampi(b[o] & 7, St.EMPTY, St.WAIT)
	why = clampi((b[o] >> 4) & 7, Why.NONE, Why.BOX_FULL)
	name_i = posmod(int(b[o + 1]), WormPets.NAMES.size())
	coat = clampi(int(b[o + 2]), 0, Avatar.CAT_COATS.size() - 1)
	var u: int = b.decode_u16(o + 3)
	owner_uid = -1 if u == 0xFFFF else u
	trips = b.decode_u16(o + 5)
	if (b[o] & 0x80) != 0 and _pet_t <= 0.0:
		_pet_t = 1.2
	queue_redraw()
	return o + NET_TAIL
