# FDSN web-service client: station metadata and waveforms from any FDSN data centre (EarthScope by default).
#
# A Julia port of MathWorks' "MATLAB Tools for EarthScope" (https://github.com/mathworks/MATLAB-Tools-for-EarthScope):
#   seisFetch.Stations   -> fdsn_stations
#   seisFetch.Timeseries -> fdsn_waveforms
#   seisFetch.rdsaczip   -> read_sac (a .zip of SAC files is read through GDAL's /vsizip/)
# The third-party MATLAB readers the toolbox relies on (rdmseed, rdsac) are replaced by the pure-Julia
# decoders read_mseed (miniSEED 2: Steim-1, Steim-2, int16, int32, float32, float64) and read_sac.

const FDSN_NODES = Dict{String,String}(
	"earthscope" => "https://service.earthscope.org",
	"iris"       => "https://service.earthscope.org",
	"geofon"     => "https://geofon.gfz.de",
	"gfz"        => "https://geofon.gfz.de",
	"orfeus"     => "https://www.orfeus-eu.org",
	"resif"      => "https://ws.resif.fr",
	"ingv"       => "https://webservices.ingv.it",
	"ethz"       => "https://eida.ethz.ch",
	"bgr"        => "https://eida.bgr.de",
	"ncedc"      => "https://service.ncedc.org",
	"scedc"      => "https://service.scedc.caltech.edu",
	"raspishake" => "https://data.raspberryshake.org",
)

# Station-service query parameters that are passed through as they are (besides the codes and times).
const FDSN_STATION_KEYS = ["minlatitude", "maxlatitude", "minlongitude", "maxlongitude", "latitude", "longitude",
                           "minradius", "maxradius", "startbefore", "startafter", "endbefore", "endafter",
                           "updatedafter", "includerestricted", "includecomments"]
# Dataselect-service query parameters that are passed through as they are.
const FDSN_DATASELECT_KEYS = ["quality", "minimumlength", "longestonly"]

# Columns of the station-service text format that are numbers. Everything else is kept as text.
const FDSN_NUMERIC_COLS = ("Longitude", "Latitude", "Elevation", "Depth", "Azimuth", "Dip", "Scale", "ScaleFreq",
                           "SampleRate", "TotalStations")

# ------------------------------------------------------------------------------------------------------
"""
    D = fdsn_stations(; network="", station="", location="", channel="", starttime="", endtime="",
                        level="station", format="text", service="earthscope", region=nothing, circle=nothing,
                        save=false, timeout=60, printurl=false, kw...)

Retrieve seismic network, station, channel or instrument-response metadata from an FDSN station web
service (`fdsnws/station/1`). By default the EarthScope (former IRIS) data centre is queried.

- `network`, `station`, `location`, `channel` (or `net`, `sta`, `loc`, `cha`): SEED code filters. They accept
   wildcards (`*`, `?`), comma-separated lists and minus-prefixed exclusions (*e.g.* `channel="BH?,-BH1"`).
   An empty filter is omitted; use `location="--"` to select blank location codes.
- `starttime`, `endtime`: Limit to metadata epochs active in this time window. Either a `DateTime`, a `Date` or an
   ISO8601 string (`"2025-07-29 22:00:00"` or `"2025-07-29T22:00:00"`). Times are UTC.
- `level`: `"network"`, `"station"` (default), `"channel"` or `"response"`.
- `format`: `"text"` (default) returns a ``GMTdataset``. `"xml"` (StationXML), `"geocsv"`, `"resp"` and `"sacpz"`
   return the service's answer as a `String`. The `"response"` level requires `xml`, `resp` or `sacpz`, and
   `resp` and `sacpz` require the `"response"` level.
- `service`: The FDSN data centre. One of $(join(sort(collect(keys(FDSN_NODES))), ", ")), or a full base URL
   (*e.g.* `"https://my.node.org"`).
- `region`: `(lon_min, lon_max, lat_min, lat_max)` geographic box, in degrees.
- `circle`: `(lon, lat, maxradius)` or `(lon, lat, minradius, maxradius)`. Radii in angular degrees.
- `save`: Save the service's original answer to a file with a unique name: `true` = in the current folder, a
   string = in that folder. The function then
   returns a tuple `(result, filename)`.
- `timeout`: Seconds to wait for the service (default 60).
- `printurl`: Print the request URL.

Any of the station-service parameters $(join(FDSN_STATION_KEYS, ", ")) can be passed by name
(*e.g.* `startafter="2020-01-01"`, `includerestricted=false`).

With `format="text"` the result is a ``GMTdataset`` whose numeric columns are the longitude and latitude (so it
can be plotted directly), followed by the other numeric fields of that level (elevation and depth in metres,
azimuth and dip in degrees, sample rate in samples per second). Empty numeric fields are NaN. The codes, names
and epoch start/end times are in the text column, separated by `" | "`, in the order given by the last name
of `colnames`. Each row is a metadata epoch, so one station or channel may appear in several rows. A query that
matches nothing returns an empty ``GMTdataset`` (or an empty string for the other formats).

### Examples
```julia
    D = fdsn_stations(network="IU", station="ANMO")
    C = fdsn_stations(network="IU", station="ANMO", location="*", channel="BH?", starttime="2025-07-29 22:00:00",
                      endtime="2025-07-30 04:00:00", level="channel")
    nearby = fdsn_stations(circle=(-106.46, 34.95, 5))
    xml = fdsn_stations(network="IU", station="ANMO", location="00", channel="BHZ", starttime="2025-07-29",
                        endtime="2025-07-30", level="response", format="xml")
```
"""
# Argument parser: turns whatever the user gave into concrete types and hands them to do_fdsn_stations.
function fdsn_stations(; network="", station="", location="", channel="", starttime="", endtime="",
                       level="station", format="text", service="earthscope", region=nothing, circle=nothing,
                       save=false, timeout=60, printurl=false, kw...)
	d = Dict{Symbol,Any}(kw)
	codes = fdsn_codes(d, network, station, location, channel)
	_level, _fmt = fdsn_word(level, "level"), fdsn_word(format, "format")
	_region = fdsn_coords(region, "region")
	_circle = fdsn_coords(circle, "circle")
	(!isempty(_region) && length(_region) != 4) && error("'region' must have 4 elements: lon_min, lon_max, lat_min, lat_max.")
	(!isempty(_circle) && !(length(_circle) in (3, 4))) && error("'circle' must be (lon, lat, maxradius) or (lon, lat, minradius, maxradius).")
	dosave, savedir = fdsn_save_arg(save)
	extra = fdsn_push_extra!(Pair{String,String}[], d, FDSN_STATION_KEYS, "fdsn_stations")
	do_fdsn_stations(codes, fdsn_time(starttime), fdsn_time(endtime), _level, _fmt, fdsn_word(service, "service"),
	                 _region, _circle, dosave, savedir, fdsn_seconds(timeout), fdsn_flag(printurl, "printurl"), extra)
