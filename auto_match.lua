-- aa_match/auto_match.lua
-- Language: Luau | Runtime: Roblox Client | Target: Anime Adventures (Low CPU & RAM Optimized)

if getgenv and getgenv()._AA_AutoMatchStop then
    pcall(getgenv()._AA_AutoMatchStop)
end

local function safeGetService(name)
    local ok, svc = pcall(game.GetService, game, name)
    return ok and svc or nil
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = safeGetService("VirtualInputManager")
local VirtualUser = safeGetService("VirtualUser")
local GuiService = safeGetService("GuiService")
local StarterGui = safeGetService("StarterGui")
local Lighting = game:GetService("Lighting")
local SoundService = safeGetService("SoundService")
local CoreGui = safeGetService("CoreGui")
local HttpService = safeGetService("HttpService")
local Workspace = game:GetService("Workspace")

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    local waited = 0
    while not Players.LocalPlayer and waited < 15 do
        task.wait(0.1)
        waited = waited + 0.1
    end
    LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()
end

local LOCAL_NAME = LocalPlayer.Name
local LOCAL_UID = LocalPlayer.UserId

local Config = {
    Enabled = true,

    -- Lobby steps (1: Update log -> 2: Notice 5s -> 3: Equip unit -> 4: Join Story Namek Act 1)
    AutoDismissPopups = true,
    AutoEquipUnit = true,
    TargetUnit = "Carrot",

    LobbyGroup = "Story",          -- "Story" | "Infinite" | "Raid" | "Challenge"
    LevelId = "namek_level_1",
    Difficulty = "Normal",         -- "Normal" | "Hard"
    FriendsOnly = true,
    IsInfinite = false,

    -- Match automation
    AutoVoteStart = true,
    AutoSkipWave = true,
    OnMatchEnd = "Replay",         -- "Replay" | "Lobby" | "Stop"

    -- Auto Play (2x3 rectangle around AnchorPosition)
    AutoPlace = true,
    AutoUpgrade = true,
    AnchorPosition = Vector3.new(-2945.56, 94.81, -692.66),
    PlaceSpacingX = 3.0,
    PlaceSpacingZ = 3.0,
    MaxPlaceUnits = 6,
    MaxUpgrade = 0,                -- 0 = Max
    AutoPlayDelay = 0.45,

    -- FPS & CPU/RAM Boost (default ON + 30 FPS cap)
    SuperBoostFPS = true,
    FpsCap = 30,                   -- 0 = Off, 60, 30, 20, 15

    -- Cross-server persistence
    AutoQueueOnTeleport = true,
    ScriptUrl = "https://raw.githubusercontent.com/Kiencuong987/automatch/refs/heads/main/auto_match.lua",

    -- Timings & hotkey
    LoopDelay = 0.35,
    PodSearchTimeout = 15,
    NoticeWaitSeconds = 5.2,
    ToggleKey = Enum.KeyCode.RightShift,

    Remotes = {
        EndpointsRoot = "endpoints",
        ClientToServer = "client_to_server",
        JoinLobby = "request_join_lobby",
        LockLevel = "request_lock_level",
        StartGame = "request_start_game",
        VoteStart = "vote_start",
        SkipWaveCandidates = { "vote_wave_skip", "skip_wave", "request_skip_wave" },
        SpawnUnitCandidates = { "spawn_unit", "place_unit", "request_spawn_unit" },
        UpgradeUnitCandidates = { "upgrade_unit_ingame", "upgrade_unit", "request_upgrade_unit" },
        ReplayCandidates = { "request_replay", "replay", "replay_level", "vote_replay" },
        ReturnLobby = "teleport_back_to_lobby",
    },
}

-- Consolidated constant tables (zero hot-loop allocations & low top-level local count)
local CONST = {
    CONFIG_DIR = "AA_AutoMatch",
    PERSISTED_KEYS = {
        "Enabled", "AutoDismissPopups", "AutoEquipUnit", "TargetUnit",
        "LobbyGroup", "LevelId", "Difficulty", "FriendsOnly", "IsInfinite",
        "AutoVoteStart", "AutoSkipWave", "OnMatchEnd",
        "AutoPlace", "AutoUpgrade", "PlaceSpacingX", "PlaceSpacingZ",
        "MaxPlaceUnits", "MaxUpgrade", "SuperBoostFPS", "FpsCap", "AutoQueueOnTeleport",
    },
    LOBBY_GROUPS = { "Story", "Infinite", "Raid", "Challenge" },
    DIFFICULTIES = { "Normal", "Hard" },
    END_ACTIONS = { "Replay", "Lobby", "Stop" },
    MAX_PLACE_OPTIONS = { 1, 2, 3, 4, 5, 6, 8 },
    MAX_UPGRADE_OPTIONS = { 3, 5, 8, 10, 0 },
    FPS_CAP_OPTIONS = { 30, 20, 15, 0, 60 },

    UNIT_FOLDERS = { "_UNITS", "Units" },
    PROTECT_FOLDERS = { "_LOBBIES", "_DATA" },
    EXCLUDE_FOLDERS = { "_UNITS", "Units", "_ENEMIES", "Enemies", "_MOBS", "Mobs" },
    YEN_STAT_NAMES = { "resource", "Resource", "yen", "Yen", "Cash", "Money", "Gold" },
    YEN_ATTR_NAMES = { "resource", "Resource", "Yen", "Cash", "Money" },
    COST_STAT_NAMES = { "upgrade_cost", "UpgradeCost", "next_cost", "cost", "Cost" },
    CLICK_SIGNALS = { "Activated", "MouseButton1Click", "MouseButton1Down" },

    EXACT_OK_TEXTS = { "được rồi", "duoc roi", "okay", "ok" },
    SUB_NOTICE_TEXTS = { "tôi hiểu", "toi hieu", "i understand" },
    EXACT_CLAIM_TEXTS = { "nhận", "nhan", "claim" },
    SUB_UNEQUIP_ALL = { "bỏ trang bị tất cả", "unequip all" },
    EXACT_X_TEXTS = { "x" },
    EXACT_UNITS_TEXTS = { "đơn vị", "don vi", "units" },
    SUB_UNEQUIP_TEXTS = { "bỏ trang bị", "unequip" },
    EXACT_UNEQUIP_TEXTS = { "bỏ trang bị", "bo trang bi", "unequip" },
    EXACT_EQUIP_TEXTS = { "trang bị", "trang bi", "equip" },
    EXACT_START_TEXTS = { "start", "bắt đầu", "bat dau", "vote start" },
    EXACT_SKIP_TEXTS = { "skip", "skip wave", "bỏ qua", "bo qua", "bỏ qua đợt", "chuyển đợt" },
    EXACT_NEXT_TEXTS = { "tiếp theo", "tiep theo", "next" },
    EXACT_REPLAY_TEXTS = { "replay", "chơi lại", "choi lai", "chơi tiếp", "choi tiep", "play again", "retry" },
    SUB_REPLAY_TEXTS = { "chơi lại", "choi lai", "replay" },
    SUB_AUTO_TEXTS = { "auto" },
    EXACT_LOBBY_TEXTS = { "lobby", "return", "về sảnh", "ve sanh", "return to lobby" },
    EXACT_END_ANY = { "tiếp theo", "tiep theo", "next", "replay", "chơi lại", "choi lai", "chơi tiếp", "choi tiep", "play again", "retry" },
    EXACT_END_ACTION = { "replay", "chơi lại", "choi lai", "chơi tiếp", "choi tiep", "play again", "retry", "lobby", "return", "về sảnh", "ve sanh", "return to lobby" },

    DISABLE_EFFECT_CLASSES = {
        ParticleEmitter = true, Trail = true, Smoke = true, Fire = true,
        Sparkles = true, Beam = true, Highlight = true,
        PointLight = true, SpotLight = true, SurfaceLight = true,
    },
    DESTROY_EFFECT_CLASSES = {
        Explosion = true, SelectionBox = true, SelectionSphere = true, SurfaceAppearance = true,
    },
    BILLBOARD_CLASSES = {
        BillboardGui = true, SurfaceGui = true,
    },
    MAP_PART_CLASSES = {
        Part = true, MeshPart = true, UnionOperation = true, WedgePart = true,
        CornerWedgePart = true, TrussPart = true, SpawnLocation = true, Seat = true, VehicleSeat = true,
    },
    LIGHTING_DISABLE_CLASSES = {
        BloomEffect = true, BlurEffect = true, ColorCorrectionEffect = true,
        DepthOfFieldEffect = true, SunRaysEffect = true, Clouds = true,
    },
    FX_CONTAINERS = {
        _fx = true, fx = true, vfx = true, effects = true, debris = true,
        _vfx = true, projectiles = true, _projectiles = true,
    },
    ENEMY_CONTAINERS = {
        _enemies = true, enemies = true, _mobs = true, mobs = true,
        _creeps = true, creeps = true, enemy = true, npcs = true,
    },
    SKIP_IGNORE_GUIS = {
        spawn_units = true, chat = true, minimap = true, backpack = true,
        inventory = true, shop = true, summon = true, settings = true,
        leaderboard = true, playerlist = true, emotes = true, freecam = true,
    },
}

-- Per-account JSON config persistence
local function getConfigFilePath()
    local rawName = LOCAL_NAME or tostring(LOCAL_UID or "default")
    local safeName = string.gsub(rawName, "[^%w_%-]", "_")
    return CONST.CONFIG_DIR .. "/" .. safeName .. ".json"
end

local function saveAccountConfig()
    if not (writefile and HttpService) then return false end
    return pcall(function()
        if isfolder and makefolder and not isfolder(CONST.CONFIG_DIR) then
            makefolder(CONST.CONFIG_DIR)
        end
        local data = {}
        local keys = CONST.PERSISTED_KEYS
        for i = 1, #keys do
            local k = keys[i]
            data[k] = Config[k]
        end
        local a = Config.AnchorPosition
        data.AnchorX, data.AnchorY, data.AnchorZ = a.X, a.Y, a.Z
        writefile(getConfigFilePath(), HttpService:JSONEncode(data))
    end)
end

local function applySavedTable(tbl)
    if type(tbl) ~= "table" then return end
    for k, v in pairs(tbl) do
        if k ~= "AnchorX" and k ~= "AnchorY" and k ~= "AnchorZ" and Config[k] ~= nil then
            Config[k] = v
        end
    end
    if type(tbl.AnchorX) == "number" and type(tbl.AnchorY) == "number" and type(tbl.AnchorZ) == "number" then
        Config.AnchorPosition = Vector3.new(tbl.AnchorX, tbl.AnchorY, tbl.AnchorZ)
    end
    Config.IsInfinite = (Config.LobbyGroup == "Infinite")
end

local function loadAccountConfig()
    local filePath = getConfigFilePath()
    local loaded = false
    if isfile and readfile and HttpService and isfile(filePath) then
        local ok, raw = pcall(readfile, filePath)
        if ok and type(raw) == "string" and raw ~= "" then
            local okDec, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
            if okDec and type(decoded) == "table" then
                applySavedTable(decoded)
                loaded = true
            end
        end
    end
    if not loaded then
        saveAccountConfig()
    end
end

loadAccountConfig()

if getgenv and type(getgenv()._AA_QueuedConfig) == "table" then
    applySavedTable(getgenv()._AA_QueuedConfig)
    getgenv()._AA_QueuedConfig = nil
    saveAccountConfig()
end

-- Runtime state & weak caches (zero Instance memory leaks)
local running = true
local connections = {}
local fpsConnections = {}
local screenGui = nil
local uiRefs = {}
local statusText = "Initializing..."

local startupDone = false
local teleportQueued = false
local fpsFloorPart = nil
local fpsBoostApplied = false
local fpsBoostReady = false
local savedLighting = nil

local cachedC2S = nil
local endpointCache = {}
local cachedDataFolder = nil
local cachedGameFinished = nil
local cachedUnitsFolder = nil
local cachedMatchSpots = nil
local cachedWorkingUnitId = nil
local cachedGcIds = nil
local cachedYenStat = nil
local cachedYenLabel = nil
local cachedClickAnywhereLbl = nil
local cachedSkipRemote = nil
local cachedSkipBtn = nil
local cachedSkipGui = nil

local blockedSpots = {}
local guiWatcherConnected = false
local skipGuiDirty = true
local lastSkipAttempt = 0
local lastSkipGuiScan = 0
local lastSkipRemoteAttempt = 0
local lastYenGuiScan = 0
local lastResultGuiScan = 0
local lastAutoPlayAttempt = 0
local globalPlacePauseUntil = 0
local globalUpgradePauseUntil = 0
local minNextUpgradeYen = 0
local allUnitsMaxedCount = -1

local pendingFpsModels = setmetatable({}, { __mode = "k" })
local maxedUnits = setmetatable({}, { __mode = "k" })
local failedUpgradeYen = setmetatable({}, { __mode = "k" })
local unitRetryAfter = setmetatable({}, { __mode = "k" })
local nonOwnedUnitCache = setmetatable({}, { __mode = "k" })

-- Utilities
local function log(fmt, ...)
    print(string.format("[AA-AutoMatch] " .. fmt, ...))
end

