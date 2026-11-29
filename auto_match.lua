-- aa_match/auto_match.lua
-- Language: Luau | Runtime: Roblox Client | Target: Anime Adventures (Popups -> Equip Carrot -> Story Namek Act 1 + Auto Skip/Vote + Super Boost FPS + Control UI)

if getgenv and getgenv()._AA_AutoMatchStop then
    pcall(getgenv()._AA_AutoMatchStop)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local VirtualUser = game:GetService("VirtualUser")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()

local Config = {
    Enabled = true,                -- Starts active; toggle ON/OFF anytime from UI

    -- Startup sequence (Steps 1 -> 3)
    AutoDismissPopups = true,      -- Step 1 ("Được rồi") + Step 2 (wait 5s -> "Tôi hiểu") + Daily ("Nhận")
    AutoEquipUnit = true,          -- Step 3: open Units ("Đơn vị") -> equip TargetUnit
    TargetUnit = "Carrot",

    -- Stage settings (Step 4: Story Namek Act 1)
    LobbyGroup = "Story",          -- "Story" | "Infinite" | "Raid" | "Challenge"
    LevelId = "namek_level_1",     -- Namek Act 1
    Difficulty = "Normal",         -- "Normal" | "Hard"
    FriendsOnly = true,
    IsInfinite = false,

    -- Match automation (Step 5)
    AutoVoteStart = true,
    AutoSkipWave = true,
    OnMatchEnd = "Replay",         -- "Replay" | "Lobby" | "Stop"

    -- Performance (Default OFF as requested; toggle ON when needed)
    SuperBoostFPS = false,

    -- Timings & keybind
    LoopDelay = 0.75,
    PodSearchTimeout = 15,
    NoticeWaitSeconds = 5.2,
    ToggleKey = Enum.KeyCode.RightShift,

    -- Remote names inside ReplicatedStorage.endpoints.client_to_server
    Remotes = {
        EndpointsRoot = "endpoints",
        ClientToServer = "client_to_server",
        JoinLobby = "request_join_lobby",
        LockLevel = "request_lock_level",
        StartGame = "request_start_game",
        VoteStart = "vote_start",
        SkipWaveCandidates = { "vote_wave_skip", "skip_wave", "request_skip_wave", "auto_skip_wave" },
        Replay = "request_replay",
        ReturnLobby = "teleport_back_to_lobby",
    },
}

local LOBBY_GROUPS = { "Story", "Infinite", "Raid", "Challenge" }
local DIFFICULTIES = { "Normal", "Hard" }
local END_ACTIONS = { "Replay", "Lobby", "Stop" }

local running = true
local connections = {}
local fpsConnections = {}
local screenGui = nil
local statusText = "Initializing..."
local uiRefs = {}
local startupDone = false
local lastSkipAttempt = 0

local savedLighting = nil
local fpsBoostApplied = false

local function trackConn(conn)
    if conn then
        table.insert(connections, conn)
    end
    return conn
end

local function log(msg, ...)
    print(string.format("[AA-AutoMatch] " .. msg, ...))
end

local function setStatus(text)
    statusText = text
    if uiRefs.StatusLabel and uiRefs.StatusLabel.Parent then
        uiRefs.StatusLabel.Text = "Status: " .. text
    end
end

local function isActive()
    return running and Config.Enabled
end

local function normalizeText(str)
    if type(str) ~= "string" then return "" end
    local stripped = string.gsub(str, "<[^>]+>", "")
    stripped = string.gsub(stripped, "%s+", " ")
    stripped = string.match(stripped, "^%s*(.-)%s*$") or ""
    return string.lower(stripped)
end

local function isGuiVisible(obj)
    if not obj or not obj.Parent then return false end
    local cur = obj
    while cur do
        if cur:IsA("ScreenGui") then
            return cur.Enabled and cur ~= screenGui
        elseif cur:IsA("GuiObject") then
            if not cur.Visible then
                return false
            end
        end
        cur = cur.Parent
    end
    return false
end

local function getButtonTexts(btn)
    local texts = {}
    if not btn then return texts end
    if (btn:IsA("TextButton") or btn:IsA("TextBox")) and btn.Text and btn.Text ~= "" then
        local norm = normalizeText(btn.Text)
        if norm ~= "" then
            table.insert(texts, norm)
        end
    end
    for _, desc in ipairs(btn:GetDescendants()) do
        if desc:IsA("TextLabel") and desc.Visible and desc.Text ~= "" then
            local norm = normalizeText(desc.Text)
            if norm ~= "" then
                table.insert(texts, norm)
            end
        end
    end
    return texts
end

local function buttonMatchesExact(texts, ...)
    local targets = { ... }
    for _, t in ipairs(texts) do
        for _, target in ipairs(targets) do
            if t == target then
                return true, t
            end
        end
    end
    return false, texts[1] or ""
end

local function buttonContainsAny(texts, ...)
    local targets = { ... }
    for _, t in ipairs(texts) do
        for _, target in ipairs(targets) do
            if string.find(t, target, 1, true) ~= nil then
                return true, t
            end
        end
    end
    return false, texts[1] or ""
end

local function findVisibleButton(predicate, rootOverride)
    local pg = rootOverride or LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then return nil end
    for _, inst in ipairs(pg:GetDescendants()) do
        if inst:IsA("GuiButton") and isGuiVisible(inst) then
            local absSize = inst.AbsoluteSize
            if absSize.X > 4 and absSize.Y > 4 then
                local texts = getButtonTexts(inst)
                local ok, matchedText = predicate(inst, texts[1] or "", texts)
                if ok then
                    return inst, matchedText or texts[1] or ""
                end
            end
        end
    end
    return nil
end

