extends ScenarioBase
## Флажки в мире (#1516, ADR-034): флажки побед видны на вывеске двора и над копилкой, а не только
## числом в журнале. Прогон ярмарки: свои флажки были видны только в журнале, чужие — нигде, а боты
## флажков не получали вовсе.
##  * в начале флажков нет ни на вывеске Снежка, ни над копилкой героя;
##  * герой проиграл вражду Снежку — флажок Снежку, на вывеске его двора; герою — итог вражды
##    («Вражда проиграна… Флажок — сопернику.»), а не «выбери дело на завтра»;
##  * герой выиграл вражду — флажок ему, над его копилкой; итог — «Вражда выиграна… Флажок — тебе.»;
##  * ничья (три ровных раунда; при 1–1 вражду решает сумма очков, сценарий fair_feud_sum) — флажков
##    никому, итог — «Вражда вничью…»;
##  * у копилки Снежка нет флага хозяйства героя (в одиночной игре там висел наряд героя);
##  * флажки дворов — в файле мира; снимок входа несёт их всем входящим (метка хозяина → флажки);
##  * итоги вражды влезают в ленту на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const LOST: String = "Вражда проиграна: очки %d–%d, победы %d–%d. Флажок — сопернику."
const WON: String = "Вражда выиграна! Очки %d–%d, победы %d–%d. Флажок — тебе."
const DRAW: String = "Вражда вничью: очки %d–%d, победы %d–%d. Флажок никому."

var _uid: int = 0
var _sign: FishPail = null
var _pail: FishPail = null


func run() -> void:
	Game.rivalry_pilot = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	ok("записался на ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	if Game.fair.sites.lots.is_empty():
		finish()
		return
	_sign = World.machines.get(Game.fair.sites.lots[Fair.ANGLER])
	var c: Vector2i = World.world_to_cell(player.global_position)
	clear_cells(c + Vector2i(2, -3), c + Vector2i(4, 0))
	put_machine("Pail", c + Vector2i(3, 0), 0)
	_pail = World.machines.get(c + Vector2i(3, 0))
	_pail.stamp(player)
	Workers.local_crew = [[0, 0, 8, 3], [0, 3, 8, 11]]
	await wait(1.2)
	ok("флажков пока нет: ни на вывеске Снежка, ни над копилкой героя", _sign.wins == 0 and _pail.wins == 0
			and Game.fair.world_flags().is_empty())
	ok("у копилки Снежка нет флага хозяйства героя", _sign.flag_runs().is_empty() and not _pail.flag_runs().is_empty())

	_dawn()
	UI.hud.clear_notes()
	_feud([false, false])
	await wait(1.2)
	ok("проиграл вражду Снежку — флажок Снежку, он на вывеске его двора", Game.fair.flags_of(Fair.Sites.FISHER_UID) == 1
			and _sign.wins == 1 and _my_flags() == 0 and _pail.wins == 0, "у Снежка %d, у героя %d" % [_sign.wins, _my_flags()])
	ok("герою — итог вражды, а не «выбери дело на завтра»", note_has("Вражда проиграна") and note_has("Флажок — сопернику")
			and not _last_feud_note().contains("Выбери дело"), _last_feud_note())

	UI.hud.clear_notes()
	_feud([true, true])
	await wait(1.2)
	ok("выиграл вражду — флажок герою, он над его копилкой", _my_flags() == 1 and _pail.wins == 1 and _sign.wins == 1,
			"у героя %d, над копилкой %d" % [_my_flags(), _pail.wins])
	ok("итог победы: «Флажок — тебе»", note_has("Вражда выиграна") and note_has("Флажок — тебе"))

	UI.hud.clear_notes()
	_feud([null, null, null])
	await wait(1.2)
	ok("ничья — флажков никому", _my_flags() == 1 and _sign.wins == 1 and note_has("Вражда вничью"),
			"у героя %d, у Снежка %d" % [_my_flags(), _sign.wins])

	var expected: Dictionary = {Chest.owner_tag(Fair.Sites.FISHER_UID): 1, Chest.owner_tag(_uid): 1}
	ok("флажки всех дворов — по меткам хозяев, uid в них нет", Game.fair.world_flags() == expected, str(Game.fair.world_flags()))
	var join: Dictionary = Save.gather_join()
	ok("снимок входа несёт флажки всем входящим", join["game"].get("fair_flags") == expected and not join["game"].has("network_fair"))
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("флажки — в файле мира: после загрузки те же", Save.apply(saved) and Game.fair.flags_of(Fair.Sites.FISHER_UID) == 1
			and Game.fair.flags_of(_uid) == 1 and Game.fair.flags_of(Fair.Sites.TRADER_UID) == 0)

	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in [LOST, WON, DRAW]:
			var shown: String = Tr.shown(Tr.pack(line, [18, 30, 2, 0]))
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("итоги вражды влезают в ленту на шести языках", wide.is_empty(), " | ".join(wide))
	Workers.local_crew = []
	Game.fair.command(player, Fair.Act.LEAVE)
	player.invuln = 0.0
	finish()


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


## Вражда со Снежком: вызов, согласие, рассвет начинает спор, дальше по смене на раунд. В смене у
## Снежка пять рыбок и зарплата (18 очков); герой впереди (true — 30 очков), ни с чем (false) или
## вровень (null — те же 18: ничья раунда).
func _feud(rounds: Array) -> void:
	Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_dawn()
	for ahead in rounds:
		Game.fair.record(Fair.Sites.FISHER_UID, "fish", 5)
		Game.fair.record(Fair.Sites.FISHER_UID, "pay", 1)
		if ahead == null:
			Game.fair.record(_uid, "fish", 5)
			Game.fair.record(_uid, "pay", 1)
		elif ahead:
			Game.fair.record(_uid, "fish", 6)
			Game.fair.record(_uid, "stall", 3)
			Game.fair.record(_uid, "pay", 1)
		_dawn()


func _my_flags() -> int:
	return int(Game.fair.view(player).get("flags", -1))


func _last_feud_note() -> String:
	var last: String = ""
	for line in note_texts():
		if String(line).begins_with("Вражда"):
			last = String(line)
	return last
