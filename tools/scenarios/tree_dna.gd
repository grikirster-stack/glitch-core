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
##  * лесоруб сажает на месте срубленного — росток с той же ДНК.

const HEART: int = 0     ## схема ателье «сердечко»: красный и белый
const FISH: int = 3      ## «рыбка»: голубой и чёрный
const GLADE: int = 60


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

	# --- 3. Котик с нашивкой сажает семечко.
	player.set_chest(heart)
	ok("у котика с нашивкой есть ДНК", player.dna == d_heart)
	var apple: Plant = await _plant(IDs.I.SEED_APPLE)
	ok("росток взял ДНК посадившего, об этом сказано", apple != null and apple.dna == d_heart
			and note_has("взял твою ДНК — красный и белый"), "ДНК %d" % (apple.dna if apple != null else -1))

	# --- 4. Сменил нашивку: старое дерево прежнее, новое — по новой.
	player.set_chest(fish)
	var sakura: Plant = await _plant(IDs.I.SEED_SAKURA)
	ok("сменил нашивку — новое дерево с новой ДНК, старое — с прежней", sakura != null and sakura.dna == d_fish
			and apple != null and apple.dna == d_heart)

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

	ok("в карточке семечка сказано про ДНК", ItemNotes.has_howto(IDs.I.SEED_APPLE)
			and " ".join(ItemNotes.howto(IDs.I.SEED_APPLE)).contains("ДНК")
			and ItemNotes.howto(IDs.I.SPORE) == ItemNotes.howto(IDs.I.SEED_APPLE) and not ItemNotes.has_howto(IDs.I.WHEAT))

	# --- 7. Запись растений, сохранение и загрузка.
	if apple == null or sakura == null or plain == null:
		_cleanup(worn)
		finish()
		return
	var specs: Array = World.plant_specs()
	ok("в записи растения ДНК — шестое поле, только у дерева с ДНК", (specs[apple.index] as Array).size() == 6
			and int(specs[apple.index][5]) == d_heart and (specs[plain.index] as Array).size() == 5
			and (specs[0] as Array).size() == 5)
	var ia: int = apple.index
	var isk: int = sakura.index
	var applied: bool = Save.apply(Save.decode(Save.encode(Save.gather())))
	apple = World.plants[ia] if ia < World.plants.size() else null
	sakura = World.plants[isk] if isk < World.plants.size() else null
	ok("сохранение и загрузка: ДНК у деревьев та же", applied and apple != null and sakura != null
			and apple.kind == "apple" and apple.dna == d_heart and sakura.dna == d_fish,
			"применено %s" % str(applied))

	# --- 8. Мусор вместо ДНК в чужой записи.
	if apple != null:
		var forged: Array = World.plant_specs()
		forged[apple.index] = [apple.kind, forged[apple.index][1], forged[apple.index][2], forged[apple.index][3], true, 16]
		World.apply_plant_specs(forged)
		ok("мусор вместо ДНК в чужой записи — дерево обычное", apple.dna == Dna.NONE)
		forged[apple.index][5] = d_heart
		World.apply_plant_specs(forged)
		ok("а настоящая ДНК из записи встаёт на место", apple.dna == d_heart)

		# --- 9. Лесоруб рубит взрослое дерево и сажает на его месте: росток с той же ДНК.
		apple.born = Game.game_time - float(Plant.info("apple")["grow"]) - 1.0
		var got: Array = Game.plant_fell(apple.index)
		ok("лесоруб срубил дерево с ДНК — росток на его месте с той же ДНК", not got.is_empty() and apple.alive
				and not apple.grown() and apple.dna == d_heart)
	_cleanup(worn)
	finish()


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
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 60, 4, World.W - GLADE - 4)
	var top: int = World.H
	for x in range(x0, x0 + GLADE):
		top = mini(top, World.surface[x])
	var fy: int = maxi(top - 16, 10)
	clear_box(Vector2i(x0 - 1, fy - 9), GLADE + 2, 9)
	for x in range(x0, x0 + GLADE):
		World.set_tile(x, fy, IDs.T.GRASS)
	var busy: Array[int] = []
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive:
			busy.append(World.world_to_cell((p as Plant).global_position).x)
	var last: int = -100
	for col in range(4, GLADE - 3):
		var free: bool = col - last >= 6
		for bx in busy:
			if absi(bx - (x0 + col)) < 4:
				free = false
		if free:
			_cols.append(col)
			last = col
	return Vector2i(x0, fy)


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
