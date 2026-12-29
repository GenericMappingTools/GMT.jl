"""
    [D =] weather(lon=0.0, lat=0.0; city::String="", last=0, days=7, year::Int=0, starttime::Union{DateTime, String}="",
	              endtime::Union{DateTime, String}="", variable="temperature_2m", dryrun=false, show=false, kw...)

Plots and/or retrieve weather data obtained from the [Open-Meteo](https://open-meteo.com/en/docs) API.
Please consult the site for further details. You will find that there are many variables available to plot and with
not so obvious names. There are also _forecast_ and _archive_ versions of the variables. This function tries to guess
that from the variable names. That list of variable names is a bit extensive and we are not reproducing it entirely here,
but given it interest for climatological reason, we do list the so called ``daily`` variables.

- `variable`: "temperature_2m_max", "temperature_2m_min", "apparent_temperature_max", "apparent_temperature_min", "precipitation_sum", "rain_sum", "snowfall_sum", "precipitation_hours", "sunshine_duration", "daylight_duration", "wind_speed_10m_max", "wind_gusts_10m_max", "wind_direction_10m_dominant", "shortwave_radiation_sum", "et0_fao_evapotranspiration"

A word of aknowledge is also due to the [WeatherReport.jl](https://github.com/vnegi10/WeatherReport.jl) project
that inspired this function, that is much smaller (~25 LOC) and has no further dependencies than GMT itself.

- `lon` and `lat`: Explicitly provide the coordinates of the location. If not provided, nor the `city` name,
   the current location is used from an IP location service (see the `whereami` function help).
- `city`: The name of the location that will be used. City names are normally OK but if it fails see the help of the
   `geocoder()` function as that is what is used to transform names to coordinates. The default is to use the current
   geographic location of the user.
- `days`: When asking for forecasts this is the number of days to forecast. Maximum is 16 days. Default is 7.
- `starttime`: Limit to events on or after the specified start time. NOTE: All times use ISO8601 Date/Time format
    OR a DateTime type. Default is NOW - 30 days.
- `endtime`: Limit to events on or before the specified end time. Same remarks as for `starttime`. Default is present time.
- `last`: If value is an integer (*e.g.* `last=90`), select the events in the last n days. If it is a string
   than we expect that it ends with a 'w'(eek), 'm'(onth) or 'y'(ear). Example: `last="2Y"` (period code is caseless)
- `year`: An integer, restrict data download to this year.
- `dryrun`: Print the url of the requested data and return.
- `data`: The default is to make a seismicity map but if the `data` option is used (containing whatever)
    we return the data in a ``GMTdataset`` 
- `figname`: $(opt_savefig)
- `show`: By default this function just returns the data in a `GMTdataset` but if `show=true` it shows the plot.
   Use `data=true` to also return the data even when `show=true`.

### Examples
```julia
# Plot the temperature forecast of your location. Also returns the data table.
D = weather(data=true, show=true)
```
```julia
# Plot the rain fall during 2023 at Copenhagen
weather(city="Copenhagen", year=2023, variable="rain_sum", show=true)
```
"""
function weather(lon=0.0, lat=0.0; city::String="", last=0, days=7, year::Int=0, starttime::Union{DateTime, String}="",
                 endtime::Union{DateTime, String}="", variable="temperature_2m", dryrun=false, debug=false, show=false, kw...)
	d = KW(kw)
	_last = (isa(last, Int) ? last : 0, isa(last, String) ? last : "")
	_weather(d, Float64(lon), Float64(lat), city, _last, Int(days), year, string(starttime), string(endtime),
	         string(variable), dryrun != 0 || debug != 0, show != 0)
end
function _weather(d::Dict{Symbol,Any}, lon::Float64, lat::Float64, city::String, last::Tuple{Int,String}, days::Int,
                  year::Int, starttime::String, endtime::String, variable::String, dryrun::Bool, show::Bool)

	url_forcast = "https://api.open-meteo.com/v1/forecast?format=csv&"
	url_archive = "https://archive-api.open-meteo.com/v1/archive?format=csv&"
	url_air     = "https://air-quality-api.open-meteo.com/v1/air-quality?format=csv&"
	str_loc::String = (lon != 0.0 || lat != 0.0) ? "latitude=$lat&longitude=$lon" : (city != "") ? @sprintf("longitude=%f&latitude=%f", geocoder(city).data...) : @sprintf("longitude=%.3f&latitude=%.3f", whereami().data...)

	dt = helper_get_date_interval(d, last, "", starttime, endtime, year, "&start_date=", "&end_date=")
	url = ((variable == "pm" && (variable = "pm10")) || variable == "pm10" || variable == "pm2.5" || variable == "dust" || variable == "aerosol_optical_depth") ? url_air : (dt != "") ? url_archive : url_forcast
	(days != 7 && url != url_archive) && (url *= string("forecast_days=", days, "&"))
	url *= str_loc * dt
	daily_vars = ["temperature_2m_max", "temperature_2m_min", "apparent_temperature_max", "apparent_temperature_min", "precipitation_sum", "rain_sum", "snowfall_sum", "precipitation_hours", "sunshine_duration", "daylight_duration", "wind_speed_10m_max", "wind_gusts_10m_max", "wind_direction_10m_dominant", "shortwave_radiation_sum", "et0_fao_evapotranspiration"]
	hourly = !any(variable .== daily_vars)
	url *= hourly ? "&hourly=" * variable : "&daily=" * variable

	dryrun && (println(url); return)

	file = Downloads.download(url, "_query.csv")
	D = gmtread(file, h=4)			# File has 4 header rows but only the 4rth matters
	rm(file)
	D.comment = [D.comment[4]]		# Retain only the 4rth: "time,temperature_2m (°C)\n"
	helper_set_colnames!(D)			# Set column names based on info stored in the 4rth header line
	D.attrib["Location"] = (city != "") ? city : replace(str_loc, "&" => " ")
	retD = (find_in_dict(d, [:data])[1] !== nothing)
	show && plot(D; legend=D.colnames[2], title=D.attrib["Location"], show=true, d...)
	return (retD || !show) ? D : nothing
end

