--[[
    Rivals Aim Kill Script  (Expanded Edition)
    ============================================
    Combat  : Silent Aim, TriggerBot, Aimbot (camera), Hitbox Expander,
              No Recoil, No Spread, Full Auto, Auto Reload, Rapid Fire
    Visuals : ESP (Box / Name / Health / Distance / Tracer / Skeleton / Head Dot),
              FOV circle, Custom Crosshair
    Movement: Fly, WalkSpeed, Infinite Jump, No Clip, Anti-Aim (Spinbot)
    Camera  : Camera Distance (zoom), Field of View, First Person
    Misc    : Anti-AFK, Auto-Rejoin on death, FPS counter

    Core Rivals hook: ReplicatedStorage.Modules.Utility.Raycast
      -> player shots are identified by arg[4] == 999, arg[3] is the target
         direction/position which we override for silent aim.

    Requires a full executor (Drawing API, getrenv, etc.).
    Press RightControl to toggle the GUI.
]]

---------------------------------------------------------------------------
-- Services
---------------------------------------------------------------------------
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local Workspace         = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService  = game:GetService("UserInputService")
local TweenService      = game:GetService("TweenService")
local VirtualUser       = game:GetService("VirtualUser")
local LocalPlayer       = Players.LocalPlayer

local camera = Workspace.CurrentCamera

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local S = {
    -- Combat
    SilentAim        = true,
    Prediction       = true,         -- lead target by velocity
    PredictFactor    = 0.12,         -- seconds to predict ahead (ping comp)
    Aimbot           = false,
    AimbotInstant    = false,        -- skip lerp, snap directly onto target
    BonePriority     = true,         -- pick nearest visible bone, not just Head
    TriggerBot       = false,
    TriggerDelay     = 0.0,          -- 0 = instant
    BurstFire        = false,        -- fire 3 shots per trigger event
    BurstCount       = 3,
    BurstDelay       = 0.015,        -- seconds between burst shots
    AutoKill         = false,        -- spam remote kill/damage events
    KillAll          = false,        -- kill ALL enemies simultaneously
    KillAllDelay     = 0.0,          -- seconds between each kill wave (0 = instant loop)
    InfiniteAmmo     = false,        -- keep ammo at max always
    NoCooldown       = false,        -- zero weapon fire cooldown
    RemoteSpyActive  = true,         -- auto-detect real damage remote by hooking FireServer
    TeamCheck        = true,
    VisibleCheck     = false,
    FOV              = 180,
    TargetPart       = "Head",
    HitChance        = 100,
    AimbotSmooth     = 0.08,         -- lower = faster snap
    HitboxExpander   = 0,
    NoRecoil         = true,
    NoSpread         = true,
    FullAuto         = true,
    AutoReload       = false,
    RapidFire        = false,
    RapidFireRate    = 0.01,         -- fastest possible
    -- Visuals
    ShowFOV          = true,
    FOVDotColor      = Color3.fromRGB(255, 60, 60),
    ESPEnabled       = true,
    ESPBox           = true,
    ESPName          = true,
    ESPHealth        = true,
    ESPDistance      = true,
    ESPTracer        = false,
    ESPSkeleton      = false,
    ESPHeadDot       = true,
    ESPTeamColor     = true,
    ESPBoxColor      = Color3.fromRGB(255, 60, 60),
    ESPCrosshair     = false,
    CrosshairSize    = 12,
    CrosshairGap     = 3,
    CrosshairColor   = Color3.fromRGB(0, 255, 0),
    -- Movement
    Fly              = false,
    FlySpeed         = 50,
    WalkSpeedBoost   = false,
    WalkSpeedValue   = 32,
    InfiniteJump     = false,
    NoClip           = false,
    Spinbot          = false,
    SpinbotSpeed     = 10,
    BunnyHop         = false,       -- auto-jump while Space held
    -- Camera
    CamDistance      = 12,        -- default max zoom in studs (Rivals default ~12)
    CamFOV           = 70,        -- default field of view
    FirstPerson      = false,     -- lock to first person
    -- Visuals extras
    ESPWeapon        = true,      -- show weapon name above ESP box
    ESPAmmo          = true,      -- show ammo count
    RadarEnabled     = false,     -- 2D radar minimap
    RadarSize        = 160,       -- radar circle radius (px)
    RadarRange       = 150,       -- studs range shown on radar
    -- Anti-Aim extras
    AntiAimJitter    = false,     -- random yaw jitter
    JitterStrength   = 20,        -- degrees
    AntiAimPitch     = false,     -- flip pitch up/down
    PitchSpeed       = 8,         -- flip speed
    -- Misc
    AntiAFK          = true,
    AutoRejoin       = false,
    FpsCounter       = true,
    Enabled          = true,
}

local defaultCamDistance = LocalPlayer.CameraMaxZoomDistance
local defaultCamFOV = camera.FieldOfView

---------------------------------------------------------------------------
-- Camera: Distance (Zoom) / FOV / First Person – applied every frame
---------------------------------------------------------------------------
RunService.RenderStepped:Connect(function()
    if not S.Enabled then
        -- Restore defaults when script is disabled
        LocalPlayer.CameraMaxZoomDistance = defaultCamDistance
        LocalPlayer.CameraMinZoomDistance = 0
        camera.FieldOfView = defaultCamFOV
        return
    end

    -- Zoom / Camera Distance
    LocalPlayer.CameraMaxZoomDistance = S.CamDistance
    -- Allow pulling all the way in without snapping to 1st person
    LocalPlayer.CameraMinZoomDistance = S.FirstPerson and S.CamDistance or 0

    -- Field of View
    camera.FieldOfView = S.CamFOV

    -- First Person lock
    if S.FirstPerson then
        LocalPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
    else
        LocalPlayer.CameraMode = Enum.CameraMode.Classic
    end
end)

---------------------------------------------------------------------------
-- Load the Utility module (Rivals weapon core)
---------------------------------------------------------------------------
local Utility
local okUtil = pcall(function()
    Utility = require(ReplicatedStorage:WaitForChild("Modules").Utility)
end)
if not okUtil then warn("[Rivals] Could not load Modules.Utility") end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function isAlive(char)
    if not char then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    return hum and hum.Health > 0
end

local function isTeammate(plr)
    if not S.TeamCheck then return false end
    return plr.Team and LocalPlayer.Team and plr.Team == LocalPlayer.Team
end

local function getCharFromModel(m)
    -- Rivals may nest characters in workspace or in "HurtEffect" / other folders
    return m
end

local function getEnemies()
    local out, lpChar = {}, LocalPlayer.Character
    for _, child in Workspace:GetChildren() do
        if child:FindFirstChildOfClass("Humanoid") and child ~= lpChar and isAlive(child) then
            table.insert(out, child)
        elseif child.Name == "HurtEffect" then
            for _, h in child:GetChildren() do
                if h:IsA("Model") and h:FindFirstChild("HumanoidRootPart") and h ~= lpChar then
                    local hum = h:FindFirstChildOfClass("Humanoid")
                    if not hum or hum.Health > 0 then table.insert(out, h) end
                end
            end
        end
    end
    return out
end

local function worldToViewport(pos)
    local v, onScreen = camera:WorldToViewportPoint(pos)
    return Vector2.new(v.X, v.Y), onScreen, v.Z
end

local function isVisible(targetPart)
    if not S.VisibleCheck then return true end
    local origin = camera.CFrame.Position
    local params = RaycastParams.new()
    params.FilterDescendantsInstances = { LocalPlayer.Character }
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    local r = Workspace:Raycast(origin, targetPart.Position - origin, params)
    return not r or r.Instance:IsDescendantOf(targetPart.Parent)
