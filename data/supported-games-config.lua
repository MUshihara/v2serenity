-- ChopTree tutorial -> market -> five equipped pets -> STOP.
-- Custom automation, not affiliated with the game.
-- F8 pause/resume, F9 stop. No paid purchases, trading, or tutorial-state edits.
-- Uses configurable movement, owned tools, existing prompts, and the verified
-- cash-only TrainUpgrade request used by the game's training sign.
-- Starts automatically, including when loaded through Real MCP live-reload.
-- Do not separately call Run() while the automatic runner is active.

-- Paste your NEW Discord webhook URL here locally. Keep it private.
-- Empty disables notifications; the exposed old URL is not included.
local WEBHOOK_URL = "https://discord.com/api/webhooks/1584592436921897062/Dl8nkOlZmJ87OaG-ailm4Fd_jS5CnZv2MbpuTJgmsIW2ZjKR0wOey5PwanImtdo1dDEg"

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local UIS = game:GetService("UserInputService")
local PF = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local OPTIONS = {
    AutoStart = true,
    ConsoleLogs = false,
    KeepHistory = false,
    Disable3DRendering = true,
    FPSCap = 20, -- only lowers an existing cap; preserves lower caps such as 10
    KeepPerformanceSettingsOnStop = true,
    PetSnapshotCacheSeconds = 0.5,
    Movement = "HeartbeatTween", -- "HeartbeatTween" or "Walk"
    TweenSpeed = 32, -- nominal studs/second; Sine easing smooths each journey
    ArrivalSettle = 0.2,
    SafeZoneMargin = 8,
    FruitClaimTimeout = 15,
    MarketEnabled = true,
    PetTarget = 5, -- existing tutorial/owned pets count toward this total
    MinPetPrice = 10,
    MaxPetPrice = 20,
    MinPetIncome = 50e12, -- same 50T/s floor for EVERY rarity, including Cosmic
    MarketRequestTimeout = 40,
    PetReplicationTimeout = 20,
    MarketMinCallGap = 0.25, -- rate-limit all reads and buys together
}
local player = Players.LocalPlayer
assert(player and game.PlaceId == 86473586185495, "Join ChopTree first")
assert(type(fireproximityprompt) == "function", "Proximity prompt API unavailable")

local previous = shared.ChopTreeAutoTutorial
if previous and previous.Stop then previous.Stop("replaced") end
local M = {Status = "Ready", Paused = false, Stopped = false, History = {}}
shared.ChopTreeAutoTutorial = M
M.Options = OPTIONS

local controllers = player.PlayerScripts.Client.Controllers
local Guide = require(controllers.Guide)
local Zones = require(RS.EggGame.Zones)
local Layout = require(RS.Shared.BaseLayout)
local Config = require(RS.Shared.Config)
local Trees = require(RS.EggGame.Trees)
local connections = {}
local activeTool
local pathState
local tweenState
local carryRoute
local settleUntil = 0
local startedAt
local activeJob
local lastAction = {}
local lastStep
local stepStarted
local completionSince
local running = false
local errors = 0
local lastError
local lastErrorAt = 0
local lastMarketRequestAt = -math.huge
local movementConnection
local petSnapshotCache
local petSnapshotAt = -math.huge
local cachedPenRaw
local cachedPenRows

M.Performance = {renderingDisabled = false, fpsCapApplied = false}
if type(getfpscap) == "function" then
    local ok, cap = pcall(getfpscap)
    if ok and type(cap) == "number" and cap > 0 then
        M.Performance.previousFPSCap = cap
    end
end

-- Callable even after Stop(): explicitly re-enable the scene and restore
-- the FPS cap captured at load. No game assets or controllers are deleted.
function M.RestoreDisplay()
    local ok = pcall(function() RunService:Set3dRenderingEnabled(true) end)
    if ok then M.Performance.renderingDisabled = false end
    if M.Performance.previousFPSCap and type(setfpscap) == "function" then
        pcall(setfpscap, M.Performance.previousFPSCap)
    end
end

local function applyPerformanceSettings()
    if OPTIONS.Disable3DRendering then
        M.Performance.renderingDisabled = pcall(function()
            RunService:Set3dRenderingEnabled(false)
        end)
    end
    if type(setfpscap) == "function" then
        local desired = math.clamp(OPTIONS.FPSCap, 10, 60)
        if M.Performance.previousFPSCap then
            desired = math.min(desired, M.Performance.previousFPSCap)
        end
        M.Performance.fpsCapApplied = pcall(setfpscap, desired)
        M.Performance.activeFPSCap = desired
    end
end

local function character()
    local c = player.Character
    local h = c and c:FindFirstChildOfClass("Humanoid")
    local r = c and c:FindFirstChild("HumanoidRootPart")
    if h and r and h.Health > 0 then return c, h, r end
end

local function cancelTween()
    local s = tweenState
    tweenState = nil
    if movementConnection then
        movementConnection:Disconnect()
        movementConnection = nil
    end
    if s and s.humanoid.Parent then s.humanoid.AutoRotate = s.autoRotate end
end

local function release()
    cancelTween()
    if activeTool then pcall(function() activeTool:Deactivate() end) end
    activeTool = nil
    local _, h, r = character()
    if h and r then h:MoveTo(r.Position) end
    pathState = nil
end

