extends ScenarioBase
## Груз котолёта за рыбки (CargoBuy, StoragePanel; docs/rocket.md, «Докупить груз»; #1875). Запись игры
## ребёнка 25.12.2026: 272 рыбки в кошельке, потрачено 0, а груз собран на треть.
##  * таблица: у каждого предмета груза в каждый край — цена, перепродать посылку — в убыток;
##  * цена — за недостающее без того, что в рюкзаке; мастерская, глава, готовый груз — кнопок нет;
##  * первое нажатие спрашивает, второе покупает: рыбки списаны, груз в сундуке склада;
##  * одна посылка за смену — и после загрузки; рассвело — снова можно;
##  * рыбок мало, сундуков нет, далеко, цена сменилась — рыбки целы и сказано почему;
##  * сундук полон — остаток в рюкзаке;
##  * имена строк, цены и строки окна помещаются на трёх экранах и на всех языках;
##  * карточка «Сейчас» зовёт к доске, когда груз стоит, а рыбок хватает.

var _v: Voyage = null
var _panel: StoragePanel = null
var _board: Vector2i = Vector2i.ZERO
var _bag: Array = []
var _purse: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_v = Game.voyage
	_panel = UI.storage
	var row: int = stand_in_corridor(2) - 1
	_board = Vector2i(World.beacon_cell.x + 3, row)
	for s in player.inv.slots:
		_bag.append([s.id, s.count, s.dna])
		s.take(s.count)
	Game.fish_in_scenario = true
	_purse = Game.wallet()
	ok("доска склада стоит", MachineBase.place_machine("Storage", _board))
	player.global_position = World.cell_to_world(_board)
	_v._recount()
	_table()
	_no_chest()
	_prices()
	_two_presses()
	_once_a_shift()
	_refuse()
	_full_chest()
	_fits()
	_card()
	_cleanup()
	finish()


func _need(id: int) -> int:
	return int(_v.cargo_need[id])


func _chest(dx: int) -> Chest:
	var c: Vector2i = _board + Vector2i(dx, 0)
	if not World.machines.has(c):
		MachineBase.place_machine("Chest", c)
	return World.machines.get(c) as Chest


func _in(id: int) -> int:
	var n: int = 0
	for s in _chest(1).slots:
		if s.id == id:
			n += s.count
	return n


func _wallet(n: int) -> void:
	Profile.spend_fish(Game.wallet(), "", Game.fish_account())
	Profile.add_fish(n, "", Game.fish_account())


func _fresh() -> void:
	for s in _chest(1).slots:
		s.take(s.count)
	for s in player.inv.slots:
		s.take(s.count)
	_v.bought_day = -1
	_v._recount()
	_panel.open(player)


func _tap(id: int) -> void:
	_panel.click(_panel.buy_rect(id).get_center())


# ------------------------------------------------------------------ ТАБЛИЦА

func _table() -> void:
	var bad: PackedStringArray = []
	var most: int = 0
	for to in Biomes.ORDER:
		for from in Biomes.ORDER:
			if from == to:
				continue
			for route in [false, true]:
				var list: Dictionary = Biomes.cargo(to, route, from)
				for id in list:
					var sum: int = CargoBuy.price(int(id), int(list[id]))
					most = maxi(most, sum)
					if sum <= 0:
						bad.append("%s → %s: %s" % [from, to, DB.item_name(int(id))])
	ok("у каждой строки груза в любой край есть цена", bad.is_empty() and most > 20, ", ".join(bad))
	print("  ЗАМЕР самая дорогая строка — %d рыбок" % most)
	var resale: PackedStringArray = []
	for id in CargoBuy.PRICES:
		var best: float = 0.0
		for f in Farm.GOODS:
			if int(f[0]) == id:
				best = maxf(best, float(f[2]) * 2.0 / float(f[1]))
		for biome in Mail.GOODS:
			for m in Mail.GOODS[biome]:
				if int(m[0]) == id:
					best = maxf(best, float(m[2]) * Balance.MAIL_DEMAND_MAX / float(m[1]))
		if float(CargoBuy.PRICES[id]) / 10.0 < best * float(CityShop.RESALE_MARKUP):
			resale.append("%s: %.1f, покупатель до %.2f" % [DB.item_name(id), float(CargoBuy.PRICES[id]) / 10.0, best])
	# Команды одного InvOp.NEURON без клетки: два одинаковых номера — и хост вместо посылки устроит праздник.
	var acts: Dictionary = {}
	for act in [Workplace.ACT_TEACH, SchemeKit.ACT_KIT, YardFeast.ACT_FEAST, CargoBuy.ACT_BUY]:
		acts[act] = true
	ok("у учёбы, деталей схемы, праздника и посылки — разные номера команд", acts.size() == 4, str(acts.keys()))
	ok("перепродать посылку — в убыток", resale.is_empty(), "; ".join(resale))