end

function do_fdsn_stations(codes::NTuple{4,String}, t0::String, t1::String, level::String, fmt::String, service::String,
                          region::Vector{Float64}, circle::Vector{Float64}, dosave::Bool, savedir::String,
                          timeout::Float64, printurl::Bool, extra::Vector{Pair{String,String}})
	level = lowercase(level);	fmt = lowercase(fmt)
	!(level in ("network", "station", "channel", "response")) && error("'level' must be network, station, channel or response.")
	!(fmt in ("text", "xml", "geocsv", "resp", "sacpz")) && error("'format' must be text, xml, geocsv, resp or sacpz.")
	(level == "response" && !(fmt in ("xml", "resp", "sacpz"))) && error("The 'response' level requires format xml, resp or sacpz.")
	(fmt in ("resp", "sacpz") && level != "response") && error("Formats resp and sacpz require level=\"response\".")

	q = Pair{String,String}[]
	fdsn_push_codes!(q, codes)
	(t0 != "") && push!(q, "starttime" => t0)
	(t1 != "") && push!(q, "endtime"   => t1)
	if !isempty(region)
		push!(q, "minlongitude" => fdsn_num(region[1]), "maxlongitude" => fdsn_num(region[2]),
		         "minlatitude"  => fdsn_num(region[3]), "maxlatitude"  => fdsn_num(region[4]))
	end
	if !isempty(circle)
		push!(q, "longitude" => fdsn_num(circle[1]), "latitude" => fdsn_num(circle[2]))
		(length(circle) == 4) && push!(q, "minradius" => fdsn_num(circle[3]))
		push!(q, "maxradius" => fdsn_num(circle[end]))
	end
	append!(q, extra)
	push!(q, "level" => level, "format" => fmt, "nodata" => "404")

	url = fdsn_url(fdsn_baseurl(service, "station"), q)
	printurl && println(url)
	body = fdsn_request(url, timeout)

	fname = dosave ? fdsn_unique_name(joinpath(savedir, "fdsn_" * level * "." * (fmt == "text" ? "txt" : fmt))) : ""
	(fname != "") && write(fname, body)
	if (fmt == "text")
		D = fdsn_parse_text(String(body))
		D.attrib["Level"] = level
		D.attrib["URL"]   = url
		return dosave ? (D, fname) : D
	end
	return dosave ? (String(body), fname) : String(body)
end

# ------------------------------------------------------------------------------------------------------
"""
    D = fdsn_waveforms(; network, station, location="", channel, starttime, endtime, format="miniseed",
                         service="earthscope", save=false, timeout=60, printurl=false, kw...)

Retrieve seismic waveforms from an FDSN dataselect web service (`fdsnws/dataselect/1`) and decode them.
By default the EarthScope (former IRIS) data centre is queried.

- `network`, `station`, `location`, `channel` (or `net`, `sta`, `loc`, `cha`): SEED code filters, as in
   ``fdsn_stations``. `network`, `station` and `channel` are required. Use `location="--"` for blank location codes.
- `starttime`, `endtime`: The time window (required). A `DateTime`, a `Date` or an ISO8601 string. Times are UTC.
- `format`: `"miniseed"` (default) or `"sac"` (the service then sends a .zip of SAC files).
- `service`: The FDSN data centre. One of $(join(sort(collect(keys(FDSN_NODES))), ", ")), or a full base URL.
- `save`: Keep the data, `true` = in the current folder, a string = in that folder: the miniSEED answer as `NET.STA.LOC.CHA.mseed`, or each SAC
   file of the .zip under its own name. Existing files are never overwritten (a numbered name is used instead).
- `timeout`: Seconds to wait for the service (default 60).
- `printurl`: Print the request URL.

The dataselect parameters $(join(FDSN_DATASELECT_KEYS, ", ")) can also be passed by name.

Returns a `Vector{GMTdataset}`, one per continuous trace: a channel with gaps gives one trace per
continuous piece. Each trace has two columns, the sample time (seconds since 1970-01-01, UTC, flagged as a
time column so that plots show calendar time) and the sample value (raw counts: no instrument correction is
applied). Its `header` is the `NET.STA.LOC.CHA` id, and `attrib` holds `Network`, `Station`, `Location`,
`Channel`, `SampleRate`, `StartTime` and, for SAC, every defined SAC header variable. A query that matches no
data returns an empty vector.

### Example
```julia
    D = fdsn_waveforms(network="IU", station="ANMO", location="00", channel="BHZ",
                       starttime="2025-07-29 23:20:00", endtime="2025-07-29 23:50:00")
    plot(D[1], show=true)
```
"""
# Argument parser: turns whatever the user gave into concrete types and hands them to do_fdsn_waveforms.
function fdsn_waveforms(; network="", station="", location="", channel="", starttime="", endtime="",
                        format="miniseed", service="earthscope", save=false, timeout=60, printurl=false, kw...)
	d = Dict{Symbol,Any}(kw)
	codes = fdsn_codes(d, network, station, location, channel)
	dosave, savedir = fdsn_save_arg(save)
	extra = fdsn_push_extra!(Pair{String,String}[], d, FDSN_DATASELECT_KEYS, "fdsn_waveforms")
	do_fdsn_waveforms(codes, fdsn_time(starttime), fdsn_time(endtime), fdsn_word(format, "format"),
	                  fdsn_word(service, "service"), dosave, savedir, fdsn_seconds(timeout), fdsn_flag(printurl, "printurl"), extra)
