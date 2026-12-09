extends ScenarioBase
## История мира, свой слот и избранное (#749; SaveHistory и раздел «Свой слот и чужая игра» в Save).
##  * рассвет пишет слот и кладёт запись «рассвет смены N»; повтор в ту же смену записи не добавляет;
##  * рассветы прореживаются: три последних и ещё три из тех, чья смена делится на пять; после
##    возврата назад убираются прежние рассветы, а не новые;
##  * запись — мир целиком: возврат к ней возвращает основной файл и миры биомов байт в байт,
##    лишний мир биома уходит; что лежало в слоте — остаётся записью «до возврата», и возврат
##    отменяется; битая запись слот не трогает;
##  * «вход в игру» — одна на мир; такое же состояние, как уже есть в истории, заново не кладётся;
##  * новая игра не стирает прежнюю: файл (со своим временем), миры биомов, история и звёздочка
##    переезжают в «Прежний мир», следующая — в «Прежний мир 2»; игроку об этом сказано; игра,
##    загруженная из слота, пишет в него же; «Сохранить как…» из новой игры чужого не берёт, а
##    из своей — уносит миры биомов и историю; сетевое сохранение, открытое в одиночной, слот не
##    стирает;
##  * отложенный мир зовётся по слоту, а после первой записи название лежит в самом файле;
##  * удалённый мир не оставляет ни файла, ни миров биомов, ни истории, ни звёздочки;
##  * избранный мир стоит в списке первым, отметка лежит в файле.

const SLOT: String = "hist_scn"
const NET_SLOT: String = "mp_hist_scn_auto"
const NAMED: String = "Замок истории"
const FRESH: String = "Новый замок"

var _slot0: String = ""
var _title0: String = ""
var _scn0: bool = true
var _dawn0: int = -1


func run() -> void:
	player.invuln = 1.0e9
	_slot0 = Save.slot
	_title0 = Save.title
	_scn0 = Game.scenario_mode
	_dawn0 = UI._dawn_saved_day
	_wipe()
	Save.slot = SLOT
	Save.title = ""
	Save.enter_slot(SLOT)   # слот свой: записи сценария ничего не «уводят»
	_dawn()
	_thin()
	_restore()
	_entry()
	_new_game()
	_named()
	_delete_and_fav()
	_wipe()
	Save.slot = _slot0
	Save.enter_slot(_slot0)
	Save.title = _title0
	Save.kept_title = ""
	Game.scenario_mode = _scn0
	UI._dawn_saved_day = _dawn0
	player.invuln = 0.0
	await wait(0.1)
	finish()


## Все «Прежние миры», которые сценарий мог завести.
func _kept(n: int) -> String:
	return Save.title_slot(Save.KEPT_TITLE if n <= 1 else "%s %d" % [Save.KEPT_TITLE, n])


func _wipe() -> void:
	var slots: Array = [SLOT, NET_SLOT, Save.DEFAULT_SLOT, Save.title_slot(NAMED), Save.title_slot(FRESH)]
	for n in range(1, 7):
		slots.append(_kept(n))
	for s in slots:
		Save.delete_world(String(s))


