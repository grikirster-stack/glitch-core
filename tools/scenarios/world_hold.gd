extends ScenarioBase
## Трюм котолёта (#1078; docs/adr/0009-living-universe.md, § 7, этап К5б): груз в соседний мир.
##  * что не возят: блок своего мира, старый предмет, подарок новичкам этого мира (из файла
##    мира); обычные вещи и вещи обычного стартового набора возят;
##  * без созвездия ящика «Трюм» в кабине нет: ни подсказки, ни E;
##  * в созвездии (порт «Поляны Попрыгуна», сосед «Космосклон») ящик у дверцы кабины: подсказка
##    «положить в трюм: …»; E — стопка из лапы ушла в отсек героя; четыре стопки — пятая не
##    влезает, а стопка того же предмета докладывается; E с пустой лапой — всё назад в рюкзак;
##    не в кабине — нельзя; запрещённое — сказано почему, из рюкзака не ушло;
##  * сохранение помнит отсек;
##  * рейс: отсек ушёл записью в папку созвездия (cargo/kosmo/), трюм пуст;
##  * мир прилёта забирает запись: груз — в отсеке того же игрока, ему сказано; чужие ключи,
##    свои блоки мира и кривые записи не берутся;
##  * мир прилёта не поднялся 12 часов — груз вернулся в отсек мира отлёта; живой мир свой груз
##    не отдаёт, чужой груз мир не берёт; запись, которую уже застолбили, второй раз не взять.

const FILE: String = "res://worlds/keeper_glade.json"
const SLOT: String = "hold_test"
const NEAR: String = "kosmo"
const HOME: String = "glade"

var v: Voyage = null
var _seed0: int = 0
var _uid: int = 0
## Сетевой uid героя до сценария: свой uid на время прогона — и вернуть, иначе следующие
## сценарии того же процесса видят героя с чужим uid (worm_pet: нора «чужая»).
var _net_uid0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	v = Game.voyage
	_rules()
	ok("файл мира с портом применён", WorldPack.apply_text(FileAccess.get_file_as_string(FILE)) == "")
	_make()
	await wait(0.6)
	if World.port_cell.x < 0 or v.rocket == null:
		ok("порт и котолёт стоят", false, "порт %s" % str(World.port_cell))
		_restore()
		finish()
		return
	_uid = WorldHold.key_of(player)
	_net_uid0 = player.net_uid
	if _uid == 0:
		player.net_uid = 4242
		_uid = 4242
	await _no_links()
	Links.forced = true
	Links.configure("user://links_hold_%d/" % OS.get_process_id(), HOME)
	Links.wipe()
	Links.configure("user://links_hold_%d/" % OS.get_process_id(), HOME)
	_neighbor(NEAR, "Космосклон")
	await _cabin()
	await _saving()
	await _flight()
	_arrival()
	_returns()
	Links.wipe()
	Links.configure("", "")
	Links.forced = false
	_restore()
	clear_input()
	finish()


func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))   # мир файла — по его сиду, как на живом сервере
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _restore() -> void:
	if player.house != null:
		player._leave_house()
	player.net_uid = _net_uid0
	WorldPack.clear()
	_make()
	v.reset()


## Карточка соседнего мира в папке созвездия — «свежая» (помечена вперёд: писать её некому).
func _neighbor(world_id: String, title: String, age: float = -600.0) -> void:
	var card: Dictionary = {"id": world_id, "name": title, "biome": Biomes.SNOW, "port": 24652,
			"addrs": ["kosmo.example.org:31337"], "t": Time.get_unix_time_from_system() - age,
			"players": 0, "max": 8, "proto": Net.PROTO}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Links.dir + "worlds"))
	var f: FileAccess = FileAccess.open(Links.dir + "worlds/%s.json" % world_id, FileAccess.WRITE)
	f.store_string(JSON.stringify(card))
	f.close()
	Links.neighbors(true)
	v._recount()


func _hold_item(cab: RocketCabin) -> Dictionary:
	for it in cab.items:
		if String(it["kind"]) == "hold":
			return it
	return {}


func _give(id: int, n: int) -> void:
	player.inv.remove_id(id, player.inv.count_of(id))
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot
	player.inv.changed.emit()


func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.2)


func _files(sub: String) -> PackedStringArray:
	var path: String = Links.dir + "cargo/%s" % sub
	return DirAccess.get_files_at(path) if DirAccess.dir_exists_absolute(path) else PackedStringArray()


func _write(sub: String, fn: String, body: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Links.dir + "cargo/" + sub))
	var f: FileAccess = FileAccess.open(Links.dir + "cargo/%s/%s" % [sub, fn], FileAccess.WRITE)
	f.store_string(JSON.stringify(body))
	f.close()


