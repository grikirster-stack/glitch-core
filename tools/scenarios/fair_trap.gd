extends ScenarioBase
## Ловушка срывает налёт до рассвета (#1516, ADR-034 «Двор без хозяина»). Раньше заряд у копилки
## со схемой «Охрана двора» ничего не защищал: волна отбрасывала налётчика, он возвращался и
## уносил рыбки, а заряд был потрачен. Правила хоста без запуска клиентов:
##  * настоящий динамит у копилки взорвался во время налёта — налёт сорван, рыбки на месте, вражды
##    нет; налётчику строка «Ловушка!…», до рассвета этот двор для него закрыт: ни адреса, ни налёта;
##  * другой налётчик тот же двор тронуть может: ловушка спугнула только того, кого накрыла волна;
##  * в книге двора — кого и когда спугнула ловушка; хозяину строка в журнале и, когда вернётся, в
##    ленте, один раз; отметку «сказать» клиенту не шлём;
##  * ловушки ночи — в файле мира: после загрузки двор для спугнутого по-прежнему закрыт; рассвет
##    снимает запрет;
##  * волна накрыла у копилки до налёта — налёт не начинается, двор закрыт; летящую птичку волна
##    не подбрасывает, но налёт срывает так же;
##  * без волны налёт идёт, как шёл: три рыбки и вражда;
##  * строки влезают в ленту и в журнал телефона при 150 % на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const HOME := 7301
const RIVAL := 7302
const THIRD := 7303
const HIDDEN := Vector2i(-1, -1)
const TRAP_NOTE := "Ловушка! Взрывная волна сорвала налёт. До рассвета этот двор для тебя закрыт."
const TRAP_DENIED := "Ловушка тебя спугнула: к этому двору до рассвета не подойти."
const TRAP_NEWS := "Пока тебя не было — ловушка сработала · %s · налёт сорван."
const TRAP_ROW := "Ловушка сработала · день %d · %s · налёт сорван."
const DEFENSE_ROW := "Защитит и ловушка — схема «Охрана двора» в тетради схем: волна срывает налёт до рассвета."


class Guest:
	extends Node2D
	var net_uid: int
	var nick: String
	var dead := false
	var server_ghost := false
	var net_role := 0
	var told: Array = []

	func _init(uid: int, label: String) -> void:
		net_uid = uid
		nick = label

	func tell(message: String, _color: Color) -> void:
		told.append(message)


func run() -> void:
	var initial_role: int = Net.role
	var initial_uid: int = player.net_uid
	var initial_players: Array = Game.players
	var initial_day: int = Game.day_number
	var initial_time: float = Game.time_of_day
	var owner := Guest.new(RIVAL, "Аня")
	var third := Guest.new(THIRD, "Вера")
	player.invuln = 1.0e9
	Net.role = Net.Role.HOST
	Game.players = [player, owner, third]
	player.net_uid = HOME
	var joined: bool = Game.fair.command(player, Fair.Act.JOIN)["ok"] and Game.fair.command(owner, Fair.Act.JOIN)["ok"] \
			and Game.fair.command(third, Fair.Act.JOIN)["ok"]
	ok("три двора записались на ярмарку", joined)
	if joined:
		_check_trap(owner, third)
	Net.role = initial_role
	player.net_uid = initial_uid
	player.flying = false
	player.blast_soft = 0.0
	player.invuln = 0.0
	Game.players = initial_players
	Game.day_number = initial_day
	Game.time_of_day = initial_time
	Game.fair = Fair.new()
	owner.free()
	third.free()
	finish()


