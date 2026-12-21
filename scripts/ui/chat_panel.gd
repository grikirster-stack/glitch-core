class_name ChatPanel
extends Control
## Окно чата по сети (docs/chat.md): T или Enter на клавиатуре, кнопка «чат» на телефоне.
##
##   * сверху — строка своего текста и «Отправить» (если текст разрешён и игрой, и
##     настройкой устройства, а кот-цензор не отдыхает; иначе — строка, почему его нет; цензор
##     замолчал или вернулся — окно меняется на ходу). Строка наверху не случайно:
##     на телефоне нижнюю половину экрана закрывает клавиатура;
##   * ниже — готовые фразы (ChatRules.PHRASES) кнопками: тап — сказать;
##   * внизу — последние сообщения; у чужих — «не слушать» (NetChat.toggle_mute) и «жалоба»
##     (NetChat.report: на месте фраз встают четыре причины), и строка «Не слушаешь: …» — тап
##     по нику возвращает его.
##
## Сказал — окно закрылось: игра идёт дальше. Пока окно открыто, оно забирает ввод у
## мира (UI.blocking), а буквы не доходят до героя (UI.typing → Player._key): «ф» в
## слове «фото» не ведёт котика влево. Esc, «×» и тап мимо окна закрывают его.
##
## Само окно ничего не решает и не показывает от себя: сообщение уходит в NetChat, тот —
## хосту, и на экране появляется только то, что хост вернул.

## Размер окна, px при масштабе 1: лёжа — фразы в четыре колонки, на телефоне стоя — в
## две, зато крупнее (UI подбирает масштаб по design_size, как у остальных окон).
const W: float = 700.0
const H: float = 460.0
const W_PORTRAIT: float = 400.0
const H_PORTRAIT: float = 700.0
const TOP: float = 10.0
const PHRASE_H: float = 40.0
const PHRASE_H_PORTRAIT: float = 48.0
const RECENT: int = 3
## Сколько ников помещается в строке «Не слушаешь».
const MUTED_SHOWN: int = 4
const C_BG: Color = Color(0.05, 0.06, 0.10, 0.97)
const C_DIM: Color = Color(0.66, 0.72, 0.82)
const C_WARN: Color = Color(1.0, 0.8, 0.55)

var plate: PanelContainer
var title_hint: Label
var close_button: Button
var text_row: HBoxContainer
var text_edit: LineEdit
var send_button: Button
var text_note: Label
var phrase_grid: GridContainer
var phrase_buttons: Array = []
var recent_rows: Array = []      ## [{row, label, mute, report}]
var muted_row: HBoxContainer
## Причины жалобы — на месте готовых фраз, пока игрок выбирает.
var report_box: VBoxContainer
var report_label: Label
var report_grid: GridContainer
var report_buttons: Array = []

var _serial: int = -1
## Сообщение, на которое жалуются ({} — жалобы сейчас нет).
var _report_msg: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = MainMenu.make_theme()
	_build()
	visible = false
	set_process(false)
	resized.connect(_place)


func open() -> void:
	if visible:
		return
	visible = true
	set_process(true)
	_serial = -1
	text_edit.text = ""
	_report_cancel()
	refresh()
	_place()
	if text_row.visible and not UI.touch_on:
		text_edit.grab_focus()      # на телефоне клавиатуру поднимает тап по строке
	elif not phrase_buttons.is_empty():
		(phrase_buttons[0] as Button).grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	set_process(false)
	text_edit.release_focus()
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()


func _process(_delta: float) -> void:
	var chat: NetChat = NetChat.instance
	if chat == null or NetChat.closed_reason() != "" or _end_screen_keys():
		close()                     # сессия кончилась, чат выключили или пришёл экран финала
		return
	if chat.serial != _serial:
		refresh()


