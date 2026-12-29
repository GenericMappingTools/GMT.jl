# The functions that do the work must be compiled only ONCE, no matter the types (or keywords) that users send to the
# public ones. A failure here means that someone let a variety of types reach them again. Convert in the public (stub) method.
@testset "STUBS" begin

	println("	STUBS")
	# Count only those with code. Since Julia 1.14 an empty entry is left there for the type used in first call
	n_compiled(f) = count(s -> s !== nothing && isdefined(s, :cache), Base.specializations(only(methods(f))))

	c = [1. 0 0; 1.2 0 1; 1 0 2];	sq = [0. 0; 1 0; 1 1; 0 1; 0 0];	xyz = [1. 1 1; 2 5 3; 5 2 2; 4 4 6; 3 1 2]
	A = [(0:9.) sin.(0:9.) cos.(0:9.)]
	for T in (Float64, Float32)
		sphere(T(2));				sphere(1, n=2, center=(1, 2, 3))
		extrude(T.(sq), T(2));		extrude(mat2ds(T.(sq)), 2, base=1, closed=0)
		ellipse3D(T(2), 1);			ellipse3D(2, is2D=1, center=[1, 2], np=20)
		revolve(T.(c));				revolve(c', n=(0, 0, 1), closed=1, ang2=90)
		loft(T.(c), c .+ 3);		loft(c, c .+ 3, type="tri", closed=0)
		linearfitxy(T.(1:5), 1:5);	linearfitxy(1:5, T[1, 2, 4, 4, 5], sx=0.1, sy=T.(1:5))
		fill_between(T.(A), Vd=2);	fill_between(A[:, 1:2], 0, lw=1, Vd=2)
		isoutlier(T.([1, 1, 2, 50]));	isoutlier([1, 1, 2, 50], critic=2, threshold=[1, 99])
		lowess(T.(A[:, 1:2]));		lowess(1:10, A[:, 2], span=1)
		geodesic(T.([0 0; 30 50]), step=1000, unit=:k);		geodesic([0 0; 30 50], np=5)
		piechart(T.([1, 2, 3]), labelstyle=:none, Vd=2);	piechart([1, 2], labelstyle="none", colors="red,blue", Vd=2)
		violin(T.(A), Vd=2);		violin([A[:, 1], A[:, 2]], hbar=true, bandwidth=1, Vd=2)
		qqplot(T.(A[:, 1]), A[:, 2], Vd=2);					qqplot(A[:, 1], qqline=:fit, title="a", Vd=2)
		band(T.(A[:, 1:2]), width=1, Vd=2);					band(1:3, 1:3, width=(1, 2), lw=1, Vd=2)
		plotyy(T.(A[:, 1:2]), A[:, 1:2], Vd=2);				plotyy(mat2ds(A[:, 1:2]), [1 1; 2 2], title="a", Vd=2)
		bar3(mat2grid(T.(rand(5, 5))), Vd=2);				bar3(xyz, width=0.5, Vd=2)
		crop(mat2grid(T.(rand(9, 9))), region=(2, 5, 2, 5));	crop(mat2img(rand(UInt8, 9, 9)), R="2/5/2/5")
		triplot(T.(xyz), noplot=true);						triplot([1 1; 2 5; 5 2; 4 4], onlyedges=true, noplot=true)
		gridit(T.(xyz), R="0/6/0/6", I=1);					gridit(mat2ds(xyz), method=:mean, region=(0, 6, 0, 6), inc=1)
		surface(T.(xyz), R="0/6/0/6", I=1);					surface(mat2ds(xyz), region=(0, 6, 0, 6), inc=1, T=0.3)
	end
	cpt4dcw("PT,ES", [3, 5]);			cpt4dcw(["PT", "ES"], [3., 5], range=(1, 9))
	GMT.mk_legend(gap="-0.1i");			GMT.mk_legend(ncolumns=2, vline=(pen=1, offset=0))
	D = [mat2ds(sq, attrib=Dict("nome" => "a"), geom=wkbPolygon), mat2ds(sq .+ 3, attrib=Dict("nome" => "b"), geom=wkbPolygon)]
	@test length(filter(D, nome="a")) == 1
	@test length(filter(D, nome=("a", "b"), _nps=3)) == 2
	radar([0.5 0.5 0.6]);	radar([5 5 6], axeslimts=[10, 10, 10], labels=["a", "b", "c"], fill=true)

	for f in (GMT._sphere, GMT._extrude, GMT._ellipse3D, GMT._revolve, GMT._loft, GMT._linearfitxy, GMT._fill_between, GMT._isoutlier,
	          GMT._lowess, GMT._geodesic, GMT._piechart, GMT._violin, GMT._qqplot, GMT._band, GMT._plotyy, GMT._bar3, GMT._crop, GMT._triplot,
	          GMT._gridit, GMT._surface, GMT._cpt4dcw, GMT._mk_legend, GMT._getbyattrib, GMT.radar_helper)
		@test (string(f), n_compiled(f)) == (string(f), 1)
	end
end
