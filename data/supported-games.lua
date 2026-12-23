-- Set each Discord webhook URL locally. Blank disables that category.
local LIST_WEBHOOK_URL = "https://discord.com/api/webhooks/1585133326983889036/CVcRMPexYs-x9oK9KGFt3GYmELXwfHqNG53MfwTI2NGgRQE_ZyOqDA-m0FLGXMd43zu9"
local SELL_WEBHOOK_URL = "https://discord.com/api/webhooks/1585133377944555602/S922IgSnymFh3OajybqY2xBOnI2WWETGN2zeVIRQQgbUjHyaN6yRJbzMwZnEA8iInm6i"
local SUMMARY_WEBHOOK_URL = "https://discord.com/api/webhooks/1585133422081220660/7F35S5DBC2kgDBTkq6t0OSNTScvYVxUocRiaerJxDe0_M_o8CkUFXy9vaq6W-9e_2XCQ" -- only this report includes the Roblox username
local MARKET_EGG_TIERS = {"Quantum", "Orbit", "Cyber", "Mecha"}
local MARKET_EGG_MUTATIONS = {Quantum = 0, Orbit = 0, Cyber = 2, Mecha = 2}
local MARKET_FRUIT = "Quantum Berry"

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local OPTIONS = {
    AutoStart = true,
    ConsoleLogs = false,
    KeepHistory = false,
    Diagnostics = false, -- production: no automatic text log or event history
    DiagnosticsFlushSeconds = 60,
    Disable3DRendering = false, -- keep the game visible; the FPS cap still applies
    FPSCap = 20, -- only lowers an existing cap; preserves lower caps such as 10
    KeepPerformanceSettingsOnStop = true,
    PetSnapshotCacheSeconds = 0.5,
    Movement = "HeartbeatTween",
    TweenSpeed = 50, -- constant studs/second
    MaxMovementCorrection = 12, -- stop instead of fighting large server corrections
    ArrivalSettle = 0.2,
    SafeZoneMargin = 8,
    FruitClaimTimeout = 15,
    MarketEnabled = true,
    ResaleMode = true, -- exclusive after tutorial; false restores the farming routine
    ResaleReserve = 10, -- PCoins left after buying and paying the listing fee
    ResaleMinProfit = 20, -- estimated PCoins, never a guaranteed sale
    ResaleStretch = 2, -- maximum multiple of the usual buy cap for exceptional offers
    ResaleStretchShare = 0.25, -- includes fee, calculated after the reserve
    ResaleHighIncome = 1e15, -- 1Qa/s minimum for above-cap Cosmic/Celestial buys
    PetTarget = 17, -- market target; existing owned pets count toward it
    MinPetPrice = 10,
    MaxPetPrice = 20,
    MinPetIncome = 500e12, -- same floor for every rarity
    MarketEggs = true,
    MarketFruit = true,
    MinEggPrice = 10,
    MaxEggPrice = 30,
    QuantumBerryPrice = 10,
    MarketRequestTimeout = 40,
    PetReplicationTimeout = 20,
    MarketMinCallGap = 0.25, -- rate-limit all reads and buys together
    MarketPassSeconds = 60, -- farm while listings are unavailable; retry later
    ContinueAfterMarket = true,
    MarketRepeatSeconds = 600, -- independent of mutation-triggered farming
    AutoCashUpgrades = true,
    AutoFreeTrainPops = true, -- claim only server-announced popups without a paid key
    AutoEggs = true,
    AutoFeedEggs = false,
    AutoPlaceEggs = false, -- also leaves incubator eggs in place for manual handling
    EggMaintenanceSeconds = 45, -- limit incubator work during each training phase
    EggTakeMinKey = "Lagoon", -- require this egg tier before taking; XP rolls over
    AutoFreeWheel = true, -- consumes only spins already owned; never buys spins
    AutoIndexClaims = true,
    AutoTrails = true, -- earned cash only
    AutoBronzeAxe = true, -- earned PCoins only; never purchase above level 2
    AutoGardenUnlock = true, -- earned PCoins only
    SellBelowIncome = 100e12,
    AutoSellWeakPets = true,
    AutoEquipAfterHatch = true, -- farming can use the full pen capacity
}
local player = Players.LocalPlayer
assert(player and game.PlaceId == 86473586185495, "Join ChopTree first")
assert(type(fireproximityprompt) == "function", "Proximity prompt API unavailable")

-- A fresh login can start the script before these dependencies replicate.
local startupDeadline = os.clock() + 30
local function waitForStartupChild(parent, name)
    local child = parent:FindFirstChild(name)
    local remaining = startupDeadline - os.clock()
    if not child and remaining > 0 then
        child = parent:WaitForChild(name, remaining)
    end
    assert(child, "ChopTree startup timed out waiting for " .. parent:GetFullName() .. "." .. name)
    return child
end

local playerScripts = waitForStartupChild(player, "PlayerScripts")
local client = waitForStartupChild(playerScripts, "Client")
local controllers = waitForStartupChild(client, "Controllers")
local eggGame = waitForStartupChild(RS, "EggGame")
local sharedModules = waitForStartupChild(RS, "Shared")
waitForStartupChild(eggGame, "Remotes")
local Guide = require(waitForStartupChild(controllers, "Guide"))
local Zones = require(waitForStartupChild(eggGame, "Zones"))
local Layout = require(waitForStartupChild(sharedModules, "BaseLayout"))
local Config = require(waitForStartupChild(sharedModules, "Config"))
local Trees = require(waitForStartupChild(eggGame, "Trees"))

local previous = shared.ChopTreeAutoTutorial
if previous and previous.Stop then previous.Stop("replaced") end
local M = {Status = "Ready", Paused = false, Stopped = false, History = {}}
shared.ChopTreeAutoTutorial = M
M.Options = OPTIONS
local connections = {}
local activeTool
local tweenState
local detourTarget, detourOrigins = nil, {}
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
local diagnosticEvents, diagnosticTotals, diagnosticPending = {}, {}, {}
local diagnosticHead, diagnosticSize = 0, 0
local diagnosticLimit = 96
local nextDiagnosticCheck = 0
local diagnosticLast, diagnosticLatest = {}, {}
local diagnosticBuffer = {}
local nextDiagnosticFlush = 0
local droppedDiagnosticLines = 0
local diagnosticFileReady, flushingDiagnostics = false, false
local diagnosticName = string.format("ChopTreeLog-%d-%d.txt",
    player.UserId, DateTime.now().UnixTimestampMillis)

local function diagnosticText(value, limit)
    return tostring(value):gsub("https?://%S+", "[URL omitted]"):gsub("[%c]+", " ")
        :sub(1, limit or 220)
end

local function diagnosticLine(entry)
    return string.format("%s +%ds [%s] %s: %s%s", entry.utc, entry.seconds,
        entry.phase, entry.feature, entry.outcome, entry.detail and (" - " .. entry.detail) or "")
end

local function queueDiagnosticLine(line)
    if #diagnosticBuffer >= diagnosticLimit then
        table.remove(diagnosticBuffer, 1)
        droppedDiagnosticLines += 1
    end
    table.insert(diagnosticBuffer, line)
end