# ------------------------------------------------------------------------------------------------------------------------
"""
    ecmwf(; filename="", cb::Bool=false, dataset="", params::AbstractString="", key::String="",
          url::String="", region="", format="netcdf", dryrun::Bool=false, verbose::Bool=true)

This function retrieves data from the Climate Data Store (CDS) (https://cds.climate.copernicus.eu) service.

- `filename`: The name of the file to save the data to. If not provided, the function will generate a
   name based on the dataset and the data format.
- `cb`: A boolean indicating whether to use the clipboard contents. If true, the function will use the
  ``clipboard()`` to fetch its contents. The clipboard should contain a valid API request code as generated
   by the CDS website. This site provides a ``Show API request`` button at the bottom of the download tab
   of each dataset. After clicking it, the user can copy the request code with a Control-C (or click ``Copy``
   button) which will and paste it into the clipboard.
- `dataset`: The name of the dataset to retrieve. This option can be skipped if the `dataset` option
   is provided in the `params` argument, or is included clipboard copy (the `cb` option is set to true).
- `params`: A JSON string containing the request parameters. This string should be in the format expected
   by the CDSAPI. When using input via this option the `dataset` option is mandatory.
   If you feel brave, you can create the request parametrs yourself and pass them as a two elements string
   vector with the output of the ``era5vars()`` and ``era5time()`` functions. In this case, a region selection
   and pressure levels, if desired, must be provided via the `region` and `levlist` options. The `region`
   option has the same syntax in all other GMT.jl modules that use it, _e.g._ the ``coast`` function.
- `key`: The API key for the CDSAPI server. Default is the value in the ``.cdsapirc`` file in the home directory.
   but if that file does not exist, the user can provide the `key` and `url` as arguments. Instructions on how
   to create the ``.cdsapirc`` file for your user account can be found at https://cds.climate.copernicus.eu/how-to-api 
- `url`: The URL of the CDS API server. Default is https://cds.climate.copernicus.eu/api
- `levlist`: List of pressure levels to retrieve. It can be a string to select a unique level, or a vector
   of strings or Ints to select multiple levels. But it can also be a range of levels, e.g. "1000:-100:500". 
   This option is only used when the `params` argument is provided as a string vector.
- `region`: Specify a region of a specific geographic area. Same syntax as everywhere else in GMT.jl, that is
   a string with form "W/E/S/N" or a 4-element vector or tuple with numeric data (it is converted internally
   into the CDSAPI's own [North, West, South, East] order). This option is only used when the `params`
   argument is provided as a string vector.
- `format`: The format of the data to download. Default is "netcdf". Other options is "grib".
- `dryrun`: A boolean indicating whether to print the `params` from the outputs of the `era5vars()` and
  `era5time()` functions. I this case, we just print the `params` and return without trying to download any file.
- `verbose`: A boolean indicating whether to print the attemps to connect to the CDS server. Default is true.

### Credits
This function is based in part on bits of CDSAPI.jl but doesn't require any of the dependencies of that package.

### Examples
```julia
# Copy the following code by selecting it and pressing Ctrl-C

{"product_type": ["reanalysis"],
    "variable": [
        "10m_u_component_of_wind",
        "10m_v_component_of_wind"
    ],
    "year": ["2024"],
    "month": ["12"],
    "day": ["06"],
    "time": ["16:00"],
    "data_format": "netcdf",
    "download_format": "unarchived",
    "area": [58, 6, 55, 9]
}

# Now call the function but WARNING: DO NOT COPY_PASTE it as it would replace the clipboard contents
ecmwf(dataset="reanalysis-era5-single-levels", cb=true)
```

### Let's dare and build the request ourselves
```julia
var = era5vars(["t2m", "skt"])			# "t2m" is the 2m temperature and "skt" is the skin temperature
datetime = era5time(hour=10:14);
ecmwf(dataset="reanalysis-era5-land", params=[var, datetime], region=(-10, 0, 30, 45))
```

-----
    ecmwf(:forecast; levlist="", kw...)

Download a forecast dataset from the ECMWF.

### Kwargs
- `cube`: If true [the default], when downloading pressure levels variables, save them data as a netCDF 3D cubes instead
   of one file per layer (when `cube=false`).
- `date`: The date to select. It can be a string to select a unique date, a ``DateTime`` object, or a Int.
   Where the Int is the number of days to go back from today. If the Int is greater than 3, an error is raised.
   If the date is a string, it must be in the form YYYYMMDD or YYYY-MM-DD.
- `dryrun`: Print the URL of the requested data and return without trying to download anything.
- `filename`: The name of the file to save the data to. If not provided, you still have two options: (1) the function
   will generate a name based on the on the variables and the date. (2) Use the `prefix` option to provide a prefix for the file name.
- `format`: The format in which to save the downloaded data. It can be "grib" or "netcdf". Default is "netcdf".
- `levlist`: The pressure levels to select. It can be a string to select a unique pressure level,
   or a vector of strings or Ints to select multiple pressure levels.
- `model`: A string with the model to select. Either "ifs" or "aifs". Default is "ifs".
- `param, variable, var, vars`: The variable(s) to select. It can be a string to select a unique variable, or a vector
   of strings or Ints to select multiple variables. When variable(s) is requested, we download only those
   variables as separate files. The names of those files are the same as the variable names with the .grib2 extension.
   NOTE: Not specifying a variable will download the entire forecast grib file for each forecast step selected with the `step` option.
- `prefix`: A string with the prefix to use for the file name. The file name will be the prefix followed by the variable name.
- `root`: The root URL of the CDS ERA5 dataset. Default is "https://data.ecmwf.int/forecasts".
- `region`: Specify a region of a specific geographic area. It can be provided as a string with form "W/E/S/N"
   or a 4-element vector or tuple with numeric data, or all a earthregion name.
- `step`: An Int with the forecast step to select.
- `stream`: The stream to select. It can be one of: "oper", "enfo", "waef", "wave", "scda", "scwv", "mmsf". Default is "oper".
- `time`: The time in hours to select. It can be a string a ``Time`` object, or a Int. What ever it is,
   it will floored to 0, 6, 12 or 18. The default is the current hour.
- `stream`: A string with the stream to select, it must be one of: "oper", "enfo", "waef", "wave", "scda", "scwv", "mmsf". Default is "oper".
- `type`: A string with the type of forecast to select, it must be one of: "fc", "ef", "ep", "tf". Default is "fc".

### Example

Get the latest 10m wind and 2m temperature forecast for today.

	```julia
ecmwf(:forecast, vars=["10u", "2t"])
```
"""
function ecmwf(source::Symbol=:reanalysis; filename="", cb::Bool=false, dataset="", params::Union{AbstractString, Vector{String}}="", key::String="", url::String="", wait=1.0, levlist="", region="", format="netcdf", dryrun=false, verbose::Bool=true, kw...)

	(source == :forecast) && return ecmwf_fc(; filename=filename, levlist=levlist, dryrun=dryrun, kw...)
	invokelatest(_ecmwf, string(filename), cb, string(dataset), isa(params, Vector) ? join(params, '\n') : string(params), isa(params, Vector), key, url,
	       Float64(wait), levlist, region, string(format), dryrun == 1, verbose)
