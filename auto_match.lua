-- aa_match/auto_match.lua
-- Language: Luau | Runtime: Roblox Client | Target: Anime Adventures (Lobby -> Match -> Replay + Control UI)

if getgenv and getgenv()._AA_AutoMatchStop then
    pcall(getgenv()._AA_AutoMatchStop)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()

local Config = {
    Enabled = false, -- Toggle from UI (starts paused so you can confirm stage settings first)

    -- Stage settings (adjust in UI or here to match exact in-game stage ID)
    LobbyGroup = "Story",          -- "Story" | "Infinite" | "Raid" | "Challenge"
    LevelId = "namek_level_1",     -- Target stage identifier
    Difficulty = "Normal",         -- "Normal" | "Hard"
    FriendsOnly = true,
    IsInfinite = false,

    -- Match automation
    AutoVoteStart = true,
    OnMatchEnd = "Replay",         -- "Replay" | "Lobby" | "Stop"
    LoopDelay = 0.75,
    PodSearchTimeout = 15,
    ToggleKey = Enum.KeyCode.RightShift,

    -- Remote names inside ReplicatedStorage.endpoints.client_to_server
    -- Update here if a game patch renames any endpoint.
    Remotes = {
        EndpointsRoot = "endpoints",
        ClientToServer = "client_to_server",
        JoinLobby = "request_join_lobby",
        LockLevel = "request_lock_level",
        StartGame = "request_start_game",
        VoteStart = "vote_start",
        Replay = "request_replay",
        ReturnLobby = "teleport_back_to_lobby",
    },
}

local LOBBY_GROUPS = { "Story", "Infinite", "Raid", "Challenge" }
local DIFFICULTIES = { "Normal", "Hard" }
local END_ACTIONS = { "Replay", "Lobby", "Stop" }

local running = true
local connections = {}
local screenGui = nil
local statusText = "Paused"
local uiRefs = {}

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