## Привести окно к режиму чата и последним сообщениям.
func refresh() -> void:
	var chat: NetChat = NetChat.instance
	var why: String = NetChat.text_closed_reason()
	# Свой текст закрылся на ходу (кот-цензор отдыхает, NetChat.resting): строка ввода уходит,
	# клавиатура — к фразам.
	var typing_was: bool = text_edit.has_focus()
	text_row.visible = why == ""
	text_note.visible = why != ""
	text_note.text = tr(why) + tr(". Выбери фразу:") if why != "" else ""
	title_hint.text = "" if UI.touch_on else (tr("Enter — отправить   Esc — закрыть") if why == "" else tr("Esc — закрыть"))
	if typing_was and not text_row.visible and visible and not phrase_buttons.is_empty():
		(phrase_buttons[0] as Button).grab_focus()
	if chat == null:
		return
	_serial = chat.serial
	var from: int = maxi(0, chat.history.size() - RECENT)
	for i in RECENT:
		var slot: Dictionary = recent_rows[i]
		var at: int = from + i
		var row: HBoxContainer = slot["row"]
		row.visible = at < chat.history.size()
		if not row.visible:
			continue
		var msg: Dictionary = chat.history[at]
		var label: Label = slot["label"]
		# Сосед по миру (слот −1): имя из файла мира — на языке игрока; ник игрока — как есть.
		var who: String = WorldPack.shown(String(msg["nick"])) if int(msg["slot"]) < 0 else String(msg["nick"])
		label.text = "%s: %s" % [who, msg["text"]]
		label.add_theme_color_override("font_color", NetChat.C_OWN if bool(msg["own"]) else NetChat.C_CHAT)
		var mute: Button = slot["mute"]
		mute.visible = not bool(msg["own"])
		# Подпись кнопки — ключ: надпись переводит движок (и при смене языка).
		mute.text = "слушать" if chat.is_muted(String(msg["nick"]), String(msg.get("tag", ""))) else "не слушать"   # i18n: таблица
		mute.set_meta("nick", String(msg["nick"]))
		mute.set_meta("tag", String(msg.get("tag", "")))
		# Пожаловаться можно на игрока; сосед по миру (слот −1) говорит фразами своего файла.
		var report: Button = slot["report"]
		report.visible = not bool(msg["own"]) and int(msg["slot"]) >= 0
		report.set_meta("msg", msg)
	# Кого не слушаем: его сообщений в окне больше нет, вернуть можно только отсюда.
	for old in muted_row.get_children().slice(1):
		muted_row.remove_child(old)
		old.queue_free()
	var names: PackedStringArray = chat.muted_names()
	muted_row.visible = not names.is_empty()
	for nick in names.slice(0, MUTED_SHOWN):
		var back: Button = _button("%s ×" % nick, 14)
		back.custom_minimum_size = Vector2(0, 30)
		back.set_meta("nick", String(nick))
		back.pressed.connect(_on_mute.bind(back))
		muted_row.add_child(back)


## Сказать готовую фразу номер i и закрыть окно.
func say_phrase(i: int) -> void:
	if NetChat.instance != null:
		NetChat.instance.say_phrase(i)
	close()


## Отправить строку своего текста и закрыть окно. Пустая строка — просто закрыть.
func send_text() -> void:
	var txt: String = text_edit.text
	text_edit.text = ""
	if NetChat.instance != null and ChatFilter.tidy(txt) != "":
		NetChat.instance.say_text(txt)
	close()


func _on_mute(button: Button) -> void:
	var chat: NetChat = NetChat.instance
	if chat == null:
		return
	var nick: String = String(button.get_meta("nick", ""))
	var now_muted: bool = chat.toggle_mute(nick, String(button.get_meta("tag", "")))
	Game.notify((tr("Больше не слушаем: %s") if now_muted else tr("Снова слушаем: %s")) % nick, C_WARN)
	refresh()