end
Base.@nospecializeinfer function _ecmwf(filename::String, cb::Bool, dataset::String, params::String, vec_params::Bool, key::String, url::String, wait::Float64,
                @nospecialize(levlist), @nospecialize(region), format::String, dryrun::Bool, verbose::Bool)
	# 'params' is a string that when VEC_PARAMS is true had the elements of a vector of strings joined.

	function cdsapikey()::Tuple{String, String}
		# Get the API key and URL from the ~/.cdsapirc file
		credfile = joinpath(homedir(), ".cdsapirc")
		!isfile(credfile) && return "", ""
		creds = Dict{String, String}()
		open(credfile) do f
			for line in readlines(f)
				_key_, _val_ = strip.(split(line, ':', limit=2))
				creds[_key_] = _val_
			end
		end
		return string(creds["key"]), string(creds["url"])
	end

	function parse_request(request::String)::Tuple{String, String}
		bv = BitVector(undef, length(request))
		t = collect(request)
		for k = 1:numel(request)
			bv[k] = (t[k] != ' ' && t[k] != '\n' && t[k] != '\r')
		end
		request[end] == ',' && (bv[end] = false)	# Remove the last comma if present. It is not a valid JSON syntax
		t2 = join(t[bv])
		if t2[1] == '{' && t2[end] == '}'		# We got a JSON request string like the CDSAPI example
			(t2[end-1] == ',') && (t2 = replace(t2, ",}" => "}"))	# Shit, an extra comma in the end. Illegal JSON
			t2 = replace(t2, ",]" => "]")		# Python cdsapi examples are full of shits like this that cause JSON errors
			return "{\"inputs\":" * t2 * "}", ""
		else
			_dataset_  = ""		# Accept that no dataset name was provided if from clipboard
			if ((_ind_ = findfirst("dataset=\"", t2)) !== nothing)	# "import cdsapi\n\ndataset = \"reanalysis-era5-land\"\nrequest = {\n
				_ind2_ = findfirst("request={", t2)
				_dataset_ = string(t2[_ind_[end]+1:_ind2_[1]-2])
				ind3 = findlast('}', t2)
				t2 = t2[_ind2_[end]:ind3] * "}"
			end
			t2 = replace(replace(t2, ",]" => "]"), ",}" => "}")		# Just in case we have those extra commas
			return "{\"inputs\":" * t2, _dataset_
		end
	end

	function curl_post(url, body, key)
		open(`curl -s --show-error --header "Content-Type: application/json" --request POST -H "PRIVATE-TOKEN":$key $url -d $body`, "r", stdout) do io
			split(readlines(io)[1], ',')
		end
	end
	function curl_get(url, key)
		open(`curl -s --show-error --header "Content-Type: application/json" --request GET -H "PRIVATE-TOKEN":$key $url`, "r", stdout) do io
			split(readlines(io)[1], ',')
		end
	end
	# ======================== End of nested functions ========================

	if (key == "")
		KEY, URL = cdsapikey()
		(KEY == "") && error("The 'key' option was not used and credentials file $(joinpath(homedir(), ".cdsapirc")) not found")
	else
		KEY = key
		URL = (url != "") ? url : "https://cds.climate.copernicus.eu/api"		# Default URL for CDSAPI
	end

	if (cb && params == "")
		# On Windows another process (clipboard history, sync, ...) may hold the clipboard for a few ms after a write
		function read_cb()
			for k = 1:9
				try
					return clipboard()
				catch e
					!isa(e, SystemError) && rethrow()
					sleep(0.05)
				end
			end
			return clipboard()			# Last attempt, let it error
		end
		tcb = read_cb()
		!contains(tcb, "variable\"") && error("Clipboard does not contain a valid API request code")
		body, _dataset = parse_request(tcb)
	else
		if (vec_params)
			if (levlist != "")		# Pressure levels are provided
				pr = getdtp(levlist, "1000");	(pr === nothing) && error("Unknown type for 'levlist'")
				sp = @sprintf("\"pressure_level\": [\"%s\"],\n", pr)
				sp = replace(sp, "[\"[" => "[");	sp = replace(sp, "]\"]" => "]");	# Remove double [[ & ]]
				params *= sp
			end
			params *= (format == "netcdf") ? "\"data_format\": \"netcdf\",\n" : "\"data_format\": \"grib\",\n"
			last = (region == "") ? "\n" : ",\n"	# Having an extra comma at the end of the line is a json syntax error
			params *= "\"download_format\": \"unarchived\"" * last
			if (region != "")		# 'region' is a normal GMT -R, so parse_R() returns " -RW/E/S/N"
				optR = split(parse_R(Dict{Symbol,Any}(:R => region), "")[1], '/')
				W = optR[1][4:end]			# Drop the leading " -R"
				# CDSAPI's "area" is [North, West, South, East], NOT the -R order.
				params *= "\"area\": [" * optR[4] * ", " * W * ", " * optR[3] * ", " * optR[2] * "]\n"
			end
			params = "{\"product_type\": [\"reanalysis\"],\n" * params * "}"
			dryrun && (println(params);		return nothing)		# <== EXIT here
		end
		body, _dataset = parse_request(params)
	end
	# A pasted/clipboard request NAMES ITS OWN DATASET and that name wins over the 'dataset' argument.
	# The body only means anything against that dataset's schema (it is POSTed to
	# /processes/<dataset>/execute), so honouring the argument instead sent, for example, an
	# "ecv-for-climate-change" request (origin, climate_reference_period, time_aggregation) to an
	# ERA5 endpoint, and the server rejected it with the title "invalid request" -- rethrown below as
	# an ArgumentError that names neither the dataset nor the mismatch. `_dataset` is non-empty only
	# when parse_request actually found `dataset = "..."` in the text, so a bare request dict (or a
	# clipboard paste without that line) still uses the argument.
	(_dataset != "") && (dataset = _dataset)
	(dataset == "") && error("'dataset' not provided, neither as an argument nor in the request.")

	s = curl_post(URL * "/retrieve/v1/processes/$dataset/execute", body, KEY)
	ind::Union{Nothing, Int} = findfirst(startswith.(s,"\"status"))		# Annotate it otherwise it's a spee Anys
	(ind === nothing) && throw(ArgumentError("The request was not accepted, probably a malformed one. Check it the 'dryrun' option."))
	status = s[ind][11:end-1]			# It has the form "{\"status\":\"accepted\""
	if (contains(s[ind], ":4"))
		ind = findfirst(startswith.(s,"\"title"))
		throw(ArgumentError(split(s[ind], ':')[2][2:end-1]))	# It has the form "\"title\":\"Autentication failed\""
	end
	ind = findfirst(startswith.(s,"{\"href"))
	endpoint = s[ind][10:end-1]			# It has the form "{\"href\":\"https://cds.climate...\""
	while (status != "successful")
		s = curl_get(endpoint, KEY)
		st_line = findfirst(startswith.(s,"\"status"))
		contains(s[st_line], "404") && throw(ArgumentError("""The requested dataset $dataset was not found."""))
		status = s[st_line][11:end-1]
		verbose && @info "Request status: dataset = $dataset;    status = $status"
        if (status == "failed")
			throw(ErrorException("""Request to dataset $dataset failed. Check https://cds.climate.copernicus.eu/requests
			for more information (after login)."""))
		end
		(status != "successful") && (sleep(wait))
		wait = min(1.4 * wait, 3.0)
	end

	s = curl_get(endpoint * "/results", KEY)

	ind = findfirst(startswith.(s,"\"href"))
	urlname = string(s[ind][9:end-1])				# It has the form "\"href\":\"https://object-store...\""
	if (filename == "")								# Now we know the filename extension. It's in the urlname
		filename = dataset * splitext(urlname)[2]
	end
	verbose && @info "Request is now completed. Downloading $(uppercase(dataset))" URL=urlname Destination=filename; flush(stderr)

	run(`curl --show-error $urlname -o $filename`)
end

