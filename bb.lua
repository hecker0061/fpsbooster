
--========================================================--
--       ANIME ADVENTURES FPS OPTIMIZER V4
--========================================================--
-- Event-driven cleanup
-- No recurring Workspace scans
-- No global Workspace.DescendantAdded handler
--========================================================--

repeat task.wait() until game:IsLoaded()

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")

--========================================================--
-- CONFIG
--========================================================--

local Config = {
    RemoveGFX = true,
    RemoveTextures = true,
    RemoveClothing = true,

    RemoveEnemies = true,
    RemoveSummons = true,

    -- IMPORTANT: Disabled for safe initial testing.
    RemoveMap = true,

    MapDelay = 4,
}

local SummonNames = {
    ["elyssia_eel"] = true,
    ["elyssia_jellyfish"] = true,
}

--========================================================--
-- PREVENT DUPLICATE EXECUTION
--========================================================--

local ENV = _G

if type(getgenv) == "function" then
    local ok, result = pcall(getgenv)
    if ok and type(result) == "table" then
        ENV = result
    end
end

if type(ENV.__AA_FPS_STOP) == "function" then
    pcall(ENV.__AA_FPS_STOP)
end

local Running = true
local Connections = {}

local function Connect(signal, callback)
    local connection = signal:Connect(function(...)
        if Running then
            callback(...)
        end
    end)

    table.insert(Connections, connection)
    return connection
end

local function Stop()
    Running = false

    for _, connection in ipairs(Connections) do
        pcall(function()
            connection:Disconnect()
        end)
    end

    table.clear(Connections)

    if ENV.__AA_FPS_STOP == Stop then
        ENV.__AA_FPS_STOP = nil
    end

    print("[AA FPS] Stopped.")
end

ENV.__AA_FPS_STOP = Stop

--========================================================--
-- COUNTERS
--========================================================--

local Stats = {
    Effects = 0,
    Textures = 0,
    Enemies = 0,
    Summons = 0,
    MapParts = 0,
    PathParts = 0,
}

local HiddenModels = setmetatable({}, {__mode = "k"})
local ProcessedModels = setmetatable({}, {__mode = "k"})
local ProcessedVisuals = setmetatable({}, {__mode = "k"})
local WatchedStats = setmetatable({}, {__mode = "k"})
local EnemyModels = setmetatable({}, {__mode = "k"})

local AttachedUnits = setmetatable({}, {__mode = "k"})
local AttachedBases = setmetatable({}, {__mode = "k"})

--========================================================--
-- EFFECT CLASSES
--========================================================--

local Effects = {
    ParticleEmitter = true,
    Trail = true,
    Beam = true,
    Fire = true,
    Smoke = true,
    Sparkles = true,
    Explosion = true,
    Highlight = true,
    ForceField = true,
    PointLight = true,
    SpotLight = true,
    SurfaceLight = true,
}

--========================================================--
-- VISUAL CLEANUP
--========================================================--

local function CleanVisual(obj)
    if not obj or not obj.Parent then return end
    if ProcessedVisuals[obj] then return end

    ProcessedVisuals[obj] = true

    if Config.RemoveGFX then
        if Effects[obj.ClassName] then
            pcall(function()
                obj:Destroy()
                Stats.Effects += 1
            end)
            return
        end

        if obj:IsA("PostEffect") then
            pcall(function()
                obj.Enabled = false
            end)
            return
        end
    end

    if Config.RemoveTextures then
        if obj:IsA("Decal")
        or obj:IsA("Texture")
        or obj:IsA("SurfaceAppearance") then

            pcall(function()
                obj:Destroy()
                Stats.Textures += 1
            end)
            return
        end

        if obj:IsA("MeshPart") then
            pcall(function()
                obj.TextureID = ""
            end)

        elseif obj:IsA("SpecialMesh") then
            pcall(function()
                obj.TextureId = ""
            end)
        end
    end

    if Config.RemoveClothing then
        pcall(function()
            if obj:IsA("Shirt") then
                obj.ShirtTemplate = ""
            elseif obj:IsA("Pants") then
                obj.PantsTemplate = ""
            elseif obj:IsA("ShirtGraphic") then
                obj.Graphic = ""
            end
        end)
    end