local function clickGuiButton(btn)
    if not btn or not btn.Parent then return false end
    local fired = false

    if getconnections then
        for _, sigName in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down" }) do
            pcall(function()
                local sig = btn[sigName]
                for _, conn in ipairs(getconnections(sig)) do
                    if conn.Enabled and conn.Function then
                        task.spawn(conn.Function)
                        fired = true
                    elseif conn.Fire then
                        conn:Fire()
                        fired = true
                    end
                end
            end)
        end
    end

    if not fired and firesignal then
        pcall(function()
            firesignal(btn.Activated)
            fired = true
        end)
        pcall(function()
            firesignal(btn.MouseButton1Click)
            fired = true
        end)
    end

    -- Fallback: synthetic click at button center via VirtualInputManager
    if not fired and VirtualInputManager then
        pcall(function()
            local inset = GuiService:GetGuiInset()
            local sg = btn:FindFirstAncestorOfClass("ScreenGui")
            local offsetY = (sg and sg.IgnoreGuiInset) and 0 or inset.Y
            local pos = btn.AbsolutePosition
            local size = btn.AbsoluteSize
            local cx = pos.X + size.X * 0.5
            local cy = pos.Y + size.Y * 0.5 + offsetY
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 0)
            task.wait(0.04)
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 0)
            fired = true
        end)
    end

    return fired
end

-- Super Boost FPS (default OFF): deletes map, spawned mobs, VFX, lighting, cosmetics, and 3D UI
local fpsFloorPart = nil

local DELETE_CONTAINER_NAMES = {
    _map = true, map = true, maps = true, environment = true,
    scenery = true, decor = true, props = true, buildings = true,
    trees = true, visuals = true, clientmap = true, lobbymap = true,
    _fx = true, fx = true, vfx = true, effects = true, debris = true, _vfx = true,
    _enemies = true, enemies = true, _mobs = true, mobs = true,
    _creeps = true, creeps = true,
}

local ENEMY_CONTAINER_NAMES = {
    _enemies = true, enemies = true, _mobs = true, mobs = true,
    _creeps = true, creeps = true,
}

local function isInLobby()
    return Workspace:FindFirstChild("_LOBBIES") ~= nil
end

local function removeSafetyFloor()
    if fpsFloorPart then
        pcall(function() fpsFloorPart:Destroy() end)
        fpsFloorPart = nil
    end
end

local function ensureSafetyFloor()
    if not Config.SuperBoostFPS then return end
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return end

    if not fpsFloorPart or not fpsFloorPart.Parent then
        local part = Instance.new("Part")
        part.Name = "_AA_FPS_Floor"
        part.Size = Vector3.new(90, 2, 90)
        part.Anchored = true
        part.CanCollide = true
        part.Transparency = 1
        part.CastShadow = false
        part.CFrame = CFrame.new(root.Position.X, root.Position.Y - 4, root.Position.Z)
        part.Parent = Workspace
        fpsFloorPart = part
    else
        local dy = math.abs(root.Position.Y - fpsFloorPart.Position.Y)
        local dx = math.abs(root.Position.X - fpsFloorPart.Position.X)
        local dz = math.abs(root.Position.Z - fpsFloorPart.Position.Z)
        if dx > 35 or dz > 35 or dy > 20 then
            fpsFloorPart.CFrame = CFrame.new(root.Position.X, root.Position.Y - 4, root.Position.Z)
        end
    end
end

local function isProtectedObject(inst)
    if not inst then return true end
    if inst == fpsFloorPart or inst == Workspace or inst == Lighting then return true end
    if inst:IsA("Terrain") or inst:IsA("Camera") then return true end

    local lobbies = Workspace:FindFirstChild("_LOBBIES")
    if lobbies and (inst == lobbies or inst:IsDescendantOf(lobbies)) then
        return true
    end

    local dataFolder = Workspace:FindFirstChild("_DATA")
    if dataFolder and (inst == dataFolder or inst:IsDescendantOf(dataFolder)) then
        return true
    end

    for _, plr in ipairs(Players:GetPlayers()) do
        local ch = plr.Character
        if ch and (inst == ch or inst:IsDescendantOf(ch)) then
            return true
        end
    end

    return false
end

local function isEnemyFolderDescendant(inst)
    local cur = inst.Parent
    while cur and cur ~= Workspace do
        if ENEMY_CONTAINER_NAMES[string.lower(cur.Name)] then
            return true
        end
        cur = cur.Parent
    end
    return false
end

