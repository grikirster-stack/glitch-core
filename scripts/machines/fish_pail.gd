class_name FishPail
extends MachineBase
## Копилка (docs/workers.md, этап 1): казна хозяйства — кошка-копилка с прорезью. На
## рассвете каждый работник рядом (не дальше PAIL_REACH клеток) берёт из неё рыбку за смену.
## Пусто — работники сидят и ждут, но не уходят.
##
## E — положить рыбки из своего кошелька (PAIL_STEP за нажатие). Кошелёк живёт в профиле
## игрока, поэтому платит свой герой (Player._pail_put), а хосту идёт команда «положил n».
## Снял свою копилку — рыбки вернулись в кошелёк. Чужую копилку не открыть и не забрать.
## (Прежде называлась «ведёрко»; с ведром для воды его путали — и по имени, и по рисунку.)

const ACT_PUT: int = 1
const NET_TAIL: int = 3
const C_BODY: Color = Color("#F4EEE6")
const C_BODY_D: Color = Color("#C9C3B5")
const C_BODY_HI: Color = Color("#FFFFFF")
const C_EAR: Color = Color("#FF9AB0")
const C_SLOT: Color = Color("#2A1E24")
const C_COLLAR: Color = Color("#E0483E")
const C_BELL: Color = Color("#FFD24A")
const C_FISH: Color = Color("#6FB8E8")
const C_FISH_D: Color = Color("#4E8FC0")

var fish: int = 0
var owner_uid: int = -1
var owner_nick: String = ""
## Сколько рыбок тени вытащили этой ночью (не больше PAIL_NIGHT_LOSS) и в какую смену.
var robbed: int = 0
var robbed_day: int = -1


func _init() -> void:
	kind = "Pail"
	z_index = 3


func owned_by(uid: int) -> bool:
	if owner_uid < 0:
		return true
	return owner_uid == uid or (Net.is_client() and owner_uid == Chest.owner_tag(uid))


func is_owner(hero) -> bool:
	var uid: int = WormPets.uid_of(hero)
	if owner_uid == uid:
		return true
	if owner_uid == 0 and WormPets.is_local(hero):
		owner_uid = uid
		return true
	return false


func mine(hero) -> bool:
	if owner_uid < 0:
		return true
	return is_owner(hero) if Net.is_authority() else owned_by(WormPets.uid_of(hero))


func stamp(hero) -> void:
	owner_uid = WormPets.uid_of(hero)
	owner_nick = String(hero.get("nick")) if hero != null and hero.get("nick") != null else ""


func room() -> int:
	return maxi(0, Balance.PAIL_CAP - fish)


## Положить n рыбок (хост). Возвращает, сколько легло.
func put(n: int) -> int:
	var take: int = clampi(n, 0, room())
	if take > 0:
		fish += take
		queue_redraw()
	return take


## Работник берёт n рыбок (хост). false — столько нет.
func take(n: int) -> bool:
	if n <= 0 or fish < n:
		return false
	fish -= n
	queue_redraw()
	return true


# ------------------------------------------------------------------ НОЧЬ И ТЕНИ
## Ночью тень (не та, что боится света) тянется к копилке и вытаскивает по рыбке. За ночь из
## одной копилки — не больше PAIL_NIGHT_LOSS. Прогонишь тень сиреной, звоном сторожа или
## рассеешь — она бросит рыбки, и они вернутся. (Phantom._shade_tick, docs/workers.md § 8.)

func _robbed_now() -> int:
	return robbed if robbed_day == Game.day_number else 0


## Утро после кражи (хост): хозяину — сколько унесли и как это остановить.
func _process(delta: float) -> void:
	super(delta)
	if robbed > 0 and robbed_day >= 0 and robbed_day < Game.day_number and Net.is_authority():
		_tell_owner("Ночью тени унесли из копилки %s. Поставь рядом пост сторожа — он прогонит их звоном." % fishes(robbed),
				Color(1.0, 0.8, 0.6))
		robbed = 0


## Есть ли тени что тащить: ночь, рыбки есть, ночной предел не выбран — и хозяин в игре
## (на сервере копилку того, кто вышел, тени не трогают: защитить её некому).
func can_be_robbed() -> bool:
	return fish > 0 and Game.is_night() and _robbed_now() < Balance.PAIL_NIGHT_LOSS and _owner_hero() != null