-- Connect Heartbeat only during movement, never while scanning or idle.
local function movementHeartbeat(dt)
    local s = tweenState
    if not s then return end
    if M.Stopped or M.Paused or player.Character ~= s.character
        or not s.root.Parent or s.humanoid.Health <= 0
        or (activeJob and activeJob.cancelled())
        or (STATE and not STATE.alive())
    then
        cancelTween()
        return
    end
    local ok, err = pcall(function()
        -- Clamp frame stalls rather than jumping a long distance in one frame.
        s.elapsed += math.min(dt, 0.1)
        local alpha = math.clamp(s.elapsed / s.duration, 0, 1)
        local eased = TweenService:GetValue(alpha, Enum.EasingStyle.Sine,
            Enum.EasingDirection.InOut)
        s.root.AssemblyLinearVelocity = Vector3.zero
        s.root.AssemblyAngularVelocity = Vector3.zero
        s.root.CFrame = s.start:Lerp(s.goal, eased)
        if alpha >= 1 then
            cancelTween()
            settleUntil = os.clock() + OPTIONS.ArrivalSettle
        end
    end)
    if not ok then M.Stop("Movement error: " .. tostring(err)) end
end

function M.Stop(reason)
    if M.Stopped then return end
    M.Stopped = true
    M.Status = reason or "Stopped"
    release()
    for _, connection in ipairs(connections) do connection:Disconnect() end
    table.clear(connections)
    petSnapshotCache, cachedPenRaw, cachedPenRows = nil, nil, nil
    if not OPTIONS.KeepPerformanceSettingsOnStop then M.RestoreDisplay() end
    if OPTIONS.ConsoleLogs then print("[AUTO-TUTORIAL] " .. M.Status) end
end

local function log(message)
    if not OPTIONS.ConsoleLogs and not OPTIONS.KeepHistory then return end
    local text = string.format("[AUTO-TUTORIAL][%.1fs] %s",
        startedAt and os.clock() - startedAt or 0, message)
    if OPTIONS.ConsoleLogs then print(text) end
    if OPTIONS.KeepHistory then
        table.insert(M.History, text)
        if #M.History > 50 then table.remove(M.History, 1) end
    end
end

local function notifyConfirmedPurchase(candidate, code)
    if code ~= "Bought" and code ~= "Inbox" then return end
    local url = WEBHOOK_URL:match("^%s*(.-)%s*$")
    if url == "" then
        M.WebhookStatus = "Not configured"
        return
    end
    if not (url:match("^https://discord%.com/api/webhooks/%d+/[%w_%-]+$")
        or url:match("^https://discordapp%.com/api/webhooks/%d+/[%w_%-]+$"))
    then
        M.WebhookStatus = "Invalid Discord webhook URL"
        return
    end
    local send = type(request) == "function" and request
        or type(http_request) == "function" and http_request
        or type(http) == "table" and type(http.request) == "function" and http.request
    if type(send) ~= "function" then
        M.WebhookStatus = "HTTP request API unavailable"
        return
    end
    local ok, body = pcall(HttpService.JSONEncode, HttpService, {
        username = "ChopTree Market",
        allowed_mentions = {parse = {}},
        embeds = {{
            title = "Market purchase confirmed",
            color = 5763719,
            fields = {
                {name = "Pet", value = tostring(candidate.species), inline = true},
                {name = "Tier", value = tostring(candidate.tierName), inline = true},
                {name = "Income", value = string.format("%.2fT/s", candidate.income / 1e12), inline = true},
                {name = "Price", value = tostring(candidate.price) .. " PCoins", inline = true},
                {name = "Result", value = code, inline = true},
            },
            timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        }},
    })
    if not ok then
        M.WebhookStatus = "Payload encoding failed"
        return
    end
    M.WebhookStatus = "Sending"
    -- One request per confirmed purchase, no polling or automatic retries.
    -- A notification must not delay equipping or trigger another purchase.
    task.spawn(function()
        local sent, response = pcall(send, {
            Url = url, Method = "POST",
            Headers = {["Content-Type"] = "application/json"},
            Body = body,
        })
        local status = sent and type(response) == "table"
            and tonumber(response.StatusCode or response.Status)
        M.WebhookStatus = status and status >= 200 and status < 300
            and "Delivered" or "Delivery failed or unconfirmed"
        -- Never log the URL, request errors, or response body.
    end)
end

local function cooldown(key, seconds)
    local now = os.clock()
    if now - (lastAction[key] or -math.huge) < seconds then return false end
    lastAction[key] = now
    return true
end

local function flat(v) return v * Vector3.new(1, 0, 1) end

