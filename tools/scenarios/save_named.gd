extends ScenarioBase
## Названные сохранения и обмен мирами (Save: «Названия и обмен»).
##  * название: чистка, длина, ошибки; слот «s_<название>»;
##  * пауза: «Сохранить как…» рядом с «Сохранить», страница с полем; мир пишется в свой слот
##    вместе с мирами биомов, дальше F5 пишет туда же; в списке «Загрузить» — по названию;
##  * файл мира для друга: один файл с мирами биомов, имя «Название.mursave»;
##  * «Принять файл»: новый слот, занятое название — «Название 2»; голый .sav — тоже;
##    мусор, обрезанный файл и файл из будущей версии — отказ со словами, свои слоты целы;
##  * новая игра после названной снова пишет в основной слот;
##  * загрузка принятого мира — тот же мир и его название.

const SLOT: String = "named_scn"
const TITLE: String = "Мой замок"


func run() -> void:
	player.invuln = 1.0e9
	var slot0: String = Save.slot
	var title0: String = Save.title
	Save.slot = SLOT
	Save.title = ""
	_wipe()
	_titles()
	await _save_as()
	_exchange()
	_enter_and_load()
	_wipe()
	Save.slot = slot0
	Save.title = title0
	player.invuln = 0.0
	finish()


func _named() -> String:
	return Save.title_slot(TITLE)


## Убрать всё, что сценарий мог оставить: слоты и миры биомов.
func _wipe() -> void:
	var slots: Array = [SLOT, _named(), Save.title_slot(TITLE + " 2"), Save.title_slot(TITLE + " 3"),
			Save.title_slot("от Пети"), Save.title_slot(Save.IMPORT_TITLE)]
	for s in slots:
		for b in Save.park_biomes(String(s)):
			Save.remove("%s@%s" % [s, b])
		Save.remove(String(s))


func _titles() -> void:
	ok("название: края и переводы строк — прочь, не длиннее %d" % Save.TITLE_MAX,
			Save.clean_title("  Мой\n замок  ") == TITLE
			and Save.clean_title("Очень длинное название моего самого большого мира").length() == Save.TITLE_MAX)
	ok("пустое и из одних значков — не название", Save.title_error("") != "" and Save.title_error("   ") != ""
			and Save.title_error("!!!") != "" and Save.title_error(TITLE) == "")
	ok("слот названного сохранения", _named() == "s_Мой_замок" and _named().begins_with(Save.NAMED_PREFIX), _named())


func _save_as() -> void:
	var pm: PauseMenu = UI.pause
	# Мир биома, куда «летал котолёт»: его файл должен уйти вместе с названным сохранением.
	ok("мир биома в слоте игры", Save.save_park("%s@%s" % [SLOT, Biomes.SNOW])
			and Save.park_biomes(SLOT) == PackedStringArray([Biomes.SNOW]), str(Save.park_biomes(SLOT)))
	pm.open()
	ok("пауза: «Сохранить как…» рядом с «Сохранить»", pm.visible and pm.save_as_button.visible
			and not pm.save_as_button.disabled and pm.save_as_button.get_parent() == pm.save_button.get_parent())
	pm.save_as_button.pressed.emit()
	ok("страница названия: поле пустое, «Сохранить» ждёт название", pm.name_box.visible and not pm._items.visible
			and pm.name_edit.text == "" and pm.name_save_button.disabled, pm.name_hint.text)
	pm.name_edit.text = TITLE
	pm._on_name_changed(TITLE)
	ok("название введено — можно сохранять", not pm.name_save_button.disabled)
	pm.name_save_button.pressed.emit()
	ok("мир записан в свой слот, игра дальше пишется в него", Save.exists(_named()) and Save.slot == _named()
			and Save.title == TITLE and pm._items.visible and pm.status_label.text.contains(TITLE),
			"слот %s · %s" % [Save.slot, pm.status_label.text])
	ok("миры биомов ушли вместе с ним", Save.park_biomes(_named()) == PackedStringArray([Biomes.SNOW]),
			str(Save.park_biomes(_named())))
	pm.save_as_button.pressed.emit()
	ok("поле помнит название этой игры", pm.name_edit.text == TITLE)
	pm.close()
	var info: Dictionary = Save.slot_info(_named())
	ok("в списке «Загрузить» мир подписан названием", String(info["title"]) == TITLE
			and MainMenu.save_row_text(info).begins_with("«%s» · " % TITLE), MainMenu.save_row_text(info).get_slice("\n", 0))
	# F5 после «Сохранить как»: пишется названный слот, основной не трогается.
	var main_before: bool = Save.exists(SLOT)
	player.inv.add(IDs.I.SCRAP, 7)
	var scrap: int = player.inv.count_of(IDs.I.SCRAP)
	ok("F5 пишет названное сохранение", UI.quick_save() and Save.exists(SLOT) == main_before
			and _scrap_in(_named()) == scrap, "хлама в файле %d из %d" % [_scrap_in(_named()), scrap])
	await wait(0.1)