end

--========================================================--
-- HIDE MODEL LOCALLY
--========================================================--

local function ApplyHidden(obj)
    CleanVisual(obj)

    if obj:IsA("BasePart") then
        pcall(function()
            obj.LocalTransparencyModifier = 1
            obj.CastShadow = false
        end)

    elseif obj:IsA("BillboardGui")
    or obj:IsA("SurfaceGui") then
        obj.Enabled = false
    end
end

local function HideModel(model, category)
    if not model or not model:IsA("Model") then return end
    if HiddenModels[model] then return end

    HiddenModels[model] = true

    if category == "enemy" then
        Stats.Enemies += 1

    elseif category == "summon" then
        Stats.Summons += 1
    end

    -- Process existing descendants once
    for _, obj in ipairs(model:GetDescendants()) do
        ApplyHidden(obj)
    end

    -- Process future descendants only
    Connect(model.DescendantAdded, function(obj)
        ApplyHidden(obj)
    end)
end

--========================================================--
-- MAP CLEANUP
--========================================================--

--========================================================--
-- V2 MAP CLEANER + V4 PERFORMANCE IMPROVEMENTS
--========================================================--

local MapCleaned = false
local MapScheduled = false

local function GetMapRoots()
    local roots = {}

    for _, name in ipairs({"_map", "_terrain"}) do
        local folder = Workspace:FindFirstChild(name)

        if folder then
            table.insert(roots, folder)
        end
    end

    return roots
end

local function IsInsideMap(obj, roots)
    for _, root in ipairs(roots) do
        if obj:IsDescendantOf(root) then
            return true
        end
    end

    return false
end

local function IsPathName(obj)
    local name = obj.Name:lower()

    local keywords = {
        "path",
        "ground",
        "floor",
        "road",
        "track",
        "walkway",
    }

    for _, keyword in ipairs(keywords) do
        if string.find(name, keyword, 1, true) then
            return true
        end
    end

    return false
end

-- Find ground underneath PVE enemies
local function FindPathGround(roots)
    local keep = {}

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude

    local exclude = {}

    local units = Workspace:FindFirstChild("_UNITS")
    local bases = Workspace:FindFirstChild("_BASES")

    if units then table.insert(exclude, units) end
    if bases then table.insert(exclude, bases) end

    params.FilterDescendantsInstances = exclude

    -- Use already identified PVE enemies
    for model in pairs(EnemyModels) do
        if model and model.Parent then

            local root =
                model:FindFirstChild("HumanoidRootPart", true)
                or model.PrimaryPart
                or model:FindFirstChildWhichIsA("BasePart", true)

            if root then
                local result = Workspace:Raycast(
                    root.Position + Vector3.new(0, 2, 0),
                    Vector3.new(0, -150, 0),
                    params
                )

                if result
                and result.Instance:IsA("BasePart")
                and IsInsideMap(result.Instance, roots) then

                    keep[result.Instance] = true
                end
            end
        end
    end

    -- Preserve named path parts
    for _, folder in ipairs(roots) do
        for _, obj in ipairs(folder:GetDescendants()) do
            if obj:IsA("BasePart") and IsPathName(obj) then
                keep[obj] = true
            end
        end
    end

    -- Preserve nearby ground sections
    local checkedParents = {}

    for part in pairs(keep) do
        local parent = part.Parent

        if parent and not checkedParents[parent] then
            checkedParents[parent] = true

            for _, sibling in ipairs(parent:GetChildren()) do
                if sibling:IsA("BasePart")
                and sibling.Size.Y <= 10
                and sibling.CFrame.UpVector.Y > 0.85
                and math.abs(
                    sibling.Position.Y - part.Position.Y
                ) <= 6 then

                    keep[sibling] = true
                end
            end
        end
    end

    return keep
end

