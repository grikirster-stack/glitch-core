extends "res://tools/llm_play.gd"
## Временный каталог теста общий для обоих процессов. Урон всегда считает хост.

func _setup(s: Dictionary) -> void:
	super(s)
	if _role == "single" and s.get("test_regenerate_world", false):
		world.generate(world.world_seed)


func _start_batch(actions: Array) -> void:
	super(actions)
	var marker := _out_dir.path_join("test-death")
	if _batch_active and FileAccess.file_exists(marker):
		DirAccess.remove_absolute(marker)
		var request := FileAccess.open(_out_dir.get_base_dir().path_join("test-peer"), FileAccess.WRITE)
		request.store_32(player.peer_id)
		request.close()


func _on_phys() -> void:
	super()
	if _role == "client" or not is_instance_valid(player):
		return
	var marker := _out_dir.get_base_dir().path_join("test-peer")
	if not FileAccess.file_exists(marker):
		return
	var request := FileAccess.open(marker, FileAccess.READ)
	if request == null or request.get_length() != 4:
		return
	var peer := request.get_32()
	request.close()
	DirAccess.remove_absolute(marker)
	for hero in game.players:
		if hero.peer_id == peer:
			hero._die()
			return
