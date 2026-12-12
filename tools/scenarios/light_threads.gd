extends ScenarioBase
## Нитки света за лепестки (docs/light-flower.md, ADR-018 § 4.9, этап Ц2в, #942): краски ателье.
##  * нитка — номер цвета луча лепестка; красная зажигает красный и оранжевый палитры, белая —
##    белый и серый; чёрный и коричневый светятся только с радужной; нитка стоит 6 лепестков,
##    радужная — 9, все восемь — 51;
##  * полоски рисунка несут свечение: без ниток — никакого, с красной — красные клетки, с
##    радужной — весь рисунок; цвет нитки рисуется ярче ровно во столько, во сколько мир затемнён;
##  * сорвал лепестки с цветка — сказано, сколько их уже есть на нитку, а когда хватает — что с
##    ними сделать; нитка уже вшита — о ней молчат;
##  * лепестков мало — плашка и слова говорят, сколько нужно и сколько есть; ничего не потрачено;
##  * лепестков хватает (двумя стопками в рюкзаке): первое нажатие спрашивает, второе вшивает —
##    шесть лепестков ушли, нитка в профиле, рисунок на герое светится, рыбки не тронуты;
##  * та же нитка второй раз не вшивается, лепестки целы; плашка о нитке больше не говорит;
##  * вопрос живёт пять секунд: опоздал — спросит заново;
##  * курсор далеко от героя — нитка вшивается всё равно, «Далеко» не говорят;
##  * радужная: восьми лепестков мало, девять — весь рисунок переливается;
##  * нашивки нет или на ней нет цветов нитки — сказано, где их вышить;
##  * в мастерской нитки не вшивают; на телефоне плашка называет режим «строить», а не кнопку
##    мыши, и два тапа по клетке рядом вшивают нитку так же, как два нажатия правой кнопки;
##  * двойник носит рисунок вместе со свечением; описание лепестков и шаги говорят про нитку.

## Ряд стенда в небе: над ним пусто, под ним — полка.
const ROW: int = 30

var _x0: int = 0
var _hud: HUD = null
var _fish0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_hud = UI.hud
	Game.time_of_day = 0.30
	_x0 = World.W / 2 + 60
	clear_cells(Vector2i(_x0 - 6, ROW - 6), Vector2i(_x0 + 6, ROW + 3))
	for x in range(_x0 - 6, _x0 + 7):
		World.set_tile(x, ROW + 1, IDs.T.STONE)
	stand_at_cell(Vector2i(_x0, ROW))
	# Профиль проверки — свой файл процесса (TestEnv): ниток и нашивки в нём нет.
	var light0: int = Atelier.read_light()
	var chest0: PackedByteArray = Atelier.read()
	var net_light0 = Net.local_profile.get("light")
	Atelier.write_light(0)
	Atelier.write(_heart())
	_fish0 = Profile.read_fish()
	player.threads = 0
	player.set_chest(_heart())
	_clear_petals()
	select_empty_slot()
	aim(_near())
	await wait(0.3)
	_data()
	await _harvest()
	await _short()
	await _sewn()
	await _late()
	await _far()
	await _rainbow()
	await _tips()
	await _workshop()
	await _phone()
	await _doppel()
	_words()
	ok("рыбки не тронуты: нитки света не стоят рыбок и не дают их", Profile.read_fish() == _fish0,
			"было %d, стало %d" % [_fish0, Profile.read_fish()])
	# Убрать за собой: профиль процесса общий у сценариев одного прогона.
	Atelier.write_light(light0)
	Atelier.write(chest0)
	if net_light0 == null:
		Net.local_profile.erase("light")
	else:
		Net.local_profile["light"] = net_light0
	player.threads = 0
	player.set_chest(PackedByteArray())
	_clear_petals()
	clear_input()
	clear_cells(Vector2i(_x0 - 6, ROW - 6), Vector2i(_x0 + 6, ROW + 3))
	player.invuln = 0.0
	finish()