# ---------------------------------------------------------------------------------------------------------------
ecmwf_fc(; filename="", levlist="", kw...) = invokelatest(_ecmwf_fc, string(filename), levlist, KW(kw))
Base.@nospecializeinfer function _ecmwf_fc(filename::String, @nospecialize(levlist), d::Dict{Symbol,Any})

	function which_name(d::Dict, thisvar::String, name::String, filename::AbstractString, EXT::String)::String
		# Select which name to use for saving the file. NAME is the composed (long) name. The others are user choices.
		(filename != "") && return filename					# This one takes priority
		fname_prefix::String = ((_val = find_in_dict(d, [:prefix], false)[1]) !== nothing) ? string(_val)::String * "_$(thisvar)$(EXT)" : ""
		return (fname_prefix != "") ? fname_prefix : name	# 'fname_prefix' takes priority if exists.
	end

	root = "https://data.ecmwf.int/forecasts"
	if ((val = find_in_dict(d, [:root])[1]) !== nothing)	#
		root = string(val)::String
		(!contains(root, "https://") && !contains(root, "ecmwf")) && error("The 'root' option must be a valid URL")
	end

	# ---------- Stream ------------------------------------------------------
	stream::String = "oper"				# Default is high-res
	if ((val = find_in_dict(d, [:stream])[1]) !== nothing)	# 
		stream = string(val)::String
		!(stream in ["oper", "enfo", "waef", "wave", "scda", "scwv", "mmsf"]) &&
			error("Unknown 'stream' code. Must be either: \"oper\", \"enfo\" , \"waef\", \"wave\", \"scda\", \"scwv\" or \"mmsf\"")
		(stream != "oper") && (model != "ifs") && error("The 'stream' option is not available for the \"ifs\" model")
	end

	# ---------- Variables ---------------------------------------------------
	vars::Union{String, Vector{String}} = ""
	if ((val = find_in_dict(d, [:variable :var :vars :param])[1]) !== nothing)
		vars = getdtp(val, "")
		srf = keys(helper_ecmwf_vars(true, false, "fc")[1])		# Single (surface) vars
		pl  = keys(helper_ecmwf_vars(false, true, "fc")[1])		# Pressure vars
		check_var = zeros(Int, numel(vars))
		for k = 1:numel(vars)			# Check if var is in srf or pl
			if     (vars[k] in srf)  check_var[k] = 1			# A surface var
			elseif (vars[k] in pl)   check_var[k] = 2			# A pressure var
			else
				@info "Variable \"$(vars[k])\" not found in either surface or pressure level datasetsi.\nCheck with 'listecmwfvars(:forecast)' for a list of available variables."
				return nothing
			end
		end
	end

	# ---------- Levels -----------------------------------------------------
	levels::Union{Vector{String}, Nothing} = nothing
	if (levlist != "")				# Pressure levels are provided
		list_levs = ["1000", "925", "850", "700", "500", "300", "250", "200", "50"]	
		levels = (levlist == "all") ? list_levs : getdtp(levlist, "");	(levels === nothing) && error("Unknown type for 'levlist'")
		if (levlist != "all")		# Check if all levels provided are legal values
			res = [it for it in levels if it ∉ ["1000", "925", "850", "700", "500", "300", "250", "200", "50", "5", "4", "3", "2", "1"]]
			(length(res) > 0) && error("Non-existing pressure levels: $(join(res, ", ")) given in 'levlist' option")
		end
	else
		levels = ["1000"]
	end

	# ---------- Steps ------------------------------------------------------
	step = ((val = find_in_dict(d, [:step :steps])[1]) === nothing) ? ["0"] : getdtp(val, ["0"])
	(step === nothing) && error("Unknown type for 'step'")

	# Check if we want to save multi-layer variables as cubes. Default is TRUE
	cubeit = ((val = find_in_dict(d, [:cube])[1]) !== nothing && val == 0) ? false : true
	if (cubeit && length(step) > 1 && length(levels) > 1)
		@warn "Sorry, selecting multi-time-steps and multi-pressure-layers cubes are not supported yet."
		return nothing
	end

	multi_steps = (cubeit && length(step) > 1) ? true : false	# To know if we 'cube' a multi-steps file

	# ---------- Model ------------------------------------------------------
	model::String = ((val = find_in_dict(d, [:model])[1]) === nothing) ? "ifs" : lowercase(string(val)::String)
	(model != "ifs" && model != "aifs") && error("Model must be either \"ifs\" or \"aifs\"")
	(model == "aifs") && (model = "aifs-single")		# This the name of the directory in the ECMWF servers

	# ---------- Forecast ---------------------------------------------------
	type::String = "fc"					# Default is forecast
	if ((val = find_in_dict(d, [:type])[1]) !== nothing)	# 
		type = lowercase(string(val)::String)
		!(type in ["fc", "ef", "ep", "tf"]) && error("Unknown 'type' code. Must be either: \"fc\", \"ef\", \"ep\" or \"tf\"")
	end
	format = (type == "tf") ? "bufr" : "grib2"				# No choices here
	
	# ---------- Date-Time ---------------------------------------------------
	date, tim, msg = parse_date_time_ecmwf(d, step, root, model, stream, type)
	(msg != "") && (@info msg; return nothing)	 			# Requested a non existing thing

	# [ROOT]/[yyyymmdd]/[HH]z/[model]/[resol]/[stream]/[yyyymmdd][HH]0000-[step][U]-[stream]-[type].[format]
	dryrun = ((val = find_in_dict(d, [:dryrun])[1]) !== nothing && val == 1) ? true : false
	if (vars == "")
		destdir::String = ((val = find_in_dict(d, [:destdir])[1]) !== nothing) ? string(val)::String * "/" : ""
		for ns = 1:numel(step)
			fname = "$(date)/$(tim)z/$(model)/0p25/$(stream)/$(date)$(tim)0000-$(step[ns])h-$(stream)-$(type).$format"
			dryrun ? println("$(root)/$(fname)") : run(`curl --show-error $(root)/$(fname) -o $(destdir)$fname`)
		end
		return nothing
	end

	opt_R = parse_R(d, "")[1]
	grdclip_cmd = opt_R * " -Sr1/1 -G"			# Not always used. To be replaced when grdconvert GMT bug is fixed
	(opt_R != "") && (opt_R = opt_R[4:end])
	EXT = (((val = find_in_dict(d, [:format])[1]) !== nothing) && val == "grib") ? ".grib" : ".grd"

	local mat, G::GMTgrid{Float32,2}, x, y, range, inc
	tmp = tempname()							# Temporary to store the index file
	for ns = 1:numel(step)						# Loop over the steps
		thisFile = root * "/$(date)/$(tim)z/$(model)/0p25/$(stream)/$(date)$(tim)0000-$(step[ns])h-$(stream)-$(type)."
		dryrun && (println(thisFile * "grib2"); continue)	# Dry run

		Downloads.download(thisFile * "index", tmp)

		# Find the 'offset' and 'length' of each variable
		off_len = fish_var_off_len_in_index_file(tmp, vars, levels, check_var)

		url = thisFile * format

		for k = 1:numel(vars)					# Loop over the vars
			if (check_var[k] == 2)				# A Pressure level variable
				n_levels = numel(levels)
				for nl = 1:n_levels
					start, len, stop = off_len[k,1,nl], off_len[k,2,nl], off_len[k,1,nl] + off_len[k,2,nl] - 1		# This var byte range
					uname = "/vsisubfile/$(start)_$(len),/vsicurl/" * url		# URL name
					if (cubeit && n_levels > 1)	# Create a cube with all levels
						if (nl == 1)			# First time, read the first level and create a 3d array with the right dims
							G = gmtread(uname, R=opt_R, grd=true, layout="TRB")
							x, y, range, inc = G.x, G.y, G.range, G.inc
							mat = Array{Float32, 3}(undef, size(G,1), size(G,2), length(levels))
						else
							G = gmtread(uname, R=opt_R, grd=true, layout="TRB")
						end
						mat[:,:,nl] .= G.z
					else						# Just save the single level
						fname = vars[k] * "_step$(step[ns])_level$(levels[nl])_$(model)_$(stream)_$(type)_$(date)_$(tim)$(EXT)"	# This var fname
						fname = which_name(d, vars[k], fname, filename, EXT)			# Decide the final name
						@info "Downloading $(vars[k]) and saving to $fname"
						(EXT == ".grd") ? gmt("grdclip /vsisubfile/$(start)_$(len)" * ",/vsicurl/" * url * grdclip_cmd * fname) :
						                  run(`curl --show-error --range $(start)-$(stop) $url -o $fname`)
					end
				end

				if (cubeit && n_levels > 1)		# Save the cube (implied by 'cubeit') on a 3D file
					fname = vars[k] * "_step$(step[ns])_$(model)_$(stream)_$(type)_$(date)_$(tim).nc"		# This cube fname
					fname = which_name(d, vars[k], fname, filename, ".nc")
					@info "Downloading $(vars[k]) and saving cube to $fname"
					make_cube_ecmwf(G, mat, x, y, range, inc, levels, "millibars", levels, "Pressure", vars[1], fname)
				end

			else								# A surface variable
				start, len, stop = off_len[k,1,1], off_len[k,2,1], off_len[k,1,1] + off_len[k,2,1] - 1		# This var byte range
				fname = vars[k] * "_step$(step[ns])_$(model)_$(stream)_$(type)_$(date)_$(tim)$(EXT)"		# This var fname
				fname = which_name(d, vars[k], fname, filename, EXT)
				@info "Downloading $(vars[k]) and saving to $fname"
				(EXT == ".grd") ? gmt("grdclip /vsisubfile/$(start)_$(len),/vsicurl/" * url * grdclip_cmd * fname) :
				                  run(`curl --show-error --range $(start)-$(stop) $url -o $fname`)
			end
	
			if (cubeit && multi_steps)
				if (ns == 1)
					G = gmtread(fname, layout="TRB")
					x, y, range, inc = G.x, G.y, G.range, G.inc
					mat = Array{Float32, 3}(undef, size(G,1), size(G,2), length(step))
				else
					G = gmtread(fname, layout="TRB")
				end
				mat[:,:,ns] .= G.z
				rm(fname)
			end
		end
	end
	
	if (cubeit && multi_steps)
		fname = vars[1] * "_step$(step[1])-$(step[end])_$(model)_$(stream)_$(type)_$(date)_$(tim).nc"	# This cube fname
		fname = which_name(d, vars[1], fname, filename, ".nc")
		@info "Saving multi-step cube of $(vars[1]) to $fname"
		make_cube_ecmwf(G, mat, x, y, range, inc, step, "hour", step, "time", vars[1], fname)
	end
	!dryrun && rm(tmp)
