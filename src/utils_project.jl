include("ellipsoids.jl")

"""
    xEast, yNorth, zUp = geodetic2enu(lon, lat, h, lon0, lat0, h0)

Convert from geodetic coordinates to local East, North, Up (ENU) coordinates.

- `lon`: a scalar, or vector of longitudes to be transformed
- `lat`: a scalar, or vector of latitudes to be transformed
- `h`: a scalar, or vector of altitudes of the point(s) to be transformed
- `lon0, lat0, h0`: Origin of the geodetic coordinates system (all 3 scalars)

Returns three Float64 scalars or three vectors with the cartesian ENU components
"""
function geodetic2enu(lon, lat, h, lon0, lat0, h0)
	e1,c1,f1 = geodetic2ecef(lon, lat, h)
	e2,c2,f2 = geodetic2ecef(lon0, lat0, h0)
	ecef2enuv(e1 .- e2, c1 .- c2, f1 .- f2, lon0, lat0)
end

function ecef2enuv(u, v, w, lon0, lat0)
	# Adapted from Octave, that adapted from anonymous contributor that probably adapted from Matlab
	sin_lon0, cos_lon0 = sincosd(lon0)
	sin_lat0, cos_lat0 = sincosd(lat0)
	t     =  cos_lon0 * u + sin_lon0 * v;
	east  = -sin_lon0 * u + cos_lon0 * v;
	up    =  cos_lat0 * t + sin_lat0 * w;
	north = -sin_lat0 * t + cos_lat0 * w;
	return east, north, up
end

# -----------------------------------------------------------------------------------------------
function geodetic2ecef(lon, lat, h; ellps::Ellipsoid=WGS84_ellps)
    sinϕ, cosϕ = sind.(lat), cosd.(lat)
    sinλ, cosλ = sind.(lon), cosd.(lon)

    N = ellps.a ./ sqrt.(1 .- ellps.e2 .* sinϕ.^2)  # Radius of curvature (meters)

    x = (N .+ h) .* cosϕ .* cosλ
    y = (N .+ h) .* cosϕ .* sinλ
    z = (N .* (1 .- ellps.e2) .+ h) .* sinϕ
    return x, y, z
end

# -----------------------------------------------------------------------------------------------
"""
    GI[,coast] = worldrectangular(fname::String|GI::GItype; proj::String="+proj=vandg", pm=0, latlim=:auto, coast=false)

Try to create a rectangular map out miscellaneous and not cylindrical projections.

- `GI`: A GMTgrid or GMTimage data type. `GI` can also be a string with a file name of a grid or image.
- `proj`: A PROJ4 string describing the projection.
- `pm`: The projection prime meridian (Default is 0).
- `latlim or latlims`: Latitude(s) at which the rectangular map is trimmed. The default (:auto) means
   that we will try to trim such that we get a fully filled grid/image. Use `latlim=(lat_s,lat_n)` or
   `latlim=lat` to make it equivalent to `latlim=(-lat,lat)`.
- `coast`: Return also the coastlines projected with `proj`. Pass `coast=res`, where `res` is one of
   GMT coastline resolutions (*e.g.* :crude, :low, :intermediate). `coast=true` is <==> `coast=:crude`
   Pass `coast=D`, where `D` is vector of GMTdataset containing coastline polygons with a provenience
   other than the GSHHG GMT database.

### Returns
A grid or an image and optionally the coastlines. Not many projections support the procedure
implemented in this function.
The working or not is controlled by PROJ's `+over` option https://proj.org/usage/projections.html#longitude-wrapping

### Example:
   G = worldrectangular("@earth_relief_10m_g")
   imshow(G)
"""
worldrectangular(fname::String; proj::StrSymb="+proj=vandg +over", pm=0, latlim=:auto, latlims=nothing, pad=0, coast=false) =
	worldrectangular(gmtread(fname); proj=proj, pm=pm, latlim=latlim, latlims=latlims, pad=pad, coast=coast)
function worldrectangular(GI::GItype; proj::StrSymb="+proj=vandg +over", pm=0, latlim=:auto, latlims=nothing, pad=0, coast=false)
	# Here test if G is global
	_proj = isa(proj, Symbol) ? string(proj) : proj
	(latlim === nothing && latlims !== nothing) && (latlim = latlims)	# To accept both latlim & latlims
	autolat = false
	is_lee_os = contains(_proj, "lee_os")
	if (!is_lee_os)
		isa(latlim, StrSymb) && (autolat = true; latlim = nothing)
		_latlim = (latlim === nothing) ? (-90,90) : (isa(latlim, Real) ? (-latlim, latlim) : extrema(latlim))
	else
		_latlim = latlims
	end
	(_latlim[1] == _latlim[2]) && error("Your two triming latitudes ('latlim') are equal.")
	(_latlim[1] < -90 || _latlim[2] > 90) && error("Don't kid, latlim does not have real latitude limits.")
	!startswith(_proj, "+proj=") && (_proj = "+proj=" * _proj)
	!is_lee_os && !contains(_proj, " +over") && (_proj *= " +over")		# lee_os is an exception in this function
	(pm > 180) && (pm -= 360);		(pm < -180) && (pm += 360)
	res = (isa(coast, Symbol) || isa(coast, String)) ? string(coast) : (coast == 1 ? (is_lee_os ? "low" : "crude") : "none")
	coastlines = (res == "none" && isa(coast, GDtype)) ? coast : GMTdataset{Float64,2}[]	# See if we have an costlines argin.
	(isempty(coastlines) && !isa(coast, Bool) && res[1] != 'c' && res[1] != 'l' && res[1] != 'i'  && res[1] != 'h') && error("Bad input for the 'coast' option.")

	if (!is_lee_os)
		# The pad is an attempt to minimize the empties that may occur in the corners for some projs
		pad = (contains(proj, "wintri") && pad == 0) ? 120 : pad	# Winkel Tripel needs more
		(pad == 0) && (pad = 90)		# The default value
		if (pm >= 0)
			Gr = grdcut(GI, R=(-180,-180+pad+pm, -90,90))		# Cut on West to be added at East
			Gr.range[1], Gr.range[2] = 180, 180+pad+pm			# pretend it is beyound 180
			if (pm < pad)
				Gl = grdcut(GI, R=(180-(pad-pm), 180, -90,90))					# Cut from East
				Gl.range[1], Gl.range[2] = Gl.range[1]-360., Gl.range[2]-360.	# To be added on the West
			else
				Gl = grdcut(GI, R=(-180+pm-pad, 180, -90,90))	# Trim original at the West
			end
		else
			Gl = grdcut(GI, R=(180-(pad-pm), 180, -90,90))		# Cut on East to be added at West
			Gl.range[1], Gl.range[2] = -180-(pad-pm), -180		# pretend it is beyound -180
			if (pm > -pad)
				Gr = grdcut(GI, R=(-180, -180+(pad+pm), -90,90))				# Cut from West
				Gr.range[1], Gr.range[2] = Gr.range[1]+360., Gr.range[2]+360.	# To be added on the East
			else
				Gr = grdcut(GI, R=(-180, 180+pad+pm, -90,90))	# Trim original at the East
			end
		end
		if (pm >= 0 && pm < pad) || (pm < 0 && pm > -pad)  G = grdpaste(Gl,GI); G = grdpaste(G,Gr)
		else                                               G = grdpaste(Gl,Gr)
		end
		west, east = -180.0, 180.0
	else
		G = GI
		#west, east = 90.0, 300.0
		west, east = G.range[1]+20, G.range[2]-30		# Use the range of the input grid, that should ...
	end

	(pm != 0) && (_proj *= " +pm=$pm")

	lims_geog = G.range
	G = gdalwarp(G, ["-t_srs", _proj])

	xy = lonlat2xy([west+pm 0; east+pm 0], t_srs=_proj)
	pix_x = axes2pix(xy, size(G), [G.x[1], G.x[end]], [G.y[1], G.y[end]], G.registration, G.layout)[1]
	if (autolat)
		t = G[pix_x[1], :]		# The column corresponding to lon = -180
		kt = length(t) + 1;		while(isnan(t[kt -= 1]) && kt > 1) end
		kb = 0;					while(isnan(t[kb += 1]) && kb < length(t)) end
		yb, yt = G.y[kb], G.y[kt]
	else
		xy = lonlat2xy([-180.0+pm _latlim[1]; 180+pm _latlim[2]], t_srs=_proj)
		_pix_x, _pix_y = axes2pix(xy, size(G), [G.x[1], G.x[end]], [G.y[1], G.y[end]], G.registration, G.layout)
		yc = pix2axes([_pix_x _pix_y], G.x, G.y)[2]
		yb, yt = yc[1], yc[2]
	end

	G = grdcut(G, R=(G.x[pix_x[1]], G.x[pix_x[2]], yb, yt))
	POSTMAN[]["Grange"] = @sprintf("%.10g %.10g %.10g %.10g", G.range[1], G.range[2], G.range[3], G.range[4])	# To be used by plotgrid!
	G.remark = "pad=$pad"		# Use this as a pocket to use in worldrectgrid()
	if (is_lee_os)
		cl = (isempty(coastlines)) ? pscoast(dump=:true, res=res, region=lims_geog) : coastlines
		cl = lonlat2xy(cl, t_srs=_proj)
	else
		_res = (res == "none") ? "crude" : res		# To shut up a pscoast warning
		cl = worldrectcoast(proj=_proj, res=_res, coastlines=coastlines, limits=lims_geog)
	end
	return (res != "none" || !isempty(coastlines)) ? (G, cl) : G
end

