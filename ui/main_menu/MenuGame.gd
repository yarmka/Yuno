extends "res://ui/main_menu/MenuMaps.gd"


func _start_selected_map(from := 0.0) -> void:
	if _started or _loading_map:
		return
	_room_lost = false
	_isolate_world()
	_loading_map = true
	var path := _selected_map
	if _music != null:
		_music.fade_in()   # شاشة تحميل الماب: الأغنية شغالة
	_loading.open("جاري تحميل " + _map_name(path), from)
	_loading.set_progress(from + 0.02)
	await get_tree().process_frame
	await get_tree().process_frame
	# 1) أصول العالم ملف واحد في كل مرة (تكمل من الخلفية إن ما خلصت)، ثم الماب لحاله
	var wrld: Array = Prefetch.world(path)   # الماب المختار فقط (الغابة = لا أصول مدينة)
	if not Prefetch.is_city(path):
		Prefetch.release_city()
	Prefetch.request(wrld)
	while true:
		var wp: float = Prefetch.progress(wrld)
		if wp >= 0.9999:
			break
		_loading.set_progress(lerpf(from, 0.7, wp * 0.6))
		await get_tree().process_frame
	if ResourceLoader.load_threaded_request(path, "", false) != OK:
		_fail_loading("تعذر تحميل الماب")
		return
	var prog: Array = []
	var tm := Time.get_ticks_msec()
	while true:
		var st := ResourceLoader.load_threaded_get_status(path, prog)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			if (Time.get_ticks_msec() - tm) / 1000.0 > 90.0:
				_fail_loading("انتهت مهلة تحميل الماب")
				return
			var mp: float = float(prog[0]) if prog.size() > 0 else 0.0
			_loading.set_progress(lerpf(from, 0.7, 0.6 + mp * 0.4))
			await get_tree().process_frame
		elif st == ResourceLoader.THREAD_LOAD_LOADED:
			break
		else:
			_fail_loading("تعذر تحميل الماب")
			return
	var packed := ResourceLoader.load_threaded_get(path) as PackedScene
	var current := get_tree().current_scene
	if packed == null or current == null:
		_fail_loading("تعذر تحميل الماب")
		return
	# 2) بناء العالم
	_loading.set_progress(0.75, "جاري بناء العالم")
	await get_tree().process_frame
	var old_map := current.get_node_or_null("Map")
	if old_map != null:
		old_map.free()
	var new_map := packed.instantiate()
	new_map.name = "Map"
	current.add_child(new_map)
	# a map that builds itself over many frames (the forest: terrain, caves, trees...) says when it is finished; the loading screen keeps animating meanwhile
	if new_map.has_signal("map_ready") and not bool(new_map.get("map_is_ready")):
		var bt0: int = Time.get_ticks_msec()
		while is_instance_valid(new_map) and not bool(new_map.get("map_is_ready")):
			var bt: float = float(Time.get_ticks_msec() - bt0) / 1000.0
			_loading.set_progress(0.75 + 0.12 * (1.0 - exp(-bt / 8.0)), "جاري بناء العالم")
			await get_tree().process_frame
		if not is_instance_valid(new_map):
			_fail_loading("تعذر بناء الماب")
			return
	if new_map.has_node("Vegetation") and new_map.get_node("Vegetation").has_signal("built") and not bool(new_map.get_node("Vegetation").get("is_built")):
		var vg: Node = new_map.get_node("Vegetation")
		while is_instance_valid(vg) and not bool(vg.get("is_built")):
			await get_tree().process_frame
	_loading.set_progress(0.88, "تجهيز اللاعب")
	await get_tree().process_frame
	var player := current.get_node_or_null("Player")
	if player != null:
		current.move_child(new_map, player.get_index())
		if player.has_method("reset_to_spawn"):
			player.call("reset_to_spawn")
	# 2b) تحميل كل شيء قبل الدخول (الأصوات، الانفجارات، الزجاج، الدم، الشاشات، المجسمات...) عشان ما يصير لاق داخل الماب
	await WarmUp.run(self, func(p: float, t: String) -> void: _loading.set_progress(lerpf(0.88, 0.96, p), t), path)
	# 3) انتظار إطارات فيزياء حتى يستقر اللاعب على الأرض
	_loading.set_progress(0.96, "تجهيز العالم")
	for i in 3:
		await get_tree().physics_frame
	_loading_map = false
	# the map-entry cinematic: the camera is already high above the city behind the loading screen (Player.begin_map_intro)
	var intro: bool = player != null and player.has_method("begin_map_intro")
	if intro:
		player.call("begin_map_intro")
	_start_game()
	if _room_lost:   # the host left while the map was loading: do not stay alone in a world without a room
		_room_lost = false
		return_to_menu()
		return
	await _wait_world_warm()
	# ماب الـFPS: شاشة اختيار الفريق تُجهَّز تحت شاشة التحميل، وأنميشنها يبدأ لحظة ما تختفي شاشة التحميل
	var picker: Node = null
	# دخلت والمباراة شغالة: ما في اختيار فريق، تصير مشاهد لين تنتهي (يعدّلها _on_fps_back_to_select)
	var late_spectator: bool = FpsMode.active and _lan.in_room and bool(_lan.fps.get("on", false))
	if FpsMode.active and not late_spectator:
		picker = _open_team_select()
	if late_spectator and player != null and player.has_method("set_fps_spectator"):
		player.call("set_fps_spectator", true)   # مخفي من الأول، حتى أثناء مشهد الدخول
	if _music != null:
		_music.fade_out()   # الأغنية تكمل طول شاشة تحميل الماب وتطفي بنعومة مع اختفائها
	await _loading.finish()
	if picker != null:
		picker.call("start_intro")
		await Signal(picker, "team_chosen")
		_team_select = null
		if not _started:
			return
		if player != null and player.has_method("go_to_team_spawn") and (FpsTeams.my_team == FpsTeams.RED or FpsTeams.my_team == FpsTeams.BLUE):
			player.call("go_to_team_spawn", FpsTeams.my_team, FpsTeams.my_slot)   # كل واحد في مربع فريقه
			if _lan.in_room:
				_open_fps_hud()
		elif FpsTeams.my_team == FpsTeams.BOTS:
			_enter_bot_match(player)
	if intro:
		await player.call("play_map_intro")
		if _started and is_instance_valid(_touch_controls):
			_touch_controls.visible = true
	if picker != null and _started:
		_lan.call("fps_intro_done")   # خلصت سينمائيتي: الهوست ينتظر الكل قبل ما تتحرك الروبوتات وتبدأ الجولة الأولى
	if late_spectator and _started and player != null:
		player.call("set_fps_spectator", true)   # مشهد الدخول يفك القفل، نرجّعه
		_open_fps_hud()
		var sv: Node = SpectatorViewScript.new()
		get_tree().current_scene.add_child(sv)


