extends RefCounted
## Лазутчик соседа (docs/adr/0034-neighbor-rivalry.md, #1516): раз за ночь, пока идёт вражда со
## Снежком или Ириской, сосед подсылает к копилке игрока тень-лазутчика. Он крадётся, возится у
## копилки SPY_WORK секунд и уносит одну рыбку — в копилку соседа. Коснулся его или прогнал чем
## угодно (импульс, сирена, сторож, взрыв, плюх) — рыбка вернулась, а сосед откупается.
##
## Замок (красный луч на копилке, ADR-036) оставляет лазутчика ни с чем, а замок, который захлопнулся
## уже у него за спиной, ловит его сам — это световой капкан (_trapped). Рыбки только переходят от
## двора к двору, очки ярмарки не меняются. Кто не враждует с соседом, лазутчика не увидит никогда.
##
## Живёт у NeighborFair на хосте. Тело — обычный Phantom с полем spy: ходит он сам, а куда и когда,
## решает эта книга заданий. Клиент видит марионетку и строки ленты.

const Sites = preload("res://scripts/world/fair_yards.gd")
const Marks = preload("res://scripts/world/fair_marks.gd")

enum St { SNEAK, WORK, RUN, LEAVE, CAUGHT }

const LOOK_EVERY: float = 0.5
## Мест в мире для теней нет — пробуем снова через столько секунд.
const CROWDED: float = 5.0
## Лазутчик скрылся или ушёл: тает столько секунд.
const FADE: float = 1.0

## uid хозяина копилки → задание: id двора, rival, phantom, bank, held, state, t, calm (сколько секунд
## копилка подряд стоит без замка).
var jobs: Dictionary = {}
var _look_t: float = 0.0
var _fresh: bool = true
## Чьи рыбки лазутчик держал, когда мир сохранили: вернуть на первом такте (restore).
var _owed: Array = []


func tick(delta: float) -> void:
	if not Net.is_authority():
		return
	if _fresh:
		_fresh = false
		_settle()
	for uid in jobs.keys():
		_step(uid, jobs[uid], delta)
	_look_t -= delta
	if _look_t > 0.0:
		return
	_look_t = LOOK_EVERY
	var hour: float = night_hour()
	if hour < Balance.SPY_FROM or hour > Balance.SPY_TILL:
		return
	for uid in Game.fair._members:
		if not jobs.has(uid):
			_send(uid)


## Какая доля ночи прошла, 0…1; днём −1.
static func night_hour() -> float:
	if not Game.is_night():
		return -1.0
	return fposmod(Game.time_of_day - Balance.NIGHT_START, 1.0) / (1.0 - Balance.NIGHT_START + Balance.NIGHT_END)


## Мир загружен: прежние тела лазутчиков — чужие, а рыбки из их лап — снова в копилках.
func _settle() -> void:
	for p in World.get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p) and not bool(p.get("net_puppet")) and int(p.get("spy")) > 0:
			p.set("alive", false)
			p.queue_free()
	for uid in _owed:
		_give_back(uid, null)
	_owed.clear()


# ------------------------------------------------------------------ КОГДА ПРИХОДИТ

## Двор игрока uid, которому сосед сейчас вредит; пусто — лазутчику тут делать нечего.
static func _feud(uid: int) -> Dictionary:
	var id: int = Game.fair._members.get(uid, 0)
	if id == 0 or Game.fair._absent.has(id) or not Game.fair.available() or WorldPack.night_danger() <= 0.0:
		return {}
	var y: Dictionary = Game.fair._yards[id]
	var rival: int = y["target"]
	if int(y["phase"]) != Game.fair.Phase.PLAY or rival <= 0 or rival > Game.fair.MERCHANT:
		return {}
	return y


static func _hero(uid: int) -> Node2D:
	for h in Game.players:
		if is_instance_valid(h) and not h.server_ghost and WormPets.uid_of(h) == uid:
			return h
	return null


## Копилка соседа — та, что под вывеской его двора; null — двора нет.
static func rival_bank(rival: int) -> FishPail:
	var bank = World.machines.get(Game.fair.sites.lots.get(rival, Vector2i(-1, -1)))
	return bank as FishPail if is_instance_valid(bank) else null