end

local function getClosestTarget()
    local enemies = getEnemies()
    local closest, closestDist = nil, math.huge
    local center = Vector2.new(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)
    for _, char in enemies do
        local plr = Players:GetPlayerFromCharacter(char)
        if plr and isTeammate(plr) then continue end
        local part = char:FindFirstChild(S.TargetPart) or char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart")
        if not part then continue end
        if not isVisible(part) then continue end
        local pos, onScreen = worldToViewport(part.Position)
        if not onScreen then continue end
        local d = (center - pos).Magnitude
        if d > S.FOV then continue end
        if d < closestDist then closest, closestDist = char, d end
    end
    return closest
end

-- Velocity prediction: return predicted world position of a part
local partVelCache = {}  -- part -> {lastPos, lastTime}
local function getPredictedPos(part)
    local now = os.clock()
    local cache = partVelCache[part]
    local curPos = part.Position
    if cache then
        local dt = now - cache.t
        if dt > 0 and dt < 0.5 then
            local vel = (curPos - cache.pos) / dt
            local lead = S.PredictFactor
            partVelCache[part] = {pos = curPos, t = now}
            return curPos + vel * lead
        end
    end
    partVelCache[part] = {pos = curPos, t = now}
    return curPos
end

-- Bone priority: pick the visible bone closest to screen center
local BONES = {"Head","UpperTorso","LowerTorso","HumanoidRootPart","LeftUpperArm","RightUpperArm"}
local function getBestBone(char)
    if not S.BonePriority then
        return char:FindFirstChild(S.TargetPart) or char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart")
    end
    local center = Vector2.new(camera.ViewportSize.X/2, camera.ViewportSize.Y/2)
    local best, bestDist = nil, math.huge
    for _, boneName in BONES do
        local p = char:FindFirstChild(boneName)
        if not p then continue end
        if not isVisible(p) then continue end
        local sv, onScreen = worldToViewport(p.Position)
        if not onScreen then continue end
        local d = (center - sv).Magnitude
        if d < bestDist then best, bestDist = p, d end
    end
    return best or char:FindFirstChild("HumanoidRootPart")
end

---------------------------------------------------------------------------
-- Silent Aim hook  (prediction-aware, multi-pattern)
---------------------------------------------------------------------------
local oldRaycast
if Utility then
    oldRaycast = Utility.Raycast
    Utility.Raycast = function(...)
        local args = { ... }
        if S.Enabled and S.SilentAim and #args >= 4 and args[4] == 999 then
            if math.random(1, 100) <= S.HitChance then
                local target = getClosestTarget()
                if target then
                    local part = getBestBone(target)
                    if part then
                        args[3] = S.Prediction and getPredictedPos(part) or part.Position
                    end
                end
            end
        end
        return oldRaycast(table.unpack(args))
    end
end

-- Secondary hook: also intercept workspace.Raycast used by some weapons
local oldWSRaycast = Workspace.Raycast
Workspace.Raycast = function(self, origin, direction, params)
    if S.Enabled and S.SilentAim then
        local target = getClosestTarget()
        if target then
            local part = getBestBone(target)
            if part and math.random(1, 100) <= S.HitChance then
                local predictPos = S.Prediction and getPredictedPos(part) or part.Position
                direction = (predictPos - origin)
            end
        end
    end
    return oldWSRaycast(self, origin, direction, params)
end

---------------------------------------------------------------------------
-- Aimbot (camera) — instant snap or smooth, with velocity prediction
---------------------------------------------------------------------------
local aimConn = RunService.RenderStepped:Connect(function()
    if not (S.Enabled and S.Aimbot) then return end
    local target = getClosestTarget()
    if not target then return end
    local part = getBestBone(target)
    if not part then return end
    local aimPos = S.Prediction and getPredictedPos(part) or part.Position
    local goal = CFrame.new(camera.CFrame.Position, aimPos)
    if S.AimbotInstant then
        camera.CFrame = goal
    else
        camera.CFrame = camera.CFrame:Lerp(goal, 1 - S.AimbotSmooth)
    end
end)

---------------------------------------------------------------------------
-- TriggerBot — zero delay, optional burst fire
---------------------------------------------------------------------------
local lastShot = 0
local function fireOnce()
    if mouse1click then
        pcall(mouse1click)
    else
        pcall(function()
            UserInputService.InputBegan:Fire({
                UserInputType=Enum.UserInputType.MouseButton1,
                KeyCode=Enum.KeyCode.Unknown,
                Position=Vector3.new(), Delta=Vector3.new()
            }, false)
            task.wait(0.005)
            UserInputService.InputEnded:Fire({
                UserInputType=Enum.UserInputType.MouseButton1,
                KeyCode=Enum.KeyCode.Unknown,
                Position=Vector3.new(), Delta=Vector3.new()
            }, false)
        end)
    end
end

RunService.Heartbeat:Connect(function()
    if not (S.Enabled and S.TriggerBot) then return end
    local target = getClosestTarget()
    if not target then return end
    local now = os.clock()
    if now - lastShot < S.TriggerDelay then return end
    lastShot = now
    if S.BurstFire then
        task.spawn(function()
            for i = 1, S.BurstCount do
                fireOnce()
                if i < S.BurstCount then task.wait(S.BurstDelay) end
            end
        end)
    else
        fireOnce()
    end
end)

---------------------------------------------------------------------------
-- RemoteEvent Spy + Kill System
-- Strategy:
--   1. Hook FireServer/InvokeServer to capture the REAL damage remote & args
--   2. KillAll: parallel-spawn one kill-thread per enemy, fire simultaneously
--   3. AutoKill: single-target rapid fire on closest enemy
--   4. InfiniteAmmo + NoCooldown weapon patches
---------------------------------------------------------------------------

-- ── Remote Spy ──────────────────────────────────────────────────────────
-- Captures the first FireServer call that looks like a hit/damage event
-- so we can replay it on any target.
local spiedRemote    = nil   -- the RemoteEvent used for real shots
local spiedArgsFmt   = nil   -- function(victimChar) -> args table
local spiedRawArgs   = {}    -- last captured raw args (for reference)

local function hookRemoteSpy()
    -- Hook every RemoteEvent's FireServer method via __namecall
    local mt = getrawmetatable and getrawmetatable(game)
    if not mt then return end
    local oldNamecall = mt.__namecall
    setreadonly(mt, false)
    mt.__namecall = function(self, ...)
        local method = getnamecallmethod and getnamecallmethod() or ""
        if (method == "FireServer" or method == "InvokeServer") and self:IsA("RemoteEvent") then
            local args = {...}
            -- Heuristic: damage remote will carry a BasePart or Player + a large number
            local hasTarget, hasDmg = false, false
            for _, v in args do
                if typeof(v) == "Instance" and (v:IsA("BasePart") or v:IsA("Player") or v:IsA("Model")) then hasTarget = true end
                if typeof(v) == "number" and v > 50 then hasDmg = true end
            end
            if hasTarget and hasDmg and not spiedRemote then
                spiedRemote = self
                spiedRawArgs = args
                -- Build a function that reconstructs args for any victim
                -- Try to find which arg index held the victim reference
                local victimIdx = nil
                for i, v in args do
                    if typeof(v) == "Instance" and (v:IsA("BasePart") or v:IsA("Model") or v:IsA("Player")) then
                        victimIdx = i
                        break
                    end
                end
                spiedArgsFmt = function(victimChar)
                    local newArgs = {}
                    for i, v in spiedRawArgs do newArgs[i] = v end
                    if victimIdx then
                        local plr = Players:GetPlayerFromCharacter(victimChar)
                        local head = victimChar:FindFirstChild("Head")
                        local hrp  = victimChar:FindFirstChild("HumanoidRootPart")
                        -- replace victim reference with correct one
                        if typeof(spiedRawArgs[victimIdx]) == "Instance" then
                            if spiedRawArgs[victimIdx]:IsA("Player") then
                                newArgs[victimIdx] = plr or victimChar
                            elseif spiedRawArgs[victimIdx]:IsA("BasePart") then
                                newArgs[victimIdx] = head or hrp or victimChar:FindFirstChildOfClass("BasePart")
                            else
                                newArgs[victimIdx] = victimChar
                            end
                        end
                    end
                    return newArgs
                end
                warn("[RivalsKill] Remote spy captured: " .. self:GetFullName())
            end
        end
        return oldNamecall(self, ...)
    end
    setreadonly(mt, true)