## نهاية مباراة الـFPS: كل لاعب يرجع حي، ثم تظهر شاشة اختيار الفريق من جديد، وبعد الاختيار يرجع لمربع فريقه.
func _on_fps_back_to_select() -> void:
	if not _started or not FpsMode.active or _select_again:
		return
	_select_again = true
	var player: Node = get_tree().get_first_node_in_group("player")
	for sv in get_tree().get_nodes_in_group("spectator_view"):
		sv.queue_free()   # المشاهد (اللي دخل أثناء المباراة) يخلص
	if player != null:
		if player.has_method("is_dead") and bool(player.call("is_dead")):
			player.call("respawn")
		player.set("controls_locked", true)
		var h = player.get("health")
		if h != null:
			h.set("invulnerable", true)
	var picker: Node = _open_team_select()
	picker.call("start_intro")
	await Signal(picker, "team_chosen")
	_team_select = null
	_select_again = false
	if not _started:
		return
	if player != null and is_instance_valid(player):
		if player.has_method("set_fps_spectator"):
			player.call("set_fps_spectator", false)   # يظهر من جديد (لو كان مشاهد)
		player.set("controls_locked", false)
		var h2 = player.get("health")
		if h2 != null:
			h2.set("invulnerable", false)
		if player.has_method("go_to_team_spawn") and (FpsTeams.my_team == FpsTeams.RED or FpsTeams.my_team == FpsTeams.BLUE):
			player.call("go_to_team_spawn", FpsTeams.my_team, FpsTeams.my_slot)
			if _lan.in_room:
				_open_fps_hud()
		elif FpsTeams.my_team == FpsTeams.BOTS:
			_enter_bot_match(player)
		_lan.call("fps_intro_done")   # بين المباريات ما في سينمائية دخول: جاهز مباشرة