func _send(uid: int) -> void:
	var y: Dictionary = _feud(uid)
	if y.is_empty() or int(y.get("spy_day", 0)) == Game.day_number \
			or Threat.quiet_night(Game.day_number, Game.relay_active):
		return
	var hero: Node2D = _hero(uid)
	if hero == null or hero.dead:
		return
	# На рыбки для зарплат лазутчик не зарится — как и сетевой налётчик.
	var banks: Array = Game.fair._raid_pails(uid)
	if Game.fair._raid_surplus(banks) <= 0:
		return
	banks.sort_custom(func(a, b) -> bool: return a.fish > b.fish)
	var home: Vector2i = Game.fair.sites.lots.get(int(y["target"]), Vector2i(-1, -1))
	var busy: Array = []
	for h in Game.players:
		if is_instance_valid(h) and not h.indoors():
			busy.append(World.world_to_cell(h.global_position))
	var ground: RaidGround = RaidGround.new()
	for bank: FishPail in banks.slice(0, 3):
		if bank.fish <= 0:
			continue
		var spot: Vector2i = ground.outpost(bank.cell, signi(home.x - bank.cell.x) if home.x >= 0 else 0, busy)
		if spot == RaidGround.NOWHERE:
			continue
		if not _launch(uid, y, bank, spot, hero):
			_look_t = CROWDED
			return
		y["spy_day"] = Game.day_number
		Game.fair._notify(y["id"], Tr.pack("Лазутчик соседа крадётся к твоей копилке · %s. Коснись его, пока не скрылся!",
				[Game.fair._rival_name(y["target"])]))
		hero.reactions.gasp()
		return
	# Все копилки за стенами: дорогу с улицы лазутчик не нашёл, и этой ночью он не придёт.
	y["spy_day"] = Game.day_number


func _launch(uid: int, y: Dictionary, bank: FishPail, spot: Vector2i, hero: Node2D) -> bool:
	var scene: Node = World.get_tree().current_scene
	if scene == null:
		return false
	var p: Phantom = Phantom.create("shade")
	p.spy = int(y["target"])
	p.spy_bank = bank
	p.harmless = true
	p.player = hero
	p.display_name = String(Phantom.SPY_NAMES[p.spy])   # по имени соседа узнаёт клиент
	scene.add_child(p)
	if not p.alive:   # в мире уже MAX_PHANTOMS
		return false
	p.global_position = World.cell_to_world(spot)
	p.spawn_point = p.global_position
	jobs[uid] = {"id": int(y["id"]), "rival": p.spy, "phantom": p, "bank": bank, "held": 0,
			"state": St.SNEAK, "t": Balance.SPY_PATIENCE, "calm": 0.0}
	return true


# ------------------------------------------------------------------ ШАГ ЗАДАНИЯ

func _step(uid: int, job: Dictionary, delta: float) -> void:
	var p = job["phantom"]
	if not is_instance_valid(p) or not p.alive:
		if int(job["held"]) > 0:
			_give_back(uid, job["bank"])
		jobs.erase(uid)
		return
	job["t"] -= delta
	if int(job["state"]) == St.CAUGHT:
		p.modulate.a = clampf(job["t"] / FADE, 0.0, 1.0)
		if job["t"] <= 0.0:
			_vanish(uid, p)
		return
	var y: Dictionary = _feud(uid)
	if y.is_empty() or int(y["target"]) != int(job["rival"]) or _hero(uid) == null:
		# Мир, выход или другой соперник: счёт этой ночи закрыт, рыбка — хозяину.
		if int(job["held"]) > 0:
			job["held"] = 0
			_give_back(uid, job["bank"])
		_fade(job, p)
		return
	if not Game.is_night():
		_slip(uid, job, p)
		return
	var hand: Node2D = _toucher(p)
	if hand != null:
		caught(p, hand.global_position)
		return
	if _patrolled(p):
		caught(p, p.global_position, false, true)
		return
	var bank = job["bank"]
	var stands: bool = is_instance_valid(bank) and not bank.is_queued_for_deletion()
	if _trapped(job, bank if stands else null, delta):
		caught(p, bank.global_position, true)
		return
	match int(job["state"]):
		St.SNEAK:
			if not stands or job["t"] <= 0.0:
				_leave(uid, job, p, "Лазутчик ушёл ни с чем · %s.")   # i18n: таблица
			elif p.global_position.distance_to(bank.global_position) <= Phantom.MACHINE_REACH + 8.0:
				job["state"] = St.WORK
				job["t"] = Balance.SPY_WORK
		St.WORK:
			if not stands:
				_leave(uid, job, p, "Лазутчик ушёл ни с чем · %s.")   # i18n: таблица
			elif p.stun > 0.0:
				job["t"] += delta   # под синим маяком лапы не слушаются
			elif job["t"] <= 0.0:
				_grab(uid, job, p, bank)
		St.RUN, St.LEAVE:
			if job["t"] <= 0.0:
				_slip(uid, job, p)


