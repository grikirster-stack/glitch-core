extends ScenarioBase
## Радужный цветок (docs/light-flower.md, ADR-018 § 4.8, этап Ц2б): росток, что вырос под тремя
## разными лучами — каждого не меньше четверти роста, — раскрывается радужным.
##  * по трети под красным, зелёным и синим — радужный цветок; E — три радужных лепестка, цветок
##    снова бутон;
##  * два цвета — обычный цветок того цвета, под которым вырос больше; три цвета, но третьего
##    меньше четверти роста — тоже обычный;
##  * E по ростку говорит, сколько цветов в бутоне: «уже два — третий сделает радужным», «три —
##    раскроется радужным»;
##  * одна горелка и очередь топлива — уголь, медная руда, кристаллы: росток раскрывается
##    радужным без хозяина (луч меняет цвет сам, когда догорает топливо);
##  * радужный лепесток в фонарике-цветке; восьмой цветок гербария;
##  * пакет сети и файл: радужный остаётся радужным, «хозяин видел» доходит;
##  * радужный лепесток не товар, не топливо и не еда.

## Ряд стенда в небе: над ним пусто, под ним — полка травы.
const ROW: int = 30

var _x0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.30
	_x0 = World.W / 2 + 40
	clear_cells(Vector2i(_x0 - 4, ROW - 6), Vector2i(_x0 + 12, ROW + 3))
	for x in range(_x0 - 4, _x0 + 13):
		World.set_tile(x, ROW + 1, IDs.T.GRASS)
		World.set_tile(x, ROW + 2, IDs.T.DIRT)
	stand_at_cell(Vector2i(_x0 - 2, ROW))
	await wait(0.2)
	_three_colors()
	_not_enough()
	_fuel_queue()
	_lamp_and_packets()
	_data()
	for c in World.machines.keys():
		var cell: Vector2i = c
		if cell.x >= _x0 - 4 and cell.x <= _x0 + 12 and cell.y >= ROW - 6 and cell.y <= ROW + 3:
			remove_machine(cell)
	clear_cells(Vector2i(_x0 - 4, ROW - 6), Vector2i(_x0 + 12, ROW + 3))
	World.beams.note_machines()
	World.beams.rebuild()
	Away.now_override = -1
	player.inv.remove_id(IDs.I.PETAL_RAINBOW, player.inv.count_of(IDs.I.PETAL_RAINBOW))
	player.invuln = 0.0
	finish()


func _bud(dx: int) -> LightBud:
	var bud: LightBud = put_machine("LightBud", Vector2i(_x0 + dx, ROW), 0) as LightBud
	if bud != null:
		bud.stamp(player)
	return bud


## Росток прожил долю part своего роста под лучом цвета mask.
func _grow(bud: LightBud, mask: int, part: float) -> bool:
	bud.beam_receive(mask)
	return bud.shine(LightBud.seconds_for(mask) * part)


# ------------------------------------------------------------------ ТРИ ЦВЕТА

func _three_colors() -> void:
	Game.light_blooms = 1
	var bud: LightBud = _bud(0)
	_grow(bud, Beams.R, 0.3)
	ok("один цвет в бутоне: о радужном ни слова", bud.colors_grown() == 1 and not bud.rainbow_ready()
			and bud.status_line().contains("Раскроется — позовёт"), bud.status_line())
	_grow(bud, Beams.G, 0.3)
	ok("два цвета: E по ростку говорит, что третий сделает цветок радужным", bud.colors_grown() == 2
			and bud.status_line().contains("В бутоне уже два цвета — третий сделает цветок радужным"), bud.status_line())
	_grow(bud, Beams.B, 0.3)
	ok("три цвета, каждого — не меньше четверти: росток раскроется радужным", bud.rainbow_ready() and bud.bloom == 0
			and bud.status_line().contains("В бутоне три цвета — раскроется радужным!"), bud.status_line())
	var opened: bool = _grow(bud, Beams.B, 0.11)
	ok("раскрылся радужный цветок", opened and bud.bloom == LightBud.RAINBOW and bud.stage() == LightBud.STAGE_OPEN
			and bud.logic_hint() == "[E] — сорвать лепестки: радужный", "цветок %d, «%s»" % [bud.bloom, bud.logic_hint()])
	ok("на доске хозяйства он зовёт: «раскрылся (радужный)»", String(bud.board_row()["text"]).contains("радужный")
			and String(bud.board_row()["why"]) == LightBud.WHY_OPEN, String(bud.board_row()["text"]))
	UI.hud.clear_notes()
	bud.interact(player)
	ok("E — три радужных лепестка, цветок снова бутон", player.inv.count_of(IDs.I.PETAL_RAINBOW) == Balance.LIGHT_BUD_PETALS
			and bud.bloom == 0 and bud.grow == 0.0 and bud.colors_grown() == 0 and note_has("Сорвано: радужный лепесток × 3"),
			"лепестков %d" % player.inv.count_of(IDs.I.PETAL_RAINBOW))
	remove_machine(bud.cell)


