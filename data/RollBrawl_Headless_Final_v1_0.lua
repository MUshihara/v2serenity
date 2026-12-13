--[[
    ROLL BRAWL / ANIME PIXEL LEGENDS - HEADLESS FARM
    Version: 1.1 FINAL

    DESIGN
      * Single execution; auto-starts.
      * Quiet operation: no discovery scans, no diagnostic file, no repeated console logs.
      * Endless Infinite farming, with the game's own UI helper used to enter Infinite.
      * Standard-banner summons only; spends normal Gems, never Paid Gems.
      * Free 2x only; automatic ultimates/items.
      * Top-four ranking: STARS DESC -> LEVEL DESC -> ATK DESC.
      * Automatic daily / mission / Index / Achievement claims and level-gated codes.
      * Best-effort duplicate/star upgrades for the active top team using the exact
        client-observed Level("dupe", heroKey) request.
      * Immediate Discord webhook alert when a 6-star-or-higher hero is obtained.
      * Summon watchdog detects delayed RemoteFunction replies and checks inventory effects.
      * A timed-out request is never blindly resent; retry requires stable evidence of no purchase.

    SAFETY / LIMITS
      * No admin, grant, unlock, paid-gamepass bypass, teleport, or character movement calls.
      * No hero-selling call is sent: the discovered AutoSell UI belongs to GEAR, not fighters.
      * XP-scroll request takes three positional arguments, but the dump did not expose
        their meanings. Scrolls are therefore not spent using guessed arguments.
      * Infinite-only mode. StoryAuto is not enabled by this final farm configuration.
      * Webhook URL is a private credential. Do not publish this script with the URL inside.
]]

local VERSION = "1.1"
local GEN = (type(getgenv) == "function" and getgenv()) or _G

-- Stop a previous copy before replacing the public controller.
if type(GEN.RollBrawlHeadless) == "table" and type(GEN.RollBrawlHeadless.Stop) == "function" then
    pcall(GEN.RollBrawlHeadless.Stop)
end

