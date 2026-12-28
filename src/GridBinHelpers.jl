using NCDatasets

"""
Methods related to creating and assigning the initial conditions 
for a grid of DarOnes. 

For a grid of size (X, Y), the initial conditions for each grid cell are
set in a binary file with X*Y number of floats, in big-endian format, with no headers.
"""

function write_init_bin_file(config_obj, folder_name, file_name, data)
    # write the data to a bin file 
    rundir = joinpath(config_obj.folder, config_obj.ID, "run")
    bin_folder = joinpath(rundir, "my_resources", folder_name)
    if !isdir(bin_folder)
        mkpath(bin_folder)
    end
    output_file = joinpath(bin_folder, file_name)
    open(output_file, "w") do io
        # note: hton -> convert to big-endian
        write(io, hton.(data))
    end
    return output_file
end

const diffusivity_prefix = joinpath("my_resources", "mixing", "Kz")
diffusivity_record(iteration) = diffusivity_prefix * "." * lpad(iteration, 10, '0')

function offline_parameters(file)
    off = read_namelist(file)
    return off.params[findfirst(==(:OFFLINE_PARM01), off.groups)],
           off.params[findfirst(==(:OFFLINE_PARM02), off.groups)]
end

function offline_intervals(duration, interval)
    interval > 0 && isfinite(duration) || throw(ArgumentError("Invalid offline forcing clock"))
    count = round(duration / interval)
    1 <= count <= typemax(Int32) && count * interval == duration ||
        throw(ArgumentError("Expected a positive whole number of offline forcing intervals"))
    return Int(count)
end

"""
    init_vertical_diffusivity(config, diffusivity; period)

Write periodic offline diffusivity for one column after setting `deltaTClock`.
Rows are interior faces from the surface down (m²/s), columns are records
spaced `period` seconds apart. The first record is centred at `period / 2`.
All offline fields share the clock and 64-bit precision in `data.off`.

Enable OFFLINE and KPP, select tracers with `PTRACERS_useKPP` and match
their background diffusivity to salinity in the experiment.
"""
function init_vertical_diffusivity(config, diffusivity::AbstractMatrix{<:Real}; period::Real)
    nx, ny, nr = grid_dimensions(config)
    nx == ny == 1 && nr > 1 || throw(ArgumentError("Expected a single column with at least two levels"))
    size(diffusivity, 1) == nr - 1 || throw(DimensionMismatch("Expected $(nr - 1) interior faces"))
    profiles = Matrix{Float64}(diffusivity)
    all(k -> isfinite(k) && k >= 0, profiles) ||
        throw(ArgumentError("Diffusivity must be finite and nonnegative"))

    rundir = joinpath(config.folder, config.ID, "run")
    data = read_namelist(joinpath(rundir, "data"))
    step = data.params[findfirst(==(:PARM03), data.groups)][:deltaTClock]
    records = size(profiles, 2)
    period = Float64(period)
    stride = offline_intervals(period, step)
    1 <= records <= typemax(Int32) ÷ stride && isfinite(period * records) ||
        throw(ArgumentError("Expected at least one record within MITgcm's iteration range"))

    fields, clock = offline_parameters(joinpath(rundir, "data.off"))
    timing = (; offlineIter0=0, offlineTimeOffset=0.0, deltaToffline=step,
              offlineForcingPeriod=period, offlineForcingCycle=period * records, offlineLoadPrec=64)
    if any(key != :KPP_DiffSFile && !isempty(strip(value)) for (key, value) in fields)
        get!(clock, :offlineTimeOffset, 0.0)
        all(get(clock, key, nothing) == value for (key, value) in pairs(timing)) ||
            throw(ArgumentError("Existing offline fields must share the same clock and precision"))
    end
    for (r, profile) in enumerate(eachcol(profiles))
        # MITgcm indexes the face above each cell, including the unused surface.
        file = basename(diffusivity_record(r * stride))
        write_init_bin_file(config, "mixing", file, [0.0; profile])
    end
    update_params(config, "data.off", ["OFFLINE_PARM01", fill("OFFLINE_PARM02", length(timing))...],
                  (:KPP_DiffSFile, keys(timing)...), (diffusivity_prefix, values(timing)...))
    return nothing