## Тень вытащила рыбку (хост). false — тащить нечего.
func rob() -> bool:
	if not Net.is_authority() or not can_be_robbed():
		return false
	var first: bool = _robbed_now() == 0
	robbed = _robbed_now() + 1
	robbed_day = Game.day_number
	fish -= 1
	Farm.note(owner_uid, "lost", 1)
	Sfx.play_at("pickup", global_position, -10.0, 0.6)
	if first:
		_tell_owner("Тень таскает рыбки из копилки! Прогони её — импульсом, сиреной или звоном сторожа, — и она их бросит.",
				Color(1.0, 0.75, 0.55))
	queue_redraw()
	return true


## Тень бросила n рыбок (хост): обратно в копилку, что не влезло — хозяину в кошелёк.
func give_back(n: int) -> void:
	if not Net.is_authority() or n <= 0:
		return
	var got: int = put(n)
	if got < n:
		Game.give_fish(_owner_hero(), n - got)
	robbed = maxi(0, _robbed_now() - n)
	Farm.note(owner_uid, "lost", -n)
	Sfx.play_at("coin", global_position, -8.0, 1.2)
	_tell_owner("Тень бросила рыбки: %s — снова в копилке." % fishes(n) if got >= n
			else "Тень бросила рыбки: %s — тебе в кошелёк." % fishes(n), Color(0.75, 1.0, 0.7))


## Герой-хозяин копилки, если он в игре (null — нет).
func _owner_hero() -> Node2D:
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and owner_uid >= 0 and is_owner(h):
			return h
	return null


func _tell_owner(text: String, color: Color) -> void:
	var h: Node2D = _owner_hero()
	if h != null and h.has_method("tell"):
		h.tell(text, color)


## Команда героя клиента (InvOps, как у нейрона): положил arg рыбок. Что не влезло —
## возвращается ему в кошелёк.
func net_cmd(p, act: int, arg: int) -> String:
	if act != ACT_PUT or not is_owner(p):
		return ""
	var got: int = put(arg)
	if got < arg:
		Game.give_fish(p, arg - got)
	return ""


## Сколько работников хозяина кормится из этой копилки.
func workers_near() -> int:
	var n: int = 0
	for m in Workers.places():
		var w: Workplace = m
		if w.worker <= 0 or (owner_uid >= 0 and w.owner_uid >= 0 and w.owner_uid != owner_uid):
			continue
		var dc: Vector2i = w.cell - cell
		if absi(dc.x) <= Balance.PAIL_REACH and absi(dc.y) <= Balance.PAIL_REACH:
			n += 1
	return n


## «1 рыбка», «3 рыбки», «5 рыбок».
static func fishes(n: int) -> String:
	return "%d %s" % [n, Lore._plural(n, PackedStringArray(["рыбка", "рыбки", "рыбок"]))]


## «на 1 смену», «на 3 смены», «на 5 смен».
static func shifts(n: int) -> String:
	return "%d %s" % [n, Lore._plural(n, PackedStringArray(["смену", "смены", "смен"]))]


## На сколько смен копилки с n рыбками хватит работникам рядом: 0 — на смену мало,
## −1 — работников рядом нет.
func shifts_left(n: int) -> int:
	var workers: int = workers_near()
	if workers <= 0:
		return -1
	return int(n / (workers * Balance.WORKER_PAY))


## То же коротко, для подсказки: «на 4 смены», «на смену мало», «работников нет».
func lasts(n: int) -> String:
	var left: int = shifts_left(n)
	if left < 0:
		return "работников нет"
	return "на %s" % shifts(left) if left > 0 else "на смену мало"


## И фразой, для строки герою, который положил рыбки.
func lasts_line(n: int) -> String:
	var left: int = shifts_left(n)
	if left < 0:
		return "Работников рядом пока нет."
	return "Работникам рядом хватит на %s." % shifts(left) if left > 0 else "Работникам рядом на смену пока мало."


## Плашка ПК вмещает около 60 знаков вместе с « · [X] — забрать» (сценарий workers).
func logic_hint() -> String:
	if fish >= Balance.PAIL_CAP:
		return "Копилка полна: %s, %s" % [fishes(fish), lasts(fish)]
	return "[E] — положить рыбки: %d из %d, %s" % [fish, Balance.PAIL_CAP, lasts(fish)]


