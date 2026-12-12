extends MeshInstance3D

const FADE_SHADER := """
	shader_type spatial;
	render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never;
	uniform float opacity;
	void vertex() { POSITION = vec4(VERTEX.xy, 0.5, 1.0); }
	void fragment() { ALBEDO = vec3(0.0); ALPHA = opacity; FOG = vec4(0.0); }
	"""

var ink := ShaderMaterial.new()

func _ready() -> void:
	var shader := Shader.new()
	shader.code = FADE_SHADER
	ink.shader = shader
	ink.render_priority = 124
	var quad := QuadMesh.new()
	quad.size = Vector2(2,2)
	quad.material = ink
	mesh = quad
	position.z = -1
	extra_cull_margin = 64
	ignore_occlusion_culling = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hide()

func shade(alpha: float) -> void:
	visible = alpha > .001
	if visible: ink.set_shader_parameter("opacity", clampf(alpha,0,1))

func transition(t: float) -> void:
	shade(smoothstep(.03,.44,t) * (1.0 - smoothstep(.56,.97,t)))
