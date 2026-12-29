"""
	analemma(; lon=0, lat=0, hour=12, year=2024, lonlat=false, data=false, cmap=:turbo, kwargs...)

Plot the analemma.

The analemma is the figure-8 pattern traced by the Sun's position in the sky
when observed from the same location at the same mean solar time throughout the year.

### Arguments
- `lon` : Observer longitude in degrees.
- `lat` : Observer latitude in degrees. If both `lon` and `lat` are equal to zero (the default)
   we compute your approximate location using web service based your IP address
   (this adds a delay to the calculations).
- `year` : Year for calculation (default: 2026). This is of minor importance but things slowly change with time.
- `hour` : Local mean solar time hour (0-24, default: 12 = noon)
- `cmap` : Colormap for day-of-year coloring (default: :turbo)
- `lonlat=false`: If `true`, plot longitude vs latitude; if `false` (default), plot azimuth vs elevation.
- `data=false`: If `true`, return the CO2 data in a GMTdataset.
- Additional kwargs are passed to `plot`

### Example
```julia
analemma(lon=-9, lat=38.7)     # Noon analemma in Lisbon
analemma(lat=-23.5, hour=9)    # 9 AM analemma in tropics

D = analemma(lon=-9, lat=38.7, lonlat=true, data=true)   # Get analemma in lon,lat as a GMTdataset
```
"""

function analemma(; lon::Real=0, lat::Real=0, hour::Real=12, year::Int=2026,
				  lonlat=false, data=false, cmap=:turbo, kwargs...)
	d = KW(kwargs)
	if (lon == 0 && lat == 0)  lon, lat = get_my_lonlat()  end
	_analemma(Float64(lon), Float64(lat), year, Float64(hour), cmap, lonlat==1, data==1, d)
end

function _analemma(lon, lat, year, hour, cmap, lonlat::Bool, data::Bool, d)

	TZ = round(Int, lon / 15)		# Approximate time zone from longitude
	n_days = Dates.isleapyear(year) ? 366 : 365
	ana = Matrix{Float64}(undef, n_days, 4)
	k = lonlat ? (1,2,3,4) : (3,4,1,2)		# lonlat: lon, lat, az, el ; else: az, el, lon, lat
	cnames = lonlat ? ["Lon", "Lat", "Azimuth", "Elevation"] : ["Azimuth", "Elevation", "Lon", "Lat"]

	hhmm = @sprintf("T%02d:%02d:00", floor(Int, hour), round(Int, getdecimal(hour) * 60))

	for day in 1:n_days
		date = Date(year, 1, 1) + Dates.Day(day - 1)
		datetime_str = Dates.format(date, "yyyy-mm-dd") * hhmm

		result = gmt(@sprintf("solar -I%g/%g+d%s+z%d -C", lon, lat, datetime_str, TZ))
		ana[day, 1], ana[day, 2], ana[day, 3], ana[day, 4] = result.data[k[1]], result.data[k[2]], result.data[k[3]], result.data[k[4]]
	end

	D = mat2ds(ana)
	data && (D.colnames = cnames; return D)

	do_show, fmt, savefig = get_show_fmt_savefig(d, true)		# Default is to show
	C = makecpt(cmap=cmap, range=(1, n_days))
	plot(D, marker="c", markersize="4p", cmap=C, zcolor=collect(1:n_days), colorbar=(xlabel="Day of year",),
	     xlabel= lonlat ? "Longitude" : "Azimuth", ylabel= lonlat ? "Latitude"  : "Elevation",
		 title=@sprintf("Analemma %02d:00 lat=%.1f", floor(Int, hour), lat), fmt=fmt, savefig=savefig, show=do_show, d...)
end