func _check_trap(owner: Guest, third: Guest) -> void:
	# Площадка в небе там, где взрывать можно: у лагеря и домов котиков заряд не загорится.
	var base := Vector2i(30, 12)
	while base.x < World.W - 30 and Blast.refusal_pack(base, Balance.DYNAMITE_RADIUS, RIVAL) != "":
		base.x += 8
	clear_cells(base + Vector2i(-6, -4), base + Vector2i(8, 1))
	for x in range(base.x - 6, base.x + 9):
		World.set_tile(x, base.y + 1, IDs.T.PLANKS)
	var bank: FishPail = _pail(base, RIVAL)
	var dest: FishPail = _pail(base + Vector2i.LEFT, HOME)
	var third_dest: FishPail = _pail(base + Vector2i(-2, 0), THIRD)
	player.global_position = bank.global_position
	third.global_position = bank.global_position
	var id: int = Game.fair.view(owner)["id"]
	for hero in [player, owner, third]:
		Game.fair.command(hero, Fair.Act.RAID_MODE, 1)
	_dawn()
	Game.fair.disconnect_hero(owner)
	Game.players.erase(owner)
	bank.put(9)
	var charge: Dynamite = put_machine("Dynamite", base + Vector2i(2, 0), 0) as Dynamite
	charge.placed_by = RIVAL
	ok("заряд хозяйки у её копилки: взрывать можно, налёт на двор доступен", Blast.refusal_pack(charge.cell, charge.radius(), RIVAL) == ""
			and _address(id) == bank.cell, Blast.refusal_pack(charge.cell, charge.radius(), RIVAL))

	UI.hud.clear_notes()
	ok("налёт начался", _raid(player, id))
	Game.fair.tick(2.0)
	ok("хозяйкин заряд загорелся", charge.ignite(RIVAL) == "" and charge.lit())
	charge.explode()
	Game.fair.tick(0.1)
	ok("динамит взорвался во время налёта: копилка цела, героя накрыла волна", World.machines.get(bank.cell) == bank
			and not World.machines.has(base + Vector2i(2, 0)) and player.blast_soft > 0.0)
	ok("налёт сорван: рыбки на месте, вражды нет", bank.fish == 9 and dest.fish == 0
			and Game.fair.view(player)["phase"] == Fair.Phase.FREE and Game.fair._raiding.is_empty())
	ok("налётчику — строка о ловушке", note_has("Ловушка! Взрывная волна сорвала налёт."), str(note_texts()))
	var refused: Dictionary = Game.fair.command(player, Fair.Act.RAID, id)
	ok("до рассвета двор для него закрыт: ни адреса копилки, ни налёта", _address(id) == HIDDEN and not refused["ok"]
			and Tr.shown(String(refused["text"])) == Tr.s(TRAP_DENIED), Tr.shown(String(refused["text"])))
	player.blast_soft = 0.0
	ok("и когда волна уже улеглась — тоже", not _raid(player, id) and bank.fish == 9)
	ok("другого налётчика ловушка не спугнула: ему двор открыт", _raid(third, id))
	Game.fair._cancel_raids(Game.fair.view(third)["id"])

	var book: Dictionary = Game.fair._yards[id]
	var raider: String = String(player.nick).left(16)
	var own_view: Dictionary = Game.fair.view(owner)
	ok("в книге двора — кого и когда спугнула ловушка; отметку «сказать» клиенту не шлём", book.get("trapped") == raider
			and book.get("trap_day") == Game.day_number and book.get("trap_news") == true and not own_view.has("trap_news")
			and own_view.get("trapped") == raider and owner.told.is_empty(), str(own_view.get("trapped")))
	_check_journal(own_view, raider)

	var game: Dictionary = Save.decode(Save.encode({"game": {"network_fair": Game.fair.save_state()}}))["game"]
	Game.fair.restore(game["network_fair"])
	ok("ловушки ночи — в файле мира: после загрузки двор для спугнутого закрыт", _address(id) == HIDDEN
			and not _raid(player, id) and Game.fair._yards[id].get("trap_news") == true)
	Game.players.append(owner)
	Game.fair.reconnect(owner)
	Game.fair.reconnect(owner)
	ok("вернувшейся хозяйке — строка о ловушке, один раз", owner.told.size() == 1
			and Tr.shown(String(owner.told[0])) == Tr.s(TRAP_NEWS) % raider, str(owner.told))
	Game.fair.disconnect_hero(owner)
	Game.players.erase(owner)

	_dawn()
	ok("рассвет снимает запрет: новой ночью двор снова открыт", _address(id) == bank.cell)
	UI.hud.clear_notes()
	Blast.wave(bank.cell + Vector2i(2, 0), Balance.DYNAMITE_RADIUS, false)
	ok("волна накрыла у копилки до налёта — налёт не начинается, двор закрыт", player.blast_soft > 0.0 and not _raid(player, id)
			and note_has("Ловушка! Взрывная волна сорвала налёт.") and _address(id) == HIDDEN and bank.fish == 9)

	_dawn()
	player.blast_soft = 0.0
	player.flying = true
	UI.hud.clear_notes()
	ok("птичка начала налёт", _raid(player, id))
	Blast.wave(bank.cell + Vector2i(2, 0), Balance.DYNAMITE_RADIUS, false)
	Game.fair.tick(0.1)
	ok("летящую птичку волна не подбрасывает, но налёт срывает так же", note_has("Ловушка! Взрывная волна сорвала налёт.")
			and _address(id) == HIDDEN and bank.fish == 9 and Game.fair._raiding.is_empty())
	player.flying = false

	_dawn()
	player.blast_soft = 0.0
	ok("без волны налёт идёт, как шёл", _raid(player, id))
	Game.fair.tick(Fair.RAID_SECONDS + 0.1)
	ok("три рыбки в своей копилке, вражда началась", bank.fish == 6 and dest.fish == 3 and third_dest.fish == 0
			and Game.fair.view(player)["phase"] == Fair.Phase.READY)

	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in [Tr.shown(Tr.word(TRAP_NOTE)), Tr.shown(Tr.word(TRAP_DENIED)), Tr.shown(Tr.pack(TRAP_NEWS, ["Мурзик-Барсик123"]))]:
			if not fits_feed(line) or (lang != "ru" and has_cyrillic(line.replace("Мурзик-Барсик123", ""))):
				wide.append("%s: %s" % [lang, line])
	Tr.set_language(language, false)
	ok("строки ловушки влезают в ленту на шести языках", wide.is_empty(), " | ".join(wide))