## Копилка стояла открытой, лазутчик уже возится у неё — и тут замок захлопнулся: датчик с задержкой,
## рычаг, всё равно что. Замок горел раньше или мигает — это не капкан: лазутчик просто уйдёт.
static func _trapped(job: Dictionary, bank: FishPail, delta: float) -> bool:
	if bank == null or not bank.locked:
		job["calm"] += delta
		return false
	var snap: bool = int(job["state"]) == St.WORK and job["calm"] >= Balance.SPY_CALM
	job["calm"] = 0.0
	return snap


## Герой, который дотянулся до лазутчика.
static func _toucher(p: Phantom) -> Node2D:
	for h in Game.players:
		if is_instance_valid(h) and not h.dead and not h.server_ghost and not h.indoors() \
				and h.global_position.distance_to(p.global_position) <= Balance.SPY_TOUCH:
			return h
	return null


## Заводной котик на ходу наехал на лазутчика — всё равно чей и кто его завёл: луч датчика или лапа.
static func _patrolled(p: Phantom) -> bool:
	for con in p.get_tree().get_nodes_in_group(ClockworkConsole.GROUP):
		if con is ClockworkConsole and con.patrols() and con.cat_at().distance_to(p.global_position) <= Balance.SPY_TOUCH:
			return true
	return false


func _grab(uid: int, job: Dictionary, p: Phantom, bank: FishPail) -> void:
	if bank.locked:
		_leave(uid, job, p, "Замок выручил: лазутчик ушёл ни с чем · %s.")   # i18n: таблица
		return
	if Game.fair._raid_surplus(Game.fair._raid_pails(uid)) <= 0 or not bank.take(1):
		_leave(uid, job, p, "Лазутчик ушёл ни с чем · %s.")   # i18n: таблица
		return
	job["held"] = 1
	job["state"] = St.RUN
	job["t"] = Balance.SPY_RUN
	p.loot_fish = 1
	p.spy_leaves = true
	p.queue_redraw()
	Farm.note(uid, "lost", 1)
	Sfx.play_at("pickup", bank.global_position, -8.0, 0.6)
	Game.fair._notify(job["id"], Tr.word("Лазутчик стащил рыбку! Догони его — он бежит медленнее тебя."))


func _leave(_uid: int, job: Dictionary, p: Phantom, line: String) -> void:
	job["state"] = St.LEAVE
	job["t"] = Balance.SPY_LEAVE
	p.spy_leaves = true
	Game.fair._notify(job["id"], Tr.pack(line, [Game.fair._rival_name(job["rival"])]))


## Лазутчик скрылся: с рыбкой — она теперь соседова, пустой — просто ушёл.
func _slip(uid: int, job: Dictionary, p: Phantom) -> void:
	if int(job["held"]) > 0:
		job["held"] = 0
		var bank: FishPail = rival_bank(job["rival"])
		if bank != null:
			bank.put(1)
		_score(uid, 1)
		Game.fair._notify(job["id"], Tr.pack("Лазутчик скрылся с рыбкой · %s. Поможет красный луч, сторож или сирена.",
				[Game.fair._rival_name(job["rival"])]))
	_fade(job, p)


func _fade(job: Dictionary, p: Phantom) -> void:
	job["state"] = St.CAUGHT
	job["t"] = FADE
	p.spy_leaves = true


func _vanish(uid: int, p: Phantom) -> void:
	jobs.erase(uid)
	p.alive = false
	p.queue_free()


# ------------------------------------------------------------------ ПОЙМАЛИ

