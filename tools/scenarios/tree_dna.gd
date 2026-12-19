extends ScenarioBase
## Дерево берёт ДНК посадившего (#950, запрос владельца: «когда ты садишь дерево, оно берёт
## твоё ДНК, пусть это будет пока нашивка, и дерево как-то растёт в зависимости от нашивки
## посадившего его»).
##  * ДНК читается с нашивки: цвета по убыванию, сколько вышито, рамка рисунка; пустая
##    нашивка — ДНК нет; чужое число — не ДНК;
##  * листва — шесть тонов от блика к тени вокруг главного цвета; крона любой ДНК остаётся в
##    пределах картинки дерева;
##  * котик с нашивкой сажает семечко — росток берёт его ДНК, об этом сказано;
##  * сменил нашивку — старое дерево прежнее, новое — по новой;
##  * без нашивки дерево обычное, про ателье сказано один раз;
##  * колоски ДНК не берут;
##  * в записи растения ДНК — шестое поле, только у дерева с ДНК; сохранение и загрузка;
##  * мусор вместо ДНК в чужой записи не принимается;
##  * лесоруб сажает на месте срубленного — росток с той же ДНК;
##  * растение помнит, кто его посадил (#1067): ник — седьмое поле записи, табличка «посадил
##    котик …» видна, пока герой стоит рядом, — у одного растения, ближнего; сменил ник — старое
##    дерево подписано по-старому; подписаны деревья и куст, колоски — нет;
##    дерево генератора и дерево редактора — без подписи; что не ник, то не подпись; подпись
##    стоит не больше 40 байт на посаженное растение, у срубленного её в записи нет.

const HEART: int = 0     ## схема ателье «сердечко»: красный и белый
const FISH: int = 3      ## «рыбка»: голубой и чёрный
const GLADE: int = 96
## Где ставить полянку: столько столбцов от лагеря. Первое место — за лагерем; растения на
## земле под ним (сады деревни, колоски, коровки) могут не оставить свободных столбцов —
## тогда следующее (сид 2468: на первом месте свободных столбцов 5 из шести нужных).
const GLADE_AT: Array = [60, 170, -160, 280, -270]
const GLADE_COLS: int = 6


var _origin: Vector2i = Vector2i.ZERO
## Столбцы полянки, где ещё можно сажать: растению мешает любое другое ближе трёх клеток по
## горизонтали — и то, что растёт на земле под полянкой.
var _cols: Array[int] = []