# -----------------------------------------------------------------------------------------------
"""
    GI[,coast] = leepacific(fname::String|GI::GItype; latlims=nothing, lonlims=nothing, coast=true)

Project a geographical grid/image in the Lee Oblated Stereographic projection centered on the Pacific Ocean.

- `GI/fname`: A GMTgrid or GMTimage data type. `GI` can also be a string with a file name of a grid or image.
   NOTE: This grid/image should (ideally) have longitudes covering the range 76 to 319 degrees (here lon in [0 360] is better)
- `latlims`: Latitudes used in `region` when reading the grid/image. The default is (-87, 75).
- `lonlims`: Longitudes used in `region` when reading the grid/image. You cannot deviate mutch from (90,300).
   Actually, while a bug in GDAL is not fixed, you should not change the default values.
- `coast`: Return also the coastlines projected with `proj`. Pass `coast=res`, where `res` is one of
   GMT coastline resolutions (*e.g.* :crude, :low, :intermediate). `coast=true` is <==> `coast=:crude`
   Pass `coast=D`, where `D` is vector of GMTdataset containing coastline polygons with a provenience
   other than the GSHHG GMT database. If `coast=false` the funtion returns only the projected grid/image.

Note: This function uses ``worldrectangular`` with the `+proj=lee_os` projection. If one wants to add
other elements to the map (points, lines, etc) one must projectem first with the `+proj=lee_os` projection
(use ``lonlat2xy`` or ``mapproject`` to that purpose).

### Returns
A grid or an image and optionally the coastlines.

### Example:
   G,cl = leepacific("@earth_relief_10m_g");
   grdimage(G, shade=true, plot=(data=cl,), cmap=:geo, B=:none)
   plotgrid!(G, show=true)
"""
function leepacific(fname::String; region=(90.0, 300.0, -90.0, 75.0), latlims=nothing, lonlims=nothing, coast=true)
	reg = Float64[region...]
	lonlims !== nothing && (reg[1] = lonlims[1]; reg[2] = lonlims[2])	# Use the lonlims if given
	latlims !== nothing && (reg[3] = latlims[1]; reg[4] = latlims[2])	# Use the lonlims if given
	while(reg[1] < 0)  reg[1] += 180.0; reg[2] += 180.0  end
	G = gmtread(fname, R=[reg[1]-14.0, reg[2]+19.0, reg[3], reg[4]])
	worldrectangular(G, proj="+proj=lee_os", latlims=(latlims===nothing) ? (-87,75) : latlims, coast=coast)
end
function leepacific(GI::GItype; latlims=nothing, coast=true)
	worldrectangular(GI, proj="+proj=lee_os", latlims=(latlims===nothing) ? (-87,75) : latlims, coast=coast)
end

# -----------------------------------------------------------------------------------------------
"""
    cl = coastlinesproj(proj="?", res="crude", coastlines=nothing, limits=Float64[])

Extract the coastlines from GMT's GSHHG database and project them using PROJ (NOT the GMT projection machinery).
This allows the use of many of the PROJ projections that are not available from pure GMT.

- `proj`: A proj4 string describing the projection (Mandatory).
- `res`: The GSHHG coastline resolution. Available options are: `crude`, `low`, `intermediate`, `high` and `full`
- `coastlines`: In alternative to the `res` option, one may pass a GMTdataset with coastlines
   previously loaded (with `gmtread`) from another source.
- `limits`: If not empty it must be a 2 elements array with lon_min, lon_max that is used to ask for
   coastlines that expand more than 360 degrees (`worldrectangular` uses this).

### Returns
A Vector of GMTdataset containing the projected world GSHHG coastlines at resolution `res`.

### Example
    cl = coastlinesproj(proj="+proj=ob_tran +o_proj=moll +o_lon_p=40 +o_lat_p=50 +lon_0=60");
"""
function coastlinesproj(; proj::StrSymb="", res="crude", coastlines::Vector{<:GMTdataset}=GMTdataset{Float64,2}[], limits=Float64[])
	# Project the GSHHG coastlines with PROJ. 'proj' must be a valid proj4 string.
	_proj = isa(proj, Symbol) ? string(proj) : proj
	(_proj != "" && !startswith(_proj, "+proj=")) && (_proj = "+proj=" * _proj)
	round = (!isempty(limits) && (limits[2] - limits[1]) > 360) ? false : true
	worldrectcoast(proj=_proj, res=res, coastlines=coastlines, limits=limits, round=round)
end

# -----------------------------------------------------------------------------------------------
"""
    cl = worldrectcoast(proj="?", res="crude", coastlines=nothing, limits=Float64[])

Return a project coastline, at `res` resolution, suitable to overlain in a grid created with the
`worldrectangular` function. Note that this function, contrary to `coastlinesproj`, return coastline
data that spans > 360 degrees.

- `proj`: A proj4 string describing the projection (Mandatory).
- `res`: The GSHHG coastline resolution. Available options are: `crude`, `low`, `intermediate`, `high` and `full`
- `coastlines`: In alternative to the `res` option, one may pass a GMTdataset with coastlines
   previously loaded (with `gmtread`) from another source.
- `limits`: If not empty it must be a 2 elements array with lon_min, lon_max that is used to ask for
   coastlines that expand more than 360 degrees (`worldrectangular` uses this).

### Returns
A Vector of GMTdataset containing the projected world GSHHG coastlines at resolution `res`.
"""
function worldrectcoast(; proj::StrSymb="", res="crude", coastlines::Vector{<:GMTdataset}=GMTdataset{Float64,2}[], limits=Float64[], round=false)
	# Project also the coastlines to go along with the grid created by worldrectangular
	_proj  = isa(proj, Symbol) ? string(proj) : proj	# Make it a string
	cl     = (isempty(coastlines)) ? coast(dump=:true, res=res, region=length(limits)==4 ? limits : :global) : coastlines
	(_proj == "" && isempty(limits)) && return cl		# No proj required nor extending the coastlines
	(round || isempty(limits)) && return lonlat2xy(cl, t_srs=_proj)		# No extensiom so we are donne.

	pm = (contains(_proj, "+pm=")) ? parse(Float64, string(split(split(_proj, "+pm=")[2])[1])) : 0.0
	pad = !isempty(limits) ? ((limits[2] - limits[1]) - 360.0) / 2 : 0.9

	if (pm >= 0)
		cl_right = clipbyrect(cl, (-180,-180+pad+pm, -90,90)) .+ 360
		cl_left = (pm < pad) ? clipbyrect(cl, (180-(pad-pm), 180, -90,90)) .- 360 : clipbyrect(cl, (-180+pm-pad, 180, -90,90))
	else
		cl_left = clipbyrect(cl, (180-(pad-pm), 180, -90,90)) .- 360
		cl_right = (pm > -pad) ? clipbyrect(cl, (-180, -180+(pad+pm), -90,90)) .+ 360 : clipbyrect(cl, (-180, 180+pad+pm, -90,90))
	end

	D = (pm >= 0 && pm < pad) || (pm < 0 && pm > -pad) ? cat(cat(cl_left, cl), cl_right) : cat(cl_left, cl_right)
	_proj == "" && set_dsBB!(D, false)

	return (_proj == "") ? D : lonlat2xy(D, t_srs=_proj)
end

# -----------------------------------------------------------------------------------------------
"""
	grat = graticules(D, width=(30,20), grid=nothing, annot_x=nothing)
or

    grat = graticules(; proj="projection", width=(30,20), pm=0, grid=nothing, annot_x=nothing)

Create a projected graticule GMTdataset with meridians and parallels at `width` intervals.

- `D`: A GMTdataset (or vector of them) holding the projection info. Instead of GMTdataset type, this
  argument may also be a referenced grid or image type.
- `proj`: Alternatively pass a proj4 string or Symbol describing the projection
- `pm`: The projection prime meridian (Default is 0 or whatever is in D.proj4).
- `width`: A scalar or two elements array/tuple with increments in longitude and latitude. If scalar, width_x = width_y.
- `grid`: Instead of using the `width` argument, that generates an automatic set of graticules, one may pass
  a two elements Vector{Vector{Real}} with the meridians (grid[1]) and parallels (grid[2]) to create.
- `annot_x`: By default, all meridians are annotated when `grat` is used in the `plotgrid!` function, but
  depending on the projection and the `latlim` argument used in `worldrectangular` we may have the longitude
  labels overlap close to the prime meridian. To minimize that pass a vector of longitudes to be annotated.
  *e.g.* ` annot_x=[-180,-150,0,150,180]` will annotate only those longitudes.

### Returns
A Vector of GMTdataset containing the projected meridians and parallels. `grat[i]` attributes store
information about that element lon,lat. 

### Example
    grat = graticules(proj="+proj=ob_tran +o_proj=moll +o_lon_p=40 +o_lat_p=50 +lon_0=60");
"""
function graticules(D::GDtype; width=(30,20), grid=Vector{Vector{Real}}[], annot_x::Union{Vector{Int},Vector{Float64}}=Int[])
	prj = getproj(D, proj4=true)
	graticules(proj=prj, width=width, grid=grid, annot_x=annot_x)
end
function graticules(G_I::GItype; width=(30,20), grid=Vector{Vector{Real}}[], annot_x::Union{Vector{Int},Vector{Float64}}=Int[])
	prj = getproj(G_I, proj4=true)
	graticules(proj=prj, width=width, grid=grid, annot_x=annot_x)
end
function graticules(; proj::StrSymb="", width=(30,20), grid=Vector{Vector{Real}}[], pm=0, annot_x::Union{Vector{Int},Vector{Float64}}=Int[])
	worldrectgrid(proj=proj, width=width, grid=grid, pm=pm, worldrect=false, annot_x=annot_x)
end

# -----------------------------------------------------------------------------------------------
"""
    grat = worldrectgrid(GI; width=(30,20), grid=nothing, annot_x=nothing)
or

    grat = worldrectgrid(; proj="projection", width=(30,20), grid=nothing, annot_x=nothing)

Create a grid of lines (graticules) in projected coordinates. The projection system is extracted from
the `GI` metadata.

- `GI`: A GMTgrid or GMTimage data type created with the `worldrectangular` function.
- `proj`: Pass a proj4 string or Symbol describing the projection. Alternatively pass a referenced
  GMTdataset from which the projection will be extracted.
- `width`: A scalar or two elements array/tuple with increments in longitude and latitude. If scalar, width_x = width_y.
- `grid`: Instead of using the `width` argument, that generates an automatic set of graticules, one may pass
  a two elements Vector{Vector{Real}} with the meridians (grid[1]) and parallels (grid[2]) to create.
- `annot_x`: By default, all meridians are annotated when `grat` is used in the `plotgrid!` function, but
  depending on the projection and the `latlim` argument used in `worldrectangular` we may have the longitude
  labels overlap close to the prime meridian. To minimize that pass a vector of longitudes to be annotated.
  *e.g.* ` annot_x=[-180,-150,0,150,180]` will annotate only those longitudes.

### Returns
A Vector of GMTdataset containing the projected meridians and parallels. `grat[i]` attributes store
information about that element lon,lat. 
"""
function worldrectgrid(G_I::GItype; width=(30,20), grid=Vector{Vector{Real}}[], annot_x::Union{Vector{Int},Vector{Float64}}=Int[], worldrect=true)
	prj = getproj(G_I, proj4=true)::String
	pad = contains(G_I.remark, "pad=") ? parse(Int,G_I.remark[5:end]) : 60
	worldrectgrid(proj=prj, width=width, pad=pad, grid=grid, annot_x=annot_x, worldrect=worldrect)
