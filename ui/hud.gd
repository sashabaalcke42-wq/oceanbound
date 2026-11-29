extends CanvasLayer
## On-screen information: interaction prompts, notifications, and boat
## instruments while at the helm. Listens to EventBus only.

const NOTIFY_SECONDS := 5.0

var _prompt: Label
var _notice: Label
## The boat's instruments: a card at the bottom left while at the helm.
var _instruments: PanelContainer
var _gauges := {}  # name -> value Label
var _throttle_bar: ProgressBar
var _fuel_bar: ProgressBar
var _job_card: PanelContainer
var _activity: Label
var _money: Label
var _job: Label
var _water: Label
var _flood: Label
var _money_flash := 0.0
var _vessel: Node
var _notice_time := 0.0
## Compass strip across the top: bearing ticks and markers for named places.
var _compass_strip: Control
var _compass_ticks: Array[Label] = []
var _compass_marks: Array[Label] = []
const COMPASS_HALF_WIDTH := 320.0
const COMPASS_FOV_DEG := 90.0


func _ready() -> void:
	_prompt = _make_label(Control.PRESET_CENTER_BOTTOM, 22)
	_prompt.position.y -= 120
	_notice = _make_label(Control.PRESET_CENTER_BOTTOM, 20)
	_notice.position.y -= 190
	_build_instruments()
	_activity = _make_label(Control.PRESET_CENTER_BOTTOM, 22)
	_activity.position.y -= 250
	_activity.modulate = Color(0.75, 0.95, 1.0)
	var money := UiStyle.pill("")
	money.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.05, 0.08, 0.1, 0.7), 16, Vector4(14, 4, 14, 4)))
	add_child(money)
	money.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 18)
	money.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_money = money.get_child(0)
	_money.add_theme_font_size_override(&"font_size", 24)
	_water = _make_label(Control.PRESET_CENTER_BOTTOM, 22)
	_water.position.y -= 290
	_flood = _make_label(Control.PRESET_CENTER_BOTTOM, 22)
	_flood.position.y -= 330
	_job_card = PanelContainer.new()
	_job_card.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.05, 0.08, 0.1, 0.7), 10, Vector4(14, 10, 14, 10)))
	add_child(_job_card)
	_job_card.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 18)
	_job_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_job_card.position.y += 52
	_job = UiStyle.label("", 16)
	_job.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_job_card.add_child(_job)
	EventBus.activity_changed.connect(func(t: String): _activity.text = t)
	Economy.balance_changed.connect(func(_b): _update_money())
	Economy.transaction.connect(func(amount: int, _r: String): _flash_money(amount))
	_update_money()
	EventBus.interaction_prompt_changed.connect(func(t: String): _prompt.text = t)
	EventBus.notify.connect(_on_notify)
	EventBus.player_boarded.connect(func(v: Node): _vessel = v)
	EventBus.player_disembarked.connect(func(_v: Node): _vessel = null)
	_build_compass()
	var minimap := preload("res://ui/minimap.gd").new()
	minimap.name = "Minimap"
	add_child(minimap)