local function refreshUI()
    if uiRefs.ToggleBtn and uiRefs.ToggleBtn.Parent then
        if Config.Enabled then
            uiRefs.ToggleBtn.Text = "AUTO MATCH: ON"
            uiRefs.ToggleBtn.BackgroundColor3 = Color3.fromRGB(34, 150, 84)
        else
            uiRefs.ToggleBtn.Text = "AUTO MATCH: OFF"
            uiRefs.ToggleBtn.BackgroundColor3 = Color3.fromRGB(165, 52, 58)
        end
    end

    if uiRefs.StatusDot and uiRefs.StatusDot.Parent then
        uiRefs.StatusDot.BackgroundColor3 = Config.Enabled
            and Color3.fromRGB(72, 220, 128)
            or Color3.fromRGB(220, 88, 92)
    end

    if uiRefs.VoteBtn and uiRefs.VoteBtn.Parent then
        uiRefs.VoteBtn.Text = Config.AutoVoteStart and "ON" or "OFF"
        uiRefs.VoteBtn.BackgroundColor3 = Config.AutoVoteStart
            and Color3.fromRGB(38, 128, 76)
            or Color3.fromRGB(62, 66, 78)
    end

    if uiRefs.FriendsBtn and uiRefs.FriendsBtn.Parent then
        uiRefs.FriendsBtn.Text = Config.FriendsOnly and "ON" or "OFF"
        uiRefs.FriendsBtn.BackgroundColor3 = Config.FriendsOnly
            and Color3.fromRGB(38, 128, 76)
            or Color3.fromRGB(62, 66, 78)
    end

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
        pcall(function()
            conn:Disconnect()
        end)
    end
    table.clear(connections)

    if screenGui then
        pcall(function()
            screenGui:Destroy()
        end)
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

    local PANEL_W = 290
    local HEADER_H = 34
    local BODY_H = 278

    local main = Instance.new("Frame")
    main.Name = "MainPanel"
    main.Size = UDim2.new(0, PANEL_W, 0, HEADER_H + BODY_H)
    main.Position = UDim2.new(0, 24, 0.5, -(HEADER_H + BODY_H) / 2)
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
    statusDot.Position = UDim2.new(0, 12, 0.5, -5)
    statusDot.BackgroundColor3 = Color3.fromRGB(220, 88, 92)
    statusDot.BorderSizePixel = 0
    statusDot.Parent = header
    createCorner(statusDot, 99)
    uiRefs.StatusDot = statusDot

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -92, 1, 0)
    title.Position = UDim2.new(0, 28, 0, 0)
    title.BackgroundTransparency = 1
    title.Text = "AA Auto Match"
    title.TextColor3 = Color3.fromRGB(235, 240, 248)
    title.TextSize = 14
    title.Font = Enum.Font.GothamBold
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = header

    local minBtn = Instance.new("TextButton")
    minBtn.Size = UDim2.new(0, 24, 0, 22)
    minBtn.Position = UDim2.new(1, -56, 0.5, -11)
    minBtn.BackgroundColor3 = Color3.fromRGB(48, 52, 64)
    minBtn.Text = "-"
    minBtn.TextColor3 = Color3.fromRGB(230, 235, 242)
    minBtn.TextSize = 15
    minBtn.Font = Enum.Font.GothamBold
    minBtn.AutoButtonColor = true
    minBtn.Parent = header
    createCorner(minBtn, 5)

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 24, 0, 22)
    closeBtn.Position = UDim2.new(1, -28, 0.5, -11)
    closeBtn.BackgroundColor3 = Color3.fromRGB(150, 48, 54)
    closeBtn.Text = "X"
    closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    closeBtn.TextSize = 12
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.AutoButtonColor = true
    closeBtn.Parent = header
    createCorner(closeBtn, 5)

    -- Body container
    local body = Instance.new("Frame")
    body.Name = "Body"
    body.Size = UDim2.new(1, -20, 0, BODY_H - 12)
    body.Position = UDim2.new(0, 10, 0, HEADER_H + 8)
    body.BackgroundTransparency = 1
    body.Parent = main

    -- Master toggle button
    local toggleBtn = Instance.new("TextButton")
    toggleBtn.Size = UDim2.new(1, 0, 0, 36)
    toggleBtn.Position = UDim2.new(0, 0, 0, 0)
    toggleBtn.BackgroundColor3 = Color3.fromRGB(165, 52, 58)
    toggleBtn.Text = "AUTO MATCH: OFF"
    toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    toggleBtn.TextSize = 14
    toggleBtn.Font = Enum.Font.GothamBold
    toggleBtn.AutoButtonColor = true
    toggleBtn.Parent = body
    createCorner(toggleBtn, 6)
    uiRefs.ToggleBtn = toggleBtn

    local statusLabel = Instance.new("TextLabel")
    statusLabel.Size = UDim2.new(1, 0, 0, 18)
    statusLabel.Position = UDim2.new(0, 0, 0, 40)
    statusLabel.BackgroundTransparency = 1
    statusLabel.Text = "Status: " .. statusText
    statusLabel.TextColor3 = Color3.fromRGB(165, 174, 192)
    statusLabel.TextSize = 12
    statusLabel.Font = Enum.Font.Gotham
    statusLabel.TextXAlignment = Enum.TextXAlignment.Left
    statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
    statusLabel.Parent = body
    uiRefs.StatusLabel = statusLabel

    local function addRow(yOffset, labelText)
        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, 0, 0, 26)
        row.Position = UDim2.new(0, 0, 0, yOffset)
        row.BackgroundTransparency = 1
        row.Parent = body

        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(0.48, 0, 1, 0)
        lbl.BackgroundTransparency = 1
        lbl.Text = labelText
        lbl.TextColor3 = Color3.fromRGB(210, 216, 228)
        lbl.TextSize = 12
        lbl.Font = Enum.Font.GothamMedium
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = row

        return row
    end

    local function addCycleButton(row, initialText)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(0.52, 0, 1, 0)
        btn.Position = UDim2.new(0.48, 0, 0, 0)
        btn.BackgroundColor3 = Color3.fromRGB(45, 50, 62)
        btn.Text = initialText
        btn.TextColor3 = Color3.fromRGB(240, 244, 250)
        btn.TextSize = 12
        btn.Font = Enum.Font.GothamSemibold
        btn.AutoButtonColor = true
        btn.Parent = row
        createCorner(btn, 5)
        return btn
    end

    -- Row 1: Lobby Mode
    local modeRow = addRow(66, "Lobby Mode")
    local modeBtn = addCycleButton(modeRow, Config.LobbyGroup)
    uiRefs.ModeBtn = modeBtn

    -- Row 2: Level ID input
    local levelRow = addRow(98, "Level ID")
    local levelBox = Instance.new("TextBox")
    levelBox.Size = UDim2.new(0.52, 0, 1, 0)
    levelBox.Position = UDim2.new(0.48, 0, 0, 0)
    levelBox.BackgroundColor3 = Color3.fromRGB(34, 38, 48)
    levelBox.Text = Config.LevelId
    levelBox.PlaceholderText = "stage_id"
    levelBox.TextColor3 = Color3.fromRGB(240, 244, 250)
    levelBox.PlaceholderColor3 = Color3.fromRGB(120, 126, 140)
    levelBox.TextSize = 12
    levelBox.Font = Enum.Font.Gotham
    levelBox.ClearTextOnFocus = false
    levelBox.Parent = levelRow
    createCorner(levelBox, 5)

    -- Row 3: Difficulty
    local diffRow = addRow(130, "Difficulty")
    local diffBtn = addCycleButton(diffRow, Config.Difficulty)
    uiRefs.DiffBtn = diffBtn

    -- Row 4: On Match End
    local endRow = addRow(162, "On Match End")
    local endBtn = addCycleButton(endRow, Config.OnMatchEnd)
    uiRefs.EndBtn = endBtn

    -- Row 5: Auto Vote Start
    local voteRow = addRow(194, "Auto Vote Start")
    local voteBtn = addCycleButton(voteRow, Config.AutoVoteStart and "ON" or "OFF")
    uiRefs.VoteBtn = voteBtn

    -- Row 6: Friends Only
    local friendsRow = addRow(226, "Friends Only")
    local friendsBtn = addCycleButton(friendsRow, Config.FriendsOnly and "ON" or "OFF")
    uiRefs.FriendsBtn = friendsBtn

    -- Footer hint
    local hint = Instance.new("TextLabel")
    hint.Size = UDim2.new(1, 0, 0, 16)
    hint.Position = UDim2.new(0, 0, 0, 254)
    hint.BackgroundTransparency = 1
    hint.Text = "RightShift: Show/Hide UI"
    hint.TextColor3 = Color3.fromRGB(122, 130, 148)
    hint.TextSize = 11
    hint.Font = Enum.Font.Gotham
    hint.TextXAlignment = Enum.TextXAlignment.Center
    hint.Parent = body

    -- Button handlers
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

    trackConn(diffBtn.MouseButton1Click:Connect(function()
        Config.Difficulty = cycleOption(DIFFICULTIES, Config.Difficulty)
        refreshUI()
    end))

    trackConn(endBtn.MouseButton1Click:Connect(function()
        Config.OnMatchEnd = cycleOption(END_ACTIONS, Config.OnMatchEnd)
        refreshUI()
    end))

    trackConn(voteBtn.MouseButton1Click:Connect(function()
        Config.AutoVoteStart = not Config.AutoVoteStart
        refreshUI()
    end))

    trackConn(friendsBtn.MouseButton1Click:Connect(function()
        Config.FriendsOnly = not Config.FriendsOnly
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

local function isActive()
    return running and Config.Enabled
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

local function isInLobby()
    return Workspace:FindFirstChild("_LOBBIES") ~= nil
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

    -- Try direct touch / CFrame entry
    root.CFrame = door.CFrame * CFrame.new(0, 2, 0)
    if firetouchinterest then
        pcall(function()
            firetouchinterest(root, door, 0)
            task.wait(0.1)
            firetouchinterest(root, door, 1)
        end)
    end

    -- Fallback: try join remote with pod name if present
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

local function handleMatch()
    setStatus("In match: monitoring...")
    log("In match — monitoring vote/results state.")
    local voted = false

    while isActive() and not isInLobby() do
        if Config.AutoVoteStart and not voted then
            local voteRemote = getEndpoint(Config.Remotes.VoteStart)
            if voteRemote then
                local ok = invokeOrFire(voteRemote)
                if ok then
                    voted = true
                    setStatus("In match (voted)")
                    log("Voted to start wave.")
                end
            end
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
log("UI Ready (Mode=%s, Level=%s, OnMatchEnd=%s)", Config.LobbyGroup, Config.LevelId, Config.OnMatchEnd)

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