func pickup_denied() -> String:
	return pickup_denied_for(Game.player)


## То же для героя hero: у хоста копилку снимает и прокси клиента, а не только свой герой.
func pickup_denied_for(hero) -> String:
	if owner_uid >= 0 and hero != null and is_instance_valid(hero) and not mine(hero):
		return "Это копилка котика %s" % (owner_nick if owner_nick != "" else "другого игрока")
	return ""


func _on_destroyed() -> void:
	# Рыбки — хозяину в кошелёк (он в игре: чужую копилку не снять).
	if fish > 0 and Net.is_authority():
		var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
		for h in heroes:
			if h != null and is_instance_valid(h) and is_owner(h):
				Game.give_fish(h, fish)
				break
	fish = 0
	super()


func _draw() -> void:
	# Кошка-копилка: ушки, прорезь на макушке, красный ошейник с бубенчиком. Из прорези
	# торчит рыбий хвост — чем больше рыбок, тем выше.
	for s in [-1.0, 1.0]:
		# Ушко: три ступеньки к кончику, внутри розовое (s — сторона; рисунок зеркален
		# относительно середины между клетками −1 и 0).
		var x0: float = -6.0 if s < 0.0 else 2.0
		var tip: float = -5.0 if s < 0.0 else 4.0
		draw_rect(Rect2(x0, -5.0, 4.0, 2.0), C_BODY_D)
		draw_rect(Rect2(tip - 1.0, -6.0, 3.0, 1.0), C_BODY_D)
		draw_rect(Rect2(tip, -7.0, 1.0, 1.0), C_BODY_D)
		draw_rect(Rect2(tip, -6.0, 1.0, 2.0), C_EAR)
	draw_rect(Rect2(-6.0, -3.0, 12.0, 11.0), C_BODY_D)
	draw_rect(Rect2(-5.0, -3.0, 10.0, 10.0), C_BODY)
	draw_rect(Rect2(-5.0, -3.0, 1.0, 10.0), C_BODY_HI)
	draw_rect(Rect2(-2.0, -3.0, 4.0, 1.0), C_SLOT)
	draw_rect(Rect2(-3.0, 0.0, 1.0, 2.0), C_SLOT)
	draw_rect(Rect2(2.0, 0.0, 1.0, 2.0), C_SLOT)
	draw_rect(Rect2(-1.0, 2.0, 2.0, 1.0), C_EAR)
	draw_rect(Rect2(-5.0, 4.0, 10.0, 1.0), C_COLLAR)
	draw_rect(Rect2(-1.0, 5.0, 2.0, 2.0), C_BELL)
	var level: int = 3 if has_meta("icon") else clampi(int(ceil(float(fish) / 8.0)), 0, 4) if fish > 0 else 0
	if level > 0:
		var top: float = -3.0 - float(level)
		draw_rect(Rect2(-2.0, top, 1.0, 1.0), C_FISH_D)
		draw_rect(Rect2(1.0, top, 1.0, 1.0), C_FISH_D)
		if level > 1:
			draw_rect(Rect2(-2.0, top + 1.0, 4.0, float(level) - 1.0), C_FISH)


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["fish"] = fish
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	d["owner_nick"] = owner_nick
	if robbed > 0:
		d["robbed"] = [robbed, robbed_day]
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	fish = clampi(int(d.get("fish", 0)), 0, Balance.PAIL_CAP)
	owner_uid = int(d.get("owner_uid", -1))
	owner_nick = String(d.get("owner_nick", "")).substr(0, 24)
	var rb = d.get("robbed")
	robbed = clampi(int(rb[0]), 0, Balance.PAIL_NIGHT_LOSS) if rb is Array and (rb as Array).size() >= 2 else 0
	robbed_day = int(rb[1]) if rb is Array and (rb as Array).size() >= 2 else -1
	queue_redraw()


## Хвост после базы: рыбок u8 · метка хозяина u16 (0xFFFF — ничьё).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = clampi(fish, 0, 255)
	b.encode_u16(o + 1, 0xFFFF if owner_uid < 0 else Chest.owner_tag(owner_uid))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	if int(b[o]) != fish:
		fish = int(b[o])
		queue_redraw()
	var u: int = b.decode_u16(o + 1)
	owner_uid = -1 if u == 0xFFFF else u
	return o + NET_TAIL
