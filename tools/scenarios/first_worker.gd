extends ScenarioBase
## Первый работник (docs/workers.md, § 3; `FarmGoal.hire`, `Game.ninjas_tonight`). Игра ребёнка 25.12.2026:
## десять рабочих мест и семь копилок, а не нанят никто — карточка о найме молчала.
##  * место ждёт первого работника — ниндзя приходят не реже чем через ночь; нанят хоть один, места нет или
##    смена первая — решает только жребий;
##  * вечером, если ниндзя придут, карточка зовёт к месту — не больше трёх вечеров, и пока котолёт ждёт дуг тоже;
##  * ночью ведёт к ближайшему ниндзя; далеко от места — сначала к месту;
##  * расколдовал — котик нанят, карточка о своём деле; мастерская — молчит; слова на шести языках.

const PLACE: Vector2i = Vector2i(5, 0)

var _o: Vector2i = Vector2i.ZERO
var _place: Workplace = null


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 14)
	for x in range(_o.x - 6, _o.x + 26):
		for y in range(_o.y - 6, _o.y + 5):
			World.set_tile(x, y, IDs.T.STONE if y > _o.y else IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), 0)
	stand_at_cell(_o)
	Game.workers_waiting.clear()
	FarmGoal.reset()
	Game.mobs_in_scenario = true
	await wait(0.3)
	_nights()
	_evening()
	await _night()
	_words()
	_place.worker = 0
	remove_machine(_place.cell)
	Game.workers_waiting.clear()
	Game.mobs_in_scenario = false
	FarmGoal.reset()
	finish()


## Смена с day или позже, в чью ночь жребий говорит come.
func _day(day: int, come: bool) -> int:
	while Game.ninja_night_roll(World.world_seed, day) != come:
		day += 1
	return day


func _nights() -> void:
	var quiet: int = _day(Balance.NINJA_NIGHT_FROM + 1, false)
	Game.day_number = quiet
	Game._ninja_came = -1
	ok("места нет — решает жребий: не придут", not Game.ninjas_tonight())
	Game.day_number = _day(Balance.NINJA_NIGHT_FROM, true)
	ok("и придут, когда выпало", Game.ninjas_tonight())
	Game.day_number = quiet
	_place = put_machine("Basket", _o + PLACE, 0) as Workplace
	_place.stamp(player)
	ok("место ждёт первого работника — придут и без жребия", Workers.waits_first(player) and Game.ninjas_tonight())
	Game._ninja_came = quiet - 1
	ok("вчера приходили — сегодня снова жребий", not Game.ninjas_tonight())
	Game._ninja_came = quiet - 2
	ok("а через ночь — придут", Game.ninjas_tonight())
	_place.hire(player, 3)
	ok("работник есть — только жребий", not Workers.waits_first(player) and not Game.ninjas_tonight())
	_place.worker = 0
	_place.owner_uid = WormPets.uid_of(player) + 7
	ok("чужое место — не моё", not Workers.waits_first(player))
	_place.owner_uid = WormPets.uid_of(player)
	Game.day_number = 1
	ok("в первую ночь не приходят", not Game.ninjas_tonight())
	Game.day_number = quiet


func _evening() -> void:
	var day: int = Game.day_number
	ok("днём карточка молчит", FarmGoal.hire(player).is_empty())
	Game.time_of_day = Balance.DUSK_START + 0.01
	UI.hud._compute_tracker()
	ok("вечером — «Жди ниндзя у рабочего места», стрелка к нему", UI.hud.card_text == "Жди ниндзя у рабочего места"
			and FarmGoal.hire(player)["at"] == _place.global_position, "%s · %s" % [UI.hud.card_text, UI.hud.tracker_detail])
	var v: Voyage = Game.voyage
	v._land_rocket()
	v.loaded_for = v.target_biome()
	var waits: String = String(v.card().get("text", ""))
	v.fueling = true
	var fuels: String = String(v.card().get("text", ""))
	v.reset()
	ok("котолёт ждёт ядра и дуг — о работнике карточка не забывает, а пока бак заправляется — о котолёте",
			waits == "Жди ниндзя у рабочего места" and fuels != waits, "%s / %s" % [waits, fuels])
	Game.creative = true
	ok("в мастерской молчит", FarmGoal.hire(player).is_empty())
	Game.creative = false
	Game._ninja_came = day - 1
	ok("ниндзя не придут — не обещает", FarmGoal.hire(player).is_empty())
	Game._ninja_came = -1
	var times: int = 1
	for i in 5:
		Game.day_number += 1
		times += int(not FarmGoal.hire(player).is_empty())
	ok("не больше трёх вечеров", times == FarmGoal.HIRE_TIMES, str(times))
	Game.day_number = day


func _night() -> void:
	Game._ninja_night = Game.day_number   # отряд ставит сценарий
	Game.time_of_day = Balance.NIGHT_START + 0.02
	ok("ночь, ниндзя нет — карточка о своём", FarmGoal.hire(player).is_empty())
	var cat: NinjaCat = load("res://scripts/entities/ninja_cat.gd").create(Vector2.ZERO, 5)
	World.add_world_node(cat)
	cat.set_physics_process(false)
	cat.global_position = World.cell_to_world(_o + Vector2i(12, 0))
	UI.hud._compute_tracker()
	ok("ниндзя рядом — «Расколдуй котика-ниндзя», стрелка к нему", UI.hud.card_text == "Расколдуй котика-ниндзя"
			and FarmGoal.hire(player)["at"] == cat.global_position, "%s · %s" % [UI.hud.card_text, UI.hud.tracker_detail])
	var far: Vector2 = Vector2(float((Balance.WORKER_HIRE_CELLS + 20) * World.TILE), 0.0)
	var here: Vector2 = player.global_position
	player.global_position += far
	cat.global_position += far
	var step: Dictionary = FarmGoal.hire(player)
	ok("далеко от места — «Веди ниндзя к рабочему месту»", step.get("text") == "Веди ниндзя к рабочему месту"
			and step.get("at") == _place.global_position, str(step))
	player.global_position = here
	ok("ниндзя далеко от героя — молчит", FarmGoal.hire(player).is_empty())
	cat.global_position -= far
	cat._free_cat(player)
	ok("расколдовал — котик нанят, карточка о своём", _place.worker > 0 and FarmGoal.hire(player).is_empty())
	cat.queue_free()
	await wait(0.1)
	Game.time_of_day = 0.3


func _words() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for key: String in ["Жди ниндзя у рабочего места", "Расколдуй котика-ниндзя", "Веди ниндзя к рабочему месту",
				"Место ждёт работника", "Ночью придут котики-ниндзя. Расколдуешь — котик останется работать",
				"Отбей звёздочку или ударь дважды — котик останется работать",
				"Он идёт за тобой. Расколдуй его не дальше %d клеток от места"]:
			var shown: String = tr(key)
			var title: bool = not key.contains(".") and not key.contains("—")
			if (title and shown.split(" ", false).size() > HUD.CARD_WORDS) or (lang != "ru" and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("слова карточки переведены и влезают", bad.is_empty(), " | ".join(bad))