end
pcall(hookRemoteSpy)

-- ── Broad remote scan (fallback) ────────────────────────────────────────
local dmgRemotes = {}
task.spawn(function()
    for _, obj in ReplicatedStorage:GetDescendants() do
        if obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction") then
            local n = obj.Name:lower()
            if n:find("damage") or n:find("kill") or n:find("hit")
            or n:find("hurt")  or n:find("shoot") or n:find("fire")
            or n:find("bullet") or n:find("attack") then
                table.insert(dmgRemotes, obj)
            end
        end
    end
end)

-- ── Core: kill one character ─────────────────────────────────────────────
local function killChar(char)
    local plr  = Players:GetPlayerFromCharacter(char)
    local head = char:FindFirstChild("Head")
    local hrp  = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    -- Method 1: replay spied real remote (most reliable)
    if spiedRemote and spiedArgsFmt then
        pcall(function()
            local args = spiedArgsFmt(char)
            spiedRemote:FireServer(table.unpack(args))
        end)
    end

    -- Method 2: blast all scanned remotes with every known arg pattern
    for _, remote in dmgRemotes do
        pcall(function()
            if remote:IsA("RemoteEvent") then
                remote:FireServer(plr, 999, head or hrp, (head or hrp).Position, Vector3.new(0,-1,0))
                remote:FireServer(char, 999, head or hrp)
                remote:FireServer(head or hrp, 999)
                remote:FireServer(plr, 9999)
            elseif remote:IsA("RemoteFunction") then
                remote:InvokeServer(plr, 999, head or hrp)
            end
        end)
    end

    -- Method 3: direct Humanoid (client-side, works if server trusts client HP)
    pcall(function()
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then hum.Health = 0 end
    end)
end

-- ── KillAll: kill every enemy in parallel, same frame ───────────────────
local lastKillAll = 0
RunService.Heartbeat:Connect(function()
    if not (S.Enabled and S.KillAll) then return end
    local now = os.clock()
    if now - lastKillAll < S.KillAllDelay then return end
    lastKillAll = now
    local enemies = getEnemies()
    for _, char in enemies do
        local plr = Players:GetPlayerFromCharacter(char)
        if plr and isTeammate(plr) then continue end
        if not isAlive(char) then continue end
        task.spawn(killChar, char)   -- fire all in parallel, same heartbeat
    end
end)

-- ── AutoKill: single closest target rapid fire ───────────────────────────
local lastKill = 0
RunService.Heartbeat:Connect(function()
    if not (S.Enabled and S.AutoKill) then return end
    local now = os.clock()
    if now - lastKill < 0.04 then return end
    lastKill = now
    local target = getClosestTarget()
    if not target then return end
    killChar(target)
end)

-- ── Infinite Ammo + No Cooldown ─────────────────────────────────────────
local ammoNames = {"Ammo","CurrentAmmo","Mag","Bullets","AmmoInMag","ClipAmmo"}
local maxAmmoNames = {"MaxAmmo","MagSize","MaxMag","MaxBullets","ClipSize"}
local cdNames = {"Cooldown","FireCooldown","ShootCooldown","AttackCooldown","Delay","FireDelay","Rate"}

RunService.Heartbeat:Connect(function()
    if not (S.Enabled and (S.InfiniteAmmo or S.NoCooldown)) then return end
    local char = LocalPlayer.Character
    if not char then return end
    local tool = char:FindFirstChildOfClass("Tool")
    if not tool then return end

    if S.InfiniteAmmo then
        -- ValueBase approach
        for _, name in ammoNames do
            local v = tool:FindFirstChild(name)
            if v and v:IsA("ValueBase") then
                -- find max
                local maxV = 999
                for _, mn in maxAmmoNames do
                    local mv = tool:FindFirstChild(mn)
                    if mv and mv:IsA("ValueBase") then maxV = mv.Value break end
                end
                if v.Value < maxV then v.Value = maxV end
            end
        end
        -- Attribute approach
        for _, name in ammoNames do
            local av = tool:GetAttribute(name)
            if av ~= nil and type(av) == "number" and av < 999 then
                pcall(function() tool:SetAttribute(name, 999) end)
            end
        end
    end

    if S.NoCooldown then
        for _, name in cdNames do
            local v = tool:FindFirstChild(name)
            if v and v:IsA("ValueBase") then v.Value = 0 end
            pcall(function()
                local av = tool:GetAttribute(name)
                if av ~= nil and type(av) == "number" then tool:SetAttribute(name, 0) end
            end)
        end
        -- Also patch module tables (already handled in patchWeapon above for recoil/spread,
        -- extend to cooldown keys)
        for mod, _ in pairs(weaponModules) do
            if typeof(mod) == "table" then
                for k, v in pairs(mod) do
                    if typeof(v) == "number" and tostring(k):lower():find("cool") then
                        mod[k] = 0
                    end
                    if typeof(v) == "number" and tostring(k):lower():find("delay") then
                        mod[k] = 0
                    end
                end
            end
        end
    end
end)

---------------------------------------------------------------------------
-- Hitbox Expander (resize enemy body parts)
---------------------------------------------------------------------------
local originalSizes = {}
local function applyHitbox()
    if not (S.Enabled and S.HitboxExpander > 0) then return end
    for _, char in getEnemies() do
        for _, part in char:GetChildren() do
            if part:IsA("BasePart") then
                if not originalSizes[part] then originalSizes[part] = part.Size end
                part.Size = originalSizes[part] + Vector3.new(S.HitboxExpander, S.HitboxExpander, S.HitboxExpander)
            end
        end
    end
end
local function resetHitbox()
    for part, size in pairs(originalSizes) do
        if part and part.Parent then part.Size = size end
    end
    table.clear(originalSizes)
end
RunService.Heartbeat:Connect(applyHitbox)

---------------------------------------------------------------------------
-- No Recoil / No Spread / Full Auto / Rapid Fire
-- We hook the weapon's recoil/spread properties on the client and
-- simulate rapid fire by forcing fire button.
---------------------------------------------------------------------------
local weaponModules = {}
local function patchWeapon(mod)
    if typeof(mod) ~= "table" or weaponModules[mod] then return end
    weaponModules[mod] = true
    -- Common patterns: recoil/spread tables or functions returning values
    for k, v in pairs(mod) do
        if typeof(v) == "number" then
            local lk = k:lower()
            if lk:find("recoil") or lk:find("kick") then mod[k] = 0 end
            if lk:find("spread") then mod[k] = 0 end
        end
    end
    -- Hook __index to zero out recoil/spread fields at read time
    local mt = getrawmetatable and getrawmetatable(mod)
    if mt and type(mt.__index) == "function" then
        local old = mt.__index
        setreadonly(mt, false)
        mt.__index = function(t, key)
            local val = old(t, key)
            if S.NoRecoil and typeof(val) == "number" and tostring(key):lower():find("recoil") then return 0 end
            if S.NoSpread and typeof(val) == "number" and tostring(key):lower():find("spread") then return 0 end
            return val
        end
        setreadonly(mt, true)
    end
