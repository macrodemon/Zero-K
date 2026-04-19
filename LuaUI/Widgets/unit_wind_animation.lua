function widget:GetInfo()
	return {
		name    = "Wind Turbine Animation",
		desc    = "Animates wind generator fan and cradle client-side. Disable on low-end systems to improve performance.",
		author  = "ZK",
		date    = "2024",
		license = "GNU GPL v2",
		layer   = 0,
		enabled = true,
	}
end

--------------------------------------------------------------------------------
-- Settings — exposed in the ZK options menu
--------------------------------------------------------------------------------

options_path  = 'Settings/Graphics/Effects'
options_order = { 'windanimation' }

-- windUnits and resetPieces are declared before the options table so the
-- OnChange closure captures live upvalue slots rather than nil globals.

-- [unitID] = {fanPiece, cradlePiece, fanAngle, cradleAngle, baseDir}
local windUnits = {}

-- Forward declaration so resetPieces is in scope for the OnChange closure.
local resetPieces

options = {
	windanimation = {
		name  = 'Wind Turbine Animation',
		desc  = 'Enables spinning fan and rotating cradle on Wind Generators. Disable on low-end systems to improve performance.',
		type  = 'bool',
		value = true,
		OnChange = function(self)
			if self.value then
				widgetHandler:UpdateCallIn("Update")
			else
				-- Stop animating and reset all tracked pieces to their rest position.
				widgetHandler:RemoveCallIn("Update")
				for unitID, data in pairs(windUnits) do
					resetPieces(unitID, data)
				end
			end
		end,
	},
}

--------------------------------------------------------------------------------
-- Locals
--------------------------------------------------------------------------------

local windUnitDefID = UnitDefNames['energywind'] and UnitDefNames['energywind'].id

local FAN_PIECE    = 'fan'
local CRADLE_PIECE = 'cradle'

local spGetUnitRulesParam  = Spring.GetUnitRulesParam
local spGetGameRulesParam  = Spring.GetGameRulesParam
local spGetUnitPieceMap    = Spring.GetUnitPieceMap
local spSetUnitPieceMatrix = Spring.SetUnitPieceMatrix  -- nil in current engine; see Initialize()
local spGetUnitHealth      = Spring.GetUnitHealth
local spGetUnitDefID       = Spring.GetUnitDefID

local cos = math.cos
local sin = math.sin
local pi  = math.pi
local tau = math.pi * 2

-- Cradle turn rate toward the wind heading (rad/frame at 30 fps equivalent).
local CRADLE_TURN_RATE = math.rad(20)

--------------------------------------------------------------------------------
-- Piece matrix helpers
--
-- Spring.SetUnitPieceMatrix expects a column-major 4×4 matrix (16 values):
--   col0 = right   vector : {Xx, Xy, Xz, 0}
--   col1 = up      vector : {Yx, Yy, Yz, 0}
--   col2 = forward vector : {Zx, Zy, Zz, 0}
--   col3 = translation    : {tx, ty, tz,  1}
-- Flat layout (column-major, 1-based Lua indices):
--   [1..4] col0,  [5..8] col1,  [9..12] col2,  [13..16] col3
--------------------------------------------------------------------------------

-- Rotation around the local Y axis (cradle yaw toward wind heading).
local function rotMatY(a)
	local c, s = cos(a), sin(a)
	return {
		 c, 0, s, 0,   -- col0: right vector
		 0, 1, 0, 0,   -- col1: up vector
		-s, 0, c, 0,   -- col2: forward vector
		 0, 0, 0, 1,   -- col3: translation (none)
	}
end

-- Rotation around the local Z axis (fan spin).
local function rotMatZ(a)
	local c, s = cos(a), sin(a)
	return {
		 c, s, 0, 0,   -- col0: right vector
		-s, c, 0, 0,   -- col1: up vector
		 0, 0, 1, 0,   -- col2: forward vector
		 0, 0, 0, 1,   -- col3: translation (none)
	}
end

local identityMatrix = {
	1, 0, 0, 0,
	0, 1, 0, 0,
	0, 0, 1, 0,
	0, 0, 0, 1,
}

-- Assign the forward-declared resetPieces function.
resetPieces = function(unitID, data)
	if data.fanPiece then
		spSetUnitPieceMatrix(unitID, data.fanPiece, identityMatrix)
	end
	if data.cradlePiece then
		spSetUnitPieceMatrix(unitID, data.cradlePiece, identityMatrix)
	end