func _heart() -> PackedByteArray:
	var cells: PackedByteArray = Atelier.blank()
	var rows: Array = [".XX..XX.", "XWXXXXXX", "XXXXXXXX", ".XXXXXX.", "..XXXX..", "...XX...", "........"]
	for y in rows.size():
		for x in Atelier.W:
			var ch: String = String(rows[y])[x]
			cells[y * Atelier.W + x] = 4 if ch == "X" else (1 if ch == "W" else 0)
	return cells


## Точка рядом с героем: свободная клетка, до которой он дотягивается.
func _near() -> Vector2:
	return World.cell_to_world(Vector2i(_x0 + 1, ROW - 1))


func _clear_petals() -> void:
	for id in range(IDs.I.PETAL_R, IDs.I.PETAL_W + 1):
		player.inv.remove_id(id, player.inv.count_of(id))
	player.inv.remove_id(IDs.I.PETAL_RAINBOW, player.inv.count_of(IDs.I.PETAL_RAINBOW))


## Лепестки item в лапу: n штук в свободную ячейку хотбара.
func _take(item: int, n: int) -> void:
	_clear_petals()
	player.inv.add(item, n)
	player.inv.selected = slot_of(item)


## Нажатие правой кнопки, как у человека: нажал и отпустил.
func _rmb(at: Vector2) -> void:
	aim(at)
	await wait(0.05)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.25)


## Что сейчас в ленте — для подписи к проваленной проверке.
func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in _hud.notes:
		out.append("«%s»" % String(n.get("text", "")))
	return " ".join(out)


## Свечение полосок цвета color в рисунке героя: Atelier.Glow, −1 — таких полосок нет, −2 — разное.
func _glow_of(color: int) -> int:
	var seen: int = -1
	for run in player._chest_runs:
		if int(run[3]) != color:
			continue
		if seen == -1:
			seen = int(run[4])
		elif seen != int(run[4]):
			return -2
	return seen


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var red: int = Atelier.light_bit(1)
	ok("нитка — номер цвета луча лепестка: красный лепесток — нитка 1, белый — 7, радужный — 8",
			LightThreads.kind_of(IDs.I.PETAL_R) == 1 and LightThreads.kind_of(IDs.I.PETAL_W) == 7
			and LightThreads.kind_of(IDs.I.PETAL_RAINBOW) == Atelier.LIGHT_RAINBOW and LightThreads.kind_of(IDs.I.STONE) == 0
			and LightThreads.petal(4) == IDs.I.PETAL_B and LightThreads.petal(8) == IDs.I.PETAL_RAINBOW)
	ok("красная нитка зажигает красный и оранжевый, белая — белый и серый; чёрный и коричневый — только радужная",
			Atelier.lit_colors(red) == (1 << 4 | 1 << 5) and Atelier.lit_colors(Atelier.light_bit(7)) == (1 << 1 | 1 << 3)
			and Atelier.light_of_color(2) == 0 and Atelier.light_of_color(14) == 0
			and Atelier.lit_colors(Atelier.light_bit(8)) == 0xFFFE, "красная %x" % Atelier.lit_colors(red))
	var owners: Dictionary = {}
	var doubles: int = 0
	for kind in range(1, Atelier.LIGHT_KINDS):
		for c in Atelier.LIGHT_COLORS[kind]:
			if owners.has(int(c)):
				doubles += 1
			owners[int(c)] = kind
	ok("тринадцать цветов палитры разобраны по семи ниткам, ни один — дважды", owners.size() == 13 and doubles == 0,
			"цветов %d, повторов %d" % [owners.size(), doubles])
	ok("цена: нитка — 6 лепестков, радужная — 9, все восемь — 51", LightThreads.price(1) == 6 and LightThreads.price(7) == 6
			and LightThreads.price(8) == 9 and LightThreads.price_all() == 51, "все %d" % LightThreads.price_all())
	var heart: PackedByteArray = _heart()
	var plain: Array = Atelier.runs(heart)
	var lit: Array = Atelier.runs(heart, red)
	var shimmer: Array = Atelier.runs(heart, red | Atelier.light_bit(8))
	var plain_ok: bool = true
	var lit_ok: bool = true
	var shimmer_ok: bool = true
	for i in plain.size():
		plain_ok = plain_ok and int(plain[i][4]) == Atelier.Glow.NONE
		lit_ok = lit_ok and int(lit[i][4]) == (Atelier.Glow.LIT if int(lit[i][3]) == 4 else Atelier.Glow.NONE)
		shimmer_ok = shimmer_ok and int(shimmer[i][4]) == Atelier.Glow.RAINBOW
	ok("полоски рисунка несут свечение: без ниток — никакого, с красной — красные клетки, с радужной — все",
			plain_ok and lit_ok and shimmer_ok and plain.size() == lit.size() and not plain.is_empty())
	var night: Color = SkyBackdrop.AMB_NIGHT
	var col: Color = Atelier.PALETTE[4]
	var up: Color = Atelier.unlit(col, night)
	ok("цвет нитки рисуется ярче ровно во столько, во сколько ночь затемняет мир: на экране он прежний",
			up.r > 1.0 and is_equal_approx(up.r * night.r, col.r) and is_equal_approx(up.g * night.g, col.g)
			and is_equal_approx(up.b * night.b, col.b) and Atelier.unlit(col, Color.WHITE) == col, "×%.2f" % (up.r / col.r))
	var a: Color = Atelier.rainbow_color(col, 0, 0, 0.0)
	var b: Color = Atelier.rainbow_color(col, 5, 3, 0.0)
	var later: Color = Atelier.rainbow_color(col, 0, 0, 1.5)
	ok("радужная нитка: у соседних клеток разный оттенок, и он бежит со временем; своего цвета — больше половины",
			a != b and a != later and Atelier.RAINBOW_MIX < 0.5)
	ok("маска ниток: чужие биты отбрасываются, счёт верен", Atelier.light_clean(0x1FF) == 0xFF
			and Atelier.light_count(0b10000101) == 3 and Atelier.light_bit(0) == 0 and Atelier.light_bit(9) == 0)


