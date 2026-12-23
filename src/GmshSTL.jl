module GmshSTL

using Gmsh
using LinearAlgebra
export TetMesh, gmsh_mesh_stl, convert_to_gmsh, GmshSTL_dir

"""
    TetMesh

Tetrahedral mesh returned by [`gmsh_mesh_stl`](@ref).

# Fields

- `V::Vector{NTuple{3,Float64}}`: node coordinates, `V[i] = (x, y, z)`
- `E::Vector{NTuple{4,Int}}`: tetrahedra, 4 node indices into `V` each (1-based)
- `F::Vector{NTuple{3,Int}}`: boundary triangles, 3 node indices into `V` each (1-based)

Save it as a Gmsh `.msh` file with [`convert_to_gmsh`](@ref).
"""
struct TetMesh
    V::Vector{NTuple{3,Float64}}
    E::Vector{NTuple{4,Int}}
    F::Vector{NTuple{3,Int}}
end

Base.show(io::IO, m::TetMesh) = print(io, "TetMesh(", length(m.V), " nodes, ",
    length(m.E), " tetrahedra, ", length(m.F), " boundary triangles)")

# Write the triangles (F, V) as an ASCII STL file
function write_stl(path, F, V)
    open(path, "w") do io
        println(io, "solid surface")
        for f in F
            v1, v2, v3 = V[f[1]], V[f[2]], V[f[3]]
            n = cross(v2 - v1, v3 - v1)
            nm = norm(n)
            n = nm > 0 ? n / nm : n
            println(io, "  facet normal $(n[1]) $(n[2]) $(n[3])")
            println(io, "    outer loop")
            for v in (v1, v2, v3)
                println(io, "      vertex $(v[1]) $(v[2]) $(v[3])")
            end
            println(io, "    endloop")
            println(io, "  endfacet")
        end
        println(io, "endsolid surface")
    end
end

"""
    gmsh_mesh_stl(F, V; algorithm3d=1, min_length=0.0, max_length=1e22,
                  optimize_netgen=true, quality=2, angle_tol=0.05,
                  verbosity=2) -> TetMesh

Fill the closed triangle surface `(F, V)` with tetrahedra using Gmsh and return
the result as a [`TetMesh`](@ref). Nothing is written to disk; use
[`convert_to_gmsh`](@ref) to save the mesh as a `.msh` file.

# Arguments

- `F`: triangles, each a collection of 3 vertex indices into `V`
- `V`: vertex coordinates, each a 3D point

# Keyword arguments

- `algorithm3d`: Gmsh 3D meshing algorithm: `1` Delaunay, `4` Frontal, `7` MMG3D, `10` HXT
- `min_length`: smallest allowed element size (same units as `V`)
- `max_length`: largest allowed element size (same units as `V`)
- `optimize_netgen`: improve element quality with the Netgen optimizer
- `quality`: quality measure used by Gmsh (`Mesh.QualityType`)
- `angle_tol`: angle tolerance for detecting overlapping facets
  (`Mesh.AngleToleranceFacetOverlap`)
- `verbosity`: Gmsh output level: `0` silent, `2` errors and warnings, `5` everything

# Notes

- `(F, V)` must be a closed, watertight surface that does not intersect itself;
  otherwise an error is thrown.
- Triangle orientation does not matter.
"""
function gmsh_mesh_stl(F, V; algorithm3d=1, min_length=0.0, max_length=1e22,
                       optimize_netgen=true, quality=2, angle_tol=0.05, verbosity=2)
    tmp_stl = tempname() * ".stl"
    write_stl(tmp_stl, F, V)

    gmsh.initialize()
    try
        gmsh.option.setNumber("General.Verbosity", verbosity)
        gmsh.option.setNumber("Mesh.Algorithm3D", algorithm3d)
        gmsh.option.setNumber("Mesh.CharacteristicLengthMin", min_length)
        gmsh.option.setNumber("Mesh.CharacteristicLengthMax", max_length)
        gmsh.option.setNumber("Mesh.OptimizeNetgen", optimize_netgen)
        gmsh.option.setNumber("Mesh.QualityType", quality)
        gmsh.option.setNumber("Mesh.AngleToleranceFacetOverlap", angle_tol)

        # Use the STL surface as the boundary of one volume and mesh it
        gmsh.merge(tmp_stl)
        surfaces = gmsh.model.getEntities(2)
        loop = gmsh.model.geo.addSurfaceLoop([tag for (_, tag) in surfaces])
        gmsh.model.geo.addVolume([loop])
        gmsh.model.geo.synchronize()
        gmsh.model.mesh.generate(3)

        # Read the mesh back from Gmsh and renumber nodes to 1..N
        tags, coords, _ = gmsh.model.mesh.getNodes()
        index = Dict(tag => i for (i, tag) in enumerate(tags))
        Vout = [(coords[3i-2], coords[3i-1], coords[3i]) for i in eachindex(tags)]
        _, tet_nodes = gmsh.model.mesh.getElementsByType(4)  # 4-node tetrahedra
        _, tri_nodes = gmsh.model.mesh.getElementsByType(2)  # 3-node triangles
        E = [ntuple(j -> index[tet_nodes[4(i-1)+j]], 4) for i in 1:length(tet_nodes)÷4]
        Fout = [ntuple(j -> index[tri_nodes[3(i-1)+j]], 3) for i in 1:length(tri_nodes)÷3]

        isempty(E) && error("Gmsh generated no tetrahedra. The input surface is " *
                            "probably not closed/watertight, or it intersects itself.")
        return TetMesh(Vout, E, Fout)
    finally
        gmsh.finalize()
        rm(tmp_stl, force=true)
    end
end

"""
    convert_to_gmsh(mesh::TetMesh, output_path; msh_version=4.1)

Write `mesh` to a Gmsh `.msh` file at `output_path` and return `output_path`.
The output folder is created if it does not exist.

The tetrahedra are stored in a physical group named `"volume"` and the boundary
triangles in a physical group named `"boundary"`, so FerriteGmsh creates a
`"boundary"` facet set when the file is loaded with `FerriteGmsh.togrid`.

# Keyword arguments

- `msh_version`: `.msh` format version: `4.1` (current Gmsh format) or `2.2`
  (older format, read by more third-party tools)
"""
function convert_to_gmsh(mesh::TetMesh, output_path; msh_version=4.1)
    mkpath(dirname(abspath(output_path)))
    gmsh.initialize()
    try
        gmsh.option.setNumber("General.Verbosity", 0)
        gmsh.option.setNumber("Mesh.MshFileVersion", msh_version)
        gmsh.model.add("tetmesh")
        surf = gmsh.model.addDiscreteEntity(2)
        vol = gmsh.model.addDiscreteEntity(3, -1, [surf])
        gmsh.model.mesh.addNodes(3, vol, collect(1:length(mesh.V)),
                                 [c for v in mesh.V for c in v])
        gmsh.model.mesh.addElementsByType(surf, 2, Int[], [i for f in mesh.F for i in f])
        gmsh.model.mesh.addElementsByType(vol, 4, Int[], [i for e in mesh.E for i in e])
        gmsh.model.addPhysicalGroup(2, [surf], -1, "boundary")
        gmsh.model.addPhysicalGroup(3, [vol], -1, "volume")
        gmsh.write(output_path)
    finally
        gmsh.finalize()
    end
    return output_path
end

"""
    GmshSTL_dir()

Return the root directory of the GmshSTL.jl package.
"""
function GmshSTL_dir()
    return joinpath(@__DIR__, "..")
end

end # module
