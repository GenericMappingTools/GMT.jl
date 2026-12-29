@testset "LOWESS" begin

	println("	LOWESS")
	
	x = sort(10 .* rand(100));
	y = sin.(x) .+ 0.5 * rand(100);
	ys = lowess(x, y, span=0.2);
	ys = lowess(mat2ds([x y]), span=0.2);
	@test lowess(Float32.([x y])) isa Matrix
	@test lowess(mat2ds(Float32.([x y]))) isa GMTdataset
	@test lowess(1:20, collect(1:20)) ≈ 1:20
end