end

# --------------------------------------------------------------------------------------------------------
function parse_date_time_ecmwf(d, step, root::String, model::String, stream::String, type::String)
	# Parse the date and time and mostrly check that the dir/data exists. When no date is given
	# we use the current date and try to find the directory of the most recent data.

	# ---------- Date -------------------------------------------------------
	date::String, tim::String, _h::Int = "", "", 0
	if ((val = find_in_dict(d, [:date])[1]) !== nothing)
		if (isa(val, String))
			data::String = val			# To f the Any
			date = (length(data) == 8) ? data : (length(data) == 10 && contains(data, "-")) ? data[1:4] * data[6:7] * data[9:10] : error("When string, 'date' must be in the form YYYYMMDD")
		elseif (isa(val, Date) || isa(val, DateTime))
			date = Dates.format(val, dateformat"yyyymmdd")
			isa(val, DateTime) && (_h = hour(val))
		elseif (isa(val, Int))
			n::Int = Int(abs(val))::Int
			(n > 3) && error(" Forecasts older than 3 days are no longer available")
			date = Dates.format(now()-Day(n), dateformat"yyyymmdd");
		end
		autodate = false
	else								# If no date is given, use the current date
		date = Dates.format(now(), dateformat"yyyymmdd");	_h = hour(now())
		!check_url(root * "/$date") && (date = Dates.format(now()-Day(1), dateformat"yyyymmdd"); _h = 18)	# Too soon? Get yesterday's date
		# And the 'ifs' dir exists too?
		(_h == 18 && model == "ifs" && !check_url(root * "/$(date)/$(tim)z/ifs")) && (tim = @sprintf("%.02d", (_h -= 6)))
		autodate = true					# To know if we need to check the time too.
	end
	
	# ---------- Time -------------------------------------------------------
	if ((val = find_in_dict(d, [:time])[1]) !== nothing)	# Even if gotten above, a explicit mention to time takes precedence
		if (isa(val, String))   _h = parse(Int, val)::Int
		elseif (isa(val, Time)) _h = hour(val)::Int
		elseif (isa(val, Int))	_h = val
		end
	end
	_h -= rem(_h, 6)					# To get only 0, 6, 12 or 18 hours
	tim = @sprintf("%.02d", _h)

	# --------- Now test if this date/time is available in the server --------
	if (!check_url(root*"/$(date)/$(tim)z/$(model)/0p25/$(stream)"))	# Check if the URL exists
		if (autodate)
			found = false
			while (_h > 0 && !found)	# Check if the date is available in the server. If not, go back 6 hours and check again.
				tim = @sprintf("%.02d", (_h -= 6))
				found = check_url(root * "/$(date)/$(tim)z")
			end
			# OK, but does the 'model' have this date/time? If not, go back another 6 hours and check again.
			@label try_again
			if (!check_url(root * "/$(date)/$(tim)z/$model"))
				tim = @sprintf("%.02d", (_h -= 6))
				(!check_url(root * "/$(date)/$(tim)z/$(model)/0p25/$stream")) && (tim = @sprintf("%.02d", (_h -= 6)))
				(_h < 0) && return "","", "Sorry, giving up trying to find the latest dataset for the requested parameters. Must pass a date/time manually."
			else		# And does the 'stream' exist?
				if !check_url(root * "/$(date)/$(tim)z/$(model)/0p25/$stream")	# Ghrrr!, no. Must go back to another time
					tim = @sprintf("%.02d", (_h -= 6))
					(!check_url(root * "/$(date)/$(tim)z/$(model)/0p25/$stream")) && (tim = @sprintf("%.02d", (_h -= 6)))
				else	# OK, but does the .index file exist?
					if !check_url(root * "/$(date)/$(tim)z/$(model)/0p25/$(stream)/$(date)$(tim)0000-$(step[1])h-$(stream)-$(type).index")	# F...
						tim = @sprintf("%.02d", (_h -= 6))
						@goto try_again
					end
				end
			end
		else
			return "", "", "The requested combination date $date and time $tim is not available in the server. Either too soon or too old. \nManually check the $root to see what is available."
		end
	end

	# All in all, does the base directory exist? (Above checks are not complete)
	if (!check_url(root * "/$(date)/$(tim)z/$(model)/0p25/$(stream)"))
		return "", "", "The requested $(root)/$(date)/$(tim)z/$(model)/0p25/$(stream) directory does not (yet?) exists. You must manually check what's available."
	end

	return date, tim, ""
end

# --------------------------------------------------------------------------------------------------------
function make_cube_ecmwf(G, mat, x, y, range, inc, the_levels, z_unit, names, dim_name, band_name, cube_name)
	# Make a cube from a 3D array of size (size(G,1), size(G,2), length(names))
	cube = mat2grid(mat, G)
	cube.x = x;		cube.y = y;		cube.range = range;		cube.inc = inc;		cube.z_unit = z_unit
	cube.names = names;				cube.v = parse.(Float64, the_levels);		cube.proj4 = prj4WGS84
	append!(cube.range, [cube.v[1], cube.v[end]])
	gdalwrite(cube, cube_name, cube.v, dim_name=dim_name, band_name=band_name)
end

# --------------------------------------------------------------------------------------------------------
function check_url(url::AbstractString)::Bool
	# Check if the URL exists. Returns true if it does, false otherwise.
	ret = true
	try		# Need a try catch because it screems when it fails
		open(`curl -s --head --silent --fail $url`, "r", stdout) do io
			split(readlines(io)[1], ',')
		end
	catch; ret = false
	end
	return ret