# ------------------------------------------------------------------ СОРВАЛ ЛЕПЕСТКИ

## Раскрыть росток красным цветком и сорвать лепестки: E рядом с ним.
func _pick(bud: LightBud) -> void:
	bud.beam_receive(Beams.R)
	bud.shine(100000.0)
	bud.seen = true
	_hud.clear_notes()
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.3)


func _harvest() -> void:
	_clear_petals()
	var cell: Vector2i = Vector2i(_x0 + 2, ROW)
	World.set_tile(cell.x, cell.y + 1, IDs.T.GRASS)
	var bud: LightBud = put_machine("LightBud", cell, 0) as LightBud
	if bud == null:
		ok("росток света встал", false)
		return
	bud.stamp(player)
	select_empty_slot()
	stand_at_cell(cell + Vector2i(-1, 0))
	aim(World.cell_to_world(cell))
	await wait(0.3)
	await _pick(bud)
	ok("сорвал три красных лепестка — сказано, сколько их уже есть на нитку света",
			note_has("На красную нитку света: 3 из 6 лепестков.") and player.inv.count_of(IDs.I.PETAL_R) == 3, _notes())
	await _pick(bud)
	ok("сорвал ещё три — сказано, что лепестков хватает и что с ними сделать",
			note_has("Лепестков хватает на красную нитку света: возьми их в лапу и поставь, как блок.")
			and player.inv.count_of(IDs.I.PETAL_R) == 6, _notes())
	player.threads = Atelier.light_bit(1)
	await _pick(bud)
	ok("красная нитка уже вшита — о ней молчат: лепесткам остаётся фонарик", note_has("Сорвано") and not note_has("нитку света")
			and player.inv.count_of(IDs.I.PETAL_R) == 9, _notes())
	player.threads = 0
	_clear_petals()
	remove_machine(cell)
	World.set_tile(cell.x, cell.y + 1, IDs.T.STONE)
	stand_at_cell(Vector2i(_x0, ROW))
	select_empty_slot()
	aim(_near())
	await wait(0.2)


# ------------------------------------------------------------------ МАЛО ЛЕПЕСТКОВ