-- Heartbeat movement verifies arrival before permitting interactions.
-- Walk mode preserves the original pathfinding behavior.
local function approach(target, radius)
    if typeof(target) ~= "Vector3" then return false end
    if M.Stopped or M.Paused then return false end
    local c, h, r = character()
    if not r then return false end
    if os.clock() < settleUntil then return false end
    if flat(r.Position - target).Magnitude <= radius then
        cancelTween()
        h:MoveTo(r.Position)
        pathState = nil
        return true
    end
    if OPTIONS.Movement == "HeartbeatTween" then
        pathState = nil
        if tweenState and tweenState.character == c
            and (tweenState.target - target).Magnitude <= 3
        then
            return false
        end
        cancelTween()
        local delta = flat(r.Position - target)
        local side = delta.Magnitude > 0.1 and delta.Unit or Vector3.new(0, 0, 1)
        -- Stand within interaction range, rather than inside a sign or egg.
        local landing = target + side * math.max(0, radius - 1)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = {c}
        params.RespectCanCollide = true
        local hit = workspace:Raycast(landing + Vector3.new(0, 2, 0),
            Vector3.new(0, -24, 0), params)
        if not hit then error("No destination surface found for tween") end
        local clearance = math.max(3.2, h.HipHeight + r.Size.Y / 2 + 0.2)
        landing = Vector3.new(landing.X, hit.Position.Y + clearance, landing.Z)
        local heading = flat(landing - r.Position)
        if heading.Magnitude < 0.01 then heading = Vector3.new(0, 0, -1) end
        h:MoveTo(r.Position)
        tweenState = {
            character = c, humanoid = h, root = r, autoRotate = h.AutoRotate,
            target = target, start = r.CFrame,
            goal = CFrame.lookAt(landing, landing + heading.Unit),
            elapsed = 0,
            duration = math.max(0.25, (landing - r.Position).Magnitude / OPTIONS.TweenSpeed),
        }
        h.AutoRotate = false
        movementConnection = RunService.Heartbeat:Connect(movementHeartbeat)
        return false
    end
    if not pathState or pathState.character ~= c
        or (pathState.target - target).Magnitude > 3
        or os.clock() - pathState.created > 7
    then
        local path = PF:CreatePath({
            AgentRadius = 2, AgentHeight = 5, AgentCanJump = true,
            WaypointSpacing = 5,
        })
        local ok = pcall(function() path:ComputeAsync(r.Position, target) end)
        local points = ok and path.Status == Enum.PathStatus.Success
            and path:GetWaypoints() or {}
        pathState = {
            character = c, target = target, points = points, index = 2,
            created = os.clock(), last = r.Position, movedAt = os.clock(),
        }
    end
    if M.Stopped or M.Paused then return false end
    local s = pathState
    if flat(r.Position - s.last).Magnitude > 1 then
        s.last = r.Position
        s.movedAt = os.clock()
    elseif os.clock() - s.movedAt > 1.8 then
        h.Jump = true
        pathState = nil
        return false
    end
    local point = s.points[s.index]
    while point and (r.Position - point.Position).Magnitude < 4 do
        s.index += 1
        point = s.points[s.index]
    end
    if point and point.Action == Enum.PathWaypointAction.Jump then h.Jump = true end
    h:MoveTo(point and point.Position or target)
    return false
end

local function findTool(attribute, axe)
    for _, container in ipairs({player.Character or player, player:FindFirstChildOfClass("Backpack") or player}) do
        for _, v in ipairs(container:GetChildren()) do
            if v:IsA("Tool") and (axe and CS:HasTag(v, "EggGameAxe")
                or not axe and v:GetAttribute(attribute) ~= nil)
            then return v end
        end
    end
end

local function equip(tool)
    local c, h = character()
    if not c or not tool then return false end
    if tool.Parent ~= c then
        if cooldown("equip", 0.8) then h:EquipTool(tool) end
        return false
    end
    return true
end

local function tapTool(tool)
    if equip(tool) and cooldown("tool", math.max(0.45, Trees.HitCooldown + 0.08)) then
        activeTool = tool
        tool:Activate()
        tool:Deactivate()
        activeTool = nil
    end
end

local function promptPosition(prompt)
    local p = prompt and prompt.Parent
    if p and p:IsA("Attachment") then return p.WorldPosition end
    if p and p:IsA("BasePart") then return p.Position end
    if p and p:IsA("Model") then return p:GetPivot().Position end
end

local function interact(prompt)
    if not prompt or not prompt.Parent then return end
    local pos = promptPosition(prompt)
    local radius = math.min(5, math.max(1, prompt.MaxActivationDistance - 2))
    if pos and approach(pos, radius) and prompt.Enabled and cooldown("prompt", 1.5) then
        fireproximityprompt(prompt)
        log("Prompt: " .. prompt.Name .. " / " .. prompt.ActionText)
    end
end

local function owned(folder, attribute)
    if not folder then return end
    for _, v in ipairs(folder:GetChildren()) do
        if v:IsA("Model") and v:GetAttribute(attribute) == player.UserId then return v end
    end
end

local function safeZonePoint(origin)
    local lobby = workspace:FindFirstChild("Lobby")
    local plate = lobby and lobby:FindFirstChild("Plate")
    assert(plate and plate:IsA("BasePart"), "Lobby safe-zone plate unavailable")
    -- Zones.isLobby uses this oriented plate, not the player's assigned plot.
    local localPoint = plate.CFrame:PointToObjectSpace(origin)
    local half = plate.Size / 2
    local marginX = math.min(OPTIONS.SafeZoneMargin, half.X * 0.5)
    local marginZ = math.min(OPTIONS.SafeZoneMargin, half.Z * 0.5)
    local goal = plate.CFrame:PointToWorldSpace(Vector3.new(
        math.clamp(localPoint.X, -half.X + marginX, half.X - marginX),
        half.Y,
        math.clamp(localPoint.Z, -half.Z + marginZ, half.Z - marginZ)
    ))
    if Zones.isPvP(goal) then
        goal = plate.CFrame:PointToWorldSpace(Vector3.new(0, half.Y, 0))
    end
    assert(Zones.isLobby(goal) and not Zones.isPvP(goal),
        "Cannot resolve a lobby point outside the fruit grove")
    return goal
end