local function setStatus(text)
    if statusText == text then return end
    statusText = text
    local lbl = uiRefs.StatusLabel
    if lbl and lbl.Parent then
        lbl.Text = "Status: " .. text
    end
end

local function trackConn(conn)
    if conn then table.insert(connections, conn) end
    return conn
end

local function isActive()
    return running and Config.Enabled
end

local function isInLobby()
    return Workspace:FindFirstChild("_LOBBIES") ~= nil
end

local function cycleOption(list, current)
    for i = 1, #list do
        if list[i] == current then
            return list[(i % #list) + 1]
        end
    end
    return list[1]
end

local function normalizeText(str)
    if type(str) ~= "string" or str == "" then return "" end
    local s = string.find(str, "<", 1, true) and string.gsub(str, "<[^>]+>", "") or str
    s = string.gsub(s, "%s+", " ")
    s = string.match(s, "^%s*(.-)%s*$") or ""
    return string.lower(s)
end

local function getC2S()
    if cachedC2S and cachedC2S.Parent then
        return cachedC2S
    end
    local root = ReplicatedStorage:FindFirstChild(Config.Remotes.EndpointsRoot)
    local c2s = root and root:FindFirstChild(Config.Remotes.ClientToServer) or nil
    if c2s then
        cachedC2S = c2s
        table.clear(endpointCache)
    end
    return c2s
end

local function getEndpoint(name)
    local cached = endpointCache[name]
    if cached and cached.Parent then
        return cached
    end
    local c2s = getC2S()
    local r = c2s and c2s:FindFirstChild(name) or nil
    if r then
        endpointCache[name] = r
    end
    return r
end

local function getFirstEndpoint(names)
    for i = 1, #names do
        local r = getEndpoint(names[i])
        if r then return r end
    end
    return nil
end

local function invokeRemoteDirect(remote, ...)
    local r1, r2 = remote:InvokeServer(...)
    if (r1 == nil or r1 == false) and type(r2) == "string" then
        return r2
    end
    return r1
end

local function fireRemoteDirect(remote, ...)
    remote:FireServer(...)
    return true
end

local function invokeOrFire(remote, ...)
    if not remote then return false, "missing remote" end
    local cls = remote.ClassName
    if cls == "RemoteFunction" then
        return pcall(invokeRemoteDirect, remote, ...)
    elseif cls == "RemoteEvent" then
        return pcall(fireRemoteDirect, remote, ...)
    end
    return false, "invalid remote"
end

local function getGameFinishedFlag()
    if not (cachedDataFolder and cachedDataFolder.Parent) then
        cachedDataFolder = Workspace:FindFirstChild("_DATA")
        cachedGameFinished = nil
    end
    if cachedDataFolder then
        if not (cachedGameFinished and cachedGameFinished.Parent) then
            local fin = cachedDataFolder:FindFirstChild("GameFinished")
            if fin and fin:IsA("BoolValue") then
                cachedGameFinished = fin
            end
        end
        if cachedGameFinished then
            return cachedGameFinished.Value, true
        end
    end
    return false, false
end

-- GUI inspection & clicking (zero vararg table allocations)
local function isGuiVisible(obj)
    local cur = obj
    while cur do
        local cls = cur.ClassName
        if cls == "ScreenGui" then
            return cur.Enabled and cur ~= screenGui
        elseif cur:IsA("GuiObject") and not cur.Visible then
            return false
        end
        cur = cur.Parent
    end
    return false
end

local function getButtonTexts(btn)
    local out = {}
    if not btn then return out end
    local cls = btn.ClassName
    if (cls == "TextButton" or cls == "TextBox") and btn.Text ~= "" then
        local t = normalizeText(btn.Text)
        if t ~= "" then out[#out + 1] = t end
    end
    local desc = btn:GetDescendants()
    for i = 1, #desc do
        local d = desc[i]
        if d.ClassName == "TextLabel" and d.Visible and d.Text ~= "" then
            local t = normalizeText(d.Text)
            if t ~= "" then out[#out + 1] = t end
        end
    end
    return out
end

local function hasExactInList(texts, targets)
    for i = 1, #texts do
        local t = texts[i]
        for j = 1, #targets do
            if t == targets[j] then return true, t end
        end
    end
    return false
end

local function hasSubInList(texts, targets)
    for i = 1, #texts do
        local t = texts[i]
        for j = 1, #targets do
            if string.find(t, targets[j], 1, true) then return true, t end
        end
    end
    return false
end

local function findVisibleButtonInContainer(container, predicate)
    local desc = container:GetDescendants()
    for i = 1, #desc do
        local inst = desc[i]
        local cls = inst.ClassName
        if (cls == "TextButton" or cls == "ImageButton") and inst.Visible and isGuiVisible(inst) then
            local sz = inst.AbsoluteSize
            if sz.X > 4 and sz.Y > 4 then
                local texts = getButtonTexts(inst)
                local ok, matched = predicate(inst, texts)
                if ok then return inst, matched or texts[1] or "" end
            end
        end
    end
    return nil
end

local function findVisibleButton(predicate, ignoreSet)
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then return nil end
    local children = pg:GetChildren()
    for i = 1, #children do
        local container = children[i]
        if container ~= screenGui then
            local cls = container.ClassName
            local enabled = (cls == "ScreenGui" and container.Enabled)
                or (cls ~= "ScreenGui" and container:IsA("GuiObject") and container.Visible)
            if enabled and not (ignoreSet and ignoreSet[string.lower(container.Name)]) then
                local btn, matched = findVisibleButtonInContainer(container, predicate)
                if btn then return btn, matched end
            end
        end
    end
    return nil
end

local function clickGuiButton(btn)
    if not btn or not btn.Parent then return false end
    local clicked = false

    if getconnections then
        local sigs = CONST.CLICK_SIGNALS
        for i = 1, #sigs do
            local sigName = sigs[i]
            pcall(function()
                for _, conn in ipairs(getconnections(btn[sigName])) do
                    if conn.Enabled and conn.Function then
                        task.spawn(conn.Function)
                        clicked = true
                    elseif conn.Fire then
                        conn:Fire()
                        clicked = true
                    end
                end
            end)
        end
    end

    if not clicked and firesignal then
        pcall(firesignal, btn.Activated)
        pcall(firesignal, btn.MouseButton1Click)
        clicked = true
    end

    if not clicked and VirtualInputManager then
        pcall(function()
            local inset = GuiService and GuiService:GetGuiInset() or Vector2.new(0, 0)
            local sg = btn:FindFirstAncestorOfClass("ScreenGui")
            local offsetY = (sg and sg.IgnoreGuiInset) and 0 or inset.Y
            local cx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5
            local cy = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5 + offsetY
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 0)
            task.wait(0.04)
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 0)
            clicked = true
        end)
    end

    return clicked
end

-- Unit ownership & stats (cached folder + weak negative cache)
local function isOwnedUnitModel(model)
    if not model or model.ClassName ~= "Model" then return false end
    local owner = model:FindFirstChild("Owner")
    if owner then
        local ocls = owner.ClassName
        if ocls == "ObjectValue" and owner.Value == LocalPlayer then return true end
        if ocls == "StringValue" and owner.Value == LOCAL_NAME then return true end
    end
    local stats = model:FindFirstChild("_stats")
    if stats then
        local pVal = stats:FindFirstChild("player") or stats:FindFirstChild("Player") or stats:FindFirstChild("owner")
        if pVal then
            local pcls = pVal.ClassName
            if pcls == "ObjectValue" and pVal.Value == LocalPlayer then return true end
            if pcls == "StringValue" and pVal.Value == LOCAL_NAME then return true end
        end
    end
    local attrOwner = model:GetAttribute("Owner") or model:GetAttribute("Player")
    return attrOwner == LOCAL_NAME or attrOwner == LOCAL_UID
end

local function getUnitsFolder()
    if cachedUnitsFolder and cachedUnitsFolder.Parent then
        return cachedUnitsFolder
    end
    local folders = CONST.UNIT_FOLDERS
    for i = 1, #folders do
        local f = Workspace:FindFirstChild(folders[i])
        if f then
            cachedUnitsFolder = f
            return f
        end
    end
    return nil
end

local function getOwnedUnitModels()
    local owned = {}
    local folder = getUnitsFolder()
    if not folder then return owned end
    local children = folder:GetChildren()
    local now = os.clock()
    for i = 1, #children do
        local child = children[i]
        local skipUntil = nonOwnedUnitCache[child]
        if not skipUntil or now >= skipUntil then
            if isOwnedUnitModel(child) then
                nonOwnedUnitCache[child] = nil
                owned[#owned + 1] = child
            elseif child.ClassName == "Model" and child:FindFirstChild("_stats") then
                nonOwnedUnitCache[child] = now + 5.0
            end
        end
    end
    return owned
end

-- Super Boost FPS (low CPU & RAM: frees texture RAM, hides map geometry safely, deletes enemies & FX, keeps units & Replay intact)
local function isPlacedUnitModel(model)
    if not model or model.ClassName ~= "Model" then return false end
    if isOwnedUnitModel(model) then return true end

    local owner = model:FindFirstChild("Owner")
    if owner and owner:IsA("ValueBase") and owner.Value ~= nil then return true end

    local stats = model:FindFirstChild("_stats")
    if stats then
        if stats:FindFirstChild("hp") or stats:FindFirstChild("HP")
            or stats:FindFirstChild("health") or stats:FindFirstChild("Health")
            or stats:FindFirstChild("max_hp") or stats:FindFirstChild("MaxHealth")
            or stats:FindFirstChild("walkspeed") or stats:FindFirstChild("WalkSpeed") then
            return false
        end
        local pVal = stats:FindFirstChild("player") or stats:FindFirstChild("Player") or stats:FindFirstChild("owner")
        if pVal and pVal:IsA("ValueBase") and pVal.Value ~= nil then return true end
        if stats:FindFirstChild("upgrade") or stats:FindFirstChild("Upgrade")
            or stats:FindFirstChild("upgrade_cost") or stats:FindFirstChild("damage")
            or stats:FindFirstChild("Damage") or stats:FindFirstChild("range") then
            return true
        end
    end
    return false
end

local FPS_OPS = {
    disable = function(inst)
        inst.Enabled = false
    end,
    muteSound = function(inst)
        inst.Volume = 0
        inst:Stop()
    end,
    destroy = function(inst)
        if inst and inst.Parent then
            inst:Destroy()
        end
    end,
    clearChildren = function(inst)
        if inst and inst.Parent then
            inst:ClearAllChildren()
        end
    end,
    stripTexture = function(inst)
        inst.Transparency = 1
        inst.Texture = ""
    end,
    stripSpecialMesh = function(inst)
        inst.TextureId = ""
    end,
    stripMeshPartTex = function(inst)
        inst.TextureID = ""
    end,
    simplifyPart = function(inst)
        inst.CastShadow = false
        inst.Reflectance = 0
        inst.Material = Enum.Material.SmoothPlastic
    end,
    hideMapPart = function(inst)
        inst.Transparency = 1
        inst.CastShadow = false
        inst.Reflectance = 0
        inst.CanTouch = false
        inst.Material = Enum.Material.SmoothPlastic
    end,
    stripAtmosphere = function(inst)
        inst.Density = 0
        inst.Offset = 0
        inst.Glare = 0
        inst.Haze = 0
    end,
    stripSky = function(inst)
        inst.CelestialBodiesShown = false
        inst.StarCount = 0
        inst.SkyboxBk = ""
        inst.SkyboxDn = ""
        inst.SkyboxFt = ""
        inst.SkyboxLf = ""
        inst.SkyboxRt = ""
        inst.SkyboxUp = ""
    end,
}

local function removeSafetyFloor()
    if fpsFloorPart then
        pcall(FPS_OPS.destroy, fpsFloorPart)
        fpsFloorPart = nil
    end
end

local function ensureSafetyFloor()
    if not Config.SuperBoostFPS then return end
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return end

    if not fpsFloorPart or not fpsFloorPart.Parent then
        local p = Instance.new("Part")
        p.Name = "_AA_FPS_Floor"
        p.Size = Vector3.new(2048, 4, 2048)
        p.Anchored = true
        p.CanCollide = true
        p.CanTouch = false
        p.Transparency = 1
        p.CastShadow = false
        p.Material = Enum.Material.SmoothPlastic
        p.CFrame = CFrame.new(root.Position.X, root.Position.Y - 4.2, root.Position.Z)
        p.Parent = Workspace
        fpsFloorPart = p
    elseif math.abs(root.Position.X - fpsFloorPart.Position.X) > 400 or math.abs(root.Position.Z - fpsFloorPart.Position.Z) > 400 then
        fpsFloorPart.CFrame = CFrame.new(root.Position.X, fpsFloorPart.Position.Y, root.Position.Z)
    end
end

local function isProtectedObject(inst)
    if not inst or inst == fpsFloorPart or inst == Workspace or inst == Lighting then return true end
    local cls = inst.ClassName
    if cls == "Terrain" or cls == "Camera" then return true end

    local pFolders = CONST.PROTECT_FOLDERS
    for i = 1, #pFolders do
        local f = Workspace:FindFirstChild(pFolders[i])
        if f and (inst == f or inst:IsDescendantOf(f)) then return true end
    end

    local plrs = Players:GetPlayers()
    for i = 1, #plrs do
        local ch = plrs[i].Character
        if ch and (inst == ch or inst:IsDescendantOf(ch)) then
            return true
        end
    end

    local uf = getUnitsFolder()
    if uf and (inst == uf or inst:IsDescendantOf(uf)) then
        if inst == uf then return true end
        local cur = inst
        while cur and cur ~= uf do
            if cur.ClassName == "Model" and isPlacedUnitModel(cur) then
                return true
            end
            cur = cur.Parent
        end
    end

    if cls == "Model" and isPlacedUnitModel(inst) then
        return true
    end
    return false
end

local function isGameLoading()
    if not game:IsLoaded() then return true end
    local char = LocalPlayer and LocalPlayer.Character
    if not (char and char:FindFirstChild("HumanoidRootPart")) then return true end

    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then
        local guis = pg:GetChildren()
        for i = 1, #guis do
            local sg = guis[i]
            if sg.ClassName == "ScreenGui" and sg.Enabled and sg ~= screenGui then
                local ln = string.lower(sg.Name)
                if string.find(ln, "load", 1, true) or string.find(ln, "teleport", 1, true) or string.find(ln, "travel", 1, true) then
                    local f = sg:FindFirstChildWhichIsA("GuiObject", true)
                    if f and f.Visible then return true end
                end
                if not CONST.SKIP_IGNORE_GUIS[ln] then
                    local desc = sg:GetDescendants()
                    if #desc <= 80 then
                        for j = 1, #desc do
                            local d = desc[j]
                            if d.ClassName == "TextLabel" and d.Visible and d.Text ~= "" then
                                local lt = normalizeText(d.Text)
                                if string.find(lt, "du hành đến", 1, true) or string.find(lt, "traveling to", 1, true)
                                    or string.find(lt, "gợi ý:", 1, true) then
                                    return true
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

local function optimizeProtectedDescendant(d, keepOwnBillboard)
    local cls = d.ClassName
    if cls == "Sound" then
        pcall(FPS_OPS.muteSound, d)
    elseif CONST.DISABLE_EFFECT_CLASSES[cls] then
        pcall(FPS_OPS.disable, d)
    elseif CONST.DESTROY_EFFECT_CLASSES[cls] then
        pcall(FPS_OPS.destroy, d)
    elseif CONST.BILLBOARD_CLASSES[cls] then
        if not keepOwnBillboard then
            pcall(FPS_OPS.disable, d)
        end
    elseif CONST.MAP_PART_CLASSES[cls] then
        pcall(FPS_OPS.simplifyPart, d)
    end
end

local function optimizeMapDescendant(d, inMatch)
    local cls = d.ClassName
    if cls == "Sound" then
        pcall(FPS_OPS.muteSound, d)
    elseif CONST.DISABLE_EFFECT_CLASSES[cls] or CONST.BILLBOARD_CLASSES[cls] then
        pcall(FPS_OPS.disable, d)
    elseif CONST.DESTROY_EFFECT_CLASSES[cls] then
        pcall(FPS_OPS.destroy, d)
    elseif cls == "Decal" or cls == "Texture" then
        pcall(FPS_OPS.stripTexture, d)
    elseif cls == "SpecialMesh" then
        pcall(FPS_OPS.stripSpecialMesh, d)
    elseif CONST.MAP_PART_CLASSES[cls] then
        pcall(FPS_OPS.hideMapPart, d)
        if cls == "MeshPart" then
            pcall(FPS_OPS.stripMeshPartTex, d)
        end
    elseif inMatch and cls == "Model" then
        if d:FindFirstChildOfClass("Humanoid") or d:FindFirstChildOfClass("AnimationController") then
            pcall(FPS_OPS.destroy, d)
        end
    end
end

local function optimizeObjectForFPS(inst)
    if not Config.SuperBoostFPS or not inst or not inst.Parent then return end
    if inst == fpsFloorPart then return end

    local cls = inst.ClassName
    if cls == "Terrain" or cls == "Camera" then return end

    if inst.Parent == Lighting or inst:IsDescendantOf(Lighting) then
        if CONST.LIGHTING_DISABLE_CLASSES[cls] then
            pcall(FPS_OPS.disable, inst)
        elseif cls == "Atmosphere" then
            pcall(FPS_OPS.stripAtmosphere, inst)
        elseif cls == "Sky" then
            pcall(FPS_OPS.stripSky, inst)
        end
        return
    end

    if cachedDataFolder and cachedDataFolder.Parent and (inst == cachedDataFolder or inst:IsDescendantOf(cachedDataFolder)) then
        return
    end

    if cls == "Sound" then
        pcall(FPS_OPS.muteSound, inst)
        return
    end

    if CONST.DISABLE_EFFECT_CLASSES[cls] then
        pcall(FPS_OPS.disable, inst)
        return
    end

    if CONST.DESTROY_EFFECT_CLASSES[cls] then
        pcall(FPS_OPS.destroy, inst)
        return
    end

    if CONST.BILLBOARD_CLASSES[cls] then
        local char = LocalPlayer.Character
        if not (char and inst:IsDescendantOf(char)) then
            pcall(FPS_OPS.disable, inst)
        end
        return
    end

    if isProtectedObject(inst) then
        if CONST.MAP_PART_CLASSES[cls] or inst:IsA("BasePart") then
            pcall(FPS_OPS.simplifyPart, inst)
        end
        return
    end

    local parent = inst.Parent
    local lname = string.lower(inst.Name)
    if parent == Workspace and (CONST.ENEMY_CONTAINERS[lname] or CONST.FX_CONTAINERS[lname]) then
        pcall(FPS_OPS.clearChildren, inst)
        return
    end

    local cur = parent
    while cur and cur ~= Workspace do
        local cName = string.lower(cur.Name)
        if CONST.ENEMY_CONTAINERS[cName] or CONST.FX_CONTAINERS[cName] then
            pcall(FPS_OPS.destroy, inst)
            return
        end
        cur = cur.Parent
    end

    if not isInLobby() then
        local uf = getUnitsFolder()
        if uf and (inst == uf or inst:IsDescendantOf(uf)) then
            if cls == "Model" and not isPlacedUnitModel(inst) then
                pcall(FPS_OPS.destroy, inst)
            end
            return
        end

        if cls == "Model" then
            if inst:FindFirstChildOfClass("Humanoid") or inst:FindFirstChildOfClass("AnimationController") then
                pcall(FPS_OPS.destroy, inst)
                return
            end
        end
    end

    if cls == "Decal" or cls == "Texture" then
        pcall(FPS_OPS.stripTexture, inst)
    elseif cls == "SpecialMesh" then
        pcall(FPS_OPS.stripSpecialMesh, inst)
    elseif CONST.MAP_PART_CLASSES[cls] or inst:IsA("BasePart") then
        pcall(FPS_OPS.hideMapPart, inst)
        if cls == "MeshPart" then
            pcall(FPS_OPS.stripMeshPartTex, inst)
        end
    end
end

local function sweepWorkspaceForFPS()
    if not Config.SuperBoostFPS then return end
    ensureSafetyFloor()

    local terrain = Workspace:FindFirstChildOfClass("Terrain")
    if terrain then
        pcall(terrain.Clear, terrain)
        pcall(function()
            terrain.WaterWaveSize = 0
            terrain.WaterWaveSpeed = 0
            terrain.WaterReflectance = 0
            terrain.WaterTransparency = 1
        end)
        if sethiddenproperty then pcall(sethiddenproperty, terrain, "Decoration", false) end
    end

    if SoundService then
        pcall(function() SoundService.AmbientReverb = Enum.ReverbType.NoReverb end)
        local sDesc = SoundService:GetDescendants()
        for i = 1, #sDesc do
            if sDesc[i].ClassName == "Sound" then
                pcall(FPS_OPS.muteSound, sDesc[i])
            end
        end
    end

    local lightKids = Lighting:GetChildren()
    for i = 1, #lightKids do
        optimizeObjectForFPS(lightKids[i])
    end

    -- Snapshot player characters once per sweep (avoids thousands of Players:GetPlayers() calls)
    local charSet = {}
    local ownChar = LocalPlayer.Character
    local plrs = Players:GetPlayers()
    for i = 1, #plrs do
        local ch = plrs[i].Character
        if ch then charSet[ch] = true end
    end

    local inMatch = not isInLobby()
    local unitsFolder = getUnitsFolder()
    local processed = 0
    local wsKids = Workspace:GetChildren()
    for i = 1, #wsKids do
        local child = wsKids[i]
        if child and child.Parent then
            local lname = string.lower(child.Name)
            local ccls = child.ClassName
            if child == fpsFloorPart or ccls == "Terrain" or ccls == "Camera" or lname == "_data" or lname == "_lobbies" then
                -- protected system container
            elseif CONST.ENEMY_CONTAINERS[lname] or CONST.FX_CONTAINERS[lname] then
                pcall(FPS_OPS.clearChildren, child)
            elseif charSet[child] then
                local isOwn = (child == ownChar)
                local desc = child:GetDescendants()
                for j = 1, #desc do
                    local d = desc[j]
                    if d and d.Parent then optimizeProtectedDescendant(d, isOwn) end
                end
            elseif child == unitsFolder then
                local uKids = child:GetChildren()
                for j = 1, #uKids do
                    local u = uKids[j]
                    if u and u.Parent then
                        if u.ClassName == "Model" and isPlacedUnitModel(u) then
                            local desc = u:GetDescendants()
                            for k = 1, #desc do
                                local d = desc[k]
                                if d and d.Parent then optimizeProtectedDescendant(d, false) end
                            end
                        elseif inMatch and u.ClassName == "Model" then
                            pcall(FPS_OPS.destroy, u)
                        end
                    end
                end
            else
                optimizeMapDescendant(child, inMatch)
                if child.Parent then
                    local desc = child:GetDescendants()
                    for j = 1, #desc do
                        local d = desc[j]
                        if d and d.Parent then
                            optimizeMapDescendant(d, inMatch)
                        end
                        processed = processed + 1
                        if processed >= 350 then
                            processed = 0
                            task.wait()
                        end
                    end
                end
            end
        end
    end
end

local function applyFpsCap(cap)
    Config.FpsCap = cap or 0
    if setfpscap then
        pcall(setfpscap, Config.FpsCap)
    end
end

local function flushPendingFpsModels()
    if not Config.SuperBoostFPS or not fpsBoostReady then return end
    local now = os.clock()
    for inst, readyAt in pairs(pendingFpsModels) do
        if now >= readyAt then
            pendingFpsModels[inst] = nil
            if inst and inst.Parent then
                optimizeObjectForFPS(inst)
            end
        end
    end
end

local function onWorkspaceDescendantAdded(inst)
    if not Config.SuperBoostFPS or not fpsBoostReady or inst == fpsFloorPart then return end

    local cls = inst.ClassName
    if CONST.DISABLE_EFFECT_CLASSES[cls] then
        pcall(FPS_OPS.disable, inst)
        return
    elseif cls == "Sound" then
        pcall(FPS_OPS.muteSound, inst)
        return
    elseif CONST.BILLBOARD_CLASSES[cls] then
        local char = LocalPlayer.Character
        if not (char and inst:IsDescendantOf(char)) then
            pcall(FPS_OPS.disable, inst)
        end
        return
    elseif CONST.DESTROY_EFFECT_CLASSES[cls] then
        task.defer(FPS_OPS.destroy, inst)
        return
    end

    local parent = inst.Parent
    if not parent then return end

    local finished = getGameFinishedFlag()
    if finished then return end
    if cachedDataFolder and (inst == cachedDataFolder or inst:IsDescendantOf(cachedDataFolder)) then return end

    if cls == "Model" then
        local pName = string.lower(parent.Name)
        if CONST.ENEMY_CONTAINERS[pName] or CONST.FX_CONTAINERS[pName] then
            task.defer(FPS_OPS.destroy, inst)
        elseif pName == "_units" or pName == "units" or parent == Workspace then
            pendingFpsModels[inst] = os.clock() + 0.25
        end
    elseif parent == Workspace and CONST.MAP_PART_CLASSES[cls] then
        task.defer(optimizeObjectForFPS, inst)
    end
end

local function onLightingDescendantAdded(inst)
    if Config.SuperBoostFPS and fpsBoostReady then
        task.defer(optimizeObjectForFPS, inst)
    end
end

local function onSoundDescendantAdded(inst)
    if Config.SuperBoostFPS and fpsBoostReady and inst.ClassName == "Sound" then
        pcall(FPS_OPS.muteSound, inst)
    end
end

local function setSuperBoostFPS(enabled)
    Config.SuperBoostFPS = enabled
    if enabled then
        if not savedLighting then
            savedLighting = {
                GlobalShadows = Lighting.GlobalShadows,
                FogEnd = Lighting.FogEnd,
                Brightness = Lighting.Brightness,
                Ambient = Lighting.Ambient,
                OutdoorAmbient = Lighting.OutdoorAmbient,
            }
        end
        pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)
        pcall(function() settings().Rendering.MeshPartDetailLevel = Enum.MeshPartDetailLevel.Level01 end)
        pcall(function() UserSettings():GetService("UserGameSettings").SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel1 end)
        if sethiddenproperty then
            pcall(sethiddenproperty, Lighting, "Technology", Enum.Technology.Compatibility)
        end
        pcall(function()
            Lighting.GlobalShadows = false
            Lighting.FogEnd = 9e9
            Lighting.Brightness = 1
            Lighting.Ambient = Color3.fromRGB(165, 165, 165)
            Lighting.OutdoorAmbient = Color3.fromRGB(165, 165, 165)
            Lighting.EnvironmentDiffuseScale = 0
            Lighting.EnvironmentSpecularScale = 0
        end)
        sweepWorkspaceForFPS()
        table.clear(pendingFpsModels)
        fpsBoostReady = true
        if #fpsConnections == 0 then
            fpsConnections[1] = Workspace.DescendantAdded:Connect(onWorkspaceDescendantAdded)
            fpsConnections[2] = Lighting.DescendantAdded:Connect(onLightingDescendantAdded)
            if SoundService then
                fpsConnections[3] = SoundService.DescendantAdded:Connect(onSoundDescendantAdded)
            end
        end
        fpsBoostApplied = true
        log("Super Boost FPS: ON")
    else
        fpsBoostReady = false
        table.clear(pendingFpsModels)
        for i = 1, #fpsConnections do pcall(fpsConnections[i].Disconnect, fpsConnections[i]) end
        table.clear(fpsConnections)
        removeSafetyFloor()
        if fpsBoostApplied and savedLighting then
            pcall(function()
                Lighting.GlobalShadows = savedLighting.GlobalShadows
                Lighting.FogEnd = savedLighting.FogEnd
                Lighting.Brightness = savedLighting.Brightness
                Lighting.Ambient = savedLighting.Ambient
                Lighting.OutdoorAmbient = savedLighting.OutdoorAmbient
            end)
            pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Automatic end)
        end
        fpsBoostApplied = false
        log("Super Boost FPS: OFF")
    end
end

-- Teleport persistence
local function queueScriptForTeleport(reason)
    if teleportQueued or not running or not Config.Enabled or not Config.AutoQueueOnTeleport then
        return false
    end
    local qfn = queue_on_teleport or queueonteleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
    if not qfn then return false end

    local a = Config.AnchorPosition
    local payload = string.format([[
if not game:IsLoaded() then game.Loaded:Wait() end
task.wait(3.0)
if getgenv then
    getgenv()._AA_QueuedConfig = {
        Enabled = %s, AutoDismissPopups = %s, AutoEquipUnit = %s,
        TargetUnit = %q, LobbyGroup = %q, LevelId = %q, Difficulty = %q,
        FriendsOnly = %s, IsInfinite = %s, AutoVoteStart = %s, AutoSkipWave = %s,
        OnMatchEnd = %q, AutoPlace = %s, AutoUpgrade = %s,
        PlaceSpacingX = %s, PlaceSpacingZ = %s, MaxPlaceUnits = %d, MaxUpgrade = %d,
        SuperBoostFPS = %s, FpsCap = %d, AutoQueueOnTeleport = %s,
        AnchorX = %.4f, AnchorY = %.4f, AnchorZ = %.4f,
    }
end
local url = %q .. "?t=" .. tostring(os.time())
for i = 1, 3 do
    local ok, src = pcall(function() return game:HttpGet(url) end)
    if ok and type(src) == "string" and #src > 100 then
        local fn = loadstring(src)
        if fn then fn() break end
    end
    task.wait(2)
end
]],
        tostring(Config.Enabled), tostring(Config.AutoDismissPopups), tostring(Config.AutoEquipUnit),
        tostring(Config.TargetUnit), tostring(Config.LobbyGroup), tostring(Config.LevelId), tostring(Config.Difficulty),
        tostring(Config.FriendsOnly), tostring(Config.IsInfinite), tostring(Config.AutoVoteStart), tostring(Config.AutoSkipWave),
        tostring(Config.OnMatchEnd), tostring(Config.AutoPlace), tostring(Config.AutoUpgrade),
        tostring(Config.PlaceSpacingX), tostring(Config.PlaceSpacingZ), Config.MaxPlaceUnits, Config.MaxUpgrade,
        tostring(Config.SuperBoostFPS), tonumber(Config.FpsCap) or 0, tostring(Config.AutoQueueOnTeleport),
        a.X, a.Y, a.Z, tostring(Config.ScriptUrl)
    )

    local ok = pcall(qfn, payload)
    if ok then
        teleportQueued = true
        log("Queued teleport (%s).", tostring(reason))
    end
    return ok
end

pcall(function()
    if LocalPlayer and LocalPlayer.Idled then
        trackConn(LocalPlayer.Idled:Connect(function()
            if not running or not VirtualUser then return end
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new(0, 0))
            end)
        end))
    end