local function optimizeObjectForFPS(inst)
    if not Config.SuperBoostFPS or not inst or not inst.Parent then return end
    if inst == fpsFloorPart or inst:IsA("Terrain") or inst:IsA("Camera") then return end

    -- Always strip Lighting visual effects/sky/atmosphere
    if inst:IsDescendantOf(Lighting) then
        if inst:IsA("PostEffect")
            or inst:IsA("Sky")
            or inst:IsA("Atmosphere")
            or inst:IsA("Clouds")
            or inst:IsA("Light") then
            pcall(function() inst:Destroy() end)
        end
        return
    end

    local lobbies = Workspace:FindFirstChild("_LOBBIES")
    local dataFolder = Workspace:FindFirstChild("_DATA")
    if dataFolder and (inst == dataFolder or inst:IsDescendantOf(dataFolder)) then
        return
    end

    -- Destroy visual effects, decals, lights, 3D GUIs, sounds, and cosmetics everywhere in Workspace
    if inst:IsA("ParticleEmitter")
        or inst:IsA("Trail")
        or inst:IsA("Smoke")
        or inst:IsA("Fire")
        or inst:IsA("Sparkles")
        or inst:IsA("Beam")
        or inst:IsA("Explosion")
        or inst:IsA("Highlight")
        or inst:IsA("PointLight")
        or inst:IsA("SpotLight")
        or inst:IsA("SurfaceLight")
        or inst:IsA("SelectionBox")
        or inst:IsA("SelectionSphere")
        or inst:IsA("Decal")
        or inst:IsA("Texture")
        or inst:IsA("SurfaceAppearance")
        or inst:IsA("BillboardGui")
        or inst:IsA("SurfaceGui")
        or inst:IsA("Sound") then
        pcall(function() inst:Destroy() end)
        return
    end

    if inst:IsA("Accessory")
        or inst:IsA("Shirt")
        or inst:IsA("Pants")
        or inst:IsA("ShirtGraphic")
        or inst:IsA("CharacterMesh") then
        pcall(function() inst:Destroy() end)
        return
    end

    -- Never delete _LOBBIES pods/doors/owners or player characters
    if lobbies and (inst == lobbies or inst:IsDescendantOf(lobbies)) then
        if inst:IsA("BasePart") then
            pcall(function()
                inst.CastShadow = false
                inst.Material = Enum.Material.SmoothPlastic
                inst.Reflectance = 0
            end)
        end
        return
    end

    if isProtectedObject(inst) then
        if inst:IsA("BasePart") then
            pcall(function()
                inst.CastShadow = false
                inst.Material = Enum.Material.SmoothPlastic
                inst.Reflectance = 0
            end)
        end
        return
    end

    -- Delete named map, VFX, and spawned monster folders/models
    local lname = string.lower(inst.Name)
    if inst.Parent == Workspace and DELETE_CONTAINER_NAMES[lname] then
        if ENEMY_CONTAINER_NAMES[lname] then
            for _, child in ipairs(inst:GetChildren()) do
                pcall(function() child:Destroy() end)
            end
        else
            pcall(function() inst:Destroy() end)
        end
        return
    end

    -- Delete any spawned mob inside enemy containers immediately
    if isEnemyFolderDescendant(inst) then
        pcall(function() inst:Destroy() end)
        return
    end

    -- In match: delete spawned non-player NPCs/mobs and decorative map objects
    if not isInLobby() then
        if inst:IsA("Model") then
            if lname == "_units" or lname == "units" then
                return
            end
            local owner = inst:FindFirstChild("Owner")
            local hasNpc = inst:FindFirstChildOfClass("Humanoid") or inst:FindFirstChildOfClass("AnimationController")
            local isPlayerOwned = owner and owner.Value == LocalPlayer
            if not isPlayerOwned and (hasNpc or inst.Parent == Workspace) then
                pcall(function() inst:Destroy() end)
                return
            end
        elseif inst.Parent == Workspace and (inst:IsA("BasePart") or inst:IsA("Folder")) then
            if lname ~= "_units" and lname ~= "units" then
                pcall(function() inst:Destroy() end)
                return
            end
        end
    end

    -- Fallback: flatten any remaining geometry
    if inst:IsA("BasePart") then
        pcall(function()
            inst.CastShadow = false
            inst.Material = Enum.Material.SmoothPlastic
            inst.Reflectance = 0
        end)
    end
end

local function sweepWorkspaceForFPS()
    if not Config.SuperBoostFPS then return end
    ensureSafetyFloor()

    local terrain = Workspace:FindFirstChildOfClass("Terrain")
    if terrain then
        pcall(function() terrain:Clear() end)
        pcall(function()
            terrain.WaterWaveSize = 0
            terrain.WaterWaveSpeed = 0
            terrain.WaterReflectance = 0
            terrain.WaterTransparency = 1
        end)
        if sethiddenproperty then
            pcall(sethiddenproperty, terrain, "Decoration", false)
        end
    end

    for _, inst in ipairs(Lighting:GetDescendants()) do
        optimizeObjectForFPS(inst)
    end
    for _, inst in ipairs(Workspace:GetChildren()) do
        optimizeObjectForFPS(inst)
    end
    for _, inst in ipairs(Workspace:GetDescendants()) do
        if inst and inst.Parent then
            optimizeObjectForFPS(inst)
        end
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
            }
        end

        pcall(function()
            settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
        end)
        pcall(function()
            Lighting.GlobalShadows = false
            Lighting.FogEnd = 9e9
            Lighting.Brightness = 0
            Lighting.EnvironmentDiffuseScale = 0
            Lighting.EnvironmentSpecularScale = 0
        end)

        sweepWorkspaceForFPS()

        if #fpsConnections == 0 then
            table.insert(fpsConnections, Workspace.DescendantAdded:Connect(function(inst)
                if Config.SuperBoostFPS then
                    task.defer(optimizeObjectForFPS, inst)
                end
            end))
            table.insert(fpsConnections, Lighting.DescendantAdded:Connect(function(inst)
                if Config.SuperBoostFPS then
                    task.defer(optimizeObjectForFPS, inst)
                end
            end))
        end

        fpsBoostApplied = true
        log("Super Boost FPS: ON (deleted map, mobs, VFX, cosmetics)")
    else
        for _, conn in ipairs(fpsConnections) do
            pcall(function() conn:Disconnect() end)
        end
        table.clear(fpsConnections)
        removeSafetyFloor()

        if fpsBoostApplied and savedLighting then
            pcall(function()
                Lighting.GlobalShadows = savedLighting.GlobalShadows
                Lighting.FogEnd = savedLighting.FogEnd
                Lighting.Brightness = savedLighting.Brightness
            end)
            pcall(function()
                settings().Rendering.QualityLevel = Enum.QualityLevel.Automatic
            end)
        end
        fpsBoostApplied = false
        log("Super Boost FPS: OFF (deleted objects restore on next map load)")
    end
end