end

-- Try to patch weapon modules found in ReplicatedStorage
task.spawn(function()
    for _, mod in ReplicatedStorage:GetDescendants() do
        if mod:IsA("ModuleScript") then
            local name = mod.Name:lower()
            if name:find("weapon") or name:find("gun") or name:find("recoil") or name:find("spread") then
                local ok, m = pcall(require, mod)
                if ok then patchWeapon(m) end
            end
        end
    end
end)

-- Full Auto + Rapid Fire: hook the fire rate by spamming the shoot input
-- when mouse1 is held and a target/weapon is present.
local lastRapid = 0
RunService.Heartbeat:Connect(function()
    if not (S.Enabled and (S.FullAuto or S.RapidFire)) then return end
    if not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then return end
    local now = os.clock()
    local delay = S.RapidFire and S.RapidFireRate or 0.06
    if now - lastRapid < delay then return end
    lastRapid = now
    if mouse1click then pcall(mouse1click) end
end)

-- Auto Reload: when ammo reaches 0, force reload (R key)
RunService.Heartbeat:Connect(function()
    if not (S.Enabled and S.AutoReload) then return end
    local char = LocalPlayer.Character
    if not char then return end
    local tool = char:FindFirstChildOfClass("Tool")
    if not tool then return end
    -- Many Rivals weapons store ammo in attributes / values named "Ammo", "CurrentAmmo", "Mag"
    local ammo = tool:FindFirstChild("Ammo") or tool:FindFirstChild("CurrentAmmo") or tool:FindFirstChild("Mag")
    if ammo and ammo:IsA("ValueBase") and ammo.Value <= 0 then
        VirtualUser:CaptureController()
        VirtualUser:SendKeyEvent(true, Enum.KeyCode.R, false, game)
        task.wait(0.05)
        VirtualUser:SendKeyEvent(false, Enum.KeyCode.R, false, game)
    end
end)

---------------------------------------------------------------------------
-- ESP (using Drawing API)
---------------------------------------------------------------------------
local drawings = {}
local function newDrawing(class, props)
    local d = Drawing.new(class)
    for k, v in pairs(props or {}) do d[k] = v end
    table.insert(drawings, d)
    return d
end

local espData = {}  -- char -> {box, name, health, dist, tracer, skeleton={}, head}

local function getESPColor(char)
    local plr = Players:GetPlayerFromCharacter(char)
    if S.ESPTeamColor and plr and plr.TeamColor then return plr.TeamColor.Color end
    return S.ESPBoxColor
end

local function ensureESPDrawings(char)
    if espData[char] then return espData[char] end
    local data = {
        box      = newDrawing("Square", {Color = S.ESPBoxColor, Thickness = 1, Filled = false, Visible = false, Transparency = 1}),
        name     = newDrawing("Text", {Color = Color3.new(1,1,1), Size = 13, Center = true, Outline = true, Visible = false, Font = 2}),
        health   = newDrawing("Text", {Color = Color3.fromRGB(80, 255, 80), Size = 12, Center = true, Outline = true, Visible = false, Font = 2}),
        dist     = newDrawing("Text", {Color = Color3.new(1,1,1), Size = 12, Center = true, Outline = true, Visible = false, Font = 2}),
        tracer   = newDrawing("Line", {Color = S.ESPBoxColor, Thickness = 1, Visible = false}),
        head     = newDrawing("Circle", {Color = S.ESPBoxColor, Thickness = 1, Radius = 4, Filled = false, Visible = false, NumSides = 16}),
        skeleton = {},
    }
    espData[char] = data
    return data
end

local bodyBones = {
    {"Head","UpperTorso"}, {"UpperTorso","LowerTorso"},
    {"UpperTorso","LeftUpperArm"}, {"LeftUpperArm","LeftLowerArm"},
    {"UpperTorso","RightUpperArm"}, {"RightUpperArm","RightLowerArm"},
    {"LowerTorso","LeftUpperLeg"}, {"LeftUpperLeg","LeftLowerLeg"},
    {"LowerTorso","RightUpperLeg"}, {"RightUpperLeg","RightLowerLeg"},
}

local function updateESP()
    if not (S.Enabled and S.ESPEnabled) then
        for char, d in pairs(espData) do
            d.box.Visible = false; d.name.Visible = false; d.health.Visible = false
            d.dist.Visible = false; d.tracer.Visible = false; d.head.Visible = false
            for _, l in pairs(d.skeleton) do l.Visible = false end
        end
        return
    end

    local lpChar = LocalPlayer.Character
    for _, char in getEnemies() do
        local plr = Players:GetPlayerFromCharacter(char)
        if plr and isTeammate(plr) then continue end

        local hrp = char:FindFirstChild("HumanoidRootPart")
        local head = char:FindFirstChild("Head")
        if not hrp then continue end

        -- Get bounding box via WorldToViewport on HRP + Head
        local headPos, headOn = worldToViewport(head and head.Position or hrp.Position)
        local legPos, legOn = worldToViewport((hrp.Position - Vector3.new(0, 3, 0)))
        if not headOn and not legOn then continue end

        local height = math.abs(headPos.Y - legPos.Y)
        local width = height * 0.6
        local centerX = (headPos.X + legPos.X) / 2
        local topY = math.min(headPos.Y, legPos.Y)

        local color = getESPColor(char)
        local d = ensureESPDrawings(char)

        if S.ESPBox then
            d.box.Visible = true
            d.box.Color = color
            d.box.Size = Vector2.new(width, height)
            d.box.Position = Vector2.new(centerX - width / 2, topY)
        else d.box.Visible = false end

        if S.ESPName and plr then
            d.name.Visible = true
            d.name.Text = plr.Name
            d.name.Position = Vector2.new(centerX, topY - 14)
        else d.name.Visible = false end

        local hum = char:FindFirstChildOfClass("Humanoid")
        if S.ESPHealth and hum then
            d.health.Visible = true
            local hp = math.floor(hum.Health)
            d.health.Text = hp .. "/" .. math.floor(hum.MaxHealth)
            d.health.Color = hp > hum.MaxHealth * 0.5 and Color3.fromRGB(80,255,80) or (hp > hum.MaxHealth * 0.25 and Color3.fromRGB(255,200,0) or Color3.fromRGB(255,60,60))
            d.health.Position = Vector2.new(centerX, topY + height + 2)
        else d.health.Visible = false end

        if S.ESPDistance then
            local dist = (camera.CFrame.Position - hrp.Position).Magnitude
            d.dist.Visible = true
            d.dist.Text = math.floor(dist) .. " studs"
            d.dist.Position = Vector2.new(centerX + width/2 + 40, topY + height/2)
        else d.dist.Visible = false end

        if S.ESPTracer then
            d.tracer.Visible = true
            d.tracer.Color = color
            d.tracer.From = Vector2.new(camera.ViewportSize.X/2, camera.ViewportSize.Y)
            d.tracer.To = Vector2.new(centerX, topY + height)
        else d.tracer.Visible = false end

        if S.ESPHeadDot and head then
            local hp, hs = worldToViewport(head.Position)
            if hs then
                d.head.Visible = true
                d.head.Color = color
                d.head.Position = hp
                d.head.Radius = 4
            else d.head.Visible = false end
        else d.head.Visible = false end

        if S.ESPSkeleton then
            local i = 1
            for _, pair in bodyBones do
                local p1, p2 = char:FindFirstChild(pair[1]), char:FindFirstChild(pair[2])
                if p1 and p2 then
                    local v1, o1 = worldToViewport(p1.Position)
                    local v2, o2 = worldToViewport(p2.Position)
                    if o1 and o2 then
                        local line = d.skeleton[i]
                        if not line then
                            line = newDrawing("Line", {Color = color, Thickness = 1})
                            d.skeleton[i] = line
                        end
                        line.Visible = true
                        line.From = v1; line.To = v2; line.Color = color
                        i = i + 1
                    end
                end
            end
            for j = i, #d.skeleton do d.skeleton[j].Visible = false end
        else
            for _, l in pairs(d.skeleton) do l.Visible = false end
        end
    end

    -- Hide ESP for characters no longer in workspace
    for char, d in pairs(espData) do
        if not char or not char.Parent or not isAlive(char) then
            d.box.Visible=false; d.name.Visible=false; d.health.Visible=false
            d.dist.Visible=false; d.tracer.Visible=false; d.head.Visible=false
            for _, l in pairs(d.skeleton) do l.Visible=false end
        end
    end