end)

pcall(function()
    if LocalPlayer and LocalPlayer.OnTeleport then
        trackConn(LocalPlayer.OnTeleport:Connect(function(state)
            if state == Enum.TeleportState.Started or state == Enum.TeleportState.InProgress then
                queueScriptForTeleport("OnTeleport")
            elseif state == Enum.TeleportState.Failed then
                teleportQueued = false
            end
        end))
    end
end)

-- UI
local UI_COLORS = {
    GREEN_MAIN = Color3.fromRGB(34, 150, 84),
    RED_MAIN = Color3.fromRGB(165, 52, 58),
    DOT_ON = Color3.fromRGB(72, 220, 128),
    DOT_OFF = Color3.fromRGB(220, 88, 92),
    TOGGLE_ON = Color3.fromRGB(38, 128, 76),
    TOGGLE_OFF = Color3.fromRGB(62, 66, 78),
}

local function styleToggle(btn, on)
    if btn and btn.Parent then
        btn.Text = on and "ON" or "OFF"
        btn.BackgroundColor3 = on and UI_COLORS.TOGGLE_ON or UI_COLORS.TOGGLE_OFF
    end
end

local function refreshUI()
    if uiRefs.ToggleBtn and uiRefs.ToggleBtn.Parent then
        uiRefs.ToggleBtn.Text = Config.Enabled and "AUTO: ON" or "AUTO: OFF"
        uiRefs.ToggleBtn.BackgroundColor3 = Config.Enabled and UI_COLORS.GREEN_MAIN or UI_COLORS.RED_MAIN
    end
    if uiRefs.StatusDot and uiRefs.StatusDot.Parent then
        uiRefs.StatusDot.BackgroundColor3 = Config.Enabled and UI_COLORS.DOT_ON or UI_COLORS.DOT_OFF
    end
    styleToggle(uiRefs.StartupBtn, Config.AutoDismissPopups or Config.AutoEquipUnit)
    styleToggle(uiRefs.AutoPlaceBtn, Config.AutoPlace)
    styleToggle(uiRefs.AutoUpgradeBtn, Config.AutoUpgrade)
    styleToggle(uiRefs.VoteBtn, Config.AutoVoteStart)
    styleToggle(uiRefs.SkipBtn, Config.AutoSkipWave)
    styleToggle(uiRefs.FriendsBtn, Config.FriendsOnly)
    styleToggle(uiRefs.FpsBtn, Config.SuperBoostFPS)
    styleToggle(uiRefs.TeleportBtn, Config.AutoQueueOnTeleport)

    if uiRefs.FpsCapBtn and uiRefs.FpsCapBtn.Parent then
        uiRefs.FpsCapBtn.Text = (Config.FpsCap == 0) and "Off" or (tostring(Config.FpsCap) .. " FPS")
    end
    if uiRefs.ModeBtn and uiRefs.ModeBtn.Parent then uiRefs.ModeBtn.Text = Config.LobbyGroup end
    if uiRefs.DiffBtn and uiRefs.DiffBtn.Parent then uiRefs.DiffBtn.Text = Config.Difficulty end
    if uiRefs.EndBtn and uiRefs.EndBtn.Parent then uiRefs.EndBtn.Text = Config.OnMatchEnd end
    if uiRefs.MaxPlaceBtn and uiRefs.MaxPlaceBtn.Parent then uiRefs.MaxPlaceBtn.Text = tostring(Config.MaxPlaceUnits) end
    if uiRefs.MaxUpgBtn and uiRefs.MaxUpgBtn.Parent then
        uiRefs.MaxUpgBtn.Text = (Config.MaxUpgrade == 0) and "Max" or tostring(Config.MaxUpgrade)
    end