end

# --------------------------------------------------------------------------------------------------------
function fish_var_off_len_in_index_file(fname, vars, levels, check_var)
	# Find the 'offset' and 'length' of each variable in 'vars' in the index file 'fname'
	# Return a 3D array of size (length(vars), 2, length(levels)) with the offsets and lengths in col1 and col2
	# The 3rd dimension is for the case where a variable spans over multiple levels.
	off_len = zeros(Int, length(vars), 2, (levels === nothing) ? 1 : numel(levels))
	fid = open(fname)
	iter = eachline(fid)
	for k = 1:numel(vars)						# Scan the index file to get the offset and length of each variable
		first_lev = 1
		_var = "\"$(vars[k])\""
		for it in iter							# Loop over the lines in the index file
			!contains(it, _var) && continue
			if (check_var[k] == 2)				# A Pressure level variable
				for lev = first_lev:numel(levels)
					this_lev = "\"$(levels[lev])\""
					!contains(it, "\"levelist\": $this_lev") && @goto next_it		# Not found, read next line
					s = split(it, ',')[12:13]	# Should contain the "_offset": XX, "_length": YY
					off_len[k, 1, lev], off_len[k, 2, lev] = parse(Int, s[1][12:end]), parse(Int, s[2][12:end-1])
					seekstart(fid)
					iter = eachline(fid)
					first_lev += 1				# So that next time this loop is executed it will start from the next level
				end
			else								# A sigle level variable
				s = split(it, ',')[11:12]		# Should contain the "_offset": XX, "_length": YY
				off_len[k, 1, 1], off_len[k, 2, 1] = parse(Int, s[1][12:end]), parse(Int, s[2][12:end-1])	# end-1 becase last char is the '}'
			end
			break								# No need to continue, we found what we were looking for
			@label next_it
		end
	end
	close(fid)
	return off_len
end

# ------------------------------------------------------------------------------------------------------------------------
"""
    listecmwfvars(source::Symbol=:reanalysis; single::Bool=true, levlist::Bool=false, contain::AbstractString="")

Print a list of CDS ERA5 variables.

### Args
- `source`: The source of the data. It can be either ``:reanalysis`` or ``:forecast``. Default is `:reanalysis`.

### Kwargs
- `single`: If true, only single-level variables are listed. If false, pressure-level variables are listed [Default is true].
- `pressure`: If true, only pressure-level variables are listed. If false, single-level variables are listed.
- `contain`: A string to filter the variables by their Name. Only those containing this string (case sensitive)
  are listed. If not provided, all variables are listed.

#### Example
```julia
# Print all pressure-level variables.
listecmwfvars(pressure=true)

# Print only single-level variables containing "Temperature" in their name from the foorecast datasets.
listecmwfvars(:forecast, contain="Temperature")
```
"""
function listecmwfvars(source::Symbol=:reanalysis; single::Bool=true, pressure::Bool=false, contain::AbstractString="", test::Bool=false)
	what = (source == :reanalysis) ? "era5" : "fc"
	d, title_str = helper_ecmwf_vars(single, pressure, what)
	if (contain != "")
		d = filter(((k,v),) -> contains(v[2], contain), d)
		isempty(d) && (@info "No variables found in the dataset for the search string \"$contain\""; return nothing)
	end
	header = (what == "fc") ? ["ID","Name","Units"] : ["ID","Long-Name (nc var name)","Name","Units"]
	align = (what == "fc") ? [:c,:l,:c] : [:c,:l,:l,:c]
	t = (what == "fc") ? " (Forecast)" : " (ERA5)";	
	test && return nothing
	ds = sort(d, by=first)
	pretty_table(hcat(collect(keys(ds)),stack(values(ds), dims=1)), header=header, alignment=align,
	             title=title_str * "-level variables" * t, title_alignment=:l, crop=:horizontal)
end

# ------------------------------------------------------------------------------------------------------------------------
"""
    era5vars(varID; single::Bool=true, pressure::Bool=false) -> String

Selec one or more variables from a CDS ERA5 dataset.

This function returns a JSON formatted string that can be used as an input to the ``ecmwf()`` function `params` option.
See the ``listecmwfvars()`` function for a list of available variables.

### Args
- `varID`: The variable name. It can be a string or a symbol to select a unique variavle, or a vector of
  strings/symbols to select multiple variables.

### Kwargs
- `single`: If true, only single-level variables are listed. If false, pressure-level variables are listed [Default is true].
- `pressure`: If true, only pressure-level variables are listed. If false, single-level variables are listed.
  [Default is false].

### Returns
A string with the JSON formatted variable name.

### Example
```julia
# "t2m" is the 2m temperature and "skt" is the skin temperature
var = era5vars(["t2m", "skt"])
```
"""
era5vars(varID::Union{String, Symbol}; single::Bool=true, pressure::Bool=false) = era5vars([string(varID)], single=single, pressure=pressure)
function era5vars(varID::Union{Vector{String}, Vector{Symbol}}; single::Bool=true, pressure::Bool=false)::String
	d = helper_ecmwf_vars(single, pressure, "era5")[1]
	_vars = (eltype(varID) == Symbol) ? string.(varID) : varID
	for k = 1:numel(_vars)
		!haskey(d, _vars[k]) &&
			error("Variable \"$(_vars[k])\" not found in the $(pressure ? "pressure" : "single")-level dataset")
	end
	# Next line took me HOURS to figure it out. Shame on your printf Julia, shame on you.
	@sprintf("\"variable\": [\n\t\"%s\"\n],", join([d[k][1] for k in _vars], "\",\n\t\""))
end

# ---------------------------------------------------------------------------------------------------------------
# The four variable tables (era5vars2d/3d, fcvars2d/3d) are plain Dict literals in their own files,
# and they never change while Julia is running. `include`ing one on every call means parsing and
# evaluating a few hundred entries each time — paid by era5vars(), by ecmwf()'s own variable check,
# and by every catalogue a GUI puts in front of the user. Read each file ONCE per session and keep
# the Dict; the second and later asks are a lookup.
const ECMWF_VARS_CACHE = Dict{String, Dict{String, Vector{String}}}()

function helper_ecmwf_vars(single::Bool, pressure::Bool, prefix::String)::Tuple{Dict{String, Vector{String}}, String}
	pressure && (single = false);	!single && (pressure = true)
	dim_char = (single) ? "2" : "3";	title_str = ((single) ? "\nSingle" : "\nPressure")
	name = prefix * "vars" * dim_char * "d"
	d = get(ECMWF_VARS_CACHE, name, nothing)
	if (d === nothing)
		d = include(joinpath(dirname(pathof(GMTmodule[])), "extras/" * name * ".jl"))
		ECMWF_VARS_CACHE[name] = d
	end
	return d, title_str
end
	
