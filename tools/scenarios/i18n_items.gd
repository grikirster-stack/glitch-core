extends ScenarioBase
## Язык игры, этап Л2а (docs/adr/0013-localization.md): названия предметов и блоков по-английски.
##  * названия в таблицах DB — русские ключи: item_name() и tile_name() отдают их как есть
##    на любом языке, переводит тот, кто название показывает (Tr.s(DB.item_name(id)));
##  * у каждого предмета и блока — и у имён блоков по краям — английское название есть,
##    кириллицы в нём нет; у разных вещей названия разные;
##  * названия пишутся как по-русски: с заглавной — только первое слово; имена из словаря
##    (i18n/glossary.md) — как в словаре;
##  * английское название встаёт в клетку выбора образца (окно пульта) в две строки везде,
##    где встаёт русское;
##  * строка «Брошено: … ×64» с любым названием входит в строку рюкзака на телефоне стоя;
##  * окно пульта: образец — «TAKES: coal», в выборе образца русских названий нет;
##  * фразы, которые называют вещь внутри переведённой строки, называют её по-английски;
##  * в конце язык снова русский.

const EN: String = "en"
## Имена из словаря: в них с заглавной не только первое слово.
const PROPER: Array = ["Rainbow Core"]
## Строка рюкзака на телефоне стоя (InvOps.drop_text): окно 520 px без полей.
const FEEDBACK_W: float = 488.0
const COAL: int = IDs.I.COAL

var _font: Font = null
var _small: int = 14


func run() -> void:
	player.invuln = 1.0e9
	_font = ThemeDB.fallback_font
	_small = int(UI.FONT["small"])
	var names: Array = _names()
	ok("по-русски названия — как в таблицах: ключ и то, что видит игрок, совпадают", DB.item_name(COAL) == "Уголь"
			and Tr.s(DB.item_name(COAL)) == "Уголь" and DB.tile_name(IDs.T.STONE) == "Камень" and names.size() > 170
			and Tr.language() == Tr.SOURCE, "названий %d" % names.size())
	var ru_lines: Dictionary = _picker_lines()
	var ru_drop: Array = _drop_widest()
	ok("по-русски «Брошено: … ×64» с любым названием входит в строку рюкзака на телефоне стоя", float(ru_drop[0]) <= FEEDBACK_W,
			"%.0f из %.0f px: «%s»" % [float(ru_drop[0]), FEEDBACK_W, ru_drop[1]])
	Tr.set_language(EN, false)
	_catalog(names)
	_style(names)
	_fit(ru_lines)
	_phrases()
	await _console()
	Tr.set_language(Tr.SOURCE, false)
	ok("в конце язык снова исходный: название вещи — русское", Tr.language() == Tr.SOURCE and Tr.s(DB.item_name(COAL)) == "Уголь"
			and InvOps.drop_text(COAL, 2).begins_with("Брошено: Уголь ×2."), InvOps.drop_text(COAL, 2))
	clear_input()
	finish()


## Все названия таблиц DB: [русское название, чьё оно]. «Свой блок N» — имя-заглушка мира
## сервера: игрок его не видит, в перевод оно не идёт.
func _names() -> Array:
	var out: Array = []
	for id in DB.item_defs:
		var item: int = int(id)
		if item == IDs.I.NONE or (item >= IDs.I.CUSTOM_0 and item < IDs.I.CUSTOM_0 + DB.CUSTOM_SLOTS):
			continue
		out.append([DB.item_name(item), "предмет %s" % IDs.I.keys()[item]])
	var biome0: String = World.biome
	for id in DB.tile_defs:
		var tile: int = int(id)
		if tile >= IDs.T.CUSTOM_0 and tile < IDs.T.CUSTOM_0 + DB.CUSTOM_SLOTS:
			continue
		out.append([String(DB.tile_def(tile).get("name", "")), "блок %s" % IDs.T.keys()[tile]])
	for id in DB.BIOME_TILE_NAMES:
		for biome in DB.BIOME_TILE_NAMES[id]:
			World.biome = String(biome)
			out.append([DB.tile_name(int(id)), "блок %s в краю %s" % [IDs.T.keys()[int(id)], biome]])
	World.biome = biome0
	return out