# ------------------------------------------------------------------ ЦВЕТОВ МАЛО

func _not_enough() -> void:
	Game.light_blooms = 1
	var two: LightBud = _bud(0)
	_grow(two, Beams.R, 0.6)
	_grow(two, Beams.G, 0.41)
	ok("два цвета — обычный цветок того цвета, под которым вырос больше", two.bloom == Beams.R and two.colors_grown() == 2,
			"цветок %d" % two.bloom)
	remove_machine(two.cell)
	var thin: LightBud = _bud(0)
	_grow(thin, Beams.R, 0.45)
	_grow(thin, Beams.G, 0.35)
	_grow(thin, Beams.B, 0.21)
	ok("три цвета, но третьего меньше четверти роста — обычный цветок", thin.bloom == Beams.R and thin.colors_grown() == 2,
			"цветок %d, цветов всерьёз %d" % [thin.bloom, thin.colors_grown()])
	remove_machine(thin.cell)
	var mixed: LightBud = _bud(0)
	_grow(mixed, Beams.Y, 0.3)
	_grow(mixed, Beams.W, 0.3)
	_grow(mixed, Beams.C, 0.41)
	ok("смеси и белый — тоже цвета: жёлтый, белый и голубой дают радужный", mixed.bloom == LightBud.RAINBOW)
	remove_machine(mixed.cell)


# ------------------------------------------------------------------ ОЧЕРЕДЬ ТОПЛИВА

## Одна горелка, в топке по очереди уголь, медная руда и кристаллы: луч меняет цвет сам. Считаем
## отдыхом мира (AwayLight): так же росток растёт без хозяина.
func _fuel_queue() -> void:
	Game.light_blooms = 0   # первый цветок мира: четыре минуты света
	var burner: Burner = put_machine("Burner", Vector2i(_x0 + 4, ROW), 0) as Burner
	var bud: LightBud = _bud(7)
	burner.add_fuel(IDs.I.COAL, 3)
	burner.add_fuel(IDs.I.COPPER_ORE, 5)
	burner.add_fuel(IDs.I.CRYSTAL, 2)
	World.beams.note_machines()
	World.beams.rebuild()
	ok("в топке очередь: горит уголь, за ним медная руда и кристаллы; на ростке красный луч", bud.lit == Beams.R
			and burner.color == Beams.R and burner.fuel_units() == 9, "луч %d, в топке %d" % [bud.lit, burner.fuel_units()])
	var stamp: int = 1_800_000_000
	Away.now_override = stamp + 900
	UI.hud.clear_notes()
	var said: String = ""
	for row in Away.welcome(stamp):
		said += String(row[0]) + " | "
	ok("уголь, руда и кристаллы догорели по очереди — росток раскрылся радужным без хозяина", bud.bloom == LightBud.RAINBOW
			and said.contains("Раскрылось цветков света: 1") and Game.light_blooms == 1,
			"цветок %d, доли: красный %.3f, зелёный %.3f, синий %.3f; %s" % [bud.bloom, bud.share[Beams.R], bud.share[Beams.G],
			bud.share[Beams.B], said])
	ok("каждого цвета — не меньше четверти роста: уголь 66 с, руда 75 с, остальное — кристаллы", bud.share[Beams.R] >= 0.25
			and bud.share[Beams.G] >= 0.25 and bud.share[Beams.B] >= 0.25 and burner.color == Beams.B,
			"красный %.3f, зелёный %.3f, синий %.3f" % [bud.share[Beams.R], bud.share[Beams.G], bud.share[Beams.B]])
	Game.light_blooms = 1
	remove_machine(burner.cell)
	remove_machine(bud.cell)
	# Обычный срок — восемь минут света: в топку столько не влезает, очередь лежит в сундуке
	# вплотную. Горелка берёт из него по порядку ячеек: уголь, руда, кристаллы.
	var chest: Chest = put_machine("Chest", Vector2i(_x0 + 3, ROW), 0) as Chest
	burner = put_machine("Burner", Vector2i(_x0 + 4, ROW), 0) as Burner
	bud = _bud(7)
	chest.receive_item(IDs.I.COAL, 6)
	chest.receive_item(IDs.I.COPPER_ORE, 9)
	chest.receive_item(IDs.I.CRYSTAL, 4)
	World.beams.note_machines()
	World.beams.rebuild()
	UI.hud.clear_notes()
	Away.welcome(stamp)
	ok("очередь в сундуке у горелки — шесть угольков, девять кусков руды, четыре кристалла: радужный цветок обычного срока",
			bud.bloom == LightBud.RAINBOW and chest_count(chest, IDs.I.COAL) == 0 and chest_count(chest, IDs.I.COPPER_ORE) == 0,
			"цветок %d, доли: красный %.3f, зелёный %.3f, синий %.3f; в сундуке кристаллов %d" % [bud.bloom, bud.share[Beams.R],
			bud.share[Beams.G], bud.share[Beams.B], chest_count(chest, IDs.I.CRYSTAL)])
	remove_machine(chest.cell)
	remove_machine(burner.cell)
	remove_machine(bud.cell)