func _short() -> void:
	_take(IDs.I.PETAL_R, 4)
	aim(_near())
	await wait(0.5)
	ok("четыре красных лепестка в лапе: плашка говорит, сколько нужно и сколько есть",
			_hud.hint_text == "Нитка света: нужно 6 красных лепестков, у тебя 4", "«%s»" % _hud.hint_text)
	_hud.clear_notes()
	await _rmb(_near())
	ok("без шести лепестков нитку не взять — и сказано, чего не хватает",
			note_has("На красную нитку света нужно 6 красных лепестков, а у тебя 4") and player.threads == 0
			and Atelier.read_light() == 0 and player.inv.count_of(IDs.I.PETAL_R) == 4 and player.threads_sewn == 0,
			"лепестков %d, ниток %d" % [player.inv.count_of(IDs.I.PETAL_R), player.threads])
	ok("рисунок на герое без ниток не светится", _glow_of(4) == Atelier.Glow.NONE and player.chest_light == 0)


# ------------------------------------------------------------------ ВШИТА

func _sewn() -> void:
	# Семь лепестков двумя стопками: четыре в лапе, три — в рюкзаке.
	_take(IDs.I.PETAL_R, 4)
	var spare: int = -1
	for i in range(player.inv.hotbar_size, player.inv.slots.size()):
		if player.inv.slots[i].is_empty():
			spare = i
			break
	if spare >= 0:
		player.inv.slots[spare] = ItemStack.new(IDs.I.PETAL_R, 3)
	aim(_near())
	await wait(0.5)
	ok("семь лепестков двумя стопками — плашка зовёт вшить нитку", spare >= 0
			and _hud.hint_text == "ПКМ — вшить красную нитку света (6 лепестков)", "«%s»" % _hud.hint_text)
	_hud.clear_notes()
	await _rmb(_near())
	ok("первое нажатие спрашивает и ничего не тратит", note_has("Вшить в нашивку красную нитку света? Уйдут 6 красных лепестков")
			and note_has("красный и оранжевый") and note_has("Повтори — и нитка твоя")
			and player.inv.count_of(IDs.I.PETAL_R) == 7 and player.threads == 0,
			"лепестков %d" % player.inv.count_of(IDs.I.PETAL_R))
	_hud.clear_notes()
	await _rmb(_near())
	ok("второе нажатие вшивает: шесть лепестков из двух стопок потрачены, нитка — в профиле",
			player.inv.count_of(IDs.I.PETAL_R) == 1 and Atelier.light_has(player.threads, 1) and Atelier.read_light() == 1
			and player.threads_sewn == 1 and int(Net.local_profile.get("light", 0)) == 1,
			"лепестков %d, ниток %d, в профиле %d" % [player.inv.count_of(IDs.I.PETAL_R), player.threads, Atelier.read_light()])
	ok("сказано, что светится и сколько ниток собрано; про ателье — молчок: рисунок с этим цветом уже есть",
			note_has("Красная нитка света — твоя! В темноте на нашивке светится: красный и оранжевый.")
			and note_has("Ниток света: 1 из 8.") and not note_has("ателье"))
	ok("рисунок на герое засветился: красные клетки светятся, белая — нет", player.chest_light == 1
			and _glow_of(4) == Atelier.Glow.LIT and _glow_of(1) == Atelier.Glow.NONE)
	await wait(0.4)
	ok("нитка вшита — плашка о ней больше не говорит", _hud.hint_text == "", "«%s»" % _hud.hint_text)
	# Шесть лепестков ушли из лапы и рюкзака — последний остался в рюкзаке: снова в лапу.
	ok("после нитки лапа пуста: стопка в лапе тратится первой", player.inv.selected_stack().is_empty())
	_take(IDs.I.PETAL_R, 1)
	_hud.clear_notes()
	await _rmb(_near())
	ok("та же нитка второй раз не вшивается: лепесток цел", note_has("Красная нитка света у тебя уже есть — лепестки целы")
			and player.inv.count_of(IDs.I.PETAL_R) == 1 and player.threads_sewn == 1 and Atelier.read_light() == 1,
			"лепестков %d; %s" % [player.inv.count_of(IDs.I.PETAL_R), _notes()])
	ok("нитка, записанная дважды, в профиле одна: вторая запись ничего не меняет", not Atelier.grant_light(1)
			and Atelier.read_light() == 1 and Atelier.read() == _heart())


# ------------------------------------------------------------------ ОПОЗДАЛ С ПОВТОРОМ