# ------------------------------------------------------------------ ЧТО НЕ ВОЗЯТ

func _rules() -> void:
	var legacy: int = -1
	for k in DB.item_defs.keys():
		if DB.item_legacy(int(k)):
			legacy = int(k)
			break
	ok("не возят: блок своего мира, старый предмет; возят обычное и вещи обычного набора",
			WorldHold.why(IDs.I.CUSTOM_0).contains("другие") and (legacy < 0 or WorldHold.why(legacy) != "")
			and WorldHold.why(IDs.I.RUBBER) == "" and WorldHold.why(IDs.I.COAL) == "" and WorldHold.why(IDs.I.GLASS) == "",
			"%s | %s" % [WorldHold.why(IDs.I.CUSTOM_0), WorldHold.why(legacy) if legacy >= 0 else "-"])
	WorldPack.apply_text(FileAccess.get_file_as_string(FILE))
	var rules: Dictionary = WorldPack.data["rules"]
	var extra0 = rules["starter_extra"]
	rules["starter_extra"] = [[IDs.I.ELYTRA, 1]]
	var gift: String = WorldHold.why(IDs.I.ELYTRA)
	rules["starter_extra"] = extra0
	ok("не возят то, что этот мир дарит новичкам (файл мира): элитры «Космосклона» — его подарок",
			gift.contains("дарит") and WorldHold.why(IDs.I.ELYTRA) == "" and WorldHold.why_alien(IDs.I.ELYTRA) == "", gift)
	WorldPack.clear()


# ------------------------------------------------------------------ БЕЗ СОЗВЕЗДИЯ

func _no_links() -> void:
	player._enter_house(v.rocket)
	await wait(0.3)
	var cab: RocketCabin = player.house.interior if player.house != null else null
	var it: Dictionary = _hold_item(cab) if cab != null else {}
	var hint: String = cab.hint_at(cab.item_pos(it)) if cab != null and not it.is_empty() else "?"
	ok("без созвездия ящика «Трюм» нет: E у двери — выйти, про трюм ни слова", cab != null and not it.is_empty()
			and not v.hold_on() and cab.item_near(cab.item_pos(it)).is_empty() and not hint.contains("трюм")
			and v.hold_use(player).contains("рейсов туда отсюда нет"), "«%s»" % hint)
	player._leave_house()
	await wait(0.2)


# ------------------------------------------------------------------ КАБИНА

func _cabin() -> void:
	ok("созвездие: сосед есть, порт работает — трюм открыт", v.links_mode() and v.port_mode() and v.hold_on())
	player._enter_house(v.rocket)
	await wait(0.3)
	var cab: RocketCabin = player.house.interior if player.house != null else null
	if cab == null:
		ok("герой в кабине", false)
		return
	var it: Dictionary = _hold_item(cab)
	player.global_position = cab.item_pos(it) + Vector2(0.0, 0.0)
	player.vel = Vector2.ZERO
	_give(IDs.I.RUBBER, 6)
	await wait(0.3)
	ok("у ящика с резиной в лапе — «[E] — положить в трюм: Резиновый блок ×6»",
			String(UI.hud.hint_text) == "[E] — положить в трюм: Резиновый блок ×6" and cab.item_near(player.global_position) == it,
			"«%s»" % UI.hud.hint_text)
	UI.hud.clear_notes()
	await _tap_e()
	ok("E — стопка ушла в отсек героя, из рюкзака её нет, сказано", v.hold.list_of(_uid) == [[IDs.I.RUBBER, 6]]
			and player.inv.count_of(IDs.I.RUBBER) == 0 and note_has("Положил в трюм: Резиновый блок ×6"),
			"%s, в рюкзаке %d" % [str(v.hold.list_of(_uid)), player.inv.count_of(IDs.I.RUBBER)])
	_english()
	for e in [[IDs.I.GLASS, 20], [IDs.I.COAL, 10], [IDs.I.IRON_INGOT, 5]]:
		_give(int(e[0]), int(e[1]))
		await _tap_e()
	_give(IDs.I.LOG, 8)
	await wait(0.2)
	UI.hud.clear_notes()
	await _tap_e()
	ok("четыре стопки — пятая не влезает, бревна в рюкзаке, сказано", v.hold.list_of(_uid).size() == Balance.HOLD_SLOTS
			and player.inv.count_of(IDs.I.LOG) == 8 and note_has("Трюм полон"), str(v.hold.list_of(_uid)))
	_give(IDs.I.RUBBER, 3)
	await _tap_e()
	ok("стопка того же предмета докладывается и в полный трюм", v.hold.list_of(_uid)[0] == [IDs.I.RUBBER, 9]
			and player.inv.count_of(IDs.I.RUBBER) == 0, str(v.hold.list_of(_uid)))
	_give(IDs.I.CUSTOM_0, 4)
	UI.hud.clear_notes()
	await wait(0.2)
	var deny_hint: String = String(UI.hud.hint_text)
	await _tap_e()
	ok("свой блок мира — подсказка и ответ говорят почему, из рюкзака не ушёл", deny_hint.contains("другие")
			and note_has("другие") and player.inv.count_of(IDs.I.CUSTOM_0) == 4, "«%s»" % deny_hint)
	player.inv.remove_id(IDs.I.CUSTOM_0, 4)
	player.inv.remove_id(IDs.I.LOG, 8)
	select_empty_slot()
	await wait(0.2)
	ok("с пустой лапой — «забрать из трюма всё: 4 стопки» (что именно — на табло над ящиком)",
			String(UI.hud.hint_text) == "[E] — забрать из трюма всё: 4 стопки", "«%s»" % UI.hud.hint_text)
	UI.hud.clear_notes()
	await _tap_e()
	ok("E с пустой лапой — всё назад в рюкзак, отсек пуст, сказано", v.hold.list_of(_uid).is_empty()
			and player.inv.count_of(IDs.I.RUBBER) == 9 and player.inv.count_of(IDs.I.GLASS) >= 20
			and note_has("Забрал из трюма всё: 4 стопки"), str(v.hold.list_of(_uid)))
	player.inv.remove_id(IDs.I.GLASS, player.inv.count_of(IDs.I.GLASS))
	_give(IDs.I.RUBBER, 6)
	await _tap_e()
	_give(IDs.I.GLASS, 20)
	await _tap_e()
	player._leave_house()
	await wait(0.2)
	_give(IDs.I.COAL, 3)
	ok("не в кабине — в трюм не положить", v._hold_do(player, true, player.inv.selected).contains("зайди внутрь")
			and player.inv.count_of(IDs.I.COAL) == 3 and v.hold.list_of(_uid).size() == 2)