-- Clean map once
local function CleanMapOnce()
    if MapCleaned or not Config.RemoveMap then return end

    local roots = GetMapRoots()

    if #roots == 0 then
        warn("[AA FPS] No _map or _terrain found.")
        return
    end

    local keep = FindPathGround(roots)

    if next(keep) == nil then
        warn("[AA FPS] Path ground not identified.")
        warn("[AA FPS] Map preserved for safety.")
        return
    end

    print("[AA FPS] Starting V2 map cleanup...")

    local hidden = 0
    local preserved = 0

    for _, folder in ipairs(roots) do
        local descendants = folder:GetDescendants()

        for index, obj in ipairs(descendants) do

            -- Remove map GFX and textures
            CleanVisual(obj)

            if obj:IsA("BasePart") then

                if keep[obj] then
                    obj.LocalTransparencyModifier = 0
                    preserved += 1
                else
                    obj.LocalTransparencyModifier = 1
                    obj.CastShadow = false
                    hidden += 1
                end
            end

            -- Spread processing across frames
            if index % 250 == 0 then
                task.wait()

                if not Running then return end
            end
        end
    end

    MapCleaned = true

    Stats.MapParts += hidden
    Stats.PathParts += preserved

    print("================================")
    print("[AA FPS] V2 MAP CLEANUP COMPLETE")
    print("Hidden map parts:", hidden)
    print("Preserved path:", preserved)
    print("================================")
end


--========================================================--
-- ENEMY DETECTION
--========================================================--

local function CheckBase(stats, model, base)
    local function Evaluate()
        if not Running or not model.Parent then return end

        local ok, value = pcall(function()
            return base.Value
        end)

        if ok and tostring(value):lower() == "pve" then
            EnemyModels[model] = true

            HideModel(model, "enemy")   
        end
    end

    Evaluate()

    Connect(base:GetPropertyChangedSignal("Value"), Evaluate)
end

local function WatchStats(model, stats)
    if WatchedStats[stats] then return end
    WatchedStats[stats] = true

    local base = stats:FindFirstChild("base")

    if base then
        CheckBase(stats, model, base)
    else
        local connection

        connection = Connect(stats.ChildAdded, function(child)
            if child.Name == "base" then
                connection:Disconnect()
                CheckBase(stats, model, child)
            end
        end)
    end
end

--========================================================--
-- MODEL PROCESSING
--========================================================--

local function ProcessModel(model)
    if not model or not model:IsA("Model") then return end
    if ProcessedModels[model] then return end

    ProcessedModels[model] = true

    local name = model.Name:lower()

    -- Exact summon identification
    if Config.RemoveSummons and SummonNames[name] then
        HideModel(model, "summon")
        return
    end

    if not Config.RemoveEnemies then return end

    local stats = model:FindFirstChild("_stats")

    if stats then
        WatchStats(model, stats)
    else
        -- Wait for stats without polling
        Connect(model.ChildAdded, function(child)
            if child.Name == "_stats" then
                WatchStats(model, child)
            end
        end)
    end
end

--========================================================--
-- UNIT FOLDER
--========================================================--



local function AttachUnits(folder)
    if AttachedUnits[folder] then return end
    AttachedUnits[folder] = true

    print("[AA FPS] Connected to _UNITS")

    -- Listen before processing existing units
    Connect(folder.DescendantAdded, function(obj)

        -- Do not repeatedly process descendants of hidden models
        local ancestor = obj.Parent

        while ancestor and ancestor ~= folder do
            if HiddenModels[ancestor] then
                ApplyHidden(obj)
                return
            end

            ancestor = ancestor.Parent
        end

        CleanVisual(obj)

        if obj:IsA("Model") then
            ProcessModel(obj)
        end
    end)

    -- Only one initial scan of _UNITS, not Workspace
    local descendants = folder:GetDescendants()

    for index, obj in ipairs(descendants) do
        CleanVisual(obj)

        if obj:IsA("Model") then
            ProcessModel(obj)
        end

        if index % 250 == 0 then
            task.wait()
            if not Running then return end
        end
    end

    -- Direct models too
    for _, model in ipairs(folder:GetChildren()) do
        ProcessModel(model)
    end