func _process(delta: float) -> void:
	_notice_time -= delta
	_notice.modulate.a = clampf(_notice_time, 0.0, 1.0)
	if is_instance_valid(_vessel):
		var knots: float = _vessel.get(&"speed_ms") * 1.944
		var throttle: float = _vessel.get(&"throttle")
		var fuel: float = _vessel.get(&"fuel_l")
		var running: bool = _vessel.get(&"engine_running")
		var cap: float = maxf(_vessel.get(&"stats").get("fuel_capacity", 1.0), 1.0)
		var wind: Vector3 = Waves.wind
		_instruments.visible = true
		_gauges["Speed"].text = "%.1f kn" % knots
		_gauges["Engine"].text = "%d rpm" % roundi(_vessel.get(&"rpm")) if running else "off"
		_gauges["Engine"].add_theme_color_override(&"font_color", UiStyle.TEXT if running else UiStyle.TEXT_DIM)
		_gauges["Throttle"].text = "%+d%%" % roundi(throttle * 100.0)
		_throttle_bar.value = absf(throttle) * 100.0
		_throttle_bar.modulate = Color(1, 0.7, 0.5) if throttle < 0.0 else Color.WHITE
		_gauges["Fuel"].text = "%.1f L" % fuel
		_fuel_bar.value = fuel / cap * 100.0
		_fuel_bar.modulate = Color(1, 0.5, 0.45) if fuel / cap < 0.15 else Color.WHITE
		_gauges["Wind"].text = "%d kn %s" % [roundi(wind.length() * 1.944), _compass(-wind)]
		var anchored: bool = _vessel.get(&"anchored")
		_gauges["Anchor"].get_parent().visible = anchored
	else:
		_instruments.visible = false
	# Something needing a quick key press ("FISH ON!  Press F now!") pulses gold.
	if _activity.text.ends_with("!"):
		var k := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
		_activity.modulate = Color(1.0, 0.85, 0.3).lerp(Color.WHITE, k * 0.5)
		_activity.add_theme_font_size_override(&"font_size", 34)
	else:
		_activity.modulate = Color(0.75, 0.95, 1.0)
		_activity.add_theme_font_size_override(&"font_size", 22)
	_update_water_warning()
	_update_flood()
	_update_job()
	_update_compass()
	if _money_flash > 0.0:
		_money_flash -= delta
		if _money_flash <= 0.0:
			_update_money()


## Water aboard whichever boat we are on, as a warning line.
func _update_water_warning() -> void:
	var boat: Node = _vessel
	if not is_instance_valid(boat):
		var p := get_tree().get_first_node_in_group(&"player")
		boat = p.call(&"current_boat") if p else null
	if is_instance_valid(boat) and boat.get(&"water_l") > 2.0:
		var frac: float = boat.call(&"water_fraction")
		_water.text = "Water aboard  %d L%s  (B to bail)" % [roundi(boat.get(&"water_l")), "  SWAMPED" if frac > 0.9 else ""]
		_water.modulate = Color(1, 0.55, 0.4) if frac > 0.4 else Color(0.7, 0.9, 1)
	else:
		_water.text = ""


## How much water is in the engine, as a meter that turns from amber to red.
func _update_flood() -> void:
	if not is_instance_valid(_vessel) or _vessel.get(&"engine_flood") < 0.005:
		_flood.text = ""
		return
	var f: float = _vessel.get(&"engine_flood")
	var bars := roundi(f * 10.0)
	var meter := "■".repeat(bars) + "□".repeat(10 - bars)
	if _vessel.get(&"hydrolocked"):
		_flood.text = "Engine HYDROLOCKED  %s %d%%  (R to crank it clear)" % [meter, roundi(f * 100.0)]
	else:
		_flood.text = "Engine flooded  %s %d%%" % [meter, roundi(f * 100.0)]
	_flood.modulate = Color(1.0, 0.85, 0.35).lerp(Color(1.0, 0.35, 0.3), f)


static func _compass(v: Vector3) -> String:
	# Godot's -Z is north and +X east.
	var deg := fposmod(rad_to_deg(atan2(v.x, -v.z)), 360.0)
	return ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][int(roundf(deg / 45.0)) % 8]


func _build_compass() -> void:
	_compass_strip = Control.new()
	_compass_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_compass_strip)
	_compass_strip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_compass_strip.position.y = 14
	var bar := Panel.new()
	bar.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.05, 0.08, 0.1, 0.55), 8))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.position = Vector2(-COMPASS_HALF_WIDTH, 0)
	bar.size = Vector2(COMPASS_HALF_WIDTH * 2.0, 30)
	_compass_strip.add_child(bar)
	var centre := ColorRect.new()
	centre.color = Color(1, 1, 1, 0.8)
	centre.position = Vector2(-1, 0)
	centre.size = Vector2(2, 30)
	_compass_strip.add_child(centre)
	for t in ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]:
		_compass_ticks.append(_compass_label(20 if t.length() == 1 else 15))
		_compass_ticks[-1].text = t


