------------------------------------------------------------------------------
--	FILE:	 VanillaPangaeaRerollStringy_v2.3.lua  ("Vanilla Pangaea v1.0 Reroll stringy maps 2.3")
--	AUTHOR:  Bob Thomas; Vanilla Pangaea v1.0 by Fish; reroll added 2026-12-14
--	PURPOSE: Vanilla Pangaea v1.0, unchanged, except that a landmass with a huge
--	         inland sea or a stringy shape is thrown away and rolled again (nothing
--	         is filled in or reshaped). See REROLL CHECK below. Every roll uses
--	         Map.Rand, so all players in multiplayer get the same map.
--	         Needs no other files (uses the game's own map Lua + one function of Fish's).
------------------------------------------------------------------------------
--	Copyright (c) 2010 Firaxis Games, Inc. All rights reserved.
------------------------------------------------------------------------------

include("MapGenerator");
include("FractalWorld");
include("FeatureGenerator");
include("TerrainGenerator");

------------------------------------------------------------------------------
-- From Vanilla Pangaea v1.0 (Fish Map Script, VAssignStartingPlots.lua), copied
-- unchanged so this file needs no other files: Strategic Balance also gives every
-- capital Coal and Aluminum. It is the only function the Fish files change; their
-- other V*.lua files are the game's own (only the include names differ).
------------------------------------------------------------------------------
function AssignStartingPlots:AddStrategicBalanceResources(region_number)
	-- This function adds the required Strategic Resources to start plots, for
	-- games that have selected to enable Strategic Resource Balance.
	local iW, iH = Map.GetGridSize();
	local start_point_data = self.startingPlots[region_number];
	local x = start_point_data[1];
	local y = start_point_data[2];
	local plot = Map.GetPlot(x, y);
	local plotIndex = y * iW + x + 1;
	local wrapX = Map:IsWrapX();
	local wrapY = Map:IsWrapY();
	local odd = self.firstRingYIsOdd;
	local even = self.firstRingYIsEven;
	local nextX, nextY, plot_adjustments;
	--added coal and alu (mod)
	local iron_list, horse_list, oil_list, coal_list, alum_list = {}, {}, {}, {}, {};
	local iron_fallback, horse_fallback, oil_fallback, coal_fallback, alum_fallback = {}, {}, {}, {}, {};
	local radius = 3;
	
	--print("- Adding Strategic Balance Resources for start location in Region#", region_number);
	
	for ripple_radius = 1, radius do
		local ripple_value = radius - ripple_radius + 1;
		local currentX = x - ripple_radius;
		local currentY = y;
		for direction_index = 1, 6 do
			for plot_to_handle = 1, ripple_radius do
			 	if currentY / 2 > math.floor(currentY / 2) then
					plot_adjustments = odd[direction_index];
				else
					plot_adjustments = even[direction_index];
				end
				nextX = currentX + plot_adjustments[1];
				nextY = currentY + plot_adjustments[2];
				if wrapX == false and (nextX < 0 or nextX >= iW) then
					-- X is out of bounds.
				elseif wrapY == false and (nextY < 0 or nextY >= iH) then
					-- Y is out of bounds.
				else
					local realX = nextX;
					local realY = nextY;
					if wrapX then
						realX = realX % iW;
					end
					if wrapY then
						realY = realY % iH;
					end
					-- We've arrived at the correct x and y for the current plot.
					local plot = Map.GetPlot(realX, realY);
					local plotType = plot:GetPlotType()
					local terrainType = plot:GetTerrainType()
					local featureType = plot:GetFeatureType()
					local plotIndex = realY * iW + realX + 1;
					-- Check this plot for resource placement eligibility.
					if plotType == PlotTypes.PLOT_HILLS then
						if ripple_radius < 3 then
							table.insert(iron_list, plotIndex)
						else
							table.insert(iron_fallback, plotIndex)
						end
						table.insert(coal_fallback, plotIndex)
						table.insert(alum_fallback, plotIndex)
						if terrainType ~= TerrainTypes.TERRAIN_SNOW and featureType == FeatureTypes.NO_FEATURE then
							table.insert(horse_fallback, plotIndex)
							
						end
					elseif plotType == PlotTypes.PLOT_LAND then
						if featureType == FeatureTypes.NO_FEATURE then
							if terrainType == TerrainTypes.TERRAIN_TUNDRA or terrainType == TerrainTypes.TERRAIN_DESERT then
								if ripple_radius < 3 then
									table.insert(oil_list, plotIndex)
								else
									table.insert(oil_fallback, plotIndex)
								end
								table.insert(iron_fallback, plotIndex)
								table.insert(horse_fallback, plotIndex)
								table.insert(alum_fallback, plotIndex)
							elseif terrainType == TerrainTypes.TERRAIN_PLAINS or terrainType == TerrainTypes.TERRAIN_GRASS then
								if ripple_radius < 3 then
									table.insert(horse_list, plotIndex)
								else
									table.insert(horse_fallback, plotIndex)
								end
								table.insert(iron_fallback, plotIndex)
								table.insert(oil_fallback, plotIndex)
								table.insert(coal_fallback, plotIndex)
							elseif terrainType == TerrainTypes.TERRAIN_SNOW then
								if ripple_radius < 3 then
									table.insert(oil_list, plotIndex)
								else
									table.insert(oil_fallback, plotIndex)
								end
							end
						elseif featureType == FeatureTypes.FEATURE_MARSH then		
							if ripple_radius < 3 then
								table.insert(oil_list, plotIndex)
							else
								table.insert(oil_fallback, plotIndex)
							end
							table.insert(iron_fallback, plotIndex)
						elseif featureType == FeatureTypes.FEATURE_FLOOD_PLAINS then		
							table.insert(horse_fallback, plotIndex)
							table.insert(oil_fallback, plotIndex)
						elseif featureType == FeatureTypes.FEATURE_JUNGLE or featureType == FeatureTypes.FEATURE_FOREST then		
							table.insert(iron_fallback, plotIndex)
							table.insert(oil_fallback, plotIndex)
							table.insert(coal_fallback, plotIndex)
							table.insert(alum_fallback, plotIndex)
						end
					end
					currentX, currentY = nextX, nextY;
				end
			end
		end
	end

	local uran_amt, horse_amt, oil_amt, iron_amt, coal_amt, alum_amt = self:GetMajorStrategicResourceQuantityValues()
	alum_amt = 3
	local shuf_list;
	local placed_iron, placed_horse, placed_oil, placed_coal, placed_alum = false, false, false, false, false;

	if table.maxn(iron_list) > 0 then
		shuf_list = GetShuffledCopyOfTable(iron_list)
		iNumLeftToPlace = self:PlaceSpecificNumberOfResources(self.iron_ID, iron_amt, 1, 1, -1, 0, 0, shuf_list);
		if iNumLeftToPlace == 0 then
			placed_iron = true;
		end
	end
	if table.maxn(horse_list) > 0 then
		shuf_list = GetShuffledCopyOfTable(horse_list)
		iNumLeftToPlace = self:PlaceSpecificNumberOfResources(self.horse_ID, horse_amt, 1, 1, -1, 0, 0, shuf_list);
		if iNumLeftToPlace == 0 then
			placed_horse = true;
		end
	end
	if table.maxn(oil_list) > 0 then
		shuf_list = GetShuffledCopyOfTable(oil_list)
		iNumLeftToPlace = self:PlaceSpecificNumberOfResources(self.oil_ID, oil_amt, 1, 1, -1, 0, 0, shuf_list);
		if iNumLeftToPlace == 0 then
			placed_oil = true;
		end
	end
	--START MODIFICATION
	if table.maxn(coal_list) > 0 then
		shuf_list = GetShuffledCopyOfTable(coal_list)
		iNumLeftToPlace = self:PlaceSpecificNumberOfResources(self.coal_ID, coal_amt, 1, 1, -1, 0, 0, shuf_list);
		if iNumLeftToPlace == 0 then
			placed_coal = true;
		end
	end
	if table.maxn(alum_list) > 0 then
		shuf_list = GetShuffledCopyOfTable(alum_list)
		iNumLeftToPlace = self:PlaceSpecificNumberOfResources(self.aluminum_ID, alum_amt, 1, 1, -1, 0, 0, shuf_list);
		if iNumLeftToPlace == 0 then
			placed_alum = true;
		end
	end
	--END MODIFICATION
	if placed_iron == false and table.maxn(iron_fallback) > 0 then
		shuf_list = GetShuffledCopyOfTable(iron_fallback)
		iNumLeftToPlace = self:PlaceSpecificNumberOfResources(self.iron_ID, iron_amt, 1, 1, -1, 0, 0, shuf_list);
	end
	if placed_horse == false and table.maxn(horse_fallback) > 0 then
		shuf_list = GetShuffledCopyOfTable(horse_fallback)
		iNumLeftToPlace = self:PlaceSpecificNumberOfResources(self.horse_ID, horse_amt, 1, 1, -1, 0, 0, shuf_list);
	end
	if placed_oil == false and table.maxn(oil_fallback) > 0 then
		shuf_list = GetShuffledCopyOfTable(oil_fallback)
		iNumLeftToPlace = self:PlaceSpecificNumberOfResources(self.oil_ID, oil_amt, 1, 1, -1, 0, 0, shuf_list);
	end
	--START MODIFICATION
	if placed_coal == false and table.maxn(coal_fallback) > 0 then
		shuf_list = GetShuffledCopyOfTable(coal_fallback)
		iNumLeftToPlace = self:PlaceSpecificNumberOfResources(self.coal_ID, coal_amt, 1, 1, -1, 0, 0, shuf_list);
	end
	if placed_alum == false and table.maxn(alum_fallback) > 0 then
		shuf_list = GetShuffledCopyOfTable(alum_fallback)
		iNumLeftToPlace = self:PlaceSpecificNumberOfResources(self.aluminum_ID, alum_amt, 1, 1, -1, 0, 0, shuf_list);
	end
	--END MODIFICATION
