using GmshSTL
using Gmsh
using LinearAlgebra
using Test

# Closed icosphere of radius r with outward-oriented triangles
function icosphere(r, nsub)
    t = (1 + sqrt(5)) / 2
    V = [normalize([x...]) for x in (
        (-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t),
        (0, -1, -t), (0, 1, -t), (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1))]
    F = [(1,12,6), (1,6,2), (1,2,8), (1,8,11), (1,11,12), (2,6,10), (6,12,5),
         (12,11,3), (11,8,7), (8,2,9), (4,10,5), (4,5,3), (4,3,7), (4,7,9),
         (4,9,10), (5,10,6), (3,5,12), (7,3,11), (9,7,8), (10,9,2)]
    for _ in 1:nsub
        cache = Dict{Tuple{Int,Int},Int}()
        mid(a, b) = get!(cache, minmax(a, b)) do
            push!(V, normalize(V[a] + V[b]))
            length(V)
        end
        F = [g for (a, b, c) in F for g in
             ((a, mid(a, b), mid(c, a)), (b, mid(b, c), mid(a, b)),
              (c, mid(c, a), mid(b, c)), (mid(a, b), mid(b, c), mid(c, a)))]
    end
    return F, [r * v for v in V]
end

p(v) = collect(v)
surface_volume(F, V) = sum(dot(p(V[a]), cross(p(V[b]), p(V[c]))) for (a, b, c) in F) / 6
tet_volume(e, V) = dot(p(V[e[2]]) - p(V[e[1]]),
                       cross(p(V[e[3]]) - p(V[e[1]]), p(V[e[4]]) - p(V[e[1]]))) / 6

# Read nodes and tetrahedra from a .msh file with Gmsh
function read_msh(path)
    gmsh.initialize()
    gmsh.option.setNumber("General.Verbosity", 0)
    try
        gmsh.open(path)
        tags, coords, _ = gmsh.model.mesh.getNodes()
        X = Dict(t => (coords[3i-2], coords[3i-1], coords[3i]) for (i, t) in enumerate(tags))
        _, en = gmsh.model.mesh.getElementsByType(4)
        E = [Tuple(en[4i-3:4i]) for i in 1:length(en)÷4]
        groups = [gmsh.model.getPhysicalName(d, t) for (d, t) in gmsh.model.getPhysicalGroups()]
        return E, X, groups
    finally
        gmsh.finalize()
    end
end

@testset "GmshSTL.jl" begin
    F, V = icosphere(5.0, 3)
    Vs = surface_volume(F, V)
    dir = mktempdir()

    @testset "gmsh_mesh_stl (algorithm3d = $alg)" for alg in (1, 4)
        m = gmsh_mesh_stl(F, V; algorithm3d=alg, min_length=0.5, max_length=1.0, verbosity=0)
        @test m isa TetMesh
        @test !isempty(m.E)
        @test all(1 <= i <= length(m.V) for e in m.E for i in e)
        vols = [tet_volume(e, m.V) for e in m.E]
        @test all(!iszero, vols)                           # no degenerate tetrahedra
        @test all(>(0), vols) || all(<(0), vols)           # consistent orientation
        @test sum(abs, vols) ≈ abs(Vs) rtol = 1e-6         # fills the surface exactly
        @test abs(surface_volume(m.F, m.V)) ≈ abs(Vs) rtol = 1e-6  # boundary = input surface
    end

    m = gmsh_mesh_stl(F, V; min_length=0.5, max_length=1.0, verbosity=0)

    @testset "triangle orientation does not matter" begin
        mf = gmsh_mesh_stl([reverse(f) for f in F], V; min_length=0.5, max_length=1.0, verbosity=0)
        @test sum(e -> abs(tet_volume(e, mf.V)), mf.E) ≈ abs(Vs) rtol = 1e-6
    end

    @testset "open surface throws an error" begin
        @test_throws ErrorException gmsh_mesh_stl(F[1:end-10], V; verbosity=0)
        @test !isempty(gmsh_mesh_stl(F, V; verbosity=0).E)  # still works afterwards
    end

    @testset "convert_to_gmsh (msh $ver)" for ver in (2.2, 4.1)
        out = joinpath(dir, "sub", "folder", "sphere_$(ver).msh")  # folder is created
        @test convert_to_gmsh(m, out; msh_version=ver) == out
        @test isfile(out)
        E, X, groups = read_msh(out)
        @test length(E) == length(m.E)
        @test length(X) == length(m.V)
        @test Set(groups) == Set(["boundary", "volume"])
        @test sum(e -> abs(tet_volume(e, X)), E) ≈ sum(e -> abs(tet_volume(e, m.V)), m.E)
    end

    @testset "temporary STL is deleted" begin
        before = Set(filter(endswith(".stl"), readdir(tempdir())))
        gmsh_mesh_stl(F, V; verbosity=0)
        after = Set(filter(endswith(".stl"), readdir(tempdir())))
        @test after ⊆ before
    end
end
