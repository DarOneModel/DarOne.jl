using Test, DarOne

@testset "Run folder IDs" begin
    mktempdir() do dir
        folder = joinpath(dir, "run")

        # First use keeps the name and creates the folder (and missing parents).
        @test DarOne.reserve_run_id(folder, "bottle") == "bottle"
        @test isdir(joinpath(folder, "bottle"))

        # Repeats get short numeric suffixes instead of reusing the old folder.
        @test DarOne.reserve_run_id(folder, "bottle") == "bottle_2"
        @test DarOne.reserve_run_id(folder, "bottle") == "bottle_3"
        @test isdir(joinpath(folder, "bottle_2")) && isdir(joinpath(folder, "bottle_3"))

        # Gaps are filled from the lowest free suffix; other names are unaffected.
        rm(joinpath(folder, "bottle_2"))
        @test DarOne.reserve_run_id(folder, "bottle") == "bottle_2"
        @test DarOne.reserve_run_id(folder, "n_30x30") == "n_30x30"

        # A plain file with the name also counts as taken.
        touch(joinpath(folder, "taken"))
        @test DarOne.reserve_run_id(folder, "taken") == "taken_2"

        # Concurrent callers never share an ID.
        ids = fetch.([Threads.@spawn DarOne.reserve_run_id(folder, "grid") for _ in 1:20])
        @test allunique(ids)
        @test length(ids) == 20
        @test all(id -> length(id) <= length("grid_20"), ids)
    end

    # Errors other than "already exists" are not swallowed.
    mktempdir() do dir
        blocker = joinpath(dir, "notadir")
        touch(blocker)
        @test_throws Exception DarOne.reserve_run_id(joinpath(blocker, "run"), "x")
    end
end