# ------------------------------------------------------------------ ЦЕНА И ОТКАЗЫ

func _no_chest() -> void:
	_wallet(100)
	_panel.open(player)
	_tap(IDs.I.STONE)
	_tap(IDs.I.STONE)
	ok("сундуков нет — рыбки целы, окно просит сундук", Game.wallet() == 100 and _panel.note.begins_with("Поставь сундуки"), _panel.note)


func _prices() -> void:
	_chest(1)
	_fresh()
	var full: int = CargoBuy.price(IDs.I.STONE, _need(IDs.I.STONE))
	ok("пустая строка — цена всей строки", _panel.buy_cost(IDs.I.STONE) == full and full > 1, str(_panel.buy_cost(IDs.I.STONE)))
	Inventory.stack_into(_chest(1).slots, IDs.I.STONE, 20)
	player.inv.add(IDs.I.STONE, 30)
	_v._recount()
	ok("сложенное и лежащее в рюкзаке — не в счёт",
			_panel.buy_cost(IDs.I.STONE) == CargoBuy.price(IDs.I.STONE, _need(IDs.I.STONE) - 50), str(_panel.buy_cost(IDs.I.STONE)))
	player.inv.add(IDs.I.STONE, _need(IDs.I.STONE))
	ok("в рюкзаке хватает — кнопки нет", _panel.buy_cost(IDs.I.STONE) == 0)
	_fresh()
	Game.creative = true
	var shop: int = _panel.buy_cost(IDs.I.STONE)
	Game.creative = false
	ok("в мастерской — кнопки нет", shop == 0)
	for id in _v.cargo_need:
		Inventory.stack_into(_chest(1).slots, int(id), _need(int(id)))
	_v._recount()
	ok("груз собран — кнопок нет", _v.cargo_ready and not _panel._sells())
	_fresh()


func _two_presses() -> void:
	_fresh()
	_wallet(100)
	var sum: int = _panel.buy_cost(IDs.I.STONE)
	_tap(IDs.I.STONE)
	ok("первое нажатие только спрашивает", Game.wallet() == 100 and _in(IDs.I.STONE) == 0
			and _panel.note.begins_with("Нажми ещё раз") and _panel.note.contains(str(sum)), _panel.note)
	_tap(IDs.I.COAL)
	ok("нажал другую строку — спросило про неё", Game.wallet() == 100 and _panel.note.contains("Уголь"), _panel.note)
	_tap(IDs.I.STONE)
	player.inv.add(IDs.I.STONE, 10)
	_tap(IDs.I.STONE)
	ok("цена сменилась — спросило снова", Game.wallet() == 100 and _in(IDs.I.STONE) == 0, _panel.note)
	player.inv.remove_id(IDs.I.STONE, 10)
	_tap(IDs.I.STONE)
	_tap(IDs.I.STONE)
	ok("второе нажатие — рыбки списаны, строка в сундуке склада", Game.wallet() == 100 - sum
			and _in(IDs.I.STONE) == _need(IDs.I.STONE) and player.inv.count_of(IDs.I.STONE) == 0, "%d, %s" % [Game.wallet(), _panel.note])
	ok("окно говорит, что пришло", _panel.note.contains("Камень ×%d" % _need(IDs.I.STONE)) and _panel.note.contains("Груз 1/"), _panel.note)
	ok("у собранной строки кнопки нет", _panel.buy_cost(IDs.I.STONE) == 0)