end

function check_vertical_diffusivity(config, rundir)
    file = joinpath(rundir, "data.off")
    isfile(file) && occursin(diffusivity_prefix, read(file, String)) || return
    fields, clock = offline_parameters(file)
    get(fields, :KPP_DiffSFile, nothing) == diffusivity_prefix || return
    clock[:offlineLoadPrec] == 64 && clock[:offlineIter0] == 0 ||
        throw(ArgumentError("DarOne diffusivity records require 64-bit precision and offlineIter0=0"))
    period = clock[:offlineForcingPeriod]
    records = offline_intervals(clock[:offlineForcingCycle], period)
    stride = offline_intervals(period, clock[:deltaToffline])
    _, _, nr = grid_dimensions(config)
    for r in 1:records
        path = joinpath(rundir, diffusivity_record(r * stride))
        isfile(path) && filesize(path) == nr * sizeof(Float64) ||
            throw(ArgumentError("Missing or incorrectly sized diffusivity record: $path"))
    end
end

"""
    init_tracer_grid(config_obj, tracer_name, init_list, dim, grid_size=(5,3))

Create a bin file of initial values for a tracer. For a grid of size (X, Y), the initial conditions for each grid cell are
set in a binary file with X*Y number of floats, in big-endian format, with no headers.

# Arguments 
- config_obj
- tracer_name: String 
- init_list: list of values to initialize the tracer to 
- dim: "x" or "y" - which dimension to set to the list; values won't change along the other axis 
- grid_size: tuple ints, default 2x2

Returns 
- the matrix of initial values 
"""
function init_tracer_grid(config_obj, tracer_name, init_list, dim, grid_size=(2,2))
    # check that init_list is the same length as the dim of grid size
    if (length(init_list) != grid_size[1]) && (length(init_list) != grid_size[2])
        throw(ArgumentError("init_list must be the same length as one dimension of the grid"))
    end
    # create the matrix
    data = Matrix{Float32}(undef,grid_size...)
    if dim=="x"
        # the x-axis is assigned to the init_list
        # repeated over the y axis 
        data[:,:] = transpose(repeat(init_list,grid_size[2],1))
    elseif dim=="y"
        # the y-axis is assigned to the init_list
        # repeated over the x axis 
        data[:,:] = transpose(repeat(init_list,1,grid_size[1]))
    end
    output_file = write_init_bin_file(config_obj, "my_tracer_inits", tracer_name*"_init.bin", data)
    # update the proper parameter in the namelist files 
    tracer_id = tracer_name_to_id(tracer_name)
    update_ptracers_initialFile(config_obj, tracer_id, output_file)
    return data
end # function 

"""
    init_tracer_grid(config_obj, tracer_name, init_matrix)

Create a bin file of initial values for a tracer. For a grid of size (X, Y), the initial conditions for each grid cell are
set in a binary file with X*Y number of floats, in big-endian format, with no headers.

# Arguments 
- config_obj
- tracer_name: String 
- init_matrix: 2D list of values to write to the bin file 

Returns 
- the matrix of initial values 
"""
function init_tracer_grid(config_obj, tracer_name, init_matrix)
    output_file = write_init_bin_file(config_obj, "my_tracer_inits", tracer_name*"_init.bin", init_matrix)
    # update the proper parameter in the namelist files 
    tracer_id = tracer_name_to_id(tracer_name)
    update_ptracers_initialFile(config_obj, tracer_id, output_file)
    return init_matrix
end # function 