func run() -> void:
	clear_input()
	await wait(0.2)
	Game.time_of_day = 0.3
	player.invuln = 1.0e9
	var worn: PackedByteArray = player.chest.duplicate()
	_origin = _build_glade()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.changed.emit()
	UI.hud.clear_notes()

	ok("на полянке хватает свободных столбцов под все посадки", _cols.size() >= GLADE_COLS, "столбцов %d" % _cols.size())

	# --- 1. ДНК с нашивки.
	var heart: PackedByteArray = Atelier.guide_cells(HEART)
	var fish: PackedByteArray = Atelier.guide_cells(FISH)
	var d_heart: int = Dna.from_patch(heart)
	var d_fish: int = Dna.from_patch(fish)
	ok("пустая нашивка — ДНК нет", Dna.from_patch(Atelier.blank()) == Dna.NONE
			and Dna.from_patch(PackedByteArray()) == Dna.NONE)
	ok("сердечко: главный цвет красный, второй белый, вышито 32 клетки, рисунок 8 × 6 посередине холста",
			Dna.color_index(d_heart, 0) == 4 and Dna.color_index(d_heart, 1) == 1 and Dna.color_index(d_heart, 2) == 1
			and Dna.mass(d_heart) == 32 and Dna.wide(d_heart) == 8 and Dna.tall(d_heart) == 6 and Dna.lean(d_heart) == 0,
			"цвета %d %d %d, клеток %d, рамка %d × %d, сдвиг %d" % [Dna.color_index(d_heart, 0),
			Dna.color_index(d_heart, 1), Dna.color_index(d_heart, 2), Dna.mass(d_heart), Dna.wide(d_heart),
			Dna.tall(d_heart), Dna.lean(d_heart)])
	ok("ДНК словами — цвета нашивки по убыванию", Dna.words(d_heart) == "красный и белый"
			and Dna.words(d_fish) == "голубой и чёрный", "«%s», «%s»" % [Dna.words(d_heart), Dna.words(d_fish)])
	ok("та же нашивка — та же ДНК, другая — другая", Dna.from_patch(heart.duplicate()) == d_heart and d_fish != d_heart
			and d_fish != Dna.NONE)
	var corner: PackedByteArray = Atelier.blank()
	corner[0] = 12
	corner[1] = 12
	var d_corner: int = Dna.from_patch(corner)
	ok("рисунок в левом углу — ДНК клонит дерево влево, крона скромнее", Dna.lean(d_corner) == -3
			and Dna.lean_px(d_corner) < 0.0 and Dna.crown_scale(d_corner).x < Dna.crown_scale(d_heart).x,
			"сдвиг %d" % Dna.lean(d_corner))
	ok("чужое число — не ДНК", Dna.clean(-5) == Dna.NONE and Dna.clean(1 << 40) == Dna.NONE and Dna.clean(16) == Dna.NONE
			and Dna.clean(4) == Dna.NONE and Dna.clean(d_heart) == d_heart and Dna.clean(d_corner) == d_corner)

	# --- 2. Листва и крона.
	var tones: PackedColorArray = Dna.leaf(d_heart)
	var falls: bool = tones.size() == 6
	for k in range(1, tones.size()):
		if tones[k].get_luminance() >= tones[k - 1].get_luminance():
			falls = false
	ok("листва — шесть тонов от блика к тени, третий — сам цвет нашивки", falls and tones[2] == Atelier.PALETTE[4])
	var outside: Array = []
	var samples: Array = [d_heart, d_fish, d_corner]
	for k in Atelier.guide_count():
		samples.append(Dna.from_patch(Atelier.guide_cells(k)))
	var full: PackedByteArray = Atelier.blank()
	full.fill(1)
	samples.append(Dna.from_patch(full))
	for d in samples:
		for base in [[Vector2(52, 46), Vector2(44, 26)], [Vector2(52, 48), Vector2(30, 26)], [Vector2(52, 32), Vector2(36, 19)],
				[Vector2(52, 52), Vector2(46, 24)]]:
			var fit: Array = PixelFlora._crown_fit(int(d), base[0], base[1])
			var c: Vector2 = fit[0]
			var r: Vector2 = fit[1]
			if c.x - r.x < 4.0 or c.x + r.x > float(PixelFlora.W) - 4.0 or c.y - r.y * 1.1 < 1.0 or r.x < 16.0 or r.y < 10.0:
				outside.append("%d: %s %s" % [int(d), str(c), str(r)])
	ok("крона дерева с любой ДНК — в пределах картинки и не мельче куста", outside.is_empty(), str(outside))
	ok("без ДНК крона — как у вида", PixelFlora._crown_fit(Dna.NONE, Vector2(52, 46), Vector2(44, 26)) == [Vector2(52, 46), Vector2(44, 26)])

	# --- 2а. Ген окраса (#955: «ДНК не только с нашивки»): окрас посадившего — кора.
	var coat: int = Avatar.resolve(int(player.look), Profile.Look.COLOR)
	var m_heart: int = Dna.with_coat(d_heart, coat)
	var m_fish: int = Dna.with_coat(d_fish, coat)
	var ginger: int = Dna.with_coat(d_heart, 2)
	ok("ген окраса: ложится поверх генов нашивки, читается обратно; без нашивки окрасу некуда лечь; чужой номер — гена нет",
			Dna.coat(ginger) == 2 and Dna.coat(d_heart) == -1 and Dna.with_coat(Dna.NONE, 2) == Dna.NONE
			and Dna.coat(Dna.with_coat(d_heart, 99)) == -1 and Dna.with_coat(ginger, 5) == Dna.with_coat(d_heart, 5)
			and Dna.color_index(ginger, 0) == Dna.color_index(d_heart, 0) and Dna.mass(ginger) == Dna.mass(d_heart),
			"%d %d" % [Dna.coat(ginger), Dna.coat(Dna.with_coat(d_heart, 99))])
	ok("ДНК с геном окраса — настоящая ДНК; номер окраса больше, чем окрасов, — не ДНК",
			Dna.clean(ginger) == ginger and Dna.clean(Dna.with_coat(d_heart, Avatar.CAT_COATS.size() - 1)) != Dna.NONE
			and Dna.clean(d_heart | (31 << Dna.COAT_SHIFT)) == Dna.NONE)
	var base_bark: PackedColorArray = PixelFlora._cols(PixelFlora.BARK["green"])
	var snow_bark: PackedColorArray = Dna.bark(Dna.with_coat(d_heart, 5), base_bark)    # Снежок — белый
	var coal_bark: PackedColorArray = Dna.bark(Dna.with_coat(d_heart, 3), base_bark)    # Уголёк — чёрный
	var ginger_bark: PackedColorArray = Dna.bark(ginger, base_bark)                       # Рыжик
	ok("кора — от окраса: у белого котика ствол светлее обычного, у чёрного — темнее, у рыжего — рыжее; без гена — обычная",
			Dna.bark(d_heart, base_bark) == base_bark and snow_bark.size() == base_bark.size()
			and snow_bark[0].get_luminance() > base_bark[0].get_luminance()
			and coal_bark[0].get_luminance() < base_bark[0].get_luminance()
			and ginger_bark[1].r - ginger_bark[1].b > base_bark[1].r - base_bark[1].b,
			"%s | %s | %s" % [snow_bark[0].to_html(false), coal_bark[0].to_html(false), ginger_bark[1].to_html(false)])

	# --- 3. Котик с нашивкой сажает семечко.
	player.set_chest(heart)
	ok("у котика с нашивкой есть ДНК", player.dna == d_heart)
	var apple: Plant = await _plant(IDs.I.SEED_APPLE)
	ok("росток взял ДНК посадившего — нашивку и окрас, об этом сказано", apple != null and apple.dna == m_heart
			and Dna.coat(apple.dna) == coat and note_has("взял твою ДНК — красный и белый"),
			"ДНК %d" % (apple.dna if apple != null else -1))
	# Кто посадил (#1067): ник — на день посадки; табличка — пока герой рядом.
	var nick: String = String(player.nick)
	ok("росток помнит, кто его посадил: табличка «посадил котик …» видна, пока герой стоит рядом", apple != null
			and nick != "" and apple.by == nick and apple.by_text() == "посадил котик %s" % nick and apple.by_shown()
			and _tag(apple) == apple.by_text()
			and apple.by_at().y <= -(Player.SIZE.y + NetPlayers.NickTag.LIFT + 10.0), "«%s», видна %s, место %s" % [apple.by_text() if apple != null else "",
			str(apple != null and apple.by_shown()), str(apple.by_at() if apple != null else Vector2.ZERO)])
	# Табличка — строка игрока: на английском она английская (ADR-013).
	Tr.set_language("en", false)
	var en_sign: String = apple.by_text() if apple != null else ""
	Tr.set_language(Tr.SOURCE, false)
	ok("по-английски на табличке — «planted by …»", en_sign == "planted by %s" % nick, en_sign)

	# --- 4. Сменил нашивку: старое дерево прежнее, новое — по новой.
	player.set_chest(fish)
	var sakura: Plant = await _plant(IDs.I.SEED_SAKURA)
	ok("сменил нашивку — новое дерево с новой ДНК, старое — с прежней", sakura != null and sakura.dna == m_fish
			and apple != null and apple.dna == m_heart)
	ok("герой ушёл к другому ростку — у первого таблички нет, у нового есть", apple != null and sakura != null
			and not apple.by_shown() and sakura.by_shown() and sakura.by == nick
			and _tag(apple) == "" and _tag(sakura) == sakura.by_text(), "«%s», «%s»" % [_tag(apple), _tag(sakura)])
	# Сменил ник: старые деревья подписаны по-старому, новое — по-новому.
	player.nick = "Тим"
	var renamed: Plant = await _plant(IDs.I.SEED_BUSH)
	player.nick = nick
	ok("сменил ник — новый куст подписан новым ником, старые деревья — прежним", renamed != null and renamed.by == "Тим"
			and renamed.by_text() == "посадил котик Тим" and apple != null and apple.by == nick,
			"«%s»" % (renamed.by if renamed != null else ""))

	# --- 5. Без нашивки — обычное дерево; про ателье — один раз.
	player.set_chest(PackedByteArray())
	player._dna_tip_said = false
	UI.hud.clear_notes()
	var plain: Plant = await _plant(IDs.I.SEED_APPLE)
	ok("без нашивки дерево обычное, котику сказано про ателье", plain != null and plain.dna == Dna.NONE
			and player.dna == Dna.NONE and note_has("Вышей нашивку в ателье"))
	UI.hud.clear_notes()
	var plain2: Plant = await _plant(IDs.I.SEED_APPLE)
	ok("второй раз про ателье не говорим", plain2 != null and plain2.dna == Dna.NONE
			and not note_has("Вышей нашивку") and note_has("Росток вырастет в дерево"),
			"росток %s, строки: %s" % [str(plain2 != null), str(UI.hud.notes.map(func(n): return String(n.get("text", ""))))])

	# --- 6. Колоски ДНК не берут.
	player.set_chest(heart)
	var wheat: Plant = await _plant(IDs.I.WHEAT)
	ok("колоски ДНК не берут", wheat != null and wheat.kind == "wheat" and wheat.dna == Dna.NONE
			and not Plant.takes_dna("wheat") and Plant.takes_dna("apple") and Plant.takes_dna("bush"))
	ok("колоски — урожай, а не дерево: их не подписывают, в записи пять полей", wheat != null and wheat.by == ""
			and not wheat.by_shown() and (World.plant_specs()[wheat.index] as Array).size() == 5,
			str(World.plant_specs()[wheat.index]) if wheat != null else "")
	# Между двумя подписанными растениями E дотягивается до обоих — табличка у ближнего, одна.
	if plain2 != null:
		var px: int = World.world_to_cell(plain2.global_position).x
		var twin: Plant = World.add_planted("bush", px + 3, _origin.y, Game.game_time, 0, "Борис")
		player.global_position = Vector2(float((px + 1) * World.TILE) + 8.0, float(_origin.y * World.TILE) - 11.0)
		var at_first: bool = plain2.by_shown() and not twin.by_shown()
		player.global_position.x += float(World.TILE)
		ok("между двумя подписанными растениями табличка одна — у того, что ближе к герою", at_first
				and twin.by_shown() and not plain2.by_shown() and twin.by_text() == "посадил котик Борис",
				"у яблони %s, у куста %s" % [str(at_first), str(twin.by_shown())])

	ok("в карточке семечка сказано про ДНК", ItemNotes.has_howto(IDs.I.SEED_APPLE)
			and " ".join(ItemNotes.howto(IDs.I.SEED_APPLE)).contains("ДНК")
			and ItemNotes.howto(IDs.I.SPORE) == ItemNotes.howto(IDs.I.SEED_APPLE) and not ItemNotes.has_howto(IDs.I.WHEAT))

	# --- 7. Запись растений, сохранение и загрузка.
	if apple == null or sakura == null or plain == null:
		_cleanup(worn)
		finish()
		return
	var specs: Array = World.plant_specs()
	ok("в записи растения ДНК — шестое поле, ник посадившего — седьмое; у дерева генератора их нет",
			(specs[apple.index] as Array).size() == 7 and int(specs[apple.index][5]) == m_heart
			and String(specs[apple.index][6]) == nick and (specs[plain.index] as Array).size() == 7
			and int(specs[plain.index][5]) == Dna.NONE and String(specs[plain.index][6]) == nick
			and (specs[0] as Array).size() == 5, str(specs[apple.index]))
	# Цена подписи в сети: список растений уходит клиентам целиком при каждой перемене.
	var unsigned: Array = (specs[apple.index] as Array).slice(0, 6)
	var longest: Array = unsigned.duplicate()
	longest.append("Щ".repeat(Net.NICK_MAX))
	var cost: int = var_to_bytes(specs[apple.index]).size() - var_to_bytes(unsigned).size()
	var worst: int = var_to_bytes(longest).size() - var_to_bytes(unsigned).size()
	# Тот же список без подписей — каким он был до них: пять полей и ДНК, если она есть.
	var unsigned_specs: Array = []
	var signed: int = 0
	for s in specs:
		var row: Array = (s as Array).slice(0, 5)
		if (s as Array).size() > 5 and int(s[5]) != 0:
			row.append(s[5])
		if (s as Array).size() > 6:
			signed += 1
		unsigned_specs.append(row)
	ok("подпись в записи — не больше 40 байт на посаженное растение, даже с самым длинным ником", cost > 0
			and cost <= worst and worst <= 40, "ник «%s» — %d Б, ник из %d букв — %d Б; растений в мире %d, подписанных %d, пакет растений %d Б, без подписей — %d Б" % [
			nick, cost, Net.NICK_MAX, worst, specs.size(), signed, var_to_bytes({"f": Game.flora, "p": specs}).size(),
			var_to_bytes({"f": Game.flora, "p": unsigned_specs}).size()])
	# Дерево без ника (рассвет, редактор карты): с ДНК запись — шесть полей, как раньше.
	var edited: Plant = World.add_planted("apple", _origin.x + GLADE - 2, _origin.y, Plant.BORN_GROWN, d_heart)
	ok("дерево, которое сажал не котик, — без подписи: запись из шести полей, таблички нет", edited.by == ""
			and edited.by_text() == "" and not edited.by_shown() and (World.plant_specs()[edited.index] as Array).size() == 6)
	# Срубленному растению подпись ни к чему: в записи ника нет — список растений зря не растёт.
	if renamed != null:
		renamed.alive = false
		ok("срубленное растение — в записи без ника, таблички нет", not renamed.by_shown()
				and (World.plant_specs()[renamed.index] as Array).size() == 6, str(World.plant_specs()[renamed.index]))
	var ia: int = apple.index
	var isk: int = sakura.index
	var iw: int = wheat.index if wheat != null else -1
	var ip: int = plain.index
	var applied: bool = Save.apply(Save.decode(Save.encode(Save.gather())))
	apple = World.plants[ia] if ia < World.plants.size() else null
	sakura = World.plants[isk] if isk < World.plants.size() else null
	ok("сохранение и загрузка: ДНК у деревьев та же — и ген окраса", applied and apple != null and sakura != null
			and apple.kind == "apple" and apple.dna == m_heart and sakura.dna == m_fish,
			"применено %s" % str(applied))
	ok("сохранение и загрузка: и подпись у деревьев та же", apple != null and sakura != null and apple.by == nick
			and sakura.by == nick and ip < World.plants.size() and (World.plants[ip] as Plant).by == nick,
			"«%s»" % (apple.by if apple != null else ""))

	# --- 8. Мусор вместо ДНК в чужой записи.
	if apple != null:
		var forged: Array = World.plant_specs()
		forged[apple.index] = [apple.kind, forged[apple.index][1], forged[apple.index][2], forged[apple.index][3], true, 16]
		World.apply_plant_specs(forged)
		ok("мусор вместо ДНК в чужой записи — дерево обычное", apple.dna == Dna.NONE)
		forged[apple.index][5] = d_heart
		World.apply_plant_specs(forged)
		ok("а настоящая ДНК из записи встаёт на место", apple.dna == d_heart)
		# Запись из шести полей (мир старше подписей) — дерево без подписи. Что не ник — не подпись.
		ok("старая запись без ника читается: ДНК на месте, подписи нет", apple.by == "" and apple.by_text() == "")
		var junk: PackedStringArray = PackedStringArray()
		for bad in [7, "я", "ник@плохой", "оченьдлинныйникизмногихбукв", "  ", ["Аня"]]:
			forged[apple.index] = [apple.kind, forged[apple.index][1], forged[apple.index][2], forged[apple.index][3], true, d_heart, bad]
			World.apply_plant_specs(forged)
			if apple.by != "":
				junk.append("%s → «%s»" % [str(bad), apple.by])
		forged[apple.index][6] = "Аня"
		World.apply_plant_specs(forged)
		ok("мусор вместо ника в чужой записи — подписи нет; настоящий ник встаёт на место", junk.is_empty() and apple.by == "Аня"
				and apple.dna == d_heart, "%s | «%s»" % [" | ".join(junk), apple.by])
		# Колоски подписи не берут — и из чужой записи тоже.
		var crop: Plant = World.plants[iw] if iw >= 0 and iw < World.plants.size() else null
		if crop != null and crop.kind == "wheat":
			forged = World.plant_specs()
			forged[iw] = ["wheat", forged[iw][1], forged[iw][2], forged[iw][3], true, 0, "Аня"]
			World.apply_plant_specs(forged)
			ok("ник в чужой записи колосков не принимается", crop.by == "" and not crop.by_shown())

		# --- 9. Лесоруб рубит взрослое дерево и сажает на его месте: росток с той же ДНК.
		apple.born = Game.game_time - float(Plant.info("apple")["grow"]) - 1.0
		var got: Array = Game.plant_fell(apple.index)
		ok("лесоруб срубил дерево с ДНК — росток на его месте с той же ДНК и той же подписью", not got.is_empty() and apple.alive
				and not apple.grown() and apple.dna == d_heart and apple.by == "Аня")
	_cleanup(worn)
	finish()