end

--------------------------------------------------------------------------------
-- Unit tracking
--------------------------------------------------------------------------------

local function addUnit(unitID)
	-- Only wind generators (not tidal) are handled here.
	-- Tidal animation remains in the unit script (BobTidal).
	if spGetUnitRulesParam(unitID, "isWind") ~= 1 then return end

	local pieceMap = spGetUnitPieceMap(unitID)
	if not pieceMap then return end

	windUnits[unitID] = {
		fanPiece    = pieceMap[FAN_PIECE],
		cradlePiece = pieceMap[CRADLE_PIECE],
		fanAngle    = 0,
		cradleAngle = 0,
		baseDir     = spGetUnitRulesParam(unitID, "windBaseDir") or 0,
	}
end

function widget:UnitFinished(unitID, unitDefID, unitTeam)
	if unitDefID ~= windUnitDefID then return end
	addUnit(unitID)
end

function widget:UnitDestroyed(unitID, unitDefID, unitTeam)
	windUnits[unitID] = nil
end

--------------------------------------------------------------------------------
-- Animation update — runs every frame when animation is enabled
--------------------------------------------------------------------------------

function widget:Update(dt)
	local windStrength = spGetGameRulesParam("WindStrength") or 0
	local windHeading  = spGetGameRulesParam("WindHeading")  or 0
	local windMax      = spGetGameRulesParam("WindMax")      or 2.5

	for unitID, data in pairs(windUnits) do
		-- Fan speed replicates the original SpinWind calculation:
		--   fanSpeed = minWind + WindStrength * (windMax - minWind)
		local minWind  = spGetUnitRulesParam(unitID, "minWind") or 0
		local fanSpeed = minWind + windStrength * (windMax - minWind)
		data.fanAngle  = data.fanAngle - fanSpeed * dt  -- negative = clockwise

		-- Cradle turns smoothly toward the wind heading, offset by baseDir so
		-- each turbine faces correctly relative to its randomly-rotated base piece.
		local target     = windHeading - data.baseDir + pi
		local diff       = ((target - data.cradleAngle + pi) % tau) - pi
		data.cradleAngle = data.cradleAngle + diff * math.min(1, dt * CRADLE_TURN_RATE)

		if data.fanPiece then
			spSetUnitPieceMatrix(unitID, data.fanPiece, rotMatZ(data.fanAngle))
		end
		if data.cradlePiece then
			spSetUnitPieceMatrix(unitID, data.cradlePiece, rotMatY(data.cradleAngle))
		end
	end
end

--------------------------------------------------------------------------------
-- Initialise — also handles /luaui reload with units already on the map
--------------------------------------------------------------------------------

function widget:Initialize()
	if not windUnitDefID then
		Spring.Echo("[unit_wind_animation] energywind unitDef not found, removing widget")
		widgetHandler:RemoveWidget(self)
		return
	end

	-- Spring.SetUnitPieceMatrix is only registered in synced LuaRules and unit
	-- script contexts in the current engine build (2025.06.21).  It is nil here.
	-- This widget requires the engine to expose SetUnitPieceMatrix to LuaUI so
	-- that per-player animation toggling is possible without affecting the synced
	-- simulation.  Please see: https://github.com/beyond-all-reason/RecoilEngine
	if not spSetUnitPieceMatrix then
		Spring.Echo("[unit_wind_animation] Spring.SetUnitPieceMatrix is not available in LuaUI context.")
		Spring.Echo("[unit_wind_animation] Per-player piece animation requires this API to be exposed to LuaUI.")
		Spring.Echo("[unit_wind_animation] Falling back to synced unit-script animation (scripts/energywind.lua).")
		widgetHandler:RemoveWidget(self)
		return
	end

	local allUnits = Spring.GetAllUnits()
	for _, unitID in ipairs(allUnits) do
		if spGetUnitDefID(unitID) == windUnitDefID then
			local _, _, _, _, buildProgress = spGetUnitHealth(unitID)
			if buildProgress and buildProgress >= 1 then
				addUnit(unitID)
			end
		end
	end

	if not options.windanimation.value then
		widgetHandler:RemoveCallIn("Update")
	end
end
