class_name MeshSafe
extends RefCounted
## BoxMesh / CylinderMesh / ... (PrimitiveMesh) have no surface_get_primitive_type(): calling it crashed the call ("Nonexistent function ... in base 'BoxMesh'").
## Imported glb meshes are ArrayMesh. Every primitive mesh is built from triangles.

static func prim(m: Mesh, s: int) -> int:
	if m is ArrayMesh:
		return (m as ArrayMesh).surface_get_primitive_type(s)
	return Mesh.PRIMITIVE_TRIANGLES