end

function do_fdsn_waveforms(codes::NTuple{4,String}, t0::String, t1::String, fmt::String, service::String, dosave::Bool,
                           dir::String, timeout::Float64, printurl::Bool, extra::Vector{Pair{String,String}})::Vector{GMTdataset{Float64,2}}
	(codes[1] == "" || codes[2] == "" || codes[4] == "") && error("'network', 'station' and 'channel' are required.")
	(t0 == "" || t1 == "") && error("'starttime' and 'endtime' are required.")
	fmt = lowercase(fmt)
	!(fmt in ("miniseed", "mseed", "sac")) && error("'format' must be miniseed or sac.")

	q = Pair{String,String}[]
	fdsn_push_codes!(q, codes)
	push!(q, "starttime" => t0, "endtime" => t1)
	append!(q, extra)
	push!(q, "format" => (fmt == "sac" ? "sac.zip" : "miniseed"), "nodata" => "404")

	url = fdsn_url(fdsn_baseurl(service, "dataselect"), q)
	printurl && println(url)
	body = fdsn_request(url, timeout)
	isempty(body) && return GMTdataset{Float64,2}[]

	if (fmt != "sac")
		dosave && fdsn_save_file(joinpath(dir, fdsn_safe_name(join(codes, '.')) * ".mseed"), body)
		return read_mseed(body)
	end

	zipname = tempname() * ".zip"
	write(zipname, body)
	try
		D = GMTdataset{Float64,2}[]
		for name in vsizip_members(zipname)
			b = vsi_readall("/vsizip/" * replace(zipname, '\\' => '/') * "/" * name)
			dosave && fdsn_save_file(joinpath(dir, fdsn_safe_name(basename(name))), b)
			push!(D, sac_decode(b, basename(name)))
		end
		return D
	finally
		rm(zipname, force=true)
	end
end

# ------------------------------------------------------------------------------------------------------
# Query building and transport

function fdsn_codes(d::Dict{Symbol,Any}, network, station, location, channel)::NTuple{4,String}
	net = ((val = pop!(d, :net, nothing)) !== nothing) ? val : network
	sta = ((val = pop!(d, :sta, nothing)) !== nothing) ? val : station
	loc = ((val = pop!(d, :loc, nothing)) !== nothing) ? val : location
	cha = ((val = pop!(d, :cha, nothing)) !== nothing) ? val : channel
	return fdsn_codestr(net), fdsn_codestr(sta), fdsn_codestr(loc), fdsn_codestr(cha)
end
fdsn_codestr(x::String) = String(strip(x))
fdsn_codestr(x::SubString{String}) = fdsn_codestr(String(x))
fdsn_codestr(x::Symbol) = string(x)
fdsn_codestr(x::Tuple) = join(fdsn_codestr.(x), ',')		# A list of codes
fdsn_codestr(x::Vector{String}) = join(fdsn_codestr.(x), ',')
fdsn_codestr(x::Vector{Symbol}) = join(fdsn_codestr.(x), ',')
fdsn_codestr(x) = error("A SEED code must be a String, a Symbol or a list of them, not a $(typeof(x)).")

# Argument parsers for the public functions: each returns ONE concrete type, or errors with the option's name.
fdsn_word(x::String, ::String) = x
fdsn_word(x::Symbol, ::String) = string(x)
fdsn_word(x, name::String) = error("'$name' must be a String or a Symbol, not a $(typeof(x)).")

fdsn_coords(::Nothing, ::String) = Float64[]
fdsn_coords(x::Vector{Float64}, ::String) = x
fdsn_coords(x::Vector{Int}, ::String) = Float64.(x)
fdsn_coords(x::Tuple, name::String) = Float64[fdsn_seconds(v, name) for v in x]
fdsn_coords(x, name::String) = error("'$name' must be a Tuple or a Vector of numbers, not a $(typeof(x)).")

fdsn_seconds(x::Float64, ::String="timeout") = x
fdsn_seconds(x::Int, ::String="timeout") = Float64(x)
fdsn_seconds(x::Float32, ::String="timeout") = Float64(x)
fdsn_seconds(x, name::String="timeout") = error("'$name' must be a number, not a $(typeof(x)).")

fdsn_flag(x::Bool, ::String) = x
fdsn_flag(x, name::String) = error("'$name' must be true or false, not a $(typeof(x)).")

fdsn_save_arg(x::Bool) = (x, "")					# (dosave, folder)
fdsn_save_arg(x::String) = (x != "", x)
fdsn_save_arg(x) = error("'save' must be true, false or a folder name, not a $(typeof(x)).")

function fdsn_push_codes!(q::Vector{Pair{String,String}}, codes::NTuple{4,String})
	for (k, key) in enumerate(("net", "sta", "loc", "cha"))
		(codes[k] != "") && push!(q, key => codes[k])
	end
	return q
end

# Pass-through parameters. Anything not in 'keys' is an error, so a typo is never silently ignored.
function fdsn_push_extra!(q::Vector{Pair{String,String}}, d::Dict{Symbol,Any}, keys::Vector{String}, fun::String)
	for (k, v) in d
		key = lowercase(string(k))
		!(key in keys) && error("$fun: unknown option '$k'. Accepted extras are: $(join(keys, ", ")).")
		push!(q, key => fdsn_extra_val(v, key))
	end
	return q
end
fdsn_extra_val(v::Bool, ::String) = string(v)
fdsn_extra_val(v::Union{DateTime, Date, String, SubString{String}}, ::String) = fdsn_time(v)
fdsn_extra_val(v::Symbol, ::String) = string(v)
fdsn_extra_val(v::Union{Int, Float64, Float32}, key::String) = fdsn_num(fdsn_seconds(v, key))
fdsn_extra_val(v, key::String) = error("'$key' must be a String, a Symbol, a number, a Bool or a date, not a $(typeof(v)).")

fdsn_time(t::DateTime) = Dates.format(t, "yyyy-mm-ddTHH:MM:SS.sss")
fdsn_time(t::Date) = string(t)
fdsn_time(t::String) = replace(String(strip(t)), ' ' => 'T')
fdsn_time(t::SubString{String}) = fdsn_time(String(t))
fdsn_time(t) = error("A time must be a DateTime, a Date or an ISO8601 String, not a $(typeof(t)).")
fdsn_num(x::Float64) = @sprintf("%.10g", x)