end

--========================================================--
-- BASE SUMMON DETECTION
--========================================================--

local function AttachBases(folder)
    if AttachedBases[folder] then return end
    AttachedBases[folder] = true

    print("[AA FPS] Connected to _BASES")

    local function CheckSummon(obj)
        if not Config.RemoveSummons then return end

        if obj:IsA("Model")
        and SummonNames[obj.Name:lower()] then
            HideModel(obj, "summon")
            print("[AA FPS] Hidden:", obj.Name)
        end
    end

    -- Existing summons
    for _, obj in ipairs(folder:GetDescendants()) do
        CheckSummon(obj)
    end

    -- Newly spawned summons
    Connect(folder.DescendantAdded, CheckSummon)
end

--========================================================--
-- FIND GAME CONTAINERS
--========================================================--

local function AttachChild(child)
    if child.Name == "_UNITS" then
        AttachUnits(child)

    elseif child.Name == "_BASES" then
        AttachBases(child)
    end
end

-- Watch only direct Workspace children for these two folders
Connect(Workspace.ChildAdded, AttachChild)

local existingUnits = Workspace:FindFirstChild("_UNITS")
local existingBases = Workspace:FindFirstChild("_BASES")

if existingUnits then
    AttachUnits(existingUnits)
else
    warn("[AA FPS] Waiting for _UNITS folder.")
end

if existingBases then
    AttachBases(existingBases)
end


--========================================================--
-- INDEPENDENT ONE-TIME MAP CLEANUP
--========================================================--

if Config.RemoveMap then

    task.spawn(function()

        print("[AA FPS] Waiting for stage and enemies...")

        local deadline = os.clock() + 60

        -- Wait for map and enemy detection.
        -- This is a lightweight readiness check,
        -- not a Workspace descendant scan.

        while Running do

            local roots = GetMapRoots()
            local hasEnemies = next(EnemyModels) ~= nil

            if #roots > 0 and hasEnemies then
                break
            end

            if os.clock() >= deadline then

                if #roots == 0 then
                    local names = {}

                    for _, child in ipairs(Workspace:GetChildren()) do
                        table.insert(names, child.Name)
                    end

                    warn("[AA FPS] Map root not found.")
                    warn("[AA FPS] Workspace children:",
                        table.concat(names, ", "))

                elseif not hasEnemies then
                    warn("[AA FPS] No PVE enemies detected.")
                end

                return
            end

            task.wait(0.5)

        end

        if not Running then return end

        print("[AA FPS] Stage detected.")
        print("[AA FPS] Preparing map cleanup...")

        task.wait(Config.MapDelay)

        if not Running then return end

        local success, err = pcall(CleanMapOnce)

        if not success then
            warn("[AA FPS] Map cleanup failed:", err)
        end

    end)

end


--========================================================--
-- LIGHTING CLEANUP
--========================================================--

if Config.RemoveGFX then
    for _, obj in ipairs(Lighting:GetChildren()) do
        if obj:IsA("PostEffect") then
            obj.Enabled = false
        end
    end
end

--========================================================--
-- SUMMARY
--========================================================--

print("========================================")
print(" ANIME ADVENTURES FPS OPTIMIZER V4")
print("========================================")
print("GFX:", Config.RemoveGFX)
print("Textures:", Config.RemoveTextures)
print("Enemies:", Config.RemoveEnemies)
print("Summons:", Config.RemoveSummons)
print("Map cleanup:", Config.RemoveMap)
print("----------------------------------------")
print("Enemies hidden:", Stats.Enemies)
print("Summons hidden:", Stats.Summons)
print("Effects removed:", Stats.Effects)
print("Textures removed:", Stats.Textures)
print("----------------------------------------")
print("No periodic Workspace scans.")
print("Optimizer initialized.")
print("Stop: __AA_FPS_STOP()")
print("========================================")