## Журнал хозяйки из личного снимка, как у клиента: строка о ловушке и строка о защите видны на
## телефоне при 150 % в обоих положениях на шести языках.
func _check_journal(own_view: Dictionary, raider: String) -> void:
	var snapshot: Dictionary = NetCodec.decode_fair(NetCodec.encode_fair(own_view))
	Net.role = Net.Role.CLIENT
	Game.fair.apply_view(snapshot)
	ok("личный снимок со строкой о ловушке принят клиентом", Game.fair.view(player).get("trapped") == raider)
	var failures: PackedStringArray = []
	var journal: JournalPanel = UI.journal
	var language: String = Tr.language()
	var old_page: String = journal.page
	var old_canvas: Vector2 = UI.force_canvas
	var old_touch: bool = UI.touch_on
	var old_scale: float = UI.ui_scale
	UI.touch_on = true
	UI.ui_scale = 1.5
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	for screen in [Vector2(1600, 720), Vector2(720, 1600)]:
		UI.force_canvas = screen
		for lang in Tr.languages():
			Tr.set_language(lang, false)
			journal.refresh_board()
			for hint in [Tr.s(TRAP_ROW) % [Game.day_number, raider], Tr.s(DEFENSE_ROW)]:
				if not _hint_fits(journal, hint):
					failures.append("%s %s: %s" % [screen, lang, hint])
	journal.show_page(old_page)
	journal.close()
	Tr.set_language(language, false)
	UI.force_canvas = old_canvas
	UI.touch_on = old_touch
	UI.ui_scale = old_scale
	Net.role = Net.Role.HOST
	ok("строка о ловушке и строка о защите видны в журнале телефона при 150 % в обоих положениях на шести языках",
			failures.is_empty(), ", ".join(failures))


func _hint_fits(journal: JournalPanel, hint: String) -> bool:
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			if line["kind"] == "hint" and line["row"]["text"] == hint:
				return journal._block("rows").grow(0.5).encloses(placed["rect"])
	return false


func _pail(c: Vector2i, uid: int) -> FishPail:
	var bank: FishPail = put_machine("Pail", c, 0)
	bank.owner_uid = uid
	return bank


func _dawn() -> void:
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)
	Game.time_of_day = Balance.NIGHT_START + 0.01


func _raid(hero: Node2D, id: int) -> bool:
	return Game.fair.command(hero, Fair.Act.RAID, id)["ok"]


func _address(id: int) -> Vector2i:
	for row in Game.fair.view(player)["rows"]:
		if row["id"] == id:
			return row["bank"]
	return HIDDEN
