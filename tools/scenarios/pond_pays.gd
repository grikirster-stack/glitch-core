extends ScenarioBase
## Пруд, что кормит только рыбака (игра ребёнка 21.12.2026, #1516; docs/workers.md § 4): в самом мелком
## пруду — шесть клеток, три рыбы — рыбак ловит рыбку за смену и её же берёт за работу. Журнал при
## этом показывал зелёный огонёк, и почему копилка пуста, понять было нельзя.
##  * правила: Fishery.shift_catch, buckets_short и spare_fisher — те же границы, что в ревизии экономики;
##  * журнал: в мелком пруду с рыбаком — «пруд мал… вёдер: N»; без рыбака, с кормом и от двенадцати
##    клеток — совета нет; огонёк остаётся зелёным: ловля идёт, это совет, а не зов «?»;
##  * второй рыбак в том же пруду — «рыбаков здесь 2»: улов тот же, а рыбку за смену берут двое;
##  * выпустил второго малька в мелкий пруд — лента говорит, сколько вёдер долить; в пруд от
##    двенадцати клеток — прежняя строка;
##  * строки переведены на шесть языков, новая строка ленты влезает на ПК и на телефоне.

const POND_DX: int = 6
const NEW_FISH: String = "Рыбка выпущена: %s. Пруд ожил, но для рыбака мал: долей воды, вёдер — %d."

var _base: int = 0
var _row: int = 0
var _bx: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.waters_key = ""
	await wait(0.3)
	_rules()
	_dig_pond(3)
	_release("мелкий пруд", true)
	_dig_pond(3)
	var pail: FishPail = _place("Pail", 3) as FishPail
	var rod: WorkRod = _place("Rod", POND_DX - 1) as WorkRod
	if pail == null or rod == null:
		ok("копилка и удочка поставлены", false)
		finish()
		return
	pail.fish = 10
	await _small(rod)
	_wide(rod)
	await _two(rod)
	_fits()
	_cleanup()
	finish()


## Границы — из тех же чисел Balance, что и правила рыбы.
func _rules() -> void:
	var low: int = Balance.POND_MIN_CELLS / Balance.FISH_CELLS_PER
	ok("самый мелкий пруд кормит только рыбака", Fishery.shift_catch(low, 1) < float(Balance.WORKER_PAY) + 0.5
			and Fishery.buckets_short(low) > 0, "улов %.2f, вёдер %d" % [Fishery.shift_catch(low, 1), Fishery.buckets_short(low)])
	var enough: int = low + Fishery.buckets_short(low) / Balance.FISH_CELLS_PER
	ok("долил, сколько сказано, — рыбка за смену сверх зарплаты", Fishery.buckets_short(enough) == 0
			and Fishery.shift_catch(enough, 1) >= float(Balance.WORKER_PAY) + 0.99,
			"рыб %d, улов %.2f" % [enough, Fishery.shift_catch(enough, 1)])
	ok("озеро: один рыбак ловит 4 за смену, второй лишний", is_equal_approx(Fishery.shift_catch(Balance.FISH_LAKE_CAP, 1), 4.0)
			and Fishery.spare_fisher(Balance.FISH_LAKE_CAP, 2) and not Fishery.spare_fisher(Balance.FISH_LAKE_CAP, 1),
			"%.2f и %.2f" % [Fishery.shift_catch(Balance.FISH_LAKE_CAP, 1), Fishery.shift_catch(Balance.FISH_LAKE_CAP, 2)])
	ok("воды нет — ни улова, ни деления на ноль", Fishery.shift_catch(0, 1) == 0.0 and Fishery.shift_catch(6, 0) == 0.0)


## Два малька из вёдер — в пруд; строка после второго.
func _release(label: String, small: bool) -> void:
	player.global_position = World.cell_to_world(Vector2i(_bx + POND_DX - 1, _row))
	var cell: Vector2i = Vector2i(_bx + POND_DX, _base)
	for k in 2:
		player.inv.add(IDs.I.BUCKET_FISH, 1)
		player.inv.selected = slot_of(IDs.I.BUCKET_FISH)
		UI.hud.clear_notes()
		player._use_bucket(cell, IDs.I.BUCKET_FISH)
		if k == 0:
			ok("%s: первый малёк — прежняя строка" % label, note_has("Двух хватит"), " | ".join(PackedStringArray(note_texts())))
	var body: Dictionary = Fishery.body_at(cell)
	var said: String = " | ".join(PackedStringArray(note_texts()))
	var short: int = Fishery.buckets_short(int(body.get("cap", 0)))
	if small:
		ok("%s: ожил, но мал — сказано, сколько вёдер долить" % label, Fishery.count(body) == 2 and short > 0
				and note_has("для рыбака мал") and note_has("вёдер — %d" % short)
				and note_has("рыбы 2 из %d" % int(body["cap"])), said)
	else:
		ok("%s: воды хватает — прежняя строка" % label, Fishery.count(body) == 2 and short == 0
				and note_has("Двух хватит") and not note_has("для рыбака мал"), said)
	var empty: int = player.inv.count_of(IDs.I.BUCKET)
	if empty > 0:
		player.inv.remove_id(IDs.I.BUCKET, empty)


