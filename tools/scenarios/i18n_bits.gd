extends ScenarioBase
## Язык игры, этап Л2к (docs/adr/0013-localization.md): мелкие остатки по-английски.
##  * ящик заказа: подсказки HUD на ПК и телефоне — без заказа, с одним и с тремя заказами,
##    имя вещи в них тоже по-английски;
##  * кодовый замок: что говорит Звёздочка в каждом случае «замок не принят»;
##  * код схемы: причины «не вставился» — ключи, переводит тетрадь;
##  * взлёт котолёта («Поехали!», «Облёт планеты!») и «рисунки выключены»;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"

var _box: OrderBox = null
var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var c: Vector2i = World.world_to_cell(player.global_position) + Vector2i(3, -1)
	_box = put_machine("OrderBox", c, 0) as OrderBox
	ok("ящик заказа поставлен", _box != null)
	if _box == null:
		finish()
		return
	var ru: Dictionary = _lines()
	ok("по-русски строки прежние: «%s», «%s»" % [ru.get("ящик/пусто"), ru.get("ящик/три заказа")],
			String(ru.get("ящик/пусто", "")) == "[E] — выбрать заказ"
			and String(ru.get("ящик/три заказа", "")) == "[E] — заказ · стекло 0/10 +2")
	Tr.set_language(EN, false)
	var en: Dictionary = _lines()
	_check(ru, en)
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки те же", back == ru, _diff(ru, back))
	remove_machine(c)
	finish()


## Все строки этапа. Ключ — «что/случай».
func _lines() -> Dictionary:
	var out: Dictionary = {}
	for i in OrderBox.ROWS:
		_box.want_id[i] = IDs.I.NONE
		_box.want_n[i] = 0
	out["ящик/пусто"] = _box.chest_hint()
	out["ящик/пусто, телефон"] = _box.touch_hint()
	_box.want_id[0] = IDs.I.GLASS
	_box.want_n[0] = 10
	out["ящик/один заказ"] = _box.chest_hint()
	out["ящик/один заказ, телефон"] = _box.touch_hint()
	_box.want_id[1] = IDs.I.LOG
	_box.want_n[1] = 4
	_box.want_id[2] = IDs.I.COAL
	_box.want_n[2] = 5
	out["ящик/три заказа"] = _box.chest_hint()
	out["ящик/три заказа, телефон"] = _box.touch_hint()
	for why in [CodeLock.NO_DOOR, CodeLock.CLOSED, CodeLock.NO_KEYS, CodeLock.ONE_KEY]:
		out["замок/%s" % why] = CodeLock.hint(why)
	var codes: Dictionary = {
		"не код": "абв",
		"оборван": SchemeCode.PREFIX + "ab",
		"повреждён": SchemeCode.PREFIX + "zzzzzzzz",
		"длинный": SchemeCode.PREFIX + "x".repeat(SchemeCode.MAX_CHARS + 1),
	}
	for key in codes:
		SchemeCode.decode(String(codes[key]))
		out["код схемы/%s" % key] = tr(SchemeCode.last_error)
	out["взлёт"] = tr("Поехали!")
	out["облёт"] = tr("Облёт планеты!")
	out["рисунки выключены"] = tr(Atelier.NOTE_OFF)
	return out


## По-английски каждая строка — без кириллицы и не та, что по-русски.
func _check(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, line])
	ok("ящик заказа, замок, код схемы и взлёт (%d строк) — по-английски, без кириллицы" % en.size(),
			_bad.is_empty() and en.size() >= 15, " | ".join(_bad.slice(0, 6)))
	ok("ящик заказа: «%s», «%s»" % [en.get("ящик/три заказа"), en.get("ящик/три заказа, телефон")],
			String(en.get("ящик/пусто", "")) == "[E] — choose an order"
			and String(en.get("ящик/три заказа", "")) == "[E] — order · glass 0/10 +2"
			and String(en.get("ящик/три заказа, телефон", "")) == "[E] — order box: glass 0/10 and 2 more")
	ok("замок и код схемы: «%s», «%s»" % [en.get("замок/closed"), en.get("код схемы/не код")],
			String(en.get("замок/closed", "")).begins_with("The door is closed.")
			and String(en.get("код схемы/не код", "")).begins_with("this isn't a blueprint code")
			and String(en.get("код схемы/оборван", "")) == "the code is cut off"
			and String(en.get("код схемы/повреждён", "")) == "the code is damaged — copy all of it"
			and String(en.get("код схемы/длинный", "")) == "the code is too long")


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
