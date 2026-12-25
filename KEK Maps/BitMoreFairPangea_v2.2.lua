-- >>> CITY STATE QUALITY (shared by every KEK map; source: mirror-map/CityStateQuality.lua,
-- pasted into each script by tools/sync_csq.py - edit there, then run it) <<<
-- User 11-16: a city state has at most 1 luxury within 3 tiles (Mercantile ones
-- 2), and a "City states" map option: Poor / Normal / Rich. Runs last, on the
-- finished map. No dice: on mirror maps twins get exactly the same treatment
-- (choices are ordered by distance, then by the smaller of a plot and its twin).
CSQ_VALUES = {
	{"Poor", "City states get little: at most 1 food resource within 2 tiles. Always at most 1 luxury (Mercantile 2)."},
	{"Game's normal", "The city states as the game makes them. Always at most 1 luxury within 3 tiles (Mercantile 2)."},
	{"Not terrible", "No hopeless city states: at least 3 food resources within 2 tiles. Always at most 1 luxury (Mercantile 2)."},
	{"Good", "Every city state gets extra food resources within 2 tiles: 3 extra, 2 if it is on the coast or fresh water, 1 if both. Always at most 1 luxury (Mercantile 2)."},
};
function CSQ_OptionDef()
	return {Name = "City states", Values = CSQ_VALUES, DefaultValue = 2, SortPriority = 99};	-- maps may set their own default
end

function CSQ_Level()
	-- the option is always the LAST one in the map's list
	local ok, n = pcall(function() return #GetMapScriptInfo().CustomOptions end);
	if not ok or n == nil or n < 1 then return 2 end
	local v = Map.GetCustomOption(n);
	if v == nil or v < 1 or v > 4 then return 2 end
	return v;
end

function CSQ_Trait(id)
	local ok, t = pcall(function() return Players[id]:GetMinorCivTrait() end);
	if ok and t ~= nil and t >= 0 then return t end
	local ok2, t2 = pcall(function()
		local row = GameInfo.MinorCivilizations[PreGame.GetMinorCivType(id)];
		if row == nil then return -1 end
		local tr = GameInfo.MinorCivTraits[row.MinorCivTrait];
		return tr and tr.ID or -1;
	end);
	if ok2 and t2 ~= nil then return t2 end
	return -1;
end

function CSQ_Run(level, twinOf)
	-- level 1 poor / 2 normal / 3 not terrible / 4 good; twinOf(plotIndex) -> mirror twin index or nil
	local iW, iH = Map.GetGridSize();
	local function Idx(p) return p:GetY() * iW + p:GetX() end
	local function Key(i)
		if twinOf ~= nil then
			local t = twinOf(i);
			if t ~= nil and t >= 0 and t < i then return t end
		end
		return i;
	end
	local mercantile = GameInfo.MinorCivTraits and GameInfo.MinorCivTraits["MINOR_TRAIT_MERCANTILE"];
	local mercID = mercantile and mercantile.ID or -99;
	local majors = {};
	for id = 0, GameDefines.MAX_MAJOR_CIVS - 1 do
		local p = Players[id];
		local ok, sp = pcall(function() return p ~= nil and p:IsEverAlive() and p:GetStartingPlot() end);
		if ok and sp then table.insert(majors, sp) end
	end
	local function NearMajor(p)
		for _, m in ipairs(majors) do
			if Map.PlotDistance(m:GetX(), m:GetY(), p:GetX(), p:GetY()) <= 3 then return true end
		end
		return false;
	end
	local function Ring(x, y, r1, r2)
		local out = {};
		for dy = -r2, r2 do
			for dx = -r2 - 1, r2 + 1 do
				local p = Map.GetPlot(x + dx, y + dy);
				if p ~= nil then
					local d = Map.PlotDistance(x, y, p:GetX(), p:GetY());
					if d >= r1 and d <= r2 then table.insert(out, {p, d}) end
				end
			end
		end
		table.sort(out, function(a, b)
			if a[2] ~= b[2] then return a[2] < b[2] end
			return Key(Idx(a[1])) < Key(Idx(b[1]));
		end);
		return out;
	end
	local function Usage(r)
		if r == -1 or GameInfo.Resources[r] == nil then return nil end
		return GameInfo.Resources[r].ResourceUsage;
	end
	local function IsFood(r)
		local row = r ~= -1 and GameInfo.Resources[r] or nil;
		return row ~= nil and row.ResourceUsage == 0 and row.Type ~= "RESOURCE_STONE" and row.Type ~= "RESOURCE_MARBLE";
	end
	local function Res(t) local row = GameInfo.Resources[t]; return row and row.ID or nil end
	local function FoodFor(p)
		-- a food resource that suits the plot (no dice), or nil
		if p:IsMountain() or p:GetImprovementType() ~= -1 or p:GetResourceType(-1) ~= -1 then return nil end
		local T, F = TerrainTypes, FeatureTypes;
		local t, f = p:GetTerrainType(), p:GetFeatureType();
		if p:IsWater() then
			if not p:IsLake() and t == T.TERRAIN_COAST and f == F.NO_FEATURE then return Res("RESOURCE_FISH") end
			return nil;
		end
		if f == F.FEATURE_FOREST and (t == T.TERRAIN_TUNDRA or t == T.TERRAIN_PLAINS or t == T.TERRAIN_GRASS) then return Res("RESOURCE_DEER") end
		if f == F.FEATURE_JUNGLE then return Res("RESOURCE_BANANA") end
		if f ~= F.NO_FEATURE then return nil end
		if p:IsHills() then
			if t == T.TERRAIN_GRASS or t == T.TERRAIN_PLAINS or t == T.TERRAIN_DESERT or t == T.TERRAIN_TUNDRA then return Res("RESOURCE_SHEEP") end
			return nil;
		end
		if t == T.TERRAIN_PLAINS then return Res("RESOURCE_WHEAT") end
		if t == T.TERRAIN_GRASS then return Res("RESOURCE_COW") end
		if t == T.TERRAIN_TUNDRA then return Res("RESOURCE_DEER") end
		return nil;
	end
	local function Set(p, r, amt)
		-- on mirror maps the twin plot gets the same
		p:SetResourceType(r, amt or 0);
		if twinOf ~= nil then
			local t = twinOf(Idx(p));
			if t ~= nil and t >= 0 and t ~= Idx(p) then Map.GetPlotByIndex(t):SetResourceType(r, amt or 0) end
		end
	end
	local log = {cs = 0, luxOff = 0, foodOff = 0, foodOn = 0};
	-- the city states to treat: on mirror maps only one of each twin pair (the
	-- one with the smaller plot index); its changes are copied to the twin
	local list = {};
	for id = GameDefines.MAX_MAJOR_CIVS, GameDefines.MAX_CIV_PLAYERS - 1 do
		local pl = Players[id];
		local ok, sp = pcall(function() return pl ~= nil and pl:IsEverAlive() and pl:GetStartingPlot() end);
		if ok and sp then
			local i = Idx(sp);
			local t = twinOf and twinOf(i) or nil;
			if t == nil or t < 0 or t >= i then table.insert(list, {id, sp}) end
		end
	end
	-- pass 1: every city state's own nearest luxury (Mercantile: 2) is protected
	local protected = {};
	for _, c in ipairs(list) do
		local maxLux = (CSQ_Trait(c[1]) == mercID) and 2 or 1;
		local n = 0;
		for _, e in ipairs(Ring(c[2]:GetX(), c[2]:GetY(), 1, 3)) do
			if n < maxLux and Usage(e[1]:GetResourceType(-1)) == 2 then protected[Idx(e[1])] = true; n = n + 1 end
		end
	end
	for _, c in ipairs(list) do
		local id, sp = c[1], c[2];
		do
			log.cs = log.cs + 1;
			local x, y = sp:GetX(), sp:GetY();
			local around = Ring(x, y, 1, 3);
			-- luxuries: keep the nearest 1 (Mercantile 2), and any other city state's own one
			local maxLux = (CSQ_Trait(id) == mercID) and 2 or 1;
			local kept = 0;
			for _, e in ipairs(around) do
				local p = e[1];
				if Usage(p:GetResourceType(-1)) == 2 then
					if kept < maxLux or NearMajor(p) or protected[Idx(p)] then
						kept = kept + 1;
					else
						Set(p, -1); log.luxOff = log.luxOff + 1;
					end
				end
			end
			if level == 1 then
				local food = 0;
				for _, e in ipairs(around) do
					local p = e[1];
					if e[2] <= 2 and IsFood(p:GetResourceType(-1)) then
						food = food + 1;
						if food > 1 and not NearMajor(p) then Set(p, -1); log.foodOff = log.foodOff + 1 end
					end
				end
			elseif level == 3 then
				local food = 0;
				for _, e in ipairs(around) do
					if e[2] <= 2 and IsFood(e[1]:GetResourceType(-1)) then food = food + 1 end
				end
				for _, e in ipairs(around) do
					if food >= 3 then break end	-- 1.9 t6 (user): Rich = 3 food (was 4)
					if e[2] <= 2 and not NearMajor(e[1]) then
						local r = FoodFor(e[1]);
						if r ~= nil then Set(e[1], r, 1); food = food + 1; log.foodOn = log.foodOn + 1 end
					end
				end
			elseif level == 4 then
				-- "Good" (user, 1.9 t23): extra food on top of what is there: 3, 2 when on
				-- the coast or fresh water, 1 when both. Nearest tiles first (ring 3 if 1-2 are full).
				local extra = 3;
				if sp:IsCoastalLand() then extra = extra - 1 end
				if sp:IsFreshWater() then extra = extra - 1 end
				-- and never less than "Not terrible": at least 3 food within 2 tiles
				local food = 0;
				for _, e in ipairs(around) do
					if e[2] <= 2 and IsFood(e[1]:GetResourceType(-1)) then food = food + 1 end
				end
				local want = math.max(3, food + extra);
				for _, e in ipairs(around) do
					if food >= want then break end
					if not NearMajor(e[1]) then
						local r = FoodFor(e[1]);
						if r ~= nil then Set(e[1], r, 1); food = food + 1; log.foodOn = log.foodOn + 1 end
					end
				end
			end
		end
	end
	print("City states (level " .. level .. "):", log.cs, "city states, luxuries removed", log.luxOff,
		"food removed", log.foodOff, "food added", log.foodOn);
end
-- <<< CITY STATE QUALITY END >>>
------------------------------------------------------------------------------
--	FILE:	 BitMoreFairPangea.lua
--	AUTHOR:  KEK multiplayer community (2026), built on Firaxis' Pangaea.lua
--	         (Bob Thomas)
--	PURPOSE: The game's own Pangaea (same land, options, sizes, wrap), with
--	         fewer hopeless starts. NOT mirrored.
--	         1. Terrain, whole map, light: a few extra hills on tundra and non-jungle grassland.
--	            Thin dry open plains by about 5%; thinning river systems is optional.
--	         2. Start lifts, only for starts that fail a check (a start that
--	            passes is not touched; luxuries are never added):
--	            - majority grassland or tundra: 2 hills within 2 tiles; jungle: 1; plains: 0.
--	              Coastal capitals get an adjacent hill, preferably on the shoreline;
--	            - at least 2 food bonus resources within 3 tiles (weak start: 3);
--	            - a start whose luxuries within 2 tiles are all plantation
--	              ("calendar") luxuries and has no food bonus within 2 tiles
--	              gets one food bonus within 2 tiles;
--	            - weak start (40%+ of the land within 2 tiles is flat tundra,
--	              snow or flat desert without flood plains): also up to 2 snow
--	              tiles within 2 tiles become tundra.
--	         0. Continent shape: a snaky continent (thin arms all over the map,
--	            big inland seas) is rolled again on Normal; Broader favors fuller continents.
--	         3. Strategic Balance (the default resource setting here): every
--	            capital gets Horses, Iron, Coal (7) and Aluminium (3) within
--	            3 tiles.
--	         Deterministic: only Map.Rand is used (multiplayer safe).
------------------------------------------------------------------------------
--	Copyright (c) 2010 Firaxis Games, Inc. All rights reserved.
--	KEK additions (2026) are free to use and change.
------------------------------------------------------------------------------

include("MapGenerator");
include("FractalWorld");
include("FeatureGenerator");
include("TerrainGenerator");

------------------------------------------------------------------------------
-- Continent shape: how snaky the biggest landmass may be (see FairCoastShape).
FAIR_MAX_STRINGY = 4.5;	-- standard size (80 wide): round about 1-2, ordinary Pangaea 2.5-3.5, snaky 4.5+ (1.2: was 3.6 = too many round blobs, crowded)
FAIR_SHAPE_TRIES = 6;	-- snaky continents rolled again at most this often
FAIR_SHAPE_OF_OPTION = {4, 6, 3};	-- 1.9 t28: option value -> the old shape numbers (4 broader/no huge seas, 6 compact, 3 broader)
function FairShape()
	local v = Map.GetCustomOption(7) or 1;
	return FAIR_SHAPE_OF_OPTION[v] or 4;
end
FAIR_LAND_FIXED = 6;	-- 1.9 t14 (user): the Land option is hidden, always -10 % land
FAIR_RIVERS_FIXED = 3;	-- 1.9 t14 (user): the Rivers option is hidden, always "10% fewer"
FAIR_LAND_PERCENT = {10, 5, 0, -5, -10, -15, -20, -25};	-- 1.9 t21: one Land option (was a second "Less land, same spacing")
FAIR_LAND_SPACING_FLOOR = 0;	-- 1.9 t24 (user: "-10 % spawns pretty close, trimmed into a square"): was -10	-- 1.9 t21: below this the continent is not shrunk further before the starts;
--	-- the rest is cut away as bays after the capitals are placed (FairCarveBetween), so players stay as far apart as on -10 %	-- 1.9 t16: + -15 / -20 (user)
--	-- option "Land": Normal (default) / +5% / +7.5% / +10% / -5% / -10% land tiles
FAIR_MOUNTAIN_CUT_PERCENT = 0;	-- (user 11-16: 0, keep the game's chains) share of mountains (inside the thickest chains) that become passes (hills)
FAIR_CAPITAL_MOUNTAINS_MAX = 8;	-- at most this many mountains within 4 tiles of a capital
------------------------------------------------------------------------------
local function FairCoastShape(areaID, measureFill)
	-- Coast tiles of the continent compared with the coast of a round continent
	-- of the same size (a hex disk of N tiles has about sqrt(12 N) coast tiles):
	-- about 1 = round, higher = long thin arms, inland seas, many inlets.
	local iW, iH = Map.GetGridSize();
	local land, coast = 0, 0;
	local columns, minY, maxY = {}, iH, -1;
	for y = 0, iH - 1 do
		for x = 0, iW - 1 do
			local plot = Map.GetPlot(x, y);
			if plot:GetArea() == areaID and not plot:IsWater() then
				land = land + 1;
				if measureFill then
					columns[x] = true;
					minY, maxY = math.min(minY, y), math.max(maxY, y);
				end
				for direction = 0, DirectionTypes.NUM_DIRECTION_TYPES - 1 do
					local adj = Map.PlotDirection(x, y, direction);
					if adj ~= nil and adj:IsWater() then
						coast = coast + 1;
						break
					end
				end
			end
		end
	end
	local stringiness = coast / math.sqrt(12 * math.max(1, land));
	if not measureFill then return stringiness end
	-- Ignore the widest gap of empty columns, even when it crosses the map seam.
	local gap, longest = 0, 0;
	for x = 0, 2 * iW - 1 do
		gap = columns[x % iW] and 0 or gap + 1;
		longest = math.max(longest, gap);
	end
	return stringiness, land / ((iW - longest) * (maxY - minY + 1));
end
------------------------------------------------------------------------------
function GetMapScriptInfo()
	local world_age, temperature, rainfall, sea_level, resources = GetCoreMapOptions()
	-- Same lists as Pangaea. Defaults (user, 11-16): 3 Billion Years, midway between Temperate and Cool,
	-- Normal rainfall, Low sea level, Strategic Balance, Normal land.
	world_age.DefaultValue = 2;	-- 2.1 (user): 4 Billion Years is the recommended default (was 3)
	temperature.Values = {temperature.Values[1], "Normal (between Temperate and Cool)",
		temperature.Values[2], temperature.Values[3], temperature.Values[4]};
	temperature.DefaultValue = 3;	-- 1.6: Temperate
	rainfall.DefaultValue = 2;
	sea_level.DefaultValue = 1;	-- 1.9 t14 (user's chosen defaults: Low sea, land fixed -10 %); t9 (user: "1560 land is way too much"): the game's Normal sea level (was Low)
	resources.DefaultValue = 5;
	local bays = "Players are placed as on Normal, then bays are cut in from the coast where land is 6+ tiles from every capital: less land, players as far apart as on Normal.";
	local land = {
		Name = "Land",
		Values = {
			{"+10% land", "A bigger continent before the players are placed."},
			{"+5% land", "A bigger continent before the players are placed."},
			{"Normal (the game's Pangaea)", "As much land as the game's Pangaea."},
			{"-5% land", bays},
			{"-10% land (recommended)", bays},
			{"-15% land", bays},
			{"-20% land", bays},
			{"-25% land", bays},
		},
		DefaultValue = 5,	-- 1.9.1 t14 (user): -10 % recommended and default (t9: Normal; 1.9 t21: -15 %)
		SortPriority = 1,
	};
	local shape = {
		Name = "Continent shape",
		Values = {
			{"Pangaea", "A broad continent with bays and peninsulas. Small lakes and up to two small inland seas can stay; a continent with a bigger enclosed sea is made again."},
			{"Compact Pangaea", "One round, solid continent with few long arms; no lakes or inland seas."},
			{"Pangaea with inland seas", "A broad continent; big enclosed seas that form are kept."},
		},
		DefaultValue = 1,	-- 1.9 t28 (user): only three shapes, plain names
		SortPriority = 3,
	};
	local rivers = {
		Name = "Rivers",
		Values = {
			{"Normal", "Rivers as before: new rivers only in very big areas without fresh water."},
			{"Fill dry areas", "New rivers wherever a larger area has no river or lake nearby, so fresh water is spread more evenly (about a quarter more land on a river)."},
		},
		DefaultValue = 1,	-- 1.9.1 t12 (user: "i want an option for the rivers")
		SortPriority = 8,
	};
	local mountainCap = {
		Name = "Mountain clumps",
		Values = {
			{"Game's own", "Keep every mountain the map makes."},
			{"Thinner clumps", "Break up thick mountain blocks: no mountain keeps more than 3 mountain neighbours. Chains stay."},
			{"No clumps", "Mountains only as chains and single peaks: no mountain keeps more than 2 mountain neighbours."},
			{"Game's own, fewer", "The game's own mountains, a bit under half taken away: no range bigger than 9 tiles, and some small groups removed. Medium ranges, small groups and single peaks all still appear."},
		},
		DefaultValue = 4,	-- 2.0 (user): "Game's own, fewer" is the standard (1.7-1.9: Thinner clumps)
		SortPriority = 5,
	};
	local forests = {
		Name = "Forest and jungle",
		Values = {
			{"Game's own", "As many forests and jungles as the map makes."},
			{"5% fewer", "5% of forest and jungle tiles removed, from the thickest woods first."},
			{"10% fewer", "10% of forest and jungle tiles removed, from the thickest woods first."},
		},
		DefaultValue = 1,
		SortPriority = 6,
	};
	local tundra = {
		Name = "Tundra",
		Values = {
			{"Improved", "The game's tundra, made better: more hills, forest, rivers, Deer and Sheep. Snow as the game makes it, except none within 3 tiles of a capital."},
			{"Game's own", "Tundra and snow exactly as the game makes them."},
		},
		DefaultValue = 1,
		SortPriority = 7,
	};
	local csq = CSQ_OptionDef();
	csq.DefaultValue = 3;	-- 1.9 t14 (user): "Not terrible" by default on this map
	return {
		Name = "KEK BitMoreFairPangea 2.2",
		Description = "RECOMMENDED: 4 Billion Years, Land -10%. The game's Pangaea, fairer: players 12+ tiles apart (less land comes off as bays, not by moving players closer), slot order gives no start-bias advantage, no 1-tile land bridges, no big areas without rivers, fewer weak starts and the best starts capped, city states spread out with one luxury each and food (option), Tundra option, the game's mountains but fewer (option), Strategic Balance adds Coal and Aluminium near every capital.",
		IsAdvancedMap = false,
		IconIndex = 0,
		SortIndex = 2,
		CustomOptions = {world_age, temperature, rainfall, sea_level, resources, land, shape, mountainCap, forests, tundra, rivers, csq},
	}
end
------------------------------------------------------------------------------

------------------------------------------------------------------------------
------------------------------------------------------------------------------
PangaeaFractalWorld = {};
------------------------------------------------------------------------------
function PangaeaFractalWorld.Create(fracXExp, fracYExp)
	local gridWidth, gridHeight = Map.GetGridSize();
	
	local data = {
		InitFractal = FractalWorld.InitFractal,
		ShiftPlotTypes = FractalWorld.ShiftPlotTypes,
		ShiftPlotTypesBy = FractalWorld.ShiftPlotTypesBy,
		DetermineXShift = FractalWorld.DetermineXShift,
		DetermineYShift = FractalWorld.DetermineYShift,
		GenerateCenterRift = FractalWorld.GenerateCenterRift,
		GeneratePlotTypes = PangaeaFractalWorld.GeneratePlotTypes,	-- Custom method
		
		iFlags = Map.GetFractalFlags(),
		
		fracXExp = fracXExp,
		fracYExp = fracYExp,
		
		iNumPlotsX = gridWidth,
		iNumPlotsY = gridHeight,
		plotTypes = table.fill(PlotTypes.PLOT_OCEAN, gridWidth * gridHeight)
	};
		
	return data;
end	
------------------------------------------------------------------------------
function PangaeaFractalWorld:GeneratePlotTypes(args)
	if(args == nil) then args = {}; end
	
	local sea_level_low = 63;
	local sea_level_normal = 68;
	local sea_level_high = 73;
	local world_age_old = 2;
	local world_age_normal = 3;
	local world_age_new = 5;
	--
	local extra_mountains = 6;
	local grain_amount = 3;
	local adjust_plates = 1.3;
	local shift_plot_types = true;
	local tectonic_islands = true;
	local hills_ridge_flags = self.iFlags;
	local peaks_ridge_flags = self.iFlags;
	local has_center_rift = false;
	
	local sea_level = Map.GetCustomOption(4)
	if sea_level == 4 then
		sea_level = 1 + Map.Rand(3, "Random Sea Level - Lua");
	end
	local world_age = Map.GetCustomOption(1)
	if world_age == 4 then
		world_age = 1 + Map.Rand(3, "Random World Age - Lua");
	end

	-- Set Sea Level according to user selection.
	local water_percent = sea_level_normal;
	if sea_level == 1 then -- Low Sea Level
		water_percent = sea_level_low
	elseif sea_level == 3 then -- High Sea Level
		water_percent = sea_level_high
	else -- Normal Sea Level
	end
	-- BitMoreFair: option "Land" adjusts the land target relative to this sea level.
	local landExtra = math.max(FAIR_LAND_PERCENT[Map.GetCustomOption(6) or 5] or 0, FAIR_LAND_SPACING_FLOOR);
	local water_percent_normal = water_percent;
	water_percent = 100 - (100 - water_percent) * (100 + landExtra) / 100;

	-- Set values for hills and mountains according to World Age chosen by user.
	local adjustment = world_age_normal;
	if world_age == 3 then -- 5 Billion Years
		adjustment = world_age_old;
		adjust_plates = adjust_plates * 0.75;
	elseif world_age == 1 then -- 3 Billion Years
		adjustment = world_age_new;
		adjust_plates = adjust_plates * 1.5;
	else -- 4 Billion Years
	end
	-- Apply adjustment to hills and peaks settings.
	local hillsBottom1 = 28 - adjustment;
	local hillsTop1 = 28 + adjustment;
	local hillsBottom2 = 72 - adjustment;
	local hillsTop2 = 72 + adjustment;
	local hillsClumps = 1 + adjustment;
	local hillsNearMountains = 91 - (adjustment * 2) - extra_mountains;
	local mountains = 97 - adjustment - extra_mountains;

	-- Hills and Mountains handled differently according to map size - Bob
	local WorldSizeTypes = {};
	for row in GameInfo.Worlds() do
		WorldSizeTypes[row.Type] = row.ID;
	end
	local sizekey = Map.GetWorldSize();
	-- Fractal Grains
	local sizevalues = {
		[WorldSizeTypes.WORLDSIZE_DUEL]     = 3,
		[WorldSizeTypes.WORLDSIZE_TINY]     = 3,
		[WorldSizeTypes.WORLDSIZE_SMALL]    = 4,
		[WorldSizeTypes.WORLDSIZE_STANDARD] = 4,
		[WorldSizeTypes.WORLDSIZE_LARGE]    = 5,
		[WorldSizeTypes.WORLDSIZE_HUGE]		= 5
	};
	local grain = sizevalues[sizekey] or 3;
	-- Tectonics Plate Counts
	local platevalues = {
		[WorldSizeTypes.WORLDSIZE_DUEL]		= 6,
		[WorldSizeTypes.WORLDSIZE_TINY]     = 9,
		[WorldSizeTypes.WORLDSIZE_SMALL]    = 12,
		[WorldSizeTypes.WORLDSIZE_STANDARD] = 18,
		[WorldSizeTypes.WORLDSIZE_LARGE]    = 24,
		[WorldSizeTypes.WORLDSIZE_HUGE]     = 30
	};
	local numPlates = platevalues[sizekey] or 5;
	-- Add in any plate count modifications passed in from the map script. - Bob
	numPlates = numPlates * adjust_plates;

	-- Generate continental fractal layer and examine the largest landmass. Reject
	-- the result until the largest landmass occupies 84% or more of the total land.
	local done = false;
	local iAttempts = 0;
	local shape = FairShape();
	local coastLimit = FAIR_MAX_STRINGY * math.pow(self.iNumPlotsX / 80, 0.7);
	local broader = shape >= 3;
	local compact = shape == 6;	-- "Compact Pangaea": stricter shape test, more tries, coarse grain
	local shapeTries = compact and 10 or (broader and 3 or FAIR_SHAPE_TRIES);
	fair_shapeLog, fair_shapeRejects, fair_bestShape = "", 0, nil;
	fair_seaRerolls, fair_bestSea = 0, nil;
	local iWaterThreshold, biggest_area, iNumTotalLandTiles, iNumBiggestAreaTiles, iBiggestID;
	while done == false do
		local grain_dice = Map.Rand(7, "Continental Grain roll - LUA Pangaea");
		if grain_dice < 4 or compact then
			grain_dice = 1;
		else
			grain_dice = 2;
		end
		local rift_dice = Map.Rand(3, "Rift Grain roll - LUA Pangaea");
		if rift_dice < 1 then
			rift_dice = -1;
		end
		
		self.continentsFrac = nil;
		self:InitFractal{continent_grain = grain_dice, rift_grain = rift_dice};
		-- BitMoreFair: the fractal has only 256 heights, so nearby Land options
		-- (+5% / +7.5%) would fall on the same coast. A finer height (own height,
		-- then the neighbours' sum, which keeps the coast smooth) and an exact
		-- percentile give every option its own land amount.
		self.fairFine, iWaterThreshold = FairFineHeights(self.continentsFrac, self.iNumPlotsX, self.iNumPlotsY, water_percent, water_percent_normal);

		iNumTotalLandTiles = 0;
		for x = 0, self.iNumPlotsX - 1 do
			for y = 0, self.iNumPlotsY - 1 do
				local i = y * self.iNumPlotsX + x;
				local val = self.fairFine[i];
				if(val <= iWaterThreshold) then
					self.plotTypes[i] = PlotTypes.PLOT_OCEAN;
				else
					self.plotTypes[i] = PlotTypes.PLOT_LAND;
					iNumTotalLandTiles = iNumTotalLandTiles + 1;
				end
			end
		end

		SetPlotTypes(self.plotTypes);
		Map.RecalculateAreas();
		
		biggest_area = Map.FindBiggestArea(false);
		iNumBiggestAreaTiles = biggest_area:GetNumTiles();
		-- Now test the biggest landmass to see if it is large enough.
		-- 1.9 t24 (user: "a large disconnected island screws the map"): the main continent
		-- holds FAIR_MAIN_SHARE of the land (the game: 84 %) and no other landmass is bigger
		-- than FAIR_ISLAND_MAX of it; small islands stay.
		if iNumBiggestAreaTiles >= iNumTotalLandTiles * FAIR_MAIN_SHARE
			and FairSecondLandmass(biggest_area:GetID()) <= iNumTotalLandTiles * FAIR_ISLAND_MAX then
			-- BitMoreFair: a snaky continent (long thin arms, a big inland sea) is
			-- rolled again, up to FAIR_SHAPE_TRIES times; then the least snaky one
			-- seen is used. Ordinary peninsulas pass, so maps still differ.
			local stringy, fill = FairCoastShape(biggest_area:GetID(), broader);
			local score = stringy / coastLimit;
			if broader then
				-- Prefer land occupying at least half its bounding rectangle.
				-- Compare at most three natural Pangaeas; never straighten the coast.
				if compact then
					score = math.max(stringy / (coastLimit * 0.70), 0.62 / fill);
				else
					score = math.max(score, 0.50 / fill);
				end
			end
			fair_shapeLog = (fair_shapeLog or "") .. string.format("%.2f ", stringy);
			-- 1.9.1 t2 (user: "water turning into land might mean huge pangaeas, rather
			-- reroll"): a continent around an enclosed sea bigger than FAIR_INLAND_SEA_MAX is
			-- rolled again (up to FAIR_SEA_REROLLS times, not counted as a shape try);
			-- filling it in is only the last resort.
			local bigSea = (shape == 4 or shape == 6) and FairBiggestEnclosedSea() or 0;
			if bigSea > FAIR_SEA_FILL_OK and fair_seaRerolls < FAIR_SEA_REROLLS then
				fair_seaRerolls = fair_seaRerolls + 1;
				if fair_bestSea == nil or bigSea < fair_bestSea.big then
					local copy = {};
					for i = 0, self.iNumPlotsX * self.iNumPlotsY - 1 do copy[i] = self.plotTypes[i] end
					fair_bestSea = {big = bigSea, frac = self.continentsFrac, fine = self.fairFine, threshold = iWaterThreshold, plots = copy};
				end
			elseif bigSea > FAIR_SEA_FILL_OK and fair_bestSea ~= nil then
				-- out of rerolls: the roll with the smallest enclosed sea, not this one
				local b = fair_bestSea;
				self.continentsFrac, self.fairFine, iWaterThreshold = b.frac, b.fine, b.threshold;
				for i = 0, self.iNumPlotsX * self.iNumPlotsY - 1 do self.plotTypes[i] = b.plots[i] end
				SetPlotTypes(self.plotTypes);
				Map.RecalculateAreas();
				iBiggestID = Map.FindBiggestArea(false):GetID();
				done = true;
			elseif shape == 2 or score <= 1 then
				done = true;
				iBiggestID = biggest_area:GetID();
			else
				fair_shapeRejects = (fair_shapeRejects or 0) + 1;
				if fair_bestShape == nil or score < fair_bestShape.score then
					local copy = {};
					for i = 0, self.iNumPlotsX * self.iNumPlotsY - 1 do copy[i] = self.plotTypes[i] end
					fair_bestShape = {score = score, frac = self.continentsFrac, fine = self.fairFine, threshold = iWaterThreshold, plots = copy};
				end
				if fair_shapeRejects >= shapeTries then
					local b = fair_bestShape;
					self.continentsFrac, self.fairFine, iWaterThreshold = b.frac, b.fine, b.threshold;
					for i = 0, self.iNumPlotsX * self.iNumPlotsY - 1 do self.plotTypes[i] = b.plots[i] end
					SetPlotTypes(self.plotTypes);
					Map.RecalculateAreas();
					iBiggestID = Map.FindBiggestArea(false):GetID();
					done = true;
				end
			end
		end
		iAttempts = iAttempts + 1;
		
		--[[ Printout for debug use only
		print("-"); print("--- Pangaea landmass generation, Attempt#", iAttempts, "---");
		print("- This attempt successful: ", done);
		print("- Total Land Plots in world:", iNumTotalLandTiles);
		print("- Land Plots belonging to biggest landmass:", iNumBiggestAreaTiles);
		print("- Percentage of land belonging to Pangaea: ", 100 * iNumBiggestAreaTiles / iNumTotalLandTiles);
		print("- Continent Grain for this attempt: ", grain_dice);
		print("- Rift Grain for this attempt: ", rift_dice);
		print("- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -");
		print(".");
		]]--
	end
	
	-- Generate fractals to govern hills and mountains
	self.hillsFrac = Fractal.Create(self.iNumPlotsX, self.iNumPlotsY, grain, self.iFlags, self.fracXExp, self.fracYExp);
	self.mountainsFrac = Fractal.Create(self.iNumPlotsX, self.iNumPlotsY, grain, self.iFlags, self.fracXExp, self.fracYExp);
	self.hillsFrac:BuildRidges(numPlates, hills_ridge_flags, 1, 2);
	self.mountainsFrac:BuildRidges((numPlates * 2) / 3, peaks_ridge_flags, 6, 1);
	-- Get height values
	local iHillsBottom1 = self.hillsFrac:GetHeight(hillsBottom1);
	local iHillsTop1 = self.hillsFrac:GetHeight(hillsTop1);
	local iHillsBottom2 = self.hillsFrac:GetHeight(hillsBottom2);
	local iHillsTop2 = self.hillsFrac:GetHeight(hillsTop2);
	local iHillsClumps = self.mountainsFrac:GetHeight(hillsClumps);
	local iHillsNearMountains = self.mountainsFrac:GetHeight(hillsNearMountains);
	local iMountainThreshold = self.mountainsFrac:GetHeight(mountains);
	local iPassThreshold = self.hillsFrac:GetHeight(hillsNearMountains);
	-- Get height values for tectonic islands
	local iMountain100 = self.mountainsFrac:GetHeight(100);
	local iMountain99 = self.mountainsFrac:GetHeight(99);
	local iMountain97 = self.mountainsFrac:GetHeight(97);
	local iMountain95 = self.mountainsFrac:GetHeight(95);

	-- Because we haven't yet shifted the plot types, we will not be able to take advantage 
	-- of having water and flatland plots already set. We still have to generate all data
	-- for hills and mountains, too, then shift everything, then set plots one more time.
	for x = 0, self.iNumPlotsX - 1 do
		for y = 0, self.iNumPlotsY - 1 do
		
			local i = y * self.iNumPlotsX + x;
			local val = self.fairFine[i];
			local mountainVal = self.mountainsFrac:GetHeight(x, y);
			local hillVal = self.hillsFrac:GetHeight(x, y);
	
			if(val <= iWaterThreshold) then
				self.plotTypes[i] = PlotTypes.PLOT_OCEAN;
				
				if tectonic_islands then -- Build islands in oceans along tectonic ridge lines - Brian
					if (mountainVal == iMountain100) then -- Isolated peak in the ocean
						self.plotTypes[i] = PlotTypes.PLOT_MOUNTAIN;
					elseif (mountainVal == iMountain99) then
						self.plotTypes[i] = PlotTypes.PLOT_HILLS;
					elseif (mountainVal == iMountain97) or (mountainVal == iMountain95) then
						self.plotTypes[i] = PlotTypes.PLOT_LAND;
					end
				end
					
			else
				if (mountainVal >= iMountainThreshold) then
					if (hillVal >= iPassThreshold) then -- Mountain Pass though the ridgeline - Brian
						self.plotTypes[i] = PlotTypes.PLOT_HILLS;
					else -- Mountain
						self.plotTypes[i] = PlotTypes.PLOT_MOUNTAIN;
					end
				elseif (mountainVal >= iHillsNearMountains) then
					self.plotTypes[i] = PlotTypes.PLOT_HILLS; -- Foot hills - Bob
				else
					if ((hillVal >= iHillsBottom1 and hillVal <= iHillsTop1) or (hillVal >= iHillsBottom2 and hillVal <= iHillsTop2)) then
						self.plotTypes[i] = PlotTypes.PLOT_HILLS;
					else
						self.plotTypes[i] = PlotTypes.PLOT_LAND;
					end
				end
			end
		end
	end

	FairThinMountains(self.plotTypes, self.iNumPlotsX, self.iNumPlotsY);

	self:ShiftPlotTypes();

	-- Now shift everything toward one of the poles, to reduce how much jungles tend to dominate this script.
	local shift_dice = Map.Rand(2, "Shift direction - LUA Pangaea");
	local iStartRow, iNumRowsToShift;
	local bFoundPangaea, bDoShift = false, false;
	if shift_dice == 1 then
		-- Shift North
		for y = self.iNumPlotsY - 2, 1, -1 do
			for x = 0, self.iNumPlotsX - 1 do
				local i = y * self.iNumPlotsX + x;
				if self.plotTypes[i] == PlotTypes.PLOT_HILLS or self.plotTypes[i] == PlotTypes.PLOT_LAND then
					local plot = Map.GetPlot(x, y);
					local iAreaID = plot:GetArea();
					if iAreaID == iBiggestID then
						bFoundPangaea = true;
						iStartRow = y + 1;
						if iStartRow < self.iNumPlotsY - 4 then -- Enough rows of water space to do a shift.
							bDoShift = true;
						end
						break
					end
				end
			end
			-- Check to see if we've found the Pangaea.
			if bFoundPangaea == true then
				break
			end
		end
	else
		-- Shift South
		for y = 1, self.iNumPlotsY - 2 do
			for x = 0, self.iNumPlotsX - 1 do
				local i = y * self.iNumPlotsX + x;
				if self.plotTypes[i] == PlotTypes.PLOT_HILLS or self.plotTypes[i] == PlotTypes.PLOT_LAND then
					local plot = Map.GetPlot(x, y);
					local iAreaID = plot:GetArea();
					if iAreaID == iBiggestID then
						bFoundPangaea = true;
						iStartRow = y - 1;
						if iStartRow > 3 then -- Enough rows of water space to do a shift.
							bDoShift = true;
						end
						break
					end
				end
			end
			-- Check to see if we've found the Pangaea.
			if bFoundPangaea == true then
				break
			end
		end
	end
	if bDoShift == true then
		if shift_dice == 1 then -- Shift North
			local iRowsDifference = self.iNumPlotsY - iStartRow - 2;
			local iRowsInPlay = math.floor(iRowsDifference * 0.7);
			local iRowsBase = math.ceil(iRowsDifference * 0.3);
			local rows_dice = Map.Rand(iRowsInPlay, "Number of Rows to Shift - LUA Pangaea");
			local iNumRows = math.min(iRowsDifference - 1, iRowsBase + rows_dice);
			local iNumEvenRows = 2 * math.floor(iNumRows / 2); -- MUST be an even number or we risk breaking a 1-tile isthmus and splitting the Pangaea.
			local iNumRowsToShift = math.max(2, iNumEvenRows);
			--print("-"); print("Shifting lands northward by this many plots: ", iNumRowsToShift); print("-");
			-- Process from top down.
			for y = (self.iNumPlotsY - 1) - iNumRowsToShift, 0, -1 do
				for x = 0, self.iNumPlotsX - 1 do
					local sourcePlotIndex = y * self.iNumPlotsX + x + 1;
					local destPlotIndex = (y + iNumRowsToShift) * self.iNumPlotsX + x + 1;
					self.plotTypes[destPlotIndex] = self.plotTypes[sourcePlotIndex]
				end
			end
			for y = 0, iNumRowsToShift - 1 do
				for x = 0, self.iNumPlotsX - 1 do
					local i = y * self.iNumPlotsX + x + 1;
					self.plotTypes[i] = PlotTypes.PLOT_OCEAN;
				end
			end
		else -- Shift South
			local iRowsDifference = iStartRow - 1;
			local iRowsInPlay = math.floor(iRowsDifference * 0.7);
			local iRowsBase = math.ceil(iRowsDifference * 0.3);
			local rows_dice = Map.Rand(iRowsInPlay, "Number of Rows to Shift - LUA Pangaea");
			local iNumRows = math.min(iRowsDifference - 1, iRowsBase + rows_dice);
			local iNumEvenRows = 2 * math.floor(iNumRows / 2); -- MUST be an even number or we risk breaking a 1-tile isthmus and splitting the Pangaea.
			local iNumRowsToShift = math.max(2, iNumEvenRows);
			--print("-"); print("Shifting lands southward by this many plots: ", iNumRowsToShift); print("-");
			-- Process from bottom up.
			for y = 0, (self.iNumPlotsY - 1) - iNumRowsToShift do
				for x = 0, self.iNumPlotsX - 1 do
					local sourcePlotIndex = (y + iNumRowsToShift) * self.iNumPlotsX + x + 1;
					local destPlotIndex = y * self.iNumPlotsX + x + 1;
					self.plotTypes[destPlotIndex] = self.plotTypes[sourcePlotIndex]
				end
			end
			for y = self.iNumPlotsY - iNumRowsToShift, self.iNumPlotsY - 1 do
				for x = 0, self.iNumPlotsX - 1 do
					local i = y * self.iNumPlotsX + x + 1;
					self.plotTypes[i] = PlotTypes.PLOT_OCEAN;
				end
			end
		end
	end

	-- BitMoreFair: open sea lanes near the poles, so ships can usually sail around.
	-- User 11-17: no sea lanes any more, the poles are the game's own.
	fair_seaLanes, fair_laneIce = {}, {};
	for loop, south in ipairs({}) do
		if Map.Rand(100, "BitMoreFairPangea - sea lane") < FAIR_SEA_LANE_PERCENT then
			table.insert(fair_seaLanes, (south and "south " or "north ") .. FairSeaLane(self.plotTypes, self.iNumPlotsX, self.iNumPlotsY, south));
		end
	end

	return self.plotTypes;
end
------------------------------------------------------------------------------

------------------------------------------------------------------------------
function FairHexNeighbours(i, W, H)
	-- Plot indexes next to plot i (wraps east-west).
	local x, y = i % W, math.floor(i / W);
	local even = { {0, 1}, {1, 0}, {0, -1}, {-1, -1}, {-1, 0}, {-1, 1} };
	local odd  = { {1, 1}, {1, 0}, {1, -1}, {0, -1}, {-1, 0}, {0, 1} };
	local out = {};
	for d = 1, 6 do
		local o = (y % 2 == 0) and even[d] or odd[d];
		local ny = y + o[2];
		if ny >= 0 and ny < H then out[#out + 1] = ny * W + (x + o[1]) % W end
	end
	return out;
end
------------------------------------------------------------------------------
FAIR_POLAR_LATITUDE = 0.65;	-- rows this far (0 = equator, 1 = pole) or more get no extra land
function FairFineHeights(frac, W, H, water_percent, water_percent_normal)
	-- fine[i] = height * 2000 + the 6 neighbours' heights (at most 1530), and one
	-- water threshold: a plot is land when fine > threshold.
	-- The Land option's extra land goes only to the warm middle rows: the cold
	-- rows keep the land the normal sea level gives them (not more ice and tundra).
	local N = W * H;
	local raw, fine, sorted = {}, {}, {};
	for i = 0, N - 1 do raw[i] = frac:GetHeight(i % W, math.floor(i / W)) end
	if FairShape() >= 3 then
		-- Find the land-richest quarter of the world, including across the wrap.
		local columns = {};
		for x = 0, W - 1 do
			local sum = 0;
			for y = 0, H - 1 do sum = sum + raw[y * W + x] end
			columns[x] = sum;
		end
		local radius, center, best = math.floor(W / 8), 0, -1;
		for x = 0, W - 1 do
			local sum = 0;
			for dx = -radius, radius do sum = sum + columns[(x + dx) % W] end
			if sum > best then center, best = x, sum end
		end
		-- A shallow rise under the mainland makes marginal bays likelier to join
		-- the interior. The existing fractal still draws the coast at the land quota.
		for i = 0, N - 1 do
			local dx = math.abs(i % W - center);
			dx = math.min(dx, W - dx) / (W / 2);
			local dy = math.abs(2 * math.floor(i / W) / (H - 1) - 1);
			local distance = (3 * math.max(dx, dy) + math.min(dx, dy)) / 4;
			raw[i] = raw[i] + math.floor(((FairShape() == 6) and 60 or 24) * (1 - distance));
		end
	end
	for i = 0, N - 1 do
		local s = 0;
		for _, j in ipairs(FairHexNeighbours(i, W, H)) do s = s + raw[j] end
		fine[i] = raw[i] * 2000 + s;
		sorted[i + 1] = fine[i];
	end
	table.sort(sorted);
	local function Percentile(pct)
		local k = math.floor(pct / 100 * N + 0.5);
		if k < 1 then k = 1 end
		return sorted[k];
	end
	local thrNew = Percentile(water_percent);
	if water_percent_normal == nil or water_percent_normal <= water_percent + 0.001 then
		return fine, thrNew;
	end
	local thrNormal = Percentile(water_percent_normal);
	local function Polar(i)
		local y = math.floor(i / W);
		return math.abs(y - (H - 1) / 2) / ((H - 1) / 2) >= FAIR_POLAR_LATITUDE;
	end
	local polarLand, mid = 0, {};
	for i = 0, N - 1 do
		if Polar(i) then
			if fine[i] > thrNormal then polarLand = polarLand + 1 end
		else
			mid[#mid + 1] = fine[i];
		end
	end
	table.sort(mid, function(a, b) return a > b end);
	local wantMid = (N - math.floor(water_percent / 100 * N + 0.5)) - polarLand;
	if wantMid < 1 then wantMid = 1 end
	if wantMid >= #mid then wantMid = #mid - 1 end
	local thrMid = mid[wantMid + 1];
	-- shift the cold rows so the one threshold thrMid keeps their normal coast
	for i = 0, N - 1 do
		if Polar(i) then fine[i] = fine[i] + (thrMid - thrNormal) end
	end
	return fine, thrMid;
end
------------------------------------------------------------------------------
FAIR_SEA_LANE_PERCENT = 55;		-- chance per pole of an open sea lane (both: about 4 games in 5 can sail around)
FAIR_SEA_LANE_MAX_CUT = 60;		-- a lane that would cut more land (mostly snow out here) than this is left out (that pole stays iced)
FAIR_SEA_LANE_LAT = {0.80, 0.88};	-- the lane's rows: out in the snow / ice zone (the tundra stays whole); its ice is cleared
fair_laneIce = {};				-- GLOBAL plot indexes of the lanes (no ice there)
function FairSeaLane(plotTypes, W, H, south)
	-- The cheapest east-west ring of plots in the lane rows (land costs 1, a
	-- mountain 3, water 0) becomes ocean. Returns how many land plots it cut.
	-- Latitude as FeatureGenerator measures it.
	local rows = {};
	for y = 0, H - 1 do
		local lat = math.abs(H / 2 - y) / (H / 2);
		if lat >= FAIR_SEA_LANE_LAT[1] and lat <= FAIR_SEA_LANE_LAT[2] and ((y < H / 2) == south) then
			rows[y] = true;
		end
	end
	local function Cost(i)
		local pt = plotTypes[i];
		if pt == PlotTypes.PLOT_OCEAN then return 0 end
		if pt == PlotTypes.PLOT_MOUNTAIN then return 3 end
		return 1;
	end
	local even = { {0, 1}, {1, 0}, {0, -1}, {-1, -1}, {-1, 0}, {-1, 1} };
	local odd  = { {1, 1}, {1, 0}, {1, -1}, {0, -1}, {-1, 0}, {0, 1} };
	-- states: (y, unwrapped x in 0..W); a ring goes from (y0, 0) to (y0, W)
	local function Key(y, xu) return y * (W + 1) + xu end
	local best, bestPath = nil, nil;
	local starts = {};
	for y in pairs(rows) do starts[#starts + 1] = y end
	table.sort(starts);
	for _, y0 in ipairs(starts) do
		local dist, prev, done = {}, {}, {};
		local k0, goal = Key(y0, 0), Key(y0, W);
		dist[k0] = Cost(y0 * W);
		while true do
			local k, kd = nil, nil;
			for kk, d in pairs(dist) do
				if not done[kk] and (kd == nil or d < kd or (d == kd and kk < k)) then k, kd = kk, d end
			end
			if k == nil or k == goal then break end
			done[k] = true;
			local y, xu = math.floor(k / (W + 1)), k % (W + 1);
			for d = 1, 6 do
				local o = (y % 2 == 0) and even[d] or odd[d];
				local ny, nxu = y + o[2], xu + o[1];
				if rows[ny] and nxu >= 0 and nxu <= W then
					local nk = Key(ny, nxu);
					local nd = kd + ((nxu == W) and 0 or Cost(ny * W + nxu));
					if nxu == W and ny ~= y0 then nd = kd + Cost(ny * W) end
					if not done[nk] and (dist[nk] == nil or nd < dist[nk]) then dist[nk], prev[nk] = nd, k end
				end
			end
		end
		if dist[goal] ~= nil and (best == nil or dist[goal] < best) then
			best = dist[goal];
			bestPath = {};
			local k = goal;
			while k ~= nil do
				local y, xu = math.floor(k / (W + 1)), k % (W + 1);
				bestPath[#bestPath + 1] = y * W + xu % W;
				k = prev[k];
			end
		end
	end
	if bestPath == nil then return 0 end
	-- 2 plots wide: each lane plot and the plot next to it on the pole side
	local lane, inLane = {}, {};
	for _, i in ipairs(bestPath) do
		local x, y = i % W, math.floor(i / W);
		local y2 = south and (y - 1) or (y + 1);
		for _, j in ipairs({i, (y2 >= 0 and y2 < H) and (y2 * W + x) or nil}) do
			if j ~= nil and not inLane[j] then inLane[j] = true; lane[#lane + 1] = j end
		end
	end
	local cut = 0;
	for _, i in ipairs(lane) do
		if plotTypes[i] ~= PlotTypes.PLOT_OCEAN then cut = cut + 1 end
	end
	if cut > FAIR_SEA_LANE_MAX_CUT then return "skipped(" .. cut .. ")" end	-- would cut the continent: this pole stays iced
	for _, i in ipairs(lane) do
		plotTypes[i] = PlotTypes.PLOT_OCEAN;
		table.insert(fair_laneIce, i);	-- AddFeatures keeps these free of ice
	end
	-- The land beyond the lane is now an island off the main continent (where
	-- the starts go): give that back too, so the continent keeps its size.
	local beyond = 0;
	for i = 0, W * H - 1 do
		local y = math.floor(i / W);
		local lat = math.abs(H / 2 - y) / (H / 2);
		if plotTypes[i] ~= PlotTypes.PLOT_OCEAN and lat > FAIR_SEA_LANE_LAT[2] and ((y < H / 2) == south) then beyond = beyond + 1 end
	end
	FairFillBays(plotTypes, W, H, cut + beyond);
	return cut;
end
------------------------------------------------------------------------------
function FairFillBays(plotTypes, W, H, count)
	-- Gives back land a sea lane cut: ocean plots in the warm middle rows with the
	-- most land around them (bays, inlets) become flat land.
	local even = { {0, 1}, {1, 0}, {0, -1}, {-1, -1}, {-1, 0}, {-1, 1} };
	local odd  = { {1, 1}, {1, 0}, {1, -1}, {0, -1}, {-1, 0}, {0, 1} };
	local added = 0;
	for need = 6, 3, -1 do
		local list = {};
		for i = 0, W * H - 1 do
			local y = math.floor(i / W);
			local lat = math.abs(H / 2 - y) / (H / 2);
			if plotTypes[i] == PlotTypes.PLOT_OCEAN and lat < FAIR_SEA_LANE_LAT[1] - 0.05 then
				local n = 0;
				for d = 1, 6 do
					local o = (y % 2 == 0) and even[d] or odd[d];
					local ny = y + o[2];
					if ny >= 0 and ny < H and plotTypes[ny * W + (i % W + o[1]) % W] ~= PlotTypes.PLOT_OCEAN then n = n + 1 end
				end
				if n >= need then list[#list + 1] = i end
			end
		end
		for n = #list, 2, -1 do
			local k = 1 + Map.Rand(n, "BitMoreFairPangea - fill bays");
			list[n], list[k] = list[k], list[n];
		end
		for _, i in ipairs(list) do
			if added >= count then return end
			plotTypes[i] = PlotTypes.PLOT_LAND;
			added = added + 1;
		end
	end
end
------------------------------------------------------------------------------
function FairThinMountains(plotTypes, W, H)
	-- Fewer endless chains: FAIR_MOUNTAIN_CUT_PERCENT of the mountains become
	-- passes (hills), always the ones deepest inside a chain (most mountain
	-- neighbours); single peaks and chain ends stay.
	local function MountainNeighbours(i)
		local n = 0;
		for _, j in ipairs(FairHexNeighbours(i, W, H)) do
			if plotTypes[j] == PlotTypes.PLOT_MOUNTAIN then n = n + 1 end
		end
		return n;
	end
	local list, total = {}, 0;
	for i = 0, W * H - 1 do
		if plotTypes[i] == PlotTypes.PLOT_MOUNTAIN then
			total = total + 1;
			local n = MountainNeighbours(i);
			if n >= 3 then list[#list + 1] = {i = i, n = n, r = Map.Rand(1000, "BitMoreFairPangea - thin mountains")} end
		end
	end
	table.sort(list, function(a, b)
		if a.n ~= b.n then return a.n > b.n end
		if a.r ~= b.r then return a.r < b.r end
		return a.i < b.i
	end);
	local cut = math.floor(total * FAIR_MOUNTAIN_CUT_PERCENT / 100 + 0.5);
	local done = 0;
	for _, c in ipairs(list) do
		if done >= cut then break end
		if MountainNeighbours(c.i) >= 3 then	-- still inside a chain (an earlier pass may sit next to it)
			plotTypes[c.i] = PlotTypes.PLOT_HILLS;
			done = done + 1;
		end
	end
	fair_mountainCut = done;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: mountains -> passes", done, "of", total);
end
------------------------------------------------------------------------------
FAIR_COAST_HILL_PERCENT = 16;	-- 1.9.1 t11 (user: "improve the coastline a tiny bit again with hill count"): was 12	-- 1.9.1 t4 (user: "coastline slightly more hilly again"): half of 1.9's 25. 1.9 (user: "make coast less hilly again"): was 25; 0 = coast hills as the game makes them. 1.8 t5 (user): flat land on the sea coast becomes hills this often
function FairCoastHills()
	-- 1.8 t8 (user: "one strip all along the coast"): the chance follows how hilly
	-- the land within 2 tiles is (flat land: few coast hills, hilly land: more), and
	-- coast hills do not line up: next to 1 coast hill half the chance, next to 2+ none.
	-- Coast tiles are visited in a random order so no pattern shows.
	local W, H = Map.GetGridSize();
	local function Coast(i)
		for _, j in ipairs(FairHexNeighbours(i, W, H)) do
			if Map.GetPlotByIndex(j):IsWater() then return true end
		end
		return false;
	end
	local list = {};
	for i = 0, W * H - 1 do
		if Map.GetPlotByIndex(i):GetPlotType() == PlotTypes.PLOT_LAND and Coast(i) then list[#list + 1] = i end
	end
	local made = 0;
	for _, i in ipairs(FairShuffled(list)) do
		local land, hills = 0, 0;
		for _, j in ipairs(FairPlotsInRange(i % W, math.floor(i / W), 1, 2)) do
			local q = Map.GetPlotByIndex(j);
			if not q:IsWater() and not q:IsMountain() then
				land = land + 1;
				if q:IsHills() then hills = hills + 1 end
			end
		end
		local share = hills / math.max(1, land);
		local factor = math.max(0.4, math.min(1.5, share / 0.3));
		local coastHills = 0;
		for _, j in ipairs(FairHexNeighbours(i, W, H)) do
			if Map.GetPlotByIndex(j):IsHills() and Coast(j) then coastHills = coastHills + 1 end
		end
		if coastHills >= 2 then factor = 0 elseif coastHills == 1 then factor = factor * 0.5 end
		if Map.Rand(1000, "BitMoreFairPangea - coast hills") < FAIR_COAST_HILL_PERCENT * 10 * factor then
			Map.GetPlotByIndex(i):SetPlotType(PlotTypes.PLOT_HILLS, false, false);
			made = made + 1;
		end
	end
	fair_coastHills = made;
	print("BitMoreFairPangea: coast hills", made);
end
------------------------------------------------------------------------------
FAIR_MOUNTAIN_FLAT_HILL_PERMILLE = 200;	-- 1.8 t7 (user): outside the tundra a removed mountain becomes a hill only 20 % of the time
function FairMountainHillPermille(i, mapPermille)
	local W, H = Map.GetGridSize();
	local lat = math.abs(math.floor(i / W) - (H - 1) / 2) / ((H - 1) / 2);
	if lat >= FAIR_TUNDRA_LATITUDE then return mapPermille end
	return math.min(mapPermille, FAIR_MOUNTAIN_FLAT_HILL_PERMILLE);
end
FAIR_MOUNTAIN_LAND_PER_GROUP = 140;	-- 1.9 t8: smaller, varied groups, so a few more of them (t7: 220)
--	-- 1.9 t7: was 350 (too empty)
--	-- 1.9 t6: at most one mountain group per this many land tiles (standard map ~4)
function FairMountainGroupLimit()
	local W, H = Map.GetGridSize();
	local land = 0;
	for i = 0, W * H - 1 do if not Map.GetPlotByIndex(i):IsWater() then land = land + 1 end end
	return math.max(2, math.floor(land / FAIR_MOUNTAIN_LAND_PER_GROUP + 0.5));
end
function FairLimitMountainGroups(hillPermille)
	-- the smallest groups go until at most FairMountainGroupLimit() are left
	local W, H = Map.GetGridSize();
	local group, groups = {}, {};
	for i0 = 0, W * H - 1 do
		if group[i0] == nil and Map.GetPlotByIndex(i0):IsMountain() then
			local id = #groups + 1;
			local tiles, k = {i0}, 1;
			group[i0] = id;
			while k <= #tiles do
				local i = tiles[k]; k = k + 1;
				for _, j in ipairs(FairPlotsInRange(i % W, math.floor(i / W), 1, 2)) do
					if group[j] == nil and Map.GetPlotByIndex(j):IsMountain() then group[j] = id; tiles[#tiles + 1] = j end
				end
			end
			groups[id] = {tiles = tiles, r = Map.Rand(1000, "BitMoreFairPangea - group limit")};
		end
	end
	table.sort(groups, function(a, b) if #a.tiles ~= #b.tiles then return #a.tiles > #b.tiles end return a.r < b.r end);
	local keep = math.max(2, math.floor(FairMountainGroupLimit() * 0.6));	-- 1.9 t8: room for new, varied groups
	local removed = 0;
	for k = keep + 1, #groups do
		for _, i in ipairs(groups[k].tiles) do
			local hill = Map.Rand(1000, "BitMoreFairPangea - group limit land") < FairMountainHillPermille(i, hillPermille);
			Map.GetPlotByIndex(i):SetPlotType(hill and PlotTypes.PLOT_HILLS or PlotTypes.PLOT_LAND, false, false);
			removed = removed + 1;
		end
	end
	print("BitMoreFairPangea: mountain groups kept", math.min(keep, #groups), "of", #groups, "tiles removed", removed);
end
FAIR_SANDWICH_RANGE = 8;	-- 1.9 t5: a group with other groups this close on opposite sides is "in the middle"
function FairUnsandwichMountains(hillPermille)
	-- No striped pattern of parallel mountain lines: a group with other groups within
	-- FAIR_SANDWICH_RANGE tiles on opposite sides (more than 120 degrees apart, seen
	-- from its middle) is removed, the smallest such group first, until none is left.
	local W, H = Map.GetGridSize();
	local removedTiles, removedGroups = 0, 0;
	for round = 1, 40 do
		local group, groups = {}, {};
		for i0 = 0, W * H - 1 do
			if group[i0] == nil and Map.GetPlotByIndex(i0):IsMountain() then
				local id = #groups + 1;
				local tiles, k = {i0}, 1;
				group[i0] = id;
				while k <= #tiles do
					local i = tiles[k]; k = k + 1;
					for _, j in ipairs(FairPlotsInRange(i % W, math.floor(i / W), 1, 2)) do
						if group[j] == nil and Map.GetPlotByIndex(j):IsMountain() then group[j] = id; tiles[#tiles + 1] = j end
					end
				end
				-- middle of the group, x unwrapped around its first tile
				local x0, sx, sy = i0 % W, 0, 0;
				for _, i in ipairs(tiles) do
					local dx = (i % W) - x0;
					if dx > W / 2 then dx = dx - W elseif dx < -W / 2 then dx = dx + W end
					sx = sx + x0 + dx; sy = sy + math.floor(i / W);
				end
				groups[id] = {id = id, tiles = tiles, cx = sx / #tiles, cy = sy / #tiles};
			end
		end
		local victim = nil;
		for _, g in ipairs(groups) do
			-- neighbouring groups within range
			local near = {};
			for _, i in ipairs(g.tiles) do
				for _, j in ipairs(FairPlotsInRange(i % W, math.floor(i / W), 1, FAIR_SANDWICH_RANGE)) do
					local o = group[j];
					if o ~= nil and o ~= g.id then near[o] = true end
				end
			end
			local dirs = {};
			for o in pairs(near) do
				local dx = groups[o].cx - g.cx;
				if dx > W / 2 then dx = dx - W elseif dx < -W / 2 then dx = dx + W end
				local dy = (groups[o].cy - g.cy) * 0.866;
				local len = math.sqrt(dx * dx + dy * dy);
				if len > 0 then dirs[#dirs + 1] = {dx / len, dy / len} end
			end
			local sandwiched = false;
			for a = 1, #dirs do
				for b = a + 1, #dirs do
					if dirs[a][1] * dirs[b][1] + dirs[a][2] * dirs[b][2] < -0.5 then sandwiched = true end
				end
			end
			if sandwiched and (victim == nil or #g.tiles < #victim.tiles or (#g.tiles == #victim.tiles and g.id < victim.id)) then victim = g end
		end
		if victim == nil then break end
		for _, i in ipairs(victim.tiles) do
			local hill = Map.Rand(1000, "BitMoreFairPangea - unsandwich land") < FairMountainHillPermille(i, hillPermille);
			Map.GetPlotByIndex(i):SetPlotType(hill and PlotTypes.PLOT_HILLS or PlotTypes.PLOT_LAND, false, false);
			removedTiles = removedTiles + 1;
		end
		removedGroups = removedGroups + 1;
	end
	print("BitMoreFairPangea: middle mountain groups removed", removedGroups, "tiles", removedTiles);
end
FAIR_WALL_MAX = 7;	-- 1.9 t16: was 8
--	-- 1.9 t10: was 10 (thin walls only); now any range longer than this	-- 1.9 t8: a thin mountain group longer than this gets a 2-tile pass near its middle
function FairBreakLongWalls(hillPermille)
	-- 1.9 t10 (user: "this range feels too long, a 1 tile gap would be good"): a
	-- mountain range of more than FAIR_WALL_MAX tiles (any width) gets a gap across
	-- its middle: the middle tile of its long axis and the mountains right beside it.
	local W, H = Map.GetGridSize();
	local function Mtn(i) return Map.GetPlotByIndex(i):IsMountain() end
	local cuts = 0;
	for round = 1, 20 do
		local seen, did = {}, false;
		for i0 = 0, W * H - 1 do
			if not seen[i0] and Mtn(i0) then
				local tiles, k = {i0}, 1;
				seen[i0] = true;
				while k <= #tiles do
					for _, j in ipairs(FairHexNeighbours(tiles[k], W, H)) do
						if not seen[j] and Mtn(j) then seen[j] = true; tiles[#tiles + 1] = j end
					end
					k = k + 1;
				end
				if #tiles > FAIR_WALL_MAX and Map.GetPlotByIndex(i0):GetFeatureType() == FeatureTypes.NO_FEATURE then
					-- long axis: the farthest tile from any tile (A), then the farthest from A (B)
					local function Far(from)
						local dist, q, kk, last = {[from] = 0}, {from}, 1, from;
						local prev = {};
						while kk <= #q do
							local i = q[kk]; kk = kk + 1; last = i;
							for _, j in ipairs(FairHexNeighbours(i, W, H)) do
								if Mtn(j) and dist[j] == nil then dist[j] = dist[i] + 1; prev[j] = i; q[#q + 1] = j end
							end
						end
						return last, prev, dist;
					end
					local a = Far(tiles[1]);
					local b, prev, dist = Far(a);
					local path = {};
					local c = b;
					while c ~= nil do path[#path + 1] = c; c = prev[c] end
					local mid = path[math.floor(#path / 2) + 1];
					local onPath = {};
					for _, i in ipairs(path) do onPath[i] = true end
					local cut = {mid};
					for _, j in ipairs(FairHexNeighbours(mid, W, H)) do
						if Mtn(j) and not onPath[j] then cut[#cut + 1] = j end
					end
					for _, i in ipairs(cut) do
						local hill = Map.Rand(1000, "BitMoreFairPangea - range gap") < FairMountainHillPermille(i, hillPermille);
						Map.GetPlotByIndex(i):SetPlotType(hill and PlotTypes.PLOT_HILLS or PlotTypes.PLOT_LAND, false, false);
						cuts = cuts + 1;
					end
					did = true;
				end
			end
		end
		if not did then break end
	end
	print("BitMoreFairPangea: long ranges given a gap, tiles", cuts);
end
FAIR_RESTORE_SHARE = 0.9;	-- 1.9 t7: was 0.75
--	-- 1.9 t5 (user: fewer observatory spots): Thinner puts back at most 3/4 of the game's mountain count
FAIR_RESTORE_GROUP_MAX = 7;	-- 1.9 t16: was 8
--	-- 1.9 t8: growing chains stop here (t7: 14)
--	-- 1.9 t7: was 10
--	-- 1.9 t3: restoring never grows a group past this
FAIR_RESTORE_NEW_GAP = 6;	-- 1.9 t3: a new chain starts at least this far from any mountain
function FairRestoreMountains(target, maxN)
	-- 1.9 t3 (user: "too choppy, more spacing, some groups a bit longer, not extreme"):
	-- the trimmed mountains come back mostly as LONGER CHAINS: a group's end grows
	-- on, roughly straight, never closer than FAIR_MOUNTAIN_GROUP_GAP to another group;
	-- when no end can grow, a new short chain (4-7 tiles) starts far from all mountains.
	-- Never on the coast; no mountain over maxN mountain neighbours; no 1-tile pass; no pocket.
	local W, H = Map.GetGridSize();
	local function Mtn(i) return Map.GetPlotByIndex(i):IsMountain() end
	local function Count(i)
		local n = 0;
		for _, j in ipairs(FairHexNeighbours(i, W, H)) do if Mtn(j) then n = n + 1 end end
		return n;
	end
	local function Pinch(i)
		local p = Map.GetPlotByIndex(i);
		if p:IsWater() or p:IsMountain() then return false end
		local nb = FairHexNeighbours(i, W, H);
		if #nb < 6 then return false end
		local arcs, prev = 0, Mtn(nb[6]);
		for d = 1, 6 do local m = Mtn(nb[d]); if m and not prev then arcs = arcs + 1 end; prev = m end
		return arcs >= 2;
	end
	local function Inland(i)
		local p = Map.GetPlotByIndex(i);
		if p:IsWater() or p:IsMountain() then return false end
		local nb = FairHexNeighbours(i, W, H);
		if #nb < 6 then return false end
		for _, j in ipairs(nb) do if Map.GetPlotByIndex(j):IsWater() then return false end end
		local lat = math.abs(math.floor(i / W) - (H - 1) / 2) / ((H - 1) / 2);
		return lat < 0.8;
	end
	-- groups: mountains linked with at most one tile between them
	local group, size = {}, {};
	local function Regroup()
		group, size = {}, {};
		local id = 0;
		for i0 = 0, W * H - 1 do
			if group[i0] == nil and Mtn(i0) then
				id = id + 1;
				local tiles, k = {i0}, 1;
				group[i0] = id;
				while k <= #tiles do
					local i = tiles[k]; k = k + 1;
					for _, j in ipairs(FairPlotsInRange(i % W, math.floor(i / W), 1, 2)) do
						if group[j] == nil and Mtn(j) then group[j] = id; tiles[#tiles + 1] = j end
					end
				end
				size[id] = #tiles;
			end
		end
	end
	local function FarFromOthers(i, own)
		for _, j in ipairs(FairPlotsInRange(i % W, math.floor(i / W), 1, FAIR_MOUNTAIN_GROUP_GAP - 1)) do
			if Mtn(j) and group[j] ~= own then return false end
		end
		return true;
	end
	local function TryPlace(i)
		local p = Map.GetPlotByIndex(i);
		local old = p:GetPlotType();
		p:SetPlotType(PlotTypes.PLOT_MOUNTAIN, false, false);
		local ok = Count(i) <= maxN;
		if ok then
			for _, j in ipairs(FairHexNeighbours(i, W, H)) do
				if Mtn(j) and Count(j) > maxN then ok = false; break end
				if Pinch(j) then ok = false; break end
				if not Mtn(j) and Count(j) == 6 then ok = false; break end
			end
		end
		if not ok then p:SetPlotType(old, false, false) end
		return ok;
	end
	local function Straight(from, prev)
		-- the neighbour of `from` straight away from `prev` (and the two beside it)
		local nb = FairHexNeighbours(from, W, H);
		if #nb < 6 then return {} end
		local back;
		for d = 1, 6 do if nb[d] == prev then back = d end end
		if back == nil then return FairShuffled(nb) end
		local ahead = (back + 2) % 6 + 1;
		local side = {nb[ahead % 6 + 1], nb[(ahead + 4) % 6 + 1]};
		if Map.Rand(2, "BitMoreFairPangea - chain turn") == 0 then side = {side[2], side[1]} end
		-- 1.9 t9 (user: "not perfectly straight"): half the time the chain bends
		if Map.Rand(100, "BitMoreFairPangea - chain bend") < 50 then return {side[1], nb[ahead], side[2]} end
		return {nb[ahead], side[1], side[2]};
	end
	local have = 0; local misses = 0;
	for i = 0, W * H - 1 do if Mtn(i) then have = have + 1 end end
	local need = target - have;
	local grown, started = 0, 0;
	for round = 1, 300 do
		if need <= 0 then break end
		Regroup();
		-- 1. grow a chain end: an end mountain with exactly one mountain neighbour
		local ends = {};
		for i = 0, W * H - 1 do
			if Mtn(i) and Count(i) == 1 and size[group[i]] < FAIR_RESTORE_GROUP_MAX then ends[#ends + 1] = i end
		end
		local placed = false;
		local groupsNow = 0;
		for _ in pairs(size) do groupsNow = groupsNow + 1 end
		local atLimit = groupsNow >= FairMountainGroupLimit();
		if not atLimit and Map.Rand(100, "BitMoreFairPangea - grow or new") >= 40 then ends = {} end	-- 1.9 t8: new varied groups more often
		for _, e in ipairs(FairShuffled(ends)) do
			local prev;
			for _, j in ipairs(FairHexNeighbours(e, W, H)) do if Mtn(j) then prev = j end end
			for _, c in ipairs(Straight(e, prev)) do
				if c ~= nil and Inland(c) and FarFromOthers(c, group[e]) and TryPlace(c) then
					need = need - 1; grown = grown + 1; placed = true; break
				end
			end
			if placed then break end
		end
		-- 2. (1.9 t8) a new group in a random shape, far from all mountains, while under
		-- the group limit; growing an end is tried first only 40 % of the time.
		local groupCount = 0;
		for _ in pairs(size) do groupCount = groupCount + 1 end
		if not placed and groupCount >= FairMountainGroupLimit() then break end
		if not placed then
			local list = {};
			for i = 0, W * H - 1 do
				if Inland(i) then
					local free = true;
					for _, j in ipairs(FairPlotsInRange(i % W, math.floor(i / W), 1, FAIR_RESTORE_NEW_GAP)) do if Mtn(j) then free = false; break end end
					if free then list[#list + 1] = i end
				end
			end
			if #list == 0 then break end
			-- half the time deep inside the land (a spine through a compact blob), else anywhere
			if Map.Rand(100, "BitMoreFairPangea - new group deep") < 50 then
				local depth, queue = {}, {};
				for i = 0, W * H - 1 do if Map.GetPlotByIndex(i):IsWater() then depth[i] = 0; queue[#queue + 1] = i end end
				local qk = 1;
				while qk <= #queue do
					local i = queue[qk]; qk = qk + 1;
					for _, j in ipairs(FairHexNeighbours(i, W, H)) do
						if depth[j] == nil then depth[j] = depth[i] + 1; queue[#queue + 1] = j end
					end
				end
				table.sort(list, function(a, b) if (depth[a] or 0) ~= (depth[b] or 0) then return (depth[a] or 0) > (depth[b] or 0) end return a < b end);
				local keep = math.max(1, math.floor(#list / 3));
				for k = #list, keep + 1, -1 do list[k] = nil end
			end
			local seed = list[1 + Map.Rand(#list, "BitMoreFairPangea - new group seed")];
			-- the shape: 1-2 peaks 30 %, clump of 4 25 %, 2-wide ridge 20 %, chain 4-7 18 %, big clump 7-9 7 %
			local roll = Map.Rand(100, "BitMoreFairPangea - new group shape");
			local want, mode, limit;
			if roll < 30 then want, mode, limit = 1 + Map.Rand(2, "pair"), "blob", maxN
			elseif roll < 55 then want, mode, limit = 4, "blob", 4
			elseif roll < 75 then want, mode, limit = 4 + Map.Rand(2, "ridge"), "ridge", 4
			elseif roll < 93 then want, mode, limit = 3 + Map.Rand(4, "chain"), "chain", 4
			else want, mode, limit = 7 + Map.Rand(3, "big"), "blob", 5 end
			local saveMax = maxN;
			maxN = math.max(maxN, limit);
			local tiles = {};
			if TryPlace(seed) then tiles[1] = seed end
			if mode == "chain" or mode == "ridge" then
				-- a line; a ridge adds a second line beside it
				local nb = FairHexNeighbours(seed, W, H);
				local d0 = 1 + Map.Rand(6, "BitMoreFairPangea - line dir");
				local prev, cur = seed, nb[d0];
				local line = {seed};
				local len = (mode == "ridge") and math.ceil(want / 2) or want;
				for t = 2, len do
					if cur == nil or not Inland(cur) or not TryPlace(cur) then break end
					tiles[#tiles + 1] = cur; line[#line + 1] = cur;
					local opts = Straight(cur, prev);
					prev, cur = cur, opts[1];
				end
				-- 1.9 t9 (user): a chain of 5+ is 2 tiles deep along part of it half the time
				if mode == "chain" and #line >= 5 and Map.Rand(100, "BitMoreFairPangea - chain depth") < 50 then
					local from = 2 + Map.Rand(#line - 3, "BitMoreFairPangea - chain depth start");
					local added = 0;
					local extra = 2 + Map.Rand(2, "BitMoreFairPangea - chain depth len");
					for k = from, #line do
						if added >= extra then break end
						local nb2 = FairHexNeighbours(line[k], W, H);
						local side = nb2[(d0 + 1) % 6 + 1];
						if side ~= nil and Inland(side) and TryPlace(side) then tiles[#tiles + 1] = side; added = added + 1 end
					end
				end
				if mode == "ridge" then
					for _, i in ipairs(line) do
						if #tiles >= want then break end
						local nb2 = FairHexNeighbours(i, W, H);
						local side = nb2[(d0 + 1) % 6 + 1];
						if side ~= nil and Inland(side) and TryPlace(side) then tiles[#tiles + 1] = side end
					end
				end
			else
				-- a compact blob: the next tile touches as many of the blob as possible
				for t = 2, want do
					if #tiles == 0 then break end
					local best, bestN = nil, -1;
					for _, i in ipairs(tiles) do
						for _, j in ipairs(FairHexNeighbours(i, W, H)) do
							if Inland(j) then
								local n = 0;
								for _, m in ipairs(FairHexNeighbours(j, W, H)) do if Mtn(m) then n = n + 1 end end
								n = n * 10 + Map.Rand(10, "BitMoreFairPangea - blob grow");
								if n > bestN then best, bestN = j, n end
							end
						end
					end
					if best == nil or not TryPlace(best) then break end
					tiles[#tiles + 1] = best;
				end
			end
			maxN = saveMax;
			need = need - #tiles; started = started + #tiles;
			if #tiles == 0 then misses = (misses or 0) + 1; if misses > 40 then break end end
		end
	end
	fair_mountainsRestored = grown + started;
	fair_restoreInfo = string.format("target %d had %d grown %d new %d short %d limit %d", target, have, grown, started, math.max(0, need), FairMountainGroupLimit());
	print("BitMoreFairPangea: mountains placed again: chain growth", grown, "new chains", started, "still short", math.max(0, need));
end
function FairOpenMountainPasses(hillPermille)
	-- 1.8 t10 (user: "I dislike those 1 tile corridors"): no land tile squeezed
	-- between two separate mountain groups, and no little land pocket walled in by
	-- mountains. A pinch: a land tile whose mountain neighbours form 2+ separate arcs
	-- around it; the smallest arc goes. A pocket: a land area under 7 tiles with
	-- mountains all round (no sea); a rim mountain goes until it opens up.
	local W, H = Map.GetGridSize();
	local removed = 0;
	local function Mtn(i) return Map.GetPlotByIndex(i):IsMountain() end
	local function Remove(i)
		local hill = Map.Rand(1000, "BitMoreFairPangea - mountain passes land") < FairMountainHillPermille(i, hillPermille);
		Map.GetPlotByIndex(i):SetPlotType(hill and PlotTypes.PLOT_HILLS or PlotTypes.PLOT_LAND, false, false);
		removed = removed + 1;
	end
	for round = 1, 30 do
		local changed = false;
		-- pinches
		for i = 0, W * H - 1 do
			local p = Map.GetPlotByIndex(i);
			if not p:IsWater() and not p:IsMountain() then
				local nb = FairHexNeighbours(i, W, H);
				if #nb == 6 then
					local arcs, cur, start = {}, nil, nil;
					-- find a non-mountain neighbour to start from, then walk the ring
					for d = 1, 6 do if not Mtn(nb[d]) then start = d; break end end
					if start ~= nil then
						for step = 1, 6 do
							local d = (start + step - 1) % 6 + 1;
							if Mtn(nb[d]) then
								if cur == nil then cur = {}; arcs[#arcs + 1] = cur end
								cur[#cur + 1] = nb[d];
							else
								cur = nil;
							end
						end
					end
					if #arcs >= 2 then
						table.sort(arcs, function(a, b) if #a ~= #b then return #a < #b end return a[1] < b[1] end);
						for _, j in ipairs(arcs[1]) do Remove(j) end
						changed = true;
					end
				end
			end
		end
		-- pockets
		local seen = {};
		for i0 = 0, W * H - 1 do
			if not seen[i0] and not Mtn(i0) then
				local area, k, sea = {i0}, 1, false;
				seen[i0] = true;
				while k <= #area do
					local i = area[k]; k = k + 1;
					if Map.GetPlotByIndex(i):IsWater() then sea = true end
					for _, j in ipairs(FairHexNeighbours(i, W, H)) do
						if not seen[j] and not Mtn(j) then seen[j] = true; area[#area + 1] = j end
					end
				end
				if not sea and #area < 7 then
					-- the rim mountain with the fewest mountain neighbours goes
					local best, bestN = nil, 99;
					for _, i in ipairs(area) do
						for _, j in ipairs(FairHexNeighbours(i, W, H)) do
							if Mtn(j) then
								local n = 0;
								for _, m in ipairs(FairHexNeighbours(j, W, H)) do if Mtn(m) then n = n + 1 end end
								if n < bestN or (n == bestN and j < best) then best, bestN = j, n end
							end
						end
					end
					if best ~= nil then Remove(best); changed = true end
				end
			end
		end
		if not changed then break end
	end
	fair_mountainCapCut = (fair_mountainCapCut or 0) + removed;
	print("BitMoreFairPangea: mountain passes widened / pockets opened, mountains removed", removed);
end
FAIR_MOUNTAIN_GROUP_GAP = 6;	-- 1.9 t5 (user): mountain groups at least 6 tiles apart (was 4)
--	-- 1.8 t7 (user, "No clumps"): mountain groups at least this many tiles apart
function FairSpreadMountains(hillPermille)
	-- "No clumps": no little mountain groups sitting a few tiles from each other.
	-- A group = mountains linked with at most one tile between them (a chain with
	-- a pass stays one group). Two groups closer than FAIR_MOUNTAIN_GROUP_GAP: the
	-- smaller one becomes ordinary land (flat mostly, outside the tundra).
	local W, H = Map.GetGridSize();
	local group, groups = {}, {};
	for i0 = 0, W * H - 1 do
		if group[i0] == nil and Map.GetPlotByIndex(i0):IsMountain() then
			local id = #groups + 1;
			local tiles, k = {i0}, 1;
			group[i0] = id;
			while k <= #tiles do
				local i = tiles[k]; k = k + 1;
				for _, j in ipairs(FairPlotsInRange(i % W, math.floor(i / W), 1, 2)) do
					if group[j] == nil and Map.GetPlotByIndex(j):IsMountain() then group[j] = id; tiles[#tiles + 1] = j end
				end
			end
			groups[id] = {id = id, tiles = tiles, r = Map.Rand(1000, "BitMoreFairPangea - mountain groups")};
		end
	end
	local order = {};
	for _, g in ipairs(groups) do order[#order + 1] = g end
	table.sort(order, function(a, b) if #a.tiles ~= #b.tiles then return #a.tiles < #b.tiles end if a.r ~= b.r then return a.r < b.r end return a.id < b.id end);
	local removed, removedTiles = {}, 0;
	for _, g in ipairs(order) do
		local near = false;
		for _, i in ipairs(g.tiles) do
			for _, j in ipairs(FairPlotsInRange(i % W, math.floor(i / W), 1, FAIR_MOUNTAIN_GROUP_GAP - 1)) do
				local o = group[j];
				if o ~= nil and o ~= g.id and not removed[o] and #groups[o].tiles >= #g.tiles then near = true; break end
			end
			if near then break end
		end
		if near then
			removed[g.id] = true;
			for _, i in ipairs(g.tiles) do
				local hill = Map.Rand(1000, "BitMoreFairPangea - mountain groups land") < FairMountainHillPermille(i, hillPermille);
				Map.GetPlotByIndex(i):SetPlotType(hill and PlotTypes.PLOT_HILLS or PlotTypes.PLOT_LAND, false, false);
				removedTiles = removedTiles + 1;
			end
		end
	end
	fair_mountainCapCut = (fair_mountainCapCut or 0) + removedTiles;
	print("BitMoreFairPangea: mountain groups too close, removed tiles", removedTiles);
end
------------------------------------------------------------------------------
FAIR_FEWER_MTN_SHARE = 0.45;	-- 1.9.1 t16 (user: "games own but less"): share of the game's mountains taken away
FAIR_FEWER_MTN_MAXGROUP = 9;	-- 1.9.1 t16: no range bigger than this (the biggest are cut down first)
function FairFewerMountains()
	-- 1.9.1 t16 (user: "less mountains ... so we don't have extreme mountain chains but allow for
	-- some variation"): the game's own mountains, about FAIR_FEWER_MTN_SHARE fewer. First every
	-- range bigger than FAIR_FEWER_MTN_MAXGROUP loses tiles (its most crowded first) until it
	-- fits; then whole small groups (1-4 peaks, picked at random) go until the share is reached.
	-- So medium ranges, small groups and single peaks all still appear. A removed mountain becomes
	-- hills or flat at the map's usual rate for removed mountains.
	local W, H = Map.GetGridSize();
	local hills, flat, total = 0, 0, 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if p:IsMountain() then total = total + 1 elseif p:IsHills() then hills = hills + 1 elseif not p:IsWater() then flat = flat + 1 end
	end
	local hillPermille = math.floor(1000 * hills / math.max(1, hills + flat));
	local target = math.floor(total * FAIR_FEWER_MTN_SHARE + 0.5);
	local function Groups()
		local seen, groups = {}, {};
		for i = 0, W * H - 1 do
			if not seen[i] and Map.GetPlotByIndex(i):IsMountain() then
				local g, k = {i}, 1;
				seen[i] = true;
				while k <= #g do
					for _, j in ipairs(FairHexNeighbours(g[k], W, H)) do
						if not seen[j] and Map.GetPlotByIndex(j):IsMountain() then seen[j] = true; g[#g + 1] = j end
					end
					k = k + 1;
				end
				groups[#groups + 1] = g;
			end
		end
		return groups;
	end
	local function Drop(i)
		local hill = Map.Rand(1000, "BitMoreFairPangea - fewer mountains land") < FairMountainHillPermille(i, hillPermille);
		Map.GetPlotByIndex(i):SetPlotType(hill and PlotTypes.PLOT_HILLS or PlotTypes.PLOT_LAND, false, false);
	end
	local removed = 0;
	-- 1) the big ranges down to FAIR_FEWER_MTN_MAXGROUP
	while true do
		local big = nil;
		for _, g in ipairs(Groups()) do if #g > FAIR_FEWER_MTN_MAXGROUP and (big == nil or #g > #big) then big = g end end
		if big == nil then break end
		local bestN, cand = -1, {};
		for _, i in ipairs(big) do
			local n = 0;
			for _, j in ipairs(FairHexNeighbours(i, W, H)) do if Map.GetPlotByIndex(j):IsMountain() then n = n + 1 end end
			if n > bestN then bestN, cand = n, {i} elseif n == bestN then cand[#cand + 1] = i end
		end
		Drop(cand[1 + Map.Rand(#cand, "BitMoreFairPangea - fewer mountains tile")]);
		removed = removed + 1;
	end
	-- 2) whole small groups at random until the share is reached
	local small = {};
	for _, g in ipairs(Groups()) do if #g <= 4 then small[#small + 1] = g end end
	small = FairShuffled(small);
	for _, g in ipairs(small) do
		if removed >= target then break end
		for _, i in ipairs(g) do Drop(i) end
		removed = removed + #g;
	end
	fair_mountainCapCut = removed;
	print("BitMoreFairPangea: game's own mountains, fewer: removed", removed, "of", total);
end
FAIR_CLUMP_MAX_NEIGHBOURS = {nil, 3, 2};	-- option "Mountain clumps": most mountain neighbours a mountain may keep
function FairMountainCap()
	-- Break up clumps, keep chains: while a mountain has more mountain neighbours
	-- than allowed, the one with the most becomes ordinary land (flat or hills, at
	-- the map's own hill share). A chain (2 neighbours each) is never touched.
	local maxN = FAIR_CLUMP_MAX_NEIGHBOURS[Map.GetCustomOption(8) or 1];
	fair_mountainCapCut = 0;	-- GLOBAL, for logs and tests
	if Map.GetCustomOption(8) == 4 then FairFewerMountains(); return end
	if maxN == nil then return end
	local W, H = Map.GetGridSize();
	local startCount = 0;
	for i = 0, W * H - 1 do if Map.GetPlotByIndex(i):IsMountain() then startCount = startCount + 1 end end
	local hills, flat, list = 0, 0, {};
	local function Count(i)
		local n = 0;
		for _, j in ipairs(FairHexNeighbours(i, W, H)) do
			if Map.GetPlotByIndex(j):IsMountain() then n = n + 1 end
		end
		return n;
	end
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if p:IsMountain() then list[#list + 1] = i
		elseif p:IsHills() then hills = hills + 1
		elseif not p:IsWater() then flat = flat + 1 end
	end
	local hillPermille = math.floor(1000 * hills / math.max(1, hills + flat));
	-- 1.8 t4 (user: "trimming created holes"): "open" = non-mountain tiles in a
	-- non-mountain area of 7+ tiles (the land and sea outside a clump). Small gaps
	-- inside a clump are not open, so trimming never widens them: it peels the
	-- clump from the outside in, like an onion.
	local open = {};
	do
		local seen = {};
		for i0 = 0, W * H - 1 do
			if not seen[i0] and not Map.GetPlotByIndex(i0):IsMountain() then
				local area, k = {i0}, 1;
				seen[i0] = true;
				while k <= #area do
					for _, j in ipairs(FairHexNeighbours(area[k], W, H)) do
						if not seen[j] and not Map.GetPlotByIndex(j):IsMountain() then seen[j] = true; area[#area + 1] = j end
					end
					k = k + 1;
				end
				if #area >= 7 then for _, i in ipairs(area) do open[i] = true end end
			end
		end
	end
	local function Edge(i)
		for _, j in ipairs(FairHexNeighbours(i, W, H)) do
			if open[j] then return true end
		end
		return false;
	end
	while true do
		-- Candidates: outer-rim mountains that are over-full or touch an over-full
		-- one; the one next to the most over-full mountains goes first (it thins
		-- the clump the most), then the one with the fewest mountain neighbours.
		local over, any = {}, false;
		for _, i in ipairs(list) do if Count(i) > maxN then over[i] = true; any = true end end
		if not any then break end
		local bestS, ties = -1, {};
		for k, i in ipairs(list) do
			if Edge(i) then
				local sc = over[i] and 1 or 0;
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do if over[j] then sc = sc + 1 end end
				if sc > 0 then
					sc = sc * 10 + (6 - Count(i));
					if sc > bestS then bestS, ties = sc, {k} elseif sc == bestS then ties[#ties + 1] = k end
				end
			end
		end
		if #ties == 0 then
			for k, i in ipairs(list) do if over[i] then ties[#ties + 1] = k end end
		end
		local k = ties[1 + Map.Rand(#ties, "BitMoreFairPangea - mountain clumps")];
		local hill = Map.Rand(1000, "BitMoreFairPangea - mountain clumps land") < FairMountainHillPermille(list[k], hillPermille);
		Map.GetPlotByIndex(list[k]):SetPlotType(hill and PlotTypes.PLOT_HILLS or PlotTypes.PLOT_LAND, false, false);
		open[list[k]] = true;
		-- a gap inside the clump that this opened up joins the outside now
		local queue, q = {list[k]}, 1;
		while q <= #queue do
			for _, j in ipairs(FairHexNeighbours(queue[q], W, H)) do
				if not open[j] and not Map.GetPlotByIndex(j):IsMountain() then open[j] = true; queue[#queue + 1] = j end
			end
			q = q + 1;
		end
		table.remove(list, k);
		fair_mountainCapCut = fair_mountainCapCut + 1;
	end
	FairSpreadMountains(hillPermille);	-- 1.9 t3 (user: "too choppy"): groups 4+ tiles apart with Thinner too
	FairOpenMountainPasses(hillPermille);
	FairUnsandwichMountains(hillPermille);	-- 1.9 t5 (user: "avoid this repetitive pattern")
	FairLimitMountainGroups(hillPermille);	-- 1.9 t6 (user: "6 strips, should be like 3")
	if maxN >= 3 then FairRestoreMountains(math.floor(startCount * FAIR_RESTORE_SHARE), maxN) end
	FairBreakLongWalls(hillPermille);	-- 1.9 t8 (user: "weird long isolating chain")	-- 1.8 t11: "Thinner" keeps the game's mountain count
	print("BitMoreFairPangea: mountain clumps -> land", fair_mountainCapCut);
end
------------------------------------------------------------------------------
-- Work on the actual installed hex grid after the stock plot-index conversions.
-- Polar waters and the largest ocean are exterior, including across the x seam.
local function FairWaterComponents(tiles, value, neighbors)
	local seen, groups = {}, {};
	for i = 0, #neighbors do
		if tiles[i] == value and not seen[i] then
			local group = {i};
			seen[i] = true;
			for _, j in ipairs(group) do
				for _, k in ipairs(neighbors[j]) do
					if tiles[k] == value and not seen[k] then
						seen[k] = true;
						group[#group + 1] = k;
					end
				end
			end
			groups[#groups + 1] = group;
		end
	end
	return groups;
end

FAIR_INLAND_SEA_MAX = 40;	-- 1.9 t12 (user): was 30
FAIR_INLAND_SEA_SHARE = 0.04;	-- 1.9.1 t2: on bigger maps an inland sea may be this share of the land
function FairSeaMax(land)
	-- 1.9.1 t2: 40 tiles on small maps, more on bigger ones (standard ~62, large ~99)
	return math.max(FAIR_INLAND_SEA_MAX, math.floor(land * FAIR_INLAND_SEA_SHARE));
end
FAIR_INLAND_SEA_COUNT = 2;	-- 1.9 t12: at most this many inland seas per map
FAIR_LAKE_MAX = 5;	-- 1.9 t12: enclosed water of at most this many tiles is a lake and always stays
--	-- 1.9 t7
FAIR_INLAND_SEA_RIM = 3;	-- 1.9 t7: tiles of land at least between a kept inland sea and the ocean
FAIR_SEA_REROLLS = 30;
FAIR_SEA_FILL_OK = 10;	-- 1.9.1 t2: a roll that would fill in more enclosed water than this is rolled again	-- 1.9.1 t2: new continents rolled at most this often because of a big enclosed sea
function FairBiggestEnclosedSea()
	-- the biggest body of water that touches neither the ocean nor the map's top / bottom row
	local W, H = Map.GetGridSize();
	local N = W * H;
	local water, neighbors = {}, {};
	for i = 0, N - 1 do
		water[i] = Map.GetPlotByIndex(i):IsWater();
		neighbors[i] = FairHexNeighbours(i, W, H);
	end
	local bodies = FairWaterComponents(water, true, neighbors);
	local ocean;
	for _, body in ipairs(bodies) do if not ocean or #body > #ocean then ocean = body end end
	-- 1.9.1 t2: returns how much water would be filled in: every enclosed body bigger than a
	-- lake, except the FAIR_INLAND_SEA_COUNT biggest ones that are small enough to stay.
	local sizes, land = {}, 0;
	for i = 0, N - 1 do if not water[i] then land = land + 1 end end
	for _, body in ipairs(bodies) do
		if body ~= ocean and #body > FAIR_LAKE_MAX then
			local edge = false;
			for _, i in ipairs(body) do if i < W or i >= N - W then edge = true; break end end
			if not edge then sizes[#sizes + 1] = #body end
		end
	end
	table.sort(sizes, function(a, b) return a > b end);
	local kept, filled = 0, 0;
	for _, n in ipairs(sizes) do
		if n <= FairSeaMax(land) and kept < FAIR_INLAND_SEA_COUNT then kept = kept + 1 else filled = filled + n end
	end
	return filled;
end
local function FairInlandWaters(shape)
	local W, H = Map.GetGridSize();
	local N = W * H;
	local water, neighbors, land = {}, {}, 0;
	for i = 0, N - 1 do
		water[i] = Map.GetPlotByIndex(i):IsWater();
		if not water[i] then land = land + 1 end
		neighbors[i] = FairHexNeighbours(i, W, H);
	end
	local bodies = FairWaterComponents(water, true, neighbors);
	local ocean;
	for _, body in ipairs(bodies) do
		if not ocean or #body > #ocean then ocean = body end
	end
	local exterior, enclosed, biggestSea = {}, {}, 0;
	for _, body in ipairs(bodies) do
		local outside = body == ocean;
		for _, i in ipairs(body) do
			if i < W or i >= N - W then outside = true; break end
		end
		if outside then
			for _, i in ipairs(body) do exterior[i] = true end
		end
	end
	-- 1.9 t7 (user: "some small seas are fine, just not huge with thin strips around"):
	-- with "no inland lakes" an enclosed sea of at most FAIR_INLAND_SEA_MAX tiles stays
	-- when at least FAIR_INLAND_SEA_RIM tiles of land lie between it and the ocean.
	local oceanDist, oq = {}, {};
	for i = 0, N - 1 do if exterior[i] then oceanDist[i] = 0; oq[#oq + 1] = i end end
	local ok = 1;
	while ok <= #oq do
		local i = oq[ok]; ok = ok + 1;
		for _, j in ipairs(neighbors[i]) do
			if oceanDist[j] == nil and not exterior[j] then oceanDist[j] = oceanDist[i] + 1; oq[#oq + 1] = j end
		end
	end
	fair_inlandSeasKept = 0;
	for _, body in ipairs(FairShuffled(bodies)) do	-- 1.9 t12: random order, so which 2 seas stay varies
		if not exterior[body[1]] then
			local keep, sea = false, false;
			if shape == 4 and #body <= FAIR_LAKE_MAX then
				keep = true;	-- a lake
			elseif shape == 4 and #body <= FairSeaMax(land) and fair_inlandSeasKept < FAIR_INLAND_SEA_COUNT then
				keep, sea = true, true;
				for _, i in ipairs(body) do
					if (oceanDist[i] or 99) <= FAIR_INLAND_SEA_RIM then keep = false; break end
				end
			end
			if keep then
				if sea then fair_inlandSeasKept = fair_inlandSeasKept + 1 end
				for _, i in ipairs(body) do exterior[i] = nil end
			else
				biggestSea = math.max(biggestSea, #body);
				for _, i in ipairs(body) do enclosed[#enclosed + 1] = i end
			end
		end
	end
	local target = math.max(12, math.floor(land * 0.03 + 0.5));
	if shape == 5 and biggestSea >= target then return end

	-- Fill enclosed basins first. For the sea preset, find a basin with a
	-- continuous land rim, far enough from both the ocean and the polar edges.
	local delta = #enclosed;
	fair_seaFilled = delta;	-- 1.9.1 t2: enclosed water tiles turned to land (last resort)
	for _, i in ipairs(enclosed) do water[i] = false end
	if shape == 5 then
		local distance, queue, core = {}, {}, {};
		for i = 0, N - 1 do
			if exterior[i] or i < W or i >= N-W then
				distance[i] = 0;
				queue[#queue + 1] = i;
			end
		end
		for _, i in ipairs(queue) do
			for _, j in ipairs(neighbors[i]) do
				if distance[j] == nil then
					distance[j] = distance[i] + 1;
					queue[#queue + 1] = j;
				end
			end
		end
		local basin;
		for buffer = 3, 2, -1 do
			for i = 0, N - 1 do core[i] = distance[i] >= buffer end
			basin = nil;
			for _, region in ipairs(FairWaterComponents(core, true, neighbors)) do
				if not basin or #region > #basin then basin = region end
			end
			if basin and #basin >= target then break end
		end
		if basin then
			local center = basin[1];
			for _, i in ipairs(basin) do
				if distance[i] > distance[center] then center = i end
			end
			local sea, visited = {center}, {[center] = true};
			for _, i in ipairs(sea) do
				if #sea >= target then break end
				for _, j in ipairs(FairShuffled(neighbors[i])) do
					if core[j] and not visited[j] then
						visited[j] = true;
						sea[#sea + 1] = j;
						if #sea >= target then break end
					end
				end
			end
			for _, i in ipairs(sea) do water[i] = true end
			delta = delta - #sea;
		end
	end

	-- Offset the change on the ocean shore. A single consecutive arc of wet
	-- neighbors keeps channels open, land bridges intact and the sea enclosed.
	while delta ~= 0 do
		local previous = delta;
		local coast = {};
		for i = W, N - W - 1 do
			local wet = 0;
			for _, j in ipairs(neighbors[i]) do if exterior[j] then wet = wet + 1 end end
			if wet > 0 and wet < 6 then coast[#coast + 1] = i end
		end
		for _, i in ipairs(FairShuffled(coast)) do
			if delta == 0 then break end
			local erode = delta > 0;
			if (erode and not water[i]) or (not erode and exterior[i]) then
				local transitions, inlandNeighbor = 0, false;
				for d, j in ipairs(neighbors[i]) do
					local k = neighbors[i][d % 6 + 1];
					if water[j] ~= water[k] then transitions = transitions + 1 end
					if water[j] and not exterior[j] then inlandNeighbor = true end
				end
				if transitions == 2 and not inlandNeighbor then
					water[i], exterior[i] = erode, erode;
					delta = delta + (erode and -1 or 1);
				end
			end
		end
		if delta == previous then break end
	end
	for i = 0, N - 1 do
		local p = Map.GetPlotByIndex(i);
		if p:IsWater() ~= water[i] then
			p:SetPlotType(water[i] and PlotTypes.PLOT_OCEAN or PlotTypes.PLOT_LAND, false, false);
		end
	end
	Map.RecalculateAreas();
end

function FairNoLakes()
	-- 1.9 t8 (user: "I don't see any lakes"): small lakes are back with the default shape;
	-- only "Compact Pangaea / no lakes" stays lake-free. (Big enclosed seas are still filled.)
	local shape = FairShape();
	return shape == 6;
end
local FairGameAddLakes = AddLakes;
function AddLakes()
	if not FairNoLakes() then FairGameAddLakes() end
end

FAIR_CARVE_CAP_DIST = 6;	-- land this close to a capital is never cut
function FairCarveBetween(asp)
	-- 1.9 t20 (user: "reduce area, not distances between players"): the capitals are
	-- already chosen on the full land; now bays are cut in from the OCEAN (never from
	-- lakes or inland seas) where land is FAIR_CARVE_CAP_DIST+ tiles from every capital:
	-- the gaps between players and the back land, on the main continent only (islands stay). Rounder bays first (tiles with
	-- more water around them), farther from capitals first; the land stays in one piece.
	local want = FAIR_LAND_PERCENT[Map.GetCustomOption(6) or 5] or 0;
	if want >= FAIR_LAND_SPACING_FLOOR then return end
	local share = 1 - (100 + want) / (100 + FAIR_LAND_SPACING_FLOOR);	-- of all land: -15 % -> 5.6 %, -20 % -> 11.1 %, -25 % -> 16.7 %
	local W, H = Map.GetGridSize();
	local caps = {};
	for _, sp in pairs(asp.startingPlots or {}) do if sp[1] ~= nil then caps[#caps + 1] = sp end end
	if #caps == 0 then return end
	-- only the main continent (the land most capitals stand on); islands are left alone
	local votes, mainArea, best = {}, -1, 0;
	for _, c in ipairs(caps) do
		local a = Map.GetPlot(c[1], c[2]):GetArea();
		votes[a] = (votes[a] or 0) + 1;
		if votes[a] > best then best, mainArea = votes[a], a end
	end
	-- the ocean: water areas bigger than any inland sea
	local sea, land = {}, 0;
	for i = 0, W * H - 1 do
		local q = Map.GetPlotByIndex(i);
		if q:IsWater() then
			if q:Area() ~= nil and q:Area():GetNumTiles() > 60 then sea[i] = true end
		else
			land = land + 1;
		end
	end
	local dist = {};
	for i = 0, W * H - 1 do
		local x, y = i % W, math.floor(i / W);
		local d = 999;
		for _, c in ipairs(caps) do d = math.min(d, Map.PlotDistance(x, y, c[1], c[2])) end
		dist[i] = d;
	end
	local function Land(j) return not Map.GetPlotByIndex(j):IsWater() end
	local function KeepsOnePiece(i)
		-- the land neighbours of i form one run around it (cutting i splits nothing)
		local nb = FairHexNeighbours(i, W, H);
		if #nb < 6 then return false end
		local runs, prev = 0, Land(nb[6]);
		local n = 0;
		for d = 1, 6 do local l = Land(nb[d]); if l then n = n + 1 end; if l and not prev then runs = runs + 1 end; prev = l end
		if n == 6 then return false end
		return runs <= 1;
	end
	local target = math.floor(land * share + 0.5);
	local cut = 0;
	while cut < target do
		local best, bestScore = nil, -1;
		for i = 0, W * H - 1 do
			if dist[i] >= FAIR_CARVE_CAP_DIST and Land(i) and Map.GetPlotByIndex(i):GetArea() == mainArea then
				local nb = FairHexNeighbours(i, W, H);
				local seaN, waterN, mtnN = 0, 0, 0;
				for _, j in ipairs(nb) do
					if sea[j] then seaN = seaN + 1 end
					if Map.GetPlotByIndex(j):IsWater() then waterN = waterN + 1 end
					if Map.GetPlotByIndex(j):IsMountain() then mtnN = mtnN + 1 end
				end
				-- 1.9 t23 (user: "mountains touching the coast, the game's Pangaea does not do that"):
				-- a bay never cuts a mountain or a tile next to one, so no mountain ends up on the sea
				if mtnN == 0 and not Map.GetPlotByIndex(i):IsMountain() and seaN > 0 and waterN == seaN and KeepsOnePiece(i) and not Map.GetPlotByIndex(i):IsStartingPlot() then
					-- no land tile next to it may be left as a 1-tile spit (5+ water around)
					local spit = false;
					for _, j in ipairs(nb) do
						if Land(j) then
							local w = 1;
							for _, k in ipairs(FairHexNeighbours(j, W, H)) do if k ~= i and Map.GetPlotByIndex(k):IsWater() then w = w + 1 end end
							if w >= 5 then spit = true; break end
						end
					end
					if not spit then
						local score = waterN * 6 + math.min(dist[i], 8) + Map.Rand(12, "BitMoreFairPangea - carve");
						if score > bestScore then best, bestScore = i, score end
					end
				end
			end
		end
		if best == nil then break end
		local q = Map.GetPlotByIndex(best);
		q:SetFeatureType(FeatureTypes.NO_FEATURE, -1);
		q:SetResourceType(-1);
		q:SetWOfRiver(false, FlowDirectionTypes.NO_FLOWDIRECTION);
		q:SetNWOfRiver(false, FlowDirectionTypes.NO_FLOWDIRECTION);
		q:SetNEOfRiver(false, FlowDirectionTypes.NO_FLOWDIRECTION);
		q:SetPlotType(PlotTypes.PLOT_OCEAN, false, false);
		q:SetTerrainType(TerrainTypes.TERRAIN_COAST, false, false);
		sea[best] = true;
		cut = cut + 1;
	end
	-- ocean next to the new coast becomes shallow coast, like the game's coastline
	for i = 0, W * H - 1 do
		local q = Map.GetPlotByIndex(i);
		if q:IsWater() and q:GetTerrainType() == TerrainTypes.TERRAIN_OCEAN and q:IsAdjacentToLand() then
			q:SetTerrainType(TerrainTypes.TERRAIN_COAST, false, false);
		end
	end
	fair_carved = cut;
	print("BitMoreFairPangea: land cut after the starts", cut, "of", land, "target", target);
end
FAIR_FRONT_DETOUR = 4;	-- 1.9.1 t16 (user: "players isolated in the corners: a mountain + some city states"): a longer walk than this around mountains to a neighbour capital opens a pass
FAIR_FRONT_MTN_COST = 4;	-- 1.9.1 t16: when opening, a mountain costs this many steps (so the pass goes through the thinnest part)
function FairOpenFronts(asp)
	-- 1.9.1 t16: from each capital to its 2 nearest capitals on the same landmass, the walk
	-- around mountains (water and mountains blocked) may be at most FAIR_FRONT_DETOUR longer than
	-- the straight distance. Longer: the cheapest way through (a mountain = FAIR_FRONT_MTN_COST
	-- steps) is found and its mountains become hills. The chains stay; they get a pass.
	local W, H = Map.GetGridSize();
	local caps = {};
	for _, sp in pairs(asp.startingPlots or {}) do if sp[1] ~= nil then caps[#caps + 1] = sp end end
	local function Walk(sx, sy, mtnCost)
		-- bucket queue (costs 1 and mtnCost); returns distances and the previous tile of each
		local s0 = sy * W + sx;
		local dist, prev, buckets = {[s0] = 0}, {}, {[0] = {s0}};
		local d, maxD = 0, 0;
		while d <= maxD do
			local b = buckets[d];
			if b ~= nil then
				local k = 1;
				while k <= #b do
					local i = b[k]; k = k + 1;
					if dist[i] == d then
						for _, j in ipairs(FairHexNeighbours(i, W, H)) do
							local q = Map.GetPlotByIndex(j);
							if not q:IsWater() and (mtnCost > 0 or not q:IsMountain()) then
								local nd = d + (q:IsMountain() and mtnCost or 1);
								if dist[j] == nil or nd < dist[j] then
									dist[j], prev[j] = nd, i;
									buckets[nd] = buckets[nd] or {};
									table.insert(buckets[nd], j);
									if nd > maxD then maxD = nd end
								end
							end
						end
					end
				end
				buckets[d] = nil;
			end
			d = d + 1;
		end
		return dist, prev;
	end
	local opened, passes = 0, 0;
	for ci, c in ipairs(caps) do
		local cp = Map.GetPlot(c[1], c[2]);
		local others = {};
		for cj, o in ipairs(caps) do
			if cj ~= ci and Map.GetPlot(o[1], o[2]):GetArea() == cp:GetArea() then
				others[#others + 1] = {o = o, d = Map.PlotDistance(c[1], c[2], o[1], o[2])};
			end
		end
		table.sort(others, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.o[1] * 1000 + a.o[2] < b.o[1] * 1000 + b.o[2] end);
		for k = 1, math.min(2, #others) do
			local o = others[k];
			local oi = o.o[2] * W + o.o[1];
			local wd = Walk(c[1], c[2], 0);
			if (wd[oi] or 999) - o.d > FAIR_FRONT_DETOUR then
				local _, prev = Walk(c[1], c[2], FAIR_FRONT_MTN_COST);
				local i, n = oi, 0;
				while i ~= nil and prev[i] ~= nil do
					local q = Map.GetPlotByIndex(i);
					if q:IsMountain() then q:SetPlotType(PlotTypes.PLOT_HILLS, false, true); n = n + 1 end
					i = prev[i];
				end
				if n > 0 then opened = opened + 1; passes = passes + n end
			end
		end
	end
	fair_frontsOpened = {ways = opened, tiles = passes};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: ways to neighbour capitals opened through mountains", opened, "mountains -> hills", passes);
end
function FairNoSeaMountains()
	-- 1.9 t23 (user: "mountains touching the coast ... make sure it doesn't happen"):
	-- a mountain next to the sea (any water but a lake or small inland sea) becomes a hill.
	local W, H = Map.GetGridSize();
	local n = 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if p:IsMountain() then
			for _, j in ipairs(FairHexNeighbours(i, W, H)) do
				local q = Map.GetPlotByIndex(j);
				if q:IsWater() and not q:IsLake() and (q:Area() == nil or q:Area():GetNumTiles() > 60 or q:Area():IsWater() == false) then
					p:SetPlotType(PlotTypes.PLOT_HILLS, false, true); n = n + 1; break
				end
			end
		end
	end
	print("BitMoreFairPangea: mountains on the sea coast -> hills", n);
end
FAIR_BONUS_OVER = 1.15;	-- 1.9.1 t11: bonus resources may be this much over the game's rate
FAIR_BONUS_DENSITY = 0.10;	-- 1.9 t24: the game's Pangaea has ~10 bonus resources per 100 land tiles (not mountains)
FAIR_BONUS_GAME_RATE = {COW = 1.06, WHEAT = 0.99, SHEEP = 2.43, DEER = 2.72, STONE = 1.42, BANANA = 0.79, BISON = 0.44, MARBLE = 0.4};	-- per 100 land tiles, the game's small Pangaea (Strategic Balance)
-- 1.9.1 t2: the game's Pangaea per 100 land tiles at 3 billion years, low sea, Strategic Balance (16 maps each)
FAIR_BONUS_RATE_STANDARD = {COW = 0.90, WHEAT = 1.02, SHEEP = 2.59, DEER = 2.59, STONE = 1.21, BANANA = 0.79, BISON = 0.39, MARBLE = 0.4};
FAIR_BONUS_RATE_LARGE = {COW = 0.91, WHEAT = 0.77, SHEEP = 2.18, DEER = 2.36, STONE = 1.12, BANANA = 0.79, BISON = 0.36, MARBLE = 0.4};
function FairTrimBonusDensity(asp)
	-- 1.9 t24 (user: "this area is so dense in resources ... less land = more resources per
	-- tile?"): our extras (tundra Deer / Sheep, Cattle, start lifts, city-state food) are
	-- fixed counts, so less land made bonus resources ~20 % denser than the game's. Bonus
	-- resources are removed down to the game's rate, from the most crowded spots first.
	-- Never within 3 tiles of a capital or 2 of a city state (their guaranteed food stays).
	local W, H = Map.GetGridSize();
	local keep = {};
	local function Protect(x, y, range)
		for _, q in ipairs(FairPlotsInRings(x, y, 0, range)) do keep[q:GetY() * W + q:GetX()] = true end
	end
	for _, sp in pairs(asp.startingPlots or {}) do if sp[1] ~= nil then Protect(sp[1], sp[2], 3) end end
	for _, c in pairs(asp.cityStatePlots or {}) do if c[1] ~= nil then Protect(c[1], c[2], 2) end end
	local function Bonus(i)
		local r = Map.GetPlotByIndex(i):GetResourceType(-1);
		return r ~= -1 and GameInfo.Resources[r] ~= nil and GameInfo.Resources[r].ResourceUsage == 0;
	end
	local land, list = 0, {};
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if not p:IsWater() and not p:IsMountain() then
			land = land + 1;
			if Bonus(i) then list[#list + 1] = i end
		end
	end
	-- 1.9.1 t2 (user: "measure resources on bigger sizes"): the game's Pangaea has fewer
	-- bonus resources per land tile on bigger maps; use its rates for this map size.
	local size = Map.GetWorldSize();
	local rates, density = FAIR_BONUS_GAME_RATE, FAIR_BONUS_DENSITY;
	if size == GameInfo.Worlds.WORLDSIZE_STANDARD.ID then rates, density = FAIR_BONUS_RATE_STANDARD, 0.095
	elseif size >= GameInfo.Worlds.WORLDSIZE_LARGE.ID then rates, density = FAIR_BONUS_RATE_LARGE, 0.085 end
	-- 1.9.1 t11 (user: "resources feel a bit sparse ... no dense areas like the game"): aim
	-- FAIR_BONUS_OVER over the game's rate, and remove at random, not from the densest spots.
	density = density * FAIR_BONUS_OVER;
	local cut = #list - math.floor(density * land + 0.5);
	local removed = 0;
	-- 1.9 t25 (user: "less sheep and such?"): only types over the game's rate per land tile
	-- are trimmed, the most over first (our extra Cattle, Wheat); Deer, Stone etc. under it stay.
	local count = {};
	for _, i in ipairs(list) do local r = Map.GetPlotByIndex(i):GetResourceType(-1); count[r] = (count[r] or 0) + 1 end
	local function Over(r)
		local row = GameInfo.Resources[r];
		local rate = row and rates[row.Type:sub(10)];
		if rate == nil then return 0 end
		return count[r] / math.max(0.5, FAIR_BONUS_OVER * rate * land / 100);
	end
	while removed < cut do
		local worst, worstOver = nil, 1.0;
		for r, n in pairs(count) do if n > 0 and Over(r) > worstOver then worst, worstOver = r, Over(r) end end
		if worst == nil then break end
		local best, bestN, bestR = nil, -1, 0;
		for _, i in ipairs(list) do
			if not keep[i] and Bonus(i) and Map.GetPlotByIndex(i):GetResourceType(-1) == worst then
				local n = 0;	-- 1.9.1 t11: no preference for crowded spots
				local rr = Map.Rand(1000, "BitMoreFairPangea - bonus density");
				if n > bestN or (n == bestN and rr < bestR) then best, bestN, bestR = i, n, rr end
			end
		end
		if best == nil then count[worst] = 0 else
			Map.GetPlotByIndex(best):SetResourceType(-1);
			count[worst] = count[worst] - 1;
			removed = removed + 1;
		end
	end
	print("BitMoreFairPangea: bonus resources trimmed to the game's density", removed, "of", #list, "land", land);
end
FAIR_CAPITAL_SNOW_RANGE = 3;
function FairCapitalSnow(asp)
	-- 1.9 t22 (user: "snow 3 tiles within cap can become tundra"): Tundra "Improved" only.
	if FAIR_GAME_TUNDRA then return end
	local n = 0;
	for _, sp in pairs(asp.startingPlots or {}) do
		if sp[1] ~= nil then
			for _, q in ipairs(FairPlotsInRings(sp[1], sp[2], 1, FAIR_CAPITAL_SNOW_RANGE)) do
				if not q:IsWater() and q:GetTerrainType() == TerrainTypes.TERRAIN_SNOW then
					q:SetTerrainType(TerrainTypes.TERRAIN_TUNDRA, false, true); n = n + 1;
				end
			end
		end
	end
	fair_snowNear = nil;	-- the snow changed: FairNearSnow measures again
	print("BitMoreFairPangea: snow near capitals -> tundra", n);
end
FAIR_GAME_TUNDRA = false;
function FairApplyTundraOption()
	-- 1.9 t19 (user: one map, tundra as an option): "Game's own" = the old Game Tundra twin map.
	FAIR_GAME_TUNDRA = (Map.GetCustomOption(10) == 2);
	if not FAIR_GAME_TUNDRA then return end
	FAIR_TUNDRA_LATITUDE = 0.6;
	FAIR_TUNDRA_LAKE_PERCENT = 0;
	FAIR_TUNDRA_RIVER_PERCENT = 0;
	FAIR_TUNDRA_HILLS_PERCENT = 0;
	FAIR_TUNDRA_EMPTY_FOREST_PERCENT = 0;
	FAIR_TUNDRA_FOREST_PERCENT = 0;
	FAIR_OUTER_IRON_PERCENT = 0;
	FAIR_RIVER_SKIP_TUNDRA = true;
end
function GeneratePlotTypes()
	-- Plot generation customized to ensure enough land belongs to the Pangaea.
	fair_plantLuxAll = nil; FairPlantationLux(-1);	-- 1.9.1 t11: the plantation list, built first (not inside another GameInfo loop)
	FairApplyTundraOption();
	print("Generating Plot Types (Lua Pangaea) ...");
	fair_seaRerolls, fair_bestSea = 0, nil;
	
	local fractal_world = PangaeaFractalWorld.Create();
	local plotTypes = fractal_world:GeneratePlotTypes();
	
	SetPlotTypes(plotTypes);
	local shape = FairShape();
	if shape == 4 or shape == 6 then FairInlandWaters(4) elseif shape == 5 then FairInlandWaters(5) end
	FairMountainCap();
	FairCoastHills();
	GenerateCoasts();
end
------------------------------------------------------------------------------
-- Remove a random sample without replacement. All clients use the map RNG.
local function FairTakeSample(items, target, visit)
	local n = math.floor(target);
	if Map.Rand(100, "Fair sample rounding") < (target - n) * 100 then n = n + 1 end
	n = math.min(n, #items);
	for i = 1, n do
		local pick = i + Map.Rand(#items - i + 1, "Fair sample");
		items[i], items[pick] = items[pick], items[i];
		visit(items[i]);
	end
	return n;
end

local function FairReduceOpenPlains()
	local candidates, open = {}, 0;
	local W, H = Map.GetGridSize();
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if p:GetPlotType() == PlotTypes.PLOT_LAND and p:GetTerrainType() == TerrainTypes.TERRAIN_PLAINS
			and p:GetFeatureType() == FeatureTypes.NO_FEATURE then
			open = open + 1;
			if not p:IsFreshWater() then
				local desert, tundra = 0, 0;
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do
					local terrain = Map.GetPlotByIndex(j):GetTerrainType();
					if terrain == TerrainTypes.TERRAIN_DESERT then desert = desert + 1 end
					if terrain == TerrainTypes.TERRAIN_TUNDRA then tundra = tundra + 1 end
				end
				if desert + tundra > 0 then
					candidates[#candidates + 1] = {p, desert > tundra and TerrainTypes.TERRAIN_DESERT or TerrainTypes.TERRAIN_TUNDRA};
				end
			end
		end
	end
	local removed = FairTakeSample(candidates, open * 0.05, function(entry)
		entry[1]:SetTerrainType(entry[2], false, true);
	end);
	print("BitMoreFairPangea: open plains, converted", open, removed);
end

-- An edge joins two hex corners. Group edges sharing a corner before sampling
-- so a river and its tributaries are either kept intact or removed together.
FAIR_RIVER_SHARE = 0.21;	-- 1.9: the cap aims here (desert rivers and the floor add a little after)
FAIR_RIVER_CAP_FLOOR = 0.19;	-- 1.9: the cap never removes a river system that would take the map under this
FAIR_RIVER_MIN = 0.18;	-- 1.9 (user): every map at least this much land on a river
FAIR_FLOOD_SHARE = 0.025;	-- 1.9 (user): floodplains like the game (about 2.5 % of land): flat desert on a river
FAIR_RIVER_SKIP_TUNDRA = false;	-- the Game Tundra variant: new rivers never start in tundra / snow
function FairRiverShare()
	local W, H = Map.GetGridSize();
	local land, river, flatDesertRiver = 0, 0, 0;
	for i = 0, W * H - 1 do
		local q = Map.GetPlotByIndex(i);
		if not q:IsWater() and not q:IsMountain() then
			land = land + 1;
			if q:IsRiver() then
				river = river + 1;
				if q:GetTerrainType() == TerrainTypes.TERRAIN_DESERT then flatDesertRiver = flatDesertRiver + 1 end
			end
		end
	end
	return river / math.max(1, land), flatDesertRiver, land;
end
function FairStartRiver(want)
	-- one new river from an inland tile (2+ tiles from any water, not on a river);
	-- want(plot) picks the source tiles. Returns true when one was made.
	local W, H = Map.GetGridSize();
	local list = {};
	for i = 0, W * H - 1 do
		local q = Map.GetPlotByIndex(i);
		if not q:IsWater() and not q:IsMountain() and not q:IsRiver() and not q:IsCoastalLand() and want(q)
			and not Map.FindWater(q, 2, true) then
			local t = q:GetTerrainType();
			if not (FAIR_RIVER_SKIP_TUNDRA and (t == TerrainTypes.TERRAIN_TUNDRA or t == TerrainTypes.TERRAIN_SNOW)) then list[#list + 1] = q end
		end
	end
	if #list == 0 then return false end
	-- 1.9 t25: among the driest third of the candidates (farthest from rivers and lakes)
	local _, dist = FairDryAreas();
	table.sort(list, function(a, b)
		local da, db = dist[a:GetY() * W + a:GetX()] or 99, dist[b:GetY() * W + b:GetX()] or 99;
		if da ~= db then return da > db end
		return a:GetY() * W + a:GetX() < b:GetY() * W + b:GetX();
	end);
	local q = list[1 + Map.Rand(math.max(1, math.ceil(#list / 3)), "BitMoreFairPangea - new river source")];
	local corner = q:GetInlandCorner();
	if corner == nil then return false end
	DoRiver(corner);
	return true;
end
FAIR_DRY_RANGE = 4;	-- 1.9.1 t10 (user: "more rivers on areas that have none", was 4): a land tile this far (or farther) from any river or lake is "dry"
FAIR_DRY_MAX = 30;	-- 1.9.1 t10 (was 30): no connected dry area bigger than this
function FairDryAreas()
	-- distance of every tile to the nearest river or lake, and the dry areas (biggest first)
	local W, H = Map.GetGridSize();
	local dist, q, k = {}, {}, 1;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if (not p:IsWater() and p:IsRiver()) or p:IsLake() then dist[i] = 0; q[#q + 1] = i end
	end
	while k <= #q do
		local i = q[k]; k = k + 1;
		for _, j in ipairs(FairHexNeighbours(i, W, H)) do
			if dist[j] == nil then dist[j] = dist[i] + 1; q[#q + 1] = j end
		end
	end
	local function Dry(i)
		local p = Map.GetPlotByIndex(i);
		return not p:IsWater() and not p:IsMountain() and (dist[i] or 99) >= FAIR_DRY_RANGE;
	end
	local seen, best = {}, {};
	for i0 = 0, W * H - 1 do
		if not seen[i0] and Dry(i0) then
			local area, kk = {i0}, 1;
			seen[i0] = true;
			while kk <= #area do
				for _, j in ipairs(FairHexNeighbours(area[kk], W, H)) do
					if not seen[j] and Dry(j) then seen[j] = true; area[#area + 1] = j end
				end
				kk = kk + 1;
			end
			if #area > #best then best = area end
		end
	end
	return best, dist;
end
function FairWaterDryAreas()
	-- 1.9 t25 (user: "no very large areas with 0 river ... just hills and such"): while
	-- the biggest dry area is over FAIR_DRY_MAX tiles, a new river starts at its driest
	-- tile that can hold a river source.
	local W, H = Map.GetGridSize();
	local tried, made = {}, 0;
	for round = 1, 15 do
		local area, dist = FairDryAreas();
		if #area <= FAIR_DRY_MAX then break end
		table.sort(area, function(a, b) if dist[a] ~= dist[b] then return (dist[a] or 99) > (dist[b] or 99) end return a < b end);
		local done = false;
		for _, i in ipairs(area) do
			local q = Map.GetPlotByIndex(i);
			if not tried[i] and not q:IsCoastalLand() and not Map.FindWater(q, 2, true) then
				tried[i] = true;
				local t = q:GetTerrainType();
				if not (FAIR_RIVER_SKIP_TUNDRA and (t == TerrainTypes.TERRAIN_TUNDRA or t == TerrainTypes.TERRAIN_SNOW)) then
					local corner = q:GetInlandCorner();
					if corner ~= nil then
						DoRiver(corner);
						local area2 = FairDryAreas();
						if #area2 < #area then made = made + 1; done = true; break end
					end
				end
			end
		end
		if not done then break end
	end
	local area = FairDryAreas();
	print("BitMoreFairPangea: rivers added in dry areas", made, "biggest dry area now", #area);
end
function FairRiverFloor()
	-- 1.9: rivers through the desert until floodplains can match the game, then
	-- rivers anywhere until FAIR_RIVER_MIN of the land touches a river.
	local share, desertRiver, land = FairRiverShare();
	local desertMade, made = 0, 0;
	for tries = 1, 60 do
		if desertRiver >= FAIR_FLOOD_SHARE * land then break end
		if not FairStartRiver(function(q) return q:GetTerrainType() == TerrainTypes.TERRAIN_DESERT end) then break end
		desertMade = desertMade + 1;
		share, desertRiver, land = FairRiverShare();
	end
	for tries = 1, 120 do
		if share >= FAIR_RIVER_MIN then break end
		if not FairStartRiver(function(q) return true end) then break end
		made = made + 1;
		share, desertRiver, land = FairRiverShare();
	end
	print("BitMoreFairPangea: rivers added: desert", desertMade, "floor", made, "share", share);
end
local function FairReduceRivers(targetShare, fraction)
	local W, H = Map.GetGridSize();
	local endsAt, edges = {}, {};
	local function corner(x, y)
		return (y + 2) * (2 * W) + x % (2 * W);
	end
	local function add(p, setter, a, b)
		local edge = {plot = p, clear = setter, a = a, b = b};
		edges[#edges + 1] = edge;
		for _, key in ipairs({a, b}) do
			endsAt[key] = endsAt[key] or {};
			table.insert(endsAt[key], edge);
		end
	end
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		local x, y = 2 * p:GetX() + p:GetY() % 2, 3 * p:GetY();
		local se, south, sw = corner(x + 1, y - 1), corner(x, y - 2), corner(x - 1, y - 1);
		if p:IsWOfRiver() then add(p, p.SetWOfRiver, corner(x + 1, y + 1), se); edges[#edges].other = Map.PlotDirection(p:GetX(), p:GetY(), DirectionTypes.DIRECTION_EAST) end
		if p:IsNWOfRiver() then add(p, p.SetNWOfRiver, se, south); edges[#edges].other = Map.PlotDirection(p:GetX(), p:GetY(), DirectionTypes.DIRECTION_SOUTHEAST) end
		if p:IsNEOfRiver() then add(p, p.SetNEOfRiver, south, sw); edges[#edges].other = Map.PlotDirection(p:GetX(), p:GetY(), DirectionTypes.DIRECTION_SOUTHWEST) end
	end
	local systems = {};
	for _, first in ipairs(edges) do
		if not first.seen then
			local system = {first};
			systems[#systems + 1] = system;
			first.seen = true;
			for _, edge in ipairs(system) do
				for _, key in ipairs({edge.a, edge.b}) do
					for _, neighbor in ipairs(endsAt[key]) do
						if not neighbor.seen then
							neighbor.seen = true;
							system[#system + 1] = neighbor;
						end
					end
				end
			end
		end
	end
	local function RawClear(system)
		for _, edge in ipairs(system) do
			local p = edge.plot;
			edge.clear(p, false, FlowDirectionTypes.NO_FLOWDIRECTION);
			if not (p:IsWOfRiver() or p:IsNWOfRiver() or p:IsNEOfRiver()) then _rivers[p] = nil end
		end
	end
	-- 1.9 t25 (user: "no big areas with 0 river"): a river system is only removed when the
	-- map keeps no dry area over FAIR_DRY_MAX tiles (or no bigger dry area than now).
	local gTouch, gTiles = {}, {};
	for _, system in ipairs(systems) do
		local set = {};
		for _, edge in ipairs(system) do
			for _, q in ipairs({edge.plot, edge.other}) do
				if q ~= nil and not q:IsWater() then
					local i = q:GetY() * W + q:GetX();
					if not set[i] then set[i] = true; gTouch[i] = (gTouch[i] or 0) + 1 end
				end
			end
		end
		gTiles[system] = set;
	end
	local function BiggestDry(lose)
		local dist, q, k = {}, {}, 1;
		for i = 0, W * H - 1 do
			local p = Map.GetPlotByIndex(i);
			if (not p:IsWater() and p:IsRiver() and not (lose and lose[i])) or p:IsLake() then dist[i] = 0; q[#q + 1] = i end
		end
		while k <= #q do
			local i = q[k]; k = k + 1;
			if dist[i] < FAIR_DRY_RANGE then
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do if dist[j] == nil then dist[j] = dist[i] + 1; q[#q + 1] = j end end
			end
		end
		local seen, big = {}, 0;
		local function Dry(i) local p = Map.GetPlotByIndex(i); return not p:IsWater() and not p:IsMountain() and dist[i] == nil end
		for i0 = 0, W * H - 1 do
			if not seen[i0] and Dry(i0) then
				local a, kk = {i0}, 1; seen[i0] = true;
				while kk <= #a do
					for _, j in ipairs(FairHexNeighbours(a[kk], W, H)) do if not seen[j] and Dry(j) then seen[j] = true; a[#a + 1] = j end end
					kk = kk + 1;
				end
				if #a > big then big = #a end
			end
		end
		return big;
	end
	local dryNow = BiggestDry(nil);
	local kept = 0;
	local function Clear(system)
		local lose = {};
		for i in pairs(gTiles[system] or {}) do if gTouch[i] == 1 then lose[i] = true end end
		local after = BiggestDry(lose);
		if after > FAIR_DRY_MAX and after > dryNow then kept = kept + 1; return false end
		RawClear(system);
		for i in pairs(gTiles[system] or {}) do gTouch[i] = gTouch[i] - 1 end
		dryNow = math.max(after, 0);
		return true;
	end
	local removed = 0;
	if targetShare == "crowd" then
		-- 1.9 t17: a river tile is "crowded" when 70 %+ of the land within 2 tiles
		-- touches a river. Systems touching the most crowded tiles go first, never
		-- under FAIR_RIVER_MIN of the land.
		local land, river = 0, 0;
		for i = 0, W * H - 1 do
			local q = Map.GetPlotByIndex(i);
			if not q:IsWater() and not q:IsMountain() then land = land + 1; if q:IsRiver() then river = river + 1 end end
		end
		local touch, tilesOf = {}, {};
		for _, system in ipairs(systems) do
			local set = {};
			for _, edge in ipairs(system) do
				for _, q in ipairs({edge.plot, edge.other}) do
					if q ~= nil and not q:IsWater() and not q:IsMountain() then
						local i = q:GetY() * W + q:GetX();
						if not set[i] then set[i] = true; touch[i] = (touch[i] or 0) + 1 end
					end
				end
			end
			tilesOf[system] = set;
		end
		local function Crowded(i)
			local q = Map.GetPlotByIndex(i);
			if not q:IsRiver() then return false end
			local l, rv = 0, 0;
			for _, j in ipairs(FairPlotsInRange(i % W, math.floor(i / W), 0, 2)) do
				local o = Map.GetPlotByIndex(j);
				if not o:IsWater() and not o:IsMountain() then l = l + 1; if o:IsRiver() then rv = rv + 1 end end
			end
			return l >= 8 and rv >= 0.7 * l;
		end
		local floor = math.floor(FAIR_RIVER_MIN * land);
		for round = 1, 40 do
			local best, bestN = nil, 0;
			for _, system in ipairs(systems) do
				if not system.gone then
					local n = 0;
					for i in pairs(tilesOf[system]) do if Crowded(i) then n = n + 1 end end
					if n > bestN then best, bestN = system, n end
				end
			end
			if best == nil then break end
			local drop = 0;
			for i in pairs(tilesOf[best]) do if touch[i] == 1 then drop = drop + 1 end end
			best.gone = true;
			if river - drop >= floor and Clear(best) then
				for i in pairs(tilesOf[best]) do touch[i] = touch[i] - 1 end
				river = river - drop;
				removed = removed + 1;
			end
		end
		print("BitMoreFairPangea: crowded river systems removed", removed);
		return;
	end
	if targetShare ~= nil then
		-- 1.8 t12 (user): whole river systems go, at random, until at most targetShare
		-- of the land (not mountains) touches a river.
		local function Share()
			local land, river = 0, 0;
			for i = 0, W * H - 1 do
				local q = Map.GetPlotByIndex(i);
				if not q:IsWater() and not q:IsMountain() then
					land = land + 1;
					if q:IsRiver() then river = river + 1 end
				end
			end
			return river / math.max(1, land);
		end
		-- 1.9: never overshoot. Each tile counts the river systems it touches; a
		-- system whose removal would drop the map under FAIR_RIVER_CAP_FLOOR is skipped.
		local land, river = 0, 0;
		for i = 0, W * H - 1 do
			local q = Map.GetPlotByIndex(i);
			if not q:IsWater() and not q:IsMountain() then
				land = land + 1;
				if q:IsRiver() then river = river + 1 end
			end
		end
		local touch, tilesOf = {}, {};
		for n, system in ipairs(systems) do
			local set = {};
			for _, edge in ipairs(system) do
				for _, q in ipairs({edge.plot, edge.other}) do
					if q ~= nil and not q:IsWater() and not q:IsMountain() then
						local i = q:GetY() * W + q:GetX();
						if not set[i] then set[i] = true; touch[i] = (touch[i] or 0) + 1 end
					end
				end
			end
			tilesOf[system] = set;
		end
		local floor = math.floor(FAIR_RIVER_CAP_FLOOR * land);
		for _, system in ipairs(FairShuffled(systems)) do
			if river <= targetShare * land then break end
			local drop = 0;
			for i in pairs(tilesOf[system]) do if touch[i] == 1 then drop = drop + 1 end end
			if river - drop >= floor and Clear(system) then
				for i in pairs(tilesOf[system]) do touch[i] = touch[i] - 1 end
				river = river - drop;
				removed = removed + 1;
			end
		end
	else
		removed = FairTakeSample(systems, #systems * (fraction or 0.05), Clear);
	end
	print("BitMoreFairPangea: river systems, removed", #systems, removed);
end

function GenerateTerrain()
	
	-- Get Temperature setting input by user.
	local temp = Map.GetCustomOption(2)
	if temp == 5 then
		temp = 1 + Map.Rand(4, "Random Temperature - Lua");
	end

	-- BitMoreFair (user, 11-16): a wider tundra band (the game: from 0.6), snow as the game has it.
	local gameTemperature = ({1, 2, 2, 3})[temp] or 2;
	local args = {temperature = gameTemperature, fTundraLatitude = FAIR_TUNDRA_LATITUDE,
		iDesertPercent = FAIR_DESERT_PERCENT};	-- 1.8 t5 (user): less unsettleable desert (the game: 32)
	-- Use half the game's Cool adjustments for the new Normal. Temperate
	-- and Cool share a snow line; the generator moves the tundra and warm bands.
	if temp == 2 then
		args.temperature = 1;
		args.temperature_shift = 0.05;
		args.desert_shift = 8;
	end
	local terraingen = TerrainGenerator.Create(args);

	terrainTypes = terraingen:GenerateTerrain();
	
	SetTerrainTypes(terrainTypes);
	if not FAIR_GAME_TUNDRA then FairThinSnow() end	-- 1.9.1 t3 (user: "less snow on improved tundra")
	-- 1.9 t22 (user): big snow areas stay as the game makes them (FairBreakSnow off)
end
------------------------------------------------------------------------------
FAIR_SNOW_THIN_PASSES = 1;	-- 1.9.1 t3: snow's edge next to other land turns to tundra (this many rings)
function FairThinSnow()
	local W, H = Map.GetGridSize();
	local changed = 0;
	for pass = 1, FAIR_SNOW_THIN_PASSES do
		local list = {};
		for i = 0, W * H - 1 do
			local p = Map.GetPlotByIndex(i);
			if not p:IsWater() and not p:IsMountain() and p:GetTerrainType() == TerrainTypes.TERRAIN_SNOW then
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do
					local q = Map.GetPlotByIndex(j);
					if not q:IsWater() and q:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW then list[#list + 1] = p; break end
				end
			end
		end
		for _, p in ipairs(list) do p:SetTerrainType(TerrainTypes.TERRAIN_TUNDRA, false, true); changed = changed + 1 end
	end
	fair_snowThinned = changed;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: snow edge -> tundra", changed);
end
FAIR_SNOW_PATCH_MAX = 4;	-- 1.8 (user): no large snow areas; a snow patch keeps at most this many land tiles
function FairBreakSnow()
	-- Every connected snow area (land, not mountain) bigger than FAIR_SNOW_PATCH_MAX
	-- turns to tundra from its warm edge (nearest the equator) until it is that small.
	local W, H = Map.GetGridSize();
	local function Snow(i)
		local p = Map.GetPlotByIndex(i);
		return not p:IsWater() and not p:IsMountain() and p:GetTerrainType() == TerrainTypes.TERRAIN_SNOW;
	end
	local seen, changed = {}, 0;
	for i0 = 0, W * H - 1 do
		if Snow(i0) and not seen[i0] then
			local area, k = {i0}, 1;
			seen[i0] = true;
			while k <= #area do
				for _, j in ipairs(FairHexNeighbours(area[k], W, H)) do
					if not seen[j] and Snow(j) then seen[j] = true; area[#area + 1] = j end
				end
				k = k + 1;
			end
			if #area > FAIR_SNOW_PATCH_MAX then
				local function Lat(i) return math.abs(math.floor(i / W) - (H - 1) / 2) end
				for _, i in ipairs(area) do seen[i] = Lat(i) * 1000 + Map.Rand(1000, "BitMoreFairPangea - snow") end
				table.sort(area, function(a, b) if seen[a] ~= seen[b] then return seen[a] < seen[b] end return a < b end);
				for n = 1, #area - FAIR_SNOW_PATCH_MAX do
					Map.GetPlotByIndex(area[n]):SetTerrainType(TerrainTypes.TERRAIN_TUNDRA, false, false);
					changed = changed + 1;
				end
				for _, i in ipairs(area) do seen[i] = true end
			end
		end
	end
	fair_snowToTundra = changed;
	print("BitMoreFairPangea: snow -> tundra", changed);
end
------------------------------------------------------------------------------
FAIR_BARREN_MAX = 7;	-- 1.8 (user): a bare dry area keeps at most this many tiles
function FairBreakBarren()
	-- Bare = flat tundra / desert / snow / plains with no feature, no resource and
	-- no fresh water. A connected bare area bigger than FAIR_BARREN_MAX gets tiles
	-- from its middle (most bare neighbours) turned into something: a hill (any
	-- terrain), or forest on tundra and plains; desert can also turn to plains.
	-- Repeats until no bare area is too big. Never touches grassland or tiles with water.
	local W, H = Map.GetGridSize();
	local T = TerrainTypes;
	local forest = FeatureTypes.FEATURE_FOREST;
	local function Bare(i)
		local p = Map.GetPlotByIndex(i);
		if p:IsWater() or p:GetPlotType() ~= PlotTypes.PLOT_LAND then return false end
		if p:GetFeatureType() ~= FeatureTypes.NO_FEATURE or p:GetResourceType(-1) ~= -1 then return false end
		if p:IsRiver() or p:IsFreshWater() then return false end
		local t = p:GetTerrainType();
		if FAIR_GAME_TUNDRA then return t == T.TERRAIN_DESERT or t == T.TERRAIN_PLAINS end	-- tundra / snow left alone
		return t == T.TERRAIN_TUNDRA or t == T.TERRAIN_DESERT or t == T.TERRAIN_PLAINS;	-- 1.9 t22: snow left alone
	end
	local hills, forests, plains = 0, 0, 0;
	for round = 1, 200 do
		local seen, fixedAny = {}, false;
		for i0 = 0, W * H - 1 do
			if not seen[i0] and Bare(i0) then
				local area, k = {i0}, 1;
				seen[i0] = true;
				while k <= #area do
					for _, j in ipairs(FairHexNeighbours(area[k], W, H)) do
						if not seen[j] and Bare(j) then seen[j] = true; area[#area + 1] = j end
					end
					k = k + 1;
				end
				if #area > FAIR_BARREN_MAX then
					-- the tile with the most bare neighbours (the middle of the area)
					local best, bestN, bestR = nil, -1, 0;
					for _, i in ipairs(area) do
						local n = 0;
						for _, j in ipairs(FairHexNeighbours(i, W, H)) do if Bare(j) then n = n + 1 end end
						local r = Map.Rand(1000, "BitMoreFairPangea - barren pick");
						if n > bestN or (n == bestN and r < bestR) then best, bestN, bestR = i, n, r end
					end
					local p = Map.GetPlotByIndex(best);
					local t = p:GetTerrainType();
					local roll = Map.Rand(100, "BitMoreFairPangea - barren fix");
					if t == T.TERRAIN_DESERT then	-- 1.8 t5 (user): desert becomes plains, not hills
						p:SetTerrainType(FairNearSnow(p) and T.TERRAIN_TUNDRA or T.TERRAIN_PLAINS, false, true); plains = plains + 1;
					elseif t == T.TERRAIN_SNOW then
						p:SetTerrainType(T.TERRAIN_TUNDRA, false, true); plains = plains + 1;
					elseif roll < 40 or FairNearSnow(p, FAIR_SNOW_FOREST_ZONE) then
						p:SetPlotType(PlotTypes.PLOT_HILLS, false, true); hills = hills + 1;
					else
						p:SetFeatureType(forest, -1); forests = forests + 1;
					end
					fixedAny = true;
				end
			end
		end
		if not fixedAny then break end
	end
	fair_barrenFix = hills + forests + plains;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: bare areas broken up: hills", hills, "forests", forests, "desert->plains / snow->tundra", plains);
end
------------------------------------------------------------------------------
function AddFeatures()
	print("Adding Features (Lua Pangaea) ...");

	-- Get Rainfall setting input by user.
	local rain = Map.GetCustomOption(3)
	if rain == 4 then
		rain = 1 + Map.Rand(3, "Random Rainfall - Lua");
	end
	
	-- 1.9 t2 (user: no random trimming of woods): the game's generator simply makes
	-- fewer forests / jungles (the game: 31 / 65), so the woods keep their natural shapes.
	local args = {rainfall = rain, iForestPercent = FAIR_FOREST_GEN_PERCENT, forest_grain = 8, iJunglePercent = FairJungleCivs() > 0 and FAIR_JUNGLE_GEN_BIAS or FAIR_JUNGLE_GEN_PERCENT}
	local featuregen = FeatureGenerator.Create(args);

	-- False parameter removes mountains from coastlines.
	featuregen:AddFeatures(false);

	-- BitMoreFairPangea: the sea lanes stay free of ice.
	local iceCleared = 0;
	for _, i in ipairs(fair_laneIce or {}) do
		local plot = Map.GetPlotByIndex(i);
		if plot:GetFeatureType() == FeatureTypes.FEATURE_ICE then
			plot:SetFeatureType(FeatureTypes.NO_FEATURE, -1);
			iceCleared = iceCleared + 1;
		end
	end
	print("BitMoreFairPangea: ice cleared on the sea lanes", iceCleared);

	-- BitMoreFairPangea: a few more hills, mostly in the tundra; tundra lakes.
	FairTerrainTweak();
	FairBreakFlatZones();	-- 1.9.1 t9 (user: "avoid vast flat rivers or areas ... fine if we up the hill count a bit")
	if not FairNoLakes() then FairTundraLakes() end
	-- 1.8: FairReduceOpenPlains() removed: it turned dry plains next to desert/tundra INTO desert/tundra.
	if not FAIR_GAME_TUNDRA then FairSnowZone() end
	FairBreakBarren();
	FairThinForests();	-- the "Forest and jungle" option, on top
	FairSporadicWoods();	-- 1.9.1 t16 (user): a bit less, more scattered jungle and forest on grassland / plains
end
------------------------------------------------------------------------------
FAIR_FLAT_ZONE_MAX = 3;	-- 1.9.1 t11 (user: "too many large stretches of land with no hills"): was 6	-- 1.9.1 t9: flat land 2+ tiles from any hill or mountain keeps at most this many connected tiles
function FairBreakFlatZones()
	-- Flat land tiles 2+ tiles from every hill and mountain form "flat zones"; while one is
	-- bigger than FAIR_FLAT_ZONE_MAX, its tile farthest from the hills (ties: dice) becomes a
	-- hill (forest / jungle stay on it). Never flood plains, marsh, oasis, ice, snow, a
	-- natural wonder, a resource or a start. Runs before the starts are chosen.
	local W, H = Map.GetGridSize();
	local F = FeatureTypes;
	local function CanRaise(p)
		local f = p:GetFeatureType();
		return p:GetPlotType() == PlotTypes.PLOT_LAND and not p:IsWater() and p:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW
			and (f == F.NO_FEATURE or f == F.FEATURE_FOREST or f == F.FEATURE_JUNGLE)
			and p:GetResourceType(-1) == -1 and not p:IsStartingPlot();
	end
	local raised = 0;
	for round = 1, 400 do
		local dist, q, k = {}, {}, 1;
		for i = 0, W * H - 1 do
			local p = Map.GetPlotByIndex(i);
			if not p:IsWater() and (p:IsHills() or p:IsMountain()) then dist[i] = 0; q[#q + 1] = i end
		end
		while k <= #q do
			local i = q[k]; k = k + 1;
			if dist[i] < 6 then
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do
					if dist[j] == nil then dist[j] = dist[i] + 1; q[#q + 1] = j end
				end
			end
		end
		local function Far(i)
			local p = Map.GetPlotByIndex(i);
			return not p:IsWater() and p:GetPlotType() == PlotTypes.PLOT_LAND and (dist[i] or 99) >= 2;
		end
		local seen, did = {}, false;
		for i0 = 0, W * H - 1 do
			if not seen[i0] and Far(i0) then
				local area, kk = {i0}, 1; seen[i0] = true;
				while kk <= #area do
					for _, j in ipairs(FairHexNeighbours(area[kk], W, H)) do
						if not seen[j] and Far(j) then seen[j] = true; area[#area + 1] = j end
					end
					kk = kk + 1;
				end
				if #area > FAIR_FLAT_ZONE_MAX then
					local best, bestScore = nil, -1;
					for _, i in ipairs(area) do
						local p = Map.GetPlotByIndex(i);
						if CanRaise(p) then
							local inside = 0;
							for _, j in ipairs(FairHexNeighbours(i, W, H)) do if Far(j) then inside = inside + 1 end end
							local score = math.min(dist[i] or 99, 9) * 10000 + inside * 1000 + Map.Rand(1000, "BitMoreFairPangea - flat zone");
							if score > bestScore then best, bestScore = p, score end
						end
					end
					if best ~= nil then best:SetPlotType(PlotTypes.PLOT_HILLS, false, false); raised = raised + 1; did = true; break end
				end
			end
		end
		if not did then break end
	end
	fair_flatHills = raised;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: flat zones broken up with hills", raised);
end
FAIR_OPEN_MAX = 45;	-- 1.9 t17: open land (no feature, grass / plains / tundra, flat or hills) keeps at most this many connected tiles
function FairBreakOpen(asp)
	local W, H = Map.GetGridSize();
	local T = TerrainTypes;
	local forest = FeatureTypes.FEATURE_FOREST;
	local function Open(i)
		local p = Map.GetPlotByIndex(i);
		if p:IsWater() or p:IsMountain() or p:GetFeatureType() ~= FeatureTypes.NO_FEATURE or p:GetResourceType(-1) ~= -1 then return false end
		local t = p:GetTerrainType();
		if t == T.TERRAIN_TUNDRA and FAIR_RIVER_SKIP_TUNDRA then return false end	-- Game Tundra variant: tundra left alone
		return t == T.TERRAIN_GRASS or t == T.TERRAIN_PLAINS or t == T.TERRAIN_TUNDRA;
	end
	local added = 0;
	for round = 1, 300 do
		local seen, did = {}, false;
		for i0 = 0, W * H - 1 do
			if not seen[i0] and Open(i0) then
				local area, k = {i0}, 1;
				seen[i0] = true;
				while k <= #area do
					for _, j in ipairs(FairHexNeighbours(area[k], W, H)) do
						if not seen[j] and Open(j) then seen[j] = true; area[#area + 1] = j end
					end
					k = k + 1;
				end
				if #area > FAIR_OPEN_MAX then
					local best, bestN, bestR = nil, -1, 0;
					for _, i in ipairs(area) do
						local p = Map.GetPlotByIndex(i);
						local nearCap = false;
						for _, sp in pairs(asp and asp.startingPlots or {}) do if Map.PlotDistance(p:GetX(), p:GetY(), sp[1], sp[2]) <= 1 then nearCap = true end end
						if not nearCap and not p:IsStartingPlot() and not FairNearSnow(p, FAIR_SNOW_FOREST_ZONE) then
							local n = 0;
							for _, j in ipairs(FairHexNeighbours(i, W, H)) do if Open(j) then n = n + 1 end end
							local rr = Map.Rand(1000, "BitMoreFairPangea - open area");
							if n > bestN or (n == bestN and rr < bestR) then best, bestN, bestR = i, n, rr end
						end
					end
					if best ~= nil then
						-- a small wood (2-3 tiles), not a single tree
						Map.GetPlotByIndex(best):SetFeatureType(forest, -1);
						added = added + 1; did = true;
						local more = 1 + Map.Rand(2, "BitMoreFairPangea - open wood size");
						for _, j in ipairs(FairShuffled(FairHexNeighbours(best, W, H))) do
							if more <= 0 then break end
							if Open(j) and not FairNearSnow(Map.GetPlotByIndex(j), FAIR_SNOW_FOREST_ZONE) then
								Map.GetPlotByIndex(j):SetFeatureType(forest, -1);
								added = added + 1; more = more - 1;
							end
						end
					end
				end
			end
		end
		if not did then break end
	end
	fair_openForests = added;
	print("BitMoreFairPangea: open areas broken up with forests", added);
end
FAIR_FOREST_GEN_PERCENT = 20;	-- 1.9 t17: was 17 (user: the game's forest per land area, ~25 %)
--	-- 1.9 t2: the feature generator's forest amount (the game 31); target forest 18-24 % of land
FAIR_JUNGLE_GEN_PERCENT = 60;	-- jungle ~6.5 %	-- 1.9 t17: was 52 (the game ~7 % of land)
--	-- 1.9 t2: the feature generator's jungle amount (the game 65); target jungle 6-7 % of land
FAIR_FOREST_MAX = 0.22;	-- (FairBalanceWoods no longer runs since t2)	-- 1.9: forest above this share of land is thinned, thickest woods first
FAIR_JUNGLE_GEN_BIAS = 60;	-- 1.9.1 t16 (user: "real Pangaea has more sporadic jungle"): no map-wide boost any more (t14: 80); jungle civs get theirs at the start
FAIR_JUNGLE_CIV_MIN = 3;	-- 1.9.1 t14: a jungle civ's start gets at least this many jungle tiles within 2
function FairJungleAtJungleCivs(biases)
	-- After the civs have their starts: a civ with a jungle bias and fewer than FAIR_JUNGLE_CIV_MIN
	-- jungle tiles within 2 gets jungle grown there: on grassland / plains (flat or hills), next to
	-- jungle first, then forest, then open land; never the start tile, a river-side flood plain,
	-- marsh, oasis or a natural wonder. (Resources are not placed yet.)
	local jungle = FeatureTypes.FEATURE_JUNGLE;
	local grown = 0;
	for _, bias in ipairs(biases or {}) do
		local wants = false;
		for _, k in ipairs(bias.prefer or {}) do if k == 2 then wants = true end end
		local sp = wants and Players[bias.id]:GetStartingPlot() or nil;
		if sp ~= nil and FairColdStart(sp:GetX(), sp:GetY()) then sp = nil end	-- 1.9.1 t18 (user): never jungle in the tundra
		if sp ~= nil then
			local have = 0;
			local ring = FairPlotsInRings(sp:GetX(), sp:GetY(), 1, 2);
			for _, q in ipairs(ring) do if q:GetFeatureType() == jungle then have = have + 1 end end
			while have < FAIR_JUNGLE_CIV_MIN do
				local best, bestScore = nil, -1;
				for _, q in ipairs(ring) do
					local t, f = q:GetTerrainType(), q:GetFeatureType();
					if not q:IsWater() and not q:IsMountain() and (t == TerrainTypes.TERRAIN_GRASS or t == TerrainTypes.TERRAIN_PLAINS)
						and (f == FeatureTypes.NO_FEATURE or f == FeatureTypes.FEATURE_FOREST) and q:GetResourceType(-1) == -1 then
						local n = 0;
						for _, j in ipairs(FairHexNeighbours(q:GetY() * Map.GetGridSize() + q:GetX(), Map.GetGridSize())) do
							if Map.GetPlotByIndex(j):GetFeatureType() == jungle then n = n + 1 end
						end
						local score = n * 100 + (f == FeatureTypes.FEATURE_FOREST and 50 or 0) + Map.Rand(40, "BitMoreFairPangea - jungle civ");
						if score > bestScore then best, bestScore = q, score end
					end
				end
				if best == nil then break end
				if best:GetTerrainType() == TerrainTypes.TERRAIN_GRASS then best:SetTerrainType(TerrainTypes.TERRAIN_PLAINS, false, true) end	-- 1.9.1 t19 (user): never grassland jungle
				best:SetFeatureType(jungle, -1);
				have = have + 1; grown = grown + 1;
			end
		end
	end
	fair_jungleGrown = grown;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: jungle grown at jungle civs' starts", grown);
end	-- 1.9.1 t14 (user: "increase map jungle if need be"): when a civ in the game wants jungle
function FairJungleCivs()
	-- how many civs in the game have a jungle start bias (region type 2)
	local n = 0;
	pcall(function()
		if Game.GetCustomOption("GAMEOPTION_DISABLE_START_BIAS") == 1 then return end
		for id = 0, GameDefines.MAX_MAJOR_CIVS - 1 do
			local pl = Players[id];
			if pl ~= nil and pl:IsEverAlive() then
				local civ = GameInfo.Civilizations[pl:GetCivilizationType()];
				if civ ~= nil then
					for _, k in ipairs(GetStartRegionPriorityListForCiv_GetIDs(civ.Type)) do if k == 2 then n = n + 1 end end
				end
			end
		end
	end);
	return n;
end
FAIR_JUNGLE_MAX = 0.065;	-- 1.9: jungle above this share of land is thinned the same way
function FairBalanceWoods()
	local W, H = Map.GetGridSize();
	local land = 0;
	for i = 0, W * H - 1 do
		local q = Map.GetPlotByIndex(i);
		if not q:IsWater() and not q:IsMountain() then land = land + 1 end
	end
	local done = {};
	for _, kind in ipairs({{FeatureTypes.FEATURE_FOREST, FAIR_FOREST_MAX}, {FeatureTypes.FEATURE_JUNGLE, FAIR_JUNGLE_MAX}}) do
		local feature, maxShare = kind[1], kind[2];
		local function Wood(q) return q:GetFeatureType() == feature end
		local list = {};
		for i = 0, W * H - 1 do
			local q = Map.GetPlotByIndex(i);
			if Wood(q) then
				local n = 0;
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do if Wood(Map.GetPlotByIndex(j)) then n = n + 1 end end
				list[#list + 1] = {i = i, n = n, r = Map.Rand(1000, "BitMoreFairPangea - balance woods")};
			end
		end
		local cut = #list - math.floor(maxShare * land);
		if cut > 0 then
			table.sort(list, function(a, b)
				if a.n ~= b.n then return a.n > b.n end
				if a.r ~= b.r then return a.r < b.r end
				return a.i < b.i;
			end);
			for k = 1, cut do Map.GetPlotByIndex(list[k].i):SetFeatureType(FeatureTypes.NO_FEATURE, -1) end
		end
		done[#done + 1] = math.max(0, cut);
	end
	print("BitMoreFairPangea: woods balanced, forest removed", done[1], "jungle removed", done[2]);
end
------------------------------------------------------------------------------
-- 1.8 t6 (user, rule of thumb): never forest or plains within 3 tiles of snow.
FAIR_SNOW_ZONE = 3;	-- no plains within 3 tiles of snow
FAIR_SNOW_FOREST_ZONE = 1;	-- 1.8 t7 (user): forest allowed from 2 tiles away; none right next to snow
function FairNearSnow(plot, range)
	-- true when a snow land tile (not a mountain) is within FAIR_SNOW_ZONE tiles
	if fair_snowNear == nil then
		local W, H = Map.GetGridSize();
		local dist, queue = {}, {};
		for i = 0, W * H - 1 do
			local q = Map.GetPlotByIndex(i);
			if not q:IsWater() and not q:IsMountain() and q:GetTerrainType() == TerrainTypes.TERRAIN_SNOW then
				dist[i] = 0; queue[#queue + 1] = i;
			end
		end
		local k = 1;
		while k <= #queue do
			local i = queue[k]; k = k + 1;
			if dist[i] < FAIR_SNOW_ZONE then
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do
					if dist[j] == nil then dist[j] = dist[i] + 1; queue[#queue + 1] = j end
				end
			end
		end
		fair_snowNear = dist;
	end
	local W = Map.GetGridSize();
	local d = fair_snowNear[plot:GetY() * W + plot:GetX()];
	return d ~= nil and d <= (range or FAIR_SNOW_ZONE);
end
function FairSnowZone()
	fair_snowNear = nil;	-- snow is final here
	local W, H = Map.GetGridSize();
	local forests, plains = 0, 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if not p:IsWater() and FairNearSnow(p) then
			if p:GetFeatureType() == FeatureTypes.FEATURE_FOREST and FairNearSnow(p, FAIR_SNOW_FOREST_ZONE) then
				p:SetFeatureType(FeatureTypes.NO_FEATURE, -1); forests = forests + 1;
			end
			if p:GetTerrainType() == TerrainTypes.TERRAIN_PLAINS then
				p:SetTerrainType(TerrainTypes.TERRAIN_TUNDRA, false, true); plains = plains + 1;
			end
		end
	end
	print("BitMoreFairPangea: near snow: forests removed", forests, "plains -> tundra", plains);
end
------------------------------------------------------------------------------
FAIR_FOREST_CUT_PERCENT = {0, 5, 10};	-- option "Forest and jungle"
FAIR_SPORADIC_JUNGLE = 18;	-- 1.9.1 t16: % of the jungle on grassland / plains removed, thickest first
FAIR_SPORADIC_FOREST = 5;	-- 1.9.1 t16: % of the forest on grassland / plains removed, thickest first
function FairSporadicWoods()
	-- 1.9.1 t16 (user: "reduce the jungle and forest a tiny bit on plains and grassland, the real
	-- Pangaea has a bit more sporadic jungle"): on grassland / plains a share of the jungle and the
	-- forest goes, the tiles with the most neighbours of the same kind first, so big blankets
	-- break into smaller patches and lone groves stay.
	local W, H = Map.GetGridSize();
	local done = {};
	for _, job in ipairs({{FeatureTypes.FEATURE_JUNGLE, FAIR_SPORADIC_JUNGLE}, {FeatureTypes.FEATURE_FOREST, FAIR_SPORADIC_FOREST}}) do
		local f, pct = job[1], job[2];
		local list = {};
		for i = 0, W * H - 1 do
			local p = Map.GetPlotByIndex(i);
			local t = p:GetTerrainType();
			if p:GetFeatureType() == f and (t == TerrainTypes.TERRAIN_GRASS or t == TerrainTypes.TERRAIN_PLAINS) then
				local n = 0;
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do if Map.GetPlotByIndex(j):GetFeatureType() == f then n = n + 1 end end
				list[#list + 1] = {i = i, n = n, r = Map.Rand(1000, "BitMoreFairPangea - sporadic woods")};
			end
		end
		table.sort(list, function(a, b)
			if a.n ~= b.n then return a.n > b.n end
			if a.r ~= b.r then return a.r < b.r end
			return a.i < b.i;
		end);
		local cut = math.floor(#list * pct / 100 + 0.5);
		for k = 1, cut do
			local p = Map.GetPlotByIndex(list[k].i);
			-- re-check: a neighbour cut just before may have thinned it already
			local n = 0;
			for _, j in ipairs(FairHexNeighbours(list[k].i, W, H)) do if Map.GetPlotByIndex(j):GetFeatureType() == f then n = n + 1 end end
			if n >= 2 then p:SetFeatureType(FeatureTypes.NO_FEATURE, -1) end
		end
		done[#done + 1] = cut;
	end
	print("BitMoreFairPangea: sporadic woods on grassland / plains: jungle removed", done[1], "forest removed", done[2]);
end
function FairThinForests()
	-- The thickest woods first (most wooded neighbours), so open spots appear
	-- inside big forest blankets and single forests stay.
	local pct = FAIR_FOREST_CUT_PERCENT[Map.GetCustomOption(9) or 1] or 0;
	fair_forestCut = 0;
	if pct == 0 then return end
	local W, H = Map.GetGridSize();
	local function Wood(p)
		local f = p:GetFeatureType();
		return f == FeatureTypes.FEATURE_FOREST or f == FeatureTypes.FEATURE_JUNGLE;
	end
	local list = {};
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if Wood(p) then
			local n = 0;
			for _, j in ipairs(FairHexNeighbours(i, W, H)) do if Wood(Map.GetPlotByIndex(j)) then n = n + 1 end end
			list[#list + 1] = {i = i, n = n, r = Map.Rand(1000, "BitMoreFairPangea - thin forests")};
		end
	end
	table.sort(list, function(a, b)
		if a.n ~= b.n then return a.n > b.n end
		if a.r ~= b.r then return a.r < b.r end
		return a.i < b.i;
	end);
	local cut = math.floor(#list * pct / 100 + 0.5);
	for k = 1, cut do
		Map.GetPlotByIndex(list[k].i):SetFeatureType(FeatureTypes.NO_FEATURE, -1);
	end
	fair_forestCut = cut;
	print("BitMoreFairPangea: forest/jungle removed", cut, "of", #list);
end
------------------------------------------------------------------------------
FAIR_DESERT_PERCENT = 27;	-- 1.9: was 24 (more floodplain room; the game 32)
--	-- 1.8 t5: the game's 32, about a quarter less desert
FAIR_TUNDRA_OUTER_LAT = 0.68;	-- 1.8 t5: tundra this far toward the pole is the "outer" tundra (hills, Sheep, Iron, few forests)
function FairTundraMult(plot, outer, inner)
	-- outer tundra (near the snow) and inner tundra (near the plains) get different amounts
	local W, H = Map.GetGridSize();
	local lat = math.abs(plot:GetY() - (H - 1) / 2) / ((H - 1) / 2);
	return (lat >= FAIR_TUNDRA_OUTER_LAT) and outer or inner;
end
FAIR_TUNDRA_LATITUDE = 0.6;	-- 1.9 t22 (user: "just improve the existing tundra"): the game's value (was 0.55)
FAIR_TUNDRA_LAKE_PERCENT = 8;	-- share of inland flat tundra (no water or river next to it, 2+ hills next to it) that becomes a 1-tile lake
FAIR_TUNDRA_RIVER_PERCENT = 20;	-- share of inland tundra plots far from water and rivers that start an extra river
------------------------------------------------------------------------------
-- Rivers: the game's own, then extra ones starting in the tundra (fresh water there).
local FairGameAddRivers = AddRivers;
FAIR_FILL_DRY = {range = 3, max = 12};	-- 1.9.1 t12: Rivers "Fill dry areas" (Normal: range 4, max 30)
function AddRivers()
	if Map.GetCustomOption(11) == 2 then FAIR_DRY_RANGE, FAIR_DRY_MAX = FAIR_FILL_DRY.range, FAIR_FILL_DRY.max end
	FairGameAddRivers();
	local iW, iH = Map.GetGridSize();
	local made = 0;
	for i = 0, iW * iH - 1 do
		local plot = Map.GetPlotByIndex(i);
		if plot:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA and not plot:IsWater() and not plot:IsCoastalLand()
			and not plot:IsRiver() and not Map.FindWater(plot, 2, true)
			and Map.Rand(100, "BitMoreFairPangea - tundra river") < FAIR_TUNDRA_RIVER_PERCENT * FairTundraMult(plot, 1.0, 1.5) then
			local corner = plot:GetInlandCorner();
			if corner then
				DoRiver(corner);
				made = made + 1;
			end
		end
	end
	FairWaterDryAreas();	-- 1.9 t25: rivers into big dry areas first; the trims below keep them
	FairReduceRivers(FAIR_RIVER_SHARE);	-- 1.8 t12: at most ~25 % of land on a river (the game ~20 %, 1.3 ~26 %)
	if FairRiverShare() > 0.24 then local f = FAIR_RIVER_CAP_FLOOR; FAIR_RIVER_CAP_FLOOR = 0.17; FairReduceRivers(FAIR_RIVER_SHARE); FAIR_RIVER_CAP_FLOOR = f end	-- 1.9: second pass for maps with only big river systems
	if FAIR_RIVERS_FIXED == 2 then FairReduceRivers() elseif FAIR_RIVERS_FIXED == 3 then FairReduceRivers(nil, 0.10) end	-- 1.9 t10: "10% fewer"	-- 1.9 t14: before the floor, so every map keeps at least 18 %
	FairRiverFloor();	-- 1.9: at least 18 %, and desert rivers for floodplains
	FairReduceRivers("crowd");	-- 1.9 t17 (user): rivers never cover a whole area
	FairWaterDryAreas();	-- 1.9 t25 (user): no big areas without a river
	fair_tundraRivers = made;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: extra tundra rivers", made);
end
function FairTundraLakes()
	-- Fresh water in the tundra: small lakes on inland flat tundra, never next
	-- to other water or a river, never on a start (none exist yet).
	local iW, iH = Map.GetGridSize();
	local made = 0;
	for i = 0, iW * iH - 1 do
		local plot = Map.GetPlotByIndex(i);
		if plot:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA and plot:GetPlotType() == PlotTypes.PLOT_LAND
			and plot:GetResourceType(-1) == -1 and not plot:IsRiver() then
			local dry, hills = true, 0;
			for loop, p in ipairs(FairPlotsInRings(plot:GetX(), plot:GetY(), 1, 1)) do
				if p:IsWater() or p:IsRiver() then dry = false; break end
				if p:IsHills() or p:IsMountain() then hills = hills + 1 end
			end
			dry = dry and hills >= 2;	-- lakes in hilly tundra only (user, 11-16); the flat tundra gets rivers
			if dry and Map.Rand(100, "BitMoreFairPangea - tundra lake") < FAIR_TUNDRA_LAKE_PERCENT then
				-- as the game's AddLakes does it (areas are recalculated after AddFeatures)
				plot:SetFeatureType(FeatureTypes.NO_FEATURE, -1);
				plot:SetArea(-1);
				plot:SetPlotType(PlotTypes.PLOT_OCEAN);
				plot:SetTerrainType(TerrainTypes.TERRAIN_COAST, false, false);
				made = made + 1;
			end
		end
	end
	fair_tundraLakes = made;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: tundra lakes", made);
end
------------------------------------------------------------------------------
-- Region IDs and terrain-count columns are the BNW starting-plot database's.
local FairBiasColumn = {14, 17, 16, 13, 5, 12, 11};
local function FairBiasTiles(x, y)
	local counts = {0, 0, 0, 0, 0, 0, 0};
	for _, p in ipairs(FairPlotsInRings(x, y, 1, 2)) do
		if not p:IsWater() and not p:IsMountain() then
			local terrain, feature = p:GetTerrainType(), p:GetFeatureType();
			if terrain == TerrainTypes.TERRAIN_TUNDRA then counts[1] = counts[1] + 1 end
			if feature == FeatureTypes.FEATURE_JUNGLE then counts[2] = counts[2] + 1 end
			if feature == FeatureTypes.FEATURE_FOREST then counts[3] = counts[3] + 1 end
			if terrain == TerrainTypes.TERRAIN_DESERT then counts[4] = counts[4] + 1 end
			if p:IsHills() then counts[5] = counts[5] + 1 end
			if terrain == TerrainTypes.TERRAIN_PLAINS then counts[6] = counts[6] + 1 end
			if terrain == TerrainTypes.TERRAIN_GRASS then counts[7] = counts[7] + 1 end
		end
	end
	return counts;
end

local function FairLobbyBiases(asp)
	if Game.GetCustomOption("GAMEOPTION_DISABLE_START_BIAS") == 1 then return {} end
	local biases = {};
	for _, id in ipairs(asp.player_ID_list) do
		local player = Players[id];
		local civ = GameInfo.Civilizations[player:GetCivilizationType()].Type;
		biases[#biases+1] = {id=id, team=player:GetTeam(), coast=CivNeedsCoastalStart(civ),
			river=CivNeedsRiverStart(civ), prefer=GetStartRegionPriorityListForCiv_GetIDs(civ),
			avoid=GetStartRegionAvoidListForCiv_GetIDs(civ)};
	end
	return biases;
end

-- Reserve coastal sites before the game starts placing its spacing and resource
-- buffers. Favor regions with plenty of shore and let inland civs retain scarce biomes.
-- 1.8 t3 (user): 6 regional luxuries per player on a small map (the game's table gives 4 in
-- the region + 1 at the capital = 5). Small maps get 1 more per region for every player count.
local FairGameRegionLuxTargets = AssignStartingPlots.GetRegionLuxuryTargetNumbers;
function AssignStartingPlots:GetRegionLuxuryTargetNumbers()
	local list = FairGameRegionLuxTargets(self);
	if Map.GetWorldSize() ~= GameInfo.Worlds.WORLDSIZE_SMALL.ID then return list end
	local out = {};
	for n, v in ipairs(list) do out[n] = (n >= 2) and v + 1 or v end
	return out;
end
FAIR_START_MIN_LAND = 20;	-- 1.9 t10: a start wants at least this many land tiles within 3 (of 36)
FAIR_START_MAX_DESERT = 6;	-- 1.9 t10: and fewer than this many bare flat desert tiles within 2
FAIR_START_ROOM = 85;	-- 1.9 t15: land a start can reach within 8 steps without passing within 4 tiles of another capital
function FairStartRoom(x, y, others)
	local W = Map.GetGridSize();
	local seen, q, k = {[y * W + x] = true}, {{x, y, 0}}, 1;
	while k <= #q do
		local cx, cy, dd = q[k][1], q[k][2], q[k][3]; k = k + 1;
		if dd < 8 then
			for d = 0, 5 do
				local p = Map.PlotDirection(cx, cy, d);
				if p ~= nil and not p:IsWater() and not p:IsMountain() then
					local i = p:GetY() * W + p:GetX();
					if not seen[i] then
						seen[i] = true;
						local blocked = false;
						for _, o in ipairs(others) do
							if Map.PlotDistance(p:GetX(), p:GetY(), o[1], o[2]) <= 4 then blocked = true; break end
						end
						if not blocked then q[#q + 1] = {p:GetX(), p:GetY(), dd + 1} end
					end
				end
			end
		end
	end
	return #q;
end
FAIR_MIN_COASTAL_DIST = 18;	-- 1.9 t13: coastal capitals at least this far from each other, when the region allows
FAIR_MIN_CAPITAL_DIST = 12;	-- 1.8 t3 (user): capitals at least this far apart, when the region allows it
local FairGameEvaluateCandidate = AssignStartingPlots.EvaluateCandidatePlot;
function AssignStartingPlots:EvaluateCandidatePlot(plotIndex, region_type)
	local score, ok = FairGameEvaluateCandidate(self, plotIndex, region_type);
	if ok and fair_spacing then
		local W = Map.GetGridSize();
		local x, y = (plotIndex - 1) % W, math.floor((plotIndex - 1) / W);
		local coastal = Map.GetPlot(x, y):IsCoastalLand();
		for _, sp in pairs(self.startingPlots) do
			local d = Map.PlotDistance(x, y, sp[1], sp[2]);
			if d < FAIR_MIN_CAPITAL_DIST then ok = false; break end
			-- 1.9 t13 (user): two coastal capitals not on the same arm of the continent
			if fair_coastalSpacing ~= false and coastal and d < FAIR_MIN_COASTAL_DIST and Map.GetPlot(sp[1], sp[2]):IsCoastalLand() then ok = false; break end
		end
		-- 1.9 t10 (user: "Songhai pretty screwed"): no capital on a cramped peninsula tip
		-- or in bare desert, when the region has anything better
		if ok then
			local land, desert = 0, 0;
			for _, q in ipairs(FairPlotsInRings(x, y, 1, 3)) do
				if not q:IsWater() then land = land + 1 end
				if Map.PlotDistance(x, y, q:GetX(), q:GetY()) <= 2 and q:GetPlotType() == PlotTypes.PLOT_LAND
					and q:GetTerrainType() == TerrainTypes.TERRAIN_DESERT and q:GetFeatureType() ~= FeatureTypes.FEATURE_FLOOD_PLAINS
					and q:GetFeatureType() ~= FeatureTypes.FEATURE_OASIS then desert = desert + 1 end
			end
			if land < FAIR_START_MIN_LAND or desert >= FAIR_START_MAX_DESERT then ok = false end
		end
		-- 1.9 t15 (user: "instantly irr start, blocked in by the player at the top"):
		-- room to grow, both for this spot and for the players already placed
		if ok then
			local caps = {};
			for _, sp in pairs(self.startingPlots) do caps[#caps + 1] = {sp[1], sp[2]} end
			if FairStartRoom(x, y, caps) < FAIR_START_ROOM then ok = false end
			if ok then
				for k, sp in ipairs(caps) do
					if Map.PlotDistance(x, y, sp[1], sp[2]) <= 16 then
						local others = {{x, y}};
						for k2, o in ipairs(caps) do if k2 ~= k then others[#others + 1] = o end end
						if FairStartRoom(sp[1], sp[2], others) < FAIR_START_ROOM then ok = false; break end
					end
				end
			end
		end
	end
	return score, ok;
end
FAIR_COASTAL_SPACING_MAX_CIVS = 2;	-- 1.9 t24 (user): the 18-tile coastal rule only with at most this many coastal capitals
FAIR_SPREAD_REACH = 4;
function FairCleanHillFeatures(asp)
	-- 1.9 t25 (user: "should never be marsh on hill or spawn tile"): our hill making
	-- (starts, coast, tundra, mountains turned to hills) kept flat-only features.
	local W, H = Map.GetGridSize();
	local F = FeatureTypes;
	local n = 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		local f = p:GetFeatureType();
		if p:IsHills() and (f == F.FEATURE_MARSH or f == F.FEATURE_FLOOD_PLAINS or f == F.FEATURE_OASIS) then
			p:SetFeatureType(F.NO_FEATURE, -1); n = n + 1;
		end
	end
	local function Clean(x, y)
		local p = Map.GetPlot(x, y);
		if p ~= nil and p:GetFeatureType() == F.FEATURE_MARSH then p:SetFeatureType(F.NO_FEATURE, -1); n = n + 1 end
	end
	for _, sp in pairs(asp.startingPlots or {}) do if sp[1] ~= nil then Clean(sp[1], sp[2]) end end
	for _, c in pairs(asp.cityStatePlots or {}) do if c[1] ~= nil then Clean(c[1], c[2]) end end
	print("BitMoreFairPangea: flat-only features removed from hills / starts", n);
end
function FairTileFood(p)
	-- the food a tile gives unimproved, from the game's tables: terrain (hills 0), the feature
	-- (forest replaces, others add), the resource; a lake 2
	if fair_foodT == nil then
		-- KEK 2.8's food values (Terrain_Yields, Feature_YieldChanges, Resource_YieldChanges)
		fair_foodT = {TERRAIN_GRASS = 2, TERRAIN_PLAINS = 1, TERRAIN_TUNDRA = 1, TERRAIN_COAST = 1, TERRAIN_OCEAN = 1};
		fair_foodF = {FEATURE_JUNGLE = 1, FEATURE_MARSH = -1, FEATURE_OASIS = 3, FEATURE_FLOOD_PLAINS = 2, FEATURE_FOREST = 1, FEATURE_ATOLL = 1, FEATURE_REEF = 2};
		fair_foodNA = {FEATURE_FOREST = true};	-- the forest replaces the terrain's yield
		fair_foodR = {RESOURCE_WHEAT = 1, RESOURCE_COW = 1, RESOURCE_SHEEP = 1, RESOURCE_DEER = 1, RESOURCE_BANANA = 1, RESOURCE_FISH = 1,
			RESOURCE_WHALE = 1, RESOURCE_SALT = 1, RESOURCE_CRAB = 1, RESOURCE_CITRUS = 1, RESOURCE_BISON = 1, RESOURCE_COCOA = 1};
	end
	if p:IsWater() then
		if p:IsLake() then return 2 end
		local t = GameInfo.Terrains[p:GetTerrainType()];
		return t and (fair_foodT[t.Type] or 0) or 0;
	end
	if p:IsMountain() then return 0 end
	local food = 0;
	if not p:IsHills() then local t = GameInfo.Terrains[p:GetTerrainType()]; food = t and (fair_foodT[t.Type] or 0) or 0 end
	local f = p:GetFeatureType();
	if f ~= -1 and GameInfo.Features[f] ~= nil then
		local ft = GameInfo.Features[f].Type;
		if fair_foodNA[ft] then food = fair_foodF[ft] or 0 else food = food + (fair_foodF[ft] or 0) end
	end
	local r = p:GetResourceType(-1);
	if r ~= -1 and GameInfo.Resources[r] ~= nil then food = food + (fair_foodR[GameInfo.Resources[r].Type] or 0) end
	return math.max(0, food);
end
function FairCapitalGrowTile(asp)
	-- 1.9.1 t17 (user: "make sure there is a 2 food tile in first ring of player spawn ... every
	-- capital can at least grow once"): a capital with no tile of 2+ food (unimproved) next to it
	-- gets one: a flat plains / tundra tile there without a resource becomes grassland (bare
	-- first, then forest / jungle cleared); none: a bonus resource that suits a tile there
	-- (Wheat, Deer, Bison, Sheep, Cow). Not on the start tile itself.
	local F = FeatureTypes;
	local fixed, added, stuck = 0, 0, 0;
	local bonus = {};
	for _, name in ipairs({"RESOURCE_WHEAT", "RESOURCE_DEER", "RESOURCE_BISON", "RESOURCE_SHEEP", "RESOURCE_COW"}) do
		if GameInfo.Resources[name] then bonus[#bonus + 1] = GameInfo.Resources[name].ID end
	end
	for _, sp in pairs(asp.startingPlots or {}) do
		if sp[1] ~= nil then
			local ring = FairPlotsInRings(sp[1], sp[2], 1, 1);
			local ok = false;
			for _, q in ipairs(ring) do if FairTileFood(q) >= 2 then ok = true; break end end
			if not ok then
				local best, bestRank = nil, 99;
				for _, q in ipairs(ring) do
					local t, f = q:GetTerrainType(), q:GetFeatureType();
					local nw = f ~= -1 and GameInfo.Features[f] ~= nil and GameInfo.Features[f].NaturalWonder;
					if not q:IsWater() and not q:IsMountain() and not q:IsHills() and q:GetResourceType(-1) == -1 and not nw
						and (t == TerrainTypes.TERRAIN_PLAINS or t == TerrainTypes.TERRAIN_TUNDRA) then
						local rank = (f == F.NO_FEATURE) and 1 or (f == F.FEATURE_FOREST) and 2 or (f == F.FEATURE_JUNGLE) and 3 or 99;
						if rank < bestRank then best, bestRank = q, rank end
					end
				end
				if best ~= nil then
					best:SetFeatureType(F.NO_FEATURE, -1);
					best:SetTerrainType(TerrainTypes.TERRAIN_GRASS, false, true);
					fixed = fixed + 1;
				else
					local done = false;
					for _, q in ipairs(FairShuffled(ring)) do
						if not done and FairFreeTile(q) then
							for _, r in ipairs(bonus) do
								if FairResourceFits(q, r, true) then
									q:SetResourceType(r, 1);
									if FairTileFood(q) >= 2 then added = added + 1; done = true; break end
									q:SetResourceType(-1);	-- e.g. Sheep on a hill gives only 1
								end
							end
						end
					end
					if not done then
						-- last: a hill without a resource there becomes flat grassland
						for _, q in ipairs(ring) do
							local f = q:GetFeatureType();
							local nw = f ~= -1 and GameInfo.Features[f] ~= nil and GameInfo.Features[f].NaturalWonder;
							if not done and q:IsHills() and q:GetResourceType(-1) == -1 and not nw and q:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW then
								q:SetPlotType(PlotTypes.PLOT_LAND, false, true);
								q:SetFeatureType(F.NO_FEATURE, -1);
								q:SetTerrainType(TerrainTypes.TERRAIN_GRASS, false, true);
								done = true; fixed = fixed + 1;
							end
						end
					end
					if not done then stuck = stuck + 1 end
				end
			end
		end
	end
	fair_growTile = {grass = fixed, bonus = added, stuck = stuck};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: capitals given a 2-food tile next to them: grassland", fixed, "bonus resource", added, "none possible", stuck);
end
function FairJungleOnPlains()
	-- 1.9.1 t19 (user: "never grassland jungle"): jungle stands on plains, as the game's own
	-- feature generator makes it; any jungle left on grassland by a later terrain change gets plains.
	local W, H = Map.GetGridSize();
	local n = 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if p:GetFeatureType() == FeatureTypes.FEATURE_JUNGLE and p:GetTerrainType() == TerrainTypes.TERRAIN_GRASS then
			p:SetTerrainType(TerrainTypes.TERRAIN_PLAINS, false, true); n = n + 1;
		end
	end
	fair_jungleGrass = n;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: jungle on grassland set to plains", n);
end
function FairCleanStartTiles(asp)
	-- 1.9.1 t13 (user: "never have oasis on settler tile"): the very last step: no oasis or
	-- marsh on any capital's or city state's own tile (the game's and every player's start).
	local F = FeatureTypes;
	local n = 0;
	local function Clean(p)
		if p ~= nil then
			local f = p:GetFeatureType();
			if f == F.FEATURE_OASIS or f == F.FEATURE_MARSH then p:SetFeatureType(F.NO_FEATURE, -1); n = n + 1 end
		end
	end
	for _, sp in pairs(asp.startingPlots or {}) do if sp[1] ~= nil then Clean(Map.GetPlot(sp[1], sp[2])) end end
	for _, c in pairs(asp.cityStatePlots or {}) do if c[1] ~= nil then Clean(Map.GetPlot(c[1], c[2])) end end
	for id = 0, GameDefines.MAX_CIV_PLAYERS - 1 do
		local pl = Players[id];
		local ok, sp = pcall(function() return pl ~= nil and pl:IsEverAlive() and pl:GetStartingPlot() end);
		if ok and sp then Clean(sp) end
	end
	print("BitMoreFairPangea: oasis / marsh removed from start tiles", n);
end
FAIR_NECK_PART = 8;	-- a part of the continent this big (in "inner" tiles) counts; smaller spits are left alone
FAIR_NECK_MAX_LEN = 20;	-- 1.9 t28 (user: a long 1-2 tile land bridge): was 7	-- only passages up to this long are widened (a long thin arm is a different thing)
function FairWidenNecks()
	-- 1.9 t25 (user: a natural wonder on a 1-tile land bridge; "no 1-tile passages to
	-- peninsulas, 3 tiles minimum"). Walkable land = land that is not a mountain or a natural
	-- wonder. An "inner" tile has walkable land all around it: land 3+ tiles wide keeps a line
	-- of inner tiles, a 1-2 tile passage has none. Two big groups of inner tiles joined only by
	-- such a passage get it widened: mountains beside it become hills, water beside it becomes
	-- land, until the inner tiles join up.
	local W, H = Map.GetGridSize();
	local function Wonder(p)
		local f = p:GetFeatureType();
		return f ~= -1 and GameInfo.Features[f] ~= nil and GameInfo.Features[f].NaturalWonder;
	end
	local function Walk(i)
		local p = Map.GetPlotByIndex(i);
		return not p:IsWater() and not p:IsMountain() and not Wonder(p);
	end
	local function Inner(i)
		if not Walk(i) then return false end
		local nb = FairHexNeighbours(i, W, H);
		if #nb < 6 then return false end
		for _, j in ipairs(nb) do if not Walk(j) then return false end end
		return true;
	end
	local changed, necks = 0, 0;
	for round = 1, 40 do
		-- groups of inner tiles
		local group, size, id = {}, {}, 0;
		for i0 = 0, W * H - 1 do
			if group[i0] == nil and Inner(i0) then
				id = id + 1;
				local q, k = {i0}, 1;
				group[i0] = id;
				while k <= #q do
					for _, j in ipairs(FairHexNeighbours(q[k], W, H)) do
						if group[j] == nil and Inner(j) then group[j] = id; q[#q + 1] = j end
					end
					k = k + 1;
				end
				size[id] = #q;
			end
		end
		-- from each big group, the shortest walk over plain land to another big group
		local fixed = false;
		for g = 1, id do
			if size[g] >= FAIR_NECK_PART then
				local prev, dist, queue, k, found = {}, {}, {}, 1, nil;
				for i = 0, W * H - 1 do if group[i] == g then dist[i] = 0; queue[#queue + 1] = i end end
				while k <= #queue and found == nil do
					local i = queue[k]; k = k + 1;
					if dist[i] <= FAIR_NECK_MAX_LEN then
						for _, j in ipairs(FairHexNeighbours(i, W, H)) do
							if dist[j] == nil and Walk(j) then
								dist[j] = dist[i] + 1; prev[j] = i;
								local o = group[j];
								if o ~= nil and o ~= g and size[o] >= FAIR_NECK_PART then found = j; break end
								if o == nil then queue[#queue + 1] = j end
							end
						end
					end
				end
				if found ~= nil and dist[found] >= 2 then
					-- the passage: the non-inner tiles of that walk
					local path, j = {}, prev[found];
					while j ~= nil and dist[j] > 0 do path[#path + 1] = j; j = prev[j] end
					-- is there another, wide way round? (inner tiles of g and o are not joined, so no)
					necks = necks + 1;
					for _, t in ipairs(path) do
						local tp = Map.GetPlotByIndex(t);
						for _, n in ipairs(FairHexNeighbours(t, W, H)) do
							local np = Map.GetPlotByIndex(n);
							if not Walk(n) and not Wonder(np) then
								if np:IsMountain() then
									np:SetPlotType(PlotTypes.PLOT_HILLS, false, true);
								else
									np:SetResourceType(-1);
									np:SetFeatureType(FeatureTypes.NO_FEATURE, -1);
									np:SetPlotType(PlotTypes.PLOT_LAND, false, true);
									local t0 = tp:GetTerrainType();
									if t0 == TerrainTypes.TERRAIN_SNOW then t0 = TerrainTypes.TERRAIN_TUNDRA end
									np:SetTerrainType(t0, false, true);
								end
								changed = changed + 1;
							end
						end
					end
					fixed = true;
					break;
				end
			end
		end
		if not fixed then break end
	end
	-- deep ocean next to new land becomes coast
	for i = 0, W * H - 1 do
		local q = Map.GetPlotByIndex(i);
		if q:IsWater() and q:GetTerrainType() == TerrainTypes.TERRAIN_OCEAN and q:IsAdjacentToLand() then
			q:SetTerrainType(TerrainTypes.TERRAIN_COAST, false, false);
		end
	end
	fair_necks = necks;
	print("BitMoreFairPangea: narrow passages widened", necks, "tiles changed", changed);
end
function FairKeepsBias(asp, region, oldTiles, q)
	-- 1.9.1 t14 (user: "jungle spawn bias doesn't seem strong enough"): later start moves keep
	-- both the region's terrain and the terrain the start was chosen / pulled for (jungle...).
	local tiles = FairBiasTiles(q:GetX(), q:GetY());
	for _, kind in ipairs({asp.regionTypes[region], (fair_regionBiasKind or {})[region]}) do
		if kind ~= nil and kind >= 1 and kind <= 7 and tiles[kind] < math.min(3, oldTiles[kind]) then return false end
	end
	return true;
end
FAIR_BALANCE_RANGE = 4;	-- 1.9.1 t12: a capital may shift this far to even out the land nearest each capital
FAIR_BALANCE_ROUNDS = 4;
function FairBalanceStarts(asp)
	-- Land (no mountains, snow or ice) is shared out to its nearest capital. A capital moves
	-- up to FAIR_BALANCE_RANGE tiles when that makes the shares more even (smaller spread),
	-- to a site about as good (FAIR_PULL_KEEP of the game's score), with the same coast status,
	-- fresh water if it had it, its region's terrain (bias), 12+ tiles from other capitals.
	local W, H = Map.GetGridSize();
	local land = {};
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if not p:IsWater() and not p:IsMountain() and p:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW
			and p:GetFeatureType() ~= FeatureTypes.FEATURE_ICE then land[#land + 1] = {p:GetX(), p:GetY()} end
	end
	local regions = {};
	for region, sp in pairs(asp.startingPlots) do if sp[1] ~= nil then regions[#regions + 1] = region end end
	table.sort(regions);
	local function Spread(pos)
		-- sum of squared differences from the mean share (ties split)
		local share = {};
		for k = 1, #regions do share[k] = 0 end
		for _, t in ipairs(land) do
			local best, who, n = 999, 0, 0;
			for k = 1, #regions do
				local d = Map.PlotDistance(t[1], t[2], pos[k][1], pos[k][2]);
				if d < best then best, who, n = d, k, 1 elseif d == best then n = n + 1 end
			end
			if n == 1 then share[who] = share[who] + 1 else
				for k = 1, #regions do if Map.PlotDistance(t[1], t[2], pos[k][1], pos[k][2]) == best then share[k] = share[k] + 1 / n end end
			end
		end
		local mean = #land / #regions;
		local v = 0;
		for k = 1, #regions do v = v + (share[k] - mean) ^ 2 end
		return v;
	end
	local pos, orig = {}, {};
	for k, region in ipairs(regions) do
		local sp = asp.startingPlots[region];
		pos[k] = {sp[1], sp[2]};
		local p = Map.GetPlot(sp[1], sp[2]);
		orig[k] = {score = FairGameEvaluateCandidate(asp, sp[2] * W + sp[1] + 1, asp.regionTypes[region]), coast = p:IsCoastalLand(),
			fresh = p:IsFreshWater(), tiles = FairBiasTiles(sp[1], sp[2])};
	end
	local current = Spread(pos);
	local start = current;
	local moved = 0;
	for round = 1, FAIR_BALANCE_ROUNDS do
		local improved = false;
		for k, region in ipairs(regions) do
			local kind = asp.regionTypes[region];
			local best, bestV = nil, current * 0.98;	-- a move must help at least 2 %
			for _, q in ipairs(FairPlotsInRings(pos[k][1], pos[k][2], 1, FAIR_BALANCE_RANGE)) do
				if not q:IsWater() and not q:IsMountain() and q:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW
					and q:GetFeatureType() ~= FeatureTypes.FEATURE_ICE and q:IsCoastalLand() == orig[k].coast
					and (q:IsFreshWater() or not orig[k].fresh) then
					local ok = FairKeepsBias(asp, region, orig[k].tiles, q);
					if ok then
						for j = 1, #regions do
							if j ~= k and Map.PlotDistance(q:GetX(), q:GetY(), pos[j][1], pos[j][2]) < FAIR_MIN_CAPITAL_DIST then ok = false; break end
						end
					end
					if ok then
						local n = 0;
						for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, 3)) do if not o:IsWater() then n = n + 1 end end
						ok = n >= FAIR_START_MIN_LAND;
					end
					if ok then
						local old = pos[k];
						pos[k] = {q:GetX(), q:GetY()};
						local v = Spread(pos);
						pos[k] = old;
						if v < bestV and FairGameEvaluateCandidate(asp, q:GetY() * W + q:GetX() + 1, kind) >= orig[k].score * FAIR_PULL_KEEP then
							best, bestV = q, v;
						end
					end
				end
			end
			if best ~= nil then
				pos[k] = {best:GetX(), best:GetY()};
				current = bestV; improved = true;
			end
		end
		if not improved then break end
	end
	for k, region in ipairs(regions) do
		local sp = asp.startingPlots[region];
		if sp[1] ~= pos[k][1] or sp[2] ~= pos[k][2] then
			asp.startingPlots[region] = {pos[k][1], pos[k][2], FairGameEvaluateCandidate(asp, pos[k][2] * W + pos[k][1] + 1, asp.regionTypes[region])};
			asp:PlaceImpactAndRipples(pos[k][1], pos[k][2]);
			moved = moved + 1;
		end
	end
	fair_balanceMoved = moved;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: starts shifted to even out the land", moved, "spread", math.floor(math.sqrt(start / #regions)), "->", math.floor(math.sqrt(current / #regions)));
end
FAIR_DRY_MOVE_RANGE = 3;	-- 1.9.1 t8: a dry inland start looks this far for fresh water or the coast
function FairDryStartsToWater(asp)
	-- 1.9.1 t8 (user: "reduce the odds of inland starts with no fresh water near by"): a start
	-- that is neither on fresh water nor on the coast moves up to FAIR_DRY_MOVE_RANGE tiles to
	-- a site that is (fresh water first, then coast), when that site is about as good
	-- (FAIR_PULL_KEEP of the game's score), keeps its region's terrain (bias) and every
	-- spacing rule. Not a guarantee: no such site, the start stays.
	local W = Map.GetGridSize();
	local moved = 0;
	for region, old in pairs(asp.startingPlots) do
		local p = old[1] ~= nil and Map.GetPlot(old[1], old[2]) or nil;
		if p ~= nil and not p:IsFreshWater() and not p:IsCoastalLand() then
			local kind = asp.regionTypes[region];
			local oldTiles = FairBiasTiles(old[1], old[2]);
			local oldScore = FairGameEvaluateCandidate(asp, old[2] * W + old[1] + 1, kind);
			local best, bestValue, bestScore = nil, -1e9, 0;
			for _, q in ipairs(FairPlotsInRings(old[1], old[2], 1, FAIR_DRY_MOVE_RANGE)) do
				local fresh, coast = q:IsFreshWater(), q:IsCoastalLand();
				if (fresh or coast) and not q:IsWater() and not q:IsMountain() and q:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW
					and q:GetFeatureType() ~= FeatureTypes.FEATURE_ICE and not q:IsStartingPlot() then
					local ok = FairKeepsBias(asp, region, oldTiles, q);
					if ok then
						for r2, o in pairs(asp.startingPlots) do
							if r2 ~= region and o[1] ~= nil then
								local dn, dold = Map.PlotDistance(q:GetX(), q:GetY(), o[1], o[2]), Map.PlotDistance(old[1], old[2], o[1], o[2]);
								if dn < FAIR_MIN_CAPITAL_DIST and dn < dold then ok = false; break end
								if coast and fair_coastalSpacing ~= false and dn < FAIR_MIN_COASTAL_DIST and dn < dold and Map.GetPlot(o[1], o[2]):IsCoastalLand() then ok = false; break end
							end
						end
					end
					if ok then
						local land = 0;
						for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, 3)) do if not o:IsWater() then land = land + 1 end end
						ok = land >= FAIR_START_MIN_LAND;
					end
					if ok then
						local score = FairGameEvaluateCandidate(asp, q:GetY() * W + q:GetX() + 1, kind);
						if score >= oldScore * FAIR_PULL_KEEP then
							local value = score + (fresh and 40 or 0) - 8 * Map.PlotDistance(old[1], old[2], q:GetX(), q:GetY());
							if value > bestValue then best, bestValue, bestScore = q, value, score end
						end
					end
				end
			end
			if best ~= nil then
				asp.startingPlots[region] = {best:GetX(), best:GetY(), bestScore};
				asp:PlaceImpactAndRipples(best:GetX(), best:GetY());
				moved = moved + 1;
			end
		end
	end
	fair_dryMoved = moved;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: dry inland starts moved to fresh water / coast", moved);
end
function FairStartsOnFreshWater(asp)
	-- 1.9 t24 (user: "very often a civ spawns 1 tile from fresh water, might as well spawn
	-- on the river"): a start without fresh water moves to a neighbouring tile that has it,
	-- if that tile passes every start check (spacing, land, room). A coastal start stays
	-- coastal when it can; the game's score picks among the tiles.
	local W = Map.GetGridSize();
	local moved = 0;
	for region, old in pairs(asp.startingPlots) do
		local p = Map.GetPlot(old[1], old[2]);
		if p ~= nil and not p:IsFreshWater() then
			local coastal = p:IsCoastalLand();
			asp.startingPlots[region] = nil;
			local best, bestScore = nil, -1;
			for _, sameCoast in ipairs({true, false}) do
				for d = 0, 5 do
					local q = Map.PlotDirection(old[1], old[2], d);
					if q ~= nil and not q:IsWater() and not q:IsMountain() and q:IsFreshWater()
						and (not sameCoast or q:IsCoastalLand() == coastal)
						and FairKeepsBias(asp, region, FairBiasTiles(old[1], old[2]), q) then	-- 1.9.1 t14
						local score = asp:EvaluateCandidatePlot(q:GetY() * W + q:GetX() + 1, asp.regionTypes[region]);
						-- one step: only the spacing has to hold (12+ tiles, or no closer than before)
						local ok = true;
						for _, o in pairs(asp.startingPlots) do
							local dn, dold = Map.PlotDistance(q:GetX(), q:GetY(), o[1], o[2]), Map.PlotDistance(old[1], old[2], o[1], o[2]);
							if dn < FAIR_MIN_CAPITAL_DIST and dn < dold then ok = false; break end
						end
						if ok and score > bestScore then best, bestScore = q, score end
					end
				end
				if best ~= nil then break end
			end
			if best ~= nil then
				asp.startingPlots[region] = {best:GetX(), best:GetY(), bestScore};
				asp:PlaceImpactAndRipples(best:GetX(), best:GetY());
				moved = moved + 1;
			else
				asp.startingPlots[region] = old;
			end
		end
	end
	print("BitMoreFairPangea: starts moved onto fresh water", moved);
end
FAIR_CS_CAPITAL_MIN = 9;	-- 1.9.1 t12 (user: "increase the min distance on cs next to capital by 2"): was 7	-- 1.9.1 t2 (user: "felt super cramped"): a moved city state stays this far from capitals (the game never places one closer; was 5)
FAIR_CS_MOVE_RANGE = 8;	-- 1.9.1 t13: how far a city state may move to get away from a capital
function FairCityStatesAwayFromCapitals(asp)
	-- 1.9.1 t13 (user: "increase the min distance on cs next to capital by 2" / "is it by
	-- design that cs gets thrown into ocean"): a city state closer than FAIR_CS_CAPITAL_MIN to
	-- a capital moves up to FAIR_CS_MOVE_RANGE tiles, on its own landmass, to a free land tile
	-- that far from every capital and 5+ from other city states, with room around it (10+ land
	-- tiles within 2). Fresh water and the coast are kept when it had them. No such tile: it stays.
	local moved, stuck = 0, 0;
	for cs, data in pairs(asp.cityStatePlots or {}) do
		if (asp.city_state_validity_table == nil or asp.city_state_validity_table[cs]) and data[1] ~= nil then
			local x, y = data[1], data[2];
			local p = Map.GetPlot(x, y);
			local near = 999;
			for _, sp in pairs(asp.startingPlots) do near = math.min(near, Map.PlotDistance(x, y, sp[1], sp[2])) end
			local tiny = p:Area() ~= nil and p:Area():GetNumTiles() < 10;	-- a 1-9 tile island: to the main continent
			if near < FAIR_CS_CAPITAL_MIN or tiny then
				local fresh, coast, area = p:IsFreshWater(), p:IsCoastalLand(), p:GetArea();
				local candidates = FairPlotsInRings(x, y, 1, FAIR_CS_MOVE_RANGE);
				if tiny then
					local big = Map.FindBiggestArea(false);
					area, fresh, coast = big and big:GetID() or -1, false, false;
					local W, H = Map.GetGridSize();
					candidates = {};
					for i = 0, W * H - 1 do local q = Map.GetPlotByIndex(i); if q:GetArea() == area then candidates[#candidates + 1] = q end end
				end
				local best, bestScore = nil, -1e9;
				for _, q in ipairs(candidates) do
					if not q:IsWater() and not q:IsMountain() and q:GetArea() == area and q:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW
						and q:GetFeatureType() ~= FeatureTypes.FEATURE_ICE and q:GetResourceType(-1) == -1 and not q:IsStartingPlot()
						and (q:GetFeatureType() == -1 or GameInfo.Features[q:GetFeatureType()] == nil or not GameInfo.Features[q:GetFeatureType()].NaturalWonder) then
						local ok = true;
						for _, sp in pairs(asp.startingPlots) do if Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]) < FAIR_CS_CAPITAL_MIN then ok = false; break end end
						if ok then
							for c2, o in pairs(asp.cityStatePlots) do
								if c2 ~= cs and o[1] ~= nil and Map.PlotDistance(q:GetX(), q:GetY(), o[1], o[2]) < 5 then ok = false; break end
							end
						end
						local land = 0;
						if ok then
							for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, 2)) do if not o:IsWater() and not o:IsMountain() then land = land + 1 end end
							ok = land >= 10;
						end
						if ok then
							local score = land - (tiny and 0 or 3) * Map.PlotDistance(x, y, q:GetX(), q:GetY()) + Map.Rand(3, "BitMoreFairPangea - city state away");
							if q:IsFreshWater() then score = score + 15 elseif fresh then score = score - 40 end
							if q:IsCoastalLand() then score = score + 8 elseif coast then score = score - 40 end
							if score > bestScore then best, bestScore = q, score end
						end
					end
				end
				if best ~= nil then
					local nx, ny = best:GetX(), best:GetY();
					asp.cityStatePlots[cs] = {nx, ny, data[3]};
					Players[cs + GameDefines.MAX_MAJOR_CIVS - 1]:SetStartingPlot(best);
					asp:GenerateLuxuryPlotListsAtCitySite(nx, ny, 1, true);
					asp:PlaceResourceImpact(nx, ny, 5, 4);
					asp:PlaceResourceImpact(nx, ny, 2, 3);
					moved = moved + 1;
				else
					stuck = stuck + 1;
				end
			end
		end
	end
	fair_csAway = {moved = moved, stuck = stuck};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: city states moved away from capitals", moved, "no room", stuck);
end
FAIR_CS_CROWD_NEAR = 10;	-- 1.9.1 t15 (user: "players completely isolated by a ring of cs"): a city state this close to a capital counts fully against it
FAIR_CS_CROWD_FAR = 12;	-- 1.9.1 t15: up to this far it counts half
FAIR_CS_SPREAD_GAP = 6;	-- 1.9.1 t15: a spread city state keeps this far from other city states
function FairSpreadCityStates(asp)
	-- 1.9.1 t15 (user: "avoid this where players are completely isolated by a ring of cs,
	-- spread city states out more"): each capital's crowd = city states within
	-- FAIR_CS_CROWD_NEAR (1) or FAIR_CS_CROWD_FAR (1/2). A city state moves, anywhere on its own
	-- landmass, when that lowers the sum of the squared crowds (so city states are shared out
	-- evenly between players and none gets ringed in). The new tile keeps every rule of
	-- FairCityStatesAwayFromCapitals: FAIR_CS_CAPITAL_MIN+ from capitals, FAIR_CS_SPREAD_GAP+
	-- from other city states, 10+ land within 2, no resource / wonder / snow.
	local caps = {};
	for _, sp in pairs(asp.startingPlots) do caps[#caps + 1] = sp end
	if #caps < 2 then return end
	local function W(d) if d <= FAIR_CS_CROWD_NEAR then return 2 elseif d <= FAIR_CS_CROWD_FAR then return 1 end return 0 end
	-- 1.9.1 t16 (user: "isolated in the corners: a mountain + some city states"): a city state on the
	-- way from a capital to one of its 2 nearest capitals (within FAIR_CS_CROWD_FAR of the capital,
	-- at most 3 tiles off the straight way) counts 2 more against that capital
	local nearest = {};
	for i, sp in ipairs(caps) do
		local t = {};
		for j, o in ipairs(caps) do if j ~= i then t[#t + 1] = {o = o, d = Map.PlotDistance(sp[1], sp[2], o[1], o[2])} end end
		table.sort(t, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.o[1] * 1000 + a.o[2] < b.o[1] * 1000 + b.o[2] end);
		nearest[i] = {t[1], t[2]};
	end
	local function CW(i, x, y)
		local sp = caps[i];
		local d = Map.PlotDistance(x, y, sp[1], sp[2]);
		local w = W(d);
		if w > 0 then
			for _, o in ipairs(nearest[i]) do
				if d + Map.PlotDistance(x, y, o.o[1], o.o[2]) <= o.d + 3 then return w + 2 end
			end
		end
		return w;
	end
	local list = {};
	for cs, data in pairs(asp.cityStatePlots or {}) do
		if (asp.city_state_validity_table == nil or asp.city_state_validity_table[cs]) and data[1] ~= nil then list[#list + 1] = cs end
	end
	table.sort(list);
	local function Crowds()
		local c = {};
		for i, sp in ipairs(caps) do
			c[i] = 0;
			for _, cs in ipairs(list) do local o = asp.cityStatePlots[cs]; c[i] = c[i] + CW(i, o[1], o[2]) end
		end
		return c;
	end
	local room = {};
	local function Room(q)
		local i = q:GetPlotIndex();
		if room[i] == nil then
			local land = 0;
			for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, 2)) do if not o:IsWater() and not o:IsMountain() then land = land + 1 end end
			room[i] = land;
		end
		return room[i];
	end
	local areaPlots = {};
	local function AreaPlots(a)
		if areaPlots[a] == nil then
			local Wd, H = Map.GetGridSize();
			local t = {};
			for i = 0, Wd * H - 1 do
				local q = Map.GetPlotByIndex(i);
				if q:GetArea() == a and not q:IsMountain() and q:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW
					and q:GetFeatureType() ~= FeatureTypes.FEATURE_ICE and q:GetResourceType(-1) == -1 and not q:IsStartingPlot()
					and (q:GetFeatureType() == -1 or GameInfo.Features[q:GetFeatureType()] == nil or not GameInfo.Features[q:GetFeatureType()].NaturalWonder) then
					local ok = true;
					for _, sp in ipairs(caps) do if Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]) < FAIR_CS_CAPITAL_MIN then ok = false; break end end
					if ok and Room(q) >= 10 then t[#t + 1] = q end
				end
			end
			areaPlots[a] = t;
		end
		return areaPlots[a];
	end
	local moved = 0;
	for round = 1, 3 * #list do
		local crowd = Crowds();
		local bestCs, bestQ, bestGain = nil, nil, 0;
		for _, cs in ipairs(list) do
			local o = asp.cityStatePlots[cs];
			local p = Map.GetPlot(o[1], o[2]);
			local mine, csum = {}, 0;
			for i, sp in ipairs(caps) do mine[i] = CW(i, o[1], o[2]); csum = csum + mine[i] end
			if csum > 0 then
				local fresh, coast = p:IsFreshWater(), p:IsCoastalLand();
				for _, q in ipairs(AreaPlots(p:GetArea())) do
					local qx, qy = q:GetX(), q:GetY();
					local ok = true;
					for _, c2 in ipairs(list) do
						if c2 ~= cs then
							local o2 = asp.cityStatePlots[c2];
							if Map.PlotDistance(qx, qy, o2[1], o2[2]) < FAIR_CS_SPREAD_GAP then ok = false; break end
						end
					end
					if ok then
						-- change of the sum of squared crowds when this city state moves to q
						local delta = 0;
						for i, sp in ipairs(caps) do
							local n = crowd[i] - mine[i] + CW(i, qx, qy);
							delta = delta + n * n - crowd[i] * crowd[i];
						end
						if delta < 0 then
							local gain = -delta * 10 + Room(q) - Map.PlotDistance(o[1], o[2], qx, qy) * 0.5 + Map.Rand(5, "BitMoreFairPangea - city state spread");
							if fresh and not q:IsFreshWater() then gain = gain - 8 elseif q:IsFreshWater() then gain = gain + 4 end
							if coast and not q:IsCoastalLand() then gain = gain - 6 elseif q:IsCoastalLand() then gain = gain + 2 end
							if q:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA and p:GetTerrainType() ~= TerrainTypes.TERRAIN_TUNDRA then gain = gain - FAIR_CS_TUNDRA_PENALTY end	-- 1.9.1 t19 (user: "too much in tundra")
							if gain > bestGain then bestCs, bestQ, bestGain = cs, q, gain end
						end
					end
				end
			end
		end
		if bestCs == nil then break end
		local data = asp.cityStatePlots[bestCs];
		local nx, ny = bestQ:GetX(), bestQ:GetY();
		asp.cityStatePlots[bestCs] = {nx, ny, data[3]};
		Players[bestCs + GameDefines.MAX_MAJOR_CIVS - 1]:SetStartingPlot(bestQ);
		asp:GenerateLuxuryPlotListsAtCitySite(nx, ny, 1, true);
		asp:PlaceResourceImpact(nx, ny, 5, 4);
		asp:PlaceResourceImpact(nx, ny, 2, 3);
		moved = moved + 1;
	end
	fair_csSpread = moved;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: city states spread between players", moved);
end
FAIR_CS_TUNDRA_PENALTY = 12;	-- 1.9.1 t19 (user: "too much in tundra"): a city-state move onto tundra counts this much worse
FAIR_CS_RIM_SHARE = 0.30;	-- 1.9.1 t19: the outer share of the main landmass (its ends, top and bottom) that counts as its rim
FAIR_CS_COAST_CAPITAL_MIN = 11;	-- 1.9.1 t19: a coastal city state this near a capital sits on the coast that player settles
function FairCityStatesToEdges(asp)
	-- 1.9.1 t19 (user: "push more cs into tundra or onto coast, but don't affect coastal expand
	-- spots"): a city state in the middle (on neither tundra nor the ocean coast), or on the coast
	-- within FAIR_CS_COAST_CAPITAL_MIN of a capital (a player's coastal city spot), moves anywhere on
	-- its landmass to a tundra tile or an ocean-coast tile FAIR_CS_COAST_CAPITAL_MIN+ from every
	-- capital. Only when the players are not more crowded by city states for it (the sum of
	-- FairSpreadCityStates' squared crowds does not grow), and with the city-state rules:
	-- FAIR_CS_CAPITAL_MIN+ from capitals, FAIR_CS_SPREAD_GAP+ from other city states, 10+ land
	-- within 2, no resource / wonder / snow.
	fair_oceanMin = nil;
	local caps = {};
	for _, sp in pairs(asp.startingPlots) do caps[#caps + 1] = sp end
	if #caps < 1 then return end
	local function W(d) if d <= FAIR_CS_CROWD_NEAR then return 2 elseif d <= FAIR_CS_CROWD_FAR then return 1 end return 0 end
	local nearest = {};
	for i, sp in ipairs(caps) do
		local t = {};
		for j, o in ipairs(caps) do if j ~= i then t[#t + 1] = {o = o, d = Map.PlotDistance(sp[1], sp[2], o[1], o[2])} end end
		table.sort(t, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.o[1] * 1000 + a.o[2] < b.o[1] * 1000 + b.o[2] end);
		nearest[i] = {t[1], t[2]};
	end
	local function CW(i, x, y)	-- as in FairSpreadCityStates
		local sp = caps[i];
		local d = Map.PlotDistance(x, y, sp[1], sp[2]);
		local w = W(d);
		if w > 0 then
			for _, o in ipairs(nearest[i]) do
				if d + Map.PlotDistance(x, y, o.o[1], o.o[2]) <= o.d + 3 then return w + 2 end
			end
		end
		return w;
	end
	local function CapMin(x, y)
		local m = 999;
		for _, sp in ipairs(caps) do m = math.min(m, Map.PlotDistance(x, y, sp[1], sp[2])) end
		return m;
	end
	-- the rim (user: "by tundra I meant the sides and top / bottom"): how far out a tile lies on
	-- the main landmass, with its width and height each counted as 1 (an ellipse around its middle)
	local Wd0, H0 = Map.GetGridSize();
	local main = Map.FindBiggestArea(false);
	local mainId = main and main:GetID() or -1;
	local sc, cc, sy, n = 0, 0, 0, 0;
	for i = 0, Wd0 * H0 - 1 do
		local q = Map.GetPlotByIndex(i);
		if q:GetArea() == mainId then
			local a = 2 * math.pi * q:GetX() / Wd0;
			sc, cc, sy, n = sc + math.sin(a), cc + math.cos(a), sy + q:GetY(), n + 1;
		end
	end
	local cx = (math.atan2(sc, cc) / (2 * math.pi) * Wd0) % Wd0;
	local cy = sy / math.max(1, n);
	local function Off(q)
		local dx = (q:GetX() - cx + Wd0 / 2) % Wd0 - Wd0 / 2;
		return dx, q:GetY() - cy;
	end
	local vx, vy = 0, 0;
	for i = 0, Wd0 * H0 - 1 do
		local q = Map.GetPlotByIndex(i);
		if q:GetArea() == mainId then local dx, dy = Off(q); vx, vy = vx + dx * dx, vy + dy * dy end
	end
	vx, vy = math.sqrt(vx / math.max(1, n)) + 0.1, math.sqrt(vy / math.max(1, n)) + 0.1;
	local outer, all = {}, {};
	for i = 0, Wd0 * H0 - 1 do
		local q = Map.GetPlotByIndex(i);
		if q:GetArea() == mainId then local dx, dy = Off(q); outer[i] = (dx / vx) ^ 2 + (dy / vy) ^ 2; all[#all + 1] = outer[i] end
	end
	table.sort(all);
	local rimMin = all[math.max(1, math.floor(#all * (1 - FAIR_CS_RIM_SHARE)))] or 0;
	local function Rim(q) local o = outer[q:GetPlotIndex()]; return o ~= nil and o >= rimMin end
	local function FarCoast(q) return FairOceanCoast(q) and CapMin(q:GetX(), q:GetY()) >= FAIR_CS_COAST_CAPITAL_MIN end
	local function Edge(q) return Rim(q) or FarCoast(q) end
	local function Tundra(q) return Rim(q) end	-- counted as "rim" in the log
	local list = {};
	for cs, data in pairs(asp.cityStatePlots or {}) do
		if (asp.city_state_validity_table == nil or asp.city_state_validity_table[cs]) and data[1] ~= nil then list[#list + 1] = cs end
	end
	table.sort(list);
	local Wd, H = Map.GetGridSize();
	local areaPlots = {};
	local function AreaPlots(a)
		if areaPlots[a] == nil then
			local t = {};
			for i = 0, Wd * H - 1 do
				local q = Map.GetPlotByIndex(i);
				local f = q:GetFeatureType();
				if q:GetArea() == a and not q:IsMountain() and q:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW
					and f ~= FeatureTypes.FEATURE_ICE and not q:IsStartingPlot()
					and (f == -1 or GameInfo.Features[f] == nil or not GameInfo.Features[f].NaturalWonder)
					and CapMin(q:GetX(), q:GetY()) >= FAIR_CS_CAPITAL_MIN and Edge(q) then
					local land = 0;
					for _, r in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, 2)) do if not r:IsWater() and not r:IsMountain() then land = land + 1 end end
					if land >= 10 then t[#t + 1] = {q = q, land = land} end
				end
			end
			areaPlots[a] = t;
		end
		return areaPlots[a];
	end
	local moved, tundra, coast = 0, 0, 0;
	for _, cs in ipairs(list) do
		local o = asp.cityStatePlots[cs];
		local p = Map.GetPlot(o[1], o[2]);
		if p ~= nil and not Edge(p) then
			local crowd = {};
			for i in ipairs(caps) do
				crowd[i] = 0;
				for _, c2 in ipairs(list) do local o2 = asp.cityStatePlots[c2]; crowd[i] = crowd[i] + CW(i, o2[1], o2[2]) end
			end
			local best, bestGain = nil, nil;
			for _, e in ipairs(AreaPlots(p:GetArea())) do
				local q = e.q;
				local qx, qy = q:GetX(), q:GetY();
				local ok = q:GetResourceType(-1) == -1;
				if ok then
					for _, c2 in ipairs(list) do
						if c2 ~= cs then
							local o2 = asp.cityStatePlots[c2];
							if Map.PlotDistance(qx, qy, o2[1], o2[2]) < FAIR_CS_SPREAD_GAP then ok = false; break end
						end
					end
				end
				if ok then
					local delta = 0;
					for i in ipairs(caps) do
						local n = crowd[i] - CW(i, o[1], o[2]) + CW(i, qx, qy);
						delta = delta + n * n - crowd[i] * crowd[i];
					end
					if delta <= 0 then
						local gain = -delta * 3 + e.land - Map.PlotDistance(o[1], o[2], qx, qy) * 0.5 + Map.Rand(5, "BitMoreFairPangea - city state edges");
						if Rim(q) and FairOceanCoast(q) then gain = gain + 4 end
						if q:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA then gain = gain - FAIR_CS_TUNDRA_PENALTY end
						if q:IsFreshWater() then gain = gain + 3 end
						if bestGain == nil or gain > bestGain then best, bestGain = q, gain end
					end
				end
			end
			if best ~= nil then
				local nx, ny = best:GetX(), best:GetY();
				asp.cityStatePlots[cs] = {nx, ny, o[3]};
				Players[cs + GameDefines.MAX_MAJOR_CIVS - 1]:SetStartingPlot(best);
				asp:GenerateLuxuryPlotListsAtCitySite(nx, ny, 1, true);
				asp:PlaceResourceImpact(nx, ny, 5, 4);
				asp:PlaceResourceImpact(nx, ny, 2, 3);
				moved = moved + 1;
				if Tundra(best) then tundra = tundra + 1 else coast = coast + 1 end
			end
		end
	end
	fair_csEdges = {moved = moved, tundra = tundra, coast = coast};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: city states moved onto the rim of the landmass", tundra, "onto the coast away from players", coast);
end
function FairMoveCityState(asp, cs, q)
	local nx, ny = q:GetX(), q:GetY();
	local data = asp.cityStatePlots[cs];
	asp.cityStatePlots[cs] = {nx, ny, data[3]};
	Players[cs + GameDefines.MAX_MAJOR_CIVS - 1]:SetStartingPlot(q);
	asp:GenerateLuxuryPlotListsAtCitySite(nx, ny, 1, true);
	asp:PlaceResourceImpact(nx, ny, 5, 4);
	asp:PlaceResourceImpact(nx, ny, 2, 3);
end
function FairCityStateSiteOk(asp, cs, q, gap)
	-- the city-state rules for a new tile: land, no mountain / snow / ice / resource / wonder /
	-- start, FAIR_CS_CAPITAL_MIN+ from capitals, gap+ from other city states
	if q == nil or q:IsWater() or q:IsMountain() or q:GetTerrainType() == TerrainTypes.TERRAIN_SNOW or q:IsStartingPlot() then return false end
	local f = q:GetFeatureType();
	if f == FeatureTypes.FEATURE_ICE or q:GetResourceType(-1) ~= -1 then return false end
	if f ~= -1 and GameInfo.Features[f] ~= nil and GameInfo.Features[f].NaturalWonder then return false end
	for _, sp in pairs(asp.startingPlots) do
		if sp[1] ~= nil and Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]) < FAIR_CS_CAPITAL_MIN then return false end
	end
	for c2, o in pairs(asp.cityStatePlots) do
		if c2 ~= cs and o[1] ~= nil and Map.PlotDistance(q:GetX(), q:GetY(), o[1], o[2]) < gap then return false end
	end
	return true;
end
function FairCityStateLand(q)
	local land = 0;
	for _, r in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, 2)) do if not r:IsWater() and not r:IsMountain() then land = land + 1 end end
	return land;
end
FAIR_CS_ISLAND_MAX = 2;	-- 1.9.1 t19 (user: "cs islands fine when they occur, just not too often; game Pangaea has 2")
function FairCityStateIslandCap(asp)
	-- 1.9.1 t19: at most FAIR_CS_ISLAND_MAX city states off the biggest landmass (the game's
	-- Pangaea has about 1-2). The ones on the biggest islands stay; the others move to the main
	-- landmass's coast, as far from the capitals as the city-state rules allow.
	local W, H = Map.GetGridSize();
	local main = Map.FindBiggestArea(false);
	if main == nil then return end
	local mainId = main:GetID();
	local off = {};
	for cs, data in pairs(asp.cityStatePlots or {}) do
		if (asp.city_state_validity_table == nil or asp.city_state_validity_table[cs]) and data[1] ~= nil then
			local p = Map.GetPlot(data[1], data[2]);
			if p ~= nil and p:GetArea() ~= mainId then off[#off + 1] = {cs = cs, n = p:Area() and p:Area():GetNumTiles() or 0} end
		end
	end
	table.sort(off, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.cs < b.cs end);
	local moved, stuck = 0, 0;
	for k = FAIR_CS_ISLAND_MAX + 1, #off do
		local cs = off[k].cs;
		local best, bestScore = nil, nil;
		for i = 0, W * H - 1 do
			local q = Map.GetPlotByIndex(i);
			if q:GetArea() == mainId and q:IsCoastalLand() and FairCityStateSiteOk(asp, cs, q, FAIR_CS_SPREAD_GAP) then
				local land = FairCityStateLand(q);
				if land >= 10 then
					local m = 999;
					for _, sp in pairs(asp.startingPlots) do if sp[1] ~= nil then m = math.min(m, Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2])) end end
					local score = math.min(m, 14) * 10 + land + Map.Rand(5, "BitMoreFairPangea - island city state");
					if bestScore == nil or score > bestScore then best, bestScore = q, score end
				end
			end
		end
		if best ~= nil then FairMoveCityState(asp, cs, best); moved = moved + 1 else stuck = stuck + 1 end
	end
	fair_csIslands = {off = #off, moved = moved, stuck = stuck};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: city states off the main landmass", #off, "moved to it", moved, "no tile", stuck);
end
function FairCityStateNotOffCoast(asp)
	-- 1.9.1 t19 (user: "I don't like cs 1 tile off coast"): a city state 2 tiles from the sea
	-- (one tile back from the shore) moves onto the coast within 2 (fresh water still counts
	-- for it), else to a tile 3+ from the sea within 2. Same city-state rules, 4+ from other
	-- city states as in FairNudgeCityStates. Neither: it stays.
	fair_saltDist = nil;
	local dist = FairSaltDistance();
	local W = Map.GetGridSize();
	local function D(q) return dist[q:GetY() * W + q:GetX()] or 99 end
	local toCoast, inland, stuck = 0, 0, 0;
	local list = {};
	for cs, data in pairs(asp.cityStatePlots or {}) do
		if (asp.city_state_validity_table == nil or asp.city_state_validity_table[cs]) and data[1] ~= nil then list[#list + 1] = cs end
	end
	table.sort(list);
	for _, cs in ipairs(list) do
		local o = asp.cityStatePlots[cs];
		local p = Map.GetPlot(o[1], o[2]);
		if p ~= nil and D(p) == 2 then
			local best, bestScore = nil, nil;
			for _, q in ipairs(FairPlotsInRings(o[1], o[2], 1, 2)) do
				local d = D(q);
				if (d == 1 or d >= 3) and q:GetArea() == p:GetArea() and FairCityStateSiteOk(asp, cs, q, 4) and FairCityStateLand(q) >= 8 then
					local score = (d == 1 and 20 or 0) + (q:IsFreshWater() and 6 or 0) + (p:IsFreshWater() and not q:IsFreshWater() and -4 or 0)
						- Map.PlotDistance(o[1], o[2], q:GetX(), q:GetY()) * 3 + FairCityStateLand(q) * 0.2 + Map.Rand(3, "BitMoreFairPangea - city state off coast");
					if bestScore == nil or score > bestScore then best, bestScore = q, score end
				end
			end
			if best ~= nil then
				FairMoveCityState(asp, cs, best);
				if D(best) == 1 then toCoast = toCoast + 1 else inland = inland + 1 end
			else
				stuck = stuck + 1;
			end
		end
	end
	fair_csOffCoast = {coast = toCoast, inland = inland, stuck = stuck};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: city states one tile off the coast: onto the coast", toCoast, "further inland", inland, "no tile", stuck);
end
function FairNudgeCityStates(asp)
	-- 1.9 t24 (user): a city state one tile from fresh water moves onto it, and one within
	-- 2 tiles of the coast moves onto the coast. It never loses what it had (fresh water or
	-- coast), and keeps 5+ tiles from capitals and 4+ from other city states.
	local W = Map.GetGridSize();
	local moved = 0;
	for cs, data in pairs(asp.cityStatePlots or {}) do
		if asp.city_state_validity_table == nil or asp.city_state_validity_table[cs] then
			local x, y = data[1], data[2];
			local p = Map.GetPlot(x, y);
			local fresh, coast = p:IsFreshWater(), p:IsCoastalLand();
			if not (fresh and coast) then
				local function Allowed(q)
					if q:IsWater() or q:IsMountain() or q:GetTerrainType() == TerrainTypes.TERRAIN_SNOW then return false end
					if q:GetResourceType(-1) ~= -1 or (fresh and not q:IsFreshWater()) or (coast and not q:IsCoastalLand()) then return false end
					for _, sp in pairs(asp.startingPlots) do if Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]) < FAIR_CS_CAPITAL_MIN then return false end end
					for c2, o in pairs(asp.cityStatePlots) do
						if c2 ~= cs and Map.PlotDistance(q:GetX(), q:GetY(), o[1], o[2]) < 4 then return false end
					end
					return true;
				end
				local best, bestScore = nil, 0;
				for _, q in ipairs(FairPlotsInRings(x, y, 1, 2)) do
					local d = Map.PlotDistance(x, y, q:GetX(), q:GetY());
					local gain = 0;
					if not fresh and d == 1 and q:IsFreshWater() then gain = gain + 2 end
					if not coast and q:IsCoastalLand() then gain = gain + 2 end
					if gain > 0 and Allowed(q) then
						local score = gain * 10 - d * 3 + Map.Rand(3, "BitMoreFairPangea - city state nudge");
						if score > bestScore then best, bestScore = q, score end
					end
				end
				if best ~= nil then
					local nx, ny = best:GetX(), best:GetY();
					asp.cityStatePlots[cs] = {nx, ny, data[3]};
					Players[cs + GameDefines.MAX_MAJOR_CIVS - 1]:SetStartingPlot(best);
					asp:GenerateLuxuryPlotListsAtCitySite(nx, ny, 1, true);
					asp:PlaceResourceImpact(nx, ny, 5, 4);
					asp:PlaceResourceImpact(nx, ny, 2, 3);
					moved = moved + 1;
				end
			end
		end
	end
	print("BitMoreFairPangea: city states moved onto fresh water / the coast", moved);
end
FAIR_REGIONAL_OTHER_CAP_MIN = 8;	-- 1.9.1 t7 (user: "a regional can't spawn within 7 tiles of other players capital")
function FairRegionalAwayFromOthers(asp)
	-- A copy of a region's luxury 7 or fewer tiles from a capital that does not own that
	-- luxury moves to the nearest free tile that suits it, nearer an owner's capital than
	-- any other, FAIR_REGIONAL_OTHER_CAP_MIN+ from every non-owner capital, not within 3
	-- of a city state, FAIR_LUX_SPREAD from the same luxury. A copy that is a city state's
	-- luxury (within 3 of it) becomes one of the game's city-state luxury types instead.
	-- No tile: the copy goes.
	if asp.region_luxury_assignment == nil then return end
	local W, H = Map.GetGridSize();
	local owners = {};	-- res -> {region = true}
	for region = 1, asp.iNumCivs do
		local res = asp.region_luxury_assignment[region];
		if res ~= nil and asp.startingPlots[region] ~= nil then owners[res] = owners[res] or {}; owners[res][region] = true end
	end
	local csPlots = {};
	for _, c in pairs(asp.cityStatePlots or {}) do if c[1] ~= nil then csPlots[#csPlots + 1] = c end end
	local function NearCS(q, d)
		for _, c in ipairs(csPlots) do if Map.PlotDistance(q:GetX(), q:GetY(), c[1], c[2]) <= d then return true end end
		return false;
	end
	local function BadFor(q, res)
		-- the nearest capital is not an owner, or a non-owner capital is too close
		local best, bestOwner = 999, false;
		for region, sp in pairs(asp.startingPlots) do
			if sp[1] ~= nil then
				local d = Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]);
				if not owners[res][region] and d < FAIR_REGIONAL_OTHER_CAP_MIN then return true end
				if d < best or (d == best and owners[res][region]) then best, bestOwner = d, owners[res][region] == true end
			end
		end
		return not bestOwner;
	end
	local csTypes = asp.resourceIDs_assigned_to_cs or {};
	local moved, swapped, removed = 0, 0, 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		local res = p:GetResourceType(-1);
		if res ~= -1 and owners[res] ~= nil and BadFor(p, res) then
			local num = math.max(1, p:GetNumResource());
			local done = false;
			if NearCS(p, 3) then
				for _, t in ipairs(FairShuffled(csTypes)) do
					if FairResourceFits(p, t, true) then p:SetResourceType(t, num); done = true; break end
				end
				if done then swapped = swapped + 1 end
			end
			if not done then
				p:SetResourceType(-1);
				local best, bestD = nil, 999;
				for j = 0, W * H - 1 do
					local q = Map.GetPlotByIndex(j);
					if FairFreeTile(q) and not q:IsWater() and FairResourceFits(q, res, true) and not BadFor(q, res) and not NearCS(q, 3) then
						local d = Map.PlotDistance(p:GetX(), p:GetY(), q:GetX(), q:GetY());
						if d < bestD then
							local lonely = true;
							for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, FAIR_LUX_SPREAD - 1)) do if o:GetResourceType(-1) == res then lonely = false; break end end
							if lonely then best, bestD = q, d end
						end
					end
				end
				if best ~= nil then best:SetResourceType(res, num); moved = moved + 1 else removed = removed + 1 end
			end
		end
	end
	fair_regionalAway = {moved = moved, swapped = swapped, removed = removed};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: regionals near other capitals: moved", moved, "made city-state luxuries", swapped, "removed", removed);
end
FAIR_REGIONAL_REACH = 12;	-- 1.9.1 t14 (user: "maybe 12 tiles"; was 9): a region's luxury lies at most this far from an owner's capital
local function FairOwners(asp)
	local owners = {};
	for region = 1, asp.iNumCivs do
		local res = asp.region_luxury_assignment and asp.region_luxury_assignment[region];
		if res ~= nil and asp.startingPlots[region] ~= nil then owners[res] = owners[res] or {}; owners[res][region] = true end
	end
	return owners;
end
local function FairSeaLuxFits(q, t)
	local rules = fair_resourceRules[t];
	return rules ~= nil and q:IsWater() and not q:IsLake() and q:GetFeatureType() == FeatureTypes.NO_FEATURE and rules.terrain[q:GetTerrainType()] == true;
end
local function FairLuxSpot(asp, res, owners, near, from, maxDist, exceptIdx)
	-- the nearest free tile to "from" that suits res (sea tiles for sea luxuries), within maxDist
	-- of an owner's capital (owners: set of regions, or nil = anyone), FAIR_REGIONAL_OTHER_CAP_MIN+
	-- from non-owner capitals, not within 3 of a city state, FAIR_LUX_SPREAD from the same luxury.
	local W, H = Map.GetGridSize();
	local best, bestD = nil, 999;
	for _, q in ipairs(FairPlotsInRings(from:GetX(), from:GetY(), 1, near)) do
		local idx = q:GetY() * W + q:GetX();
		if idx ~= exceptIdx and FairFreeTile(q) and (q:IsWater() and FairSeaLuxFits(q, res) or (not q:IsWater() and FairResourceFits(q, res, true))) then
			local ok = true;
			if owners ~= nil then
				local reach = false;
				for region, sp in pairs(asp.startingPlots) do
					if sp[1] ~= nil then
						local d = Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]);
						if owners[region] then if d <= maxDist then reach = true end
						elseif d < FAIR_REGIONAL_OTHER_CAP_MIN then ok = false end
					end
				end
				ok = ok and reach;
			end
			if ok then for _, c in pairs(asp.cityStatePlots or {}) do if c[1] ~= nil and Map.PlotDistance(q:GetX(), q:GetY(), c[1], c[2]) <= 3 then ok = false end end end
			if ok then
				for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, FAIR_LUX_SPREAD - 1)) do
					if o:GetResourceType(-1) == res and (o:GetY() * W + o:GetX()) ~= exceptIdx then ok = false; break end
				end
			end
			if ok then
				local d = Map.PlotDistance(from:GetX(), from:GetY(), q:GetX(), q:GetY());
				if d < bestD then best, bestD = q, d end
			end
		end
	end
	return best;
end
function FairRegionalNearOwner(asp)
	-- 1.9.1 t14 (user: "what happened with Brazil's regional here, far away from cap"): a copy of a
	-- region's luxury more than FAIR_REGIONAL_REACH tiles from every owner's capital moves to the
	-- nearest suitable tile within reach (on the owner's side); none: it stays. City-state copies stay.
	if asp.region_luxury_assignment == nil then return end
	FairLoadResourceRules();
	local W, H = Map.GetGridSize();
	local owners = FairOwners(asp);
	local moved, kept = 0, 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		local res = p:GetResourceType(-1);
		if res ~= -1 and owners[res] ~= nil then
			local d = 999;
			for region in pairs(owners[res]) do local sp = asp.startingPlots[region]; d = math.min(d, Map.PlotDistance(p:GetX(), p:GetY(), sp[1], sp[2])) end
			local cs = false;
			for _, c in pairs(asp.cityStatePlots or {}) do if c[1] ~= nil and Map.PlotDistance(p:GetX(), p:GetY(), c[1], c[2]) <= 3 then cs = true end end
			if d > FAIR_REGIONAL_REACH and not cs then
				local best, bestD = nil, 999;
				for region in pairs(owners[res]) do
					local sp = asp.startingPlots[region];
					local q = FairLuxSpot(asp, res, owners[res], FAIR_REGIONAL_REACH, Map.GetPlot(sp[1], sp[2]), FAIR_REGIONAL_REACH, i);
					if q ~= nil then
						local dd = Map.PlotDistance(p:GetX(), p:GetY(), q:GetX(), q:GetY());
						if dd < bestD then best, bestD = q, dd end
					end
				end
				if best ~= nil then
					local num = math.max(1, p:GetNumResource());
					p:SetResourceType(-1); best:SetResourceType(res, num); moved = moved + 1;
				else kept = kept + 1 end
			end
		end
	end
	fair_regionalNear = {moved = moved, kept = kept};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: regional luxuries moved nearer their owner", moved, "no tile", kept);
end
function FairSpreadSeaLuxuries(asp)
	-- 1.9.1 t14 (user: "coastal regionals get clumped up a lot"): two copies of the same sea
	-- luxury closer than FAIR_LUX_SPREAD: one moves along the coast (up to 5 tiles) to a free
	-- tile that suits it, with the same rules (regional: owner's side, within reach). None: it stays.
	FairLoadResourceRules();
	local W, H = Map.GetGridSize();
	local owners = asp.region_luxury_assignment and FairOwners(asp) or {};
	local moved, kept = 0, 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		local res = p:GetResourceType(-1);
		if p:IsWater() and res ~= -1 and GameInfo.Resources[res] ~= nil and GameInfo.Resources[res].ResourceUsage == 2 then
			local crowded = false;
			for _, o in ipairs(FairPlotsInRings(p:GetX(), p:GetY(), 1, FAIR_LUX_SPREAD - 1)) do if o:GetResourceType(-1) == res then crowded = true; break end end
			if crowded then
				local q = FairLuxSpot(asp, res, owners[res], 5, p, FAIR_REGIONAL_REACH, i);
				if q ~= nil then
					local num = math.max(1, p:GetNumResource());
					p:SetResourceType(-1); q:SetResourceType(res, num); moved = moved + 1;
				else kept = kept + 1 end
			end
		end
	end
	fair_seaSpread = {moved = moved, kept = kept};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: sea luxuries spread out", moved, "no tile", kept);
end
function FairNoHillStone(asp)
	-- 1.9.1 t16 (user: "never hill stone") / t18 ("never plains stone, only grassland or desert,
	-- always flat"): Stone that is not on flat grassland or flat desert moves to the nearest free
	-- flat grassland / desert tile (1-2 tiles) that suits it, not farther from the nearest capital
	-- when that is within 2; no such tile: its own tile becomes flat (and grassland unless desert).
	local r = GameInfo.Resources["RESOURCE_STONE"];
	if r == nil then return end
	local stone = r.ID;
	local W, H = Map.GetGridSize();
	local caps = {};
	for _, sp in pairs(asp.startingPlots or {}) do if sp[1] ~= nil then caps[#caps + 1] = sp end end
	local function CapD(x, y) local d = 999; for _, c in ipairs(caps) do d = math.min(d, Map.PlotDistance(x, y, c[1], c[2])) end return d end
	local moved, flattened = 0, 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		local function Good(q) local t = q:GetTerrainType(); return not q:IsHills() and (t == TerrainTypes.TERRAIN_GRASS or t == TerrainTypes.TERRAIN_DESERT) end
		if p:GetResourceType(-1) == stone and not p:IsWater() and not Good(p) then
			local num = math.max(1, p:GetNumResource());
			local d0 = CapD(p:GetX(), p:GetY());
			local best = nil;
			for ring = 1, 2 do
				local spots = {};
				for _, q in ipairs(FairPlotsInRings(p:GetX(), p:GetY(), ring, ring)) do
					if Good(q) and not q:IsWater() and not q:IsMountain() and FairFreeTile(q) and not q:IsStartingPlot()
						and FairResourceFits(q, stone, true) and (d0 > 2 or CapD(q:GetX(), q:GetY()) <= d0) then spots[#spots + 1] = q end
				end
				if #spots > 0 then best = spots[1 + Map.Rand(#spots, "BitMoreFairPangea - stone off hills")]; break end
			end
			if best ~= nil then
				p:SetResourceType(-1); best:SetResourceType(stone, num); moved = moved + 1;
			else
				if p:IsHills() then p:SetPlotType(PlotTypes.PLOT_LAND, false, true) end
				if p:GetTerrainType() ~= TerrainTypes.TERRAIN_DESERT then p:SetTerrainType(TerrainTypes.TERRAIN_GRASS, false, true) end
				flattened = flattened + 1;
			end
		end
	end
	print("BitMoreFairPangea: Stone onto flat grassland / desert: moved", moved, "its tile changed", flattened);
end
function FairCityStateOneLux(asp)
	-- 1.9.1 t15 (user: "why does this cs have 3 luxes / this has 4" - regionals next to it): a
	-- city state keeps only its own luxury (Mercantile 2) within 3 tiles: the nearest one, a
	-- city-state type first. Every other luxury within 3 moves to the nearest free tile that suits
	-- it (a regional: within FAIR_REGIONAL_REACH of an owner, away from other capitals; any tile
	-- 3+ from every city state); no such tile: it is removed.
	FairLoadResourceRules();
	local W, H = Map.GetGridSize();
	local owners = asp.region_luxury_assignment and FairOwners(asp) or {};
	local mercantile = GameInfo.MinorCivTraits and GameInfo.MinorCivTraits["MINOR_TRAIT_MERCANTILE"];
	local mercID = mercantile and mercantile.ID or -99;
	local csType = {};
	for _, t in pairs(asp.resourceIDs_assigned_to_cs or {}) do csType[t] = true end
	local function IsLux(q) local r = q:GetResourceType(-1); return r ~= -1 and GameInfo.Resources[r] ~= nil and GameInfo.Resources[r].ResourceUsage == 2 end
	local moved, removed = 0, 0;
	-- 1.9.1 t16 (user: "now some cs no luxes at all"): a luxury within 3 of two city states was
	-- removed as one's extra while it was the other's only one. First every city state picks the
	-- ones it keeps; only luxuries no city state keeps are moved.
	local kept, extras = {}, {};
	for pass = 1, 2 do
	for id = GameDefines.MAX_MAJOR_CIVS, GameDefines.MAX_CIV_PLAYERS - 1 do
		local pl = Players[id];
		local ok, sp = pcall(function() return pl ~= nil and pl:IsEverAlive() and pl:GetStartingPlot() end);
		if ok and sp then
			local want = (CSQ_Trait(id) == mercID) and 2 or 1;
			local list = {};
			for _, q in ipairs(FairPlotsInRings(sp:GetX(), sp:GetY(), 1, 3)) do
				if IsLux(q) then
					local d = Map.PlotDistance(sp:GetX(), sp:GetY(), q:GetX(), q:GetY());
					list[#list + 1] = {q = q, key = d + (csType[q:GetResourceType(-1)] and 0 or 10) + (owners[q:GetResourceType(-1)] and 5 or 0)};
				end
			end
			table.sort(list, function(a, b) if a.key ~= b.key then return a.key < b.key end return a.q:GetPlotIndex() < b.q:GetPlotIndex() end);
			if pass == 1 then
				for k = 1, math.min(want, #list) do kept[list[k].q:GetPlotIndex()] = true end
			end
			for k = want + 1, (pass == 2) and #list or 0 do
				local p = list[k].q;
				if not kept[p:GetPlotIndex()] and p:GetResourceType(-1) ~= -1 then
				local res, num = p:GetResourceType(-1), math.max(1, p:GetNumResource());
				local i = p:GetY() * W + p:GetX();
				local best = nil;
				if owners[res] ~= nil then
					local bestD = 999;
					for region in pairs(owners[res]) do
						local c = asp.startingPlots[region];
						local q = FairLuxSpot(asp, res, owners[res], FAIR_REGIONAL_REACH, Map.GetPlot(c[1], c[2]), FAIR_REGIONAL_REACH, i);
						if q ~= nil then
							local dd = Map.PlotDistance(p:GetX(), p:GetY(), q:GetX(), q:GetY());
							if dd < bestD then best, bestD = q, dd end
						end
					end
				else
					best = FairLuxSpot(asp, res, nil, 6, p, 0, i);
				end
				p:SetResourceType(-1);
				if best ~= nil then best:SetResourceType(res, num); moved = moved + 1 else removed = removed + 1 end
				end
			end
		end
	end
	end
	fair_csOneLux = {moved = moved, removed = removed};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: other luxuries near city states moved", moved, "removed", removed);
end
function FairTopUpRegionalLuxuries(asp)
	-- 1.9 t24 (user: "Morocco has no cacao at the capital, only 4 on the map"): the game
	-- gives up when a region has few tiles its luxury can stand on. A region's luxury with no
	-- copy within 3 tiles of the capital gets one there (rings 2-3); on small maps a type
	-- with fewer than FAIR_REGIONAL_LUX_MAX per owner gets more copies in its region
	-- (4+ tiles from the capital, 3+ from other capitals), on tiles that suit it.
	local W, H = Map.GetGridSize();
	local small = Map.GetWorldSize() == GameInfo.Worlds.WORLDSIZE_SMALL.ID;
	local added = 0;
	local function Count(res)
		local n = 0;
		for i = 0, W * H - 1 do if Map.GetPlotByIndex(i):GetResourceType(-1) == res then n = n + 1 end end
		return n;
	end
	local function FarFromOthers(q, region, minD)
		-- 1.9.1 t7 (user): never within 7 tiles of a capital that does not own this luxury
		local res = asp.region_luxury_assignment[region];
		for r2, sp in pairs(asp.startingPlots) do
			local d = Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]);
			if r2 ~= region and d < minD then return false end
			if asp.region_luxury_assignment[r2] ~= res and d < FAIR_REGIONAL_OTHER_CAP_MIN then return false end
		end
		return true;
	end
	local owners = {};
	for region = 1, asp.iNumCivs do
		local res = asp.region_luxury_assignment[region];
		if res ~= nil then owners[res] = (owners[res] or 0) + 1 end
	end
	for region = 1, asp.iNumCivs do
		local res, sp = asp.region_luxury_assignment[region], asp.startingPlots[region];
		if res ~= nil and sp ~= nil then
			local near = 0;
			for _, q in ipairs(FairPlotsInRings(sp[1], sp[2], 1, 3)) do if q:GetResourceType(-1) == res then near = near + 1 end end
			if near == 0 then
				local spots = {};
				for _, bonusOK in ipairs({false, true}) do
					for _, q in ipairs(FairPlotsInRings(sp[1], sp[2], 1, 3)) do
						local r0 = q:GetResourceType(-1);
						local free = FairFreeTile(q) or (bonusOK and r0 ~= -1 and GameInfo.Resources[r0].ResourceUsage == 0 and not q:IsStartingPlot());
						if free and FairResourceFits(q, res, true) and FarFromOthers(q, region, 4) then spots[#spots + 1] = q end
					end
					if #spots > 0 then break end
				end
				if #spots > 0 then
					spots[1 + Map.Rand(#spots, "BitMoreFairPangea - regional at capital")]:SetResourceType(res, 1);
					added = added + 1;
				end
			end
			local want = small and FAIR_REGIONAL_LUX_MAX * owners[res] or 0;
			local have = Count(res);
			for _, gap in ipairs({FAIR_LUX_SPREAD, 2}) do
			if have < want then
				local data = asp.regionData[region];
				local spots = {};
				for dy = 0, data[4] - 1 do
					for dx = 0, data[3] - 1 do
						local q = Map.GetPlot((data[1] + dx) % W, data[2] + dy);
						if q ~= nil and FairFreeTile(q) and FairResourceFits(q, res, true)
							and Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]) >= 4 and FarFromOthers(q, region, 3)
							and Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]) <= FAIR_REGIONAL_REACH then	-- 1.9.1 t14
							local lonely = true;
							for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, gap - 1)) do if o:GetResourceType(-1) == res then lonely = false end end
							if lonely then spots[#spots + 1] = q end
						end
					end
				end
				for _, q in ipairs(FairShuffled(spots)) do
					if have >= want then break end
					local ok = true;
					for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, gap - 1)) do if o:GetResourceType(-1) == res then ok = false end end
					if ok then q:SetResourceType(res, 1); have = have + 1; added = added + 1 end
				end
			end
			end
		end
	end
	print("BitMoreFairPangea: regional luxuries topped up", added);
end
FAIR_MAIN_SHARE = 0.90;
FAIR_ISLAND_MAX = 0.04;
function FairSecondLandmass(mainID)
	local W, H = Map.GetGridSize();
	local size = {};
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if not p:IsWater() then local a = p:GetArea(); size[a] = (size[a] or 0) + 1 end
	end
	local second = 0;
	for a, n in pairs(size) do if a ~= mainID and n > second then second = n end end
	return second;
end
function FairSpreadStarts(asp)
	-- 1.9 t24 (user: "spawns pretty close to each other"): the game breaks the 12-tile rule
	-- when a region has no spot that keeps it (it takes its best fallback). Before anything is
	-- built around the starts, a capital closer than FAIR_MIN_CAPITAL_DIST to another moves to
	-- the best spot of its own region that passes every start check (12+ tiles from all others,
	-- land, desert, room); a coastal start stays coastal. The game's own score picks the spot.
	local W, H = Map.GetGridSize();
	local moved = 0;
	local function Closest()
		local best, a, b = 999, nil, nil;
		for i, p in pairs(asp.startingPlots) do
			for j, q in pairs(asp.startingPlots) do
				if i < j then
					local d = Map.PlotDistance(p[1], p[2], q[1], q[2]);
					if d < best then best, a, b = d, i, j end
				end
			end
		end
		return best, a, b;
	end
	local function BestSpot(region)
		local old = asp.startingPlots[region];
		local data = asp.regionData[region];
		if old == nil or data == nil then return nil end
		local coastal = Map.GetPlot(old[1], old[2]):IsCoastalLand();
		asp.startingPlots[region] = nil;
		local bestX, bestY, bestScore = nil, nil, -1;
		-- its region, and up to FAIR_SPREAD_REACH tiles past its edges (small regions)
		for dy = -FAIR_SPREAD_REACH, data[4] - 1 + FAIR_SPREAD_REACH do
			for dx = -FAIR_SPREAD_REACH, data[3] - 1 + FAIR_SPREAD_REACH do
				local x, y = (data[1] + dx) % W, data[2] + dy;
				local p = Map.GetPlot(x, y);
				if p ~= nil and not p:IsWater() and not p:IsMountain() and p:IsCoastalLand() == coastal
					and (data[5] == nil or data[5] == -1 or p:GetArea() == data[5]) then
					local score, ok = asp:EvaluateCandidatePlot(y * W + x + 1, asp.regionTypes[region]);
					if ok and score > bestScore then bestX, bestY, bestScore = x, y, score end
				end
			end
		end
		asp.startingPlots[region] = old;
		if bestX == nil then return nil end
		return {bestX, bestY, bestScore};
	end
	for pass = 1, 2 * asp.iNumCivs do
		local d, a, b = Closest();
		if a == nil or d >= FAIR_MIN_CAPITAL_DIST then break end
		local sa, sb = BestSpot(a), BestSpot(b);
		local region, spot = a, sa;
		if spot == nil or (sb ~= nil and sb[3] > sa[3]) then region, spot = b, sb end
		if spot == nil then break end
		asp.startingPlots[region] = spot;
		asp:PlaceImpactAndRipples(spot[1], spot[2]);
		moved = moved + 1;
	end
	local d = Closest();
	fair_startsMoved = moved;
	print("BitMoreFairPangea: starts moved for spacing", moved, "closest capitals now", d);
end
FAIR_COLD_MAX = 4;	-- 2.2 (user: "horrible pure tundra start"): a capital with more tundra / snow land than this within 2 is cold
FAIR_WARM_RANGE = 6;	-- 2.2: how far a cold start may move to warmer land
FAIR_WARM_KEEP = 0.7;	-- 2.2: a warmed start keeps at least this share of the game's score
function FairColdTiles(x, y)
	local n = 0;
	for _, p in ipairs(FairPlotsInRings(x, y, 0, 2)) do
		local t = p:GetTerrainType();
		if not p:IsWater() and (t == TerrainTypes.TERRAIN_TUNDRA or t == TerrainTypes.TERRAIN_SNOW) then n = n + 1 end
	end
	return n;
end
function FairWarmStarts(asp, biases)
	-- 2.2 (user: "please fix so these snow/tundra starts dont happen"): a start with more than
	-- FAIR_COLD_MAX tundra / snow tiles within 2 moves up to FAIR_WARM_RANGE tiles to warmer land
	-- (spacing, land, fresh water kept when it had it, FAIR_WARM_KEEP of the game's score). Tundra-bias
	-- civs too (user: "cold starts should not be a thing for russia either"): some tundra near the
	-- capital (up to FAIR_COLD_MAX) stays, so their bias still has tundra to find. No site: the
	-- tundra / snow next to it turns into grassland / plains until it is no longer cold.
	local W = Map.GetGridSize();
	local tundraCivs = 0;
	for _, b in ipairs(biases or {}) do
		for _, k in ipairs(b.prefer or {}) do if k == 1 then tundraCivs = tundraCivs + 1; break end end
	end
	local cold = {};
	for region, sp in pairs(asp.startingPlots) do
		if sp[1] ~= nil then
			local n = FairColdTiles(sp[1], sp[2]);
			if n > FAIR_COLD_MAX then cold[#cold + 1] = {region = region, n = n} end
		end
	end
	table.sort(cold, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.region < b.region end);
	local moved, warmed = 0, 0;
	for idx, c in ipairs(cold) do
		do
			local region = c.region;
			local old = asp.startingPlots[region];
			local op = Map.GetPlot(old[1], old[2]);
			local kind = asp.regionTypes[region];
			local oldScore = FairGameEvaluateCandidate(asp, old[2] * W + old[1] + 1, kind);
			local wasFresh, wasCoast = op:IsFreshWater(), op:IsCoastalLand();
			local best, bestValue, bestScore = nil, -1e9, 0;
			for _, q in ipairs(FairPlotsInRings(old[1], old[2], 1, FAIR_WARM_RANGE)) do
				if not q:IsWater() and not q:IsMountain() and q:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW
					and q:GetFeatureType() ~= FeatureTypes.FEATURE_ICE
					and not q:IsStartingPlot() and (q:IsFreshWater() or not wasFresh) then
					local n = FairColdTiles(q:GetX(), q:GetY());
					local ok = n <= FAIR_COLD_MAX;
					if ok then
						for r2, o in pairs(asp.startingPlots) do
							if r2 ~= region and o[1] ~= nil then
								local dn, dold = Map.PlotDistance(q:GetX(), q:GetY(), o[1], o[2]), Map.PlotDistance(old[1], old[2], o[1], o[2]);
								if dn < FAIR_MIN_CAPITAL_DIST and dn < dold then ok = false; break end
								if q:IsCoastalLand() and fair_coastalSpacing ~= false and dn < FAIR_MIN_COASTAL_DIST and dn < dold and Map.GetPlot(o[1], o[2]):IsCoastalLand() then ok = false; break end
							end
						end
					end
					if ok then
						local land = 0;
						for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, 3)) do if not o:IsWater() then land = land + 1 end end
						ok = land >= FAIR_START_MIN_LAND;
					end
					if ok then
						local score = FairGameEvaluateCandidate(asp, q:GetY() * W + q:GetX() + 1, kind);
						if score >= oldScore * FAIR_WARM_KEEP then
							local value = score - 15 * math.max(0, n - 2) + (q:IsCoastalLand() == wasCoast and 20 or 0) - 6 * Map.PlotDistance(old[1], old[2], q:GetX(), q:GetY());
							if value > bestValue then best, bestValue, bestScore = q, value, score end
						end
					end
				end
			end
			local x, y = old[1], old[2];
			if best ~= nil then
				x, y = best:GetX(), best:GetY();
				asp.startingPlots[region] = {x, y, bestScore};
				asp:PlaceImpactAndRipples(x, y);
				moved = moved + 1;
			end
			-- what is still cold around it warms up: nearest tiles first, snow before tundra
			local tiles = {};
			for _, q in ipairs(FairPlotsInRings(x, y, 0, 2)) do
				local t = q:GetTerrainType();
				if not q:IsWater() and (t == TerrainTypes.TERRAIN_TUNDRA or t == TerrainTypes.TERRAIN_SNOW) then tiles[#tiles + 1] = q end
			end
			table.sort(tiles, function(a, b)
				local da, db = Map.PlotDistance(x, y, a:GetX(), a:GetY()), Map.PlotDistance(x, y, b:GetX(), b:GetY());
				if da ~= db then return da < db end
				return (a:GetY() * W + a:GetX()) < (b:GetY() * W + b:GetX());
			end);
			local left = #tiles;
			for k, q in ipairs(tiles) do
				if left <= FAIR_COLD_MAX then break end
				q:SetTerrainType((k % 3 == 0) and TerrainTypes.TERRAIN_PLAINS or TerrainTypes.TERRAIN_GRASS, false, true);
				if q:GetFeatureType() == FeatureTypes.FEATURE_ICE then q:SetFeatureType(FeatureTypes.NO_FEATURE, -1) end
				left = left - 1; warmed = warmed + 1;
			end
			if asp.regionTypes[region] == 1 then
				local t = FairBiasTiles(x, y);
				local k = 7;
				for _, kk in ipairs({6, 3, 5}) do if t[kk] > t[k] then k = kk end end
				asp.regionTypes[region] = k;
			end
			if fair_regionBiasKind and fair_regionBiasKind[region] == 1 then fair_regionBiasKind[region] = nil end
		end
	end
	fair_warmStarts = {cold = #cold, kept = 0, moved = moved, warmed = warmed};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: cold starts", #cold, "moved", moved, "tiles warmed", warmed);
end
local function FairChooseMajorStarts(asp, biases)
	local coastal = 0;
	for _, b in ipairs(biases) do if b.coast then coastal = coastal + 1 end end
	fair_coastalSpacing = (coastal <= FAIR_COASTAL_SPACING_MAX_CIVS);
	fair_spacing = true;
	fair_lobbyBiases = biases;
	FairChooseMajorStartsInner(asp, biases);
	FairSpreadStarts(asp);	-- 1.9 t24: no two capitals closer than FAIR_MIN_CAPITAL_DIST
	FairStartsOnFreshWater(asp);	-- 1.9 t24: one tile from fresh water -> on it
	FairDryStartsToWater(asp);	-- 1.9.1 t8 (user): fewer inland starts with no fresh water near
	FairBalanceStarts(asp);	-- 1.9.1 t12 (user: "capitals not spread out properly: contested areas and vast empty ones")
	FairWarmStarts(asp, fair_lobbyBiases);	-- 2.2 (user: "horrible pure tundra start")
	fair_spacing = false;
end
FAIR_PULL_KEEP = 0.85;
FAIR_PULL_KEEP_JUNGLE = 0.75;	-- 1.9.1 t14: jungle is rare, so a jungle start may give up a little more of the game's score	-- a moved start keeps at least this share of the game's score
function FairPullToBiasTerrain(asp, region, kind)
	-- 1.9 (user: "Brazil got jungle 0 times in 5 starts"; "not a guarantee, just more
	-- likely"): the game looks at a region's middle first, so jungle (rare, ~7 % of land)
	-- near the region's edge is never tried. A start with fewer than 3 tiles of its civ's
	-- wanted terrain within 2 looks over the whole region for a site with 3+, as good as
	-- the game's pick (FAIR_PULL_KEEP of its score) and keeping every spacing rule.
	-- None found: the start stays.
	local old = asp.startingPlots[region];
	if old == nil or old[1] == nil then return end
	if FairBiasTiles(old[1], old[2])[kind] >= 3 then return end
	local W, H = Map.GetGridSize();
	local oldPlot = Map.GetPlot(old[1], old[2]);
	local coastal = oldPlot:IsCoastalLand();
	local oldScore = FairGameEvaluateCandidate(asp, old[2] * W + old[1] + 1, asp.regionTypes[region]);
	local data = asp.regionData[region];
	local best, bestValue, bestScore = nil, -1, 0;
	for dy = 0, data[4] - 1 do
		for dx = 0, data[3] - 1 do
			local q = Map.GetPlot((data[1] + dx) % W, data[2] + dy);
			if q ~= nil and not q:IsWater() and not q:IsMountain() and q:IsCoastalLand() == coastal
				and q:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW and q:GetFeatureType() ~= FeatureTypes.FEATURE_ICE then
				local n = FairBiasTiles(q:GetX(), q:GetY())[kind];
				if n >= 3 then
					local ok = true;
					for r2, sp in pairs(asp.startingPlots) do
						if r2 ~= region and sp[1] ~= nil then
							local d = Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]);
							if d < FAIR_MIN_CAPITAL_DIST then ok = false; break end
							if fair_coastalSpacing ~= false and coastal and d < FAIR_MIN_COASTAL_DIST and Map.GetPlot(sp[1], sp[2]):IsCoastalLand() then ok = false; break end
						end
					end
					if ok then
						local land = 0;
						for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, 3)) do if not o:IsWater() then land = land + 1 end end
						ok = land >= FAIR_START_MIN_LAND;
					end
					if ok then
						local score = FairGameEvaluateCandidate(asp, q:GetY() * W + q:GetX() + 1, asp.regionTypes[region]);
						if score >= oldScore * (kind == 2 and FAIR_PULL_KEEP_JUNGLE or FAIR_PULL_KEEP) then
							local value = score + 6 * math.min(4, n);
							if value > bestValue then best, bestValue, bestScore = q, value, score end
						end
					end
				end
			end
		end
	end
	if best == nil then return end
	asp.startingPlots[region] = {best:GetX(), best:GetY(), bestScore};
	asp:PlaceImpactAndRipples(best:GetX(), best:GetY());
	fair_pulled = (fair_pulled or 0) + 1;
	print("BitMoreFairPangea: start pulled to its bias terrain, region", region, "kind", kind, "from", old[1], old[2], "to", best:GetX(), best:GetY());
end
function FairChooseMajorStartsInner(asp, biases)
	fair_regionBiasKind = {};
	if #biases == 0 then return asp:ChooseLocations() end
	local shores, preferred = 0, {};
	for _, bias in ipairs(biases) do
		if bias.coast then shores = shores + 1 end
		for _, kind in ipairs(bias.prefer) do preferred[kind] = true end
	end
	local targets, pending = {}, {};
	local findNormal, evaluate = asp.FindStart, asp.EvaluateCandidatePlot;
	local W = Map.GetGridSize();
	for i = 1, asp.iNumCivs do pending[i] = true end

	-- Pick distinct regions with the best supply of each requested biome. The
	-- site's normal fertility and spacing checks still decide which tiles qualify.
	-- 1.8 t5 (user): at least one coastal capital every game, coast bias or not
	if shores < 1 then shores = 1 end
	local function plan()
		local ranked = {};
		for i, counts in ipairs(asp.regionTerrainCounts) do
			if counts[22] >= 3 then ranked[#ranked+1] = i end
		end
		table.sort(ranked, function(a,b)
			local pa, pb = preferred[asp.regionTypes[a]], preferred[asp.regionTypes[b]];
			if pa ~= pb then return not pa end
			local ca, cb = asp.regionTerrainCounts[a][22], asp.regionTerrainCounts[b][22];
			if ca ~= cb then return ca > cb end
			return a < b;
		end);
		for i = 1, math.min(shores,#ranked) do targets[ranked[i]] = "coast" end
		for _, bias in ipairs(biases) do
			if not bias.coast then
				local best, kind, score = nil, nil, 0;
				for i, counts in ipairs(asp.regionTerrainCounts) do
					if not targets[i] then
						for _, k in ipairs(bias.prefer) do
							local column = FairBiasColumn[k];
							if column and counts[column] > 0 then
								local fit = counts[column] / math.max(1, counts[2]);
								if asp.regionTypes[i] == k then fit = fit + 1 end
								if fit > score then best, kind, score = i, k, fit end
							end
						end
					end
				end
				if best then targets[best] = kind end
			end
		end
	end

	local planned = false;
	local function choose(self, region)
		if not planned then plan(); planned = true end
		pending[region] = nil;
		local reserved = 0;
		for i = 1, self.iNumCivs do
			if pending[i] and targets[i] == "coast" then reserved = reserved + 1 end
		end
		local wantCoast = shores > 0 and self.regionTerrainCounts[region][22] >= 3
			and (targets[region] == "coast" or reserved < shores);
		local kind = targets[region];
		fair_regionBiasKind = fair_regionBiasKind or {};
		if type(kind) == "number" and not wantCoast then fair_regionBiasKind[region] = kind end
		if type(kind) == "number" and not wantCoast then
			self.EvaluateCandidatePlot = function(db, index, regionType)
				local score, eligible = evaluate(db, index, regionType);
				local x, y = (index-1) % W, math.floor((index-1)/W);
				local n = FairBiasTiles(x,y)[kind];
				return score + 4 * math.min(3,n), eligible;
			end
		end
		-- The native coastal finder can itself fall back to FindStart.
		self.FindStart = findNormal;
		local find = wantCoast and self.FindCoastalStart or findNormal;
		local success, forced = find(self, region);
		self.FindStart, self.EvaluateCandidatePlot = choose, evaluate;
		if type(kind) == "number" and not wantCoast then FairPullToBiasTerrain(self, region, kind) end
		local start = self.startingPlots[region];
		if start and self.plotDataIsCoastal[start[2]*W+start[1]+1] then
			shores = math.max(0, shores-1);
		end
		return success, forced;
	end
	asp.FindStart = choose;
	asp:ChooseLocations();
	asp.FindStart = findNormal;
	if shores > 0 then print("BitMoreFairPangea: coastal seats unavailable", shores) end
end

-- Resolve mismatches between the region label and the capital's actual tiles.
-- An exchange must improve one civ without worsening the other's bias. Keep team
-- locations and all normalized starting sites. Stop rewarding terrain at three tiles.
FAIR_REGION_TYPE_MIN = 2;	-- 1.9.1 t16: tiles of a preferred terrain within 2 of the start that make the region that type
function FairRegionTypesFromBiases(asp, biases)
	-- 1.9.1 t16 (user: "jungle bias getting salt ... who gets what regionals should be the same as
	-- on Pangaea"): the game gives a civ with a terrain bias a region of that type, and the region's
	-- luxury comes from its type (jungle -> cocoa, citrus, spices ...). This map pulls starts onto
	-- the bias terrain inside regions of another type, so the region type is set to the civ's
	-- first preferred terrain it really starts on (FAIR_REGION_TYPE_MIN+ tiles within 2). Then the
	-- game's own luxury roles pick for it, as on Pangaea.
	local changed = 0;
	for _, bias in ipairs(biases or {}) do
		if not bias.coast and not bias.river and #(bias.prefer or {}) > 0 then
			local sp = Players[bias.id]:GetStartingPlot();
			if sp ~= nil then
				for region, st in pairs(asp.startingPlots) do
					if st[1] == sp:GetX() and st[2] == sp:GetY() then
						local tiles = FairBiasTiles(st[1], st[2]);
						local isPreferred = false;
						for _, k in ipairs(bias.prefer) do if asp.regionTypes[region] == k then isPreferred = true end end
						if not isPreferred then
							for _, k in ipairs(bias.prefer) do
								if (tiles[k] or 0) >= FAIR_REGION_TYPE_MIN then
									print("BitMoreFairPangea: region", region, "type", asp.regionTypes[region], "->", k, "(its civ's start bias)");
									asp.regionTypes[region] = k; changed = changed + 1; break;
								end
							end
						end
					end
				end
			end
		end
	end
	print("BitMoreFairPangea: region types set from start biases", changed);
end
FAIR_OCEAN_MOVE_RANGE = 8;	-- 1.9.1 t17: how far a coastal civ's start may move to reach the ocean
function FairOceanCoast(p)
	-- next to the open ocean: a water area at least half as big as the biggest one (inland seas
	-- and lakes do not count)
	if fair_oceanMin == nil then
		local big = Map.FindBiggestArea(true);
		fair_oceanMin = big and math.floor(big:GetNumTiles() / 2) or 999999;
	end
	if p == nil or p:IsWater() then return false end
	for d = 0, 5 do
		local q = Map.PlotDirection(p:GetX(), p:GetY(), d);
		if q ~= nil and q:IsWater() and not q:IsLake() and q:Area() ~= nil and q:Area():GetNumTiles() >= fair_oceanMin then return true end
	end
	return false;
end
FAIR_OCEAN_KEEP = 0.75;	-- 1.9.1 t17: a coastal start moved to the ocean keeps this share of the game's score
function FairSwapKeepsBias(other, from, to)
	-- the other civ's own bias is as well served at "to" as at "from" (river, preferred and avoided terrain)
	if other.river and from:IsRiver() and not to:IsRiver() then return false end
	local a, b = FairBiasTiles(from:GetX(), from:GetY()), FairBiasTiles(to:GetX(), to:GetY());
	for _, k in ipairs(other.prefer or {}) do if math.min(3, b[k] or 0) < math.min(3, a[k] or 0) then return false end end
	for _, k in ipairs(other.avoid or {}) do if (b[k] or 0) > (a[k] or 0) + 1 then return false end end
	return true;
end
FAIR_COLD_LATITUDE = 0.5;	-- 1.9.1 t18: a start this far toward a pole counts as cold (the tundra begins at FAIR_TUNDRA_LATITUDE)
function FairColdStart(x, y)
	-- 1.9.1 t18: a start in or by the tundra: 3+ tundra / snow tiles within 2, or FAIR_COLD_LATITUDE+ toward a pole
	local W, H = Map.GetGridSize();
	local lat = math.abs(y - (H - 1) / 2) / ((H - 1) / 2);
	if lat >= FAIR_COLD_LATITUDE then return true end
	local n = 0;
	for _, p in ipairs(FairPlotsInRings(x, y, 1, 2)) do
		local t = p:GetTerrainType();
		if not p:IsWater() and (t == TerrainTypes.TERRAIN_TUNDRA or t == TerrainTypes.TERRAIN_SNOW) then n = n + 1 end
	end
	return n >= 3;
end
function FairJungleCivsWarm(asp, biases)
	-- 1.9.1 t18 (user: "aztec spawning in tundra with a jungle tile next to capital"): a civ with a
	-- jungle bias on a cold start swaps starts with another civ on a warm start whose own bias is
	-- as well served on the cold one (FairSwapKeepsBias; same coast status, same team in team
	-- games): the warm start with the most jungle, then grassland / plains, wins. None: it stays,
	-- and no jungle is grown there.
	local swapped, stuck = 0, 0;
	for _, bias in ipairs(biases or {}) do
		local jungle = false;
		for _, k in ipairs(bias.prefer or {}) do if k == 2 then jungle = true end end
		local sp = jungle and Players[bias.id]:GetStartingPlot() or nil;
		if sp ~= nil and FairColdStart(sp:GetX(), sp:GetY()) then
			local best, bestValue = nil, -1;
			for pass = 1, 2 do	-- pass 2: the other civ's bias may suffer (a jungle civ in the tundra is worse)
			if best == nil then
			for _, other in ipairs(biases) do
				local op = Players[other.id]:GetStartingPlot();
				local otherJungle = false;
				for _, k in ipairs(other.prefer or {}) do if k == 2 then otherJungle = true end end
				if other.id ~= bias.id and op ~= nil and not otherJungle and not FairColdStart(op:GetX(), op:GetY())
					and (not asp.bTeamGame or other.team == bias.team)
					and (not bias.coast or FairOceanCoast(op)) and (not other.coast or FairOceanCoast(sp))
					and (pass == 2 or FairSwapKeepsBias(other, op, sp)) then
					local t = FairBiasTiles(op:GetX(), op:GetY());
					local value = 10 * t[2] + t[7] + t[6];
					if value > bestValue then best, bestValue = other, value end
				end
			end
			end
			end
			if best ~= nil then
				local op = Players[best.id]:GetStartingPlot();
				Players[bias.id]:SetStartingPlot(op);
				Players[best.id]:SetStartingPlot(sp);
				swapped = swapped + 1;
				print("BitMoreFairPangea: jungle civ swapped off a cold start", bias.id, "<->", best.id);
			else
				stuck = stuck + 1;
			end
		end
	end
	print("BitMoreFairPangea: jungle civs off cold starts: swapped", swapped, "no swap", stuck);
end
function FairCoastCivsOnOcean(asp, biases)
	-- 1.9.1 t17 (user: "coastal bias spawning on lake"): the game counts an inland sea as coast, so a
	-- coastal civ could start by water it can never sail out of. A coastal civ not next to the ocean
	-- first swaps starts with a civ that has no start bias at all and stands on the ocean (same team
	-- in team games); else its start moves up to FAIR_OCEAN_MOVE_RANGE tiles to an ocean-coast tile
	-- that keeps the spacing rules, room (FAIR_START_MIN_LAND land within 3) and FAIR_PULL_KEEP of
	-- the game's score. Neither: it stays.
	fair_oceanMin = nil;
	local W, H = Map.GetGridSize();
	local function RegionOf(sp)
		for region, st in pairs(asp.startingPlots) do if st[1] == sp:GetX() and st[2] == sp:GetY() then return region end end
	end
	local swapped, moved, stuck = 0, 0, 0;
	for _, bias in ipairs(biases or {}) do
		local sp = bias.coast and Players[bias.id]:GetStartingPlot() or nil;
		if sp ~= nil and not FairOceanCoast(sp) then
			local region = RegionOf(sp);
			local done = false;
			for _, other in ipairs(biases) do
				local op = Players[other.id]:GetStartingPlot();
				if not done and other.id ~= bias.id and not other.coast and (not asp.bTeamGame or other.team == bias.team) and op ~= nil and FairOceanCoast(op)
					and FairSwapKeepsBias(other, op, sp) then
					Players[bias.id]:SetStartingPlot(op);
					Players[other.id]:SetStartingPlot(sp);
					swapped = swapped + 1; done = true;
					print("BitMoreFairPangea: coastal civ swapped onto the ocean", bias.id, "<->", other.id);
				end
			end
			if not done and region ~= nil then
				local oldScore = FairGameEvaluateCandidate(asp, sp:GetY() * W + sp:GetX() + 1, asp.regionTypes[region]);
				local best, bestKey, bestScore = nil, nil, 0;
				for _, q in ipairs(FairPlotsInRings(sp:GetX(), sp:GetY(), 1, FAIR_OCEAN_MOVE_RANGE)) do
					if not q:IsWater() and not q:IsMountain() and q:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW
						and q:GetFeatureType() ~= FeatureTypes.FEATURE_ICE and not q:IsStartingPlot() and FairOceanCoast(q) then
						local ok = true;
						for r2, st in pairs(asp.startingPlots) do
							if r2 ~= region and st[1] ~= nil and Map.PlotDistance(q:GetX(), q:GetY(), st[1], st[2]) < FAIR_MIN_CAPITAL_DIST then ok = false; break end
						end
						if ok then
							local land = 0;
							for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, 3)) do if not o:IsWater() then land = land + 1 end end
							ok = land >= FAIR_START_MIN_LAND;
						end
						if ok then
							local score = FairGameEvaluateCandidate(asp, q:GetY() * W + q:GetX() + 1, asp.regionTypes[region]);
							if score >= oldScore * FAIR_OCEAN_KEEP then
								local key = Map.PlotDistance(sp:GetX(), sp:GetY(), q:GetX(), q:GetY()) * 1000 - score / 1000;
								if bestKey == nil or key < bestKey then best, bestKey, bestScore = q, key, score end
							end
						end
					end
				end
				if best ~= nil then
					asp.startingPlots[region] = {best:GetX(), best:GetY(), bestScore};
					Players[bias.id]:SetStartingPlot(best);
					asp:PlaceImpactAndRipples(best:GetX(), best:GetY());
					moved = moved + 1;
					print("BitMoreFairPangea: coastal civ moved onto the ocean", bias.id, "from", sp:GetX(), sp:GetY(), "to", best:GetX(), best:GetY());
				else
					stuck = stuck + 1;
				end
			end
		end
	end
	fair_coastOcean = {swapped = swapped, moved = moved, stuck = stuck};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: coastal civs onto the ocean: swapped", swapped, "moved", moved, "no tile", stuck);
end
local function FairRefineBiasAssignment(asp, biases)
	if #biases == 0 then return end
	local sites, scores, assigned = {}, {}, {};
	for i, start in ipairs(asp.startingPlots) do
		local x,y = start[1],start[2];
		fair_oceanMin = nil;
		sites[i] = {plot=Map.GetPlot(x,y), coast=FairOceanCoast(Map.GetPlot(x,y)), tiles=FairBiasTiles(x,y)};	-- 1.9.1 t17: the ocean, not an inland sea
	end
	for i, bias in ipairs(biases) do
		scores[i] = {};
		local current = Players[bias.id]:GetStartingPlot();
		for j, site in ipairs(sites) do
			local plot, value = site.plot, 0;
			if plot:GetX()==current:GetX() and plot:GetY()==current:GetY() then assigned[i]=j end
			if bias.coast then value = site.coast and 100 or 0
			elseif bias.river then value = plot:IsRiver() and 100 or 0
			elseif #bias.prefer > 0 then
				for _, k in ipairs(bias.prefer) do
					local n = math.min(3,site.tiles[k] or 0);
					value = math.max(value, 3*n + (asp.regionTypes[j]==k and 2 or 0));
				end
			else
				for _, k in ipairs(bias.avoid) do
					value = value - math.min(3,site.tiles[k] or 0) - (asp.regionTypes[j]==k and 4 or 0);
				end
			end
			scores[i][j] = value;
		end
		if not assigned[i] then return end
	end
	local changed;
	repeat
		changed = false;
		for i = 1,#biases-1 do
			for j = i+1,#biases do
				if not asp.bTeamGame or biases[i].team==biases[j].team then
					local a,b = assigned[i],assigned[j];
					local da = scores[i][b]-scores[i][a];
					local db = scores[j][a]-scores[j][b];
					if da>=0 and db>=0 and da+db>0 then
						assigned[i],assigned[j] = b,a;
						changed = true;
					end
				end
			end
		end
	until not changed
	for i,bias in ipairs(biases) do
		local player,plot = Players[bias.id],sites[assigned[i]].plot;
		local current = player:GetStartingPlot();
		if current:GetX()~=plot:GetX() or current:GetY()~=plot:GetY() then player:SetStartingPlot(plot) end
	end
end

------------------------------------------------------------------------------
-- KEK Mod: keep every civ's regional luxury (the type this map gave its region, not another luxury that may lie
-- near the capital) in the player's script data as "KEKLUX:RESOURCE_X". It is saved with the game, so the game stats
-- read it instead of guessing it from the tiles. Nothing on the map changes; harmless without KEK Mod.
------------------------------------------------------------------------------
function KekRecordRegionalLuxuries(asp)
	if asp == nil or asp.region_luxury_assignment == nil then return end
	for player_ID = 0, GameDefines.MAX_MAJOR_CIVS - 1 do
		local player = Players[player_ID];
		local plot = player and player:GetStartingPlot();
		if plot then
			-- by start plot: start biases and teams can swap civs between regions
			local found = false;
			for region, start in pairs(asp.startingPlots) do
				if start[1] == plot:GetX() and start[2] == plot:GetY() then
					-- mirror maps: region mirror_k + r is the east twin of west region r and has the same luxury
					if asp.mirror_k ~= nil and region > asp.mirror_k then region = region - asp.mirror_k end
					local res = asp.region_luxury_assignment[region];
					local info = res and GameInfo.Resources[res];
					if info then
						player:SetScriptData("KEKLUX:" .. info.Type);
						print("KEK regional luxury: player", player_ID, "region", region, info.Type);
						found = true;
					end
					break
				end
			end
			if not found then print("KEK regional luxury: player", player_ID, "NOT FOUND") end
		end
	end
end
------------------------------------------------------------------------------
function StartPlotSystem()
	-- Get Resources setting input by user.
	local res = Map.GetCustomOption(5)
	if res == 6 then
		res = 1 + Map.Rand(3, "Random Resources Option - Lua");
	end

	print("Creating start plot database.");
	local start_plot_database = AssignStartingPlots.Create()
	fair_startPlotDatabase = start_plot_database;
	
	print("Dividing the map in to Regions.");
	-- Regional Division Method 1: Biggest Landmass
	local args = {
		method = 1,
		resources = res,
		};
	start_plot_database:GenerateRegions(args)

	print("Choosing start locations for civilizations.");
	-- 1.9 t24 (user: "randomize the slots so slot order can't be abused"): the game and
	-- this map hand out start-bias picks in player-list order (= lobby slot); a seeded
	-- shuffle (Map.Rand, same on every PC) makes that order random.
	start_plot_database.player_ID_list = FairShuffled(start_plot_database.player_ID_list);
	local biases = FairLobbyBiases(start_plot_database);
	FairChooseMajorStarts(start_plot_database, biases);
	
	print("Normalizing start locations and assigning them to Players.");
	start_plot_database:BalanceAndAssign()
	FairRefineBiasAssignment(start_plot_database, biases);
	FairCoastCivsOnOcean(start_plot_database, biases);	-- 1.9.1 t17 (user: "coastal bias spawning on lake")
	FairJungleCivsWarm(start_plot_database, biases);	-- 1.9.1 t18 (user: "aztec spawning in tundra")
	FairJungleAtJungleCivs(biases);	-- 1.9.1 t14 (user: "jungle spawn bias doesn't seem strong enough ... increase map jungle if need be")
	FairRegionTypesFromBiases(start_plot_database, biases);	-- 1.9.1 t16 (user: "jungle bias getting salt"): regional luxuries by the civ's bias, as on Pangaea
	FairCarveBetween(start_plot_database);
	FairOpenFronts(start_plot_database);	-- 1.9.1 t16 (user): no capital walled in by mountains toward its neighbours
	FairNoSeaMountains();	-- 1.9 t23: no mountain on the sea coast
	FairCapitalSnow(start_plot_database);	-- 1.9 t22: no snow within 3 of a capital	-- 1.9 t20: less land, the capitals already placed

	print("Placing Natural Wonders.");
	start_plot_database:PlaceNaturalWonders()
	FairWidenNecks();	-- 1.9 t25: no passage under 3 tiles wide between parts of the continent

	print("Placing Resources and City States.");
	start_plot_database:PlaceResourcesAndCityStates()
	CSQ_Run(CSQ_Level(), nil);	-- city states: max 1 luxury + quality option
	-- 1.7: the best starts capped (after everything else is placed).
	fair_capLog = {};
	for region_number = 1, start_plot_database.iNumCivs do
		FairCapStart(start_plot_database, region_number);
	end
	FairCapRegionalLuxuries(start_plot_database);
	FairTopUpRegionalLuxuries(start_plot_database);	-- 1.9 t24
	FairRegionalAwayFromOthers(start_plot_database);	-- 1.9.1 t7 (user): no regional within 7 tiles of another player's capital
	FairTopUpRegionalLuxuries(start_plot_database);	-- refill what had no tile (same rule)
	FairCityStateLuxury(start_plot_database);	-- 1.9 t18: every city state has a luxury
	FairCityStateLuxNear(start_plot_database);	-- 1.9.1 t5 (user): a city state's luxuries at most 2 tiles away
	FairRegionalNearOwner(start_plot_database);	-- 1.9.1 t14 (user: "Brazil regional far away from cap")
	FairSpreadSeaLuxuries(start_plot_database);	-- 1.9.1 t14 (user: "coastal regionals get clumped up a lot")
	FairInlandSeaLux(start_plot_database);	-- 2.2 (user: "coastal luxes with inland spawn")
	FairCapitalLuxFloor(start_plot_database);	-- 1.9.1 t11 (user: "capitals weak, only 1 lux near")
	FairCityStateOneLux(start_plot_database);	-- 1.9.1 t15 (user: "why does this cs have 3 luxes"): only its own luxury near a city state
	FairTrimBonusDensity(start_plot_database);	-- 1.9 t24: bonus resources per land tile like the game
	FairCapitalBonus(start_plot_database);	-- 1.9.1 t11 (user): every capital a bonus resource that is not Sheep
	FairSparseResources(start_plot_database);	-- 1.9.1 t11 (user: "up the resource count in areas that have limited resources")
	FairNoHillStone(start_plot_database);	-- 1.9.1 t16 (user): never Stone on a hill
	FairBreakOpen(start_plot_database);
	FairCleanHillFeatures(start_plot_database);
	FairPlantationTiles();	-- 1.9.1 t11 (user): no plantation luxury on flat desert or marsh
	FairBreakFlatDesert();
	FairJungleOnPlains();	-- 1.9.1 t19 (user): never grassland jungle
	FairCapitalGrowTile(start_plot_database);	-- 1.9.1 t17 (user): every capital has a 2-food tile next to it
	FairCleanStartTiles(start_plot_database);	-- 1.9.1 t13 (user: "never have oasis on settler tile"), last	-- 1.9.1 t6 (user): never more than 3 bare flat desert tiles connected	-- 1.9 t25: no marsh / flood plains / oasis on hills or starts	-- 1.9 t17 (user): no vast open river / hill / flat areas (after resources)	-- 1.9 t8 (user: "9 silver"): at most 6 per owning player on small maps

	KekRecordRegionalLuxuries(start_plot_database);
end
------------------------------------------------------------------------------
-- 1.7 (user): city states spread more evenly. The game always takes a coastal
-- site when its search section has one, and searches each region from the rim
-- inward. Here half the time an inland site is tried first, and a city state
-- often skips the outer 1-2 sections, so more of them sit inland and nearer the middle.
-- 1.9.1 t9 (user: "coast line should always be clear from mountains or wonders, except
-- rock of gibraltar"): a land tile next to the sea is never a candidate for a natural wonder.
local FairGameCanBeNW = AssignStartingPlots.CanBeThisNaturalWonderType;
function AssignStartingPlots:CanBeThisNaturalWonderType(x, y, wn, rn)
	local list = self.eligibility_lists and self.eligibility_lists[wn];
	local before = list and #list or 0;
	FairGameCanBeNW(self, x, y, wn, rn);
	list = self.eligibility_lists and self.eligibility_lists[wn];
	if list ~= nil and #list > before and self.wonder_list[wn] ~= "FEATURE_GIBRALTAR" then
		local plot = Map.GetPlot(x, y);
		if plot ~= nil and not plot:IsWater() and plot:IsCoastalLand() then
			table.remove(list);
			fair_nwCoastSkipped = (fair_nwCoastSkipped or 0) + 1;
		end
	end
end
-- 1.9.1 t12 (user: "increase the min distance on cs next to capital by 2"): the game keeps
-- city states out of rings 1-6 around a start; this map also blocks rings 7-8.
FAIR_CS_CAPITAL_RING = 8;
-- 1.9.1 t13: no longer blocked during placement (that pushed city states onto 1-tile islands);
-- FairCityStatesAwayFromCapitals moves them afterwards, on their own landmass.
local FairGamePlaceCityState = AssignStartingPlots.PlaceCityState;
FAIR_CS_INLAND_MIN = 5;	-- 1.8 (user): an inland city state sits at least this many tiles from the sea
function FairSaltDistance()
	-- tiles to the nearest salt water (lakes do not count), computed once
	if fair_saltDist ~= nil then return fair_saltDist end
	local W, H = Map.GetGridSize();
	local dist, queue = {}, {};
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if p:IsWater() and not p:IsLake() then dist[i] = 0; queue[#queue + 1] = i end
	end
	local k = 1;
	while k <= #queue do
		local i = queue[k]; k = k + 1;
		for _, j in ipairs(FairHexNeighbours(i, W, H)) do
			if dist[j] == nil then dist[j] = dist[i] + 1; queue[#queue + 1] = j end
		end
	end
	fair_saltDist = dist;
	return dist;
end
function AssignStartingPlots:PlaceCityState(coastal, inland, check_proximity, check_collision)
	-- 1.9 t10 (user: "let city states spawn like vanilla"): the game's own placement again
	return FairGamePlaceCityState(self, coastal, inland, check_proximity, check_collision);
end
local FairGameNextSection = AssignStartingPlots.ObtainNextSectionInRegion;
function AssignStartingPlots:ObtainNextSectionInRegion(...)
	local a, b, c, d, e, f, middle = FairGameNextSection(self, ...);
	if (fair_csSkip or 0) > 0 and not middle then
		fair_csSkip = fair_csSkip - 1;
		return {}, {}, c, d, e, f, middle;
	end
	return a, b, c, d, e, f, middle;
end
-- 1.9 t6 (user): no city states on islands: those the game gives to landmasses
-- without a player go to the regions instead.
local FairGameAssignCS = AssignStartingPlots.AssignCityStatesToRegionsOrToUninhabited;
function AssignStartingPlots:AssignCityStatesToRegionsOrToUninhabited(...)
	FairGameAssignCS(self, ...);
	if true then return end	-- 1.9 t11 (user): city states may go on islands again, as in the game
	if (self.iNumCityStatesUninhabited or 0) == 0 then return end
	local region = 1 + Map.Rand(self.iNumCivs, "BitMoreFairPangea - island CS to region");
	for cs = 1, self.iNumCityStates do
		if self.city_state_region_assignments[cs] == -1 then
			self.city_state_region_assignments[cs] = region;
			region = region % self.iNumCivs + 1;
		end
	end
	self.iNumCityStatesUninhabited = 0;
	self.uninhabited_areas_coastal_plots, self.uninhabited_areas_inland_plots = {}, {};
end
local FairGamePlaceCSInRegion = AssignStartingPlots.PlaceCityStateInRegion;
function AssignStartingPlots:PlaceCityStateInRegion(cs, region)
	-- 1.9 t10: the game's own search (no skipped rim sections)
	fair_csSkip = 0;
	FairGamePlaceCSInRegion(self, cs, region);
end
------------------------------------------------------------------------------
-- 1.7 (user): cap the best starts, keep the variety. Within 3 tiles of a capital:
-- food bonus at most 4 (a capital on fresh water counts that as 1.5 of them; no
-- fresh water within 2 tiles allows 1 more); Wheat / Bananas / Deer (granary)
-- at most 3 within 4 tiles; at most 2 of the region's luxury + 1 other luxury.
-- Only removes, never adds; the furthest go first.
function FairCityStateLuxury(asp)
	-- 1.9 t18 (user: "why this cs spawn no lux"): a city state with no luxury within
	-- 3 tiles (the game's placement found no tile, mostly in the cold rows) gets one of
	-- the game's city-state luxury types on a free tile that suits it, nearest ring first.
	-- the game's city-state types first, then any other non-regional luxury already on
	-- the map (cold rows: Furs, Whales...); sea luxuries on free coast tiles too.
	FairLoadResourceRules();
	local W, H = Map.GetGridSize();
	local regional, onMap, seen = {}, {}, {};
	for _, res in pairs(asp.region_luxury_assignment or {}) do regional[res] = true end
	for i = 0, W * H - 1 do
		local res = Map.GetPlotByIndex(i):GetResourceType(-1);
		if res ~= -1 then onMap[res] = true end
	end
	local csTypes = FairShuffled(asp.resourceIDs_assigned_to_cs or {});
	local others = {};
	for _, t in ipairs(csTypes) do seen[t] = true end
	for row in GameInfo.Resources() do
		if row.ResourceUsage == 2 and onMap[row.ID] and not regional[row.ID] and not seen[row.ID] then others[#others + 1] = row.ID end
	end
	others = FairShuffled(others);
	local function Fits(q, t)
		if q:IsWater() then
			local rules = fair_resourceRules[t];
			return rules ~= nil and not q:IsLake() and q:GetFeatureType() == FeatureTypes.NO_FEATURE and rules.terrain[q:GetTerrainType()] == true;
		end
		return FairResourceFits(q, t, true);
	end
	local added, failed = 0, 0;
	for _, c in pairs(asp.cityStatePlots or {}) do
		local x, y = c[1], c[2];
		if x ~= nil and y ~= nil and Map.GetPlot(x, y) ~= nil then
			local has = false;
			for _, q in ipairs(FairPlotsInRings(x, y, 1, 3)) do
				local res = q:GetResourceType(-1);
				if res ~= -1 and GameInfo.Resources[res] ~= nil and GameInfo.Resources[res].ResourceUsage == 2 then has = true; break end
			end
			if not has then
				local done = false;
				for _, order in ipairs({csTypes, others}) do
				if done then break end
				for ring = 1, 3 do
					local spots = {};
					for _, q in ipairs(FairPlotsInRings(x, y, ring, ring)) do
						if FairFreeTile(q) then spots[#spots + 1] = q end
					end
					for _, q in ipairs(FairShuffled(spots)) do
						for _, t in ipairs(order) do
							if Fits(q, t) then q:SetResourceType(t, 1); done = true; break end
						end
						if done then break end
					end
					if done then break end
				end
				end
				if done then added = added + 1 else failed = failed + 1 end
			end
		end
	end
	print("BitMoreFairPangea: city states given a luxury", added, "no tile fits", failed);
end
FAIR_FLAT_DESERT_MAX = 3;	-- 1.9.1 t6 (user: "flat desert into something useful, never more than 3 connected")
FAIR_FLAT_DESERT_TO = {hills = 45, plains = 40};	-- what a broken-up tile becomes (rest: oasis where allowed, else plains)
function FairBreakFlatDesert()
	-- Flat desert = desert, flat, no feature (with or without a resource). Every connected
	-- area of it bigger than FAIR_FLAT_DESERT_MAX loses empty tiles, the one with most
	-- flat desert neighbours first: on a river -> flood plains; else hills (not beside 2+ desert
	-- hills, no strips), plains, or an oasis (none beside water, a river or another oasis).
	local W, H = Map.GetGridSize();
	local T, F = TerrainTypes, FeatureTypes;
	local function Flat(i)	-- flat desert, resource or not (a desert full of Oil still looks empty)
		local p = Map.GetPlotByIndex(i);
		return p:GetTerrainType() == T.TERRAIN_DESERT and p:GetPlotType() == PlotTypes.PLOT_LAND
			and p:GetFeatureType() == F.NO_FEATURE;
	end
	local function Bare(i) return Flat(i) and Map.GetPlotByIndex(i):GetResourceType(-1) == -1 and not Map.GetPlotByIndex(i):IsStartingPlot() end
	local counts = {flood = 0, hills = 0, plains = 0, oasis = 0};
	local function Fix(i)
		local p = Map.GetPlotByIndex(i);
		if p:IsRiver() then p:SetFeatureType(F.FEATURE_FLOOD_PLAINS, -1); counts.flood = counts.flood + 1; return end
		local desertHills, wet, oasis = 0, false, false;
		for _, j in ipairs(FairHexNeighbours(i, W, H)) do
			local q = Map.GetPlotByIndex(j);
			if q:IsHills() and q:GetTerrainType() == T.TERRAIN_DESERT then desertHills = desertHills + 1 end
			if q:IsWater() or q:IsRiver() then wet = true end
			if q:GetFeatureType() == F.FEATURE_OASIS then oasis = true end
		end
		local roll = Map.Rand(100, "BitMoreFairPangea - flat desert");
		if roll < FAIR_FLAT_DESERT_TO.hills and desertHills < 2 and not p:IsStartingPlot() then
			p:SetPlotType(PlotTypes.PLOT_HILLS, false, true); counts.hills = counts.hills + 1;
		elseif roll >= FAIR_FLAT_DESERT_TO.hills + FAIR_FLAT_DESERT_TO.plains and not wet and not oasis and not p:IsStartingPlot() then
			p:SetFeatureType(F.FEATURE_OASIS, -1); counts.oasis = counts.oasis + 1;
		else
			p:SetTerrainType(T.TERRAIN_PLAINS, false, true); counts.plains = counts.plains + 1;
		end
	end
	for guard = 1, 50 do
		local seen, changed = {}, 0;
		for i0 = 0, W * H - 1 do
			if not seen[i0] and Flat(i0) then
				local area, k = {i0}, 1; seen[i0] = true;
				while k <= #area do
					for _, j in ipairs(FairHexNeighbours(area[k], W, H)) do
						if not seen[j] and Flat(j) then seen[j] = true; area[#area + 1] = j end
					end
					k = k + 1;
				end
				if #area > FAIR_FLAT_DESERT_MAX then
					-- the tile with the most bare desert neighbours (ties: fixed order + dice)
					local best, bestScore = nil, -1;
					for _, i in ipairs(area) do
						if Bare(i) then	-- only empty tiles change; resource tiles stay as they are
							local n = 0;
							for _, j in ipairs(FairHexNeighbours(i, W, H)) do if Flat(j) then n = n + 1 end end
							local score = n * 1000 + Map.Rand(1000, "BitMoreFairPangea - flat desert pick");
							if score > bestScore then best, bestScore = i, score end
						end
					end
					if best ~= nil then Fix(best); changed = changed + 1 end
				end
			end
		end
		if changed == 0 then break end
	end
	fair_flatDesert = counts;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: flat desert broken up: flood plains", counts.flood, "hills", counts.hills, "plains", counts.plains, "oasis", counts.oasis);
end
------------------------------------------------------------------------------
-- 1.9.1 t11 (user, 12-02): capitals with 1 luxury, capitals with only Sheep, empty areas.
local function FairCSPlots(asp)
	local list = {};
	for _, c in pairs(asp.cityStatePlots or {}) do if c[1] ~= nil then list[#list + 1] = c end end
	return list;
end
local function FairNear(list, q, d)
	for _, c in ipairs(list) do if Map.PlotDistance(q:GetX(), q:GetY(), c[1], c[2]) <= d then return true end end
	return false;
end
local function FairIsLux(r) return r ~= -1 and GameInfo.Resources[r] ~= nil and GameInfo.Resources[r].ResourceUsage == 2 end
function FairInlandSeaLux(asp)
	-- 2.2 (user: "coastal luxes with inland spawn"): a sea luxury within 3 of an inland capital
	-- (that capital can never work it) moves along the sea up to 6 tiles, out of every inland
	-- capital's 3 rings; no tile: it is removed. FairCapitalLuxFloor then gives land luxuries.
	FairLoadResourceRules();
	local W, H = Map.GetGridSize();
	local inland = {};
	for _, sp in pairs(asp.startingPlots) do
		if sp[1] ~= nil and not Map.GetPlot(sp[1], sp[2]):IsCoastalLand() then inland[#inland + 1] = sp end
	end
	local function NearInland(q)
		for _, sp in ipairs(inland) do if Map.PlotDistance(q:GetX(), q:GetY(), sp[1], sp[2]) <= 3 then return true end end
		return false;
	end
	local cs = FairCSPlots(asp);
	local moved, removed = 0, 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		local res = p:GetResourceType(-1);
		if p:IsWater() and FairIsLux(res) and NearInland(p) then
			local best, bestD = nil, 999;
			for _, q in ipairs(FairPlotsInRings(p:GetX(), p:GetY(), 1, 6)) do
				if FairFreeTile(q) and FairSeaLuxFits(q, res) and not NearInland(q) and not FairNear(cs, q, 3) then
					local ok = true;
					for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, FAIR_LUX_SPREAD - 1)) do
						if o:GetResourceType(-1) == res and (o:GetY() * W + o:GetX()) ~= i then ok = false; break end
					end
					local d = Map.PlotDistance(p:GetX(), p:GetY(), q:GetX(), q:GetY());
					if ok and d < bestD then best, bestD = q, d end
				end
			end
			local num = math.max(1, p:GetNumResource());
			p:SetResourceType(-1);
			if best ~= nil then best:SetResourceType(res, num); moved = moved + 1 else removed = removed + 1 end
		end
	end
	fair_inlandSeaLux = {moved = moved, removed = removed};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: sea luxuries away from inland capitals: moved", moved, "removed", removed);
end
function FairCapitalLuxFloor(asp)
	-- Every capital gets what the cap allows: FAIR_CAP_REGIONAL_LUX of its region's luxury
	-- and FAIR_CAP_OTHER_LUX other luxury within 3 tiles, so at least 2 within 2 tiles.
	-- New copies go on free tiles that suit them, rings 1-2 first, never within 3 of a city state.
	if asp.region_luxury_assignment == nil then return end
	local W, H = Map.GetGridSize();
	local cs = FairCSPlots(asp);
	local regional, csType = {}, {};
	for _, res in pairs(asp.region_luxury_assignment) do regional[res] = true end
	for _, t in ipairs(asp.resourceIDs_assigned_to_cs or {}) do csType[t] = true end
	local others = {};
	for _, t in ipairs(asp.resourceIDs_assigned_to_random or {}) do if not regional[t] then others[#others + 1] = t end end
	if #others == 0 then
		local onMap = {};
		for i = 0, W * H - 1 do local r = Map.GetPlotByIndex(i):GetResourceType(-1); if FairIsLux(r) then onMap[r] = true end end
		for t in pairs(onMap) do if not regional[t] and not csType[t] then others[#others + 1] = t end end
		table.sort(others);
	end
	local addedReg, addedOther = 0, 0;
	for region, sp in pairs(asp.startingPlots) do
		local res = asp.region_luxury_assignment[region];
		if sp[1] ~= nil then
			local reg, other, near2 = 0, 0, 0;
			for _, q in ipairs(FairPlotsInRings(sp[1], sp[2], 1, 3)) do
				local r = q:GetResourceType(-1);
				if FairIsLux(r) then
					if r == res then reg = reg + 1 else other = other + 1 end
					if Map.PlotDistance(sp[1], sp[2], q:GetX(), q:GetY()) <= 2 then near2 = near2 + 1 end
				end
			end
			local function Put(types)
				-- rings 1-2 while fewer than 2 luxuries sit there, then ring 3
				local rings = near2 < 2 and {{1, 2}, {3, 3}} or {{1, 3}};
				for _, rr in ipairs(rings) do
					local spots = {};
					for _, q in ipairs(FairPlotsInRings(sp[1], sp[2], rr[1], rr[2])) do
						if FairFreeTile(q) and not FairNear(cs, q, 3) then spots[#spots + 1] = q end
					end
					for _, q in ipairs(FairShuffled(spots)) do
						for _, t in ipairs(types) do
							if FairResourceFits(q, t, true) then
								q:SetResourceType(t, 1);
								if Map.PlotDistance(sp[1], sp[2], q:GetX(), q:GetY()) <= 2 then near2 = near2 + 1 end
								return true;
							end
						end
					end
				end
				return false;
			end
			while res ~= nil and reg < FAIR_CAP_REGIONAL_LUX do
				if not Put({res}) then break end
				reg = reg + 1; addedReg = addedReg + 1;
			end
			while other < FAIR_CAP_OTHER_LUX and #others > 0 do
				if not Put(FairShuffled(others)) then break end
				other = other + 1; addedOther = addedOther + 1;
			end
		end
	end
	fair_capLuxAdded = {regional = addedReg, other = addedOther};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: capital luxuries topped up: regional", addedReg, "other", addedOther);
end
FAIR_CAP_BONUS_TYPES = {"RESOURCE_COW", "RESOURCE_WHEAT", "RESOURCE_BANANA", "RESOURCE_DEER", "RESOURCE_BISON", "RESOURCE_STONE"};
function FairCapitalBonus(asp)
	-- A capital with none of these within 2 tiles gets one on a free tile that suits it (ring 3 if 1-2 have none).
	local ids = {};
	for _, t in ipairs(FAIR_CAP_BONUS_TYPES) do local r = GameInfo.Resources[t]; if r ~= nil then ids[#ids + 1] = r.ID end end
	local want = {};
	for _, id in ipairs(ids) do want[id] = true end
	local cs = FairCSPlots(asp);
	local added = 0;
	for _, sp in pairs(asp.startingPlots) do
		if sp[1] ~= nil then
			local has = false;
			for _, q in ipairs(FairPlotsInRings(sp[1], sp[2], 1, 2)) do if want[q:GetResourceType(-1)] then has = true; break end end
			if not has then
				local done = false;
				for _, rr in ipairs({{1, 2}, {3, 3}}) do
					local spots = {};
					for _, q in ipairs(FairPlotsInRings(sp[1], sp[2], rr[1], rr[2])) do
						if FairFreeTile(q) and not FairNear(cs, q, 2) then spots[#spots + 1] = q end
					end
					for _, q in ipairs(FairShuffled(spots)) do
						for _, t in ipairs(FairShuffled(ids)) do
							if FairResourceFits(q, t, true) then q:SetResourceType(t, 1); done = true; break end
						end
						if done then break end
					end
					if done then break end
				end
				if done then added = added + 1 end
			end
		end
	end
	fair_capBonusAdded = added;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: capitals given a bonus resource (not Sheep)", added);
end
FAIR_SPARSE_RANGE = 2;	-- a land tile with no bonus or strategic resource (land or sea) this close is "empty"
FAIR_SPARSE_TYPES = {"RESOURCE_COW", "RESOURCE_WHEAT", "RESOURCE_SHEEP", "RESOURCE_DEER", "RESOURCE_BANANA", "RESOURCE_BISON", "RESOURCE_STONE"};
function FairSparseResources(asp)
	-- While some land (not mountain, snow or ice) has no bonus or strategic resource within
	-- FAIR_SPARSE_RANGE tiles, the most central such tile (most empty neighbours) or a
	-- neighbour gets a bonus resource that suits it. Not next to capitals (their own caps) or
	-- city states.
	local W, H = Map.GetGridSize();
	local ids = {};
	for _, t in ipairs(FAIR_SPARSE_TYPES) do local r = GameInfo.Resources[t]; if r ~= nil then ids[#ids + 1] = r.ID end end
	local cs = FairCSPlots(asp);
	local caps = {};
	for _, sp in pairs(asp.startingPlots) do if sp[1] ~= nil then caps[#caps + 1] = sp end end
	local function Useful(r) return r ~= -1 and GameInfo.Resources[r] ~= nil and GameInfo.Resources[r].ResourceUsage ~= 2 end
	local function Land(p)
		return not p:IsWater() and not p:IsMountain() and p:GetTerrainType() ~= TerrainTypes.TERRAIN_SNOW
			and p:GetFeatureType() ~= FeatureTypes.FEATURE_ICE;
	end
	local tried, added = {}, 0;
	for round = 1, 300 do
		-- distance of every tile to the nearest bonus / strategic resource
		local dist, q, k = {}, {}, 1;
		for i = 0, W * H - 1 do if Useful(Map.GetPlotByIndex(i):GetResourceType(-1)) then dist[i] = 0; q[#q + 1] = i end end
		while k <= #q do
			local i = q[k]; k = k + 1;
			if dist[i] <= FAIR_SPARSE_RANGE then
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do if dist[j] == nil then dist[j] = dist[i] + 1; q[#q + 1] = j end end
			end
		end
		local best, bestScore = nil, -1;
		for i = 0, W * H - 1 do
			local p = Map.GetPlotByIndex(i);
			if not tried[i] and Land(p) and (dist[i] or 99) > FAIR_SPARSE_RANGE then
				local n = 0;
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do
					local o = Map.GetPlotByIndex(j);
					if Land(o) and (dist[j] or 99) > FAIR_SPARSE_RANGE then n = n + 1 end
				end
				local score = n * 1000 + Map.Rand(1000, "BitMoreFairPangea - sparse pick");
				if score > bestScore then best, bestScore = i, score end
			end
		end
		if best == nil then break end
		tried[best] = true;
		local done = false;
		local spots = {Map.GetPlotByIndex(best)};
		for _, j in ipairs(FairShuffled(FairHexNeighbours(best, W, H))) do spots[#spots + 1] = Map.GetPlotByIndex(j) end
		for _, p in ipairs(spots) do
			if FairFreeTile(p) and Land(p) and not FairNear(caps, p, 3) and not FairNear(cs, p, 2) then
				for _, t in ipairs(FairShuffled(ids)) do
					if FairResourceFits(p, t, true) then p:SetResourceType(t, 1); done = true; break end
				end
			end
			if done then break end
		end
		if done then added = added + 1 end
	end
	fair_sparseAdded = added;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: bonus resources added in empty areas", added);
end
function FairPlantationTiles()
	-- A plantation luxury on flat desert (not flood plains / oasis) or marsh moves to the
	-- nearest free tile within 3 that suits it; else its own tile becomes one that suits it
	-- (desert -> plains, marsh -> no marsh, then grassland / plains); else it stays.
	local W, H = Map.GetGridSize();
	local moved, fixed, stuck = 0, 0, 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		local r = p:GetResourceType(-1);
		if r ~= -1 and FairPlantationLux(r) and FairBadPlantationTile(p) then
			local num = math.max(1, p:GetNumResource());
			p:SetResourceType(-1);
			local done = false;
			for ring = 1, 3 do
				local spots = {};
				for _, q in ipairs(FairPlotsInRings(p:GetX(), p:GetY(), ring, ring)) do
					if FairFreeTile(q) and FairResourceFits(q, r, true) then spots[#spots + 1] = q end
				end
				if #spots > 0 then FairShuffled(spots)[1]:SetResourceType(r, num); done = true; moved = moved + 1; break end
			end
			if not done then
				local oldT, oldF = p:GetTerrainType(), p:GetFeatureType();
				if oldF == FeatureTypes.FEATURE_MARSH then p:SetFeatureType(FeatureTypes.NO_FEATURE, -1) end
				for _, t in ipairs({TerrainTypes.TERRAIN_PLAINS, TerrainTypes.TERRAIN_GRASS}) do
					if not FairResourceFits(p, r, true) then p:SetTerrainType(t, false, true) end
				end
				if FairResourceFits(p, r, true) then
					p:SetResourceType(r, num); fixed = fixed + 1;
				else
					-- Sugar and the like (marsh / flood plains only): on a river the tile becomes
					-- desert flood plains; else it gets a luxury that suits it and is nobody's regional.
					p:SetTerrainType(oldT, false, true);
					if oldF ~= FeatureTypes.FEATURE_MARSH then p:SetFeatureType(oldF, -1) end
					local done2 = false;
					if p:IsRiver() then
						p:SetTerrainType(TerrainTypes.TERRAIN_DESERT, false, true);
						p:SetFeatureType(FeatureTypes.FEATURE_FLOOD_PLAINS, -1);
						if FairResourceFits(p, r, true) then p:SetResourceType(r, num); done2 = true end
					end
					if not done2 then
						if p:GetFeatureType() == FeatureTypes.FEATURE_FLOOD_PLAINS and not p:IsRiver() then p:SetFeatureType(FeatureTypes.NO_FEATURE, -1) end
						if p:GetTerrainType() == TerrainTypes.TERRAIN_DESERT and p:IsFlatlands() and p:GetFeatureType() == FeatureTypes.NO_FEATURE then p:SetTerrainType(TerrainTypes.TERRAIN_PLAINS, false, true) end
						local regional = {};
						for _, t in pairs((fair_startPlotDatabase and fair_startPlotDatabase.region_luxury_assignment) or {}) do regional[t] = true end
						local list = {};
						for row in GameInfo.Resources() do if row.ResourceUsage == 2 and not regional[row.ID] and row.ID ~= r then list[#list + 1] = row.ID end end
						for _, t in ipairs(FairShuffled(list)) do
							if FairResourceFits(p, t, true) then p:SetResourceType(t, num); done2 = true; break end
						end
					end
					if done2 then fixed = fixed + 1 else
						p:SetTerrainType(oldT, false, true); p:SetFeatureType(oldF, -1); p:SetResourceType(r, num); stuck = stuck + 1;
					end
				end
			end
		end
	end
	fair_plantationFix = {moved = moved, fixed = fixed, stuck = stuck};	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: plantation luxuries off flat desert / marsh: moved", moved, "tile changed", fixed, "stuck", stuck);
end
FAIR_CS_LUX_RANGE = 2;	-- 1.9.1 t5 (user: "cs have their luxes 2 tiles away from city max")
function FairCityStateLuxNear(asp)
	-- A city state's own luxuries (1, Mercantile 2) 3 tiles away move to a free tile
	-- within FAIR_CS_LUX_RANGE: the same luxury if the tile suits it, else one of the
	-- game's city-state luxury types. A copy within 3 tiles of a capital or within 2
	-- of another city state is theirs and stays; any other extra 3 tiles away goes.
	FairLoadResourceRules();
	local mercantile = GameInfo.MinorCivTraits and GameInfo.MinorCivTraits["MINOR_TRAIT_MERCANTILE"];
	local mercID = mercantile and mercantile.ID or -99;
	local function IsLux(p) local r = p:GetResourceType(-1); return r ~= -1 and GameInfo.Resources[r] ~= nil and GameInfo.Resources[r].ResourceUsage == 2 end
	local function Fits(q, t)
		if q:IsWater() then
			local rules = fair_resourceRules[t];
			return rules ~= nil and not q:IsLake() and q:GetFeatureType() == FeatureTypes.NO_FEATURE and rules.terrain[q:GetTerrainType()] == true;
		end
		return FairResourceFits(q, t, true);
	end
	local caps, cities = {}, {};
	for _, sp in pairs(asp.startingPlots or {}) do if sp[1] ~= nil then caps[#caps + 1] = sp end end
	for id = GameDefines.MAX_MAJOR_CIVS, GameDefines.MAX_CIV_PLAYERS - 1 do
		local pl = Players[id];
		local ok, sp = pcall(function() return pl ~= nil and pl:IsEverAlive() and pl:GetStartingPlot() end);
		if ok and sp then cities[#cities + 1] = {id = id, x = sp:GetX(), y = sp:GetY()} end
	end
	local function Others(p, me)
		for _, c in ipairs(caps) do if Map.PlotDistance(p:GetX(), p:GetY(), c[1], c[2]) <= 3 then return true end end
		for _, c in ipairs(cities) do
			if c ~= me and Map.PlotDistance(p:GetX(), p:GetY(), c.x, c.y) <= FAIR_CS_LUX_RANGE then return true end
		end
		return false;
	end
	local csTypes = asp.resourceIDs_assigned_to_cs or {};
	local moved, failed, removed = 0, 0, 0;
	for _, c in ipairs(cities) do
		local want = (CSQ_Trait(c.id) == mercID) and 2 or 1;
		local near = 0;
		for _, q in ipairs(FairPlotsInRings(c.x, c.y, 1, FAIR_CS_LUX_RANGE)) do if IsLux(q) then near = near + 1 end end
		for _, far in ipairs(FairPlotsInRings(c.x, c.y, FAIR_CS_LUX_RANGE + 1, 3)) do
			if near >= want and IsLux(far) and not Others(far, c) then
				far:SetResourceType(-1); removed = removed + 1;	-- an extra beyond the city state's 1 (Mercantile 2)
			elseif IsLux(far) and not Others(far, c) then
				local t0, num = far:GetResourceType(-1), math.max(1, far:GetNumResource());
				far:SetResourceType(-1);
				local done = false;
				for _, order in ipairs({{t0}, FairShuffled(csTypes)}) do
					if done then break end
					for ring = 1, FAIR_CS_LUX_RANGE do
						local spots = {};
						for _, q in ipairs(FairPlotsInRings(c.x, c.y, ring, ring)) do
							if FairFreeTile(q) and not Others(q, c) then spots[#spots + 1] = q end
						end
						for _, q in ipairs(FairShuffled(spots)) do
							for _, t in ipairs(order) do
								if Fits(q, t) then q:SetResourceType(t, num); done = true; break end
							end
							if done then break end
						end
						if done then break end
					end
				end
				if done then moved = moved + 1; near = near + 1 else far:SetResourceType(t0, num); failed = failed + 1 end
			end
		end
	end
	fair_csLuxMoved, fair_csLuxStuck = moved, failed;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: city-state luxuries moved within " .. FAIR_CS_LUX_RANGE .. " tiles", moved, "no tile fits", failed, "extras 3 tiles away removed", removed);
end
FAIR_REGIONAL_LUX_MAX = 6;	-- 1.9 t8: on small maps a region's luxury appears at most this many times per owning player
function FairCapRegionalLuxuries(asp)
	if Map.GetWorldSize() ~= GameInfo.Worlds.WORLDSIZE_SMALL.ID or asp.region_luxury_assignment == nil then return end
	local W, H = Map.GetGridSize();
	local owners = {};
	for region = 1, asp.iNumCivs do
		local res = asp.region_luxury_assignment[region];
		if res ~= nil and asp.startingPlots[region] ~= nil then
			owners[res] = owners[res] or {};
			table.insert(owners[res], asp.startingPlots[region]);
		end
	end
	local csPlots = {};
	for cs, data in pairs(asp.cityStatePlots or {}) do csPlots[#csPlots + 1] = data end
	local removed, csSwapped = 0, 0;
	for res, caps in pairs(owners) do
		local list = {};
		for i = 0, W * H - 1 do
			local p = Map.GetPlotByIndex(i);
			if p:GetResourceType(-1) == res then
				local x, y = i % W, math.floor(i / W);
				local nearCS = false;
				for _, c in ipairs(csPlots) do if Map.PlotDistance(x, y, c[1], c[2]) <= 2 then nearCS = true end end
				if true then	-- 1.9 t8: every copy counts (city-state ones too; the farthest go first)
					local d = 999;
					for _, c in ipairs(caps) do d = math.min(d, Map.PlotDistance(x, y, c[1], c[2])) end
					list[#list + 1] = {p = p, d = d, i = i};
				end
			end
		end
		local allowed = FAIR_REGIONAL_LUX_MAX * #caps;
		if #list > allowed then
			table.sort(list, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.i < b.i end);
			for k = allowed + 1, #list do
				-- 1.9 t18 (user: "why this cs spawn no lux"): a copy within 3 tiles of a city
				-- state is that city state's luxury; it becomes one of the game's city-state
				-- luxury types (one that fits the tile) instead of being deleted.
				local p = list[k].p;
				local cs = nil;
				for _, c in ipairs(csPlots) do if Map.PlotDistance(p:GetX(), p:GetY(), c[1], c[2]) <= 3 then cs = c end end
				local swapped = false;
				if cs ~= nil then
					local types = FairShuffled(asp.resourceIDs_assigned_to_cs or {});
					local num = math.max(1, p:GetNumResource());
					for _, t in ipairs(types) do
						if FairResourceFits(p, t, true) then p:SetResourceType(t, num); swapped = true; break end
					end
					if not swapped then
						-- the tile suits none: put a city-state type on another free tile of that city state
						p:SetResourceType(-1);
						for _, q in ipairs(FairPlotsInRings(cs[1], cs[2], 1, 3)) do
							if swapped then break end
							if FairFreeTile(q) then
								for _, t in ipairs(types) do
									if FairResourceFits(q, t, true) then q:SetResourceType(t, num); swapped = true; break end
								end
							end
						end
					end
				end
				if swapped then csSwapped = csSwapped + 1 else p:SetResourceType(-1); removed = removed + 1 end
			end
		end
	end
	print("BitMoreFairPangea: regional luxuries over the cap removed", removed, "city-state copies swapped", csSwapped);
end
FAIR_CAP_FOOD = 4;
FAIR_CAP_FRESH_COST = 0;	-- 1.8 (user): no fresh-water hit
FAIR_CAP_GRANARY = 3;
FAIR_LUX_SPREAD = 3;	-- 1.9 t27: moved / added luxury copies at least this far from the same luxury
FAIR_CAP_REGIONAL_LUX = 2;
FAIR_CAP_OTHER_LUX = 1;
FAIR_GRANARY_RES = {"RESOURCE_WHEAT", "RESOURCE_BANANA", "RESOURCE_DEER"};
function FairCapStart(asp, region)
	local data = asp.startingPlots[region];
	if data == nil then return end
	FairLoadResourceKinds();
	local x, y = data[1], data[2];
	local capital = Map.GetPlot(x, y);
	local granary = {};
	for _, t in ipairs(FAIR_GRANARY_RES) do
		local row = GameInfo.Resources[t];
		if row ~= nil then granary[row.ID] = true end
	end
	local function MoveOut(plot)
		-- 1.8 t3 (user: "6 regionals per player, not 5"): a luxury over the cap moves
		-- 4-6 tiles from the capital (nearest ring first); if no tile fits it stays.
		local res, num = plot:GetResourceType(-1), plot:GetNumResource();
		-- 1.9 t27 (user: "all the salt spawned close to the coast"): the moved copy keeps
		-- FAIR_LUX_SPREAD+ tiles from other copies of the same luxury (rings 4-6, then 7-8);
		-- only when nothing fits that, 2 tiles.
		local function Spaced(q, gap)
			for _, o in ipairs(FairPlotsInRings(q:GetX(), q:GetY(), 1, gap - 1)) do
				if o:GetResourceType(-1) == res and not (o:GetX() == plot:GetX() and o:GetY() == plot:GetY()) then return false end
			end
			return true;
		end
		for _, pass in ipairs({{4, 6, FAIR_LUX_SPREAD}, {7, 8, FAIR_LUX_SPREAD}, {4, 6, 2}}) do
			local list = {};
			for _, q in ipairs(FairPlotsInRings(x, y, pass[1], pass[2])) do
				if FairFreeTile(q) and not q:IsWater() and FairResourceFits(q, res, true) and Spaced(q, pass[3]) then list[#list + 1] = q end
			end
			if #list > 0 then
				local q = list[1 + Map.Rand(#list, "BitMoreFairPangea - move luxury")];
				plot:SetResourceType(-1);
				q:SetResourceType(res, math.max(1, num));
				return true;
			end
		end
		return false;
	end
	local function Trim(list, keep, move)
		-- list of {plot, d}; the furthest beyond `keep` are removed (luxuries: moved out)
		if #list <= keep then return 0 end
		for _, e in ipairs(list) do e.r = Map.Rand(1000, "BitMoreFairPangea - cap start") end
		table.sort(list, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.r < b.r end);
		local done = 0;
		for k = keep + 1, #list do
			if move then
				if MoveOut(list[k].plot) then done = done + 1 end
			else
				list[k].plot:SetResourceType(-1);
				done = done + 1;
			end
		end
		return done;
	end
	local function Collect(maxRing, test)
		local list = {};
		for ring = 1, maxRing do
			for _, plot in ipairs(FairPlotsInRings(x, y, ring, ring)) do
				local res = plot:GetResourceType(-1);
				if res ~= -1 and test(res) then list[#list + 1] = {plot = plot, d = ring} end
			end
		end
		return list;
	end
	local log = {region = region, x = x, y = y};
	local deer = GameInfo.Resources["RESOURCE_DEER"];
	local deerID = deer and deer.ID or -2;
	local function GranaryAt(list)
		-- 1.8: Deer on tundra do not count (tundra has little growth otherwise)
		local out = {};
		for _, e in ipairs(list) do
			if not (e.plot:GetResourceType(-1) == deerID and e.plot:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA) then out[#out + 1] = e end
		end
		return out;
	end
	log.granary = Trim(GranaryAt(Collect(4, function(res) return granary[res] end)), FAIR_CAP_GRANARY);
	-- 1.9 t26 (user: "4 granary probably too good, 3 at most without moving"): within the
	-- capital's 3 rings at most 3 Wheat / Bananas / Deer of any kind (tundra Deer too)
	log.granary = log.granary + Trim(Collect(3, function(res) return granary[res] end), FAIR_CAP_GRANARY);
	local freshNear = capital:IsFreshWater();
	if not freshNear then
		for _, plot in ipairs(FairPlotsInRings(x, y, 1, 2)) do
			if plot:IsRiver() or plot:IsLake() or plot:GetFeatureType() == FeatureTypes.FEATURE_OASIS then freshNear = true; break end
		end
	end
	local tundra = false;
	for _, l in ipairs(fair_liftLog or {}) do if l.region == region then tundra = l.tundraStart end end
	local budget = FAIR_CAP_FOOD + (freshNear and 0 or 1) + (tundra and 1 or 0) - (capital:IsFreshWater() and FAIR_CAP_FRESH_COST or 0);
	log.foodMax = math.floor(budget);
	log.food = Trim(Collect(3, function(res) return fair_foodBonus[res] end), log.foodMax);
	-- 1.8 (user): no fresh water within 2 tiles = one extra food bonus tile (rings 1-2 first).
	log.dryBonus = 0;
	if not freshNear and #Collect(3, function(res) return fair_foodBonus[res] end) < log.foodMax then
		if FairAddBonus(asp, x, y, 1, 2) or FairAddBonus(asp, x, y, 3, 3) then log.dryBonus = 1 end
	end
	local regional = asp.region_luxury_assignment and asp.region_luxury_assignment[region];
	log.regional = Trim(Collect(3, function(res) return fair_luxury[res] and res == regional end), FAIR_CAP_REGIONAL_LUX, true);
	log.otherLux = Trim(Collect(3, function(res) return fair_luxury[res] and res ~= regional end), FAIR_CAP_OTHER_LUX, true);
	table.insert(fair_capLog, log);
	print("BitMoreFairPangea: cap start", region, "food max", log.foodMax, "removed food", log.food,
		"granary", log.granary, "regional lux", log.regional, "other lux", log.otherLux);
end
------------------------------------------------------------------------------
function FairWrapX()
	return Map.IsWrapX() == true;
end
------------------------------------------------------------------------------
function FairWindowIndex(x, y)
	-- Plot index of (x, y), with x wrapped round on a wrapping map; nil when off the map.
	local iW, iH = Map.GetGridSize();
	if y < 0 or y >= iH then return nil end
	if FairWrapX() then
		x = x % iW;
	elseif x < 0 or x >= iW then
		return nil
	end
	return y * iW + x;
end
------------------------------------------------------------------------------
function FairPlotsInRange(x, y, minRing, maxRing)
	-- Plot indices between minRing and maxRing tiles from (x, y), in a fixed order.
	local iW, iH = Map.GetGridSize();
	local list, seen = {}, {};
	for dy = -maxRing, maxRing do
		for dx = -maxRing - 1, maxRing + 1 do
			local j = FairWindowIndex(x + dx, y + dy);
			if j ~= nil and not seen[j] then
				seen[j] = true;
				local d = Map.PlotDistance(x, y, j % iW, math.floor(j / iW));
				if d >= minRing and d <= maxRing then
					table.insert(list, j);
				end
			end
		end
	end
	return list;
end
------------------------------------------------------------------------------

------------------------------------------------------------------------------
-- STRATEGIC BALANCE: Horses + Iron in the capital, Coal + Aluminium nearby
------------------------------------------------------------------------------
fair_resourceRules = nil;
FAIR_CAPITAL_COAL = 7;			-- Coal at every capital
FAIR_CAPITAL_ALUMINIUM = 3;		-- Aluminium at every capital
------------------------------------------------------------------------------
function FairLoadResourceRules()
	-- Which terrain / feature / plot type each resource may sit on, read from the
	-- game database at run time (so mods that change the rules are respected).
	if fair_resourceRules ~= nil then return end
	fair_resourceRules = {};
	for row in GameInfo.Resources() do
		fair_resourceRules[row.ID] = {
			hills = (row.Hills == true or row.Hills == 1),
			flat = (row.Flatlands == true or row.Flatlands == 1),
			noRiver = (row.NoRiverSide == true or row.NoRiverSide == 1),
			terrain = {}, feature = {}, featureTerrain = {},
		};
	end
	for row in GameInfo.Resource_TerrainBooleans() do
		local res, terrain = GameInfo.Resources[row.ResourceType], GameInfo.Terrains[row.TerrainType];
		if res ~= nil and terrain ~= nil then
			fair_resourceRules[res.ID].terrain[terrain.ID] = true;
		end
	end
	for row in GameInfo.Resource_FeatureBooleans() do
		local res, feature = GameInfo.Resources[row.ResourceType], GameInfo.Features[row.FeatureType];
		if res ~= nil and feature ~= nil then
			fair_resourceRules[res.ID].feature[feature.ID] = true;
		end
	end
	for row in GameInfo.Resource_FeatureTerrainBooleans() do
		local res, terrain = GameInfo.Resources[row.ResourceType], GameInfo.Terrains[row.TerrainType];
		if res ~= nil and terrain ~= nil then
			fair_resourceRules[res.ID].featureTerrain[terrain.ID] = true;
		end
	end
end
------------------------------------------------------------------------------
function FairPlantationLux(resID)
	-- 1.9.1 t11: luxuries improved by a Plantation (the game's own table)
	if fair_plantLuxAll == nil then
		fair_plantLuxAll = {};
		local rows = {};
		pcall(function()
			for row in GameInfo.Improvement_ResourceTypes() do
				if row.ImprovementType == "IMPROVEMENT_PLANTATION" then rows[#rows + 1] = row.ResourceType end
			end
		end);
		local wanted = {};
		for _, t in ipairs(rows) do wanted[t] = true end
		for r in GameInfo.Resources() do
			if wanted[r.Type] and r.ResourceUsage == 2 then fair_plantLuxAll[r.ID] = true end
		end
	end
	return fair_plantLuxAll[resID] == true;
end
function FairBadPlantationTile(plot)
	-- 1.9.1 t11 (user: "plantation luxes can't be on flat desert or marsh"); desert flood plains are fine
	local f = plot:GetFeatureType();
	if f == FeatureTypes.FEATURE_MARSH then return true end
	return plot:GetTerrainType() == TerrainTypes.TERRAIN_DESERT and plot:IsFlatlands()
		and f ~= FeatureTypes.FEATURE_FLOOD_PLAINS and f ~= FeatureTypes.FEATURE_OASIS;
end
function FairResourceFits(plot, resID, bRespectRiver)
	-- Same rules the game uses for "can this resource be here".
	FairLoadResourceRules();
	local rules = fair_resourceRules[resID];
	if rules == nil or plot:IsWater() or plot:IsMountain() then
		return false
	end
	if FairPlantationLux(resID) and FairBadPlantationTile(plot) then return false end
	local feature = plot:GetFeatureType();
	local terrain = plot:GetTerrainType();
	if feature ~= FeatureTypes.NO_FEATURE then
		if rules.feature[feature] ~= true or rules.featureTerrain[terrain] ~= true then
			return false
		end
	elseif rules.terrain[terrain] ~= true then
		return false
	end
	if plot:IsHills() and not rules.hills then
		return false
	end
	if plot:IsFlatlands() and not rules.flat then
		return false
	end
	if bRespectRiver and rules.noRiver and plot:IsRiverSide() then
		return false
	end
	return true
end
------------------------------------------------------------------------------
function FairPlanResourceFix(plot, resID)
	-- How to turn this plot into a valid spot for the resource, changing as little
	-- as possible. Returns cost (nil if not possible), new plot type, new terrain,
	-- and whether the feature has to go.
	FairLoadResourceRules();
	local rules = fair_resourceRules[resID];
	local cost = 0;
	local plotType = plot:GetPlotType();
	local terrain = plot:GetTerrainType();
	local removeFeature = false;
	local feature = plot:GetFeatureType();
	if feature ~= FeatureTypes.NO_FEATURE then
		if not (rules.feature[feature] == true and rules.featureTerrain[terrain] == true) then
			if feature == FeatureTypes.FEATURE_FOREST or feature == FeatureTypes.FEATURE_JUNGLE or feature == FeatureTypes.FEATURE_MARSH then
				removeFeature = true;
				cost = cost + 1;
			else
				return nil
			end
		end
	end
	if plotType == PlotTypes.PLOT_HILLS and not rules.hills then
		if not rules.flat then return nil end
		plotType = PlotTypes.PLOT_LAND;
		cost = cost + 3;
	elseif plotType == PlotTypes.PLOT_LAND and not rules.flat then
		if not rules.hills then return nil end
		plotType = PlotTypes.PLOT_HILLS;
		cost = cost + 2;
	end
	local terrainTable = rules.terrain;
	if feature ~= FeatureTypes.NO_FEATURE and not removeFeature then
		terrainTable = rules.featureTerrain;
	end
	if terrainTable[terrain] ~= true then
		local choices = {TerrainTypes.TERRAIN_PLAINS, TerrainTypes.TERRAIN_GRASS, TerrainTypes.TERRAIN_TUNDRA, TerrainTypes.TERRAIN_DESERT};
		local newTerrain = nil;
		for loop, t in ipairs(choices) do
			if terrainTable[t] == true then
				newTerrain = t;
				break
			end
		end
		if newTerrain == nil then return nil end
		terrain = newTerrain;
		cost = cost + 2;
	end
	return cost, plotType, terrain, removeFeature;
end
------------------------------------------------------------------------------
function FairPlotsInRings(x, y, minRing, maxRing)
	-- Plots between minRing and maxRing tiles from (x, y), in a fixed order.
	local list = {};
	for loop, i in ipairs(FairPlotsInRange(x, y, minRing, maxRing)) do
		table.insert(list, Map.GetPlotByIndex(i));
	end
	return list;
end
------------------------------------------------------------------------------
function FairEnsureResourceNear(asp, x, y, resID, amount, minRing, maxRing, preferMinRing)
	-- Makes sure a deposit of at least "amount" resID lies minRing..maxRing tiles from (x, y).
	-- Never stacks on another resource (luxuries stay), never on a start plot,
	-- natural wonder, oasis or flood plains.
	if resID == nil then return false end
	local plots = FairPlotsInRings(x, y, minRing, maxRing);
	-- A deposit already there counts if its tile is valid for it. (The core game's
	-- placement sometimes puts Iron in a forest; such a tile is fixed in place.)
	local best, bestInvalid = nil, nil;
	for loop, plot in ipairs(plots) do
		if plot:GetResourceType(-1) == resID then
			if FairResourceFits(plot, resID, false) then
				if best == nil or plot:GetNumResource() > best:GetNumResource() then
					best = plot;
				end
			elseif FairPlanResourceFix(plot, resID) ~= nil and not plot:IsStartingPlot() then
				if bestInvalid == nil or plot:GetNumResource() > bestInvalid:GetNumResource() then
					bestInvalid = plot;
				end
			end
		end
	end
	if best == nil and bestInvalid ~= nil then
		local cost, plotType, terrain, removeFeature = FairPlanResourceFix(bestInvalid, resID);
		local feature = bestInvalid:GetFeatureType();
		if removeFeature or feature == FeatureTypes.NO_FEATURE or feature == FeatureTypes.FEATURE_FOREST
			or feature == FeatureTypes.FEATURE_JUNGLE or feature == FeatureTypes.FEATURE_MARSH then
			if removeFeature then
				bestInvalid:SetFeatureType(FeatureTypes.NO_FEATURE, -1);
			end
			if bestInvalid:GetPlotType() ~= plotType then
				bestInvalid:SetPlotType(plotType, false, false);
			end
			if bestInvalid:GetTerrainType() ~= terrain then
				bestInvalid:SetTerrainType(terrain, false, false);
			end
			best = bestInvalid;
		end
	end
	if best ~= nil then
		if best:GetNumResource() < amount then
			best:SetResourceType(resID, amount);
		end
		return true
	end
	local fits, fixable, fixCost, riverOnly, bestCost;
	local function SortCandidates(list, bAllowBonus, bAllowOil)
		fits, fixable, fixCost, riverOnly = {}, {}, {}, {};
		bestCost = 99;
		for loop, plot in ipairs(list) do
			local res = plot:GetResourceType(-1);
			local free = (res == -1);
			if bAllowBonus and res ~= -1 and GameInfo.Resources[res] ~= nil and GameInfo.Resources[res].ResourceUsage == 0 then
				free = true;	-- last resort: a bonus resource (never a luxury or strategic) makes room
			end
			if bAllowOil and res ~= -1 and GameInfo.Resources[res] ~= nil and GameInfo.Resources[res].Type == "RESOURCE_OIL" then
				free = true;	-- very last resort (very small land): Oil, which is not promised, makes room
			end
			local usable = free and not plot:IsWater() and not plot:IsMountain()
				and not plot:IsStartingPlot() and plot:GetImprovementType() == -1;
			local feature = plot:GetFeatureType();
			if usable and feature ~= FeatureTypes.NO_FEATURE then
				if feature ~= FeatureTypes.FEATURE_FOREST and feature ~= FeatureTypes.FEATURE_JUNGLE and feature ~= FeatureTypes.FEATURE_MARSH then
					usable = false;
				end
			end
			if usable then
				if FairResourceFits(plot, resID, true) then
					table.insert(fits, plot);
				else
					local cost = FairPlanResourceFix(plot, resID);
					if cost ~= nil then
						local riverBlocked = fair_resourceRules[resID].noRiver and plot:IsRiverSide();
						if riverBlocked then
							table.insert(riverOnly, plot);
						else
							table.insert(fixable, plot);
							table.insert(fixCost, cost);
							if cost < bestCost then bestCost = cost end
						end
					elseif FairResourceFits(plot, resID, false) then
						table.insert(riverOnly, plot);
					end
				end
			end
		end
		return table.maxn(fits) + table.maxn(fixable) + table.maxn(riverOnly);
	end
	-- New deposits go preferably at least preferMinRing tiles out (e.g. rings 2-3).
	local found = 0;
	if preferMinRing ~= nil and preferMinRing > minRing then
		local preferred = {};
		for loop, plot in ipairs(plots) do
			if Map.PlotDistance(x, y, plot:GetX(), plot:GetY()) >= preferMinRing then
				table.insert(preferred, plot);
			end
		end
		found = SortCandidates(preferred);
	end
	if found == 0 then
		found = SortCandidates(plots);
	end
	if found == 0 then
		found = SortCandidates(plots, true);
	end
	if found == 0 then
		SortCandidates(plots, true, true);
	end
	local chosen = nil;
	if table.maxn(fits) > 0 then
		chosen = fits[1 + Map.Rand(table.maxn(fits), "BitMoreFairPangea - strategic spot")];
	elseif table.maxn(fixable) > 0 then
		local cheapest = {};
		for n, plot in ipairs(fixable) do
			if fixCost[n] == bestCost then table.insert(cheapest, plot) end
		end
		chosen = cheapest[1 + Map.Rand(table.maxn(cheapest), "BitMoreFairPangea - strategic spot")];
	elseif table.maxn(riverOnly) > 0 then
		chosen = riverOnly[1 + Map.Rand(table.maxn(riverOnly), "BitMoreFairPangea - strategic spot")];
	end
	if chosen == nil then
		print("BitMoreFairPangea WARNING: no room for resource", resID, "near start", x, y);
		return false
	end
	if chosen:GetResourceType(-1) ~= -1 then
		chosen:SetResourceType(-1, 0);
	end
	if not FairResourceFits(chosen, resID, false) then
		local cost, plotType, terrain, removeFeature = FairPlanResourceFix(chosen, resID);
		if cost ~= nil then
			if removeFeature then
				chosen:SetFeatureType(FeatureTypes.NO_FEATURE, -1);
			end
			if chosen:GetPlotType() ~= plotType then
				chosen:SetPlotType(plotType, false, false);
			end
			if chosen:GetTerrainType() ~= terrain then
				chosen:SetTerrainType(terrain, false, false);
			end
		end
	end
	chosen:SetResourceType(resID, amount);
	if asp ~= nil then
		asp.amounts_of_resources_placed[resID + 1] = asp.amounts_of_resources_placed[resID + 1] + amount;
		asp:PlaceResourceImpact(chosen:GetX(), chosen:GetY(), 1, 0);
	end
	return true
end
------------------------------------------------------------------------------
function FairEnsureCapitalStrategics(asp, region_number)
	-- Horses, Iron, Coal and Aluminium all within 3 tiles of the capital.
	-- Horses and Iron are big deposits, as the core strategic balance uses;
	-- Coal 7 and Aluminium 3, placed in rings 2-3 when a valid tile is there.
	local data = asp.startingPlots[region_number];
	if data == nil then return end
	local x, y = data[1], data[2];
	local uran_amt, horse_amt, oil_amt, iron_amt, coal_amt, alum_amt = asp:GetMajorStrategicResourceQuantityValues();
	FairEnsureResourceNear(asp, x, y, asp.horse_ID, horse_amt, 1, 3);
	FairEnsureResourceNear(asp, x, y, asp.iron_ID, iron_amt, 1, 3);
	FairEnsureResourceNear(asp, x, y, asp.coal_ID, FAIR_CAPITAL_COAL, 1, 3, 2);
	FairEnsureResourceNear(asp, x, y, asp.aluminum_ID, FAIR_CAPITAL_ALUMINIUM, 1, 3, 2);
end
------------------------------------------------------------------------------
FairBase_AddStrategicBalanceResources = AssignStartingPlots.AddStrategicBalanceResources;
function AssignStartingPlots:AddStrategicBalanceResources(region_number)
	-- The core game adds Iron, Horses and Oil here. Then Horses and Iron are
	-- checked to be really inside the capital, and Coal and Aluminium are added.
	FairBase_AddStrategicBalanceResources(self, region_number);
	FairEnsureCapitalStrategics(self, region_number);
end
------------------------------------------------------------------------------

------------------------------------------------------------------------------
------------------------------------------------------------------------------
-- BitMoreFairPangea ADDITIONS
------------------------------------------------------------------------------
fair_startPlotDatabase = nil;	-- GLOBAL the AssignStartingPlots instance
fair_liftLog = {};				-- GLOBAL what the start lifts did, one entry per major start
fair_tweakCounts = nil;			-- GLOBAL what the terrain tweak did

FAIR_TUNDRA_HILLS_PERCENT = 14;	-- 1.8 t5: was 12 (outer x1.6, inner x1)
--	-- 1.8 t2: 1.3 had 15
--	-- 1.8: was 6.5
--	-- trial 6: user "tundra a tiny bit more hills and forest" (was 5)
--	-- share of flat tundra that becomes hills (user 11-16: hillier tundra; 11-17 toned down from 15)
FAIR_TUNDRA_SHEEP_PERCENT = 8;	-- share of free bare tundra hills that get Sheep (none next to another Sheep)
FAIR_TUNDRA_EMPTY_FOREST_PERCENT = 35;	-- 1.8 t2: 1.3 had 45
--	-- trial 6: was 15
--	-- 11-17: toned down from 45	-- empty flat tundra (nothing on it or next to it): forest
FAIR_TUNDRA_FOREST_PERCENT = 15;	-- 1.8 t2: 1.3 had 20
--	-- trial 6: was 6
--	-- 11-17: toned down from 20; share of bare tundra (flat or hills) that gets a forest
FAIR_TUNDRA_DEER_PERCENT = 5;	-- 11-17 "land about 10% worse": extras trimmed (hills 8->5, sheep 15->8, forest 10->6/25->15, deer 8->5, grass hills 1.5->0.5, cattle 12->4)	-- share of free tundra tiles that get Deer (none next to another Deer)
FAIR_GREEN_HILLS_PERCENT = 0.5;	-- share of flat grassland that becomes hills (1.2: grassland only, no jungle; user 11-16: halved from 3)
FAIR_GRASS_CATTLE_PERCENT = 4;	-- empty flat grassland (nothing on it or next to it, no river): Cattle
FAIR_WEAK_SHARE_PERCENT = 40;	-- weak start: this share (or more) of the land within 2 tiles is sparse
------------------------------------------------------------------------------
-- WHOLE MAP: a few more hills (mostly tundra)
------------------------------------------------------------------------------
function FairTundraDeer()
	-- Deer on free tundra tiles (flat, hills or forest), never two side by side,
	-- never on a start or city state tile.
	local deer = GameInfo.Resources["RESOURCE_DEER"];
	if deer == nil then return end
	local iW, iH = Map.GetGridSize();
	local function NextToDeer(plot)
		for direction = 0, DirectionTypes.NUM_DIRECTION_TYPES - 1 do
			local adj = Map.PlotDirection(plot:GetX(), plot:GetY(), direction);
			if adj ~= nil and adj:GetResourceType(-1) == deer.ID then return true end
		end
		return false
	end
	local added = 0;
	for i = 0, iW * iH - 1 do
		local plot = Map.GetPlotByIndex(i);
		if plot:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA and not plot:IsWater() and not plot:IsMountain()
			and plot:GetPlotType() == PlotTypes.PLOT_LAND and plot:GetFeatureType() == FeatureTypes.NO_FEATURE	-- 1.9 t4 (user): extra Deer only on flat open tundra, never a hill or forest
			and plot:GetResourceType(-1) == -1 and plot:GetImprovementType() == -1 and not plot:IsStartingPlot()
			and FairResourceFits(plot, deer.ID, false) and not NextToDeer(plot)
			and Map.Rand(100, "BitMoreFairPangea - tundra deer") < FAIR_TUNDRA_DEER_PERCENT * FairTundraMult(plot, 2.0, 1.4) then
			plot:SetResourceType(deer.ID, 1);
			added = added + 1;
		end
	end
	fair_tundraDeer = added;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: Deer added in the tundra", added);

	-- Sheep on bare tundra hills (a hilly tundra city is worth settling).
	local sheep = GameInfo.Resources["RESOURCE_SHEEP"];
	local sheepAdded = 0;
	if sheep ~= nil then
		for i = 0, iW * iH - 1 do
			local plot = Map.GetPlotByIndex(i);
			if plot:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA and plot:GetPlotType() == PlotTypes.PLOT_HILLS
				and plot:GetFeatureType() == FeatureTypes.NO_FEATURE and FairFreeTile(plot)
				and not FairNextToResource(plot, sheep.ID)	-- the game puts Sheep on any open hill
				and Map.Rand(100, "BitMoreFairPangea - tundra sheep") < FAIR_TUNDRA_SHEEP_PERCENT * FairTundraMult(plot, 2.0, 1.0) then
				plot:SetResourceType(sheep.ID, 1);
				sheepAdded = sheepAdded + 1;
			elseif FairOuterIron(plot) then
				fair_tundraIron = (fair_tundraIron or 0) + 1;
			end
		end
	end
	-- Empty flat tundra (no feature, river or resource; nothing next to it but more
	-- bare flat land): forest, so the vast empty tundra plains get production.
	local forest = GameInfo.Features["FEATURE_FOREST"];
	local emptyForest = 0;
	if forest ~= nil then
		for i = 0, iW * iH - 1 do
			local plot = Map.GetPlotByIndex(i);
			if plot:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA and plot:GetPlotType() == PlotTypes.PLOT_LAND
				and plot:GetFeatureType() == FeatureTypes.NO_FEATURE and FairFreeTile(plot) and not plot:IsRiver() then
				local empty = FairQuietTile(plot);
				if empty and Map.Rand(100, "BitMoreFairPangea - empty tundra forest") < FAIR_TUNDRA_EMPTY_FOREST_PERCENT * FairTundraMult(plot, 1.2, 1.2) then
					plot:SetFeatureType(forest.ID, -1);
					emptyForest = emptyForest + 1;
				end
			end
		end
	end
	-- Empty flat grassland (same test, no river): Cattle, never two side by side.
	local cattle = GameInfo.Resources["RESOURCE_COW"];
	local cattleAdded = 0;
	if cattle ~= nil then
		for i = 0, iW * iH - 1 do
			local plot = Map.GetPlotByIndex(i);
			if plot:GetTerrainType() == TerrainTypes.TERRAIN_GRASS and plot:GetPlotType() == PlotTypes.PLOT_LAND
				and plot:GetFeatureType() == FeatureTypes.NO_FEATURE and FairFreeTile(plot) and not plot:IsRiver()
				and FairResourceFits(plot, cattle.ID, false) then
				local empty = FairQuietTile(plot);
				if empty and Map.Rand(100, "BitMoreFairPangea - grassland cattle") < FAIR_GRASS_CATTLE_PERCENT then
					plot:SetResourceType(cattle.ID, 1);
					cattleAdded = cattleAdded + 1;
				end
			end
		end
	end
	fair_tundraSheep, fair_tundraEmptyForest, fair_grassCattle = sheepAdded, emptyForest, cattleAdded;	-- GLOBAL, for logs and tests
	print("BitMoreFairPangea: Sheep on tundra hills", sheepAdded, "; forest on empty tundra", emptyForest, "; Cattle on empty grassland", cattleAdded);
end
------------------------------------------------------------------------------
function FairQuietTile(plot)
	-- "Little around": at most 1 resource on the 6 neighbours, and at most 3
	-- neighbours with a forest / jungle / marsh, a hill, a mountain or water.
	local res, busy = 0, 0;
	for direction = 0, DirectionTypes.NUM_DIRECTION_TYPES - 1 do
		local adj = Map.PlotDirection(plot:GetX(), plot:GetY(), direction);
		if adj ~= nil then
			if adj:GetResourceType(-1) ~= -1 then res = res + 1 end
			if adj:GetPlotType() ~= PlotTypes.PLOT_LAND or adj:GetFeatureType() ~= FeatureTypes.NO_FEATURE then busy = busy + 1 end
		end
	end
	return res <= 1 and busy <= 3;
end
------------------------------------------------------------------------------
function FairNextToResource(plot, resID)
	for direction = 0, DirectionTypes.NUM_DIRECTION_TYPES - 1 do
		local adj = Map.PlotDirection(plot:GetX(), plot:GetY(), direction);
		if adj ~= nil and adj:GetResourceType(-1) == resID then return true end
	end
	return false
end
------------------------------------------------------------------------------
function FairExtraResources()
	-- option "Extra resources": Trimmed = the 11-17 trim (default); Full = the values before it.
	if true then	-- 1.6: always the full extras (option removed)
		FAIR_TUNDRA_SHEEP_PERCENT, FAIR_TUNDRA_DEER_PERCENT, FAIR_GRASS_CATTLE_PERCENT = 20, 12, 12;	-- 1.8: sheep 15->20, deer 8->12
	end
	if FAIR_GAME_TUNDRA then FAIR_TUNDRA_SHEEP_PERCENT, FAIR_TUNDRA_DEER_PERCENT = 0, 0 end	-- Tundra "Game's own"
end
FAIR_OUTER_IRON_PERCENT = 3;	-- 1.8 t5 (user): a little Iron on bare outer tundra hills (amount 2, none next to Iron)
function FairOuterIron(plot)
	if FairTundraMult(plot, 1, 0) == 0 then return false end
	local iron = GameInfo.Resources["RESOURCE_IRON"];
	if iron == nil or plot:GetTerrainType() ~= TerrainTypes.TERRAIN_TUNDRA or plot:GetPlotType() ~= PlotTypes.PLOT_HILLS
		or plot:GetFeatureType() ~= FeatureTypes.NO_FEATURE or not FairFreeTile(plot) or FairNextToResource(plot, iron.ID) then
		return false
	end
	if Map.Rand(100, "BitMoreFairPangea - outer tundra iron") >= FAIR_OUTER_IRON_PERCENT then return false end
	plot:SetResourceType(iron.ID, 2);
	return true;
end
FAIR_DESERT_HILLS_PERCENT = 0;	-- 1.8 t9 (user: "too much desert hills in a strip"): was 6
--	-- 1.8 t5: flat desert (no flood plains / oasis) that becomes hills
FAIR_DESERT_OASIS_PERCENT = 2.5;	-- 1.8 t5: dry flat desert that gets an oasis (none next to another)
function FairDesertTweak()
	local W, H = Map.GetGridSize();
	local hills, oasis = 0, 0;
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if p:GetPlotType() == PlotTypes.PLOT_LAND and p:GetTerrainType() == TerrainTypes.TERRAIN_DESERT
			and p:GetFeatureType() == FeatureTypes.NO_FEATURE and p:GetResourceType(-1) == -1 then
			local roll = Map.Rand(1000, "BitMoreFairPangea - desert tweak");
			if roll < FAIR_DESERT_HILLS_PERCENT * 10 then
				p:SetPlotType(PlotTypes.PLOT_HILLS, false, true);
				hills = hills + 1;
			elseif roll < (FAIR_DESERT_HILLS_PERCENT + FAIR_DESERT_OASIS_PERCENT) * 10 and not p:IsFreshWater() and not p:IsCoastalLand() then
				local near = false;
				for _, j in ipairs(FairHexNeighbours(i, W, H)) do
					if Map.GetPlotByIndex(j):GetFeatureType() ~= FeatureTypes.NO_FEATURE and Map.GetPlotByIndex(j):GetFeatureType() == FeatureTypes.FEATURE_OASIS then near = true end
				end
				if not near then p:SetFeatureType(FeatureTypes.FEATURE_OASIS, -1); oasis = oasis + 1 end
			end
		end
	end
	print("BitMoreFairPangea: desert -> hills", hills, "oasis", oasis);
end
FAIR_HILL_AREA_MAX = 12;	-- 1.8 t9: a solid hill area bigger than this gets flat gaps
FAIR_HILL_AREA_DESERT_FLAT = 35;	-- share of the desert hills in such areas that become flat (floodplains by a river)
FAIR_HILL_AREA_FLAT = 15;	-- share of the other hills in such areas that become flat
function FairBreakHillAreas()
	-- Long strips and wide fields of nothing but hills (the game's hill bands, worst
	-- in the desert): some of their hills become flat, the inner ones first.
	local W, H = Map.GetGridSize();
	local function Hill(i) local p = Map.GetPlotByIndex(i); return p:IsHills() and not p:IsWater() end
	local seen, flat, flood = {}, 0, 0;
	for i0 = 0, W * H - 1 do
		if not seen[i0] and Hill(i0) then
			local area, k = {i0}, 1;
			seen[i0] = true;
			while k <= #area do
				for _, j in ipairs(FairHexNeighbours(area[k], W, H)) do
					if not seen[j] and Hill(j) then seen[j] = true; area[#area + 1] = j end
				end
				k = k + 1;
			end
			if #area > FAIR_HILL_AREA_MAX then
				for _, i in ipairs(area) do
					local p = Map.GetPlotByIndex(i);
					local n = 0;
					for _, j in ipairs(FairHexNeighbours(i, W, H)) do if Hill(j) then n = n + 1 end end
					local desert = p:GetTerrainType() == TerrainTypes.TERRAIN_DESERT;
					local pct = desert and FAIR_HILL_AREA_DESERT_FLAT or FAIR_HILL_AREA_FLAT;
					if n >= 3 and p:GetResourceType(-1) == -1 and not p:IsStartingPlot()
						and Map.Rand(100, "BitMoreFairPangea - hill areas") < pct then
						p:SetPlotType(PlotTypes.PLOT_LAND, false, true);
						flat = flat + 1;
						if desert and p:IsRiver() and p:GetFeatureType() == FeatureTypes.NO_FEATURE then
							p:SetFeatureType(FeatureTypes.FEATURE_FLOOD_PLAINS, -1);
							flood = flood + 1;
						end
					end
				end
			end
		end
	end
	-- flat desert on a river: floodplains (as the game does it)
	for i = 0, W * H - 1 do
		local p = Map.GetPlotByIndex(i);
		if p:GetPlotType() == PlotTypes.PLOT_LAND and p:GetTerrainType() == TerrainTypes.TERRAIN_DESERT
			and p:IsRiver() and p:GetFeatureType() == FeatureTypes.NO_FEATURE and p:GetResourceType(-1) == -1 then
			p:SetFeatureType(FeatureTypes.FEATURE_FLOOD_PLAINS, -1);
			flood = flood + 1;
		end
	end
	print("BitMoreFairPangea: big hill areas, hills -> flat", flat, "floodplains", flood);
end
function FairTerrainTweak()
	FairBreakHillAreas();
	FairDesertTweak();
	FairExtraResources();
	-- Runs after terrain and features exist, before starts are chosen (so the
	-- start finder already sees the new hills). Only flat land changes; a forest
	-- or jungle on the tile stays. Never flood plains, oasis, marsh, ice, a natural
	-- wonder or a resource (none exist yet at this point, checked anyway).
	local iW, iH = Map.GetGridSize();
	local flatTundra, tundraHills, flatGreen, greenHills = 0, 0, 0, 0;
	for i = 0, iW * iH - 1 do
		local plot = Map.GetPlotByIndex(i);
		if plot:GetPlotType() == PlotTypes.PLOT_LAND and not plot:IsWater()
			and plot:GetResourceType(-1) == -1 and not plot:IsStartingPlot() then
			local terrain = plot:GetTerrainType();
			local feature = plot:GetFeatureType();
			local featureOK = (feature == FeatureTypes.NO_FEATURE or feature == FeatureTypes.FEATURE_FOREST
				or feature == FeatureTypes.FEATURE_JUNGLE);
			if featureOK then
				local percent = nil;
				if terrain == TerrainTypes.TERRAIN_TUNDRA then
					flatTundra = flatTundra + 1;
					percent = FAIR_TUNDRA_HILLS_PERCENT * FairTundraMult(plot, 1.6, 1.0);
				elseif terrain == TerrainTypes.TERRAIN_GRASS and feature ~= FeatureTypes.FEATURE_JUNGLE then
					flatGreen = flatGreen + 1;
					percent = FAIR_GREEN_HILLS_PERCENT;
				end
				if percent ~= nil and Map.Rand(1000, "BitMoreFairPangea - hills tweak") < percent * 10 then
					plot:SetPlotType(PlotTypes.PLOT_HILLS, false, false);
					if terrain == TerrainTypes.TERRAIN_TUNDRA then
						tundraHills = tundraHills + 1;
					else
						greenHills = greenHills + 1;
					end
				end
			end
		end
	end
	-- Tundra stays tundra, but more of it gets forest (production, Deer can sit in it).
	local forest = GameInfo.Features["FEATURE_FOREST"];
	local tundraForest = 0;
	if forest ~= nil then
		for i = 0, iW * iH - 1 do
			local plot = Map.GetPlotByIndex(i);
			if not plot:IsWater() and not plot:IsMountain() and plot:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA
				and plot:GetFeatureType() == FeatureTypes.NO_FEATURE and plot:GetResourceType(-1) == -1 and not plot:IsStartingPlot()
				and Map.Rand(100, "BitMoreFairPangea - tundra forest") < FAIR_TUNDRA_FOREST_PERCENT * FairTundraMult(plot, 1.3, 1.3) then
				plot:SetFeatureType(forest.ID, -1);
				tundraForest = tundraForest + 1;
			end
		end
	end
	fair_tweakCounts = {flatTundra = flatTundra, tundraHills = tundraHills, flatGreen = flatGreen, greenHills = greenHills, tundraForest = tundraForest};
	print("BitMoreFairPangea: tundra -> forest", tundraForest);
	print("BitMoreFairPangea: flat tundra -> hills", tundraHills, "of", flatTundra,
		"; flat grassland/jungle -> hills", greenHills, "of", flatGreen);
end
------------------------------------------------------------------------------

------------------------------------------------------------------------------
-- START LIFTS
------------------------------------------------------------------------------
fair_foodBonus = nil;		-- resource ID -> true: bonus resources that give food (Stone and artifacts do not)
fair_luxury = nil;			-- resource ID -> true: luxuries
fair_plantationLux = nil;	-- resource ID -> true: luxuries improved by a Plantation ("calendar" luxuries)
FAIR_WEAK_PLANTATION_LUX = {RESOURCE_WINE = true, RESOURCE_COTTON = true, RESOURCE_INCENSE = true};	-- the "calendar" luxuries that count as a weak start
------------------------------------------------------------------------------
function FairLoadResourceKinds()
	if fair_foodBonus ~= nil then return end
	fair_foodBonus, fair_luxury, fair_plantationLux = {}, {}, {};
	for row in GameInfo.Resources() do
		if row.ResourceUsage == 0 and row.Type ~= "RESOURCE_STONE" and row.ResourceClassType ~= "RESOURCECLASS_RUSH" then
			fair_foodBonus[row.ID] = true;
		elseif row.ResourceUsage == 2 then
			fair_luxury[row.ID] = true;
		end
	end
	if GameInfo.Improvement_ResourceTypes ~= nil then
		for row in GameInfo.Improvement_ResourceTypes() do
			if row.ImprovementType == "IMPROVEMENT_PLANTATION" then
				local res = GameInfo.Resources[row.ResourceType];
				-- only the weak grassland / plains plantation luxuries (user, 11-16):
				-- Citrus, Cocoa and the others are fine starts already
				if res ~= nil and fair_luxury[res.ID] and FAIR_WEAK_PLANTATION_LUX[res.Type] then
					fair_plantationLux[res.ID] = true;
				end
			end
		end
	else
		print("BitMoreFairPangea WARNING: no Improvement_ResourceTypes table, calendar check off");
	end
end
------------------------------------------------------------------------------
function FairIsSparse(plot)
	-- Land that feeds and builds almost nothing: flat tundra, snow, flat desert
	-- without flood plains. (A tundra or desert hill gives 2 production like any hill.)
	local terrain = plot:GetTerrainType();
	if terrain == TerrainTypes.TERRAIN_SNOW then
		return true
	end
	if plot:GetPlotType() ~= PlotTypes.PLOT_LAND then
		return false
	end
	if terrain == TerrainTypes.TERRAIN_TUNDRA then
		return true
	end
	if terrain == TerrainTypes.TERRAIN_DESERT and plot:GetFeatureType() ~= FeatureTypes.FEATURE_FLOOD_PLAINS
		and plot:GetFeatureType() ~= FeatureTypes.FEATURE_OASIS then
		return true
	end
	return false
end
------------------------------------------------------------------------------
-- Class jungle by its visible feature, so the plains underneath do not
-- turn a jungle capital into a plains capital. Count workable land in rings 1-2.
local function FairStartTerrain(x, y)
	local land, counts = 0, {plains = 0, grassland = 0, tundra = 0, jungle = 0};
	for _, plot in ipairs(FairPlotsInRings(x, y, 1, 2)) do
		if not plot:IsWater() and not plot:IsMountain() then
			land = land + 1;
			local t = plot:GetTerrainType();
			if plot:GetFeatureType() == FeatureTypes.FEATURE_JUNGLE then counts.jungle = counts.jungle + 1
			elseif t == TerrainTypes.TERRAIN_PLAINS then counts.plains = counts.plains + 1
			elseif t == TerrainTypes.TERRAIN_GRASS then counts.grassland = counts.grassland + 1
			elseif t == TerrainTypes.TERRAIN_TUNDRA then counts.tundra = counts.tundra + 1 end
		end
	end
	for _, kind in ipairs({"plains", "grassland", "tundra", "jungle"}) do
		if counts[kind] * 2 > land then return kind end
	end
	return "mixed";
end

function FairMeasureStart(x, y)
	-- Everything the lifts look at, around (x, y). Rings 1-2 / 1-3, the city tile
	-- itself does not count.
	FairLoadResourceKinds();
	local m = {land = 0, sparse = 0, hills = 0, bonus2 = 0, bonus3 = 0, lux2 = 0, plantLux2 = 0};
	for loop, plot in ipairs(FairPlotsInRings(x, y, 1, 3)) do
		local d = Map.PlotDistance(x, y, plot:GetX(), plot:GetY());
		local res = plot:GetResourceType(-1);
		if fair_foodBonus[res] then
			m.bonus3 = m.bonus3 + 1;
			if d <= 2 then m.bonus2 = m.bonus2 + 1 end
		end
		if d <= 2 then
			if not plot:IsWater() and not plot:IsMountain() then
				m.land = m.land + 1;
				if FairIsSparse(plot) then m.sparse = m.sparse + 1 end
			end
			if plot:GetPlotType() == PlotTypes.PLOT_HILLS then m.hills = m.hills + 1 end
			if fair_luxury[res] then
				m.lux2 = m.lux2 + 1;
				if fair_plantationLux[res] then m.plantLux2 = m.plantLux2 + 1 end
			end
		end
	end
	m.weak = (m.land > 0 and m.sparse * 100 >= m.land * FAIR_WEAK_SHARE_PERCENT);
	m.calendar = (m.lux2 > 0 and m.plantLux2 == m.lux2);
	return m;
end
------------------------------------------------------------------------------
function FairShuffled(list)
	-- A copy of list in a Map.Rand order (deterministic).
	local out = {};
	for n, v in ipairs(list) do out[n] = v end
	for n = table.maxn(out), 2, -1 do
		local k = 1 + Map.Rand(n, "BitMoreFairPangea - shuffle");
		out[n], out[k] = out[k], out[n];
	end
	return out;
end
------------------------------------------------------------------------------
function FairFreeTile(plot)
	return plot:GetResourceType(-1) == -1 and not plot:IsStartingPlot() and plot:GetImprovementType() == -1;
end
------------------------------------------------------------------------------
function FairHillRank(plot)
	-- Which flat tile to raise first: the one that loses least (desert 0/0 and
	-- tundra 1/0 before plains 1/1 before grassland 2/0). nil = not allowed.
	if plot:GetPlotType() ~= PlotTypes.PLOT_LAND or plot:IsWater() or not FairFreeTile(plot) then
		return nil
	end
	local feature = plot:GetFeatureType();
	if feature ~= FeatureTypes.NO_FEATURE and feature ~= FeatureTypes.FEATURE_FOREST
		and feature ~= FeatureTypes.FEATURE_JUNGLE then
		return nil		-- flood plains, oasis, marsh, ice, natural wonders stay
	end
	local terrain = plot:GetTerrainType();
	if terrain == TerrainTypes.TERRAIN_DESERT then return 1 end
	if terrain == TerrainTypes.TERRAIN_TUNDRA then return 1 end
	if terrain == TerrainTypes.TERRAIN_PLAINS then return 2 end
	if terrain == TerrainTypes.TERRAIN_GRASS then return 3 end
	return nil
end
------------------------------------------------------------------------------
function FairAddHill(x, y)
	-- Raises one flat tile 1-2 tiles from (x, y) to hills; keeps forest / jungle.
	local best, bestRank = {}, 99;
	for loop, plot in ipairs(FairPlotsInRings(x, y, 1, 2)) do
		local rank = FairHillRank(plot);
		if rank ~= nil then
			if rank < bestRank then
				best, bestRank = {plot}, rank;
			elseif rank == bestRank then
				table.insert(best, plot);
			end
		end
	end
	if table.maxn(best) == 0 then return false end
	local plot = best[1 + Map.Rand(table.maxn(best), "BitMoreFairPangea - start hill")];
	plot:SetPlotType(PlotTypes.PLOT_HILLS, false, true);
	return true
end
------------------------------------------------------------------------------
function FairAddBonus(asp, x, y, minRing, maxRing)
	-- One food bonus 1..maxRing tiles from (x, y), through the game's own
	-- AttemptToPlaceBonusResourceAtPlot (Cow / Wheat / Sheep / Deer / Banana / Fish,
	-- whatever the tile allows; no Oasis). Inner rings first.
	for ring = minRing, maxRing do
		local list = {};
		for loop, plot in ipairs(FairPlotsInRings(x, y, ring, ring)) do
			if FairFreeTile(plot) then table.insert(list, plot) end
		end
		for loop, plot in ipairs(FairShuffled(list)) do
			local placed = asp:AttemptToPlaceBonusResourceAtPlot(plot:GetX(), plot:GetY(), false);
			if placed then
				asp:PlaceResourceImpact(plot:GetX(), plot:GetY(), 3, 0);
				return true
			end
		end
	end
	return false
end
------------------------------------------------------------------------------
function FairCapitalMountains(x, y)
	-- Returns how many mountains became hills.
	local mountains = {};
	for loop, plot in ipairs(FairPlotsInRings(x, y, 1, 4)) do
		if plot:IsMountain() and plot:GetFeatureType() == FeatureTypes.NO_FEATURE then	-- natural wonders stay
			local n = 0;
			for direction = 0, DirectionTypes.NUM_DIRECTION_TYPES - 1 do
				local adj = Map.PlotDirection(plot:GetX(), plot:GetY(), direction);
				if adj ~= nil and adj:IsMountain() then n = n + 1 end
			end
			table.insert(mountains, {plot = plot, n = n, d = Map.PlotDistance(x, y, plot:GetX(), plot:GetY()), r = Map.Rand(1000, "BitMoreFairPangea - capital mountains")});
		end
	end
	local extra = table.maxn(mountains) - FAIR_CAPITAL_MOUNTAINS_MAX;
	if extra <= 0 then return 0 end
	-- 1.8 t4: nearest the capital first (was: deepest inside a chain = holes in ranges)
	table.sort(mountains, function(a, b) if a.d ~= b.d then return a.d < b.d end if a.n ~= b.n then return a.n < b.n end return a.r < b.r end);
	for k = 1, extra do
		local plot = mountains[k].plot;
		-- the land under it: what most of its land neighbours are (tundra / plains / ...)
		local count, best, bestN = {}, TerrainTypes.TERRAIN_PLAINS, 0;
		for direction = 0, DirectionTypes.NUM_DIRECTION_TYPES - 1 do
			local adj = Map.PlotDirection(plot:GetX(), plot:GetY(), direction);
			if adj ~= nil and not adj:IsWater() and not adj:IsMountain() then
				local t = adj:GetTerrainType();
				count[t] = (count[t] or 0) + 1;
				if count[t] > bestN then best, bestN = t, count[t] end
			end
		end
		plot:SetPlotType(PlotTypes.PLOT_HILLS, false, true);
		plot:SetTerrainType(best, false, true);
	end
	return extra;
end
------------------------------------------------------------------------------
-- Coastal capitals need production in the first ring. Prefer a hill on the
-- shoreline, then any adjacent land hill if the shoreline cannot take one.
local function FairCoastalHill(x, y)
	-- 1.7 (user): a coastal capital stands on a hill itself (city states crowd the coast).
	local capital = Map.GetPlot(x, y);
	if not capital:IsCoastalLand() then return false end
	if capital:GetPlotType() == PlotTypes.PLOT_HILLS then return false end
	if capital:GetPlotType() == PlotTypes.PLOT_LAND then
		capital:SetPlotType(PlotTypes.PLOT_HILLS, false, true);
		return true;
	end
	if true then return false end
	local ring = FairPlotsInRings(x, y, 1, 1);
	for _, shoreOnly in ipairs({true, false}) do
		local candidates, bestRank = {}, 99;
		for _, plot in ipairs(ring) do
			if not shoreOnly or plot:IsCoastalLand() then
				if plot:GetPlotType() == PlotTypes.PLOT_HILLS then return false end
				local rank = FairHillRank(plot);
				if rank and rank <= bestRank then
					if rank < bestRank then candidates, bestRank = {}, rank end
					candidates[#candidates + 1] = plot;
				end
			end
		end
		if #candidates > 0 then
			local p = candidates[1 + Map.Rand(#candidates, "Fair coastal hill")];
			p:SetPlotType(PlotTypes.PLOT_HILLS, false, true);
			return true;
		end
	end
	return false;
end

local FairHillFloor = {plains = 0, jungle = 1, grassland = 2, tundra = 3};	-- 1.8: tundra 2->3

-- BNW can also force a first-ring hill during its early production check.
-- Skip just that placement on majority-plains starts; keep other normalization.
local FairGameNormalizeStart = AssignStartingPlots.NormalizeStartLocation;
function AssignStartingPlots:NormalizeStartLocation(region)
	local start = self.startingPlots[region];
	local x, y = start[1], start[2];
	local kind = FairStartTerrain(x, y);
	-- Reserve the minimum before luxuries, strategics or food occupy the last legal tile.
	-- 1.9 t24 (user: "the coastline hill logic should not affect the coastal capitals"):
	-- FairCoastalHill(x, y) is off; coastal capitals are as the game makes them.
	-- 1.9 t6 (user): a capital without fresh water stands on a hill
	-- 1.9 t24 (user): "if you spawn on grassland you should have a hill under the settler"
	local cap = Map.GetPlot(x, y);
	if cap:GetPlotType() == PlotTypes.PLOT_LAND and (not cap:IsFreshWater() or cap:GetTerrainType() == TerrainTypes.TERRAIN_GRASS) then
		cap:SetPlotType(PlotTypes.PLOT_HILLS, false, true);
	end
	-- 1.9 t25 (user: a grassland hill start that was also a marsh): never marsh on a start
	if cap:GetFeatureType() == FeatureTypes.FEATURE_MARSH then cap:SetFeatureType(FeatureTypes.NO_FEATURE, -1) end
	local target = FairHillFloor[kind] or 0;
	if FAIR_GAME_TUNDRA and kind == "tundra" then target = 0 end	-- Tundra "Game's own"
	local hills = FairMeasureStart(x, y).hills;
	while hills < target do
		if not FairAddHill(x, y) then break end
		hills = hills + 1;
	end
	if kind ~= "plains" then
		return FairGameNormalizeStart(self, region);
	end
	local placeHill = self.AttemptToPlaceHillsAtPlot;
	self.AttemptToPlaceHillsAtPlot = function() return false end;
	FairGameNormalizeStart(self, region);
	self.AttemptToPlaceHillsAtPlot = placeHill;
end

function FairLiftStart(asp, region_number)
	local data = asp.startingPlots[region_number];
	if data == nil then return end
	local x, y = data[1], data[2];
	local m = FairMeasureStart(x, y);
	local log = {region = region_number, x = x, y = y, weak = m.weak, land = m.land, sparse = m.sparse,
		hillsBefore = m.hills, bonusBefore = m.bonus3, calendar = m.calendar,
		snow = 0, hills = 0, bonus = 0, calendarBonus = 0};
	local kind = FairStartTerrain(x, y);
	local floorK = FairHillFloor[kind];
	if FAIR_GAME_TUNDRA and kind == "tundra" then floorK = nil end	-- Tundra "Game's own": weak starts still get 2
	local hillsWanted = floorK or (m.weak and 2 or 0);
	log.terrain = kind;
	local bonusWanted = m.weak and 3 or 2;

	-- Hopeless start (user, 11-16: the floor, not a rewrite): weak, no fresh water
	-- at the capital and at most 1 hill. 2 flat tundra / desert tiles next to it
	-- become plains, and
	-- it wants 3 hills and 4 food bonus. (No Oasis: user, 11-16.)
	local capital = Map.GetPlot(x, y);
	log.hopeless = m.weak and not capital:IsFreshWater() and m.hills <= 1;
	log.plains = 0;
	if log.hopeless then
		if kind == "mixed" then hillsWanted = 3 end
		bonusWanted = 4;
		for ring = 1, 2 do
			local list = {};
			for loop, plot in ipairs(FairPlotsInRings(x, y, ring, ring)) do
				local t, f = plot:GetTerrainType(), plot:GetFeatureType();
				if plot:GetPlotType() == PlotTypes.PLOT_LAND and FairFreeTile(plot)
					and not FairNearSnow(plot)
					and ((t == TerrainTypes.TERRAIN_TUNDRA and not FAIR_GAME_TUNDRA) or (t == TerrainTypes.TERRAIN_DESERT and f ~= FeatureTypes.FEATURE_FLOOD_PLAINS and f ~= FeatureTypes.FEATURE_OASIS)) then
					table.insert(list, plot);
				end
			end
			for loop, plot in ipairs(FairShuffled(list)) do
				if log.plains >= 2 then break end
				plot:SetTerrainType(TerrainTypes.TERRAIN_PLAINS, false, true);
				log.plains = log.plains + 1;
			end
		end
	end

	-- Tundra start (user, 11-16; 11-17: no forced capital hill, 2 forests): the
	-- flat tundra around it is not bare: up to 3 bare flat tundra tiles within 2 get forest.
	local tundraLand, land2 = 0, 0;
	for loop, plot in ipairs(FairPlotsInRings(x, y, 1, 2)) do
		if not plot:IsWater() and not plot:IsMountain() then
			land2 = land2 + 1;
			if plot:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA then tundraLand = tundraLand + 1 end
		end
	end
	log.tundraStart = capital:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA or (land2 > 0 and tundraLand * 100 >= land2 * 40);
	log.capitalHill, log.tundraForest = 0, 0;
	if log.tundraStart then
		if false then	-- user 11-17: no guaranteed hill under the capital
			capital:SetPlotType(PlotTypes.PLOT_HILLS, false, true);
			log.capitalHill = 1;
		end
		local forest = GameInfo.Features["FEATURE_FOREST"];
		if forest ~= nil then
			local list = {};
			for loop, plot in ipairs(FairPlotsInRings(x, y, 1, 2)) do
				if plot:GetTerrainType() == TerrainTypes.TERRAIN_TUNDRA and plot:GetPlotType() == PlotTypes.PLOT_LAND
					and plot:GetFeatureType() == FeatureTypes.NO_FEATURE and FairFreeTile(plot) and not FairNearSnow(plot, FAIR_SNOW_FOREST_ZONE) then
					table.insert(list, plot);
				end
			end
			for loop, plot in ipairs(FairShuffled(list)) do
				if FAIR_GAME_TUNDRA or log.tundraForest >= 2 then break end
				plot:SetFeatureType(forest.ID, -1);
				log.tundraForest = log.tundraForest + 1;
			end
		end
	end

	-- Weak start: up to 2 snow tiles within 2 tiles become tundra.
	if m.weak then
		local snow = {};
		for loop, plot in ipairs(FairPlotsInRings(x, y, 1, 2)) do
			if plot:GetTerrainType() == TerrainTypes.TERRAIN_SNOW and not plot:IsWater() and not plot:IsMountain()
				and FairFreeTile(plot) and plot:GetFeatureType() == FeatureTypes.NO_FEATURE then
				table.insert(snow, plot);
			end
		end
		for loop, plot in ipairs(FairShuffled(snow)) do
			if log.snow >= 2 then break end
			plot:SetTerrainType(TerrainTypes.TERRAIN_TUNDRA, false, true);
			log.snow = log.snow + 1;
		end
	end

	-- Too many mountains around the capital (no room to settle): the ones deepest
	-- inside a chain become hills, down to FAIR_CAPITAL_MOUNTAINS_MAX within 4 tiles.
	log.mountainsCut = FairCapitalMountains(x, y);

	-- Hills within 2 tiles.
	if FairCoastalHill(x, y) then log.hills = log.hills + 1 end
	log.hillsWanted = hillsWanted;
	local hills = FairMeasureStart(x, y).hills;
	while hills < hillsWanted do
		if not FairAddHill(x, y) then break end
		hills = hills + 1;
		log.hills = log.hills + 1;
	end

	-- Food bonus within 3 tiles (rings 1-2 first). Only with the "Capital food"
	-- option on "Extra food bonus" (user, 11-17: off by default).
	local foodOn = false;	-- 1.6: always the game's own capital food (option removed)
	local bonus = m.bonus3;
	local bonus2 = m.bonus2;
	while foodOn and bonus < bonusWanted do
		local placed = FairAddBonus(asp, x, y, 1, 2) or FairAddBonus(asp, x, y, 3, 3);
		if not placed then break end
		bonus = bonus + 1;
		log.bonus = log.bonus + 1;
	end

	-- Calendar luxuries and no food bonus within 2 tiles: one food bonus within 2.
	if foodOn and m.calendar then
		bonus2 = FairMeasureStart(x, y).bonus2;
		if bonus2 == 0 and FairAddBonus(asp, x, y, 1, 2) then
			log.calendarBonus = 1;
		end
	end

	table.insert(fair_liftLog, log);
	if log.snow + log.hills + log.bonus + log.calendarBonus + log.mountainsCut > 0 then
		print("BitMoreFairPangea: start", region_number, "at", x, y, m.weak and "(weak," or "(", m.sparse .. "/" .. m.land, "sparse)",
			"hills", m.hills, "+", log.hills, "food bonus", m.bonus3, "+", log.bonus,
			"calendar bonus +", log.calendarBonus, "snow->tundra", log.snow);
	else
		print("BitMoreFairPangea: start", region_number, "at", x, y, "passes, not touched");
	end
end
------------------------------------------------------------------------------
function AssignStartingPlots:PlaceResourcesAndCityStates()
	-- The core game's order of operations; then, when Strategic Balance is on,
	-- the capital strategics once more; then the start lifts, which see the
	-- final tiles.
	print("Map Generation - Assigning Luxury Resource Distribution");
	self:AssignLuxuryRoles()

	print("Map Generation - Placing City States");
	self:PlaceCityStates()
	FairCityStateIslandCap(self);	-- 1.9.1 t19 (user): city-state islands about as often as on Pangaea
	FairCityStatesAwayFromCapitals(self);	-- 1.9.1 t13 (user): 9+ tiles from capitals, never by going to sea
	FairSpreadCityStates(self);	-- 1.9.1 t15 (user): no player ringed in by city states
	FairCityStatesToEdges(self);	-- 1.9.1 t19 (user): city states onto the landmass's rim (ends, top, bottom) / the coast, not on players' coastal spots
	FairNudgeCityStates(self);	-- 1.9 t24: onto fresh water / the coast when it is right next to them
	FairCityStateNotOffCoast(self);	-- 1.9.1 t19 (user): never one tile back from the shore

	-- Generate global plot lists for resource distribution.
	self:GenerateGlobalResourcePlotLists()

	print("Map Generation - Placing Luxuries");
	self:PlaceLuxuries()

	-- Place Strategic and Bonus resources.
	self:PlaceStrategicAndBonusResources()

	print("Map Generation - Normalize City State Locations");
	self:NormalizeCityStateLocations()

	-- Fix Sugar graphics
	self:FixSugarJungles()

	-- City states richer, so they are worth taking.
	FairCityStateBoost(self);

	-- Strategic balance once more, now that everything else is placed.
	if self.resource_setting == 5 then
		for region_number = 1, self.iNumCivs do
			FairEnsureCapitalStrategics(self, region_number);
		end
	end

	-- More Deer in the tundra (before the start lifts, so they count them).
	FairTundraDeer();

	-- Lift the weak starts (a start that passes every check is not touched).
	fair_liftLog = {};
	for region_number = 1, self.iNumCivs do
		FairLiftStart(self, region_number);
	end

	-- Necessary to implement placement of Natural Wonders, and possibly other plot-type changes.
	-- This operation must be saved for last, as it invalidates all regional data by resetting Area IDs.
	Map.RecalculateAreas();

	self:PrintFinalResourceTotalsToLog()
end
------------------------------------------------------------------------------
------------------------------------------------------------------------------
function FairCityStateBoost(asp)
	-- City states worth taking (user, 11-17): a city state either has fresh water
	-- or at least 3 resources within 2 tiles; one without fresh water is topped up
	-- to 3 with food bonus (Fish or land bonus). No Stone, luxuries or strategics.
	if asp.cityStatePlots == nil then return end
	FairLoadResourceRules();
	local iW, iH = Map.GetGridSize();
	local fish = GameInfo.Resources["RESOURCE_FISH"];
	local landLux, seaLux, onMap = {}, {}, {};
	for i = 0, iW * iH - 1 do
		local r = Map.GetPlotByIndex(i):GetResourceType(-1);
		if r ~= -1 then onMap[r] = true end
	end
	for row in GameInfo.Resources() do
		if row.ResourceClassType == "RESOURCECLASS_LUXURY" and onMap[row.ID] then
			local rules = fair_resourceRules[row.ID];
			local water = false;
			if rules ~= nil then
				for t, ok in pairs(rules.terrain) do
					if ok and (t == TerrainTypes.TERRAIN_COAST or t == TerrainTypes.TERRAIN_OCEAN) then water = true end
				end
			end
			if water then table.insert(seaLux, row.ID) else table.insert(landLux, row.ID) end
		end
	end
	local function OK(plot)
		local i = plot:GetY() * iW + plot:GetX();
		return true;
	end
	local function Kind(res)
		if res == -1 or GameInfo.Resources[res] == nil then return nil end
		local u = GameInfo.Resources[res].ResourceUsage;
		if u == 0 then return "bonus" elseif u == 2 then return "lux" end
		return "strategic";
	end
	local log = {cs = 0, food = 0};
	for cs_number, data in pairs(asp.cityStatePlots) do
		local x, y = data[1], data[2];
		local csPlot = (x ~= nil and y ~= nil) and Map.GetPlot(x, y) or nil;
		if csPlot ~= nil and not csPlot:IsWater() and true then
			log.cs = log.cs + 1;
			local food, lux, freeLand2, freeSea2, freeLand3, freeSea3 = 0, 0, {}, {}, {}, {};
			for loop, plot in ipairs(FairPlotsInRings(x, y, 1, 3)) do
				if OK(plot) then
					local d = Map.PlotDistance(x, y, plot:GetX(), plot:GetY());
					local k = Kind(plot:GetResourceType(-1));
					if k ~= nil and d <= 2 then food = food + 1 end
					if k == "lux" then lux = lux + 1 end
					if k == nil and plot:GetImprovementType() == -1 and not plot:IsMountain() then
						if plot:IsWater() then
							if not plot:IsLake() and plot:GetFeatureType() == FeatureTypes.NO_FEATURE then
								table.insert(freeSea3, plot);
								if d <= 2 then table.insert(freeSea2, plot) end
							end
						else
							table.insert(freeLand3, plot);
							if d <= 2 then table.insert(freeLand2, plot) end
						end
					end
				end
			end
			local function Take(list, test)
				for tries = 1, table.maxn(list) do
					local n = 1 + Map.Rand(table.maxn(list), "City state boost - spot");
					local plot = list[n];
					if plot:GetResourceType(-1) == -1 and test(plot) then
						table.remove(list, n);
						return plot
					end
				end
				return nil
			end
			-- food: Fish on the coast first (city states are mostly coastal), then land bonus
			local tries = 0;
			if csPlot:IsFreshWater() then food = 3 end	-- fresh water: left as the map made it
			while food < 3 and tries < 8 do
				tries = tries + 1;
				local placed = false;
				if fish ~= nil and table.maxn(freeSea2) > 0 then
					local p = Take(freeSea2, function(p) return fair_resourceRules[fish.ID].terrain[p:GetTerrainType()] == true end);
					if p ~= nil then p:SetResourceType(fish.ID, 1); placed = true end
				end
				if not placed and table.maxn(freeLand2) > 0 then
					local p = freeLand2[1 + Map.Rand(table.maxn(freeLand2), "City state boost - land bonus")];
					if p:GetResourceType(-1) == -1 and asp:AttemptToPlaceBonusResourceAtPlot(p:GetX(), p:GetY(), false) then placed = true end
				end
				if placed then food = food + 1; log.food = log.food + 1 end
			end
		end
	end
	print("City state boost: city states", log.cs, "food bonus +", log.food);
end