end
RunService.RenderStepped:Connect(updateESP)

---------------------------------------------------------------------------
-- FOV circle
---------------------------------------------------------------------------
local fovCircle = Drawing and Drawing.new("Circle")
if fovCircle then
    fovCircle.Color = S.FOVDotColor; fovCircle.Thickness = 1
    fovCircle.NumSides = 64; fovCircle.Filled = false
    fovCircle.Transparency = 0.6; fovCircle.Visible = false
end
RunService.RenderStepped:Connect(function()
    if fovCircle then
        fovCircle.Visible = S.Enabled and S.ShowFOV
        fovCircle.Radius = S.FOV
        fovCircle.Position = Vector2.new(camera.ViewportSize.X/2, camera.ViewportSize.Y/2)
    end
end)

---------------------------------------------------------------------------
-- Custom Crosshair
---------------------------------------------------------------------------
local crossParts = {}
local function buildCrosshair()
    for _, p in ipairs(crossParts) do p:Remove() end
    table.clear(crossParts)
    for _ = 1, 4 do
        local l = Drawing.new("Line")
        l.Color = S.CrosshairColor; l.Thickness = 2; l.Visible = false
        table.insert(crossParts, l)
    end
end
buildCrosshair()
RunService.RenderStepped:Connect(function()
    local show = S.Enabled and S.ESPCrosshair
    local cx, cy = camera.ViewportSize.X/2, camera.ViewportSize.Y/2
    local sz, gap = S.CrosshairSize, S.CrosshairGap
    crossParts[1].Visible = show and S.ESPCrosshair
    crossParts[1].From = Vector2.new(cx, cy - gap - sz); crossParts[1].To = Vector2.new(cx, cy - gap)
    crossParts[2].Visible = show
    crossParts[2].From = Vector2.new(cx, cy + gap); crossParts[2].To = Vector2.new(cx, cy + gap + sz)
    crossParts[3].Visible = show
    crossParts[3].From = Vector2.new(cx - gap - sz, cy); crossParts[3].To = Vector2.new(cx - gap, cy)
    crossParts[4].Visible = show
    crossParts[4].From = Vector2.new(cx + gap, cy); crossParts[4].To = Vector2.new(cx + gap + sz, cy)
    for _, p in ipairs(crossParts) do p.Color = S.CrosshairColor end
end)

---------------------------------------------------------------------------
-- Movement: Fly
---------------------------------------------------------------------------
local flyVel = Vector3.new()
local flyConn
local function startFly()
    if flyConn then return end
    flyConn = RunService.RenderStepped:Connect(function(dt)
        if not (S.Enabled and S.Fly) then return end
        local char = LocalPlayer.Character
        if not char then return end
        local hrp = char:FindFirstChild("HumanoidRootPart")
        local hum = char:FindFirstChildOfClass("Humanoid")
        if not hrp or not hum then return end
        hum.PlatformStand = true
        local cf = camera.CFrame
        local move = Vector3.new()
        if UserInputService:IsKeyDown(Enum.KeyCode.W) then move = move + cf.LookVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.S) then move = move - cf.LookVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.D) then move = move + cf.RightVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.A) then move = move - cf.RightVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.Space) then move = move + Vector3.new(0,1,0) end
        if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then move = move - Vector3.new(0,1,0) end
        if move.Magnitude > 0 then move = move.Unit end
        hrp.Velocity = move * S.FlySpeed
    end)
end
local function stopFly()
    if flyConn then flyConn:Disconnect(); flyConn = nil end
    local char = LocalPlayer.Character
    if char then
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then hum.PlatformStand = false end
    end
end
RunService.Heartbeat:Connect(function()
    if S.Enabled and S.Fly then startFly() else stopFly() end
end)

-- WalkSpeed boost
RunService.Heartbeat:Connect(function()
    if not (S.Enabled and S.WalkSpeedBoost) then return end
    local char = LocalPlayer.Character
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then hum.WalkSpeed = S.WalkSpeedValue end
end)

-- Infinite Jump
UserInputService.JumpRequest:Connect(function()
    if S.Enabled and S.InfiniteJump then
        local char = LocalPlayer.Character
        if not char then return end
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then hum:ChangeState(Enum.HumanoidStateType.Jumping) end
    end
end)

-- No Clip
local noclipConn
RunService.Stepped:Connect(function()
    local char = LocalPlayer.Character
    if not char then return end
    local on = S.Enabled and S.NoClip
    for _, p in char:GetDescendants() do
        if p:IsA("BasePart") then
            p.CanCollide = not on
        end
    end
end)

-- Spinbot (anti-aim)
RunService.RenderStepped:Connect(function()
    if not (S.Enabled and S.Spinbot) then return end
    local char = LocalPlayer.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local rot = CFrame.Angles(0, math.rad(S.SpinbotSpeed), 0)
    hrp.CFrame = hrp.CFrame * rot
end)

---------------------------------------------------------------------------
-- Misc: Anti-AFK, Auto-Rejoin, FPS counter
---------------------------------------------------------------------------
if S.AntiAFK then
    LocalPlayer.Idled:Connect(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new())
    end)
end

-- Auto Rejoin on death
LocalPlayer.CharacterAdded:Connect(function(char)
    if not (S.Enabled and S.AutoRejoin) then return end
    local hum = char:WaitForChild("Humanoid")
    hum.Died:Connect(function()
        task.wait(3)
        game:GetService("TeleportService"):Teleport(game.PlaceId, LocalPlayer)
    end)
end)

-- FPS counter
local fpsLabel = Drawing and Drawing.new("Text")
if fpsLabel then
    fpsLabel.Visible = false
    fpsLabel.Color = Color3.fromRGB(255,255,255)
    fpsLabel.Size = 14
    fpsLabel.Outline = true
    fpsLabel.Position = Vector2.new(10, 10)
    fpsLabel.Font = 2
end
local frames, lastFpsTime = 0, os.clock()
RunService.RenderStepped:Connect(function()
    if not fpsLabel then return end
    fpsLabel.Visible = S.Enabled and S.FpsCounter
    frames = frames + 1
    local now = os.clock()
    if now - lastFpsTime >= 1 then
        fpsLabel.Text = "FPS: " .. frames
        frames = 0
        lastFpsTime = now
    end
end)

---------------------------------------------------------------------------
-- Bunny Hop
---------------------------------------------------------------------------
RunService.Heartbeat:Connect(function()
    if not (S.Enabled and S.BunnyHop) then return end
    if not UserInputService:IsKeyDown(Enum.KeyCode.Space) then return end
    local char = LocalPlayer.Character
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum and hum:GetState() == Enum.HumanoidStateType.Landed then
        hum:ChangeState(Enum.HumanoidStateType.Jumping)
    end
end)