## По-английски подсказки и ответы трюма — без кириллицы (строки с подстановкой — Tr.pack).
func _english() -> void:
	Tr.set_language("en", false)
	var lines: PackedStringArray = PackedStringArray()
	_give(IDs.I.GLASS, 20)
	lines.append(v.hold_hint(player))
	select_empty_slot()
	lines.append(v.hold_hint(player))
	lines.append(Tr.s(WorldHold.why(IDs.I.CUSTOM_0)))
	lines.append(Tr.shown(Tr.pack("Положил в трюм: {item} ×{n}. Полетишь в другой мир — груз полетит с тобой.",
			{"item": Tr.word(DB.item_name(IDs.I.RUBBER)), "n": 6})))
	lines.append(Tr.shown(Tr.pack("В трюме котолёта твой груз: {n} {stacks}. Зайди в кабину — E у ящика «Трюм».",
			{"n": 2, "stacks": Tr.plural(2, ["стопка", "стопки", "стопок"])})))
	Tr.set_language(Tr.SOURCE, false)
	var bad: PackedStringArray = PackedStringArray()
	for s in lines:
		if s == "" or has_cyrillic(s):
			bad.append(s)
	ok("по-английски подсказки и ответы трюма — без кириллицы", bad.is_empty(), " | ".join(bad) if not bad.is_empty() else lines[4])


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saving() -> void:
	var before: Array = v.hold.list_of(_uid)
	ok("сохранение записано", Save.save_game(SLOT))
	v.hold.clear()
	ok("загрузка вернула мир", Save.load_game(SLOT))
	await wait(0.6)
	ok("отсек трюма пережил сохранение и загрузку", v.hold.list_of(_uid) == before and before == [[IDs.I.RUBBER, 6], [IDs.I.GLASS, 20]],
			"%s → %s" % [str(before), str(v.hold.list_of(_uid))])
	Save.remove(SLOT)


# ------------------------------------------------------------------ РЕЙС И ПРИЛЁТ

func _flight() -> void:
	Links.configure(Links.dir, HOME)
	_neighbor(NEAR, "Космосклон")
	player._enter_house(v.rocket)
	await wait(0.3)
	# Свой герой хоста рейсом не улетает (в мир соседа уходят клиенты): на время рейса герой —
	# «клиент» с номером пира 7, на борту.
	var pid0: int = player.peer_id
	player.peer_id = 7
	v.aboard[7] = true
	v._hop_links(Voyage.LINK + NEAR)
	player.peer_id = pid0
	var files: PackedStringArray = _files(NEAR)
	var c: Dictionary = Links.read_cargo(Links.dir + "cargo/%s/%s" % [NEAR, files[0]]) if files.size() == 1 else {}
	ok("рейс: отсек ушёл одной записью в папку созвездия — чей, откуда, что; трюм пуст",
			files.size() == 1 and files[0].ends_with(".json") and int(c.get("uid", 0)) == _uid and String(c.get("from", "")) == HOME
			and c.get("items", []) == [[IDs.I.RUBBER, 6], [IDs.I.GLASS, 20]] and v.hold.list_of(_uid).is_empty(),
			"%s %s" % [str(files), str(c)])
	if player.house != null:
		player._leave_house()
	await wait(0.2)