func _late() -> void:
	_take(IDs.I.PETAL_B, 6)
	_hud.clear_notes()
	await _rmb(_near())
	var asked: bool = note_has("Вшить в нашивку синюю нитку света")
	await wait(Balance.LIGHT_THREAD_CONFIRM + 0.4)
	_hud.clear_notes()
	await _rmb(_near())
	ok("повтор позже пяти секунд — не согласие: спросили заново, лепестки целы", asked
			and note_has("Вшить в нашивку синюю нитку света") and player.inv.count_of(IDs.I.PETAL_B) == 6
			and not Atelier.light_has(player.threads, 4))
	_hud.clear_notes()
	await _rmb(_near())
	ok("повтор вовремя — синяя нитка вшита: теперь их две", Atelier.light_has(player.threads, 4)
			and player.inv.count_of(IDs.I.PETAL_B) == 0 and Atelier.read_light() == 0b1001 and note_has("Ниток света: 2 из 8."))


# ------------------------------------------------------------------ КУРСОР ДАЛЕКО

func _far() -> void:
	_take(IDs.I.PETAL_W, 6)
	var far: Vector2 = player.global_position + Vector2(Player.REACH * 3.0, -40.0)
	_hud.clear_notes()
	await _rmb(far)
	var asked: bool = note_has("Вшить в нашивку белую нитку света") and not note_has(Player.DENY_FAR)
	await _rmb(far)
	ok("курсор далеко от героя: нитку вшивают всё равно, «Далеко» не говорят", asked
			and Atelier.light_has(player.threads, 7) and player.inv.count_of(IDs.I.PETAL_W) == 0
			and _glow_of(1) == Atelier.Glow.LIT, "ниток %d" % player.threads)
	# Не лепесток в лапе и курсор далеко — как раньше: «Далеко».
	_clear_petals()
	var stones: int = player.inv.count_of(IDs.I.STONE)
	player.inv.add(IDs.I.STONE, 1)
	player.inv.selected = slot_of(IDs.I.STONE)
	_hud.clear_notes()
	await _rmb(far)
	ok("камень в лапе и курсор далеко — по-прежнему «Далеко»", note_has(Player.DENY_FAR)
			and player.inv.count_of(IDs.I.STONE) == stones + 1, "камней %d; %s" % [player.inv.count_of(IDs.I.STONE), _notes()])
	player.inv.remove_id(IDs.I.STONE, 1)


# ------------------------------------------------------------------ РАДУЖНАЯ

func _rainbow() -> void:
	_take(IDs.I.PETAL_RAINBOW, 8)
	aim(_near())
	await wait(0.5)
	var hint_short: String = _hud.hint_text
	_hud.clear_notes()
	await _rmb(_near())
	ok("радужная стоит девять: восьми лепестков мало — сказано в плашке и словами",
			hint_short == "Нитка света: нужно 9 радужных лепестков, у тебя 8"
			and note_has("На радужную нитку света нужно 9 радужных лепестков, а у тебя 8")
			and player.inv.count_of(IDs.I.PETAL_RAINBOW) == 8, "«%s»" % hint_short)
	_take(IDs.I.PETAL_RAINBOW, 9)
	_hud.clear_notes()
	await _rmb(_near())
	var asked: bool = note_has("Вшить в нашивку радужную нитку света? Уйдут 9 радужных лепестков")
	_hud.clear_notes()
	await _rmb(_near())
	ok("девять радужных лепестков: спросили, вшили — весь рисунок переливается", asked
			and Atelier.light_has(player.threads, 8) and player.inv.count_of(IDs.I.PETAL_RAINBOW) == 0
			and _glow_of(4) == Atelier.Glow.RAINBOW and _glow_of(1) == Atelier.Glow.RAINBOW
			and note_has("Радужная нитка света — твоя! Весь рисунок на нашивке светится в темноте и переливается.")
			and note_has("Ниток света: 4 из 8."), "ниток %d" % player.threads)


# ------------------------------------------------------------------ ГДЕ ВЫШИТЬ