function fdsn_baseurl(service::String, what::String)::String
	s = lowercase(strip(service))
	if startswith(s, "http")
		base = String(rstrip(strip(service), '/'))
		contains(base, "/fdsnws/") && return endswith(base, "/query") ? base : base * "/query"
	else
		base = get(FDSN_NODES, s, "")
		(base == "") && error("Unknown FDSN service '$service'. Use one of $(join(sort(collect(keys(FDSN_NODES))), ", ")) or a full https:// base URL.")
	end
	return base * "/fdsnws/" * what * "/1/query"
end

# The FDSN codes, wildcards, commas and ISO times need no escaping; only characters outside that set are encoded.
function fdsn_url(base::String, q::Vector{Pair{String,String}})::String
	return base * "?" * join((k * "=" * fdsn_escape(v) for (k, v) in q), '&')
end

function fdsn_escape(s::String)::String
	io = IOBuffer()
	for c in s
		if ((isascii(c) && isletter(c)) || isdigit(c) || c in "-_.~*?,:")
			print(io, c)
		else
			for b in codeunits(string(c))  print(io, '%', uppercase(string(b, base=16, pad=2)))  end
		end
	end
	return String(take!(io))
end

# Returns the answer's bytes; an empty vector when nothing matched (HTTP 204/404). Any other HTTP failure is an
# error carrying the service's own explanation.
function fdsn_request(url::String, timeout::Float64)::Vector{UInt8}
	io = IOBuffer()
	resp = Downloads.request(url; output=io, timeout=timeout, throw=false,
	                         headers=["User-Agent" => "GMT.jl (+https://github.com/GenericMappingTools/GMT.jl)"])
	(resp isa Downloads.RequestError) && error("FDSN request failed: $(resp.message)\n\t$url")
	body = take!(io)
	(resp.status == 204 || resp.status == 404) && return UInt8[]
	(resp.status >= 400) && error("FDSN service answered HTTP $(resp.status):\n$(String(body))\n\t$url")
	return body
end

fdsn_safe_name(s::String) = replace(s, r"[\*\?<>:\"/\\|]" => "_")

function fdsn_unique_name(name::String)::String
	!isfile(name) && return name
	stem, ext = splitext(name)
	k = 1
	while isfile("$(stem)_$k$ext")  k += 1  end
	return "$(stem)_$k$ext"
end

function fdsn_save_file(name::String, bytes::Vector{UInt8})
	fname = fdsn_unique_name(name)
	write(fname, bytes)
	println("\tSaved ", abspath(fname))
	return fname
end

# Parse the station service 'text' format: one '#'-commented header line with '|'-separated names, then rows.
function fdsn_parse_text(txt::String)::GMTdataset{Float64,2}
	lines = filter(!isempty, strip.(split(txt, '\n')))
	(isempty(lines) || !startswith(lines[1], '#')) && return GMTdataset{Float64,2}()
	names = String.(strip.(split(lines[1][2:end], '|')))
	inum = [findfirst(==(c), names) for c in FDSN_NUMERIC_COLS]
	inum = Int[i for i in inum if i !== nothing]		# Numeric columns, Longitude first when present
	itxt = setdiff(1:length(names), inum)
	nr = length(lines) - 1
	mat = Matrix{Float64}(undef, nr, length(inum))
	txtcol = Vector{String}(undef, nr)
	for r = 1:nr
		f = split(lines[r+1], '|')
		(length(f) < length(names)) && append!(f, fill(SubString(""), length(names) - length(f)))
		for (j, i) in enumerate(inum)
			v = tryparse(Float64, strip(f[i]))
			mat[r, j] = (v === nothing) ? NaN : v
		end
		txtcol[r] = join(strip.(f[itxt]), " | ")
	end
	(nr == 0) && return GMTdataset{Float64,2}()
	D = mat2ds(mat, txtcol)
	D.colnames = [names[inum]; join(names[itxt], "|")]
	return D
end

# ------------------------------------------------------------------------------------------------------
# GDAL's virtual file system, to read the members of a .zip without unpacking it.

function vsizip_members(zipname::String)::Vector{String}
	lst = ccall((:VSIReadDirRecursive, libgdal), Ptr{Ptr{UInt8}}, (Cstring,), "/vsizip/" * replace(zipname, '\\' => '/'))
	(lst == C_NULL) && error("Could not open the .zip file $zipname")
	names = String[]
	k = 1
	while (p = unsafe_load(lst, k)) != C_NULL
		push!(names, unsafe_string(p))
		k += 1
	end
	ccall((:CSLDestroy, libgdal), Cvoid, (Ptr{Ptr{UInt8}},), lst)
	return sort!(filter(s -> !endswith(s, '/'), names))		# Directories end in '/'
end

function vsi_readall(path::String)::Vector{UInt8}
	fp = ccall((:VSIFOpenL, libgdal), Ptr{Cvoid}, (Cstring, Cstring), path, "rb")
	(fp == C_NULL) && error("Could not open $path")
	ccall((:VSIFSeekL, libgdal), Cint, (Ptr{Cvoid}, UInt64, Cint), fp, 0, 2)		# SEEK_END
	n = ccall((:VSIFTellL, libgdal), UInt64, (Ptr{Cvoid},), fp)
	ccall((:VSIFSeekL, libgdal), Cint, (Ptr{Cvoid}, UInt64, Cint), fp, 0, 0)		# SEEK_SET
	buf = Vector{UInt8}(undef, n)
	got = ccall((:VSIFReadL, libgdal), Csize_t, (Ptr{UInt8}, Csize_t, Csize_t, Ptr{Cvoid}), buf, 1, n, fp)
	ccall((:VSIFCloseL, libgdal), Cint, (Ptr{Cvoid},), fp)
	(got != n) && error("Short read of $path ($got of $n bytes)")
	return buf
end