## Лазутчика коснулись или прогнали (Phantom.drop_fish): рыбка назад, сосед откупается из своей
## копилки — тем, что у него сверх зарплат. Второй раз за ту же вылазку не откупается. light — поймал
## световой капкан, toy — заводной котик.
func caught(p: Phantom, from: Vector2 = Vector2.ZERO, light: bool = false, toy: bool = false) -> void:
	for uid in jobs:
		var job: Dictionary = jobs[uid]
		if job["phantom"] != p:
			continue
		if int(job["state"]) == St.CAUGHT:
			return
		job["state"] = St.CAUGHT
		job["t"] = Balance.SPY_SCARED
		p.loot_fish = 0
		p.spy_leaves = true
		p.queue_redraw()
		p.wave_hold(Balance.SPY_SCARED, from, false)
		if int(job["held"]) > 0:
			job["held"] = 0
			_give_back(uid, job["bank"])
		_score(uid, 0)
		var name: String = Game.fair._rival_name(job["rival"])
		var paid: int = _ransom(uid, job["rival"], Balance.SPY_TRAP_RANSOM if light else Balance.SPY_RANSOM)
		var y: Dictionary = Game.fair._yards[job["id"]]
		if light:
			Sfx.play_at("power", from, -6.0, 0.7)
			Game.fair._notify(job["id"], Tr.pack("Световой капкан захлопнулся! %s откупается: тебе %s.", [name, FishPail.fishes_word(paid)])
					if paid > 0 else Tr.pack("Световой капкан захлопнулся · %s. Твои рыбки на месте.", [name]))
			Marks.give(y, Marks.CATCH)
			Marks.give(y, Marks.LIGHT)
			return
		if toy:
			Sfx.play_at("power", from, -8.0, 1.3)
			Game.fair._notify(job["id"], Tr.pack("Заводной котик поймал лазутчика! %s откупается: тебе %s.", [name, FishPail.fishes_word(paid)])
					if paid > 0 else Tr.pack("Заводной котик поймал лазутчика · %s. Твои рыбки на месте.", [name]))
		else:
			Game.fair._notify(job["id"], Tr.pack("Лазутчик пойман! %s откупается: тебе %s.", [name, FishPail.fishes_word(paid)])
					if paid > 0 else Tr.pack("Лазутчик пойман · %s. Твои рыбки на месте.", [name]))
		Marks.give(y, Marks.CATCH)
		return


func _ransom(uid: int, rival: int, most: int) -> int:
	var bank: FishPail = rival_bank(rival)
	var hero: Node2D = _hero(uid)
	if bank == null or hero == null:
		return 0
	var n: int = mini(most, mini(bank.fish, Game.fair._raid_surplus([bank])))
	if n <= 0 or not bank.take(n):
		return 0
	Game.give_fish(hero, n, "", 0, "back")
	return n


## Рыбка из лап лазутчика — в ту же копилку, в любую другую, а нет места — хозяину в кошелёк.
func _give_back(uid: int, bank) -> void:
	var homes: Array = Game.fair._raid_pails(uid)
	if is_instance_valid(bank) and bank in homes:
		homes.push_front(bank)
	Farm.note(uid, "lost", -1)
	for home: FishPail in homes:
		if home.put(1) > 0:
			Sfx.play_at("coin", home.global_position, -8.0, 1.2)
			return
	Game.give_fish(_hero(uid), 1, "", 0, "back")


## Счёт вылазок этой вражды: 0 — поймал, 1 — упустил с рыбкой.
func _score(uid: int, what: int) -> void:
	var y: Dictionary = Game.fair._yards.get(Game.fair._members.get(uid, 0), {})
	if y.is_empty():
		return
	var sum: Array = y.get("spies", [0, 0]).duplicate()
	sum[what] = mini(int(sum[what]) + 1, 9999)
	y["spies"] = sum
	Game.fair._dirty = true
	Game.fair.publish()


# ------------------------------------------------------------------ СОХРАНЕНИЕ

## Чьи рыбки сейчас в лапах у лазутчиков: сами вылазки не сохраняются.
func held() -> Array:
	return jobs.keys().filter(func(uid) -> bool: return int(jobs[uid]["held"]) > 0) + _owed


func restore(raw: Variant, members: Dictionary) -> void:
	jobs.clear()
	_owed.clear()
	_fresh = true
	if raw is Array:
		for uid in raw:
			if uid is int and members.has(uid) and not _owed.has(uid):
				_owed.append(uid)