local function refreshUI()
    if uiRefs.ToggleBtn and uiRefs.ToggleBtn.Parent then
        if Config.Enabled then
            uiRefs.ToggleBtn.Text = "AUTO: ON"
            uiRefs.ToggleBtn.BackgroundColor3 = Color3.fromRGB(34, 150, 84)
        else
            uiRefs.ToggleBtn.Text = "AUTO: OFF"
            uiRefs.ToggleBtn.BackgroundColor3 = Color3.fromRGB(165, 52, 58)
        end
    end

    if uiRefs.StatusDot and uiRefs.StatusDot.Parent then
        uiRefs.StatusDot.BackgroundColor3 = Config.Enabled
            and Color3.fromRGB(72, 220, 128)
            or Color3.fromRGB(220, 88, 92)
    end

    local function styleToggle(btn, state)
        if btn and btn.Parent then
            btn.Text = state and "ON" or "OFF"
            btn.BackgroundColor3 = state
                and Color3.fromRGB(38, 128, 76)
                or Color3.fromRGB(62, 66, 78)
        end
    end

    styleToggle(uiRefs.StartupBtn, Config.AutoDismissPopups or Config.AutoEquipUnit)
    styleToggle(uiRefs.VoteBtn, Config.AutoVoteStart)
    styleToggle(uiRefs.SkipBtn, Config.AutoSkipWave)
    styleToggle(uiRefs.FriendsBtn, Config.FriendsOnly)
    styleToggle(uiRefs.FpsBtn, Config.SuperBoostFPS)

    if uiRefs.ModeBtn and uiRefs.ModeBtn.Parent then
        uiRefs.ModeBtn.Text = Config.LobbyGroup
    end
    if uiRefs.DiffBtn and uiRefs.DiffBtn.Parent then
        uiRefs.DiffBtn.Text = Config.Difficulty
    end
    if uiRefs.EndBtn and uiRefs.EndBtn.Parent then
        uiRefs.EndBtn.Text = Config.OnMatchEnd
    end
end

