extends RefCounted
## Shared enamel, gold and navy palette for the field HUD and campus atlas.
## Keep the UI at native resolution for readable Chinese labels.
static func frame(fill: Color, rim: Color, x:=8, y:=3) -> StyleBoxFlat:
	var skin:=StyleBoxFlat.new()
	skin.bg_color=fill
	skin.border_color=rim
	skin.set_border_width_all(2)
	skin.set_content_margin_all(y)
	skin.content_margin_left=x
	skin.content_margin_right=x
	skin.anti_aliasing=false
	return skin

static func panel() -> StyleBoxFlat:
	var skin:=frame(Color("152f40f8"),Color("447176"),15,11)
	skin.border_width_top=3
	skin.shadow_color=Color("09192770")
	skin.shadow_offset=Vector2(2,3)
	skin.shadow_size=1
	return skin

static func create() -> Theme:
	var theme:=AppUI.theme()
	theme.default_font_size=15
	var states:={
		"normal":["234858","335d68","f8f2da"],
		"hover":["236b6c","73cda9","fff6d6"],
		"pressed":["195454","ffbf61","ffdd89"],
		"disabled":["183241","234654","a2babd"]
	}
	for kind in ["Button","OptionButton"]:
		for state: String in states:
			var ramp:Array=states[state]
			var skin:=frame(Color(ramp[0]),Color(ramp[1]),7,4)
			skin.border_width_bottom=3
			if kind=="OptionButton": skin.content_margin_right=24
			theme.set_stylebox(state,kind,skin)
			theme.set_color("font_color" if state=="normal" else "font_"+state+"_color",kind,Color(ramp[2]))
		theme.set_stylebox("focus",kind,frame(Color.TRANSPARENT,Color("ffcb73")))
	theme.set_stylebox("panel","PanelContainer",panel())
	theme.set_stylebox("normal","LineEdit",frame(Color("0f2433"),Color("315761"),9,4))
	theme.set_stylebox("focus","LineEdit",frame(Color("0f2433"),Color("75cca1"),9,4))
	theme.set_color("font_placeholder_color","LineEdit",Color("aac7c5"))
	return theme