## Сколько хлама у героя в файле слота.
func _scrap_in(s: String) -> int:
	var d: Dictionary = Save.decode(FileAccess.get_file_as_bytes(Save.path_for(s)))
	var n: int = 0
	var p = d.get("player", {})
	if p is Dictionary:
		for e in (p as Dictionary).get("inv", []):
			if e is Array and (e as Array).size() >= 2 and int(e[0]) == IDs.I.SCRAP:
				n += int(e[1])
	return n


func _exchange() -> void:
	var bytes: PackedByteArray = Save.export_bundle(_named())
	ok("файл мира для друга собран: один файл, имя по названию", bytes.size() > Save.BUNDLE_HEADER
			and bytes.slice(0, 4).get_string_from_ascii() == Save.BUNDLE_MAGIC
			and Save.bundle_file_name(_named()) == "Мой_замок.%s" % Save.BUNDLE_EXT,
			"%s, %.0f КБ" % [Save.bundle_file_name(_named()), float(bytes.size()) / 1024.0])
	var mine: PackedByteArray = FileAccess.get_file_as_bytes(Save.path_for(_named()))
	var got: Dictionary = Save.import_bundle(bytes)
	var second: String = Save.title_slot(TITLE + " 2")
	ok("принятый файл — новое сохранение «%s 2», своё цело" % TITLE, bool(got["ok"]) and String(got["slot"]) == second
			and String(got["title"]) == TITLE + " 2" and Save.exists(second)
			and FileAccess.get_file_as_bytes(Save.path_for(_named())) == mine, str(got))
	ok("вместе с ним приняты миры биомов", Save.park_biomes(second) == PackedStringArray([Biomes.SNOW]),
			str(Save.park_biomes(second)))
	ok("название принятого — в самом файле", String(Save.slot_info(second)["title"]) == TITLE + " 2")
	var third: Dictionary = Save.import_bundle(bytes)
	ok("ещё раз тот же файл — «%s 3»" % TITLE, bool(third["ok"]) and String(third["title"]) == TITLE + " 3")
	# Голый файл сохранения без названия: название — по имени файла.
	Save.title = ""
	ok("основной слот без названия", Save.save_game(SLOT) and String(Save.slot_info(SLOT)["title"]) == "")
	Save.title = TITLE
	var raw: Dictionary = Save.import_bundle(FileAccess.get_file_as_bytes(Save.path_for(SLOT)), "от Пети")
	ok("голый файл сохранения тоже принимается, название — по имени файла", bool(raw["ok"])
			and String(raw["slot"]) == Save.title_slot("от Пети") and String(raw["title"]) == "от Пети", str(raw))
	# Отказы: свои слоты не тронуты, причина названа.
	var count0: int = Save.slots().size()
	var junk: Dictionary = Save.import_bundle("привет, это не мир".to_utf8_buffer())
	var cut: Dictionary = Save.import_bundle(bytes.slice(0, bytes.size() / 2))
	var future: PackedByteArray = bytes.duplicate()
	future.encode_u32(4, Save.BUNDLE_VERSION + 1)
	var newer: Dictionary = Save.import_bundle(future)
	ok("мусор, обрезанный файл и файл из новой версии — отказ со словами", not bool(junk["ok"])
			and not bool(cut["ok"]) and not bool(newer["ok"]) and String(junk["error"]) != ""
			and String(cut["error"]) != "" and String(newer["error"]).contains("обнови")
			and Save.slots().size() == count0, "%s | %s | %s" % [junk["error"], cut["error"], newer["error"]])


func _enter_and_load() -> void:
	var second: String = Save.title_slot(TITLE + " 2")
	# Новая игра после названной: снова основной слот; свой слот сценария — как был.
	Save.enter_slot("")
	ok("новая игра после названной пишет в основной слот", Save.slot == Save.DEFAULT_SLOT and Save.title == "")
	Save.slot = SLOT
	Save.enter_slot("")
	ok("слот без названия вход в игру не меняет", Save.slot == SLOT)
	Save.enter_slot(second)
	ok("загрузка названного — дальше игра пишется в него", Save.slot == second)
	var tiles0: PackedByteArray = World.tiles.duplicate()
	World.set_tile(World.beacon_cell.x + 30, 4, IDs.T.STONE)
	ok("принятый мир загружается: тот же мир и его название", Save.load_game(second)
			and Save.title == TITLE + " 2" and World.tiles == tiles0, Save.last_error)
	Save.slot = SLOT
