class_name MeowPiano
extends MachineBase
## Мяу-пианино (docs/logic.md, пакет 2): луч зажёгся — котик мяукает своей нотой.
## Нота — ПКМ по кругу: до, ре, ми, фа, соль, ля, си, до. Несколько пианино и кнопки —
## котячий синтезатор; с огоньком и рычагами — мелодия. E — сыграть ноту самому.
## Луч идёт сквозь пианино дальше (пакет 3): «пианино → задержка → пианино → …» — одна
## кнопка играет мелодию, а с мигалкой в начале она звучит сама по кругу.
## Луч каждый считает сам — по сети нота звучит у всех без пакетов; E — звук хоста всем.

const NOTES: Array[String] = ["ДО", "РЕ", "МИ", "ФА", "СОЛЬ", "ЛЯ", "СИ", "ДО"]   # i18n: таблица
const SEMI: Array[int] = [0, 2, 4, 5, 7, 9, 11, 12]

var lit: bool = false
var _lit_now: bool = false
var _was_lit: bool = false
## Сколько раз прозвучало (проверки).
var plays: int = 0
var _flash: float = 0.0


func _init() -> void:
	kind = "Piano"
	z_index = 3
	beam_passer = true
	beam_logic = true
	can_turn = true
	turn_steps = NOTES.size()


func beam_reset_inputs() -> void:
	lit = _lit_now
	_lit_now = false


func beam_pass(in_dir: int, color: int) -> Array:
	var c: int = color & 7
	if c == 0:
		return []
	_lit_now = true
	return [[in_dir & 7, c]]


## Нота звучит в такт логики (Beams.clock): луч зажёгся — на ближайшем такте. Так
## мелодия «пианино → задержка → пианино» идёт ровно, шаг в шаг с задержками, и у всех
## в сети на одном и том же такте.
func logic_step(_tick: int) -> void:
	if lit and not _was_lit:
		play()
	_was_lit = lit


func _process(delta: float) -> void:
	super(delta)
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 3.0)
		queue_redraw()


## Мяукнуть своей нотой (у себя). pitch — 2^(полутонов/12).
func play() -> void:
	plays += 1
	_flash = 1.0
	Sfx.play_at("cat_meow", global_position, -4.0, pow(2.0, float(SEMI[dir % SEMI.size()]) / 12.0))
	queue_redraw()


## E: сыграть самому. Хост — ещё и всем по сети (у прокси E считает хост).
func interact(p) -> void:
	play()
	if p is Player:
		p.reactions.sing()
	if is_instance_valid(Game.star_echo):
		Game.star_echo.piano_note(self, p)
	if Net.is_host():
		NetPlayers.send_sound(global_position, "cat_meow", -4.0, pow(2.0, float(SEMI[dir % SEMI.size()]) / 12.0))


## Луч горел и до сохранения: после загрузки это не вспышка (MachineBase.light_memory).
func light_memory() -> Dictionary:
	return {"lit": true} if lit else {}


func recall_light(d: Dictionary) -> void:
	lit = bool(d.get("lit", false))
	_lit_now = lit
	_was_lit = lit


## Нота (dir 0..7) — свой байт: в общем байте флагов MachineBase помещается только 0..3.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(dir & 7)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 1:
		return -1
	var d: int = int(b[o]) & 7
	if d != dir:
		dir = d
		queue_redraw()
	return o + 1


func logic_hint() -> String:
	var song := Game.star_song
	if song.color != 0 and is_instance_valid(Game.star_echo) and Game.star_echo.sings():
		if not song.words.is_empty():
			var melody := Game.star_echo.piano_tune(self)
			var notes := PackedStringArray()
			for mask in melody:
				notes.append(tr(NOTES[Herbarium.ORDER.find(mask)]))
			return tr("%s · ПКМ — нота · [E] «%s» — %s") % [
					tr(NOTES[dir % NOTES.size()]), StarEchoSong.title(melody), "-".join(notes)]
		return tr("%s · ПКМ — нота · [E] «%s» — %s × %d") % [
				tr(NOTES[dir % NOTES.size()]), StarEchoSong.name_for(song.color, song.beats),
				tr(NOTES[Herbarium.ORDER.find(song.color)]), song.beats]
	return tr("Нота %s · ПКМ — другая нота · [E] — сыграть") % tr(NOTES[dir % NOTES.size()])


func _draw() -> void:
	# Деревянный корпус и восемь клавиш; своя — подсвечена, звучит — вспыхивает.
	draw_rect(Rect2(-8.0, -6.0, 16.0, 14.0), C_FRAME)
	draw_rect(Rect2(-7.0, -5.0, 14.0, 12.0), Color("#8B5A2B"))
	for i in 8:
		var x: float = -7.0 + float(i) * 1.75
		var mine: bool = i == dir % 8
		var key: Color = Color("#F2F6FB")
		if mine:
			key = Color("#FFD86E").lerp(Color.WHITE, _flash * 0.6)
		draw_rect(Rect2(x, 0.0, 1.5, 7.0), key)
	for i in [0, 1, 3, 4, 5]:
		draw_rect(Rect2(-6.0 + float(i) * 1.75, 0.0, 1.0, 4.0), Color("#1B2330"))
	# Ушки котика на крышке и нотка.
	draw_rect(Rect2(-6.0, -8.0, 2.0, 2.0), C_FRAME)
	draw_rect(Rect2(4.0, -8.0, 2.0, 2.0), C_FRAME)
	draw_rect(Rect2(-1.0, -4.0, 1.0, 3.0), Color("#FFD86E") if lit or _flash > 0.0 else Color("#5E6B78"))
	draw_rect(Rect2(-1.0, -2.0, 2.0, 1.0), Color("#FFD86E") if lit or _flash > 0.0 else Color("#5E6B78"))
	if is_instance_valid(Game.star_echo):
		Game.star_echo.draw_piano(self)