local function claimCarriedFruit(root)
    if not carryRoute or carryRoute.character ~= player.Character then
        carryRoute = {
            character = player.Character,
            target = safeZonePoint(root.Position),
        }
        log("Fruit route: grove -> lobby safe zone -> wait for inventory claim")
    end
    if Zones.isLobby(root.Position) and not Zones.isPvP(root.Position) then
        -- Stop as soon as the boundary has been crossed; let the server
        -- perform the carry-to-inventory transition before any base travel.
        release()
        carryRoute.arrivedAt = carryRoute.arrivedAt or os.clock()
        if player:GetAttribute("CarriedFruit") == nil and findTool("Fruit") then
            log("Fruit claim confirmed in safe zone")
            carryRoute = nil
            return "Fruit claimed; continuing tutorial"
        end
        if os.clock() - carryRoute.arrivedAt > OPTIONS.FruitClaimTimeout then
            M.Stop("Fruit was not claimed in safe zone; inspect before retrying")
            return M.Status
        end
        return "In safe zone; waiting for fruit inventory confirmation"
    end
    carryRoute.arrivedAt = nil
    approach(carryRoute.target, 2)
    return "Tweening carried fruit out of the grove into the safe zone"
end

local function runStep(step, plot, frame)
    local _, _, root = character()
    if not root then return "Waiting for character" end
    -- Carry handling has priority even if TutorialStep changes to Home/Feed
    -- while moving. Never route a still-carried fruit straight to the plot.
    if carryRoute and carryRoute.character ~= player.Character then carryRoute = nil end
    if player:GetAttribute("CarriedFruit") ~= nil or carryRoute then
        return claimCarriedFruit(root)
    end
    if step == "Chop" or step == "Apple" then
        local fruit = owned(workspace:FindFirstChild("GroundFruits"), "OnlyFor")
        if fruit then
            interact(fruit:FindFirstChildWhichIsA("ProximityPrompt", true))
            return "Collecting owned fruit"
        end
        if Guide.curtainClosed() then return "Waiting for forest to open" end
        local tree
        for _, v in ipairs(CS:GetTagged("FruitTree")) do
            if v:IsA("Model") and v:GetAttribute("OnlyFor") == player.UserId
                and v:GetAttribute("State") == "Standing"
            then tree = v break end
        end
        if tree then
            local center = tree:GetPivot().Position
            local delta = flat(root.Position - center)
            local direction = delta.Magnitude > 0.1 and delta.Unit or Vector3.new(-1, 0, 0)
            local stand = center + direction * 6
            if approach(stand, 2) then
                local here = root.Position
                root.CFrame = CFrame.lookAt(here, Vector3.new(center.X, here.Y, center.Z))
                tapTool(findTool(nil, true))
            end
            return "Chopping owned tutorial tree"
        end
        return "Waiting for tutorial tree or fruit"
    elseif step == "Home" then
        approach(Layout.point(frame, 0, 10, 0), 3)
        return "Returning fruit to assigned plot"
    elseif step == "Feed" or step == "Take" then
        local incubators = plot:FindFirstChild("Incubators")
        local incubator = incubators and incubators:FindFirstChild("Incubator1")
        if step == "Feed" and not equip(findTool("Fruit")) then return "Equipping fruit" end
        interact(incubator and incubator:FindFirstChild("EggPrompt", true))
        return step == "Feed" and "Feeding tutorial egg" or "Taking tutorial egg"
    elseif step == "PlaceEgg" or step == "PlacePet" then
        local tool = findTool(step == "PlaceEgg" and "EggTier" or "PetSpecies")
        if not tool then return "Waiting for tutorial item" end
        if approach(Guide.penSpot(frame), 2) and Zones.isInPen(plot, root.Position) then
            tapTool(tool)
        end
        return "Placing " .. (step == "PlaceEgg" and "egg" or "pet") .. " in own pen"
    elseif step == "Hatch" then
        local egg = owned(plot:FindFirstChild("Eggs"), "OwnerUserId")
        if egg and egg:GetAttribute("Ready") == true and not egg:GetAttribute("Hatching") then
            interact(egg:FindFirstChild("HatchPrompt", true))
        end
        return egg and egg:GetAttribute("Hatching") and "Waiting for hatch reveal" or "Waiting for egg readiness"
    elseif step == "Upgrade" then
        if (player:GetAttribute("TrainingLevel") or 1) >= Config.Tutorial.TrainingLevel then
            return "Waiting for upgrade confirmation"
        end
        local _, sign = Guide.training(plot)
        local wallet = player:FindFirstChild("Wallet")
        local cash = wallet and wallet:FindFirstChild("Cash")
        local price = sign and sign:GetAttribute("Price")
        local board = sign and sign:FindFirstChild("Board")
        if sign and board and sign:GetAttribute("OwnerUserId") == player.UserId
            and typeof(price) == "number" and price >= 0 and cash and cash.Value >= price
            and approach(board.Position, 5) and cooldown("upgrade", 2)
        then
            -- IncubatorSigns.buy: Training kind uses TrainUpgrade with no args.
            -- Never supply the separate paid-upgrade boolean argument.
            RS.EggGame.Remotes.TrainUpgrade:FireServer()
            log("Requested required cash training upgrade")
        end
        return "Buying required training upgrade with earned cash"
    elseif step == "Train" then
        approach(Guide.trainingSpot(plot, frame), 1.5)
        return "Training to tutorial Force target"
    end
    error("Unsupported tutorial step: " .. tostring(step))
end

table.insert(connections, UIS.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == Enum.KeyCode.F9 then M.Stop("Stopped by F9") end
    if input.KeyCode == Enum.KeyCode.F8 and not M.Stopped then
        M.Paused = not M.Paused
        release()
        log(M.Paused and "Paused" or "Resumed")
    end
end))
if STATE then STATE.onCleanup(function() M.Stop("Reloaded") end) end