---------------------------------------------------------------------------
-- Anti-Aim: Jitter + Pitch Flip
---------------------------------------------------------------------------
local pitchSign = 1
RunService.RenderStepped:Connect(function(dt)
    if not S.Enabled then return end
    local char = LocalPlayer.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    -- Jitter: random yaw offset every frame
    if S.AntiAimJitter and not S.Spinbot then
        local rand = math.rad(math.random(-S.JitterStrength, S.JitterStrength))
        hrp.CFrame = hrp.CFrame * CFrame.Angles(0, rand, 0)
    end

    -- Pitch Flip: oscillate character pitch up/down
    if S.AntiAimPitch then
        pitchSign = -pitchSign
        hrp.CFrame = hrp.CFrame * CFrame.Angles(math.rad(S.PitchSpeed * pitchSign), 0, 0)
    end
end)

---------------------------------------------------------------------------
-- ESP Weapon / Ammo (drawn on top of existing ESP)
---------------------------------------------------------------------------
local weaponLabels = {}  -- char -> { weapon: Drawing, ammo: Drawing }

local function ensureWeaponDrawings(char)
    if weaponLabels[char] then return weaponLabels[char] end
    local d = {
        weapon = newDrawing("Text", {Color = Color3.fromRGB(255,220,80), Size = 12, Center = true, Outline = true, Visible = false, Font = 2}),
        ammo   = newDrawing("Text", {Color = Color3.fromRGB(100,200,255), Size = 11, Center = true, Outline = true, Visible = false, Font = 2}),
    }
    weaponLabels[char] = d
    return d
end

RunService.RenderStepped:Connect(function()
    for _, char in getEnemies() do
        local plr = Players:GetPlayerFromCharacter(char)
        if plr and isTeammate(plr) then continue end

        local head = char:FindFirstChild("Head")
        if not head then
            if weaponLabels[char] then
                weaponLabels[char].weapon.Visible = false
                weaponLabels[char].ammo.Visible = false
            end
            continue
        end

        local headPos, onScreen = worldToViewport(head.Position)
        local d = ensureWeaponDrawings(char)

        if S.Enabled and S.ESPEnabled and onScreen then
            -- Weapon name from equipped Tool
            if S.ESPWeapon then
                local tool = char:FindFirstChildOfClass("Tool")
                d.weapon.Visible = true
                d.weapon.Text = tool and ("[" .. tool.Name .. "]") or "[No Weapon]"
                d.weapon.Position = Vector2.new(headPos.X, headPos.Y - 28)
            else
                d.weapon.Visible = false
            end

            -- Ammo from common attribute names
            if S.ESPAmmo then
                local tool = char:FindFirstChildOfClass("Tool")
                local ammoText = "?"
                if tool then
                    local ammo = tool:FindFirstChild("Ammo") or tool:FindFirstChild("CurrentAmmo")
                              or tool:FindFirstChild("Mag") or tool:FindFirstChild("Bullets")
                    local mag  = tool:FindFirstChild("MaxAmmo") or tool:FindFirstChild("MagSize")
                              or tool:FindFirstChild("MaxMag")
                    if ammo and ammo:IsA("ValueBase") then
                        ammoText = tostring(math.floor(ammo.Value))
                        if mag and mag:IsA("ValueBase") then
                            ammoText = ammoText .. "/" .. math.floor(mag.Value)
                        end
                    else
                        -- try attributes
                        local av = tool:GetAttribute("Ammo") or tool:GetAttribute("CurrentAmmo")
                        if av then ammoText = tostring(math.floor(av)) end
                    end
                end
                d.ammo.Visible = true
                d.ammo.Text = "♦ " .. ammoText
                d.ammo.Position = Vector2.new(headPos.X, headPos.Y - 40)
            else
                d.ammo.Visible = false
            end
        else
            d.weapon.Visible = false
            d.ammo.Visible = false
        end
    end
end)

---------------------------------------------------------------------------
-- Radar / Minimap 2D
---------------------------------------------------------------------------
local radarDrawings = {}  -- bg circle, border, and blip pool
local radarBg, radarBorder, radarSelf
local radarBlips = {}

local function buildRadar()
    if radarBg then radarBg:Remove() end
    if radarBorder then radarBorder:Remove() end
    if radarSelf then radarSelf:Remove() end
    for _, b in radarBlips do b:Remove() end
    radarBlips = {}

    local cx = camera.ViewportSize.X - S.RadarSize - 20
    local cy = camera.ViewportSize.Y - S.RadarSize - 20

    radarBg = Drawing.new("Circle")
    radarBg.Color = Color3.fromRGB(10,10,15)
    radarBg.Radius = S.RadarSize
    radarBg.Position = Vector2.new(cx, cy)
    radarBg.Filled = true
    radarBg.Transparency = 0.5
    radarBg.NumSides = 64
    radarBg.Visible = false

    radarBorder = Drawing.new("Circle")
    radarBorder.Color = Color3.fromRGB(100,100,120)
    radarBorder.Radius = S.RadarSize
    radarBorder.Position = Vector2.new(cx, cy)
    radarBorder.Filled = false
    radarBorder.Thickness = 1
    radarBorder.Transparency = 1
    radarBorder.NumSides = 64
    radarBorder.Visible = false

    radarSelf = Drawing.new("Circle")
    radarSelf.Color = Color3.fromRGB(0,200,255)
    radarSelf.Radius = 4
    radarSelf.Filled = true
    radarSelf.NumSides = 8
    radarSelf.Transparency = 1
    radarSelf.Position = Vector2.new(cx, cy)
    radarSelf.Visible = false
end
buildRadar()

RunService.RenderStepped:Connect(function()
    local show = S.Enabled and S.RadarEnabled
    if not radarBg then buildRadar() end

    radarBg.Visible     = show
    radarBorder.Visible = show
    radarSelf.Visible   = show

    if not show then
        for _, b in radarBlips do b.Visible = false end
        return
    end

    local cx = camera.ViewportSize.X - S.RadarSize - 20
    local cy = camera.ViewportSize.Y - S.RadarSize - 20
    radarBg.Radius     = S.RadarSize
    radarBorder.Radius = S.RadarSize
    radarBg.Position     = Vector2.new(cx, cy)
    radarBorder.Position = Vector2.new(cx, cy)
    radarSelf.Position   = Vector2.new(cx, cy)

    local myHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if not myHrp then return end

    local enemies = getEnemies()
    -- Reuse / grow blip pool
    while #radarBlips < #enemies do
        local b = Drawing.new("Circle")
        b.Filled = true; b.NumSides = 8; b.Radius = 4; b.Transparency = 1; b.Visible = false
        table.insert(radarBlips, b)
    end

    local camCF = camera.CFrame
    for i, char in enemies do
        local plr = Players:GetPlayerFromCharacter(char)
        local hrp = char:FindFirstChild("HumanoidRootPart")
        local blip = radarBlips[i]
        if not hrp or (plr and isTeammate(plr)) then
            blip.Visible = false
            continue
        end

        -- World offset relative to local player
        local diff = hrp.Position - myHrp.Position
        -- Rotate by camera yaw so radar is camera-relative
        local yaw = math.atan2(-camCF.LookVector.X, -camCF.LookVector.Z)
        local cos, sin = math.cos(yaw), math.sin(yaw)
        local rx =  diff.X * cos + diff.Z * sin
        local ry = -diff.X * sin + diff.Z * cos
        -- Scale to radar circle
        local scale = S.RadarSize / S.RadarRange
        local px = cx + rx * scale
        local py = cy + ry * scale
        -- Clamp to edge
        local off = Vector2.new(px - cx, py - cy)
        if off.Magnitude > S.RadarSize - 5 then
            off = off.Unit * (S.RadarSize - 5)
            px = cx + off.X; py = cy + off.Y
        end

        blip.Position = Vector2.new(px, py)
        blip.Color = getESPColor(char)
        blip.Visible = true
    end
    -- Hide unused blips
    for i = #enemies + 1, #radarBlips do
        radarBlips[i].Visible = false
    end
end)

