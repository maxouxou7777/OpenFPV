class_name ProceduralTextures
extends RefCounted
## Deterministic, self-contained procedural textures for the natural
## freestyle field and the main-menu drone preview. Everything is generated
## at runtime from FastNoiseLite so the project needs no heavy bitmap assets.

static var _cache: Dictionary = {}


static func grass() -> Texture2D:
	if _cache.has("grass"):
		return _cache["grass"]
	var size: int = 256
	var img := Image.create(size, size, true, Image.FORMAT_RGB8)
	var broad := _noise(11, 0.018, 4)
	var mid := _noise(12, 0.075, 3)
	var fine := _noise(13, 0.24, 2)
	var blade := _noise(14, 0.42, 1)
	var dark := Color(0.19, 0.31, 0.12)
	var base := Color(0.31, 0.46, 0.18)
	var light := Color(0.50, 0.60, 0.26)
	var dry := Color(0.62, 0.60, 0.34)
	for y in size:
		for x in size:
			var b: float = 0.5 + 0.5 * broad.get_noise_2d(x, y)
			var m: float = 0.5 + 0.5 * mid.get_noise_2d(x, y)
			var f: float = 0.5 + 0.5 * fine.get_noise_2d(x, y)
			var bl: float = 0.5 + 0.5 * blade.get_noise_2d(x * 0.55, y * 1.7)
			var col: Color = dark.lerp(base, clampf(b * 1.15, 0.0, 1.0))
			col = col.lerp(light, clampf(m * 0.85 + bl * 0.25, 0.0, 1.0))
			if bl > 0.68:
				col = col.lerp(light, (bl - 0.68) * 1.6)
			elif bl < 0.26:
				col = col.lerp(dark, (0.26 - bl) * 1.8)
			col = col.lerp(dry, clampf((f - 0.62) * 1.4, 0.0, 0.35))
			col = col * (0.88 + 0.22 * f)
			col.a = 1.0
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache["grass"] = tex
	return tex


static func dirt() -> Texture2D:
	if _cache.has("dirt"):
		return _cache["dirt"]
	var size: int = 256
	var img := Image.create(size, size, true, Image.FORMAT_RGB8)
	var broad := _noise(21, 0.025, 4)
	var mid := _noise(22, 0.11, 3)
	var grit := _noise(23, 0.4, 2)
	var dark := Color(0.27, 0.20, 0.14)
	var base := Color(0.40, 0.31, 0.21)
	var light := Color(0.54, 0.44, 0.31)
	var pebble := Color(0.66, 0.60, 0.50)
	for y in size:
		for x in size:
			var b: float = 0.5 + 0.5 * broad.get_noise_2d(x, y)
			var m: float = 0.5 + 0.5 * mid.get_noise_2d(x, y)
			var g: float = 0.5 + 0.5 * grit.get_noise_2d(x, y)
			var col: Color = dark.lerp(base, clampf(b * 1.2, 0.0, 1.0))
			col = col.lerp(light, clampf(m * 0.75, 0.0, 1.0))
			if g > 0.78:
				col = col.lerp(pebble, (g - 0.78) * 2.6)
			elif g < 0.18:
				col = col.lerp(dark, (0.18 - g) * 2.2)
			col = col * (0.9 + 0.18 * g)
			col.a = 1.0
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache["dirt"] = tex
	return tex