local CONFIG = {
    AutoStart = true,
    LoopDelay = 3.0,
    Quiet = true,

    Farm = {
        Mode = "INFINITE_ONLY",
        ResumeIfPaused = true,
        EnterInfinite = true,
    },

    Team = {
        Enabled = true,
        Slots = 4,
        RefreshDelay = 10,
    },

    Battle = {
        FreeSpeed = 2,
        AutoAbilities = true,
    },

    Summon = {
        Enabled = true,
        StandardOnly = true,
        SpendAllNormalGems = true,
        UseDailyFreePull = true,
        PullSizes = {50, 10, 1},
        RetryAfterSuccess = 7,
        RetryAfterFailure = 35,
        RetryWhenShort = 20,
        RequestTimeout = 60,
        AmbiguousGrace = 180,
        WatchdogPoll = 10,
        StableNoEffectSamples = 3,
        StableEffectSamples = 2,
    },

    Rewards = {
        Enabled = true,
        RetryDelay = 8,
        FailedRetryDelay = 90,
    },

    Codes = {
        Enabled = true,
        RetryDelay = 8,
        -- December 2026 reported active codes and account-level gates.
        {Code = "50KCCU", Level = 30},
        {Code = "100KCCU", Level = 40},
        {Code = "150KCCU", Level = 50},
        {Code = "200KCCU", Level = 50},
        {Code = "310KCCU", Level = 55},
    },

    StarUpgrade = {
        Enabled = true,
        MinDuplicateCount = 1, -- Any stored duplicate is a lead; server validates exact eligibility.
        OnlyTopTeam = true,
        RetryDelay = 180,
        FailureRetryDelay = 600,
    },

    Notify = {
        Enabled = true,
        -- The previous webhook token was exposed in a public repository. Create a new
        -- Discord webhook and place its URL here privately before enabling notifications.
        WebhookURL = "https://discord.com/api/webhooks/1581549831204118650/5MtZoZgbj0bj0NRmNueichQlXSQRF2hrdWGf11NsV_11lbEHuT9aDa8ebmyOgu--E3gm",
    },
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

local running = false
local initialized = false
local cycleCount = 0
local lastError = nil
local lastErrorAt = 0
local lastSummonAt = 0
local lastTeamAt = 0
local lastSpeedAt = 0
local lastAutoAt = 0
local lastUpgradeAt = 0
local lastFarmAt = 0
local lastClaimAt = 0
local lastCodeAt = 0
local state = {
    Version = VERSION,
    Running = false,
    Mode = CONFIG.Farm.Mode,
    LastError = nil,
    LastAction = "Starting",
    LastSummon = nil,
    LastClaim = nil,
    LastCode = nil,
    LastWebhook = nil,
    LastTeam = {},
    Cycles = 0,
}

local MODULES = {}
local REMOTES = {}
local WORKERS = {}
local ORPHANED_SUMMONS = {}
local NEXT_CODE = 1
local CODE_ATTEMPTED = {}
local runToken = 0

local function clockNow()
    return os.clock()
end

local function safeText(value)
    return tostring(value or "")
end

local function setError(message)
    lastError = safeText(message)
    state.LastError = lastError
    lastErrorAt = clockNow()
end

local function clearError()
    lastError = nil
    state.LastError = nil
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then
        return false, "function_unavailable"
    end
    return pcall(fn, ...)
end

local function getChild(parent, name)
    if not parent then return nil end
    return parent:FindFirstChild(name)
end

local function requireModule(folder, name)
    local instance = getChild(folder, name)
    if not instance or not instance:IsA("ModuleScript") then
        return nil, "missing module " .. safeText(name)
    end
    local ok, result = pcall(require, instance)
    if not ok then return nil, safeText(result) end
    if type(result) ~= "table" then return nil, "module did not return a table: " .. safeText(name) end
    return result
end

local function findRemote(name, className)
    local remotes = getChild(ReplicatedStorage, "Remotes")
    local remote = getChild(remotes, name)
    if not remote then return nil end
    if className and not remote:IsA(className) then return nil end
    return remote
end

local function initialize()
    if initialized then return true end
    if not game:IsLoaded() then return false end

    local client = getChild(ReplicatedStorage, "Client")
    local shared = getChild(ReplicatedStorage, "Shared")
    if not client or not shared then return false end

    local requiredModules = {
        {"UI", client},
        {"BannerUI", client},
        {"Clock", client},
        {"WorldUI", client},
        {"Defs", shared},
        {"Meta", shared},
    }
    for _, item in ipairs(requiredModules) do
        local module, err = requireModule(item[2], item[1])
        if not module then
            setError("Initialization: " .. safeText(err))
            return false
        end
        MODULES[item[1]] = module
    end

    local optionalModules = {
        {"Menus", client},
        {"LevelUI", client},
        {"StoryUI", client},
        {"SharedStory", shared, "Story"},
    }
    for _, item in ipairs(optionalModules) do
        local module = requireModule(item[2], item[3] or item[1])
        if module then MODULES[item[1]] = module end
    end

    local expected = {
        {"Roll", "RemoteFunction"},
        {"SetTeam", "RemoteEvent"},
        {"Setting", "RemoteEvent"},
        {"Claim", "RemoteFunction"},
        {"Code", "RemoteFunction"},
        {"Level", "RemoteFunction"},
    }
    for _, item in ipairs(expected) do
        local remote = findRemote(item[1], item[2])
        if not remote then
            setError("Required remote unavailable: " .. item[1] .. " (" .. item[2] .. ")")
            return false
        end
        REMOTES[item[1]] = remote
    end

    local ok, data = pcall(function() return MODULES.UI.Data() end)
    if not ok or type(data) ~= "table" then
        setError("UI.Data() is not ready")
        return false
    end

    initialized = true
    state.LastAction = "Initialized"
    clearError()
    return true
end

local function getData()
    if not MODULES.UI then return nil end
    local ok, data = pcall(function() return MODULES.UI.Data() end)
    if ok and type(data) == "table" then return data end
    return nil
end

local function toNumber(value)
    local n = tonumber(value)
    return n
end

local function truthy(value)
    if value == true then return true end
    if type(value) == "number" then return value > 0 end
    return false
end

local function readMapCount(value)
    if type(value) == "number" then return value end
    if type(value) == "boolean" then return value and 1 or 0 end
    if type(value) == "table" then
        for _, field in ipairs({"count", "amount", "copies", "total", "owned", "value"}) do
            local n = tonumber(value[field])
            if n ~= nil then return n end
        end
        if value.isOwned == true then return 1 end
    end
    return nil
end

local function isEquipped(data, key)
    for _, current in ipairs(type(data.team) == "table" and data.team or {}) do
        if current == key then return true end
    end
    return false
end

local function heroIsOwned(data, key)
    if isEquipped(data, key) then return true end

    local ownedCount = readMapCount(type(data.owned) == "table" and data.owned[key] or nil)
    if ownedCount and ownedCount > 0 then return true end

    local dupeCount = readMapCount(type(data.dupes) == "table" and data.dupes[key] or nil)
    if dupeCount and dupeCount > 0 then return true end

    local level = readMapCount(type(data.lv) == "table" and data.lv[key] or nil)
    local cxp = readMapCount(type(data.cxp) == "table" and data.cxp[key] or nil)
    if (level and level > 1) or (cxp and cxp > 0) then return true end

    if type(data.evo) == "table" and data.evo[key] == true then return true end
    return false
end

local function getStarRank(key, data, resultItem)
    local explicit = type(resultItem) == "table" and tonumber(resultItem.stars or resultItem.star or resultItem.rank) or nil
    local rank = nil
    if type(MODULES.Defs.StarRank) == "function" then
        local ok, value = pcall(MODULES.Defs.StarRank, key, type(data.evo) == "table" and data.evo[key] == true or false)
        if ok then rank = tonumber(value) end
    end
    -- The game's own dupe-success callback writes err.stars into data.owned[key].
    -- Include that value so an upgraded hero is not repeatedly treated as its base rank.
    local ownedRank = type(data.owned) == "table" and tonumber(data.owned[key]) or nil
    if ownedRank and ownedRank > (rank or 0) then rank = ownedRank end
    if explicit and explicit > (rank or 0) then rank = explicit end
    return rank or 0
end

local function heroLevel(data, key, stats)
    local direct = type(stats) == "table" and tonumber(stats.level or stats.lvl or stats.lv or stats.Level) or nil
    if direct then return direct end
    local value = type(data.lv) == "table" and data.lv[key] or nil
    if type(value) == "table" then value = value.level or value.lvl or value.lv end
    return tonumber(value) or 1
end

local function heroAtk(stats)
    if type(stats) ~= "table" then return 0 end
    return tonumber(stats.atk or stats.ATK or stats.attack) or 0
end

local function collectHeroKeys(data)
    local set = {}
    local function addMap(map)
        if type(map) == "table" then
            for key in pairs(map) do
                if type(key) == "string" and MODULES.Defs.Chars and MODULES.Defs.Chars[key] then
                    set[key] = true
                end
            end
        end
    end
    addMap(data.owned)
    addMap(data.dupes)
    addMap(data.lv)
    addMap(data.cxp)
    if type(data.team) == "table" then
        for _, key in ipairs(data.team) do
            if type(key) == "string" and MODULES.Defs.Chars and MODULES.Defs.Chars[key] then set[key] = true end
        end
    end
    local keys = {}
    for key in pairs(set) do
        if heroIsOwned(data, key) then keys[#keys + 1] = key end
    end
    return keys
end

local function buildTopTeam(data)
    local candidates = {}
    for _, key in ipairs(collectHeroKeys(data)) do
        local ok, stats = pcall(MODULES.Meta.FighterStats, data, key)
        if ok and type(stats) == "table" then
            candidates[#candidates + 1] = {
                Key = key,
                Stars = getStarRank(key, data),
                Level = heroLevel(data, key, stats),
                ATK = heroAtk(stats),
            }
        end
    end

    table.sort(candidates, function(a, b)
        if a.Stars ~= b.Stars then return a.Stars > b.Stars end
        if a.Level ~= b.Level then return a.Level > b.Level end
        if a.ATK ~= b.ATK then return a.ATK > b.ATK end
        return a.Key < b.Key
    end)

    local slots = tonumber(MODULES.Defs.TeamSize) or CONFIG.Team.Slots
    slots = math.max(1, math.min(CONFIG.Team.Slots, math.floor(slots)))
    if #candidates < slots then return nil, candidates end

    local team = {}
    for index = 1, slots do team[index] = candidates[index].Key end
    return team, candidates
end

local function sameArray(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for index = 1, #a do if a[index] ~= b[index] then return false end end
    return true
end

local function arraySignature(values)
    if type(values) ~= "table" then return "" end
    return table.concat(values, "|")
end

local function runTeam(data)
    if not CONFIG.Team.Enabled then return false end
    local target, candidates = buildTopTeam(data)
    if not target then return false end
    state.TargetTeam = target
    if sameArray(data.team or {}, target) then
        state.LastTeam = target
        return true
    end
    if clockNow() < lastTeamAt then return false end

    lastTeamAt = clockNow() + CONFIG.Team.RefreshDelay
    local ok = pcall(function() REMOTES.SetTeam:FireServer(target) end)
    if ok then
        state.LastAction = "Team update requested"
        state.LastTeam = target
    end
    return false
end

local function ensureBattleSettings(data)
    local defs = MODULES.Defs
    if CONFIG.Battle.FreeSpeed and type(defs.MaxSpeed) == "function" then
        local ok, maxSpeed = pcall(defs.MaxSpeed, data)
        if ok and (tonumber(maxSpeed) or 1) >= CONFIG.Battle.FreeSpeed then
            local current = MODULES.Clock and tonumber(MODULES.Clock.speed) or tonumber(data.speed)
            if current ~= CONFIG.Battle.FreeSpeed and clockNow() >= lastSpeedAt then
                lastSpeedAt = clockNow() + 60
                pcall(function() REMOTES.Setting:FireServer("speed", CONFIG.Battle.FreeSpeed) end)
            end
        end
    end
    if CONFIG.Battle.AutoAbilities and data.auto ~= true and clockNow() >= lastAutoAt then
        lastAutoAt = clockNow() + 60
        pcall(function() REMOTES.Setting:FireServer("auto", true) end)
    end
end

local function playerGui()
    return LocalPlayer and LocalPlayer:FindFirstChildOfClass("PlayerGui")
end

local function infinitePaused()
    local gui = playerGui()
    local root = gui and gui:FindFirstChild("RollBrawl")
    local hud = root and root:FindFirstChild("HUD")
    local paused = hud and hud:FindFirstChild("InfinitePaused")
    return paused and paused.Visible == true or false
end

local function ensureInfinite()
    if not CONFIG.Farm.EnterInfinite then return end
    if clockNow() < lastFarmAt then return end

    if CONFIG.Farm.ResumeIfPaused and infinitePaused() then
        lastFarmAt = clockNow() + 12
        pcall(function() REMOTES.Setting:FireServer("hold", false) end)
        state.LastAction = "Infinite resumed"
        return
    end

    local worldUI = MODULES.WorldUI
    if not worldUI or type(worldUI.Want) ~= "function" then return end
    local ok, wantsWorld = pcall(worldUI.Want)
    if ok and wantsWorld == true and type(MODULES.UI.EnterInfinite) == "function" then
        lastFarmAt = clockNow() + 15
        pcall(MODULES.UI.EnterInfinite)
        state.LastAction = "Infinite entry requested"
    end
end

-- ============================================================
-- NON-BLOCKING REMOTE WORKERS
-- ============================================================

local function launchWorker(name, fn, meta)
    if WORKERS[name] then return false end
    local worker = {Done = false, StartedAt = clockNow(), Meta = meta}
    WORKERS[name] = worker
    task.spawn(function()
        worker.Ok, worker.Result = pcall(fn)
        worker.Done = true
        worker.FinishedAt = clockNow()
    end)
    return true
end

local function completedWorker(name)
    local worker = WORKERS[name]
    if not worker or not worker.Done then return nil end
    WORKERS[name] = nil
    return worker
end

local function requestFunction()
    local requestFn = GEN and (GEN.request or GEN.http_request)
    if type(requestFn) ~= "function" and _G then
        requestFn = _G.request or _G.http_request
    end
    if type(requestFn) ~= "function" and GEN and type(GEN.syn) == "table" then
        requestFn = GEN.syn.request
    end
    if type(requestFn) ~= "function" and type(http) == "table" then
        requestFn = http.request
    end
    return type(requestFn) == "function" and requestFn or nil
end

local function currentWebhookUrl()
    local privateUrl = GEN and GEN.RollBrawlWebhook
    if type(privateUrl) == "string" and string.find(privateUrl, "https://discord.com/api/webhooks/", 1, true) == 1 then
        return privateUrl
    end
    return CONFIG.Notify.WebhookURL
end

local function postWebhook(content)
    local webhookUrl = currentWebhookUrl()
    if not CONFIG.Notify.Enabled
        or type(webhookUrl) ~= "string"
        or webhookUrl == ""
        or string.find(webhookUrl, "REPLACE_WITH_", 1, true) then
        state.LastWebhook = "not_configured"
        return false
    end
    local body = HttpService:JSONEncode({content = content})
    local requestFn = requestFunction()
    if requestFn then
        local ok, response = pcall(requestFn, {
            Url = webhookUrl,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = body,
        })
        if ok then
            local statusCode = type(response) == "table" and tonumber(response.StatusCode or response.Status) or nil
            if not statusCode or (statusCode >= 200 and statusCode < 300) then
                state.LastWebhook = "sent"
                return true
            end
            state.LastWebhook = "http_" .. tostring(statusCode)
            return false
        end
        state.LastWebhook = "request_error"
        return false
    end

    -- Fallback for environments that allow Roblox HttpService HTTP requests.
    local ok = pcall(function()
        HttpService:PostAsync(webhookUrl, body, Enum.HttpContentType.ApplicationJson)
    end)
    state.LastWebhook = ok and "sent" or "http_unavailable"
    return ok
end

local function heroDisplayName(key)
    local definition = MODULES.Defs.Chars and MODULES.Defs.Chars[key]
    if type(definition) == "table" and type(definition.name) == "string" then return definition.name end
    return tostring(key)
end

local function notifyHighStars(found, source)
    if type(found) ~= "table" or #found == 0 then return end
    local lines = {}
    for _, hero in ipairs(found) do
        lines[#lines + 1] = string.format("• **%s — %d★** (`%s`)", hero.Name, hero.Stars, hero.Key)
    end
    local message = "🌟 **6★+ FIGHTER FOUND**\nAccount: `" .. safeText(LocalPlayer and LocalPlayer.Name) .. "`" ..
        "\nSource: " .. safeText(source) .. "\n" .. table.concat(lines, "\n") ..
        "\nPlace: `" .. tostring(game.PlaceId) .. "`"
    task.spawn(function() postWebhook(message) end)
end

local function heroKeyFromResult(item)
    if type(item) == "string" then
        if MODULES.Defs.Chars and MODULES.Defs.Chars[item] then return item end
        return nil
    end
    if type(item) ~= "table" then return nil end
    local key = item.key or item.Key or item.id or item.Id or item.char
    if type(key) == "string" and MODULES.Defs.Chars and MODULES.Defs.Chars[key] then return key end
    if type(item.name) == "string" then
        local target = string.lower(item.name)
        for candidate, definition in pairs(MODULES.Defs.Chars or {}) do
            if type(definition) == "table" and type(definition.name) == "string" and string.lower(definition.name) == target then
                return candidate
            end
        end
    end
    return nil
end

local function highStarsFromResults(results, data)
    local found = {}
    local seen = {}
    if type(results) ~= "table" then return found end
    for _, item in ipairs(results) do
        local key = heroKeyFromResult(item)
        if key and not seen[key] then
            local stars = getStarRank(key, data, item)
            if stars >= 6 then
                seen[key] = true
                found[#found + 1] = {Key = key, Name = heroDisplayName(key), Stars = stars}
            end
        end
    end
    return found
end

-- Stable fingerprint of hero ownership/duplicate/evolution state. Hero levels and
-- XP are deliberately excluded because normal farming changes them independently.
local function fingerprintValue(value, depth)
    local valueType = type(value)
    if valueType ~= "table" then
        return valueType .. ":" .. tostring(value)
    end
    if (depth or 0) >= 2 then return "table" end

    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)

    local parts = {}
    for _, key in ipairs(keys) do
        parts[#parts + 1] = tostring(key) .. "=" .. fingerprintValue(value[key], (depth or 0) + 1)
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function summonInventoryFingerprint(data)
    local keys = {}
    for key in pairs(MODULES.Defs.Chars or {}) do
        if type(key) == "string" then keys[#keys + 1] = key end
    end
    table.sort(keys)

    local parts = {}
    for _, key in ipairs(keys) do
        local owned = type(data.owned) == "table" and data.owned[key] or nil
        local dupes = type(data.dupes) == "table" and data.dupes[key] or nil
        local evo = type(data.evo) == "table" and data.evo[key] or nil
        if owned ~= nil or dupes ~= nil or evo ~= nil then
            parts[#parts + 1] = key
                .. "|o=" .. fingerprintValue(owned, 0)
                .. "|d=" .. fingerprintValue(dupes, 0)
                .. "|e=" .. fingerprintValue(evo, 0)
        end
    end
    return table.concat(parts, ";")
end

local function detachSummonWorker(worker, reason, retryDelay)
    if not worker then return end
    worker.Detached = true
    worker.DetachReason = reason
    ORPHANED_SUMMONS[#ORPHANED_SUMMONS + 1] = worker
    if WORKERS.Summon == worker then WORKERS.Summon = nil end
    state.LastSummon = reason
    lastSummonAt = clockNow() + (retryDelay or CONFIG.Summon.RetryAfterFailure)
end

local function processOrphanedSummons(data)
    for index = #ORPHANED_SUMMONS, 1, -1 do
        local worker = ORPHANED_SUMMONS[index]
        if worker.Done then
            local response = worker.Result
            if worker.Ok and type(response) == "table" and response.ok == true then
                local results = type(response.results) == "table" and response.results or {}
                local currentData = getData() or data
                local found = highStarsFromResults(results, currentData)
                if #found > 0 then
                    notifyHighStars(found, "Delayed Standard summon response")
                end
                state.LastSummon = "delayed response later confirmed " .. tostring(#results) .. " result(s)"
            end
            table.remove(ORPHANED_SUMMONS, index)
        end
    end
end

-- ============================================================
-- SUMMONS: STANDARD BANNER ONLY
-- ============================================================

local function startSummon(count, isFree, featured, tierId, cost, data)
    local paidFlag = isFree and "free" or nil
    local startedAt = clockNow()
    local meta = {
        Count = count,
        IsFree = isFree,
        Cost = cost or 0,
        GemsBefore = tonumber(data and data.gems),
        InventoryBefore = summonInventoryFingerprint(data or {}),
        StartedAt = startedAt,
        LastWatchAt = startedAt,
        LastObservedSignature = summonInventoryFingerprint(data or {}),
        LastObservedGems = tonumber(data and data.gems),
        StableNoEffectObservations = 0,
        StableEffectObservations = 0,
        TimedOut = false,
    }
    local started = launchWorker("Summon", function()
        return REMOTES.Roll:InvokeServer(count, nil, paidFlag, featured, isFree and nil or tierId)
    end, meta)
    if not started then return end
    lastSummonAt = startedAt + (isFree and 12 or CONFIG.Summon.RetryAfterSuccess)
    state.LastAction = isFree and "Daily free Standard summon requested" or "Standard summon requested"
    state.LastSummon = "request in flight"
end

local function runSummon(data)
    if not CONFIG.Summon.Enabled or WORKERS.Summon or clockNow() < lastSummonAt then return end
    local gems = tonumber(data.gems)
    if not gems then return end

    local banner = MODULES.BannerUI
    local defs = MODULES.Defs
    local featured = nil
    if type(banner.FeaturedNow) == "function" then
        local ok, value = pcall(banner.FeaturedNow)
        if ok and type(value) == "string" and defs.Chars[value] then featured = value end
    end

    if CONFIG.Summon.UseDailyFreePull and type(defs.FreeLeft) == "function" and type(banner.Now) == "function" then
        local nowOk, serverNow = pcall(banner.Now)
        if nowOk then
            local freeOk, freeLeft = pcall(defs.FreeLeft, data, serverNow)
            if freeOk and type(freeLeft) == "number" and freeLeft <= 0 then
                startSummon(10, true, featured, nil, 0, data)
                return
            end
        end
    end

    local tierId = nil
    if type(banner.TierId) == "function" then
        local ok, value = pcall(banner.TierId)
        if ok and type(value) == "string" then tierId = value end
    end

    local tier = nil
    if type(banner.Tier) == "function" then
        local ok, value = pcall(banner.Tier)
        if ok and type(value) == "table" then tier = value end
    elseif type(defs.Tier) == "function" and tierId then
        local ok, value = pcall(defs.Tier, tierId)
        if ok and type(value) == "table" then tier = value end
    end

    if type(defs.SummonCost) ~= "function" then return end
    local selectedCount, selectedCost
    for _, count in ipairs(CONFIG.Summon.PullSizes) do
        local ok, cost = pcall(defs.SummonCost, data, count, nil, tier)
        if ok and type(cost) == "number" and cost <= gems then
            selectedCount, selectedCost = count, cost
            break
        end
    end
    if not selectedCount then
        lastSummonAt = clockNow() + CONFIG.Summon.RetryWhenShort
        return
    end
    if not CONFIG.Summon.SpendAllNormalGems then
        selectedCount = 1
        local ok, cost = pcall(defs.SummonCost, data, 1, nil, tier)
        selectedCost = ok and tonumber(cost) or selectedCost
    end
    startSummon(selectedCount, false, featured, tierId, selectedCost, data)
end

local function processSummonWorker(data)
    local active = WORKERS.Summon
    if active and not active.Done then
        local meta = active.Meta or {}
        local age = clockNow() - (meta.StartedAt or active.StartedAt or clockNow())

        if age >= CONFIG.Summon.RequestTimeout then
            if not meta.TimedOut then
                meta.TimedOut = true
                state.LastSummon = "slow server response; checking hero inventory before retry"
            end

            if clockNow() - (meta.LastWatchAt or 0) >= CONFIG.Summon.WatchdogPoll then
                meta.LastWatchAt = clockNow()
                local currentSignature = summonInventoryFingerprint(data)
                local currentGems = tonumber(data.gems)

                if currentSignature ~= meta.InventoryBefore then
                    if currentSignature == meta.LastObservedSignature then
                        meta.StableEffectObservations = (meta.StableEffectObservations or 0) + 1
                    else
                        meta.StableEffectObservations = 1
                    end
                    meta.StableNoEffectObservations = 0
                else
                    meta.StableEffectObservations = 0
                    local noObservedDebit = currentGems ~= nil
                        and meta.GemsBefore ~= nil
                        and (meta.GemsBefore - currentGems) <= 0
                    if noObservedDebit and currentGems == meta.LastObservedGems then
                        meta.StableNoEffectObservations = (meta.StableNoEffectObservations or 0) + 1
                    else
                        meta.StableNoEffectObservations = 0
                    end
                end

                meta.LastObservedSignature = currentSignature
                meta.LastObservedGems = currentGems

                if (meta.StableEffectObservations or 0) >= CONFIG.Summon.StableEffectSamples then
                    -- Hero inventory changed while the request was pending. That is
                    -- stronger evidence of a completed pull than the noisy gem delta.
                    detachSummonWorker(
                        active,
                        "pull effect observed in inventory; releasing delayed response and continuing",
                        CONFIG.Summon.RetryAfterSuccess
                    )
                    return
                end

                if age >= CONFIG.Summon.AmbiguousGrace
                    and (meta.StableNoEffectObservations or 0) >= CONFIG.Summon.StableNoEffectSamples then
                    -- No inventory mutation and no debit across stable observations:
                    -- allow a retry after quarantine. A late response is retained
                    -- separately so a high-star result can still trigger its alert.
                    detachSummonWorker(
                        active,
                        "no purchase effect observed after quarantine; retrying one request",
                        CONFIG.Summon.RetryAfterFailure
                    )
                    return
                end
            end
        end
        return
    end

    local worker = completedWorker("Summon")
    if not worker then return end
    local response = worker.Result
    if not worker.Ok then
        state.LastSummon = "error: " .. safeText(response)
        lastSummonAt = clockNow() + CONFIG.Summon.RetryAfterFailure
        return
    end
    if type(response) ~= "table" or response.ok ~= true then
        local message = type(response) == "table" and response.msg or "invalid response"
        state.LastSummon = "rejected: " .. safeText(message)
        lastSummonAt = clockNow() + CONFIG.Summon.RetryAfterFailure
        return
    end

    local results = type(response.results) == "table" and response.results or {}
    local currentData = getData() or data
    local found = highStarsFromResults(results, currentData)
    if #found > 0 then notifyHighStars(found, "Standard summon (" .. tostring(worker.Meta and worker.Meta.Count or #results) .. " pull)") end

    state.LastSummon = "accepted " .. tostring(worker.Meta and worker.Meta.Count or #results) .. " pull(s)"
    lastSummonAt = clockNow() + CONFIG.Summon.RetryAfterSuccess
end

-- ============================================================
-- AUTO CLAIMS: CALL SHAPES COPIED FROM THE GAME'S MENUS CLIENT
-- ============================================================

local function milestoneReady(data, item)
    if type(item) ~= "table" or item.id == nil or type(MODULES.Meta.MilestoneProgress) ~= "function" then return false end
    if type(data.ms) == "table" and truthy(data.ms[item.id]) then return false end
    local goal = tonumber(item.goal)
    if not goal then return false end
    local ok, progress = pcall(MODULES.Meta.MilestoneProgress, data, item)
    return ok and tonumber(progress) ~= nil and tonumber(progress) >= goal
end

local function nextClaim(data)
    local meta = MODULES.Meta
    local ok, claimable = false, nil
    if type(meta.Claimable) == "function" then ok, claimable = pcall(meta.Claimable, data) end
    if ok and type(claimable) == "table" then
        if truthy(claimable.daily) then return "daily", nil, "daily" end
        if truthy(claimable.missions) then return "all", nil, "missions" end
        if truthy(claimable.index) then
            for _, item in ipairs(type(meta.IndexRewards) == "table" and meta.IndexRewards or {}) do
                if milestoneReady(data, item) then return "milestone", item.id, "index" end
            end
        end
        if truthy(claimable.milestones) then
            for _, item in ipairs(type(meta.Achievements) == "table" and meta.Achievements or {}) do
                if milestoneReady(data, item) then return "milestone", item.id, "achievement" end
            end
        end
    end

    -- Fallback: inspect the actual client-defined reward arrays even when the
    -- compact Claimable badge did not update yet.
    for _, item in ipairs(type(meta.IndexRewards) == "table" and meta.IndexRewards or {}) do
        if milestoneReady(data, item) then return "milestone", item.id, "index" end
    end
    for _, item in ipairs(type(meta.Achievements) == "table" and meta.Achievements or {}) do
        if milestoneReady(data, item) then return "milestone", item.id, "achievement" end
    end
    return nil
end

local function runClaims(data)
    if not CONFIG.Rewards.Enabled or WORKERS.Claim or clockNow() < lastClaimAt then return end
    local action, id, label = nextClaim(data)
    if not action then return end

    launchWorker("Claim", function()
        if id ~= nil then return REMOTES.Claim:InvokeServer(action, id) end
        return REMOTES.Claim:InvokeServer(action)
    end, {Action = action, Id = id, Label = label})
    lastClaimAt = clockNow() + CONFIG.Rewards.RetryDelay
end

local function processClaimWorker()
    local worker = completedWorker("Claim")
    if not worker then return end
    local response = worker.Result
    if worker.Ok and type(response) == "table" and response.ok == true then
        state.LastClaim = safeText(worker.Meta and worker.Meta.Label or "reward") .. " claimed"
        lastClaimAt = clockNow() + 2
    else
        state.LastClaim = "claim not accepted"
        lastClaimAt = clockNow() + CONFIG.Rewards.FailedRetryDelay
    end
end

-- ============================================================
-- CODES: EXACT MENUS CALL SHAPE Code(code)
-- ============================================================

local function runCodes(data)
    if not CONFIG.Codes.Enabled or WORKERS.Code or clockNow() < lastCodeAt then return end
    local level = tonumber(data.level)
    if not level then return end

    while NEXT_CODE <= #CONFIG.Codes do
        local entry = CONFIG.Codes[NEXT_CODE]
        if CODE_ATTEMPTED[entry.Code] then
            NEXT_CODE = NEXT_CODE + 1
        elseif level >= entry.Level then
            local code = entry.Code
            launchWorker("Code", function()
                return REMOTES.Code:InvokeServer(code)
            end, entry)
            lastCodeAt = clockNow() + CONFIG.Codes.RetryDelay
            state.LastAction = "Code redemption requested: " .. code
            return
        else
            -- Codes are ordered by their level gate; later entries may require
            -- the same or a higher level, so stop until the account levels up.
            return
        end
    end
end

local function processCodeWorker()
    local worker = completedWorker("Code")
    if not worker then return end
    local code = worker.Meta and worker.Meta.Code or "unknown"
    CODE_ATTEMPTED[code] = true
    NEXT_CODE = NEXT_CODE + 1
    local response = worker.Result
    if worker.Ok and type(response) == "table" and response.ok == true then
        state.LastCode = code .. " redeemed"
    else
        state.LastCode = code .. " already used / expired / rejected"
    end
    lastCodeAt = clockNow() + CONFIG.Codes.RetryDelay
end

-- ============================================================
-- AUTOMATIC STAR DUPLICATE UPGRADES
-- ============================================================

local function runStarUpgrade(data, targetTeam)
    if not CONFIG.StarUpgrade.Enabled or WORKERS.Upgrade or WORKERS.Summon or clockNow() < lastUpgradeAt then return end
    if type(targetTeam) ~= "table" then return end

    local dupes = type(data.dupes) == "table" and data.dupes or {}
    for _, key in ipairs(targetTeam) do
        local stars = getStarRank(key, data)
        local duplicateCount = readMapCount(dupes[key]) or 0
        if stars > 0 and stars < 6 and duplicateCount >= CONFIG.StarUpgrade.MinDuplicateCount then
            launchWorker("Upgrade", function()
                return REMOTES.Level:InvokeServer("dupe", key)
            end, {Key = key, BeforeStars = stars, DuplicateCount = duplicateCount})
            lastUpgradeAt = clockNow() + CONFIG.StarUpgrade.RetryDelay
            return
        end
    end
end

local function processUpgradeWorker(data)
    local worker = completedWorker("Upgrade")
    if not worker then return end
    local key = worker.Meta and worker.Meta.Key
    local response = worker.Result
    if worker.Ok and type(response) == "table" and response.ok == true then
        local currentData = getData() or data
        local newStars = tonumber(response.stars) or getStarRank(key, currentData)
        state.LastAction = "Star upgrade accepted for " .. safeText(key) .. " -> " .. tostring(newStars) .. " stars"
        if newStars >= 6 then
            notifyHighStars({{Key = key, Name = heroDisplayName(key), Stars = newStars}}, "Automatic duplicate/star upgrade")
        end
        lastUpgradeAt = clockNow() + CONFIG.StarUpgrade.RetryDelay
    else
        -- The client exposes the dupe request, but the server decides whether
        -- the duplicate threshold/upgrade conditions are met. Cool down rather
        -- than repeatedly probing an ineligible hero.
        lastUpgradeAt = clockNow() + CONFIG.StarUpgrade.FailureRetryDelay
    end
end

-- ============================================================
-- MAIN FARM LOOP
-- ============================================================

local function processWorkers(data)
    processOrphanedSummons(data)
    processSummonWorker(data)
    processClaimWorker()
    processCodeWorker()
    processUpgradeWorker(data)
end

local function runCycle()
    cycleCount = cycleCount + 1
    state.Cycles = cycleCount

    if not initialize() then return end
    local data = getData()
    if not data then setError("Player data unavailable"); return end
    clearError()

    ensureBattleSettings(data)

    local teamConfirmed = runTeam(data)
    if teamConfirmed then
        ensureInfinite()
    end

    -- Rewards and level-gated codes first, so free rewards can fund Standard pulls.
    runClaims(data)
    runCodes(data)

    local targetTeam = state.TargetTeam
    runStarUpgrade(data, targetTeam)
    processWorkers(data)

    -- Run one Standard pull at a time; the server response is consumed before
    -- another purchase can start.
    runSummon(data)

    state.Running = running
    state.Player = LocalPlayer and LocalPlayer.Name or "unknown"
    state.Gems = tonumber(data.gems)
    state.AccountLevel = tonumber(data.level)
    state.Wave = tonumber(data.wave)
    state.Ore = tonumber(data.ore)
    state.Team = data.team or {}
    state.ConfirmedOwnedHeroes = #collectHeroKeys(data)
end

local function start()
    if running then return end
    running = true
    state.Running = true
    runToken = runToken + 1
    local token = runToken

    task.spawn(function()
        while running and token == runToken do
            local ok, err = pcall(runCycle)
            if not ok then setError(err) end
            task.wait(CONFIG.LoopDelay)
        end
        if token == runToken then
            running = false
            state.Running = false
        end
    end)
end

local function stop()
    running = false
    state.Running = false
    runToken = runToken + 1
    state.LastAction = "Stopped"
end

local function status()
    local data = initialized and getData() or nil
    return {
        Version = VERSION,
        Running = running,
        Mode = CONFIG.Farm.Mode,
        Cycles = cycleCount,
        Player = LocalPlayer and LocalPlayer.Name or "unknown",
        Gems = data and tonumber(data.gems) or state.Gems,
        AccountLevel = data and tonumber(data.level) or state.AccountLevel,
        Wave = data and tonumber(data.wave) or state.Wave,
        Ore = data and tonumber(data.ore) or state.Ore,
        Team = data and (data.team or {}) or state.Team,
        TargetTeam = state.TargetTeam,
        ConfirmedOwnedHeroes = data and #collectHeroKeys(data) or state.ConfirmedOwnedHeroes,
        LastAction = state.LastAction,
        LastSummon = state.LastSummon,
        SummonRequestState = WORKERS.Summon and (WORKERS.Summon.Done and "response_ready" or "request_pending") or "idle",
        DelayedSummonResponses = #ORPHANED_SUMMONS,
        LastClaim = state.LastClaim,
        LastCode = state.LastCode,
        LastWebhook = state.LastWebhook,
        WebhookConfigured = type(currentWebhookUrl()) == "string"
            and currentWebhookUrl() ~= ""
            and not string.find(currentWebhookUrl(), "REPLACE_WITH_", 1, true),
        LastError = state.LastError,
        AutoSellHeroes = "Unavailable: the discovered AutoSell client feature is gear-only; no hero-sell request is sent.",
        XpScrolls = "Disabled: exact scroll arguments are not present in the supplied callsite evidence.",
    }
end

GEN.RollBrawlHeadless = {
    Start = start,
    Stop = stop,
    Status = status,
    Config = CONFIG,
    Version = VERSION,
}

print("[RB-FARM] Headless farm v" .. VERSION .. " loaded; auto-start enabled. Mode=INFINITE_ONLY; summon watchdog active; no movement.")
if CONFIG.AutoStart then
    task.defer(start)
end