end
function worldrectgrid(D::GDtype; width=(30,20), grid=Vector{Vector{Real}}[], annot_x::Union{Vector{Int},Vector{Float64}}=Int[], worldrect=true)
	# Normally called only by graticules, not directly
	prj = getproj(D, proj4=true)
	worldrectgrid(proj=prj, width=width, grid=grid, annot_x=annot_x, worldrect=worldrect)
end
function worldrectgrid(; proj::StrSymb="", width=(30,20), grid=Vector{Vector{Real}}[],
                         annot_x::Union{Vector{Int},Vector{Float64}}=Int[], pm=0.0, worldrect=true, pad=60)
	# Create a grid of lines in 'proj' coordinates. Input are meridians and parallels at steps
	# determined by 'width' and centered at 'pm'. 'pm' can be transmitted via argument or contained in 'proj'
	# 'worldrect=false' means we don't extend beyound  the [-180 180]+pm as we do for worldrectangular.

	_proj::String = isa(proj, Symbol) ? string(proj) : proj
	_proj == "" && error("Input has no projection info")
	is_lee_os = contains(_proj, "lee_os")
	is_lee_os && (worldrect = false)
	!startswith(_proj, "+proj=") && (_proj = "+proj=" * _proj)
	(contains(_proj, "+pm=")) && (pm = parse(Float64, string(split(split(proj, "+pm=")[2])[1])))
	(pm != 0 && !contains(_proj, "+pm=")) && (_proj *= " +pm=$pm")
	(worldrect && !contains(_proj, "+over")) && (_proj *= " +over")
	inc_x, inc_y = (length(width) == 2) ? (width[1], width[2]) : (width, width)
	pad = worldrect ? pad : 0

	if (isempty(grid))
		t = pm:-inc_x:-180.0-pad+pm
		meridians = [t[end]:inc_x:t[2]; pm:inc_x:180+pad+pm]	# Center on pm
		t = collect(0.0:-inc_y:-90)
		parallels = [t[end]:inc_y:t[2]; 0.0:inc_y:90]			# To center it on 0
	else
		meridians, parallels = Float64.(grid[1]), Float64.(grid[2])
	end

	meridian  = [-90:0.25:-80; -79.0:1:79; 80:0.25:90]			# Attempt to have less points, but ...
	parallel  = -180.0-pad+pm:2.5:180+pad+pm

	Dgrid = Vector{GMTdataset{Float64, 2}}(undef, length(meridians)+length(parallels))
	n = 0
	if (_proj != "")
		for m = meridians
			_m = m;	(_m < -180) && (_m += 360.);	(_m > 180) && (_m -= 360.)	
			an = isempty(annot_x) ? true : _m in annot_x
			label = [@sprintf("-L%.f\\260", abs(_m)) * (_m < 0 ? "W" : (_m > 0 ? "E" : ""))]	# For inner (quoted lines) annotations.
			Dgrid[n+=1] = mat2ds(lonlat2xy([fill(m,length(meridian)) meridian], t_srs=_proj), attrib=Dict("merid_b" => "$m,-90", "merid_e" => "$m,90", "annot" => an ? "y" : "n", "n_meridians" => "$(length(meridians))", "n_parallels" => "$(length(parallels))"), hdr=label)
		end
		for p = parallels
			label = [@sprintf("-L%.f\\260", abs(p)) * (p < 0 ? "S" : (p > 0 ? "N" : ""))]
			Dgrid[n+=1] = mat2ds(lonlat2xy([parallel fill(p, length(parallel))], t_srs=_proj), attrib=Dict("para_b" => "$p,$(parallel[1])", "para_e" => "$p,$(parallel[end])", "annot" => "n", "n_meridians" => "$(length(meridians))", "n_parallels" => "$(length(parallels))"), hdr=label)
			is_lee_os && 0 <= p <= 20 && (Dgrid[n].data[60:end-50,1] .= NaN)		# lee_os proj has problems at low lats. Line reenters domain.
		end
		!is_lee_os && !worldrect && check_gaps_wrld(Dgrid, length(meridians)+1, length(Dgrid))		# Try this only with non-worldrect
	else					# Cartesian graticules
		for m = meridians
			label = [@sprintf("-L%.8g", m)]
			Dgrid[n+=1] = mat2ds([fill(m,length(meridian)) meridian], attrib=Dict("merid_b" => "$m,-90", "merid_e" => "$m,90", "n_meridians" => "$(length(meridians))", "n_parallels" => "$(length(parallels))"), hdr=label)
		end
		for p = parallels
			label = [@sprintf("-L%.8g", p)]
			Dgrid[n+=1] = mat2ds([parallel fill(p, length(parallel))], attrib=Dict("para_b" => "$p,$(parallel[1])", "para_e" => "$p,$(parallel[end])", "n_meridians" => "$(length(meridians))", "n_parallels" => "$(length(parallels))"), hdr=label)
		end
	end
	Dgrid[1].proj4 = _proj
	set_dsBB!(Dgrid, false)
	return Dgrid
end


function check_gaps_wrld(D, n1, n2, testone=true)
	# Some projections have projected graticules that are broken and lines go left-right like crazy.
	# This function tries to detect the breaking points based on cheap stats. When detected, insert NaN rows
	if (testone)					# Test if we have broken parallels
		d = diff(D[round(Int, (n1+n2)/2)], dims=1)
		dists = hypot.(view(d,:,1), view(d, :, 2))
		(median(dists) > 3 * maximum(dists)) && return nothing	# (3?) This projection has no broken parallels.
	end
	for n = n1:n2
		d = diff(D[n], dims=1);		dists = hypot.(view(d,:,1), view(d, :, 2))
		ind = findall(dists .> 5*median(dists))				# 5 is an heuristic
		isempty(ind) && continue							# This parallel is not broken
		if (length(ind) == 1)		# A single break
			D[n].data = [D[n].data[1:ind[1],:]; NaN NaN; D[n].data[ind[1]+1:end,:]]
		else						# Assume there are only two breaks. If not ...
			D[n].data = [D[n].data[1:ind[1],:]; NaN NaN; D[n].data[ind[1]+1:ind[2],:]; NaN NaN; D[n].data[ind[2]+1:end,:]]
		end
	end
	testone && check_gaps_wrld(D, 1, n1-1, false)		# If parallels were broken there's good chances that meridians are too.
	return nothing
end


# -----------------------------------------------------------------------------------------------
"""
    plotgrid!(GI, grid; annot=true, sides="WESN", kw...)

Plot grid lines on top of an image created with the `worldrectangular` function.

- `GI`: A GMTgrid or GMTimage data type.
- `grid`: A vector of GMTdatset with meridians and parallels to be plotted. This is normaly produced
   by the `graticules()` or `worldrectgrid()` functions.
- `annot`: Wether to plot coordinate annotations or not (`annot=false`).
- `sides`: Which sides of plot to annotate. `W` or `L` means annotate the left side and so on for any
   combination of "WESNLRBT". To not annotate a particular side just omit that character. *e.g.*
   `sides="WS"` will annotate only the left and bottom axes.
- `kw...`: Other keyword arguments passed to `plot()` like `show=true`, `fmt="png"`, `name="myfig"`, etc.

---
    plotgrid!(GI; inner=false, kw...)

Similar to the above but the graticules ``grid`` are created automatically based on the projection info in `GI`.

- `inner`: A boolean that if true will annotate the grid lines inside the plot area instead of on the sides.
   `annot` and `sides` arguments are ignored when `inner=true`.
---
"""
plotgrid!(GI::GItype, Dgrat::Vector{<:GMTdataset}; annot=true, sides::String="WESN", kw...) =
	invokelatest(_plotgrid!, GI, Dgrat, annot == 1, sides, KW(kw))