local function stopScript()
    if not running then return end
    running = false
    Config.Enabled = false

    for _, conn in ipairs(connections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(connections)

    for _, conn in ipairs(fpsConnections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(fpsConnections)
    removeSafetyFloor()

    if screenGui then
        pcall(function() screenGui:Destroy() end)
        screenGui = nil
    end

    if getgenv and getgenv()._AA_AutoMatchStop == stopScript then
        getgenv()._AA_AutoMatchStop = nil
    end
    log("Stopped and cleaned up UI.")
end

if getgenv then
    getgenv()._AA_AutoMatchStop = stopScript
end

-- Anti-AFK listener
trackConn(LocalPlayer.Idled:Connect(function()
    if not running then return end
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)
end))

local function cycleOption(list, current)
    for i, v in ipairs(list) do
        if v == current then
            return list[(i % #list) + 1]
        end
    end
    return list[1]
end

local function createCorner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 6)
    c.Parent = parent
    return c
end

local function getGuiParent()
    if gethui then
        local ok, res = pcall(gethui)
        if ok and res then return res end
    end
    local okCore = pcall(function()
        return CoreGui.Name
    end)
    if okCore then
        return CoreGui
    end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local function buildUI()
    local parent = getGuiParent()
    local old = parent:FindFirstChild("AA_AutoMatchUI")
    if old then
        pcall(function() old:Destroy() end)
    end

    local gui = Instance.new("ScreenGui")
    gui.Name = "AA_AutoMatchUI"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = parent
    screenGui = gui

    local PANEL_W = 286
    local HEADER_H = 32
    local BODY_H = 266
    local CONTENT_H = 358

    local main = Instance.new("Frame")
    main.Name = "MainPanel"
    main.Size = UDim2.new(0, PANEL_W, 0, HEADER_H + BODY_H)
    main.Position = UDim2.new(0, 20, 0.5, -(HEADER_H + BODY_H) / 2)
    main.BackgroundColor3 = Color3.fromRGB(22, 24, 30)
    main.BorderSizePixel = 0
    main.Active = true
    main.Parent = gui
    createCorner(main, 8)

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(52, 58, 72)
    stroke.Thickness = 1
    stroke.Parent = main

    -- Header (draggable)
    local header = Instance.new("Frame")
    header.Name = "Header"
    header.Size = UDim2.new(1, 0, 0, HEADER_H)
    header.BackgroundColor3 = Color3.fromRGB(30, 33, 42)
    header.BorderSizePixel = 0
    header.Parent = main
    createCorner(header, 8)

    local headerCover = Instance.new("Frame")
    headerCover.Size = UDim2.new(1, 0, 0, 8)
    headerCover.Position = UDim2.new(0, 0, 1, -8)
    headerCover.BackgroundColor3 = Color3.fromRGB(30, 33, 42)
    headerCover.BorderSizePixel = 0
    headerCover.Parent = header

    local statusDot = Instance.new("Frame")
    statusDot.Size = UDim2.new(0, 10, 0, 10)
    statusDot.Position = UDim2.new(0, 10, 0.5, -5)
    statusDot.BackgroundColor3 = Color3.fromRGB(72, 220, 128)
    statusDot.BorderSizePixel = 0
    statusDot.Parent = header
    createCorner(statusDot, 99)
    uiRefs.StatusDot = statusDot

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
    createCorner(minBtn, 5)

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 24, 0, 22)
    closeBtn.Position = UDim2.new(1, -27, 0.5, -11)
    closeBtn.BackgroundColor3 = Color3.fromRGB(150, 48, 54)
    closeBtn.Text = "X"
    closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    closeBtn.TextSize = 12
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.Parent = header
    createCorner(closeBtn, 5)

    -- Scrollable Body (fits PC & mobile landscape)
    local body = Instance.new("ScrollingFrame")
    body.Name = "Body"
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
    toggleBtn.BackgroundColor3 = Color3.fromRGB(34, 150, 84)
    toggleBtn.Text = "AUTO: ON"
    toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    toggleBtn.TextSize = 14
    toggleBtn.Font = Enum.Font.GothamBold
    toggleBtn.Parent = body
    createCorner(toggleBtn, 6)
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

    local function addRow(yOffset, labelText)
        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -6, 0, 24)
        row.Position = UDim2.new(0, 3, 0, yOffset)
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

        return row
    end

    local function addBtn(row, initialText)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(0.5, 0, 1, 0)
        btn.Position = UDim2.new(0.5, 0, 0, 0)
        btn.BackgroundColor3 = Color3.fromRGB(45, 50, 62)
        btn.Text = initialText
        btn.TextColor3 = Color3.fromRGB(240, 244, 250)
        btn.TextSize = 12
        btn.Font = Enum.Font.GothamSemibold
        btn.Parent = row
        createCorner(btn, 5)
        return btn
    end

    local function addBox(row, initialText, placeholder)
        local box = Instance.new("TextBox")
        box.Size = UDim2.new(0.5, 0, 1, 0)
        box.Position = UDim2.new(0.5, 0, 0, 0)
        box.BackgroundColor3 = Color3.fromRGB(34, 38, 48)
        box.Text = initialText
        box.PlaceholderText = placeholder
        box.TextColor3 = Color3.fromRGB(240, 244, 250)
        box.PlaceholderColor3 = Color3.fromRGB(120, 126, 140)
        box.TextSize = 12
        box.Font = Enum.Font.Gotham
        box.ClearTextOnFocus = false
        box.Parent = row
        createCorner(box, 5)
        return box
    end

    local modeBtn = addBtn(addRow(60, "Lobby Mode"), Config.LobbyGroup)
    uiRefs.ModeBtn = modeBtn

    local levelBox = addBox(addRow(88, "Level ID"), Config.LevelId, "namek_level_1")
    local diffBtn = addBtn(addRow(116, "Difficulty"), Config.Difficulty)
    uiRefs.DiffBtn = diffBtn

    local endBtn = addBtn(addRow(144, "On Match End"), Config.OnMatchEnd)
    uiRefs.EndBtn = endBtn

    local startupBtn = addBtn(addRow(172, "Auto Setup + Equip"), "ON")
    uiRefs.StartupBtn = startupBtn

    local unitBox = addBox(addRow(200, "Target Unit"), Config.TargetUnit, "Carrot")

    local voteBtn = addBtn(addRow(228, "Auto Vote Start"), "ON")
    uiRefs.VoteBtn = voteBtn

    local skipBtn = addBtn(addRow(256, "Auto Skip Wave"), "ON")
    uiRefs.SkipBtn = skipBtn

    local friendsBtn = addBtn(addRow(284, "Friends Only"), "ON")
    uiRefs.FriendsBtn = friendsBtn

    local fpsBtn = addBtn(addRow(312, "Super Boost FPS"), "OFF")
    uiRefs.FpsBtn = fpsBtn

    local hint = Instance.new("TextLabel")
    hint.Size = UDim2.new(1, -6, 0, 16)
    hint.Position = UDim2.new(0, 3, 0, 340)
    hint.BackgroundTransparency = 1
    hint.Text = "RightShift: Show/Hide UI"
    hint.TextColor3 = Color3.fromRGB(122, 130, 148)
    hint.TextSize = 11
    hint.Font = Enum.Font.Gotham
    hint.TextXAlignment = Enum.TextXAlignment.Center
    hint.Parent = body

    -- Handlers
    trackConn(toggleBtn.MouseButton1Click:Connect(function()
        Config.Enabled = not Config.Enabled
        Config.IsInfinite = (Config.LobbyGroup == "Infinite")
        if Config.Enabled then
            setStatus("Running...")
            log("Enabled via UI.")
        else
            setStatus("Paused")
            log("Paused via UI.")
        end
        refreshUI()
    end))

    trackConn(modeBtn.MouseButton1Click:Connect(function()
        Config.LobbyGroup = cycleOption(LOBBY_GROUPS, Config.LobbyGroup)
        Config.IsInfinite = (Config.LobbyGroup == "Infinite")
        refreshUI()
    end))

    trackConn(levelBox.FocusLost:Connect(function()
        local trimmed = string.gsub(levelBox.Text, "^%s*(.-)%s*$", "%1")
        if trimmed ~= "" then
            Config.LevelId = trimmed
        else
            levelBox.Text = Config.LevelId
        end
    end))

    trackConn(unitBox.FocusLost:Connect(function()
        local trimmed = string.gsub(unitBox.Text, "^%s*(.-)%s*$", "%1")
        if trimmed ~= "" then
            Config.TargetUnit = trimmed
            startupDone = false
        else
            unitBox.Text = Config.TargetUnit
        end
    end))

    trackConn(diffBtn.MouseButton1Click:Connect(function()
        Config.Difficulty = cycleOption(DIFFICULTIES, Config.Difficulty)
        refreshUI()
    end))

    trackConn(endBtn.MouseButton1Click:Connect(function()
        Config.OnMatchEnd = cycleOption(END_ACTIONS, Config.OnMatchEnd)
        refreshUI()
    end))

    trackConn(startupBtn.MouseButton1Click:Connect(function()
        local nextVal = not (Config.AutoDismissPopups or Config.AutoEquipUnit)
        Config.AutoDismissPopups = nextVal
        Config.AutoEquipUnit = nextVal
        if nextVal then startupDone = false end
        refreshUI()
    end))

    trackConn(voteBtn.MouseButton1Click:Connect(function()
        Config.AutoVoteStart = not Config.AutoVoteStart
        refreshUI()
    end))

    trackConn(skipBtn.MouseButton1Click:Connect(function()
        Config.AutoSkipWave = not Config.AutoSkipWave
        refreshUI()
    end))

    trackConn(friendsBtn.MouseButton1Click:Connect(function()
        Config.FriendsOnly = not Config.FriendsOnly
        refreshUI()
    end))

    trackConn(fpsBtn.MouseButton1Click:Connect(function()
        setSuperBoostFPS(not Config.SuperBoostFPS)
        refreshUI()
    end))

    local minimized = false
    trackConn(minBtn.MouseButton1Click:Connect(function()
        minimized = not minimized
        body.Visible = not minimized
        headerCover.Visible = not minimized
        main.Size = minimized
            and UDim2.new(0, PANEL_W, 0, HEADER_H)
            or UDim2.new(0, PANEL_W, 0, HEADER_H + BODY_H)
        minBtn.Text = minimized and "+" or "-"
    end))

    trackConn(closeBtn.MouseButton1Click:Connect(function()
        stopScript()
    end))

    -- Drag support on header
    local dragging = false
    local dragStart, startPos
    trackConn(header.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = main.Position
        end
    end))

    trackConn(UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            local delta = input.Position - dragStart
            main.Position = UDim2.new(
                startPos.X.Scale,
                startPos.X.Offset + delta.X,
                startPos.Y.Scale,
                startPos.Y.Offset + delta.Y
            )
        end
    end))

    trackConn(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))

    -- Toggle UI visibility hotkey
    trackConn(UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then return end
        if input.KeyCode == Config.ToggleKey and screenGui then
            screenGui.Enabled = not screenGui.Enabled
        end
    end))

    refreshUI()