# Read at most the first 'n' bytes of a GDAL virtual-file path (/vsizip/..., /vsigzip/..., or a plain file).
function vsi_readhead(path::String, n::Int)::Vector{UInt8}
	fp = ccall((:VSIFOpenL, libgdal), Ptr{Cvoid}, (Cstring, Cstring), path, "rb")
	(fp == C_NULL) && return UInt8[]
	buf = Vector{UInt8}(undef, n)
	got = ccall((:VSIFReadL, libgdal), Csize_t, (Ptr{UInt8}, Csize_t, Csize_t, Ptr{Cvoid}), buf, 1, n, fp)
	ccall((:VSIFCloseL, libgdal), Cint, (Ptr{Cvoid},), fp)
	return resize!(buf, got)
end

# ------------------------------------------------------------------------------------------------------
# miniSEED (SEED 2.4 data records)

@inline ms_u16(b::Vector{UInt8}, p::Int, be::Bool) =
	be ? (UInt16(b[p]) << 8) | UInt16(b[p+1]) : (UInt16(b[p+1]) << 8) | UInt16(b[p])
@inline ms_u32(b::Vector{UInt8}, p::Int, be::Bool) =
	be ? (UInt32(b[p]) << 24) | (UInt32(b[p+1]) << 16) | (UInt32(b[p+2]) << 8) | UInt32(b[p+3]) :
	     (UInt32(b[p+3]) << 24) | (UInt32(b[p+2]) << 16) | (UInt32(b[p+1]) << 8) | UInt32(b[p])
@inline ms_u64(b::Vector{UInt8}, p::Int, be::Bool) =
	be ? (UInt64(ms_u32(b, p, true)) << 32) | UInt64(ms_u32(b, p+4, true)) :
	     (UInt64(ms_u32(b, p+4, false)) << 32) | UInt64(ms_u32(b, p, false))

struct MSeedRecord
	net::String
	sta::String
	loc::String
	cha::String
	quality::Char
	t0::Float64				# First sample, seconds since 1970-01-01 UTC
	sps::Float64			# Samples per second
	data::Vector{Float64}
end

"""
    D = read_mseed(fname)
    D = read_mseed(bytes::Vector{UInt8})

Read a miniSEED (SEED 2.4 data records) file, a gzipped one (`.gz`), every miniSEED file inside a `.zip` archive
(members that are not miniSEED are skipped), or a buffer holding one, and return a `Vector{GMTdataset}` with one
element per continuous trace, as described in ``fdsn_waveforms``. Supported data encodings: Steim-1, Steim-2,
16- and 32-bit integers, 32- and 64-bit floats, in either byte order. Records without samples (log records,
ASCII encoding) are skipped. ``gmtread`` calls this for `.mseed`, `.miniseed` and `.msd` files (optionally
followed by `.gz` or `.zip`), for files whose first record identifies them as miniSEED, and whenever `mseed=true`.
"""
read_mseed(fname::String) =		# Records are self-contained, so the members of a .zip can be concatenated
	read_mseed(reduce(vcat, first.(seis_sources(fname, true))))
function read_mseed(buf::Vector{UInt8})::Vector{GMTdataset{Float64,2}}
	recs = MSeedRecord[]
	pos = 1
	while (pos + 47 <= length(buf))
		rec, reclen = mseed_record(buf, pos)
		(rec !== nothing) && push!(recs, rec)
		pos += reclen
	end
	return mseed_traces(recs)
end

function mseed_record(b::Vector{UInt8}, pos::Int)
	(b[pos] == UInt8('M') && b[pos+1] == UInt8('S') && b[pos+2] == 0x03) &&
		error("miniSEED version 3 records are not supported.")
	be = true
	yr = ms_u16(b, pos+20, be)
	if !(1900 <= yr <= 2100)
		be = false
		yr = ms_u16(b, pos+20, be)
		!(1900 <= yr <= 2100) && error("Not a miniSEED data record at byte $(pos-1).")
	end
	doy = ms_u16(b, pos+22, be)
	hh, mm, ss = b[pos+24], b[pos+25], b[pos+26]
	frac = ms_u16(b, pos+28, be)
	ns   = Int(ms_u16(b, pos+30, be))
	fac  = Int(reinterpret(Int16, ms_u16(b, pos+32, be)))
	mul  = Int(reinterpret(Int16, ms_u16(b, pos+34, be)))
	act  = b[pos+36]
	nblk = Int(b[pos+39])
	tcorr = reinterpret(Int32, ms_u32(b, pos+40, be))
	doff = Int(ms_u16(b, pos+44, be))
	boff = Int(ms_u16(b, pos+46, be))

	enc, wbe, reclen, usec = 0xff, be, 0, 0
	k = 0
	while (boff != 0 && k <= nblk && pos + boff + 3 <= length(b))
		p = pos + boff
		btype = ms_u16(b, p, be)
		if (btype == 1000)
			enc, wbe, reclen = b[p+4], b[p+5] == 0x01, 1 << Int(b[p+6])
		elseif (btype == 1001)
			usec = Int(reinterpret(Int8, b[p+5]))
		end
		boff = Int(ms_u16(b, p+2, be))
		k += 1
	end
	(reclen == 0) && error("miniSEED record at byte $(pos-1) has no blockette 1000 (unknown record length).")
	(pos + reclen - 1 > length(b)) && error("Truncated miniSEED record at byte $(pos-1).")

	sps = (fac == 0 || mul == 0) ? 0.0 : (fac > 0 && mul > 0) ? Float64(fac * mul) : (fac > 0) ? -fac / mul :
	      (mul > 0) ? -mul / fac : 1.0 / (fac * mul)
	(ns == 0 || sps <= 0 || enc == 0) && return nothing, reclen		# No samples, log or ASCII record

	t0 = datetime2unix(DateTime(yr)) + (doy - 1) * 86400.0 + hh * 3600.0 + mm * 60.0 + ss + frac * 1e-4 + usec * 1e-6
	((act & 0x02) == 0) && (t0 += tcorr * 1e-4)		# Time correction not applied yet
	data = mseed_decode(b, pos + doff, pos + reclen - 1, enc, ns, wbe)
	str(i, n) = String(strip(String(b[pos+i:pos+i+n-1])))
	return MSeedRecord(str(18, 2), str(8, 5), str(13, 2), str(15, 3), Char(b[pos+6]), t0, sps, data), reclen
