class_name MachineIcons
extends Node
## Иконки построек — их настоящий вид в мире (отзыв: «довести всю графику к
## консистентному виду»). Раньше горелка, зеркало, маяк и прочие в рюкзаке были
## отдельными плоскими рисунками и не походили на кремовые корпуса в мире. Теперь
## каждая постройка один раз рисуется в маленьком SubViewport (16×16, как клетка) и
## снимок становится иконкой предмета: в рюкзаке, хотбаре, лавке и на земле — то же,
## что стоит в мире. Кромка — как у блоков (DB.block_icon).
##
## Без окна (сервер, тесты) рисовать некуда — остаются запасные иконки DB._paint_item.

const SIZE: int = 16
static var _baked: bool = false
## Все снимки готовы (галерея docs/img ждёт его, чтобы сохранить новые иконки).
static var done: bool = false


## Один раз за процесс: снимки всех построек, что ставятся предметом (place "machine:…").
static func bake(tree: SceneTree) -> void:
	if _baked or DisplayServer.get_name() == "headless" or tree == null:
		return
	_baked = true
	var n: MachineIcons = MachineIcons.new()
	n.name = "MachineIcons"
	tree.root.add_child.call_deferred(n)


func _ready() -> void:
	_run()


func _run() -> void:
	var vp: SubViewport = SubViewport.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	add_child(vp)
	for id in DB.item_defs.keys():
		var place: String = DB.item_place(int(id))
		if not place.begins_with("machine:"):
			continue
		var m: MachineBase = MachineBase.create(place.substr(8))
		if m == null:
			continue
		# Только рисунок: логика (луч, топка, рост) не нужна.
		m.set_process(false)
		m.set_physics_process(false)
		m.set_meta("icon", true)   # высокие постройки (опора канатки) рисуются в клетку
		m.position = Vector2(SIZE, SIZE) * 0.5
		vp.add_child(m)
		m.queue_redraw()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img: Image = vp.get_texture().get_image()
		vp.remove_child(m)
		m.queue_free()
		if img == null or img.is_empty() or not _has_pixels(img):
			continue
		img.convert(Image.FORMAT_RGBA8)
		if OS.get_cmdline_user_args().has("--dump-machine-icons"):
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.work/icons"))
			img.save_png("res://.work/icons/%s_raw.png" % place.substr(8))
		DB.set_item_image(int(id), _edge(img))
	done = true
	queue_free()


static func _has_pixels(img: Image) -> bool:
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.1:
				return true
	return false


## Кромка как у блоков: крайние непрозрачные пиксели — тёмный контур иконок, углы
## срезаны; прозрачные места по краю остаются прозрачными.
static func _edge(img: Image) -> Image:
	var n: int = SIZE - 1
	for k in SIZE:
		for p in [Vector2i(k, 0), Vector2i(k, n), Vector2i(0, k), Vector2i(n, k)]:
			if img.get_pixel(p.x, p.y).a > 0.05:
				img.set_pixel(p.x, p.y, DB.ICON_OUT)
	for p2 in [Vector2i(0, 0), Vector2i(n, 0), Vector2i(0, n), Vector2i(n, n)]:
		img.set_pixel(p2.x, p2.y, Color(0, 0, 0, 0))
	# Прозрачные края у силуэта (лежанка, доска склада) — обычный контур иконок.
	DB.outline_icon(img)
	return img