Base.@nospecializeinfer function _plotgrid!(@nospecialize(GI::GItype), @nospecialize(Dgrat::Vector{<:GMTdataset}), annot::Bool, sides::String, d::Dict{Symbol,Any})
	# Make an image of the grid G_I overlaid with the graticules in Dgrat
	show = ((val = find_in_dict(d, [:show])[1]) !== nothing && val != 0)
	fmt::String = ((val = find_in_dict(d, [:fmt])[1]) !== nothing) ? arg2str(val) : FMT[]	# find_in_dict() deletes from 'd'
	name::String = arg2str(find_in_dict(d, [:name :savefig :figname])[1])

	prj = getproj(GI, proj4=true)::String
	is_lee_os = contains(prj, "lee_os")
	bot = [GI.range[1] GI.range[3]; GI.range[2] GI.range[3]]
	top = [GI.range[1] GI.range[4]; GI.range[2] GI.range[4]]
	n_meridians::Int = parse(Int, Dgrat[1].attrib["n_meridians"])
	n_parallels::Int = parse(Int, Dgrat[1].attrib["n_parallels"])
	lon_S::Matrix{Float64}, lon_N::Matrix{Float64} = Matrix{Float64}(undef, n_meridians,3), Matrix{Float64}(undef, n_meridians,3)
	k1, k2 = 0, 0
	sides = uppercase(sides)
	annot_N = contains(sides,'N') || contains(sides,'T')
	annot_S = contains(sides,'S') || contains(sides,'B')
	annot_W = contains(sides,'W') || contains(sides,'L')
	annot_E = contains(sides,'E') || contains(sides,'R')
	(is_lee_os && annot_E) && (right = [GI.range[2] GI.range[3]; GI.range[2] GI.range[4]])

	if (annot_S)
		for k = 1:n_meridians
			t = gmtspatial((Dgrat[k], bot), intersections=:e)::GMTdataset{Float64,2}
			isempty(t) && continue
			lon_S[k1+=1,2], lon_S[k1,1] = round(xy2lonlat(t[1,1:2], s_srs=prj)[1], digits=0), t[1]
			lon_S[k1,3] = Dgrat[k].attrib["annot"] == "y"	# Do annot or tick only?
		end
	end

	if (annot_N)
		for k = 1:n_meridians
			t = gmtspatial((Dgrat[k], top), intersections=:e)::GMTdataset{Float64,2}
			isempty(t) && continue
			lon_N[k2+=1,2], lon_N[k2,1] = round(xy2lonlat(t[1,1:2], s_srs=prj)[1], digits=0), t[1]
			lon_N[k2,3] = Dgrat[k].attrib["annot"] == "y"
		end
	end

	(annot_S && k1 != size(lon_S,1)) && (lon_S = lon_S[1:k1, :])	# Remove rows not filled
	(annot_N && k2 != size(lon_N,1)) && (lon_N = lon_N[1:k2, :])
	for k = 1:size(lon_S,1)
		(annot_S && lon_S[k,2] >  180) && (lon_S[k,2] -= 360.)
		(annot_S && lon_S[k,2] < -180) && (lon_S[k,2] += 360.)
	end
	for k = 1:size(lon_N,1)
		(annot_N && lon_N[k,2] >  180) && (lon_N[k,2] -= 360.)
		(annot_N && lon_N[k,2] < -180) && (lon_N[k,2] += 360.)
	end

	left = [GI.range[1] GI.range[3]; GI.range[1] GI.range[4]]
	lat::Matrix{Float64} = Matrix{Float64}(undef, n_parallels,2)
	latE::Matrix{Float64} = Matrix{Float64}(undef, n_parallels,2)
	n = 0
	if (annot_W || annot_E)
		for k = n_meridians+1:length(Dgrat)
			t = gmtspatial((Dgrat[k], left), intersections=:e)::GMTdataset{Float64,2}
			isempty(t) && continue
			lat[n+=1,2], lat[n,1] = round(xy2lonlat(t[1,1:2], s_srs=prj)[2], digits=0), t[2]
		end
		(annot_W && n != size(lat,1)) && (lat = lat[1:n, :])	# Remove rows not filled because parallels did not cross E-W boundary

		if (is_lee_os && annot_E)			# Lee lat annotations are not parallel on W & E sides
			n = 0
			for k = n_meridians+1:length(Dgrat)
				t = gmtspatial((Dgrat[k], right), intersections=:e)::GMTdataset{Float64,2}
				isempty(t) && continue
				latE[n+=1,2], latE[n,1] = round(xy2lonlat(t[1,1:2], s_srs=prj)[2], digits=0), t[2]
			end
			(n != size(latE,1)) && (latE = latE[1:n, :])	# Remove rows not filled because parallels did not cross E boundary
		end
	end

	_common_plot_xyz("", Dgrat, "plotgrid", true, true, false, d)
	if (annot == 1)
		if (is_lee_os && annot_E)			# Lee OS East side needs different treatment from West side
			t0 = view(latE,:,2)				# To avoid a Core.Box caused in next line
			txt = [@sprintf("a %d", t0[k]) for k = 1:size(latE,1)]
			(!isempty(txt)) && basemap!(yaxis=(custom=(pos=latE[:,1], type=txt),), par=(FONT_ANNOT_PRIMARY="+7",), B="E")
			annot_E = false					# So that it won't be done again below
		end
		t1 = view(lat,:,2)					# To avoid a Core.Box caused in next line
		(annot_W || annot_E) && (txt = [@sprintf("a %d", t1[k]) for k = 1:size(lat,1)])
		ax = (annot_W && annot_E) ? "WE" : annot_W ? "W" : "E"	# Which axis to annot
		(annot_W && !isempty(txt)) && basemap!(yaxis=(custom=(pos=lat[:,1], type=txt),), par=(FONT_ANNOT_PRIMARY="+7",), B=ax)

		if (annot_N)
			t2 = view(lon_N,:,2)			# To avoid a Core.Box caused in next line
			txt = [@sprintf("a %d", t2[k]) for k = 1:size(lon_N,1)]
			for k = 1:numel(txt) if lon_N[k,3] == 0 (txt[k] = "f") end  end
			basemap!(xaxis=(custom=(pos=lon_N[:,1], type=txt),), par=(FONT_ANNOT_PRIMARY="+7",), B="N")
		end
		if (annot_S)
			t3 = view(lon_S,:,2)
			txt = [@sprintf("a %d", t3[k]) for k = 1:size(lon_S,1)]
			for k = 1:numel(txt) if lon_S[k,3] == 0 (txt[k] = "f") end  end
			basemap!(xaxis=(custom=(pos=lon_S[:,1], type=txt),), par=(FONT_ANNOT_PRIMARY="+7",), B="S")
		end
	end
	(show) ? showfig(; fmt=fmt, name=name) : nothing
end

# -----------------------------------------------------------------------------------------------
function plotgrid!(GI::GItype; inner=false, annot=true, sides::String="WESN", kw...)
	# Wrapper method to let call plotgrid!(GI [,inner=true], show=true)
	grid = worldrectgrid(GI)
	if (inner)  plotgrid!(grid; kw...)
	else        plotgrid!(GI, grid; annot=annot, sides=sides, kw...)
	end
end

# -----------------------------------------------------------------------------------------------
function plotgrid(Dgrat::Vector{<:GMTdataset}; first=true, kw...)
	temp::String = "GMTjl_annots_" * TMPDIR_USR.username * TMPDIR_USR.pid_suffix
	fname = joinpath(TMPDIR_USR.dir, temp * ".txt")
	((val = get(POSTMAN[], "Grange", nothing)) === nothing) && error("Cannot find 'Grange' in POSTMAN. Was 'worldrectgrid' used to create the graticules?")
	x0, x1, y0, y1 = parse.(Float64, split(val))
	fig_dims = gmt("mapproject -W" * CTRL.pocket_R[1] * CTRL.pocket_J[1]).data::Matrix{Float64}
	shift = 0.004 * fig_dims[3]
	x0 += shift;	x1 -= shift;	y0 += shift;	y1 -= shift
	fid = open(fname, "w")
	println(fid, ">\n", x0, " ", y0, "\n", x0, " ", y1)
	println(fid, ">\n", x0, " ", y1, "\n", x1, " ", y1)
	println(fid, ">\n", x1, " ", y1, "\n", x1, " ", y0)
	println(fid, ">\n", x1, " ", y0, "\n", x0, " ", y0)
	close(fid)
	R = common_plot_xyz("", Dgrat, "plotgrid", first, false; S="qx"*fname*"+r0.3c:+f7,Helvetica,gray10+Lh", kw...)
	rm(fname)
	return R
end
plotgrid!(Dgrat::Vector{<:GMTdataset}; kw...) = plotgrid(Dgrat; first=false, kw...)

# -----------------------------------------------------------------------------------------------
"""
    cubeplot(img1::Union{GMTimage, String}, img2::Union{GMTimage, String}="", img3::Union{GMTimage, String}="";
             back=false, show=false, notop=false, xlabel="", ylabel="", zlabel="", title="", kw...)

Plot images on the sides of a cube. Those images can be provided as file names, or GMTimage objects.

- `img1,2,3`: File names or GMTimages of the images to be plotted on the three sides of a cube. Of those three, only
  `img1` is mandatory, case in which it will be repeated on the three visible sides of the cube. If `img1` and
  `img2`, the second image is plotted on the two vertical sides. When the three images are provided, the first
  goes to top (or bottom if `back=true`) the second to the *xz* and third to *yz* planes. 
- `back`: Boolean that defaults to false, meaning that images are printed on the front sides of the cube. If `true`,
  the images are printed in the back sides. Use this option when wanting to plot on the walls of a 3D lines/scatter
  or grid views. The default is to print on the front facades.
- `notop`: If true, do not plot the top side (implies `back=false`)
- `show`: If `true`, finish and display the figure.

The `kw...` keyword/value options may be used to pass:

- `coast`: If true, plot a coastline basemap on the top or bottom side. Use ``coast=(options..)`` to pass options
  to the coast module. This option can only be used with cubes of geographical coordinates.
- `region, limits`: The limits extents that will be used to annotate the *x,y,z* axes. It uses the same syntax as all
  other modules that accept this option (*e.g.* ``coast``). It defaults to "0/9/0/9/-9/0"
- `figsize`: Select the horizontal size(s). Defaults to 15x15 cm.
- `zsize`: Sets the size of *z* axis in cm. The default is 15.
- `view`: The view point as `(azimuth, elevation)`. Default is `(135,30)`. Any azimuth is accepted and the two vertical
  walls where the images are plotted are the ones facing the viewer (or the opposite ones if `back=true`). For example,
  they are the South and East walls for `view=(135,30)` but the North and West for `view=(315,30)`. Images are always
  plotted with their left side at the wall's minimum *x* (or *y*) coordinate, so in walls where that coordinate grows
  to the left of the viewer they show up mirrored.
- `transparency`: Sets the image's transparency level in the [0,1] or [0 100] intervals. Default is opaque.
- `inset` or `hole`: Draws an inset hole in the cube's vertical edge that is closest to the viewer. This option is a
  tuple with the form: ``((img1,img2[,img3]), width, [depth])`` where ``(img1,img2[,img3])`` are the images of the
  inner walls whose normal is `y` (the `north` one in the default view) and `x` (the `west` one in the default view)
  and, optionally, `bottom` sides of the inset. The `width` and `depth` are the width and depth of the inset.
  If `depth` is not provided it defaults to `width`. These values **must** be given in percentage of the cube's width
  and can be given in the [0-1] or [0-100] interval.
- `xlabel, ylabel, zlabel, title`: Optional axes labels and title. Each one of these must be a string.
- `cmap, colormap, cpt, colorscale`: Add a colorbar at the bottom of the figure. The colormap can be passed as a
  single argument or as a tuple of arguments, where first must be the colormap and second [and optional a third]
  are the axes colorbar labels taking the form: `cmap=(C, "xlabel=Blabla1"[, "ylabel=Blabla2"])`.
"""
# The cubeplot methods are only stubs. They wrap the many types accepted in input so that the functions that do the
# work always see the same concrete types and compile only once. Same for the options, that travel in a Dict.
cubeplot(fname1::Union{GMTimage, String}, fname2::Union{GMTimage, String}="", fname3::Union{GMTimage, String}=""; first=true, kw...) =
	cubeplot_images(cube_wrap(fname1), cube_wrap(fname2), cube_wrap(fname3), first == 1, KW(kw))
