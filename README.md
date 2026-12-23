# GmshSTL

[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://Aminofa70.github.io/GmshSTL.jl/stable/)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://Aminofa70.github.io/GmshSTL.jl/dev/)
[![Build Status](https://github.com/Aminofa70/GmshSTL.jl/actions/workflows/CI.yml/badge.svg?branch=main)](https://github.com/Aminofa70/GmshSTL.jl/actions/workflows/CI.yml?query=branch%3Amain)
[![Coverage](https://codecov.io/gh/Aminofa70/GmshSTL.jl/branch/main/graph/badge.svg)](https://codecov.io/gh/Aminofa70/GmshSTL.jl)

## About GmshSTL

GmshSTL fills a closed triangle surface (for example, one loaded from an STL file) with
tetrahedra using [Gmsh](https://gmsh.info/). The result can be used directly in Julia, or
saved as a Gmsh `.msh` file and loaded as a
[Ferrite.jl](https://ferrite-fem.github.io/Ferrite.jl/stable/) grid with
[FerriteGmsh.jl](https://github.com/Ferrite-FEM/FerriteGmsh.jl) for finite element analysis.

```
surface (F, V) ──gmsh_mesh_stl──▶ TetMesh ──convert_to_gmsh──▶ .msh file ──FerriteGmsh.togrid──▶ Ferrite grid
```

## Installation

GmshSTL is not registered yet. Install it from GitHub (Julia 1.11 or newer):

```julia
using Pkg
Pkg.add(url = "https://github.com/Aminofa70/GmshSTL.jl")
```

## Quick start

```julia
using GmshSTL, FileIO, Comodo, Geogram, FerriteGmsh

# 1. Load a surface mesh and get faces F and vertices V
M = load(joinpath(GmshSTL_dir(), "assets", "stl", "cube_3holes.stl"))
F = tofaces(GeometryBasics.faces(M))
V = topoints(GeometryBasics.coordinates(M))
F, V, _, _ = mergevertices(F, V)   # STL repeats vertices per triangle; merge them

# 2. (optional) remesh the surface to get good-quality triangles
F, V = ggremesh(F, V; nb_pts = 5000)

# 3. Fill the surface with tetrahedra
tet_mesh = gmsh_mesh_stl(F, V; min_length = 0.05, max_length = 0.2)
# TetMesh(… nodes, … tetrahedra, … boundary triangles)

# 4. Save it as a .msh file
output_path = convert_to_gmsh(tet_mesh, "cube_3holes.msh"; msh_version = 2.2)

# 5. Load it as a Ferrite grid
grid = FerriteGmsh.togrid(output_path)
```

A full example with visualization is in [`demos/demo_0001_cube_with_hole.jl`](demos/demo_0001_cube_with_hole.jl).

## Functions

### `gmsh_mesh_stl`: make the tetrahedral mesh

```julia
tet_mesh = gmsh_mesh_stl(F, V; algorithm3d = 1, min_length = 0.0, max_length = 1e22,
                         optimize_netgen = true, quality = 2, angle_tol = 0.05,
                         verbosity = 2)
```

What it does:

1. Writes the triangles `(F, V)` to a temporary STL file.
2. Loads that STL into Gmsh as the boundary surface and builds a volume from it.
3. Generates a tetrahedral mesh inside the volume.
4. Reads the mesh back from Gmsh, deletes the temporary STL, and returns a `TetMesh`.

Nothing is written to disk. If Gmsh cannot create any tetrahedra, usually because the surface
is not closed, the function throws an error.

**Inputs**

| Argument | What it is | Default |
|---|---|---|
| `F` | Triangles: a vector of 3 vertex indices each, e.g. `[(1,2,3), (1,3,4), …]` | required |
| `V` | Vertex coordinates: a vector of 3D points, e.g. `[Point(0.0,0.0,0.0), …]` | required |
| `algorithm3d` | Gmsh 3D algorithm: `1` Delaunay, `4` Frontal, `7` MMG3D, `10` HXT | `1` |
| `min_length` | Smallest allowed element size (same units as `V`) | `0.0` |
| `max_length` | Largest allowed element size (same units as `V`) | `1e22` (no limit) |
| `optimize_netgen` | Improve element quality with the Netgen optimizer | `true` |
| `quality` | Quality measure Gmsh uses while optimizing (`Mesh.QualityType`) | `2` |
| `angle_tol` | Angle tolerance for detecting overlapping facets (`Mesh.AngleToleranceFacetOverlap`) | `0.05` |
| `verbosity` | How much Gmsh prints: `0` nothing, `2` errors and warnings, `5` everything | `2` |

**Output: `TetMesh`**

| Field | What it is |
|---|---|
| `tet_mesh.V` | Node coordinates, `V[i] = (x, y, z)` |
| `tet_mesh.E` | Tetrahedra, 4 node indices into `V` each |
| `tet_mesh.F` | Boundary triangles, 3 node indices into `V` each |

All indices start at 1.

### `convert_to_gmsh`: save the mesh as a `.msh` file

```julia
convert_to_gmsh(tet_mesh, output_path; msh_version = 4.1)
```

Writes `tet_mesh` to `output_path` and returns `output_path`. The output folder is created if it
does not exist. The tetrahedra are stored in a physical group named `"volume"` and the boundary
triangles in a group named `"boundary"`, so `FerriteGmsh.togrid` gives you a `"boundary"`
facet set to apply boundary conditions on.

| Argument | What it is | Default |
|---|---|---|
| `tet_mesh` | The `TetMesh` returned by `gmsh_mesh_stl` | required |
| `output_path` | Where to save the `.msh` file | required |
| `msh_version` | Format version of the file: `4.1` or `2.2` (see below) | `4.1` |

### `GmshSTL_dir`

`GmshSTL_dir()` returns the root folder of the package, useful for finding the example files
in `assets/`.

## Notes

### Requirements on the surface

- **It must be closed (watertight).** If the surface has holes or gaps, Gmsh cannot build a
  volume and `gmsh_mesh_stl` throws an error.
- **It must not intersect itself.**
- **Vertices should be merged.** STL files store each triangle's corners separately; use
  `mergevertices` (Comodo) so that neighbouring triangles share vertices.
- **Triangle orientation does not matter.**

### Choosing `min_length` and `max_length`

These are in the same units as your coordinates, so pick them relative to the size of your
model. Values larger than the model have no effect: the tetrahedra then simply follow the
size of the surface triangles. A good start is a `max_length` close to the average edge
length of your surface triangles.

### What `msh_version` means

`.msh` is Gmsh's own mesh file format, and it has had several versions over the years.
`msh_version` chooses which one is written:

- **`4.1`**: the current format and Gmsh's default. It also stores how the mesh is
  organised into geometric entities (surfaces, volumes).
- **`2.2`**: the older format. It is simpler and is read by more third-party tools
  (for example older meshio or FEniCS readers).

Both contain the same nodes and tetrahedra, and FerriteGmsh reads both. Use `2.2` if another
program needs to read the file; otherwise either works.
