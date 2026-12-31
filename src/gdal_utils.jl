"""
    O = gd2gmt(dataset; band::Int=0, bands=Vector{Int}(), sds::Int=0, pad::Int=0)

Convert a GDAL raster dataset into either a GMTgrid (if type is Int16 or Float) or a GMTimage type
Use `band` to select a single band of the dataset. When you know that the dataset contains several
bands of an image, use the kwarg `bands` with a vector the wished bands. By default it reads all
bands of the image or grid object.

When DATASET is a string it may contain the file name or the name of a subdataset. In former case
you can use the kwarg `sds` to selec the subdataset numerically. Alternatively, provide the full `sds` name.
For files with `sds` with a scale_factor (e.g. MODIS data), that scale is applyied automaticaly.

### Examples:
   G = gd2gmt("AQUA_MODIS.20210228.L3m.DAY.NSST.sst.4km.NRT.nc", sds=1);

Or

   G = gd2gmt("SUBDATASET_1_NAME=NETCDF:AQUA_MODIS.20210228.L3m.DAY.NSST.sst.4km.NRT.nc:sst");

Or

   G = gd2gmt("NETCDF:AQUA_MODIS.20210228.L3m.DAY.NSST.sst.4km.NRT.nc:sst");
"""
function gd2gmt(_dataset; band::Int=0, bands=Vector{Int}(), sds::Int=0, pad::Int=0, layout::String="", gridreg::Bool=true)::Union{GItype, GDtype}
	_gd2gmt(_dataset, band, bands, sds, pad, layout, gridreg)