-- PenPets is the local player's replicated equipped-pen inventory.
-- Do not count Backpack alone: Equip Best moves pets out of the bag.
local function petCounts(forceRefresh)
    local raw = player:GetAttribute("PenPets")
    assert(type(raw) == "string" and raw ~= "", "PenPets data is not ready")
    local backpack = player:FindFirstChildOfClass("Backpack")
    if not forceRefresh and petSnapshotCache and raw == cachedPenRaw
        and petSnapshotCache.character == player.Character
        and petSnapshotCache.backpack == backpack
        and os.clock() - petSnapshotAt < OPTIONS.PetSnapshotCacheSeconds
    then return petSnapshotCache.counts end
    if raw ~= cachedPenRaw or not cachedPenRows then
        local ok, rows = pcall(HttpService.JSONDecode, HttpService, raw)
        assert(ok and type(rows) == "table", "PenPets JSON is invalid")
        cachedPenRaw, cachedPenRows = raw, rows
    end
    local rows = cachedPenRows
    local ids, equippedIds = {}, {}
    local equipped, ownedCount = 0, 0
    for _, row in pairs(rows) do
        assert(type(row) == "table" and type(row.Id) == "string" and row.Id ~= "",
            "Unrecognized equipped pet record; refusing to assume zero")
        if not equippedIds[row.Id] then
            equippedIds[row.Id] = true
            ids[row.Id] = true
            equipped += 1
            ownedCount += 1
        end
    end
    local function scan(container)
        if not container then return end
        for _, tool in ipairs(container:GetChildren()) do
            local id = tool:IsA("Tool") and tool:GetAttribute("PetId")
            if type(id) == "string" and id ~= "" and not ids[id] then
                ids[id] = true
                ownedCount += 1
            end
        end
    end
    scan(backpack)
    scan(player.Character)
    local counts = {equipped = equipped, owned = ownedCount, ids = ids}
    petSnapshotCache = {character = player.Character, backpack = backpack, counts = counts}
    petSnapshotAt = os.clock()
    return counts
end
M.PetCounts = petCounts -- read-only diagnostic

local function marketCheckpoint()
    if activeJob and activeJob.cancelled() then M.Stop("Job cancelled") end
    if STATE and not STATE.alive() then M.Stop("Reloaded") end
    if M.Stopped then return false end
    if activeJob then activeJob.progress({
        phase = "Market", status = M.Paused and "Paused" or M.Status,
        equipped = M.EquippedPets, owned = M.OwnedPets,
        points = player:GetAttribute("TimePoints"),
    }) end
    return true
end

local function marketWait(seconds)
    local remaining = seconds
    while remaining > 0 do
        if not marketCheckpoint() then return false end
        local before = os.clock()
        task.wait(math.min(0.5, remaining))
        if not M.Paused then remaining -= os.clock() - before end
    end
    while M.Paused do
        if not marketCheckpoint() then return false end
        task.wait(0.5)
    end
    return marketCheckpoint()
end

-- Transport errors/late replies are not purchase failures: never retry a
-- potentially successful buy. A per-account pending ledger survives reloads.
local function marketRequest(remote, ...)
    if not marketWait(0.01) then return nil end
    if not marketWait(math.max(0,
        lastMarketRequestAt + OPTIONS.MarketMinCallGap - os.clock()))
    then return nil end
    local args = table.pack(...)
    local result = {done = false}
    lastMarketRequestAt = os.clock()
    if M.MarketStats then
        M.MarketStats.requests += 1
        M.MarketStats.lastRequest = args[1]
    end
    task.spawn(function()
        local ok, value = pcall(function()
            return remote:InvokeServer(table.unpack(args, 1, args.n))
        end)
        result.ok, result.value, result.done = ok, value, true
    end)
    local deadline = os.clock() + OPTIONS.MarketRequestTimeout
    while not result.done and os.clock() < deadline do
        if not marketCheckpoint() then return nil end
        task.wait(0.1)
    end
    if not result.done or not result.ok or type(result.value) ~= "table" then return nil end
    return result.value
end

