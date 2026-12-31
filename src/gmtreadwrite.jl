"""
	gmtread(fname::String; kwargs...)

Read GMT object from file. The object is one of "grid" or "grd", "image" or "img",
"data" or "table", "cmap" or "cpt" and "ps" (for postscript), and OGR formats (shp, kml, json).
Use a type specificatin to force a certain reading path (e.g. `grd=true` to read grids) or take
the chance of letting the data type be guessed via the file extension. Known extensions are:

- Grids:      .grd .jp2 .nc
- Images:     .jpg .jp2 .png, .tif, .tiff, .bmp, .webp
- Datasets:   .dat .txt .csv .isf
- Datasets:   .arrow .arrows .shp .kml .kmz .json .gmt .feather .fgb .gpkg .geojson .gpx .gml .ipc .parquet .sqlite
- CPT:        .cpt
- PostScript: .ps, .eps
- Seismograms: .sac (SAC), .mseed .miniseed .msd (miniSEED 2.4), each optionally followed by .gz or .zip.
  See "Reading seismograms" below.

Parameters
----------

Specify data type (with *type*=true, e.g. `img=true`).  Choose among:
- `grd` | `grid`: Load a grid.

- `img` | `image`: Load an image.

- `cpt` | `cmap`: Load a GMT color palette.

- `data` | `dataset` | `table`: Load a dataset (a table of numbers).

- `ogr`: Load a dataset via GDAL OGR (a table of numbers). Many things can happen here.

- `ps`: Load a PostScript file

- `sac`: Load a SAC seismogram (or a `.gz` of one, or all the SAC files in a `.zip`), whatever the file name.

- `mseed` | `miniseed`: Load a miniSEED file (or a `.gz` of one, or all the miniSEED files in a `.zip`),
  whatever the file name.

- `gdal`: Force reading the file via GDAL. Should only be used to read grids.

- `varname`: When netCDF files have more than one 2D (or higher) variables use *varname* to pick the wished
  variable. e.g. ``varname=:slp`` to read the variable named ``slp``. This option defaults data type to `grid`.
  This option can be used both with and without the `gdal` option. Former case uses GMT lib to read the cube and
  outputs and 3D array in column major order, later case (the one with `gdal`) uses GDAL to read the cube and
  outputs and 3D array in row major order. Remember that the ``layout`` member of the GMTgrid type informs
  about memory layout.

- `inrows`: Select specific data rows to be read. Valid args include ranges or a string with an hard core GMT -q option.

- `nodata`: When reading table data via GMT (but not GDAL), this option allows user-coded missing data values
  to be translated to NaN values. By default examine all input columns after the first two. Use the +c modifier
  to override the starting column used for the examinations. e.g. `nodata=-99999+c1` to replace all -99999 values
  in second column with NaNs.

- `stride`: When reading table data via GMT (but not GDAL), this option allows subsampling the data. Provide a
  number to be used as stride for the rows. A `stride=2` will read every other row.

- `layer`| `layers` | `band` | `bands`: A string, a number or an Array. When files are multiband or nc
  files with 3D or 4D arrays, we access them via these keywords. `layer=4` reads the fourth layer (or band)
  of the file. The file can be a grid or an image. If it is a grid, layer can be a scalar (to read 3D arrays)
  or an array of two elements (to read a 4D array). Use `layers=:all` to read all layers.

  If file is an image, `layer` can be a 1 or a 1x3 array (to read a RGB image). Note that in this later case
  bands do not need to be contiguous. A `band=[1,5,2]` composes an RGB out of those bands. See more at
  $(GMTdoc)/GMT_Docs.html#modifiers-for-coards-compliant-netcdf-files) but note that we use **1 based** indexing here.

  Use ``layers=:all`` to read all levels of a 3D cube netCDF file.

- `R` | `region` | `limits`: A numeric vector (or a Tuple) or a string defining the region of interest.
  If numeric, it must have four elements: `[xmin, xmax, ymin, ymax]`.
  If string, it must be in the form `xmin/xmax/ymin/ymax`. Default is to read entire file extent.

  When reading remote files via the '@' mechanism, the region can be given in projected coordinates,
  provided that the `proj` option is also given and describing system used in `R`.

- `J` | `proj` | `projection`: When `region` is given in projected coordinates, this option must be
  provided, otherwise it is ignored. The syntax is the same as in all modules that use the `proj` option.

- `convert`: In case that both the `region` and `proj` options are used, this option (any value will do)
  can be used to request that the grid be converted to the new projection defined by `proj`.

- $(_opt_R)
- $(opt_V)
- $(_opt_bi)
- $(_opt_f)

Reading seismograms (SAC and miniSEED)
--------------------------------------

`gmtread` reads the two file formats in which seismic waveforms are exchanged: **SAC** (Seismic Analysis
Code) and **miniSEED** (the data records of the SEED format, what FDSN data centres serve). Both are decoded
by GMT.jl's own pure-Julia readers; no external library or program is needed.

### Which files are read as seismograms

A file is read as a seismogram when any of these holds, checked in this order:

1. `sac=true` (SAC) or `mseed=true` / `miniseed=true` (miniSEED) is given. The file name is then ignored.
2. The name ends in `.sac` (SAC) or in `.mseed`, `.miniseed` or `.msd` (miniSEED), in any case (`.SAC`
   too), optionally followed by `.gz` or `.zip`: *e.g.* `x.sac`, `x.SAC.gz`, `x.mseed.zip`.
3. The extension identifies no other type `gmtread` knows (`ANMO.BHZ`, `x.ms`, `x.z`, no extension at all,
   a `.zip` with no format in its name) and the file's header is a seismogram header:
   - miniSEED 2.4: the record starts with a 6-character sequence number (digits, spaces or NULs), a data
     quality indicator `D`, `R`, `Q` or `M`, a space or NUL, and a start year between 1900 and 2100 with a
     day of year between 1 and 366 (in either byte order);
   - miniSEED 3: the record starts with `MS` followed by the version byte 3;
   - SAC: the header version `NVHDR` (header word 76) is 6 or 7 and the number of samples `NPTS` (word 79)
     is not negative, both read in the same byte order.

   miniSEED is tested first: its test looks at text bytes, while the SAC test reads two binary numbers that
   miniSEED sample data could match by chance. For a `.gz` the test is made on the uncompressed content;
   for a `.zip` the file is a seismogram archive if any of its members passes.

A file that is a seismogram but whose extension `gmtread` knows as something else (a SAC file saved as
`.dat`, say) must be read with `sac=true` or `mseed=true`.

### Compressed files and archives

- `.gz`: the file is uncompressed in memory and read as one seismogram file.
- `.zip`: every member that is a seismogram of the requested (or detected) format is read; members that are
  not (a README, instrument-response files, ...) are skipped. An archive with no such member is an error.
  This is the form in which FDSN data centres deliver SAC data (`format=sac.zip`).

### SAC

Binary SAC files are read in either byte order, header versions 6 and 7 (version 7 files also carry `delta`
and `b` in double precision at the end of the file, and those are the values used). Both evenly sampled
files (`LEVEN` true) and unevenly sampled ones (`LEVEN` false, the times are read from the file) are read.

- A single SAC file (plain or `.gz`) returns one ``GMTdataset``; a `.zip` returns a `Vector{GMTdataset}`, one
  element per SAC file in it, in the alphabetical order of the members' names.
- The two columns are the sample time and the sample value. When the SAC reference time (`nzyear`, `nzjday`,
  `nzhour`, `nzmin`, `nzsec`, `nzmsec`) is defined, the time is absolute: seconds since 1970-01-01 UTC,
  flagged as a time column so that plots show calendar time. Otherwise it is the time in seconds relative to
  the reference, `b + k*delta`.
- The column names are `"time"` (absolute) or `"time(s)"` (relative) and the channel id.
- `header` holds the `NET.STA.LOC.CHA` id, built from `knetwk`, `kstnm`, `khole` and `kcmpnm`.
- `attrib` holds every DEFINED header variable (a value of -12345 means undefined in SAC, and those are left
  out), under its SAC name, as a string:
  - floats: `delta`, `depmin`, `depmax`, `scale`, `odelta`, `b`, `e`, `o`, `a`, `t0` ... `t9`, `f`,
    `resp0` ... `resp9`, `stla`, `stlo`, `stel`, `stdp`, `evla`, `evlo`, `evel`, `evdp`, `mag`,
    `user0` ... `user9`, `dist`, `az`, `baz`, `gcarc`, `depmen`, `cmpaz`, `cmpinc`, `xminimum`, `xmaximum`,
    `yminimum`, `ymaximum`, ...;
  - integers: `nzyear`, `nzjday`, `nzhour`, `nzmin`, `nzsec`, `nzmsec`, `nvhdr`, `norid`, `nevid`, `npts`,
    `nwfid`, `nxsize`, `nysize`, `leven`, `lpspol`, `lovrok`, `lcalda`, ...;
  - enumerated ones by NAME, not number: `iftype`, `idep`, `iztype`, `iinst`, `istreg`, `ievreg`, `ievtyp`,
    `iqual`, `isynth`, `imagtyp`, `imagsrc`, `ibody` (*e.g.* `"idep" => "IVEL"`, `"iftype" => "ITIME"`);
  - text: `kstnm`, `kevnm`, `khole`, `ko`, `ka`, `kt0` ... `kt9`, `kf`, `kuser0` ... `kuser2`, `kcmpnm`,
    `knetwk`, `kdatrd`, `kinst`.

  Plus, under friendlier names: `Network`, `Station`, `Location`, `Channel`, `SampleRate` (1/`delta`, for
  evenly sampled files), `StartTime` (when the time is absolute) and `File` (the file's name).

### miniSEED

miniSEED 2.4 (SEED data records) is read, in either byte order, with any record length, and with these data
encodings: Steim-1, Steim-2, 16- and 32-bit integers, 32- and 64-bit floats. Records without samples (log
records, ASCII encoding) are skipped. miniSEED 3 files are recognized and stop with the message
"miniSEED version 3 records are not supported.".

- The result is always a `Vector{GMTdataset}`, one element per CONTINUOUS trace, sorted by channel id and
  then by time: the records of a channel are joined in time order, and a gap or an overlap larger than half
  a sample, or a change of sample rate, starts a new trace. So a channel with gaps gives one trace per
  continuous piece. Records of one channel may be spread over several files of a `.zip`: they are joined
  just the same.
- Each trace has two columns, the sample time (seconds since 1970-01-01 UTC, flagged as a time column so that
  plots show calendar time) and the sample value (raw counts as stored: no instrument correction is applied).
  The column names are `"time"` and the channel id.
- `header` is the `NET.STA.LOC.CHA` id; `attrib` holds `Network`, `Station`, `Location`, `Channel`,
  `Quality` (the data quality indicator of the first record: `D`, `R`, `Q` or `M`), `SampleRate` (samples
  per second) and `StartTime` (the first sample's time, as a `DateTime` string).

Examples
--------

To read a nc called 'lixo.grd'

    G = gmtread("lixo.grd");

to read a jpg image with the bands reversed

    I = gmtread("image.jpg", band=[2,1,0]);

to read seismograms: a miniSEED file, a SAC file, a `.zip` of SAC files as sent by an FDSN data centre,
and a SAC file whose name does not say so (forced with `sac=true`)

    M = gmtread("IU.ANMO.00.BHZ.mseed");          # Vector{GMTdataset}, one per continuous trace
    S = gmtread("IU.ANMO.00.BHZ.2025.210.232000.1.SAC");
    S.attrib["stla"], S.attrib["stlo"]             # station latitude and longitude, from the SAC header
    Z = gmtread("waveforms.sac.zip");             # every SAC file inside the zip
    X = gmtread("ANMO_vertical.dat", sac=true);
"""
function gmtread(fname::String; kwargs...)
	d = init_module(false, kwargs...)[1]		# Also checks if the user wants ONLY the HELP mode
	gmtread(fname, d)
