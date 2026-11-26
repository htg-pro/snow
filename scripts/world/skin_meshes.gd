extends RefCounted
## SkinMeshes — assembles a character from the 93 recovered OBJ meshes.
## All the Stickman parts share a bind pose (body center ~(0,0.92,0), ~1.85 m
## tall), so stacking them at the origin gives a posed racer with no rigging.
##
## The 3D art is single-color per racer — exactly like the original, where
## Player.mat / NPC1-3.mat tint the whole character (player red 0.99,0,0,
## NPC green/blue/purple). Skin meshes add silhouette detail; the color still
## comes from the character material, matching the screenshots.

const MESH_ROOT := "res://assets/meshes/characters/"

# skin id (master `skin` table) -> extra mesh parts layered over `body`.
# The base body is always added first.
const SKIN_PARTS := {
	1: [],                                  # HyperCasual — plain body
	2: ["Deer_costume_323", "Stickman_Deer_horns_331", "Stickman_Deer_nose_315"],
	3: ["Stickman_Snowman_cap_354", "Stickman_Snowman_scarf_352",
		"Stickman_Snowman_mittens_353", "Stickman_Snowman_carrot_355"],
	4: ["Dress_324"],                       # Girl
	5: ["Stickman_heads_Santa_cap_312", "Stickman_heads_Santa_breard_334",
		"Stickman_heads_Santa_nose_348", "Stickman_heads_Santa_pants_328",
		"Stickman_heads_Santa_boots_341"],   # Santa
	6: ["Stickman_New_Year_Elf_cap_314", "Stickman_New_Year_Elf_top_322",
		"Stickman_New_Year_Elf_pants_336", "Stickman_New_Year_Elf_boots_330"],
	7: ["Apron_309", "Polo_01_326"],        # Clerk
	8: ["Coveralls_308", "Helment_329"],    # Fireman
	9: ["Coveralls_308", "Cap_01_320"],     # Worker
}

## Most parts were exported in the shared bind pose and drop straight onto the
## body. A few (props authored at the origin at their own scale) need placing:
## offset + uniform scale, measured from their OBJ bounds.
const PART_XFORM := {
	"Stickman_heads_Santa_nose_348": [Vector3(0, 1.52, -0.30), 0.09],
	"Stickman_Snowman_carrot_355": [Vector3(0, 1.52, -0.34), 0.13],
	"Helment_329": [Vector3(0, 1.28, -0.05), 0.115],
	"Hat_332": [Vector3(0, 1.70, 0), 0.5],
}

# name -> skin id, from the master `skin` table. Match both spellings so the
# shop's portraits and the world builder agree.
static func skin_id_for_name(n: String) -> int:
	var key := n.to_snake_case().replace("-", "_")
	match key:
		"hyper_casual": return 1
		"deer": return 2
		"snowman": return 3
		"girl": return 4
		"santa": return 5
		"new_year_elf": return 6
		"clerk": return 7
		"fireman": return 8
		"worker": return 9
	return 1


## The mesh resource for a part name. Cached; returns null on a bad path.
static func mesh(part: String) -> Mesh:
	var p := MESH_ROOT + part + ".obj"
	if not ResourceLoader.exists(p):
		return null
	return load(p)


static func base_body_mesh() -> Mesh:
	return mesh("body")


## Builds a list of MeshInstance3D for the given skin, all sharing `mat`.
## body is added first so part meshes land on top of it.
static func build_parts(skin_id: int, mat: Material) -> Array[MeshInstance3D]:
	var parts: Array = SKIN_PARTS.get(skin_id, [])
	var out: Array[MeshInstance3D] = []
	var body_mesh := base_body_mesh()
	if body_mesh:
		out.append(_instance(body_mesh, mat, "Body"))
	for p in parts:
		var m := mesh(p)
		if m:
			out.append(_instance(m, mat, p))
	return out


static func _instance(m: Mesh, mat: Material, part_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.name = part_name
	if mat:
		mi.material_override = mat
	if PART_XFORM.has(part_name):
		var x: Array = PART_XFORM[part_name]
		mi.position = x[0]
		var s: float = x[1]
		mi.scale = Vector3(s, s, s)
	return mi