func _once_a_shift() -> void:
	var before: int = Game.wallet()
	_tap(IDs.I.COAL)
	_tap(IDs.I.COAL)
	ok("вторая посылка за смену — отказ, рыбки целы", Game.wallet() == before and _in(IDs.I.COAL) == 0
			and _panel.note.contains("после рассвета"), _panel.note)
	var keep: Dictionary = _v.save_state()
	var day: int = _v.bought_day
	ok("посылка смены — в сохранении", int(keep.get("bought_day", -1)) == day and day == Game.day_number, str(keep))
	var wire: Dictionary = _v.state_dict()
	ok("и в кадре для клиента", int(wire.get("bd", -1)) == day)
	Game.day_number += 1
	_tap(IDs.I.COAL)
	_tap(IDs.I.COAL)
	ok("рассвело — снова можно", _in(IDs.I.COAL) == _need(IDs.I.COAL) and Game.wallet() < before, _panel.note)
	Game.day_number -= 1


func _refuse() -> void:
	_fresh()
	_wallet(1)
	_tap(IDs.I.STONE)
	_tap(IDs.I.STONE)
	ok("рыбок мало — ничего не пришло, сказано, сколько нужно", Game.wallet() == 1 and _in(IDs.I.STONE) == 0
			and _panel.note.begins_with("Не хватает рыбок"), _panel.note)
	var sum: int = _panel.buy_cost(IDs.I.STONE)
	ok("заплачено меньше цены — не шлют", not CargoBuy.deliver(player, IDs.I.STONE, sum - 1)["ok"] and _in(IDs.I.STONE) == 0)
	ok("предмета нет в списке — не шлют", not CargoBuy.deliver(player, IDs.I.CLAY, 5)["ok"])
	_wallet(100)
	player.global_position = World.cell_to_world(_board + Vector2i(20, 0))
	player.cargo_buy(IDs.I.STONE, _panel._say)
	ok("далеко от доски — рыбки вернулись", Game.wallet() == 100 and _in(IDs.I.STONE) == 0 and _panel.note.begins_with("Подойди"), _panel.note)
	player.global_position = World.cell_to_world(_board)


func _full_chest() -> void:
	_fresh()
	_wallet(100)
	var box: Chest = _chest(1)
	Inventory.stack_into(box.slots, IDs.I.CLAY, 100000)
	for s in box.slots:
		if s.id == IDs.I.CLAY:
			s.take(s.count)
			break
	_v._recount()
	_tap(IDs.I.STONE)
	_tap(IDs.I.STONE)
	ok("в сундук влезло не всё — остальное в рюкзаке, ничего не пропало", _in(IDs.I.STONE) + player.inv.count_of(IDs.I.STONE)
			== _need(IDs.I.STONE), "%d + %d; %s" % [_in(IDs.I.STONE), player.inv.count_of(IDs.I.STONE), _panel.note])
	_fresh()


# ------------------------------------------------------------------ ОКНО