end
Base.@nospecializeinfer function _gd2gmt(@nospecialize(_dataset), band::Int, bands::Vector{Int}, sds::Int, pad::Int, layout::String, gridreg::Bool)

	(isa(_dataset, GMTgrid) || isa(_dataset, GMTimage) || isGMTdataset(_dataset)) && return _dataset

	# For some bloody reason it would print annoying (& false?) warning messages. Have to use brute force
	Gdal.CPLPushErrorHandler(@cfunction(Gdal.CPLQuietErrorHandler, Cvoid, (UInt32, Cint, Cstring)))
	dataset, scale_factor, add_offset, got_fill_val, fill_val = gd2gmt_helper(_dataset, sds)
	Gdal.CPLPopErrorHandler();
	(!isa(_dataset, String) && _dataset.ptr == C_NULL) && error("NULL dataset sent in")

	#=
	zeragem(::Float64, ncol, nrow, nb)::Array{Float64,3} = zeros(Float64, ncol, nrow, nb)
	zeragem(::Float64, ncol, nrow)::Matrix{Float64}      = zeros(Float64, ncol, nrow)
	zeragem(::Float32, ncol, nrow, nb)::Array{Float32,3} = zeros(Float32, ncol, nrow, nb)
	zeragem(::Float32, ncol, nrow)::Matrix{Float32}      = zeros(Float32, ncol, nrow)
	zeragem(::Int32, ncol, nrow, nb)::Array{Int32,3} = zeros(Int32, ncol, nrow, nb)
	zeragem(::Int32, ncol, nrow)::Matrix{Int32}      = zeros(Int32, ncol, nrow)
	zeragem(::Int16, ncol, nrow, nb)::Array{Int16,3} = zeros(Int16, ncol, nrow, nb)
	zeragem(::Int16, ncol, nrow)::Matrix{Int16}      = zeros(Int16, ncol, nrow)
	zeragem(::UInt16, ncol, nrow, nb)::Array{UInt16,3} = zeros(UInt16, ncol, nrow, nb)
	zeragem(::UInt16, ncol, nrow)::Matrix{UInt16}      = zeros(UInt16, ncol, nrow)
	zeragem(::UInt8, ncol, nrow, nb)::Array{UInt8,3} = zeros(UInt8, ncol, nrow, nb)
	zeragem(::UInt8, ncol, nrow)::Matrix{UInt8}      = zeros(UInt8, ncol, nrow)
	zeragem(::Int8, ncol, nrow, nb)::Array{Int8,3} = zeros(Int8, ncol, nrow, nb)
	zeragem(::Int8, ncol, nrow)::Matrix{Int8}      = zeros(Int8, ncol, nrow)
	=#

	n_dsbands = Gdal.nraster(dataset)
	xSize, ySize, nBands = Gdal.width(dataset), Gdal.height(dataset), n_dsbands
	dType = Gdal.pixeltype(getband(dataset, 1))
	is_grid = (sizeof(dType) >= 4 || dType == Int16) ? true : false		# Simple (too simple?) heuristic
	in_bands = (!isempty(bands)) ? bands : ((band == 0) ? collect(1:n_dsbands) : [band])
	(maximum(in_bands) > n_dsbands) && error("One selected band is larger then number of bands in this dataset")
	ncol, nrow = xSize+2pad, ySize+2pad
	orig_is_UInt16 = (dType == UInt16)
	if ((scale_factor != 1 || add_offset != 0))
		!orig_is_UInt16 && (dType = Float32)	# Crazzy VIIRS data come in UInt16 AND scale factors. For them keep type ans store sc in header
		is_grid = true
	end
	mat = (dataset isa Gdal.AbstractRasterBand) ? zeros(dType, ncol, nrow) : zeros(dType, ncol, nrow, length(in_bands))
	n_colors = 0
	desc = String[]
	if (isa(dataset, Gdal.AbstractRasterBand))
		Gdal.rasterio!(dataset, mat, in_bands, 0, 0, xSize, ySize, Gdal.GF_Read, 0, 0, C_NULL, pad)
		colormap, n_colors = get_cpt_from_colortable(dataset)
		append!(desc, [Gdal.GDALGetDescription(dataset.ptr)])
	else
		ds = (isa(dataset, Gdal.RasterDataset)) ? dataset.ds : dataset
		Gdal.rasterio!(ds, mat, in_bands, 0, 0, xSize, ySize, Gdal.GF_Read, 0, 0, 0, C_NULL, pad)
		colormap, n_colors = get_cpt_from_colortable(ds)
		for bd in in_bands
			append!(desc, [Gdal.GDALGetDescription(Gdal.GDALGetRasterBand(ds.ptr, bd))])
		end
	end
	all(isempty.(desc)) && (desc = String[])

	(!isa(mat, Matrix) && size(mat,3) == 1) && (mat = reshape(mat, size(mat,1), size(mat,2)))	# Fck pain
	if (layout != "" && !startswith(layout, "TRB"))	# From GDAL it always come as a TR but not sure about the interleave
		if     (startswith(layout, "BR"))  #mat = reverse(mat, dims=1)		# Just flipUD. WTF is this wrong (the flip)?
		elseif (startswith(layout, "TC"))  mat = (size(mat,3) == 1) ? collect(mat') : permutedims(mat, [2,1,3])
		elseif (startswith(layout, "BC"))  mat = (size(mat,3) == 1) ? reverse(mat', dims=1) : reverse(permutedims(mat, [2,1,3]), dims=1)
		elseif (startswith(layout, "TR"))	# Let the TRP's pass silently
		else   @warn("Unsuported layout ($(layout)) change")
		end
		layout = layout[1:2] * "B"		# Till further knowledge, assume it's always Band interleaved
	end

	# If we found a scale_factor above, apply it
	((scale_factor != 1 || got_fill_val) && !orig_is_UInt16) &&
		(mat = gd2gmt_helper_scalefac(mat, scale_factor, add_offset, got_fill_val, fill_val))

	x_min, x_max, y_min, y_max, x_inc, y_inc = getregion(dataset, pad=pad, xSize=xSize, ySize=ySize, gridreg=gridreg, sds=sds)

	if !(eltype(mat) <: Complex)
		if (!got_fill_val || !isfinite(fill_val))
			z_min::Float64, z_max::Float64 = (is_grid) ? extrema_nan(mat) : extrema(mat)
		else
			z_min, z_max = extrema_nodataval(mat, fill_val)
		end
		isnan(z_min) && (z_min, z_max = extrema_nan(mat))	# Convoluted nc UInt16 layers with scalefactors can result in NaNs
	else
		z_min, z_max, z_im_min, z_im_max = extrema_im(mat)	# SHOULD DO THE SAME AS ABOVE
	end
	hdr = [x_min, x_max, y_min, y_max, z_min, z_max, Float64(!gridreg), x_inc, y_inc]
	prj = getproj(dataset)
	prjwkt = startswith(prj, "PROJCS") ? prj : ""
	(prj != "" && !startswith(prj, "+proj")) && (prj = toPROJ4(importWKT(prj)))
	(prj == "") && (prj = seek_wkt_in_gdalinfo(gdalinfo(dataset)))
	is_tp = (layout == "" || layout != "" && layout[2] == 'R')				# if == "" array is rowmajor and hence transposed
	vname, vvalues = "", Float64[]
	if (n_dsbands > 1 && ((meta = Gdal.getmetadata(dataset)) != String[]))	# For cubes, try to find the v coordinates
		if ((ind = findfirst(startswith.(meta, "NETCDF_DIM_EXTRA="))) !== nothing)
			vname = meta[ind][19:end-1]		# The variable name is wrapped in {}
			((ind = findfirst(',', vname)) !== nothing) && (vname = vname[ind+1:end])
			if ((ind = findfirst(startswith.(meta, "NETCDF_DIM_" * vname * "_VALUES="))) !== nothing)
				vvalues = parse.(Float64, split(meta[ind][length(vname)+21:end-1], ","))	# for ex: NETCDF_DIM_Depth_VALUES={
			end
		end
	end
	if (is_grid)
		#(eltype(mat) == Float64) && (mat = Float32.(mat))
		O = mat2grid(mat; reg=Int(!gridreg), hdr=hdr, v=vvalues, v_unit=vname, proj4=prj, wkt=prjwkt, names=desc, is_transposed=is_tp)
		O.layout = (layout == "") ? "TRB" : layout
		isa(mat, Matrix{<:Complex}) && (append!(O.range, [z_im_min, z_im_max]))	# Stick the imaginary part limits in the range
		if (orig_is_UInt16)
			got_fill_val && (O.nodata = fill_val)
			O.scale, O.offset = scale_factor, add_offset
			if (got_fill_val && O.nodata == typemax(UInt16))	# More shits, z_max here was computed to be O.nodata
				ma = UInt16(0)
				@inbounds for k in eachindex(mat) ma = ifelse(mat[k] != O.nodata, max(ma, mat[k]), ma)  end
				O.range[6] = ma
			end
		end
	else
		O = mat2img(mat; hdr=hdr, proj4=prj, wkt=prjwkt, noconv=true, names=desc, is_transposed=is_tp)
		got_fill_val && (O.nodata = fill_val)
		O.layout = (layout == "") ? (size(O, 3) == 4 ? "TRBA" : "TRBa") : (layout[end] != 'a' ? layout * "a" : layout)
		if (n_colors > 0)
			O.colormap = colormap;	O.n_colors = n_colors
			((nodata = Gdal.getnodatavalue(Gdal.getband(dataset))) !== nothing) && (O.nodata = nodata)
		end
	end
	O.inc[1], O.inc[2] = x_inc, y_inc		# Reset because if pad != 0 they were recomputed inside the mat2? funs
	O.pad = pad
	return O
end

# ---------------------------------------------------------------------------------------------------
function gd2gmt_helper_scalefac(mat::Array{<:Real}, scale_factor, add_offset, got_fill_val, fill_val)
	# Apply a scale + offset and/or replace the fill_val by NaNs
	(eltype(mat) <: Integer && isa(fill_val, AbstractFloat)) && return mat	# Sign that we are in that GDAL BUG
	(got_fill_val) && (nodata = isnodata(mat, fill_val))
	if (scale_factor != 1 || add_offset != 0)
		if (eltype(mat) <: Integer)
			mat = mat .* scale_factor .+ add_offset		# Also promotes (and pay) the array to float32
		else
			@inbounds for k = 1:lastindex(mat)  mat[k] = mat[k] * scale_factor + add_offset  end
		end
	end
	(got_fill_val) && (mat[nodata] .= NaN)
	mat
end

# ---------------------------------------------------------------------------------------------------
function gd2gmt_helper(input, sds; short::Bool=false)
	# Deal with datasets as file names. Extract SUBDATASETS if wished.
	# But `input` can also be gdal dataset, case in which the `sds` option will probably not work.
	# If SHORT == TRUE we only return the dataset and stop before calling 'gdalinfo'
	scale_factor, add_offset, got_fill_val, fill_val = Float32(1), Float32(0), false, Float32(0)
	if (sds > 0)					# Must fish the SUBDATASET name in in gdalinfo
		# Let's fish the SDS 1 name in: SUBDATASET_1_NAME=NETCDF:"AQUA_MODIS.20210228.L3m.DAY.NSST.sst.4km.NRT.nc":sst
		_info = gdalinfo(input)
		@assert _info !== nothing "Input has no information. Must be an error"
		info::String = _info			# Typed, otherwise loading LibGit2 (Revise does) invalidates the findall() below
		ind = findall("SUBDATASET_", info)
		nn = 0
		for k = 1:2:length(ind)
			ind2 = findfirst('_', info[ind[1][end]+1 : ind[1][end]+3])	# Allow for up to 999 SDSs
			n = tryparse(Int, info[ind[k][end]+1 : ind[k][end]+ind2[1]-1])
			if (n == sds)			# Ok, found it, but we still need to find the EOL
				ind3 = findfirst('\n', info[ind[k][1]:end])
				input = info[ind[k][1] : ind[k][1] + ind3[1]-2]
				nn = n
				break
			end
		end
		(nn == 0) && error("SUBDATASET $(sds) not found in " * string(input)::String)
	end
	if (isa(input, AbstractString))
		sds_name::String = trim_SUBDATASET_str(input)
		((dataset = Gdal.unsafe_read(sds_name)) == C_NULL) && error("\tGDAL failed to read " * sds_name * "\n")
	else
		dataset = input
	end

	short && return dataset, scale_factor, add_offset, got_fill_val, fill_val

	# Hmmm, check also for scale_factor, add_offset, _FillValue
	info = gdalinfo(dataset)
	@assert info !== nothing "\tGDAL failed to read " * (isa(input, AbstractString) ? sds_name : "input dataset\n")
	if (occursin("Metadata:", info))
		if ((ind = findlast("Scale:", info)) !== nothing)	# OK, found one
			# These guys come in the form: "Offset: 0,   Scale:1.999175765377e-05"
			ind2 = findfirst('\n', info[ind[1]:end])
			scale_factor = tryparse(Float32, info[ind[1]+6 : ind[1] + ind2[1]-2])
			add_offset = Float32(0)
			if ((ind = findfirst("Offset:", info)) !== nothing)
				ind2 = findfirst(',', info[ind[1]:end])
				add_offset = tryparse(Float32, info[ind[1]+7 : ind[1] + ind2[1]-2])
			end
		end
		fill_val, got_fill_val = get_FillValue(info)
	end
	return dataset, scale_factor, add_offset, got_fill_val, fill_val
end

# ---------------------------------------------------------------------------------------------------
function gd2gmt(geom::Gdal.AbstractGeometry, proj::String="")::Union{GMTdataset, Vector{<:GMTdataset}}
	# Convert a geometry into a GMTdataset/Vector{GMTdadaset}
	gmtype = Gdal.getgeomtype(geom)
	if (gmtype == wkbPolygon || gmtype == Gdal.wkbPolygon25D)		# getx() doesn't work for polygons
		geom = Gdal.getgeom(geom,0)
	elseif (gmtype == wkbMultiPolygon || gmtype == wkbMultiLineString || gmtype == Gdal.wkbGeometryCollection || gmtype == Gdal.wkbGeometryCollection25D)
		n_pts = Gdal.ngeom(geom)
		D = Vector{GMTdataset{Float64, 2}}(undef, n_pts)
		for k = 1:n_pts  D[k] = gd2gmt(Gdal.getgeom(geom,k-1), "")::GMTdataset  end
		(proj != "") && (D[1].proj4 = proj)
		set_dsBB!(D)				# Compute and set the BoundingBox's for this dataset
		return (length(D) == 1) ? D[1] : D
	elseif (gmtype == wkbMultiPoint)
		n_dim, n_pts = Gdal.getcoorddim(geom), Gdal.ngeom(geom)
		mat = Array{Float64,2}(undef, n_pts, n_dim)
		for k = 1:n_pts  mat[k,1] = Gdal.getx(Gdal.getgeom(geom,k-1), 0)  end
		for k = 1:n_pts  mat[k,2] = Gdal.gety(Gdal.getgeom(geom,k-1), 0)  end
		if (n_dim == 3)
			for k = 1:n_pts  mat[k,3] = Gdal.getz(Gdal.getgeom(geom,k-1), 0)  end
		end
		D = [GMTdataset(mat, Float64[], Float64[], DictSvS(), String[], String[], "", String[], proj, "", 0, Int(gmtype))]
		set_dsBB!(D)				# Compute and set the BoundingBox's for this dataset
		return (length(D) == 1) ? D[1] : D
	end

	n_dim, n_pts = Gdal.getcoorddim(geom), Gdal.ngeom(geom)
	(n_dim == 0) && return GMTdataset()		# Should warn too?
	n = (n_dim == 2) ? 2 : 3
	mat = Array{Float64,2}(undef, n_pts, n)
	for k = 1:n_pts  mat[k,1] = Gdal.getx(geom, k-1)  end
	for k = 1:n_pts  mat[k,2] = Gdal.gety(geom, k-1)  end
	if (n_dim == 3)
		for k = 1:n_pts  mat[k,3] = Gdal.getz(geom, k-1) end
	end
	D = [GMTdataset(mat, Float64[], Float64[], DictSvS(), String[], String[], "", String[], proj, "", 0, Int(gmtype))]
	set_dsBB!(D)				# Compute and set the BoundingBox's for this dataset
	return (length(D) == 1) ? D[1] : D
end
  
# ---------------------------------------------------------------------------------------------------
Base.@nospecializeinfer function gd2gmt(@nospecialize(dataset::Gdal.AbstractDataset), gridreg::Bool=true)
	# This method is for OGR formats only
	(Gdal.GDALGetRasterCount(dataset.ptr) >= 1) && return gd2gmt(dataset; pad=0, gridreg=gridreg)

	drv = get(POSTMAN[], "GDALdriver", "");	(drv != "") && delete!(POSTMAN[], "GDALdriver")
	(startswith(drv, "XLS") || drv == "CSV") && return helper_read_XLSCSV(dataset)

	min_area = (get(POSTMAN[], "min_polygon_area", "") != "") ? parse(Float64, POSTMAN[]["min_polygon_area"]) : 0.0
	max_area = (get(POSTMAN[], "max_polygon_area", "") != "") ? parse(Float64, POSTMAN[]["max_polygon_area"]) : 0.0
	p_isgeog = (get(POSTMAN[], "polygon_isgeog", "") != "") ? true : false
	D, ds, get_area = Vector{GMTdataset{Float64, 2}}(undef, Gdal.ngeom(dataset)), 1, false
	(get(POSTMAN[], "sort_polygons", "") != "") && (polyg_area = zeros(length(D));		get_area = true)
	proj = ""		# Fk local vars inside for 
	for k = 1:Gdal.nlayer(dataset)
		layer = getlayer(dataset, k-1)
		Gdal.resetreading!(layer)
		proj = ((p = getproj(layer)) != C_NULL) ? toPROJ4(p) : ""
		while ((feature = Gdal.nextfeature(layer)) !== nothing)
			n = Gdal.nfield(feature)
			attrib = DictSvS()
			#[attrib[Gdal.getname(Gdal.getfielddefn(feature, i))] = string(Gdal.getfield(feature, i)) for i = 0:n-1]
			for i = 0:n-1  
				attrib[Gdal.getname(Gdal.getfielddefn(feature, i))] = string(Gdal.getfield(feature, i))
			end

			for j = 0:Gdal.ngeom(feature)-1
				geom = Gdal.getgeom(feature, j)
				this_area = geomarea(geom)
				((min_area > 0.0 && this_area < min_area) || max_area > 0.0 && this_area > max_area) && continue
				_D::GDtype = gd2gmt(geom, proj)
				gt = Gdal.getgeomtype(geom)
				get_area && (polyg_area[ds] = geomarea(geom))	# This area will NOT be what is expected if geom is known to be geog
				# Maybe when nlayers > 1 or other cases, starting allocated size is not enough
				len_D = isa(_D, GMTdataset) ? 1 : length(_D)
				(len_D + ds >= length(D)) && append!(D, Vector{GMTdataset{Float64, 2}}(undef, round(Int, 0.5 * length(D))))
				if isa(_D, GMTdataset)
					D[ds] = _D
					D[ds].geom = gt
					(!isempty(attrib)) && (D[ds].attrib = attrib)
					ds += 1
				else
					for d in _D
						D[ds] = d
						D[ds].geom = gt
						(!isempty(attrib)) && (D[ds].attrib = attrib)
						ds += 1
					end
				end
			end
		end
	end
	(isempty(D)) && (@warn("This dataset has no geometry data. Result is empty."); return D)
	(length(D) != ds-1) && (D = deleteat!(D,ds:length(D)))
	D[1].colnames = startswith(proj, "+proj=longlat") ? ["lon","lat", ["z$i" for i=1:size(D[1].data,2)-2]...] :
	                ["x","y", ["z$i" for i=1:size(D[1].data,2)-2]...]	
	set_dsBB!(D, false)					# Compute and set the global BoundingBox for this dataset
	if (get(POSTMAN[], "polygonize", "") != "") && isapprox(D[1].ds_bbox, D[end].bbox)	# Last one is often an error (the whole area)
		pop!(D)
		delete!(POSTMAN[], "polygonize")
		ds -= 1
	end
	if (get(POSTMAN[], "sort_polygons", "") != "")		# polygonize requested that the polygons go out in growing order
		(polyg_area = deleteat!(polyg_area, ds:length(polyg_area)))
		if (isempty(polyg_area))
			delete!(POSTMAN[], "sort_polygons");	delete!(POSTMAN[], "simplify")
			return GMTdataset()
		end

		ind = sortperm(polyg_area, rev=true)
		isapprox(D[1].ds_bbox, D[ind[1]].bbox) && (popat!(ind, 1))	# Some times the almost full area polygon was not cought yet.
		n_polys = length(ind)
		if (n_polys == 0)
			delete!(POSTMAN[], "sort_polygons");	delete!(POSTMAN[], "simplify")
			return GMTdataset()
		end

		colnames = D[1].colnames
		D = D[ind]
		set_dsBB!(D, false)				# Recompute the global BoundingBox because we changed the order
		D[1].colnames = colnames
		n_polys = length(D)
		att_area_name = "area_cart"
		if (p_isgeog)					# Can't rely on info stored in D at this time
			m_per_deg = 2pi * 6371000 / 360;	m_per_deg_2 = m_per_deg^2
			att_area_name = "area_m2"
			for k = 1:n_polys
				polyg_area[k] = round(polyg_area[k] * m_per_deg_2 * (cosd((D[k].bbox[3] + D[k].bbox[4])/2)), digits=2)
			end
			(maximum(polyg_area) > 100000) && (polyg_area ./= 1e6; att_area_name = "area_km2")	# If large, convert to km^2
		end
		for k = 1:n_polys  D[k].attrib[att_area_name] = string(polyg_area[ind[k]])  end
		delete!(POSTMAN[], "sort_polygons")
	end
	if ((tol = get(POSTMAN[], "simplify", "")) != "")		# The caller requested a line simplification step
		D = gmtsimplify(D, T=tol, f = p_isgeog ? "g" : "c")
		delete!(POSTMAN[], "simplify")					# Used, so clean it.
	end
	return (length(D) == 1) ? D[1] : D
end

# -------------------------------------------------------------------------------------------------------------
# This function is made apart because XLS and CSVs have geometries and the calling function, as is,
# would not be able to extract the data from the 'dataset'
Base.@nospecializeinfer function helper_read_XLSCSV(@nospecialize(dataset))::GDtype
	if (get(POSTMAN[], "meteostat", "") != "")
		delete!(POSTMAN[], "meteostat")
		return read_meteostat(dataset)
	end

	n_layers = Gdal.nlayer(dataset)
	D = Vector{GMTdataset{Float64, 2}}(undef, n_layers)
	local inds_r, inds_s					# n^inf Fck. If I don't do this here errors are completly non-sensical.
	for n_layer = 1:n_layers
		layer = getlayer(dataset, n_layer-1)
		Gdal.resetreading!(layer)
		n_features = Gdal.nfeature(layer)
		n = 0								# Counter of elements in a 'feature'
		local mat, text_col, colnames		# F., f.
		for f in layer						# 'f' is a 'feature'
			if ((n += 1) == 1)
				nf = Gdal.nfield(f)
				c = zeros(Bool, nf)
				for k = 1:Gdal.nfield(f)  c[k] = (Gdal.gettype(Gdal.getfielddefn(f, k-1)) == 0x00000004)  end
				colnames = [Gdal.getname(Gdal.getfielddefn(f, i)) for i = 0:nf-1]
				inds_r, inds_s = findall(.!c), findall(c)	# Indices of the columns with numeric and string fields
				mat = Matrix{Float64}(undef, n_features, length(inds_r))
				text_col = (!isempty(inds_s)) ? Vector{String}(undef, n_features) : String[]
			end
			for k = 1:numel(inds_r)
				#mat[n, k] = get(Gdal._FETCHFIELD, Gdal.gettype(Gdal.getfielddefn(f, inds_r[k]-1)), Gdal.getdefault)(f,inds_r[k]-1)
				mat[n, k] = Gdal.getfield(f, inds_r[k]-1)
			end
			if !isempty(inds_s)
				text_col[n] = Gdal.getfield(f, inds_s[1]-1)
				for k = 2:numel(inds_s)
					text_col[n] *= " | " * Gdal.getfield(f, inds_s[k]-1)
					colnames[inds_s[1]] *= "|" * colnames[inds_s[k]]		# Concatenate all text column names (we have only 1 text column)
				end
			end
		end
		D[n_layer] = GMTdataset(mat, text_col)
		D[n_layer].colnames = [colnames[inds_r]; colnames[inds_s[1]]]
	end
	set_dsBB!(D)
	return (length(D) == 1) ? D[1] : D
end

# ---------------------------------------------------------------------------------------------------
function read_meteostat(dataset::Gdal.AbstractDataset)::GDtype
	# Read Meteostat (remote) gzipped data files. We use the knowledge that first column is date.
	layer = getlayer(dataset, 0)
	Gdal.resetreading!(layer)
	n_features = Gdal.nfeature(layer)
	nf = Gdal.nfield(layer)					# N fields
	
	(nf == 16) && return read_meteostat_stations(layer, n_features)		# The Stations file has 16 fields

	start = (nf == 13) ? 3 : 2				# Next field after time
	is_hourly = (nf == 13) ? true : false	# If 13 fields, we have a date and a hour field
	mat = Matrix{Float64}(undef, n_features, nf - is_hourly)
	n = 0									# Counter of elements in a 'feature'
	for f in layer							# 'f' is a 'feature'
		n += 1
		mat[n,1] = datetime2unix(DateTime(Gdal.getfield(f, 0)))		# The first field is always the date
		t = tryparse(Float64, Gdal.getfield(f, 1))
		c = (t !== nothing) ? t : NaN		# May happen in many stations
		is_hourly ? mat[n,1] += c*3600.0 : mat[n,2] = c
		for k = start:nf
			t = tryparse(Float64, Gdal.getfield(f, k-1))
			mat[n, k - is_hourly] = (t !== nothing) ? t : NaN
		end
	end
	cnames = (nf == 13) ? ["Time", "temp", "dwpt", "rhum", "prcp", "snow", "wdir", "wspd", "wpgt", "pres", "tsun", "coco"] :
	                      ["Time", "tavg", "tmin", "tmax", "prcp", "snow", "wdir", "wspd", "wpgt", "pres", "tsun"]
	D = mat2ds(mat, colnames=cnames)
	settimecol!(D, 1)		# Set the time column to be the first one
	return D
end

# ---------------------------------------------------------------------------------------------------
function read_meteostat_stations(layer, n_features::Int)::GDtype
	# Read the stations.csv.gz file from Meteostat.
	mat = Matrix{Float64}(undef, n_features, 9)		# lon, lat, elev and 6 times
	IDs = Vector{String}(undef, n_features)
	name = Vector{String}(undef, n_features)
	country = Vector{String}(undef, n_features)
	region = Vector{String}(undef, n_features)
	icao = Vector{String}(undef, n_features)
	TZ = Vector{String}(undef, n_features)
	n = 0											# Counter of elements in a 'feature'
	for f in layer									# 'f' is a 'feature'
		mat[n+=1,1] = parse(Float64, Gdal.getfield(f, 7))	# Lon
		mat[n,2] = parse(Float64, Gdal.getfield(f, 6))		# Lat
		mat[n,3] = parse(Float64, Gdal.getfield(f, 8))		# Elev
		for k = 10:13
			mat[n, k - 6] = ((t = Gdal.getfield(f, k)) != "") ? datetime2unix(DateTime(t)) : -62167219200.	# UNIXEPOCH + 365*24*3600
		end
		for k = 14:15
			mat[n, k - 6] = ((t = Gdal.getfield(f, k)) != "") ? datetime2unix(DateTime(Date(t))) : -62167219200
		end

		IDs[n] = Gdal.getfield(f, 0);		name[n] = Gdal.getfield(f, 1);		country[n] = Gdal.getfield(f, 2)
		region[n] = Gdal.getfield(f, 3);	icao[n] = Gdal.getfield(f, 5);		TZ[n] = Gdal.getfield(f, 9)
	end
	cnames = ["lon", "lat", "elev", "hour_start", "hour_end", "day_start", "day_end", "month_start", "month_end"]
	D = mat2ds(mat, colnames=cnames)
	settimecol!(D, [4,5,6,7,8,9])		# Set the time columns
	D.attrib["DateOnly"] = "y"			# Special attribute that tells pretty tables that time columns are date only.
	D.attrib["ID"] = IDs
	D.attrib["Name"] = name
	D.attrib["Country"] = country
	D.attrib["Region"] = region
	D.attrib["icao"] = icao
	D.attrib["TZ"] = TZ
	D.attrib["att_order"] = "ID,Name,Country,TZ,Region,icao"	# Order of the attributes in the table (because Dics are unordered)
	return D
end

# ---------------------------------------------------------------------------------------------------
getregion(GI::GItype)::Vector{Float64} = GI.range[1:6]
getregion(GD::GDtype)::Vector{Float64} = return isa(GD, Vector) ? GD[1].ds_bbox : GD.ds_bbox
"""
    x_min, x_max, y_min, y_max, x_inc_or_z_min, y_inc_or_z_max = getregion(dataset; gridreg=false, sds=0, GMT=false)

Inquire the region extents of a file or GMTgrid, GMTimage, GMTdataset or GDAL dataset.

Options `gridreg` and `sds` are only for GDAL datasets. When `input` is a string (a file name) the
default is to use GDAL and the region comes in 'pixel registration' by default. Use `gridreg=true` to
force 'grid registration'. Still for `input` as string, use `GMT=true` to force the result to be given
by `grdinfo`. An unfortunate consequence of using either GMT or GDAL to inquire a file/object is that the
5th and 6th outputs (only 4 when `input` is a GMTdataset) have different contents. It will be either
`x_inc, y_inc` when reading with GDAL, and `z_min, z_max` when reading with GMT.
"""
function getregion(input; pad=0, xSize=0, ySize=0, gridreg::Bool=false, sds::Int=0, GMT=false)::NTuple{6, Float64}
	_getregion(input, Int(pad), Int(xSize), Int(ySize), gridreg==1, sds, GMT==1)
end
Base.@nospecializeinfer function _getregion(@nospecialize(input), pad::Int, xSize::Int, ySize::Int, gridreg::Bool, sds::Int, GMT::Bool)::NTuple{6, Float64}
	(GMT && isa(input, String)) && return vec(gmt_grdinfo_C(input).data)
	dataset = gd2gmt_helper(input, sds; short=true)[1]
	(xSize == 0) && (xSize = Gdal.width(dataset))
	(ySize == 0) && (ySize = Gdal.height(dataset))
	local gt
	try
		gt = getgeotransform(dataset)
	catch
		try
			x, y = coords_resque(dataset)				# Try luck in fishing the coordinates
			gt = [x[1], (x[2] - x[1]) / (length(x)-1), 0.0, y[1], 0.0, (y[2] - y[1]) / (length(y)-1)]
		catch
			gt = [0.5, 1.0, 0.0, ySize+0.5, 0.0, 1.0]	# Resort to no coords
		end
	end

	x_inc, y_inc = gt[2], abs(gt[6])
	x_min, y_max = gt[1], gt[4]
	(gridreg) && (x_min += x_inc/2;	 y_max -= y_inc/2)	# Maitain the GMT default that grids are gridline reg.
	x_max = x_min + (xSize - 1*gridreg - 2pad) * x_inc
	y_min = y_max - (ySize - 1*gridreg - 2pad) * y_inc
	return x_min, x_max, y_min, y_max, x_inc, y_inc
end

# ---------------------------------------------------------------------------------------------------
"""
	opr_R = getR(X, full::Bool=false)::String

Return a string with the -R option made up of the region of 'X'.

`X` is a GMTimage, GMTgrid or GMTdataset(s). The `full` flag adds the " -R" prefix.
"""
function getR(X, full::Bool=false)::String
	x_min, x_max, y_min, y_max = getregion(X)
	pre = full ? " -R" : ""
	@sprintf("%s%f/%f/%f/%f", pre, x_min, x_max, y_min, y_max)
end

# ---------------------------------------------------------------------------------------------------
function coords_resque(dataset)
	# We come here when GDAL stuburnly finds a netcdf file indign and ignores its coordinates
	# and does not assign it a geotransform. In such case we try to fish the coordinates from
	# info obtained by gdalinfo.
	# Shit is that here file name is lost (it's = /vsimem/tmp) so we must use a copy save in a global.
	info = gdalinfo(POSTMAN[]["nc_name"])		# We have saved the netcdf name in the POSTMAN dict
	delete!(POSTMAN[], "nc_name")				# Clean it

	ind = findfirst("Files: ", info)[end]
	k = ind + 1
	while (info[k+=1] != '\n') end
	fname = info[ind+1:k-1]
	
	ind = findfirst("_CoordinateAxes=", info)[end]
	k = ind + 1
	while (info[k+=1] != '\n') end
	coords_str = info[ind+1:k-1]		# This can be for example "time depth lat lon"
	spli = split(coords_str)
	
	x = Gdal.read(Gdal.read("NETCDF:" * "\"" * fname * "\":" * spli[end]))
	y = Gdal.read(Gdal.read("NETCDF:" * "\"" * fname * "\":" * spli[end-1]))
	return x, y
end

# ---------------------------------------------------------------------------------------------------
function get_cpt_from_colortable(dataset)
	# Extract the color info from a GDAL colortable and put it in a row vector for GMTimage.colormap
	band = (!isa(dataset, Gdal.AbstractRasterBand)) ? Gdal.getband(dataset) : dataset
	ct = Gdal.getcolortable(band)
	(ct.ptr == C_NULL) && return Vector{Int32}(), 0
	n_colors = Gdal.ncolorentry(ct)
	cmap, n = fill(Int32(255), 4 * 256), 0
	for k = 0:n_colors-1
		c = Gdal.getcolorentry(ct, k)
		#cmap[n+=1] = c.c1;	cmap[n+=1] = c.c2;	cmap[n+=1] = c.c3;	cmap[n+=1] = c.c4	# Row-wise
		cmap[n+=1] = c.c1;	cmap[n+256] = c.c2;	cmap[n+512] = c.c3;	cmap[n+768] = c.c4	# Col-wise
	end
	return cmap, 256		# The stride of 'cmap' (always 256 entries), which is how n_colors is used to index it
end

# ---------------------------------------------------------------------------------------------------
function trim_SUBDATASET_str(sds::String)
	# If present, trim the initial "SUBDATASET_X_NAME=" from a subdataset string name
	ind = 0
	(startswith(sds, "SUBDATASET_") && (ind = findfirst('=', sds)) === nothing) && error("Badly formed SUBDATASET string")
	return sds[ind+1:end]
end

# ---------------------------------------------------------------------------------------------------
function get_FillValue(str::String)
	# Search for a _FillValue in str. Return it if found or NaN otherwise. We use the second return
	# value to tell between a true NaN as _FillValue and one that's only use for type stability
	((ind = findfirst("_FillValue=", str)) === nothing) && return NaN, false
	ind2 = findfirst('\n', str[ind[1]:end])
	fill_val = (ind2 !== nothing) ? tryparse(Float32, str[ind[1]+11 : ind[1] + ind2[1]-2]) : tryparse(Float32, str[ind[1]+11:end])
	fill_val === nothing && (startswith(str[ind[1]+11:end], "-nan") || startswith(str[ind[1]+11:end], "nan")) && (fill_val = NaN32)
	return fill_val, true
end

# ---------------------------------------------------------------------------------------------------
function seek_wkt_in_gdalinfo(info::String)
	# Seek for a SRS string in gdalinfo info. Seems that files can have no explicit projinfo but still
	# expose them with gdalinfo.
	((ind = findfirst("SRS=GEO", info)) === nothing) && return ""
	ind2 = findfirst('\n', view(info, ind[5]:length(info)))		# Find next EOL
	proj4 = toPROJ4(importWKT(info[ind[5] : ind[5]+ind2[1]-2]))
end

# ---------------------------------------------------------------------------------------------------
"""
    ds = gmt2gd(GI)

Create GDAL dataset from the contents of GI that can be either a Grid or an Image

    ds = gmt2gd(D, save="", geometry="")

Create GDAL dataset from the contents of D, which can be a GMTdataset, a vector of GMTdataset ir a MxN array.
The `save` keyword instructs GDAL to save the contents as an OGR file. Format is determined by file estension.
`geometry` can be a string with "polygon", where file will be converted to polygon/multipolygon depending
on `D` is a single or a multi-segment object, or "point" to convert to a multipoint geometry.
"""
function gmt2gd(GI)
	# A difficulty we have here is the GI's memory layout. The problem is that to pass GI objects to GMT
	# it doesn't really matter the shape of the array, as long as the "layout" field is correct. But to pass
	# data into GDAL, the array *realy* needs to be row major and with the rows as columns when seen from
	# Julia show methods. A further problem is that if we use 'GI = gmtread("file", layout="TRB")', GI's
	# array still has a visible mem layout equal to a column major array. As an example of this, see:
	# gmtwrite("z.grd", mat2grid(reshape(1:20, 4,5))); Gr = gmtread("z.grd", layout="TRB"); Gc = gmtread("z.grd");
	# Now both Gr.z and Gc.z are 4x5 matrices, but Gr can't be passed as is to 'gmt2gd(...)' because its
	# memory layout is wrong when seen from the GDAL wrapper functions. To disambiguate this, we are not
	# relying in 'size(GI)' but on the length of the x,y coordinates vectors, that are assumed to always be correct. 
	#
	# This function has to make a data copy whem the data memory layout is not row major.
	#
	# The layout is resolved in ONE place: 'gmt2gd_view' below, which describes the array to GDAL with
	# byte strides (that is what a layout IS) and therefore reads any of them where it lies. So the copy
	# made here is GDAL copying from that view, not a second reading of the layout string by hand — the
	# hand-written transposes/reshapes further down are only the fallback for an array that cannot be
	# handed over as a pointer (a reshape/view, an element type GDAL has no raster for).
	if ((dsv = _gmt2gd_view(GI)) !== nothing)
		ds = GC.@preserve GI Gdal.copy(dsv, driver=getdriver("MEM"), filename="")
		gmt2gd_meta!(ds, GI)		# band descriptions are not part of what CreateCopy carries over
		return ds
	end

	width, height = (GI.layout != "" && GI.layout[2] == 'C') ? (size(GI,2), size(GI,1)) : (length(GI.x), length(GI.y)) .- GI.registration
	n_dims = ndims(GI)
	ds = Gdal.create("", driver=getdriver("MEM"), width=width, height=height, nbands=size(GI,3), dtype=eltype(GI[1]))
	if (isa(GI, GMTgrid))
		if (GI.layout != "" && GI.layout[2] == 'C')
			if (n_dims == 2)
				indata = (GI.layout[1] == 'B') ? collect(reverse(GI.z, dims=1)') : collect(GI.z')
			else
				indata = (GI.layout[1] == 'B') ? collect(permutedims(reverse(GI.z, dims=1), (2, 1, 3))) : collect(permutedims(GI.z,(2, 1, 3)))
			end
		else
			if (GI.layout != "" && GI.layout[2] == 'R')		# Here we may need to reshape the GI array to fit GDAL needs.
				indata = (height != size(GI, 1)) ? (n_dims == 2) ? reshape(GI.z, width, height) : reshape(GI.z, width, height, size(GI,3)) : reshape(GI.z, width, height, size(GI,3))
			else
				indata = GI.z
			end
		end
		Gdal.write!(ds, indata, (n_dims == 3) ? Cint.(collect(1:size(GI,3))) : 1)
	elseif (isa(GI, GMTimage))
		if (GI.layout != "" && GI.layout[2] == 'C')
			if (n_dims == 2)
				indata = (GI.layout[1] == 'B') ? collect(reverse(GI.image, dims=1)') : collect(GI.image')
			else
				indata = (GI.layout[1] == 'B') ? collect(permutedims(reverse(GI.image, dims=1), (2, 1, 3))) : collect(permutedims(GI.image,(2, 1, 3)))
			end
		else
			if (GI.layout != "" && GI.layout[2] == 'R')
				indata = (n_dims == 2) ? reshape(GI.image, width, height) : reshape(GI.image, width, height, size(GI,3))
			else
				indata = GI.image
			end
		end
		Gdal.write!(ds, indata, (n_dims == 3) ? Cint.(collect(1:size(GI,3))) : 1)
	end

	gmt2gd_meta!(ds, GI)
	return ds
end

# Everything about a GI that is NOT the pixels: band descriptions, the image colour table and its
# nodata, the geotransform and the projection. Set on the dataset by whoever built it — the copying
# 'gmt2gd' and the no-copy 'gmt2gd_view' below — so a dataset made from a GI always describes it the
# same way, whichever road it took.
function gmt2gd_meta!(ds, GI)
	if (isa(GI, GMTimage) && GI.n_colors > 0)
		ct = Gdal.createcolortable(UInt32(1))	# RGB
		nc1,nc2,nc3 = GI.n_colors, 2*GI.n_colors, 3*GI.n_colors
		for k = 1:GI.n_colors
			c1, c2, c3, c4 = GI.colormap[k],GI.colormap[k+nc1],GI.colormap[k+nc2],GI.colormap[k+nc3]
			Gdal.setcolorentry!(ct, k-1, Gdal.GDALColorEntry(c1,c2,c3,c4));
		end
		Gdal.setcolortable!(Gdal.getband(ds), ct)
		(!isnan(GI.nodata)) && (Gdal.setnodatavalue!(Gdal.getband(ds), GI.nodata))
	end

	if (!isempty(GI.names))			# Set bands description
		[Gdal.GDALSetDescription(Gdal.GDALGetRasterBand(ds.ptr, k), GI.names[k]) for k = 1:min(size(GI,3), length(GI.names))]
	end

	x_min, y_max = GI.range[1], GI.range[4]
	(GI.registration == 0) && (x_min -= GI.inc[1]/2;  y_max += GI.inc[2]/2)
	setgeotransform!(ds, [x_min, GI.inc[1], 0.0, y_max, 0.0, -GI.inc[2]])
	# GMT sets proj4 = "+xy" in the images that it creates from Cartesian data. That's not a PROJ string, it means no projection.
	if     (GI.wkt != "")    setproj!(ds, GI.wkt)
	elseif (GI.proj4 != "" && GI.proj4 != "+xy")  setproj!(ds, toWKT(importPROJ4(GI.proj4), true))
	end
	return ds
end

"""
    ds = gmt2gd_view(GI)

GDAL dataset over the array of `GI` (a `GMTgrid` or `GMTimage`) WITHOUT copying it: the MEM driver
is handed the array's own pointer plus the pixel/line/band strides that describe the GI's memory
layout, so a 4 GB grid costs nothing to look at. Use it for operations that only READ (`gdalinfo`);
anything that writes into the dataset writes into `GI` itself.

The dataset is only valid while `GI` is alive — keep it under a `GC.@preserve GI`. Layouts (or
element types) that cannot be described by constant strides fall back to `gmt2gd`, which copies.
"""
gmt2gd_view(GI) = (ds = _gmt2gd_view(GI)) === nothing ? gmt2gd(GI) : ds

# The view itself, or `nothing` when this GI cannot be described to GDAL by strides. Separate from
# the function above because 'gmt2gd' asks for it too, and a fallback that called gmt2gd back would
# recurse.
function _gmt2gd_view(GI)
	mat = isa(GI, GMTgrid) ? GI.z : GI.image
	isa(mat, Array) || return nothing				# a view/reshape has no buffer of its own to hand over
	haskey(Gdal._GDALTYPE, eltype(mat)) || return nothing	# a type GDAL has no raster for
	sz  = sizeof(eltype(mat))
	lay = (GI.layout == "") ? "BCB" : GI.layout		# GMT's own default: column major, south first
	nb  = size(GI, 3)
	nx, ny = (lay[2] == 'C') ? (size(mat,2), size(mat,1)) : (length(GI.x), length(GI.y)) .- GI.registration
	(length(mat) == nx * ny * nb) || return nothing	# not the shape we just described: take the safe road
	if (lay[2] == 'C')								# column major: x is the SLOW axis
		pixoff, lineoff, bandoff = ny*sz, sz, nx*ny*sz
	elseif (length(lay) >= 3 && lay[3] == 'P')		# row major, pixel interleaved (RGB images)
		pixoff, lineoff, bandoff = nb*sz, nx*nb*sz, sz
	else											# row major, band planar
		pixoff, lineoff, bandoff = sz, nx*sz, nx*ny*sz
	end
	# GDAL counts lines from the NORTH. A south-first array ('B') is therefore read from its LAST row
	# backwards, with a negative line stride — which is what keeps this a view instead of a flip.
	ptr = pointer(mat)
	if (lay[1] == 'B')
		ptr += (ny - 1) * lineoff
		lineoff = -lineoff
	end
	ds = Gdal.create(getdriver("MEM"); filename="", width=nx, height=ny, nbands=0, dtype=eltype(mat))
	(ds === nothing || ds.ptr == C_NULL) && return nothing
	for k = 1:nb			# one band at a time, each pointed at its own slice of the SAME array
		(mem_addband!(ds, eltype(mat), ptr + (k-1)*bandoff, pixoff, lineoff) == 0) || return nothing
	end
	gmt2gd_meta!(ds, GI)
	return ds
end

# Add one band to a MEM dataset that READS the memory at `ptr` with the given strides (in bytes),
# instead of allocating a buffer of its own. Returns GDAL's CPLErr (0 = fine).
function mem_addband!(ds, T::DataType, ptr::Ptr, pixoff::Integer, lineoff::Integer)
	opts = ["DATAPOINTER=0x" * string(UInt(ptr), base=16),
	        "PIXELOFFSET=" * string(pixoff), "LINEOFFSET=" * string(lineoff)]
	bufs = [Base.cconvert(Cstring, o) for o in opts]
	strs = Cstring[Base.unsafe_convert(Cstring, b) for b in bufs]
	push!(strs, Cstring(C_NULL))				# GDAL's string lists are NULL terminated
	return GC.@preserve opts bufs strs Gdal.GDALAddBand(ds.ptr, Gdal._GDALTYPE[T], strs)
end

"""
    gdalinfo(GI::GItype, opts=String[])

The GDAL report of a `GMTgrid` or `GMTimage` held in memory. The array is NOT copied — the dataset
GDAL reads is a view over the GI's own memory (`gmt2gd_view`), so reporting on a huge grid costs no
more than reporting on a small one.
"""
function Gdal.gdalinfo(GI::GItype, opts=String[])
	_opts = isa(opts, AbstractString) ? Gdal.gdal_opts2vec(opts) : opts
	GC.@preserve GI begin
		return Gdal.gdalinfo(gmt2gd_view(GI), _opts)
	end
end

# ---------------------------------------------------------------------------------------------------
gmt2gd(D::Array{<:Real,2}; save::String="", geometry::String="") = gmt2gd(mat2ds(D); save=save, geometry=geometry)
gmt2gd(D::GMTdataset; save::String="", geometry::String="") = gmt2gd([D]; save=save, geometry=geometry)
function gmt2gd(D::Vector{<:GMTdataset}; save::String="", geometry::String="")
	# ...
	n_cols = size(D[1].data, 2)
	(n_cols < 2) && error("GMTdataset must have at least 2 columns")

	geometry = lowercase(geometry)
	ismulti  = (length(D) > 1) || ((D[1].geom == wkbPoint || D[1].geom == wkbPointZ) && size(D[1].data, 1) > 1)
	ispolyg  = occursin("poly", geometry);
	isline   = occursin("line", geometry);
	ispoint  = occursin("point", geometry);
	(geometry != "" && !isline && !ispoint && !ispolyg) && error("Geometry $(geometry) not yet implemented")
	if (D[1].geom == 0 && !isline && !ispoint && !ispolyg)	# If all multi-segments are closed create a Polygon/MultiPolygon
		ispolyg = true
		if (n_cols == 2)
			for k = 1:length(D)
				((D[k].data[1,1] != D[k].data[end,1]) || (D[k].data[1,2] != D[k].data[end,2])) && (ispolyg = false; break)
			end
		else
			for k = 1:length(D)
				((D[k].data[1,1] != D[k].data[end,1]) || (D[k].data[1,2] != D[k].data[end,2]) || (D[k].data[1,3] != D[k].data[end,3])) &&
					(ispolyg = false; break)
			end
		end
		isline = !ispolyg						# Otherwise make a Line/MultiLine
	end

	ds = Gdal.create(getdriver("MEM"));
	#ds = Gdal.create(getdriver("ESRI Shapefile"), filename="/vsimem/mem.shp")
	if     (D[1].proj4 != "")  sr = Gdal.importPROJ4(D[1].proj4)
	elseif (D[1].wkt   != "")  sr = Gdal.importWKT(D[1].wkt)
	else                       sr = Gdal.ISpatialRef(C_NULL)
	end

	if (ispolyg || D[1].geom == wkbPolygon || D[1].geom == wkbMultiPolygon || D[1].geom == wkbPolygonZM)
		geom_code, geom_cmd = (!ismulti) ? (wkbPolygon, Gdal.createpolygon()) :
		                                   (wkbMultiPolygon, Gdal.createmultipolygon())
	elseif (isline || D[1].geom == wkbLineString || D[1].geom == wkbMultiLineString || D[1].geom == wkbLineStringZ)
		geom_code, geom_cmd = (!ismulti) ? (wkbLineString, Gdal.createlinestring()) :
		                                   (wkbMultiLineString, Gdal.createmultilinestring())
	elseif (D[1].geom == wkbMultiPoint || (ispoint && !ismulti))
		geom_code, geom_cmd = wkbMultiPoint, Gdal.createmultipoint()
	elseif (D[1].geom == wkbPoint25D || D[1].geom == wkbMultiPoint25D)
		geom_code, geom_cmd = (D[1].geom == wkbPoint25D) ? (wkbPoint25D, Gdal.createpoint()) :
		                                                   (wkbMultiPoint25D, Gdal.createmultipoint())
	elseif (D[1].geom == wkbPolygon25D || D[1].geom == wkbMultiPolygon25D)
		geom_code, geom_cmd = (D[1].geom == wkbPolygon25D) ? (wkbPolygon25D, Gdal.createpolygon()) :
		                                                     (wkbMultiPolygon25D, Gdal.createmultipolygon())
	else
		geom_code, geom_cmd = (!ismulti) ? (wkbPoint, Gdal.createpoint()) :
		                                   (wkbMultiPoint, Gdal.createmultipoint())
	end

	# Collect scalar-String attributes to be written as OGR fields (otherwise they are lost)
	fieldnames = _gmt2gd_fieldnames(D)
	# With per-feature attributes and a true collection, write one feature per dataset so that each
	# feature keeps its own attributes. Otherwise keep the single (multi)geometry feature.
	per_feature = !isempty(fieldnames) && ismulti

	if (per_feature)
		lay_geom = (ispolyg || D[1].geom in (wkbPolygon, wkbMultiPolygon, wkbPolygon25D, wkbMultiPolygon25D, wkbPolygonZM)) ?
		               ((n_cols > 2) ? wkbPolygon25D : wkbPolygon) :
		           (isline || D[1].geom in (wkbLineString, wkbMultiLineString, wkbLineStringZ)) ?
		               ((n_cols > 2) ? wkbLineString25D : wkbLineString) :
		           (any(d -> size(d.data, 1) > 1, D) ? wkbMultiPoint : wkbPoint)
	else
		lay_geom = geom_code
		# With a z column the layer must be declared 2.5D too, as the per-feature branch above does.
		# The geometries written below carry their z either way, but a driver that honours the layer
		# type (ESRI Shapefile) silently drops it when the layer says 2-D.
		if (n_cols > 2)
			lay_geom = (geom_code == wkbPoint)           ? wkbPoint25D :
			           (geom_code == wkbLineString)      ? wkbLineString25D :
			           (geom_code == wkbPolygon)         ? wkbPolygon25D :
			           (geom_code == wkbMultiPoint)      ? wkbMultiPoint25D :
			           (geom_code == wkbMultiLineString) ? wkbMultiLineString25D :
			           (geom_code == wkbMultiPolygon)    ? wkbMultiPolygon25D : geom_code
		end
	end

	layer = Gdal.createlayer(name="layer1", dataset=ds, geom=lay_geom, spatialref=sr);
	for fn in fieldnames  Gdal.addfielddefn!(layer, fn, Gdal.OFTString)  end

	if (per_feature)
		_gmt2gd_write_perfeature!(layer, D, fieldnames, n_cols, lay_geom)
	else
	feature = Gdal.unsafe_createfeature(layer)
	geom = geom_cmd

	if (ispolyg || D[1].geom == wkbPolygon || D[1].geom == wkbMultiPolygon || D[1].geom == wkbPolygon25D || D[1].geom == wkbPolygonZM)
		if (ismulti)
			for k = 1:length(D)
				poly = Gdal.creategeom(wkbPolygon)
				Gdal.addgeom!(geom, Gdal.addgeom!(poly, makering(D[k].data)))
			end
		else			# Polygons with islands
			[Gdal.addgeom!(geom, makering(D[k].data)) for k = 1:length(D)]
		end
		Gdal.setgeom!(feature, geom)
	elseif (isline || D[1].geom == wkbLineString || D[1].geom == wkbMultiLineString || D[1].geom == wkbLineStringZ)
		if (ismulti)
			for k = 1:length(D)
				line = Gdal.creategeom(wkbLineString)
				x,y,z = helper_gmt2gd_xyz(D[k], n_cols)
				(n_cols == 2) ? Gdal.OGR_G_SetPoints(line.ptr, size(D[k].data, 1), x, 8, y, 8, C_NULL, 8) :
				                Gdal.OGR_G_SetPoints(line.ptr, size(D[k].data, 1), x, 8, y, 8, z, 8)
				Gdal.addgeom!(geom, line)
			end
		else
			x,y,z = helper_gmt2gd_xyz(D[1], n_cols)
			(n_cols == 2) ? Gdal.OGR_G_SetPoints(geom.ptr, size(D[1].data, 1), x, 8, y, 8, C_NULL, 8) :
			                Gdal.OGR_G_SetPoints(geom.ptr, size(D[1].data, 1), x, 8, y, 8, z, 8)
		end
		Gdal.setgeom!(feature, geom)
	elseif (ispoint || D[1].geom == wkbPoint || D[1].geom == wkbMultiPoint || D[1].geom == wkbPointZ || D[1].geom == Gdal.wkbMultiPoint25D)
		if (D[1].geom == wkbMultiPoint || ismulti)
			for k = 1:length(D)
				x,y,z = helper_gmt2gd_xyz(D[k], n_cols)
				if (n_cols == 2)
					#[Gdal.addgeom!(geom, Gdal.createpoint(x[n], y[n])) for n = 1:lastindex(x)]
					for n = 1:lastindex(x)  Gdal.addgeom!(geom, Gdal.createpoint(x[n], y[n]))  end
				else
					#[Gdal.addgeom!(geom, Gdal.createpoint(x[n], y[n], z[n])) for n = 1:lastindex(x)]
					for n = 1:lastindex(x)  Gdal.addgeom!(geom, Gdal.createpoint(x[n], y[n], z[n]))  end
				end
			end
		elseif (D[1].geom == wkbMultiPointZ || D[1].geom == Gdal.wkbMultiPoint25D)
			for k = 1:length(D)
				x,y,z = helper_gmt2gd_xyz(D[k], n_cols)
				#[Gdal.addgeom!(geom, Gdal.createpoint(x[n], y[n], z[n])) for n = 1:lastindex(x)]
				for n = 1:lastindex(x)  Gdal.addgeom!(geom, Gdal.createpoint(x[n], y[n], z[n]))  end
			end
		else
			x,y,z = helper_gmt2gd_xyz(D[1], n_cols)
			(n_cols == 2) ? Gdal.OGR_G_SetPoints(geom.ptr, size(D[1].data, 1), x, 8, y, 8, C_NULL, 8) :
			                Gdal.OGR_G_SetPoints(geom.ptr, size(D[1].data, 1), x, 8, y, 8, z, 8)
		end
		Gdal.setgeom!(feature, geom)
	else
		@error("Geometries with geometry code $(D[1].geom) are not yet implemented")
	end

	_gmt2gd_setfields!(feature, D[1], fieldnames)
	Gdal.setfeature!(layer, feature)
	Gdal.destroy(feature)
	end

	if (save != "")
		ogr2ogr(ds, dest=save)
		Gdal.destroy(ds)
		return nothing
	end
	return ds
end

function helper_gmt2gd_xyz(D::GMTdataset, n_cols::Int)
	# Helper funtion to split a matrix in x,y[z] and make sure doubles are returned
	if (eltype(D) == Float64)
		x, y = D.data[:,1], D.data[:,2]
		(n_cols > 2) && (z = D.data[:,3])
	else
		x, y = Float64.(D.data[:,1]), Float64.(D.data[:,2])
		(n_cols > 2) && (z = Float64.(D.data[:,3]))
	end
	return (n_cols > 2) ? (x, y, z) : (x, y, 0.0)
end

# ---------------------------------------------------------------------------------------------------
function _gmt2gd_fieldnames(D::Vector{<:GMTdataset})
	# Collect the attribute names (scalar String values only) to be written as OGR fields.
	skip = ("att_order", "DateOnly")
	names = String[]
	for d in D
		for (k,v) in d.attrib
			(k in skip) && continue
			(k in names) || push!(names, k)
		end
	end
	isempty(names) && return names
	if (haskey(D[1].attrib, "att_order"))				# Honour the stored column order, if any
		ord = string.(split(D[1].attrib["att_order"], ','))
		ordered = String[]
		for o in ord
			(o in names) && push!(ordered, o)
		end
		for n in names
			(n in ordered) || push!(ordered, n)
		end
		names = ordered
	end
	return names
end

# ---------------------------------------------------------------------------------------------------
function _gmt2gd_setfields!(feature, d::GMTdataset, fieldnames::Vector{String})
	# Set the OGR field values of one feature from the attributes of one GMTdataset.
	for i = 1:length(fieldnames)
		v = get(d.attrib, fieldnames[i], "")
		Gdal.setfield!(feature, i-1, isa(v, AbstractString) ? String(v) : string(v))
	end
	return nothing
end

# ---------------------------------------------------------------------------------------------------
function _gmt2gd_write_perfeature!(layer, D::Vector{<:GMTdataset}, fieldnames::Vector{String}, n_cols::Int, lay_geom)
	# Write one OGR feature per GMTdataset, each carrying its own geometry and attributes.
	isPoly = (lay_geom == wkbPolygon || lay_geom == wkbPolygon25D)
	isLine = (lay_geom == wkbLineString || lay_geom == wkbLineString25D)
	for k = 1:length(D)
		feature = Gdal.unsafe_createfeature(layer)
		if (isPoly)
			poly = Gdal.creategeom((n_cols > 2) ? wkbPolygon25D : wkbPolygon)
			Gdal.addgeom!(poly, makering(D[k].data))
			Gdal.setgeom!(feature, poly)
		elseif (isLine)
			line = Gdal.creategeom((n_cols > 2) ? wkbLineString25D : wkbLineString)
			x,y,z = helper_gmt2gd_xyz(D[k], n_cols)
			(n_cols == 2) ? Gdal.OGR_G_SetPoints(line.ptr, size(D[k].data, 1), x, 8, y, 8, C_NULL, 8) :
			                Gdal.OGR_G_SetPoints(line.ptr, size(D[k].data, 1), x, 8, y, 8, z, 8)
			Gdal.setgeom!(feature, line)
		else											# Points: one (multi)point feature per dataset
			x,y,z = helper_gmt2gd_xyz(D[k], n_cols)
			if (size(D[k].data, 1) > 1)
				mp = Gdal.creategeom(wkbMultiPoint)
				for n = 1:lastindex(x)
					(n_cols == 2) ? Gdal.addgeom!(mp, Gdal.createpoint(x[n], y[n])) :
					                Gdal.addgeom!(mp, Gdal.createpoint(x[n], y[n], z[n]))
				end
				Gdal.setgeom!(feature, mp)
			else
				pt = (n_cols == 2) ? Gdal.createpoint(x[1], y[1]) : Gdal.createpoint(x[1], y[1], z[1])
				Gdal.setgeom!(feature, pt)
			end
		end
		_gmt2gd_setfields!(feature, D[k], fieldnames)
		Gdal.setfeature!(layer, feature)
		Gdal.destroy(feature)
	end
	return nothing
end

	# This is possibly a wasting solution implying a data copy but it's bloody simpler
	#if (conv2polyg)
		#geom.ptr = (length(D) == 1) ? Gdal.OGR_G_ForceToPolygon(geom.ptr) : Gdal.OGR_G_ForceToMultiPolygon(geom.ptr)
	#end

function makering(data)
	ring = Gdal.creategeom(Gdal.wkbLinearRing)
	if (size(data,2) == 2)
		[Gdal.addpoint!(ring, data[k,1], data[k,2]) for k = 1:size(data,1)]
	else
		[Gdal.addpoint!(ring, data[k,1], data[k,2], data[k,3]) for k = 1:size(data,1)]
	end
	ring
end

# ---------------------------------------------------------------------------------------------------
function R_inc_to_gd(inc::Vector{Float64}, opt_R::String="", BB::Vector{Float64}=Vector{Float64}())
	# Convert an opt_R string or BB vector + inc vector in the equivalent set of options for GDAL
	if (opt_R != "")
		ind = findfirst("R", opt_R)
		BB = (ind !== nothing) ? tryparse.(Float64, split(opt_R[ind[1]+1:end], '/')) : tryparse.(Float64, split(opt_R, '/'))
	end
	nx = round(Int32, (BB[2] - BB[1]) / inc[1])
	inc_y = (length(inc) == 1) ? inc[1] : inc[2]
	ny = round(Int32, (BB[4] - BB[3]) / inc_y)
	return ["-txe", "$(BB[1])", "$(BB[2])", "-tye", "$(BB[3])", "$(BB[4])", "-outsize", "$(nx)", "$(ny)"]
end

# ---------------------------------------------------------------------------------------------------
"""
	gdalshade(filename; kwargs...)

Create a shaded relief with the GDAL method (color image blended with shaded intensity).

- kwargs hold the keyword=value to pass the arguments to `gdaldem hillshade`

Example:
    I = gdalshade("hawaii_south.grd", C="faa.cpt", zfactor=4);

### Returns
A GMT RGB Image
"""
function gdalshade(fname; kwargs...)
	d = KW(kwargs)
	band = ((val = find_in_dict(d, [:band], false)[1]) !== nothing) ? string(val) : "1"
	cmap = find_in_dict(d, CPTaliases)[1]	# The color cannot be passed to second call to gdaldem

	A = gdaldem(fname, "color-relief", ["-b", band], C=cmap)
	B = gdaldem(fname, "hillshade"; d...)
	blendimg!(A, B)
end

# ---------------------------------------------------------------------------------------------------
"""
    gdalread(fname::AbstractString, opts=String[]; gdataset=false, kwargs...)

Read a raster or a vector file from a disk file and return the result either as a GMT type (the default)
or a GDAL dataset.

- `fname`: Input data. It can be a file name, a GMTgrid or GMTimage object or a GDAL dataset
- `opts`:  List of options. The accepted options are the ones of the gdal_translate utility.
           This list can be in the form of a vector of strings, or joined in a simgle string.
- `gdataset`: If set to `true` forces the return of a GDAL dataset instead of a GMT type.
- `kwargs`: This options accept the GMT region (-R) and increment (-I)

### Returns
A GMT grid/image or a GDAL dataset
"""
function gdalread(fname::AbstractString, optsP=String[]; opts=String[], gdataset=false, kw...)
	(isempty(optsP) && !isempty(opts)) && (optsP = opts)		# Accept either Positional or KW argument
	_optsP::Vector{String} = isa(optsP, AbstractString) ? string.(split(optsP)) : string.(optsP)
	_gdalread(string(fname), _optsP, gdataset == 1, KW(kw))
end
function _gdalread(fname::String, _optsP::Vector{String}, gdataset::Bool, d::Dict{Symbol,Any})
	(fname == "") && error("Input file name is missing.")
	if (!gdataset && occursin(r"^https?://[^?#]*\.(nc|nc4|cdf)([?#].*)?$"i, fname))
		# A netCDF-4 fetched by GDAL's HTTP driver sits in GDAL's memory, and translating a many-band one from there is ~50x slower
		# than from a file (measured on a 301-band cube: 5.5 s vs 0.1 s; the download itself takes 1-2 s). Fetch to a temp file instead.
		tmp = tempname() * ".nc"
		try
			Downloads.download(fname, tmp)
			return _gdalread(tmp, _optsP, gdataset, d)
		finally
			rm(tmp, force=true)
		end
	end
	ind = findfirst(':', fname)
	check = (ind === nothing || ind[1] < 3) ? true : false
	check && startswith(fname, "/vsi") && (check = false)		# Don't check existence of /VSI.../ files
	(check && !isfile(fname)) && error("Input file '$fname' does not exist.")	# Breaks when passing a SUBDATASET
	startswith(fname, "NETCDF:") && (POSTMAN[] = Dict("nc_name" => fname))		# For cases where GDAL fcks and doest have a geotransform
	ressurectGDAL();
	ds_t = Gdal.read(fname, flags=Gdal.GDAL_OF_RASTER, I=false)
	driver = (ds_t.ptr != C_NULL) ? Gdal.shortname(getdriver(ds_t)) : ""
	# A driver that ALSO declares vector capability (JP2OpenJPEG, JP2ECW, GPKG, ...) is still a raster
	# when the raster open found bands. netCDF keeps its own test below.
	if (ds_t.ptr != C_NULL && (Gdal.OGRGetDriverByName(driver) == C_NULL || (driver != "netCDF" && Gdal.nraster(ds_t) > 0)))
		ds = gdaltranslate(ds_t, _optsP; gdataset=gdataset, d...)
	elseif (driver == "netCDF" && (Gdal.nraster(ds_t) > 1 || Gdal.width(ds_t) > 100))	# 100 is just inventing
		ds = gdaltranslate(ds_t, _optsP; gdataset=gdataset, d...)
	else
		(ds_t.ptr == C_NULL) && (ds_t = Gdal.read(fname, flags = Gdal.GDAL_OF_VECTOR | Gdal.GDAL_OF_VERBOSE_ERROR, I=false))
		POSTMAN[]["GDALdriver"] = Gdal.shortname(getdriver(ds_t))			# Used when read XLS files
		startswith(fname, "/vsigzip") && contains(fname, ".meteostat") && (POSTMAN[]["meteostat"] = "y")	# Escape route for Meteostat files
		ds = ogr2ogr(ds_t, [_optsP; "-overwrite"]; gdataset=true, d...)
		(ds.ptr != C_NULL) && Gdal.deletedatasource(ds, "/vsimem/tmp")		# WTF I need to do this?
	end
	#Gdal.GDALClose(ds_t.ptr)			# WTF it needs explicit close? To close the file? But sometimes causes a crash.
	out = (gdataset || ds === nothing) ? ds : gd2gmt(ds)
	if (driver == "netCDF" && out isa GMTgrid && eltype(out.z) <: AbstractFloat &&
	    (nd = Gdal.getnodatavalue(Gdal.getband(ds_t, 1))) !== nothing && isfinite(nd))
		# gdaltranslate only LABELS the band's nodata as NaN (default_gdopts!), it does not change the values: the netCDF fill value
		# (9.96921e+36) stayed in the data and in the z range. Turn it into NaN here, where the source band's own value is known.
		nd32 = eltype(out.z)(nd);  nn = 0
		@inbounds for k in eachindex(out.z)
			if (out.z[k] == nd32)  out.z[k] = NaN;  nn += 1  end
		end
		if (nn > 0)
			out.range[5], out.range[6] = extrema_nan(out.z)
			out.hasnans = 2
		end
	end
	Gdal.GDALClose(ds_t.ptr)
	return out
end

# ---------------------------------------------------------------------------------------------------
const ncType = Dict(
	Int8    => 1,
	UInt8   => 7,
	Int16   => 3,
	UInt16  => 8,
	Int32   => 4,
	UInt32  => 9,
	Int64   => 10,
	UInt64  => 11,
	Float32 => 5,
	Float64 => 6,
	Char    => 2,
	String  => 12)
"""
    gdalwrite(fname::AbstractString, data, opts=String[]; kwargs...)

Write a raster or a vector file to disk

- `fname`: Output file name. If not explicitly selected via `opts` the used driver will be picked from the file extension.
- `data`:  The data to be saved in file. It can be a GMT type or a GDAL dataset.
- `opts`:  List of options. The accepted options are the ones of the gdal_translate or ogr2ogr utility.
           This list can be in the form of a vector of strings, or joined in a simgle string.
- `kwargs`: This options accept the GMT region (-R) and increment (-I)

Or

    gdalwrite(cube::GItype, fname::AbstractString, v=nothing; dim_name::String="time", dim_units::String="")

Write a MxNxP `cube` object to disk as a multilayered file.

- `cube`: A GMTgrid or GMTimage cube
- `fname`: The file name where to save the `cube`
- `v`: A vector with the coordinates of the Z layers (if omitted create one as 1:size(cube,3))
- `dim_name`: The name of the variable of the ``vertical`` dimension.
- `dim_units`: The units of the `v` vector. If not provided, use the `cube.z_units` if exist (GMTgrid only)
"""
function gdalwrite(fname::AbstractString, data, optsP=String[]; opts=String[], kw...)
	(fname == "") && error("Output file name is missing.")
	(isempty(optsP) && !isempty(opts)) && (optsP = opts)			# Accept either Positional or KW argument
	isa(optsP, AbstractString) && (optsP = Gdal.gdal_opts2vec(optsP))	# Guarantied to return a Vector{String}
	ds = Gdal.get_gdaldataset(data, optsP)[1]
	if (Gdal.GDALGetRasterCount(ds.ptr) >= 1)
		gdaltranslate(ds, optsP; dest=fname, kw...)
	else
		ogr2ogr(ds, optsP; dest=fname, kw...)
	end
end

function gdalwrite(cube::GItype, fname::AbstractString, v=nothing; dim_name::String="time", dim_units::String="", band_name::String="")
	nbands = size(cube,3)
	(v === nothing && !isempty(cube.v)) && (v = cube.v)
	_v = (v === nothing) ? "$(collect(1:nbands))" : "$(v)"
	ds = gmt2gd(cube)
	Gdal.setmetadataitem(ds, "NETCDF_DIM_EXTRA", dim_name)
	code = (v === nothing) ? 4 : ncType[eltype(v)]		# Pick the v data type.
	Gdal.setmetadataitem(ds, "NETCDF_DIM_" * dim_name * "_DEF", "{$(nbands),$(code)}")
	Gdal.setmetadataitem(ds, "NETCDF_DIM_" * dim_name * "_VALUES", "{" *_v[2:end-1] * "}")
	Gdal.setmetadataitem(ds, dim_name * "#axis", string(dim_name[1]))
	#Gdal.setmetadataitem(ds, "Band1#actual_range","{0,50000}")
	#Gdal.setmetadataitem(ds, "Band1#_FillValue","NaN")
	if (dim_units != "")
		Gdal.setmetadataitem(ds, dim_name * "#units", dim_units)
	elseif (isa(cube, GMTgrid) && cube.z_unit != "")	# Mind off the error "embedded NULs are not allowed in C strings"
		dim_units = ((ind = findfirst('\0', cube.z_unit)) !== nothing) ? cube.z_unit[1:ind-1] : cube.z_unit
		Gdal.setmetadataitem(ds, dim_name * "#units", dim_units)
	end
	crs = Gdal.getproj(cube, wkt=true)
	(crs != "" ) && Gdal.setproj!(ds, crs)
	opts=["FORMAT=NC4", "COMPRESS=DEFLATE", "ZLEVEL=4"]
	(band_name != "") && append!(opts, [repeat("BAND_NAMES=$(band_name),", size(cube,3))])
	Gdal.destroy(Gdal.unsafe_copy(ds, filename=fname, driver=getdriver("netCDF"), options=opts))
	#write(ds, fname, driver=getdriver("netCDF"), options=opts)
	return nothing
end

# ---------------------------------------------------------------------------------------------------
"""
    Ir = imresize(I::GMTimage{T,N}, newdims=tuple(); newdims=::Union{Real, Tuple{<:Real}, Vector{<:Real}}, method="nearest") -> GMTimage{T,N}

Resize image I to new dimensions.

The input image `I` can be a grayscale, RGB, binary GMTimage or a MxN integer matrix.

The new dimensions can be specified either as positional or kwarg argument `newdims`. If `newdims` is a scalar Float,
it returns image `Ir` that is scale times the size of image `I`. If it is an integer it means the new rows size and
columns are computed so that aspect ratio is preserved. If `newdims` is a Tuple or a Vector, the same logic applies,
but now the 2 dimensions are specified separately.

By default, imresize uses `bicubic` interpolation. Other supported methods are: `nearest`, `bilinear`, `cubic`,
`cubicspline`, `lanczos`, `average`, `rms`, `mode`. Pass this choice via the `method` kwarg.

Returns the resized image `Ir` of the same type as input `I`.
"""
imresize(mat::Matrix{<:Integer}, _newdims::Union{Real, Tuple{Real, Real}, Vector{<:Real}}=Int[];
	newdims::Union{Real, Tuple{Real, Real}, Vector{<:Real}}=Int[], method::Union{String, Symbol}="cubic") =
	imresize(mat2img(mat), _newdims; newdims=newdims, method=method).image
function imresize(I::GMTimage{T,N}, _newdims::Union{Real, Tuple{Real, Real}, Vector{<:Real}}=Int[];
	newdims::Union{Real, Tuple{Real, Real}, Vector{<:Real}}=Int[], method::Union{String, Symbol}="cubic")::GMTimage{T,N} where {T,N}

	@assert !isempty(_newdims) || !isempty(newdims) "Must provide new dimensions either as positional or keyword argument."
	_new = !isempty(_newdims) ? _newdims : newdims
	resamp = string(method)
	!in(resamp, ("nearest", "bilinear", "cubic", "cubicspline", "lanczos", "average", "rms", "mode")) &&
		error("Resampling method '$resamp' not recognized. Valid methods are: nearest, bilinear, cubic, cubicspline, lanczos, average, rms, mode.")
	pct = ""		# May become "%"
	(eltype(_new) <: AbstractFloat) && (_new = round.(Int, _new .* 100); pct = "%")
	opts = (length(_new) == 1) ? ["-outsize", "0", string(_new,pct), "-r", resamp] :
	                             ["-outsize", string(_new[2],pct), string(_new[1],pct), "-r", resamp]
	gdaltranslate(I, opts)
end

# ---------------------------------------------------------------------------------------------------
"""
    lonlat2xy(lonlat::Matrix{<:Real}; t_srs, s_srs="+proj=longlat +datum=WGS84")
or

    lonlat2xy(D::GMTdataset; t_srs, s_srs="+proj=longlat +datum=WGS84")

Computes the forward projection from LatLon to XY in the given projection. The input is assumed to be in WGS84.
If it isn't, pass the appropriate projection info via the `s_srs` option (PROJ4, WKT, EPSG).

### Parameters
* `lonlat`: The input data. It can be a Matrix, or a GMTdataset (or vector of it)
* `t_srs`:  The destiny projection system. This can be a PROJ4, a WKT string or EPSG code

### Returns
A Matrix if input is a Matrix or a GMTdadaset if input had that type
"""
function lonlat2xy(xy::Vector{<:Real}, t_srs_=nothing; t_srs=nothing, s_srs=prj4WGS84)
	vec(lonlat2xy(reshape(xy[:],1,length(xy)), t_srs_; t_srs=t_srs, s_srs=s_srs))
end
lonlat2xy(x::Real, y::Real, t_srs_=nothing; t_srs=nothing, s_srs=prj4WGS84) = lonlat2xy([x y], t_srs_; t_srs=t_srs, s_srs=s_srs)

function lonlat2xy(xy::Matrix{T}, t_srs_=nothing; t_srs=nothing, s_srs=prj4WGS84) where {T <: Real}
	(t_srs_ !== nothing) && (t_srs = t_srs_)
	isa(s_srs, Int) && (s_srs = epsg2wkt(s_srs))
	isa(t_srs, Int) && (t_srs = epsg2wkt(t_srs))
	(t_srs === nothing) && error("Must specify at least the target referencing system.")
	opts = (size(xy,2) == 2) ? ["-s_srs", s_srs, "-t_srs", t_srs, "-overwrite"] :
	                           ["-s_srs", s_srs, "-t_srs", t_srs, "-overwrite", "-dim", "XYZ"]
	D = ogr2ogr(xy, opts)
	# ogr2ogr/gd2gmt returns a single GMTdataset when the input has one point, but a
	# Vector{GMTdataset} when it has several (each row becomes a separate point feature).
	# Aggregate back into a single matrix matching the input shape.
	return isa(D, Vector) ? reduce(vcat, (d.data for d in D)) : D.data
end

lonlat2xy(D::GMTdataset, t_srs_=nothing; t_srs=nothing, s_srs=prj4WGS84) = lonlat2xy([D], t_srs_; t_srs=t_srs, s_srs=s_srs)
function lonlat2xy(D::Vector{<:GMTdataset{T,2}}, t_srs_=nothing; t_srs=nothing, s_srs=prj4WGS84) where {T<:Real}
	(t_srs_ !== nothing) && (t_srs = t_srs_)
	isa(t_srs, Int) && (t_srs = epsg2wkt(t_srs))
	isa(s_srs, Int) && (s_srs = epsg2wkt(s_srs))

	(D[1].proj4 == "" && D[1].wkt == "" && t_srs === nothing) && error("No projection information whatsoever on the input data.")
	if (t_srs != "") _t_srs = t_srs
	else             _t_srs = (D[1].proj4 != "") ? D[1].proj4 : D[1].wkt
	end
	opts = (size(D[1].data,2) == 2) ? ["-s_srs", s_srs, "-t_srs", t_srs, "-overwrite"] :
	                                  ["-s_srs", s_srs, "-t_srs", t_srs, "-overwrite", "-dim", "XYZ"]
	r = ogr2ogr(D, opts)
	# For some bloody reason if we don't do this and call gdalwarp after, we get a "gdalwarp returned a NULL pointer." error 
	(length(D) > 1) && ogr2ogr([0.0 0], ["-s_srs", "+proj=lonlat", "-t_srs", "+proj=lonlat", "-overwrite"])
	return r
end

# ---------------------------------------------------------------------------------------------------
"""
    xy2lonlat(xy::Matrix{<:Real}, s_srs=""; s_srs="", t_srs="+proj=longlat +datum=WGS84")
or

    xy2lonlat(D::GMTdataset, s_srs=""; s_srs="", t_srs="+proj=longlat +datum=WGS84")

Computes the inverse projection from XY to LonLat in the given projection. The output is assumed to be in WGS84.
If that isn't right, pass the appropriate projection info via the `t_srs` option (PROJ4, WKT, EPSG).

### Parameters
* `xy`: The input data. It can be a Matrix, or a GMTdataset (or vector of it)
* `s_srs`:  The data projection system. This can be a PROJ4, a WKT string or EPSG code
* `t_srs`:  The target SRS. If the default is not satisfactory, provide a new projection info (PROJ4, WKT, EPSG)

### Returns
A Matrix if input is a Matrix or a GMTdadaset if input had that type
"""
function xy2lonlat(xy::Vector{<:Real}, s_srs_=""; s_srs="", t_srs=prj4WGS84)
	vec(xy2lonlat(reshape(xy[:],1,length(xy)), s_srs_; s_srs=s_srs, t_srs=t_srs))
end
xy2lonlat(x::Real, y::Real, s_srs_=""; s_srs="", t_srs=prj4WGS84) = xy2lonlat([x y], s_srs_; s_srs=s_srs, t_srs=t_srs)

function xy2lonlat(xy::Matrix{<:Real}, s_srs_=""; s_srs="", t_srs=prj4WGS84)
	(s_srs_ != "") && (s_srs = s_srs_)
	isa(s_srs, Int) && (s_srs = epsg2wkt(s_srs))
	isa(t_srs, Int) && (t_srs = epsg2wkt(t_srs))
	(s_srs == "") && error("Must specify at least the source referencing system.")
	D = ogr2ogr(xy, ["-s_srs", s_srs, "-t_srs", t_srs, "-overwrite"])
	isa(D, Vector) && contains(s_srs, "=lee_os") && length(D) > 1 && return [D[1][1,1] D[1][1,2]; D[2][2,1] D[2][2,2]]	# GDAL BUG?
	# ogr2ogr/gd2gmt returns a single GMTdataset when the input has one point, but a
	# Vector{GMTdataset} when it has several (each row becomes a separate point feature).
	# Aggregate back into a single matrix matching the input shape.
	return isa(D, Vector) ? reduce(vcat, (d.data for d in D)) : D.data
end

xy2lonlat(D::GMTdataset, s_srs_=""; s_srs="", t_srs=prj4WGS84) = xy2lonlat([D], s_srs_; s_srs=s_srs, t_srs=t_srs)
function xy2lonlat(D::Vector{<:GMTdataset}, s_srs_=""; s_srs="", t_srs=prj4WGS84)
	(s_srs_ != "") && (s_srs = s_srs_)
	isa(s_srs, Int) && (s_srs = epsg2wkt(s_srs))
	isa(t_srs, Int) && (t_srs = epsg2wkt(t_srs))

	(D[1].proj4 == "" && D[1].wkt == "" && s_srs == "") && error("No projection information whatsoever on the input data.")
	if (s_srs != "") _s_srs = s_srs
	else             _s_srs = (D[1].proj4 != "") ? D[1].proj4 : D[1].wkt
	end
	r = ogr2ogr(D, ["-s_srs", _s_srs, "-t_srs", t_srs, "-overwrite"])
	# For some bloody reason if we don't do this and call gdalwarp after, we get a "gdalwarp returned a NULL pointer." error 
	(length(D) > 1) && ogr2ogr([0.0 0], ["-s_srs", "+proj=lonlat", "-t_srs", "+proj=lonlat", "-overwrite"])
	return r
end

# ---------------------------------------------------------------------------------------------------
"""
    gdaldrivers(type="raster"; out::Bool=false)

List all the GDAL drivers available in this GMT.jl installation. By default it prints the names of the raster
drivers, but if `type="vector"` it will print the names of the vector drivers. If `out=true`, instead of printing
a table it will return the four columns of the table in separate 4 vectors.
"""
function gdaldrivers(type="raster"; out::Bool=false)
	_type = (type == "raster" || type == :raster) ? "raster" : "vector"
	DCAP = (_type == "raster") ? "DCAP_RASTER" : "DCAP_VECTOR"
	other_type = (_type == "raster") ? ",vector" : ",raster"
	other_DCAP = (_type == "raster") ? "DCAP_VECTOR" : "DCAP_RASTER"
	n_gdal_driver = Gdal.GDALGetDriverCount()
	n_ogr_driver = Gdal.OGRGetDriverCount()
	list1 = Vector{String}(undef, n_gdal_driver);	list2 = Vector{String}(undef, n_gdal_driver)
	list3 = Vector{String}(undef, n_gdal_driver);	list4 = Vector{String}(undef, n_gdal_driver)
	n = 1
	for k = 1:n_gdal_driver
		drv = Gdal.GDALGetDriver(k-1)
		meta = Gdal.metadata(drv)
		!Gdal.fetchbool(meta, DCAP) && continue
		list1[n] = Gdal.shortname(drv)
		list2[n] = Gdal.longname(drv)
		list3[n] = Gdal.fetchbool(meta, other_DCAP) ? _type * other_type : _type
		i = findfirst(startswith.(meta, "DMD_EXTENSIONS"))
		list4[n] = (i === nothing) ? "" : meta[i][16:end]
		n += 1
	end
	deleteat!(list1, n:n_gdal_driver)
	ind = sortperm(list1)
	list1, list2, list3, list4 = list1[ind], list2[ind], list3[ind], list4[ind]
	!out && pretty_table([list1 list2 list3 list4]; header=["Short Name", "Long Name", "Type(s)", "File extension(s)"], alignment=:l, crop=:none)
	return out ? (list1, list2, list3, list4) : nothing
end

# ---------------------------------------------------------------------------------------------------
"""
    readgeom(wkt::String; gdataset::Bool=false)

- `wkt`: A string with the a geometry encoded as a WKT string	
- `gdataset`: If set to `true` forces the return of a GDAL dataset instead of a GMT type.

### Returns
A GMTdataset or a GDAL dataset

### Examples
```julia
D = readgeom("POLYGON ((0 0, 0 10, 10 10, 10 0, 0 0))")
```
"""
function readgeom(wkt::String; gdataset::Bool=false)
	return gdataset ? fromWKT(wkt) : gd2gmt(fromWKT(wkt))
end

"""
    D = readgeom(wkt::Vector{String})

Return a vector of GMTdatasets from a vector of WKT strings.
"""
function readgeom(wkt::Vector{String})
	n_ds = length(wkt)
	D = Vector{GMTdataset{Float64,2}}(undef, n_ds)
	for k = 1:n_ds
		D[k] = gd2gmt(fromWKT(wkt[k]))
	end
	set_dsBB!(D, false)
	return D
end
