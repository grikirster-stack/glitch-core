class_name NightWaves
extends RefCounted
## Волны ночи главы (ADR-005 § 9.1): кто, откуда и на какой секунде ночи.
##
## Ночь главы — не «один чувачок за два щелбана» (отзыв владельца, ноябрь 2026),
## а оборона по нарастающей. План — массив волн:
##   {"at": секунда ночи, "say": что сказать за warn_sec до неё,
##    "spawn": [[вид, сторона, сколько], …]}
## Сторону в клетку переводит глава (spot_of). Эхо ведём к герою, копателя —
## к постройке (siege_of), рой и тень ищут добычу сами. Жуки и эхо одной
## строки выходят по одному с шагом STAGGER: стая читается, а не падает разом.
## Замер — сценарий campaign_nights.

## Шаг между фантомами одной строки, с.
const STAGGER: float = 0.7

var waves: Array = []
var warn_sec: float = 2.0
## func(side: String, kind: String) -> Vector2i — клетка выхода.
var spot_of: Callable
## func(text: String) — реплика ПСА.
var say_fn: Callable
## func(kind: String) -> Node2D — цель осады копателя (null — пусть ищет сам).
var siege_of: Callable = Callable()
## func(title: String, sub: String, at: Vector2) — плашка «ВОЛНА N ИЗ M» и стрелка
## (Mission.announce). Нет — только реплика say_fn.
var announce_fn: Callable = Callable()
## Кто вышел и кто ещё ждёт: {t, kind, side, ph, led}.
var entries: Array = []
## Сколько волн объявлено и сколько вышло в мир.
var warned: int = 0
var out: int = 0
## Всего фантомов, вышедших за ночь (сценарий читает).
var spawned: int = 0


func _init(p_waves: Array, p_spot_of: Callable, p_say: Callable, p_warn: float = 2.0) -> void:
	waves = p_waves
	spot_of = p_spot_of
	say_fn = p_say
	warn_sec = p_warn
	for w in waves:
		for s in w["spawn"]:
			for i in int(s[2]):
				entries.append({"t": float(w["at"]) + STAGGER * float(i), "kind": String(s[0]),
						"side": String(s[1]), "ph": null, "led": false})


## Шаг ночи: t — секунда ночи, hero — герой (для эха).
func tick(t: float, hero: Node2D) -> void:
	while warned < waves.size() and t >= float(waves[warned]["at"]) - warn_sec:
		var w: Dictionary = waves[warned]
		var line: String = String(w.get("say", ""))
		warned += 1
		if announce_fn.is_valid():
			announce_fn.call("ВОЛНА %d ИЗ %d" % [warned, waves.size()], line, _wave_from(w))
		elif line != "" and say_fn.is_valid():
			say_fn.call(line)
	while out < waves.size() and t >= float(waves[out]["at"]):
		out += 1
	for e in entries:
		var ph: Phantom = _live(e)
		if ph == null:
			if bool(e["led"]) or t < float(e["t"]):
				continue
			e["led"] = true
			ph = _spawn(e)
			if ph == null:
				continue
		if not ph.alive:
			continue
		match String(e["kind"]):
			"echo":
				if hero != null and is_instance_valid(hero) and ph.state != Phantom.St.FLEE:
					var at: Vector2 = hero.global_position
					if not (ph.approach_t > 1.0 and ph.approach_at.distance_to(at) < 24.0):
						ph.approach(16.0, at)
			"burrower":
				if siege_of.is_valid():
					var target = siege_of.call("burrower")
					if target != null and is_instance_valid(target) and ph.siege_target != target:
						ph.siege(target)


## Живые фантомы вида kind ("" — любые).
func alive(kind: String = "") -> int:
	var n: int = 0
	for e in entries:
		var ph: Phantom = _live(e)
		if ph != null and ph.alive and (kind == "" or String(e["kind"]) == kind):
			n += 1
	return n


## Первый живой фантом вида kind — для маркера карточки.
func first_alive(kind: String) -> Phantom:
	for e in entries:
		var ph: Phantom = _live(e)
		if ph != null and ph.alive and String(e["kind"]) == kind:
			return ph
	return null


## Пережито волн: волна пережита, когда вышла следующая. Последнюю засчитывает глава.
func held() -> int:
	return maxi(0, out - 1)


## Откуда идёт волна: клетка выхода первой строки, в мировых px.
func _wave_from(w: Dictionary) -> Vector2:
	var sp: Array = w.get("spawn", [])
	if sp.is_empty():
		return Vector2.INF
	var first: Array = sp[0]
	return World.cell_to_world(spot_of.call(String(first[1]), String(first[0])))


func _live(e: Dictionary) -> Phantom:
	var raw = e["ph"]
	if raw == null or not is_instance_valid(raw):
		return null
	return raw as Phantom


func _spawn(e: Dictionary) -> Phantom:
	var kind: String = String(e["kind"])
	var spot: Vector2i = spot_of.call(String(e["side"]), kind)
	var opts: Dictionary = {"pack": 1} if kind == "swarm" else {}
	var made: Array = Threat.spawn_phantom(kind, World.cell_to_world(spot), opts)
	if made.is_empty():
		return null
	spawned += 1
	e["ph"] = made[0]
	if kind == "swarm" or kind == "shade":
		UI.flash_ring(World.cell_to_world(spot), Color(1.0, 0.55, 0.3))
	return made[0]
