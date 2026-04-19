local base, fan, cradle, flaot = piece('base', 'fan', 'cradle', 'flaot')
include "constants.lua"

local baseDirection

local smokePiece = {base}

local hpi = math.pi*0.5

local waterFanSpin = math.rad(30)

local SIG_ANIM = 1
local isWind, baseWind, rangeWind

local rand = math.random
local function BobTidal()
	SetSignalMask(SIG_ANIM)
	-- Body movement models being somewhat free-floating upon the waves
	local bodySpinSpeed = 0
	while true do
		bodySpinSpeed = 0.99*bodySpinSpeed + (rand() - 0.5) * 0.016
		Spin(cradle, y_axis, bodySpinSpeed)
		Spin(fan, z_axis, waterFanSpin + bodySpinSpeed)

		Move(cradle, x_axis, rand(-2,2), 0.3)
		Move(cradle, y_axis, rand(-2,2) * 0.5 - 51, 0.2)
		Move(cradle, z_axis, rand(-2,2), 0.3)
		Sleep(1000)
	end
end

-- Spins the fan and turns the cradle toward the current wind heading.
local function SpinWind()
	SetSignalMask(SIG_ANIM)
	while true do
		local windStrength = Spring.GetGameRulesParam("WindStrength") or 0
		local windHeading  = Spring.GetGameRulesParam("WindHeading")  or 0
		local fanSpeed = baseWind + windStrength * rangeWind
		Spin(fan, z_axis, -fanSpeed)
		Turn(cradle, y_axis, windHeading - baseDirection + math.pi, math.rad(20))
		Sleep(10 * 33)  -- re-evaluate every ~10 frames
	end
end

function InitializeWind()
	isWind, baseWind, rangeWind = GG.SetupWindmill(unitID)
	if not isWind then
		StartThread(BobTidal)
		Hide(base)
		Hide(flaot)
		Move(cradle, y_axis, -51)
		Turn(fan, x_axis, hpi)
		Move(fan, z_axis, 9)
		Move(fan, y_axis, -5)
	else
		StartThread(SpinWind)
	end
end

function SetTidalEnabled(enabled)
	Signal(SIG_ANIM)
	if enabled then
		StartThread(BobTidal)
	else
		StopSpin(fan, z_axis)
		StopSpin(cradle, y_axis)
	end
	Spring.SetUnitRulesParam(unitID, "selfIncomeChange", (enabled and 1) or 0)
	GG.UpdateUnitAttributes(unitID)
end

function SetWindParams(newMin, newRange)
	baseWind, rangeWind = newMin, newRange
end

-- Called by the gadget when a player toggles the wind animation setting.
-- Stops or restarts SpinWind without touching tidal generators.
function SetWindAnimEnabled(enabled)
	if not isWind then return end
	Signal(SIG_ANIM)
	if enabled then
		StartThread(SpinWind)
	end
end

function script.Create()
	StartThread(GG.Script.SmokeUnit, unitID, smokePiece)
	baseDirection = math.random() * math.tau
	Turn(base, y_axis, baseDirection)
	baseDirection = baseDirection + hpi * Spring.GetUnitBuildFacing(unitID)
	Spring.SetUnitRulesParam(unitID, "windBaseDir", baseDirection)
	InitializeWind()
end

local function CreateTidalWreck()
	local x,y,z = Spring.GetUnitPosition(unitID)
	local heading = Spring.GetUnitHeading(unitID)
	local team = Spring.GetUnitTeam(unitID)
	local featureID = Spring.CreateFeature("energywind_deadwater", x, y, z, heading + baseDirection*65536/math.tau, team)
	Spring.SetFeatureResurrect(featureID, "energywind")
end

function script.Killed(recentDamage, maxHealth)
	local severity = recentDamage / maxHealth
	if isWind then
		if severity <= 0.25 then
			Explode(base, SFX.SHATTER)
			Explode(fan, SFX.FALL + SFX.SMOKE + SFX.FIRE + SFX.EXPLODE_ON_HIT)
			Explode(base, SFX.SHATTER)
			return 1
		elseif severity <= 0.5 then
			Explode(base, SFX.SHATTER)
			Explode(fan, SFX.FALL + SFX.SMOKE + SFX.FIRE + SFX.EXPLODE_ON_HIT)
			Explode(cradle, SFX.SHATTER)
			return 1
		else
			Explode(base, SFX.SHATTER)
			Explode(fan, SFX.FALL + SFX.SMOKE + SFX.FIRE + SFX.EXPLODE_ON_HIT)
			Explode(cradle, SFX.SMOKE)
			return 2
		end
	else
		if severity <= 0.25 then
			--Explode(fan, SFX.SMOKE)
			--Explode(cradle, SFX.FIRE)
			CreateTidalWreck()
			return 3
		elseif severity <= 0.5 then
			--Explode(fan, SFX.FALL + SFX.SMOKE + SFX.FIRE + SFX.EXPLODE_ON_HIT)
			--Explode(cradle, SFX.SMOKE)
			CreateTidalWreck()
			return 3
		else
			Explode(fan, SFX.SHATTER)
			Explode(cradle, SFX.SHATTER)
			return 2
		end
	end
end
