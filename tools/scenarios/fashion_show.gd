extends ScenarioBase
## Показ в Мурграде (docs/adr/0010-atelier.md, А5, § 7г; #1361): «спасибо» зрителей и наряд мира.
##  * наряды мира: по схеме на каждый из восьми краёв, холст 8 × 7 из цветов палитры, имена свои,
##    не как у схем ателье; список схем ателье (общий и для файла мира) не меняется;
##  * в профиле: открыть наряд мира — один раз, чужой край — нет; меню листает свои схемы и
##    открытые наряды мира;
##  * житель замечает наряд, только если на грудке хотя бы шесть клеток; раз в смену; новая
##    смена — снова;
##  * в мире: без наряда жители молчат; в наряде — житель рядом хвалит облачком, «спасибо» в
##    профиле, в ленте — сколько жителей видели наряд; второй раз за смену — тихо; все жители —
##    наряд мира этого края открыт и сказано, где он; новая смена — жители снова благодарят,
##    а наряд мира не открывается второй раз.

var _thanks0: int = 0
var _had_guides: bool = false
var _guides0: Variant = []


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_save_profile()
	_data()
	_profile()
	_notice()
	await _in_world()
	_restore_profile()
	player.set_chest(PackedByteArray())
	player.invuln = 0.0
	finish()


## Профиль процесса общий у сценариев прогона: что было — вернуть.
func _save_profile() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, Profile.default_path())
	_thanks0 = int(cfg.get_value("atelier", "thanks", 0))
	_had_guides = cfg.has_section_key("atelier", "world_guides")
	if _had_guides:
		_guides0 = cfg.get_value("atelier", "world_guides")
	cfg.set_value("atelier", "thanks", 0)
	cfg.set_value("atelier", "world_guides", [])
	Profile.store(cfg, Profile.default_path())
	FashionShow.reset()


func _restore_profile() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, Profile.default_path())
	cfg.set_value("atelier", "thanks", _thanks0)
	if _had_guides:
		cfg.set_value("atelier", "world_guides", _guides0)
	elif cfg.has_section_key("atelier", "world_guides"):
		cfg.erase_section_key("atelier", "world_guides")
	Profile.store(cfg, Profile.default_path())
	FashionShow.reset()


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var bad: Array = []
	var names: Dictionary = {}
	for g in Atelier.GUIDES:
		names[String(g["name"])] = true
	for biome in Atelier.WORLD_GUIDES:
		var g: Dictionary = Atelier.WORLD_GUIDES[biome]
		var rows: Array = g["rows"]
		var ok_rows: bool = rows.size() == Atelier.H
		for r in rows:
			ok_rows = ok_rows and String(r).length() == Atelier.W
			for ch in String(r):
				ok_rows = ok_rows and (ch == "." or Atelier.HEX.find(ch) > 0)
		var cells: int = Atelier.used(Atelier.cells_of_guide(g))
		if not ok_rows or cells < 10 or names.has(String(g["name"])):
			bad.append(biome)
		names[String(g["name"])] = true
	ok("наряды мира: восемь краёв, у каждого схема 8 × 7 из цветов палитры, имена свои", bad.is_empty()
			and Atelier.WORLD_GUIDES.size() == 8 and Atelier.WORLD_GUIDES.has("meadow") and Atelier.WORLD_GUIDES.has("bones"),
			str(bad))
	ok("схемы ателье прежние: их список общий и для файла мира", Atelier.guide_count() == 9
			and Atelier.guide_name(0) == "сердечко")


# ------------------------------------------------------------------ ПРОФИЛЬ

func _profile() -> void:
	var path: String = TestEnv.file("user://fashion_show_scn.cfg")
	DirAccess.remove_absolute(path)
	ok("новому котику нарядов мира не открыто — в меню свои девять схем", Atelier.world_guides(path).is_empty()
			and Atelier.menu_guides(path).size() == 9)
	var first: bool = Atelier.unlock_world_guide("snow", path)
	var again: bool = Atelier.unlock_world_guide("snow", path)
	var alien: bool = Atelier.unlock_world_guide("луна", path)
	Atelier.unlock_world_guide("meadow", path)
	var menu: Array = Atelier.menu_guides(path)
	ok("наряд мира открывается один раз, чужого края нет; меню листает свои схемы и наряды мира по порядку краёв",
			first and not again and not alien and Atelier.world_guides(path) == ["meadow", "snow"]
			and menu.size() == 11 and String(menu[9]["name"]) == "домик" and String(menu[10]["name"]) == "снежинка",
			str(Atelier.world_guides(path)))
	ok("«спасибо» копятся в профиле", FashionShow.add_thanks(2, path) == 2 and FashionShow.add_thanks(1, path) == 3
			and FashionShow.thanks(path) == 3)
	DirAccess.remove_absolute(path)