end

local function stopScript()
    if not running then return end
    running = false
    Config.Enabled = false
    fpsBoostReady = false
    for i = 1, #connections do pcall(connections[i].Disconnect, connections[i]) end
    table.clear(connections)
    for i = 1, #fpsConnections do pcall(fpsConnections[i].Disconnect, fpsConnections[i]) end
    table.clear(fpsConnections)
    table.clear(pendingFpsModels)
    table.clear(endpointCache)
    table.clear(blockedSpots)
    table.clear(uiRefs)
    cachedC2S, cachedDataFolder, cachedGameFinished, cachedUnitsFolder = nil, nil, nil, nil
    cachedMatchSpots, cachedGcIds, cachedYenStat, cachedYenLabel = nil, nil, nil, nil
    cachedClickAnywhereLbl, cachedSkipRemote, cachedSkipBtn, cachedSkipGui = nil, nil, nil, nil
    removeSafetyFloor()
    if screenGui then pcall(FPS_OPS.destroy, screenGui); screenGui = nil end
    if getgenv and getgenv()._AA_AutoMatchStop == stopScript then getgenv()._AA_AutoMatchStop = nil end
    log("Stopped.")
end

if getgenv then
    getgenv()._AA_AutoMatchStop = stopScript
end

local function notify(titleText, bodyText, duration)
    if not StarterGui then return end
    pcall(StarterGui.SetCore, StarterGui, "SendNotification", {
        Title = titleText,
        Text = tostring(bodyText),
        Duration = duration or 5,
    })
end

local function parentScreenGui(gui)
    if gethui then
        local ok, h = pcall(gethui)
        if ok and h then
            local old = h:FindFirstChild("AA_AutoMatchUI")
            if old then pcall(FPS_OPS.destroy, old) end
            if pcall(function() gui.Parent = h end) and gui.Parent == h then
                return true
            end
        end
    end
    if CoreGui then
        local okFind, old = pcall(CoreGui.FindFirstChild, CoreGui, "AA_AutoMatchUI")
        if okFind and old then pcall(FPS_OPS.destroy, old) end
        if pcall(function() gui.Parent = CoreGui end) and gui.Parent == CoreGui then
            return true
        end
    end
    local pg = LocalPlayer and LocalPlayer:WaitForChild("PlayerGui", 10)
    if pg then
        local old = pg:FindFirstChild("AA_AutoMatchUI")
        if old then pcall(FPS_OPS.destroy, old) end
        gui.Parent = pg
        return gui.Parent == pg
    end
    return false
end