## Что сейчас написано на табличке растения ("" — таблички нет).
func _tag(p: Plant) -> String:
	var tag: Node = p.get_node_or_null("ByTag") if p != null else null
	return String(tag.get("shown")) if tag != null else ""


func _cleanup(worn: PackedByteArray) -> void:
	player.set_chest(worn)
	player._dna_tip_said = false
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.changed.emit()
	clear_input()


# ------------------------------------------------------------------ ПОЛЯНКА

## Травяная полянка в небе над миром: ровный ряд травы и воздух над ним. Угол — левая клетка.
func _build_glade() -> Vector2i:
	var busy: Array[int] = []
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive:
			busy.append(World.world_to_cell((p as Plant).global_position).x)
	var sx: int = World.world_to_cell(World.spawn_point).x
	var x0: int = -1
	for off in GLADE_AT:
		var x: int = clampi(sx + int(off), 4, World.W - GLADE - 4)
		var cols: Array[int] = _free_cols(x, busy)
		if x0 < 0 or cols.size() > _cols.size():
			x0 = x
			_cols = cols
		if _cols.size() >= GLADE_COLS:
			break
	var top: int = World.H
	for x in range(x0, x0 + GLADE):
		top = mini(top, World.surface[x])
	var fy: int = maxi(top - 16, 10)
	clear_box(Vector2i(x0 - 1, fy - 9), GLADE + 2, 9)
	for x in range(x0, x0 + GLADE):
		World.set_tile(x, fy, IDs.T.GRASS)
	return Vector2i(x0, fy)