end

-- Step 1 & 2: Dismiss Update Log ("Được rồi") -> wait 5s -> Notice ("Tôi hiểu") -> Daily ("Nhận")
local function handleStartupPopups()
    if not Config.AutoDismissPopups then return end

    -- Step 1: Click green "Được rồi" / "Okay" button (Image 1)
    local okWaitDeadline = os.clock() + 2.0
    while isActive() and os.clock() < okWaitDeadline do
        local okBtn = findVisibleButton(function(_, _, texts)
            return buttonMatchesExact(texts, "được rồi", "duoc roi", "okay", "ok")
        end)
        if okBtn then
            setStatus("Step 1: Clicking 'Được rồi'...")
            log("Step 1: Clicking Update Log confirm button.")
            clickGuiButton(okBtn)
            task.wait(0.6)
            break
        end
        task.wait(0.25)
    end

    if not isActive() then return end

    -- Step 2: Notice popup countdown 5s ("Tôi hiểu (5)" -> "Tôi hiểu") (Images 2 & 3)
    local detectDeadline = os.clock() + 2.5
    local countdownDeadline = nil
    local sawCountdownAt = nil
    while isActive() do
        local understandBtn, txt = findVisibleButton(function(_, _, texts)
            return buttonContainsAny(texts, "tôi hiểu", "toi hieu", "i understand")
        end)

        if understandBtn then
            if not countdownDeadline then
                countdownDeadline = os.clock() + 8.0
            end
            local hasDigits = string.find(txt, "%d") ~= nil
            if not hasDigits then
                setStatus("Step 2: Clicking 'Tôi hiểu'...")
                log("Step 2: Clicking Notice 'Tôi hiểu' button.")
                clickGuiButton(understandBtn)
                task.wait(0.6)
                break
            else
                if not sawCountdownAt then
                    sawCountdownAt = os.clock()
                    setStatus("Step 2: Waiting 5s for Notice...")
                    log("Step 2: Notice detected (%s), waiting countdown...", txt)
                elseif (os.clock() - sawCountdownAt) >= Config.NoticeWaitSeconds then
                    clickGuiButton(understandBtn)
                    task.wait(0.6)
                    break
                end
            end
        else
            if countdownDeadline and os.clock() >= countdownDeadline then
                break
            elseif not countdownDeadline and os.clock() >= detectDeadline then
                break
            end
        end

        if countdownDeadline and os.clock() >= countdownDeadline then
            break
        end
        task.wait(0.25)
    end

    if not isActive() then return end

    -- Bonus (Image 4): Daily reward "Nhận" / "Claim" if present
    local claimDeadline = os.clock() + 1.5
    while isActive() and os.clock() < claimDeadline do
        local claimBtn = findVisibleButton(function(btn, _, texts)
            if not buttonMatchesExact(texts, "nhận", "nhan", "claim") then
                return false
            end
            local anc = btn.Parent
            while anc and anc:IsA("GuiObject") do
                for _, child in ipairs(anc:GetChildren()) do
                    if child:IsA("TextLabel") then
                        local lt = normalizeText(child.Text)
                        if string.find(lt, "đăng nhập", 1, true)
                            or string.find(lt, "phần thưởng", 1, true)
                            or string.find(lt, "daily", 1, true)
                            or string.find(lt, "reward", 1, true) then
                            return true
                        end
                    end
                end
                anc = anc.Parent
            end
            return false
        end)
        if claimBtn then
            setStatus("Claiming daily reward...")
            log("Claiming daily login reward.")
            clickGuiButton(claimBtn)
            task.wait(0.5)
            break
        end
        task.wait(0.25)
    end
end

-- Step 3: Equip TargetUnit ("Carrot") via Collection UI (Images 5 & 6)
local function isCollectionOpen()
    local unequipAll = findVisibleButton(function(_, _, texts)
        return buttonContainsAny(texts, "bỏ trang bị tất cả", "unequip all")
    end)
    return unequipAll ~= nil
end

local function closeCollectionUI()
    local closeX = findVisibleButton(function(btn, _, texts)
        if not buttonMatchesExact(texts, "x") then return false end
        local sg = btn:FindFirstAncestorOfClass("ScreenGui")
        if not sg then return false end
        for _, d in ipairs(sg:GetDescendants()) do
            if d:IsA("TextLabel") and string.find(normalizeText(d.Text), "collection", 1, true) then
                return true
            end
        end
        return false
    end)
    if closeX then
        clickGuiButton(closeX)
        task.wait(0.3)
        return
    end
    local unitsBtn = findVisibleButton(function(_, _, texts)
        return buttonMatchesExact(texts, "đơn vị", "don vi", "units")
    end)
    if unitsBtn and isCollectionOpen() then
        clickGuiButton(unitsBtn)
        task.wait(0.3)
    end
end

