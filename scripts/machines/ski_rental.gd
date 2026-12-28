class_name SkiRental
extends MachineBase
## Прокат (docs/ski.md, пакет 3): деревянный домик с полосатым навесом у входа на курорт.
## ПКМ — выбрать, что взять (санки, лыжи, сноуборд: «поворот» постройки), E — взять за
## рыбок из своего кошелька. Рыбки — в профиле игрока, поэтому платит свой герой
## (Player._rent); герою клиента предмет кладёт хост (InvOp.RENT).
##
## Снаряжение выдаётся на срок (Game.rent_minutes): в рюкзак ложится прокатная копия
## (Balance.RENT_ITEM), срок ведёт герой (Player.rent_left), по истечении копия
## возвращается в прокат.
##
## У проката есть хозяин — кто его поставил или занял. Хозяин катается бесплатно, рыбки
## остальных идут ему. Хозяин погиб или вышел из игры — прокат ничей: его занимает
## первый, кто нажмёт E. Прокатов на карте — не больше Game.rentals_max.

const GEAR: Array = [IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD]
const ACT_CLAIM: int = 1
const NET_TAIL: int = 3
const NO_OWNER: int = 0xFFFF
const CLAIMED: String = "Прокат теперь твой: катайся бесплатно, рыбки гостей — тебе. Выбьешься из сил — прокат освободится"   # i18n: таблица
const C_WOOD: Color = Color("#A86E44")
const C_WOOD_D: Color = Color("#7A4A2C")
const C_AWN: Color = Color("#C0392B")


## Хозяин: uid героя, −1 — ничей. У клиента здесь метка с хоста (Chest.owner_tag),
## −1 — ничей или хозяина нет в игре.
var owner_uid: int = -1
var owner_nick: String = ""
## Срок проката, минут — у клиента с хоста (для подписей); хост берёт Game.rent_minutes.
var net_minutes: int = Balance.RENT_MINUTES


func _init() -> void:
	kind = "SkiRental"
	z_index = 2
	can_turn = true
	turn_steps = 3


## Правила проката игры, которую поднимает этот процесс: флаги --rentals=N и
## --rent-time=МИН важнее настройки хозяина own_max. Итог: {max, minutes}.
static func rules_for_host(args: PackedStringArray, own_max: int) -> Dictionary:
	var out: Dictionary = {"max": clampi(own_max, 0, Balance.RENTALS_LIMIT), "minutes": Balance.RENT_MINUTES}
	for a in args:
		if a.begins_with("--rentals=") and a.substr(10).is_valid_int():
			out["max"] = clampi(int(a.substr(10)), 0, Balance.RENTALS_LIMIT)
		elif a.begins_with("--rent-time=") and a.substr(12).is_valid_int():
			out["minutes"] = clampi(int(a.substr(12)), 1, Balance.RENT_MINUTES_MAX)
	return out


## Сколько прокатов уже стоит на карте.
static func count() -> int:
	var n: int = 0
	for m in World.machines.values():
		if m is SkiRental and is_instance_valid(m):
			n += 1
	return n


## Почему ещё один прокат поставить нельзя ("" — можно): предел хозяина игры.
static func limit_denial() -> String:
	var cap: int = Game.rentals_max
	if count() < cap:
		return ""
	# Целая строка — ключ: её переводит тот, кто покажет (герой — _notify).
	if cap <= 0:
		return "В этой игре прокаты не ставят: так решил хозяин игры"   # i18n: таблица
	if cap == 1:
		return "Прокат на карте уже есть, а больше одного нельзя. Ничей прокат можно занять — подойди и нажми E"   # i18n: таблица
	return Tr.pack("На карте уже %d прокатов — это предел. Ничей прокат можно занять — подойди и нажми E", [cap])


## «9:05» — остаток срока для подписей.
static func clock(sec: float) -> String:
	var s: int = maxi(0, ceili(sec))
	return "%d:%02d" % [s / 60, s % 60]


## Срок проката, минут.
func minutes() -> int:
	return net_minutes if Net.is_client() else Game.rent_minutes


## Герой hero поставил или занял прокат — он хозяин.
func stamp(hero) -> void:
	owner_uid = WormPets.uid_of(hero)
	owner_nick = String(hero.get("nick")) if hero != null and hero.get("nick") != null else ""


## Хозяин, если он сейчас в игре (хост и одиночная); null — хозяина нет.
func owner_hero():
	if owner_uid < 0:
		return null
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and WormPets.uid_of(h) == owner_uid:
			return h
	return null


## Прокат ничей: хозяина не было, он погиб или вышел из игры. Занимает первый, кто нажмёт E.
func vacant() -> bool:
	if Net.is_client():
		return owner_uid < 0
	return owner_hero() == null


## Это прокат героя hero.
func mine(hero) -> bool:
	if hero == null or not is_instance_valid(hero):
		return false
	if Net.is_client():
		return owner_uid >= 0 and owner_uid == Chest.owner_tag(WormPets.uid_of(hero))
	return owner_hero() == hero