cubeplot!(fname1::Union{GMTimage, String}, fname2::Union{GMTimage, String}="", fname3::Union{GMTimage, String}=""; kw...) =
	cubeplot_images(cube_wrap(fname1), cube_wrap(fname2), cube_wrap(fname3), false, KW(kw))

function cubeplot_images(f1::wrapGrids, f2::wrapGrids, f3::wrapGrids, first::Bool, d::Dict{Symbol,Any})
	back, notop, see = cube_bool(d, :back), cube_bool(d, :notop), cube_bool(d, :show)
	opt_coast = cube_coast(d)

	if     (cube_isempty(f2) && cube_isempty(f3))  f2 = f3 = f1		# Only one image
	elseif (cube_isempty(f2))                      f2 = f3			# Two images, repeat second on the vert sides
	elseif (cube_isempty(f3))                      f3 = f2
	end

	opt_R, opt_p, opt_t, vsz, bak = cube_frame(d, first)
	azim = parse(Float64, split(opt_p, '/')[1])
	SN, EW = cube_walls(azim, back)		# Which vertical walls are to be painted depends on the view azimuth
	if (!notop)
		opts_img = side_opts(back ? :B : :T, vsz)
		side_image!(f1, opts_img, opt_t)
		if (!isempty(opt_coast))
			opt_Y = ((t = scan_opt(opts_img, "-Y")) != "") ? t : nothing
			coast!(; Y=opt_Y, opt_coast...)
		end
	end
	side_image!(f2, side_opts(SN, vsz), opt_t)
	R = side_image!(f3, side_opts(EW, vsz), opt_t)

	if ((val = find_in_dict(d, [:hole :inset])[1]) !== nothing)			# If we have an inset (hole) request
		(!isa(val, Tuple) || !isa(val[1], Tuple) || !(2 <= length(val) <= 3)) &&
			error("The 'inset' option must be a tuple with the form ((img1,img2[,img3]), width=?, [depth=?])")
		hole_width::Float64 = val[2]
		(hole_width > 1) && (hole_width /= 100)
		(hole_width > 0.95) && (hole_width = 0.5)	# Must be a funny user
		hole_depth::Float64 = (length(val) == 3) ? val[3] : hole_width
		(hole_depth > 1) && (hole_depth /= 100)
		f1 = cube_wrap((length(val[1]) == 3) ? val[1][3] : mat2img(fill(UInt8(255), 4, 4, 3)))

		# The hole is always at the vertical edge that is closest to the viewer. Its inner walls (that face the viewer)
		# plus its floor hide exactly the part of the cube that was removed.
		lims = parse.(Float64, split(opt_R, '/'))
		wall_SN, wall_EW = cube_walls(azim, false)
		xspan = (wall_EW == :E) ? (1 - hole_width, 1.0) : (0.0, hole_width)
		yspan = (wall_SN == :N) ? (1 - hole_depth, 1.0) : (0.0, hole_depth)
		x_wall = lims[1] + ((wall_EW == :E) ? xspan[1] : xspan[2]) * (lims[2] - lims[1])
		y_wall = lims[3] + ((wall_SN == :N) ? yspan[1] : yspan[2]) * (lims[4] - lims[3])
		side_image!(f1, side_opts(:B, vsz, NaN, xspan, yspan), opt_t)
		side_image!(cube_wrap(val[1][1]), side_opts(:y, vsz, y_wall, xspan), opt_t)
		R = side_image!(cube_wrap(val[1][2]), side_opts(:x, vsz, x_wall, (0.0,1.0), yspan), opt_t)
	end
	CTRL.pocket_J[3] = bak
	see && showfig(; d...)
	return R
end

# -----------------------------------------------------------------------------------------------
# Convert the variety of types accepted by the cubeplot options into a single concrete type per option.
cube_wrap(x::String)::wrapGrids = wrapGrids(x, nothing)
cube_wrap(x::Nothing)::wrapGrids = wrapGrids("", nothing)
cube_wrap(x::GItype)::wrapGrids = wrapGrids("", x)
cube_wrap(x) = error("Expected a grid, an image or a file name but got a $(typeof(x))")
cube_isempty(w::wrapGrids)::Bool = w.fname == "" && isempty(w.grd) && isempty(w.img)

function cube_bool(d::Dict{Symbol,Any}, name::Symbol)::Bool
	val = pop!(d, name, false)
	!isa(val, Integer) && error("The '$name' option must be true or false.")
	return val == 1
end

function cube_string(d::Dict{Symbol,Any}, name::Symbol)::String
	val = pop!(d, name, "")
	!isa(val, AbstractString) && error("The '$name' option must be a string.")
	return String(val)
end

# Options for the coast module. An empty Dict means that no coast was requested.
function cube_coast(d::Dict{Symbol,Any})::Dict{Symbol,Any}
	val = pop!(d, :coast, false)
	(val === nothing || val == false) && return Dict{Symbol,Any}()
	(val == 1) && return Dict{Symbol,Any}(:shore => true, :Vd => 1)
	!isa(val, Union{NamedTuple, AbstractDict}) && error("The 'coast' option must be true or a NamedTuple with options for the coast module.")
	return Dict{Symbol,Any}(pairs(val))
end

# A colormap name is stretched to the [zmin zmax] range. That is also what happens to the default one.
function cube_cpt(cmap, zmin::Float64, zmax::Float64)::GMTcpt
	(cmap === nothing) && return makecpt(zmin, zmax)
	isa(cmap, GMTcpt)  && return cmap
	(isa(cmap, String) && isfile(cmap)) && return gmtread(cmap, cpt=true)
	return makecpt(zmin, zmax, C=cmap)
end

# -----------------------------------------------------------------------------------------------
"""
    cubeplot(walls::Vector{<:NamedTuple}; region=?, xlabel="", ylabel="", zlabel="", title="", show=false, kw...)

Plot images on any number of walls, located anywhere inside a cube. Use this method to show inner slices of a volume,
cut-aways or any other combination of (partial) walls that the other methods do not provide.

- `walls`: A vector of named tuples, one per wall, with the form `(image=I, x=?, y=?, z=?)` where:
  - `image`: Is a GMTimage, or the name of an image file, with the colors to be plotted in that wall. It is plotted as is.
  - `x, y, z`: One, and only one, of them must be a number and is the position of the wall along that axis. The others,
    if provided, are two elements tuples with the wall limits along those axes. Default is the full extent of the axis.
    For example, `(image=I, x=5)` is a full wall normal to *x* and `(image=I, y=0, x=(0,5))` covers only part of *x*.

  The image's left side goes to the minimum *x* (*y* in walls normal to *x*) of the wall and its top row to the wall's
  top side (*y* maximum in the horizontal walls). An image covers the wall's own limits, not the entire cube side.

The walls order is not important. They are always plotted from the farthest to the closest to the viewer, and those that
cross each other are split as needed.

The `region` option, with the six (x_min, x_max, y_min, y_max, z_min, z_max) limits, is mandatory. The `figsize`, `zsize`
(use a negative size when z is positive down), `view`, `transparency` and `cmap` options are the same as in the method
that plots images on the cube sides.

### Example: three orthogonal slices that cross each other
```julia
I = mat2img(rand(UInt8, 64, 64, 3));
cubeplot([(image=I, x=5), (image=I, y=5), (image=I, z=5)], region=(0,10,0,10,0,10), zsize=12, view=(200,30), show=true)
```
"""
cubeplot(walls::Vector{<:NamedTuple}; first=true, kw...) = cubeplot_walls([Dict{Symbol,Any}(pairs(w)) for w in walls], first == 1, KW(kw))
cubeplot!(walls::Vector{<:NamedTuple}; kw...) = cubeplot_walls([Dict{Symbol,Any}(pairs(w)) for w in walls], false, KW(kw))

function cubeplot_walls(walls::Vector{Dict{Symbol,Any}}, first::Bool, d::Dict{Symbol,Any})
	isempty(walls) && error("The vector of walls is empty.")
	see = cube_bool(d, :show)
	(is_in_dict(d, [:R :region :limits]) === nothing) && error("Must provide the cube limits via the 'region' option.")
	opt_R, opt_p, opt_t, vsz, bak = cube_frame(d, first)
	lims = parse.(Float64, split(opt_R, '/'))
	(length(lims) != 6) && error("The 'region' option must have 6 elements (x_min, x_max, y_min, y_max, z_min, z_max).")
	W = CubeWall[cube_wall(w, lims) for w in walls]

	azim, elev = parse.(Float64, split(opt_p, '/')[1:2])
	up = (sind(azim) >= 0, cosd(azim) >= 0, (sind(elev) >= 0) == (vsz >= 0))	# Do coordinates grow towards the viewer?
	local R
	for w in sort_walls(W, up)
		x, y, z = cube_spans(w.full, lims, vsz >= 0)
		opts = side_opts((:x, :y, :z)[w.k], vsz, w.box[w.k][1], x, y, z)
		if (w.box == w.full)
			R = side_image!(w.image, opts, opt_t)
		else						# Only a piece of this wall is to be plotted now. Clip the rest.
			x, y, z = cube_spans(w.box, lims, vsz >= 0)
			clip = (w.k == 1) ? (y..., z...) : (w.k == 2) ? (x..., z...) : (x..., y...)
			R = side_image!(w.image, opts, opt_t, clip, vsz)
		end
	end
	CTRL.pocket_J[3] = bak
	see && showfig(; d...)
	return R
end

# -----------------------------------------------------------------------------------------------
# A (piece of a) wall normal to axis `k` (1,2,3 = x,y,z). `box` has the limits of this piece and `full` those of the image.
const CubeBox = NTuple{3, Tuple{Float64,Float64}}
struct CubeWall
	image::wrapGrids
	k::Int
	box::CubeBox
	full::CubeBox
end

# Convert the limits in `box` to fractions of the cube sides. The z ones are counted from the bottom of the plot.
function cube_spans(box::CubeBox, lims::Vector{Float64}, zup::Bool)::CubeBox
	x = (box[1] .- lims[1]) ./ (lims[2] - lims[1])
	y = (box[2] .- lims[3]) ./ (lims[4] - lims[3])
	z = (box[3] .- lims[5]) ./ (lims[6] - lims[5])
	return x, y, zup ? z : (1 - z[2], 1 - z[1])