func _bytes(s: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(Save.path_for(s)) if Save.exists(s) else PackedByteArray()


func _park(s: String, b: String) -> PackedByteArray:
	return _bytes("%s@%s" % [s, b])


func _hist(s: String) -> Array:
	var out: Array = Array(SaveHistory.keys(s))
	out.sort()
	return out


## Записать слот «на смену day»: файлы разных смен различаются.
func _save_day(s: String, day: int) -> PackedByteArray:
	Game.day_number = day
	Save.save_game(s)
	return _bytes(s)


# ------------------------------------------------------------------ рассвет

func _dawn() -> void:
	Game.scenario_mode = false   # в сценариях рассвет молчит: включаем на одну проверку
	UI._dawn_saved_day = -1
	Game.day_number = 7
	UI._on_dawn_save(7)
	var e: Dictionary = SaveHistory.read(SLOT, "d7")
	ok("рассвет пишет слот и кладёт запись «рассвет смены 7»", Save.exists(SLOT) and _hist(SLOT) == ["d7"]
			and bool(e["ok"]) and String(e["kind"]) == SaveHistory.DAWN and int(e["day"]) == 7, str(_hist(SLOT)))
	ok("в записи — тот самый файл, что лёг в слот", e["main"] == _bytes(SLOT) and int(e["time"]) > 0,
			"%d Б" % (e["main"] as PackedByteArray).size())
	UI._on_dawn_save(7)
	ok("повтор в ту же смену записи не добавляет", SaveHistory.count(SLOT) == 1)
	var stray: Array = []
	for s in Save.slots():
		if String(s).contains(".") or String(s).begins_with(SaveHistory.PREFIX):
			stray.append(s)
	ok("в списке сохранений записей истории нет", Array(Save.slots()).count(SLOT) == 1 and stray.is_empty(),
			str(stray))
	Game.scenario_mode = _scn0


# ------------------------------------------------------------------ прореживание

func _thin() -> void:
	var asc: Array = range(1, 24)
	var desc: Array = asc.duplicate()
	desc.reverse()
	ok("три последних рассвета и три из тех, чья смена делится на пять",
			SaveHistory.thinned(desc) == [23, 22, 21, 20, 15, 10] and SaveHistory.thinned([3, 2, 1]) == [3, 2, 1]
			and SaveHistory.thinned([12, 11, 10, 9, 8, 7, 6, 5, 4]) == [12, 11, 10, 5], str(SaveHistory.thinned(desc)))
	# После возврата на смену 5 прошли рассветы 6–8: они моложе прежних 18–20 и остаются.
	ok("после возврата назад убираются прежние рассветы, а не новые",
			SaveHistory.thinned([8, 7, 6, 20, 19, 18, 15, 10, 5, 4]) == [8, 7, 6, 20, 15, 10])
	for day in range(8, 24):
		_save_day(SLOT, day)
		SaveHistory.keep_dawn(SLOT, day)
	ok("шестнадцать рассветов подряд — в истории шесть записей", _hist(SLOT) == ["d10", "d15", "d20", "d21", "d22", "d23"],
			str(_hist(SLOT)))
	var rows: Array = SaveHistory.list(SLOT)
	var first: Dictionary = rows[0] if not rows.is_empty() else {}
	var all_ok: bool = true
	for r in rows:
		all_ok = all_ok and bool(r["ok"]) and bool(r["copy"]) and String(r["slot"]) == SLOT
	ok("список записей для меню: новые сверху, каждая читается", rows.size() == 6 and all_ok
			and String(first.get("key", "")) == "d23" and int(first.get("day", 0)) == 23
			and int(first.get("seed", -1)) == World.world_seed, str(first))


# ------------------------------------------------------------------ возврат

func _restore() -> void:
	var snow: String = "%s@%s" % [SLOT, Biomes.SNOW]
	var city: String = "%s@%s" % [SLOT, Biomes.CITY]
	# Состояние А: смена 30, в рюкзаке пять хлама, котолёт летал в «Снег».
	player.inv.add(IDs.I.SCRAP, 5)
	var scrap_a: int = player.inv.count_of(IDs.I.SCRAP)
	Game.day_number = 30
	Save.save_park(snow)
	var snow_a: PackedByteArray = _bytes(snow)
	var a: PackedByteArray = _save_day(SLOT, 30)
	SaveHistory.keep_dawn(SLOT, 30)
	var e: Dictionary = SaveHistory.read(SLOT, "d30")
	ok("запись — мир целиком: основной файл и мир биома", bool(e["ok"]) and e["main"] == a
			and (e["parks"] as Dictionary).keys() == [Biomes.SNOW] and e["parks"][Biomes.SNOW] == snow_a,
			str((e["parks"] as Dictionary).keys()))
	# Состояние Б: смена 31, хлама больше, «Снег» другой, появился «Город».
	player.inv.add(IDs.I.SCRAP, 9)
	Game.day_number = 31
	Save.save_park(snow)
	Save.save_park(city)
	var snow_b: PackedByteArray = _bytes(snow)
	var city_b: PackedByteArray = _bytes(city)
	var b: PackedByteArray = _save_day(SLOT, 31)
	var before: int = SaveHistory.count(SLOT)
	ok("состояния А и Б различаются (проверка не пустая)", a != b and snow_a != snow_b and not city_b.is_empty())
	var res: Dictionary = SaveHistory.restore(SLOT, "d30")
	ok("возврат к рассвету 30: основной файл и «Снег» — байт в байт, «Города» нет", bool(res["ok"])
			and _bytes(SLOT) == a and _bytes(snow) == snow_a and Array(Save.park_biomes(SLOT)) == [Biomes.SNOW],
			"%s %s" % [str(res), str(Save.park_biomes(SLOT))])
	var u: Dictionary = SaveHistory.read(SLOT, "u31")
	ok("что лежало в слоте — запись «до возврата» со своими мирами биомов", bool(u["ok"])
			and SaveHistory.count(SLOT) == before + 1 and u["main"] == b
			and (u["parks"] as Dictionary).get(Biomes.SNOW) == snow_b
			and (u["parks"] as Dictionary).get(Biomes.CITY) == city_b, str(_hist(SLOT)))
	ok("мир после возврата загружается: смена 30 и рюкзак того утра", Save.load_game(SLOT)
			and Game.day_number == 30 and player.inv.count_of(IDs.I.SCRAP) == scrap_a,
			"смена %d, хлама %d" % [Game.day_number, player.inv.count_of(IDs.I.SCRAP)])
	res = SaveHistory.restore(SLOT, "u31")
	ok("возврат отменяется: всё как было до него, новых записей нет", bool(res["ok"]) and _bytes(SLOT) == b
			and _bytes(snow) == snow_b and _bytes(city) == city_b and SaveHistory.count(SLOT) == before + 1,
			str(_hist(SLOT)))
	# Битая запись: слот остаётся как был, причина названа.
	var f: FileAccess = FileAccess.open(SaveHistory.path_for(SLOT, "d22"), FileAccess.WRITE)
	f.store_string("это не запись")
	f.close()
	res = SaveHistory.restore(SLOT, "d22")
	var none: Dictionary = SaveHistory.restore(SLOT, "d99")
	ok("битая запись и запись, которой нет, — отказ со словами, слот цел", not bool(res["ok"])
			and String(res["error"]) != "" and not bool(none["ok"]) and String(none["error"]) != ""
			and _bytes(SLOT) == b, "%s | %s" % [res["error"], none["error"]])
	var broken: Dictionary = {}
	for r in SaveHistory.list(SLOT):
		if String(r["key"]) == "d22":
			broken = r
	ok("в списке битая запись помечена", not broken.is_empty() and not bool(broken["ok"]) and String(broken["error"]) != "")
	SaveHistory.remove(SLOT, "d22")
	ok("запись удаляется по одной", not _hist(SLOT).has("d22") and _hist(SLOT).has("d30"))


# ------------------------------------------------------------------ вход в игру

func _entry() -> void:
	# В слоте лежит Б — оно же в записи «до возврата»: вторая такая не нужна.
	ok("вход с состоянием, которое в истории уже есть, записи не кладёт", not SaveHistory.keep_entry(SLOT, 31)
			and not _hist(SLOT).has("e31"))
	var c: PackedByteArray = _save_day(SLOT, 32)
	ok("вход с новым состоянием — запись «вход, смена 32»", SaveHistory.keep_entry(SLOT, 32)
			and SaveHistory.read(SLOT, "e32")["main"] == c)
	_save_day(SLOT, 33)
	ok("запись «вход» одна на мир: новая сменяет прежнюю", SaveHistory.keep_entry(SLOT, 33)
			and _hist(SLOT).has("e33") and not _hist(SLOT).has("e32"), str(_hist(SLOT)))
	var entry_time: int = int(SaveHistory.read(SLOT, "e33")["time"])
	ok("вошли ещё раз с тем же состоянием (вернулись к записи «вход») — она остаётся как была",
			not SaveHistory.keep_entry(SLOT, 33) and _hist(SLOT).has("e33")
			and int(SaveHistory.read(SLOT, "e33")["time"]) == entry_time, str(_hist(SLOT)))
	_save_day(SLOT, 34)
	SaveHistory.keep_dawn(SLOT, 34)
	ok("вошли сразу после рассвета — прежний «вход» убран, новый не нужен", not SaveHistory.keep_entry(SLOT, 34)
			and not _hist(SLOT).has("e33") and not _hist(SLOT).has("e34"), str(_hist(SLOT)))


# ------------------------------------------------------------------ новая игра и прежняя

func _new_game() -> void:
	var main: String = Save.DEFAULT_SLOT
	var snow: String = "%s@%s" % [main, Biomes.SNOW]
	# Прежняя игра в основном слоте: смена 40, «Снег», рассвет в истории, звёздочка.
	Save.slot = main
	Save.enter_slot(main)
	Game.day_number = 40
	Save.save_park(snow)
	var old: PackedByteArray = _save_day(main, 40)
	var old_snow: PackedByteArray = _bytes(snow)
	var old_time: int = FileAccess.get_modified_time(Save.path_for(main))
	SaveHistory.keep_dawn(main, 40)
	Save.set_fav(main, true)
	ok("своя игра в слоте: записи ничего не уводят", not Save.exists(_kept(1)) and Save.kept_title == "")
	# Новая игра: первая запись — F5.
	Save.enter_slot("")
	Game.day_number = 1
	UI.hud.clear_notes()
	ok("новая игра сохранилась", UI.quick_save() and Save.peek(_bytes(main))["day"] == 1)
	var kept: String = _kept(1)
	ok("прежний мир не стёрт: он в слоте «%s», байт в байт и со своим временем" % kept, _bytes(kept) == old
			and FileAccess.get_modified_time(Save.path_for(kept)) == old_time, Save.path_for(kept))
	ok("с ним переехали мир биома, история и звёздочка", _park(kept, Biomes.SNOW) == old_snow
			and Save.park_biomes(main).is_empty() and _hist(kept) == ["d40"] and _hist(main).is_empty()
			and Save.is_fav(kept) and not Save.is_fav(main),
			"биомы %s, история %s, звёздочки %s" % [str(Save.park_biomes(kept)), str(_hist(kept)), str(Save.favs())])
	var info: Dictionary = Save.slot_info(kept)
	ok("в списке он зовётся «%s»" % Save.KEPT_TITLE, String(info["title"]) == Save.KEPT_TITLE
			and MainMenu.save_row_text(info).begins_with("«%s» · " % Save.KEPT_TITLE) and int(info["day"]) == 40,
			MainMenu.save_row_text(info).replace("\n", " | "))
	ok("игроку сказано, где прежний мир", note_has(UI.KEPT_NOTE % Save.KEPT_TITLE) and Save.kept_title == "")
	var count: int = Save.slots().size()
	ok("вторая запись той же игры никого не уводит", UI.quick_save() and Save.slots().size() == count)
	# Ещё одна новая игра: прежняя (смена 1) — «Прежний мир 2».
	Save.enter_slot("")
	_save_day(main, 2)
	ok("следующая новая игра — «%s 2»" % Save.KEPT_TITLE, Save.exists(_kept(2))
			and Save.peek(_bytes(_kept(2)))["day"] == 1 and Save.peek(_bytes(main))["day"] == 2
			and _bytes(kept) == old)
	# Новая игра, а потом F9: игра — та, что в слоте, и пишется в него же.
	Save.enter_slot("")
	ok("загрузили слот — дальше игра пишется в него и никого не уводит", Save.load_game(main)
			and Save.save_game() and not Save.exists(_kept(3)))
	# Сетевое сохранение открыли в одиночной: игра пишет в основной слот, а там — другая.
	Save.enter_slot(NET_SLOT)
	_save_day(main, 3)
	ok("сетевое сохранение, открытое в одиночной, основной слот не стирает", Save.slot == main
			and Save.exists(_kept(3)) and Save.peek(_bytes(_kept(3)))["day"] == 2)
	# Отложенный мир: загрузка — название по слоту; первая же запись кладёт его в файл.
	Save.enter_slot(kept)
	ok("отложенный мир загружается под своим названием и пишется в себя", Save.load_game(kept)
			and Save.slot == kept and Save.title == Save.KEPT_TITLE and Game.day_number == 40
			and Save.save_game() and String(Save.peek(_bytes(kept))["title"]) == Save.KEPT_TITLE
			and not Save.exists(_kept(4)), "слот %s, название «%s»" % [Save.slot, Save.title])
	Save.kept_title = ""


# ------------------------------------------------------------------ «Сохранить как…»

func _named() -> void:
	var main: String = Save.DEFAULT_SLOT
	var fresh: String = Save.title_slot(FRESH)
	var named: String = Save.title_slot(NAMED)
	# Новая игра сразу зовёт себя: чужой основной слот, его мир биома и история — не её.
	Save.slot = main
	Save.title = ""
	Save.save_park("%s@%s" % [main, Biomes.SNOW])
	SaveHistory.keep_dawn(main, 3)
	var theirs: PackedByteArray = _bytes(main)
	Save.enter_slot("")
	Game.day_number = 1
	ok("«Сохранить как…» из новой игры: свой слот, чужой основной цел", Save.save_as(FRESH) and Save.slot == fresh
			and _bytes(main) == theirs and Save.exists(fresh))
	ok("чужих миров биомов и чужой истории новая игра не берёт", Save.park_biomes(fresh).is_empty()
			and _hist(fresh).is_empty() and _hist(main) == ["d3"],
			"биомы %s, история %s" % [str(Save.park_biomes(fresh)), str(_hist(fresh))])
	ok("после «Сохранить как…» основной слот больше не трогается", Save.save_game() and _bytes(main) == theirs
			and not Save.exists(_kept(4)))
	# Своя игра с историей: названный мир уносит миры биомов и прошлое.
	Save.slot = SLOT
	Save.title = ""
	Save.enter_slot(SLOT)
	var mine: Array = _hist(SLOT)
	ok("«Сохранить как…» из своей игры уносит миры биомов и историю", Save.save_as(NAMED) and Save.slot == named
			and not mine.is_empty() and _hist(named) == mine and _hist(SLOT) == mine
			and Array(Save.park_biomes(named)) == Array(Save.park_biomes(SLOT))
			and not Save.park_biomes(named).is_empty(), "история %s, биомы %s" % [str(_hist(named)), str(Save.park_biomes(named))])
	ok("в одиночной игре слот игры — свой", Save.run_slot() == Save.slot)


# ------------------------------------------------------------------ удаление и звёздочка

func _delete_and_fav() -> void:
	var named: String = Save.title_slot(NAMED)
	var kept: String = _kept(1)
	# Звёздочка: «Прежний мир» записан раньше всех, но стоит первым.
	Save.set_fav(named, false)
	var list: Array = Save.list_saves()
	var first: Dictionary = list[0] if not list.is_empty() else {}
	ok("избранный мир — первый в списке", Save.is_fav(kept) and String(first.get("slot", "")) == kept
			and bool(first.get("fav", false)), String(first.get("slot", "")))
	ok("отметки лежат в файле и читаются заново", FileAccess.file_exists(Save.marks_path())
			and Array(Save.favs()) == [kept], str(Save.favs()))
	Save.set_fav(kept, false)
	var any_fav: bool = false
	for r in Save.list_saves():
		any_fav = any_fav or bool(r["fav"])
	ok("звёздочка снимается", not Save.is_fav(kept) and not any_fav)
	# Удаление: мир «Замок истории» с мирами биомов, историей и звёздочкой.
	Save.set_fav(named, true)
	ok("перед удалением у мира есть файл, миры биомов, история и звёздочка", Save.exists(named)
			and not Save.park_biomes(named).is_empty() and SaveHistory.count(named) > 0 and Save.is_fav(named))
	Save.delete_world(named)
	ok("удалённый мир не оставляет ни файла, ни миров биомов, ни истории, ни звёздочки", not Save.exists(named)
			and Save.park_biomes(named).is_empty() and SaveHistory.count(named) == 0 and not Save.is_fav(named)
			and not Save.slots().has(named), str(Save.park_biomes(named)))
	ok("соседний мир удаление не задело", Save.exists(SLOT) and SaveHistory.count(SLOT) > 0)
