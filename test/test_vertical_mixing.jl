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
    # One build covers two-layer exchange and independent forcing on both faces.
    mktempdir(verification) do directory
        cp(joinpath(source, "code"), joinpath(directory, "code"))
        update_grid_size(1, 1, joinpath(directory, "code", "SIZE.h"); nr=3)
        mkdir(joinpath(directory, "build"))
        cd(directory) do
            build(basename(directory))
        end

        h = [10., 30., 17.]
        function dye_case(name, initial; K=0., offline=false, steps=4)
            config = MITgcm_config(configuration=basename(directory), folder=directory, ID=name)
            rundir = mkpath(joinpath(directory, config.ID, "run"))
            symlink(executable_path(config.configuration), joinpath(rundir, "mitgcmuv"))
            for file in ("data", "data.off", "data.kpp", "eedata")
                cp(joinpath(source, "input", file), joinpath(rundir, file))
            end
            kpp = offline ? ".TRUE." : ".FALSE."
            write(joinpath(rundir, "data.pkg"), """
                &PACKAGES
                 usePTRACERS=.TRUE.,
                 useOFFLINE=.TRUE.,
                 useKPP=$kpp,
                /
                """)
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
            # KPP subtracts the salinity background and adds the tracer background.
            DarOne.update_params(config, "data", [fill("PARM01", 3); fill("PARM03", 5)],
                                 ["eosType", "writeBinaryPrec", "diffKzS", "nenditer", "deltaTmom",
                                  "deltaTtracer", "deltaTClock", "dumpInitAndLast"],
                                 ("LINEAR", 64, 0., steps, 900, 900, 900, true))

            write(joinpath(rundir, "data.ptracers"), """
                &PTRACERS_PARM01
                 PTRACERS_numInUse=1,
                 PTRACERS_names(1)='dye',
                 PTRACERS_advScheme(1)=0,
                 PTRACERS_diffKh(1)=0.,
                 PTRACERS_useKPP(1)=$kpp,
                 PTRACERS_diffKrNr(:,1)=0., $K, 0.,
                 PTRACERS_ref(:,1)=$(join(initial, ", ")),
                 PTRACERS_dumpFreq=900.,
                 PTRACERS_useRecords=.TRUE.,
                /
                """)
            return config, rundir
        end

        field(dir, name) = vec(read_mdsio(joinpath(dir, name * ".data")))
        dye_at(dir, step) = field(dir, "PTRACERS." * lpad(step, 10, '0'))
        initial = [1., 0., 0.25]
        for (name, K, start) in (("exchange", 1e-3, initial), ("isolated", 0., initial),
                                 ("uniform", 1e-3, fill(0.5, 3)), ("constant", 1e-3, initial))
            offline = name == "constant"
            config, rundir = dye_case(name, start; K=offline ? 0.0 : K, offline)
            offline && init_vertical_diffusivity(config, reshape([K, 0.], 2, 1); period=3600)
            MITgcm_launch(config)
            @test field(rundir, "DRF") == h
            @test field(rundir, "DRC") == [5., 20., 23.5, 8.5]
            @test field(rundir, "hFacC") == ones(3)
            @test field(rundir, "RAC") == [1.]
            for step in 0:4
                dye = dye_at(rundir, step)
                contrast = (start[1] - start[2]) / (1 + 900K * (1/10 + 1/30) / 20)^step
                @test dye[1] - dye[2] ≈ contrast atol=1e-13
                @test sum(h .* dye) ≈ sum(h .* start) rtol=1e-13
                @test dye[3] == start[3]
            end
        end

        config, rundir = dye_case("periodic", initial; offline=true, steps=9)
        K = [2e-4 1e-3; 1.2e-3 4e-4]
        @test_throws DimensionMismatch init_vertical_diffusivity(config, zeros(3, 2); period=3600)
        @test_throws ArgumentError init_vertical_diffusivity(config, zeros(2, 0); period=3600)
        @test_throws ArgumentError init_vertical_diffusivity(config, K; period=1000)
        for invalid in (-1., Inf, NaN)
            @test_throws ArgumentError init_vertical_diffusivity(config, fill(invalid, 2, 1); period=3600)
        end
        init_vertical_diffusivity(config, K; period=3600)
        prefix = joinpath(rundir, "my_resources", "mixing", "Kz.")
        for (r, suffix) in enumerate(("0000000004", "0000000008"))
            @test ntoh.(reinterpret(Float64, read(prefix * suffix))) == [0.; K[:, r]]
        end
        MITgcm_launch(config)
        previous = dye_at(rundir, 0)
        @test previous == initial
        # Record centres are 1800 and 5400 s. Step nine starts the next cycle.
        for (step, weight) in enumerate((0.5, 0.75, 1., 0.75, 0.5, 0.25, 0., 0.25, 0.5))
            dye = dye_at(rundir, step)
            flux = cumsum(h .* (previous - dye))[1:2] / 900
            effective = -flux .* [20., 23.5] ./ diff(dye)
            @test effective ≈ weight * K[:, 1] + (1 - weight) * K[:, 2] atol=1e-14
            @test sum(h .* dye) ≈ sum(h .* initial) rtol=1e-13
            previous = dye
        end
        update_param(config, "data.off", "OFFLINE_PARM02", "offlineLoadPrec", 32)
        @test_throws ArgumentError MITgcm_launch(config)
        update_param(config, "data.off", "OFFLINE_PARM02", "offlineLoadPrec", 64)
        write(prefix * "0000000008", zeros(2))
        @test_throws ArgumentError MITgcm_launch(config)
        rm(prefix * "0000000008")
        @test_throws ArgumentError MITgcm_launch(config)

        update_param(config, "data.off", "OFFLINE_PARM01", "ThetFile", "temperature")
        @test_throws ArgumentError init_vertical_diffusivity(config, K; period=7200)
    end
end