func _tips() -> void:
	# Жёлтая нитка: на сердечке жёлтого нет.
	_take(IDs.I.PETAL_Y, 6)
	_hud.clear_notes()
	await _rmb(_near())
	await _rmb(_near())
	ok("на нашивке нет цветов нитки — сказано, где ими вышить", Atelier.light_has(player.threads, 3)
			and note_has("На твоей нашивке таких цветов пока нет — вышей ими в ателье (главное меню)."))
	# Зелёная нитка: нашивки в профиле нет совсем.
	Atelier.write(Atelier.blank())
	_take(IDs.I.PETAL_G, 6)
	_hud.clear_notes()
	await _rmb(_near())
	await _rmb(_near())
	ok("нашивка не вышита — сказано, что её вышивают в ателье", Atelier.light_has(player.threads, 2)
			and note_has("Вышей нашивку в ателье (главное меню) — и она засветится.") and Atelier.read_light() == 0b11001111,
			"в профиле %d" % Atelier.read_light())
	Atelier.write(_heart())


# ------------------------------------------------------------------ МАСТЕРСКАЯ И ТЕЛЕФОН

func _workshop() -> void:
	_take(IDs.I.PETAL_M, 6)
	var creative0: bool = Game.creative
	Game.creative = true
	_hud.clear_notes()
	await _rmb(_near())
	await _rmb(_near())
	Game.creative = creative0
	ok("в мастерской нитки не вшивают: лепестки целы, профиль не тронут", note_has("Нитки света вшивают в настоящей игре")
			and player.inv.count_of(IDs.I.PETAL_M) == 6 and not Atelier.light_has(player.threads, 5)
			and not Atelier.light_has(Atelier.read_light(), 5))
	var pc: String = LightThreads.hint(5, player.threads, 6)
	var phone: String = LightThreads.hint(5, player.threads, 6, true)
	ok("на телефоне плашка называет режим «строить», а не кнопку мыши — и на плашке телефона строка цела",
			pc == "ПКМ — вшить пурпурную нитку света (6 лепестков)"
			and phone == "Режим «строить» и тап — вшить пурпурную нитку света" and _hud._touch_hint(phone) == phone
			and _hud._touch_hint(LightThreads.hint(5, player.threads, 4, true)) == "Нитка света: нужно 6 пурпурных лепестков, у тебя 4",
			"«%s» → «%s»" % [pc, phone])
	# Плашка над хотбаром на компьютере не шире 600 px (тексту — 584): подсказки ниток влезают целиком.
	var cut: PackedStringArray = PackedStringArray()
	var widest: float = 0.0
	for kind in range(1, Atelier.LIGHT_KINDS + 1):
		for text in [LightThreads.hint(kind, 0, 99), LightThreads.hint(kind, 0, 0), LightThreads.hint(kind, 0, 99, true)]:
			widest = maxf(widest, _hud._tw(String(text), UI.FONT["body"]))
			if _hud._fit_text(String(text), UI.FONT["body"], 584.0) != String(text):
				cut.append(String(text))
	ok("подсказки всех восьми ниток влезают в плашку над хотбаром", cut.is_empty() and widest > 100.0,
			"самая широкая %d px; обрезано: %s" % [int(widest), " | ".join(cut)])
	_clear_petals()


# ------------------------------------------------------------------ ТЕЛЕФОН