local function handleEquipUnit()
    if not Config.AutoEquipUnit then return end

    local targetLower = normalizeText(Config.TargetUnit)
    if targetLower == "" then return end

    setStatus("Step 3: Opening Units (" .. Config.TargetUnit .. ")...")
    log("Step 3: Checking/equipping unit '%s'...", Config.TargetUnit)

    if not isCollectionOpen() then
        local unitsBtn = findVisibleButton(function(_, _, texts)
            return buttonMatchesExact(texts, "đơn vị", "don vi", "units")
        end)
        if unitsBtn then
            clickGuiButton(unitsBtn)
            local openDeadline = os.clock() + 3.0
            while isActive() and os.clock() < openDeadline do
                if isCollectionOpen() then break end
                task.wait(0.2)
            end
        else
            log("Step 3: 'Đơn vị' / 'Units' button not found.")
        end
    end

    if not isActive() then return end

    -- Find the unit card button containing TargetUnit name inside Collection
    local cardBtn = nil
    local cardDeadline = os.clock() + 3.0
    while isActive() and os.clock() < cardDeadline do
        cardBtn = findVisibleButton(function(btn, _, texts)
            if buttonContainsAny(texts, "bỏ trang bị", "unequip") then
                return false
            end
            if buttonContainsAny(texts, targetLower) then
                local sg = btn:FindFirstAncestorOfClass("ScreenGui")
                if sg then
                    for _, d in ipairs(sg:GetDescendants()) do
                        if d:IsA("TextLabel") and string.find(normalizeText(d.Text), "collection", 1, true) then
                            return true
                        end
                    end
                end
            end
            return false
        end)
        if cardBtn then break end
        task.wait(0.25)
    end

    if not cardBtn then
        log("Step 3: Unit card '%s' not found in Collection.", Config.TargetUnit)
        closeCollectionUI()
        return
    end

    clickGuiButton(cardBtn)
    task.wait(0.35)

    -- Wait for "Trang bị" / "Equip" or "Bỏ trang bị" / "Unequip"
    local actionDeadline = os.clock() + 2.5
    while isActive() and os.clock() < actionDeadline do
        local alreadyBtn = findVisibleButton(function(_, _, texts)
            return buttonMatchesExact(texts, "bỏ trang bị", "bo trang bi", "unequip")
        end)
        if alreadyBtn then
            setStatus(Config.TargetUnit .. " already equipped")
            log("Step 3: '%s' is already equipped.", Config.TargetUnit)
            break
        end

        local equipBtn = findVisibleButton(function(_, _, texts)
            return buttonMatchesExact(texts, "trang bị", "trang bi", "equip")
        end)
        if equipBtn then
            setStatus("Equipping " .. Config.TargetUnit .. "...")
            log("Step 3: Clicking 'Trang bị' / 'Equip' for '%s'.", Config.TargetUnit)
            clickGuiButton(equipBtn)
            task.wait(0.45)
            break
        end

        task.wait(0.2)
    end

    closeCollectionUI()
end

local function getCharacterRoot()
    local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
    local root = char:WaitForChild("HumanoidRootPart", 10)
    local hum = char:FindFirstChildOfClass("Humanoid")
    return char, root, hum
end

local function getEndpoint(name)
    local root = ReplicatedStorage:FindFirstChild(Config.Remotes.EndpointsRoot)
    if not root then return nil end
    local c2s = root:FindFirstChild(Config.Remotes.ClientToServer)
    if not c2s then return nil end
    return c2s:FindFirstChild(name)
end

local function invokeOrFire(remote, ...)
    if not remote then return false, "missing remote" end
    local args = { ... }
    return pcall(function()
        if remote:IsA("RemoteFunction") then
            return remote:InvokeServer(table.unpack(args))
        elseif remote:IsA("RemoteEvent") then
            remote:FireServer(table.unpack(args))
            return true
        end
    end)
end

local function findAvailablePod(groupName)
    local lobbies = Workspace:FindFirstChild("_LOBBIES")
    if not lobbies then return nil end

    local groupFolder = lobbies:FindFirstChild(groupName) or lobbies
    for _, child in ipairs(groupFolder:GetDescendants()) do
        if child:IsA("Model") or child:IsA("Folder") then
            local owner = child:FindFirstChild("Owner")
            local door = child:FindFirstChild("Door") or child:FindFirstChild("Hitbox") or child:FindFirstChildWhichIsA("BasePart")
            if owner and door and (owner.Value == nil or owner.Value == LocalPlayer) then
                return child, door, owner
            end
        end
    end
    return nil
end

local function enterPod(pod, door, owner)
    local _, root = getCharacterRoot()
    if not root or not door or not isActive() then return false end

    root.CFrame = door.CFrame * CFrame.new(0, 2, 0)
    if firetouchinterest then
        pcall(function()
            firetouchinterest(root, door, 0)
            task.wait(0.1)
            firetouchinterest(root, door, 1)
        end)
    end

    if isActive() and owner and owner.Value ~= LocalPlayer then
        local joinRemote = getEndpoint(Config.Remotes.JoinLobby)
        if joinRemote then
            invokeOrFire(joinRemote, pod.Name)
        end
    end

    local deadline = os.clock() + 5
    while isActive() and os.clock() < deadline do
        if owner and owner.Value == LocalPlayer then
            return true
        end
        task.wait(0.2)
    end
    return owner ~= nil and owner.Value == LocalPlayer
end

local function handleLobby()
    if not startupDone then
        handleStartupPopups()
        if not isActive() then return end
        handleEquipUnit()
        startupDone = true
        if not isActive() then return end
    end

    setStatus("Lobby: searching " .. Config.LobbyGroup .. " pod...")
    log("In lobby — searching for %s pod...", Config.LobbyGroup)
    local pod, door, owner
    local deadline = os.clock() + Config.PodSearchTimeout

    while isActive() and os.clock() < deadline do
        pod, door, owner = findAvailablePod(Config.LobbyGroup)
        if pod then break end
        task.wait(0.5)
    end

    if not isActive() then return end

    if not pod then
        setStatus("No available pod found")
        log("No available pod found in _LOBBIES.%s", Config.LobbyGroup)
        return
    end

    setStatus("Entering pod " .. pod.Name)
    log("Entering pod: %s", pod:GetFullName())
    local entered = enterPod(pod, door, owner)
    if not entered or not isActive() then
        if isActive() then
            log("Failed to claim pod; retrying...")
        end
        return
    end

    task.wait(0.4)
    if not isActive() then return end

    local lockRemote = getEndpoint(Config.Remotes.LockLevel)
    if lockRemote then
        local ok, err = invokeOrFire(
            lockRemote,
            pod.Name,
            Config.LevelId,
            Config.FriendsOnly,
            Config.Difficulty
        )
        if ok then
            setStatus("Locked " .. Config.LevelId)
            log("Locked level: %s (%s)", Config.LevelId, Config.Difficulty)
        else
            log("lock_level call error: %s", tostring(err))
        end
    else
        log("Warning: endpoint '%s' not found; check Config.Remotes", Config.Remotes.LockLevel)
    end

    task.wait(0.5)
    if not isActive() then return end

    local startRemote = getEndpoint(Config.Remotes.StartGame)
    if startRemote then
        local ok, err = invokeOrFire(startRemote, pod.Name)
        if ok then
            setStatus("Starting match...")
            log("Requested match start from pod %s", pod.Name)
        else
            log("start_game call error: %s", tostring(err))
        end
    else
        log("Warning: endpoint '%s' not found; check Config.Remotes", Config.Remotes.StartGame)
    end

    -- Wait for teleport out of lobby
    local waitStart = os.clock()
    while isActive() and isInLobby() and (os.clock() - waitStart) < 20 do
        task.wait(0.5)
    end