## Занять ничей прокат (хост и одиночная). "" — занят, иначе — почему нет.
func claim(hero) -> String:
	if hero == null or not is_instance_valid(hero) or bool(hero.get("dead")):
		return "Прокат не занять"   # i18n: таблица — ключ, переводит показ
	if not vacant():
		# Tr.pack: занять ничей прокат просит и герой клиента (InvOp.NEURON) — переведёт он сам.
		return Tr.pack("Прокат уже занят: хозяин — %s", [owner_nick if owner_nick != "" else Tr.word("другой котик")])
	stamp(hero)
	return ""


## Команда героя клиента (InvOps, «клетка, действие, аргумент»): занять прокат.
func net_cmd(p, act: int, _arg: int) -> String:
	if act != ACT_CLAIM:
		return ""
	return claim(p)


## Хозяин hero погиб: его прокаты становятся ничьими (хост и одиночная). Сколько освободилось.
static func release_owned(hero) -> int:
	var n: int = 0
	for m in World.machines.values():
		if m is SkiRental and is_instance_valid(m) and (m as SkiRental).owner_hero() == hero:
			(m as SkiRental).owner_uid = -1
			(m as SkiRental).owner_nick = ""
			n += 1
	return n


## Гость p взял снаряжение id: рыбки — хозяину (свой прокат — бесплатно).
func pay_owner(p, id: int) -> void:
	var boss = owner_hero()
	if boss == null or boss == p:
		return
	var who: String = String(p.get("nick")) if p.get("nick") != null and String(p.get("nick")) != "" else tr("Котик")
	boss.call("_notify", tr("Твой прокат: %s берёт %s") % [who, Tr.lower(Tr.s(DB.item_name(id)))], Color(1.0, 0.86, 0.5), id)
	Game.give_fish(boss, price(id), "", 0, "rental")


## Что сейчас выбрано на витрине.
func gear() -> int:
	return int(GEAR[posmod(dir, GEAR.size())])


static func price(id: int) -> int:
	return int(Balance.RENT_PRICE.get(id, 0))


func _on_turned() -> void:
	super()
	queue_redraw()


## Есть ли место: клетка и две над ней — воздух без построек.
static func room_ok(c: Vector2i) -> bool:
	for k in 3:
		var cc: Vector2i = c - Vector2i(0, k)
		if not World.in_bounds(cc.x, cc.y) or World.get_tile_v(cc) != IDs.T.AIR:
			return false
		if k > 0 and World.machines.has(cc):
			return false
	return true


## Цена для героя hero: в своём прокате — бесплатно.
func price_for(hero, id: int) -> int:
	return 0 if mine(hero) else price(id)


func hint() -> String:
	if vacant():
		return tr("[E] — занять прокат: он ничей")
	var id: int = gear()
	var cost: String = tr("бесплатно") if mine(Game.player) else tr("за %s") % fish(price(id), true)
	return tr("[E] — %s %s · ПКМ — выбрать") % [Tr.lower(Tr.s(DB.item_name(id))), cost]


## Телефон: выбрать — тап по прокату в режиме стройки (как поворот), взять — кнопка [E].
func touch_hint() -> String:
	if vacant():
		return tr("[E] — занять прокат")
	var id: int = gear()
	var cost: String = tr("бесплатно") if mine(Game.player) else tr("за %s") % fish(price(id), true)
	return tr("[E] — %s %s") % [Tr.lower(Tr.s(DB.item_name(id))), cost]


## Чужой прокат не забрать, пока его хозяин в игре; ничей — можно. На выделенном сервере ничей
## прокат снимает только тот, кто его поставил (MachineBase.pickup_denied_for, Ф5): занять его
## можно, а унести — нет.
func pickup_denied_for(hero) -> String:
	if not vacant() and not mine(hero):
		return Tr.pack("Это прокат котика %s", [owner_nick if owner_nick != "" else Tr.word("другого игрока")])
	return super(hero)


## «3 рыбки», «5 рыбок»; acc — после «за» («за 1 рыбку»).
static func fish(n: int, acc: bool = false) -> String:
	if acc:
		return "%d %s" % [n, Tr.n(n, ["рыбку", "рыбки", "рыбок"])]
	return "%d %s" % [n, Tr.n(n, ["рыбка", "рыбки", "рыбок"])]