end

function mseed_decode(b::Vector{UInt8}, p0::Int, p1::Int, enc::UInt8, ns::Int, be::Bool)::Vector{Float64}
	out = Vector{Float64}(undef, ns)
	nbytes = p1 - p0 + 1
	if (enc == 1)
		(2ns > nbytes) && error("miniSEED record too short for its $ns samples.")
		@inbounds for i = 1:ns  out[i] = reinterpret(Int16, ms_u16(b, p0 + 2(i-1), be))  end
	elseif (enc == 3)
		(4ns > nbytes) && error("miniSEED record too short for its $ns samples.")
		@inbounds for i = 1:ns  out[i] = reinterpret(Int32, ms_u32(b, p0 + 4(i-1), be))  end
	elseif (enc == 4)
		(4ns > nbytes) && error("miniSEED record too short for its $ns samples.")
		@inbounds for i = 1:ns  out[i] = reinterpret(Float32, ms_u32(b, p0 + 4(i-1), be))  end
	elseif (enc == 5)
		(8ns > nbytes) && error("miniSEED record too short for its $ns samples.")
		@inbounds for i = 1:ns  out[i] = reinterpret(Float64, ms_u64(b, p0 + 8(i-1), be))  end
	elseif (enc == 10 || enc == 11)
		steim_decode!(out, b, p0, nbytes ÷ 64, be, enc == 11)
	else
		error("Unsupported miniSEED data encoding $enc.")
	end
	return out
end

# Signed value of the 'k'-th (0-based, counting from the most significant) of 'cnt' fields 'n' bits wide,
# right-aligned in 'word'.
@inline function steim_field(word::UInt32, n::Int, cnt::Int, k::Int)::Int64
	v = Int64((word >> ((cnt - 1 - k) * n)) & ((UInt32(1) << n) - 0x01))
	return (v >= (Int64(1) << (n - 1))) ? v - (Int64(1) << n) : v
end

# Steim-1 / Steim-2 compressed data. Frames of 16 32-bit words; word 0 of a frame holds the 2-bit nibbles that say
# how each of the other 15 is packed. Words 1 and 2 of the first frame are the first and last sample.
function steim_decode!(out::Vector{Float64}, b::Vector{UInt8}, p0::Int, nframes::Int, be::Bool, v2::Bool)
	ns = length(out)
	diffs = Vector{Int64}(undef, 0)
	sizehint!(diffs, ns + 7)
	x0, xn = Int64(0), Int64(0)
	for f = 0:nframes-1
		fp = p0 + 64f
		ctrl = ms_u32(b, fp, be)
		for w = 1:15
			nib = (ctrl >> (30 - 2w)) & 0x03
			word = ms_u32(b, fp + 4w, be)
			if (f == 0 && w == 1)  x0 = Int64(reinterpret(Int32, word)); continue  end
			if (f == 0 && w == 2)  xn = Int64(reinterpret(Int32, word)); continue  end
			(nib == 0) && continue
			if (nib == 1)						# Four 8-bit differences (both versions)
				for k = 0:3  push!(diffs, steim_field(word, 8, 4, k))  end
			elseif (!v2)
				if (nib == 2)  for k = 0:1  push!(diffs, steim_field(word, 16, 2, k))  end
				else           push!(diffs, Int64(reinterpret(Int32, word)))
				end
			else
				dnib = word >> 30
				# (n bits per difference, number of differences) for each nibble/dnib pair
				n, cnt = (nib == 2) ? ((dnib == 1) ? (30, 1) : (dnib == 2) ? (15, 2) : (dnib == 3) ? (10, 3) : (0, 0)) :
				                      ((dnib == 0) ? (6, 5)  : (dnib == 1) ? (5, 6)  : (dnib == 2) ? (4, 7)  : (0, 0))
				(cnt == 0) && error("Invalid Steim-2 data word (nibble $nib, dnib $dnib).")
				for k = 0:cnt-1  push!(diffs, steim_field(word, n, cnt, k))  end
			end
		end
		(length(diffs) >= ns) && break
	end
	(length(diffs) < ns) && error("Steim data holds $(length(diffs)) samples, the record header says $ns.")
	x = x0
	out[1] = x0
	@inbounds for i = 2:ns			# The first difference is relative to the previous record: not used
		x += diffs[i]
		out[i] = x
	end
	(x != xn) && @warn("Steim decoding: last sample $x differs from the record's reverse integration constant $xn.")
	return out
end

# Join consecutive records of the same channel into continuous traces. A gap or overlap larger than half a
# sample, or a change of sample rate, starts a new trace.
function mseed_traces(recs::Vector{MSeedRecord})::Vector{GMTdataset{Float64,2}}
	isempty(recs) && return GMTdataset{Float64,2}[]
	id(r) = r.net * "." * r.sta * "." * r.loc * "." * r.cha
	sort!(recs, by = r -> (id(r), r.t0))
	D = GMTdataset{Float64,2}[]
	first = 1
	for k = 2:length(recs)+1
		if (k <= length(recs))
			a, r = recs[k-1], recs[k]
			nexpected = recs[first].t0 + (sum(length(recs[j].data) for j = first:k-1)) / recs[first].sps
			(id(r) == id(a) && r.sps == a.sps && abs(r.t0 - nexpected) <= 0.5 / r.sps) && continue
		end
		push!(D, mseed_trace(recs[first:k-1]))
		first = k
	end
	return D
end

function mseed_trace(recs::Vector{MSeedRecord})::GMTdataset{Float64,2}
	r1 = recs[1]
	y = reduce(vcat, (r.data for r in recs))
	t = r1.t0 .+ (0:length(y)-1) ./ r1.sps
	sid = r1.net * "." * r1.sta * "." * r1.loc * "." * r1.cha
	return seis_trace([t y], sid, Dict{String,String}("Network" => r1.net, "Station" => r1.sta, "Location" => r1.loc,
	                  "Channel" => r1.cha, "Quality" => string(r1.quality), "SampleRate" => string(r1.sps),
	                  "StartTime" => string(unix2datetime(r1.t0))), true)