# ---------------------------------------------------------------------------------------------------------------
"""
    era5time(; year="", month="", day="", hour="") -> String

Select one or more date-times from a CDS ERA5 dataset.

This function returns a JSON formatted string that can be used as an input to the ``ecmwf()`` function `params` option.

### Kwargs
- `year`: The year(s) to select. It can be a string to select a unique year, or a vector of strings or Ints to select multiple years.
  It can also be a range of years, e.g. "2010:2020".
- `month`: The month(s) to select. It can be a string to select a unique month, or a vector of strings or Ints to select multiple months.
  It can also be a range of months, e.g. "01:06".
- `day`: The day(s) to select. It can be a string to select a unique day, or a vector of strings or Ints to select multiple days.
  It can also be a range of days, e.g. "01:20".
- `hour`: The hour(s) to select. It can be a string to select a unique hour, or a vector of strings or Ints to select multiple hours.
  It can also be a range of hours, e.g. "01:10".

### Returns
A string with the JSON formatted date-time.

### Example
```julia
# All times in 2023
var = era5time(year="2023")
```
"""
function era5time(; year="", month="", day="", hour="")
	_y, _m, _d, _h = agora()
	yr = getdtp(year, [_y]);	(yr === nothing) && error("Unknown type for 'year'")
	mo = getdtp(month, [_m]);	(mo === nothing) && error("Unknown type for 'month'")
	dy = getdtp(day, [_d]);	(dy === nothing) && error("Unknown type for 'day'")
	hr = getdtp(hour, [_h]);	(hr === nothing) && error("Unknown type for 'hour'")
	s = @sprintf("\"year\": [\"%s\"],\n\"month\": [\"%s\"],\n\"day\": [\"%s\"],\n\"time\": [\"%s\"],\n", yr, mo, dy, hr)
	s = replace(s, "[\"[" => "[");	s = replace(s, "]\"]" => "]");		# Remove double [[ & ]]
	return s
end
	
function getdtp(x, def)::Union{Vector{String}, Nothing}		# used also in ecmwf() to get the pressure levels
	(x == "") ? def : (typeof(x) <: OrdinalRange) ? string.(collect(x)) : isa(x, Vector{Int}) ? string.(x) : isa(x, Vector{String}) ? x : isa(x, String) ? [x] : nothing
end

function agora()	# Must put this in a separate function because I want to use the keywords year, month, etc
	t = now()-Day(5)	# 5 days ago because the 5 in ERA5 means that the most recent data is 5 days ago.
	return string(year(t)), string(month(t)), string(day(t)), string(hour(t))
end
	
# ---------------------------------------------------------------------------------------------------------------
"""
	D = meteostat() -> GMTdataset

Download the Meteostat stations list and return it as a GMTdataset.
"""
function meteostat()::GMTdataset
	load_meteostat("", "", 0, true)	# Download/read the Meteostat stations list and return it as a GMTdataset.
end

# ---------------------------------------------------------------------------------------------------------------
"""
    D = meteostat(lon::Real, lat::Real, [granularity::Dates.Period,] [startdate::Date,] [enddate::Date,] verbose::Bool=true) -> GMTdataset

Download data from the station that is closest to the given coordinates.

### Args
- `lon`: Longitude of the location.
- `lat`: Latitude of the location.
- `granularity`: The granularity of the data. It can be either `Day` or `Hour` (from the `Dates` module),
   where `Day` means one value per day and `Hour` means one value per hour. `Day` is the default.
- `startdate`: The start date of the data to extract. If not provided, it defaults to the first day of the
   current year for `Hour` granularity or an old year (1900), such that the entire time series is downloaded,
   for `Day` granularity.
- `enddate`: The end date of the data to extract. If not provided, it defaults to today.
- `verbose`: If `true`, print download/load file information.

The files are downloaded from the Meteostat endpoint and saved in a cache folder in the _tmp_ directory. Later
reuse reads from the cache folder when files are not older than a day to ensure that the most updated data is used. 

### Returns
A `GMTdataset` with the data from the closest station to the given coordinates.

### Example
```julia
# Download data from the stations that are closest to the given coordinates.
D = meteostat(-8.0, 37.0, Date(2023), Date(2024))

# Download hourly data for the first 6 months of 2025
D = meteostat(-8.0,37.0, Hour, Date(2025,6,30))
```
"""
meteostat(lon::Real, lat::Real, date1::Date, date2::Date, verbose::Bool=true) = meteostat(lon, lat, Day, date1, date2, verbose)

function meteostat(lon::Real, lat::Real, granul::Type{T}, startdate::Union{Date, Nothing}=nothing, enddate::Union{Date, Nothing}=nothing, verbose::Bool=true) where {T<:Dates.Period}
	@assert -180 <= lon <= 360 && -90 <= lat <= 90  "Coordinates must be between -180 and 360 and -90 and 90."
	granul_s, date1_s, date2_s = helper_meteostat(granul, startdate, enddate)
	_meteostat(Float64(lon), Float64(lat), granul_s, date1_s, date2_s, verbose)
end

# ---------------------------------------------------------------------------------------------------------------
"""
    D = meteostat(ID::String, [granularity::Dates.Period,] [startdate::Date,] [enddate::Date,] verbose::Bool=true) -> GMTdataset

Same as above but using a station ID or Name instead of a location specified by coordinates. `ID` can be the
5 characters station ID or a part of the station Name (see the `meteostat()` function). The second form is less
reliable since partial names (case sensitive) may match multiple stations.

### Example
```julia
# Plot 2018 temperature data for Vancouver, BC.
D = meteostat("Vancouver", Date(2018,1,1), Date(2018,12,31));
viz(D, title="Temperature in Vancouver, BC")
```
"""
meteostat(ID::String, startdate::Union{Date, Nothing}=nothing, enddate::Union{Date, Nothing}=nothing, verbose::Bool=true) =
	meteostat(ID, Day, startdate, enddate, verbose)

function meteostat(ID::String, granul::Type{T}, startdate::Union{Date, Nothing}=nothing, enddate::Union{Date, Nothing}=nothing,
                   verbose::Bool=true)::GMTdataset{Float64, 2} where {T<:Dates.Period}
	granul_s, date1_s, date2_s = helper_meteostat(granul, startdate, enddate)
	Dst = load_meteostat("", "", 0, verbose)			# Get the stations list
	any(Dst.attrib["ID"] .== ID) && return _meteostat(ID, granul_s, date1_s, date2_s, false, verbose)
	if ((ind = findfirst(contains.(Dst.attrib["Name"], ID))) !== nothing)
		return _meteostat(Dst.attrib["ID"][ind], granul_s, date1_s, date2_s, false, verbose)
	end
	@warn("Station ID or Name \"$ID\" not found in the Meteostat stations list.")
	GMTdataset()	# If not found, return an empty dataset
end

# ---------------------------------------------------------------------------------------------------------------
function helper_meteostat(granul, startdate, enddate)
	# Helper function to check args validity and defaults settings. Used by two methods.
	(granul != Day && granul != Hour) && error("Granularity must be either 'Day' or 'Hour'")
	(enddate === nothing)   && (enddate = today())		# If no end date is given, use today
	(startdate === nothing) && (startdate = (granul == Hour) ? Date(year(enddate)) : Date(1900))	# Either current year or very old date
	@assert startdate < enddate "Start date must be before to end date."
	return string(granul), string(startdate), string(enddate)
end

# ---------------------------------------------------------------------------------------------------------------
"""
    D = meteostat(lon::Real, lat::Real; granularity::String="day", startdate::String="", enddate::String="", verbose::Bool=true)

This method does the same as the `meteostat(lon, lat, granul, startdate, enddate, verbose)` method but uses
`args` (``lon``, ``lat``) and `kwargs` (``granularity``, ``startdate``, ``enddate``, ``verbose``) as string types.

### Example
```julia
D = meteostat(-8.0,37.0, granularity="hour", startdate="2025-02-01", enddate="2025-05-30")
```
"""
function meteostat(lon::Real, lat::Real; granularity::String="day", startdate::String="", enddate::String="", verbose::Bool=true)::GMTdataset{Float64,2}
	_meteostat(Float64(lon), Float64(lat), granularity, startdate, enddate, verbose)