func _draw() -> void:
	if has_meta("icon"):
		_draw_icon()
		return
	var floor_y: float = 8.0
	# Домик 30×32: стенка из досок, окошко-витрина, навес в полоску, вывеска.
	var r: Rect2 = Rect2(-15.0, floor_y - 32.0, 30.0, 32.0)
	draw_rect(r, C_WOOD)
	var y: float = r.position.y + 3.0
	while y < r.end.y:
		draw_rect(Rect2(r.position.x, y, r.size.x, 1.0), C_WOOD_D)
		y += 4.0
	draw_rect(Rect2(r.position.x, r.position.y, 1.0, r.size.y), C_WOOD.lightened(0.2))
	draw_rect(Rect2(r.end.x - 1.0, r.position.y, 1.0, r.size.y), C_WOOD_D)
	# Навес.
	for i in 8:
		var c: Color = C_AWN if i % 2 == 0 else Color("#F2F6FB")
		draw_rect(Rect2(r.position.x - 3.0 + float(i) * 4.5, r.position.y - 5.0, 4.5, 5.0), c)
	draw_rect(Rect2(r.position.x - 3.0, r.position.y, r.size.x + 6.0, 1.0), C_AWN.darkened(0.3))
	# Вывеска «ПРОКАТ».
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(r.position.x - 1.0, r.position.y - 14.0, r.size.x + 2.0, 8.0), Color("#2E3A4A"))
	draw_string(font, Vector2(r.position.x, r.position.y - 7.5), tr("ПРОКАТ"), HORIZONTAL_ALIGNMENT_CENTER,
			r.size.x, 6, Color("#FFD86E"))
	# Витрина: выбранный предмет его иконкой и цена.
	var win: Rect2 = Rect2(r.position.x + 4.0, r.position.y + 5.0, 22.0, 16.0)
	draw_rect(win.grow(1.0), C_WOOD_D)
	draw_rect(win, Color("#BFE6F5"))
	var tex: Texture2D = DB.item_texture(gear())
	if tex != null:
		draw_texture_rect(tex, Rect2(win.position + Vector2(3.0, 0.0), Vector2(16.0, 16.0)), false)
	# Цена: число и пиксельная рыбка (словом «рыбки» не влезало в домик).
	var label: String = str(price(gear()))
	var lx: float = r.position.x + 7.0
	draw_string(font, Vector2(lx, r.end.y - 3.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#FFF1A8"))
	var fx: float = lx + font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x + 2.0
	var fy: float = r.end.y - 8.0
	var fish_c: Color = Color("#FF9F43")
	draw_rect(Rect2(fx, fy, 6.0, 3.0), fish_c)
	draw_rect(Rect2(fx + 1.0, fy - 1.0, 4.0, 5.0), fish_c)
	draw_rect(Rect2(fx + 6.0, fy - 1.0, 1.0, 5.0), fish_c.darkened(0.15))
	draw_rect(Rect2(fx + 7.0, fy - 2.0, 1.0, 7.0), fish_c.darkened(0.15))
	draw_rect(Rect2(fx + 1.0, fy, 1.0, 1.0), Color("#2E3A4A"))


func _draw_icon() -> void:
	draw_rect(Rect2(-7.0, -4.0, 14.0, 12.0), C_WOOD)
	for i in 4:
		draw_rect(Rect2(-8.0 + float(i) * 4.0, -7.0, 4.0, 3.0), C_AWN if i % 2 == 0 else Color("#F2F6FB"))
	draw_rect(Rect2(-4.0, -2.0, 8.0, 5.0), Color("#BFE6F5"))
	draw_rect(Rect2(5.0, -3.0, 1.0, 11.0), Color("#2E86DE"))



## Прокат рядом с героем p (пусто — нет): ближе Balance.RENT_REACH px.
static func near(p) -> SkiRental:
	var best: SkiRental = null
	var best_d: float = Balance.RENT_REACH
	for m in World.machines.values():
		if not (m is SkiRental) or not is_instance_valid(m):
			continue
		var d: float = (m as Node2D).global_position.distance_to(p.global_position)
		if d < best_d:
			best_d = d
			best = m
	return best


## Выдать снаряжение id герою p на срок (одиночная, хост; клиенту — по InvOp.RENT).
## Рыбки гость уже отдал из своего кошелька — они идут хозяину проката. "" — выдано.
static func hand_out(p, id: int) -> String:
	# Целая строка — ключ: её переводит тот, кто покажет (герой — _notify, клиент — ответ InvOps).
	if p == null or not is_instance_valid(p) or not Balance.RENT_PRICE.has(id):
		return "В прокате такого нет"   # i18n: таблица
	var m: SkiRental = near(p)
	if m == null:
		return "Прокат далеко"   # i18n: таблица
	if m.vacant():
		return "Прокат ничей — сначала займи его: нажми E"   # i18n: таблица
	var why: String = String(p.call("rent_take", id))
	if why != "":
		return why
	m.pay_owner(p, id)
	return ""


func save_state() -> Dictionary:
	var d: Dictionary = super()
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
		d["owner_nick"] = owner_nick
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	owner_uid = int(d.get("owner_uid", -1))
	owner_nick = String(d.get("owner_nick", "")).substr(0, 24)
	queue_redraw()


## Хвост после базы: метка хозяина u16 (0xFFFF — ничей или хозяина нет в игре) · срок u8, мин.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b.encode_u16(o, NO_OWNER if vacant() else Chest.owner_tag(owner_uid))
	b[o + 2] = clampi(Game.rent_minutes, 1, 255)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var u: int = b.decode_u16(o)
	owner_uid = -1 if u == NO_OWNER else u
	net_minutes = int(b[o + 2])
	return o + NET_TAIL