end
function gmtread(fname::String, d::Dict{Symbol, Any})

	endswith(fname, ".xlsx") && return read_xls(fname; d...)		# Excel extension
	# Seismograms: forced with 'sac=true' / 'mseed=true', or recognized by name (.sac, .mseed, .miniseed, .msd, each
	# optionally followed by .gz or .zip). Other names are sniffed further down.
	(((val = find_in_dict(d, [:sac])[1]) !== nothing && val != false) || is_sac_name(fname)) && return read_sac(fname)
	(((val = find_in_dict(d, [:mseed :miniseed])[1]) !== nothing && val != false) || is_mseed_name(fname)) && return read_mseed(fname)

	#fname::String = _fname					# Because args signatures seam to worth shit in body.
	#d = init_module(false, kwargs...)[1]	# Also checks if the user wants ONLY the HELP mode
	cmd::String, opt_R::String = parse_R(d, "")
	cmd, opt_i = parse_i(d, cmd)
	cmd, opt_h = parse_h(d, cmd)
	cmd = parse_common_opts(d, cmd, [:V_params :f])[1]
	cmd, opt_bi = parse_bi(d, cmd)
	proggy = "read "						# When reading an entire grid cube, this will change to 'read -Tu' (GMT's cube reader)
	doTimeCheck = true						# By default check for time columns in text files
	opt_J = ""								# Will hold a grdproject proj string if `proj` and `convert`options are used.

	# Process these first so they may take precedence over defaults set below
	opt_T = add_opt(d, "", "Tg", [:grd :grid])
	via_gdal = ((find_in_dict(d, [:gdal])[1]) !== nothing)
	if (via_gdal)		# Force read via GDAL
		if (opt_T != "")                                      fname *= "=gd"
		elseif ((opt_T = guess_T_from_ext(fname)) == " -Tg")  fname *= "=gd"
		end
	else
		_, ext = splitext(fname);		ext = lowercase(ext)	# must check the LAZ case as it also has `img` and `grd` kw
		((opt_T == "") && (ext != ".laz" && ext != ".las")) && (opt_T = add_opt(d, "", "Ti", [:img :image]))
	end

	if (opt_T == "")  opt_T = add_opt(d, "", "Td", [:data :dataset :table])  end
	if (opt_T == "")  opt_T = add_opt(d, "", "Tc", [:cpt :cmap])  end
	if (opt_T == "")  opt_T = add_opt(d, "", "Tp", [:ps])   end
	if (opt_T == "")  opt_T = add_opt(d, "", "To", [:ogr])  end

	ogr_layer::Int32 = Int32(0)			# Used only with ogrread. Means by default read only the first layer
	if ((varname = hlp_desnany_str(d, [:varname])) != "")	# See if we have a nc varname / layer request
		(opt_T == "") && (opt_T = " -Tg")		# Though not used in if 'gdal', it still avoids going into needless tests below
		if (via_gdal || contains(varname, '/'))	# This branch is fragile
			fname = sneak_in_SUBDASETS(fname, varname)		# Get the composed name (fname + subdaset and driver)
			proggy = "gdalread"
			gdopts::String = ""
			if ((val1 = find_in_dict(d, [:layer :layers :band :bands])[1]) !== nothing)
				if (isa(val1, Real))               gdopts = string(" -b ", val1)
				elseif (isa(val1, AbstractArray))  gdopts = " -b " * join(string.(val1), " -b ")
				end
			end
		else
			fname *= "?" * varname
			doTimeCheck = false					# We do not want to check for time columns in this case (would error out)
			if ((val = find_in_dict(d, [:layer :layers :band :bands])[1]) !== nothing)
				if     (isa(val, Real))           fname *= @sprintf("[%d]", val-1)
				elseif (isa(val, AbstractArray))  fname *= @sprintf("[%d,%d]", val[1]-1, val[2]-1)	# A 4D array
				elseif ((isa(val, String) || isa(val, Symbol)) && (string(val) == "all")) proggy = "read -Tu "	# NOT grdinterpolate: it re-interpolates every layer (NaN of a neighbour layer spread into valid nodes)
				end
			end
		end
	else											# See if we have a bands request
		if ((val = find_in_dict(d, [:layer :layers :band :bands])[1]) !== nothing)
			(opt_T == "") && (opt_T = guess_T_from_ext(fname))
			if (opt_T == " -To")					# See if it's a OGR layer request
				ogr_layer = Int32(val)::Int32 - 1	# -1 because it's going to be sent to C (zero based)
			else
				endswith(fname, "=gd") && (fname = fname[1:end-3])	# Further up, we might have added "=gd" to fname.
				ds = Gdal.unsafe_read(fname)
				nb = Gdal.nraster(ds);  Gdal.GDALClose(ds.ptr)		# only the band count was wanted: close it, or the file stays open
				(nb < 2) &&			# Check that file is indeed a cube
					(println("\tThis file ($fname) does not contain cube data (more than one layer).
					\n\tRun 'println(gdalinfo(\"$fname\"))' for details."); return nothing)
				if (isa(val, String) || isa(val, Symbol) || isa(val, Real))
					bd_str::String = string(val)::String
					(via_gdal) && (gdopts = string(" -b ", bd_str))
					if (bd_str == "all")
						proggy = via_gdal ? "gdalread" : "read -Tu "		# the cube as it is, never re-interpolated
					else
						fname = string(fname, "+b", parse(Int, bd_str)-1)	# Should be possible to have a GDAL alternative here.
					end
				elseif (isa(val, Array) || isa(val, Tuple))
					#(opt_T == " -Tg") && (println("\tSorry, we do not yet support loading multiple layers from grids."); return nothing)
					opt_T = " -Ti"
					# Replacement for the annoying fact that one cannot do @sprintf(repeat("%d,", n), val...)
					fname  *= @sprintf("+b%d", Int(val[1])::Int -1)
					for k = 2:lastindex(val)  fname *= @sprintf(",%d", val[k]-1)  end
				end
			end
		end
	end

	# These are tricky gals, but we know who they are so use that knowledge.
	if (opt_T == "")
		if (startswith(fname, "@earth_day") || startswith(fname, "@earth_night"))
			opt_T = " -Ti"
		elseif ((fname[1] == '@' && any(contains.(fname, ["_relief", "_age", "_dist", "_faa", "_gebco", "_geoid", "_mag", "_mask", "_mdt", "_mss", "_synbath", "_wdmam"]))) || startswith(fname, "@srtm_"))
			opt_T = " -Tg"
		end
		if (opt_T !== "" && opt_R !== "") cmd, opt_J = parse_R_projected(d, cmd, opt_R)  end	# See if we have a non-geographic region request 
	end

	(opt_T == "" && opt_bi != "") && (opt_T = " -Td")	# If asked to read binary, must be a 'data' file.

	if (opt_T == "")
		if ((opt_T = guess_T_from_ext(fname)) == "")
			# Unknown extension (.ms, ANMO.BHZ, .z, a .zip of seismograms, ...). miniSEED first: its sniff checks ASCII
			# header bytes, while the SAC one reads two binary words that a miniSEED data payload could match by chance.
			is_mseed_file(fname) && return read_mseed(fname)
			is_sac_file(fname)   && return read_sac(fname)
			error("Must select the input data type (grid, image, dataset, ogr, cmap or ps)")
		end
		(opt_T == " -Tg" && haskey(d, :ignore_grd)) && return nothing	# contourf uses this
		if (opt_T == " -To" && fname[1] == '@')		# Because GMT ogrread does not know the '@' mechanism.
			fname = joinpath(readlines(`gmt --show-userdir`)[1], "cache", fname[2:end])
			!isfile(fname) && error("File $fname does not exist in cache.")
		elseif (opt_T == " -Toz")					# Means we got a zipped ogr file
			opt_T = " -To"
			!startswith(fname, "/vsizip/") && (fname = "/vsizip/" * fname)
		elseif (opt_T == "obj")						# Means we got a .obj file. Read it and leave
			return read_obj(fname)
		elseif (opt_T == "las")						# Means we got a .laz or .las file. Read it and leave
			o_las = lazread(fname; d...)
			return getproperty(o_las, Symbol(o_las.stored))
		elseif (opt_T == "gsoft")					# Means we got a Geosoft .grd file. Read it and leave
			return readgeosoft(fname)
		end
	else
		opt_T = opt_T[1:4]      					# Remove whatever was given as argument to type kwarg
	end

	if (opt_T == " -Ti" || opt_T == " -Tg")			# See if we have a mem layout request
		if ((lay = hlp_desnany_str(d, [:layout, :mem_layout])) != "")
			(opt_T == " -Ti" && startswith(lay, "TRB")) && return gdaltranslate(fname)
			# MUST TAKE SOME ACTION HERE. FOR IMAGES I THINK ONLY THE "I" FOR IMAGES.JL IS REALLY POSSIBLE
			cmd = (opt_T == " -Ti") ? cmd * " -%" * lay : cmd * " -&" * lay
		end
	end

	if (opt_T != " -To")			# All others but OGR
		if (proggy == "read ")
			((val2 = hlp_desnany_str(d, [:stride])) != "")             && (cmd *= " -Em" * val2; proggy = "gmtconvert ")
			((val2 = hlp_desnany_str(d, [:q, :inrows, :inrow])) != "") && (cmd *= " -q"  * val2; proggy = "gmtconvert ")
			((val2 = hlp_desnany_str(d, [:d, :nodata])) != "")         && (cmd *= " -di" * val2; proggy = "gmtconvert ")
			cmd *= opt_T
		end

		# -----------------------  READ READ READ ------------------------
		(dbg_print_cmd(d, cmd) !== nothing) && return proggy * fname * cmd
		isISF =	(endswith(fname, ".isf") || endswith(fname, ".ISF"))
		if (isISF)
			o = gmtisf(fname; d...)
		else
			lay = ""					# May need to temporarily change the layout
			if (opt_J !== "")			# Means that we will ne to project after reading, so do it with TRB (or should it be BRB?)
				((ind = findfirst(" -&", cmd)) !== nothing) && (lay = cmd[ind[1]:ind[1]+5])
				(lay !== "") && (cmd = replace(cmd, lay => ""))		# Remove layout from cmd
			end
			layout = (opt_J !== "") ? " -&TRB" : ""		# If we are going to project, read in row major order
			o = (proggy == "gdalread") ? gdalread(fname, gdopts) : gmt(proggy * fname * cmd * layout)
			if (opt_J !== "")			# Project the grid
				o = gmt("grdproject" * lay * opt_J, o)
				if contains(opt_J, "+proj")		# Only projections given (or consructed to) in GMT syntax are not saved in grid's metadata
					o.proj4 = replace(opt_J[4:end], "+" => " +")	# Set the proj4 string and reset the spaces
				elseif (isdigit(opt_J[4]) && isdigit(opt_J[8]))
					o.epsg = parse(Int, opt_J[4:8])
				end
			end
		end
		(isempty(o)) && (@warn("\tfile \"$fname\" is empty or has no data after the header.\n"); return GMTdataset())
		((prj = planets_prj4(fname)) != "") && (o.proj4 = prj)		# Get cached (@moon_..., etc) planets proj4

		(isa(o, GMTimage)) && (o.range[5:6] .= extrema(o.image))	# It's ugly to see those floatmin/max in there.
		(isa(o, GMTimage) && size(o.image, 3) < 3) && (o.layout = o.layout[1:2] * "B" * (length(o.layout) == 4 ? o.layout[4] : "a"))

		# If loading a cube, see also if there are layers descriptions to fetch.
		if ((isa(o, GMTgrid) && size(o,3) > 1)) || (isa(o, GMTimage) && !(eltype(o) <: UInt8) && size(o,3) > 1)
			desc = get_cube_layers_desc(fname)
			!all(desc .== "") && (o.names = desc)
		end

		if (opt_i != "" && contains(opt_i, '+'))
			spli = split(opt_i[4:end], ',')
			for k = 1:numel(spli)
				((ind = findfirst('+', spli[k])) !== nothing) && (spli[k] = spli[k][1:ind[1]-1])
			end
			corder = parse.(Int, spli) .+ 1
		elseif (opt_i != "")
			corder = parse.(Int, split(opt_i[4:end], ',')) .+ 1		# +1 because -i in GMT is 0 based
		else
			corder = Int[]
		end

		# If GMTdataset see if the comment may have the column names
		if (isa(o, GMTdataset) && isempty(o.colnames) && !isempty(o.comment)) ||
			(isa(o, Vector{<:GMTdataset}) && isempty(o[1].colnames) && !isempty(o[1].comment))
			helper_set_colnames!(o, corder)		# Set colnames if file has a comment line supporting it
		end

		# This function barrier searches for Attrib(name,value[,name,value,...]) in the header lines and parses them as attributes
		function fish_attrib_in_header!(D::Vector{<:GMTdataset})
			!isempty(D[1].attrib) || !contains(D[1].header, "Attrib(") && return
			class_ids = String[]		# We may have multiple classes in the file and need to count number of occurences of each
			last_ind = 0
			for k = 1:numel(D)
				@inbounds atts = split(D[k].header, "Attrib(")[2][1:end-1]
				at2 = split(atts, ",")
				for n = 1:numel(at2)
					name, s_val = split(at2[n], "=")
					D[k].attrib[name] = string(s_val)
					if (lowercase(name) == "class")			# "class" attributes are special for assisted classification
						((ind_id = findfirst(s_val .== class_ids)) !== nothing) ? (D[k].attrib["id"] = string(ind_id)) :
						           (D[k].attrib["id"] = "$(last_ind+=1)"; append!(class_ids,  [s_val]))
					end
				end
			end
			return nothing
		end

		isa(o, Vector{<:GMTdataset}) && fish_attrib_in_header!(o)

		# Try guess if ascii file has time columns and if yes leave trace of it in GMTdadaset metadata.
		(doTimeCheck && opt_bi == "" && !isISF && isa(o, GDtype)) && file_has_time!(fname, o, corder, opt_h)

		# Function barrier to check if we should assign a default CPT to this grid and set the 'hasnans' field
		function check_set_default_cpt!(G::GMTgrid, fname::String)
			G.hasnans = any(!isfinite, G.z) ? 2 : 1
			((fname[1] == '@') && (cptname = check_remote_cpt(fname)) != "") && (G.cpt = cptname)
			return nothing
		end
		isa(o, GMTgrid) && check_set_default_cpt!(o, fname)

		return o
	end

	(dbg_print_cmd(d, cmd) !== nothing) && return "ogrread " * fname * " " * cmd
	# Because of the certificates shits on Windows. But for some reason the set in gmtlib_check_url_name() is not visible
	(Sys.iswindows()) && run(`cmd /c set GDAL_HTTP_UNSAFESSL=YES`)
	API2 = GMT_Create_Session("GMT.jl", 2, GMT_SESSION_NOEXIT + GMT_SESSION_EXTERNAL + GMT_SESSION_NOGDALCLOSE + GMT_SESSION_COLMAJOR);

	drop_islands = (find_in_dict(d, [:no_islands :no_holes])[1] !== nothing)
	x = (opt_R == "") ? [0.0, 0, 0, 0] : opt_R2num(opt_R)		# See if we have a limits request
	lims = tuple(vcat(x,[0.0, 0.0])...)
	GC.@preserve fname begin
		ctrl = OGRREAD_CTRL(Int32(0), ogr_layer, pointer(fname), lims)
		O = ogr2GMTdataset(gmt_ogrread(API2, Ref(ctrl)), drop_islands)
	end

	ressurectGDAL()				# Because GMT called GDALDestroyDriverManager()
	GMT_Destroy_Session(API2)
	return O
end

# ---------------------------------------------------------------------------------
function parse_R_projected(d, cmd, opt_R)
	# If opt_R is non geographic, convert to geographic via mapproject and return new cmd
	((opt_J = parse_J(d, "")[1]) === "") && return cmd, ""		# Nothing to do
	opt_J = contains(opt_J, "+width") ? opt_J[1:end-10] : (isdigit(opt_J[4]) && isdigit(opt_J[end])) ? opt_J * " -F -C" : opt_J[1:3] * lowercase(opt_J[4]) * opt_J[5:end-3] * "1:1 -F -C"	# Remove +width or size
	xmin, xmax, ymin, ymax = opt_R2num(opt_R)
	Rgeog = gmt("mapproject -I" * opt_J, [xmin ymin; xmax ymax])
	new_R = @sprintf(" -R%f/%f/%f/%f", Rgeog[1,1], Rgeog[2,1], Rgeog[1,2], Rgeog[2,2])
	out_J = (find_in_dict(d, [:convert])[1] !== nothing) ? opt_J : ""
	return (opt_R === "") ? new_R : replace(cmd, opt_R => new_R), out_J
end

# ---------------------------------------------------------------------------------
function planets_prj4(fname)
	# If fname refers to a (cached) planet other than Earth, return the proj4 string for it.
	((ind = findfirst(startswith.(fname, ["@moon", "@mars", "@merc", "@venu", "@plut"]))) === nothing) && return ""
	rs = ["+R=1737400", "+R=3396190", "+R=2439400", "+R=6051800", "+R=1188300"]
	return string("+proj=longlat ", rs[ind], " +no_defs")
end

# ---------------------------------------------------------------------------------
function sneak_in_SUBDASETS(fname, varname)::String
	# Create a new filename with the SUBDATASET_ name. Need this when GDAL is reading per SUBDASET and not whole file
	# 'fname' is the file name and 'varname' the name of the subdataset.
	endswith(fname, "=gd") && (fname = fname[1:end-3])		# A previous check may have added the "=gd". If yes, remove it.
	gdinfo = gdalinfo(fname)
	((ind1 = findfirst("SUBDATASET_", gdinfo)) === nothing) && error("The $varname SUBDATASET does not exist in $fname")
	tmp_s  = gdinfo[ind1[end]:ind1[end]+20]		# 20 should be enough to include the format name. e.g. "HDF"
	ind2   = findfirst("=", tmp_s)				# For example, tmp_s = "_1_NAME=NETCDF:\"woa18"
	ind3   = findfirst(":", tmp_s)
	fmt    = tmp_s[ind2[1]+1:ind3[1]]			# e.g. fmt = "NETCDF:"
	_fname::String = fmt * fname * ":" * string(varname)
	return _fname
end

# ---------------------------------------------------------------------------------
"""
    desc = get_cube_layers_desc(fname::String, layers::Vector{Int}=Int[]) -> Vector{String}

- `fname`: The name of a disk file of a cube.

- `layers`: Only used when called from ``find_layers()`` in ``RemoteS``
"""
function get_cube_layers_desc(fname::String, layers::Vector{Int}=Int[])#::String[]
	if ((ind = findfirst("?", fname)) !== nothing)
		fname = sneak_in_SUBDASETS(fname[1:ind[1]-1], fname[ind[1]+1:end])
	end
	if ((ind = findfirst("[", fname)) !== nothing)	# 'fname' may have a ending layer number in the form [n]
		fname = fname[1:ind[1]-1]
	end
	ds = Gdal.unsafe_read(fname)
	n_bands, msg = Gdal.nraster(ds), ""
	(n_bands < 2) && (msg = "This file ($fname) does not contain cube data (more than one layer).")
	(!isempty(layers) && maximum(layers) > n_bands) && (msg = "Asked for more 'layers' ($(n_bands)) than this cube contains.")
	(msg != "") && (Gdal.GDALClose(ds.ptr); error(msg))
	desc = fill("", n_bands)
	[desc[k] = Gdal.GDALGetDescription(Gdal.GDALGetRasterBand(ds.ptr, k)) for k = 1:n_bands]
	Gdal.GDALClose(ds.ptr)
	return desc
end

# ---------------------------------------------------------------------------------
function helper_set_colnames!(o::GDtype, corder::Vector{Int}=Int[])
	# This is used both by gmtread() and inside read_data()
	function inside_worker(D, corder)
		isempty(D.comment) && return nothing
		ncs = size(D,2)			# Next line checks if the comment is comma separated
		for k = numel(D.comment):-1:1		# We may have many empty entries in the 'comment' field.
			hfs = (count(i->(i == ','), D.comment[k]) >= ncs-1) ? strip.(split(D.comment[k], ',')) : split(D.comment[k])
			!isempty(hfs) && break
		end
		(length(hfs) < ncs) && return	# Junk in comments does not let guessing column names.
		col_text = (!isempty(D.text) && length(hfs) > ncs) ? hfs[ncs+1] : ""
		(!isempty(corder)) && (hfs = hfs[corder])
		D.colnames = (length(hfs) > ncs) ? string.(hfs)[1:ncs] : string.(hfs)
		(col_text != "") && (append!(D.colnames, [col_text]))
	end

	(isa(o, GMTdataset)) ? inside_worker(o, corder) : inside_worker(o[1], corder)
	return nothing
end

# ---------------------------------------------------------------------------------
# When col n has date and col n+1 has time, change the col date to a date-time column
# Had to move these functions outside of file_has_time!() because otherwise they were CoreBoxed !!!!!!!!!!!!!.
function join_date_time_cols!(D::GMTdataset, n)
	nada = zero(eltype(D))
	@inbounds for k = 1:size(D,1)
		D[k,n-1] += D[k,n] * 3600.0		# Multiply only by 60*60 because GMT 'thinks' hh:mm:ss is an angle and not a time
		D[k,n] = nada
	end
	return nothing
end

function join_date_time_cols!(D::Vector{<:GMTdataset}, n)
	for i = 1:numel(D)  join_date_time_cols!(D[i], n)  end 
end

# ---------------------------------------------------------------------------------
function file_has_time!(fname::String, D::GDtype, corder::Vector{Int}=Int[], opt_h::String="")
	# Try guess if 'fname' file has time columns and if yes leave trace of it in D's metadata.
	# We do that by scanning the first valid line in file.
	# 'corder' is a vector of ints filled with column orders specified by -i. If no -i that it is empty

	startswith(fname, "http") && return nothing			# We can't "open(fname)" beloow

	#line1 = split(collect(Iterators.take(eachline(fname), 1))[1])	# Read first line and cut it in tokens
	isone = isa(D, GMTdataset)
	if (isone && isempty(D.colnames)) || (!isone && isempty(D[1].colnames))		# If no colnames set yet
		names_str = (isone) ? ["col.$i" for i=1:size(D,2)] : ["col.$i" for i=1:size(D[1],2)]
		isone ? (D.colnames = names_str) : [D[k].colnames = names_str for k = 1:lastindex(D)]	# Default col names
	end
	n_cols = (isone) ? size(D,2) : size(D[1],2)
	Tc, f1, n_it = "", 1, 0
	(fname[1] == '@') && (gmt("gmtwhich -Gc $fname"); fname = joinpath(GMTuserdir[1], "cache", fname[2:end]))
	fid = open(fname)
	iter = eachline(fid)
	try
		n_hdr = (opt_h != "") ? parse(Int, opt_h[4:end]) : 0		# Number of declared header lines via -h option
		for it in iter
			(n_it < n_hdr) && (n_it += 1; continue)
			(n_it > (30 + n_hdr) || Tc != "") && break				# Means that previous iteration found it.
			n_commas = count_chars(it)
			use_commas = (n_cols > 1) && (n_commas >= n_cols-1)		# To see if we split on spaces or on commas.
			line1 = (use_commas) ? split(it, ',') : split(it)
			n_it += 1			# Counter to not let this go on infinetely
			(isempty(line1) || contains(">#!%;", line1[1][1])) && continue
			loop_inds = isempty(corder) ? (1:n_cols) : corder
			(length(line1) < length(loop_inds)) && continue			# Sometimes CSV files ends with a colon, and that adds a col to lines
			for k in loop_inds
				# Time cols may come in forms like [-]yyyy-mm-dd[T| [hh:mm:ss.sss]], so to find them we seek for
				# '-' chars in the middle of strings that we KNOW have been converted to numbers.
				if ((i = findlast("-", line1[k])) !== nothing && i[1] > 1 && lowercase(line1[k][i[1]-1]) != 'e')
					Ts = (f1 == 1) ? "Time" : "Time$(f1)";		f1 += 1
					ind_t = (!isempty(corder)) ? findfirst(k .== corder) : k	# When -i was used 'corder' has new col order
					Tc = (Tc == "") ? "$ind_t" : Tc * ",$ind_t"			# Accept more than one time columns
					(isone) ? (D.colnames[ind_t] = Ts) : (D[1].colnames[ind_t] = Ts)
					if (Tc != "" && k < loop_inds[end] && length(findall(":", line1[k+1])) == 2)
						join_date_time_cols!(D, k+1)	# To solve the TWO strings, 'yyyy-mm-dd hh:mm:ss.sss' to mean a single time.
					end
				end
			end
			(Tc != "") && ((isone) ? (D.attrib["Timecol"] = Tc) : (D[1].attrib["Timecol"] = Tc))
		end
	catch err
		isone ? (D.colnames = String[]) : [D[k].colnames = String[] for k = 1:lastindex(D)]
		@warn("Failed to parse file '$fname' for file_has_time!(). Error was:\n $err")
	end
	close(fid)
	isone ? (length(D.colnames) < n_cols && (D.colnames = String[])) : (length(D[1].colnames) < n_cols && (D[1].colnames = String[]))
	!isone && (!isempty(D[1].attrib) && isempty(D[2].attrib)) && [D[k].attrib = D[1].attrib for k = 2:lastindex(D)]	# All segs must have same attrib (?)
	return nothing
end
	
# ---------------------------------------------------------------------------------
function guess_T_from_ext(fname::String; write::Bool=false, text_only::Bool=false)::String
	# Guess the -T option from a couple of known extensions
	fn, ext = splitext(fname)
	contains(ext, "+") && return " -Tg"		# Only grids are allowed to have +s+o+n,...
	ext = lowercase(ext[2:end])
	(ext == "obj") && return "obj"	# To be read by read_obj() internal function.
	(ext == "laz" || ext == "las") && return "las"	# To be read by lazwrite()
	if (ext == "zip")				# Accept ogr zipped files, e.g., *.shp.zip
		startswith(fname, "/vsizip/") && ((info = gdalinfo(fname)) != "") && return " -Toz"	# A bit risky but allows reading zipped ogr files
		((info = gdalinfo("/vsizip/" * fname)) != "") && return " -Toz"
		((out = guess_T_from_ext(fn)) == " -To") && return " -Toz"	# Case of, for example, .shp.zip
	end

	_kml = (!write || !text_only) ? "kml" : "*"		# When it's text_only, we are writting an output gmt2kml

	(length(ext) > 8 || occursin("?", ext)) && return (occursin("?", ext)) ? " -Tg" : "" # A SUBDATASET encoded fname?
	(!write && (ext == "jp2" || ext == "tif" || ext == "tiff") && (!isfile(fname) && !startswith(fname, "/vsi") &&
		!occursin("https:", fname) && !occursin("http:", fname) && !occursin("ftps:", fname) && !occursin("ftp:", fname))) &&
		error("File $fname does not exist.")
	if     (findfirst(isequal(ext), ["grd", "nc", "nc=gd", "grb", "grib2", "grib"])  !== nothing)  out = " -Tg";
	elseif (findfirst(isequal(ext), ["dat", "txt", "csv", "isf"])   !== nothing)  out = " -Td";
	elseif (findfirst(isequal(ext), ["jpg", "jpeg", "png", "bmp", "webp"]) 	!== nothing)  out = " -Ti";
	elseif (findfirst(isequal(ext), ["arrow", "arrows", "shp", _kml, "kmz", "json", "feather", "fgb", "geojson", "gmt", "gpkg", "gpx", "gml", "ipc", "parquet", "sqlite"]) !== nothing)  out = " -To";
	elseif (ext == "jp2") ressurectGDAL(); out = (findfirst("Type=UInt", gdalinfo(fname)) !== nothing) ? " -Ti" : " -Tg"
	elseif (ext == "cpt")  out = " -Tc";
	elseif (ext == "ps" || ext == "eps")  out = " -Tp";
	elseif (startswith(ext, "tif"))
		write && return " -Ti"			# Back to the caller must desambiguate if -Ti or -Tg
		ressurectGDAL();
		gdinfo = gdalinfo(fname)
		(gdinfo === nothing) && error("gdalinfo failed - unable to open $fname")
		out = (findfirst("Type=UInt", gdinfo) !== nothing || findfirst("Type=Byte", gdinfo) !== nothing) ? " -Ti" : " -Tg"
	else
		out = ""
	end
	#if (ext == "grd" && isfile(fname * ".gi"))		# A Geosoft .grd has a companion <fname>.grd.gi (Quite fragile this test)
		#out = "gsoft"
	#end
	return out
end

"""
	gmtwrite(fname::AbstractString, data; kwargs...)

Write a GMT object to file. The object is one of "grid" or "grd", "image" or "img",
"dataset" or "table", "cmap" or "cpt" and "ps" (for postscript).

When saving grids, images and datasets we have a panoply of formats at our disposal.
For the datasets case if the file name ends in .arrow, .shp, .json, .feather, .geojson, .gmt,
.gpkg, .gpx, .gml or .parquet then it automatically selects ``gdalwrite`` and saves the GMT
dataset in that OGR vector format. The .kml is treated as a special case because there are GMT modules
(e.g. `gmt2kml`) that produce KML formatted data and so we write it directly as a text file.

Parameters
----------

- `binary`: Applyes only when saving a `stl` file. By default it is true. Use `binary=false` to save in ascii.

- `id`:  [Type => Str] 

    Use an ``id`` code when not not saving a grid into a standard COARDS-compliant netCDF grid. This ``id``
    is made up of two characters like ``ef`` to save in ESRI Arc/Info ASCII Grid Interchange format (ASCII float).
    See the full list of ids at $(GMTdoc)grdconvert.html#format-identifier.

    ($(GMTdoc)grdconvert.html#g)
- `scale` | `offset`: [Type => Number]

    You may optionally ask to scale the data and then offset them with the specified amounts.
    These modifiers are particularly practical when storing the data as integers, by first removing an offset
    and then scaling down the values. The `scale` factor can also be applied when saving to stl (scales the z values).

- `nan` | `novalue` | `invalid` | `missing`: [Type => Number]

    Lets you supply a value that represents an invalid grid entry, i.e., ‘Not-a-Number’.
- `gdal`: [Type => Bool]

    Force the use of the GDAL library to write the grid (to be used only with grids).
    ($(GMTdoc)GMT_Docs.html#grid-file-format-specifications)
- `driver`: [Type => Str]

    When saving in other than the netCDF format we must tell the GDAL library what is wished format.
    That is done by specifying the driver name used by GDAL itself (e.g., netCDF, GTiFF, etc...).
- `datatype`: [Type => Str] 		``Arg = u8|u16|i16|u32|i32|float32``

    When saving with GDAL we can specify the data type from u8|u16|i16|u32|i32|float32 where ‘i’ and ‘u’ denote
    signed and unsigned integers respectively.
- $(_opt_R)
- $(opt_V)
- $(opt_bo)
- $(_opt_f)

Example: write the GMTgrid 'G' object into a nc file called 'lixo.grd'

	gmtwrite("lixo.grd", G);
"""
gmtwrite(data; kwargs...) = gmtwrite("", data; kwargs...)
function gmtwrite(fname::AbstractString, data; kwargs...)
	d = init_module(false, kwargs...)[1]		# Also checks if the user wants ONLY the HELP mode
	gmtwrite(fname::AbstractString, data, d)
end

function gmtwrite(fname::AbstractString, data, d::Dict{Symbol, Any})

	cmd, = parse_R(d, "")
	cmd, = parse_common_opts(d, cmd, [:V_params :f])
	if (fname == "")
		opt_G = parse_G(d, "")[1]
		(opt_G != "") && (fname = opt_G[4:end])	# opt_G comes with the " -G" prefix
	end
	(fname == "") && error("Output file name cannot be empty.")
	_, opt_f = parse_f(d, "")

	if (isa(data, GMTgrid))
		(endswith(fname, ".laz") || endswith(fname, ".LAZ")) && return lazwrite(fname, data; d...)		# Lasz

		is_cube = (size(data.z, 3) > 1)			# A 3-D GMTgrid is a CUBE and must be written as one

		# GMT doesn't write correct CF nc grids that are referenced but non-geographic. So, use GDAL in those cases
		fmt = parse_grd_format(d)				# See if we have format requests
		ext = lowercase(splitext(fname)[2])
		if (!is_cube && fmt == "" && opt_f == "" && (ext == ".grd" || ext == ".nc"))		# GDAL flattens a cube
			prj = getproj(data, proj4=true)
			(prj != "" && !contains(prj, "=long") && !contains(prj, "=lat")) && return gdaltranslate(data, dest=fname)
		elseif (!is_cube && (fmt == "" && ext == ".tif" || ext == ".tiff"))	# If .tif, write a Geotiff file
			# GMT's GDAL writer misplaces the values of a row-major (TRB) grid; gmt2gd honours the layout.
			# A gridline grid is tagged as GMT's writer tags it, or it reads back pixel registered.
			if (startswith(data.layout, "TR") && opt_f == "")
				opts = (data.registration == 0) ? ["-mo", "AREA_OR_POINT=Point", "-mo", "GMT_REGISTRATION=gridline"] : String[]
				return gdaltranslate(data, opts, dest=fname)
			end
			fmt = "=gd:GTiff"
		end
		# -Tg is a GRID: it writes ONE layer, so a cube handed to it lost every layer but the first
		# ("does not contain cube data (more than one layer)" when read back, whatever the writer was
		# given). Cubes are -Tu.
		opt_T = is_cube ? " -Tu" : " -Tg"
		fname *= fmt
		cmd *= opt_f
		CTRL.proj_linear[1] = true				# To force pad=0 and julia memory (no dup)
	elseif (isa(data, GMTimage))
		opt_T = " -Ti"
		fname *= parse_grd_format(d)			# If we have format requests
		CTRL.proj_linear[1] = true				# To force pad=0 and julia memory (no dup) in image_init()
		transpcmap!(data, true)
	elseif (isa(data, GDtype))
		isa(data, Vector) && (endswith(fname, ".stl") || endswith(fname, ".STL")) && return write_stl(fname, data; d...)	# STL
		(endswith(fname, ".laz") || endswith(fname, ".LAZ")) && return lazwrite(fname, data; d...)		# Lasz
		opt_T = " -Td"
		cmd, = parse_bo(d, cmd)					# Write to binary file
		cmd = isa(data, GMTdataset) ? set_fT(data, cmd, opt_f) : set_fT(data[1], cmd, opt_f)
	elseif (isa(data, GMTfv))
		(endswith(fname, ".obj") || endswith(fname, ".OBJ")) && return write_obj(fname, data)
		(endswith(fname, ".stl") || endswith(fname, ".STL")) && return write_stl(fname, data; d...)
	elseif (isa(data, GMTcpt))
		opt_T = " -Tc"
	elseif (isa(data, GMTps))
		opt_T = " -Tp"
	elseif (isa(data, Array{UInt8}))
		fmt = parse_grd_format(d)				# See if we have format requests
		if (fmt == "")							# If no format, write a dataset
			opt_T = " -Td"
			cmd, = parse_bo(d, cmd)				# Write to binary file
		else
			data = mat2img(data)
			fname *= fmt
			opt_T = " -Ti"
		end
	elseif (isa(data, AbstractArray))
		(endswith(fname, ".laz") || endswith(fname, ".LAZ")) && return lazwrite(fname, data; d...)		# Lasz
		fmt = parse_grd_format(d)				# See if we have format requests
		if (fmt == "")							# If no format, write a dataset
			opt_T = " -Td"
			cmd, = parse_bo(d, cmd)				# Write to binary file
		else
			data = mat2grid(data)
			fname *= fmt
			opt_T = " -Tg"
		end
	else
		error("Input data of unknown data type $(typeof(data))")
	end
	cmd = cmd * opt_T

	if (opt_T == " -Ti" || opt_T == " -Tg")		# See if we have a mem layout request
		if ((lay = hlp_desnany_str(d, [:layout, :mem_layout])) != "")
			cmd = (opt_T == " -Ti") ? cmd * " -%" * lay : cmd * " -&" * lay
		end
	end

	(dbg_print_cmd(d, cmd) !== nothing) && return "gmtwrite " * fname * cmd

	(opt_T == " -Tg" && isa(data, GMTgrid) && (data.scale != 1 || data.offset != 0)) && (fname *= "+s$(data.scale)+o$(data.offset)")
	text_only = isa(data, GMTdataset) && isempty(data.data)
	if (guess_T_from_ext(fname, write=true, text_only=text_only) == " -To")
		gdalwrite(fname, data)		# Write OGR data
	else
		(isa(data, GItype) && startswith(data.layout, "TRB") && ndims(data) == 2) && (data.layout = "TRPa")	# Just a patch. NEED full fix
		gmt("write " * fname * cmd, data)
	end
	(opt_T == " -Ti") && transpcmap!(data, false)		# Reset original cmap (in case it was changed)
	return nothing
end

# -----------------------------------------------------------------------------------------------
function parse_grd_format(d::Dict)::String
# Scan options to fill any of  [=<id>][+s<scale>][+o<offset>][+n<nan>][:<driver>[/<dataType>]
# that control the grid/image output format
	out = ""
	for sym in [:id :gdal :driver]
		if (haskey(d, sym))
			if (sym == :gdal || sym == :driver)
				out = "=gd"
			else
				t = arg2str(d[sym])
				(length(t) != 2) && error(@sprintf("Format code MUST have 2 characters and not %s", t))
				out = "=" * t
			end
			break
		end
	end

	((val = hlp_desnany_str(d, [:scale])) != "")  && (out *= "+s" * val)
	((val = hlp_desnany_str(d, [:offset])) != "") && (out *= "+o" * val)
	((val = hlp_desnany_str(d, [:nan, :novalue, :invalid, :missing])) != "") && (out *= "+n" * val)
	if ((val = hlp_desnany_str(d, [:driver])) != "")
		out *= ":" * val
		((val = hlp_desnany_str(d, [:datatype])) != "") && (out *= "/" * val)
	end
	delete!(d, [:id, :gdal])
	return out
end

# -----------------------------------------------------------------------------------------------
function transpcmap!(I::GMTimage, toGMT::Bool=true)
	# So, the shit is in GMT when making plots it expects the colormap to be column-major (MEX inheritance)
	# but gdalwrite it expects it to be row-major. So we must do some transpose work here.
	# Not anymore (GMT6.3), now gdalwrite expects column-mjor. Shit.
	(ndims(I) != 2 || I.n_colors <= 1 || eltype(I) == UInt16) && return nothing 	# Nothing to do

	n_colors = I.n_colors
	(n_colors >= 2000) && (n_colors = Int(floor(n_colors / 1000)))
	if (toGMT)
		n_cols = Int(length(I.colormap) / n_colors)
		(I.n_colors < 2000 || n_cols == 4) && (I.n_colors *= 1000)	#  Because gmtwrite uses a trick to know if cmap is Mx2 or Mx4
	else
		(I.n_colors >= 2000) && (I.n_colors = div(I.n_colors, 1000))		# Revert the trick 
	end
	return nothing
end

#=
function ncd_read_ghrsst(; year::Int=0, month=nothing, day=nothing, doy=nothing, lon=nothing, lat=nothing)

	(doy === nothing && (month === nothing || day === nothing)) && error("Must specify at least the 'doy', OR 'month and day'")
	_year = (year == 0) ? Dates.year(now())-1 : year     # -1 because current year is not complete
	the_date = ""
	(doy !== nothing) && (the_date = replace(string(doy2date(doy, _year)), "-" => ""))
	(doy === nothing) && (the_date = @sprintf("%d%02d%02d", _year, month, day))
	#the_day = (day !== nothing) ? @sprintf("%03d", day) : @sprintf("%03d", Dates.month(doy2date(doy, _year)))
	the_doy = (doy !== nothing) ? @sprintf("%03d", doy) : @sprintf("%03d", Dates.day(doy2date(doy, _year)))

	#url = string("https://www.ncei.noaa.gov/thredds-ocean/dodsC/ghrsst/L4/GLOB/JPL/MUR/", _year, '/', the_doy, '/', the_date,"090000-JPL-L4_GHRSST-SSTfnd-MUR-GLOB-v02.0-fv04.1.nc")
	url = "https://www.ncei.noaa.gov/thredds-ocean/dodsC/ghrsst/L4/GLOB/JPL/MUR/2023/060/20230301090000-JPL-L4_GHRSST-SSTfnd-MUR-GLOB-v02.0-fv04.1.nc"

	#url = "https://opendap.earthdata.nasa.gov/providers/POCLOUD/collections/GHRSST%20Level%204%20MUR%20Global%20Foundation%20Sea%20Surface%20Temperature%20Analysis%20(v4.1)/granules/" * the_date * "090000-JPL-L4_GHRSST-SSTfnd-MUR-GLOB-v02.0-fv04.1"

	ds = NCDataset(url)
	lonr, latr = lon, lat
	ds_subset = NCDatasets.@select(ds["analysed_sst"], $lonr[1] <= lon <= $lonr[2] && $latr[1] <= lat <= $latr[2])

	ncvar = ds_subset["analysed_sst"]
	lon = ds_subset["lon"][:]
	lat = ds_subset["lat"][:]
	time = ds_subset["time"][1]
	SST = ncvar[:,:,1]

	return SST, lon, lat
end
=#


# --------------------------------------------------------------------------------------------------------
"""
    VF = read_obj(fname)::GMTfv

Read a Wavefront .obj file and return the result in a FaceVertices object.
"""
function read_obj(fname)
	# This functions became convoluted because we want to be able to read .obj files that may have
	# a different number of vertices per face. For example we may have a sphere made of quadrangles
	# and triangles to close the poles. We deal with these cases by storing the faces matices in a
	# vector that will have as many elements as there are different geometries. This way we workaround
	# the limitation that matrices must have the same number of columns, but we add complexity.
	count_v, count_f, vr, fr = 0, 0, 0, 0
	first, has_slash = true, false
	n_vert_vec = Int[]		# Vector to store the number of vertices per each face

	# Do a first round to find out how many vertices and faces there are as well as if indices are simple or with slashes
	fid = open(fname)
	iter = eachline(fid)
	for it in iter
		isempty(it) && continue
		if (it[1] == 'v' && it[2] == ' ') count_v += 1
		elseif (it[1] == 'f')
			first && (has_slash = contains(it, '/'); first = false)
			push!(n_vert_vec, length(split(it))-1)		# Store the number of vertices of this face
			count_f += 1
		end
	end
	close(fid)		# Don't know how to rewind 'iter', so close file and open it again.

	u = sort(unique(n_vert_vec))		# Number of faces geometries (tri, quad, etc) in growing order of vertices number
	n_geoms = length(u)
	off = minimum(n_vert_vec) - 1
	n_vert_vec .-= off					# Shift indices so they start at one and we can easily compute a histogram
	hst = zeros(Int, n_geoms)
	@inbounds for k = 1:numel(n_vert_vec)  hst[n_vert_vec[k]] += 1  end		# Micro histogram
	n_vert_vec .+= off
	F = Vector{Matrix{Int}}(undef, n_geoms)
	for k = 1:n_geoms
		F[k] = fill(0, hst[k], n_vert_vec[findfirst(n_vert_vec .== u[k])])	# Initialize each matrix of faces (onre for each geometry type)
	end

	ind_F = ones(Int, count_f)			# Indices of faces
	for k = 2:n_geoms
		ind_F[n_vert_vec .== u[k]] .= k	# For each face, we store the index of the corresponding geometry. That is we know which geometry it belongs to
	end
	count_F_rows = zeros(Int, n_geoms)

	V = Matrix{Float64}(undef, count_v, 3)
	fid = open(fname)
	iter = eachline(fid)
	for it in iter
		isempty(it) && continue
		line = split(it)
		if (line[1] == "v")
			vr += 1
			V[vr, 1], V[vr, 2], V[vr, 3] = parse(Float64, line[2]), parse(Float64, line[3]), parse(Float64, line[4])
		elseif (line[1] == "f")
			fr += 1
			i_t = ind_F[fr]
			count_F_rows[i_t] += 1		# 
			if (has_slash)				# Vertex with texture/normals coordinate indices
				for k = 1:n_vert_vec[fr]
					spli = split(line[k+1], "/")
					F[i_t][count_F_rows[i_t], k] = parse(Int, spli[1])
				end
			else						# simple vertex indices
				for k = 1:n_vert_vec[fr]
					F[i_t][count_F_rows[i_t], k] = parse(Int, line[k+1])
				end
			end
		end
	end
	close(fid)
	fv2fv(F, V)
end

# --------------------------------------------------------------------------------------------------------
"""
    write_obj(fname, FV::GMTfv)

Write a OBJ file. 
"""
function write_obj(fname::AbstractString, FV::GMTfv)
	fid = open(fname, write=true)

	for k = 1:size(FV.verts, 1)
		@printf(fid, "v %.12g %.12g %.12g\n", FV.verts[k,1], FV.verts[k,2], FV.verts[k,3])
	end
	for n = 1:numel(FV.faces)				# Number of face groups
		for m = 1:size(FV.faces[n], 1)		# Number of rows in this group
			println(fid, "f ", join(convert.(Int, FV.faces[n][m,:]), " "))
		end
	end
	close(fid)
end

# --------------------------------------------------------------------------------------------------------
"""
    write_stl(fname, D::Vector{<:GMTdataset}; binary=true, scale=1.0)

Write a STL file. 
"""
function write_stl(fname::AbstractString, D::Vector{<:GMTdataset}; binary::Bool=true, scale=1.0)
# Inspired in MeshIO stl.jl
	name = fileparts(fname)[2]
	fid = open(fname, write=true)

	if (binary)
		foreach(k -> write(fid, 0x00), 1:80)	# header (empty)
		write(fid, UInt32(length(D)))			# number of triangles
    	for k = 1:length(D)
			n = facenorm(D[k].data)
			foreach(j-> write(fid, Float32(n[j])), 1:3)
			for t = 1:3
				write(fid, Float32(D[k][t,1]), Float32(D[k][t,2]), Float32(D[k][t,3]*scale))
			end
			write(fid, 0x0000)		# write 16bit empty byte count
		end
	else
    	write(fid, "solid $name\n")
		for k = 1:length(D)
			n = facenorm(D[k].data)
			@printf fid "facet normal %.12g %.12g %.12g\n" n[1] n[2] n[3]
			write(fid,"\touter loop\n")
			@printf fid "\t\tvertex  %.12g %.12g %.12g\n" D[k][1,1] D[k][1,2] D[k][1,3]*scale
			@printf fid "\t\tvertex  %.12g %.12g %.12g\n" D[k][2,1] D[k][2,2] D[k][2,3]*scale
			@printf fid "\t\tvertex  %.12g %.12g %.12g\n" D[k][3,1] D[k][3,2] D[k][3,3]*scale
			write(fid,"\tendloop\n")
			write(fid,"endfacet\n")
		end
		write(fid,"endsolid $name\n")
	end
	close(fid)
end

function write_stl(fname::AbstractString, FV::GMTfv; binary::Bool=true, scale=1.0)
	@assert size(FV.faces[1],2) == 3 "Only triangulated bodies can be saved in STL format."
	name = fileparts(fname)[2]
	fid = open(fname, write=true)

	function hlp(FV, t, k, m)
		t[1,:] .= FV.verts[FV.faces[k][m,1],:]
		t[2,:] .= FV.verts[FV.faces[k][m,2],:]
		t[3,:] .= FV.verts[FV.faces[k][m,3],:]
		return t, facenorm(t)
	end

	t = zeros(3,3)
	if (binary)
		foreach(k -> write(fid, 0x00), 1:80)	# header (empty)
		write(fid, UInt32(sum(size.(FV.faces,1))))	# number of triangles
		for k = 1:numel(FV.faces)				# Number of face groups
			for m = 1:size(FV.faces[k], 1)		# Number of rows in this group
				t, n = hlp(FV, t, k, m)
				foreach(j-> write(fid, Float32(n[j])), 1:3)
				for c = 1:3
					write(fid, Float32(t[c,1]), Float32(t[c,2]), Float32(t[c,3]*scale))
				end
				write(fid, 0x0000)				# write 16bit empty byte count
			end
		end
	else
    	write(fid, "solid $name\n")
		for k = 1:numel(FV.faces)				# Number of face groups
			for m = 1:size(FV.faces[k], 1)		# Number of rows in this group
				t, n = hlp(FV, t, k, m)
				@printf(fid, "facet normal %.12g %.12g %.12g\n", n[1], n[2], n[3])
				write(fid,"\touter loop\n")
				@printf fid "\t\tvertex  %.12g %.12g %.12g\n" t[1,1] t[1,2] t[1,3]*scale
				@printf fid "\t\tvertex  %.12g %.12g %.12g\n" t[2,1] t[2,2] t[2,3]*scale
				@printf fid "\t\tvertex  %.12g %.12g %.12g\n" t[3,1] t[3,2] t[3,3]*scale
				write(fid,"\tendloop\nendfacet\n")
			end
		end
		write(fid,"endsolid $name\n")
	end
	close(fid)
end


# --------------------------------------------------------------------------------------------------------
Base.@kwdef mutable struct ModeleCarte
	fp::IOStream				# Concrete. With ::IO, loading LibGit2 (Revise does) invalidated gmtread() and so plot()
	ab::Int = 0
	ntete::Int = 0
	sens::Int = 0
	nx::Int = 0
	ny::Int = 0
	ntot::Int = 0
	jdebx::Int = 0
	jfinx::Int = 0
	ideby::Int = 0
	ifiny::Int = 0
	dx::Float64 = 0.0
	dy::Float64 = 0.0
	mx::Int = 0
	my::Int = 0
	indice::Float64 = 0.0
	xori::Float64 = 0.0
	yori::Float64 = 0.0
	xmin::Float64 = 0.0
	xmax::Float64 = 0.0
	ymin::Float64 = 0.0
	ymax::Float64 = 0.0
	az::Float64 = 0.0
	test::Float64 = 0.0
	alt::Float64 = 0.0
	dec::Float64 = 0.0
	dip::Float64 = 0.0
	format::Vector{UInt8} = zeros(UInt8, 20)
	projection::Vector{UInt8} = zeros(UInt8, 20)
	proj::Vector{UInt8} = zeros(UInt8, 5)
	syst::Vector{UInt8} = zeros(UInt8, 5)
	nsys::Float64 = 0.0
	lon0::Float64 = 0.0
	lat0::Float64 = 0.0
	f::Vector{Float32} = Float32[]
	#x::Vector{Float64} = Float64[]
	#y::Vector{Float64} = Float64[]
	#z::Vector{Float64} = Float64[]
	#s::Vector{Float64} = Float64[]
	#t::Vector{Float64} = Float64[]
	es::Int = 0
	sf::Int = 0
	ne::Int = 0
	nv::Int = 0
	kx::Int = 0
	zbase::Float64 = 0.0
	zmult::Float64 = 0.0
	label::Vector{UInt8} = zeros(UInt8, 48)
	mapno::Vector{UInt8} = zeros(UInt8, 16)
	iproj::Int = 0
	unitx::Int = 0
	unity::Int = 0
	unitz::Int = 0
	nvpts::Int = 0
	izmin::Float64 = 0.0
	izmax::Float64 = 0.0
	izmed::Float64 = 0.0
	izmea::Float64 = 0.0
	zvar::Float64 = 0.0
	prcs::Int = 0
	user::Vector{UInt8} = zeros(UInt8, 324)
end

# --------------------------------------------------------------------------------------------------------
"""
    G = readgeosoft(filename::String)::GMTgrid

Reads a GMT grid from a Geosoft binary file. French origin from an old Pascal Mouge C version. 
In those old times apparently the format specifications could be found in the Geosoft documentation, but not anymore.
"""
function readgeosoft(filename::String)::GMTgrid{Float32,2}
	fid = open(filename, "r")
	carte = ModeleCarte(fp=fid, ab=1)	# ab=1 means binary file. TODO: check if it is binary or ASCII. ASCII apprebtly starts with a #
	lectureEntete(carte)
	carte.f = Vector{Float32}(undef, carte.nx * carte.ny)
	lectureMatrice(carte, carte.ntete)
	close(fid)
	hdr = [carte.xori, carte.xori + (carte.nx - 1) * carte.dx, carte.yori, carte.yori + (carte.ny - 1) * carte.dy, carte.izmin, carte.izmax, 0.0, carte.dx, carte.dy]
	G = mat2grid(reshape(carte.f, (carte.nx, carte.ny)), hdr=hdr, is_transposed=true, layout="TRB")
	indnan = (G.z .<= carte.test)	# Have to use .<= instead of .== because of reported test value not accurate
	any(indnan) ? (G.z[indnan] .= NaN; G.hasnans = 2) : (G.hasnans = 1)
	if (hdr[5] == hdr[6] == 0.0)		# Damn file had absent zmin|max information in header
		mi, ma = extrema_nan(G.z); G.range[5] = mi; G.range[6] = ma
	end
	return G
end


"""lectureEntete(carte) — reads the header, returns nb of header lines read (nt)."""
function lectureEntete(carte::ModeleCarte)::Int
	#seekstart(carte.fp)

	carte.es = Int(read(carte.fp, Int32))
	carte.sf = Int(read(carte.fp, Int32))
	carte.ne = Int(read(carte.fp, Int32))
	carte.nv = Int(read(carte.fp, Int32))
	carte.kx = Int(read(carte.fp, Int32))

	if (carte.kx == -1)			carte.nx = carte.nv; carte.ny = carte.ne
	elseif (carte.kx == 1)		carte.nx = carte.ne; carte.ny = carte.nv
	elseif (carte.kx == -2)		carte.nx = carte.ne; carte.ny = carte.nv
	elseif (carte.kx == 2)		carte.nx = carte.nv; carte.ny = carte.ne
	end

	carte.dx = read(carte.fp, Float64)
	carte.dy = read(carte.fp, Float64)
	carte.xori = read(carte.fp, Float64)
	carte.yori = read(carte.fp, Float64)
	carte.az = read(carte.fp, Float64)
	carte.zbase = read(carte.fp, Float64)
	carte.zmult = read(carte.fp, Float64)

	carte.label[1:48] = read(carte.fp, 48)
	carte.mapno[1:16] = read(carte.fp, 16)

	carte.iproj = Int(read(carte.fp, Int32))
	carte.unitx = Int(read(carte.fp, Int32))
	carte.unity = Int(read(carte.fp, Int32))
	carte.unitz = Int(read(carte.fp, Int32))
	carte.nvpts = Int(read(carte.fp, Int32))

	carte.izmin = Float64(read(carte.fp, Float32))
	carte.izmax = Float64(read(carte.fp, Float32))
	carte.izmed = Float64(read(carte.fp, Float32))
	carte.izmea = Float64(read(carte.fp, Float32))

	carte.zvar = read(carte.fp, Float64)
	carte.prcs = Int(read(carte.fp, Int32))

	carte.user[1:324] = read(carte.fp, 324)

	carte.test = -1e32					# 8 bytes
	if (carte.es == 1)					# 1 byte
		# NOTE: source has `!carte->sf==0` i.e. (!sf)==0 <=> sf != 0 —
		# inverted vs. the sf comment ("0 unsigned;1 signed"); kept as-is.
		carte.test = (carte.sf != 0) ? 255.0 : -127.0
	elseif (carte.es == 2)				# 2 bytes
		carte.test = (carte.sf == 0) ? 65535.0 : -32767.0
	elseif (carte.es == 4)				# 4 bytes
		carte.test = (carte.sf == 0) ? 4294967295.0 : (carte.sf == 1) ? -2147483647.0 : (carte.sf == 2 || carte.sf == 3) ? -1e32 : -1e32
	end

	return 512
end


"""lectureMatrice(carte, nt) — nt = nb of header lines to skip (ASCII only)."""
function lectureMatrice(carte::ModeleCarte, nt::Int)
	if (carte.kx == 1)			# lignes, gauche a droite, bas en haut
		if !((carte.es == 4 && carte.sf == 2) || (carte.es == 1028 && carte.sf == 2))
			println("Invalid grid format (Floats (4 or 8 bytes) only)")
			@goto L2
		end
		if (carte.es == 4 && carte.sf == 2)
			@inbounds for i in carte.ny:-1:1, j in 1:carte.nx
				k = (i - 1) * carte.nx + j
				carte.f[k] = read(carte.fp, Float32)
			end
		else
			@inbounds for i in carte.ny:-1:1, j in 1:carte.nx
				k = (i - 1) * carte.nx + j
				carte.f[k] = Float32(read(carte.fp, Float64))
			end
		end
		return 1

	elseif (carte.kx == -1)		# colonnes, bas en haut, gauche a droite
		if !((carte.es == 4 && carte.sf == 2) || (carte.es == 1028 && carte.sf == 2))
			println("Invalid grid format (Floats (4 or 8 bytes) only)")
			@goto L2
		end
		if (carte.es == 4 && carte.sf == 2)
			@inbounds for j in 1:carte.nx, i in carte.ny:-1:1
				k = (i - 1) * carte.nx + j
				carte.f[k] = read(carte.fp, Float32)
			end
		else
			@inbounds for j in 1:carte.nx, i in carte.ny:-1:1
				k = (i - 1) * carte.nx + j
				carte.f[k] = Float32(read(carte.fp, Float64))
			end
		end
		return 1
	end
	# kx not in (1,-1) — falls off the end undefined, same as the C original

	@label L2
	println("### ERROR DETECTED WHILE READING A GEOSOFT GRID!")
	println(" KX = $(carte.kx)")
	println(" ES = $(carte.es)")
	println(" SF = $(carte.sf)")
	return 0
end
