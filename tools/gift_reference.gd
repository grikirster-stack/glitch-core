extends "res://tools/load_reference.gd"
## Эталон ADR-037: подарки рассвета (scripts/core/perks.gd, scripts/entities/player.gd) и навыки за
## рыбки (scripts/core/skills.gd). Карточки каждого набора подарков, рассветы у котиков с самым разным
## прошлым, в том числе из миров до сроков, и покупка навыков из настоящего профиля.
## В engine/target/gift.bin — что было и что вышло. То же самое повторяет engine/examples/verify_gift.rs.
##
##     python3 -B tools/ci_tool.py res://tools/gift_reference.gd --quit-after 2

const GIFT_OUTPUT := "res://engine/target/gift.bin"
## Что игра говорит о подарке на рассвете: начало и конец строки вокруг его названия.
const NEWS: Array = [["Подарок «", "» с котиком до следующего рассвета."], ["Подарок «", "» ушёл с рассветом: его срок вышел."],
	["Подарок «", "» уступил место новому: с котиком их не больше трёх."]]

## Строки о подарках за последнее действие: номер строки NEWS и номер подарка.
var _said := PackedStringArray()


func _run() -> void:
	_prepare()
	_game.connect("notification", _hear)
	var data := {"words": _words(), "offers": _offers(), "dawns": _dawns(), "lessons": _lessons()}
	print("Подарки и навыки — %d наборов карточек, %d рассветов, %d уроков" % [data["offers"].size(), data["dawns"].size(),
			data["lessons"].size()])
	_finish(GIFT_OUTPUT, data)


func _hear(text: String, _color: Color) -> void:
	for i in NEWS.size():
		if text.begins_with(NEWS[i][0]) and text.ends_with(NEWS[i][1]):
			var gift := text.trim_prefix(NEWS[i][0]).trim_suffix(NEWS[i][1])
			for k in Perks.LIST.size():
				if Perks.name_of(k) == gift:
					_said.append("%d %d" % [i, k])


## Что написано в окнах. Навык — кто учит, что дают уровни и чего они стоят.
func _words() -> PackedStringArray:
	var village: GDScript = load("res://scripts/world/village.gd")
	var out := PackedStringArray()
	for s: Dictionary in Skills.LIST:
		var id: String = s["id"]
		out.append("%s, %s, %s, %s, %s, %s" % [Skills.name_of(id), village.shown_name(s["teacher"]),
				[1, 2, 3].map(func(lv: int) -> String: return Skills.effect_text(id, lv)),
				[0, 1, 2].map(func(lv: int) -> String: return Skills.step_text(id, lv)),
				range(4).map(func(lv: int) -> int: return Skills.next_price({id: lv}, id)),
				range(4).map(func(lv: int) -> int: return Skills.next_need({id: lv}, id))])
	for i in Perks.LIST.size():
		out.append("%s, %s, %d" % [Perks.name_of(i), Perks.line_of(i), Perks.icon_of(i)])
	return out


func _offers() -> Array:
	var out: Array = []
	for seed_value: int in SEEDS + [-7, 9000000000]:
		var cards: Array = []
		for mask in 256:
			cards.append(Array(Perks.offer(seed_value, 0, mask)))
		out.append({"seed": seed_value, "cards": cards})
	return out


## Рассвет у котика со случайным прошлым, а если подарок ждёт — и выбор карточки.
func _dawns() -> Array:
	var out: Array = []
	_world.world_seed = SEEDS[0]
	for i in 1500:
		_rng.seed = i
		var worn: int = _rng.randi() & 0xFF if _rng.randi_range(0, 3) == 0 else _some_perks(_rng.randi_range(0, 3))
		var past: int = _rng.randi_range(0, 12)
		var terms: Array = range(Perks.LIST.size()).map(func(_k: int) -> int: return past + _rng.randi_range(-1, 9))
		var clock: float = _rng.randf_range(0.0, 4000.0)
		var before := {"perks": worn, "gift": _rng.randi_range(0, 3) == 0, "perk_until": terms, "gift_dawns": past,
				"gift_clock": clock, "gift_at": clock - _rng.randf_range(0.0, 1300.0)}
		if _rng.randi_range(0, 9) == 0:   # мир до сроков
			for key in ["perk_until", "gift_dawns", "gift_clock", "gift_at"]:
				before.erase(key)
		_wear(before)
		_hero.air = [_hero.max_air(), _rng.randf_range(0.0, _hero.max_air())][_rng.randi_range(0, 1)]
		_game.time_of_day = _rng.randf()
		var case := {"hero": before, "air": _hero.air, "time": _game.time_of_day, "start": _gifts()}
		_said.clear()
		_hero.gift_dawn(1)
		case["dawn"] = _gifts()
		case["news"] = "; ".join(_said)
		var card: int = _rng.randi_range(0, Perks.LIST.size() - 1)
		if _rng.randi_range(0, 5) > 0 and _hero.gift_pending:
			var offer: PackedInt32Array = _hero.gift_offer()
			card = offer[_rng.randi_range(0, offer.size() - 1)]
		_said.clear()
		case["card"] = card
		case["took"] = _hero.gift_take(card) == ""
		case["taken"] = _gifts()
		case["gone"] = "; ".join(_said)
		out.append(case)
	return out