"""
    init_temperature_grid(config_obj, tracer_name, init_list, dim, grid_size=(5,3))

Create a bin file of initial values for temperature. For a grid of size (X, Y), the initial conditions for each grid cell are
set in a binary file with X*Y number of floats, in big-endian format, with no headers.

# Arguments 
- config_obj
- tracer_name: String 
- init_list: list of values to initialize the temperature to 
- dim: "x" or "y" - which dimension to set to the list; values won't change along the other axis 
- grid_size: tuple ints, default 2x2

Returns 
- the matrix of initial values 
"""
function init_temperature_grid(config_obj, init_list, dim, grid_size=(2,2))
    # check that init_list is the same length as the dim of grid size
    if (length(init_list) != grid_size[1]) && (length(init_list) != grid_size[2])
        throw(ArgumentError("init_list must be the same length as one dimension of the grid"))
    end
    # create the matrix
    data = Matrix{Float32}(undef,grid_size...)
    if dim=="x"
        # the x-axis is assigned to the init_list
        # repeated over the y axis 
        data[:,:] = transpose(repeat(init_list,grid_size[2],1))
    elseif dim=="y"
        # the y-axis is assigned to the init_list
        # repeated over the x axis 
        data[:,:] = transpose(repeat(init_list,1,grid_size[1]))
    end
    output_file = write_init_bin_file(config_obj, "temperature", "temperature_init.bin", data)
    # update the proper parameter in the namelist files 
    update_temperature_initialFile(config_obj, output_file)
    return data
end # function 

"""
    init_temperature_grid(config_obj, tracer_name, init_matrix)

Create a bin file of initial values for temperature. For a grid of size (X, Y), the initial conditions for each grid cell are
set in a binary file with X*Y number of floats, in big-endian format, with no headers.

# Arguments 
- config_obj
- init_matrix: 2D list of values to write to the bin file 

Returns 
- the matrix of initial values 
"""
function init_temperature_grid(config_obj, init_matrix)
    output_file = write_init_bin_file(config_obj, "temperature", "temperature_init.bin", init_matrix)
    # update the proper parameter in the namelist files 
    update_temperature_initialFile(config_obj, output_file)
    return init_matrix
end # function 

"""
    init_radtrans_grid(config_obj, ds, x, y_range, z, t_range)

Initialize radtrans values according to an x,y grid 
note: made specifically for selecting range of latitudes and times at fixed x and z
"""
function init_radtrans_grid(config_obj, ds, x, y_range, z, t_range)
    # for each radtrands band....
    for i in 1:13
        if i < 10
            ed_param_name = "RT_EdFile( $i)"
            es_param_name = "RT_EsFile( $i)"
        else
            ed_param_name = "RT_EdFile($i)"
            es_param_name = "RT_EsFile($i)"
        end
        ed = ed_id_to_name(i)
        es = es_id_to_name(i)
        println(ed, es)
        ed_matrix = ds[ed][x,y_range,z,t_range]
        es_matrix = ds[es][x,y_range,z,t_range]
        ed_output_file = write_init_bin_file(config_obj, "par", "ed$i.bin", transpose(ed_matrix))
        es_output_file = write_init_bin_file(config_obj, "par", "es$i.bin", transpose(es_matrix))
        println(ed_output_file, es_output_file)
        update_radtrans_initialFile(config_obj, ed_param_name, ed_output_file)
        update_radtrans_initialFile(config_obj, es_param_name, es_output_file)
    end # for loop
end # function 

"""
    init_radtrans_grid_xy(config_obj, ds, x, y, z, t)
note: made specifically for selecting range of latitudes and longitudes at fixed t and z
"""
function init_radtrans_grid_xy(config_obj, ds, x, y, z, t)
    # for each radtrands band....
    for i in 1:13
        if i < 10
            ed_param_name = "RT_EdFile( $i)"
            es_param_name = "RT_EsFile( $i)"
        else
            ed_param_name = "RT_EdFile($i)"
            es_param_name = "RT_EsFile($i)"
        end
        ed = ed_id_to_name(i)
        es = es_id_to_name(i)
        println(ed, es)
        ed_matrix = ds[ed][x,y,z,t]
        es_matrix = ds[es][x,y,z,t]
        ed_output_file = write_init_bin_file(config_obj, "par", "ed$i.bin", ed_matrix)
        es_output_file = write_init_bin_file(config_obj, "par", "es$i.bin", es_matrix)
        println(ed_output_file, es_output_file)
        update_radtrans_initialFile(config_obj, ed_param_name, ed_output_file)
        update_radtrans_initialFile(config_obj, es_param_name, es_output_file)
    end # for loop
end # function 