## وضع الروبوت: أنا في الفريق الأحمر (مربع 0) مع 3 روبوتات زملاء ضد 4 روبوتات؛ المدير (FpsBotMatch) ينشئهم ويدير الجولات.
func _enter_bot_match(player: Node) -> void:
	FpsTeams.my_team = FpsTeams.RED
	FpsTeams.my_slot = 0
	if player != null and player.has_method("go_to_team_spawn"):
		player.call("go_to_team_spawn", FpsTeams.RED, 0)
	if _lan.start_bot_match(FpsTeams.bot_level, FpsTeams.bot_mine, FpsTeams.bot_enemy):
		_open_fps_hud()
	else:
		_show_message("تعذر بدء مباراة الروبوت: لا توجد مربعات ظهور بالماب")


## خروج من ماب الـFPS (زر الخروج أو انقطاع الهوست): ننظف المشاهد واللاعب المخفي وحالة اختيار الفريق.
func _fps_cleanup() -> void:
	_select_again = false
	for sv in get_tree().get_nodes_in_group("spectator_view"):
		sv.queue_free()
	var player: Node = get_tree().get_first_node_in_group("player")
	if player != null:
		if player.has_method("set_fps_spectator"):
			player.call("set_fps_spectator", false)
		player.set("controls_locked", false)
		var h = player.get("health")
		if h != null:
			h.set("invulnerable", false)


## عداد النتيجة في أعلى الشاشة (الروم فقط)
func _open_fps_hud() -> void:
	if is_instance_valid(_fps_hud):
		_fps_hud.queue_free()
	_fps_hud = FpsScoreHudScript.new()
	add_child(_fps_hud)


## يفتح شاشة اختيار الفريق (مخفية، الأنميشن يبدأ بـ start_intro). اللاعب خلفها مقفول وغير قابل للإصابة (begin_map_intro).
func _open_team_select() -> Node:
	if is_instance_valid(_team_select):
		_team_select.queue_free()
	var ts: Node = TeamSelectScript.new()
	add_child(ts)
	ts.call("open", _map_name(_selected_map), PP.player_name, _lan.in_room, true)
	_team_select = ts
	return ts


## After the game starts, the loading screen stays until the weapons / rocket / explosion warm-up of the player has finished
## (WeaponController._warm_all) and the first frames of the world have been drawn: every shader is compiled behind the loading screen.
func _wait_world_warm() -> void:
	var pl := get_tree().get_first_node_in_group("player")
	var wc: Node = pl.get_node_or_null("Weapons") if pl != null else null
	if wc != null and wc.get("warm_done") != null:
		var t0 := Time.get_ticks_msec()
		while not bool(wc.get("warm_done")) and Time.get_ticks_msec() - t0 < 10000:
			_loading.set_progress(0.985, "تجهيز المؤثرات والأسلحة")
			await get_tree().process_frame
	_loading.set_progress(0.99, "تجهيز المؤثرات والأسلحة")
	for i in 24:   # the world is drawn for a moment under the loading screen
		await get_tree().process_frame


func _fail_loading(msg: String) -> void:
	_loading_map = false
	_loading.close_now()
	_show_message(msg)


# ───────────────────────────── البروفايل والإعدادات ─────────────────────────────