local function runMarket()
    M.Phase = "Market"
    M.Status = "Starting market phase"
    release()
    local settings = Config.Market
    assert(type(settings) == "table" and settings.CashOff == true,
        "Points-only market mode was not confirmed")
    local gameConfig = require(RS.EggGame.Config)
    local keyParser = require(RS.Shared.MarketKey)
    local remotes = RS.EggGame.Remotes
    local remote = remotes:FindFirstChild("Market")
    local equipRemote = remotes:FindFirstChild("EquipBestPets")
    assert(remote and remote:IsA("RemoteFunction"), "Market RemoteFunction unavailable")
    assert(equipRemote and equipRemote:IsA("RemoteEvent"), "Equip Best unavailable")
    local tierOrder = {}
    local seenTiers = {}
    for _, tier in ipairs(gameConfig.Tiers or {}) do
        if type(tier) == "string" and tier ~= "" and not seenTiers[tier] then
            seenTiers[tier] = true
            table.insert(tierOrder, tier)
        end
    end
    assert(#tierOrder > 0, "Market tiers unavailable")
    local readEvery = math.max(2.1, (tonumber(settings.ReadEvery) or 2) + 0.1)
    local liveSettings = settings.V2 and settings.V2.Live or {}
    local maxAttempts = math.clamp(tonumber(liveSettings.BuyAttempts) or 3, 1, 5)
    local nextReadAt = {}
    for _, tier in ipairs(tierOrder) do nextReadAt[tier] = 0 end
    local lastSummary = {}
    M.MarketStats = {
        requests = 0, attempts = 0, bought = 0, refunded = 0, tiers = {},
        tierOrder = tierOrder, minIncome = OPTIONS.MinPetIncome,
        selection = "availability-first",
    }
    local minPrice = math.max(OPTIONS.MinPetPrice, tonumber(settings.MinPrice) or 10)
    assert(minPrice <= OPTIONS.MaxPetPrice, "Market minimum exceeds budget")
    shared.ChopTreeMarketLedgers = shared.ChopTreeMarketLedgers or {}
    local userKey = tostring(player.UserId)
    local ledger = shared.ChopTreeMarketLedgers[userKey]
    local function snapshot(forceRefresh)
        local counts = petCounts(forceRefresh)
        M.EquippedPets, M.OwnedPets = counts.equipped, counts.owned
        assert(counts.equipped <= OPTIONS.PetTarget,
            "More than five pets already equipped; no automatic removal is authorized")
        return counts
    end
    M.Status = "Waiting for inventory readiness"
    local readyDeadline = os.clock() + 30
    while player:GetAttribute("InventoryReady") ~= true
        or type(player:GetAttribute("PenPets")) ~= "string"
    do
        assert(os.clock() < readyDeadline, "Inventory readiness timed out")
        if not marketWait(0.2) then return false end
    end
    local initial = snapshot()
    if not ledger then
        ledger = {expectedOwned = initial.owned, buys = 0}
        shared.ChopTreeMarketLedgers[userKey] = ledger
    end
    -- An uncertain purchase is never retried automatically, even on reload.
    if ledger.pending and ledger.pending.resultCode == "Refunded" then
        assert(initial.owned == ledger.pending.beforeOwned,
            "Refunded transaction inventory differs; review before restarting")
        ledger.pending = nil
        ledger.expectedOwned = initial.owned
        log("Confirmed refunded transaction recovered; no pet was added")
    end
    assert(not ledger.pending, "An earlier purchase is unresolved; review inventory/inbox before restarting")
    local function equipAvailable(counts)
        local target = math.min(OPTIONS.PetTarget, counts.owned)
        if counts.equipped >= target then return true end
        local capacity = tonumber(player:GetAttribute("PenLimit"))
        assert(capacity and capacity >= target, "Pen capacity is insufficient")
        assert(not (capacity > OPTIONS.PetTarget and counts.owned > OPTIONS.PetTarget),
            "Bulk Equip Best could exceed five; manage the loadout manually")
        if not marketWait(0.01) then return false end
        M.Status = "Equipping owned pets; waiting for PenPets confirmation"
        equipRemote:FireServer() -- verified PenMenu call, no arguments
        local elapsed = 0
        while elapsed < OPTIONS.PetReplicationTimeout do
            if not marketWait(0.25) then return false end
            elapsed += 0.25
            if snapshot().equipped >= target then return true end
        end
        error("Equip Best was sent but the equipped-pet count was not confirmed")
    end
    local retryAfter = {}
    local function candidates(tierName, tier, response)
        local out = {}
        local stats = {
            returned = #(response.groups or {}), more = response.more == true,
            priceRejected = 0, ownOrEmpty = 0, tierRejected = 0,
            parseRejected = 0, incomeRejected = 0, cooling = 0,
        }
        for _, group in ipairs(response.groups or {}) do
            local price = tonumber(group.Lowest)
            local key = group.Key
            if type(key) ~= "string" or not price or price ~= price
                or price < minPrice or price > OPTIONS.MaxPetPrice
            then stats.priceRejected += 1 continue end
            if (tonumber(group.Count) or 0) <= (tonumber(group.Mine) or 0) then
                stats.ownOrEmpty += 1 continue
            end
            if group.Tier ~= nil and group.Tier ~= tier then
                stats.tierRejected += 1 continue
            end
            local retryKey = tierName .. "|" .. key
            if (retryAfter[retryKey] or 0) > os.clock() then
                stats.cooling += 1 continue
            end
            local ok, parsed = pcall(keyParser.parse, "Pet", key)
            if not ok or type(parsed) ~= "table" then
                stats.parseRejected += 1 continue
            end
            local species = parsed.Species or group.Name
            local mutation = parsed.Mutation or group.Mutation or "Normal"
            local giant = tonumber(parsed.Giant or group.Giant) or 0
            if type(species) ~= "string" or species == "" then
                stats.parseRejected += 1 continue
            end
            local incomeOk, income = pcall(gameConfig.petIncome, tier, mutation, giant, species)
            if not incomeOk or type(income) ~= "number" or income ~= income then
                stats.incomeRejected += 1 continue
            end
            if income < OPTIONS.MinPetIncome then
                stats.incomeRejected += 1 continue
            end
            table.insert(out, {
                key = key, price = price, income = income, species = species,
                available = (tonumber(group.Count) or 0) - (tonumber(group.Mine) or 0),
                retryKey = retryKey, tier = tier, tierName = tierName,
            })
        end
        table.sort(out, function(a, b)
            -- Counts are a cached availability hint, not a guarantee that
            -- every copy is still for sale at the displayed lowest price.
            if a.available ~= b.available then return a.available > b.available end
            if a.price ~= b.price then return a.price < b.price end
            return a.key < b.key
        end)
        stats.eligible = #out
        stats.best = out[1]
        stats.scannedAt = os.clock()
        M.MarketStats.tiers[tierName] = stats
        local summary = #out .. "|" .. tostring(out[1] and out[1].key)
        local previousSummary = lastSummary[tierName]
        if not previousSummary or previousSummary.value ~= summary
            or os.clock() - previousSummary.at >= 30
        then
            log(tierName .. ": " .. #out .. " eligible of " .. stats.returned
                .. (stats.more and " returned groups (additional groups exist)" or " groups"))
            lastSummary[tierName] = {value = summary, at = os.clock()}
        end
        return out
    end
    log("Market enabled: all rarities >=50T/s; availability-first; 10-20 PCoins; five total equipped")
    log("Rarity scan order: " .. table.concat(tierOrder, ", "))
    while marketCheckpoint() do
        if not marketWait(0.01) then return false end
        local counts = snapshot()
        if counts.equipped == OPTIONS.PetTarget then
            if not marketWait(1) then return false end
            if snapshot().equipped == OPTIONS.PetTarget then
                log("Five equipped pets confirmed; no further actions")
                return true
            end
            continue
        end
        if counts.owned < ledger.expectedOwned then
            M.Status = "Waiting for a confirmed purchase to replicate"
            ledger.replicationSince = ledger.replicationSince or os.clock()
            assert(os.clock() - ledger.replicationSince < OPTIONS.PetReplicationTimeout,
                "Owned-pet replication uncertain; purchases stopped")
            if not marketWait(0.25) then return false end
            continue
        end
        ledger.replicationSince = nil
        ledger.expectedOwned = math.max(ledger.expectedOwned, counts.owned)
        if counts.owned > counts.equipped then
            if not equipAvailable(counts) then return false end
            continue
        end
        assert(counts.owned < OPTIONS.PetTarget, "Pet cap reached without five equipped; stopping purchases")
        local lobby = workspace:FindFirstChild("Lobby")
        local spot = lobby and lobby:FindFirstChild("MarketSpot", true)
        assert(spot and spot:IsA("BasePart"), "Live MarketSpot unavailable")
        local _, _, root = character()
        if not root then
            release()
            M.Status = "Waiting for character"
            if not marketWait(0.5) then return false end
            continue
        end
        if not approach(spot.Position, math.min(8, (tonumber(settings.PromptDistance) or 18) - 3)) then
            M.Status = "Moving to market"
            if not marketWait(0.2) then return false end
            continue
        end
        if (tonumber(player:GetAttribute("TimePoints")) or 0) < minPrice then
            M.Status = "Waiting for PCoins; no purchases affordable"
            if not marketWait(10) then return false end
            continue
        end
        for _, tierName in ipairs(tierOrder) do
            -- Each tier respects its own read interval. Do not add another
            -- full read delay between seeing a listing and attempting to buy.
            if not marketWait(math.max(0, nextReadAt[tierName] - os.clock())) then return false end
            counts = snapshot()
            if counts.equipped >= OPTIONS.PetTarget or counts.owned >= OPTIONS.PetTarget then break end
            local response = marketRequest(remote, "groups", "Pet", "Points", tierName, true)
            nextReadAt[tierName] = os.clock() + readEvery
            if M.Stopped then return false end
            if not response or response.ok ~= true then
                local reason = response and tostring(response.code) or "transport/timeout"
                M.Status = "Market read unavailable: " .. reason
                M.MarketStats.lastReadError = reason
                if cooldown("read-error-" .. tierName, 10) then log(M.Status) end
                if not marketWait(readEvery) then return false end
                continue
            end
            local eligible = candidates(tierName, tierName, response)
            M.Status = "Watching " .. tierName .. ": " .. #eligible .. " eligible listings"
            local attempts = 0
            for _, candidate in ipairs(eligible) do
                if not marketWait(0.01) then return false end
                counts = snapshot(true) -- never buy based on the cached bag count
                if counts.owned >= OPTIONS.PetTarget or counts.equipped >= OPTIONS.PetTarget then break end
                if counts.owned ~= ledger.expectedOwned then break end
                if (tonumber(player:GetAttribute("TimePoints")) or 0) < candidate.price then continue end
                attempts += 1
                if attempts > maxAttempts then break end
                -- Reserve the slot before sending one and only one purchase.
                ledger.lastCode = nil
                ledger.pending = {key = candidate.key, price = candidate.price, beforeOwned = counts.owned}
                M.Status = "Buying " .. candidate.tierName .. " " .. candidate.species
                M.MarketStats.attempts += 1
                M.MarketStats.lastCandidate = candidate
                log("BUY request: " .. candidate.tierName .. " " .. candidate.species
                    .. " | " .. string.format("%.2fT/s", candidate.income / 1e12)
                    .. " | " .. candidate.price .. " PCoins")
                local bought = marketRequest(remote, "buyCheapest", "Pet", "Points",
                    candidate.tier, candidate.key, candidate.price)
                if not bought then
                    error("Purchase response uncertain; review market history/inbox before restarting")
                end
                local code = tostring(bought.code)
                ledger.lastCode = code
                ledger.pending.resultCode = code
                M.MarketStats.lastBuyCode = code
                log("BUY result: " .. code .. " / " .. candidate.species)
                if code == "Bought" or code == "Inbox" then
                    ledger.expectedOwned = math.max(ledger.expectedOwned, counts.owned) + 1
                    ledger.buys += 1
                    ledger.pending = nil
                    M.MarketStats.bought += 1
                    log("Server confirmed " .. code .. ": " .. candidate.species
                        .. " for " .. candidate.price .. " PCoins")
                    notifyConfirmedPurchase(candidate, code)
                    if code == "Inbox" then
                        ledger.pending = {inbox = true, key = candidate.key}
                        error("Purchased pet went to inbox; no more purchases until it is reviewed")
                    end
                    ledger.replicationSince = os.clock()
                    break
                elseif code == "Refunded" then
                    -- The native MarketShop/MarketMenu folds the listing
                    -- without granting a pet for this terminal response.
                    ledger.pending = nil
                    M.MarketStats.refunded += 1
                    retryAfter[candidate.retryKey] = os.clock() + 30
                    M.Status = "Purchase refunded; checking other qualifying pets"
                elseif code == "Gone" or code == "PriceUp" or code == "Later" then
                    ledger.pending = nil
                    retryAfter[candidate.retryKey] = os.clock() + 6.5
                    if code == "Later" then
                        M.Status = "Server rate-limited purchase; backing off"
                        if not marketWait(readEvery) then return false end
                        break
                    end
                else
                    -- Unknown response may still represent spending; fail closed.
                    error("Unrecognized market purchase response: " .. code .. "; review before restarting")
                end
            end
            -- One purchase at most per cycle; replicate/equip before scanning again.
            if ledger.replicationSince then break end
        end
    end
    return false
end

function M.Run(jobContext)
    assert(not running, "Tutorial runner already active")
    assert(not M.Stopped, "Runner stopped; reload script to restart")
    running = true
    startedAt = os.clock()
    stepStarted = startedAt
    activeJob = jobContext
    local function body()
        while not M.Stopped do
            if activeJob and activeJob.cancelled() then M.Stop("Job cancelled") break end
            if STATE and not STATE.alive() then M.Stop("Reloaded") break end
            if os.clock() - startedAt > 900 then M.Stop("Overall timeout") break end
            local step = player:GetAttribute("TutorialStep")
            if step == nil and player:GetAttribute("TutorialHud") == Config.Tutorial.Hud.All then
                completionSince = completionSince or os.clock()
                release()
                if os.clock() - completionSince >= 2 then
                    -- Leave the automatic training area so Force farming
                    -- does not continue after this tutorial-only task.
                    local plot = Zones.plotOf(player)
                    local frame = plot and Zones.frameOf(plot)
                    local _, h = character()
                    if frame and h then
                        local exit = Layout.point(frame, 0, 15, 0)
                        local deadline = os.clock() + 6
                        while player:GetAttribute("Training") and os.clock() < deadline
                            and not M.Stopped and not M.Paused
                        do
                            if activeJob and activeJob.cancelled() then break end
                            approach(exit, 2)
                            if activeJob then activeJob.progress({status = "Leaving training area"}) end
                            task.wait(0.2)
                        end
                    end
                    M.TutorialComplete = true
                    log("Tutorial completion confirmed")
                    if OPTIONS.MarketEnabled then
                        M.Success = runMarket()
                        if not M.Stopped then
                            M.Stop(M.Success and "Complete: five pets equipped" or "Market stopped")
                        end
                    else
                        M.Success = true
                        M.Stop("Tutorial complete")
                    end
                    break
                end
            else
                completionSince = nil
            end
            if step ~= lastStep then
                log("Step: " .. tostring(lastStep) .. " -> " .. tostring(step))
                lastStep = step
                stepStarted = os.clock()
                pathState = nil
                cancelTween()
                errors = 0
            end
            if M.Paused then
                stepStarted = os.clock()
                M.Status = "Paused"
            elseif os.clock() - stepStarted > 180 then
                M.Stop("Stalled at " .. tostring(step))
                break
            elseif step ~= nil then
                local plot = Zones.plotOf(player)
                local frame = plot and Zones.frameOf(plot)
                if frame then
                    local ok, result = pcall(runStep, step, plot, frame)
                    if ok then
                        M.Status = result
                        errors = 0
                    else
                        errors += 1
                        M.Status = "Error: " .. tostring(result)
                        if result ~= lastError or os.clock() - lastErrorAt > 5 then
                            log(M.Status)
                            lastError, lastErrorAt = result, os.clock()
                        end
                        if errors >= 8 then M.Stop("Repeated error at " .. tostring(step)) end
                    end
                else
                    M.Status = "Waiting for assigned plot"
                end
            end
            M.Step = step
            M.Elapsed = os.clock() - startedAt
            if activeJob then activeJob.progress({
                step = step, status = M.Status, seconds = math.floor(M.Elapsed),
                force = player:GetAttribute("Force"),
                trainingLevel = player:GetAttribute("TrainingLevel"),
            }) end
            task.wait(0.2)
        end
        return {
            success = M.Success == true, status = M.Status,
            tutorialComplete = M.TutorialComplete == true,
            equippedPets = M.EquippedPets, ownedPets = M.OwnedPets,
            step = player:GetAttribute("TutorialStep"),
            hud = player:GetAttribute("TutorialHud"),
            force = player:GetAttribute("Force"),
            seconds = os.clock() - startedAt,
        }
    end
    log("Started; F8 pause/resume, F9 stop")
    local ok, result = xpcall(body, debug.traceback)
    if not M.Stopped then M.Stop(ok and "Stopped" or "Unhandled error") end
    running = false
    if not ok then
        M.LastError = tostring(result)
        if OPTIONS.ConsoleLogs then warn(M.LastError) end
        return {success = false, status = M.Status, error = M.LastError}
    end
    return result
end

applyPerformanceSettings()
if OPTIONS.ConsoleLogs then print("[AUTO-TUTORIAL] Loaded; F8 pause/resume, F9 stop") end
if OPTIONS.AutoStart then
    task.spawn(function()
        local result = M.Run()
        if OPTIONS.ConsoleLogs then
            print("[AUTO-TUTORIAL] Result:", result.status, "Success:", result.success)
        end
    end)
else
    if OPTIONS.ConsoleLogs then
        print("[AUTO-TUTORIAL] AutoStart disabled; call Run(job) explicitly")
    end
end