func _compass_label(font_size: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override(&"font_size", font_size)
	l.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override(&"outline_size", 5)
	l.custom_minimum_size = Vector2(300, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass_strip.add_child(l)
	return l


## Which way the camera looks, in compass degrees (0 north, 90 east).
static func bearing_of(v: Vector3) -> float:
	return fposmod(rad_to_deg(atan2(v.x, -v.z)), 360.0)


func _update_compass() -> void:
	var cam := get_viewport().get_camera_3d()
	# Out of the way while a menu or the workshop is open.
	var who := get_tree().get_first_node_in_group(&"player")
	var in_menu: bool = who != null and who.get(&"state") == 2
	var minimap := get_node_or_null(^"Minimap") as CanvasItem
	if minimap:
		minimap.visible = not in_menu
	# The money and job card would sit on top of the workshop's panels.
	_money.get_parent().visible = not in_menu
	if in_menu:
		_job_card.visible = false
	if cam == null or in_menu:
		_compass_strip.visible = false
		return
	_compass_strip.visible = true
	var heading := bearing_of(-cam.global_basis.z)
	for i in _compass_ticks.size():
		_place_on_compass(_compass_ticks[i], i * 45.0, heading, 2.0)
	var ids := Locations.ids()
	var target: StringName = &""
	if Jobs.active != null:
		var obj := Jobs.active.current_objective()
		if not obj.is_empty():
			target = obj["location"]
	while _compass_marks.size() < ids.size():
		_compass_marks.append(_compass_label(15))
	var from := cam.global_position
	for i in _compass_marks.size():
		var l := _compass_marks[i]
		if i >= ids.size():
			l.visible = false
			continue
		var p := Locations.position_of(ids[i])
		var flat := Vector3(p.x - from.x, 0.0, p.z - from.z)
		var d := flat.length()
		var gold: bool = ids[i] == target
		l.modulate = Color(1.0, 0.82, 0.3) if gold else (Color(0.6, 0.95, 1.0) if ids[i] == &"town_quay" else Color(1, 1, 1, 0.85))
		_place_on_compass(l, bearing_of(flat), heading, 20.0)
		l.set_meta(&"name", "%s  %d m" % [Locations.name_of(ids[i]), roundi(d)])
		# The job's target gets its name first, then Harbour Town (the dry
		# dock and other places nearby would otherwise crowd it out), then
		# whatever is nearest the middle of the bar.
		var rel: float = absf(wrapf(bearing_of(flat) - heading, -180.0, 180.0))
		l.set_meta(&"priority", rel - (1000.0 if gold else 0.0) - (500.0 if ids[i] == &"town_quay" else 0.0))
	_name_marks()


## Every place gets a small marker on the bar; names go in one row under
## it, best first (the job's target, Harbour Town, then whatever is nearest the middle),
## and a name that would overlap one already shown is left off.
func _name_marks() -> void:
	var shown := _compass_marks.filter(func(l: Label): return l.visible)
	shown.sort_custom(func(a: Label, b: Label): return a.get_meta(&"priority") < b.get_meta(&"priority"))
	var taken: Array[Vector2] = []
	var font := ThemeDB.fallback_font
	for l: Label in shown:
		var name: String = l.get_meta(&"name")
		var w := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var centre := l.position.x + l.size.x * 0.5
		var free := absf(centre) + w * 0.5 < COMPASS_HALF_WIDTH + 60.0
		for span in taken:
			if centre + w * 0.5 + 10.0 > span.x and centre - w * 0.5 - 10.0 < span.y:
				free = false
		if free and taken.size() < 3:
			taken.append(Vector2(centre - w * 0.5, centre + w * 0.5))
			l.text = "▼\n" + name
		else:
			l.text = "▼"


## Put a label on the strip at a compass bearing, or hide it when off the strip.
func _place_on_compass(l: Label, bearing: float, heading: float, y: float) -> void:
	var rel := wrapf(bearing - heading, -180.0, 180.0)
	l.visible = absf(rel) <= COMPASS_FOV_DEG
	l.position = Vector2(rel / COMPASS_FOV_DEG * COMPASS_HALF_WIDTH - l.size.x * 0.5, y)


func _update_money() -> void:
	_money.text = "$%d" % Economy.balance


func _flash_money(amount: int) -> void:
	_money.text = "$%d  (%s$%d)" % [Economy.balance, "+" if amount > 0 else "-", absi(amount)]
	_money_flash = 3.0


func _update_job() -> void:
	var job := Jobs.active
	var who := get_tree().get_first_node_in_group(&"player")
	_job_card.visible = job != null and not (who != null and who.get(&"state") == 2)
	if job == null:
		_job.text = ""
		return
	var obj := job.current_objective()
	var text := "%s\n%s" % [job.title, job.status_text()]
	if not obj.is_empty():
		var target := Locations.position_of(obj["location"])
		var here := get_viewport().get_camera_3d()
		if here:
			var d := Vector2(target.x - here.global_position.x, target.z - here.global_position.z).length()
			text += "\n%d m away" % roundi(d)
	if job.time_limit > 0.0:
		var s := maxi(ceili(job.time_left), 0)
		text += "\nTime left %d:%02d" % [s / 60, s % 60]
	_job.text = text


func _build_instruments() -> void:
	_instruments = PanelContainer.new()
	_instruments.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.05, 0.08, 0.1, 0.72), 10, Vector4(16, 12, 16, 12)))
	_instruments.custom_minimum_size = Vector2(250, 0)
	_instruments.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_instruments)
	_instruments.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 20)
	_instruments.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 4)
	_instruments.add_child(col)
	# The speed, big, then the rest in two columns.
	var speed_row := HBoxContainer.new()
	col.add_child(speed_row)
	_gauges["Speed"] = UiStyle.label("", 30)
	speed_row.add_child(_gauges["Speed"])
	for g in ["Engine", "Throttle", "Fuel", "Wind", "Anchor"]:
		var row := HBoxContainer.new()
		var name := UiStyle.label(g, 15, UiStyle.TEXT_DIM)
		name.custom_minimum_size = Vector2(84, 0)
		row.add_child(name)
		var v := UiStyle.label("down" if g == "Anchor" else "", 16)
		row.add_child(v)
		_gauges[g] = v
		col.add_child(row)
		if g == "Throttle":
			_throttle_bar = _bar(col, UiStyle.ACCENT)
		elif g == "Fuel":
			_fuel_bar = _bar(col, UiStyle.GOLD)
	_instruments.visible = false


func _bar(parent: Node, color: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(0, 5)
	b.add_theme_stylebox_override(&"background", UiStyle.box(Color(1, 1, 1, 0.1), 3))
	b.add_theme_stylebox_override(&"fill", UiStyle.box(color, 3))
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(b)
	return b


func _on_notify(text: String) -> void:
	_notice.text = text
	_notice_time = NOTIFY_SECONDS


func _make_label(preset: Control.LayoutPreset, font_size: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override(&"font_size", font_size)
	l.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override(&"outline_size", 6)
	l.custom_minimum_size = Vector2(900, 0) if preset == Control.PRESET_CENTER_BOTTOM else Vector2(420, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(l)
	l.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE)
	if preset == Control.PRESET_BOTTOM_LEFT:
		l.grow_vertical = Control.GROW_DIRECTION_BEGIN
	elif preset == Control.PRESET_TOP_RIGHT:
		l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	else:
		l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	return l