---------------------------------------------------------------------------
-- Unload function  (hotkey: RightAlt)
---------------------------------------------------------------------------
local allConnections = {}
-- Collect every connection in a wrapper so we can disconnect all at once.
-- (Existing connections above were made directly; we disconnect by rebuilding
--  the script on next inject.  Here we provide a clean GUI + drawing teardown.)
_G.__RivalsUnload = function()
    -- Destroy GUI
    pcall(function() ScreenGui:Destroy() end)
    -- Remove all Drawing objects
    for _, d in ipairs(drawings) do pcall(function() d:Remove() end) end
    if fovCircle then pcall(function() fovCircle:Remove() end) end
    if fpsLabel  then pcall(function() fpsLabel:Remove() end) end
    for _, p in ipairs(crossParts) do pcall(function() p:Remove() end) end
    if radarBg     then pcall(function() radarBg:Remove() end) end
    if radarBorder then pcall(function() radarBorder:Remove() end) end
    if radarSelf   then pcall(function() radarSelf:Remove() end) end
    for _, b in radarBlips do pcall(function() b:Remove() end) end
    for _, dw in pairs(weaponLabels) do
        pcall(function() dw.weapon:Remove(); dw.ammo:Remove() end)
    end
    -- Restore hitboxes
    resetHitbox()
    -- Restore camera
    LocalPlayer.CameraMaxZoomDistance = defaultCamDistance
    LocalPlayer.CameraMinZoomDistance = 0
    camera.FieldOfView = defaultCamFOV
    LocalPlayer.CameraMode = Enum.CameraMode.Classic
    -- Restore character physics
    local char = LocalPlayer.Character
    if char then
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then hum.PlatformStand = false end
        for _, p in char:GetDescendants() do
            if p:IsA("BasePart") then p.CanCollide = true end
        end
    end
    -- Restore Utility hook
    if Utility and oldRaycast then Utility.Raycast = oldRaycast end
    -- Disable all features so running connections become no-ops
    S.Enabled = false
    print("[Rivals AimKill v2] Unloaded cleanly.")
end

---------------------------------------------------------------------------
-- GUI (tabbed)
---------------------------------------------------------------------------
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "RivalsAimKillV2"
ScreenGui.ResetOnSpawn = false
pcall(function() ScreenGui.Parent = game:GetService("CoreGui") end)
if not ScreenGui.Parent then ScreenGui.Parent = LocalPlayer:WaitForChild("PlayerGui") end

local Main = Instance.new("Frame")
Main.Size = UDim2.new(0, 300, 0, 420)
Main.Position = UDim2.new(0, 30, 0, 30)
Main.BackgroundColor3 = Color3.fromRGB(18, 18, 24)
Main.BorderSizePixel = 0
Main.Parent = ScreenGui
Instance.new("UICorner", Main).CornerRadius = UDim.new(0, 10)

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, 0, 0, 32)
Title.BackgroundTransparency = 1
Title.Text = "Rivals Aim Kill  v2"
Title.TextColor3 = Color3.fromRGB(255, 70, 70)
Title.Font = Enum.Font.GothamBold
Title.TextSize = 15
Title.Parent = Main

-- Tabs
local Tabs = {"Combat", "Visuals", "Movement", "Camera", "Misc"}
local tabButtons, pages = {}, {}
local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, -10, 0, 28)
tabBar.Position = UDim2.new(0, 5, 0, 36)
tabBar.BackgroundTransparency = 1
tabBar.Parent = Main

for i, name in ipairs(Tabs) do
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1/#Tabs, -4, 1, 0)
    btn.Position = UDim2.new((i-1)/#Tabs, 2, 0, 0)
    btn.BackgroundColor3 = Color3.fromRGB(40, 40, 55)
    btn.Text = name
    btn.TextColor3 = Color3.new(1,1,1)
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 12
    btn.BorderSizePixel = 0
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)
    btn.Parent = tabBar
    tabButtons[name] = btn

    local page = Instance.new("ScrollingFrame")
    page.Size = UDim2.new(1, -16, 1, -76)
    page.Position = UDim2.new(0, 8, 0, 70)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 4
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = (i == 1)
    page.Parent = Main
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 4)
    layout.Parent = page
    pages[name] = page

    btn.MouseButton1Click:Connect(function()
        for n, b in pairs(tabButtons) do b.BackgroundColor3 = Color3.fromRGB(40, 40, 55) end
        btn.BackgroundColor3 = Color3.fromRGB(90, 40, 40)
        for n, p in pairs(pages) do p.Visible = (n == name) end
    end)
end
tabButtons["Combat"].BackgroundColor3 = Color3.fromRGB(90, 40, 40)

-- UI builder helpers
local function addToggle(page, label, key)
    local f = Instance.new("Frame")
    f.Size = UDim2.new(1, 0, 0, 26)
    f.BackgroundTransparency = 1
    f.Parent = page
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 1, 0)
    btn.BackgroundColor3 = S[key] and Color3.fromRGB(40, 110, 60) or Color3.fromRGB(70, 40, 40)
    btn.Text = label .. ": " .. (S[key] and "ON" or "OFF")
    btn.TextColor3 = Color3.new(1,1,1)
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 12
    btn.BorderSizePixel = 0
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)
    btn.Parent = f
    btn.MouseButton1Click:Connect(function()
        S[key] = not S[key]
        btn.BackgroundColor3 = S[key] and Color3.fromRGB(40, 110, 60) or Color3.fromRGB(70, 40, 40)
        btn.Text = label .. ": " .. (S[key] and "ON" or "OFF")
        if key == "HitboxExpander" and not S[key] then resetHitbox() end
    end)
end

local function addSlider(page, label, key, minV, maxV, fmt)
    local f = Instance.new("Frame")
    f.Size = UDim2.new(1, 0, 0, 44)
    f.BackgroundTransparency = 1
    f.Parent = page
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 0, 18)
    lbl.BackgroundTransparency = 1
    lbl.Text = label .. ": " .. (fmt and fmt(S[key]) or S[key])
    lbl.TextColor3 = Color3.new(1,1,1)
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 12
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = f
    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(1, 0, 0, 8)
    bar.Position = UDim2.new(0, 0, 0, 22)
    bar.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
    bar.BorderSizePixel = 0
    Instance.new("UICorner", bar).CornerRadius = UDim.new(0, 4)
    bar.Parent = f
    local fill = Instance.new("Frame")
    fill.Size = UDim2.new((S[key]-minV)/(maxV-minV), 0, 1, 0)
    fill.BackgroundColor3 = Color3.fromRGB(255, 80, 80)
    fill.BorderSizePixel = 0
    Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 4)
    fill.Parent = bar
    local dragging = false
    bar.InputBegan:Connect(function(i) if i.UserInputType==Enum.UserInputType.MouseButton1 then dragging=true end end)
    bar.InputEnded:Connect(function(i) if i.UserInputType==Enum.UserInputType.MouseButton1 then dragging=false end end)
    UserInputService.InputChanged:Connect(function(i)
        if not dragging or i.UserInputType~=Enum.UserInputType.MouseMovement then return end
        local rel = math.clamp((i.Position.X - bar.AbsolutePosition.X)/bar.AbsoluteSize.X, 0, 1)
        S[key] = minV + rel * (maxV - minV)
        fill.Size = UDim2.new(rel, 0, 1, 0)
        lbl.Text = label .. ": " .. (fmt and fmt(S[key]) or math.floor(S[key]))
    end)
