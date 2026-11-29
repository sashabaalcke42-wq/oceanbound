class_name UiStyle
## One look for every menu and panel: colours, rounded panels and cards, and
## a Theme for buttons, tabs, scroll bars and text fields. Menus set
## `theme = UiStyle.theme()` on their root Control; the rest inherits it.

const BG := Color(0.07, 0.1, 0.13, 0.96)
const PANEL := Color(0.07, 0.1, 0.13, 0.86)
const CARD := Color(1, 1, 1, 0.045)
const CARD_HOVER := Color(1, 1, 1, 0.08)
const ACCENT := Color(0.33, 0.78, 0.86)
const GOLD := Color(0.98, 0.82, 0.42)
const GOOD := Color(0.55, 0.94, 0.65)
const BAD := Color(1.0, 0.55, 0.48)
const TEXT := Color(0.93, 0.95, 0.97)
const TEXT_DIM := Color(0.66, 0.72, 0.78)

static var _theme: Theme


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 16
	t.set_color(&"font_color", &"Label", TEXT)

	# Buttons: flat, rounded, with a clear hover and a teal pressed state.
	t.set_stylebox(&"normal", &"Button", box(Color(1, 1, 1, 0.08), 6, Vector4(14, 7, 14, 7)))
	t.set_stylebox(&"hover", &"Button", box(Color(1, 1, 1, 0.15), 6, Vector4(14, 7, 14, 7)))
	t.set_stylebox(&"pressed", &"Button", box(Color(ACCENT, 0.45), 6, Vector4(14, 7, 14, 7)))
	t.set_stylebox(&"hover_pressed", &"Button", box(Color(ACCENT, 0.55), 6, Vector4(14, 7, 14, 7)))
	t.set_stylebox(&"disabled", &"Button", box(Color(1, 1, 1, 0.03), 6, Vector4(14, 7, 14, 7)))
	var focus := box(Color(0, 0, 0, 0), 6)
	focus.draw_center = false
	focus.set_border_width_all(2)
	focus.border_color = Color(ACCENT, 0.8)
	t.set_stylebox(&"focus", &"Button", focus)
	t.set_color(&"font_color", &"Button", TEXT)
	t.set_color(&"font_hover_color", &"Button", Color.WHITE)
	t.set_color(&"font_pressed_color", &"Button", Color.WHITE)
	t.set_color(&"font_hover_pressed_color", &"Button", Color.WHITE)
	t.set_color(&"font_disabled_color", &"Button", Color(TEXT_DIM, 0.5))

	# Tabs: an underline under the chosen one.
	var tab := box(Color(0, 0, 0, 0), 0, Vector4(16, 8, 16, 8))
	var tab_on := box(Color(1, 1, 1, 0.06), 6, Vector4(16, 8, 16, 6))
	tab_on.corner_radius_bottom_left = 0
	tab_on.corner_radius_bottom_right = 0
	tab_on.border_width_bottom = 3
	tab_on.border_color = ACCENT
	t.set_stylebox(&"tab_unselected", &"TabBar", tab)
	t.set_stylebox(&"tab_hovered", &"TabBar", box(Color(1, 1, 1, 0.04), 6, Vector4(16, 8, 16, 8)))
	t.set_stylebox(&"tab_selected", &"TabBar", tab_on)
	t.set_stylebox(&"tab_focus", &"TabBar", StyleBoxEmpty.new())
	t.set_color(&"font_unselected_color", &"TabBar", TEXT_DIM)
	t.set_color(&"font_hovered_color", &"TabBar", TEXT)
	t.set_color(&"font_selected_color", &"TabBar", Color.WHITE)
	t.set_font_size(&"font_size", &"TabBar", 17)

	# Slim scroll bars.
	for bar in [&"VScrollBar", &"HScrollBar"]:
		t.set_stylebox(&"scroll", bar, box(Color(1, 1, 1, 0.04), 4, Vector4(3, 3, 3, 3)))
		t.set_stylebox(&"grabber", bar, box(Color(1, 1, 1, 0.22), 4))
		t.set_stylebox(&"grabber_highlight", bar, box(Color(1, 1, 1, 0.35), 4))
		t.set_stylebox(&"grabber_pressed", bar, box(Color(ACCENT, 0.6), 4))

	# Text fields.
	var edit := box(Color(0, 0, 0, 0.3), 6, Vector4(10, 6, 10, 6))
	edit.set_border_width_all(1)
	edit.border_color = Color(1, 1, 1, 0.12)
	t.set_stylebox(&"normal", &"LineEdit", edit)
	var edit_focus: StyleBoxFlat = edit.duplicate()
	edit_focus.border_color = ACCENT
	t.set_stylebox(&"focus", &"LineEdit", edit_focus)

	t.set_stylebox(&"panel", &"PanelContainer", box(PANEL, 10, Vector4(14, 14, 14, 14)))
	t.set_stylebox(&"panel", &"TooltipPanel", box(Color(0.05, 0.07, 0.09, 0.97), 6, Vector4(10, 6, 10, 6)))
	t.set_stylebox(&"panel", &"PopupMenu", box(Color(0.07, 0.1, 0.13, 0.98), 8, Vector4(6, 6, 6, 6)))
	t.set_stylebox(&"hover", &"PopupMenu", box(Color(ACCENT, 0.35), 4))
	var sep := StyleBoxLine.new()
	sep.color = Color(1, 1, 1, 0.08)
	t.set_stylebox(&"separator", &"HSeparator", sep)
	_theme = t
	return t


## A rounded flat box. `pad` is left, top, right, bottom content margins.
static func box(color: Color, radius := 8, pad := Vector4(-1, -1, -1, -1)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	if pad.x >= 0.0:
		sb.content_margin_left = pad.x
		sb.content_margin_top = pad.y
		sb.content_margin_right = pad.z
		sb.content_margin_bottom = pad.w
	return sb


## A label in the house style: `size` in points, dim for secondary text.
static func label(text: String, size := 16, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	return l


## A small rounded tag, such as the money in a menu's corner.
static func pill(text: String, color := GOLD) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override(&"panel", box(Color(color, 0.14), 14, Vector4(12, 4, 12, 4)))
	p.add_child(label(text, 17, color))
	return p
