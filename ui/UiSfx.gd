extends RefCounted
## Soft, procedurally synthesised UI sounds (no audio files needed). Played on the "UI" bus, so they follow the
## "UI sounds" slider, the master volume and the mute switch of the audio settings.
##
##   const UiSfx = preload("res://ui/UiSfx.gd")
##   UiSfx.play(get_tree(), UiSfx.TAP)            # one sound
##   UiSfx.wire(some_control_tree, get_tree())    # connects every button below it
##
## One press = one sound: a sound is dropped if any UI sound started less than MIN_GAP_MS ago.

const TAP: StringName = &"tap"        # normal button / choice
const ON: StringName = &"on"          # toggle switched on
const OFF: StringName = &"off"        # toggle switched off
const BACK: StringName = &"back"      # back / close
const META_KIND: StringName = &"sfx_kind"

const MIX_RATE: int = 44100
const MIN_GAP_MS: int = 70
const POOL_SIZE: int = 4
const BUS: String = "UI"

static var _cache: Dictionary = {}
static var _last_ms: int = -1000
static var _pool_root: Node = null
static var _pool_next: int = 0


## Plays a UI sound. Safe to call from anywhere; does nothing without a tree.
static func play(tree: SceneTree, kind: StringName = TAP) -> void:
	if tree == null:
		return
	var now: int = Time.get_ticks_msec()
	if now - _last_ms < MIN_GAP_MS:
		return # the same press reached us twice (touch + signal): play once
	_last_ms = now
	var player: AudioStreamPlayer = _next_player(tree)
	if player == null:
		return
	if not player.is_inside_tree():
		return # the pool node is added one frame after the first use
	player.stream = _stream(kind)
	player.bus = BUS if AudioServer.get_bus_index(BUS) != -1 else "Master"
	player.play()


## Connects a sound to every BaseButton under `root` (CheckButton = on/off sound, a button with the meta
## "sfx_kind" uses that kind, everything else = tap). Buttons that are already wired are skipped.
static func wire(root: Node, tree: SceneTree) -> void:
	if _pool_root == null or not is_instance_valid(_pool_root):
		_next_player(tree) # create the player pool now, so the first press already has a sound
		for k in [TAP, ON, OFF, BACK]:
			_stream(k) # synthesise once, up front
	if root is BaseButton and not root.has_meta(&"sfx_wired"):
		var b: BaseButton = root as BaseButton
		b.set_meta(&"sfx_wired", true)
		if b.toggle_mode:
			b.toggled.connect(func(on: bool) -> void: play(tree, ON if on else OFF))
		else:
			b.pressed.connect(func() -> void:
				play(tree, StringName(b.get_meta(META_KIND, TAP))))
	for child in root.get_children():
		wire(child, tree)


static func _next_player(tree: SceneTree) -> AudioStreamPlayer:
	if _pool_root == null or not is_instance_valid(_pool_root):
		_pool_root = Node.new()
		_pool_root.name = "UiSfxPool"
		_pool_root.process_mode = Node.PROCESS_MODE_ALWAYS
		for i in range(POOL_SIZE):
			var p := AudioStreamPlayer.new()
			p.process_mode = Node.PROCESS_MODE_ALWAYS
			_pool_root.add_child(p)
		tree.root.add_child.call_deferred(_pool_root)
		_pool_next = 0
	var n: int = _pool_root.get_child_count()
	if n == 0:
		return null
	_pool_next = (_pool_next + 1) % n
	return _pool_root.get_child(_pool_next) as AudioStreamPlayer


static func _stream(kind: StringName) -> AudioStreamWAV:
	if _cache.has(kind):
		return _cache[kind]
	var notes: Array
	match kind:
		ON:
			notes = [[587.0, 0.0, 0.07], [880.0, 0.055, 0.11]]
		OFF:
			notes = [[740.0, 0.0, 0.07], [494.0, 0.055, 0.11]]
		BACK:
			notes = [[523.0, 0.0, 0.07], [392.0, 0.05, 0.10]]
		_:
			notes = [[698.0, 0.0, 0.085]]
	var total: float = 0.0
	for nt in notes:
		total = maxf(total, float(nt[1]) + float(nt[2]))
	total += 0.02
	var n: int = int(total * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for nt in notes:
		var freq: float = nt[0]
		var start: int = int(float(nt[1]) * MIX_RATE)
		var count: int = int(float(nt[2]) * MIX_RATE)
		for i in range(count):
			if start + i >= n:
				break
			var t: float = float(i) / float(MIX_RATE)
			var attack: float = minf(t / 0.004, 1.0)                     # 4 ms fade-in: no click
			var decay: float = exp(-t * (5.0 / float(nt[2])))            # soft exponential tail
			var tail: float = minf(float(count - i) / (0.006 * MIX_RATE), 1.0)  # fade-out to exactly zero
			# a pure tone plus a quiet octave: round, "glassy" but gentle
			var s: float = sin(TAU * freq * t) + 0.22 * sin(TAU * freq * 2.0 * t)
			buf[start + i] += s * attack * decay * tail * 0.30
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		bytes.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = bytes
	_cache[kind] = wav
	return wav