end

function seis_trace(mat::Matrix{Float64}, sid::String, attrib::Dict{String,String}, abstime::Bool)::GMTdataset{Float64,2}
	D = GMTdataset(mat)
	set_dsBB!(D)
	D.header = sid
	D.colnames = [abstime ? "time" : "time(s)", sid]
	D.attrib = attrib
	abstime && (D.attrib["Timecol"] = "1")
	return D
end

# ------------------------------------------------------------------------------------------------------
# SAC binary files

const SAC_FLOATS = ["delta", "depmin", "depmax", "scale", "odelta", "b", "e", "o", "a", "fmt",
                    "t0", "t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9", "f",
                    "resp0", "resp1", "resp2", "resp3", "resp4", "resp5", "resp6", "resp7", "resp8", "resp9",
                    "stla", "stlo", "stel", "stdp", "evla", "evlo", "evel", "evdp", "mag",
                    "user0", "user1", "user2", "user3", "user4", "user5", "user6", "user7", "user8", "user9",
                    "dist", "az", "baz", "gcarc", "sb", "sdelta", "depmen", "cmpaz", "cmpinc",
                    "xminimum", "xmaximum", "yminimum", "ymaximum", "", "", "", "", "", "", ""]
const SAC_INTS   = ["nzyear", "nzjday", "nzhour", "nzmin", "nzsec", "nzmsec", "nvhdr", "norid", "nevid", "npts",
                    "nsnpts", "nwfid", "nxsize", "nysize", "",
                    "iftype", "idep", "iztype", "", "iinst", "istreg", "ievreg", "ievtyp", "iqual", "isynth",
                    "imagtyp", "imagsrc", "ibody", "", "", "", "", "", "", "",
                    "leven", "lpspol", "lovrok", "lcalda", ""]
const SAC_CHARS  = [("kstnm", 8), ("kevnm", 16), ("khole", 8), ("ko", 8), ("ka", 8), ("kt0", 8), ("kt1", 8), ("kt2", 8),
                    ("kt3", 8), ("kt4", 8), ("kt5", 8), ("kt6", 8), ("kt7", 8), ("kt8", 8), ("kt9", 8), ("kf", 8),
                    ("kuser0", 8), ("kuser1", 8), ("kuser2", 8), ("kcmpnm", 8), ("knetwk", 8), ("kdatrd", 8), ("kinst", 8)]
const SAC_ENUMS  = Dict{Int,String}(1 => "ITIME", 2 => "IRLIM", 3 => "IAMPH", 4 => "IXY", 5 => "IUNKN", 6 => "IDISP",
                    7 => "IVEL", 8 => "IACC", 9 => "IB", 10 => "IDAY", 11 => "IO", 12 => "IA", 13 => "IT0", 14 => "IT1",
                    15 => "IT2", 16 => "IT3", 17 => "IT4", 18 => "IT5", 19 => "IT6", 20 => "IT7", 21 => "IT8", 22 => "IT9",
                    50 => "IVOLTS")

"""
    D = read_sac(fname)

Read a binary SAC file (either byte order, header versions 6 and 7), a gzipped one (`.gz`), or every SAC file
inside a `.zip` archive (members that are not SAC files are skipped). Returns a ``GMTdataset`` for a single SAC
file and a `Vector{GMTdataset}` for a `.zip`. ``gmtread`` calls this for `.sac`, `.sac.gz` and `.sac.zip` files,
for files whose header identifies them as SAC, and whenever `sac=true` is given.

The two columns are the sample time and value. When the SAC reference time (`nzyear` ... `nzmsec`) is defined, the
time is absolute (seconds since 1970-01-01 UTC, flagged as a time column); otherwise it is the time in seconds
relative to the reference, `b + k*delta`. Every defined header variable is stored in `attrib` (the enumerated
ones by name, *e.g.* `"idep" => "IVEL"`), and `header` holds the `NET.STA.LOC.CHA` id.
"""
function read_sac(fname::String)
	src = seis_sources(fname, false)
	(lowercase(splitext(fname)[2]) == ".zip") && return GMTdataset{Float64,2}[sac_decode(b, nm) for (b, nm) in src]
	return sac_decode(src[1]...)
end

# ------------------------------------------------------------------------------------------------------
# Seismogram files for gmtread: one plain file, one gzipped file, or the members of a .zip. Recognized by
# name (.sac, .mseed, ... optionally followed by .gz or .zip) or, for any other name, by a header sniff.
# The format is chosen by 'mseed::Bool': true = miniSEED, false = SAC.

const SAC_SNIFF_NB   = 4*80		# SAC header words 0..79, enough to reach NVHDR (76) and NPTS (79)
const MSEED_SNIFF_NB = 48		# miniSEED 2.4 fixed section of the data header
const SAC_EXTS   = [".sac"]
const MSEED_EXTS = [".mseed", ".miniseed", ".msd"]

# True when 'b' starts like a SAC header: NVHDR is 6 or 7 and NPTS >= 0, both read in the same byte order.
function sac_sniff(b::Vector{UInt8})::Bool
	(length(b) < SAC_SNIFF_NB) && return false
	for be in (false, true)
		nv   = reinterpret(Int32, ms_u32(b, 4*76 + 1, be))
		npts = reinterpret(Int32, ms_u32(b, 4*79 + 1, be))
		(nv == 6 || nv == 7) && npts >= 0 && return true
	end
	return false
end

# True when 'b' starts like a miniSEED record. Version 3: "MS" + version byte 3 (40-byte fixed header). Version 2.4:
# a 6-char sequence number (digits, spaces or NULs), a quality indicator D/R/Q/M, a space or NUL, and a start year
# 1900..2100 with a day of year 1..366 in one byte order. Same test as read_mseed's, so both recognize the same files.
function mseed_sniff(b::Vector{UInt8})::Bool
	(length(b) >= 40 && b[1] == UInt8('M') && b[2] == UInt8('S') && b[3] == 0x03) && return true
	(length(b) < MSEED_SNIFF_NB) && return false
	all(c -> (UInt8('0') <= c <= UInt8('9')) || c == UInt8(' ') || c == 0x00, b[1:6]) || return false
	(b[7] in codeunits("DRQM") && (b[8] == UInt8(' ') || b[8] == 0x00)) || return false
	for be in (true, false)
		(1900 <= ms_u16(b, 21, be) <= 2100 && 1 <= ms_u16(b, 23, be) <= 366) && return true
	end
	return false