local function flushDiagnostics(force)
    if not OPTIONS.Diagnostics or flushingDiagnostics or #diagnosticBuffer == 0
        or type(appendfile) ~= "function"
    then return end
    local now = os.clock()
    if not force and now < nextDiagnosticFlush
        and (#diagnosticBuffer < diagnosticLimit or M.DiagnosticsSaveError)
    then return end
    nextDiagnosticFlush = now + math.max(10, OPTIONS.DiagnosticsFlushSeconds)
    local lines, dropped = diagnosticBuffer, droppedDiagnosticLines
    diagnosticBuffer, droppedDiagnosticLines = {}, 0
    local header = diagnosticFileReady and "" or
        string.format("ChopTree automation log | place version %d | timestamps UTC\n", game.PlaceVersion)
    if dropped > 0 then header ..= string.format("[%d unsaved events omitted]\n", dropped) end
    flushingDiagnostics = true
    local ok = pcall(appendfile, diagnosticName, header .. table.concat(lines, "\n") .. "\n")
    flushingDiagnostics = false
    if ok then
        diagnosticFileReady = true
        M.DiagnosticsPath = diagnosticName
        M.DiagnosticsSaveError = nil
    else
        local queued = diagnosticBuffer
        diagnosticBuffer = lines
        droppedDiagnosticLines += dropped
        for _, line in ipairs(queued) do queueDiagnosticLine(line) end
        M.DiagnosticsSaveError = "Could not append to Real Workspace"
    end
end

local function recordDiagnostic(feature, outcome, detail, interval)
    if not OPTIONS.Diagnostics then return end
    local now = os.clock()
    local counts = diagnosticTotals[feature] or {}
    diagnosticTotals[feature] = counts
    counts[outcome] = (counts[outcome] or 0) + 1
    diagnosticLatest[feature] = outcome
    local key = feature .. ":" .. outcome
    if interval and now - (diagnosticLast[key] or -math.huge) < interval then return end
    diagnosticLast[key] = now
    diagnosticHead = diagnosticHead % diagnosticLimit + 1
    diagnosticSize = math.min(diagnosticLimit, diagnosticSize + 1)
    diagnosticEvents[diagnosticHead] = {
        utc = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        seconds = math.floor(now - (startedAt or now)),
        phase = M.Phase or "Tutorial",
        feature = feature,
        outcome = outcome,
        detail = detail ~= nil and diagnosticText(detail) or nil,
    }
    if type(appendfile) == "function" then
        queueDiagnosticLine(diagnosticLine(diagnosticEvents[diagnosticHead]))
    end
end

local function watchDiagnostic(feature, detail, confirm)
    if not OPTIONS.Diagnostics or diagnosticPending[feature] then return end
    diagnosticPending[feature] = {detail = detail, confirm = confirm, deadline = os.clock() + 15}
    recordDiagnostic(feature, "sent", detail, 20)
end

local function watchAttribute(feature, instance, attribute, detail)
    if not OPTIONS.Diagnostics then return end
    local before = instance:GetAttribute(attribute)
    watchDiagnostic(feature, detail, function()
        local after = instance:GetAttribute(attribute)
        return instance.Parent ~= nil and after ~= nil and after ~= before
    end)
end

local function checkDiagnostics()
    if not OPTIONS.Diagnostics then return end
    local now = os.clock()
    if now < nextDiagnosticCheck then return end
    nextDiagnosticCheck = now + 1
    for feature, pending in pairs(diagnosticPending) do
        local ok, confirmed = pcall(pending.confirm)
        if ok and confirmed then
            recordDiagnostic(feature, "confirmed", pending.detail, 15)
            diagnosticPending[feature] = nil
        elseif now >= pending.deadline then
            recordDiagnostic(feature, "unconfirmed", pending.detail, 30)
            diagnosticPending[feature] = nil
        end
    end
    flushDiagnostics(false)
end

function M.GetDiagnostics()
    local events, totals, pending, checks = {}, {}, {}, {}
    for offset = diagnosticSize - 1, 0, -1 do
        table.insert(events, table.clone(diagnosticEvents[(diagnosticHead - offset - 1) % diagnosticLimit + 1]))
    end
    for feature, counts in pairs(diagnosticTotals) do totals[feature] = table.clone(counts) end
    for feature, entry in pairs(diagnosticPending) do pending[feature] = entry.detail end
    for _, feature in ipairs({
        "Tutorial", "Market buy", "Market Egg buy", "Market Fruit buy", "Equip Best", "Pet sale", "Training",
        "Training upgrade", "Tree chop", "Fruit claim", "Egg feed", "Egg take",
        "Egg placement", "Egg hatch", "Pen upgrade", "Axe purchase",
        "Garden unlock", "Index claim", "Trail buy", "Trail equip", "Free wheel",
    }) do
        checks[feature] = diagnosticLatest[feature] or "not observed"
    end
    for slotNumber = 1, 4 do
        local unlock = "Incubator unlock " .. slotNumber
        local upgrade = "Incubator upgrade " .. slotNumber
        if slotNumber > 1 then checks[unlock] = diagnosticLatest[unlock] or "not observed" end
        checks[upgrade] = diagnosticLatest[upgrade] or "not observed"
    end
    if M.TrainPopStats and M.TrainPopStats.gainEvents > 0 then
        checks["Training multipliers"] = "confirmed"
    elseif M.TrainPopStats and M.TrainPopStats.requested > 0 then
        checks["Training multipliers"] = "sent"
    else
        checks["Training multipliers"] = "not observed"
    end
    local market = M.MarketStats
    local ok, pets = pcall(M.PetCounts)
    return {
        format = 1, placeVersion = game.PlaceVersion, status = diagnosticText(M.Status),
        phase = M.Phase or "Tutorial", stopped = M.Stopped, paused = M.Paused,
        error = M.LastError and diagnosticText(M.LastError, 600),
        uptimeSeconds = startedAt and math.floor((M.FinishedAt or os.clock()) - startedAt) or 0,
        configuration = {marketTarget = OPTIONS.PetTarget, minBuyIncome = OPTIONS.MinPetIncome,
            sellBelow = OPTIONS.SellBelowIncome, tweenSpeed = OPTIONS.TweenSpeed,
            marketRepeatSeconds = OPTIONS.MarketRepeatSeconds},
        inventory = {equipped = ok and pets.equipped or M.EquippedPets,
            owned = ok and pets.owned or M.OwnedPets, capacity = player:GetAttribute("PenLimit")},
        force = player:GetAttribute("Force"), trainingLevel = player:GetAttribute("TrainingLevel"),
        trainPops = M.TrainPopStats and table.clone(M.TrainPopStats),
        market = market and {target = market.target, requests = market.requests,
            purchases = market.bought, stock = market.stock and table.clone(market.stock),
            lastBuyCode = market.lastBuyCode, lastReadError = market.lastReadError},
        checks = checks, totals = totals, pending = pending, recent = events,
    }
end

function M.ExportDiagnostics()
    local report = M.GetDiagnostics()
    local lines = {string.format("--- Status summary | %s ---", os.date("!%Y-%m-%dT%H:%M:%SZ")),
        string.format("%s | %s | %ds elapsed", report.phase, report.status, report.uptimeSeconds)}
    if report.error then table.insert(lines, "Error: " .. report.error) end
    local features = {}
    for feature in pairs(report.checks) do table.insert(features, feature) end
    table.sort(features)
    for _, feature in ipairs(features) do
        local counts = report.totals[feature] or {}
        table.insert(lines, string.format("%s: %s (%d confirmed, %d unconfirmed)",
            feature, report.checks[feature], counts.confirmed or 0, counts.unconfirmed or 0))
    end
    if report.trainPops then
        table.insert(lines, string.format("Training pops: %d gain events, %d paid offers skipped",
            report.trainPops.gainEvents, report.trainPops.skippedOffers))
    end
    local summary = table.concat(lines, "\n")
    if OPTIONS.Diagnostics and type(appendfile) == "function" then
        queueDiagnosticLine(summary)
        flushDiagnostics(true)
        if diagnosticFileReady and not M.DiagnosticsSaveError and #diagnosticBuffer == 0 then
            return diagnosticName
        end
    end
    for _, entry in ipairs(report.recent) do table.insert(lines, diagnosticLine(entry)) end
    local text = table.concat(lines, "\n") .. "\n"
    if not OPTIONS.Diagnostics then return text end
    local snapshotName = diagnosticName:gsub("%.txt$", "-snapshot.txt")
    if type(writefile) == "function" and pcall(writefile, snapshotName, text) then return snapshotName end
    return text
end
if previous and previous.LastError then
    recordDiagnostic("Previous run", "error", previous.LastError)
end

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
    if s.forestTravel and (Guide.curtainClosed() or Guide.curtainClosesIn() <= 1) then
        cancelTween()
        return
    end
    if s.lastExpectedPosition
        and (s.root.Position - s.lastExpectedPosition).Magnitude > OPTIONS.MaxMovementCorrection
    then
        recordDiagnostic("Movement", "blocked", string.format("Correction %.1f studs; %s",
            (s.root.Position - s.lastExpectedPosition).Magnitude, M.Status))
        M.Stop("Movement correction detected; stopped to avoid repeated snapping")
        return
    end
    local ok, err = pcall(function()
        -- Clamp frame stalls rather than jumping a long distance in one frame.
        local stepSeconds = math.min(dt, 0.1)
        s.elapsed += stepSeconds
        local alpha = math.clamp(s.elapsed / s.duration, 0, 1)
        local desired = s.start:Lerp(s.goal, alpha)
        local displacement = desired.Position - s.root.Position
        local maxStep = OPTIONS.TweenSpeed * stepSeconds
        if displacement.Magnitude > maxStep and maxStep > 0 then
            desired = CFrame.new(s.root.Position + displacement.Unit * maxStep)
                * desired.Rotation
        end
        M.MovementPeakCommanded = math.max(M.MovementPeakCommanded or 0,
            (desired.Position - s.root.Position).Magnitude / math.max(stepSeconds, 0.001))
        s.root.AssemblyLinearVelocity = Vector3.zero
        s.root.AssemblyAngularVelocity = Vector3.zero
        s.root.CFrame = desired
        s.lastExpectedPosition = s.root.Position
        if alpha >= 1 and (s.root.Position - s.goal.Position).Magnitude <= 0.5 then
            cancelTween()
            settleUntil = os.clock() + OPTIONS.ArrivalSettle
        end
    end)
    if not ok then M.Stop("Movement error: " .. tostring(err)) end
end

function M.Stop(reason)
    if M.Stopped then return end
    local previousStatus = M.Status
    M.Stopped = true
    M.Status = reason or "Stopped"
    M.FinishedAt = os.clock()
    recordDiagnostic("Runner", "stopped", M.Status .. " | last activity: " .. previousStatus)
    if M.LastError then recordDiagnostic("Runner", "error", M.LastError) end
    flushDiagnostics(true)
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

M.WebhookStatuses = {}
local function sendReport(kind, title, fields)
    local urls = {List = LIST_WEBHOOK_URL, Sell = SELL_WEBHOOK_URL, Summary = SUMMARY_WEBHOOK_URL}
    local url = urls[kind]:match("^%s*(.-)%s*$")
    local function setStatus(status)
        M.WebhookStatuses[kind] = status
    end
    if url == "" then
        setStatus("Not configured")
        return
    end
    if not (url:match("^https://discord%.com/api/webhooks/%d+/[%w_%-]+$")
        or url:match("^https://discordapp%.com/api/webhooks/%d+/[%w_%-]+$"))
    then
        setStatus("Invalid Discord webhook URL")
        return
    end
    local send = type(request) == "function" and request
        or type(http_request) == "function" and http_request
        or type(http) == "table" and type(http.request) == "function" and http.request
    if type(send) ~= "function" then
        setStatus("HTTP request API unavailable")
        return
    end
    local ok, body = pcall(HttpService.JSONEncode, HttpService, {
        username = "ChopTree Market",
        allowed_mentions = {parse = {}},
        embeds = {{
            title = title,
            color = kind == "Sell" and 5763719 or kind == "List" and 3447003 or 15844367,
            fields = fields,
            timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        }},
    })
    if not ok then
        setStatus("Payload encoding failed")
        return
    end
    setStatus("Sending")
    -- Delivery is independent of market transactions; never retry an order here.
    task.spawn(function()
        local sent, response = pcall(send, {
            Url = url, Method = "POST",
            Headers = {["Content-Type"] = "application/json"},
            Body = body,
        })
        local status = sent and type(response) == "table"
            and tonumber(response.StatusCode or response.Status)
        setStatus(status and status >= 200 and status < 300
            and "Delivered" or "Delivery failed or unconfirmed")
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

-- Each leg uses Heartbeat. Short lateral detours avoid solid obstacles.
local function approach(target, radius, forestTravel)
    if typeof(target) ~= "Vector3" then return false end
    if M.Stopped or M.Paused then return false end
    local c, h, r = character()
    if not r then return false end
    if os.clock() < settleUntil then return false end
    if flat(r.Position - target).Magnitude <= radius then
        cancelTween()
        h:MoveTo(r.Position)
        return true
    end
    if tweenState and tweenState.character == c
        and (tweenState.target - target).Magnitude <= 3
    then
        return false
    end
    cancelTween()
    local origin = r.Position
    if not detourTarget or (target - detourTarget).Magnitude > 3 then
        detourTarget, detourOrigins = target, {}
    end
    local forward = flat(target - origin).Unit
    local targetLanding = target - forward * math.max(0, radius - 1)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {c}
    params.RespectCanCollide = true
    local clearance = math.max(3.2, h.HipHeight + r.Size.Y / 2 + 0.2)
    local function clearLanding(point)
        local hit = workspace:Raycast(point + Vector3.new(0, 2, 0), Vector3.new(0, -24, 0), params)
        if not hit then return nil end
        local landing = Vector3.new(point.X, hit.Position.Y + clearance, point.Z)
        local offset = landing - origin
        if offset.Magnitude < 0.1 then return nil end
        if workspace:Spherecast(origin, 0.8, offset, params) then return nil end
        return landing
    end
    local landing = clearLanding(targetLanding)
    if not landing then
        local sideways = Vector3.new(-forward.Z, 0, forward.X)
        landing = clearLanding(targetLanding + sideways * radius * 0.5)
            or clearLanding(targetLanding - sideways * radius * 0.5)
        local remaining = flat(target - origin).Magnitude
        for _, length in ipairs({40, 20, 10, 4}) do
            if landing then break end
            if length >= remaining then continue end
            local waypoint = origin + forward * length
            landing = clearLanding(waypoint)
                or clearLanding(waypoint + sideways * 6)
                or clearLanding(waypoint - sideways * 6)
            if landing then break end
        end
        if not landing then
            local score
            for _, direction in ipairs({sideways, -sideways, -forward,
                (sideways - forward).Unit, (-sideways - forward).Unit}) do
                for _, length in ipairs({8, 4, 2}) do
                    local candidate = clearLanding(origin + direction * length)
                    if not candidate then continue end
                    local repeated = false
                    for _, visited in ipairs(detourOrigins) do
                        if flat(candidate - visited).Magnitude < 1.5 then
                            repeated = true
                            break
                        end
                    end
                    local penalty = flat(candidate - target).Magnitude
                    if not repeated and (not score or penalty < score) then
                        landing, score = candidate, penalty
                    end
                end
            end
        end
        if landing then
            table.insert(detourOrigins, origin)
            if #detourOrigins > 8 then table.remove(detourOrigins, 1) end
        end
    else
        table.clear(detourOrigins)
    end
    if not landing then
        error(string.format("No clear tween leg for %s; from %s toward %s",
            M.Status, tostring(origin), tostring(target)))
    end
    local heading = flat(landing - origin).Unit
    h:MoveTo(origin)
    tweenState = {
        character = c, humanoid = h, root = r, autoRotate = h.AutoRotate,
        target = target, start = r.CFrame,
        goal = CFrame.lookAt(landing, landing + heading),
        forestTravel = forestTravel,
        elapsed = 0,
        duration = (landing - origin).Magnitude / OPTIONS.TweenSpeed,
    }
    h.AutoRotate = false
    movementConnection = RunService.Heartbeat:Connect(movementHeartbeat)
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
        return true
    end
end

local function promptPosition(prompt)
    local p = prompt and prompt.Parent
    if p and p:IsA("Attachment") then return p.WorldPosition end
    if p and p:IsA("BasePart") then return p.Position end
    if p and p:IsA("Model") then return p:GetPivot().Position end
end

local function interact(prompt, forestTravel)
    if not prompt or not prompt.Parent then return end
    local pos = promptPosition(prompt)
    local radius = math.min(5, math.max(1, prompt.MaxActivationDistance - 2))
    if pos and approach(pos, radius, forestTravel) and prompt.Enabled and cooldown("prompt", 1.5) then
        fireproximityprompt(prompt)
        log("Prompt: " .. prompt.Name .. " / " .. prompt.ActionText)
        return true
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
    if not plate or not plate:IsA("BasePart") then
        local sellShop = lobby and lobby:FindFirstChild("SellShop")
        local waypoint = sellShop and sellShop:GetAttribute("Pad")
        assert(typeof(waypoint) == "Vector3", "Lobby safe-zone waypoint unavailable")
        return waypoint, true -- temporary route; never claim at this point
    end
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
    return goal, false
end

local function claimCarriedFruit(root)
    if not carryRoute or carryRoute.character ~= player.Character then
        local target, fallback = safeZonePoint(root.Position)
        carryRoute = {
            character = player.Character,
            target = target,
            fallback = fallback,
            fruit = player:GetAttribute("CarriedFruit"),
        }
        log("Fruit route: grove -> lobby safe zone -> wait for inventory claim")
    end
    if carryRoute.fallback then
        local target, fallback = safeZonePoint(root.Position)
        carryRoute.target, carryRoute.fallback = target, fallback
    end
    if Zones.isLobby(root.Position) and not Zones.isPvP(root.Position) then
        -- Stop as soon as the boundary has been crossed; let the server
        -- perform the carry-to-inventory transition before any base travel.
        release()
        carryRoute.arrivedAt = carryRoute.arrivedAt or os.clock()
        if player:GetAttribute("CarriedFruit") == nil and findTool("Fruit") then
            log("Fruit claim confirmed in safe zone")
            recordDiagnostic("Fruit claim", "confirmed", carryRoute.fruit, 20)
            carryRoute = nil
            return "Fruit claimed; continuing tutorial"
        end
        if os.clock() - carryRoute.arrivedAt > OPTIONS.FruitClaimTimeout then
            recordDiagnostic("Fruit claim", "unconfirmed", carryRoute.fruit)
            M.Stop("Fruit was not claimed in safe zone; inspect before retrying")
            return M.Status
        end
        return "In safe zone; waiting for fruit inventory confirmation"
    end
    carryRoute.arrivedAt = nil
    if Guide.curtainClosed() then
        release()
        if player:GetAttribute("CarriedFruit") == nil then
            recordDiagnostic("Fruit claim", "unconfirmed", "Carry ended after forest closure", 30)
            carryRoute = nil
        end
        return "Waiting for forest to reopen before returning fruit"
    end
    approach(carryRoute.target, 2, true)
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
        if step == "Feed" and not OPTIONS.AutoFeedEggs then
            return "Tutorial: waiting for manual egg feeding"
        end
        local incubators = plot:FindFirstChild("Incubators")
        local incubator = incubators and incubators:FindFirstChild("Incubator1")
        if step == "Feed" and not equip(findTool("Fruit")) then return "Equipping fruit" end
        interact(incubator and incubator:FindFirstChild("EggPrompt", true))
        return step == "Feed" and "Feeding tutorial egg" or "Taking tutorial egg"
    elseif step == "PlaceEgg" or step == "PlacePet" then
        if step == "PlaceEgg" and not OPTIONS.AutoPlaceEggs then
            return "Tutorial: waiting for manual egg placement"
        end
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
    checkDiagnostics()
    if activeJob and activeJob.cancelled() then M.Stop("Job cancelled") end
    if STATE and not STATE.alive() then M.Stop("Reloaded") end
    if M.Stopped then return false end
    if M.reportTick then M.reportTick() end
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
local function checkedMarketRequest(remote, preflight, ...)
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
            if preflight and not preflight() then return {localHold = true} end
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

local function marketRequest(remote, ...)
    return checkedMarketRequest(remote, nil, ...)
end

-- BEGIN RESALE
local function resaleFunds(balance, cost, stretch)
    if type(balance) ~= "number" or not (balance >= 0 and balance < math.huge) then return false end
    local available = math.floor(balance) - OPTIONS.ResaleReserve
    return cost <= available and (not stretch or cost <= math.floor(available * OPTIONS.ResaleStretchShare))
end

local function resaleLimits(kind, tier, mutations, income)
    if kind == "Fruit" then
        if mutations < 1 then return end
        if tier == "Quantum Berry" then return 20, 150, mutations >= 2 end
        if tier == "Zero-G Melon" and mutations >= 2 then return 20, 120, false end
        if tier == "Plasma Lemon" then return mutations >= 2 and 20 or 15, 100, mutations >= 2 end
    elseif kind == "Pet" then
        local exceptional = (income or 0) >= OPTIONS.ResaleHighIncome
        if tier == "Cosmic" then return mutations > 0 and 50 or 30, mutations > 0 and 250 or 200, exceptional end
        if tier == "Celestial" and mutations >= 2 then return 20, 150, exceptional end
    elseif kind == "Egg" then
        if tier == "Quantum" then return 30, 250, true end
        if tier == "Orbit" then return 30, 100, true end
        if (tier == "Cyber" or tier == "Mecha") and mutations >= 2 then return 30, 150, mutations >= 4 end
    end
end

-- Compare only identical market keys (species, mutation set and giant size).
-- A disappearing group is not a sale. Use asking prices only as an estimate.
local function resaleQuote(series, now, kind, tier, mutations, price, balance, settings, income)
    local cap, ceiling, exceptional = resaleLimits(kind, tier, mutations, income)
    if not cap or price < math.max(10, settings.MinPrice) or price % 1 ~= 0 then return end
    local stretch = price > cap
    if stretch and (not exceptional or price > cap * OPTIONS.ResaleStretch) then return end
    local prices = {}
    for _, sample in ipairs(series) do
        if now - sample.at <= 300 then table.insert(prices, sample.price) end
    end
    if #prices < (stretch and 5 or 3) then return end
    table.sort(prices)
    local median = prices[math.ceil(#prices / 2)]
    if price * (stretch and 3 or 2) > median then return end
    local ask = math.min(ceiling, math.floor(median * 0.70), settings.MaxPrice.Points)
    local fee = math.max(1, math.ceil(ask * settings.ListFee))
    local margin = math.floor(ask * (1 - settings.Tax)) - fee - price
    if margin < OPTIONS.ResaleMinProfit or not resaleFunds(balance, price + fee, stretch) then return end
    return ask, fee, margin, median, stretch
end

local function chooseResale(rows, kind, tier, history, now, balance, settings, config, keys)
    local best
    for _, g in ipairs(rows) do
        local price = tonumber(g.Lowest)
        if g.Tier ~= tier or type(g.Key) ~= "string" or not price or not (price > 0 and price < math.huge)
            or (tonumber(g.Count) or 0) < 1 or (tonumber(g.Mine) or 0) > 0 then continue end
        local parsed = keys.parse(kind, g.Key)
        if not parsed then continue end
        local mutations = #config.mutationParts(parsed.Mutation)
        local id = kind .. "|" .. tier .. "|" .. g.Key
        local series = history[id] or {}
        history[id] = series
        local income = 0
        if kind == "Pet" then
            local ok, value = pcall(config.petIncome, tier, parsed.Mutation, parsed.Giant or 0, parsed.Species)
            if not ok or type(value) ~= "number" or not (value >= 0 and value < math.huge) then
                history[id] = nil
                continue
            end
            income = value
        end
        local ask, fee, margin, median, stretch = resaleQuote(series, now, kind, tier, mutations,
            price, balance, settings, income)
        -- Space observations to avoid counting an unchanged cached response repeatedly.
        if #series == 0 or now - series[#series].at >= 15 then
            table.insert(series, {price = price, at = now})
            if #series > 21 then table.remove(series, 1) end
        end
        if ask and (not best or mutations > best.mutations
            or mutations == best.mutations and (income > best.income
                or income == best.income and margin > best.margin)) then
            best = {kind = kind, tierName = tier, key = g.Key, price = price, ask = ask,
                fee = fee, margin = margin, median = median, mutations = mutations,
                mutation = parsed.Mutation, species = parsed.Species or tier,
                income = income, stretch = stretch}
        end
    end
    return best
end

local function resaleInventory(kind, keys)
    local bag, char = player:FindFirstChildOfClass("Backpack"), player.Character
    assert(bag and char and player:GetAttribute("InventoryReady") == true, "Inventory not ready")
    local result = {}
    for _, container in ipairs({bag, char}) do
        for _, tool in ipairs(container:GetChildren()) do
            if not tool:IsA("Tool") then continue end
            local fruit = kind == "Fruit"
            if fruit and (not tool:GetAttribute("Fruit") or tool:GetAttribute("Secured") ~= true
                or tool:GetAttribute("GiantEggId") ~= nil) then continue end
            local id = tool:GetAttribute(fruit and "Uid" or kind .. "Id")
            if id then
                assert(type(id) == "string" and id ~= "" and not result[id], "Ambiguous inventory ID")
                result[id] = {tier = tool:GetAttribute(fruit and "Fruit" or kind .. "Tier"),
                    key = keys.ofTool(kind, tool), tool = tool}
            end
        end
    end
    return result, char
end

local function newResaleItem(before, after, trade)
    local found
    for id, row in pairs(before) do
        local same = after[id]
        assert(same and same.key == row.key and same.tier == row.tier and same.tool == row.tool,
            "Inventory changed during trade")
    end
    for id, row in pairs(after) do
        if not before[id] then
            assert(not found, "Multiple deliveries; review inventory")
            if not row.tier or not row.key then return nil end
            assert(row.key == trade.key and row.tier == trade.tierName, "Unexpected delivery")
            found = id
        end
    end
    if found then return found, after[found].tool end
    return nil
end

local function resaleReports(stats, ledger, keys)
    local function field(name, value)
        return {name = name, value = tostring(value), inline = true}
    end
    local function coins(value)
        return value and tostring(value) .. " PCoins" or "Unknown"
    end
    local function balance()
        return tonumber(player:GetAttribute("TimePoints"))
    end
    local function itemFields(trade)
        return {
            field(trade.kind, trade.species), field("Tier", trade.tierName),
            field("Mutations", trade.mutation),
            field(trade.capital and "Capital" or "Maximum capital", coins(trade.capital or trade.price)),
            field("Listing fee", coins(trade.fee)),
        }
    end
    local function signature(kind, tier, key)
        return table.concat({kind, tier, key}, "|")
    end
    local function itemSignature(item)
        if type(item) ~= "table" or not item.Kind or not item.Tier then return end
        local ok, key = pcall(keys.item, item.Kind, item.Name, item.Mutation or "Normal", item.Giant or 0)
        if ok and key then return signature(item.Kind, item.Tier, key) end
    end
    local book = ledger.reports or {open = {}, seen = nil}
    ledger.reports = book
    local window
    local function reset(now)
        window = {start = now, balance = balance(), listed = 0, sold = 0, proceeds = 0,
            fees = 0, costs = 0, unknown = 0, unmatched = 0}
    end
    reset(os.clock())
    local report = {}
    function report.tick()
        local now = os.clock()
        if now - window.start < 600 then return end
        local current = balance()
        local profit = window.proceeds - window.costs - window.fees
        local fields = {
            field("Roblox username", player.Name),
            field("Listed / sold", window.listed .. " / " .. window.sold),
            field("Active listings", tostring(stats.active or "?") .. "/" .. stats.cap),
            field("Sale proceeds", coins(window.proceeds)),
            field("Capital on sold items", coins(window.costs)),
            field("Fees on sold items", coins(window.fees)),
            field(window.unknown > 0 and "Estimated net (maximum costs)" or "Net profit on sold items", coins(profit)),
            field("PCoin balance", coins(current)),
            field("Balance change (all activity)", coins(current and window.balance and current - window.balance)),
        }
        if window.unmatched > 0 then
            table.insert(fields, field("Other / unmatched sales excluded", window.unmatched))
        end
        reset(now)
        sendReport("Summary", "10-minute resale summary", fields)
    end
    function report.listed(trade, sale, snapshot)
        local key = signature(trade.kind, trade.tierName, trade.key)
        local record = {trade = trade, id = sale.listingId or sale.Id, since = tonumber(snapshot.now)}
        for _, listing in ipairs(snapshot.listings) do
            if itemSignature(listing.Item) == key and listing.Price == trade.ask then
                record.ambiguous = true
            end
        end
        table.insert(book.open, record)
        window.listed += 1
        local fields = itemFields(trade)
        table.insert(fields, field("Asking price", coins(trade.ask)))
        table.insert(fields, field("Projected profit after fee and tax allowance",
            coins(trade.margin + trade.price - (trade.capital or trade.price))))
        sendReport("List", "Listed on the market", fields)
    end
    local function sold(trade, amount)
        local cost = trade.capital or trade.price
        local net = amount - cost - trade.fee
        window.sold += 1
        window.costs += cost
        window.fees += trade.fee
        window.proceeds += amount
        if not trade.capital then window.unknown += 1 end
        stats.sales += 1
        local fields = itemFields(trade)
        table.insert(fields, field("Sale proceeds", coins(amount)))
        table.insert(fields, field(trade.capital and "Net profit" or "Estimated net (maximum cost)", coins(net)))
        sendReport("Sell", "Sale confirmed", fields)
    end
    function report.observe(snapshot)
        if type(snapshot.history) ~= "table" then return end
        local active = {}
        for _, listing in ipairs(snapshot.listings) do
            if listing.Id then active[listing.Id] = true end
            local key = itemSignature(listing.Item)
            for _, record in ipairs(book.open) do
                local t = record.trade
                if key == signature(t.kind, t.tierName, t.key) and listing.Price == t.ask
                    and listing.Currency == "Points" then
                    if record.id and record.id ~= listing.Id then record.ambiguous = true end
                    record.id = record.id or listing.Id
                    record.proceeds = listing.YouGet
                end
            end
        end
        -- History is a rolling snapshot. Count occurrences to handle identical
        -- records in one second without replaying them on the next refresh.
        local seen = {}
        for _, entry in ipairs(snapshot.history) do
            local key = itemSignature(entry)
            local at = tonumber(entry.At)
            if not key or not at then continue end
            local id = table.concat({key, tostring(entry.What), tostring(entry.At),
                tostring(entry.Currency), tostring(entry.Amount)}, "|")
            seen[id] = (seen[id] or 0) + 1
            if not book.seen or seen[id] <= (book.seen[id] or 0) then continue end
            local pending = ledger.pending
            if entry.What == "Bought" and entry.Currency == "Points" and pending
                and key == signature(pending.kind, pending.tierName, pending.key)
                and type(entry.Amount) == "number" and entry.Amount > 0 and entry.Amount <= pending.price then
                pending.capital = entry.Amount
            elseif entry.What == "Returned" then
                for i = #book.open, 1, -1 do
                    local record = book.open[i]
                    local t = record.trade
                    if key == signature(t.kind, t.tierName, t.key) and not active[record.id]
                        and (not record.since or at >= record.since) then
                        table.remove(book.open, i)
                    end
                end
            elseif entry.What == "Sold" and entry.Currency == "Points" and type(entry.Amount) == "number" then
                local match
                for i, record in ipairs(book.open) do
                    local t = record.trade
                    if key == signature(t.kind, t.tierName, t.key) and not record.ambiguous
                        and (not record.since or at >= record.since)
                        and entry.Amount == (record.proceeds or t.ask) then
                        if match then match = nil; break end
                        match = i
                    end
                end
                if match then
                    local record = table.remove(book.open, match)
                    sold(record.trade, entry.Amount)
                else
                    window.unmatched += 1
                end
            end
        end
        book.seen = seen
        -- An expired/cancelled listing is never booked as income. Allow time
        -- for a delayed history update, then discard its unmatched cost.
        for i = #book.open, 1, -1 do
            local record = book.open[i]
            if record.id and active[record.id] then
                record.missing = nil
            else
                record.missing = record.missing or os.clock()
                if os.clock() - record.missing >= 120 then table.remove(book.open, i) end
            end
        end
    end
    return report
end

local function runResale()
    release()
    M.Phase = "Resale"
    local settings = Config.Market
    local cap = settings.MaxListings
    assert(settings.CashOff == true and type(cap) == "number" and cap > 0
        and settings.ListFee > 0 and settings.Tax >= 0, "Cannot verify PCoin market rules")
    local remote = RS.EggGame.Remotes.Market
    local config, keys = require(RS.EggGame.Config), require(RS.Shared.MarketKey)
    local account = tostring(player.UserId)
    shared.ChopTreeMarketLedgers = shared.ChopTreeMarketLedgers or {}
    local ledgers = shared.ChopTreeMarketLedgers
    local ledger = ledgers[account] or {buys = 0, expectedOwned = 0}
    ledgers[account] = ledger
    assert(not ledger.pending and not ledger.salePending, "Unresolved transaction; check market and inventory")
    local stats = {cap = cap, bought = 0, listed = 0, requests = 0, sales = 0}
    M.ResaleStats = stats
    local reports = resaleReports(stats, ledger, keys)
    M.reportTick = reports.tick
    local history, cursor, nextMine, mine = {}, 0, 0, nil
    local rotation = {"Orbit", "Cosmic", "Quantum Berry", "Quantum", "Plasma Lemon",
        "Orbit", "Cosmic", "Cyber", "Celestial", "Mecha", "Zero-G Melon"}
    local kinds = {Cosmic = "Pet", Celestial = "Pet", ["Plasma Lemon"] = "Fruit",
        ["Quantum Berry"] = "Fruit", ["Zero-G Melon"] = "Fruit"}
    local function requestMarket(...)
        stats.requests += 1
        return marketRequest(remote, ...)
    end
    local function refresh()
        local r = requestMarket("mine", true)
        if not r or r.ok ~= true or type(r.listings) ~= "table" or r.pending
            or (tonumber(r.buying) or 0) > 0 then return nil end
        stats.active = #r.listings
        reports.observe(r)
        nextMine = os.clock() + 12
        return r
    end
    local function currentBalance()
        local balance = tonumber(player:GetAttribute("TimePoints"))
        stats.balance = balance and balance >= 0 and balance < math.huge and math.floor(balance) or 0
        stats.spendable = math.max(0, stats.balance - OPTIONS.ResaleReserve)
        return stats.balance
    end
    local function nearMarket()
        local lobby = workspace:FindFirstChild("Lobby")
        local spot = lobby and lobby:FindFirstChild("MarketSpot", true)
        if spot and spot:IsA("BasePart") and approach(spot.Position, 6) then return true end
        M.Status = "Moving to market"
        return false
    end
    local function executeTrade(trade)
        mine = refresh()
        if not mine or stats.active >= cap or M.Stopped then return end
        local function canBuy()
            return not M.Stopped and not M.Paused
                and resaleFunds(currentBalance(), trade.price + trade.fee, trade.stretch)
        end
        if not canBuy() then return end
        local before, char = resaleInventory(trade.kind, keys)
        local pen = player:GetAttribute("PenPets")
        local function delivery()
            local after, current = resaleInventory(trade.kind, keys)
            assert(char == current and (trade.kind ~= "Pet" or pen == player:GetAttribute("PenPets")),
                "Character or pen changed; review delivery")
            return newResaleItem(before, after, trade)
        end
        ledger.pending = trade
        trade.stage = "Buying"
        M.Status = "Buying " .. trade.species .. " for " .. trade.price .. " PCoins"
        stats.requests += 1
        local reply = checkedMarketRequest(remote, canBuy, "buyCheapest", trade.kind, "Points",
            trade.tierName, trade.key, trade.price)
        if reply and reply.localHold then
            ledger.pending = nil
            M.Status = "Balance changed; skipped purchase"
            return
        end
        local code = reply and (reply.code or reply.why)
        stats.lastBuyCode = code
        if code == "Gone" or code == "Later" or code == "PriceUp" or code == "Refunded"
            or code == "Far" and reply.ok == false then
            ledger.pending = nil
            if code == "Far" then M.MarketNeedsProximity = true end
            return
        end
        assert(code == "Bought", "Buy unresolved (" .. tostring(code) .. "); check inventory/inbox")
        stats.bought += 1
        trade.stage = "Awaiting delivery"
        local deadline = os.clock() + OPTIONS.PetReplicationTimeout
        local received
        repeat
            if not marketWait(0.3) then return end
            trade.id, received = delivery()
        until trade.id or os.clock() >= deadline
        assert(trade.id, "Delivery unresolved; check inventory")
        -- A manual listing may have taken the last slot during purchase.
        while not M.Stopped do
            if not marketWait(2.1) then return end
            if M.MarketNeedsProximity and not nearMarket() then continue end
            mine = refresh()
            if not mine or stats.active >= cap then
                M.Status = "Holding purchased item until a listing slot is verified"
                if not marketWait(10) then return end
                continue
            end
            local function canList()
                local id, tool = delivery()
                assert(id == trade.id and tool == received, "Purchased item changed; check inventory")
                return not M.Stopped and not M.Paused and resaleFunds(currentBalance(), trade.fee, false)
            end
            if not canList() then
                M.Status = "Holding purchase until the listing fee and reserve are covered"
                if not marketWait(10) then return end
                continue
            end
            trade.stage = "Listing"
            M.Status = "Listing " .. trade.species .. " for " .. trade.ask .. " PCoins"
            stats.requests += 1
            local handle = trade.kind == "Fruit" and received or trade.id
            local sale = checkedMarketRequest(remote, canList, "sell", handle, trade.kind, "Points", trade.ask)
            if sale and sale.localHold then continue end
            stats.lastListCode = sale and sale.code
            if sale and sale.ok == false then
                if sale.code == "Far" and not M.MarketNeedsProximity then
                    M.MarketNeedsProximity = true
                    continue
                elseif sale.code == "Full" then
                    if not marketWait(10) then return end
                    continue
                end
            end
            assert(sale and sale.code == "Listed", "Listing unresolved (" .. tostring(stats.lastListCode)
                .. "); check My Listings before restarting")
            stats.listed += 1
            stats.lastListed = trade
            trade.stage = "Listed"
            ledger.pending = nil
            reports.listed(trade, sale, mine)
            mine = nil
            -- Recheck the server's active count before considering another order.
            marketWait(3)
            return
        end
    end
    while marketWait(0.2) do
        if player:GetAttribute("InventoryReady") ~= true or not player.Character then
            M.Status = "Waiting for inventory"
            continue
        end
        if M.MarketNeedsProximity and not nearMarket() then continue end
        if not mine or os.clock() >= nextMine then mine = refresh() end
        if not mine or stats.active >= cap or currentBalance() < 11 + OPTIONS.ResaleReserve then
            M.Status = not mine and "Waiting for confirmed market inventory"
                or stats.active >= cap and "Listings full; watching for a free slot"
                or "Waiting for PCoins"
            if not marketWait(12) then break end
            continue
        end
        cursor = cursor % #rotation + 1
        local tier = rotation[cursor]
        local kind = kinds[tier] or "Egg"
        if kind == "Fruit" and not OPTIONS.MarketFruit or kind == "Egg" and not OPTIONS.MarketEggs then
            continue
        end
        M.Status = "Checking " .. tier .. " resale prices"
        local answer = requestMarket("groups", kind, "Points", tier, true)
        if answer and answer.ok and type(answer.groups) == "table" then
            local now = os.clock()
            local trade = chooseResale(answer.groups, kind, tier, history, now, currentBalance(),
                settings, config, keys)
            if trade then executeTrade(trade) end
            if cursor == #rotation then
                for id, series in pairs(history) do
                    if now - series[#series].at > 300 then history[id] = nil end
                end
            end
        end
        if not marketWait(math.max(2.1, settings.ReadEvery + 0.1)) then break end
    end
end
-- END RESALE

local function runMarket(maxSeconds)
    M.Phase = "Market"
    recordDiagnostic("Phase", "started", "Market")
    M.Status = "Starting market phase"
    release()
    local passStarted = os.clock()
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
        stock = {Egg = 0, Fruit = 0},
    }
    local minPrice = math.max(OPTIONS.MinPetPrice, tonumber(settings.MinPrice) or 10)
    assert(minPrice <= OPTIONS.MaxPetPrice, "Market minimum exceeds budget")
    shared.ChopTreeMarketLedgers = shared.ChopTreeMarketLedgers or {}
    local userKey = tostring(player.UserId)
    local ledger = shared.ChopTreeMarketLedgers[userKey]
    local function snapshot(forceRefresh)
        local counts = petCounts(forceRefresh)
        M.EquippedPets, M.OwnedPets = counts.equipped, counts.owned
        return counts
    end
    M.Status = "Waiting for inventory readiness"
    local readyDeadline = os.clock() + 30
    while player:GetAttribute("InventoryReady") ~= true
        or type(player:GetAttribute("PenPets")) ~= "string"
        or (tonumber(player:GetAttribute("PenLimit")) or 0) < 1
    do
        assert(os.clock() < readyDeadline, "Inventory readiness timed out")
        if not marketWait(0.2) then return false end
    end
    local target = math.min(OPTIONS.PetTarget, tonumber(player:GetAttribute("PenLimit")))
    M.MarketStats.target = target
    local initial = snapshot()
    if not ledger then
        ledger = {expectedOwned = initial.owned, buys = 0}
        shared.ChopTreeMarketLedgers[userKey] = ledger
    end
    if ledger.salePending and not ledger.pending then
        local sale = ledger.salePending
        if initial.owned == sale.beforeOwned - 1 then
            ledger.expectedOwned = initial.owned
            ledger.replicationSince = nil
            ledger.salePending = nil
        end
    end
    if not ledger.pending and not ledger.salePending and ledger.buys == 0
        and initial.owned < ledger.expectedOwned
    then
        -- No market purchase has ever been sent by this ledger; the drop
        -- cannot be an unresolved purchase replication.
        ledger.expectedOwned = initial.owned
        ledger.replicationSince = nil
    end
    -- An uncertain purchase is never retried automatically, even on reload.
    if ledger.pending and not ledger.pending.kind and ledger.pending.resultCode == "Refunded" then
        assert(initial.owned == ledger.pending.beforeOwned,
            "Refunded transaction inventory differs; review before restarting")
        ledger.pending = nil
        ledger.expectedOwned = initial.owned
        log("Confirmed refunded transaction recovered; no pet was added")
    end
    assert(not ledger.pending, "An earlier purchase is unresolved; review inventory/inbox before restarting")
    local function equipAvailable(counts)
        local equipTarget = math.min(target, counts.owned)
        if counts.equipped >= equipTarget then return true end
        if not marketWait(0.01) then return false end
        M.Status = "Equipping owned pets; waiting for PenPets confirmation"
        equipRemote:FireServer() -- verified PenMenu call, no arguments
        local elapsed = 0
        while elapsed < OPTIONS.PetReplicationTimeout do
            if not marketWait(0.25) then return false end
            elapsed += 0.25
            if snapshot().equipped >= equipTarget then
                recordDiagnostic("Equip Best", "confirmed", "Market equip count reached " .. equipTarget)
                return true
            end
        end
        error("Equip Best was sent but the equipped-pet count was not confirmed")
    end
    local retryAfter = {}
    local function countMatchingStock(kind, tier, key)
        local count = 0
        local tierAttribute = kind == "Egg" and "EggTier" or "Fruit"
        for _, container in ipairs({player:FindFirstChildOfClass("Backpack") or player,
            player.Character or player}) do
            for _, tool in ipairs(container:GetChildren()) do
                if tool:IsA("Tool") and tool:GetAttribute(tierAttribute) == tier
                    and keyParser.ofTool(kind, tool) == key
                then count += 1 end
            end
        end
        return count
    end
    local function buyStock(kind, tiers, minimumPrice, maximumPrice)
        local isEgg = kind == "Egg"
        local balance = tonumber(player:GetAttribute("TimePoints")) or 0
        if balance < minimumPrice then return "done" end
        for _, tier in ipairs(tiers) do
            if maxSeconds and os.clock() - passStarted >= maxSeconds then return "done" end
            M.Status = "Scanning market for " .. tier
            local answer = marketRequest(remote, "groups", kind, "Points", tier, true)
            if not answer or answer.ok ~= true or type(answer.groups) ~= "table" then
                local code = answer and (answer.code or answer.why) or "transport/timeout"
                recordDiagnostic("Market " .. kind .. " read", "unconfirmed", tier .. ": " .. tostring(code), 30)
                -- Do not buy a lower egg while a higher tier could not be checked.
                return "done"
            end
            local minimumMutations = isEgg and MARKET_EGG_MUTATIONS[tier] or 1
            local eligible = {}
            for _, group in ipairs(answer.groups) do
                local price, key = tonumber(group.Lowest), group.Key
                local quantity = (tonumber(group.Count) or 0) - (tonumber(group.Mine) or 0)
                if group.Tier ~= tier or type(key) ~= "string" or quantity <= 0 or not price
                    or not (price >= minimumPrice and price <= maximumPrice and price <= balance)
                    or (retryAfter[kind .. "|" .. tier .. "|" .. key] or 0) > os.clock()
                then continue end
                local ok, parsed = pcall(keyParser.parse, kind, key)
                if not ok or type(parsed) ~= "table" or type(parsed.Mutation) ~= "string" then continue end
                local count = #gameConfig.mutationParts(parsed.Mutation)
                if count < minimumMutations then continue end
                table.insert(eligible, {key = key, price = price, species = tier,
                    mutation = parsed.Mutation, count = count, available = quantity})
            end
            table.sort(eligible, function(a, b)
                if minimumMutations > 0 and a.count ~= b.count then return a.count > b.count end
                if a.available ~= b.available then return a.available > b.available end
                if a.price ~= b.price then return a.price < b.price end
                return a.key < b.key
            end)
            for index, candidate in ipairs(eligible) do
                if index > maxAttempts or (maxSeconds and os.clock() - passStarted >= maxSeconds) then break end
                if not marketWait(0) then return "stop" end
                if (tonumber(player:GetAttribute("TimePoints")) or 0) < candidate.price then continue end
                local before = countMatchingStock(kind, tier, candidate.key)
                M.Status = "Buying " .. tier .. " for " .. candidate.price .. " PCoins"
                ledger.pending = {kind = kind, key = candidate.key, price = candidate.price}
                local reply = marketRequest(remote, "buyCheapest", kind, "Points", tier,
                    candidate.key, candidate.price)
                if not reply then error(kind .. " purchase response uncertain; review inventory/inbox") end
                local code = tostring(reply.code or reply.why)
                if code == "Bought" or code == "Inbox" then
                    recordDiagnostic("Market " .. kind .. " buy", "confirmed",
                        string.format("%s: %s (%s), %g PCoins", code, tier, candidate.mutation, candidate.price))
                    M.MarketStats.stock[kind] += 1
                    if code == "Inbox" then error(kind .. " purchase is in inbox; review before buying again") end
                    local untilAt = os.clock() + OPTIONS.PetReplicationTimeout
                    while os.clock() < untilAt do
                        if countMatchingStock(kind, tier, candidate.key) > before then
                            ledger.pending = nil
                            return "done"
                        end
                        if not marketWait(0.25) then return "stop" end
                    end
                    error(kind .. " purchase confirmed but inventory did not replicate; review before buying again")
                elseif code == "Far" and reply.ok == false then
                    ledger.pending = nil
                    if M.MarketNeedsProximity then return "done" end
                    M.MarketNeedsProximity = true
                    return "travel"
                elseif code == "Gone" or code == "PriceUp" or code == "Refunded" or code == "Later" then
                    ledger.pending = nil
                    retryAfter[kind .. "|" .. tier .. "|" .. candidate.key] =
                        os.clock() + (code == "Refunded" and 30 or 6.5)
                    recordDiagnostic("Market " .. kind .. " buy", "rejected", tier .. ": " .. code, 30)
                    if code == "Later" then return "done" end
                else
                    error("Unrecognized " .. kind .. " purchase response: " .. code .. "; review before retrying")
                end
            end
        end
        recordDiagnostic("Market " .. kind .. " buy", "waiting", "No eligible purchase confirmed", 30)
        return "done"
    end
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
    log(string.format("Market enabled: all rarities >=%gT/s; availability-first; 10-20 PCoins; target %d",
        OPTIONS.MinPetIncome / 1e12, target))
    log("Rarity scan order: " .. table.concat(tierOrder, ", "))
    local nextStockScan = {Egg = 0, Fruit = 0}
    while marketCheckpoint() do
        if maxSeconds and os.clock() - passStarted >= maxSeconds then
            release()
            local targetReached = snapshot().equipped >= target
            M.Status = "Market pass finished; resuming farming"
            recordDiagnostic("Market", targetReached and "confirmed" or "waiting", M.Status)
            return targetReached
        end
        if not marketWait(0.01) then return false end
        local counts = snapshot()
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
        if counts.equipped < target and counts.owned > counts.equipped then
            if not equipAvailable(counts) then return false end
            continue
        end
        if M.MarketNeedsProximity then
            local lobby = workspace:FindFirstChild("Lobby")
            local spot = lobby and lobby:FindFirstChild("MarketSpot", true)
            local sellShop = lobby and lobby:FindFirstChild("SellShop")
            local waypoint = sellShop and sellShop:GetAttribute("Pad")
            local radius = math.clamp((tonumber(settings.PromptDistance) or 18) - 3, 1, 8)
            if not spot or not spot:IsA("BasePart") then
                if typeof(waypoint) == "Vector3" then approach(waypoint, 8) end
                M.Status = "Heading to lobby for MarketSpot to stream in"
                if not marketWait(0.2) then return false end
                continue
            end
            if not approach(spot.Position, radius) then
                M.Status = "Moving to market"
                if not marketWait(0.2) then return false end
                continue
            end
        end
        if OPTIONS.MarketEggs and os.clock() >= nextStockScan.Egg then
            local result = buyStock("Egg", MARKET_EGG_TIERS,
                math.max(OPTIONS.MinEggPrice, tonumber(settings.MinPrice) or 10), OPTIONS.MaxEggPrice)
            if result == "stop" then return false end
            if result == "travel" then continue end
            nextStockScan.Egg = maxSeconds and os.clock() + readEvery or math.huge
        end
        if OPTIONS.MarketFruit and os.clock() >= nextStockScan.Fruit then
            local result = buyStock("Fruit", {MARKET_FRUIT}, OPTIONS.QuantumBerryPrice, OPTIONS.QuantumBerryPrice)
            if result == "stop" then return false end
            if result == "travel" then continue end
            nextStockScan.Fruit = maxSeconds and os.clock() + readEvery or math.huge
        end
        counts = snapshot(true)
        if counts.equipped >= target then
            if not maxSeconds or not (OPTIONS.MarketEggs or OPTIONS.MarketFruit)
                or (tonumber(player:GetAttribute("TimePoints")) or 0)
                    < math.min(OPTIONS.MinEggPrice, OPTIONS.QuantumBerryPrice)
            then
                recordDiagnostic("Market", "confirmed", "Equipped target reached: " .. target)
                return true
            end
            local nextScan = math.min(OPTIONS.MarketEggs and nextStockScan.Egg or math.huge,
                OPTIONS.MarketFruit and nextStockScan.Fruit or math.huge)
            if not marketWait(math.max(0.1, nextScan - os.clock())) then return false end
            continue
        end
        if counts.owned >= target or counts.owned > counts.equipped then continue end
        if (tonumber(player:GetAttribute("TimePoints")) or 0) < minPrice then
            M.Status = "Waiting for PCoins; no purchases affordable"
            if not marketWait(10) then return false end
            continue
        end
        local travelRequired = false
        for _, tierName in ipairs(tierOrder) do
            -- Each tier respects its own read interval. Do not add another
            -- full read delay between seeing a listing and attempting to buy.
            if not marketWait(math.max(0, nextReadAt[tierName] - os.clock())) then return false end
            counts = snapshot()
            if counts.equipped >= target or counts.owned >= target then break end
            local response = marketRequest(remote, "groups", "Pet", "Points", tierName, true)
            nextReadAt[tierName] = os.clock() + readEvery
            if M.Stopped then return false end
            if not response or response.ok ~= true then
                local reason = response and tostring(response.code) or "transport/timeout"
                M.Status = "Market read unavailable: " .. reason
                M.MarketStats.lastReadError = reason
                recordDiagnostic("Market read", "unconfirmed", reason, 30)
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
                if counts.owned >= target or counts.equipped >= target then break end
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
                local code = tostring(bought.code or bought.why)
                ledger.lastCode = code
                ledger.pending.resultCode = code
                M.MarketStats.lastBuyCode = code
                log("BUY result: " .. code .. " / " .. candidate.species)
                if code == "Bought" or code == "Inbox" then
                    recordDiagnostic("Market buy", "confirmed", string.format("%s: %s, %gT/s, %g PCoins",
                        code, candidate.species, candidate.income / 1e12, candidate.price))
                    ledger.expectedOwned = math.max(ledger.expectedOwned, counts.owned) + 1
                    ledger.buys += 1
                    ledger.pending = nil
                    M.MarketStats.bought += 1
                    log("Server confirmed " .. code .. ": " .. candidate.species
                        .. " for " .. candidate.price .. " PCoins")
                    if code == "Inbox" then
                        ledger.pending = {inbox = true, key = candidate.key}
                        error("Purchased pet went to inbox; no more purchases until it is reviewed")
                    end
                    ledger.replicationSince = os.clock()
                    break
                elseif code == "Refunded" then
                    recordDiagnostic("Market buy", "refunded", code, 30)
                    -- The native MarketShop/MarketMenu folds the listing
                    -- without granting a pet for this terminal response.
                    ledger.pending = nil
                    M.MarketStats.refunded += 1
                    retryAfter[candidate.retryKey] = os.clock() + 30
                    M.Status = "Purchase refunded; checking other qualifying pets"
                elseif code == "Far" and bought.ok == false then
                    recordDiagnostic("Market buy", "blocked", "Far; use MarketSpot", 30)
                    ledger.pending = nil
                    if M.MarketNeedsProximity then
                        M.Status = "Market still reports Far after travel"
                        return false
                    end
                    M.MarketNeedsProximity = true
                    travelRequired = true
                    M.Status = "Market requires proximity; refreshing listings after travel"
                    break
                elseif code == "Gone" or code == "PriceUp" or code == "Later" then
                    recordDiagnostic("Market buy", "rejected", code, 30)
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
            if ledger.replicationSince or travelRequired then break end
        end
    end
    return false
end

-- The routine below does not assume that a remote call bypasses server distance
-- checks. Tree swings, fruit pickup, incubator prompts, and placement all
-- travel to the physical object. Optional remote-only maintenance is bounded.
local function runRoutine()
    M.Phase = "Training"
    recordDiagnostic("Phase", "started", "Training")
    local lastMarketPass = os.clock()
    local nextMutationCheckAt = 0
    local nextMaintenance = 0
    local eggWindowStarted
    local lastFedSlot = 0
    local observedStatus, statusSince
    local lastTrainingForce, lastTrainingSample
    local activeTree
    local activeTreeHealth
    local activeTreeDeadline
    local observedTreeDamage, observedDamageForce
    local lastFelledPosition, lastFelledFruit, fruitDropWaitUntil
    local wheelBusy = false
    local wheelAttempt = 0
    local purchaseBusy = false
    local weakSalePending
    local unreachableTrees = setmetatable({}, {__mode = "k"})
    local unreachableFruit = setmetatable({}, {__mode = "k"})
    local fruitTarget, fruitDeadline
    local gameConfig = require(RS.EggGame.Config)
    local fruitZones = {}
    for zone, data in ipairs(Trees.Zones) do
        if data.Fruit then fruitZones[data.Fruit] = zone end
    end
    local function eligibleZone()
        local force = tonumber(player:GetAttribute("Force")) or 0
        local best = 0
        for zone = 1, #Trees.Zones do
            if force >= (Trees.recommendedForce(zone) or math.huge) then
                best = zone
            end
        end
        return best
    end
    local function mutated(value)
        return type(value) == "string" and #gameConfig.mutationParts(value) > 0
    end
    local function mutationReturnTime(position)
        local ok, point = pcall(safeZonePoint, position)
        return ok and flat(position - point).Magnitude / OPTIONS.TweenSpeed or math.huge
    end
    local function mutationOpportunity(root)
        if Guide.curtainClosed() or Guide.curtainClosesIn() <= 3 then return false end
        local best = eligibleZone()
        local left = Guide.curtainClosesIn()
        for _, tree in ipairs(CS:GetTagged("FruitTree")) do
            local zone = tree:GetAttribute("Zone")
            if tree:IsA("Model") and type(zone) == "number" and zone <= best
                and tree:GetAttribute("State") == "Standing"
                and mutated(tree:GetAttribute("Mutation"))
                and (tree:GetAttribute("OnlyFor") == nil
                    or tree:GetAttribute("OnlyFor") == player.UserId)
                and (unreachableTrees[tree] or 0) <= os.clock()
            then
                local position = tree:GetPivot().Position
                local health = tonumber(tree:GetAttribute("Health")) or Trees.Zones[zone].Health
                local damage = observedTreeDamage and observedDamageForce == tonumber(player:GetAttribute("Force"))
                    and observedTreeDamage or math.max(1, tonumber(player:GetAttribute("Force")) or 1)
                local time = flat(root.Position - position).Magnitude / OPTIONS.TweenSpeed
                    + mutationReturnTime(position)
                    + math.max(1, math.ceil(health / damage)) * math.max(0.45, Trees.HitCooldown + 0.08) + 10
                if time < left then return true end
            end
        end
        local folder = workspace:FindFirstChild("GroundFruits")
        for _, fruit in ipairs(folder and folder:GetChildren() or {}) do
            local zone = fruitZones[fruit:GetAttribute("Fruit")]
            if fruit:IsA("Model") and zone and zone <= best
                and mutated(fruit:GetAttribute("Mutation"))
                and (fruit:GetAttribute("OnlyFor") == nil
                    or fruit:GetAttribute("OnlyFor") == player.UserId)
                and (unreachableFruit[fruit] or 0) <= os.clock()
            then
                local prompt = fruit:FindFirstChildWhichIsA("ProximityPrompt", true)
                local position = prompt and prompt.Enabled and promptPosition(prompt)
                if position then
                    if flat(root.Position - position).Magnitude / OPTIONS.TweenSpeed
                        + mutationReturnTime(position) + 8 < left
                    then return true end
                end
            end
        end
        return false
    end
    local trainPop = RS.EggGame.Remotes:FindFirstChild("TrainPop")
    if trainPop and trainPop:IsA("RemoteEvent") then
        local recent = {}
        local stats = {requested = 0, skippedOffers = 0, gainEvents = 0}
        M.TrainPopStats = stats
        table.insert(connections, trainPop.OnClientEvent:Connect(function(action, id, multiplier, offer)
            if not OPTIONS.AutoFreeTrainPops or M.Stopped or M.Paused
                or M.Phase ~= "Training" or player:GetAttribute("Training") ~= true
                or (activeJob and activeJob.cancelled()) or (STATE and not STATE.alive())
            then return end
            if action == "Gain" then
                stats.gainEvents += 1
                return
            end
            if action ~= "Show" then return end
            -- Unknown offer keys are skipped too. Never invoke the paid
            -- button handler or any MarketplaceService purchase method.
            if offer ~= nil then
                stats.skippedOffers += 1
                return
            end
            if type(id) ~= "number" or id % 1 ~= 0
                or type(multiplier) ~= "number" or not (multiplier > 0 and multiplier < math.huge)
            then return end
            local now = os.clock()
            for seenId, expires in pairs(recent) do
                if expires <= now then recent[seenId] = nil end
            end
            if recent[id] then return end
            recent[id] = now + 60
            stats.requested += 1
            trainPop:FireServer(id)
        end))
    end
    local axeNeedsShop = false
    local function shopMaintenance(plot, root)
        local gameConfig = require(RS.EggGame.Config)
        local points = tonumber(player:GetAttribute("TimePoints")) or 0
        local remotes = RS.EggGame.Remotes
        local level = tonumber(player:GetAttribute("AxeLevel"))
        local nextAxe = level and gameConfig.Axes.List[level + 1]
        if OPTIONS.AutoBronzeAxe and level and level < 2 and nextAxe
            and nextAxe.Key == (level == 0 and "Lumberjack" or "Bronze")
            and points >= nextAxe.Price
            and (not purchaseBusy and os.clock() - (lastAction["bronze-axe"] or -math.huge) >= 30)
        then
            if axeNeedsShop then
                local lobby = workspace:FindFirstChild("Lobby")
                local shop = lobby and lobby:FindFirstChild("AxeShop")
                local pad = shop and shop:GetAttribute("Pad")
                if typeof(pad) ~= "Vector3" then return false end
                if not approach(pad, 5) then
                    M.Status = "Moving to AxeShop for " .. nextAxe.Name
                    return true
                end
            end
            cooldown("bronze-axe", 30)
            purchaseBusy = true
            task.spawn(function()
                local ok, result, reason = pcall(function()
                    return remotes.AxeShop:InvokeServer("Buy", level + 1)
                end)
                local code = type(result) == "table" and (result.code or result.why)
                    or reason or result
                M.LastRoutinePurchase = if ok then code else "Request failed"
                if ok and result == true then
                    watchDiagnostic("Axe purchase", nextAxe.Name, function()
                        return (tonumber(player:GetAttribute("AxeLevel")) or 0) > level
                    end)
                else
                    recordDiagnostic("Axe purchase", "unconfirmed", code or M.LastRoutinePurchase, 30)
                end
                if ok and code == "Far" and not axeNeedsShop then
                    axeNeedsShop = true
                    lastAction["bronze-axe"] = nil
                end
                purchaseBusy = false
            end)
        end
        if M.Phase == "Training" and OPTIONS.AutoGardenUnlock and not purchaseBusy
            and RS.EggGame:GetAttribute("GardenOn") == true
            and player:GetAttribute("GardenUnlocked") == false
            and os.clock() - (lastAction["garden-unlock"] or -math.huge) >= 60
        then
            local base = plot:FindFirstChild("Base")
            local garden = base and base:FindFirstChild("Garden")
            local sign = garden and garden:FindFirstChild("SignSpeed")
            local board = sign and sign:FindFirstChild("Board")
            local price = sign and sign:GetAttribute("Price")
            if sign and board and board:IsA("BasePart") and sign:GetAttribute("Unlock") == true
                and sign:GetAttribute("OwnerUserId") == player.UserId
                and sign:GetAttribute("Locked") ~= true and type(price) == "number"
                and price >= 0 and points >= price
            then
                M.Status = "Visiting own garden unlock sign"
                if not approach(board.Position, 8) then return true end
                cooldown("garden-unlock", 60)
                purchaseBusy = true
                M.GardenHoldActive = true
                task.spawn(function()
                    local ok, result = pcall(function()
                        local nextLevel = (tonumber(sign:GetAttribute("Level")) or 0) + 1
                        remotes.Garden:InvokeServer("HoldBegin", "Unlock", nextLevel)
                        task.wait(1.1)
                        local _, _, liveRoot = character()
                        if M.Stopped or M.Paused or liveRoot ~= root or not board.Parent
                            or flat(root.Position - board.Position).Magnitude > 10
                            or player:GetAttribute("GardenUnlocked") ~= false
                            or (tonumber(player:GetAttribute("TimePoints")) or 0) < price
                        then return "Unlock cancelled before purchase" end
                        watchAttribute("Garden unlock", player, "GardenUnlocked", "PCoins unlock at sign")
                        return remotes.Garden:InvokeServer("Unlock", sign:GetAttribute("Kind"), nextLevel)
                    end)
                    M.LastGardenResult = if ok then result else tostring(result)
                    if not ok or result == false or type(result) == "string" then
                        recordDiagnostic("Garden reply", "unconfirmed", M.LastGardenResult, 30)
                    end
                    M.GardenHoldActive = false
                    purchaseBusy = false
                end)
                return true
            end
        end
        if M.GardenHoldActive then return true end
        if M.Phase == "Training" and OPTIONS.AutoCashUpgrades then
            local wallet = player:FindFirstChild("Wallet")
            local cash = wallet and wallet:FindFirstChild("Cash")
            local incubators = plot:FindFirstChild("Incubators")
            if cash and incubators then
                for slotNumber = 2, #gameConfig.IncubatorPrices do
                    local slot = incubators:FindFirstChild("Incubator" .. slotNumber)
                    if slot and slot:GetAttribute("Locked") == true then
                        local unlock = slot:FindFirstChild("UpgradeSign" .. slotNumber)
                        local board = unlock and unlock:FindFirstChild("Board")
                        local price = unlock and unlock:GetAttribute("Price")
                        local key = "unlock-incubator-" .. slotNumber
                        if unlock and board and board:IsA("BasePart")
                            and unlock:GetAttribute("Locked") == true
                            and unlock:GetAttribute("OwnerUserId") == player.UserId
                            and unlock:GetAttribute("Slot") == slotNumber
                            and type(price) == "number" and price >= 0 and price <= cash.Value
                            and os.clock() - (lastAction[key] or -math.huge) >= 20
                        then
                            M.Status = "Unlocking incubator " .. slotNumber .. " with cash"
                            if approach(board.Position, 5) and cooldown(key, 20) then
                                watchDiagnostic("Incubator unlock " .. slotNumber, "Cash unlock at sign", function()
                                    local liveSlot = incubators:FindFirstChild("Incubator" .. slotNumber)
                                    return liveSlot ~= nil and liveSlot:GetAttribute("Locked") ~= true
                                end)
                                remotes.UpgradeIncubator:FireServer(slotNumber)
                            end
                            return true
                        end
                        break -- unlock slots in the order the game exposes them
                    end
                end
            end
            local _, sign = Guide.training(plot)
            local board = sign and sign:FindFirstChild("Board")
            local price = sign and sign:GetAttribute("Price")
            if board and board:IsA("BasePart") and cash and type(price) == "number"
                and price >= 0 and price <= cash.Value
                and sign:GetAttribute("OwnerUserId") == player.UserId
                and os.clock() - (lastAction["routine-training-upgrade"] or -math.huge) >= 20
            then
                M.Status = "Visiting training sign for cash upgrade"
                if not approach(board.Position, 5) then return true end
                cooldown("routine-training-upgrade", 20)
                watchAttribute("Training upgrade", player, "TrainingLevel", "Cash upgrade at training sign")
                remotes.TrainUpgrade:FireServer()
            end
        end
        return false
    end
    local function maintenance(plot)
        if os.clock() < nextMaintenance then return end
        nextMaintenance = os.clock() + 10
        local cashValue = player:FindFirstChild("Wallet")
        cashValue = cashValue and cashValue:FindFirstChild("Cash")
        local cash = cashValue and cashValue.Value or 0
        local remotes = RS.EggGame.Remotes
        if OPTIONS.AutoIndexClaims then
            local okFound, found = pcall(HttpService.JSONDecode, HttpService,
                player:GetAttribute("IndexFound") or "")
            local okClaimed, claimed = pcall(HttpService.JSONDecode, HttpService,
                player:GetAttribute("IndexClaimed") or "")
            if okFound and okClaimed and type(found) == "table" and type(claimed) == "table" then
                local have, done = {}, {}
                for _, name in ipairs(found) do have[name] = true end
                for _, tier in ipairs(claimed) do done[tier] = true end
                local pools = require(RS.EggGame.Config).PetPools
                local registry = require(RS.EggGame.PetRegistry)
                local collections = table.clone(pools or {})
                for _, zone in ipairs(registry.zones()) do
                    collections[registry.indexKey(zone)] = registry.zonePets(zone)
                end
                for tier, species in pairs(collections) do
                    if not done[tier] and #species > 0 then
                        local complete = true
                        for _, name in ipairs(species) do
                            if not have[name] then complete = false break end
                        end
                        if complete and cooldown("index-" .. tier, 30) then
                            local before = player:GetAttribute("IndexClaimed")
                            local skins = player:GetAttribute("BaseSkinsUnlocked")
                            watchDiagnostic("Index claim", tier, function()
                                return player:GetAttribute("IndexClaimed") ~= before
                                    or player:GetAttribute("BaseSkinsUnlocked") ~= skins
                            end)
                            remotes.ClaimIndex:FireServer(tier)
                            break
                        end
                    end
                end
            end
        end
        if M.Phase == "Training" and OPTIONS.AutoCashUpgrades and cash > 0 then
            local signs = {
                plot:FindFirstChild("PenSign", true),
            }
            local incubators = plot:FindFirstChild("Incubators")
            if incubators then
                for _, sign in ipairs(incubators:GetChildren()) do
                    if sign.Name:match("^UpgradeSign%d+$") then
                        table.insert(signs, sign)
                    end
                end
            end
            for _, sign in ipairs(signs) do
                local price = sign and sign:GetAttribute("Price")
                if sign and sign:GetAttribute("OwnerUserId") == player.UserId
                    and typeof(price) == "number" and price >= 0 and price <= cash
                    and cooldown("cash-" .. sign:GetFullName(), 20)
                then
                    local kind = sign:GetAttribute("Kind")
                    if kind == "Pen" then
                        watchAttribute("Pen upgrade", player, "PenLimit", "Cash upgrade")
                        remotes.UpgradePen:FireServer()
                    elseif typeof(sign:GetAttribute("Slot")) == "number" then
                        local slotNumber = sign:GetAttribute("Slot")
                        watchAttribute("Incubator upgrade " .. slotNumber, sign, "Level", "Cash upgrade")
                        remotes.UpgradeIncubator:FireServer(slotNumber)
                    end
                    break -- one cash upgrade per maintenance pass
                end
            end
        end
        if OPTIONS.AutoTrails and cash > 0 then
            local ok, ownedTrails = pcall(HttpService.JSONDecode, HttpService,
                player:GetAttribute("Trails") or "")
            if ok and type(ownedTrails) == "table" then
                local trails = Config.Trails or {}
                local best, owned = nil, {}
                for _, key in ipairs(ownedTrails) do owned[key] = true end
                for _, trail in ipairs(trails) do
                    if typeof(trail.Price) == "number" and trail.Price <= cash
                        and (not best or trail.Boost > best.Boost)
                    then best = trail end
                end
                if best and cooldown("trail", 30) then
                    if owned[best.Key] then
                        if player:GetAttribute("TrailLook") ~= best.Key then
                            watchAttribute("Trail equip", player, "TrailLook", best.Key)
                            remotes.Trail:FireServer("wear", best.Key)
                        end
                    else
                        watchAttribute("Trail buy", player, "Trails", best.Key)
                        remotes.Trail:FireServer("buy", best.Key)
                    end
                end
            end
        end
    end
    local function freeWheel()
        if not OPTIONS.AutoFreeWheel
            or (tonumber(player:GetAttribute("HolidaySpins")) or 0) <= 0
            or os.clock() - wheelAttempt < 30
        then return false end
        local model = workspace:FindFirstChild("Lobby")
        model = model and model:FindFirstChild("HolidaySpin")
        local remote = RS.EggGame.Remotes:FindFirstChild("HolidaySpin")
        if not model or not remote or not remote:IsA("RemoteFunction") then return false end
        if approach(model:GetPivot().Position, 9) and not wheelBusy then
            wheelBusy, wheelAttempt = true, os.clock()
            task.spawn(function()
                local ok, response = pcall(function()
                    return remote:InvokeServer("spin", 1)
                end)
                M.LastWheelResult = ok and response or "Request failed"
                local confirmed = ok and type(response) == "table" and response.ok == true
                recordDiagnostic("Free wheel", confirmed and "confirmed" or "unconfirmed",
                    confirmed and "Server accepted an owned spin"
                        or (type(response) == "table" and (response.why or response.code) or response))
                wheelBusy = false
            end)
        end
        M.Status = "Visiting Lucky Wheel for an owned free spin"
        return true
    end
    local function penHasEgg(id)
        local raw = player:GetAttribute("PenEggs")
        if type(raw) ~= "string" then return nil end
        for _, row in ipairs(HttpService:JSONDecode(raw)) do
            if row.Id == id then return true end
        end
        return false
    end
    local function eggs(plot, frame, root, allowIncubators)
        if not OPTIONS.AutoEggs then return false end
        local eggConfig = require(RS.EggGame.Config)
        local requiredEgg = eggConfig.EggByKey[OPTIONS.EggTakeMinKey]
        assert(type(requiredEgg) == "table" and type(requiredEgg.Index) == "number",
            "Unknown EggTakeMinKey; refusing to take an underfed egg")
        M.EggTakeMinimumXP = eggConfig.TierXP[OPTIONS.EggTakeMinKey]
        M.EggTakeMinimumTier = OPTIONS.EggTakeMinKey
        local penEggs = plot:FindFirstChild("Eggs")
        local readyPenEgg = false
        if penEggs then
            for _, egg in ipairs(penEggs:GetChildren()) do
                if egg:GetAttribute("OwnerUserId") == player.UserId
                    and egg:GetAttribute("Ready") == true
                    and not egg:GetAttribute("Hatching")
                then
                    readyPenEgg = true
                    local prompt = egg:FindFirstChild("HatchPrompt", true)
                    if prompt and prompt.Enabled then
                        if interact(prompt) then
                            local id = egg:GetAttribute("EggId")
                            watchDiagnostic("Egg hatch", egg.Name, function()
                                return id ~= nil and penHasEgg(id) == false
                            end)
                        end
                        M.Status = "Hatching ready egg at own pen"
                        return true
                    end
                end
            end
        end
        local eggTool = OPTIONS.AutoPlaceEggs and findTool("EggTier")
        local incubators = plot:FindFirstChild("Incubators")
        local fruitTool = OPTIONS.AutoFeedEggs and findTool("Fruit")
        local eligibleIncubator, needsFeed = false, false
        if incubators then
            for _, slot in ipairs(incubators:GetChildren()) do
                if slot.Name:match("^Incubator%d+$")
                    and slot:GetAttribute("OwnerUserId") == player.UserId
                    and slot:GetAttribute("EggInside") == true
                then
                    local egg = eggConfig.EggByKey[slot:GetAttribute("EggTier")]
                    if egg and egg.Index >= requiredEgg.Index then
                        eligibleIncubator = eligibleIncubator or OPTIONS.AutoPlaceEggs
                    else
                        needsFeed = true
                    end
                end
            end
        end
        if not readyPenEgg and not eggTool
            and not (allowIncubators and (eligibleIncubator or fruitTool and needsFeed))
        then return false end
        if eggTool then
            if approach(Guide.penSpot(frame), 2) and Zones.isInPen(plot, root.Position)
                and tapTool(eggTool)
            then
                local id = eggTool:GetAttribute("EggId")
                watchDiagnostic("Egg placement", eggTool.Name, function()
                    return id ~= nil and penHasEgg(id) == true
                end)
            end
            M.Status = "Placing owned egg in pen"
            return true
        end
        if not allowIncubators then return false end
        if eligibleIncubator and fruitTool and fruitTool.Parent == player.Character then
            local _, humanoid = character()
            if humanoid then humanoid:UnequipTools() end
            M.Status = "Putting fruit away before taking qualified egg"
            return true
        end
        if incubators then
            local slotCount = #eggConfig.IncubatorPrices
            for offset = 1, slotCount do
                local slotNumber = (lastFedSlot + offset - 1) % slotCount + 1
                local slot = incubators:FindFirstChild("Incubator" .. slotNumber)
                if slot and slot:GetAttribute("OwnerUserId") == player.UserId
                    and slot:GetAttribute("EggInside") == true
                then
                    local prompt = slot:FindFirstChild("EggPrompt", true)
                    local currentEgg = eggConfig.EggByKey[slot:GetAttribute("EggTier")]
                    local qualified = currentEgg and currentEgg.Index >= requiredEgg.Index
                    if OPTIONS.AutoPlaceEggs and prompt and prompt.Enabled and prompt.ActionText == "Take egg"
                        and qualified
                    then
                        if interact(prompt) then
                            local tier = slot:GetAttribute("EggTier")
                            watchDiagnostic("Egg take", "Incubator " .. slotNumber, function()
                                local tool = findTool("EggTier")
                                return slot.Parent ~= nil and (slot:GetAttribute("EggInside") == false
                                    or slot:GetAttribute("EggTier") ~= tier)
                                    or tool ~= nil and tool:GetAttribute("EggTier") == tier
                            end)
                        end
                        M.Status = "Taking egg at or above " .. OPTIONS.EggTakeMinKey
                        return true
                    elseif fruitTool and not eligibleIncubator and not qualified and prompt
                    then
                        if equip(fruitTool) and prompt.Enabled and prompt.ActionText:match("^Feed ")
                            and interact(prompt)
                        then
                            lastFedSlot = slotNumber
                            local c = player.Character
                            watchDiagnostic("Egg feed", "Incubator " .. slotNumber, function()
                                return player.Character == c and not fruitTool.Parent
                            end)
                        end
                        M.Status = "Feeding egg toward " .. OPTIONS.EggTakeMinKey
                        return true
                    end
                end
            end
        end
        if (eligibleIncubator or fruitTool and needsFeed)
            and not approach(Guide.penSpot(frame), 12)
        then
            M.Status = "Returning to own plot for egg maintenance"
            return true
        end
        return false
    end
    local function petCare(root)
        if not OPTIONS.AutoSellWeakPets then return false end
        local remotes = RS.EggGame.Remotes
        local backpack = player:FindFirstChildOfClass("Backpack")
        if weakSalePending and not weakSalePending.tool.Parent then
            local ledgers = shared.ChopTreeMarketLedgers
            local ledger = ledgers and ledgers[tostring(player.UserId)]
            if ledger and ledger.salePending
                and ledger.salePending.id == weakSalePending.id
                and not ledger.pending
            then
                ledger.expectedOwned = petCounts(true).owned
                ledger.replicationSince = nil
                ledger.salePending = nil
            end
            weakSalePending = nil
        end
        local weak
        for _, container in ipairs({backpack, player.Character}) do
            if container then
                for _, tool in ipairs(container:GetChildren()) do
                    local id = tool:IsA("Tool") and tool:GetAttribute("PetId")
                    local income = tonumber(tool:GetAttribute("PetIncome"))
                    if type(id) == "string" and income
                        and income < OPTIONS.SellBelowIncome
                    then weak = tool break end
                end
            end
            if weak then break end
        end
        if weak then
            if weak.Parent == player.Character then
                local _, humanoid = character()
                if humanoid then humanoid:UnequipTools() end
                M.Status = "Moving weak pet into Backpack before sale"
                return true
            end
            local shop = workspace:FindFirstChild("Lobby")
            shop = shop and shop:FindFirstChild("SellShop")
            local pad = shop and shop:GetAttribute("Pad")
            assert(typeof(pad) == "Vector3", "SellShop pad unavailable")
            if approach(pad, 7) and cooldown("sell-" .. weak:GetAttribute("PetId"), 5) then
                local id = weak:GetAttribute("PetId")
                local ledgers = shared.ChopTreeMarketLedgers
                local ledger = ledgers and ledgers[tostring(player.UserId)]
                if ledger then
                    ledger.salePending = {id = id, beforeOwned = petCounts(true).owned}
                end
                weakSalePending = {id = id, tool = weak}
                local c = player.Character
                watchDiagnostic("Pet sale", weak.Name, function()
                    return player.Character == c and not weak.Parent
                        and player:GetAttribute("InventoryReady") == true and not petCounts(true).ids[id]
                end)
                remotes.SellPets:FireServer({id})
            end
            M.Status = string.format("Selling below-%gT/s Backpack pet near SellShop",
                OPTIONS.SellBelowIncome / 1e12)
            return true
        end
        local raw = player:GetAttribute("PenPets")
        if type(raw) == "string" then
            local ok, rows = pcall(HttpService.JSONDecode, HttpService, raw)
            if ok and type(rows) == "table" then
                for _, row in ipairs(rows) do
                    if type(row.Id) == "string"
                        and tonumber(row.Income)
                        and row.Income < OPTIONS.SellBelowIncome
                    then
                        if cooldown("take-" .. row.Id, 8) then
                            watchAttribute("Pet take", player, "PenPets", "Weak pet moved out of pen")
                            remotes.TakePet:FireServer(row.Id)
                        end
                        M.Status = "Taking weak pet from pen; awaiting Backpack"
                        return true
                    end
                end
            end
        end
        if OPTIONS.AutoEquipAfterHatch and backpack then
            local hasStrong = false
            for _, tool in ipairs(backpack:GetChildren()) do
                local income = tool:IsA("Tool") and tonumber(tool:GetAttribute("PetIncome"))
                if income and income >= OPTIONS.SellBelowIncome then
                    hasStrong = true break
                end
            end
            if hasStrong and cooldown("equip-new-pets", 5) then
                watchAttribute("Equip Best", player, "PenPets", "Farming loadout updated")
                remotes.EquipBestPets:FireServer()
                M.Status = "Equipping best owned pets for farming"
                return true
            end
        end
        return false
    end
    local function farm(root)
        local secondsLeft = Guide.curtainClosesIn()
        if Guide.curtainClosed() or secondsLeft <= 3 then
            if M.Status ~= "Waiting for the forest curtain to open" then
                recordDiagnostic("Forest access", "waiting", "Curtain closed or about to close", 60)
            end
            release()
            activeTree = nil
            M.Phase = "Training"
            nextMutationCheckAt = os.clock() + 10
            recordDiagnostic("Phase", "resumed", "Training; forest closed")
            M.Status = "Returning to training while forest is closed"
            return
        end
        if not Zones.isPvP(root.Position) then
            local lobby = workspace:FindFirstChild("Lobby")
            local treeZones = lobby and lobby:FindFirstChild("TreeZones")
            local firstZone = treeZones and treeZones:FindFirstChild("Zone1")
            local ground = firstZone and firstZone:FindFirstChild("Ground")
            if not ground or not ground:IsA("BasePart") then
                release()
                M.Status = "Waiting for the forest entrance to load"
                return
            end
            local entrance = ground.CFrame:PointToWorldSpace(Vector3.new(
                -ground.Size.X / 2 + 8, ground.Size.Y / 2, 0))
            local travelSeconds = flat(root.Position - entrance).Magnitude / OPTIONS.TweenSpeed
            if travelSeconds + 3 >= secondsLeft then
                release()
                M.Status = "Waiting for the next forest opening before entering"
                return
            end
            if not approach(entrance, 3, true) then
                M.Status = "Heading through the open forest entrance"
                return
            end
        end
        if activeTree then
            local health = activeTree:GetAttribute("Health")
            if type(health) == "number" and type(activeTreeHealth) == "number"
                and health > 0 and health < activeTreeHealth
            then
                observedTreeDamage = activeTreeHealth - health
                observedDamageForce = tonumber(player:GetAttribute("Force"))
                activeTreeHealth = health
                activeTreeDeadline = os.clock() + 12
            end
            if health == 0 or activeTree:GetAttribute("State") == "Felled" then
                recordDiagnostic("Tree chop", "confirmed", activeTree.Name .. " felled", 20)
                lastFelledPosition = activeTree:GetPivot().Position
                lastFelledFruit = activeTree:GetAttribute("Fruit")
                fruitDropWaitUntil = os.clock() + 2
            end
            if health == 0 or not activeTree.Parent or activeTree:GetAttribute("State") ~= "Standing" then
                activeTree = nil
            elseif os.clock() >= activeTreeDeadline then
                recordDiagnostic("Tree chop", "unconfirmed", activeTree.Name .. ": no health loss for 12 seconds", 20)
                unreachableTrees[activeTree] = os.clock() + 30
                activeTree = nil
            end
        end
        local force = tonumber(player:GetAttribute("Force")) or 0
        local bestZone = eligibleZone()
        if bestZone < 1 then
            M.Phase = "Training"
            M.Status = "Training until a tree zone is eligible"
            return
        end
        M.FarmingZone = {eligible = bestZone, force = force,
            nextForce = Trees.Zones[bestZone + 1] and Trees.recommendedForce(bestZone + 1)}
        local clockSpeed = OPTIONS.TweenSpeed
        local swingInterval = math.max(0.45, Trees.HitCooldown + 0.08)
        local damage = observedTreeDamage and observedDamageForce == force
            and observedTreeDamage or math.max(1, force)
        local function timeToReturn(position)
            local ok, point = pcall(safeZonePoint, position)
            return ok and flat(position - point).Magnitude / clockSpeed or math.huge
        end
        if not activeTree then
            local folder = workspace:FindFirstChild("GroundFruits")
            local fruit, fruitPrompt, fruitPosition, priority, nearest
            local now = os.clock()
            if fruitTarget and now >= fruitDeadline then
                unreachableFruit[fruitTarget] = now + 30
                recordDiagnostic("Fruit route", "blocked", fruitTarget.Name .. ": pickup timed out", 30)
                fruitTarget = nil
            end
            for _, candidate in ipairs(folder and folder:GetChildren() or {}) do
                if not candidate:IsA("Model") or (unreachableFruit[candidate] or 0) > now then continue end
                local owner = candidate:GetAttribute("OnlyFor")
                if owner ~= nil and owner ~= player.UserId then continue end
                local fruitName = candidate:GetAttribute("Fruit")
                local zone = fruitZones[fruitName]
                if not zone or zone > bestZone then continue end
                local prompt = candidate:FindFirstChildWhichIsA("ProximityPrompt", true)
                local position = prompt and prompt.Enabled and promptPosition(prompt)
                if not position then continue end
                local mutation = candidate:GetAttribute("Mutation")
                local rare = mutated(mutation)
                local freshDrop = fruitDropWaitUntil and now < fruitDropWaitUntil + 12
                    and fruitName == lastFelledFruit
                    and flat(position - lastFelledPosition).Magnitude <= 24
                if not rare then continue end
                local distance = flat(position - root.Position).Magnitude
                if distance / clockSpeed + timeToReturn(position) + 8 >= secondsLeft then continue end
                local rank = freshDrop and 4 or 3
                if not fruit or rank > priority or rank == priority and distance < nearest then
                    fruit, fruitPrompt, fruitPosition, priority, nearest = candidate, prompt, position, rank, distance
                end
            end
            if fruit then
                if fruitTarget ~= fruit then
                    fruitTarget = fruit
                    fruitDeadline = now + nearest / OPTIONS.TweenSpeed + 12
                end
                local params = RaycastParams.new()
                params.FilterType = Enum.RaycastFilterType.Exclude
                params.FilterDescendantsInstances = {player.Character, fruit}
                params.RespectCanCollide = true
                local above = Vector3.new(fruitPosition.X, math.max(root.Position.Y, fruitPosition.Y) + 8, fruitPosition.Z)
                local hit = workspace:Raycast(above, Vector3.new(0, -48, 0), params)
                local arrived, nearFruit = false, false
                if hit then arrived, nearFruit = pcall(approach, hit.Position, 2, true) end
                if not arrived then
                    unreachableFruit[fruit] = now + 30
                    fruitTarget = nil
                    recordDiagnostic("Fruit route", "blocked", fruit.Name .. ": no reachable surface", 30)
                elseif nearFruit then
                    if (root.Position - fruitPosition).Magnitude > fruitPrompt.MaxActivationDistance then
                        unreachableFruit[fruit] = now + 30
                        fruitTarget = nil
                        recordDiagnostic("Fruit route", "blocked", fruit.Name .. ": prompt out of range from ground", 30)
                    elseif fruitPrompt.Parent and fruitPrompt.Enabled and cooldown("prompt", 1.5) then
                        fireproximityprompt(fruitPrompt)
                    end
                end
                M.Status = "Collecting mutation drop: " .. fruit.Name
                return
            end
            fruitTarget = nil
            if fruitDropWaitUntil and now < fruitDropWaitUntil then
                M.Status = "Waiting for felled tree's fruit to drop"
                return
            end
        end
        local selected, distance, selectedZone = activeTree, nil, activeTree and activeTree:GetAttribute("Zone")
        if not selected then
            for _, tree in ipairs(CS:GetTagged("FruitTree")) do
                local zone = tree:GetAttribute("Zone")
                if tree:IsA("Model") and typeof(zone) == "number"
                    and zone <= bestZone
                    and tree:GetAttribute("State") == "Standing"
                    and mutated(tree:GetAttribute("Mutation"))
                    and (unreachableTrees[tree] or 0) <= os.clock()
                    and (tree:GetAttribute("OnlyFor") == nil
                        or tree:GetAttribute("OnlyFor") == player.UserId)
                then
                    local position = tree:GetPivot().Position
                    local d = flat(root.Position - position).Magnitude
                    local health = tonumber(tree:GetAttribute("Health")) or Trees.Zones[zone].Health
                    local swings = math.max(1, math.ceil(health / damage))
                    local canReachBeforeClosing = d / clockSpeed + swings * swingInterval
                        + timeToReturn(position) + 10 < secondsLeft
                    local preferred = not selectedZone
                        or zone > selectedZone or zone == selectedZone and d < distance
                    if canReachBeforeClosing and preferred then
                        selected, distance, selectedZone = tree, d, zone
                    end
                end
            end
        end
        if not selected then
            release()
            M.Phase = "Training"
            nextMutationCheckAt = os.clock() + 10
            recordDiagnostic("Phase", "resumed", "Training; no reachable mutation")
            M.Status = "No reachable mutation; returning to training"
            return
        end
        local center = selected:GetPivot().Position
        M.FarmingZone.selected = selectedZone
        local delta = flat(root.Position - center)
        local direction = delta.Magnitude > 0.1 and delta.Unit or Vector3.new(-1, 0, 0)
        local trunkRadius = tonumber(selected:GetAttribute("TrunkRadius")) or 0
        local stand = center + direction * (trunkRadius + math.min(4, Trees.Reach / 2))
        local arrived, nearTree = pcall(approach, stand, 1.5, true)
        if not arrived then
            recordDiagnostic("Tree route", "blocked", selected.Name .. ": no reachable landing", 30)
            unreachableTrees[selected] = os.clock() + 30
            activeTree = nil
            M.Status = "Skipping tree without a safe landing"
            return
        end
        if nearTree and delta.Magnitude - trunkRadius <= Trees.Reach then
            local here = root.Position
            root.CFrame = CFrame.lookAt(here, Vector3.new(center.X, here.Y, center.Z))
            local health = selected:GetAttribute("Health")
            if tapTool(findTool(nil, true)) then
                if activeTree ~= selected then
                    activeTree = selected
                    activeTreeHealth = health
                    activeTreeDeadline = os.clock() + 12
                end
                M.LastTreeSwing = {tree = selected, health = health}
                M.Status = "Chopping " .. Trees.Zones[selectedZone].Name
                return
            end
        end
        M.Status = "Approaching or equipping axe for " .. Trees.Zones[selectedZone].Name
    end
    while not M.Stopped do
        if activeJob and activeJob.cancelled() then M.Stop("Job cancelled") break end
        if STATE and not STATE.alive() then M.Stop("Reloaded") break end
        checkDiagnostics()
        if M.Paused then
            M.Status = "Paused"
        else
            local plot = Zones.plotOf(player)
            local frame = plot and Zones.frameOf(plot)
            local _, _, root = character()
            if plot and frame and root then
                local ok, err = pcall(function()
                    maintenance(plot)
                    if player:GetAttribute("CarriedFruit") ~= nil or carryRoute then
                        M.Status = claimCarriedFruit(root)
                        if not carryRoute and not M.Stopped and M.Phase == "Fruit" then
                            M.Phase = "Training"
                            nextMutationCheckAt = os.clock() + 20
                            eggWindowStarted = nil
                            activeTree = nil
                            fruitTarget = nil
                            fruitDeadline = nil
                            fruitDropWaitUntil = nil
                            recordDiagnostic("Phase", "resumed", "Training after mutation fruit claim")
                        end
                    elseif shopMaintenance(plot, root) then
                        -- Finish shop travel and the garden hold before moving again.
                    elseif petCare(root) then
                        -- Finish weak-pet disposal before equipping more pets.
                    elseif freeWheel() then
                        -- The wheel server returned Far away from its world model.
                    elseif M.Phase == "Training" then
                        if os.clock() >= nextMutationCheckAt and mutationOpportunity(root) then
                            M.Phase = "Fruit"
                            fruitTarget = nil
                            fruitDeadline = nil
                            release()
                            recordDiagnostic("Phase", "started", "Fruit; eligible mutation detected")
                            M.Status = "Eligible mutation detected; heading to forest"
                        else
                            eggWindowStarted = eggWindowStarted or os.clock()
                            if not eggs(plot, frame, root,
                                os.clock() - eggWindowStarted < OPTIONS.EggMaintenanceSeconds)
                            then
                                approach(Guide.trainingSpot(plot, frame), 1.5)
                                M.Status = "Training; watching for mutations"
                            end
                        end
                    else
                        farm(root)
                    end
                end)
                if not ok then M.LastError = tostring(err); M.Stop("Routine error") end
            else
                release()
                M.Status = "Waiting for plot or character"
            end
            if OPTIONS.Diagnostics and not M.Stopped then
                local now = os.clock()
                if M.Status ~= observedStatus then
                    observedStatus, statusSince = M.Status, now
                elseif now - statusSince >= 90 then
                    statusSince = now
                    if not M.Status:find("^Training") or player:GetAttribute("Training") ~= true then
                        recordDiagnostic("Runner activity", "waiting", "Over 90s: " .. M.Status)
                    end
                end
                if M.Phase == "Training" and player:GetAttribute("Training") == true then
                    local force = tonumber(player:GetAttribute("Force"))
                    if not lastTrainingSample then
                        lastTrainingForce, lastTrainingSample = force, now
                    elseif now - lastTrainingSample >= 30 then
                        if force and lastTrainingForce then
                            local gain = force - lastTrainingForce
                            recordDiagnostic("Training", gain > 0 and "confirmed" or "unconfirmed",
                                string.format("Strength change over training sample: %g", gain), 90)
                        end
                        lastTrainingForce, lastTrainingSample = force, now
                    end
                else
                    lastTrainingForce, lastTrainingSample = nil, nil
                end
            end
            if M.Phase == "Training"
                and os.clock() - lastMarketPass >= OPTIONS.MarketRepeatSeconds
                and player:GetAttribute("CarriedFruit") == nil and not carryRoute
                and OPTIONS.MarketEnabled
                and (OPTIONS.MarketEggs or OPTIONS.MarketFruit
                    or petCounts(true).owned < math.min(OPTIONS.PetTarget,
                        tonumber(player:GetAttribute("PenLimit")) or 0))
            then
                lastMarketPass = os.clock()
                M.MarketComplete = runMarket(OPTIONS.MarketPassSeconds)
                if not M.Stopped then
                    M.Phase = "Training"
                    recordDiagnostic("Phase", "resumed", "Training after market")
                end
            end
        end
        if activeJob then activeJob.progress({
            phase = M.Phase, status = M.Status,
            force = player:GetAttribute("Force"),
            equipped = M.EquippedPets,
        }) end
        task.wait(0.2)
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
    recordDiagnostic("Runner", "started", "Auto tutorial, market and farming")
    local function body()
        while not M.Stopped do
            checkDiagnostics()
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
                    recordDiagnostic("Tutorial", "confirmed", "Tutorial completed")
                    log("Tutorial completion confirmed")
                    if OPTIONS.MarketEnabled and OPTIONS.ResaleMode then
                        runResale()
                    elseif OPTIONS.MarketEnabled then
                        M.MarketComplete = runMarket(
                            OPTIONS.ContinueAfterMarket and OPTIONS.MarketPassSeconds or nil)
                        if not M.Stopped and OPTIONS.ContinueAfterMarket then
                            M.Success = runRoutine()
                        elseif not M.Stopped then
                            M.Success = M.MarketComplete
                            M.Stop(M.Success and "Complete: market target reached" or "Market stopped")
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
                recordDiagnostic("Tutorial step", "changed", tostring(step))
                log("Step: " .. tostring(lastStep) .. " -> " .. tostring(step))
                lastStep = step
                stepStarted = os.clock()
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
    if not ok then M.LastError = tostring(result) end
    if not M.Stopped then M.Stop(ok and "Stopped" or "Unhandled error") end
    running = false
    if not ok then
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