## «Жалоба» у сообщения: на месте готовых фраз встают причины.
func _on_report(button: Button) -> void:
	var msg = button.get_meta("msg", {})
	if not (msg is Dictionary) or (msg as Dictionary).is_empty():
		return
	_report_msg = msg
	report_label.text = tr("Жалоба на игрока %s. Что случилось?") % String(msg["nick"])
	phrase_grid.visible = false
	report_box.visible = true
	(report_buttons[0] as Button).grab_focus()


## Причина выбрана: жалоба уходит хосту, этого игрока больше не слушаем, окно закрывается.
func report_reason(reason: int) -> void:
	var chat: NetChat = NetChat.instance
	if chat != null and not _report_msg.is_empty():
		chat.report(_report_msg, reason)
		Game.notify(tr("Больше не слушаем: %s") % String(_report_msg["nick"]), C_WARN)
	_report_cancel()
	close()


func _report_cancel() -> void:
	_report_msg = {}
	report_box.visible = false
	phrase_grid.visible = true


## Тап мимо окна закрывает его (как «×»).
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		close()
		accept_event()


## Экран финала с клавишами (R, Enter, пробел — EndScreen._input): буквы в строке чата
## перезапускали бы забег. Смерть в сети клавиш не слушает — чат при ней остаётся.
func _end_screen_keys() -> bool:
	var sc: Node = get_tree().current_scene
	var es: Node = sc.get("end_screen") as Node if sc != null else null
	return es != null and is_instance_valid(es) and bool(es.get("visible")) and es.get("net_death") != true


# ------------------------------------------------------------------ ВЁРСТКА

## Телефон стоя: окно узкое, фразы в две колонки.
func portrait() -> bool:
	return UI.touch_portrait(get_viewport().get_visible_rect().size)


## Размер окна при масштабе 1 — по нему UI подбирает масштаб, чтобы окно влезло.
func design_size() -> Vector2:
	return Vector2(W_PORTRAIT, H_PORTRAIT) if portrait() else Vector2(W, H)


func _place() -> void:
	if plate == null:
		return
	var tall: bool = portrait()
	var w: float = W_PORTRAIT if tall else W
	var cols: int = 2 if tall else 4
	phrase_grid.columns = cols
	var cell_w: float = (w - 28.0 - 6.0 * float(cols - 1)) / float(cols)
	for b in phrase_buttons:
		(b as Button).custom_minimum_size = Vector2(cell_w, PHRASE_H_PORTRAIT if tall else PHRASE_H)
	# Причины жалобы длиннее фраз: им — вдвое более широкие кнопки, надпись не режется.
	var reason_cols: int = 1 if tall else 2
	report_grid.columns = reason_cols
	var reason_w: float = (w - 28.0 - 6.0 * float(reason_cols - 1)) / float(reason_cols)
	for b in report_buttons:
		(b as Button).custom_minimum_size = Vector2(reason_w, PHRASE_H_PORTRAIT if tall else PHRASE_H)
	plate.custom_minimum_size = Vector2(w, 0)
	plate.size = Vector2(w, 0)
	plate.position = Vector2((size.x - w) * 0.5, TOP)