end

local function isResultsVisible()
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then return false end
    for _, gui in ipairs(pg:GetChildren()) do
        if gui:IsA("ScreenGui") and gui.Enabled and gui ~= screenGui then
            local lname = string.lower(gui.Name)
            if string.find(lname, "result") or string.find(lname, "victory") or string.find(lname, "end") then
                local holder = gui:FindFirstChildWhichIsA("Frame", true)
                if holder and holder.Visible then
                    return true
                end
            end
        end
    end
    local dataFolder = Workspace:FindFirstChild("_DATA")
    if dataFolder then
        local finished = dataFolder:FindFirstChild("GameFinished")
        if finished and finished:IsA("BoolValue") and finished.Value then
            return true
        end
    end
    return false
end

local function trySkipWave()
    if not Config.AutoSkipWave then return end
    local now = os.clock()
    if (now - lastSkipAttempt) < 1.5 then return end
    lastSkipAttempt = now

    for _, remoteName in ipairs(Config.Remotes.SkipWaveCandidates) do
        local r = getEndpoint(remoteName)
        if r then
            invokeOrFire(r)
        end
    end

    local skipBtn = findVisibleButton(function(btn, _, texts)
        if buttonMatchesExact(texts, "skip", "skip wave", "bỏ qua", "bo qua", "bỏ qua đợt") then
            return true
        end
        if buttonMatchesExact(texts, "yes", "có", "co") then
            local anc = btn.Parent
            while anc and anc:IsA("GuiObject") do
                for _, d in ipairs(anc:GetDescendants()) do
                    if d:IsA("TextLabel") and d.Visible then
                        local lt = normalizeText(d.Text)
                        if string.find(lt, "skip", 1, true) or string.find(lt, "bỏ qua", 1, true) then
                            return true
                        end
                    end
                end
                anc = anc.Parent
            end
        end
        return false
    end)
    if skipBtn then
        clickGuiButton(skipBtn)
    end
end

local function handleMatch()
    setStatus("In match: monitoring...")
    log("In match — monitoring vote/skip/results state.")
    local voted = false
    local lastFpsSweep = 0

    if Config.SuperBoostFPS then
        sweepWorkspaceForFPS()
        lastFpsSweep = os.clock()
    end

    while isActive() and not isInLobby() do
        if Config.SuperBoostFPS then
            ensureSafetyFloor()
            if (os.clock() - lastFpsSweep) >= 2.0 then
                sweepWorkspaceForFPS()
                lastFpsSweep = os.clock()
            end
        end
        if Config.AutoVoteStart and not voted then
            local voteRemote = getEndpoint(Config.Remotes.VoteStart)
            if voteRemote then
                local ok = invokeOrFire(voteRemote)
                if ok then
                    voted = true
                    setStatus("In match (voted start)")
                    log("Voted to start wave.")
                end
            end
            if not voted then
                local startBtn = findVisibleButton(function(_, _, texts)
                    return buttonMatchesExact(texts, "start", "bắt đầu", "bat dau", "vote start")
                end)
                if startBtn then
                    clickGuiButton(startBtn)
                    voted = true
                end
            end
        end

        if Config.AutoSkipWave then
            trySkipWave()
        end

        if isResultsVisible() then
            setStatus("Match ended: " .. Config.OnMatchEnd)
            log("Match finished — action: %s", Config.OnMatchEnd)
            task.wait(1.0)
            if not isActive() then break end

            if Config.OnMatchEnd == "Replay" then
                local replayRemote = getEndpoint(Config.Remotes.Replay)
                if replayRemote then
                    invokeOrFire(replayRemote)
                    voted = false
                    task.wait(5.0)
                else
                    log("Replay remote missing; check Config.Remotes.Replay")
                end
            elseif Config.OnMatchEnd == "Lobby" then
                local lobbyRemote = getEndpoint(Config.Remotes.ReturnLobby)
                if lobbyRemote then
                    invokeOrFire(lobbyRemote)
                    task.wait(5.0)
                end
            elseif Config.OnMatchEnd == "Stop" then
                Config.Enabled = false
                setStatus("Paused (match ended)")
                refreshUI()
                break
            end
        end

        task.wait(Config.LoopDelay)
    end
end

buildUI()
log("Loaded (Mode=%s, Level=%s, Unit=%s, BoostFPS=%s)", Config.LobbyGroup, Config.LevelId, Config.TargetUnit, tostring(Config.SuperBoostFPS))

while running do
    if Config.Enabled then
        local ok, err = pcall(function()
            if isInLobby() then
                handleLobby()
            else
                handleMatch()
            end
        end)
        if not ok then
            setStatus("Error (check console)")
            log("Loop error: %s", tostring(err))
        end
        if not Config.Enabled then
            setStatus("Paused")
            refreshUI()
        end
    else
        if statusText ~= "Paused" and statusText ~= "Paused (match ended)" then
            setStatus("Paused")
        end
    end
    task.wait(Config.LoopDelay)
end
