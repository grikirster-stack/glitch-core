extends ScenarioBase
## Правила хоста без ожидания двух процессов. В мире настоящие копилки и рабочие
## места; вход, снимок и выход игроков проверяет отдельный сетевой сценарий.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const HOME := 7301
const RIVAL := 7302
const THIRD := 7303
const HIDDEN := Vector2i(-1, -1)
const REST_TEXT := "Передышка после налёта: копилки под защитой до конца полной смены."
const NEWS_FEUD := "Пока тебя не было — налёт · %s · из копилки унесено %d. Идёт вражда — выбери дело на завтра в журнале хозяйства."
const NEWS_DONE := "Пока тебя не было — налёт · %s · из копилки унесено %d. Подробности — в журнале хозяйства."
const NEWS_PEACE := "Вражда окончена миром · %s. Флажок никому."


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
	Net.role = Net.Role.HOST
	Game.players = [player, owner, third]
	player.net_uid = HOME
	var joined: bool = Game.fair.command(player, Fair.Act.JOIN)["ok"] and Game.fair.command(owner, Fair.Act.JOIN)["ok"] \
			and Game.fair.command(third, Fair.Act.JOIN)["ok"]
	ok("три двора записались на ярмарку", joined)
	if joined:
		_check_banks(owner, third)
	Net.role = initial_role
	player.net_uid = initial_uid
	Game.players = initial_players
	Game.day_number = initial_day
	Game.time_of_day = initial_time
	Game.fair = Fair.new()
	owner.free()
	third.free()
	finish()


func _check_banks(owner: Guest, third: Guest) -> void:
	var base: Vector2i = World.beacon_cell + Vector2i(8, 0)
	clear_cells(base + Vector2i(-3, -3), base + Vector2i(5, 0))
	var bank: FishPail = _pail(base, RIVAL)
	var stash: FishPail = _pail(base + Vector2i(-2, 0), RIVAL)
	var dest: FishPail = _pail(base + Vector2i.RIGHT, HOME)
	var third_bank: FishPail = _pail(base + Vector2i(3, 0), THIRD)
	var common: FishPail = _pail(base + Vector2i(4, 0), -1)
	player.global_position = bank.global_position
	third.global_position = player.global_position
	var id: int = Game.fair.view(owner)["id"]
	for hero in [player, owner, third]:
		Game.fair.command(hero, Fair.Act.RAID_MODE, 1)
	_dawn()
	Game.fair.disconnect_hero(owner)
	Game.players.erase(owner)
	bank.put(3)
	common.put(7)
	ok("общая копилка не делает три зарплатных рыбки доступными для налёта", _address(id) == HIDDEN
			and not _raid(player, id) and bank.fish == 3 and common.fish == 7 and dest.fish == 0)
	bank.take(3)
	stash.put(5)
	dest.put(dest.room())
	ok("с полной своей копилкой адрес и налёт недоступны", _address(id) == HIDDEN and not _raid(player, id))
	dest.take(dest.fish)
	ok("адрес ведёт к непустой копилке, хотя пустая ближе", _address(id) == stash.cell and _raid(player, id))
	stash.take(2)
	Game.fair.tick(Fair.RAID_SECONDS + 0.1)
	ok("если излишек ушёл за время налёта, деньги и отношения не меняются", stash.fish == 3
			and dest.fish == 0 and Game.fair.view(player)["phase"] == Fair.Phase.FREE)
	for i in 4:
		var job: WorkBasket = put_machine("Basket", base + Vector2i(i - 2, -2), 0)
		job.owner_uid = RIVAL
		job.worker = i + 1
	bank.put(1)
	ok("четыре зарплаты защищены, даже когда лежат в двух копилках", bank.workers_near() == 4
			and _address(id) == HIDDEN and not _raid(player, id))
	stash.put(1)
	var cash: Array = Game.fair.view(player)["cash"]
	var owner_cash: Array = Game.fair.view(owner)["cash"]
	ok("над зарплатами свободна одна рыбка в общей казне", _address(id) == bank.cell and _raid(player, id))
	Game.fair.tick(Fair.RAID_SECONDS - 0.2)
	ok("до конца семи секунд деньги не переведены", bank.fish == 1 and stash.fish == 4 and dest.fish == 0)
	Game.fair.tick(0.3)
	ok("перевод ровно одной рыбки: четыре зарплаты остаются, общая и третья копилки не тронуты",
			bank.fish == 0 and stash.fish == 4 and dest.fish == 1 and third_bank.fish == 0 and common.fish == 7)
	ok("налёт учтён расходом владельца, а очки и доходы ярмарки не меняются", Game.fair.view(player)["cash"] == cash
			and Game.fair.view(owner)["cash"] == owner_cash and Farm.ledger(RIVAL, Game.day_number)["raid_now"] == 1
			and Game.fair.view(player)["phase"] == Fair.Phase.READY and Game.fair.view(owner)["taken"] == 1)
	_check_recovery(owner, third, id, bank, dest)


