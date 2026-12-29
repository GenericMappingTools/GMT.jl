cube = gdaltranslate("cube.nc");

let U = mat2grid(ones(Float32,11,11), 0.:10, 0.:10), V = mat2grid(zeros(Float32,11,11), 0.:10, 0.:10)
	D = streamlines(U, V, [2., 3], 5.)			# A constant 'sy'
	@test !isempty(D) && all(d -> all(d[:,2] .≈ 5), D)
	@test !isempty(streamlines(U, V, mat2ds([2. 5; 3 6])))
end
slicecube(cube, 2.5);
slicecube(cube, 2.5, axis="y");
slicecube(cube, 2.5, axis="x");
slicecube(cube, 2);
slicecube(cube, 2, axis="y");
slicecube(cube, 2, axis="x");
slicecube(mat2grid(rand(Float32, 32, 32, 32)), slice=25, angle=20);
slicecube(mat2img(rand(UInt8, 32, 32, 32)), slice=25, angle=20, axis="y");

x,y = GMT.meshgrid(-10:10);
u = 2 .* x .* y;
v = y .^2 - x .^ 2;
U = mat2grid(u, x[1,:], y[:,1]);
V = mat2grid(v, x[1,:], y[:,1]);
r = streamlines(x[1,:], y[:,1], u, v, 0., 0.);
r,a = streamlines(U, V);
plot(r, decorated=(locations=a, symbol=(custom="arrow", size=0.3), fill=:black, dec2=true), Vd=2);

U = grdinterpolate(GMT.TESTSDIR * "assets/U.nc");
V = grdinterpolate(GMT.TESTSDIR * "assets/V.nc");
W = grdinterpolate(GMT.TESTSDIR * "assets/W.nc");
Us = slicecube(U,5); Vs = slicecube(V,5);

streamlines(Us, Vs, side="left");
streamlines(Us, Vs, side="bot");
streamlines(Us, Vs, side="top");
streamlines(Us, Vs, side="right");
streamlines(Us, Vs);
streamlines(Us, Vs, 80, 20);
streamlines(Us, Vs, 80, [20,30,40,50]);
streamlines(Us, Vs, [80,100], 20);

streamlines(U, V, W, startz=5, axis=true);
streamlines(U, V, W, 80, 20, 5);
streamlines(U, V, W, [80], [20], [5., 10.])

xyzw2cube("test_cube_ascii_rowmaj.dat")[:,:,1] == [10.0  10.0  10.0; 10.0  10.0  10.0]
xyzw2cube("test_cube_ascii_colmaj.dat")[:,:,1] == [10.0  10.0  10.0; 10.0  10.0  10.0]
xyzw2cube("test_cube_ascii_rowlevmaj.dat")[:,:,2] == [20.0  20.0  20.0; 20.0  20.0  20.0]
xyzw2cube("test_cube_ascii_collevmaj.dat")[:,:,2] == [20.0  20.0  20.0; 20.0  20.0  20.0]
xyzw2cube(gmtread("test_cube_ascii_rowmaj.dat"))[:,:,1] == [10.0  10.0  10.0; 10.0  10.0  10.0]

cubeplot(cube, title="T annual", colorbar=("xlabel=bbb", "ylabel=yy"))
cubeplot(cube, inset=(3,3))
cubeplot(cube, top="@earth_relief_05m", coast=true, inset=(3,3))
cubeplot(cube, top="@earth_relief_05m", topshade=true)

# Views from the other quadrants, and the walls that they show
@test GMT.cube_walls(135., false) == (:S, :E)
@test GMT.cube_walls(200., false) == (:S, :W)
@test GMT.cube_walls(315., false) == (:N, :W)
@test GMT.cube_walls(45., false)  == (:N, :E)
@test GMT.cube_walls(135., true)  == (:N, :W)
cubeplot(cube, view=(200,30), inset=(3,3), colorbar=true)
cubeplot(cube, view=(315,30), inset=(3,3), colorbar=true, zdown=true)

# The vertical walls need -JZ and, since GMT6.7, their x|y position
basemap(R="0/10/0/20/-5/5", J="X10/20", JZ=8, p="200/30")
opts = GMT.sideplot(plane=:x, vsize=8, depth=4, yspan=(0.5,1.0))
if (GMT.GMTver >= v"6.7.0")
	@test opts == " -R0/10/0/20/0/1 -Dx10/0+w10/20 -px200/30/4 -JZ8"
else
	@test startswith(opts, " -R0/10/0/20/-5/5 -Dx10/0+w10/8 -px200/30 -Xa")
end