func _some_perks(count: int) -> int:
	var mask := 0
	for i in count:
		mask |= 1 << _rng.randi_range(0, Perks.LIST.size() - 1)
	return mask


## Подарки героя из файла: так же их читает Player.load_state.
func _wear(d: Dictionary) -> void:
	_hero.perk_until = _hero._no_terms()
	_hero._set_perks(int(d.get("perks", 0)))
	_hero.gift_pending = bool(d.get("gift", false))
	var terms: Array = d.get("perk_until", [])
	for k in terms.size():
		_hero.perk_until[k] = maxi(0, int(terms[k])) if (_hero.perks & (1 << k)) != 0 else 0
	_hero.gift_dawns = maxi(0, int(d.get("gift_dawns", 0)))
	_hero.gift_clock = maxf(0.0, float(d.get("gift_clock", 0.0)))
	_hero.gift_at = float(d.get("gift_at", -Perks.GAP))


func _gifts() -> String:
	var left: Array = range(Perks.LIST.size()).map(func(i: int) -> int: return _hero.gift_left(i))
	var next := Perks.dawns_until(_hero.gift_wait(), _game.seconds_to_dawn(), _game.cycle_seconds())
	return "%d %s %s %d %s %s, осталось %s, уйдёт %d, ждать %s до %d, воздух %s" % [_hero.perks, _hero.gift_pending,
			Array(_hero.perk_until), _hero.gift_dawns, _bits(_hero.gift_clock), _bits(_hero.gift_at), left, _hero.gift_leaving(),
			_bits(_hero.gift_wait()), next, _bits(_hero.air)]


## Урок в настоящем профиле: сколько рыбок и какие уровни были, что ответили и что стало с котиком.
func _lessons() -> Array:
	var profile: GDScript = load("res://scripts/core/profile.gd")
	Skills.profile_path = load("res://scripts/core/test_env.gd").file("user://rust_gift.cfg")
	var out: Array = []
	for i in 400:
		_rng.seed = i
		var levels: int = _rng.randi() & 0xFFFF
		var fish: int = [_rng.randi_range(0, 90), _rng.randi_range(0, 1000)][_rng.randi_range(0, 1)]
		profile.write_shop(fish, PackedStringArray(), Skills.profile_path)
		profile.write_skills(levels, Skills.profile_path)
		_hero.apply_skills(Skills.unpack(levels))
		_hero.hp = [_hero.max_hp(), _rng.randf_range(1.0, _hero.max_hp())][_rng.randi_range(0, 1)]
		var id: String = Skills.LIST[_rng.randi_range(0, Skills.LIST.size() - 1)]["id"]
		var case := {"skills": levels, "fish": fish, "hp": _hero.hp, "skill": Skills.LIST.find(Skills.info(id))}
		case["why"] = Skills.buy(id)
		var now := Skills.load_profile()
		_hero.apply_skills(now)
		case["after"] = "%d, рыбок %d, здоровье %s из %s, ячеек %d, импульс %s" % [Skills.pack(now), profile.read_fish(Skills.profile_path),
				_bits(_hero.hp), _bits(_hero.max_hp()), _hero.bag_open, _bits(Skills.pulse_k(now))]
		out.append(case)
	DirAccess.remove_absolute(Skills.profile_path)
	return out