## Столбцы полянки от x0, где можно сажать: друг от друга не ближе шести, а от растений мира
## (busy — их столбцы) — не ближе четырёх.
func _free_cols(x0: int, busy: Array[int]) -> Array[int]:
	var out: Array[int] = []
	var last: int = -100
	for col in range(4, GLADE - 3):
		var free: bool = col - last >= 6
		for bx in busy:
			if absi(bx - (x0 + col)) < 4:
				free = false
		if free:
			out.append(col)
			last = col
	return out


## Посадить семечко seed в следующем свободном столбце полянки: герой рядом, семечко в лапе,
## нажатие по клетке над травой. Итог — новый росток (null — не посадилось).
func _plant(seed: int) -> Plant:
	if _cols.is_empty():
		return null
	var col: int = _cols.pop_front()
	player.global_position = Vector2(float((_origin.x + col - 2) * World.TILE) + 8.0, float(_origin.y * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.25)
	var slot: int = 0
	player.inv.slots[slot] = ItemStack.new(seed, 1)
	player.inv.changed.emit()
	player.inv.selected = slot
	var n0: int = World.plants.size()
	aim(World.cell_to_world(Vector2i(_origin.x + col, _origin.y - 1)))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	return World.plants[n0] if World.plants.size() == n0 + 1 else null
