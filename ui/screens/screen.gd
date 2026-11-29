class_name Screen
extends CanvasLayer
## Base for the full-screen menus opened from the world: shops, the fish
## market, the job board. Builds a centred panel with a title, your money,
## optional tabs, a scrolling list of cards and a footer; subclasses fill the
## list in `_fill()` (reading `current_tab` if they have tabs).
## Esc or the Close button emits `closed` and frees the screen.

signal closed

var title := ""
var subtitle := ""
## Tab names, set by a subclass before the screen opens. Empty: no tab bar.
var tabs: PackedStringArray = []
var current_tab := 0

var _list: VBoxContainer
var _scroll: ScrollContainer
var _money: Label
var _subtitle_label: Label
var _tab_bar: TabBar


func _ready() -> void:
	layer = 5
	var root := Control.new()
	root.theme = UiStyle.theme()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", UiStyle.box(UiStyle.BG, 12, Vector4(26, 22, 26, 18)))
	panel.custom_minimum_size = Vector2(780, 600)
	root.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH

	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 12)
	panel.add_child(col)

	# Title on the left, money on the right.
	var head := HBoxContainer.new()
	col.add_child(head)
	var t := UiStyle.label(title, 30)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var money := UiStyle.pill("")
	money.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_money = money.get_child(0)
	head.add_child(money)
	_subtitle_label = UiStyle.label(subtitle, 15, UiStyle.TEXT_DIM)
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_subtitle_label)

	if not tabs.is_empty():
		_tab_bar = TabBar.new()
		for name in tabs:
			_tab_bar.add_tab(name)
		_tab_bar.current_tab = clampi(current_tab, 0, tabs.size() - 1)
		_tab_bar.tab_changed.connect(func(i: int):
			current_tab = i
			_scroll.scroll_vertical = 0
			refresh())
		col.add_child(_tab_bar)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 8)
	_scroll.add_child(_list)

	var bottom := HBoxContainer.new()
	col.add_child(bottom)
	var hint := UiStyle.label("Esc closes", 13, Color(UiStyle.TEXT_DIM, 0.7))
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bottom.add_child(hint)
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(110, 38)
	close_btn.pressed.connect(close)
	bottom.add_child(close_btn)

	Economy.balance_changed.connect(_on_balance_changed)
	refresh()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_mouse") or event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	if is_queued_for_deletion():
		return
	closed.emit()
	queue_free()


## Rebuild the list. Subclasses add cards with `add_row()`.
func refresh() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_fill()
	_on_balance_changed(Economy.balance)


## Switch tab from code (as clicking it does).
func select_tab(i: int) -> void:
	current_tab = i
	if _tab_bar:
		_tab_bar.current_tab = i  # emits tab_changed, which refreshes
	else:
		refresh()


func _fill() -> void:
	pass


func set_subtitle(text: String) -> void:
	_subtitle_label.text = text


## A card: a heading, smaller detail text, an optional tag (such as "You have
## 3") and buttons on the right. `buttons` is an array of [label, Callable,
## enabled, main]; the first button is the main (highlighted) one unless it
## says otherwise.
func add_row(heading: String, detail: String, buttons: Array = [], tag := "", tag_color := UiStyle.ACCENT) -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", UiStyle.box(UiStyle.CARD, 8, Vector4(16, 12, 14, 12)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	card.add_child(row)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override(&"separation", 2)
	var top := HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 10)
	top.add_child(UiStyle.label(heading, 18))
	if tag != "":
		var tl := UiStyle.label(tag, 14, tag_color)
		tl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(tl)
	text.add_child(top)
	if detail != "":
		var d := UiStyle.label(detail, 14, UiStyle.TEXT_DIM)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size = Vector2(360, 0)
		text.add_child(d)
	row.add_child(text)
	for i in buttons.size():
		var b: Array = buttons[i]
		var btn := Button.new()
		btn.text = b[0]
		btn.custom_minimum_size = Vector2(104, 38)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.disabled = b.size() > 2 and not b[2]
		var main: bool = b[3] if b.size() > 3 else i == 0
		if main and not btn.disabled:
			btn.add_theme_stylebox_override(&"normal", UiStyle.box(Color(UiStyle.ACCENT, 0.28), 6, Vector4(14, 7, 14, 7)))
			btn.add_theme_stylebox_override(&"hover", UiStyle.box(Color(UiStyle.ACCENT, 0.42), 6, Vector4(14, 7, 14, 7)))
		var cb: Callable = b[1]
		btn.pressed.connect(func(): cb.call(); refresh())
		row.add_child(btn)
	_list.add_child(card)


func add_heading(text: String) -> void:
	var l := UiStyle.label(text.to_upper(), 13, UiStyle.GOLD)
	if _list.get_child_count() > 0:
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 6)
		_list.add_child(gap)
	_list.add_child(l)


## A line of dim text in the list, for "nothing here" and the like.
func add_note(text: String) -> void:
	var l := UiStyle.label(text, 15, UiStyle.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list.add_child(l)


func _on_balance_changed(_b: int) -> void:
	if _money:
		_money.text = "$%d" % Economy.balance