## Имя строки, счёт и цена — на самом узком окне каждого вида; строки ответа — не больше четырёх рядов.
func _fits() -> void:
	var font: Font = ThemeDB.fallback_font
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var language: String = Tr.language()
	var bad: PackedStringArray = []
	var lines: PackedStringArray = []
	# Груз занимает 58 % окна лёжа и всю ширину стоя; столбец кнопок, счёт, картинка и зазоры — как в _draw.
	var wide: float = floorf((StoragePanel.MIN_DESK.x - 56.0) * 0.58)
	var room: float = wide - StoragePanel.BUY_W - 8.0 - StoragePanel.ICON - 4.0 - 12.0 - 104.0 - 16.0
	var side: float = floorf((StoragePanel.MIN_DESK.x - 56.0) * 0.42)
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for id in CargoBuy.PRICES:
			var item: String = tr(DB.item_name(int(id)))
			var w: float = font.get_string_size(item, HORIZONTAL_ALIGNMENT_LEFT, -1, StoragePanel.name_size(font, item, room)).x
			if w > room:
				bad.append("%s: «%s» %.0f px" % [lang, item, w])
		for said: String in [
				Tr.shown(Tr.pack("Нажми ещё раз — придёт %s за %s", [CargoBuy.parcel(IDs.I.IRON_INGOT, 28), CityShop.price_text(76)])),
				Tr.shown(Tr.pack("Посылка пришла: %s. В сундуки влезло не всё — остальное у тебя", [CargoBuy.parcel(IDs.I.IRON_INGOT, 28)])),
				Tr.shown(Tr.pack("Посылка пришла на склад: %s. Груз %d/%d.", [CargoBuy.parcel(IDs.I.IRON_INGOT, 28), 6, 7])),
				Tr.shown(CargoBuy.denial(_v, 1, 76)), Tr.s("Посылка за эту смену уже пришла. Следующая — после рассвета"),
				Tr.s("Посылка не вышла — рыбки вернулись")]:
			var rows: float = font.get_multiline_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, side, fs).y / font.get_height(fs)
			if rows > 4.1:
				lines.append("%s: %.0f рядов «%s»" % [lang, rows, said])
		for touch in [false, true]:
			var least: float = (StoragePanel.MIN_TALL.x if touch else StoragePanel.MIN_DESK.x) - 32.0 - StoragePanel.WALLET_W
			var foot: String = StoragePanel.footer_text(touch)
			var w: float = font.get_string_size(foot, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			if w > least:
				lines.append("%s: подвал %.0f px «%s»" % [lang, w, foot])
	Tr.set_language(language, false)
	var widest: float = font.get_string_size("✓ %d" % CargoBuy.COST_MAX, HORIZONTAL_ALIGNMENT_LEFT, -1, fb).x + 24.0
	ok("имена строк рядом с кнопкой помещаются (%.0f px)" % room, bad.is_empty(), " | ".join(bad))
	ok("цена и рыбка помещаются в кнопку", widest <= StoragePanel.BUY_W, "%.0f" % widest)
	ok("строки окна — не больше четырёх рядов", lines.is_empty(), " | ".join(lines))
	var clash: bool = false
	var last: Rect2 = Rect2()
	for id in _v.cargo_need:
		var r: Rect2 = _panel.buy_rect(int(id))
		clash = clash or r.intersects(last) or r.intersects(_panel.build_rect()) or not _panel._cargo.grow(1.0).encloses(r)
		last = r
	ok("кнопки строк — в блоке груза и не задевают друг друга", not clash)


# ------------------------------------------------------------------ КАРТОЧКА

func _card() -> void:
	_fresh()
	_panel.close()
	_wallet(200)
	var title: String = "Котолёт"
	var id: int = IDs.I.STONE
	var early: Dictionary = CargoBuy.card(_v, id, CargoBuy.CARD_IDLE - 1.0, title)
	var now: Dictionary = CargoBuy.card(_v, id, CargoBuy.CARD_IDLE + 1.0, title)
	var began: float = Game.game_time
	Game.game_time = began + CargoBuy.CARD_SHOW + 1.0
	var later: Dictionary = CargoBuy.card(_v, id, CargoBuy.CARD_IDLE + CargoBuy.CARD_SHOW + 1.0, title)
	Game.game_time = began + CargoBuy.CARD_EVERY + 1.0
	ok("через четыре минуты — напоминает снова", not CargoBuy.card(_v, id, CargoBuy.CARD_EVERY * 9.7, title).is_empty())
	Game.game_time = began
	ok("груз стоит две минуты — карточка зовёт к доске на минуту", early.is_empty() and later.is_empty()
			and String(now.get("text", "")) == "Докупи груз за рыбки" and String(now["detail"]).contains("Камень ×%d" % _need(id)), str(now))
	_wallet(1)
	ok("рыбок мало — карточка молчит", CargoBuy.card(_v, id, CargoBuy.CARD_IDLE + 1.0, title).is_empty())
	_wallet(200)
	_v.bought_day = Game.day_number
	ok("посылка сегодня была — карточка молчит", CargoBuy.card(_v, id, CargoBuy.CARD_IDLE + 1.0, title).is_empty())
	_v.bought_day = -1


func _cleanup() -> void:
	_panel.close()
	_wallet(_purse)
	Game.fish_in_scenario = false
	for i in player.inv.slots.size():
		var s: ItemStack = player.inv.slots[i]
		s.take(s.count)
		if int(_bag[i][1]) > 0:
			player.inv.slots[i] = ItemStack.new(int(_bag[i][0]), int(_bag[i][1]), int(_bag[i][2]))
	player.inv.changed.emit()
	for dx in 2:
		if World.machines.has(_board + Vector2i(dx, 0)):
			remove_machine(_board + Vector2i(dx, 0))
	_v.reset_world()
	player.invuln = 0.0