end

function cube_wall(w::Dict{Symbol,Any}, lims::Vector{Float64})::CubeWall
	img = get(w, :image, get(w, :img, nothing))
	!isa(img, Union{GMTimage, String}) && error("Each wall must have an 'image' member with a GMTimage or an image file name.")
	bad = setdiff(keys(w), (:image, :img, :x, :y, :z))
	!isempty(bad) && error("Unknown member(s) $(bad) in wall description.")
	pos = [get(w, s, nothing) for s in (:x, :y, :z)]
	k = findall(x -> isa(x, Real), pos)
	(length(k) != 1) && error("Each wall must have one, and only one, of 'x', 'y' or 'z' as a number (the wall's position).")
	box::CubeBox = ntuple(3) do n
		lo, hi = lims[2n-1], lims[2n]
		(pos[n] === nothing) && return (lo, hi)
		a, b = isa(pos[n], Real) ? (Float64(pos[n]), Float64(pos[n])) : (Float64(minimum(pos[n])), Float64(maximum(pos[n])))
		(a < lo || b > hi) && error("The wall's '$((:x, :y, :z)[n])' = $(pos[n]) is outside the cube limits ($lo, $hi).")
		(a == b && n != k[1]) && error("The wall's '$((:x, :y, :z)[n])' range is empty.")
		return (a, b)
	end
	return CubeWall(cube_wrap(img), k[1], box, box)
end

# -----------------------------------------------------------------------------------------------
# Sort the walls from the farthest to the closest to the viewer. `up` tells if coordinates along x,y,z grow towards the
# viewer. This is a binary space partition: pick a wall, put the others in front or behind the plane that contains
# it (splitting those that cross that plane) and do the same in each of the sides.
function sort_walls(W::Vector{CubeWall}, up::NTuple{3,Bool})::Vector{CubeWall}
	(length(W) < 2) && return W
	crosses(w, k, c) = w.box[k][1] < c < w.box[k][2]
	n_splits = [count(w -> crosses(w, r.k, r.box[r.k][1]), W) for r in W]
	r = W[argmin(n_splits)]					# The one that forces less splits.
	k, c = r.k, r.box[r.k][1]
	setbox(w, lh) = CubeWall(w.image, w.k, ntuple(n -> (n == k) ? lh : w.box[n], 3), w.full)
	below, on, above = CubeWall[], CubeWall[], CubeWall[]
	for w in W
		lo, hi = w.box[k]
		if (crosses(w, k, c))  push!(below, setbox(w, (lo, c)));	push!(above, setbox(w, (c, hi)))
		elseif (lo == hi == c) push!(on, w)
		elseif (hi <= c)       push!(below, w)
		else                   push!(above, w)
		end
	end
	far, near = up[k] ? (below, above) : (above, below)
	return vcat(sort_walls(far, up), on, sort_walls(near, up))
end

# -----------------------------------------------------------------------------------------------
# Parse the options that are common to the cubeplot methods and plot the cube's axes and, optionally, a colorbar.
# Returns the -R, -p & -t arguments, the z axis size and the -JZ option to restore when all is done.
function cube_frame(d::Dict{Symbol,Any}, first::Bool)::Tuple{String, String, String, Float64, String}
	xlabel, ylabel, zlabel, title = cube_string(d, :xlabel), cube_string(d, :ylabel), cube_string(d, :zlabel), cube_string(d, :title)
	opt_R = ((txt::String = parse_R(d, "")[2]) != "") ? txt[4:end] : "0/9/0/9/-9/0"
	opt_J = ((txt = parse_J(d, "", default=" ")[2]) != "") ? txt[4:end] : "X15/0"
	opt_JZ = ((txt = parse_JZ(d, "")[2]) != "") ? txt[5:end] : "15"
	(txt == "") && (CTRL.pocket_J[3] = " -JZ15")
	opt_p = cube_view(d)
	opt_t = ((txt = parse_t(d, "")[2]) != "") ? txt[4:end] : "0"

	opt_UVXY = parse_UVXY(d, "")
	first ? basemap(R=opt_R, J=opt_J, JZ=opt_JZ, p=opt_p, xlabel=xlabel, ylabel=ylabel, zlabel=zlabel, title=title, compact=opt_UVXY) :
		basemap!(R=opt_R, J=opt_J, JZ=opt_JZ, p=opt_p, xlabel=xlabel, ylabel=ylabel, zlabel=zlabel, title=title, compact=opt_UVXY, B=:autoXYZ)

	if ((val = find_in_dict(d, CPTaliases)[1]) !== nothing)		# See if want to plot a colorbar.
		# When looking from the North the colorbar would be drawn upside down behind the cube. Rotating the view by 180
		# degrees leaves the base of the cube in the same place but brings the colorbar to the front.
		spl = split(opt_p, '/')
		azim = parse(Float64, spl[1])
		p_bar = (cosd(azim) > 0) ? join([@sprintf("%.12g", mod(azim + 180, 360)), spl[2:end]...], '/') : opt_p
		bak_view = CURRENT_VIEW[]
		if (isa(val, Union{GMTcpt, Tuple}))
			C::GMTcpt = isa(val, Tuple) ? val[1] : val		# If first arg is not a CPT, an error occurs here.
			labels = isa(val, Tuple) ? String[val[k] for k = 2:length(val)] : String[]
			getlab(pre) = ((k = findfirst(startswith(pre), labels)) === nothing) ? "" : labels[k][8:end]
			colorbar!(C, position=(outside=true, anchor=:BC, offset="0.9c"), B=:af, xlabel=getlab("xlabel="), ylabel=getlab("ylabel="), p=p_bar)
		end
		CURRENT_VIEW[] = bak_view
	end
	# Save pocket_J because side_opts() calls parse_JZ with too few info to preserve it in case of need.
	return opt_R, opt_p, opt_t, parse(Float64, opt_JZ), CTRL.pocket_J[3]
end

# -----------------------------------------------------------------------------------------------
# Plot image `img` with the options created by `side_opts()`. `clip` is a (h1,h2, v1,v2) tuple with the fraction of the
# cube's side (horizontal and vertical directions of the plane) to which the plot is restricted. Default is no clipping.
function side_image!(img::wrapGrids, opts::String, opt_t::String, clip::NTuple{4,Float64}=(0.0,1.0,0.0,1.0), vsize::Float64=0.0)
	do_clip = clip != (0.0,1.0,0.0,1.0)
	bak_R, bak_lims = CTRL.pocket_R[1], copy(CTRL.limits)
	opt_R = scan_opt(opts, "-R")					# This one may have a fake z range. See why in side_opts()
	opts = replace(opts, " -R" * opt_R => "")
	if (do_clip)
		opts_clip = replace(opts, r" -D\S+" => "")	# Same plane, but this one is for the clipping path
		lims = parse.(Float64, split(opt_R, '/'))
		h, v = clip[1:2], clip[3:4]
		if (GMTver < v"6.7.0" && !contains(opts, " -pz"))	# Here the plane's vertical axis is not stretched to -JZ
			v = v .* (abs(vsize) / gmt("mapproject -W -R" * opt_R * CTRL.pocket_J[1]).data[2])
		end
		x, y = lims[1] .+ h .* (lims[2] - lims[1]), lims[3] .+ v .* (lims[4] - lims[3])
		clip!([x[1] y[1]; x[2] y[1]; x[2] y[2]; x[1] y[2]; x[1] y[1]], R=opt_R, compact=opts_clip)
	end
	R = image!((img.fname != "") ? img.fname : img.img, R=opt_R, compact=opts, t=opt_t)
	do_clip && (R = clip!(C=true, R=opt_R))
	CTRL.pocket_R[1], CTRL.limits[:] = bak_R, bak_lims
	return R
end

# -----------------------------------------------------------------------------------------------
# Get the view point (as a "azim/elev" string) of a cubeplot. Consumes the 'view' option in `d`.
function cube_view(d::Dict{Symbol,Any})::String
	opt_p::String = parse_p(d, "")[2]
	(opt_p == "" || opt_p == " -p") && return "135/30"
	(startswith(opt_p, " -pa") || startswith(opt_p, " -pd")) && return "217.5/30"	# The same as in parse_common_opts()
	return opt_p[4:end]
end

# -----------------------------------------------------------------------------------------------
# Find which of the (South|North, East|West) walls of a cube face the viewer, or the opposite ones if `back` is true.
function cube_walls(azim::Float64, back::Bool)::Tuple{Symbol, Symbol}
	north, east = cosd(azim) > 0, sind(azim) >= 0
	return (north != back) ? :N : :S, (east != back) ? :E : :W
end

# -----------------------------------------------------------------------------------------------
"""
    sideplot(; plane=:xz, vsize=8, depth=NaN, xspan=(0.0,1.0), yspan=(0.0,1.0), zspan=(0.0,1.0), kw...)

Lower level function, normaly only called by `cubeplot`, that computes the options needed to plot an image on
one side of a cube.

- `plane`: One of `:W, :E, :S, :N, :B, :T`, or `:x, :y, :z` for a plane normal to that axis and located at `depth`.
- `vsize`: The size of the *z* axis. Negative when z is positive down.
- `depth`: The coordinate, along the plane's normal, where to put the plane.
- `xspan`, `yspan`, `zspan`: Fraction (start, end) of the axes that is covered by the image. In *z* it counts from the bottom.

The output must be used with `side_image!()` and not directly in `image!` because it includes a -R option.
"""
sideplot(; plane=:xz, vsize=8, depth=NaN, xspan=(0.0,1.0), yspan=(0.0,1.0), zspan=(0.0,1.0), kw...) =
	side_opts(Symbol(plane), Float64(vsize), Float64(depth), Float64.(xspan), Float64.(yspan), Float64.(zspan), KW(kw))