func _check_recovery(owner: Guest, third: Guest, id: int, bank: FishPail, dest: FishPail) -> void:
	var game: Dictionary = Save.decode(Save.encode({"game": {"network_fair": Game.fair.save_state()}}))["game"]
	Game.fair.restore(game["network_fair"])
	var own_view: Dictionary = Game.fair.view(owner)
	ok("передышка сохранилась в книге двора и не видна сопернику", own_view.get("raid_rest") == true
			and not Game.fair.view(player).get("raid_rest", false))
	ok("отметка «сказать о налёте» сохранилась в книге двора, клиенту её не шлём, хозяину пока ничего не сказано",
			Game.fair._yards[id].get("raid_news") == true and not own_view.has("raid_news") and owner.told.is_empty())
	_check_journal(own_view)
	bank.put(6)
	_dawn()
	ok("следующей ночью ещё нельзя напасть; вражда при этом играет раунд", _address(id) == HIDDEN
			and not _raid(player, id) and Game.fair.view(player)["phase"] == Fair.Phase.PLAY)
	ok("после мира третий двор тоже не может обойти передышку", Game.fair.command(player, Fair.Act.PEACE, id)["ok"]
			and not _raid(third, id) and bank.fish == 6 and dest.fish == 1)
	# Хозяин вернулся после мира: о мире и о налёте — по строке в ленте, вражды уже нет.
	var raider: String = String(player.nick).left(16)
	ok("мир без хозяина: отметка в книге двора, клиенту её не шлём, хозяину пока ничего не сказано",
			Game.fair._yards[id].get("peace_news") == raider and not Game.fair.view(owner).has("peace_news")
			and not Game.fair.view(owner).has("peace_left") and owner.told.is_empty())
	Game.fair.reconnect(owner)
	ok("вернувшемуся — строка о налёте: кто и сколько унёс, подробности в журнале (вражда уже кончилась миром)",
			owner.told.size() == 2 and Tr.shown(String(owner.told[0])) == Tr.s(NEWS_DONE) % [raider, 1],
			Tr.shown(String(owner.told[0])) if not owner.told.is_empty() else "")
	ok("следом — строка о мире: кто закончил вражду", owner.told.size() == 2
			and Tr.shown(String(owner.told[1])) == Tr.s(NEWS_PEACE) % raider and not Game.fair._yards[id].has("peace_news"),
			Tr.shown(String(owner.told.back())) if not owner.told.is_empty() else "")
	Game.fair.disconnect_hero(owner)
	_dawn(true)
	ok("промотка смены не расходует защиту", Game.fair.view(owner).get("raid_rest") == true and not _raid(third, id))
	Game.fair.record(RIVAL, "fish", 4)
	Game.fair.record(RIVAL, "pay", 1)
	_dawn()
	ok("полная смена приносит 15 очков и завершает передышку", not Game.fair.view(owner).get("raid_rest", true)
			and Game.fair.view(owner)["history"].back() == 15 and _raid(player, id))
	Game.fair.tick(Fair.RAID_SECONDS + 0.1)
	ok("даже после передышки за попытку переводится не больше трёх рыбок", bank.fish == 3 and dest.fish == 4)
	Game.fair.reconnect(owner)
	Game.fair.reconnect(owner)
	ok("после нового налёта вернувшемуся — строка: кто, сколько и что идёт вражда; второй вход её не повторяет",
			owner.told.size() == 3 and Tr.shown(String(owner.told[2])) == Tr.s(NEWS_FEUD) % [raider, 3]
			and Game.fair.view(owner)["phase"] == Fair.Phase.READY,
			Tr.shown(String(owner.told.back())) if not owner.told.is_empty() else "")
	_check_lock(owner, id, bank, dest)


## Замок (ADR-036): под красным лучом налётчик унесёт одну рыбку, и об этом ему сказано сразу.
func _check_lock(owner: Guest, id: int, bank: FishPail, dest: FishPail) -> void:
	Game.fair.command(player, Fair.Act.PEACE, id)
	Game.fair.disconnect_hero(owner)
	bank.put(6)
	for i in 2:
		Game.fair.record(RIVAL, "fish", 4)
		_dawn()
	bank.locked = true
	var was: Array = [bank.fish, dest.fish]
	var said: Dictionary = Game.fair.command(player, Fair.Act.RAID, id)
	ok("копилка под замком: налёт начать можно, налётчику сказано про одну рыбку", said["ok"]
			and Tr.shown(String(said["text"])).contains("не больше одной рыбки"), Tr.shown(String(said["text"])))
	Game.fair.tick(Fair.RAID_SECONDS + 0.1)
	ok("из-под замка унесли одну рыбку, а не три", bank.fish == int(was[0]) - Fair.RAID_LOCK_MAX
			and dest.fish == int(was[1]) + Fair.RAID_LOCK_MAX, "%s → %d, %d" % [was, bank.fish, dest.fish])
	bank.locked = false


func _check_journal(own_view: Dictionary) -> void:
	var snapshot: Dictionary = NetCodec.decode_fair(NetCodec.encode_fair(own_view))
	Net.role = Net.Role.CLIENT
	Game.fair.apply_view(snapshot)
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
			if not _hint_fits(journal, Tr.s(REST_TEXT)):
				failures.append("%s %s" % [screen, lang])
	journal.show_page(old_page)
	journal.close()
	Tr.set_language(language, false)
	UI.force_canvas = old_canvas
	UI.touch_on = old_touch
	UI.ui_scale = old_scale
	Net.role = Net.Role.HOST
	ok("из личного снимка передышка видна на телефоне при 150 % в обоих положениях и на шести языках",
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


func _dawn(skipped: bool = false) -> void:
	Game.day_number += 1
	Game.fair.dawn(Game.day_number, skipped)
	Game.time_of_day = Balance.NIGHT_START + 0.01


func _raid(hero: Node2D, id: int) -> bool:
	return Game.fair.command(hero, Fair.Act.RAID, id)["ok"]


func _address(id: int) -> Vector2i:
	for row in Game.fair.view(player)["rows"]:
		if row["id"] == id:
			return row["bank"]
	return HIDDEN