end
function _meteostat(lon::Float64, lat::Float64, granul::String, startdate::String, enddate::String, verbose::Bool)::GMTdataset{Float64,2}
	@assert -180 <= lon <= 360 && -90 <= lat <= 90  "Coordinates must be between -180 and 360 and -90 and 90."
	(enddate == "")   && (enddate = string(today()))			# If no end date is given, use today
	(startdate == "") && (startdate = string(Date(1900)))		# If no start date is given, use very old date
	Dstations = meteostat()						# Get the stations list
	dists = mapproject(Dstations[:, [1,2]], G="$lon/$lat", o=2)::GMTdataset{Float64,2}	# Calculate the distances to the stations
	ind = argmin(dists)							# index of the closest station
	id = Dstations.attrib["ID"][ind]::String	# Station ID
	_meteostat(id, granul, startdate, enddate, false, verbose)
end

# ---------------------------------------------------------------------------------------------------------------
"""
    D = meteostat(ID::String; granularity::String="day", startdate::String="", enddate::String="", name::Bool=false, verbose::Bool=true)

This method let us pass `ID` as either the sation ID or a part of the station Name,
but in this later case here we must set `name=true`.

### Example
```julia
D = meteostat("Faro", granularity="hour", startdate="2025-02-01", enddate="2025-05-30", name=true);
```
"""
function meteostat(ID::AbstractString; granularity::String="day", startdate::String="", enddate::String="",
                   name::Bool=false, verbose::Bool=true)::GMTdataset{Float64,2}
	_meteostat(string(ID), lowercase(granularity), startdate, enddate, name, verbose)
end

# MAIN WORKER FUN. All strongly typed inputs to do not let Julia "recompile at will"
function _meteostat(ID::String, granularity::String, startdate::String, enddate::String, name::Bool, verbose::Bool)::GMTdataset{Float64,2}
	have_sdate = (startdate != "")			# If the start date is given
	have_edate = (enddate != "")			# If the end date is given

	if (name)								# If it's a station name, find its ID
		Dst = load_meteostat("", "", 0, true)		# Get the stations list
		ind = findfirst(contains.(Dst.attrib["Name"], ID))
		(ind === nothing) && (@warn("Station Name \"$ID\" not found in the Meteostat stations list."); return GMTdataset())
		ID = Dst.attrib["ID"][ind]::String			# Now get the station ID
	end

	granul = lowercase(granularity)
	!have_edate && (enddate = string(today()))		# If no end date is given, use today
	!have_sdate && (startdate = (granul == "hour") ? string(year(today())) : "1900-01-01")	# Either current year or very old date
	date_b, date_e = Date(startdate), Date(enddate)
	@assert (date_b < date_e) "Start date must be before end date."
	
	function chop_start(D_, date_b)::GMTdataset{Float64,2}			# Remove the first rows until the start date
		_ind = findlast(datetime2unix(DateTime(date_b)) .>= view(D_, :, 1))
		(_ind === nothing) && return D_		# If no rows before the start date, return the original dataset
		mat2ds(D_, (_ind:size(D_,1), :))
	end
	function chop_end(D_, date_e)::GMTdataset{Float64,2}			# Remove the rows after end date
		_ind = findfirst(datetime2unix(DateTime(date_e)) .<= view(D_, :, 1))		# Find rows till the end date
		(_ind === nothing) && return D_		# If no rows after the end date, return the original dataset
		mat2ds(D_, (1:_ind, :))
	end

	if (granul == "day")
		D::GMTdataset{Float64,2} = load_meteostat(ID, granul, 1, verbose)	# No matter what try, it fucking insists it's a Any
		have_sdate && (D = chop_start(D, date_b))
		have_edate && (D = chop_end(D, date_e))
	else
		year1 = have_sdate ? parse(Int, startdate[1:4]) : year(now())	# Get a year from the start date
		year2 = have_edate ? parse(Int, enddate[1:4]) : 0
		(year2 == 0) && (year2 = year1)			# If no end date, use the start date year. That is, use current year
		n_years = (year2 - year1 + 1)
		D = load_meteostat(ID, granul, year1, verbose)
		if (n_years > 1)						# If more than one year, read multiple files
			Dv = Vector{GMTdataset{Float64,2}}(undef, n_years-1)
			for k = year1+1:year2
				Dv[k-year1] = load_meteostat(ID, granul, k, verbose)
			end
		end
		if (have_sdate && (date_b > Date(year1)))
			D = chop_start(D, date_b)					# Remove the first rows until the start date
		end
		if (have_edate && (date_e < Date(year2+1)-Day(1)))
			_D::GMTdataset{Float64,2} = (year1 == year2) ? D : Dv[end]			# pick the last 'D'
			(year1 == year2) ? (D = chop_end(_D, date_e)) : (Dv[end] = chop_end(Dv[end], date_e))
		end
		(n_years > 1) && (D = ds2ds([D, ds2ds(Dv)]))	# If more than one year, stack the partial datasets
	end
	return D
end

# ---------------------------------------------------------------------------------------------------------------
function load_meteostat(ID::AbstractString, granularity::String, ano::Int, verbose::Bool=false)::GMTdataset{Float64, 2}
	# Load meteostat files. If 'ano' is 0, it reads the stations file.
	# 'ano' is ignored for 'day' granularity, but it NEEDS to be != 0.
	# 'granularity' can be either "day" or "hour". If "day", 'ano' is ignored.
	# 'ID' is the station ID. Ignored when 'ano' is 0 (because it then reads the stations).
	
	function file_is_old(fname::String, age::Int)
		unix2datetime(mtime(fname)) < today() - Day(age)
	end

	endpoint = "https://bulk.meteostat.net/v2/"
	#endpoint = "https://data.meteostat.net/"
	cache = joinpath(tempdir(), ".meteostat", "cache")		# WARNING: the ".meteostat" in dir name is important! (checked by gdalread)
	if (ano == 0)								# Read the stations file
    	fname = joinpath(cache, "stations.csv.gz")
		if (!isfile(fname) || file_is_old(fname, 30))		# If the file does not exist or is older than 1 month
			isdir(cache) || mkpath(cache);
			verbose && @info "Downloading $(endpoint)stations/slim.csv.gz to $fname"
			Downloads.download("https://bulk.meteostat.net/v2/stations/slim.csv.gz", fname)
		end
	else
		fname = (granularity == "day") ? joinpath(cache, "daily", ID * ".csv.gz") : joinpath(cache, "hourly", string(ano), ID * ".csv.gz")
		old = file_is_old(fname, 1)
		(granularity == "hourly") && (ano < year(today())) && (old = false)	# If hourly and year is not current, then file is NOT old
		if (!isfile(fname) || old)				# If the file does not exist or is older than 1 day
			uri = (granularity == "day") ? "$(endpoint)daily/" * ID * ".csv.gz" : "$(endpoint)hourly/$(ano)/" * ID * ".csv.gz"
			(granularity == "day") ? mkpath(joinpath(cache,"daily")) : mkpath(joinpath(cache,"hourly", string(ano)))
			verbose && @info "Downloading $uri to $fname"
			Downloads.download(uri, fname)
		end
	end
	verbose && @info "Reading $fname"
	gdalread("/vsigzip/" * fname)::GMTdataset{Float64,2}
end