end
------------------------------------------------------------------------------

------------------------------------------------------------------------------
function GetMapScriptInfo()
	local world_age, temperature, rainfall, sea_level, resources = GetCoreMapOptions()
	return {
		Name = "Vanilla Pangaea v1.0 Reroll stringy maps 2.3",
		Description = "Vanilla Pangaea v1.0 (coal and aluminum guaranteed). A landmass with a huge inland sea or a stringy shape is thrown away and rolled again (normal lakes stay, water iced in at the poles does not count).",
		IsAdvancedMap = false,
		SupportsMultiplayer = true,
		IconIndex = 0,
		SortIndex = 2,
		CustomOptions = {world_age, temperature, rainfall, sea_level, resources},
	}
end
------------------------------------------------------------------------------

------------------------------------------------------------------------------
------------------------------------------------------------------------------
------------------------------------------------------------------------------
-- REROLL CHECK (the only addition to the game's Pangaea)
-- Looks at the finished land/water layer (before coasts, rivers, lakes and
-- features are added) and says whether to roll it again. Normal lakes are fine:
-- only closed water of inland-sea size counts, never water iced in at the poles.
-- Nothing on the map is changed here.
------------------------------------------------------------------------------
PANGAEA_REROLL_MAX_TRIES = 60;      -- after this many rolls the last one is kept
-- Limits set on 132 real league games (Vanilla Pangaea, 2026-12): about 1 map in 5 is rolled again.
PANGAEA_REROLL_LAKE_SHARE = 0.035;  -- inland sea (closed water) bigger than 3.5% of the land (at least 28 tiles) = reroll
PANGAEA_REROLL_LAKE_MIN = 28;
PANGAEA_REROLL_ARM_SHARE = 0.12;    -- thin arm bigger than 12% of the land (at least 60 tiles) = stringy
PANGAEA_REROLL_ARM_MIN = 60;
PANGAEA_REROLL_THICK_SHARE = 0.28;  -- under this share of land 3+ tiles from water = thin all over
PANGAEA_REROLL_POLAR_SHARE = 0.12;  -- water reaching the top/bottom 12% of rows (min 3) = iced in, never an inland sea
------------------------------------------------------------------------------
local function RerollNeighbours(i, W)
	local x, y = i % W, math.floor(i / W);
	local out = {};
	for dir = 0, 5 do
		local p = Map.PlotDirection(x, y, dir);
		if p ~= nil then out[#out + 1] = p:GetY() * W + p:GetX(); end
	end
	return out;
end
------------------------------------------------------------------------------
-- Breadth-first walk over the tiles allowed by ok(i); returns distances and the farthest tile.
local function RerollWalk(starts, ok, W)
	local dist, q, k = {}, {}, 1;
	for _, s in ipairs(starts) do dist[s] = 0; q[#q + 1] = s; end
	local far = starts[1];
	while k <= #q do
		local i = q[k]; k = k + 1;
		if dist[i] > dist[far] then far = i; end
		for _, n in ipairs(RerollNeighbours(i, W)) do
			if dist[n] == nil and ok(n) then dist[n] = dist[i] + 1; q[#q + 1] = n; end
		end
	end
	return dist, far, q;
end
------------------------------------------------------------------------------
function PangaeaRerollCheck(biggest_area)
	local W, H = Map.GetGridSize();
	local N = W * H;
	local water, land = {}, {};
	local iBigID = biggest_area:GetID();
	local nLand = 0;
	for i = 0, N - 1 do
		local plot = Map.GetPlotByIndex(i);
		water[i] = plot:IsWater();
		if not water[i] then nLand = nLand + 1; if plot:GetArea() == iBigID then land[i] = true; end end
	end

	-- 1. Inland water. "Open" water has 3+ water neighbours; the open sea is walked from the
	--    top and bottom rows through open water only, so a lake joined to the sea by a
	--    1-tile channel still counts as inland. Every water body the walk never reaches is inland.
	local nWaterNb = {};
	for i = 0, N - 1 do
		if water[i] then
			local c = 0;
			for _, n in ipairs(RerollNeighbours(i, W)) do if water[n] then c = c + 1; end end
			nWaterNb[i] = c;
		end
	end
	local reached, q, k = {}, {}, 1;
	for x = 0, W - 1 do
		for _, y in ipairs({0, H - 1}) do
			local i = y * W + x;
			if water[i] and not reached[i] then reached[i] = true; q[#q + 1] = i; end
		end
	end
	while k <= #q do
		local i = q[k]; k = k + 1;
		if nWaterNb[i] >= 3 then
			for _, n in ipairs(RerollNeighbours(i, W)) do
				if water[n] and not reached[n] then reached[n] = true; q[#q + 1] = n; end
			end
		end
	end
	-- Water in the polar rows (where the game puts ice) is never an inland sea: a body
	-- that reaches them is "iced in" at the top or bottom and does not count.
	local iPolarRows = math.max(3, math.floor(H * PANGAEA_REROLL_POLAR_SHARE + 0.5));
	local biggestLake = 0;
	local seen = {};
	for i = 0, N - 1 do
		if water[i] and not reached[i] and not seen[i] then
			local _, _, body = RerollWalk({i}, function(n) return water[n] and not reached[n] end, W);
			local bPolar = false;
			for _, j in ipairs(body) do
				seen[j] = true;
				local y = math.floor(j / W);
				if y < iPolarRows or y >= H - iPolarRows then bPolar = true; end
			end
			if not bPolar and #body > biggestLake then biggestLake = #body; PangaeaReroll_LakeTiles = body; end
		end
	end
	local lakeLimit = math.max(PANGAEA_REROLL_LAKE_MIN, math.floor(nLand * PANGAEA_REROLL_LAKE_SHARE));

	-- 2. Stringy shape, on the Pangaea itself.
	--    a) length: the longest shortest walk across the land (two sweeps), against the
	--       square root of its size (only written to the log, it does not decide);
	--    b) thickness: the share of its tiles 3 or more tiles away from any water.
	local landList = {};
	for i = 0, N - 1 do if land[i] then landList[#landList + 1] = i; end end
	local nBig = #landList;
	local isLand = function(n) return land[n] == true; end
	local _, a = RerollWalk({landList[1]}, isLand, W);
	local distB, b = RerollWalk({a}, isLand, W);
	local length = distB[b];
	local ratio = length / math.sqrt(nBig);
	local shore = {};
	for _, i in ipairs(landList) do
		for _, n in ipairs(RerollNeighbours(i, W)) do if water[n] then shore[#shore + 1] = i; break; end end
	end
	local fromWater = RerollWalk(shore, isLand, W);
	local thick = 0;
	for _, i in ipairs(landList) do if fromWater[i] >= 2 then thick = thick + 1; end end
	local thickShare = thick / nBig;
	--    c) arms: land more than 2 tiles from any thick land (3+ from water) is a thin arm;
	--       the biggest connected arm is a snake when it is long.
	local core = {};
	for _, i in ipairs(landList) do if fromWater[i] >= 2 then core[#core + 1] = i; end end
	local fromCore = (#core > 0) and RerollWalk(core, isLand, W) or {};
	local arm, armSeen, armTiles = 0, {}, 0;
	for _, i in ipairs(landList) do
		if (fromCore[i] or 99) > 2 then armTiles = armTiles + 1; end
	end
	for _, i in ipairs(landList) do
		if (fromCore[i] or 99) > 2 and not armSeen[i] then
			local _, _, body = RerollWalk({i}, function(n) return land[n] and (fromCore[n] or 99) > 2 end, W);
			for _, j in ipairs(body) do armSeen[j] = true; end
			if #body > arm then arm = #body; PangaeaReroll_ArmTiles = body; end
		end
	end

	local armLimit = math.max(PANGAEA_REROLL_ARM_MIN, math.floor(nBig * PANGAEA_REROLL_ARM_SHARE));
	local bLake = biggestLake > lakeLimit;
	local bArm = arm > armLimit;
	local bThin = thickShare < PANGAEA_REROLL_THICK_SHARE;
	local why = string.format("land %d, inland sea %d (limit %d), thin arm %d (limit %d), thick land %.0f%% (min %.0f%%), length %.2f%s%s%s",
		nBig, biggestLake, lakeLimit, arm, armLimit, 100 * thickShare, 100 * PANGAEA_REROLL_THICK_SHARE, ratio,
		bLake and " LAKE" or "", bArm and " SNAKE" or "", bThin and " THIN" or "");
	PangaeaReroll_Last = { lake = biggestLake, lakeLimit = lakeLimit, ratio = ratio, thick = thickShare, land = nBig, arm = arm, armShare = armTiles / nBig };
	if PANGAEA_REROLL_MEASURE_ONLY then return false, why; end
	return (bLake or bArm or bThin), why;
end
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
	local iWaterThreshold, biggest_area, iNumTotalLandTiles, iNumBiggestAreaTiles, iBiggestID;
	while done == false do
		local grain_dice = Map.Rand(7, "Continental Grain roll - LUA Pangaea");
		if grain_dice < 4 then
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
		iWaterThreshold = self.continentsFrac:GetHeight(water_percent);
		
		iNumTotalLandTiles = 0;
		for x = 0, self.iNumPlotsX - 1 do
			for y = 0, self.iNumPlotsY - 1 do
				local i = y * self.iNumPlotsX + x;
				local val = self.continentsFrac:GetHeight(x, y);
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
		if iNumBiggestAreaTiles >= iNumTotalLandTiles * 0.84 then
			done = true;
			iBiggestID = biggest_area:GetID();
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
			local val = self.continentsFrac:GetHeight(x, y);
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

	return self.plotTypes;
end
------------------------------------------------------------------------------

------------------------------------------------------------------------------
function GeneratePlotTypes()
	-- Plot generation customized to ensure enough land belongs to the Pangaea.
	print("Generating Plot Types (Lua Pangaea) ...");
	
	-- Reroll: the finished land/water layer (after the game's shift toward a pole) is
	-- checked, and a new one is made while it has a huge inland sea or a stringy shape.
	local plotTypes;
	for iTry = 1, PANGAEA_REROLL_MAX_TRIES do
		local fractal_world = PangaeaFractalWorld.Create();
		plotTypes = fractal_world:GeneratePlotTypes();
		SetPlotTypes(plotTypes);
		Map.RecalculateAreas();
		local bad, why = PangaeaRerollCheck(Map.FindBiggestArea(false));
		print("Pangaea Reroll - landmass " .. iTry .. ": " .. why .. (bad and "  -> REROLL" or "  -> keep"));
		if not bad then break; end
		if iTry == PANGAEA_REROLL_MAX_TRIES then print("Pangaea Reroll - gave up, keeping the last landmass"); end
	end
	
	SetPlotTypes(plotTypes);
	GenerateCoasts();
end
------------------------------------------------------------------------------
function GenerateTerrain()
	
	-- Get Temperature setting input by user.
	local temp = Map.GetCustomOption(2)
	if temp == 4 then
		temp = 1 + Map.Rand(3, "Random Temperature - Lua");
	end

	local args = {temperature = temp};
	local terraingen = TerrainGenerator.Create(args);

	terrainTypes = terraingen:GenerateTerrain();
	
	SetTerrainTypes(terrainTypes);
end
------------------------------------------------------------------------------
function AddFeatures()
	print("Adding Features (Lua Pangaea) ...");

	-- Get Rainfall setting input by user.
	local rain = Map.GetCustomOption(3)
	if rain == 4 then
		rain = 1 + Map.Rand(3, "Random Rainfall - Lua");
	end
	
	local args = {rainfall = rain}
	local featuregen = FeatureGenerator.Create(args);

	-- False parameter removes mountains from coastlines.
	featuregen:AddFeatures(false);
end
------------------------------------------------------------------------------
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
	
	print("Dividing the map in to Regions.");
	-- Regional Division Method 1: Biggest Landmass
	local args = {
		method = 1,
		resources = res,
		};
	start_plot_database:GenerateRegions(args)

	print("Choosing start locations for civilizations.");
	start_plot_database:ChooseLocations()
	
	print("Normalizing start locations and assigning them to Players.");
	start_plot_database:BalanceAndAssign()

	print("Placing Natural Wonders.");
	start_plot_database:PlaceNaturalWonders()

	print("Placing Resources and City States.");
	start_plot_database:PlaceResourcesAndCityStates()

	KekRecordRegionalLuxuries(start_plot_database);
end
------------------------------------------------------------------------------
