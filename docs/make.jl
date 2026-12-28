using GmshSTL
using Documenter

DocMeta.setdocmeta!(GmshSTL, :DocTestSetup, :(using GmshSTL); recursive=true)

makedocs(;
    modules=[GmshSTL],
    authors="Aminofa70 <amin.alibakhshi@upm.es> and contributors",
    sitename="GmshSTL.jl",
    format=Documenter.HTML(;
        canonical="https://Aminofa70.github.io/GmshSTL.jl",
        edit_link="main",
        assets=String[],
    ),
    pages=[
        "Home" => "index.md",
        "Tutorials" => [
            "Getting started" => "tutorials/getting-started.md",
            "Demos" => [
                "Mesh Cube 3 Holes" => "tutorials/demo_0001.md",
            ],
        ],
        "API Reference" => "api.md",
    ],
)

deploydocs(;
    repo="github.com/Aminofa70/GmshSTL.jl",
    devbranch="main",
    push_preview=true,
)