## Телефон: лепестки в лапе, режим «строить», тап по свободной клетке рядом — тот же путь, что
## у правой кнопки мыши. Касания — настоящими событиями экрана, как в touch_build.
func _phone() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		ok("сенсорное управление на месте", false)
		return
	clear_input()   # шов сценария не перебивает ввод телефона
	tc.set_enabled(true)
	_take(IDs.I.PETAL_M, 6)
	tc.build_mode = true
	await wait(0.4)
	var cell: Vector2i = Vector2i(-1, -1)
	var origin: Vector2i = World.world_to_cell(player.global_position)
	for dy in range(-2, 1):
		for dx in range(1, 5):
			var c: Vector2i = origin + Vector2i(dx, dy)
			if cell.x < 0 and player.can_place_at(c) and World.cell_to_world(c).distance_to(player.global_position) <= Player.REACH:
				cell = c
	var at: Vector2 = get_viewport().get_canvas_transform() * World.cell_to_world(cell)
	var hinted: bool = await wait_until(func() -> bool:
		return _hud.hint_text == "Режим «строить» и тап — вшить пурпурную нитку света", 1.5)
	var hint_seen: String = _hud.hint_text
	_hud.clear_notes()
	touch_event(3, at, true)
	await wait(0.15)
	touch_event(3, at, false)
	await wait(0.5)
	var asked: bool = note_has("Вшить в нашивку пурпурную нитку света") and player.inv.count_of(IDs.I.PETAL_M) == 6
	touch_event(3, at, true)
	await wait(0.15)
	touch_event(3, at, false)
	await wait(0.5)
	ok("телефон: плашка зовёт в режим «строить»; тап по клетке рядом спрашивает, второй — вшивает", cell.x >= 0 and hinted
			and asked and Atelier.light_has(player.threads, 5) and player.inv.count_of(IDs.I.PETAL_M) == 0
			and World.get_tile_v(cell) == IDs.T.AIR, "плашка «%s»; %s" % [hint_seen, _notes()])
	tc.build_mode = false
	tc.set_enabled(false)
	_clear_petals()
	select_empty_slot()
	aim(_near())
	await wait(0.2)


# ------------------------------------------------------------------ ДВОЙНИК

func _doppel() -> void:
	var doppel: Node = spawn_phantom_at(player.global_position + Vector2(96.0, 0.0), "doppel")
	var copied: bool = false
	if doppel != null and doppel.has_method("_hero_layout"):
		await wait(0.2)
		var stitch: Array = doppel._hero_layout().get("stitch", [])
		copied = stitch == player._chest_runs and not stitch.is_empty() and int(stitch[0][4]) == Atelier.Glow.RAINBOW
		doppel.queue_free()
	ok("двойник носит рисунок вместе со свечением: по тёмной грудке его не отличить", copied)
	# Герой переоделся (вход в игру, список игроков): свечение — по ниткам, без них — никакого.
	player.set_chest(_heart(), Atelier.light_bit(1))
	var red_only: bool = _glow_of(4) == Atelier.Glow.LIT and _glow_of(1) == Atelier.Glow.NONE
	player.set_chest(_heart())
	ok("рисунок надевают с нитками и без: с красной светится красное, без ниток — ничего", red_only
			and _glow_of(4) == Atelier.Glow.NONE and player.chest_light == 0)
	player.set_chest(PackedByteArray(), 0xFF)
	ok("рисунка нет — и светиться нечему", player.chest_light == 0 and player._chest_runs.is_empty())
	player.set_chest(_heart(), player.threads)


# ------------------------------------------------------------------ СЛОВА

func _words() -> void:
	var short: bool = true
	var about_ok: bool = true
	for id in range(IDs.I.PETAL_R, IDs.I.PETAL_W + 1):
		about_ok = about_ok and ItemNotes.about(id).contains("нитки света")
		short = short and ItemNotes.about(id).length() <= ItemNotes.ABOUT_MAX
	about_ok = about_ok and ItemNotes.about(IDs.I.PETAL_RAINBOW).contains("радужной нитки")
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.PETAL_R)
	var steps_ok: bool = steps.size() == 3 and steps == ItemNotes.howto(IDs.I.PETAL_RAINBOW)
	for s in steps:
		steps_ok = steps_ok and s.length() <= ItemNotes.HOWTO_MAX and not s.contains("{")
	ok("описание каждого лепестка говорит про нитку света; шаги — как её вшить, с числами из баланса",
			about_ok and short and steps_ok and steps[1].contains("возьми 6 лепестков") and steps[2].contains("нужно 9 лепестков"),
			"; ".join(steps))
	ok("строка ателье: без ниток — где их взять, с нитками — какие есть",
			LightThreads.menu_line(0) == "Нитки света: пока нет. Вырасти цветок света — лепестки зажгут рисунок."
			and LightThreads.menu_line(0b101) == "Нитки света: 2 из 8 — красная, жёлтая."
			and LightThreads.menu_line(0xFF) == "Нитки света: все восемь — рисунок светится целиком и переливается.",
			LightThreads.menu_line(0b101))