end

seis_sniff(b::Vector{UInt8}, mseed::Bool)::Bool = mseed ? mseed_sniff(b) : sac_sniff(b)
seis_nb(mseed::Bool)::Int = mseed ? MSEED_SNIFF_NB : SAC_SNIFF_NB

# True if the file name has one of 'exts', optionally followed by .gz or .zip (case-insensitive).
function is_seis_name(fname::String, exts::Vector{String})::Bool
	fn, ext = splitext(lowercase(fname))
	(ext == ".gz" || ext == ".zip") && ((fn, ext) = splitext(fn))
	return ext in exts
end
is_sac_name(fname::String)   = is_seis_name(fname, SAC_EXTS)
is_mseed_name(fname::String) = is_seis_name(fname, MSEED_EXTS)

# True if the file's header (or, for .gz/.zip, that of the gzipped file or of any zip member) is of that format.
function is_seis_file(fname::String, mseed::Bool)::Bool
	!isfile(fname) && return false
	fn  = replace(fname, '\\' => '/')
	ext = lowercase(splitext(fn)[2])
	nb  = seis_nb(mseed)
	try
		(ext == ".zip") && return any(m -> seis_sniff(vsi_readhead("/vsizip/" * fn * "/" * m, nb), mseed), vsizip_members(fn))
		(ext == ".gz")  && return seis_sniff(vsi_readhead("/vsigzip/" * fn, nb), mseed)
		return seis_sniff(read(fname, nb), mseed)
	catch
		return false
	end
end
is_sac_file(fname::String)   = is_seis_file(fname, false)
is_mseed_file(fname::String) = is_seis_file(fname, true)

# The (bytes, name) of each seismogram in 'fname': the file itself, its gunzipped content (.gz), or every member of
# a .zip that is of that format (README, response files, ... are skipped).
function seis_sources(fname::String, mseed::Bool)::Vector{Tuple{Vector{UInt8},String}}
	fn  = replace(fname, '\\' => '/')
	ext = lowercase(splitext(fn)[2])
	if (ext == ".zip")
		src = Tuple{Vector{UInt8},String}[]
		nb  = seis_nb(mseed)
		for m in vsizip_members(fn)
			p = "/vsizip/" * fn * "/" * m
			seis_sniff(vsi_readhead(p, nb), mseed) && push!(src, (vsi_readall(p), basename(m)))
		end
		isempty(src) && error("No $(mseed ? "miniSEED" : "SAC") files inside $fname")
		return src
	end
	(ext == ".gz") && return [(vsi_readall("/vsigzip/" * fn), basename(splitext(fn)[1]))]
	return [(read(fname), basename(fname))]
end

function sac_decode(b::Vector{UInt8}, name::String)::GMTdataset{Float64,2}
	(length(b) < 632) && error("$name: too short to be a SAC file.")
	be = false
	nv = reinterpret(Int32, ms_u32(b, 4*76 + 1, be))
	if !(1 <= nv <= 7)
		be = true
		nv = reinterpret(Int32, ms_u32(b, 4*76 + 1, be))
		!(1 <= nv <= 7) && error("$name: not a SAC file (bad header version).")
	end
	fw(k) = Float64(reinterpret(Float32, ms_u32(b, 4k + 1, be)))		# Header word k, 0-based
	iw(k) = Int(reinterpret(Int32, ms_u32(b, 4k + 1, be)))
	npts, leven = iw(79), iw(105)
	nwords = (leven == 0) ? 2npts : npts
	(length(b) < 632 + 4nwords) && error("$name: truncated SAC file ($npts samples announced).")

	att = Dict{String,String}()
	for (k, nm) in enumerate(SAC_FLOATS)
		(nm == "" || (v = fw(k-1)) == -12345.0) && continue
		att[nm] = string(v)
	end
	for (k, nm) in enumerate(SAC_INTS)
		(nm == "" || (v = iw(69 + k)) == -12345) && continue
		att[nm] = (startswith(nm, 'i') && haskey(SAC_ENUMS, v)) ? SAC_ENUMS[v] : string(v)
	end
	p = 441
	for (nm, n) in SAC_CHARS
		s = String(strip(String(b[p:p+n-1]), [' ', '\0']))
		(s != "" && s != "-12345") && (att[nm] = s)
		p += n
	end

	delta, b0 = fw(0), fw(5)
	if (nv == 7 && length(b) >= 632 + 4nwords + 22*8)	# v7 footer: delta, b, ... as doubles
		q = 632 + 4nwords + 1
		delta = reinterpret(Float64, ms_u64(b, q, be))
		b0    = reinterpret(Float64, ms_u64(b, q + 8, be))
	end
	y = Float64[reinterpret(Float32, ms_u32(b, 632 + 4(i-1) + 1, be)) for i = 1:npts]
	t = (leven == 0) ? Float64[reinterpret(Float32, ms_u32(b, 632 + 4(npts + i - 1) + 1, be)) for i = 1:npts] :
	                   collect(b0 .+ (0:npts-1) .* delta)

	ref = (iw(70), iw(71), iw(72), iw(73), iw(74), iw(75))
	abstime = !any(==(-12345), ref)
	if abstime
		t .+= datetime2unix(DateTime(ref[1])) + (ref[2] - 1) * 86400.0 + ref[3] * 3600.0 + ref[4] * 60.0 + ref[5] + ref[6] * 1e-3
		att["StartTime"] = string(unix2datetime(t[1]))
	end
	net, sta, loc, cha = get(att, "knetwk", ""), get(att, "kstnm", ""), get(att, "khole", ""), get(att, "kcmpnm", "")
	att["Network"], att["Station"], att["Location"], att["Channel"] = net, sta, loc, cha
	(leven != 0 && delta > 0) && (att["SampleRate"] = string(1 / delta))
	att["File"] = name
	return seis_trace([t y], net * "." * sta * "." * loc * "." * cha, att, abstime)
end