# ------------------------------------------------------------------ КТО ЗАМЕТИЛ

func _notice() -> void:
	FashionShow.reset()
	var few: PackedByteArray = Atelier.blank()
	for i in FashionShow.MIN_CELLS - 1:
		few[i] = 4
	var heart: PackedByteArray = Atelier.guide_cells(0)
	var bare: bool = not FashionShow.notice(0, PackedByteArray(), 1) and not FashionShow.notice(0, few, 1)
	var first: bool = FashionShow.notice(0, heart, 1)
	var twice: bool = FashionShow.notice(0, heart, 1)
	var other: bool = FashionShow.notice(1, heart, 1)
	var next_day: bool = FashionShow.notice(0, heart, 2)
	ok("житель замечает наряд от шести клеток, раз в смену; новая смена — снова", bare and first and not twice
			and other and next_day and FashionShow.seen_on(1) == 1 and FashionShow.seen_on(2) == 1)
	FashionShow.reset()


# ------------------------------------------------------------------ В МИРЕ

func _villagers() -> Array:
	var out: Array = []
	for n in World.village_npcs:
		if n is VillageCat and is_instance_valid(n) and not (n as Node).is_queued_for_deletion():
			out.append(n)
	out.sort_custom(func(a, b): return (a as VillageCat).index < (b as VillageCat).index)
	return out


## Герой — вплотную к жителю, пока тот его не заметит (житель смотрит раз в четверть секунды).
func _visit(cat: VillageCat) -> void:
	player.vel = Vector2.ZERO
	player.global_position = cat.global_position + Vector2(12.0, 0.0)
	await wait(0.45)


func _in_world() -> void:
	var cats: Array = _villagers()
	ok("в Мурграде шесть жителей — все зрители показа", cats.size() == 6 and FashionShow.audience(World.village_npcs) == 6, str(cats.size()))
	if cats.size() < 2:
		return
	var biome: String = Village.biome
	var g: Dictionary = Atelier.WORLD_GUIDES.get(biome, {})
	# Без наряда — тихо.
	player.set_chest(PackedByteArray())
	UI.hud.clear_notes()
	await _visit(cats[0])
	ok("без наряда житель молчит: «спасибо» нет", FashionShow.thanks() == 0 and not note_has("Спасибо за показ"))
	# В наряде.
	player.set_chest(Atelier.guide_cells(0))
	UI.hud.clear_notes()
	await _visit(cats[0])
	var said: String = (cats[0] as VillageCat).say_text
	ok("в наряде: житель хвалит облачком, «спасибо» в профиле, в ленте — сколько жителей видели",
			said == FashionShow.praise(0) and FashionShow.thanks() == 1
			and note_has("«Спасибо за показ!» Видели 1 из 6"), said)
	UI.hud.clear_notes()
	await _visit(cats[0])
	ok("второй раз за смену — тихо", FashionShow.thanks() == 1 and not note_has("Спасибо за показ"))
	for k in range(1, cats.size()):
		await _visit(cats[k])
	ok("все шесть жителей видели наряд — наряд мира этого края открыт и сказано, где он", FashionShow.thanks() == 6
			and Atelier.world_guides().has(biome) and note_has("«Спасибо!» Наряд видел весь Мурград")
			and note_has("Наряд мира «%s» — в ателье, среди схем" % String(g.get("name", "?"))),
			"%s: %d спасибо" % [biome, FashionShow.thanks()])
	# Новая смена.
	Game.day_number += 1
	UI.hud.clear_notes()
	for cat in cats:
		await _visit(cat)
	ok("новая смена — жители снова благодарят; наряд мира второй раз не открывается",
			FashionShow.thanks() == 12 and Atelier.world_guides().count(biome) == 1
			and note_has("у тебя уже есть"), str(FashionShow.thanks()))
	var longest: int = 0
	for i in Village.count():
		longest = maxi(longest, FashionShow.thanks_note(Village.shown_name(i), 5, 6).length())
		longest = maxi(longest, FashionShow.thanks_note(Village.shown_name(i), 6, 6).length())
	for b in Atelier.WORLD_GUIDES:
		longest = maxi(longest, FashionShow.world_note(String(b), true).length())
	ok("строки ленты показа — не длиннее %d знаков: не ждут своей очереди развернуться" % HUD.NOTE_LONG,
			longest <= HUD.NOTE_LONG, str(longest))
	Game.day_number -= 1