func _small(rod: WorkRod) -> void:
	_stock(rod, 3.0)
	ok("пруд в шесть клеток держит три рыбы", rod.fish_cap == 3 and rod.fish_n == 3, "рыб %d из %d" % [rod.fish_n, rod.fish_cap])
	ok("без рыбака о малом пруде не говорит", not _text().contains("пруд мал"), _text())
	ok("рыбак нанят", Workers.try_hire(player, rod.global_position) != "" and rod.worker > 0)
	await wait(0.3)
	_stock(rod, 3.0)
	var row: Dictionary = _water_row()
	ok("рыбак в мелком пруду — «пруд мал… вёдер: %d», огонёк зелёный" % Fishery.buckets_short(3),
			_text().contains("пруд мал") and _text().contains("вёдер: %d" % Fishery.buckets_short(3))
			and int(row.get("mark", -1)) == FarmBoard.Mark.OK, _text())
	rod.fed = true
	ok("корм в пруду — строка о корме, без совета", _text().contains("подкормлена") and not _text().contains("пруд мал"), _text())
	rod.fed = false


## Пруд долили до двенадцати клеток: рыбак приносит рыбку сверх зарплаты.
func _wide(rod: WorkRod) -> void:
	_dig_pond(6)
	_stock(rod, 0.0)
	_release("пруд в двенадцать клеток", false)
	_dig_pond(6)
	_stock(rod, 6.0)
	ok("двенадцать клеток — совета нет", rod.fish_cap == 6 and _text() != "" and not _text().contains("пруд мал"), _text())


## Второй рыбак в том же пруду.
func _two(rod: WorkRod) -> void:
	var other: WorkRod = _place("Rod", POND_DX + 6) as WorkRod
	if other == null:
		return
	ok("второй рыбак нанят", Workers.try_hire(player, other.global_position) != "" and other.worker > 0)
	await wait(0.3)
	_stock(rod, 6.0)
	other._look()
	ok("обе удочки у одного пруда — строка одна", other.pond_anchor == rod.pond_anchor and _rows().size() == 1,
			"%s и %s, строк %d" % [str(rod.pond_anchor), str(other.pond_anchor), _rows().size()])
	ok("второй рыбак лишний — журнал говорит", _text().contains("рыбаков здесь 2"), _text())
	other.worker = 0
	ok("рыбак снова один — совета нет", not _text().contains("рыбаков здесь"), _text())


func _fits() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	var journal: Array = [
		": рыбаков здесь %d, а рыбы хватает на одного — остальным найди другое дело",
		": лужа мала, почти весь улов уходит рыбаку за работу — переставь удочку к озеру",
		": пруд мал, почти весь улов уходит рыбаку за работу — долей воды, вёдер: %d",
	]
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var note: String = Tr.shown(Tr.pack(NEW_FISH, [Fishery.stock_word(2, 3), 6]))
		if not fits_feed(note) or (lang != "ru" and has_cyrillic(note)):
			bad.append("%s: %s" % [lang, note])
		for line in journal:
			var shown: String = Tr.s(line)
			if lang != "ru" and has_cyrillic(shown):
				bad.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("строки переведены, строка ленты влезает на шести языках", bad.is_empty(), " | ".join(bad))


## Запас пруда у удочки — ровно fish рыб, удочка это увидела.
func _stock(rod: WorkRod, fish: float) -> void:
	Game.waters_key = ""
	rod._look()
	rod.body()["fish"] = fish
	rod._look()


func _rows() -> Array:
	var out: Array = []
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["name"]) == Tr.s("Вода у удочки"):
				out.append(row)
	return out


func _water_row() -> Dictionary:
	var rows: Array = _rows()
	return rows[0] if not rows.is_empty() else {}


func _text() -> String:
	return String(_water_row().get("text", ""))


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Пруд в полу коридора: w клеток в ширину, две в глубину, полный воды; вёдра с мальками, что налились
## поверх, — вон: объём ровно 2 · w.
func _dig_pond(w: int) -> void:
	for x in range(_bx + POND_DX - 4, _bx + POND_DX + w + 5):
		if not World.machines.has(Vector2i(x, _row)):
			World.set_fluid(Vector2i(x, _row), 0)
	for x in range(_bx + POND_DX, _bx + POND_DX + w):
		for y in [_base, _base + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
		World.set_tile(x, _base + 2, IDs.T.STONE)
	for y in [_base, _base + 1]:
		World.set_tile(_bx + POND_DX - 1, y, IDs.T.STONE)
		World.set_tile(_bx + POND_DX + w, y, IDs.T.STONE)


func _cleanup() -> void:
	for dx in [3, POND_DX - 1, POND_DX + 6]:
		var c: Vector2i = Vector2i(_bx + dx, _row)
		var m = World.machines.get(c)
		if m != null and is_instance_valid(m):
			if m is Workplace:
				(m as Workplace).worker = 0
			if m is FishPail:
				(m as FishPail).fish = 0
			remove_machine(c)
	for x in range(_bx + POND_DX, _bx + POND_DX + 6):
		for y in [_base, _base + 1]:
			World.set_fluid(Vector2i(x, y), 0)
	Game.workers_waiting.clear()
	Game.waters_key = ""
	Game.waters = []
	player.invuln = 0.0