# Free walls. Three that cross each other. One stays whole, the second is split in 2 and the third in 4.
lims = [0., 10, 0, 10, 0, 10]
I = mat2img(rand(UInt8, 16, 16, 3));
W = [GMT.cube_wall(Dict{Symbol,Any}(pairs(w)), lims) for w in [(image=I, x=5), (image=I, y=5), (image=I, z=5)]];
S = GMT.sort_walls(W, (false, false, true));
@test [count(w -> w.k == k, S) for k = 1:3] == [1, 2, 4]
@test S[1].box[1][1] >= 5 && S[1].box[2][1] >= 5	# Seen from SW the farthest piece is at NE ...
@test S[end].box[1][2] <= 5 && S[end].box[2][2] <= 5	# ... and the closest at SW
@test length(GMT.sort_walls([GMT.cube_wall(Dict{Symbol,Any}(pairs(w)), lims) for w in [(image=I, y=0), (image=I, x=10), (image=I, z=10)]], (true, false, true))) == 3
cubeplot([(image=I, x=5), (image=I, y=5), (image=I, z=5, x=(0,8))], region=(0,10,0,10,0,10), zsize=-6, view=(200,30))
@test_throws ErrorException cubeplot([(image=I, x=5, y=3)], region=(0,10,0,10,0,10))
@test_throws ErrorException cubeplot([(image=I, x=50)], region=(0,10,0,10,0,10))
@test_throws ErrorException cubeplot([(image=I, x=5)])

# The colormap of the top wall
C = makecpt(cube.range[5], cube.range[6]);
lims2 = Tuple(cube.range[1:4]);
cubetop(top, topshade, topcmap, zdown=false) =
	GMT.cube_top(GMT.cube_wrap(cube), Dict{Symbol,Any}(:top => top, :topshade => topshade, :topcmap => topcmap), C, lims2, false, zdown)
Gtop = mat2grid(Float32.([100x + 10y for y = 1:8, x = 1:8]), x=collect(range(lims2[1], lims2[2], 8)), y=collect(range(lims2[3], lims2[4], 8)));
for (t, shade) in ((nothing, false), (Gtop, true), (Gtop, false))	# A cube slice, a shaded slice and a grid
	Idef = cubetop(t, shade, nothing)
	Ihot = cubetop(t, shade, :hot)
	@test size(Idef) == size(Ihot)
	@test Idef.image != Ihot.image
end
@test cubetop(nothing, false, nothing).image == cubetop(nothing, false, C).image
cubeplot(cube, topcmap=:hot)

# The shading of the top wall given as a grid, or its file name
Gshade = grdgradient(Gtop, A=-45, N=:t);
I1 = cubetop(Gtop, true, nothing);
@test cubetop(Gtop, Gshade, nothing).image == I1.image
@test cubetop(nothing, Gshade, nothing, true).image == I1.image		# 'top' is not needed
gmtwrite("lixo_shade.grd", Gshade)
@test cubetop(nothing, "lixo_shade.grd", nothing, true).image == I1.image
rm("lixo_shade.grd")
Gshade2 = mat2grid(rand(Float32,8,8), x=collect(range(lims2[1], (lims2[1]+lims2[2])/2, 8)), y=collect(range(lims2[3], lims2[4], 8)));
@test_throws ErrorException cubetop(nothing, Gshade2, nothing)
cubeplot(cube, topshade=Gshade)

# Images made by GMT from Cartesian data have a proj4 = "+xy", which is not a PROJ string
I1 = grdimage(Gtop, A=true, B=:none, C=:hot);
@test I1.proj4 == "+xy"
@test getproj(I1, wkt=true) == ""
@test size(GMT.crop(I1, region=lims2)[1]) == size(I1)
cubeplot(cube, top=I1)

# Types of the options
cubeplot(cube, interp=1, topshade=0, show=0, coast=(shore=true,))	# 'interp' accepts integers
cubeplot!(cube, title="Second cube", xshift=18)
@test_throws ErrorException cubeplot(cube, title=1)
@test_throws ErrorException cubeplot(cube, top=1)
@test_throws ErrorException cubeplot("a.png", coast="yes")
@test_throws ErrorException cubeplot([(image=I, x=5)], region=(0,10,0,10,0,10), xlabel=:x)
cubeplot(cube, cmap=:hot, colorbar="xlabel=bla", coast=Dict(:shore => true))

# The functions that do the work must see only concrete types, so that they compile only once whatever the options types
cubeplot(mat2grid(rand(3,4,5)), topshade=1, interp=0.5, title="bla")		# A Float64 cube
cubeplot(I); cubeplot(GMT.TESTSDIR * "assets/seila_gray.jpg", I, back=true, show=0)
nspec(f) = count(!isnothing, Base.specializations(only(methods(f))))
@test all(f -> nspec(f) == 1, (GMT.cubeplot_grid, GMT.cubeplot_images, GMT.cubeplot_walls, GMT.cube_frame, GMT.cube_top, GMT.cube_side))
