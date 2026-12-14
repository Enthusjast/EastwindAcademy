class_name AppUI
extends RefCounted

const INK = Color("e2ecef")
const MUTED = Color("90a9b7")
const MINT = Color("75e1b1")
const GOLD = Color("f2cc79")

static func label(text: String, size: int = 16, color: Color = INK) -> Label:
	var n = Label.new()
	n.text = text
	n.add_theme_font_size_override("font_size", size)
	n.add_theme_color_override("font_color", color)
	return n

static func paragraph(text: String, size: int = 16, color: Color = MUTED) -> Label:
	var n = label(text, size, color)
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return n

static func button(text: String, callback: Callable = Callable()) -> Button:
	var n = Button.new()
	n.text = text
	n.custom_minimum_size.y = 42
	n.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if callback.is_valid():
		n.pressed.connect(callback)
	return n

static func column(spacing: int = 12) -> VBoxContainer:
	var n = VBoxContainer.new()
	n.add_theme_constant_override("separation", spacing)
	return n

static func row(spacing: int = 12) -> HBoxContainer:
	var n = HBoxContainer.new()
	n.add_theme_constant_override("separation", spacing)
	return n

static func expand(n: Control) -> Control:
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return n

static func box(color: Color, radius: int = 10) -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 12
	s.content_margin_bottom = 12
	return s

static func panel() -> PanelContainer:
	var n = PanelContainer.new()
	n.add_theme_stylebox_override("panel", box(Color("172b3a")))
	return n

static func margin(parent: Control, amount: int = 24) -> MarginContainer:
	var n = MarginContainer.new()
	n.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		n.add_theme_constant_override("margin_" + side, amount)
	parent.add_child(n)
	return n

static func theme() -> Theme:
	var t = Theme.new()
	var font = SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC"])
	t.default_font = font
	t.default_font_size = 16
	t.set_color("font_color", "Label", INK)
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_stylebox("normal", "Button", box(Color("263f50"), 7))
	t.set_stylebox("hover", "Button", box(Color("365a68"), 7))
	t.set_stylebox("pressed", "Button", box(Color("356453"), 7))
	t.set_stylebox("disabled", "Button", box(Color("192834"), 7))
	var focus = box(Color(0, 0, 0, 0), 7)
	focus.border_color = MINT
	focus.set_border_width_all(2)
	t.set_stylebox("focus", "Button", focus)
	t.set_stylebox("panel", "PanelContainer", box(Color("172b3a")))
	for typ in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", typ, box(Color("0c1b28"), 7))
		t.set_stylebox("focus", typ, focus)
		t.set_color("font_color", typ, INK)
		t.set_color("caret_color", typ, MINT)
	t.set_stylebox("background", "ProgressBar", box(Color("0a1822"), 4))
	t.set_stylebox("fill", "ProgressBar", box(MINT, 4))
	return t