# ---------------------------------------------------------------------------------------------------
"""
	sunsetrise(; lon=0, lat=0, year=2026, TZ::Int=50, raise=false, both=false, data=false; kwargs...)

Plot sunrise and sunset times throughout the year for a given location.

Uses GMT's `solar` module for calculations.

### Arguments
- `lon` : Observer longitude in degrees.
- `lat` : Observer latitude in degrees. If both `lon` and `lat` are equal to zero (the default)
   we compute your approximate location using web service based your IP address
   (this adds a delay to the calculations).
- `year` : Year for calculation (default: 2026). This is of minor importance but things slowly change with time.
- `TZ` : Time zone offset in hours. By default (when the default value of 50 stands) we compute
  it from longitude but it doesn't take into account daylight saving time.
- `raise=false`: If `true`, plot sunrise times; if `false`, plot sunset times.
- `both=false`: If `true`, plot both sunrise and sunset times.
- `data=false`: If `true`, return the sunset or sunrise data (depending on `rise`)
   or both if `both=true` in a GMTdataset.
- Additional kwargs are passed to `plot`

### Returns
If `data=true` returns a GMTdataset if `both` is not set (false) or a tuple of GMTdatasets with
sunrise and sunset data if `both=true`. Returns `nothing` if a plot is made.

Example
-------
```julia
	sunsetrise(lat=38.7, lon=-9)  # Lisbon
	sunsetrise(lat=60)            # High latitude with long summer days

	Dsrise, Dsset = sunsetrise(lat=38.7, lon=-9, both=true, data=true)  # Get sunrise/set data
```
"""
function sunsetrise(; lon=0.0, lat=0.0, year::Int=2026, TZ::Int=50, raise=false, both=false,
                    data::Bool=false, kwargs...)
	d = KW(kwargs)
	_TZ = (TZ == 50) ? round(Int, (datetime2unix(now()) - datetime2unix(now(UTC))) / 3600) : TZ
	if (lon == 0 && lat == 0)  lon, lat = get_my_lonlat()  end
	_sunsetrise(Float64(lon), Float64(lat), year, _TZ, raise==1, both==1, data==1, d)
end
function _sunsetrise(lon, lat, year::Int, TZ::Int, raise::Bool, both::Bool, data::Bool, d)

	n_days = Dates.isleapyear(year) ? 366 : 365
	sunrise = Matrix{Float64}(undef, n_days, 2)
	both && (sunset = Matrix{Float64}(undef, n_days, 2))
	sun = sunrise			# For raise or set
	ind = raise ? 5 : 6		# 5 for raise, 6 for set

	for day in 1:n_days
		date = Date(year, 1, 1) + Dates.Day(day - 1)
		datetime_str = Dates.format(date, "yyyy-mm-dd")

		# Use solar: columns are lon, lat, az, el, sunrise, sunset, noon, duration, ...
		# Values are in fraction of day, multiply by 24 to get hours
		result = gmt(@sprintf("solar -I%g/%g+d%s+z%d -C", lon, lat, datetime_str, TZ))
		ydec = datetime2unix(yeardecimal(year + (day - 0.5) / n_days))
		both ? (sunrise[day, 1] = ydec; sunrise[day, 2] = result[1,5] * 24;
		        sunset[day, 1]  = ydec; sunset[day, 2]  = result[1,6] * 24) :
		       (sun[day, 1] = ydec; sun[day, 2] = result[1,ind] * 24)
	end
	
	doy = dayofyear(today())

	both ? (Dsr = mat2ds(sunrise); settimecol!(Dsr, col=1); Dss = mat2ds(sunset); settimecol!(Dss, col=1)) :
	       (Dsun = mat2ds(sun); settimecol!(Dsun, col=1))

	data && return both ? (Dsr, Dss) : Dsun

	title = @sprintf("%s lon=%.2f lat=%.2f", raise ? "Sunrise" : both ? "Sunrise/Sunset" : "Sunset", lon, lat)
	y_label = "Hour (UTC $(TZ))"
	xaxis_nt = (axes=:Sen, annot=1, annot_unit=:month, ticks=7, ticks_unit=:day_date)
	yaxis_nt = (annot=15, annot_unit=:minute2, ticks=5, ticks_unit=:minute2, label=y_label)
	par = (FORMAT_DATE_MAP="o", FORMAT_TIME_PRIMARY_MAP="abbreviated")

	do_show, fmt, savefig = get_show_fmt_savefig(d, true)		# Default is to show
	opt_R = ((val = find_in_dict(d, [:R :region :limits])[1]) !== nothing) ? val : "tightx"
	both ? plotyy(Dsr, Dss, yaxis=yaxis_nt, title=title, conf=par, R=opt_R, lw=1; d...) :
		   plot(Dsun, xaxis=xaxis_nt, yaxis=yaxis_nt, title=title, lc="#0072BD", lw="1p", conf=par, R=opt_R; d...)

	use_back  = (CTRL.limits[7] == 0.0 && CTRL.limits[8] == 0.0)	# Only used if -Rtight
	back_lims = CTRL.limits[1:4]
	both ? plot!([Dsr[doy:doy,1:2]; Dss[doy:doy,1:2]], marker=:circle, mc=:yellow, ms="6p", mec=:black, fmt=fmt, name=savefig, show=do_show) :
	       plot!(Dsun[doy:doy,1:2], marker=:circle, mc=:yellow, ms="6p", mec=:black)

	if (!both)
		lims = use_back ? back_lims : CTRL.limits[7:10]
		opt_R=@sprintf("%f/%f/%ft/%ft", lims[1], lims[2], lims[3]/24, lims[4]/24)
		basemap!(frame=(axes=:W, annot="15m", ticks="5m", label=y_label), axis2=(annot=1, annot_unit=:hour), R=opt_R, name=savefig,
		         fmt=fmt, conf=(FORMAT_CLOCK_MAP="-hham", FONT_ANNOT_PRIMARY="+9p", TIME_UNIT="d"), show=do_show)
	end