function side_opts(plane::Symbol, vsize::Float64, depth::Float64=NaN, xspan::NTuple{2,Float64}=(0.0,1.0), yspan::NTuple{2,Float64}=(0.0,1.0),
                   zspan::NTuple{2,Float64}=(0.0,1.0), d::Dict{Symbol,Any}=Dict{Symbol,Any}())::String
	# basemap(R="-3/3/-3/3/0/1", JZ=8, J=:linear, p=(135,30))
	# GMT.side_image!(GMT.cube_wrap("@maxresdefault.jpg"), GMT.sideplot(plane=:W), "0")
	opt_R::String = (is_in_dict(d, [:R :limits :region]) !== nothing) ? parse_R(d, "")[2] : CTRL.pocket_R[1]
	(opt_R == "") && error("Map limits not provided nor found in memory from a previous command.")
	lims = (CTRL.limits != zeros(12)) ? CTRL.limits[7:12] : opt_R2num(opt_R)
	(lims == zeros(4)) && error("Bad limts. Can't continue.")

	opt_J::String = (is_in_dict(d, [:J :proj :projection]) !== nothing) ? parse_J(d, "")[2] : CTRL.pocket_J[1]
	(opt_J == "") && error("Must provide the map projection")

	opt_JZ::String = parse_JZ(d, "")[2]
	zsize = (opt_JZ == "") ? vsize : parse(Float64, opt_JZ[5:end])

	o::String = (is_in_dict(d, [:p :view :perspective]) !== nothing) ? parse_p(d, "")[2] : CURRENT_VIEW[]
	spli = split(o[4:end], '/')
	(length(spli) < 2) && error("The 'view' option must contain (azim,elev,z) or just (azim,elev)")
	azim, elev = parse(Float64, spli[1]), parse(Float64, spli[2])
	(length(spli) == 3) && (depth = parse(Float64, spli[3]))

	# Over which side is the plot going to be made?
	_p = string(plane)
	_p = (_p == "W") ? "yz" : (_p == "E") ? "zy" : (_p == "S") ? "xz" : (_p == "N") ? "zx" :
	     (_p == "B") ? "xy" : (_p == "T") ? "yx" : _p	# Accept also WESNTB

	p = (_p == "xz" || _p == "zx") ? 'y' : (_p == "yz" || _p == "zy") ? 'x' : (_p == "xy" || _p == "yx") ? 'z' :
	    (_p == "x" || _p == "y" || _p == "z") ? _p[1] : error("Unknown plane '$plane'")
	if (length(_p) == 2 && (_p[1] == 'z' || _p == "yx"))
		!isnan(depth) && @warn("Error: $plane and depth = $depth are conflicting choices. Ignoring the 'depth' selection.")
		depth = (_p == "zx") ? lims[4] : (_p == "zy") ? lims[2] : lims[6]
	end

	t::Matrix{Float64} = gmt("mapproject -W " * opt_R * opt_J).data
	W, H = t[1], t[2]
	x0, _W = W * xspan[1], W * (xspan[2] - xspan[1])
	y0, _H = H * yspan[1], H * (yspan[2] - yspan[1])
	z0, _Z = zspan[1], zspan[2] - zspan[1]

	if (p == 'z')
		up = isnan(depth) ? 0.0 : (depth - lims[5]) / (lims[6] - lims[5])	# Height of this plane as a fraction of zsize
		(zsize < 0 && !isnan(depth)) && (up = 1 - up)
		(_p == "yx") && (up = 1.0)						# The top side, no matter if z is up or down
		return @sprintf("%s -Dx%.12g/%.12g+w%.12g/%.12g -pz%.12g/%.12g -Ya%.4f", opt_R, x0, y0, _W, _H, azim, elev, abs(zsize) * up * cosd(elev))
	end

	zsize = abs(zsize)			# From here on the sign is irrelevant because the image is always plotted upright
	(p == 'x') && ((x0, _W) = (y0, _H))			# In the 'x' planes the horizontal axis is y
	isnan(depth) && (depth = (p == 'x') ? lims[1] : lims[3])
	if (GMTver >= v"6.7.0")
		# Since GMT6.7 the level in -px|-py is a x|y coordinate and the plane's height (the map height) is stretched to -JZ.
		# But GMT uses the x|y minimum as origin of the z axis and that moves the planes vertically when it is different
		# from z_min. We don't need the true z limits here, so use a z range that starts at that same minimum.
		lo = (p == 'x') ? lims[1] : lims[3]
		return @sprintf(" -R%.12g/%.12g/%.12g/%.12g/%.12g/%.12g -Dx%.12g/%.12g+w%.12g/%.12g -p%c%.12g/%.12g/%.12g -JZ%.12g",
		                lims[1], lims[2], lims[3], lims[4], lo, lo+1, x0, H*z0, _W, H*_Z, p, azim, elev, depth, zsize)
	end
	# In older versions we have to move the plane ourselves.
	if (p == 'x')
		side  = W * (depth - lims[1]) / (lims[2] - lims[1])
		dx, dy = -side * cosd(azim), -side * sind(azim) * sind(elev)
	else
		side  = H * (depth - lims[3]) / (lims[4] - lims[3])
		dx, dy = side * sind(azim), -side * cosd(azim) * sind(elev)
	end
	@sprintf("%s -Dx%.12g/%.12g+w%.12g/%.12g -p%c%.12g/%.12g -Xa%.4f -Ya%.4f", opt_R, x0, zsize*z0, _W, zsize*_Z, p, azim, elev, dx, dy)
end

# -----------------------------------------------------------------------------------------------
"""
    cubeplot(G::GMTgrid; top=nothing, topshade=false, zdown=false, xlabel="", ylabel="", zlabel="", title="",
             show=false, interp=0.0, kw...)

Make a 3D plot of a 3D GMTgrid (a cube) with a top view perspective. The view point is selected with the `view` option.
There are several options to control the painting of the cube walls but off course not all possibilities are covered.
For ultimate control, users can create the side wall images separately and feed them to the cubeplot method that
accepts only images as input. 

- `cmap, colormap, cpt, colorscale`: Pass in a GMTcpt colormap to be used to paint the vertical walls and
  optionally, the top wall. The default is to compute this from the cube's min/max values with the `turbo` colormap.

- `colorbar`: Add a colorbar at the bottom of the figure. The plotted colormap is either the auto-generated colormap
  (from the cube's min/max and the `turbo` colormap) or the one passed via the `cmap` option. The optional syntax of
  this option is either: `colorbar=true` or `colorbar=(C, "xlabel=Blabla1"[, "ylabel=Blabla2"])`. Attention that when
  the labels request are passed, thy MUST conform with the `xlabel=...` and `ylabel=...` prefix part.

- `inset`: Add an inset to the figure. This inset takes the form of a _hole_ located in the cube's vertical edge that is
  closest to the viewer (the SE one in the default view) in which its inner walls are painted with partial vertical slices
  of the cube. The `inset` option may be passed as a two elements array or tuple with the longitude and latitude of the
  hole's inner corner. The hole extends from there to the closest edge. An alternative syntax is to use `inset=(lon=?, lat=?)`.

- `interp`: When the cube layers are not equi-distant, the vertical side walls are not regular gris. This option,
  that is called by default, takes care of obtaining a regular grid by linear interpolation along the columns.
  This automatic interpolation uses the smallest increment in the vertical direction, but that may be overridden
  by the `interp` increment option (a float value).

- `region, limits`: A 4 elements array or Tuple (`x_min, x_max, y_min, y_max`) with the limits of a sub-region to display.
  Default uses the entire cube.

- `show`: If `true` display the figure. Default is `false`, _i.e._ it lets append further elements latter if wished.

- `top`: An optional GMTgrid or the file name of a GMTgrid to be used to create the top wall of the cube. If, instead,
  a GMTimage is passed we plot it directly (grids are converted to images using default colormaps or one passed via `topcmap`).
  The default is to use the cube's first slice as the top wall.

- `topshade`: When `true`, and the `top` option was used to pass a GMTgrid (or the name of one), the top wall
  image is created with the cube's first slice and a shaded effect computed with `grdgradient` on the `top` grid
  (normally a topography grid). This creates a nice effect that shows both the cube's first layer and the topography where it lies. 
  Optionally, `topshade` may be a grid (or the name of one) computed with `grdgradient` from any other grid. That grid must
  cover the horizontal limits of the plot and is used directly as the shading effect. In this case the `top` option is not needed.

- `topcmap`: An alternative colormap for the top wall. It can be a colormap name, a CPT file name or a GMTcpt. When the top
  wall shows a slice of the cube (that includes the `topshade` case) the default is the colormap used in the other walls, and
  a colormap name is stretched to the data range of cube `G`. When it shows the `top` grid the default is `topo`.
  Ignored if `top` is a GMTimage.

- `view`: The view point as `(azimuth, elevation)`. Default is `(135,30)`. Any azimuth is accepted and the vertical slices
  shown are those of the two walls that face the viewer.

- `xlabel, ylabel, zlabel, title`: Optional axes labels and title. Each one of these must be a string.

- `zdown`: When `true`, the z-axis is positive down. Default is `false` (positive up).

- `zsize`: Vertical size of the plotted cube. Default is 6 cm. Use a negative value if the z-axis is positive down, but
  see also the alternative `zdown` option.

### Example:
```julia
C = xyzw2cube("USTClitho2.0.wrst.sea_level.txt");
cubeplot(C, top="@earth_relief", inset=(lon=110,lat=40), topshade=true, zdown=true, title="Vp model",
         colorbar=("xlabel=P-wave velocity","ylabel=km/s"), show=true)
```
"""
cubeplot(G::GMTgrid; first=true, kw...) = cubeplot_grid(cube_wrap(G), first == 1, KW(kw))
cubeplot!(G::GMTgrid; kw...) = cubeplot_grid(cube_wrap(G), false, KW(kw))

