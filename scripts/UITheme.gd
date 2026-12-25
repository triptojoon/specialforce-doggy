extends RefCounted
class_name UITheme

static var font_bold: FontFile
static var font_reg: FontFile

static func ensure_fonts() -> void:
	if font_bold == null:
		font_bold = load("res://assets/fonts/Galmuri11-Bold.ttf")
		# 웹에는 컴퓨터의 이모지 글꼴이 없어서 하트와 아이콘용 글꼴을 붙여 준다
		if OS.has_feature("web"):
			var extra: Array[Font] = [load("res://assets/fonts/web/symbols.ttf"), load("res://assets/fonts/web/emoji.ttf")]
			font_bold.fallbacks = extra
	if font_reg == null and not OS.has_feature("web"):
		font_reg = load("res://assets/fonts/Galmuri11.ttf")

static func make_panel_style(bg: Color, border: Color, border_w: int = 3, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 3)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb

static func style_label(lbl: Label, size: int, color: Color = Color.WHITE, outline_sz: int = 3) -> void:
	ensure_fonts()
	if font_bold:
		lbl.add_theme_font_override("font", font_bold)
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12, 0.95))
	lbl.add_theme_constant_override("outline_size", outline_sz)

static func make_button(text: String, accent: Color, font_size: int = 18) -> Button:
	ensure_fonts()
	var btn := Button.new()
	btn.text = text
	if font_bold:
		btn.add_theme_font_override("font", font_bold)
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.7))
	btn.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	btn.add_theme_constant_override("outline_size", 3)

	var normal := make_panel_style(Color(accent.r * 0.35, accent.g * 0.35, accent.b * 0.35, 0.95), accent, 3, 10)
	var hover := make_panel_style(Color(accent.r * 0.55, accent.g * 0.55, accent.b * 0.55, 0.98), Color.WHITE, 3, 10)
	var pressed := make_panel_style(Color(accent.r * 0.25, accent.g * 0.25, accent.b * 0.25, 0.98), accent, 3, 10)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	return btn