end

# ---------------------------------------------------------------------------------------------------
"""
	keeling(; data::Bool=false, kwargs...)

Plot the Keeling Curve - atmospheric CO2 concentration measured at Mauna Loa since 1958.

Data is fetched from NOAA (https://gml.noaa.gov/webdata/ccgg/trends/co2/co2_mm_mlo.txt).

### Arguments
- `data::Bool=false`: If `true`, return the CO2 data in a GMTdataset.
- Additional kwargs are passed to `plot`

### Returns
A GMTdataset of CO2 data if `data=true`, or `nothing` if a plot is made.

### Examples
```julia
D = keeling(data=true)          # Get CO2 data as GMTdataset

keeling(lw=1, lc=:darkgreen)    # Plot with custom line width and color
```
"""
function keeling(; data::Bool=false, kwargs...)

	opt_i = data ? "2,3,4,5,6,7" : "2,3"
	D = gmtread("https://gml.noaa.gov/webdata/ccgg/trends/co2/co2_mm_mlo.txt", i=opt_i)
	setdecyear_time!(D)		# First column is decimal year, make a Time column
	if (data)
		D.colnames[2:end] = ["monthly_average", "de-seasonalized", "#days", "st.dev_of_days", "unc.of_mon_mean"]
		return D
	end

	plot(D, lw=0.75, lc=:red, xlabel="Year", ylabel="CO@-2@- (ppm)", title="Keeling Curve - Mauna Loa CO@-2@-",
	     show=true; kwargs...)
end