## Предметы, которые игрок может держать в лапах: не снятые и не «свои блоки».
func _live_items() -> Array:
	var out: Array = []
	for id in DB.item_defs:
		var item: int = int(id)
		if item == IDs.I.NONE or DB.item_legacy(item) or (item >= IDs.I.CUSTOM_0 and item < IDs.I.CUSTOM_0 + DB.CUSTOM_SLOTS):
			continue
		out.append(item)
	return out


# ------------------------------------------------------------------ КАТАЛОГ

func _catalog(names: Array) -> void:
	var left: PackedStringArray = PackedStringArray()
	var same: PackedStringArray = PackedStringArray()
	var owner: Dictionary = {}
	for row in names:
		var source: String = String(row[0])
		var shown: String = Tr.s(source)
		if shown == "" or shown == source or has_cyrillic(shown):
			left.append("%s — «%s»" % [row[1], shown])
			continue
		var key: String = shown.to_lower()
		if owner.has(key) and String(owner[key]) != source:
			same.append("«%s» — и «%s», и «%s»" % [shown, owner[key], source])
		owner[key] = source
	ok("по-английски: у каждого предмета и блока (%d названий) название есть, кириллицы в нём нет" % names.size(), left.is_empty(),
			"%d: %s" % [left.size(), " | ".join(left.slice(0, 8))])
	ok("у разных вещей английские названия разные", same.is_empty() and owner.size() > 150,
			"разных названий %d; %s" % [owner.size(), " | ".join(same.slice(0, 6))])
	ok("ключ остаётся русским: item_name() и tile_name() от языка не зависят", DB.item_name(COAL) == "Уголь"
			and Tr.s(DB.item_name(COAL)) == "Coal" and DB.tile_name(IDs.T.STONE) == "Камень" and Tr.s(DB.tile_name(IDs.T.STONE)) == "Stone"
			and Tr.s(DB.item_name(IDs.I.RAINBOW_CORE)) == "Rainbow Core" and Tr.s(DB.item_name(IDs.I.CLOCKWORK)) == "Console",
			"%s | %s" % [Tr.s(DB.item_name(COAL)), Tr.s(DB.item_name(IDs.I.CLOCKWORK))])


## Как пишутся названия: с заглавной — первое слово и только оно (кроме имён из словаря).
func _style(names: Array) -> void:
	var off: PackedStringArray = PackedStringArray()
	for row in names:
		var shown: String = Tr.s(String(row[0]))
		var words: PackedStringArray = shown.split(" ", false)
		if words.is_empty() or PROPER.has(shown):
			continue
		var first: String = words[0].substr(0, 1)
		var wrong: bool = first != first.to_upper() or first == first.to_lower()
		for i in range(1, words.size()):
			wrong = wrong or words[i] != words[i].to_lower()
		if wrong and not off.has(shown):
			off.append(shown)
	ok("названия пишутся как по-русски: с заглавной — только первое слово; имена из словаря — как в словаре", off.is_empty(),
			"%d: %s" % [off.size(), " | ".join(off.slice(0, 10))])


# ------------------------------------------------------------------ ВЛЕЗАЕТ ЛИ

## Во сколько строк название встаёт в клетку выбора образца: {предмет: [строк на ПК, лёжа, стоя]}.
func _picker_lines() -> Dictionary:
	var out: Dictionary = {}
	var widths: Array = []
	for lay in [[ClockworkPanel.MIN_DESK, false], [ClockworkPanel.MIN_WIDE, false], [ClockworkPanel.MIN_TALL, true]]:
		var cell: Rect2 = ClockworkPanel.pick_layout(Rect2(Vector2.ZERO, lay[0]), bool(lay[1]), [{"name": "pick:any"}])["pick:any"]
		widths.append(cell.size.x - 6.0)
	for item in _live_items():
		if not ClockworkConsole.can_want(item):
			continue
		var label: String = Tr.s(DB.item_name(item)).to_lower()
		var lines: Array = []
		for width in widths:
			lines.append(text_lines(_font, label, float(width), _small))
		out[item] = lines
	return out