static func concrete() -> Texture2D:
	if _cache.has("concrete"):
		return _cache["concrete"]
	var size: int = 256
	var img := Image.create(size, size, true, Image.FORMAT_RGB8)
	var broad := _noise(31, 0.02, 4)
	var mid := _noise(32, 0.09, 3)
	var pores := _noise(33, 0.35, 1)
	var dark := Color(0.42, 0.43, 0.41)
	var base := Color(0.58, 0.59, 0.56)
	var light := Color(0.70, 0.71, 0.67)
	for y in size:
		for x in size:
			var b: float = 0.5 + 0.5 * broad.get_noise_2d(x, y)
			var m: float = 0.5 + 0.5 * mid.get_noise_2d(x, y)
			var p: float = 0.5 + 0.5 * pores.get_noise_2d(x, y)
			var col: Color = dark.lerp(base, clampf(b * 1.25, 0.0, 1.0))
			col = col.lerp(light, clampf(m * 0.55, 0.0, 1.0))
			if p < 0.16:
				col = col.lerp(dark * 0.72, (0.16 - p) * 4.0)
			elif p > 0.86:
				col = col.lerp(light, (p - 0.86) * 2.0)
			col.a = 1.0
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache["concrete"] = tex
	return tex


static func corrugated_metal() -> Texture2D:
	if _cache.has("metal"):
		return _cache["metal"]
	var size: int = 256
	var img := Image.create(size, size, true, Image.FORMAT_RGB8)
	var grime := _noise(41, 0.04, 3)
	var rust := _noise(42, 0.12, 2)
	var dark := Color(0.30, 0.34, 0.35)
	var base := Color(0.52, 0.56, 0.56)
	var light := Color(0.69, 0.72, 0.71)
	var rust_col := Color(0.42, 0.29, 0.20)
	for y in size:
		for x in size:
			var rib: float = 0.5 + 0.5 * sin(float(x) * TAU / 16.0)
			var g: float = 0.5 + 0.5 * grime.get_noise_2d(x, y)
			var r: float = 0.5 + 0.5 * rust.get_noise_2d(x, y)
			var col: Color = dark.lerp(base, rib)
			col = col.lerp(light, clampf(g * 0.55 + (rib - 0.5) * 0.25, 0.0, 1.0))
			if r > 0.72:
				col = col.lerp(rust_col, (r - 0.72) * 1.4)
			col = col * (0.9 + 0.16 * g)
			col.a = 1.0
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache["metal"] = tex
	return tex


static func bark() -> Texture2D:
	if _cache.has("bark"):
		return _cache["bark"]
	var size: int = 128
	var img := Image.create(size, size, true, Image.FORMAT_RGB8)
	var streaks := _noise(51, 0.08, 3)
	var fine := _noise(52, 0.3, 2)
	var dark := Color(0.20, 0.15, 0.11)
	var base := Color(0.31, 0.24, 0.17)
	var light := Color(0.43, 0.35, 0.25)
	for y in size:
		for x in size:
			var s: float = 0.5 + 0.5 * streaks.get_noise_2d(x * 0.45, y * 2.6)
			var f: float = 0.5 + 0.5 * fine.get_noise_2d(x, y)
			var col: Color = dark.lerp(base, clampf(s * 1.3, 0.0, 1.0))
			col = col.lerp(light, clampf((s - 0.55) * 2.0 + f * 0.2, 0.0, 1.0))
			col = col * (0.86 + 0.24 * f)
			col.a = 1.0
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache["bark"] = tex
	return tex


static func carbon_fiber() -> Texture2D:
	if _cache.has("carbon"):
		return _cache["carbon"]
	var size: int = 128
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var c0 := Color(0.055, 0.060, 0.064)
	var c1 := Color(0.135, 0.145, 0.150)
	var c2 := Color(0.095, 0.103, 0.108)
	for y in size:
		for x in size:
			var cell_x: int = int(x / 8.0)
			var cell_y: int = int(y / 8.0)
			var checker: bool = ((cell_x + cell_y) % 2) == 0
			var along: float = float(y % 8) / 7.0 if checker else float(x % 8) / 7.0
			var col: Color = c0.lerp(c1 if checker else c2, 0.35 + 0.55 * along)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache["carbon"] = tex
	return tex


static func _noise(seed_value: int, frequency: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = frequency
	n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	n.fractal_octaves = maxi(1, octaves)
	n.fractal_gain = 0.5
	return n