# ---------------------------------------------------------------------------------------------------
"""
	enso(; data::Bool=false, data0::Bool=false, kwargs...)

Retrieve ENSO (El Niño-Southern Oscillation) data.

Data is fetched from NOAA (https://www.cpc.ncep.noaa.gov/data/indices/oni.ascii.txt). If plotted,
El Niño events (positive) shown in red, La Niña (negative) in blue.
A plot is generated by default unless `data` or `data0` is set to `true`, case in which the index data
is returned and no figure is generated.

### Arguments
- `data::Bool=false`: If `true`, return the computed ENSO data as a [date index] pair in a GMTdataset.
- `data0::Bool=false`: If `true`, similar to above, but return a 3 column matrix with second column
   all equal to zero. This is useful for plotting purposes when using the `wiggle` function.
- `kwargs...`: Additional keyword arguments passed to underlying plotting function.

Note, the plot is created with a figure size of (14,4), with x-axis labeled "Year" and title
"Oceanic Niño Index", but this can be overwritten via the `xlabel` and `title` options. The option
`data0` returns a dataset with a zero middle column useful for plotting with `wiggle`. The default
plotting command is:
```julia
wiggle(D, track=:faint, ampscale=1.25, figsize=(14,4), R=:tightx, fill=["red+p", "blue+n"], pen=0,
	       xlabel="Year", title="Oceanic Niño Index", show=true; kwargs...)
```
where `D` is the dataset returned when `data0=true`. You can use this to customize a new plot further.

And, it seems that the NOOA site sometimes is quite slow to respond, so be patient!

### Returns
ENSO data indices in a GMTdataset or `nothing` depending on the `data` and `data0` flags.

### Examples
```julia
enso()			# Plot ENSO index
```
"""
enso(; data::Bool=false, data0::Bool=false, kwargs...) = _enso(data, data0, KW(kwargs))
function _enso(data::Bool, data0::Bool, d::Dict{Symbol,Any})

	# Incredibly, Downloads.download("https://www.cpc.ncep.noaa.gov/data/indices/oni.ascii.txt")
	# hangs most of times or is very slow, but gmtread that also uses curl is fast and works fine!
	# BUT reading that URL directly with gmtread truncates the file (last rows are lost), so we must
	# first download it to a local file and read that one instead.
	# The file, however, has this struct: SEAS  YR  TOTAL  ANOM, where SEAS is a 3-letter code for
	# overlapping 3-month seasons (DJF, JFM, FMA, etc). Being a text we must resort to use -fa but
	# that looses the first column (SEAS), so we read only YR and ANOM (cols 1 and 3 in -fa mode).
	# We then reconstruct the decimal year from the row number.
	opt_i = data ? "1,3" : "0,1,3"
	url = "https://www.cpc.ncep.noaa.gov/data/indices/oni.ascii.txt"
	fname = joinpath(TMPDIR_USR.dir, "GMTjl_oni_" * TMPDIR_USR.username * TMPDIR_USR.pid_suffix * ".txt")
	try
		run(`curl -s --show-error --fail $url -o $fname`)		# curl is fast for this site, Downloads is not
	catch
		Downloads.download(url, fname)							# But keep it as a fallback
	end
	D = gmtread(fname, h=1, f=:a, i=opt_i)
	rm(fname, force=true)
	if (data)
		for k = 1:size(D, 1)  D[k, 1] += (rem(k,12) - 0.5) / 12  end
	else
		for k = 1:size(D, 1)  D[k, 1] = D[k, 2] + (rem(k,12) - 0.5) / 12; 	D[k, 2] = 0.0  end
	end
	
	for k = 12:12:size(D, 1)  D[k, 1] = D[k-1, 1] + 1.0/12  end		# Because rem(k,12) = 0 for decembers and the -0.5 we receeded 1 year 
	D.ds_bbox = D.bbox = data ? [extrema(view(D,:,1))..., D.ds_bbox[end-1:end]...] :	# Must update the bbox's
	                            [extrema(view(D,:,1))..., 0.0, 0.0, D.ds_bbox[end-1:end]...]

	setdecyear_time!(D)		# First column is decimal year, make a Time column
	D.colnames[data ? 2 : 3] = "ONI"		# Will be wrong for plotting but in that case we don't care

	(data || data0) && return D

	wiggle(D, track=:faint, ampscale=1.25, figsize=(14,4), R=:tightx, fill=["red+p", "blue+n"], pen=0,
	       xlabel="Year", title="Oceanic Niño Index", show=true; d...)
end

# ---------------------------------------------------------------------------------------------------
"""
	nao(; data::Bool=false, data0::Bool=false, kwargs...)

Retrieve NAO (North Atlantic Oscillation) index data.

Data is fetched from NOAA (https://www.cpc.ncep.noaa.gov/products/precip/CWlink/pna/norm.nao.monthly.b5001.current.ascii),
the standardized monthly index since 1950. If plotted, the positive phase is shown in red and the negative in blue.
A plot is generated by default unless `data` or `data0` is set to `true`, case in which the index data
is returned and no figure is generated.

### Arguments
- `data::Bool=false`: If `true`, return the NAO data as a [date index] pair in a GMTdataset.
- `data0::Bool=false`: If `true`, similar to above, but return a 3 column matrix with second column
   all equal to zero. This is useful for plotting purposes when using the `wiggle` function.
- `kwargs...`: Additional keyword arguments passed to underlying plotting function.

The default plotting command is:
```julia
wiggle(D, track=:faint, ampscale=maximum(abs, D[:,3])/2, figsize=(14,4), R=:tightx, fill=["red+p", "blue+n"], pen=0,
       xlabel="Year", title="North Atlantic Oscillation Index", show=true; kwargs...)
```
where `D` is the dataset returned when `data0=true` (the `ampscale` makes the largest swing 2 cm).

### Returns
NAO data indices in a GMTdataset or `nothing` depending on the `data` and `data0` flags.

### Examples
```julia
nao()			# Plot the NAO index
```
"""
function nao(; data::Bool=false, data0::Bool=false, kwargs...)
	# The file has one row per month: YEAR MONTH INDEX
	fname = noaa_climate_download("https://www.cpc.ncep.noaa.gov/products/precip/CWlink/pna/norm.nao.monthly.b5001.current.ascii", "nao")
	M = try
		gmtread(fname, data=true).data
	finally
		rm(fname, force=true)
	end
	D = climate_index_ds(M[:,1] .+ (M[:,2] .- 0.5) ./ 12, Float64.(M[:,3]), "NAO", data)
	(data || data0) && return D
	wiggle(D, track=:faint, ampscale=climate_ampscale(D), figsize=(14,4), R=:tightx, fill=["red+p", "blue+n"], pen=0,
	       xlabel="Year", title="North Atlantic Oscillation Index", show=true; kwargs...)