func _arrival() -> void:
	# Тот же процесс становится миром прилёта «Космосклон».
	Links.configure(Links.dir, NEAR)
	UI.hud.clear_notes()
	var n: int = Links.deliver_cargo(false)
	ok("мир прилёта забрал груз: он в отсеке того же игрока, запись стёрта, игроку сказано",
			n == 1 and v.hold.list_of(_uid) == [[IDs.I.RUBBER, 6], [IDs.I.GLASS, 20]] and _files(NEAR).is_empty()
			and note_has("В трюме котолёта твой груз: 2 стопки"), "%d, %s, %s" % [n, str(v.hold.list_of(_uid)), str(_files(NEAR))])
	v.hold.clear()
	var t: float = Time.get_unix_time_from_system()
	_write(NEAR, "%d+%s+1.json" % [_uid, HOME], {"uid": _uid, "from": HOME, "name": "Поляна", "nick": "Тим",
			"items": [["NO_SUCH_THING", 5], ["CUSTOM_0", 3], ["COAL", 2]], "t": t})
	_write(NEAR, "0+%s+2.json" % HOME, {"uid": 0, "from": HOME, "items": [["COAL", 7]], "t": t})
	_write(NEAR, "junk.json", {})
	var f: FileAccess = FileAccess.open(Links.dir + "cargo/%s/broken.json" % NEAR, FileAccess.WRITE)
	f.store_string("{не json")
	f.close()
	Links.deliver_cargo(false)
	ok("чужой ключ и свой блок мира не берутся, запись без игрока и кривая — тоже; уголь из груза — в трюме",
			v.hold.list_of(_uid) == [[IDs.I.COAL, 2]] and not v.hold.rows.has(0), str(v.hold.rows))
	v.hold.clear()
	for fn in _files(NEAR):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Links.dir + "cargo/%s/%s" % [NEAR, fn]))


# ------------------------------------------------------------------ ВОЗВРАТ

func _returns() -> void:
	Links.configure(Links.dir, HOME)
	_neighbor(NEAR, "Космосклон")
	var old: float = Time.get_unix_time_from_system() - Links.CARGO_RETURN - 60.0
	var body: Dictionary = {"uid": _uid, "from": HOME, "name": "Поляна", "nick": "Тим", "items": [["RUBBER", 4]], "t": old}
	_write("ghost", "%d+%s+1.json" % [_uid, HOME], body)              # мира «ghost» в созвездии нет
	_write(NEAR, "%d+%s+2.json" % [_uid, HOME], body)                 # «Космосклон» жив — свой груз заберёт сам
	var foreign: Dictionary = body.duplicate()
	foreign["from"] = "other"
	_write("ghost", "%d+other+3.json" % _uid, foreign)                # чужой груз — не наш
	var fresh: Dictionary = body.duplicate()
	fresh["t"] = Time.get_unix_time_from_system()
	_write("ghost", "%d+%s+4.json" % [_uid, HOME], fresh)             # свежий — ещё подождёт
	v.hold.clear()
	UI.hud.clear_notes()
	var n: int = Links.deliver_cargo(true)
	ok("мир прилёта не поднялся двенадцать часов — груз вернулся в отсек мира отлёта, игроку сказано",
			n == 1 and v.hold.list_of(_uid) == [[IDs.I.RUBBER, 4]] and note_has("В трюме котолёта твой груз"),
			"%d, %s" % [n, str(v.hold.list_of(_uid))])
	ok("живой мир свой груз не отдаёт, чужой и свежий груз остаются ждать",
			_files(NEAR).size() == 1 and _files("ghost").size() == 2, "%s | %s" % [str(_files(NEAR)), str(_files("ghost"))])
	# Две службы — одна запись: кто первым застолбил, того и груз.
	v.hold.clear()
	_write("ghost", "%d+%s+5.json" % [_uid, HOME], body)
	var taken: String = Links._claim(Links.dir + "cargo/ghost/", "%d+%s+5.json" % [_uid, HOME], ".ghost.take")
	Links.deliver_cargo(true)
	ok("запись, которую уже застолбил другой мир, второй раз не взять", taken != "" and v.hold.list_of(_uid).is_empty(),
			str(v.hold.rows))