func _open_settings() -> void:
	if _page_name == "profile" and is_instance_valid(_profile_screen):
		_profile_screen.commit_now()
	var screens := get_tree().get_nodes_in_group("settings_screen")
	if not screens.is_empty():
		_root.visible = false
		screens[0].open("graphics")
	else:
		_show_message("تعذر العثور على شاشة الإعدادات")


func _on_settings_closed() -> void:
	if not _started:
		_root.visible = true
		get_tree().paused = true


func _show_message(msg: String) -> void:
	if _toast == null:
		return
	_toast.text = msg
	_toast.pivot_offset = _toast.size * 0.5
	_toast.scale = Vector2(0.85, 0.85)
	create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(_toast, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _toast_tween and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.6)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.4)


# ───────────────────────────── بدء اللعبة والرجوع للقائمة ─────────────────────────────

func _start_game() -> void:
	if _started:
		return
	_started = true
	get_viewport().disable_3d = false
	var tween := create_tween()
	tween.tween_property(_root, "modulate:a", 0.0, 0.32)
	tween.tween_callback(func():
		_root.visible = false
		_menu_sleep(true)   # the hidden menu must cost nothing while playing
		get_tree().paused = false
		var pl := get_tree().get_first_node_in_group("player")
		var in_intro: bool = pl != null and pl.has_method("is_intro_active") and bool(pl.call("is_intro_active"))
		if is_instance_valid(_touch_controls) and not in_intro:   # during the cinematic the HUD stays hidden
			_touch_controls.visible = true
	)


## يستدعيه زر "خروج" في قائمة البوسي: يرجع اللاعب للقائمة الرئيسية ويبدأ جلسة جديدة عند اللعب.
func return_to_menu() -> void:
	if not _started:
		return
	_started = false
	_fps_cleanup()
	_lan.leave()
	_isolate_world()
	if is_instance_valid(_team_select):
		_team_select.queue_free()
		_team_select = null
	if is_instance_valid(_fps_hud):
		_fps_hud.queue_free()
		_fps_hud = null
	FpsTeams.reset()
	for group in ["chat_system", "phone_system", "settings_screen"]:
		var n := get_tree().get_first_node_in_group(group)
		if n != null and n.has_method("is_open") and bool(n.call("is_open")):
			n.call("close")
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("reset_to_spawn"):
		player.call("reset_to_spawn")
	if is_instance_valid(_touch_controls):
		_touch_controls.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_viewport().disable_3d = true
	get_tree().paused = true
	_menu_sleep(false)
	_goto("main", false)
	_root.visible = true
	if _music != null:
		_music.fade_in()   # رجعنا للقائمة: الأغنية ترجع
	_fade_in()


var _menu_vp_modes: Array = []   # [SubViewport, previous update mode] saved while the menu sleeps


## While a map is being played the (hidden) menu keeps its 3D garage stage, skeletons, animations and every Control script alive.
## The perf log showed Main/MainMenu = 417 nodes, 12 lights, 11 skeletons, 6 playing AnimationPlayers during play. Sleeping the whole menu root
## (process disabled + its SubViewports off) stops all of it; waking restores the exact previous viewport modes.
func _menu_sleep(on: bool) -> void:
	if _root == null or not is_instance_valid(_root):
		return
	if on:
		if not _menu_vp_modes.is_empty():
			return
		for v in _root.find_children("*", "SubViewport", true, false):
			var sv := v as SubViewport
			_menu_vp_modes.append([sv, sv.render_target_update_mode])
			sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_root.process_mode = Node.PROCESS_MODE_DISABLED
	else:
		_root.process_mode = Node.PROCESS_MODE_INHERIT
		for e in _menu_vp_modes:
			if is_instance_valid(e[0]):
				(e[0] as SubViewport).render_target_update_mode = e[1]
		_menu_vp_modes.clear()


func _fade_in() -> void:
	_root.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(_root, "modulate:a", 1.0, 0.45)