end

local function addDropdown(page, label, key, options)
    local f = Instance.new("Frame")
    f.Size = UDim2.new(1, 0, 0, 26)
    f.BackgroundTransparency = 1
    f.Parent = page
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 1, 0)
    btn.BackgroundColor3 = Color3.fromRGB(40, 40, 55)
    btn.Text = label .. ": " .. S[key]
    btn.TextColor3 = Color3.new(1,1,1)
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 12
    btn.BorderSizePixel = 0
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)
    btn.Parent = f
    local idx = table.find(options, S[key]) or 1
    btn.MouseButton1Click:Connect(function()
        idx = idx % #options + 1
        S[key] = options[idx]
        btn.Text = label .. ": " .. S[key]
    end)
end

-- Combat tab
addToggle(pages.Combat, "Master Enable", "Enabled")
addToggle(pages.Combat, "Silent Aim", "SilentAim")
addToggle(pages.Combat, "Prediction (Lead Target)", "Prediction")
addSlider(pages.Combat, "Predict Factor (s)", "PredictFactor", 0.0, 0.5, function(v) return string.format("%.3f", v) end)
addToggle(pages.Combat, "Aimbot (Camera)", "Aimbot")
addToggle(pages.Combat, "Aimbot Instant Snap", "AimbotInstant")
addToggle(pages.Combat, "Bone Priority (best bone)", "BonePriority")
addToggle(pages.Combat, "TriggerBot (Auto-Fire)", "TriggerBot")
addSlider(pages.Combat, "Trigger Delay (s)", "TriggerDelay", 0.0, 0.2, function(v) return string.format("%.3f", v) end)
addToggle(pages.Combat, "Burst Fire", "BurstFire")
addSlider(pages.Combat, "Burst Count", "BurstCount", 1, 10, function(v) return math.floor(v) end)
addSlider(pages.Combat, "Burst Delay (s)", "BurstDelay", 0.005, 0.1, function(v) return string.format("%.3f", v) end)
addToggle(pages.Combat, "Auto-Kill (Remote Spam)", "AutoKill")
addToggle(pages.Combat, "🔴 KILL ALL (mọi địch cùng lúc)", "KillAll")
addSlider(pages.Combat, "Kill All Delay (s)", "KillAllDelay", 0.0, 2.0, function(v) return string.format("%.2f", v) end)
addToggle(pages.Combat, "Infinite Ammo", "InfiniteAmmo")
addToggle(pages.Combat, "No Cooldown (zero fire delay)", "NoCooldown")
addToggle(pages.Combat, "Team Check", "TeamCheck")
addToggle(pages.Combat, "Visible Check", "VisibleCheck")
addSlider(pages.Combat, "FOV", "FOV", 10, 600)
addDropdown(pages.Combat, "Target Part", "TargetPart", {"Head", "HumanoidRootPart"})
addSlider(pages.Combat, "Hit Chance %", "HitChance", 0, 100, function(v) return math.floor(v) end)
addSlider(pages.Combat, "Aimbot Smooth", "AimbotSmooth", 0.01, 0.5, function(v) return string.format("%.2f", v) end)
addSlider(pages.Combat, "Hitbox Expander", "HitboxExpander", 0, 10, function(v) return math.floor(v) end)
addToggle(pages.Combat, "No Recoil", "NoRecoil")
addToggle(pages.Combat, "No Spread", "NoSpread")
addToggle(pages.Combat, "Full Auto", "FullAuto")
addToggle(pages.Combat, "Rapid Fire", "RapidFire")
addSlider(pages.Combat, "Rapid Fire Rate", "RapidFireRate", 0.005, 0.2, function(v) return string.format("%.3f", v) end)
addToggle(pages.Combat, "Auto Reload", "AutoReload")

-- Visuals tab
addToggle(pages.Visuals, "ESP Enable", "ESPEnabled")
addToggle(pages.Visuals, "Box", "ESPBox")
addToggle(pages.Visuals, "Name", "ESPName")
addToggle(pages.Visuals, "Health", "ESPHealth")
addToggle(pages.Visuals, "Distance", "ESPDistance")
addToggle(pages.Visuals, "Tracer", "ESPTracer")
addToggle(pages.Visuals, "Skeleton", "ESPSkeleton")
addToggle(pages.Visuals, "Head Dot", "ESPHeadDot")
addToggle(pages.Visuals, "Team Color", "ESPTeamColor")
addToggle(pages.Visuals, "FOV Circle", "ShowFOV")
addToggle(pages.Visuals, "Custom Crosshair", "ESPCrosshair")
addSlider(pages.Visuals, "Crosshair Size", "CrosshairSize", 2, 40)
addSlider(pages.Visuals, "Crosshair Gap", "CrosshairGap", 0, 20)

-- Movement tab
addToggle(pages.Movement, "Fly", "Fly")
addSlider(pages.Movement, "Fly Speed", "FlySpeed", 10, 200)
addToggle(pages.Movement, "WalkSpeed Boost", "WalkSpeedBoost")
addSlider(pages.Movement, "WalkSpeed", "WalkSpeedValue", 16, 200)
addToggle(pages.Movement, "Infinite Jump", "InfiniteJump")
addToggle(pages.Movement, "No Clip", "NoClip")
addToggle(pages.Movement, "Spinbot (Anti-Aim)", "Spinbot")
addSlider(pages.Movement, "Spinbot Speed", "SpinbotSpeed", 1, 30)
addToggle(pages.Movement, "Bunny Hop", "BunnyHop")
addToggle(pages.Movement, "Anti-Aim Jitter", "AntiAimJitter")
addSlider(pages.Movement, "Jitter Strength (deg)", "JitterStrength", 1, 90, function(v) return math.floor(v) end)
addToggle(pages.Movement, "Anti-Aim Pitch Flip", "AntiAimPitch")
addSlider(pages.Movement, "Pitch Flip Speed", "PitchSpeed", 1, 20, function(v) return math.floor(v) end)

-- Camera tab
addToggle(pages.Camera, "First Person", "FirstPerson")
addSlider(pages.Camera, "Cam Distance (Zoom)", "CamDistance", 0, 50, function(v) return string.format("%.1f", v) end)
addSlider(pages.Camera, "Field of View", "CamFOV", 10, 120, function(v) return math.floor(v) end)

-- Visuals extras
addToggle(pages.Visuals, "ESP Weapon Name", "ESPWeapon")
addToggle(pages.Visuals, "ESP Ammo", "ESPAmmo")
addToggle(pages.Visuals, "Radar / Minimap", "RadarEnabled")
addSlider(pages.Visuals, "Radar Size (px)", "RadarSize", 80, 300, function(v) return math.floor(v) end)
addSlider(pages.Visuals, "Radar Range (studs)", "RadarRange", 50, 500, function(v) return math.floor(v) end)

-- Misc tab
addToggle(pages.Misc, "Anti-AFK", "AntiAFK")
addToggle(pages.Misc, "Auto-Rejoin on Death", "AutoRejoin")
addToggle(pages.Misc, "FPS Counter", "FpsCounter")

-- Toggle GUI
UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.RightControl then
        Main.Visible = not Main.Visible
    end
    -- RightAlt = Unload entire script
    if input.KeyCode == Enum.KeyCode.RightAlt then
        _G.__RivalsUnload()
    end
end)

print("[Rivals AimKill v2] Loaded. Press RightControl to toggle GUI. RightAlt to UNLOAD.")
