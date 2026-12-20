extends ScenarioBase
## Соперник растёт (#1516): Снежок достраивает двор, когда его обгоняют. Прогон ярмарки: Снежок
## держался на 15–18 очках за смену, и двор игрока с удочкой и прилавком обгонял его навсегда.
##  * в начале у Снежка пруд на двенадцать рыб и одна яблоня;
##  * игрок впереди одну смену — Снежок не растёт; отстал — счёт сбрасывается;
##  * две закрытые смены подряд впереди — Снежок углубляет пруд (шестнадцать мест) и сажает
##    вторую яблоню; всем участникам строка, в журнале — «пруд больше»;
##  * под чашей что-то лежит — не строит и чужого не трогает, пробует на следующем рассвете;
##  * подкармливает пруд, когда рыбы меньше трёх четвертей; растёт один раз, после загрузки
##    мира — тоже;
##  * строка о росте влезает в ленту на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const GROWN: String = "Снежок не сдаётся: углубил пруд и посадил вторую яблоню — теперь его рыбак ловит больше."

var _uid: int = 0
var _lake: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.rivalry_pilot = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	ok("записался на ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	if Game.fair.sites.lots.is_empty():
		finish()
		return
	_lake = Game.fair.sites.lots[Fair.ANGLER]
	ok("у Снежка пруд на двенадцать рыб и одна яблоня", _cap() == 12 and not Game.fair.sites.pond_deep() and _trees() == 1,
			"пруд %d, яблонь %d" % [_cap(), _trees()])
	_dawn()
	_shift(true)
	ok("одна смена впереди — Снежок не растёт", not Game.fair.sites.pond_deep() and _behind() == 1, "подряд %d" % _behind())
	_shift(false)
	ok("отстал — счёт сбрасывается", not Game.fair.sites.pond_deep() and _behind() == 0, "подряд %d" % _behind())
	_shift(true)
	var block := _lake + Vector2i(6, Fair.Sites.FLOOR + 1)
	World.set_tile(block.x, block.y, IDs.T.STONE)
	UI.hud.clear_notes()
	_shift(true)
	ok("под чашей камень — Снежок не строит и камень не трогает", not Game.fair.sites.pond_deep()
			and World.get_tile_v(block) == IDs.T.STONE and _cap() == 12 and not note_has("Снежок не сдаётся"),
			"подряд %d" % _behind())
	World.set_tile(block.x, block.y, IDs.T.AIR)
	_shift(true)
	ok("две смены подряд впереди — Снежок углубил пруд и посадил вторую яблоню", Game.fair.sites.pond_deep()
			and _cap() == 16 and _trees() == 2 and World.fluid_level(_lake + Vector2i(6, Fair.Sites.FLOOR)) > 0
			and World.get_tile_v(_lake + Vector2i(6, Fair.Sites.FLOOR + 1)) == IDs.T.PLANKS, "пруд %d, яблонь %d" % [_cap(), _trees()])
	ok("участнику сказано, в журнале — «пруд больше»", note_has("Снежок не сдаётся") and _board_name_has("пруд больше"))
	ok("новое дно и вторая яблоня — двор Снежка: копать и рубить их нельзя",
			World.is_protected(_lake + Vector2i(6, Fair.Sites.FLOOR + 1)) and _second_tree_guarded())
	var water: Dictionary = Fishery.body_at(_lake + Fair.Sites.POND)
	water["fish"] = 11.0
	water["fed"] = 0.0
	Game.fair.sites.upkeep()
	ok("подкармливает выросший пруд, когда рыбы меньше двенадцати из шестнадцати", float(water["fed"]) > 0.0)
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("мир с выросшим Снежком загрузился", Save.apply(saved) and Game.fair.sites.pond_deep() and _cap() == 16)
	for i in 3:
		_shift(true)
	ok("растёт один раз: дно не опускается дальше", World.get_tile_v(_lake + Vector2i(6, Fair.Sites.FLOOR + 1)) == IDs.T.PLANKS
			and World.get_tile_v(_lake + Vector2i(6, Fair.Sites.FLOOR + 2)) == IDs.T.AIR and _trees() == 2)
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var shown: String = Tr.shown(Tr.word(GROWN))
		if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
			wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("строка о росте влезает в ленту на шести языках", wide.is_empty(), " | ".join(wide))
	Game.fair.command(player, Fair.Act.LEAVE)
	player.invuln = 0.0
	finish()


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


## Смена: у Снежка пять рыбок и зарплата (18 очков); игрок либо впереди (30 очков), либо ни с чем.
func _shift(ahead: bool) -> void:
	Game.fair.record(Fair.Sites.FISHER_UID, "fish", 5)
	Game.fair.record(Fair.Sites.FISHER_UID, "pay", 1)
	if ahead:
		Game.fair.record(_uid, "fish", 6)
		Game.fair.record(_uid, "stall", 3)
		Game.fair.record(_uid, "pay", 1)
	_dawn()


func _behind() -> int:
	for yard in Game.fair.save_state().get("yards", []):
		if int(yard["id"]) == Fair.ANGLER:
			return int(yard.get("behind", 0))
	return -1


func _cap() -> int:
	return int(Fishery.body_at(_lake + Fair.Sites.POND).get("cap", 0))


func _trees() -> int:
	var n: int = 0
	for tree in World.plants:
		if is_instance_valid(tree) and tree.alive and Game.fair.sites.orchard_at(tree) == Fair.ANGLER:
			n += 1
	return n


func _second_tree_guarded() -> bool:
	for tree in World.plants:
		if is_instance_valid(tree) and tree.alive and World.world_to_cell(tree.global_position) == _lake + Vector2i(Fair.Sites.FISHER_TREES[1], 1):
			return Game.fair.sites.orchard_at(tree) == Fair.ANGLER
	return false


func _board_name_has(part: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["name"]).contains(part):
				return true
	return false
