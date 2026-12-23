extends ScenarioBase
## Язык игры, этап Л2н (docs/adr/0013-localization.md): окно склада и порта, почта на доске
## «Хозяйства» и итоги забега по-английски.
##  * окно склада: заголовок, куда летим и что там, большая кнопка и подсказка над ней во всех
##    состояниях — склад, порт, груз в трюме, рейс даром, бак полон, сундуков нет, — подвал на
##    ПК и на телефоне, счёт «в трюме»: по-английски, без кириллицы;
##  * соседний мир спит, обновляется или полон (Links.why_not) — рейса нет, причина в скобках
##    по-английски; облёт планеты одного края и открытый маршрут — тоже;
##  * раздел MAIL доски «Хозяйства»: ракета, почтовый ящик, заказы краям и другому миру — без
##    кириллицы, край назван по-английски («Snow», с заглавной и «Another world»);
##  * итоги забега на экране конца — по-английски;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"
const GLADE: String = "glade"


## Доска склада без мира: окну нужно только то, что оно спрашивает у Game.voyage.
class FakeVoyage:
	extends RefCounted
	var port: bool = false
	var free: bool = false
	var loaded: bool = false
	var cargo_ready: bool = false
	var rocket_cell: Vector2i = Vector2i(-1, -1)
	var fuel: float = 0.0
	var chests: Array = []
	var lap: bool = false
	var visited: Dictionary = {}
	var block: String = ""
	var orders: Array = []
	var bag: String = ""

	func port_mode() -> bool:
		return port

	func ticket_free() -> bool:
		return free

	func is_loaded() -> bool:
		return loaded

	func store_chests() -> Array:
		return chests

	func can_put_cargo() -> bool:
		return bag != ""

	func _cargo_in_bag() -> String:
		return bag

	func planet_locked() -> bool:
		return lap

	func dest_name(t: String) -> String:
		return "Glade" if Voyage.is_link(t) else Biomes.name_of(t)

	func dest_biome(t: String) -> String:
		return Biomes.MEADOW if Voyage.is_link(t) else t

	func link_block(_t: String) -> String:
		return block

	func link_of(_t: String) -> Dictionary:
		return {"orders": orders}


var _pad: MailPad = null


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	clear_input()
	var row: int = stand_in_corridor(1) - 1
	Game.farm.clear()
	_pad = put_machine("Mail", Vector2i(World.beacon_cell.x + 6, row), 0) as MailPad
	if _pad == null:
		finish()
		return
	_pad.set_process(false)
	_pad.stamp(player)
	await wait(0.3)
	_pad.set_process(false)
	var ru: Array = _texts()
	Tr.set_language(EN, false)
	var en: Array = _texts()
	var stats: Array = scene._base_stats()
	Tr.set_language(Tr.SOURCE, false)
	var back: Array = _texts()
	ok("по-русски окно склада прежнее: «%s»" % _first(ru, "title"), _first(ru, "title") == "СКЛАД — груз для котолёта"
			and _first(ru, "count") == "✓ в трюме")
	_check_panel(en)
	_check_mail(en)
	var bad: PackedStringArray = PackedStringArray()
	for line in stats:
		if has_cyrillic(String(line)):
			bad.append(String(line))
	ok("итоги забега по-английски: «%s»" % " / ".join(PackedStringArray(stats)), bad.is_empty()
			and stats.has("Blocks mined: %d" % Game.stats_mined) and stats.has("Rests: %d" % Game.stats_deaths), " | ".join(bad))
	ok("снова по-русски — те же строки", back == ru, "%d → %d строк" % [ru.size(), back.size()])
	remove_machine(_pad.cell)
	Game.farm.clear()
	Game.time_of_day = 0.3
	finish()


## Все строки, которые проверяет сценарий: [что, текст] — окно склада, затем раздел почты.
func _texts() -> Array:
	return _panel() + _mail()


func _first(texts: Array, kind: String) -> String:
	for t in texts:
		if String(t[0]) == kind:
			return String(t[1])
	return ""


