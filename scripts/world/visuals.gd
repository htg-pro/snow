extends RefCounted
## Visuals — shared materials, colors and mesh constants for the world.
## Exact values recovered from Resources/materials/*.mat in the AssetRipper
## export; mesh resources mirror the 93 extracted OBJ meshes in
## assets/meshes/ (props/, fields/).

const MESH_PROPS := "res://assets/meshes/props/"
const MESH_CHARS := "res://assets/meshes/characters/"

# character/racer materials (exact _Color from Player/NPC1-3)
const PLAYER_MAT_COLOR := Color(0.990566, 0.0, 0.0)
const NPC_COLORS := [
	Color(0.033430457, 1.0, 0.0),
	Color(0.057249546, 0.0, 1.0),
	Color(0.46446085, 0.0, 1.0),
]

# RateCube lane (exact _Color from ratecube/RateCube0-5.mat)
const RATECUBE_COLORS := [
	Color(1.0, 0.54082924, 0.0),
	Color(1.0, 0.9118239, 0.0),
	Color(0.17572784, 1.0, 0.0),
	Color(0.0, 0.16342592, 1.0),
	Color(0.7239251, 0.0, 1.0),
	Color(1.0, 1.0, 1.0),
]

const SNOW := Color(0.92, 0.95, 1.0)
const ICE_BLUE := Color(0.62, 0.86, 1.0)
const WOOD := Color(0.62, 0.42, 0.22)
const MAGMA := Color(1.0, 0.42, 0.08)
const DARK_FLOOR := Color(0.22, 0.16, 0.7)  # night abyss under the lanes
const SNOW_GREY := Color(0.88, 0.9, 0.94)

# --- recovered prop meshes ---
static func mesh(path: String) -> Mesh:
	return load(path) if ResourceLoader.exists(path) else null


static func trolley_cart() -> Mesh: return mesh(MESH_PROPS + "trolley_cart.obj")
static func ski_l() -> Mesh: return mesh(MESH_PROPS + "ski_l.obj")
static func ski_r() -> Mesh: return mesh(MESH_PROPS + "ski_r.obj")
static func ski_pole() -> Mesh: return mesh(MESH_PROPS + "ski_pole.obj")
static func pine1() -> Mesh: return mesh(MESH_PROPS + "pine1.obj")
static func pine2() -> Mesh: return mesh(MESH_PROPS + "pine2.obj")
static func rails() -> Mesh: return mesh(MESH_PROPS + "rails.obj")
static func lightbulb() -> Mesh: return mesh(MESH_PROPS + "lightbulb.obj")


static func snow_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = SNOW
	m.roughness = 0.95
	return m


static func solid_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.82
	return m


static func unlit(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