func _build() -> void:
	plate = PanelContainer.new()
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = C_BG
	box.border_color = Color(MainMenu.ACCENT, 0.4)
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	box.content_margin_left = 14.0
	box.content_margin_right = 14.0
	box.content_margin_top = 8.0
	box.content_margin_bottom = 10.0
	plate.add_theme_stylebox_override("panel", box)
	plate.mouse_filter = Control.MOUSE_FILTER_STOP
	plate.custom_minimum_size = Vector2(W, 0)
	add_child(plate)
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	plate.add_child(page)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	page.add_child(head)
	var title: Label = MainMenu.make_label("Чат", 22, MainMenu.ACCENT)   # i18n: таблица — надпись переводит движок
	head.add_child(title)
	title_hint = MainMenu.make_label("", 14, C_DIM)
	title_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(title_hint)
	close_button = _button("×", 22)
	close_button.custom_minimum_size = Vector2(44, 36)
	close_button.pressed.connect(close)
	head.add_child(close_button)

	text_row = HBoxContainer.new()
	text_row.add_theme_constant_override("separation", 8)
	page.add_child(text_row)
	text_edit = LineEdit.new()
	text_edit.max_length = ChatFilter.MAX_LEN
	text_edit.placeholder_text = "Напиши друзьям…"
	text_edit.custom_minimum_size = Vector2(0, 44)
	text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_edit.add_theme_font_size_override("font_size", 18)
	text_edit.context_menu_enabled = false
	text_edit.text_submitted.connect(func(_t: String) -> void: send_text())
	text_row.add_child(text_edit)
	send_button = _button("Отправить", 18)   # i18n: таблица — надпись переводит движок
	send_button.custom_minimum_size = Vector2(130, 44)
	send_button.pressed.connect(send_text)
	text_row.add_child(send_button)
	text_note = MainMenu.make_label("", 16, C_WARN)
	text_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(text_note)

	phrase_grid = GridContainer.new()
	phrase_grid.columns = 4
	phrase_grid.add_theme_constant_override("h_separation", 6)
	phrase_grid.add_theme_constant_override("v_separation", 6)
	page.add_child(phrase_grid)
	for i in ChatRules.PHRASES.size():
		var b: Button = _button(ChatRules.PHRASES[i], 16)   # фраза — ключ: надпись кнопки переводит движок
		b.clip_text = true
		b.pressed.connect(say_phrase.bind(i))
		phrase_grid.add_child(b)
		phrase_buttons.append(b)

	# Причины жалобы: встают на место фраз, пока игрок выбирает (_on_report).
	report_box = VBoxContainer.new()
	report_box.add_theme_constant_override("separation", 8)
	report_box.visible = false
	page.add_child(report_box)
	report_label = MainMenu.make_label("", 16, C_WARN)
	report_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	report_box.add_child(report_label)
	report_grid = GridContainer.new()
	report_grid.columns = 2
	report_grid.add_theme_constant_override("h_separation", 6)
	report_grid.add_theme_constant_override("v_separation", 6)
	report_box.add_child(report_grid)
	for i in ChatRules.REPORT_LABELS.size():
		var reason: Button = _button(ChatRules.REPORT_LABELS[i], 16)   # причина — ключ: надпись переводит движок
		reason.clip_text = true
		reason.pressed.connect(report_reason.bind(i))
		report_grid.add_child(reason)
		report_buttons.append(reason)
	var cancel: Button = _button("Не жаловаться", 14)   # i18n: таблица — надпись переводит движок
	cancel.custom_minimum_size = Vector2(0, 34)
	cancel.pressed.connect(_report_cancel)
	report_box.add_child(cancel)

	for i in RECENT:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		page.add_child(row)
		var label: Label = MainMenu.make_label("", 15, NetChat.C_CHAT)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.clip_text = true
		row.add_child(label)
		var mute: Button = _button("не слушать", 14)   # i18n: таблица — надпись переводит движок
		mute.custom_minimum_size = Vector2(112, 30)
		mute.pressed.connect(_on_mute.bind(mute))
		row.add_child(mute)
		var report: Button = _button("жалоба", 14)   # i18n: таблица — надпись переводит движок
		report.custom_minimum_size = Vector2(84, 30)
		report.pressed.connect(_on_report.bind(report))
		row.add_child(report)
		row.visible = false
		recent_rows.append({"row": row, "label": label, "mute": mute, "report": report})
	muted_row = HBoxContainer.new()
	muted_row.add_theme_constant_override("separation", 8)
	muted_row.visible = false
	page.add_child(muted_row)
	muted_row.add_child(MainMenu.make_label("Не слушаешь:", 14, C_DIM))   # i18n: таблица — надпись переводит движок


func _button(text: String, font_size: int) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", font_size)
	b.focus_mode = Control.FOCUS_ALL
	return b