func _all(texts: Array, kind: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for t in texts:
		if String(t[0]) == kind:
			out.append(String(t[1]))
	return out


## Строки с кириллицей ([что, текст]).
func _russian(texts: Array) -> PackedStringArray:
	var bad: PackedStringArray = PackedStringArray()
	for t in texts:
		if has_cyrillic(String(t[1])):
			bad.append("%s: «%s»" % [t[0], t[1]])
	return bad


## Почему в соседний мир сейчас нельзя — словами Links.why_not: спит, обновляется, мест нет.
func _reasons() -> Array:
	var t: float = Time.get_unix_time_from_system()
	return [Links.why_not({"t": 0.0}), Links.why_not({"t": t, "proto": Net.PROTO - 1}),
			Links.why_not({"t": t, "proto": Net.PROTO, "players": 4, "max": 4})]


func _dest(out: Array, v: FakeVoyage, tb: String) -> void:
	var d: Array = StoragePanel.dest_texts(v, tb)
	out.append(["head", String(d[0])])
	if String(d[1]) != "":
		out.append(["blurb", String(d[1])])


func _button(out: Array, v: FakeVoyage, touch: bool = false) -> void:
	var b: Array = StoragePanel.button_texts(v, touch)
	out.append(["caption", String(b[0])])
	out.append(["hint", String(b[1])])


## Окно склада во всех состояниях: заголовки, цель, кнопка с подсказкой, подвал, счёт.
func _panel() -> Array:
	var out: Array = []
	out.append(["title", StoragePanel.title_text(false)])
	out.append(["title", StoragePanel.title_text(true)])
	out.append(["footer", StoragePanel.footer_text(false)])
	out.append(["footer", StoragePanel.footer_text(true)])
	out.append(["count", StoragePanel.count_text(0, 6, true)])
	var v: FakeVoyage = FakeVoyage.new()
	_dest(out, v, "")
	_dest(out, v, Biomes.SNOW)
	v.visited[Biomes.SNOW] = true
	_dest(out, v, Biomes.SNOW)
	v.lap = true
	_dest(out, v, Biomes.MEADOW)
	v.lap = false
	for why in _reasons():
		v.block = String(why)
		_dest(out, v, Voyage.LINK + GLADE)
	v.block = ""
	_dest(out, v, Voyage.LINK + GLADE)
	v.orders = [[IDs.I.RUBBER, 6]]
	_dest(out, v, Voyage.LINK + GLADE)
	# Кнопка: склад без сундуков, котолёт стоит, груз в трюме, бак полон, порт, порт даром.
	_button(out, v)
	v.chests = [null]
	v.bag = "%s ×12" % Tr.s(DB.item_name(IDs.I.LOG))
	_button(out, v)
	v.bag = ""
	v.rocket_cell = Vector2i(4, 4)
	v.cargo_ready = true
	_button(out, v)
	v.loaded = true
	_button(out, v)
	v.fuel = 1.0
	_button(out, v)
	v.port = true
	v.loaded = false
	_button(out, v, true)
	v.loaded = true
	_button(out, v)
	v.free = true
	_button(out, v)
	return out


## Раздел почты доски «Хозяйства»: ракета ждёт рассвета, в пути, без сундука; ящик с рыбками;
## заказы — готовый, «донеси к ракете», другому миру.
func _mail() -> Array:
	var out: Array = []
	_pad.why = MailPad.Why.READY
	_pad.away = false
	_pad.till = 4
	_pad.orders = [[Biomes.SNOW, IDs.I.LOG, 30, 4, MailPad.OF_READY], [Biomes.HELL, IDs.I.LAMP, 7, 5, MailPad.OF_UP | MailPad.OF_STOCK],
			[Biomes.CITY, IDs.I.APPLE, 20, 3, MailPad.OF_DOWN], [Mail.WORLD, IDs.I.RUBBER, 6, 2, 0]]
	_mail_section(out)
	_pad.away = true
	_mail_section(out)
	_pad.away = false
	_pad.why = MailPad.Why.NO_CHEST
	_mail_section(out)
	_pad.why = MailPad.Why.READY
	_pad.till = 0
	return out


func _mail_section(out: Array) -> void:
	for s in FarmBoard.build(player)["sections"]:
		var mine: bool = false
		for r in s["rows"]:
			if int(r["icon"]) == IDs.I.MAIL_PAD:
				mine = true
		if not mine:
			continue
		out.append(["mail_title", String(s["title"])])
		for r in s["rows"]:
			out.append(["mail_name", String(r["name"])])
			out.append(["mail_text", String(r["text"])])
			out.append(["mail_num", String(r["num"])])


func _check_panel(en: Array) -> void:
	var panel: Array = []
	for t in en:
		if not String(t[0]).begins_with("mail"):
			panel.append(t)
	var bad: PackedStringArray = _russian(panel)
	ok("окно склада по-английски: строк %d, без кириллицы" % panel.size(), bad.is_empty() and panel.size() >= 30,
			" | ".join(bad.slice(0, 6)))
	var titles: PackedStringArray = _all(en, "title")
	var captions: PackedStringArray = _all(en, "caption")
	var hints: PackedStringArray = _all(en, "hint")
	ok("заголовки и кнопки: «%s», «%s»" % [" / ".join(titles), " / ".join(captions)],
			titles == PackedStringArray(["STORAGE — cargo for the catcopter", "PORT — catcopter ticket"])
			and captions == PackedStringArray(["BUILD THE CATCOPTER!", "DROP OFF THE CARGO!", "LOAD THE CATCOPTER!", "CARGO IN THE HOLD", "CARGO IN THE HOLD",
				"HAND OVER THE TICKET!", "TICKET IN THE HOLD", "NO TICKET NEEDED"])
			and hints[0].begins_with("Place chests") and hints[1] == "From backpack to storage: Log ×12"
			and hints[2].contains("up to %d squares" % Voyage.STORE_RADIUS)
			and hints[4].begins_with("The tank is full") and _first(en, "count") == "✓ in the hold", " | ".join(hints))
	var heads: PackedStringArray = _all(en, "head")
	var blurbs: PackedStringArray = _all(en, "blurb")
	var reasons: int = 0
	for b in blurbs:
		if b.contains("(asleep)") or b.contains("(updating)") or b.contains("(the game is full)"):
			reasons += 1
	ok("куда летим: «%s»" % " / ".join(heads.slice(0, 4)), heads[0] == "Nowhere to fly yet"
			and heads[1] == "Flying to “Snow”" and heads.has("Flight around the planet") and heads.has("“Glade”")
			and blurbs[0].begins_with("There: ") and blurbs[1].begins_with("Route open. There: ")
			and blurbs[2].contains("fly around “Murgrad”"), " | ".join(blurbs.slice(0, 3)))
	ok("соседний мир спит, обновляется, полон — рейса нет, причина по-английски (%d из 3)" % reasons, reasons == 3
			and blurbs[blurbs.size() - 1].contains("They are waiting for: ") and blurbs[blurbs.size() - 2].contains("There: "),
			" | ".join(blurbs.slice(3)))


func _check_mail(en: Array) -> void:
	var mail: Array = []
	for t in en:
		if String(t[0]).begins_with("mail"):
			mail.append(t)
	var bad: PackedStringArray = _russian(mail)
	var names: PackedStringArray = _all(en, "mail_name")
	var texts: PackedStringArray = _all(en, "mail_text")
	ok("раздел MAIL по-английски: строк %d, без кириллицы" % mail.size(), bad.is_empty() and mail.size() >= 30
			and _first(en, "mail_title") == "MAIL", " | ".join(bad.slice(0, 6)))
	var want: Array = ["Snow", "Lava Land", "Cat City", "Another world"]
	var missing: Array = []
	for w in want:
		if not names.has(String(w)):
			missing.append(w)
	ok("строки почты: ракета, ящик, края по-английски и другой мир", missing.is_empty() and names.has("Rocket")
			and names.has("Mailbox") and texts.has("flies off at dawn: 1 of 4 orders ready")
			and texts.has("on the way: back at dawn with fish and a letter") and texts.has("place a chest for parcels nearby")
			and texts.has("4 fish: take them or place a fish bank nearby"),
			"нет %s | %s" % [str(missing), " | ".join(texts.slice(0, 8))])