## Самая широкая строка «за дверь: … ×64»: [ширина, строка].
func _drop_widest() -> Array:
	var widest: Array = [0.0, ""]
	for item in _live_items():
		for door in [false, true]:
			var said: String = InvOps.drop_text(item, 64, bool(door))
			var width: float = _font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, _small).x
			if width > float(widest[0]):
				widest = [width, said]
	return widest


func _fit(ru_lines: Dictionary) -> void:
	var en_lines: Dictionary = _picker_lines()
	var tall: PackedStringArray = PackedStringArray()
	for item in en_lines:
		for k in (en_lines[item] as Array).size():
			if int(en_lines[item][k]) > 2 and int(ru_lines[item][k]) <= 2:
				tall.append("«%s» — строк %d, по-русски «%s» — %d" % [Tr.s(DB.item_name(int(item))), int(en_lines[item][k]),
						DB.item_name(int(item)), int(ru_lines[item][k])])
	ok("английское название встаёт в клетку выбора образца в две строки везде, где встаёт русское (%d вещей, три раскладки)" % en_lines.size(),
			tall.is_empty() and en_lines.size() > 100, "%d: %s" % [tall.size(), " | ".join(tall.slice(0, 5))])
	var drop: Array = _drop_widest()
	ok("по-английски «Dropped: … ×64» и «Out the door: … ×64» с любым названием входят в строку рюкзака на телефоне стоя",
			float(drop[0]) <= FEEDBACK_W and not has_cyrillic(String(drop[1])), "%.0f из %.0f px: «%s»" % [float(drop[0]), FEEDBACK_W, drop[1]])


# ------------------------------------------------------------------ ФРАЗЫ

func _phrases() -> void:
	var ripe: String = Away._listed({IDs.I.APPLE: 20, IDs.I.CHERRY: 7})
	var ore: String = Away.ore_line({IDs.T.COPPER_ORE: 3, IDs.T.COAL_ORE: 5})
	var dropped: String = InvOps.drop_text(IDs.I.STONE, 2)
	var skipped: String = Tr.shown(NetLapse.skipped_text(0, "Chest", "Cart"))
	ok("вещь внутри переведённой фразы названа по-английски: что созрело, что подросло в шахтах, что брошено, чья постройка",
			ripe == "apple × 20, cherry × 7" and ore.contains("coal + 5") and ore.contains("copper ore + 3") and not has_cyrillic(ore)
			and dropped.begins_with("Dropped: Stone ×2.") and skipped.begins_with("Chest ") and skipped.contains("(cart)")
			and not has_cyrillic(skipped), "%s | %s | %s | %s" % [ripe, ore, dropped, skipped])


# ------------------------------------------------------------------ ОКНО ПУЛЬТА

func _console() -> void:
	var o: Vector2i = Vector2i(World.W / 2 - 70, 6)
	clear_box(o - Vector2i(4, 4), 30, 12)
	for x in range(o.x - 2, o.x + 10):
		World.set_tile(x, o.y + 1, IDs.T.STONE)
	var m: ClockworkConsole = put_machine("Clockwork", o, 0) as ClockworkConsole
	if m == null:
		return
	stand_at_cell(m.cell)
	await wait(0.2)
	var had: int = player.inv.count_of(COAL)
	player.inv.add(COAL, 1)
	UI.open_clockwork(m)
	var w: ClockworkPanel = UI.clockwork
	w.press("want")
	var left: PackedStringArray = PackedStringArray()
	for e in w.choices():
		if int(e["id"]) != IDs.I.NONE and has_cyrillic(w.tr(DB.item_name(int(e["id"])))):
			left.append(DB.item_name(int(e["id"])))
	w.press("pick:%d" % slot_of(COAL))
	ok("окно пульта: образец — «TAKES: coal», в выборе образца русских названий нет", m.want_id == COAL
			and w.want_label() == "TAKES: coal" and w.note == "The kitty takes only: coal." and left.is_empty()
			and w.status_line().ends_with(" Takes only: coal."), "%s | %s | %s" % [w.want_label(), w.note, " | ".join(left)])
	w.press("pick:any")
	w.press("close")
	player.inv.remove_id(COAL, maxi(0, player.inv.count_of(COAL) - had))
