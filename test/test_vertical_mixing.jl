using DarOne, Test

@testset "Prescribed vertical mixing" begin
    verification = joinpath(darwin_root(), "verification")
    source = joinpath(verification, base_configuration)
    mktempdir(verification) do directory
        cp(joinpath(source, "code"), joinpath(directory, "code"))
        header = joinpath(directory, "code", "SIZE.h")
        h = [10., 30., 17.]
        update_grid_size(1, 1, header; nr=length(h))
        updated = read(header, String)
        update_grid_size(1, 1, header)
        @test read(header, String) == updated
        mkdir(joinpath(directory, "build"))
        cd(directory) do
            build(basename(directory))
        end

        config = MITgcm_config(configuration=basename(directory), folder=directory, ID="dye")
        rundir = mkpath(joinpath(directory, config.ID, "run"))
        symlink(executable_path(config.configuration), joinpath(rundir, "mitgcmuv"))
        for file in ("data", "data.off", "data.kpp", "data.ptracers", "eedata")
            cp(joinpath(source, "input", file), joinpath(rundir, file))
        end
        write(joinpath(rundir, "data.pkg"), """
            &PACKAGES
             usePTRACERS=.TRUE., useOFFLINE=.TRUE., useKPP=.TRUE.,
            /
            """)
        # POLY3 is single-level here. Match the salinity and dye backgrounds for KPP.
        DarOne.update_params(config, "data", ["PARM04"; fill("PARM01", 3); fill("PARM03", 5)],
                             ["delZ", "eosType", "diffKzS", "writeBinaryPrec", "nenditer",
                              "deltaTmom", "deltaTtracer", "deltaTClock", "dumpInitAndLast"],
                             (h, "LINEAR", 0., 64, 9, 900, 900, 900, true))
        DarOne.update_params(config, "data.ptracers", fill("PTRACERS_PARM01", 3),
                             ["PTRACERS_useKPP(:)", "PTRACERS_dumpFreq", "PTRACERS_useRecords"],
                             ("101*.TRUE.", 900., true))
        initial = Float32[1, 0, 0.25]
        init_tracer_grid(config, tracer_id_to_name(101), initial)
        K = [2e-4 1e-3; 0. 4e-4]
        @test_throws DimensionMismatch init_vertical_diffusivity(config, zeros(3, 2); period=3600)
        @test_throws ArgumentError init_vertical_diffusivity(config, K; period=1000)
        @test_throws ArgumentError init_vertical_diffusivity(config, -K; period=3600)
        init_vertical_diffusivity(config, K; period=3600)
        MITgcm_launch(config)

        dump(step) = read_mdsio(joinpath(rundir, "PTRACERS." * lpad(step, 10, '0') * ".data"))
        @test size(dump(0)) == (1, 1, 3, 101)
        previous = dump(0)[1, 1, :, 101]
        @test previous == initial
        # Recover both interface diffusivities across record centres and wraparound.
        for (step, weight) in enumerate((0.5, 0.75, 1., 0.75, 0.5, 0.25, 0., 0.25, 0.5))
            dye = dump(step)[1, 1, :, 101]
            flux = cumsum(h .* (previous - dye))[1:2] / 900
            effective = -flux .* [20., 23.5] ./ diff(dye)
            @test effective ≈ weight * K[:, 1] + (1 - weight) * K[:, 2] atol=1e-14
            @test sum(h .* dye) ≈ sum(h .* initial) rtol=1e-13
            previous = dye
        end
    end
end