local function buildUI()
    local function corner(inst, r)
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, r or 6)
        c.Parent = inst
    end

    local gui = Instance.new("ScreenGui")
    gui.Name = "AA_AutoMatchUI"
    gui.DisplayOrder = 999999
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    if not parentScreenGui(gui) then
        error("Failed to attach AA_AutoMatchUI to any GUI container")
    end
    screenGui = gui

    local PANEL_W, HEADER_H, BODY_H, CONTENT_H = 286, 32, 266, 554
    local main = Instance.new("Frame")
    main.Size = UDim2.new(0, PANEL_W, 0, HEADER_H + BODY_H)
    main.Position = UDim2.new(0, 20, 0.5, -(HEADER_H + BODY_H) / 2)
    main.BackgroundColor3 = Color3.fromRGB(22, 24, 30)
    main.BorderSizePixel = 0
    main.Active = true
    main.Parent = gui
    corner(main, 8)

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(52, 58, 72)
    stroke.Thickness = 1
    stroke.Parent = main

    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, HEADER_H)
    header.BackgroundColor3 = Color3.fromRGB(30, 33, 42)
    header.BorderSizePixel = 0
    header.Parent = main
    corner(header, 8)

    local headerCover = Instance.new("Frame")
    headerCover.Size = UDim2.new(1, 0, 0, 8)
    headerCover.Position = UDim2.new(0, 0, 1, -8)
    headerCover.BackgroundColor3 = Color3.fromRGB(30, 33, 42)
    headerCover.BorderSizePixel = 0
    headerCover.Parent = header

    local dot = Instance.new("Frame")
    dot.Size = UDim2.new(0, 10, 0, 10)
    dot.Position = UDim2.new(0, 10, 0.5, -5)
    dot.BackgroundColor3 = UI_COLORS.DOT_ON
    dot.BorderSizePixel = 0
    dot.Parent = header
    corner(dot, 99)
    uiRefs.StatusDot = dot

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -88, 1, 0)
    title.Position = UDim2.new(0, 26, 0, 0)
    title.BackgroundTransparency = 1
    title.Text = "AA Auto Match"
    title.TextColor3 = Color3.fromRGB(235, 240, 248)
    title.TextSize = 13
    title.Font = Enum.Font.GothamBold
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = header

    local minBtn = Instance.new("TextButton")
    minBtn.Size = UDim2.new(0, 24, 0, 22)
    minBtn.Position = UDim2.new(1, -54, 0.5, -11)
    minBtn.BackgroundColor3 = Color3.fromRGB(48, 52, 64)
    minBtn.Text = "-"
    minBtn.TextColor3 = Color3.fromRGB(230, 235, 242)
    minBtn.TextSize = 14
    minBtn.Font = Enum.Font.GothamBold
    minBtn.Parent = header
    corner(minBtn, 5)

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 24, 0, 22)
    closeBtn.Position = UDim2.new(1, -27, 0.5, -11)
    closeBtn.BackgroundColor3 = Color3.fromRGB(150, 48, 54)
    closeBtn.Text = "X"
    closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    closeBtn.TextSize = 12
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.Parent = header
    corner(closeBtn, 5)

    local body = Instance.new("ScrollingFrame")
    body.Size = UDim2.new(1, -14, 0, BODY_H - 10)
    body.Position = UDim2.new(0, 7, 0, HEADER_H + 6)
    body.CanvasSize = UDim2.new(0, 0, 0, CONTENT_H)
    body.ScrollBarThickness = 3
    body.ScrollBarImageColor3 = Color3.fromRGB(90, 98, 120)
    body.BackgroundTransparency = 1
    body.BorderSizePixel = 0
    body.Parent = main

    local toggleBtn = Instance.new("TextButton")
    toggleBtn.Size = UDim2.new(1, -6, 0, 34)
    toggleBtn.Position = UDim2.new(0, 3, 0, 0)
    toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    toggleBtn.TextSize = 14
    toggleBtn.Font = Enum.Font.GothamBold
    toggleBtn.Parent = body
    corner(toggleBtn, 6)
    uiRefs.ToggleBtn = toggleBtn

    local statusLabel = Instance.new("TextLabel")
    statusLabel.Size = UDim2.new(1, -6, 0, 18)
    statusLabel.Position = UDim2.new(0, 3, 0, 38)
    statusLabel.BackgroundTransparency = 1
    statusLabel.Text = "Status: " .. statusText
    statusLabel.TextColor3 = Color3.fromRGB(165, 174, 192)
    statusLabel.TextSize = 11
    statusLabel.Font = Enum.Font.Gotham
    statusLabel.TextXAlignment = Enum.TextXAlignment.Left
    statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
    statusLabel.Parent = body
    uiRefs.StatusLabel = statusLabel

    local function addRow(y, labelText, isBox, valText, placeholder)
        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -6, 0, 24)
        row.Position = UDim2.new(0, 3, 0, y)
        row.BackgroundTransparency = 1
        row.Parent = body

        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(0.5, 0, 1, 0)
        lbl.BackgroundTransparency = 1
        lbl.Text = labelText
        lbl.TextColor3 = Color3.fromRGB(210, 216, 228)
        lbl.TextSize = 12
        lbl.Font = Enum.Font.GothamMedium
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = row

        local ctrl = Instance.new(isBox and "TextBox" or "TextButton")
        ctrl.Size = UDim2.new(0.5, 0, 1, 0)
        ctrl.Position = UDim2.new(0.5, 0, 0, 0)
        ctrl.BackgroundColor3 = isBox and Color3.fromRGB(34, 38, 48) or Color3.fromRGB(45, 50, 62)
        ctrl.Text = valText
        ctrl.TextColor3 = Color3.fromRGB(240, 244, 250)
        ctrl.TextSize = 12
        ctrl.Font = isBox and Enum.Font.Gotham or Enum.Font.GothamSemibold
        if isBox then
            ctrl.PlaceholderText = placeholder or ""
            ctrl.PlaceholderColor3 = Color3.fromRGB(120, 126, 140)
            ctrl.ClearTextOnFocus = false
        end
        ctrl.Parent = row
        corner(ctrl, 5)
        return ctrl
    end

    uiRefs.ModeBtn = addRow(60, "Lobby Mode", false, Config.LobbyGroup)
    local levelBox = addRow(88, "Level ID", true, Config.LevelId, "namek_level_1")
    uiRefs.DiffBtn = addRow(116, "Difficulty", false, Config.Difficulty)
    uiRefs.EndBtn = addRow(144, "On Match End", false, Config.OnMatchEnd)
    uiRefs.StartupBtn = addRow(172, "Auto Setup + Equip", false, "ON")
    local unitBox = addRow(200, "Target Unit", true, Config.TargetUnit, "Carrot")
    uiRefs.AutoPlaceBtn = addRow(228, "Auto Place", false, "ON")
    uiRefs.AutoUpgradeBtn = addRow(256, "Auto Upgrade", false, "ON")
    uiRefs.MaxPlaceBtn = addRow(284, "Max Units", false, tostring(Config.MaxPlaceUnits))
    uiRefs.MaxUpgBtn = addRow(312, "Max Upgrade", false, "Max")
    local anchorBtn = addRow(340, "Place Center", false, "Set My Pos")
    uiRefs.VoteBtn = addRow(368, "Auto Vote Start", false, "ON")
    uiRefs.SkipBtn = addRow(396, "Auto Skip Wave", false, "ON")
    uiRefs.FriendsBtn = addRow(424, "Friends Only", false, "ON")
    uiRefs.FpsBtn = addRow(452, "Super Boost FPS", false, "ON")
    uiRefs.FpsCapBtn = addRow(480, "FPS Cap", false, "30 FPS")
    uiRefs.TeleportBtn = addRow(508, "Keep On Teleport", false, "ON")

    local hint = Instance.new("TextLabel")
    hint.Size = UDim2.new(1, -6, 0, 16)
    hint.Position = UDim2.new(0, 3, 0, 536)
    hint.BackgroundTransparency = 1
    hint.Text = "RightShift: Show/Hide UI"
    hint.TextColor3 = Color3.fromRGB(122, 130, 148)
    hint.TextSize = 11
    hint.Font = Enum.Font.Gotham
    hint.Parent = body

    trackConn(toggleBtn.MouseButton1Click:Connect(function()
        Config.Enabled = not Config.Enabled
        Config.IsInfinite = (Config.LobbyGroup == "Infinite")
        setStatus(Config.Enabled and "Running..." or "Paused")
        saveAccountConfig()
        refreshUI()
    end))
    trackConn(uiRefs.ModeBtn.MouseButton1Click:Connect(function()
        Config.LobbyGroup = cycleOption(CONST.LOBBY_GROUPS, Config.LobbyGroup)
        Config.IsInfinite = (Config.LobbyGroup == "Infinite")
        saveAccountConfig()
        refreshUI()
    end))
    trackConn(levelBox.FocusLost:Connect(function()
        local t = string.match(levelBox.Text, "^%s*(.-)%s*$") or ""
        if t ~= "" then Config.LevelId = t; saveAccountConfig() else levelBox.Text = Config.LevelId end
    end))
    trackConn(unitBox.FocusLost:Connect(function()
        local t = string.match(unitBox.Text, "^%s*(.-)%s*$") or ""
        if t ~= "" then Config.TargetUnit = t; startupDone = false; saveAccountConfig() else unitBox.Text = Config.TargetUnit end
    end))
    trackConn(uiRefs.DiffBtn.MouseButton1Click:Connect(function()
        Config.Difficulty = cycleOption(CONST.DIFFICULTIES, Config.Difficulty); saveAccountConfig(); refreshUI()
    end))
    trackConn(uiRefs.EndBtn.MouseButton1Click:Connect(function()
        Config.OnMatchEnd = cycleOption(CONST.END_ACTIONS, Config.OnMatchEnd); saveAccountConfig(); refreshUI()
    end))
    trackConn(uiRefs.StartupBtn.MouseButton1Click:Connect(function()
        local nv = not (Config.AutoDismissPopups or Config.AutoEquipUnit)
        Config.AutoDismissPopups, Config.AutoEquipUnit = nv, nv
        if nv then startupDone = false end
        saveAccountConfig()
        refreshUI()
    end))
    trackConn(uiRefs.AutoPlaceBtn.MouseButton1Click:Connect(function() Config.AutoPlace = not Config.AutoPlace; saveAccountConfig(); refreshUI() end))
    trackConn(uiRefs.AutoUpgradeBtn.MouseButton1Click:Connect(function() Config.AutoUpgrade = not Config.AutoUpgrade; allUnitsMaxedCount = -1; saveAccountConfig(); refreshUI() end))
    trackConn(uiRefs.MaxPlaceBtn.MouseButton1Click:Connect(function() Config.MaxPlaceUnits = cycleOption(CONST.MAX_PLACE_OPTIONS, Config.MaxPlaceUnits); saveAccountConfig(); refreshUI() end))
    trackConn(uiRefs.MaxUpgBtn.MouseButton1Click:Connect(function() Config.MaxUpgrade = cycleOption(CONST.MAX_UPGRADE_OPTIONS, Config.MaxUpgrade); allUnitsMaxedCount = -1; table.clear(maxedUnits); saveAccountConfig(); refreshUI() end))
    trackConn(anchorBtn.MouseButton1Click:Connect(function()
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if root then
            Config.AnchorPosition = root.Position
            cachedMatchSpots = nil
            table.clear(blockedSpots)
            saveAccountConfig()
            setStatus(string.format("Anchor: %.1f, %.1f, %.1f", root.Position.X, root.Position.Y, root.Position.Z))
        end
    end))
    trackConn(uiRefs.VoteBtn.MouseButton1Click:Connect(function() Config.AutoVoteStart = not Config.AutoVoteStart; saveAccountConfig(); refreshUI() end))
    trackConn(uiRefs.SkipBtn.MouseButton1Click:Connect(function() Config.AutoSkipWave = not Config.AutoSkipWave; saveAccountConfig(); refreshUI() end))
    trackConn(uiRefs.FriendsBtn.MouseButton1Click:Connect(function() Config.FriendsOnly = not Config.FriendsOnly; saveAccountConfig(); refreshUI() end))
    trackConn(uiRefs.FpsBtn.MouseButton1Click:Connect(function() setSuperBoostFPS(not Config.SuperBoostFPS); saveAccountConfig(); refreshUI() end))
    trackConn(uiRefs.FpsCapBtn.MouseButton1Click:Connect(function() applyFpsCap(cycleOption(CONST.FPS_CAP_OPTIONS, Config.FpsCap)); saveAccountConfig(); refreshUI() end))
    trackConn(uiRefs.TeleportBtn.MouseButton1Click:Connect(function() Config.AutoQueueOnTeleport = not Config.AutoQueueOnTeleport; saveAccountConfig(); refreshUI() end))

    local minimized = false
    trackConn(minBtn.MouseButton1Click:Connect(function()
        minimized = not minimized
        body.Visible = not minimized
        headerCover.Visible = not minimized
        main.Size = minimized and UDim2.new(0, PANEL_W, 0, HEADER_H) or UDim2.new(0, PANEL_W, 0, HEADER_H + BODY_H)
        minBtn.Text = minimized and "+" or "-"
    end))
    trackConn(closeBtn.MouseButton1Click:Connect(stopScript))

    local dragging, dragStart, startPos = false, nil, nil
    trackConn(header.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging, dragStart, startPos = true, i.Position, main.Position
        end
    end))
    trackConn(UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
            local d = i.Position - dragStart
            main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
    trackConn(UserInputService.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
    trackConn(UserInputService.InputBegan:Connect(function(i, gp)
        if not gp and i.KeyCode == Config.ToggleKey and screenGui then
            screenGui.Enabled = not screenGui.Enabled
        end
    end))

    refreshUI()
end

-- Lobby Steps 1 -> 4
local PRED = {
    ok = function(_, texts) return hasExactInList(texts, CONST.EXACT_OK_TEXTS) end,
    notice = function(_, texts) return hasSubInList(texts, CONST.SUB_NOTICE_TEXTS) end,
    unequipAll = function(_, texts) return hasSubInList(texts, CONST.SUB_UNEQUIP_ALL) end,
    units = function(_, texts) return hasExactInList(texts, CONST.EXACT_UNITS_TEXTS) end,
    unequip = function(_, texts) return hasExactInList(texts, CONST.EXACT_UNEQUIP_TEXTS) end,
    equip = function(_, texts) return hasExactInList(texts, CONST.EXACT_EQUIP_TEXTS) end,
    start = function(_, texts) return hasExactInList(texts, CONST.EXACT_START_TEXTS) end,
    nextBtn = function(_, texts) return hasExactInList(texts, CONST.EXACT_NEXT_TEXTS) end,
    lobby = function(_, texts) return hasExactInList(texts, CONST.EXACT_LOBBY_TEXTS) end,
    endAny = function(_, texts) return hasExactInList(texts, CONST.EXACT_END_ANY) end,
    replayOrAction = function(_, texts)
        if hasExactInList(texts, CONST.EXACT_END_ACTION) then return true end
        return hasSubInList(texts, CONST.SUB_REPLAY_TEXTS) and not hasSubInList(texts, CONST.SUB_AUTO_TEXTS)
    end,
    replayOnly = function(_, texts)
        if hasExactInList(texts, CONST.EXACT_REPLAY_TEXTS) then return true end
        return hasSubInList(texts, CONST.SUB_REPLAY_TEXTS) and not hasSubInList(texts, CONST.SUB_AUTO_TEXTS)
    end,
    nextOrReplay = function(_, texts)
        if hasExactInList(texts, CONST.EXACT_END_ANY) then return true end
        return hasSubInList(texts, CONST.SUB_REPLAY_TEXTS) and not hasSubInList(texts, CONST.SUB_AUTO_TEXTS)
    end,
}

local function handleStartupPopups()
    if not Config.AutoDismissPopups then return end

    -- Step 1: Update Log ("Được rồi" / "Okay")
    local t1 = os.clock() + 2.0
    while isActive() and os.clock() < t1 do
        local btn = findVisibleButton(PRED.ok)
        if btn then
            setStatus("Step 1: Clicking 'Được rồi'")
            clickGuiButton(btn)
            task.wait(0.5)
            break
        end
        task.wait(0.25)
    end
    if not isActive() then return end

    -- Step 2: Notice 5s ("Tôi hiểu (5)" -> "Tôi hiểu")
    local detectEnd, countdownEnd, sawAt = os.clock() + 2.5, nil, nil
    while isActive() do
        local btn, txt = findVisibleButton(PRED.notice)
        if btn then
            if not countdownEnd then countdownEnd = os.clock() + 8.0 end
            if not string.find(txt, "%d") then
                setStatus("Step 2: Clicking 'Tôi hiểu'")
                clickGuiButton(btn)
                task.wait(0.5)
                break
            elseif not sawAt then
                sawAt = os.clock()
                setStatus("Step 2: Waiting 5s Notice...")
            elseif (os.clock() - sawAt) >= Config.NoticeWaitSeconds then
                clickGuiButton(btn)
                task.wait(0.5)
                break
            end
        elseif (countdownEnd and os.clock() >= countdownEnd) or (not countdownEnd and os.clock() >= detectEnd) then
            break
        end
        if countdownEnd and os.clock() >= countdownEnd then break end
        task.wait(0.25)
    end
    if not isActive() then return end

    -- Bonus: Daily login ("Nhận" / "Claim")
    local t3 = os.clock() + 1.5
    while isActive() and os.clock() < t3 do
        local claimBtn = findVisibleButton(function(btn, texts)
            if not hasExactInList(texts, CONST.EXACT_CLAIM_TEXTS) then return false end
            local anc = btn.Parent
            while anc and anc:IsA("GuiObject") do
                for _, c in ipairs(anc:GetChildren()) do
                    if c.ClassName == "TextLabel" then
                        local lt = normalizeText(c.Text)
                        if string.find(lt, "đăng nhập", 1, true) or string.find(lt, "phần thưởng", 1, true)
                            or string.find(lt, "daily", 1, true) or string.find(lt, "reward", 1, true) then
                            return true
                        end
                    end
                end
                anc = anc.Parent
            end
            return false
        end)
        if claimBtn then clickGuiButton(claimBtn); task.wait(0.4); break end
        task.wait(0.25)
    end
end

local function isCollectionOpen()
    return findVisibleButton(PRED.unequipAll) ~= nil
end

local function closeCollection()
    local closeX = findVisibleButton(function(btn, texts)
        if not hasExactInList(texts, CONST.EXACT_X_TEXTS) then return false end
        local sg = btn:FindFirstAncestorOfClass("ScreenGui")
        if not sg then return false end
        for _, d in ipairs(sg:GetDescendants()) do
            if d.ClassName == "TextLabel" and string.find(normalizeText(d.Text), "collection", 1, true) then return true end
        end
        return false
    end)
    if closeX then clickGuiButton(closeX); task.wait(0.3); return end
    if isCollectionOpen() then
        local unitsBtn = findVisibleButton(PRED.units)
        if unitsBtn then clickGuiButton(unitsBtn); task.wait(0.3) end
    end
end

local function handleEquipUnit()
    if not Config.AutoEquipUnit then return end
    local target = normalizeText(Config.TargetUnit)
    if target == "" then return end

    setStatus("Step 3: Equipping " .. Config.TargetUnit)
    if not isCollectionOpen() then
        local unitsBtn = findVisibleButton(PRED.units)
        if unitsBtn then
            clickGuiButton(unitsBtn)
            local dl = os.clock() + 3.0
            while isActive() and os.clock() < dl and not isCollectionOpen() do task.wait(0.2) end
        end
    end
    if not isActive() then return end

    local cardBtn, dl = nil, os.clock() + 3.0
    while isActive() and os.clock() < dl do
        cardBtn = findVisibleButton(function(btn, texts)
            if hasSubInList(texts, CONST.SUB_UNEQUIP_TEXTS) then return false end
            local matched = false
            for i = 1, #texts do
                if string.find(texts[i], target, 1, true) then matched = true; break end
            end
            if not matched then return false end
            local sg = btn:FindFirstAncestorOfClass("ScreenGui")
            if sg then
                for _, d in ipairs(sg:GetDescendants()) do
                    if d.ClassName == "TextLabel" and string.find(normalizeText(d.Text), "collection", 1, true) then return true end
                end
            end
            return false
        end)
        if cardBtn then break end
        task.wait(0.25)
    end

    if cardBtn then
        clickGuiButton(cardBtn)
        task.wait(0.35)
        local actEnd = os.clock() + 2.5
        while isActive() and os.clock() < actEnd do
            if findVisibleButton(PRED.unequip) then break end
            local eqBtn = findVisibleButton(PRED.equip)
            if eqBtn then clickGuiButton(eqBtn); task.wait(0.4); break end
            task.wait(0.2)
        end
    end
    closeCollection()
end

local function handleLobby()
    if not startupDone then
        handleStartupPopups()
        if not isActive() then return end
        handleEquipUnit()
        startupDone = true
        if not isActive() then return end
    end

    setStatus("Lobby: searching pod...")
    local pod, door, owner
    local dl = os.clock() + Config.PodSearchTimeout
    while isActive() and os.clock() < dl do
        local lobbies = Workspace:FindFirstChild("_LOBBIES")
        if lobbies then
            local folder = lobbies:FindFirstChild(Config.LobbyGroup) or lobbies
            for _, c in ipairs(folder:GetDescendants()) do
                local cls = c.ClassName
                if cls == "Model" or cls == "Folder" then
                    local ow = c:FindFirstChild("Owner")
                    local dr = c:FindFirstChild("Door") or c:FindFirstChild("Hitbox") or c:FindFirstChildWhichIsA("BasePart")
                    if ow and dr and (ow.Value == nil or ow.Value == LocalPlayer) then
                        pod, door, owner = c, dr, ow
                        break
                    end
                end
            end
        end
        if pod then break end
        task.wait(0.4)
    end
    if not pod or not isActive() then return end

    local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
    local root = char:WaitForChild("HumanoidRootPart", 10)
    if not root or not isActive() then return end

    setStatus("Entering pod " .. pod.Name)
    root.CFrame = door.CFrame * CFrame.new(0, 2, 0)
    if firetouchinterest then
        pcall(function() firetouchinterest(root, door, 0); task.wait(0.1); firetouchinterest(root, door, 1) end)
    end
    if owner.Value ~= LocalPlayer then
        invokeOrFire(getEndpoint(Config.Remotes.JoinLobby), pod.Name)
    end

    local claimEnd = os.clock() + 5
    while isActive() and os.clock() < claimEnd and owner.Value ~= LocalPlayer do task.wait(0.2) end
    if owner.Value ~= LocalPlayer or not isActive() then return end

    task.wait(0.35)
    invokeOrFire(getEndpoint(Config.Remotes.LockLevel), pod.Name, Config.LevelId, Config.FriendsOnly, Config.Difficulty)
    task.wait(0.4)
    if not isActive() then return end

    queueScriptForTeleport("StartGame")
    invokeOrFire(getEndpoint(Config.Remotes.StartGame), pod.Name)
    setStatus("Starting " .. Config.LevelId)

    local tpEnd = os.clock() + 20
    while isActive() and isInLobby() and os.clock() < tpEnd do task.wait(0.5) end
end

-- In-match: Yen reading, unit placement (2x3 rectangle), upgrade, skip wave, end-of-match
local function parseStrictNumber(str)
    if type(str) ~= "string" then return nil end
    local trimmed = string.match(str, "^%s*(.-)%s*$") or ""
    if trimmed == "" or string.find(trimmed, "^[%+%-]") or string.find(trimmed, "/", 1, true) or string.find(trimmed, "%a") then
        return nil
    end
    local cleaned = string.gsub(trimmed, "[¥$,%s]", "")
    return string.match(cleaned, "^%d+$") and tonumber(cleaned) or nil
end

local function getPlayerYen()
    if cachedYenStat and cachedYenStat.Parent then
        return cachedYenStat.Value, "stats"
    end
    local stats = LocalPlayer:FindFirstChild("_stats") or LocalPlayer:FindFirstChild("leaderstats")
    if stats then
        local names = CONST.YEN_STAT_NAMES
        for i = 1, #names do
            local v = stats:FindFirstChild(names[i])
            if v and (v.ClassName == "IntValue" or v.ClassName == "NumberValue") then
                cachedYenStat = v
                return v.Value, "stats"
            end
        end
    end
    local attrs = CONST.YEN_ATTR_NAMES
    for i = 1, #attrs do
        local v = LocalPlayer:GetAttribute(attrs[i])
        if type(v) == "number" then return v, "stats" end
    end

    if cachedYenLabel and cachedYenLabel.Parent and isGuiVisible(cachedYenLabel) then
        local v = parseStrictNumber(cachedYenLabel.Text)
        if v and v >= 300 then return v, "gui" end
    end

    local now = os.clock()
    if (now - lastYenGuiScan) < 2.0 then
        return nil, "none"
    end
    lastYenGuiScan = now

    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then
        local bestVal, bestLbl = nil, nil
        for _, sg in ipairs(pg:GetChildren()) do
            if sg.ClassName == "ScreenGui" and sg.Enabled and sg ~= screenGui then
                for _, d in ipairs(sg:GetDescendants()) do
                    if d.ClassName == "TextLabel" and d.Visible and isGuiVisible(d) and not d:FindFirstAncestorWhichIsA("GuiButton") then
                        if string.find(d.Text or "", "¥", 1, true) then
                            local val = parseStrictNumber(d.Text)
                            if val and (not bestVal or val > bestVal) then
                                bestVal, bestLbl = val, d
                            end
                        end
                    end
                end
            end
        end
        if bestVal then
            cachedYenLabel = bestLbl
            return bestVal, "gui"
        end
    end
    return nil, "none"
end

local function installGuiWatcher()
    if guiWatcherConnected then return end
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then return end
    guiWatcherConnected = true

    trackConn(pg.ChildAdded:Connect(function(child)
        if child and child ~= screenGui and child.ClassName == "ScreenGui" then
            skipGuiDirty = true
            local ln = string.lower(child.Name)
            if string.find(ln, "result", 1, true) or string.find(ln, "victory", 1, true)
                or string.find(ln, "defeat", 1, true) or string.find(ln, "reward", 1, true) then
                lastResultGuiScan = 0
            end
        end
    end))
end

local function buildRectSpots()
    local a = Config.AnchorPosition
    local sx, sz = Config.PlaceSpacingX, Config.PlaceSpacingZ
    local hz = sz * 0.5
    local offsets = {
        -- Primary 2x3 rectangle inside the blue zone
        Vector3.new(-sx, 0, -hz), Vector3.new(0, 0, -hz), Vector3.new(sx, 0, -hz),
        Vector3.new(-sx, 0, hz),  Vector3.new(0, 0, hz),  Vector3.new(sx, 0, hz),
        -- Safe interior fallbacks behind row 1
        Vector3.new(-sx, 0, -hz - sz), Vector3.new(0, 0, -hz - sz), Vector3.new(sx, 0, -hz - sz),
    }

    local exclude = {}
    if LocalPlayer.Character then exclude[#exclude + 1] = LocalPlayer.Character end
    if fpsFloorPart then exclude[#exclude + 1] = fpsFloorPart end
    local exFolders = CONST.EXCLUDE_FOLDERS
    for i = 1, #exFolders do
        local f = Workspace:FindFirstChild(exFolders[i])
        if f then exclude[#exclude + 1] = f end
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = exclude

    local spots = {}
    local fallbackY = a.Y - 3.0
    for i = 1, #offsets do
        local p = a + offsets[i]
        local hit = Workspace:Raycast(Vector3.new(p.X, p.Y + 4, p.Z), Vector3.new(0, -28, 0), params)
        spots[i] = CFrame.new(hit and hit.Position or Vector3.new(p.X, fallbackY, p.Z))
    end
    return spots
end

local function isSpotOccupied(spotPos, ownedModels)
    for i = 1, #ownedModels do
        local ok, cf = pcall(ownedModels[i].GetPivot, ownedModels[i])
        if ok and cf then
            local p = cf.Position
            local dx, dz = p.X - spotPos.X, p.Z - spotPos.Z
            if (dx * dx + dz * dz) < 4.41 then
                return true
            end
        end
    end
    return false
end

local function isUuid(s)
    return type(s) == "string" and (string.match(s, "^%x%x%x%x%x%x%x%x%-%x%x%x%x") ~= nil or string.match(s, "^{%x%x%x%x%x%x%x%x%-") ~= nil)
end

local function getUnitIdCandidates()
    local out, seen = {}, {}
    local function push(v)
        if v ~= nil and not seen[v] then seen[v] = true; out[#out + 1] = v end
    end

    if cachedWorkingUnitId then
        push(cachedWorkingUnitId)
        return out
    end
    if Config.UnitUUID and Config.UnitUUID ~= "" then push(Config.UnitUUID) end

    local target = normalizeText(Config.TargetUnit)
    local prio, sec = {}, {}
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then
        local spawnUnits = pg:FindFirstChild("spawn_units")
        local scanRoot = spawnUnits or pg
        for _, inst in ipairs(scanRoot:GetDescendants()) do
            if inst ~= screenGui then
                if inst.ClassName == "StringValue" and isUuid(inst.Value) then
                    local txt = inst.Parent and table.concat(getButtonTexts(inst.Parent), " ") or ""
                    local dest = (target ~= "" and string.find(txt, target, 1, true)) and prio or sec
                    dest[#dest + 1] = inst.Value
                end
                for _, v in pairs(inst:GetAttributes()) do
                    if isUuid(v) then
                        local txt = table.concat(getButtonTexts(inst), " ")
                        local dest = (target ~= "" and string.find(txt, target, 1, true)) and prio or sec
                        dest[#dest + 1] = v
                    end
                end
            end
        end
    end

    if #prio == 0 then
        for _, inst in ipairs(LocalPlayer:GetDescendants()) do
            if inst.ClassName == "StringValue" and isUuid(inst.Value) then sec[#sec + 1] = inst.Value end
            for _, v in pairs(inst:GetAttributes()) do
                if isUuid(v) then sec[#sec + 1] = v end
            end
        end
    end

    if #prio == 0 and #sec == 0 and cachedGcIds == nil and getgc then
        cachedGcIds = { matched = {}, equipped = {} }
        pcall(function()
            for _, t in ipairs(getgc(true)) do
                if type(t) == "table" then
                    local uuid = rawget(t, "uuid") or rawget(t, "UUID")
                    local uid = rawget(t, "unit_id") or rawget(t, "id") or rawget(t, "Name")
                    if isUuid(uuid) then
                        if type(uid) == "string" and target ~= "" and string.find(string.lower(uid), target, 1, true) then
                            cachedGcIds.matched[#cachedGcIds.matched + 1] = uuid
                        elseif rawget(t, "equipped") or rawget(t, "Equipped") or rawget(t, "slot") then
                            cachedGcIds.equipped[#cachedGcIds.equipped + 1] = uuid
                        end
                    end
                end
            end
        end)
    end

    if cachedGcIds then for i = 1, #cachedGcIds.matched do push(cachedGcIds.matched[i]) end end
    for i = 1, #prio do push(prio[i]) end
    if cachedGcIds then for i = 1, #cachedGcIds.equipped do push(cachedGcIds.equipped[i]) end end
    for i = 1, #sec do push(sec[i]) end

    if Config.TargetUnit ~= "" then push(string.lower(Config.TargetUnit)); push(Config.TargetUnit) end
    push("1")
    push(1)
    return out
end

local function tryPlaceUnits(ownedModels)
    local curOwned = #ownedModels
    if not Config.AutoPlace or curOwned >= Config.MaxPlaceUnits then return false end
    if curOwned > 0 and os.clock() < globalPlacePauseUntil then return false end

    local spawnRemote = getFirstEndpoint(Config.Remotes.SpawnUnitCandidates)
    if not spawnRemote then return false end

    local yen, yenSrc = getPlayerYen()
    if yenSrc == "stats" and yen and yen < 300 then return false end

    if not cachedMatchSpots then cachedMatchSpots = buildRectSpots() end
    local ids = getUnitIdCandidates()
    local isRf = (spawnRemote.ClassName == "RemoteFunction")
    local placedAny = false

    for spotIdx = 1, #cachedMatchSpots do
        local cf = cachedMatchSpots[spotIdx]
        if not isActive() or curOwned >= Config.MaxPlaceUnits then break end
        if not blockedSpots[spotIdx] and not isSpotOccupied(cf.Position, ownedModels) then
            local cy, csrc = getPlayerYen()
            if csrc == "stats" and cy and cy < 300 then break end

            local placedHere, stopAll, moneyErr = false, false, false
            for j = 1, #ids do
                local uid = ids[j]
                local ok, res = invokeOrFire(spawnRemote, uid, cf)
                if ok and type(res) == "string" then
                    local low = string.lower(res)
                    if string.find(low, "cannot place more", 1, true) or string.find(low, "limit", 1, true) then
                        globalPlacePauseUntil = os.clock() + 3.0
                        stopAll = true
                        break
                    elseif string.find(low, "cannot place", 1, true) or string.find(low, "can't place", 1, true) then
                        blockedSpots[spotIdx] = true
                        break
                    elseif string.find(low, "money", 1, true) or string.find(low, "yen", 1, true) or string.find(low, "afford", 1, true) then
                        globalPlacePauseUntil = os.clock() + 1.2
                        moneyErr, stopAll = true, true
                        break
                    end
                elseif ok and res ~= false then
                    task.wait(isRf and 0.08 or 0.05)
                    local updated = getOwnedUnitModels()
                    if #updated > curOwned then
                        cachedWorkingUnitId = uid
                        cachedGcIds = nil -- free GC scan table once working ID is cached
                        ownedModels = updated
                        curOwned = #updated
                        allUnitsMaxedCount = -1
                        minNextUpgradeYen = 0
                        placedAny, placedHere = true, true
                        setStatus(string.format("Placed %d (%d/%d)", spotIdx, curOwned, Config.MaxPlaceUnits))
                        log("Placed %s at spot %d [%d/%d]", tostring(uid), spotIdx, curOwned, Config.MaxPlaceUnits)
                        break
                    end
                elseif not ok and type(res) == "string" then
                    local low = string.lower(res)
                    if string.find(low, "cannot place more", 1, true) or string.find(low, "limit", 1, true) then
                        globalPlacePauseUntil = os.clock() + 3.0
                        stopAll = true
                        break
                    end
                end
            end

            if stopAll then break end
            if placedHere then
                task.wait(0.05)
            elseif not moneyErr then
                if cachedWorkingUnitId and (not cy or cy >= 300) then
                    blockedSpots[spotIdx] = true
                elseif not cachedWorkingUnitId and spotIdx >= 3 then
                    break
                end
            end
        end
    end

    return placedAny
end

local function getUnitLevel(model)
    local stats = model:FindFirstChild("_stats")
    local u = stats and (stats:FindFirstChild("upgrade") or stats:FindFirstChild("Upgrade") or stats:FindFirstChild("Level"))
    if u and (u.ClassName == "IntValue" or u.ClassName == "NumberValue") then return u.Value end
    local d = model:FindFirstChild("Upgrade") or model:FindFirstChild("upgrade")
    if d and (d.ClassName == "IntValue" or d.ClassName == "NumberValue") then return d.Value end
    local a = model:GetAttribute("Upgrade") or model:GetAttribute("upgrade") or model:GetAttribute("Level")
    return type(a) == "number" and a or 0
end

local function getUnitCost(model, lvl)
    local stats = model:FindFirstChild("_stats")
    if not stats then return nil, false end
    local maxU = stats:FindFirstChild("max_upgrade") or stats:FindFirstChild("MaxUpgrade")
    if maxU and (maxU.ClassName == "IntValue" or maxU.ClassName == "NumberValue") and lvl >= maxU.Value then
        return nil, true
    end
    local costNames = CONST.COST_STAT_NAMES
    for i = 1, #costNames do
        local c = stats:FindFirstChild(costNames[i])
        if c then
            local ccls = c.ClassName
            if ccls == "IntValue" or ccls == "NumberValue" then
                return c.Value, c.Value <= 0
            elseif ccls == "StringValue" then
                if string.find(string.lower(c.Value), "max", 1, true) then return nil, true end
                local n = tonumber((string.gsub(c.Value, "[^%d]", "")))
                if n then return n, false end
            end
        end
    end
    return nil, false
end

local function compareUnitLevel(a, b)
    return a.level < b.level
end

local function tryUpgradeUnits(owned)
    local count = #owned
    if not Config.AutoUpgrade or count == 0 then return false end
    if allUnitsMaxedCount == count then return false end

    local now = os.clock()
    if now < globalUpgradePauseUntil then return false end

    local yen = getPlayerYen()
    if yen then
        if yen < 400 or yen < minNextUpgradeYen then return false end
    end

    local upgRemote = getFirstEndpoint(Config.Remotes.UpgradeUnitCandidates)
    if not upgRemote then return false end

    local list = {}
    local maxedCount = 0
    local cheapestNeed = math.huge

    for i = 1, count do
        local m = owned[i]
        if maxedUnits[m] then
            maxedCount = maxedCount + 1
        else
            local lvl = getUnitLevel(m)
            local cost, isMax = getUnitCost(m, lvl)
            if isMax or (Config.MaxUpgrade > 0 and lvl >= Config.MaxUpgrade) then
                maxedUnits[m] = true
                maxedCount = maxedCount + 1
            else
                local minNeed = cost or math.max(400 + lvl * 200, failedUpgradeYen[m] or 0)
                if minNeed < cheapestNeed then cheapestNeed = minNeed end
                if now >= (unitRetryAfter[m] or 0) and (not yen or yen >= minNeed) then
                    list[#list + 1] = { model = m, level = lvl }
                end
            end
        end
    end

    if maxedCount == count then
        allUnitsMaxedCount = count
        minNextUpgradeYen = 0
        return false
    end

    minNextUpgradeYen = (cheapestNeed < math.huge) and cheapestNeed or 0
    if #list == 0 then return false end

    table.sort(list, compareUnitLevel)
    local isRf = (upgRemote.ClassName == "RemoteFunction")

    for i = 1, #list do
        local item = list[i]
        local m = item.model
        local ok, res = invokeOrFire(upgRemote, m)
        if ok then
            if not isRf then task.wait(0.08) end
            local newLvl = getUnitLevel(m)
            if newLvl > item.level then
                failedUpgradeYen[m], unitRetryAfter[m] = nil, nil
                minNextUpgradeYen = 0
                setStatus(string.format("Upgraded -> Lv.%d", newLvl))
                return true
            elseif res == false or (type(res) == "string" and string.find(string.lower(res), "max", 1, true)) then
                maxedUnits[m] = true
                minNextUpgradeYen = 0
            else
                if yen then failedUpgradeYen[m] = math.max(failedUpgradeYen[m] or 0, yen + 200) end
                unitRetryAfter[m] = now + 4.0
            end
        end
    end
    return false
end

-- Auto Skip Wave (cached remote + cached ScreenGui + O(1) fast path)
local function getSkipRemote()
    if cachedSkipRemote and cachedSkipRemote.Parent then
        return cachedSkipRemote
    end
    local r = getFirstEndpoint(Config.Remotes.SkipWaveCandidates)
    if r then
        cachedSkipRemote = r
        return r
    end
    local c2s = getC2S()
    if c2s then
        local kids = c2s:GetChildren()
        for i = 1, #kids do
            local ch = kids[i]
            if (ch.ClassName == "RemoteEvent" or ch.ClassName == "RemoteFunction")
                and string.find(string.lower(ch.Name), "skip", 1, true) then
                cachedSkipRemote = ch
                return ch
            end
        end
    end
    return nil
end

local function isSkipButton(b, texts)
    if hasExactInList(texts, CONST.EXACT_SKIP_TEXTS) then
        return true
    end
    for i = 1, #texts do
        local t = texts[i]
        if string.find(t, "^skip%s") or string.find(t, "^bỏ qua%s") or string.find(t, "^bo qua%s")
            or string.find(t, "skip wave", 1, true) or string.find(t, "bỏ qua đợt", 1, true)
            or string.find(t, "chuyển đợt", 1, true) then
            return true
        end
        if t == "yes" or t == "có" or t == "co"
            or string.match(t, "^yes[%s%(%[]") or string.match(t, "^có[%s%(%[]") or string.match(t, "^co[%s%(%[]") then
            local anc = b.Parent
            while anc and anc:IsA("GuiObject") do
                local desc = anc:GetDescendants()
                for j = 1, #desc do
                    local d = desc[j]
                    if d.ClassName == "TextLabel" and d.Visible then
                        local lt = normalizeText(d.Text)
                        if string.find(lt, "skip", 1, true) or string.find(lt, "bỏ qua", 1, true)
                            or string.find(lt, "chuyển đợt", 1, true) or string.find(lt, "đợt", 1, true)
                            or string.find(lt, "wave", 1, true) then
                            return true
                        end
                    end
                end
                anc = anc.Parent
            end
        end
    end
    return false
end

local function trySkipWave()
    if not Config.AutoSkipWave then return end
    local finished = getGameFinishedFlag()
    if finished then return end

    local now = os.clock()
    local interval = cachedSkipBtn and 0.3 or 0.5
    if (now - lastSkipAttempt) < interval then return end
    lastSkipAttempt = now

    if cachedSkipBtn and cachedSkipBtn.Parent and isGuiVisible(cachedSkipBtn) then
        local texts = getButtonTexts(cachedSkipBtn)
        if isSkipButton(cachedSkipBtn, texts) then
            clickGuiButton(cachedSkipBtn)
        else
            cachedSkipBtn = nil
        end
    else
        cachedSkipBtn = nil
    end

    if not cachedSkipBtn then
        if cachedSkipGui and cachedSkipGui.Parent and cachedSkipGui.Enabled then
            local btn = findVisibleButtonInContainer(cachedSkipGui, isSkipButton)
            if btn then
                cachedSkipBtn = btn
                clickGuiButton(btn)
            end
        end
        if not cachedSkipBtn and (skipGuiDirty or (now - lastSkipGuiScan) >= 3.0) then
            skipGuiDirty = false
            lastSkipGuiScan = now
            local btn = findVisibleButton(isSkipButton, CONST.SKIP_IGNORE_GUIS)
            if btn then
                cachedSkipBtn = btn
                cachedSkipGui = btn:FindFirstAncestorOfClass("ScreenGui")
                clickGuiButton(btn)
            end
        end
    end

    local remoteInterval = cachedSkipBtn and 0.45 or 1.4
    if (now - lastSkipRemoteAttempt) >= remoteInterval then
        lastSkipRemoteAttempt = now
        local skipRem = getSkipRemote()
        if skipRem then
            task.spawn(invokeOrFire, skipRem)
        end
    end
end

-- End-of-match detection & Replay
local function findClickAnywhereLabel()
    if cachedClickAnywhereLbl and cachedClickAnywhereLbl.Parent and isGuiVisible(cachedClickAnywhereLbl) then
        local t = normalizeText(cachedClickAnywhereLbl.Text)
        if string.find(t, "nhấp vào bất kỳ", 1, true) or string.find(t, "nhap vao bat ky", 1, true)
            or string.find(t, "click anywhere", 1, true) or string.find(t, "tap anywhere", 1, true) then
            return cachedClickAnywhereLbl
        end
    end
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then return nil end
    for _, sg in ipairs(pg:GetChildren()) do
        if sg.ClassName == "ScreenGui" and sg.Enabled and sg ~= screenGui and not CONST.SKIP_IGNORE_GUIS[string.lower(sg.Name)] then
            for _, d in ipairs(sg:GetDescendants()) do
                local dcls = d.ClassName
                if (dcls == "TextLabel" or dcls == "TextButton") and d.Visible and isGuiVisible(d) then
                    local t = normalizeText(d.Text)
                    if string.find(t, "nhấp vào bất kỳ", 1, true) or string.find(t, "nhap vao bat ky", 1, true)
                        or string.find(t, "click anywhere", 1, true) or string.find(t, "tap anywhere", 1, true) then
                        cachedClickAnywhereLbl = d
                        return d
                    end
                end
            end
        end
    end
    return nil
end

local function dismissClickAnywhere()
    local lbl = findClickAnywhereLabel()
    if not lbl then return false end
    local btn = lbl:IsA("GuiButton") and lbl or lbl:FindFirstAncestorWhichIsA("GuiButton")
    if btn and isGuiVisible(btn) then clickGuiButton(btn) end

    local cam = Workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then
        for _, sg in ipairs(pg:GetChildren()) do
            if sg.ClassName == "ScreenGui" and sg.Enabled and sg ~= screenGui then
                for _, inst in ipairs(sg:GetDescendants()) do
                    if (inst.ClassName == "TextButton" or inst.ClassName == "ImageButton") and inst.Visible
                        and inst.AbsoluteSize.X >= vp.X * 0.55 and inst.AbsoluteSize.Y >= vp.Y * 0.55
                        and isGuiVisible(inst) then
                        clickGuiButton(inst)
                    end
                end
            end
        end
    end

    pcall(function()
        local cx, cy = vp.X * 0.5, vp.Y * 0.72
        if VirtualInputManager then
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 0)
            task.wait(0.04)
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 0)
        end
        if VirtualUser then
            VirtualUser:CaptureController()
            VirtualUser:ClickButton1(Vector2.new(cx, cy))
        end
    end)
    return true
end

local function isResultsVisible()
    local finished, hasFlag = getGameFinishedFlag()
    if finished then return true end
    if cachedClickAnywhereLbl and cachedClickAnywhereLbl.Parent and isGuiVisible(cachedClickAnywhereLbl) then
        return true
    end

    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then
        local guis = pg:GetChildren()
        for i = 1, #guis do
            local gui = guis[i]
            if gui.ClassName == "ScreenGui" and gui.Enabled and gui ~= screenGui then
                local ln = string.lower(gui.Name)
                if string.find(ln, "result", 1, true) or string.find(ln, "victory", 1, true)
                    or string.find(ln, "defeat", 1, true) or string.find(ln, "reward", 1, true)
                    or string.find(ln, "end", 1, true) then
                    local f = gui:FindFirstChildWhichIsA("Frame", true)
                    if f and f.Visible then return true end
                end
            end
        end
    end

    -- When _DATA.GameFinished exists and is false, skip expensive full-UI scans during normal waves
    if hasFlag then return false end

    local now = os.clock()
    if (now - lastResultGuiScan) < 5.0 then
        return false
    end
    lastResultGuiScan = now

    if findClickAnywhereLabel() then return true end
    return findVisibleButton(PRED.endAny, CONST.SKIP_IGNORE_GUIS) ~= nil
end

local function fireAllReplayRemotes()
    local seen = {}
    local cands = Config.Remotes.ReplayCandidates
    for i = 1, #cands do
        local r = getEndpoint(cands[i])
        if r and not seen[r] then seen[r] = true; task.spawn(invokeOrFire, r) end
    end
    local c2s = getC2S()
    if c2s then
        local kids = c2s:GetChildren()
        for i = 1, #kids do
            local ch = kids[i]
            if (ch.ClassName == "RemoteEvent" or ch.ClassName == "RemoteFunction") and not seen[ch]
                and string.find(string.lower(ch.Name), "replay", 1, true) then
                seen[ch] = true
                task.spawn(invokeOrFire, ch)
            end
        end
    end
end

local function handleMatch()
    setStatus("In match: waiting load...")
    local dl = os.clock() + 25
    while isActive() and not isInLobby() and os.clock() < dl do
        local spawnOk = getFirstEndpoint(Config.Remotes.SpawnUnitCandidates) ~= nil
        local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        local hudOk = (LocalPlayer:FindFirstChild("_stats") ~= nil) and (pg and pg:FindFirstChild("spawn_units") ~= nil)
        if spawnOk and hudOk and not isGameLoading() then break end
        task.wait(0.35)
    end
    if not isActive() or isInLobby() then return end

    -- Let client map/lighting finish initializing before optimizing visuals
    task.wait(1.2)
    if not isActive() or isInLobby() then return end

    setStatus("In match: running")
    log("In match — ready.")
    installGuiWatcher()
    local voted = false
    local inMatchActive = true
    cachedMatchSpots = buildRectSpots()
    cachedSkipRemote, cachedSkipBtn, cachedSkipGui = nil, nil, nil
    table.clear(blockedSpots)
    lastAutoPlayAttempt = 0
    globalPlacePauseUntil, globalUpgradePauseUntil = 0, 0
    minNextUpgradeYen, allUnitsMaxedCount = 0, -1
    table.clear(maxedUnits)
    table.clear(failedUpgradeYen)
    table.clear(unitRetryAfter)
    table.clear(nonOwnedUnitCache)

    task.spawn(function()
        while inMatchActive and isActive() and not isInLobby() do
            if Config.AutoSkipWave then
                pcall(trySkipWave)
                task.wait(0.3)
            else
                task.wait(0.8)
            end
        end
    end)

    if Config.SuperBoostFPS then
        setSuperBoostFPS(true)
    end

    while isActive() and not isInLobby() do
        if Config.SuperBoostFPS then
            ensureSafetyFloor()
            flushPendingFpsModels()
        end

        if Config.AutoVoteStart and not voted then
            local vr = getEndpoint(Config.Remotes.VoteStart)
            if vr and invokeOrFire(vr) then
                voted = true
                log("Voted start.")
            else
                local sb = findVisibleButton(PRED.start, CONST.SKIP_IGNORE_GUIS)
                if sb then clickGuiButton(sb); voted = true end
            end
        end

        local now = os.clock()
        if (now - lastAutoPlayAttempt) >= Config.AutoPlayDelay then
            lastAutoPlayAttempt = now
            if Config.AutoPlace or Config.AutoUpgrade then
                local owned = getOwnedUnitModels()
                local placed = false
                if Config.AutoPlace and #owned < Config.MaxPlaceUnits then
                    placed = tryPlaceUnits(owned)
                end
                if not placed and Config.AutoUpgrade and #owned > 0 then
                    tryUpgradeUnits(owned)
                end
            end
        end

        if isResultsVisible() then
            setStatus("Match ended: " .. Config.OnMatchEnd)
            task.wait(0.15)
            if not isActive() then break end

            if Config.OnMatchEnd == "Replay" or Config.OnMatchEnd == "Lobby" then
                local nextEnd = os.clock() + 12.0
                while isActive() and not isInLobby() and os.clock() < nextEnd do
                    if findVisibleButton(PRED.replayOrAction, CONST.SKIP_IGNORE_GUIS) then
                        break
                    end
                    if findClickAnywhereLabel() then
                        dismissClickAnywhere()
                        task.wait(0.3)
                    else
                        local nb = findVisibleButton(PRED.nextBtn, CONST.SKIP_IGNORE_GUIS)
                        if nb then clickGuiButton(nb); task.wait(0.3) else task.wait(0.25) end
                    end
                end
            end

            if not isActive() then break end

            if Config.OnMatchEnd == "Replay" then
                queueScriptForTeleport("Replay")
                fireAllReplayRemotes()
                local rb = findVisibleButton(PRED.replayOnly, CONST.SKIP_IGNORE_GUIS)
                if rb then clickGuiButton(rb) end

                voted = false
                cachedMatchSpots, lastAutoPlayAttempt = nil, 0
                table.clear(blockedSpots)
                globalPlacePauseUntil, globalUpgradePauseUntil = 0, 0
                minNextUpgradeYen, allUnitsMaxedCount = 0, -1
                table.clear(maxedUnits); table.clear(failedUpgradeYen); table.clear(unitRetryAfter)
                table.clear(nonOwnedUnitCache)

                local clearEnd = os.clock() + 14.0
                local lastReplayRemote = os.clock()
                while isActive() and not isInLobby() and os.clock() < clearEnd and isResultsVisible() do
                    if findClickAnywhereLabel() then
                        dismissClickAnywhere()
                    else
                        local b = findVisibleButton(PRED.nextOrReplay, CONST.SKIP_IGNORE_GUIS)
                        if b then
                            clickGuiButton(b)
                        elseif (os.clock() - lastReplayRemote) >= 2.0 then
                            lastReplayRemote = os.clock()
                            fireAllReplayRemotes()
                        end
                    end
                    task.wait(0.45)
                end
                if isActive() and not isInLobby() then
                    cachedMatchSpots = buildRectSpots()
                    if Config.SuperBoostFPS then sweepWorkspaceForFPS() end
                end
            elseif Config.OnMatchEnd == "Lobby" then
                queueScriptForTeleport("ReturnLobby")
                invokeOrFire(getEndpoint(Config.Remotes.ReturnLobby))
                local lb = findVisibleButton(PRED.lobby, CONST.SKIP_IGNORE_GUIS)
                if lb then clickGuiButton(lb) end
                task.wait(5.0)
            else
                Config.Enabled = false
                setStatus("Paused (match ended)")
                refreshUI()
                break
            end
        end

        task.wait(Config.LoopDelay)
    end
    inMatchActive = false
end

log("Booting UI...")
local uiOk, uiErr = xpcall(buildUI, debug and debug.traceback or tostring)
if not uiOk then
    warn("[AA-AutoMatch] buildUI failed: " .. tostring(uiErr))
    notify("AA Auto Match Error", tostring(uiErr), 8)
    return
end
if Config.FpsCap and Config.FpsCap > 0 then applyFpsCap(Config.FpsCap) end
if Config.SuperBoostFPS and isInLobby() then
    task.spawn(function()
        local waitEnd = os.clock() + 25
        while running and Config.SuperBoostFPS and isInLobby() and isGameLoading() and os.clock() < waitEnd do
            task.wait(0.35)
        end
        if running and Config.SuperBoostFPS and isInLobby() then
            task.wait(1.0)
            if running and Config.SuperBoostFPS and isInLobby() then
                setSuperBoostFPS(true)
            end
        end
    end)
end
notify("AA Auto Match", "Config: " .. getConfigFilePath(), 3)
log("Loaded (Mode=%s, Level=%s, Unit=%s, BoostFPS=%s, FpsCap=%d, KeepOnTP=%s)", Config.LobbyGroup, Config.LevelId, Config.TargetUnit, tostring(Config.SuperBoostFPS), tonumber(Config.FpsCap) or 0, tostring(Config.AutoQueueOnTeleport))

while running do
    if Config.Enabled then
        local ok, err = pcall(function()
            if isInLobby() then handleLobby() else handleMatch() end
        end)
        if not ok then
            setStatus("Error (check console)")
            log("Loop error: %s", tostring(err))
        end
        if not Config.Enabled then setStatus("Paused"); refreshUI() end
    elseif statusText ~= "Paused" and statusText ~= "Paused (match ended)" then
        setStatus("Paused")
    end
    task.wait(Config.LoopDelay)
end
