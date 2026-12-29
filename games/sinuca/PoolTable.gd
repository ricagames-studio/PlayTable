extends Node3D

## O centro das tabelas na textura fica entre x=116..1658 e y=115..772.
## As coordenadas do pano coincidem com o plano XZ da simulação.
const SIZE := Vector2(1774.0 * 2 / 1542, 887.0 / 657)
const COLORS := ["fffdf2", "ffbd0a", "135aff", "f32722", "973bd7", "ff6508", "00974c", "a01932", "10121c"]
const CUES := ["POOL_MAPLE", "POOL_ICE", "POOL_RUBY", "POOL_JADE", "POOL_AURORA", "POOL_CROWN_CUE"]
const SHAFTS := ["efb76f", "8cd6ec", "ef8680", "7ceabb", "c1a2ff", "ffdb7a"]
const GRIPS := ["41232a", "103e63", "8a1027", "035244", "4a2578", "211732"]
const RINGS := ["edc066", "d2f4ff", "ffbf6c", "fff7b5", "6ef9ff", "ffad22"]
const VENUES := preload("venues.png")
const BED := preload("bed.gdshader")
const BALL := preload("ball.gdshader")
const SHADOW := preload("shadow.gdshader")

var camera := Camera3D.new()
var felt := ShaderMaterial.new()
var shaft := StandardMaterial3D.new()
var collar := StandardMaterial3D.new()
var handle := StandardMaterial3D.new()
var inlay := StandardMaterial3D.new()
var backdrop := TextureRect.new()
var stick := Node3D.new()
var cue_length := 0.0
var balls: Array[MeshInstance3D] = []
var shadows: Array[MeshInstance3D] = []
var radius := 0.0
var px := 1.0
var field := Rect2()
var vertical := false
var zoomed := false
var _home := Vector3.ZERO
var _base_size := 0.0
var _falls := {}

func build(r: float) -> void:
	radius = r
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.self_modulate = Color(0.74, 0.76, 0.81)
	backdrop.set_meta("allow_overlay", true)
	get_parent().room.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.rotation.x = -PI / 2
	get_parent().add_child(camera)
	camera.make_current()
	var surface := PlaneMesh.new()
	surface.size = SIZE
	felt.shader = BED
	felt.set_shader_parameter("surface", preload("table.png"))
	_mesh(self, surface, felt)
	var orb := SphereMesh.new()
	orb.radius = r
	orb.height = r * 2
	orb.radial_segments = 32
	orb.rings = 16
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * r * 3.9
	var contact := ShaderMaterial.new()
	contact.shader = SHADOW
	for i in 16:
		var resin := ShaderMaterial.new()
		resin.shader = BALL
		resin.set_shader_parameter("pigment", Color(COLORS[i if i <= 8 else i - 8]))
		resin.set_shader_parameter("stripe", i > 8)
		resin.set_shader_parameter("cue", i == 0)
		balls.append(_mesh(self, orb, resin))
		shadows.append(_mesh(self, plane, contact))
	add_child(stick)
	var length := 0.0
	for section in [[0.008, "2098b2"], [0.032, "fff8df"], [0.012, "25212b"], [0.195, ""],
			[0.008, "inlay"], [0.02, ""], [0.018, "inlay"], [0.02, ""], [0.008, "inlay"], [0.101, ""],
			[0.014, "c5903d"], [0.012, "181524"], [0.024, "fbe395"], [0.25, "41232a"],
			[0.018, "edc066"], [0.45, "181522"]]:
		var cylinder := CylinderMesh.new()
		cylinder.height = section[0]
		cylinder.top_radius = 0.008 + length * 0.009
		cylinder.bottom_radius = 0.008 + (length + cylinder.height) * 0.009
		var paint := StandardMaterial3D.new()
		if section[1] == "":
			paint = shaft
		elif section[1] == "inlay":
			paint = inlay
		elif section[1] == "41232a":
			paint = handle
		elif section[1] in ["c5903d", "edc066"]:
			paint = collar
		else:
			paint.albedo_color = Color(section[1])
		paint.roughness = 0.32
		var piece := _mesh(stick, cylinder, paint)
		piece.rotation.z = -PI / 2
		piece.position.x = -length - cylinder.height / 2
		length += cylinder.height
	cue_length = length