end

# ---------------------------------------------------------------------------------------------------
"""
	soi(; data::Bool=false, data0::Bool=false, kwargs...)

Retrieve SOI (Southern Oscillation Index) data.

Data is NOAA CPC's monthly index, fetched from NOAA PSL (https://psl.noaa.gov/data/correlation/soi.data).
If plotted, the positive SOI (La Niña) is shown in blue and the negative (El Niño) in red, the same
colours `enso` gives those phases.
A plot is generated by default unless `data` or `data0` is set to `true`, case in which the index data
is returned and no figure is generated.

### Arguments
- `data::Bool=false`: If `true`, return the SOI data as a [date index] pair in a GMTdataset.
- `data0::Bool=false`: If `true`, similar to above, but return a 3 column matrix with second column
   all equal to zero. This is useful for plotting purposes when using the `wiggle` function.
- `kwargs...`: Additional keyword arguments passed to underlying plotting function.

The default plotting command is:
```julia
wiggle(D, track=:faint, ampscale=maximum(abs, D[:,3])/2, figsize=(14,4), R=:tightx, fill=["blue+p", "red+n"], pen=0,
       xlabel="Year", title="Southern Oscillation Index", show=true; kwargs...)
```
where `D` is the dataset returned when `data0=true` (the `ampscale` makes the largest swing 2 cm).

### Returns
SOI data indices in a GMTdataset or `nothing` depending on the `data` and `data0` flags.

### Examples
```julia
soi()			# Plot the SOI
```
"""
soi(; data::Bool=false, data0::Bool=false, kwargs...) = _soi(data, data0, KW(kwargs))
function _soi(data::Bool, data0::Bool, d::Dict{Symbol,Any})
	# The file is a "FIRST LAST" years line, then one row per year (YEAR and its 12 monthly values,
	# -99.99 meaning none), then a few trailer lines. Only rows that are exactly a year are taken.
	fname = noaa_climate_download("https://psl.noaa.gov/data/correlation/soi.data", "soi")
	t, v = Float64[], Float64[]
	try
		for l in eachline(fname)
			f = split(l)
			length(f) != 13 && continue
			yr = tryparse(Int, f[1])
			yr === nothing && continue
			for m = 1:12
				x = tryparse(Float64, f[m+1])
				(x === nothing || x <= -99) && continue
				push!(t, yr + (m - 0.5) / 12);	push!(v, x)
			end
		end
	finally
		rm(fname, force=true)
	end
	isempty(v) && error("The SOI file from NOAA PSL had no monthly values.")
	D = climate_index_ds(t, v, "SOI", data)
	(data || data0) && return D
	wiggle(D, track=:faint, ampscale=climate_ampscale(D), figsize=(14,4), R=:tightx, fill=["blue+p", "red+n"], pen=0,
	       xlabel="Year", title="Southern Oscillation Index", show=true; d...)
end

# ---------------------------------------------------------------------------------------------------
# Download a NOAA climate text file into the user's temp dir. Like in `enso`, curl first (NOAA sites are
# often very slow with Downloads), Downloads as the fallback. Returns the local file name.
function noaa_climate_download(url::String, tag::String)::String
	fname = joinpath(TMPDIR_USR.dir, "GMTjl_" * tag * "_" * TMPDIR_USR.username * TMPDIR_USR.pid_suffix * ".txt")
	try
		run(`curl -s --show-error --fail $url -o $fname`)
	catch
		Downloads.download(url, fname)
	end
	return fname
end

# A monthly index (T in decimal years, V the index) as `enso` returns its own: [Time index] when DATA,
# else [Time 0 index] for `wiggle`. The first column is made a Time column.
function climate_index_ds(T::Vector{Float64}, V::Vector{Float64}, name::String, data::Bool)::GMTdataset
	D = data ? mat2ds([T V], colnames=["Time", name]) : mat2ds([T zeros(length(T)) V], colnames=["Time", "zero", name])
	setdecyear_time!(D)
	return D
end

# The wiggle's amplitude scale (index units per cm) that makes the largest swing of D's index 2 cm, half
# the 4 cm tall figure, so no peak is cut by the frame. `enso`'s fixed 1.25 is this for the ONI (~2.6 peak).
climate_ampscale(D::GMTdataset)::Float64 = round(maximum(abs, view(D.data, :, size(D, 2))) / 2, digits=2)
