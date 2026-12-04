@testset "FDSN" begin

	println("	FDSN")

	# --- Offline: miniSEED decoders, on records built here -----------------------------------------
	# One 512-byte big-endian record: fixed header + blockette 1000 at byte 48, data at byte 64.
	function mk_mseed(enc::UInt8, ns::Int, payload::Vector{UInt8}; sta="ANMO", cha="BHZ", net="IU", loc="00",
	                  yr=2025, doy=210, hh=23, mm=20, ss=0, frac=0, sps=20)
		b = zeros(UInt8, 512)
		b[1:6] .= codeunits("000001"); b[7] = UInt8('D'); b[8] = UInt8(' ')
		b[9:13]  .= codeunits(rpad(sta, 5)); b[14:15] .= codeunits(rpad(loc, 2))
		b[16:18] .= codeunits(rpad(cha, 3)); b[19:20] .= codeunits(rpad(net, 2))
		put16(p, v) = (b[p] = UInt8((v >> 8) & 0xff); b[p+1] = UInt8(v & 0xff))
		put16(21, yr); put16(23, doy); b[25] = hh; b[26] = mm; b[27] = ss; put16(29, frac)
		put16(31, ns); put16(33, sps); put16(35, 1)
		b[40] = 1						# One blockette
		put16(45, 64); put16(47, 48)	# Data offset, first blockette offset
		put16(49, 1000); put16(51, 0); b[53] = enc; b[54] = 1; b[55] = 9		# 2^9 = 512 bytes
		b[65:64+length(payload)] .= payload
		return b
	end
	be32(v) = UInt8[(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff]

	# Int32 encoding
	vals = Int32[1, -2, 300000, -400000, 5]
	D = GMT.read_mseed(mk_mseed(0x03, 5, reduce(vcat, be32.(reinterpret.(UInt32, vals)))))
	@test length(D) == 1
	@test D[1].data[:, 2] == Float64.(vals)
	@test D[1].header == "IU.ANMO.00.BHZ"
	@test D[1].data[2, 1] - D[1].data[1, 1] ≈ 0.05 atol=1e-6		# Float64 Unix time resolves ~0.2 µs
	@test unix2datetime(D[1].data[1, 1]) == DateTime(2025, 7, 29, 23, 20, 0)

	# Steim-1: x0 = 100, differences 1,-1 (8 bit), 1000,-1000 (16 bit), 70000 (32 bit)
	ctrl = (UInt32(0) << 30) | (UInt32(0) << 28) | (UInt32(0) << 26) | (UInt32(1) << 24) | (UInt32(2) << 22) | (UInt32(3) << 20)
	w8  = UInt32(0) << 24 | UInt32(1) << 16 | UInt32(0xff) << 8 | UInt32(0)	# diffs 0(ignored),1,-1,0
	w16 = (UInt32(1000) << 16) | (reinterpret(UInt32, Int32(-1000)) & 0xffff)
	w32 = UInt32(70000)
	x = cumsum([100, 1, -1, 0, 1000, -1000, 70000])
	frame = reduce(vcat, be32.([ctrl, UInt32(100), UInt32(x[end]), w8, w16, w32, zeros(UInt32, 10)...]))
	D = GMT.read_mseed(mk_mseed(0x0a, 7, frame))
	@test D[1].data[:, 2] == Float64.(x)

	# Steim-2: x0 = -5, 7 differences of 4 bits (nibble 3, dnib 2): 0(ignored),1,2,3,-1,-2,-8
	dif = [0, 1, 2, 3, -1, -2, -8]
	w = UInt32(2) << 30
	for (k, v) in enumerate(dif)  w |= (reinterpret(UInt32, Int32(v)) & 0xf) << (4 * (7 - k))  end
	ctrl = (UInt32(3) << 24)
	x = cumsum([-5; dif[2:end]])
	frame = reduce(vcat, be32.([ctrl, reinterpret(UInt32, Int32(-5)), reinterpret(UInt32, Int32(x[end])), w, zeros(UInt32, 12)...]))
	D = GMT.read_mseed(mk_mseed(0x0b, 7, frame))
	@test D[1].data[:, 2] == Float64.(x)

	# Two contiguous records join into one trace; a gap starts a second one.
	r1 = mk_mseed(0x03, 2, reduce(vcat, be32.(UInt32[1, 2])))
	r2 = mk_mseed(0x03, 2, reduce(vcat, be32.(UInt32[3, 4])), frac=1000)		# Starts 0.1 s (2 samples) later
	r3 = mk_mseed(0x03, 2, reduce(vcat, be32.(UInt32[5, 6])), ss=10)
	D = GMT.read_mseed([r1; r2; r3])
	@test length(D) == 2
	@test D[1].data[:, 2] == [1.0, 2, 3, 4]

	# --- Offline: SAC, a little-endian v6 file written here -----------------------------------------
	h = zeros(UInt8, 632)
	fset(k, v) = (h[4k+1:4k+4] .= reinterpret(UInt8, [Float32(v)]))
	iset(k, v) = (h[4k+1:4k+4] .= reinterpret(UInt8, [Int32(v)]))
	for k = 0:69  fset(k, -12345)  end
	for k = 70:104  iset(k, -12345)  end
	fset(0, 0.5); fset(5, 1.0); fset(31, 34.95); fset(32, -106.46)
	iset(70, 2025); iset(71, 210); iset(72, 23); iset(73, 20); iset(74, 0); iset(75, 0)
	iset(76, 6); iset(79, 3); iset(85, 1); iset(86, 7); iset(105, 1)
	h[441:632] .= UInt8(' ')
	h[441:444] .= codeunits("ANMO"); h[601:603] .= codeunits("BHZ"); h[609:610] .= codeunits("IU")
	fn = tempname() * ".sac"
	write(fn, [h; reinterpret(UInt8, Float32[1.5, -2.5, 3.5])])
	S = GMT.read_sac(fn)
	@test S.data[:, 2] == [1.5, -2.5, 3.5]
	@test S.data[2, 1] - S.data[1, 1] ≈ 0.5 atol=1e-6
	@test unix2datetime(S.data[1, 1]) == DateTime(2025, 7, 29, 23, 20, 1)
	@test S.attrib["idep"] == "IVEL"
	@test S.header == "IU.ANMO..BHZ"

	# --- gmtread: by extension, by header sniff, forced, gzipped and zipped -------------------------
	sacbytes = read(fn)
	@test gmtread(fn).data == S.data								# .sac extension
	noext = tempname() * ".BHZ"; write(noext, sacbytes)
	@test gmtread(noext).data == S.data							# Unknown extension: header sniff
	asdat = tempname() * ".dat"; write(asdat, sacbytes)
	@test gmtread(asdat, sac=true).data == S.data				# Forced
	function vsi_write(path, bytes)		# Write through GDAL's VSI so /vsigzip/ and /vsizip/ produce real .gz/.zip
		fp = ccall((:VSIFOpenL, GMT.libgdal), Ptr{Cvoid}, (Cstring, Cstring), path, "wb")
		ccall((:VSIFWriteL, GMT.libgdal), Csize_t, (Ptr{UInt8}, Csize_t, Csize_t, Ptr{Cvoid}), bytes, 1, length(bytes), fp)
		ccall((:VSIFCloseL, GMT.libgdal), Cint, (Ptr{Cvoid},), fp)
	end
	gz = replace(tempname(), '\\' => '/') * ".sac.gz"
	vsi_write("/vsigzip/" * gz, sacbytes)
	@test gmtread(gz).data == S.data								# .sac.gz
	zp = replace(tempname(), '\\' => '/') * ".zip"				# No 'sac' in the name: members are sniffed
	vsi_write("/vsizip/" * zp * "/IU.ANMO.00.BHZ.SAC", sacbytes)
	vsi_write("/vsizip/" * zp * "/README.txt", Vector{UInt8}(codeunits("not a seismogram")))
	Z = gmtread(zp)
	@test length(Z) == 1 && Z[1].data == S.data					# README skipped
	@test !GMT.is_sac_file(asdat * "x") && !GMT.sac_sniff(UInt8[1, 2, 3])
	rm.([fn, noext, asdat, gz, zp], force=true)

	# --- gmtread on miniSEED: by extension, by header sniff, forced, gzipped and zipped -------------
	msb = [r1; r2; r3]
	@test GMT.mseed_sniff(msb) && !GMT.mseed_sniff(sacbytes) && !GMT.sac_sniff(msb)
	same(A, B) = length(A) == length(B) && all(A[k].data == B[k].data for k in eachindex(A))
	ms1 = tempname() * ".mseed";  write(ms1, msb)
	@test same(gmtread(ms1), D)									# .mseed extension
	ms2 = tempname() * ".ms";     write(ms2, msb)
	@test same(gmtread(ms2), D)									# Unknown extension: header sniff
	ms3 = tempname() * ".dat";    write(ms3, msb)
	@test same(gmtread(ms3, mseed=true), D)						# Forced
	ms4 = replace(tempname(), '\\' => '/') * ".mseed.gz"
	vsi_write("/vsigzip/" * ms4, msb)
	@test same(gmtread(ms4), D)									# .mseed.gz
	ms5 = replace(tempname(), '\\' => '/') * ".zip"				# Records split over two members + a README
	vsi_write("/vsizip/" * ms5 * "/a.mseed", [r1; r2])
	vsi_write("/vsizip/" * ms5 * "/b.mseed", r3)
	vsi_write("/vsizip/" * ms5 * "/README.txt", Vector{UInt8}(codeunits("not a seismogram")))
	@test same(gmtread(ms5), D)
	ms6 = tempname() * ".ms"										# miniSEED 3: recognized, reaches read_mseed's own message
	write(ms6, [codeunits("MS"); 0x03; zeros(UInt8, 61)])
	@test GMT.is_mseed_file(ms6)
	@test_throws "version 3" gmtread(ms6)
	rm.([ms1, ms2, ms3, ms4, ms5, ms6], force=true)

	# --- Argument parsers: concrete types out, bad types rejected before any request ----------------
	@test GMT.fdsn_coords((1, 2.5, -3, 4f0), "region") == [1.0, 2.5, -3.0, 4.0]
	@test GMT.fdsn_coords(nothing, "circle") == Float64[] && GMT.fdsn_coords([1, 2, 3], "circle") == [1.0, 2.0, 3.0]
	@test GMT.fdsn_seconds(30) === 30.0 && GMT.fdsn_save_arg(true) == (true, "") && GMT.fdsn_save_arg("out") == (true, "out")
	@test GMT.fdsn_codes(Dict{Symbol,Any}(:cha => ["BHZ", "BHN"]), :IU, "ANMO ", "", "") == ("IU", "ANMO", "", "BHZ,BHN")
	@test GMT.fdsn_time(DateTime(2025, 7, 29, 23, 20)) == "2025-07-29T23:20:00.000" && GMT.fdsn_time("2025-07-29 23:20") == "2025-07-29T23:20"
	@test_throws "'timeout' must be a number" fdsn_stations(network="IU", timeout="60")
	@test_throws "'region' must have 4" fdsn_stations(region=(1, 2, 3))
	@test_throws "'printurl' must be true or false" fdsn_waveforms(network="IU", printurl=1)
	@test_throws "unknown option" fdsn_stations(network="IU", minlat=1)
	@test_throws "'level' must be" fdsn_stations(network="IU", level=:everything)
end
