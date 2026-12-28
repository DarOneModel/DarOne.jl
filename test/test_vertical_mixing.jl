using DarOne, Test

@testset "Grid dimensions" begin
    mktempdir() do directory
        file = joinpath(directory, "SIZE.h")
        original = read(joinpath(@__DIR__, "resources", "test_SIZE.h"), String)
        write(file, original)
        update_grid_size(4, 3, file; nr=12)
        @test read(file, String) == replace(original, "sNx =   1," => "sNx =   4,",
                                           "sNy =   1," => "sNy =   3,", "Nr  =   1)" => "Nr  =   12)")
        update_grid_size(1, 1, file)
        @test read(file, String) == replace(original, "Nr  =   1)" => "Nr  =   12)")
        @test_throws ArgumentError update_grid_size(1, 1, file; nr=0)

        for invalid in (replace(original, "Nr  =" => "Nz  ="), original * "     &           Nr  =   1)\n")
            write(file, invalid)
            @test_throws ArgumentError update_grid_size(2, 2, file; nr=3)
            @test read(file, String) == invalid
        end
    end
end

@testset "Passive vertical diffusion" begin
    verification = joinpath(darwin_root(), "verification")
    source = joinpath(verification, base_configuration)
    # Use one build for the two-layer exchange and an isolated third layer.
    mktempdir(verification) do directory
        cp(joinpath(source, "code"), joinpath(directory, "code"))
        update_grid_size(1, 1, joinpath(directory, "code", "SIZE.h"); nr=3)
        mkdir(joinpath(directory, "build"))
        cd(directory) do
            build(basename(directory))
        end

        h = [10., 30., 17.]
        for (name, K, initial) in (("exchange", 1e-3, [1., 0., 0.25]),
                                   ("isolated", 0., [1., 0., 0.25]),
                                   ("uniform", 1e-3, fill(0.5, 3)))
            config = MITgcm_config(configuration=basename(directory), folder=directory, ID=name)
            rundir = mkpath(joinpath(directory, config.ID, "run"))
            symlink(executable_path(config.configuration), joinpath(rundir, "mitgcmuv"))
            for file in ("data", "data.off", "eedata")
                cp(joinpath(source, "input", file), joinpath(rundir, file))
            end
            write(joinpath(rundir, "data.pkg"), "&PACKAGES\n usePTRACERS=.TRUE., useOFFLINE=.TRUE.,\n/\n")
            if name == "exchange"
                @test_throws DimensionMismatch update_vertical_grid(config, h[1:2])
                @test_throws ArgumentError update_vertical_grid(config, [10., 0., 17.])
                @test_throws ArgumentError update_vertical_grid(config, [10., NaN, 17.])
            end
            data = joinpath(rundir, "data")
            parm01 = first(read_namelist(data).params)
            update_vertical_grid(config, h)
            @test first(read_namelist(data).params) == parm01

            # The stock POLY3 coefficients cover a single level.
            DarOne.update_params(config, "data", ["PARM01", "PARM01", fill("PARM03", 5)...],
                                 ["eosType", "writeBinaryPrec", "nenditer", "deltaTmom", "deltaTtracer",
                                  "deltaTClock", "dumpInitAndLast"], ("LINEAR", 64, 4, 900, 900, 900, true))

            field(name) = vec(read_mdsio(joinpath(rundir, name * ".data")))
            write(joinpath(rundir, "data.ptracers"), """
                &PTRACERS_PARM01
                 PTRACERS_numInUse=1,
                 PTRACERS_names(1)='dye',
                 PTRACERS_advScheme(1)=0,
                 PTRACERS_diffKh(1)=0.,
                 PTRACERS_diffKrNr(:,1)=0., $K, 0.,
                 PTRACERS_ref(:,1)=$(join(initial, ", ")),
                 PTRACERS_dumpFreq=900.,
                 PTRACERS_useRecords=.TRUE.,
                /
                """)
            MITgcm_launch(config)
            @test field("DRF") == h
            @test field("DRC") == [5., 20., 23.5, 8.5]
            @test field("hFacC") == ones(3)
            @test field("RAC") == [1.]
            for step in 0:4
                dye = field("PTRACERS." * lpad(step, 10, '0'))
                contrast = (initial[1] - initial[2]) / (1 + 900K * (1/10 + 1/30) / 20)^step
                @test dye[1] - dye[2] ≈ contrast atol=1e-13
                @test sum(h .* dye) ≈ sum(h .* initial) rtol=1e-13
                @test dye[3] == initial[3]
            end
        end
    end
end