# Creates the images of the walls and let cubeplot_images() plot them. The options not consumed here are passed to it in `d`
function cubeplot_grid(w::wrapGrids, first::Bool, d::Dict{Symbol,Any})
	G = w.grd
	(size(G,3) < 2) && error("First input must be a 3D grid.")

	if (G.registration == 1)
		@warn("This cube is pixel registered in horizontal dims. That is not suported so we conveted it to grid registered.")
		G.x = G.x[1:end-1] .+ (G.x[2] - G.x[1])/2;
		G.y = G.y[1:end-1] .+ (G.y[2] - G.y[1])/2;
		G.range[1], G.range[2], G.range[3], G.range[4] = G.x[1], G.x[end], G.y[1], G.y[end]
		G.registration = 0
	end

	subregion = (opt_R::String = parse_R(d, "", O=false)[2]) != ""
	lims::NTuple{4,Float64} = subregion ? Tuple(opt_R2num(opt_R)[1:4]) : Tuple(G.range[1:4])
	x_min, x_max, y_min, y_max = lims
	zdown = cube_bool(d, :zdown)
	interp::Float64 = pop!(d, :interp, 0.0)
	zsize::Float64 = ((opt_JZ::String = parse_JZ(d, "")[2]) != "") ? parse(Float64, opt_JZ[5:end]) : 6.0
	(zdown && zsize > 0) && (zsize *= -1)			# This way we can use a negative size directly or use the zdown opt
	C = cube_cpt(find_in_dict(d, CPTaliases)[1], G.range[5], G.range[6])

	# This is to know if plot a colorbar with optional labels
	if ((val = find_in_dict(d, [:colorbar])[1]) !== nothing && val != false)
		!isa(val, Union{Integer, String, Tuple}) && error("The 'colorbar' option must be a string or a tuple with two strings.")
		labels = isa(val, String) ? [val] : isa(val, Tuple) ? String[s for s in val if isa(s, String)] : String[]
		filter!(!isempty, labels)
		!all(s -> startswith(s, "xlabel=") || startswith(s, "ylabel="), labels) &&
			error("The labels in 'colorbar' option must start with 'xlabel=...' or 'ylabel=...'.")
		d[:C] = isempty(labels) ? C : (C, labels...)
	end

	# Find which walls are visible from this view point. d[:p] is put back because cubeplot_images() needs it too.
	opt_p = cube_view(d);		d[:p] = opt_p
	azim  = parse(Float64, split(opt_p, '/')[1])
	SN, EW = cube_walls(azim, get(d, :back, false) == 1)

	It = cube_top(w, d, C, lims, subregion, zdown)			# The top wall
	x_lims = subregion ? [x_min, x_max] : Float64[]			# Empty if using the grid's full range
	y_lims = subregion ? [y_min, y_max] : Float64[]
	Is = cube_side(w, (SN == :S) ? y_min : y_max, "y", x_lims, interp, zdown, C)	# The South (or North) wall
	Ie = cube_side(w, (EW == :E) ? x_max : x_min, "x", y_lims, interp, zdown, C)	# The East (or West) wall

	# See about the inset option. The hole goes from the inset point to the vertical edge closest to the viewer
	if ((val = find_in_dict(d, [:inset])[1]) !== nothing)
		inset = cube_inset(val)
		!(x_min < inset[1] < x_max) && error("Inset longitude must be > $x_min and < $x_max")
		!(y_min < inset[2] < y_max) && error("Inset latitude must be > $y_min and < $y_max")
		SN, EW = cube_walls(azim, false)
		x_hole = (EW == :E) ? [inset[1], x_max] : [x_min, inset[1]]
		y_hole = (SN == :S) ? [y_min, inset[2]] : [inset[2], y_max]
		Iy = cube_side(w, inset[2], "y", x_hole, interp, zdown, C)	# inset wall normal to y
		Ix = cube_side(w, inset[1], "x", y_hole, interp, zdown, C)	# inset wall normal to x
		d[:hole] = ((Iy, Ix), (x_hole[2] - x_hole[1]) / (x_max - x_min), (y_hole[2] - y_hole[1]) / (y_max - y_min))
	end

	gmt_restart()				# To remove "rememberings" left by the grdimage calls (they make annotations on West side??)
	d[:R] = @sprintf("%.12g/%.12g/%.12g/%.12g/%.12g/%.12g", x_min, x_max, y_min, y_max, G.range[7], G.range[8])
	d[:zsize] = zsize
	cubeplot_images(cube_wrap(It), cube_wrap(Is), cube_wrap(Ie), first, d)
end

# -------------------------------------------------------------------------------------------------
# The inset point given as a two elements array or tuple, or as a NamedTuple with members (lon|x, lat|y)
function cube_inset(val)::NTuple{2,Float64}
	if (isa(val, NamedTuple))
		x, y = get(val, :lon, get(val, :x, nothing)), get(val, :lat, get(val, :y, nothing))
		(x === nothing || y === nothing) && error("The 'inset' option must have two elements. The lon and lat limits of the inset.")
		return x, y
	end
	(!isa(val, Union{VecOrMat, Tuple}) || length(val) != 2) && error("The 'inset' option must have two elements. The lon and lat limits of the inset.")
	return val[1], val[2]
end

# -------------------------------------------------------------------------------------------------
# Create the image of a vertical wall (or part of it, if `lims` is not empty) of cube `G` at position `pos` of `axis`.
function cube_side(w::wrapGrids, pos::Float64, axis::String, lims::Vector{Float64}, inc::Float64, zdown::Bool, C::GMTcpt)::GMTimage
	S = (axis == "y") ? slicecube(w.grd, pos, axis="y", x=lims) : slicecube(w.grd, pos, axis="x", y=lims)
	Gs = interp_vslice(squeeze(S), inc=inc)
	!zdown && (Gs.z = (Gs.layout[2] == 'R') ? fliplr(Gs.z) : flipud(Gs.z))		# UD flip this wall if zdown is false
	return grdimage(Gs, A=true, B=:none, layout="BRP", C=C)
end

# -------------------------------------------------------------------------------------------------
# Get the grid in `w`, that can be a grid or its name, cropped to `lims`
function cube_getgrid(w::wrapGrids, lims::NTuple{4,Float64})::GMTgrid
	(w.fname == "") && return crop(w.grd, R=lims)[1]
	return (w.fname[1] == '@') ? grdcut(w.fname, R=lims, J="Q15") : gmtread(w.fname, R=lims)
end

# -------------------------------------------------------------------------------------------------
# Create the image of the top wall of cube `G`. `C` is the colormap of the cube. `lims` are the horizontal limits and
# `subregion` tells if they came from -R. Consumes the 'top', 'topshade' & 'topcmap' options in `d`.
function cube_top(w::wrapGrids, d::Dict{Symbol,Any}, C::GMTcpt, lims::NTuple{4,Float64}, subregion::Bool, zdown::Bool)::GMTimage
	G, top = w.grd, cube_wrap(pop!(d, :top, nothing))
	cmap, val = pop!(d, :topcmap, nothing), pop!(d, :topshade, false)
	shade    = cube_wrap(isa(val, Integer) ? nothing : val)		# The intensities, when they were given
	do_shade = val == 1 || !cube_isempty(shade)

	if (!isempty(top.img))
		do_shade && @warn("Ignoring the 'topshade' option since 'top' is already an image.")
		(cmap !== nothing) && @warn("Ignoring the 'topcmap' option since 'top' is already an image.")
		return crop(top.img, region=lims)[1]
	end

	got_grid = !cube_isempty(top)
	(got_grid && !do_shade) &&
		return grdimage(cube_getgrid(top, lims), A=true, B=:none, C=(cmap === nothing) ? :topo : cmap, shade=true, layout="BRP")

	# From here on the colors are those of a cube slice.
	Ctop = (cmap === nothing) ? C : cube_cpt(cmap, G.range[5], G.range[6])
	k_slice = (zdown || got_grid) ? 1 : size(G,3)			# Use first or last slice at top.
	if (do_shade && (got_grid || !cube_isempty(shade)))
		Gi = !cube_isempty(shade) ? cube_getgrid(shade, lims) : grdgradient(cube_getgrid(top, lims), A=-45, N=:t)
		(Gi.range[1] - lims[1] > Gi.inc[1] || lims[2] - Gi.range[2] > Gi.inc[1] || Gi.range[3] - lims[3] > Gi.inc[2] ||
			lims[4] - Gi.range[4] > Gi.inc[2]) && error("The grid used to shade the top wall does not cover the cube's horizontal limits.")
		# The '+c' clips the interpolation overshoots, which would otherwise fall out of the colormap's range
		return grdimage(grdsample(slicecube(G, k_slice), R=Gi, n="c+c"), A=true, B=:none, C=Ctop, shade=Gi, layout="BRP")
	end
	do_shade && @warn("Ignoring the 'topshade' option since no 'top' grid was passed in.")
	return grdimage(slicecube(G, k_slice), A=true, B=:none, layout="BRP", C=Ctop, R=subregion ? lims : nothing)
end

# From https://stackoverflow.com/questions/54879412/get-the-mapping-from-each-element-of-input-to-the-bin-of-the-histogram-in-julia
# get the second output as in Matlab's histc
binindices(edges, data) = searchsortedlast.(Ref(edges), data)
# -------------------------------------------------------------------------------------------------
"""
    Gi = interp_vslice(G::GMTgrid; inc=0.0) -> GMTgrid

Linearly interpolated the grid `G` along the "columns" (y coordinates). Normally `G` is a grid resulting
from a cube vertical slice where not uncomonly the resulting grid is not regular (cube layers are not equi-spaced).

- `G`: A GMTgrid object with the grid to be interpolated
- `inc`: The interpolation increment. If == 0.0 and `G.y` is a constant spacing vector, nothing is done.
  Otherwise, but still in the == 0.0 case, the grid interpolated with a pace equal to the minimum `G.y` spacing.
  A `inc > 0.0` means the grid is interpolated at that increment.
"""
interp_vslice(G::GMTgrid; inc=0.0) = interp_vslice(G, Float64(inc))
function interp_vslice(G::GMTgrid, inc::Float64)::GMTgrid
	# Do a linear interpolation along the "columns" (y coordinates) of the G grid
	y = G.y
	diff_y = diff(y)
	if (inc == 0.0)
		mi, ma = extrema(diff_y)
		(abs(mi - ma) < 1e-10) && return G		# No inc set and y has regular spacing, nothing to interpolate.
		inc = min(mi, ma)
	end
	np = round(Int, (y[end] - y[1]) / inc + 1)
	vk = linspace(y[1], y[end], np)				# Vector of knots
	ind = binindices(y, vk)						# -> Vector{Int64}
	append!(diff_y, 1)			# Because we need an extra element at the end to make it same size as vk. That width of that extra bin is not used
	f = (vk .- y[ind]) ./ diff_y[ind]
	ff = (1.0 .- f)
	mat = Matrix{eltype(G.z)}(undef, size(G,1), np)
	@inbounds for k = 1:size(G,1)
		@inbounds for n = 1:np-1
			mat[k,n] = G.z[k,ind[n]] * ff[n] + G.z[k,ind[n+1]] * f[n]
		end
		mat[k,np] = G.z[k,end]
	end
	mat2grid(mat, x=G.x, y=vk, layout=G.layout, is_transposed=true)
end