func _mesh(parent: Node, shape: Mesh, material: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = shape
	m.material_override = material
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	return m


static func venue(cloth: int) -> AtlasTexture:
	var photo := AtlasTexture.new()
	photo.atlas = TableRoom.PAINTING if cloth == 0 else VENUES
	var size := photo.atlas.get_size()
	var top := 0.5 if cloth == 2 else 0.0
	var height := 0.32 if cloth == 0 else 0.5
	photo.region = Rect2(0, top * size.y + 3, size.x, height * size.y - 6)
	photo.filter_clip = true
	return photo


func style(cloth: int, cue: int) -> void:
	felt.set_shader_parameter("finish", cloth)
	backdrop.visible = cloth != 0
	if cloth != 0:
		backdrop.texture = venue(cloth)
	shaft.albedo_color = Color(SHAFTS[cue])
	handle.albedo_color = Color(GRIPS[cue])
	collar.albedo_color = Color(RINGS[cue])
	inlay.albedo_color = handle.albedo_color if cue >= 3 else shaft.albedo_color


func frame(area: Rect2, viewport: Vector2, portrait: bool) -> void:
	vertical = portrait
	rotation.y = PI / 2 if vertical else 0.0
	var extent := Vector2(SIZE.y, SIZE.x) if vertical else SIZE
	px = minf(area.size.x / extent.x, area.size.y / extent.y)
	field = Rect2(area.get_center() - extent * px * 0.5, extent * px)
	var offset := (viewport * 0.5 - area.get_center()) / px
	camera.size = viewport.y / px
	camera.position = Vector3(offset.x, 3, offset.y)
	_home = camera.position
	_base_size = camera.size
	zoomed = false


func toggle_zoom(screen: Vector2) -> void:
	if zoomed:
		reset_zoom()
		return
	var focus := camera.project_position(screen, 3.0)
	var center := camera.project_position(field.get_center(), 3.0)
	camera.size = _base_size * 0.5
	camera.position = (_home + center) * 0.5 + (focus - center) * 0.76
	px *= 2.0
	zoomed = true


func reset_zoom() -> void:
	if zoomed:
		camera.position = _home
		camera.size = _base_size
		px *= 0.5
		zoomed = false


func project(p: Vector2) -> Vector2:
	return camera.unproject_position(to_global(Vector3(p.x, radius, p.y)))


func pick(screen: Vector2) -> Vector2:
	var world := camera.project_position(screen, 3.0 - radius)
	var p := to_local(world)
	return Vector2(p.x, p.z)


func aim(p: Vector2, direction: Vector2, pull: float) -> void:
	var tip := p - direction * (radius + 0.012 + pull * 0.21)
	stick.position = Vector3(tip.x, radius * 2.5, tip.y)
	stick.rotation.y = -direction.angle()


func sync(positions: PackedVector2Array, moving: bool, holes: Array) -> void:
	for i in 16:
		var b := balls[i]
		var p := positions[i]
		if p.x > 2:
			if b.visible and not _falls.has(i):
				shadows[i].hide()
				if moving and not Quality3D.reduced_motion():
					_sink(i, holes)
				else:
					b.hide()
			continue
		if _falls.has(i):
			_falls[i].kill()
			_falls.erase(i)
		b.show()
		b.scale = Vector3.ONE
		var next := Vector3(p.x, radius, p.y)
		var step := next - b.position
		if moving and step.length() > 0.00001:
			b.rotate(Vector3.UP.cross(step).normalized(), step.length() / radius)
		elif not moving:
			b.basis = Basis.IDENTITY
		b.position = next
		shadows[i].show()
		shadows[i].position = Vector3(p.x + 0.004, 0.0006, p.y + 0.006)


# A física mede a boca junto às tabelas. No acabamento, o centro da
# abertura fica alguns milímetros além dela e guia o toque e a queda.
func pocket_center(hole: Array) -> Vector2:
	return Vector2(hole[0] * 1.014, hole[1] * (1.126 if hole[0] == 0 else 1.03))


func _sink(i: int, holes: Array) -> void:
	var b := balls[i]
	var nearest := Vector3(5, 0, 5)
	for hole in holes:
		var center := pocket_center(hole)
		var p := Vector3(center.x, radius, center.y)
		if b.position.distance_to(p) < b.position.distance_to(nearest):
			nearest = p
	var tween := create_tween()
	_falls[i] = tween
	tween.tween_property(b, "position", nearest, 0.09)
	tween.parallel().tween_property(b, "scale", Vector3.ONE * 0.03, 0.15)
	tween.tween_callback(b.hide)
	tween.tween_callback(func() -> void: _falls.erase(i))