# ------------------------------------------------------------------ ФОНАРИК, СЕТЬ, ФАЙЛ

func _lamp_and_packets() -> void:
	var lamp: FlowerLamp = put_machine("FlowerLamp", Vector2i(_x0 + 9, ROW), 0) as FlowerLamp
	ok("радужный лепесток — тоже лепесток: фонарик его узнаёт", FlowerLamp.mask_of(IDs.I.PETAL_RAINBOW) == LightBud.RAINBOW
			and FlowerLamp.petal_item(LightBud.RAINBOW) == IDs.I.PETAL_RAINBOW and Herbarium.mask_of(IDs.I.PETAL_RAINBOW) == 8)
	lamp.put(LightBud.RAINBOW)
	var lamp_copy: FlowerLamp = FlowerLamp.new()
	lamp_copy.apply_net_state(lamp.net_state())
	ok("фонарик с радужным лепестком светит и переливается; цвет доходит по сети", lamp.petal == LightBud.RAINBOW
			and not lamp._light.is_empty() and lamp.logic_hint() == "Светит: радужный. [E] с лепестком — сменить"
			and lamp_copy.petal == LightBud.RAINBOW, lamp.logic_hint())
	lamp_copy.free()
	lamp.put(0)
	# Радужный цветок в пакете сети и в файле.
	Game.light_blooms = 1
	var bud: LightBud = _bud(0)
	for mask in [Beams.R, Beams.G, Beams.B]:
		_grow(bud, mask, 0.34)
	bud.seen = true
	var copy: LightBud = LightBud.new()
	var used: int = copy.apply_net_state(bud.net_state())
	ok("пакет сети: радужный цветок и «хозяин видел» доходят до клиента", used == bud.net_state().size()
			and copy.bloom == LightBud.RAINBOW and copy.seen and copy.stage() == LightBud.STAGE_OPEN, "цветок %d" % copy.bloom)
	bud.seen = false
	bud.harvests = 1
	copy.apply_net_state(bud.net_state())
	ok("и «ещё не видел», и «лепестки уже срывали» — тоже", not copy.seen and copy.harvests > 0 and copy.bloom == LightBud.RAINBOW)
	copy.free()
	var file_copy: LightBud = LightBud.new()
	file_copy.load_state(bud.save_state())
	ok("файл: радужный цветок остаётся радужным", file_copy.bloom == LightBud.RAINBOW and file_copy.grow == 1.0)
	file_copy.free()
	ok("в гербарии радужный — восьмой цветок", Herbarium.ORDER.size() == 8 and Herbarium.ORDER[7] == LightBud.RAINBOW
			and Herbarium.petal(8) == IDs.I.PETAL_RAINBOW and Herbarium.flower_name(8) == "радужный")
	remove_machine(bud.cell)
	remove_machine(lamp.cell)


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var sold: Array = []
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.PETAL_RAINBOW:
			sold.append("прилавок")
	ok("радужный лепесток не товар, не топливо и не еда; рецепта у него нет", sold.is_empty()
			and not Balance.FUEL.has(IDs.I.PETAL_RAINBOW) and DB.item_food(IDs.I.PETAL_RAINBOW) <= 0.0
			and DB.find_recipe_for(IDs.I.PETAL_RAINBOW).is_empty(), str(sold))
	ok("в «Находках» у него описание и где взять; у ростка — шаг про радужный цветок",
			ItemNotes.about(IDs.I.PETAL_RAINBOW).contains("тремя разными лучами")
			and "\n".join(ItemNotes.howto(IDs.I.LIGHT_BUD)).contains("радужный"))
