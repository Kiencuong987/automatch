-- aa_match/auto_match.lua
-- Language: Luau | Runtime: Roblox Client | Target: Anime Adventures (Lobby -> Match -> Replay)

if getgenv and getgenv()._AA_AutoMatchStop then
    pcall(getgenv()._AA_AutoMatchStop)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")
local Workspace = game:GetService("Workspace")

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()

local Config = {
    Enabled = true,

    -- Stage settings (adjust to the exact stage ID shown in game)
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

local running = true
if getgenv then
    getgenv()._AA_AutoMatchStop = function()
        running = false
    end
end

local function log(msg, ...)
    print(string.format("[AA-AutoMatch] " .. msg, ...))
end

-- Anti-AFK listener
local idleConn = LocalPlayer.Idled:Connect(function()
    if not running then return end
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)
end)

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
    if not root or not door then return false end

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
    if owner and owner.Value ~= LocalPlayer then
        local joinRemote = getEndpoint(Config.Remotes.JoinLobby)
        if joinRemote then
            invokeOrFire(joinRemote, pod.Name)
        end
    end

    local deadline = os.clock() + 5
    while running and os.clock() < deadline do
        if owner and owner.Value == LocalPlayer then
            return true
        end
        task.wait(0.2)
    end
    return owner ~= nil and owner.Value == LocalPlayer
end

local function handleLobby()
    log("In lobby — searching for %s pod...", Config.LobbyGroup)
    local pod, door, owner
    local deadline = os.clock() + Config.PodSearchTimeout

    while running and os.clock() < deadline do
        pod, door, owner = findAvailablePod(Config.LobbyGroup)
        if pod then break end
        task.wait(0.5)
    end

    if not pod then
        log("No available pod found in _LOBBIES.%s", Config.LobbyGroup)
        return
    end

    log("Entering pod: %s", pod:GetFullName())
    local entered = enterPod(pod, door, owner)
    if not entered then
        log("Failed to claim pod; retrying...")
        return
    end

    task.wait(0.4)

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
            log("Locked level: %s (%s)", Config.LevelId, Config.Difficulty)
        else
            log("lock_level call error: %s", tostring(err))
        end
    else
        log("Warning: endpoint '%s' not found; check Config.Remotes", Config.Remotes.LockLevel)
    end

    task.wait(0.5)

    local startRemote = getEndpoint(Config.Remotes.StartGame)
    if startRemote then
        local ok, err = invokeOrFire(startRemote, pod.Name)
        if ok then
            log("Requested match start from pod %s", pod.Name)
        else
            log("start_game call error: %s", tostring(err))
        end
    else
        log("Warning: endpoint '%s' not found; check Config.Remotes", Config.Remotes.StartGame)
    end

    -- Wait for teleport out of lobby
    local waitStart = os.clock()
    while running and isInLobby() and (os.clock() - waitStart) < 20 do
        task.wait(0.5)
    end
end

local function isResultsVisible()
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then return false end
    for _, gui in ipairs(pg:GetChildren()) do
        if gui:IsA("ScreenGui") and gui.Enabled then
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
    log("In match — monitoring vote/results state.")
    local voted = false

    while running and Config.Enabled and not isInLobby() do
        if Config.AutoVoteStart and not voted then
            local voteRemote = getEndpoint(Config.Remotes.VoteStart)
            if voteRemote then
                local ok = invokeOrFire(voteRemote)
                if ok then
                    voted = true
                    log("Voted to start wave.")
                end
            end
        end

        if isResultsVisible() then
            log("Match finished — action: %s", Config.OnMatchEnd)
            task.wait(1.0)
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
                running = false
                break
            end
        end

        task.wait(Config.LoopDelay)
    end
end

log("Started (Mode=%s, Level=%s, OnMatchEnd=%s)", Config.LobbyGroup, Config.LevelId, Config.OnMatchEnd)

while running and Config.Enabled do
    local ok, err = pcall(function()
        if isInLobby() then
            handleLobby()
        else
            handleMatch()
        end
    end)
    if not ok then
        log("Loop error: %s", tostring(err))
    end
    task.wait(Config.LoopDelay)
end

if idleConn then
    idleConn:Disconnect()
end
log("Stopped.")
