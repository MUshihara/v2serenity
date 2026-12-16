--[[
    ROLL BRAWL / ANIME PIXEL LEGENDS - UNIFIED HEADLESS FARM
    Version: 3.9-FINAL (Raid rb_twin + Story + Infinite, Separate Webhooks, DragonBun/ShavedIce Kitchen)
]]

local VERSION = "3.9-FINAL"
local GEN = (type(getgenv) == "function" and getgenv()) or _G

if type(GEN.RollBrawlHeadless) == "table" and type(GEN.RollBrawlHeadless.Stop) == "function" then
    pcall(GEN.RollBrawlHeadless.Stop)
end

local CONFIG = {
    AutoStart = true,
    LoopDelay = 4.5,
    AntiAFK = true,

    -- Logging & dumping disabled by default for quiet endless runs across all accounts
    Log = {
        Enabled = false,
        Console = false,
        SaveToFile = false,
        FileName = "RollBrawl_Farm_Diagnostics.log",
        DumpFileName = "RollBrawl_Module_Dump.txt",
        MaxEntries = 200,
        RepeatInterval = 30,
        FlushInterval = 10,
    },

    Farm = {
        Mode = "RAID(rb_twin) > STORY > INFINITE_LOBBY",
        ResumeInfiniteIfPaused = true,
    },

    Raid = {
        Enabled = true,
        Boss = "rb_twin",
        MaxDifficulty = 3,          -- 1 = Normal (~56.7k), 2 = Nightmare (~130.4k), 3 = Abyss (~255.2k)
        PowerBuffer = 1.05,         -- 5% safety margin above visible UI recommended power
        RecheckSeconds = 1200,      -- 20 minutes recheck when account has not reached Difficulty 1 yet
        FailPauseSeconds = 1200,    -- 20 minutes pause after defeat / giveup
        LoopDelay = 2.0,
        StartTimeout = 14.0,
        LobbyTimeout = 15.0,
    },

    WorldBoss = {
        Enabled = false,
        RetryDelay = 45,
        PollDelay = 20,
    },

    Tutorial = {
        Enabled = true,
        PullRetryDelay = 12,
        DoneRetryDelay = 25,
    },

    Story = {
        Enabled = true,
        PowerSlack = 5000,
        MinBattleSeconds = 28.0,
        ResultGrace = 2.5,
        StartTimeout = 105,
        RetryDelay = 10,
        FailPauseSeconds = 600,
        FarmPreviousOnFail = false,
        LeaveRetryDelay = 6,
    },

    Revive = {
        Enabled = true,
        UseTokenInSpecialModes = true,
        FallbackAction = "giveup",
        RetryDelay = 5,
    },

    Gear = {
        Enabled = true,
        MinPowerGain = 0.01,
        MaxSimCandidates = 25,
        AutoSalvage = true,
        SellMaxRarity = 2,
        RetryDelay = 25,
        SalvageDelay = 30,
    },

    Leveling = {
        Enabled = true,
        MinStars = 6,
        Batch = 10,
        RetryDelay = 20,
    },

    Crest = {
        Enabled = true,
        OnlyMythicOrSecret = true,
        UpgradeMythicToSecret = true,
        FallbackMinRarity = 4,
        MaxRollsPerRun = 30,
        StepDelay = 0.35,
        RetryDelay = 15,
    },

    Evolve = {
        Enabled = true,
        MinStars = 6,
        AutoCraftMedals = true,
        OnlyTopTeam = false,
        RetryDelay = 25,
    },

    Ramen = {
        Enabled = true,
        AutoCraft = true,
        AllowedDishes = {"dragonbun", "shavedice"},
        RetryDelay = 30,
    },

    Pets = {
        Enabled = true,
        MaxSlots = 3,
        AutoHatchInventory = true,
        MaxHatchBatch = 5,
        AutoEquipAllSlots = true,
        EquipCooldown = 25,
        AutoLockMinRarity = 3,
        AutoFuse = true,
        MaxFuseStar = 4,
        AutoSell = false,
        KeepMinRarity = 3,
        RetryDelay = 12,
    },

    Auction = {
        SnipeEnabled = false,
        AutoClaim = true,
        ClaimDelay = 60,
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
        PullSizes = {50, 10},
        RetryAfterSuccess = 3,
        RetryAfterFailure = 5,
        RetryAfterAmbiguous = 2,
        RetryWhenShort = 6,
        RequestTimeout = 12,
        AmbiguousGrace = 20,
        WatchdogPoll = 3,
        StandardGemCostPerPullFallback = 100,
    },

    Rewards = {
        Enabled = true,
        RetryDelay = 8,
        FailedRetryDelay = 90,
    },

    Codes = {
        Enabled = true,
        RetryDelay = 8,
        {Code = "50KCCU", Level = 30},
        {Code = "100KCCU", Level = 40},
        {Code = "150KCCU", Level = 50},
        {Code = "200KCCU", Level = 50},
        {Code = "310KCCU", Level = 55},
    },

    StarUpgrade = {
        Enabled = true,
        MinDuplicateCount = 1,
        OnlyTopTeam = true,
        RetryDelay = 120,
        FailureRetryDelay = 300,
    },

    Notify = {
        Enabled = true,
        SummonWebhookURL = "https://discord.com/api/webhooks/1581495781129715872/Kf9x7Lr-yi76kdnWdQCWx5ehsukmp6bUJWNiwBhk64Oc3ffhl_SzoBHqycv7A772zDEx",
        DropWebhookURL = "https://discord.com/api/webhooks/1582555075421671494/E2zxlM1BcTE97ihP6BJHPMOfd9pbiWVY18NaMvIHH3brfeU-xoIeFFJ38XYm9alDPng6",
    },
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

local RUNTIME = {
    Running = false,
    Initialized = false,
    AntiAfkConnected = false,
    CycleCount = 0,
    RunToken = 0,
    LastError = nil,
    LastErrorAt = 0,
    LastSummonAt = 0,
    LastTeamAt = 0,
    LastSpeedAt = 0,
    LastAutoAt = 0,
    LastUpgradeAt = 0,
    LastFarmAt = 0,
    LastClaimAt = 0,
    LastCodeAt = 0,
    LastReviveAt = 0,
    LastEvolveAt = 0,
    LastRamenAt = 0,
    LastPetAt = 0,
    LastAuctionAt = 0,
    LastInfiniteResumeAt = 0,
    NextCode = 1,
    TutorialNextTry = 0,
    MaintenanceIndex = 1,
}

local STATE = {
    Version = VERSION,
    Running = false,
    Mode = CONFIG.Farm.Mode,
    LastError = nil,
    LastAction = "Starting",
    LastSummon = nil,
    SummonDecision = "Waiting for player data",
    SelectedPullSize = nil,
    SelectedPullCost = nil,
    LastClaim = nil,
    LastCode = nil,
    LastSummonWebhook = nil,
    LastDropWebhook = nil,
    LastRevive = nil,
    LastGear = nil,
    LastCrest = nil,
    LastEvolve = nil,
    LastRamen = nil,
    LastPet = nil,
    LastAuction = nil,
    LastRaid = "monitoring",
    LastTeam = {},
    Cycles = 0,
}

local MODULES = {}
local REMOTES = {}
local CONNECTIONS = {}
local OPTIONAL_MODULE_STATE = {}
local OPTIONAL_MODULE_RETRY_AT = {}
local OPTIONAL_MODULE_DEFS = {}
local WORKERS = {}
local ORPHANED_SUMMONS = {}
local CODE_ATTEMPTED = {}
local HIGH_STAR_LAST_ALERT = {}
local RARE_DROP_LAST_ALERT = {}
local SALVAGE_ACTION_CACHE = nil
local RAMEN_ACTION_CACHE = nil
local EVOLVE_ACTION_CACHE = nil
local CREST_USE_ROLL_FALLBACK = false
local SESSION_PET_SLOTS = {}
local SESSION_PET_EQUIP_COOLDOWN = {}
local SESSION_LOCKED_PETS = {}

local RAID_STATE = {
    InLobby = false,
    InRaid = false,
    LobbySince = 0,
    LastLobbyStartTry = 0,
    BusyUntil = 0,
    LastEndTick = 0,
    CooldownUntil = 0,
    CooldownReason = nil,
    ActiveDiff = nil,
    BlockedDiff = {},
    TeamUnits = {},
    ListenersAttached = false,
}

local UI_CACHE = {
    NextScanAt = 0,
    Root = nil,
    InfinitePaused = nil,
    RevivePanel = nil,
}

local DIFF_NAMES = {
    [1] = "Normal",
    [2] = "Nightmare",
    [3] = "Abyss",
}

local function clockNow()
    return os.clock()
end

local function safeText(value)
    return tostring(value or "")
end

local LOG_BUFFER = {}
GEN.RollBrawlLogs = LOG_BUFFER

local function logEvent()
end

local function flushLogFile()
    return true
end

local function setupAntiAfk()
    if not CONFIG.AntiAFK or RUNTIME.AntiAfkConnected or not LocalPlayer then return end
    RUNTIME.AntiAfkConnected = true
    pcall(function()
        local vu = game:GetService("VirtualUser")
        LocalPlayer.Idled:Connect(function()
            pcall(function()
                vu:CaptureController()
                vu:ClickButton2(Vector2.new())
            end)
        end)
    end)
end

local function setError(message)
    RUNTIME.LastError = safeText(message)
    STATE.LastError = RUNTIME.LastError
    RUNTIME.LastErrorAt = clockNow()
end

local function clearError()
    RUNTIME.LastError = nil
    STATE.LastError = nil
end

local function getChild(parent, name)
    if not parent then return nil end
    return parent:FindFirstChild(name)
end

local function requireModule(folder, name, searchDeep)
    local instance = getChild(folder, name)
    if not instance and searchDeep then
        instance = ReplicatedStorage:FindFirstChild(name, true)
        if not instance and LocalPlayer then
            local ps = LocalPlayer:FindFirstChildOfClass("PlayerScripts")
            if ps then instance = ps:FindFirstChild(name, true) end
        end
    end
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

local function loadOptionalModule(name, folder, moduleName, searchDeep)
    local status = OPTIONAL_MODULE_STATE[name]
    if status == "loading" or status == "loaded" or status == "absent" then return end
    if clockNow() < (OPTIONAL_MODULE_RETRY_AT[name] or 0) then return end

    OPTIONAL_MODULE_STATE[name] = "loading"
    task.spawn(function()
        local module, err = requireModule(folder, moduleName or name, searchDeep)
        if module then
            MODULES[name] = module
            OPTIONAL_MODULE_STATE[name] = "loaded"
            OPTIONAL_MODULE_RETRY_AT[name] = nil
        elseif searchDeep then
            OPTIONAL_MODULE_STATE[name] = "absent"
            OPTIONAL_MODULE_RETRY_AT[name] = math.huge
        else
            OPTIONAL_MODULE_STATE[name] = "unavailable: " .. safeText(err)
            OPTIONAL_MODULE_RETRY_AT[name] = clockNow() + 60
        end
    end)
end

local function startOptionalModules(client, shared)
    OPTIONAL_MODULE_DEFS = {
        {"BannerUI", client},
        {"Clock", client},
        {"WorldUI", client, "WorldUI", true},
        {"TutorialUI", client},
        {"Meta", shared},
        {"Menus", client},
        {"LevelUI", client},
        {"StoryUI", client},
        {"SharedStory", shared, "Story"},
        {"SharedRaid", shared, "Raid"},
        {"Equip", shared},
        {"WorldBoss", shared},
        {"Tavern", shared},
        {"ServerClock", shared},
        {"Crests", shared},
        {"Balance", shared},
        {"ReviveUI", client},
        {"EvolveUI", client},
        {"Evolve", shared},
        {"RamenUI", client},
        {"Ramen", shared},
        {"PetsUI", client},
        {"Pets", shared},
        {"AuctionUI", client},
        {"Auction", shared},
        {"Gear", shared},
    }
    for _, item in ipairs(OPTIONAL_MODULE_DEFS) do
        loadOptionalModule(item[1], item[2], item[3], item[4])
    end
end

local function refreshOptionalModules()
    for _, item in ipairs(OPTIONAL_MODULE_DEFS) do
        local status = OPTIONAL_MODULE_STATE[item[1]]
        if status ~= "loading" and status ~= "loaded" and status ~= "absent" then
            loadOptionalModule(item[1], item[2], item[3], item[4])
        end
    end
end

local function refreshOptionalRemotes()
    local optionalRemotes = {
        {"SetTeam", "RemoteEvent"},
        {"Setting", "RemoteEvent"},
        {"Claim", "RemoteFunction"},
        {"Code", "RemoteFunction"},
        {"Level", "RemoteFunction"},
        {"WorldBoss", "RemoteFunction"},
        {"Story", "RemoteFunction"},
        {"Tutorial", "RemoteFunction"},
        {"Crest", "RemoteFunction"},
        {"Gear", "RemoteFunction"},
        {"Revive", "RemoteFunction"},
        {"Evolve", "RemoteFunction"},
        {"Ramen", "RemoteFunction"},
        {"Pet", "RemoteFunction"},
        {"Auction", "RemoteFunction"},
        {"Raid", "RemoteFunction"},
        {"Party", "RemoteEvent"},
        {"Battle", "RemoteEvent"},
        {"GiveReward", "RemoteEvent"},
    }
    for _, item in ipairs(optionalRemotes) do
        if not REMOTES[item[1]] then
            REMOTES[item[1]] = findRemote(item[1], item[2])
        end
    end
end

local function getData()
    if not MODULES.UI then return nil end
    local ok, data = pcall(function() return MODULES.UI.Data() end)
    if ok and type(data) == "table" then return data end
    return nil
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

local function dumpModulesToFile()
    return ""
end

local function refreshUiCache()
    local now = clockNow()
    if now < UI_CACHE.NextScanAt and UI_CACHE.Root and UI_CACHE.Root.Parent then
        return
    end
    UI_CACHE.NextScanAt = now + 10
    local gui = LocalPlayer and LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not gui then return end

    local root = gui:FindFirstChild("RollBrawl")
    UI_CACHE.Root = root
    if not root then return end

    local hud = root:FindFirstChild("HUD")
    UI_CACHE.InfinitePaused = hud and hud:FindFirstChild("InfinitePaused") or nil
    UI_CACHE.RevivePanel = root:FindFirstChild("Revive") or (hud and hud:FindFirstChild("Revive")) or root:FindFirstChild("Revive", true)
end

local function infinitePaused()
    refreshUiCache()
    local obj = UI_CACHE.InfinitePaused
    return obj ~= nil and obj.Parent ~= nil and obj:IsA("GuiObject") and obj.Visible == true
end

local function detectStoryResultUi()
    refreshUiCache()
    local root = UI_CACHE.Root
    if not root or not root.Parent then return nil end

    for _, inst in ipairs(root:GetDescendants()) do
        if inst:IsA("TextLabel") and inst.Visible then
            local txt = string.upper(tostring(inst.Text or ""))
            if string.find(txt, "STAGE CLEAR", 1, true) then
                return "clear"
            elseif string.find(txt, "DEFEATED", 1, true) then
                return "defeat"
            end
        end
    end
    return nil
end

local function revivePromptVisible()
    local reviveUI = MODULES.ReviveUI
    if reviveUI then
        if type(reviveUI.Active) == "function" then
            local ok, v = pcall(reviveUI.Active)
            if ok and v == true then return true end
        end
        if reviveUI.Open == true then return true end
    end
    refreshUiCache()
    local obj = UI_CACHE.RevivePanel
    return obj ~= nil and obj.Parent ~= nil and obj:IsA("GuiObject") and obj.Visible == true
end

local function isEquipped(data, key)
    for _, current in ipairs(type(data.team) == "table" and data.team or {}) do
        if current == key then return true end
    end
    return false
end

local function heroIsOwned(data, key)
    if isEquipped(data, key) then return true end
    return type(data.owned) == "table" and data.owned[key] ~= nil
end

local function getStarRank(key, data)
    if type(MODULES.Defs.StarRank) ~= "function" then return 0 end
    local ok, value = pcall(
        MODULES.Defs.StarRank,
        key,
        type(data.evo) == "table" and data.evo[key] == true or false
    )
    return ok and tonumber(value) or 0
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
    if not MODULES.Defs or type(MODULES.Defs.Chars) ~= "table" then return {} end
    local function addMap(map)
        if type(map) == "table" then
            for key in pairs(map) do
                if type(key) == "string" and MODULES.Defs.Chars[key] then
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
            if type(key) == "string" and MODULES.Defs.Chars[key] then set[key] = true end
        end
    end
    local keys = {}
    for key in pairs(set) do
        if heroIsOwned(data, key) then keys[#keys + 1] = key end
    end
    return keys
end

local function buildTopTeam(data)
    if not MODULES.Meta or type(MODULES.Meta.FighterStats) ~= "function" then return nil, {} end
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
    if #candidates == 0 then return nil, candidates end

    local team = {}
    for index = 1, math.min(slots, #candidates) do
        team[index] = candidates[index].Key
    end
    return team, candidates
end

local function sameArray(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for index = 1, #a do if a[index] ~= b[index] then return false end end
    return true
end

local function runTeam(data)
    if not CONFIG.Team.Enabled then return false end
    if not REMOTES.SetTeam or not MODULES.Meta or type(MODULES.Meta.FighterStats) ~= "function" then
        return false
    end
    local target = buildTopTeam(data)
    if not target then
        return false
    end
    STATE.TargetTeam = target
    if sameArray(data.team or {}, target) then
        STATE.LastTeam = target
        return true
    end
    if clockNow() < RUNTIME.LastTeamAt then return false end

    RUNTIME.LastTeamAt = clockNow() + CONFIG.Team.RefreshDelay
    local ok = pcall(function() REMOTES.SetTeam:FireServer(target) end)
    if ok then
        STATE.LastAction = "Team update requested"
        STATE.LastTeam = target
    end
    return false
end

local function ensureBattleSettings(data)
    if not REMOTES.Setting then return end
    local defs = MODULES.Defs
    if CONFIG.Battle.FreeSpeed and type(defs.MaxSpeed) == "function" then
        local ok, maxSpeed = pcall(defs.MaxSpeed, data)
        if ok and (tonumber(maxSpeed) or 1) >= CONFIG.Battle.FreeSpeed then
            local current = MODULES.Clock and tonumber(MODULES.Clock.speed) or tonumber(data.speed)
            if current ~= CONFIG.Battle.FreeSpeed and clockNow() >= RUNTIME.LastSpeedAt then
                RUNTIME.LastSpeedAt = clockNow() + 60
                pcall(function() REMOTES.Setting:FireServer("speed", CONFIG.Battle.FreeSpeed) end)
            end
        end
    end
    if CONFIG.Battle.AutoAbilities and data.auto ~= true and clockNow() >= RUNTIME.LastAutoAt then
        RUNTIME.LastAutoAt = clockNow() + 60
        pcall(function() REMOTES.Setting:FireServer("auto", true) end)
    end
end

local function ensureInfiniteLobby()
    if not CONFIG.Farm.ResumeInfiniteIfPaused then return end
    if not REMOTES.Setting or clockNow() < RUNTIME.LastInfiniteResumeAt then return end
    if infinitePaused() then
        RUNTIME.LastInfiniteResumeAt = clockNow() + 10
        pcall(function() REMOTES.Setting:FireServer("pause", false) end)
    end
end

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

-- ============================================================================
-- SEPARATED WEBHOOKS: SUMMON WEBHOOK vs RAID DROP WEBHOOK (SECRET + LIMITED ONLY)
-- ============================================================================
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

local function isValidWebhook(url)
    return type(url) == "string"
        and url ~= ""
        and not string.find(url, "REPLACE_WITH_", 1, true)
        and string.find(url, "https://", 1, true) == 1
end

local function resolveSummonWebhookUrl()
    local override = GEN and (GEN.RollBrawlSummonWebhook or GEN.RollBrawlWebhook)
    if isValidWebhook(override) then return override end
    return CONFIG.Notify.SummonWebhookURL
end

local function resolveDropWebhookUrl()
    local override = GEN and GEN.RollBrawlDropWebhook
    if isValidWebhook(override) then return override end
    return CONFIG.Notify.DropWebhookURL
end

local function postWebhookTo(webhookUrl, payloadTable, stateKey)
    if not CONFIG.Notify.Enabled or not isValidWebhook(webhookUrl) then
        STATE[stateKey] = "not_configured"
        return false
    end
    local body = HttpService:JSONEncode(payloadTable)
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
                STATE[stateKey] = "sent"
                return true
            end
            STATE[stateKey] = "http_" .. tostring(statusCode)
            return false
        end
        STATE[stateKey] = "request_error"
        return false
    end

    local ok = pcall(function()
        HttpService:PostAsync(webhookUrl, body, Enum.HttpContentType.ApplicationJson)
    end)
    STATE[stateKey] = ok and "sent" or "http_unavailable"
    return ok
end

local function heroDisplayName(key)
    local definition = MODULES.Defs.Chars and MODULES.Defs.Chars[key]
    if type(definition) == "table" and type(definition.name) == "string" then return definition.name end
    return tostring(key)
end

local function notifyHighStars(found, source)
    if type(found) ~= "table" or #found == 0 or not CONFIG.Notify.Enabled then return end
    local webhookUrl = resolveSummonWebhookUrl()
    if not isValidWebhook(webhookUrl) then
        STATE.LastSummonWebhook = "not_configured"
        return
    end
    local nowAt = clockNow()
    local lines = {}
    for _, hero in ipairs(found) do
        local signature = tostring(hero.Key) .. "|" .. tostring(hero.Stars)
        if nowAt - (HIGH_STAR_LAST_ALERT[signature] or -math.huge) >= 120 then
            HIGH_STAR_LAST_ALERT[signature] = nowAt
            lines[#lines + 1] = string.format("• **%s — %d★** (`%s`)", hero.Name, hero.Stars, hero.Key)
        end
    end
    if #lines == 0 then return end
    local message = "🌟 **6★+ FIGHTER FOUND**\nAccount: `" .. safeText(LocalPlayer and LocalPlayer.Name) .. "`" ..
        "\nSource: " .. safeText(source) .. "\n" .. table.concat(lines, "\n") ..
        "\nPlace: `" .. tostring(game.PlaceId) .. "`"
    task.spawn(function()
        postWebhookTo(webhookUrl, {content = message}, "LastSummonWebhook")
    end)
end

-- Classify ONLY Secret Drops (SecretPiece / eq_tw_scythe) and Limited Drops (THE GOLDEN AGE / Equip.Maps[...].limited)
local function classifyRareRaidDrop(itemKey)
    if type(itemKey) ~= "string" or itemKey == "" then return nil, nil end

    local raidMod = MODULES.SharedRaid
    local equipMod = MODULES.Equip
    local defs = type(equipMod) == "table" and equipMod.Defs or nil
    local def = type(defs) == "table" and defs[itemKey] or nil
    local displayName = (type(def) == "table" and type(def.name) == "string" and def.name) or itemKey

    -- 1. Check Secret Drop (e.g. eq_tw_scythe / Fused Devil Scythe)
    if itemKey == "eq_tw_scythe" then
        return "SECRET DROP", displayName
    end
    if type(raidMod) == "table" and type(raidMod.SecretPiece) == "table" then
        for _, secretKey in pairs(raidMod.SecretPiece) do
            if secretKey == itemKey then
                return "SECRET DROP", displayName
            end
        end
    end

    -- 2. Check Limited Drop (Equip.Maps[...].limited or def.limited)
    if type(def) == "table" then
        if def.limited == true then
            return "LIMITED DROP", displayName
        end
        local maps = type(equipMod) == "table" and equipMod.Maps or nil
        local mapInfo = def.map and type(maps) == "table" and maps[def.map] or nil
        if type(mapInfo) == "table" and type(mapInfo.limited) == "table" then
            for _, limKey in pairs(mapInfo.limited) do
                if limKey == itemKey then
                    return "LIMITED DROP", displayName
                end
            end
        end
    end

    return nil, nil
end

local function notifyRareRaidDrop(itemKey, bossKey, diff)
    if not CONFIG.Notify.Enabled then return end
    local webhookUrl = resolveDropWebhookUrl()
    if not isValidWebhook(webhookUrl) then
        STATE.LastDropWebhook = "not_configured"
        return
    end

    local dropTag, displayName = classifyRareRaidDrop(itemKey)
    if not dropTag then return end

    local nowAt = clockNow()
    local sig = itemKey .. "_" .. tostring(math.floor(nowAt / 10))
    if RARE_DROP_LAST_ALERT[sig] then return end
    RARE_DROP_LAST_ALERT[sig] = nowAt

    local raidMod = MODULES.SharedRaid
    local bossName = (type(raidMod) == "table" and type(raidMod.Bosses) == "table" and type(raidMod.Bosses[bossKey]) == "table" and raidMod.Bosses[bossKey].name)
        or tostring(bossKey or CONFIG.Raid.Boss)
    local diffLabel = DIFF_NAMES[diff] or tostring(diff or "?")
    local icon = (dropTag == "SECRET DROP") and "👑" or "✨"

    local message = string.format(
        "%s **%s OBTAINED**\nAccount: `%s`\nDrop: **%s** (`%s`)\nRaid: %s (%s)\nPlace: `%s`",
        icon,
        dropTag,
        safeText(LocalPlayer and LocalPlayer.Name),
        displayName,
        itemKey,
        bossName,
        diffLabel,
        tostring(game.PlaceId)
    )

    task.spawn(function()
        postWebhookTo(webhookUrl, {content = message}, "LastDropWebhook")
    end)
end

local function scanTableForRareDrops(tbl, bossKey, diff, seen)
    if type(tbl) ~= "table" then return end
    seen = seen or {}
    if seen[tbl] then return end
    seen[tbl] = true

    for k, v in pairs(tbl) do
        if type(k) == "string" then
            notifyRareRaidDrop(k, bossKey, diff)
        end
        if type(v) == "string" then
            notifyRareRaidDrop(v, bossKey, diff)
        elseif type(v) == "table" then
            scanTableForRareDrops(v, bossKey, diff, seen)
        end
    end
end

-- ============================================================================
-- SUMMON & TUTORIAL LOGIC
-- ============================================================================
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
    local found, seen = {}, {}
    if type(results) ~= "table" then return found end
    for _, item in ipairs(results) do
        local key = heroKeyFromResult(item)
        if key and not seen[key] then
            local stars = getStarRank(key, data)
            if stars >= 6 then
                seen[key] = true
                found[#found + 1] = {Key = key, Name = heroDisplayName(key), Stars = stars}
            end
        end
    end
    return found
end

local function ownedHeroStarSnapshot(data)
    local snapshot = {}
    for _, key in ipairs(collectHeroKeys(data or {})) do
        snapshot[key] = getStarRank(key, data or {})
    end
    return snapshot
end

local function newlyOwnedHighStars(before, data)
    local found = {}
    local previous = type(before) == "table" and before or {}
    for _, key in ipairs(collectHeroKeys(data or {})) do
        local stars = getStarRank(key, data or {})
        if stars >= 6 and (tonumber(previous[key]) or 0) < 6 then
            found[#found + 1] = {Key = key, Name = heroDisplayName(key), Stars = stars}
        end
    end
    return found
end

local function summonInventoryFingerprint(data)
    local ownedCount, dupeTotal, evoCount = 0, 0, 0
    if type(data.owned) == "table" then
        for _ in pairs(data.owned) do ownedCount = ownedCount + 1 end
    end
    if type(data.dupes) == "table" then
        for _, v in pairs(data.dupes) do
            dupeTotal = dupeTotal + (readMapCount(v) or 0)
        end
    end
    if type(data.evo) == "table" then
        for _, v in pairs(data.evo) do
            if v == true then evoCount = evoCount + 1 end
        end
    end
    return tostring(ownedCount) .. ":" .. tostring(dupeTotal) .. ":" .. tostring(evoCount)
end

local function detachSummonWorker(worker, reason, retryDelay)
    if not worker then return end
    worker.Detached = true
    worker.DetachReason = reason
    ORPHANED_SUMMONS[#ORPHANED_SUMMONS + 1] = worker
    while #ORPHANED_SUMMONS > 50 do
        table.remove(ORPHANED_SUMMONS, 1)
    end
    if WORKERS.Summon == worker then WORKERS.Summon = nil end
    STATE.LastSummon = reason
    RUNTIME.LastSummonAt = clockNow() + (retryDelay or CONFIG.Summon.RetryAfterFailure)
end

local function processOrphanedSummons(data)
    for index = #ORPHANED_SUMMONS, 1, -1 do
        local worker = ORPHANED_SUMMONS[index]
        if worker.Done then
            local response = worker.Result
            if worker.Ok and type(response) == "table" and response.ok == true then
                local results = type(response.results) == "table" and response.results or {}
                local found = highStarsFromResults(results, getData() or data)
                if #found > 0 then notifyHighStars(found, "Delayed Standard summon response") end
                STATE.LastSummon = "delayed response later confirmed " .. tostring(#results) .. " result(s)"
            end
            table.remove(ORPHANED_SUMMONS, index)
        end
    end
end

local function startSummon(count, isFree, featured, tierId, cost, data)
    local paidFlag = isFree and "free" or nil
    local startedAt = clockNow()
    local meta = {
        Count = count,
        IsFree = isFree,
        Cost = cost or 0,
        GemsBefore = tonumber(data and data.gems),
        InventoryBefore = summonInventoryFingerprint(data or {}),
        HighStarSnapshot = ownedHeroStarSnapshot(data or {}),
        StartedAt = startedAt,
        LastWatchAt = startedAt,
        TimedOut = false,
    }
    local started = launchWorker("Summon", function()
        local rollTierId = not isFree and tierId or nil
        return REMOTES.Roll:InvokeServer(count, nil, paidFlag, featured, rollTierId)
    end, meta)
    if not started then return end
    RUNTIME.LastSummonAt = startedAt + CONFIG.Summon.RetryAfterSuccess
    STATE.LastAction = isFree and "Daily free Standard summon requested" or "Standard summon requested"
    STATE.LastSummon = "request in flight"
end

local function resolveStandardPullCost(data, count, tier)
    local costFn = MODULES.Defs and MODULES.Defs.SummonCost
    if type(costFn) == "function" then
        local ok, value = pcall(costFn, data, count, nil, tier)
        local cost = ok and tonumber(value) or nil
        if cost and cost > 0 then return cost, "Defs.SummonCost" end
    end
    local fallback = tonumber(CONFIG.Summon.StandardGemCostPerPullFallback) or 100
    return count * fallback, "observed_standard_price_fallback"
end

local function tutorialIsActive(data)
    if tonumber(data and data.tut) == 2 then return false end
    local tutorial = MODULES.TutorialUI
    if tutorial and type(tutorial.Active) == "function" then
        local ok, active = pcall(tutorial.Active)
        if ok and active == true then return true end
    end
    local tut = tonumber(data and data.tut)
    return tut == 0 or tut == 1
end

local function runTutorial(data)
    if not CONFIG.Tutorial.Enabled then return false end
    local tut = tonumber(data and data.tut)
    if tut == 2 then
        if WORKERS.TutorialPull and WORKERS.TutorialPull.Done then completedWorker("TutorialPull") end
        if WORKERS.TutorialDone and WORKERS.TutorialDone.Done then completedWorker("TutorialDone") end
        return false
    end
    if not tutorialIsActive(data) then return false end

    local tutorial = MODULES.TutorialUI
    if not tutorial then
        STATE.LastAction = "Tutorial active; waiting for TutorialUI module"
        return true
    end

    local pullWorker = WORKERS.TutorialPull
    if pullWorker then
        if not pullWorker.Done then
            STATE.LastAction = "Tutorial free x10 pull is waiting for the server"
            return true
        end
        pullWorker = completedWorker("TutorialPull")
        if pullWorker then
            if not pullWorker.Ok then
                if type(tutorial.PullFailed) == "function" then pcall(tutorial.PullFailed, nil) end
                STATE.LastAction = "Tutorial free pull failed; retry scheduled"
                RUNTIME.TutorialNextTry = clockNow() + CONFIG.Tutorial.PullRetryDelay
                return true
            end
            local response = pullWorker.Result
            if type(response) == "table" and response.ok == true then
                if type(response.results) == "table" then
                    local found = highStarsFromResults(response.results, getData() or data)
                    if #found > 0 then notifyHighStars(found, "Free tutorial summon") end
                end
                if type(tutorial.Summoned) == "function" then pcall(tutorial.Summoned) end
                STATE.LastAction = "Free tutorial x10 pull accepted"
                RUNTIME.TutorialNextTry = clockNow() + 2
                return true
            end
            if type(tutorial.PullFailed) == "function" then pcall(tutorial.PullFailed, response) end
            STATE.LastAction = "Tutorial free pull rejected"
            RUNTIME.TutorialNextTry = clockNow() + CONFIG.Tutorial.PullRetryDelay
            return true
        end
    end

    local doneWorker = WORKERS.TutorialDone
    if doneWorker then
        if not doneWorker.Done then
            STATE.LastAction = "Tutorial completion request is waiting for the server"
            return true
        end
        doneWorker = completedWorker("TutorialDone")
        if doneWorker then
            STATE.LastAction = doneWorker.Ok
                and "Tutorial completion requested; waiting for tut=2 confirmation"
                or "Tutorial completion action failed; retry scheduled"
            RUNTIME.TutorialNextTry = clockNow() + CONFIG.Tutorial.DoneRetryDelay
            return true
        end
    end

    if clockNow() < RUNTIME.TutorialNextTry then return true end
    if type(tutorial.Step) ~= "function" then
        RUNTIME.TutorialNextTry = clockNow() + 10
        return true
    end

    local stepOk, step = pcall(tutorial.Step)
    if not stepOk or step == nil then
        RUNTIME.TutorialNextTry = clockNow() + 2
        return true
    end

    if step == "welcome" then
        if type(tutorial.Go) == "function" then pcall(tutorial.Go) end
        RUNTIME.TutorialNextTry = clockNow() + 2
        return true
    elseif step == "summon" then
        if MODULES.UI and type(MODULES.UI.OpenRoll) == "function" then pcall(MODULES.UI.OpenRoll) end
        RUNTIME.TutorialNextTry = clockNow() + 2
        return true
    elseif step == "pull" then
        if type(tutorial.Revealing) == "function" and REMOTES.Tutorial and pcall(tutorial.Revealing) then
            launchWorker("TutorialPull", function()
                return REMOTES.Tutorial:InvokeServer("pull")
            end, {StartedAt = clockNow()})
            RUNTIME.TutorialNextTry = clockNow() + 1
        else
            RUNTIME.TutorialNextTry = clockNow() + 8
        end
        return true
    elseif step == "reveal" then
        RUNTIME.TutorialNextTry = clockNow() + 2
        return true
    elseif ({team = true, special = true, heroes = true, play = true, rewards = true})[step] then
        if type(tutorial.Skip) == "function" then pcall(tutorial.Skip) end
        RUNTIME.TutorialNextTry = clockNow() + 2
        return true
    elseif step == "done" then
        if type(tutorial.Go) == "function" and REMOTES.Tutorial then
            launchWorker("TutorialDone", function()
                return tutorial.Go()
            end, {StartedAt = clockNow()})
            RUNTIME.TutorialNextTry = clockNow() + 3
        else
            RUNTIME.TutorialNextTry = clockNow() + 10
        end
        return true
    end

    RUNTIME.TutorialNextTry = clockNow() + 10
    return true
end

local function runSummon(data, tutorialActive)
    if tutorialActive then
        STATE.SummonDecision = "Waiting for tutorial completion"
        return
    end
    if not CONFIG.Summon.Enabled then
        STATE.SummonDecision = "Disabled"
        return
    end
    if WORKERS.Summon then
        STATE.SummonDecision = WORKERS.Summon.Done and "Processing completed summon response" or "Waiting for active summon request"
        return
    end
    if clockNow() < RUNTIME.LastSummonAt then
        STATE.SummonDecision = "Cooldown: " .. string.format("%.1f", RUNTIME.LastSummonAt - clockNow()) .. "s"
        return
    end

    local gems = tonumber(data and data.gems)
    if gems == nil then
        STATE.SummonDecision = "Blocked: gems field unavailable"
        RUNTIME.LastSummonAt = clockNow() + CONFIG.Summon.RetryWhenShort
        return
    end

    local banner = MODULES.BannerUI or {}
    local defs = MODULES.Defs
    local featured = nil
    if type(banner.FeaturedNow) == "function" then
        local ok, value = pcall(banner.FeaturedNow)
        if ok and type(value) == "string" and type(defs.Chars) == "table" and defs.Chars[value] then
            featured = value
        end
    end

    if CONFIG.Summon.UseDailyFreePull and type(defs.FreeLeft) == "function" and type(banner.Now) == "function" then
        local nowOk, serverNow = pcall(banner.Now)
        if nowOk then
            local freeOk, freeLeft = pcall(defs.FreeLeft, data, serverNow)
            if freeOk and type(freeLeft) == "number" and freeLeft <= 0 then
                STATE.SummonDecision = "Free Standard x10 available"
                startSummon(10, true, featured, nil, 0, data)
                return
            end
        end
    end

    local tierId = "normal"
    if type(banner.TierId) == "function" then
        local ok, value = pcall(banner.TierId)
        if ok and type(value) == "string" and value ~= "" then tierId = value end
    end

    local tier = nil
    if type(banner.Tier) == "function" then
        local ok, value = pcall(banner.Tier)
        if ok and type(value) == "table" then tier = value end
    end
    if not tier and type(defs.Tier) == "function" then
        local ok, value = pcall(defs.Tier, tierId)
        if ok and type(value) == "table" then tier = value end
    end

    local sizes = {}
    for _, size in ipairs(CONFIG.Summon.PullSizes) do
        local n = tonumber(size)
        if n and n > 0 then sizes[#sizes + 1] = math.floor(n) end
    end
    table.sort(sizes, function(a, b) return a > b end)

    local selectedCount, selectedCost, selectedCostSource, cheapestCost = nil, nil, nil, nil
    for _, count in ipairs(sizes) do
        local cost, source = resolveStandardPullCost(data, count, tier)
        if cost and cost > 0 then
            if not cheapestCost or cost < cheapestCost then cheapestCost = cost end
            if gems >= cost then
                selectedCount, selectedCost, selectedCostSource = count, cost, source
                break
            end
        end
    end

    if not selectedCount then
        STATE.SelectedPullSize = nil
        STATE.SelectedPullCost = cheapestCost
        STATE.SummonDecision = "Saving Gems for batch pull: have=" .. tostring(gems) .. ", need=" .. tostring(cheapestCost or "unavailable")
        RUNTIME.LastSummonAt = clockNow() + CONFIG.Summon.RetryWhenShort
        return
    end

    STATE.SelectedPullSize = selectedCount
    STATE.SelectedPullCost = selectedCost
    STATE.SummonDecision = "Selected Standard x" .. tostring(selectedCount) .. " (" .. tostring(selectedCost) .. " Gems via " .. tostring(selectedCostSource) .. ")"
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
                STATE.LastSummon = "slow summon response; aggressive recovery active"
            end

            if clockNow() - (meta.LastWatchAt or 0) >= CONFIG.Summon.WatchdogPoll then
                meta.LastWatchAt = clockNow()
                if summonInventoryFingerprint(data) ~= meta.InventoryBefore then
                    local currentData = getData() or data
                    local newHighStars = newlyOwnedHighStars(meta.HighStarSnapshot, currentData)
                    if #newHighStars > 0 then notifyHighStars(newHighStars, "Standard summon (player data updated before response)") end
                    detachSummonWorker(active, "summon effect observed; releasing delayed response", CONFIG.Summon.RetryAfterSuccess)
                    return
                end

                if age >= CONFIG.Summon.AmbiguousGrace then
                    detachSummonWorker(active, "unresolved summon released after 20s grace; retrying", CONFIG.Summon.RetryAfterAmbiguous)
                    return
                end
            end
        end
        return
    end

    local worker = completedWorker("Summon")
    if not worker then return end
    local response = worker.Result
    if not worker.Ok or type(response) ~= "table" or response.ok ~= true then
        local reason = worker.Ok and ("rejected: " .. safeText(type(response) == "table" and response.msg or "invalid")) or ("error: " .. safeText(response))
        STATE.LastSummon = reason
        RUNTIME.LastSummonAt = clockNow() + CONFIG.Summon.RetryAfterFailure
        return
    end

    local results = type(response.results) == "table" and response.results or {}
    local currentData = getData() or data
    local found = highStarsFromResults(results, currentData)
    local fromData = newlyOwnedHighStars(worker.Meta and worker.Meta.HighStarSnapshot, currentData)
    local foundKeys = {}
    for _, hero in ipairs(found) do foundKeys[hero.Key] = true end
    for _, hero in ipairs(fromData) do
        if not foundKeys[hero.Key] then
            foundKeys[hero.Key] = true
            found[#found + 1] = hero
        end
    end
    if #found > 0 then notifyHighStars(found, "Standard summon (" .. tostring(worker.Meta and worker.Meta.Count or #results) .. " pull)") end

    local pullCount = worker.Meta and worker.Meta.Count or #results
    STATE.LastSummon = "accepted " .. tostring(pullCount) .. " pull(s)"
    RUNTIME.LastSummonAt = clockNow() + CONFIG.Summon.RetryAfterSuccess
end

-- ============================================================================
-- CLAIMS, CODES & STAR UPGRADES
-- ============================================================================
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
    for _, item in ipairs(type(meta.IndexRewards) == "table" and meta.IndexRewards or {}) do
        if milestoneReady(data, item) then return "milestone", item.id, "index" end
    end
    for _, item in ipairs(type(meta.Achievements) == "table" and meta.Achievements or {}) do
        if milestoneReady(data, item) then return "milestone", item.id, "achievement" end
    end
    return nil
end

local function runClaims(data)
    if not CONFIG.Rewards.Enabled or not REMOTES.Claim or not MODULES.Meta or WORKERS.Claim or clockNow() < RUNTIME.LastClaimAt then return end
    local action, id, label = nextClaim(data)
    if not action then return end
    launchWorker("Claim", function()
        if id ~= nil then return REMOTES.Claim:InvokeServer(action, id) end
        return REMOTES.Claim:InvokeServer(action)
    end, {Action = action, Id = id, Label = label})
    RUNTIME.LastClaimAt = clockNow() + CONFIG.Rewards.RetryDelay
end

local function processClaimWorker()
    local worker = completedWorker("Claim")
    if not worker then return end
    local response = worker.Result
    local label = safeText(worker.Meta and worker.Meta.Label or "reward")
    if worker.Ok and type(response) == "table" and response.ok == true then
        STATE.LastClaim = label .. " claimed"
        RUNTIME.LastClaimAt = clockNow() + 2
    else
        STATE.LastClaim = "claim not accepted"
        RUNTIME.LastClaimAt = clockNow() + CONFIG.Rewards.FailedRetryDelay
    end
end

local function runCodes(data)
    if not CONFIG.Codes.Enabled or not REMOTES.Code or WORKERS.Code or clockNow() < RUNTIME.LastCodeAt then return end
    local level = tonumber(data.level)
    if not level then return end
    while RUNTIME.NextCode <= #CONFIG.Codes do
        local entry = CONFIG.Codes[RUNTIME.NextCode]
        if CODE_ATTEMPTED[entry.Code] then
            RUNTIME.NextCode = RUNTIME.NextCode + 1
        elseif level >= entry.Level then
            local code = entry.Code
            launchWorker("Code", function()
                return REMOTES.Code:InvokeServer(code)
            end, entry)
            RUNTIME.LastCodeAt = clockNow() + CONFIG.Codes.RetryDelay
            STATE.LastAction = "Code redemption requested: " .. code
            return
        else
            return
        end
    end
end

local function processCodeWorker()
    local worker = completedWorker("Code")
    if not worker then return end
    local code = worker.Meta and worker.Meta.Code or "unknown"
    local response = worker.Result
    local msg = type(response) == "table" and string.lower(tostring(response.msg or "")) or ""
    if worker.Ok and type(response) == "table" and response.ok == true then
        CODE_ATTEMPTED[code] = true
        RUNTIME.NextCode = RUNTIME.NextCode + 1
        STATE.LastCode = code .. " redeemed"
        RUNTIME.LastCodeAt = clockNow() + CONFIG.Codes.RetryDelay
    elseif string.find(msg, "slow down", 1, true) then
        STATE.LastCode = code .. " rate-limited; retrying"
        RUNTIME.LastCodeAt = clockNow() + 12
    else
        CODE_ATTEMPTED[code] = true
        RUNTIME.NextCode = RUNTIME.NextCode + 1
        STATE.LastCode = code .. " already used / expired / rejected"
        RUNTIME.LastCodeAt = clockNow() + CONFIG.Codes.RetryDelay
    end
end

local function runStarUpgrade(data, targetTeam)
    if not CONFIG.StarUpgrade.Enabled or not REMOTES.Level or WORKERS.Upgrade or WORKERS.Summon or clockNow() < RUNTIME.LastUpgradeAt then return end
    if type(targetTeam) ~= "table" then return end
    local dupes = type(data.dupes) == "table" and data.dupes or {}
    for _, key in ipairs(targetTeam) do
        local stars = getStarRank(key, data)
        local duplicateCount = readMapCount(dupes[key]) or 0
        if stars > 0 and stars < 6 and duplicateCount >= CONFIG.StarUpgrade.MinDuplicateCount then
            launchWorker("Upgrade", function()
                return REMOTES.Level:InvokeServer("dupe", key)
            end, {Key = key, BeforeStars = stars, DuplicateCount = duplicateCount})
            RUNTIME.LastUpgradeAt = clockNow() + CONFIG.StarUpgrade.RetryDelay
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
        STATE.LastAction = "Star upgrade accepted for " .. safeText(key) .. " -> " .. tostring(newStars) .. " stars"
        if newStars >= 6 then
            notifyHighStars({{Key = key, Name = heroDisplayName(key), Stars = newStars}}, "Automatic duplicate/star upgrade")
        end
        RUNTIME.LastUpgradeAt = clockNow() + CONFIG.StarUpgrade.RetryDelay
    else
        RUNTIME.LastUpgradeAt = clockNow() + CONFIG.StarUpgrade.FailureRetryDelay
    end
end

-- ============================================================================
-- FARM STATE & HELPERS (RAID RB_TWIN + WORLD BOSS + STORY + INFINITE LOBBY)
-- ============================================================================
local FARM_STATE = {
    WorldBossDone = {},
    WorldBossRetryAt = 0,
    WorldBossRun = nil,

    StoryRun = nil,
    StoryFail = nil,
    StoryPowerGate = nil,
    StoryRetryAt = 0,
    StoryLeavePending = false,
    StoryLeaveMeta = nil,
    StoryLeaveRetryAt = 0,
    LastStoryAutoSettingAt = 0,
    StoryStartPending = false,

    TransitionUntil = 0,

    CrestRetryAt = 0,
    LevelRetryAt = 0,
    GearRetryAt = 0,
    SalvageRetryAt = 0,
}

local function safeModuleCall(module, method, ...)
    if type(module) ~= "table" or type(module[method]) ~= "function" then return false, "unavailable" end
    return pcall(module[method], ...)
end

local function serverTavernNow()
    local tavern = MODULES.Tavern
    if tavern and type(tavern.Now) == "function" then
        local ok, value = pcall(tavern.Now)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return os.time()
end

local function getWorldReady()
    local world = MODULES.WorldUI
    if not world or type(world.Want) ~= "function" then return nil end
    local ok, value = pcall(world.Want)
    if not ok or type(value) ~= "boolean" then return nil end
    return value
end

local function getStoryInProgress()
    local storyUI = MODULES.StoryUI
    if not storyUI or type(storyUI.InStory) ~= "function" then return nil end
    local ok, value = pcall(storyUI.InStory)
    if not ok or type(value) ~= "boolean" then return nil end
    return value
end

local function getTeamPower(data)
    local meta = MODULES.Meta
    if meta and type(meta.TeamPower) == "function" then
        local ok, value = pcall(meta.TeamPower, data)
        if ok and tonumber(value) then return tonumber(value) end
    end
    if LocalPlayer then
        local attr = tonumber(LocalPlayer:GetAttribute("Power"))
        if attr then return attr end
    end
    return nil
end

local function getStoryProgress(data, diff, stage)
    local story = MODULES.SharedStory
    if not story or type(story.Prog) ~= "function" then return nil end
    local ok, progress = pcall(story.Prog, data, diff)
    if not ok or type(progress) ~= "table" then return nil end
    return tonumber(progress[stage]) or 0
end

-- ============================================================================
-- AUTO-RAID SYSTEM (RB_TWIN ONLY, 20-MIN RECHECK / DEFEAT COOLDOWN)
-- ============================================================================
local function triggerRaidFailureCooldown(failedDiff, reason)
    RAID_STATE.InRaid = false
    RAID_STATE.InLobby = false
    RAID_STATE.BusyUntil = 0
    RAID_STATE.CooldownUntil = clockNow() + (tonumber(CONFIG.Raid.FailPauseSeconds) or 1200)
    RAID_STATE.CooldownReason = reason or "defeat"
    RAID_STATE.LastEndTick = clockNow()

    local d = tonumber(failedDiff) or RAID_STATE.ActiveDiff
    if d and d > 1 then
        RAID_STATE.BlockedDiff[d] = true
    end
    RAID_STATE.ActiveDiff = nil

    task.defer(function()
        if REMOTES.Revive then
            pcall(function() REMOTES.Revive:InvokeServer("giveup") end)
        end
        task.wait(0.5)
        if REMOTES.Raid then
            pcall(function() REMOTES.Raid:InvokeServer("back") end)
        end
    end)
end

local function attachRaidListeners()
    if RAID_STATE.ListenersAttached then return end
    if not REMOTES.Party or not REMOTES.Battle then return end
    RAID_STATE.ListenersAttached = true

    if LocalPlayer then
        CONNECTIONS[#CONNECTIONS + 1] = LocalPlayer.AttributeChanged:Connect(function(attr)
            if attr == "Power" or attr == "Level" then
                table.clear(RAID_STATE.BlockedDiff)
            end
        end)
    end

    CONNECTIONS[#CONNECTIONS + 1] = REMOTES.Party.OnClientEvent:Connect(function(action, data)
        if action == "party" and type(data) == "table" then
            local wasLobby = RAID_STATE.InLobby
            RAID_STATE.InLobby = (data.state == "lobby")
            RAID_STATE.InRaid = (data.state == "fight")
            if RAID_STATE.InLobby and not wasLobby then
                RAID_STATE.LobbySince = clockNow()
                RAID_STATE.LastLobbyStartTry = 0
            end
            if RAID_STATE.InRaid then
                RAID_STATE.BusyUntil = 0
            end
        elseif action == "closed" then
            RAID_STATE.InLobby = false
            RAID_STATE.InRaid = false
            RAID_STATE.BusyUntil = 0
            RAID_STATE.ActiveDiff = nil
        end
    end)

    CONNECTIONS[#CONNECTIONS + 1] = REMOTES.Battle.OnClientEvent:Connect(function(action, data)
        if action == "state" and type(data) == "table" then
            RAID_STATE.InRaid = (data.raid ~= nil)
            if RAID_STATE.InRaid then
                RAID_STATE.InLobby = false
                RAID_STATE.BusyUntil = 0
            end
            table.clear(RAID_STATE.TeamUnits)
            if type(data.team) == "table" then
                for _, u in pairs(data.team) do
                    if type(u) == "table" and u.id then
                        RAID_STATE.TeamUnits[u.id] = {
                            alive = (u.alive ~= false) and ((u.hp or 1) > 0),
                            evo = u.evo,
                            lv = u.lv,
                        }
                    end
                end
            end
        elseif action == "die" and type(data) == "table" and RAID_STATE.InRaid then
            if data.id and RAID_STATE.TeamUnits[data.id] then
                RAID_STATE.TeamUnits[data.id].alive = false
                local anyAlive = false
                for _, u in pairs(RAID_STATE.TeamUnits) do
                    if u.alive then
                        anyAlive = true
                        break
                    end
                end
                if not anyAlive then
                    triggerRaidFailureCooldown(RAID_STATE.ActiveDiff, "squad_wipe")
                end
            end
        elseif action == "raidend" and type(data) == "table" then
            RAID_STATE.InRaid = false
            RAID_STATE.InLobby = false
            RAID_STATE.BusyUntil = 0
            RAID_STATE.LastEndTick = clockNow()
            local finishedDiff = tonumber(data.diff) or RAID_STATE.ActiveDiff
            RAID_STATE.ActiveDiff = nil

            if data.result == "win" then
                STATE.LastRaid = "won diff " .. tostring(finishedDiff or "?")
                scanTableForRareDrops(data, data.boss or CONFIG.Raid.Boss, finishedDiff)
                task.delay(1.5, function()
                    if REMOTES.Raid then
                        pcall(function() REMOTES.Raid:InvokeServer("back") end)
                    end
                end)
            else
                triggerRaidFailureCooldown(finishedDiff, tostring(data.result or "defeat"))
            end
        end
    end)

    if REMOTES.GiveReward and REMOTES.GiveReward:IsA("RemoteEvent") then
        CONNECTIONS[#CONNECTIONS + 1] = REMOTES.GiveReward.OnClientEvent:Connect(function(...)
            scanTableForRareDrops({...}, CONFIG.Raid.Boss, RAID_STATE.ActiveDiff)
        end)
    end
end

local function evaluateRaidSquad(data)
    local equippedCount, evoCount, totalLv = 0, 0, 0
    if type(data.team) == "table" then
        for i = 1, 4 do
            local key = data.team[i]
            if type(key) == "string" and key ~= "" then
                equippedCount = equippedCount + 1
                if type(data.evo) == "table" and data.evo[key] == true then
                    evoCount = evoCount + 1
                end
                totalLv = totalLv + heroLevel(data, key, nil)
            end
        end
    end
    local avgLv = (equippedCount > 0) and (totalLv / equippedCount) or 0
    return equippedCount, evoCount, avgLv
end

local function getRaidRequiredPower(diff)
    local raidMod = MODULES.SharedRaid
    local buffer = tonumber(CONFIG.Raid.PowerBuffer) or 1.05
    if type(raidMod) == "table" and type(raidMod.Rec) == "function" then
        local ok, val = pcall(raidMod.Rec, CONFIG.Raid.Boss, diff)
        if ok and type(val) == "number" and val > 0 then
            return val * buffer
        end
    end
    local info = type(raidMod) == "table" and type(raidMod.Diffs) == "table" and raidMod.Diffs[diff] or nil
    if not info then return math.huge end
    local scale = (type(raidMod.RecScale) == "table" and raidMod.RecScale[diff]) or 1
    return (tonumber(info.rec) or 0) * scale * 1.26 * 1.5 * buffer
end

local function getBestRaidDifficulty(data, power)
    local currentPower = tonumber(power) or (LocalPlayer and tonumber(LocalPlayer:GetAttribute("Power"))) or 0
    local equippedCount, evoCount, avgLv = evaluateRaidSquad(data)

    -- Must have a full 4-hero squad equipped
    if equippedCount < 4 then
        return nil
    end

    for diff = math.min(tonumber(CONFIG.Raid.MaxDifficulty) or 3, 3), 1, -1 do
        if not RAID_STATE.BlockedDiff[diff] then
            local reqPower = getRaidRequiredPower(diff)
            local squadReady = true

            if diff == 3 then
                squadReady = (evoCount == 4) and (avgLv >= 95)
            elseif diff == 2 then
                squadReady = (evoCount == 4) and (avgLv >= 80)
            end

            if currentPower >= reqPower and squadReady then
                return diff
            end
        end
    end

    -- Has NOT reached Difficulty 1 yet -> return nil
    return nil
end

local function processRaidWorkers()
    local startWorker = completedWorker("RaidStart")
    if not startWorker then return end

    local res = startWorker.Result
    local diff = startWorker.Meta and startWorker.Meta.Diff or 1
    if startWorker.Ok and res ~= false and (type(res) ~= "table" or res.ok ~= false) then
        RAID_STATE.ActiveDiff = diff
        STATE.LastRaid = "active diff " .. tostring(diff)
    else
        RAID_STATE.BusyUntil = clockNow() + 5
        if diff > 1 then
            RAID_STATE.BlockedDiff[diff] = true
            STATE.LastRaid = "diff " .. tostring(diff) .. " locked; stepping down"
        else
            STATE.LastRaid = "create rejected (no energy/busy)"
        end
    end
end

local function runAutoRaid(data, worldReady, power, infiniteActive)
    if not CONFIG.Raid.Enabled or not REMOTES.Raid or not MODULES.SharedRaid then return false end
    attachRaidListeners()

    local now = clockNow()

    -- If currently in an active raid lobby or raid battle, yield scheduler to the raid
    if RAID_STATE.InRaid then
        STATE.LastRaid = "fighting diff " .. tostring(RAID_STATE.ActiveDiff or "?")
        return true
    end

    if RAID_STATE.InLobby then
        local lobbyAge = now - (RAID_STATE.LobbySince or now)
        if lobbyAge > (tonumber(CONFIG.Raid.LobbyTimeout) or 15) then
            RAID_STATE.InLobby = false
            RAID_STATE.BusyUntil = now + 3
            launchWorker("RaidLeave", function()
                return REMOTES.Raid:InvokeServer("leave")
            end, {})
        elseif lobbyAge >= 1.5 and (now - (RAID_STATE.LastLobbyStartTry or 0)) >= 2.0 then
            RAID_STATE.LastLobbyStartTry = now
            task.spawn(function()
                pcall(function() REMOTES.Raid:InvokeServer("start") end)
            end)
        end
        STATE.LastRaid = "in lobby"
        return true
    end

    if WORKERS.RaidStart or WORKERS.RaidLeave then
        return true
    end

    -- Respect 20-minute cooldown (either after defeat or after failing Diff 1 readiness check)
    if now < (RAID_STATE.CooldownUntil or 0) then
        local left = math.ceil(RAID_STATE.CooldownUntil - now)
        STATE.LastRaid = string.format("cooldown (%s: %ds)", tostring(RAID_STATE.CooldownReason or "wait"), left)
        return false
    end

    if now < math.max((RAID_STATE.LastEndTick or 0) + (CONFIG.Raid.LoopDelay or 2.0), RAID_STATE.BusyUntil or 0) then
        return false
    end

    -- Only initiate a new raid from the main world / infinite lobby
    if worldReady ~= true and not infiniteActive then
        return false
    end

    local diff = getBestRaidDifficulty(data, power)
    if not diff then
        -- Account has not reached Difficulty 1 yet -> wait 20 minutes before rechecking while farming Story/Infinite
        RAID_STATE.CooldownUntil = now + (tonumber(CONFIG.Raid.RecheckSeconds) or 1200)
        RAID_STATE.CooldownReason = "below_diff1_recheck"
        STATE.LastRaid = "not ready for Diff 1; rechecking in 20m"
        return false
    end

    RAID_STATE.BusyUntil = now + (tonumber(CONFIG.Raid.StartTimeout) or 14.0)
    local bossKey = CONFIG.Raid.Boss
    local started = launchWorker("RaidStart", function()
        local res = REMOTES.Raid:InvokeServer("create", diff, bossKey)
        if res ~= false and (type(res) ~= "table" or res.ok ~= false) then
            task.wait(0.45)
            REMOTES.Raid:InvokeServer("start")
        end
        return res
    end, {Diff = diff, Boss = bossKey})

    if started then
        STATE.LastAction = "Starting Raid (" .. tostring(bossKey) .. " diff " .. tostring(diff) .. ")"
        STATE.LastRaid = "starting diff " .. tostring(diff)
        return true
    end
    return false
end

-- ============================================================================
-- WORLD BOSS
-- ============================================================================
local function requestWorldBossFight(epoch)
    if not REMOTES.WorldBoss or WORKERS.WorldBossFight then return false end
    local started = launchWorker("WorldBossFight", function()
        return REMOTES.WorldBoss:InvokeServer("fight")
    end, {Epoch = epoch, StartedWave = tonumber((getData() or {}).wave) or 0})
    if started then
        FARM_STATE.TransitionUntil = clockNow() + 8
        STATE.LastAction = "World Boss fight requested"
    end
    return started
end

local function processWorldBossWorkers()
    local viewWorker = completedWorker("WorldBossView")
    if viewWorker then
        local epoch = viewWorker.Meta and viewWorker.Meta.Epoch
        local response = viewWorker.Result
        if viewWorker.Ok and type(response) == "table" and response.ok == true then
            if response.dead == true then
                if epoch then FARM_STATE.WorldBossDone[epoch] = true end
                FARM_STATE.WorldBossRun = nil
                FARM_STATE.WorldBossRetryAt = 0
                STATE.LastAction = "World Boss defeated; waiting for next event"
            elseif FARM_STATE.WorldBossRun then
                FARM_STATE.WorldBossRun.LastViewAt = clockNow()
            elseif epoch then
                requestWorldBossFight(epoch)
            end
        else
            if FARM_STATE.WorldBossRun then
                FARM_STATE.WorldBossRun.LastViewAt = clockNow()
                FARM_STATE.WorldBossRetryAt = clockNow() + CONFIG.WorldBoss.PollDelay
            else
                FARM_STATE.WorldBossRetryAt = clockNow() + CONFIG.WorldBoss.RetryDelay
            end
        end
    end

    local fightWorker = completedWorker("WorldBossFight")
    if fightWorker then
        local epoch = fightWorker.Meta and fightWorker.Meta.Epoch
        local response = fightWorker.Result
        if fightWorker.Ok and type(response) == "table" and response.ok == true then
            FARM_STATE.WorldBossRun = {
                Epoch = epoch,
                StartedAt = clockNow(),
                StartedWave = fightWorker.Meta and fightWorker.Meta.StartedWave or 0,
                LastViewAt = clockNow(),
            }
            FARM_STATE.TransitionUntil = clockNow() + 8
            STATE.LastAction = "World Boss joined"
        else
            FARM_STATE.WorldBossRetryAt = clockNow() + CONFIG.WorldBoss.RetryDelay
            STATE.LastAction = "World Boss entry rejected; will retry"
        end
    end
end

local function runWorldBoss(worldReady, infiniteActive)
    if not CONFIG.WorldBoss.Enabled or not REMOTES.WorldBoss or not MODULES.WorldBoss or not MODULES.Tavern then return false end
    if FARM_STATE.StoryRun or FARM_STATE.StoryStartPending or FARM_STATE.StoryLeavePending
        or WORKERS.StoryStart or WORKERS.StoryLeave then
        return false
    end
    if worldReady ~= true and not infiniteActive then return false end

    if FARM_STATE.WorldBossRun then
        local current = tonumber((getData() or {}).wave) or 0
        local startedWave = tonumber(FARM_STATE.WorldBossRun.StartedWave) or current
        local elapsed = clockNow() - (FARM_STATE.WorldBossRun.StartedAt or clockNow())
        if elapsed >= 10 and (worldReady == true or current > startedWave) then
            FARM_STATE.WorldBossRun = nil
            FARM_STATE.WorldBossRetryAt = clockNow() + 8
            return false
        end
        if not WORKERS.WorldBossView
            and clockNow() - (FARM_STATE.WorldBossRun.LastViewAt or FARM_STATE.WorldBossRun.StartedAt or 0) >= CONFIG.WorldBoss.PollDelay then
            FARM_STATE.WorldBossRun.LastViewAt = clockNow()
            launchWorker("WorldBossView", function()
                return REMOTES.WorldBoss:InvokeServer("view")
            end, {Epoch = FARM_STATE.WorldBossRun.Epoch})
        end
        return true
    end

    if WORKERS.WorldBossView or WORKERS.WorldBossFight then return true end

    local nowServer = serverTavernNow()
    local upOk, isUp = safeModuleCall(MODULES.WorldBoss, "Up", nowServer)
    if not upOk or isUp ~= true then return false end

    local epochOk, epoch = safeModuleCall(MODULES.WorldBoss, "Epoch", nowServer)
    epoch = epochOk and tonumber(epoch) or nil
    if not epoch or FARM_STATE.WorldBossDone[epoch] or clockNow() < (FARM_STATE.WorldBossRetryAt or 0) then
        return false
    end

    local started = launchWorker("WorldBossView", function()
        return REMOTES.WorldBoss:InvokeServer("view")
    end, {Epoch = epoch})
    if started then
        STATE.LastAction = "Checking World Boss availability"
        return true
    end
    return WORKERS.WorldBossView ~= nil
end

-- ============================================================================
-- STORY MODE
-- ============================================================================
local function startStory(stage, diff, data, power, required, isRepeatFarm)
    if WORKERS.StoryStart or WORKERS.StoryLeave or FARM_STATE.StoryLeavePending then return false end
    local progress = getStoryProgress(data, diff, stage) or 0
    local started = launchWorker("StoryStart", function()
        return REMOTES.Story:InvokeServer("start", stage, diff)
    end, {
        Stage = stage,
        Diff = diff,
        ProgressBefore = progress,
        Power = power,
        RequiredPower = required,
        StartTime = clockNow(),
        IsRepeatFarm = isRepeatFarm == true,
    })
    if started then
        FARM_STATE.StoryStartPending = true
        FARM_STATE.TransitionUntil = clockNow() + 10
        STATE.LastAction = (isRepeatFarm and "Story XP farm start requested: " or "Story stage start requested: ") .. tostring(stage)
        return true
    end
    return false
end

local function exitStoryToInfiniteLobby(reason, meta)
    local inStory = getStoryInProgress()
    if inStory == false then
        FARM_STATE.StoryRun = nil
        FARM_STATE.StoryLeavePending = false
        FARM_STATE.StoryLeaveMeta = nil
        STATE.LastAction = "Returned to Infinite lobby"
        return false
    end

    FARM_STATE.StoryRun = nil
    FARM_STATE.StoryLeavePending = true
    FARM_STATE.StoryLeaveMeta = meta or {Reason = reason}

    if WORKERS.StoryLeave or clockNow() < (FARM_STATE.StoryLeaveRetryAt or 0) then
        return true
    end

    local started = launchWorker("StoryLeave", function()
        return REMOTES.Story:InvokeServer("leave")
    end, FARM_STATE.StoryLeaveMeta)
    if started then
        FARM_STATE.StoryLeaveRetryAt = clockNow() + (CONFIG.Story.LeaveRetryDelay or 6)
        STATE.LastAction = "Exiting Story -> Infinite lobby (" .. safeText(reason) .. ")"
    end
    return true
end

local function processStoryWorkers()
    local startWorker = completedWorker("StoryStart")
    if startWorker then
        FARM_STATE.StoryStartPending = false
        local response = startWorker.Result
        local isRepeat = startWorker.Meta.IsRepeatFarm == true
        if startWorker.Ok and type(response) == "table" and response.ok == true then
            FARM_STATE.StoryRun = {
                Stage = startWorker.Meta.Stage,
                Diff = startWorker.Meta.Diff,
                ProgressBefore = startWorker.Meta.ProgressBefore,
                StartedAt = clockNow(),
                PowerAtStart = startWorker.Meta.Power,
                RequiredPower = startWorker.Meta.RequiredPower,
                SawBattle = false,
                ResultSince = nil,
                IsRepeatFarm = isRepeat,
            }
            if not isRepeat then
                FARM_STATE.StoryFail = nil
                FARM_STATE.StoryPowerGate = nil
            end
            STATE.LastAction = (isRepeat and "Farming cleared Story stage: " or "Story stage accepted: ") .. tostring(startWorker.Meta.Stage)
        else
            local message = type(response) == "table" and response.msg or (startWorker.Ok and "request rejected" or safeText(response))
            local pauseSec = tonumber(CONFIG.Story.FailPauseSeconds) or 600
            if isRepeat then
                if FARM_STATE.StoryFail then
                    FARM_STATE.StoryFail.FarmDisabled = true
                end
                exitStoryToInfiniteLobby("repeat_start_rejected", {Reason = "repeat_start_rejected"})
            else
                FARM_STATE.StoryRetryAt = clockNow() + pauseSec
                local lower = string.lower(tostring(message))
                if string.find(lower, "power", 1, true) or string.find(lower, "strong", 1, true) then
                    FARM_STATE.StoryPowerGate = {
                        Stage = startWorker.Meta.Stage,
                        Diff = startWorker.Meta.Diff,
                        RequiredPower = startWorker.Meta.RequiredPower,
                    }
                end
                exitStoryToInfiniteLobby("story_start_rejected", {Reason = "story_start_rejected"})
            end
        end
    end

    local leaveWorker = completedWorker("StoryLeave")
    if leaveWorker then
        local response = leaveWorker.Result
        local stillInStory = getStoryInProgress()
        if (leaveWorker.Ok and type(response) == "table" and response.ok == true) or stillInStory == false then
            FARM_STATE.StoryLeavePending = false
            FARM_STATE.StoryLeaveMeta = nil
            FARM_STATE.StoryLeaveRetryAt = 0
            FARM_STATE.TransitionUntil = clockNow() + 3
            STATE.LastAction = "Returned to Infinite lobby"
        else
            FARM_STATE.StoryLeavePending = true
            FARM_STATE.StoryLeaveRetryAt = clockNow() + (CONFIG.Story.LeaveRetryDelay or 6)
            STATE.LastAction = "Story leave rejected; retrying exit to Infinite lobby"
        end
    end
end

local function continueStoryAfterWin(data, power)
    local story = MODULES.SharedStory
    if not story or type(story.Continue) ~= "function" or type(story.RecPower) ~= "function" then
        FARM_STATE.StoryFail = nil
        return exitStoryToInfiniteLobby("story_complete", {Reason = "story_complete"})
    end

    local okContinue, nextDiff, nextStage = pcall(story.Continue, data)
    nextDiff = okContinue and tonumber(nextDiff) or nil
    nextStage = okContinue and tonumber(nextStage) or nil
    if not nextDiff or not nextStage then
        FARM_STATE.StoryFail = nil
        FARM_STATE.StoryRetryAt = clockNow() + CONFIG.Story.RetryDelay
        return exitStoryToInfiniteLobby("story_all_cleared", {Reason = "story_all_cleared"})
    end

    local okRequired, value = pcall(story.RecPower, nextStage, nextDiff)
    local required = okRequired and tonumber(value) or nil
    if not required then
        FARM_STATE.StoryRetryAt = clockNow() + CONFIG.Story.RetryDelay
        return exitStoryToInfiniteLobby("story_no_recpower", {Reason = "story_no_recpower"})
    end

    if power == nil or power + CONFIG.Story.PowerSlack < required then
        FARM_STATE.StoryPowerGate = {
            Stage = nextStage,
            Diff = nextDiff,
            RequiredPower = required,
        }
        FARM_STATE.StoryRetryAt = clockNow() + CONFIG.Story.RetryDelay
        return exitStoryToInfiniteLobby("story_power_gated", {Reason = "story_power_gated"})
    end

    FARM_STATE.StoryRun = nil
    startStory(nextStage, nextDiff, data, power, required, false)
    return true
end

local function processStoryRun(data, worldReady, power)
    if FARM_STATE.StoryLeavePending then
        return exitStoryToInfiniteLobby(
            FARM_STATE.StoryLeaveMeta and FARM_STATE.StoryLeaveMeta.Reason or "pending_exit",
            FARM_STATE.StoryLeaveMeta
        )
    end

    local run = FARM_STATE.StoryRun
    if not run then return false end

    local now = clockNow()
    local elapsed = now - (run.StartedAt or now)
    local minBattleSec = tonumber(CONFIG.Story.MinBattleSeconds) or 28.0
    local progress = getStoryProgress(data, run.Diff, run.Stage)
    local inStory = getStoryInProgress()
    local resultUi = detectStoryResultUi()

    if inStory == true and resultUi == nil then
        run.SawBattle = true
        run.ResultSince = nil
        return true
    end

    if resultUi == nil and not (progress ~= nil and progress > (run.ProgressBefore or 0)) then
        if elapsed < minBattleSec then
            STATE.LastAction = "Story waves in progress (" .. string.format("%.0f", elapsed) .. "s)..."
            return true
        end
    end

    if run.IsRepeatFarm then
        if resultUi ~= nil or (run.SawBattle and (inStory == false or worldReady == true)) then
            run.ResultSince = run.ResultSince or now
            if now - run.ResultSince < CONFIG.Story.ResultGrace then return true end

            local farmStage = run.Stage
            local farmDiff = run.Diff
            local farmReq = run.RequiredPower
            FARM_STATE.StoryRun = nil

            if resultUi == "defeat" then
                if FARM_STATE.StoryFail then
                    FARM_STATE.StoryFail.FarmDisabled = true
                end
                return exitStoryToInfiniteLobby("repeat_farm_defeat", {Reason = "repeat_farm_defeat"})
            end

            local fail = FARM_STATE.StoryFail
            if fail and now < (fail.RetryAt or 0) and not fail.FarmDisabled then
                startStory(farmStage, farmDiff, data, power, farmReq, true)
                return true
            else
                return exitStoryToInfiniteLobby("repeat_farm_done", {Reason = "repeat_farm_done"})
            end
        end

        if elapsed >= CONFIG.Story.StartTimeout then
            if FARM_STATE.StoryFail then
                FARM_STATE.StoryFail.FarmDisabled = true
            end
            return exitStoryToInfiniteLobby("repeat_farm_timeout", {Reason = "repeat_farm_timeout"})
        end
        return true
    end

    if resultUi == "clear" or (progress ~= nil and progress > (run.ProgressBefore or 0)) then
        run.ResultSince = run.ResultSince or now
        if now - run.ResultSince < 1.0 then return true end
        return continueStoryAfterWin(data, power)
    end

    if resultUi == "defeat" or (run.SawBattle and elapsed >= minBattleSec and (inStory == false or worldReady == true)) then
        run.ResultSince = run.ResultSince or now
        if now - run.ResultSince < CONFIG.Story.ResultGrace then return true end

        local required = tonumber(run.RequiredPower)
        if not required and MODULES.SharedStory and type(MODULES.SharedStory.RecPower) == "function" then
            local ok, value = pcall(MODULES.SharedStory.RecPower, run.Stage, run.Diff)
            if ok then required = tonumber(value) end
        end
        local pauseSec = tonumber(CONFIG.Story.FailPauseSeconds) or 600
        local retryAt = now + pauseSec
        local canFarmPrev = CONFIG.Story.FarmPreviousOnFail == true and (tonumber(run.Stage) or 0) > 1

        FARM_STATE.StoryFail = {
            Stage = run.Stage,
            Diff = run.Diff,
            RequiredPower = required,
            Power = power or run.PowerAtStart or 0,
            RetryAt = retryAt,
            FarmOffset = 1,
            FarmDisabled = not canFarmPrev,
        }
        FARM_STATE.StoryPowerGate = nil
        FARM_STATE.StoryRetryAt = retryAt

        return exitStoryToInfiniteLobby("story_defeat", {Reason = "story_defeat", Stage = run.Stage})
    end

    if elapsed >= CONFIG.Story.StartTimeout then
        local pauseSec = tonumber(CONFIG.Story.FailPauseSeconds) or 600
        local retryAt = now + pauseSec
        FARM_STATE.StoryFail = {
            Stage = run.Stage,
            Diff = run.Diff,
            RequiredPower = run.RequiredPower,
            Power = power or run.PowerAtStart or 0,
            RetryAt = retryAt,
            FarmOffset = 1,
            FarmDisabled = true,
        }
        FARM_STATE.StoryPowerGate = nil
        FARM_STATE.StoryRetryAt = retryAt
        return exitStoryToInfiniteLobby("story_timeout", {Reason = "story_timeout"})
    end

    return true
end

local function runStory(data, worldReady, power, infiniteActive)
    if not CONFIG.Story.Enabled then return false end
    if not REMOTES.Story or not MODULES.SharedStory then return false end
    if processStoryRun(data, worldReady, power) then return true end
    if FARM_STATE.StoryLeavePending or FARM_STATE.StoryStartPending or WORKERS.StoryLeave or WORKERS.StoryStart then return true end

    if data.storyAuto == true or data.storyAuto == "repeat" then
        if REMOTES.Setting and clockNow() - (FARM_STATE.LastStoryAutoSettingAt or 0) >= 30 then
            FARM_STATE.LastStoryAutoSettingAt = clockNow()
            pcall(function() REMOTES.Setting:FireServer("storyAuto", false) end)
        end
        return true
    end

    local story = MODULES.SharedStory
    if type(story.Continue) ~= "function" or type(story.RecPower) ~= "function" then
        return false
    end

    local now = clockNow()
    local fail = FARM_STATE.StoryFail
    if fail and now < (fail.RetryAt or FARM_STATE.StoryRetryAt or 0) then
        local remaining = math.ceil((fail.RetryAt or FARM_STATE.StoryRetryAt or 0) - now)
        if CONFIG.Story.FarmPreviousOnFail and not fail.FarmDisabled then
            local offset = math.max(1, tonumber(fail.FarmOffset) or 1)
            local farmStage = (tonumber(fail.Stage) or 0) - offset
            local farmDiff = tonumber(fail.Diff) or 1
            if farmStage >= 1 and power then
                local okFarmReq, farmReqVal = pcall(story.RecPower, farmStage, farmDiff)
                local farmReq = okFarmReq and tonumber(farmReqVal) or nil
                if farmReq and power >= (farmReq - CONFIG.Story.PowerSlack) then
                    if worldReady == true or infiniteActive then
                        return startStory(farmStage, farmDiff, data, power, farmReq, true)
                    end
                end
            end
        end
        STATE.LastAction = "Farming Infinite lobby (Story cooldown " .. tostring(remaining) .. "s)"
        return false
    elseif now < (FARM_STATE.StoryRetryAt or 0) then
        return false
    end

    local okContinue, diff, stage = pcall(story.Continue, data)
    diff = okContinue and tonumber(diff) or nil
    stage = okContinue and tonumber(stage) or nil
    if not diff or not stage then return false end

    local okRequired, value = pcall(story.RecPower, stage, diff)
    local required = okRequired and tonumber(value) or nil
    if not required or not power then return false end

    local failed = FARM_STATE.StoryFail
    local failedMatch = failed and failed.Stage == stage and failed.Diff == diff
    if failed and not failedMatch then
        FARM_STATE.StoryFail = nil
        failed = nil
    end

    local gate = FARM_STATE.StoryPowerGate
    local gateMatch = gate and gate.Stage == stage and gate.Diff == diff
    if gate and not gateMatch then
        FARM_STATE.StoryPowerGate = nil
        gate = nil
    end

    local threshold = failedMatch and required or (required - CONFIG.Story.PowerSlack)
    if power < threshold then
        STATE.LastAction = "Farming Infinite lobby (Story power gate " .. tostring(math.floor(threshold)) .. ")"
        if not failedMatch then
            FARM_STATE.StoryPowerGate = {Stage = stage, Diff = diff, RequiredPower = required}
        end
        return false
    end

    if worldReady ~= true and not infiniteActive then
        return false
    end

    return startStory(stage, diff, data, power, required, false)
end

-- ============================================================================
-- AUTO REVIVE
-- ============================================================================
local function availableReviveTokens(data)
    if type(data) ~= "table" then return 0 end
    for _, key in ipairs({"reviveTokens", "revives", "revive"}) do
        local n = readMapCount(data[key])
        if n and n > 0 then return n end
    end
    if type(data.items) == "table" then
        for _, key in ipairs({"revive", "reviveToken", "revive_token"}) do
            local n = readMapCount(data.items[key])
            if n and n > 0 then return n end
        end
    end
    return 0
end

local function runAutoRevive(data)
    if not CONFIG.Revive.Enabled or not REMOTES.Revive then return end
    if WORKERS.Revive or clockNow() < RUNTIME.LastReviveAt then return end
    if not revivePromptVisible() then return end

    local inSpecial = FARM_STATE.StoryRun ~= nil or FARM_STATE.WorldBossRun ~= nil or RAID_STATE.InRaid == true
    local tokens = availableReviveTokens(data)
    local action = CONFIG.Revive.FallbackAction or "giveup"
    if CONFIG.Revive.UseTokenInSpecialModes and inSpecial and not RAID_STATE.InRaid and tokens > 0 then
        action = "token"
    end

    local started = launchWorker("Revive", function()
        return REMOTES.Revive:InvokeServer(action)
    end, {Action = action, Tokens = tokens, InSpecial = inSpecial, WasInRaid = RAID_STATE.InRaid})
    if started then
        RUNTIME.LastReviveAt = clockNow() + CONFIG.Revive.RetryDelay
        STATE.LastAction = "Revive requested: " .. action
    end
end

local function processReviveWorker()
    local worker = completedWorker("Revive")
    if not worker then return end
    local response = worker.Result
    local action = worker.Meta and worker.Meta.Action or "unknown"
    if worker.Ok and (response == nil or (type(response) == "table" and response.ok ~= false)) then
        STATE.LastRevive = action .. " accepted"
        if action == "giveup" then
            local pauseSec = tonumber(CONFIG.Story.FailPauseSeconds) or 600
            local retryAt = clockNow() + pauseSec
            local wasInStory = FARM_STATE.StoryRun ~= nil or getStoryInProgress() == true
            local wasInRaid = (worker.Meta and worker.Meta.WasInRaid == true) or RAID_STATE.InRaid == true

            if FARM_STATE.StoryRun then
                local stg = FARM_STATE.StoryRun.Stage
                local canFarmPrev = CONFIG.Story.FarmPreviousOnFail == true and (tonumber(stg) or 0) > 1 and not FARM_STATE.StoryRun.IsRepeatFarm
                FARM_STATE.StoryFail = {
                    Stage = stg,
                    Diff = FARM_STATE.StoryRun.Diff,
                    RequiredPower = FARM_STATE.StoryRun.RequiredPower,
                    RetryAt = retryAt,
                    FarmOffset = 1,
                    FarmDisabled = not canFarmPrev,
                }
                FARM_STATE.StoryRetryAt = retryAt
            end

            FARM_STATE.StoryRun = nil
            FARM_STATE.WorldBossRun = nil

            if wasInStory and REMOTES.Story then
                exitStoryToInfiniteLobby("revive_giveup", {Reason = "revive_giveup"})
            end
            if wasInRaid then
                triggerRaidFailureCooldown(RAID_STATE.ActiveDiff, "revive_giveup")
            end
        end
    else
        STATE.LastRevive = action .. " rejected"
    end
end

-- ============================================================================
-- AUTO GEAR & SALVAGE
-- ============================================================================
local function copyDataWithEquip(data)
    local copy = table.clone(data)
    copy.equip = {}
    for hero, slots in pairs(type(data.equip) == "table" and data.equip or {}) do
        copy.equip[hero] = type(slots) == "table" and table.clone(slots) or slots
    end
    return copy
end

local function collectWornGear(data)
    local worn = {}
    for _, slots in pairs(type(data.equip) == "table" and data.equip or {}) do
        if type(slots) == "table" then
            for _, gearId in pairs(slots) do
                if type(gearId) == "string" and gearId ~= "" then
                    worn[gearId] = true
                end
            end
        end
    end
    return worn
end

local function gearRarity(gearData)
    if type(gearData) ~= "table" then return 0 end
    local r = tonumber(gearData.r or gearData.rarity or gearData.rank)
    if r then return r end
    local gearMod = MODULES.Gear or MODULES.Equip
    local tplId = gearData.id or gearData.tpl or gearData.template or gearData.t
    if gearMod and type(gearMod.Defs) == "table" and tplId and type(gearMod.Defs[tplId]) == "table" then
        return tonumber(gearMod.Defs[tplId].r or gearMod.Defs[tplId].rarity) or 0
    end
    return 0
end

local function buildBestGearUpgrade(data, targetTeam)
    local meta = MODULES.Meta
    if not meta or type(meta.TeamPower) ~= "function" or type(targetTeam) ~= "table" or type(data.gear) ~= "table" then
        return nil
    end

    local slotsMax = math.max(1, math.floor(tonumber(meta.GearSlots) or 2))
    local worn = collectWornGear(data)

    local candidates = {}
    for gearId, gearData in pairs(data.gear) do
        if type(gearId) == "string" and type(gearData) == "table" and not worn[gearId] then
            candidates[#candidates + 1] = {
                Id = gearId,
                Score = gearRarity(gearData) * 1000 + (tonumber(gearData.lv or gearData.level) or 0),
            }
        end
    end
    if #candidates == 0 then return nil end

    table.sort(candidates, function(a, b) return a.Score > b.Score end)
    local limit = math.min(#candidates, CONFIG.Gear.MaxSimCandidates or 25)

    local okBase, basePower = pcall(meta.TeamPower, data)
    basePower = okBase and tonumber(basePower) or nil
    if not basePower then return nil end

    local best = nil
    local bestGain = tonumber(CONFIG.Gear.MinPowerGain) or 0.01

    for idx = 1, limit do
        local gearId = candidates[idx].Id
        for _, hero in ipairs(targetTeam) do
            local currentSlots = type(data.equip) == "table" and data.equip[hero] or {}
            local targetSlot = nil

            if type(meta.SameNameSlot) == "function" then
                local okSlot, sameName = pcall(meta.SameNameSlot, data, hero, gearId)
                if okSlot and tonumber(sameName) then targetSlot = math.floor(sameName) end
            end
            if not targetSlot then
                for slot = 1, slotsMax do
                    local currentId = type(currentSlots) == "table" and currentSlots[slot] or nil
                    if currentId == nil or currentId == "" then
                        targetSlot = slot
                        break
                    end
                end
            end
            if not targetSlot then targetSlot = 1 end

            local currentId = type(currentSlots) == "table" and currentSlots[targetSlot] or nil
            if currentId ~= gearId then
                local simulated = copyDataWithEquip(data)
                simulated.equip[hero] = simulated.equip[hero] or {}
                simulated.equip[hero][targetSlot] = gearId

                local okPower, newPower = pcall(meta.TeamPower, simulated)
                local gain = okPower and (tonumber(newPower) or basePower) - basePower or 0
                if gain > bestGain then
                    bestGain = gain
                    best = {GearId = gearId, Hero = hero, Slot = targetSlot, Gain = gain}
                end
            end
        end
    end
    return best
end

local function runAutoGear(data, targetTeam)
    if not CONFIG.Gear.Enabled or not REMOTES.Gear or WORKERS.Gear or clockNow() < (FARM_STATE.GearRetryAt or 0) then return false end
    local best = buildBestGearUpgrade(data, targetTeam)
    if not best then
        FARM_STATE.GearRetryAt = clockNow() + CONFIG.Gear.RetryDelay
        return false
    end
    local started = launchWorker("Gear", function()
        return REMOTES.Gear:InvokeServer("equip", best.Hero, best.Slot, best.GearId)
    end, best)
    if started then
        FARM_STATE.GearRetryAt = clockNow() + CONFIG.Gear.RetryDelay
        return true
    end
    return false
end

local function processGearWorker()
    local worker = completedWorker("Gear")
    if not worker then return end
    local response = worker.Result
    if worker.Ok and type(response) == "table" and response.ok == true then
        STATE.LastGear = "equipped on " .. tostring(worker.Meta and worker.Meta.Hero)
        FARM_STATE.GearRetryAt = clockNow() + 5
    else
        FARM_STATE.GearRetryAt = clockNow() + CONFIG.Gear.RetryDelay * 2
    end
end

local function invokeGearSalvageBatch(trashIds)
    local candidates = SALVAGE_ACTION_CACHE and {SALVAGE_ACTION_CACHE} or {
        {Action = "scrap", Single = false},
        {Action = "scrap", Single = true},
        {Action = "sellmany", Single = false},
        {Action = "salvage", Single = true},
        {Action = "sell", Single = true},
        {Action = "dismantle", Single = false},
        {Action = "dismantle", Single = true},
        {Action = "trash", Single = false},
        {Action = "delete", Single = true},
    }

    local lastRes = nil
    for _, cand in ipairs(candidates) do
        if cand.Single then
            local ok, res = pcall(function()
                return REMOTES.Gear:InvokeServer(cand.Action, trashIds[1])
            end)
            lastRes = ok and res or {ok = false, msg = tostring(res)}
            if ok and type(res) == "table" and res.ok == true then
                SALVAGE_ACTION_CACHE = cand
                local sold = 1
                for i = 2, math.min(#trashIds, 50) do
                    local ok2, res2 = pcall(function()
                        return REMOTES.Gear:InvokeServer(cand.Action, trashIds[i])
                    end)
                    if ok2 and type(res2) == "table" and res2.ok == true then
                        sold = sold + 1
                    else
                        break
                    end
                end
                return {ok = true, action = cand.Action, mode = "single", count = sold}
            end
        else
            local ok, res = pcall(function()
                return REMOTES.Gear:InvokeServer(cand.Action, trashIds)
            end)
            lastRes = ok and res or {ok = false, msg = tostring(res)}
            if ok and type(res) == "table" and res.ok == true then
                SALVAGE_ACTION_CACHE = cand
                return {ok = true, action = cand.Action, mode = "batch", count = #trashIds}
            end
        end
    end

    return lastRes
end

local function runAutoSalvage(data)
    if not CONFIG.Gear.Enabled or not CONFIG.Gear.AutoSalvage or not REMOTES.Gear then return false end
    if WORKERS.Gear or WORKERS.Salvage or clockNow() < (FARM_STATE.SalvageRetryAt or 0) then return false end
    if type(data.gear) ~= "table" then return false end

    local worn = collectWornGear(data)
    local maxRarity = tonumber(CONFIG.Gear.SellMaxRarity) or 2
    local trashIds = {}

    for gearId, gearData in pairs(data.gear) do
        if type(gearId) == "string" and type(gearData) == "table"
            and not worn[gearId]
            and gearData.locked ~= true then
            local r = gearRarity(gearData)
            if r > 0 and r <= maxRarity then
                trashIds[#trashIds + 1] = gearId
                if #trashIds >= 50 then break end
            end
        end
    end

    if #trashIds == 0 then
        FARM_STATE.SalvageRetryAt = clockNow() + CONFIG.Gear.SalvageDelay
        return false
    end

    local started = launchWorker("Salvage", function()
        return invokeGearSalvageBatch(trashIds)
    end, {Count = #trashIds, MaxRarity = maxRarity})

    if started then
        FARM_STATE.SalvageRetryAt = clockNow() + CONFIG.Gear.SalvageDelay
        return true
    end
    return false
end

local function processSalvageWorker()
    local worker = completedWorker("Salvage")
    if not worker then return end
    local response = worker.Result
    local count = worker.Meta and worker.Meta.Count or 0
    if worker.Ok and type(response) == "table" and response.ok == true then
        local actual = tonumber(response.count) or count
        STATE.LastGear = "salvaged " .. tostring(actual) .. " item(s)"
        FARM_STATE.SalvageRetryAt = clockNow() + 6
    else
        FARM_STATE.SalvageRetryAt = clockNow() + 600
    end
end

-- ============================================================================
-- AUTO LEVELING
-- ============================================================================
local function runAutoLevel(data, targetTeam)
    if not CONFIG.Leveling.Enabled or not REMOTES.Level or not MODULES.Balance then return false end
    if WORKERS.Scroll or clockNow() < (FARM_STATE.LevelRetryAt or 0) then return false end
    if type(MODULES.Balance.Scrolls) ~= "table" or type(MODULES.Defs.LevelOf) ~= "function" then return false end

    for _, key in ipairs(type(targetTeam) == "table" and targetTeam or {}) do
        if getStarRank(key, data) >= CONFIG.Leveling.MinStars then
            local okLevel, current, cap = pcall(MODULES.Defs.LevelOf, data, key)
            current = okLevel and tonumber(current) or nil
            cap = okLevel and tonumber(cap) or nil
            if current and cap and current < cap then
                local selected = nil
                local scrolls = data.scrolls or {}
                for _, scroll in ipairs(MODULES.Balance.Scrolls) do
                    if type(scroll) == "table" and type(scroll.id) == "string" then
                        local amount = tonumber(scrolls[scroll.id]) or 0
                        local xp = tonumber(scroll.xp) or 0
                        if amount > 0 and xp > 0 and (not selected or xp > selected.XP) then
                            selected = {Id = scroll.id, XP = xp, Amount = amount}
                        end
                    end
                end
                if selected then
                    local batch = selected.Amount >= CONFIG.Leveling.Batch and CONFIG.Leveling.Batch or 1
                    local started = launchWorker("Scroll", function()
                        return REMOTES.Level:InvokeServer("scroll", key, selected.Id, batch)
                    end, {Key = key, ScrollId = selected.Id, Amount = batch})
                    if started then
                        FARM_STATE.LevelRetryAt = clockNow() + CONFIG.Leveling.RetryDelay
                        return true
                    end
                    return false
                end
            end
        end
    end
    return false
end

local function processScrollWorker()
    local worker = completedWorker("Scroll")
    if not worker then return end
    local response = worker.Result
    if worker.Ok and type(response) == "table" and response.ok == true then
        local newLevel = tonumber(response.lv)
        STATE.LastAction = "Leveled " .. tostring(worker.Meta.Key) .. (newLevel and (" to " .. tostring(newLevel)) or "")
        FARM_STATE.LevelRetryAt = clockNow() + 2
    else
        FARM_STATE.LevelRetryAt = clockNow() + CONFIG.Leveling.RetryDelay * 3
    end
end

-- ============================================================================
-- AUTO CREST SYSTEM
-- ============================================================================
local function resolveCrestRarityRanks()
    local crests = MODULES.Crests
    local fallback = tonumber(CONFIG.Crest.FallbackMinRarity) or 4
    if type(crests) ~= "table" then return fallback, fallback + 1 end

    local mythicRank, secretRank = nil, nil
    local checkTables = {crests.Rarities, crests.RarityNames, crests.Ranks}
    for _, tbl in ipairs(checkTables) do
        if type(tbl) == "table" then
            for k, v in pairs(tbl) do
                local name = type(v) == "string" and string.lower(v) or (type(v) == "table" and string.lower(tostring(v.name or "")) or "")
                local rankNum = tonumber(k) or (type(v) == "table" and tonumber(v.r or v.rank or v.id) or nil)
                if rankNum then
                    if string.find(name, "mythic", 1, true) and (not mythicRank or rankNum < mythicRank) then
                        mythicRank = rankNum
                    end
                    if string.find(name, "secret", 1, true) and (not secretRank or rankNum > secretRank) then
                        secretRank = rankNum
                    end
                end
            end
        end
    end

    if (not mythicRank or not secretRank) and type(crests.Defs) == "table" then
        local maxRank = 0
        for _, def in pairs(crests.Defs) do
            if type(def) == "table" then
                local r = tonumber(def.r or def.rarity) or 0
                if r > maxRank then maxRank = r end
                local rName = string.lower(tostring(def.rarityName or def.tier or ""))
                if r > 0 and string.find(rName, "mythic", 1, true) and (not mythicRank or r < mythicRank) then
                    mythicRank = r
                end
                if r > 0 and string.find(rName, "secret", 1, true) and (not secretRank or r > secretRank) then
                    secretRank = r
                end
            end
        end
        if maxRank >= 4 then
            if not secretRank then secretRank = maxRank end
            if not mythicRank then mythicRank = maxRank - 1 end
        end
    end

    mythicRank = mythicRank or fallback
    secretRank = secretRank or (mythicRank + 1)
    return mythicRank, secretRank
end

local function extractCrestIdAndRank(crestVal)
    if crestVal == nil or crestVal == "" then return nil, -1 end
    local crests = MODULES.Crests
    local mythicRank, secretRank = resolveCrestRarityRanks()

    local id = nil
    local directRank = nil
    if type(crestVal) == "table" then
        directRank = tonumber(crestVal.r or crestVal.rarity)
        id = crestVal.c or crestVal.crest or crestVal.id
    else
        id = tostring(crestVal)
    end

    if id ~= nil and type(crests) == "table" and type(crests.Defs) == "table" and type(crests.Defs[tostring(id)]) == "table" then
        local def = crests.Defs[tostring(id)]
        local defRank = tonumber(def.r or def.rarity)
        if defRank ~= nil then return tostring(id), defRank end
    end

    if directRank ~= nil then
        return id and tostring(id) or nil, directRank
    end

    if id ~= nil then
        local low = string.lower(tostring(id))
        if string.find(low, "secret", 1, true) then return tostring(id), secretRank end
        if string.find(low, "mythic", 1, true) then return tostring(id), mythicRank end
    end
    return id and tostring(id) or nil, 0
end

local function crestStatScore(crestVal)
    local id = extractCrestIdAndRank(crestVal)
    local crests = MODULES.Crests
    local def = (id and type(crests) == "table" and type(crests.Defs) == "table") and crests.Defs[id] or nil
    local stats = (type(def) == "table" and def.stats) or (type(crestVal) == "table" and crestVal.stats) or nil
    if type(stats) ~= "table" then return 0 end
    return (tonumber(stats.atk) or 0) * 3
        + (tonumber(stats.sp) or 0) * 2
        + (tonumber(stats.spd) or 0) * 2
        + (tonumber(stats.crit) or 0) * 2
        + (tonumber(stats.en) or 0)
        + (tonumber(stats.hp) or 0)
        + (tonumber(stats.dr) or 0)
        + (tonumber(stats.dodge) or 0)
        + (tonumber(stats.ls) or 0)
end

local function shouldReplaceCrest(oldVal, newVal, minTargetRank)
    local _, newRank = extractCrestIdAndRank(newVal)
    if newRank < minTargetRank then return false end
    local oldId, oldRank = extractCrestIdAndRank(oldVal)
    if not oldId or oldRank < minTargetRank then return true end
    if newRank ~= oldRank then return newRank > oldRank end
    return crestStatScore(newVal) > crestStatScore(oldVal)
end

local function getHeroCrestId(data, key)
    local crests = MODULES.Crests
    if crests and type(crests.Of) == "function" then
        local ok, id = pcall(crests.Of, data, key)
        if ok and id ~= nil then return id end
    end
    if type(data.crests) == "table" then
        return data.crests[key]
    end
    return nil
end

local function runAutoCrest(data, targetTeam)
    if not CONFIG.Crest.Enabled or not REMOTES.Crest or not MODULES.Crests then return false end
    if WORKERS.Crest or clockNow() < (FARM_STATE.CrestRetryAt or 0) then return false end

    local equippedList = (type(data.team) == "table" and #data.team > 0) and data.team or targetTeam
    if type(equippedList) ~= "table" or #equippedList == 0 then return false end

    local crests = MODULES.Crests
    local tokens = tonumber(data.crestTokens or data.crestsTokens or data.tokens) or 0
    local cost = tonumber(crests.RollCost) or 1
    if tokens < cost then return false end

    local mythicRank, secretRank = resolveCrestRarityRanks()

    local pendingData = data.crestPending or data.pendingCrest or (type(data.crests) == "table" and data.crests.pending)
    if pendingData ~= nil then
        local pendingHero = type(pendingData) == "table" and (pendingData.hero or pendingData.char) or nil
        local currentEquipped = pendingHero and getHeroCrestId(data, pendingHero) or nil
        local keepPending = shouldReplaceCrest(currentEquipped, pendingData, mythicRank)
        pcall(function()
            REMOTES.Crest:InvokeServer(keepPending and "replace" or "keep", nil)
        end)
    end

    local chosenHero, chosenSlotIndex, targetRank, phaseLabel = nil, nil, mythicRank, "Mythic/Secret"
    for idx, key in ipairs(equippedList) do
        if type(key) == "string" and key ~= "" then
            local currentCrest = getHeroCrestId(data, key)
            local _, currentRank = extractCrestIdAndRank(currentCrest)
            if currentRank < mythicRank then
                chosenHero = key
                chosenSlotIndex = idx
                targetRank = mythicRank
                phaseLabel = "Mythic/Secret"
                break
            end
        end
    end

    if not chosenHero and CONFIG.Crest.UpgradeMythicToSecret and secretRank > mythicRank then
        for idx, key in ipairs(equippedList) do
            if type(key) == "string" and key ~= "" then
                local currentCrest = getHeroCrestId(data, key)
                local _, currentRank = extractCrestIdAndRank(currentCrest)
                if currentRank < secretRank then
                    chosenHero = key
                    chosenSlotIndex = idx
                    targetRank = secretRank
                    phaseLabel = "Secret upgrade"
                    break
                end
            end
        end
    end

    if not chosenHero then
        STATE.LastCrest = CONFIG.Crest.UpgradeMythicToSecret
            and "all equipped heroes have Secret"
            or "all equipped heroes have Mythic/Secret"
        FARM_STATE.CrestRetryAt = clockNow() + 60
        return false
    end

    local maxRolls = math.min(math.floor(tokens / cost), CONFIG.Crest.MaxRollsPerRun)
    local started = launchWorker("Crest", function()
        local rolledCount = 0
        local currentCrest = getHeroCrestId(getData() or data, chosenHero)

        if not CREST_USE_ROLL_FALLBACK then
            local final = nil
            local autoSupported = true
            for _ = 1, maxRolls do
                local ok, response = pcall(function()
                    return REMOTES.Crest:InvokeServer("auto", {chosenHero, targetRank})
                end)
                if not ok or type(response) ~= "table" or response.ok ~= true or type(response.res) ~= "table" then
                    if rolledCount == 0 then
                        autoSupported = false
                        CREST_USE_ROLL_FALLBACK = true
                    else
                        return {Outcome = "error", Raw = response, Rolled = rolledCount}
                    end
                    break
                end
                rolledCount = rolledCount + 1
                final = response.res
                if final.hit or final.out then break end
                task.wait(CONFIG.Crest.StepDelay)
            end

            if autoSupported then
                if final and final.hit and final.pending then
                    local choice = shouldReplaceCrest(final.old or currentCrest, final.crest, targetRank) and "replace" or "keep"
                    local cOk, cRes = pcall(function() return REMOTES.Crest:InvokeServer(choice) end)
                    if not cOk or type(cRes) ~= "table" or cRes.ok ~= true then
                        return {Outcome = "choice_failed", Raw = cRes, Rolled = rolledCount}
                    end
                    return {Outcome = choice, Rolled = rolledCount, Crest = final.crest}
                end
                if final and final.hit then return {Outcome = "hit", Rolled = rolledCount, Crest = final.crest} end
                if final and final.out == "tokens" then return {Outcome = "out_of_tokens", Rolled = rolledCount} end
                return {Outcome = "batch_done", Rolled = rolledCount}
            end
        end

        for _ = 1, maxRolls do
            local ok, response = pcall(function()
                return REMOTES.Crest:InvokeServer("roll", chosenHero)
            end)
            if not ok then
                return {Outcome = "error", Raw = response, Rolled = rolledCount}
            end
            rolledCount = rolledCount + 1

            local freshData = getData() or data
            local freshPending = freshData.crestPending or freshData.pendingCrest
                or (type(freshData.crests) == "table" and freshData.crests.pending)
            local inspectObj = freshPending or response
            if inspectObj == nil or type(inspectObj) == "boolean" then
                inspectObj = getHeroCrestId(freshData, chosenHero)
            end

            local accept = shouldReplaceCrest(currentCrest, inspectObj, targetRank)
            local choice = accept and "replace" or "keep"
            pcall(function()
                REMOTES.Crest:InvokeServer(choice, nil)
            end)

            if accept then
                return {Outcome = "replace", Rolled = rolledCount, Crest = inspectObj}
            end
            task.wait(CONFIG.Crest.StepDelay)
        end
        return {Outcome = "batch_done", Rolled = rolledCount}
    end, {Key = chosenHero, Slot = chosenSlotIndex, MaxRolls = maxRolls, TargetRank = targetRank, Phase = phaseLabel})

    if started then
        FARM_STATE.CrestRetryAt = clockNow() + CONFIG.Crest.RetryDelay
        STATE.LastAction = "Rolling " .. phaseLabel .. " crest for slot #" .. tostring(chosenSlotIndex) .. " (" .. tostring(chosenHero) .. ")"
        return true
    end
    return false
end

local function processCrestWorker()
    local worker = completedWorker("Crest")
    if not worker then return end
    local response = worker.Result
    local outcome = type(response) == "table" and response.Outcome or "error"
    local rolled = type(response) == "table" and (response.Rolled or 0) or 0
    if worker.Ok and (outcome == "replace" or outcome == "hit") then
        STATE.LastCrest = tostring(worker.Meta.Phase) .. " equipped on " .. tostring(worker.Meta.Key)
        STATE.LastAction = STATE.LastCrest
        FARM_STATE.CrestRetryAt = clockNow() + 1
    elseif outcome == "error" then
        STATE.LastCrest = "error on " .. tostring(worker.Meta.Key)
        FARM_STATE.CrestRetryAt = clockNow() + CONFIG.Crest.RetryDelay
    else
        STATE.LastCrest = "rolled " .. tostring(rolled) .. "x on " .. tostring(worker.Meta.Key) .. " (" .. tostring(outcome) .. ")"
        FARM_STATE.CrestRetryAt = clockNow() + 2
    end
end

-- ============================================================================
-- AWAKENING / EVOLVE: STRICT 6+ STARS ONLY
-- ============================================================================
local function invokeEvolveHero(key)
    if CONFIG.Evolve.AutoCraftMedals then
        pcall(function()
            REMOTES.Evolve:InvokeServer(key, "craftmedal")
        end)
        task.wait(0.15)
    end

    local ok, res = pcall(function()
        return REMOTES.Evolve:InvokeServer(key)
    end)
    if ok and type(res) == "table" and res.ok == true then
        return res
    end

    local actions = EVOLVE_ACTION_CACHE and {EVOLVE_ACTION_CACHE} or {"evolve", "awaken", "evo"}
    local lastRes = ok and res or {ok = false, msg = tostring(res)}
    for _, act in ipairs(actions) do
        local ok2, res2 = pcall(function()
            return REMOTES.Evolve:InvokeServer(act, key)
        end)
        lastRes = ok2 and res2 or {ok = false, msg = tostring(res2)}
        if ok2 and type(res2) == "table" and res2.ok == true then
            EVOLVE_ACTION_CACHE = act
            return res2
        end
    end
    return lastRes
end

local function runAutoEvolve(data, targetTeam)
    if not CONFIG.Evolve.Enabled or not REMOTES.Evolve then return false end
    if WORKERS.Evolve or WORKERS.Summon or clockNow() < RUNTIME.LastEvolveAt then return false end

    local equippedList = (type(data.team) == "table" and #data.team > 0) and data.team or targetTeam
    local candidates = CONFIG.Evolve.OnlyTopTeam and (equippedList or {}) or collectHeroKeys(data)
    local minStars = tonumber(CONFIG.Evolve.MinStars) or 6

    local ordered = {}
    local seen = {}
    for _, key in ipairs(equippedList or {}) do
        if type(key) == "string" and not seen[key] and getStarRank(key, data) >= minStars then
            seen[key] = true
            ordered[#ordered + 1] = key
        end
    end
    for _, key in ipairs(candidates) do
        if type(key) == "string" and not seen[key] and getStarRank(key, data) >= minStars then
            seen[key] = true
            ordered[#ordered + 1] = key
        end
    end

    if #ordered == 0 then
        RUNTIME.LastEvolveAt = clockNow() + CONFIG.Evolve.RetryDelay
        return false
    end

    local started = launchWorker("Evolve", function()
        for _, key in ipairs(ordered) do
            local res = invokeEvolveHero(key)
            if type(res) == "table" and res.ok == true then
                return {ok = true, Key = key, Res = res}
            end
        end
        return {ok = false, Checked = #ordered}
    end, {EligibleCount = #ordered, MinStars = minStars})

    if started then
        RUNTIME.LastEvolveAt = clockNow() + CONFIG.Evolve.RetryDelay
        return true
    end
    return false
end

local function processEvolveWorker(data)
    local worker = completedWorker("Evolve")
    if not worker then return end
    local response = worker.Result
    if worker.Ok and type(response) == "table" and response.ok == true and response.Key then
        local key = response.Key
        local currentData = getData() or data
        local newStars = getStarRank(key, currentData)
        STATE.LastEvolve = "awakened " .. safeText(key) .. " (" .. tostring(newStars) .. "★)"
        RUNTIME.LastEvolveAt = clockNow() + 3
    else
        local checked = type(response) == "table" and response.Checked or 0
        STATE.LastEvolve = "checked " .. tostring(checked) .. " 6★+ hero(es) — none ready"
        RUNTIME.LastEvolveAt = clockNow() + CONFIG.Evolve.RetryDelay
    end
end

-- ============================================================================
-- KITCHEN / RAMEN (STRICTLY DRAGON BUN & CELESTIAL SHAVED ICE ONLY)
-- ============================================================================
local function findBestRamenPlan(data)
    local ramenMod = MODULES.Ramen
    local defs = ramenMod and (ramenMod.Defs or ramenMod.Recipes or ramenMod.Bowls or ramenMod.Dishes or ramenMod.Menu) or nil
    local foodBag = type(data.foods) == "table" and data.foods or {}
    local ingBag = type(data.ingr) == "table" and data.ingr or {}
    local allowed = CONFIG.Ramen.AllowedDishes or {"dragonbun", "shavedice"}

    -- 1. If we already have dragonbun or shavedice in foods bag, eat it first
    for _, recipeId in ipairs(allowed) do
        local qty = readMapCount(foodBag[recipeId]) or 0
        if qty >= 1 then
            return {Mode = "eat", RecipeId = recipeId}
        end
    end

    -- 2. Otherwise cook 1 dragonbun or shavedice using Ramen:InvokeServer("cook", recipeId, 1) and eat it
    if CONFIG.Ramen.AutoCraft then
        for _, recipeId in ipairs(allowed) do
            local info = type(defs) == "table" and defs[recipeId] or nil
            if type(info) == "table" then
                local gemCost = tonumber(info.gems or info.gemCost) or 0
                local reqTable = info.cost or info.ingredients or info.req or info.recipe
                if gemCost <= 0 and type(reqTable) == "table" then
                    local canCraft = true
                    for matId, need in pairs(reqTable) do
                        if type(need) == "number" and need > 0 then
                            if (readMapCount(ingBag[matId]) or 0) < need then
                                canCraft = false
                                break
                            end
                        end
                    end
                    if canCraft then
                        return {Mode = "craft_and_eat", RecipeId = recipeId}
                    end
                end
            else
                -- If Ramen module defs are not exposed, let the server validate ingredients on "cook"
                return {Mode = "craft_and_eat", RecipeId = recipeId}
            end
        end
    end

    return nil
end

local function invokeRamenCraftAndEat(plan)
    local allowed = CONFIG.Ramen.AllowedDishes or {"dragonbun", "shavedice"}
    local candidates = {plan.RecipeId}
    for _, dish in ipairs(allowed) do
        if dish ~= plan.RecipeId then
            candidates[#candidates + 1] = dish
        end
    end

    local lastRes = {ok = false}
    for _, recipeId in ipairs(candidates) do
        if plan.Mode == "craft_and_eat" then
            pcall(function()
                REMOTES.Ramen:InvokeServer("cook", recipeId, 1)
            end)
            task.wait(0.25)
        end

        local ok, res = pcall(function()
            return REMOTES.Ramen:InvokeServer("eat", recipeId, false)
        end)
        if ok and res ~= false and (type(res) ~= "table" or res.ok ~= false) then
            return type(res) == "table" and res or {ok = true}, recipeId
        end

        local eatActions = RAMEN_ACTION_CACHE and {RAMEN_ACTION_CACHE} or {"eat", "use", "consume", "feed"}
        lastRes = ok and res or {ok = false, msg = tostring(res)}
        for _, act in ipairs(eatActions) do
            local ok2, res2 = pcall(function()
                return REMOTES.Ramen:InvokeServer(act, recipeId, 1)
            end)
            lastRes = ok2 and res2 or {ok = false, msg = tostring(res2)}
            if ok2 and type(res2) == "table" and res2.ok == true then
                RAMEN_ACTION_CACHE = act
                return res2, recipeId
            end
        end
    end

    return lastRes, plan.RecipeId
end

local function runAutoRamen(data)
    if not CONFIG.Ramen.Enabled or not REMOTES.Ramen then return false end
    if WORKERS.Ramen or clockNow() < RUNTIME.LastRamenAt then return false end

    local nowServer = serverTavernNow()
    if type(data.meal) == "table" and next(data.meal) ~= nil then
        local exp = tonumber(data.meal.untilT or data.meal.endTime or data.meal.expires)
        if not exp or exp > nowServer then
            STATE.LastRamen = "active (" .. tostring(data.meal.k or "meal") .. ")"
            RUNTIME.LastRamenAt = clockNow() + CONFIG.Ramen.RetryDelay
            return false
        end
    elseif type(data.meal) == "string" and data.meal ~= "" then
        STATE.LastRamen = "active (" .. data.meal .. ")"
        RUNTIME.LastRamenAt = clockNow() + CONFIG.Ramen.RetryDelay
        return false
    end

    local plan = findBestRamenPlan(data)
    if not plan then
        RUNTIME.LastRamenAt = clockNow() + CONFIG.Ramen.RetryDelay
        return false
    end

    local started = launchWorker("Ramen", function()
        local res, usedDish = invokeRamenCraftAndEat(plan)
        if type(res) == "table" then
            res._usedDish = usedDish
        end
        return res
    end, plan)
    if started then
        RUNTIME.LastRamenAt = clockNow() + CONFIG.Ramen.RetryDelay
        STATE.LastAction = "Kitchen (" .. plan.Mode .. "): " .. safeText(plan.RecipeId)
        return true
    end
    return false
end

local function processRamenWorker()
    local worker = completedWorker("Ramen")
    if not worker then return end
    local response = worker.Result
    local recipe = (type(response) == "table" and response._usedDish) or (worker.Meta and worker.Meta.RecipeId) or "meal"
    if worker.Ok and type(response) == "table" and response.ok == true then
        STATE.LastRamen = "active (" .. safeText(recipe) .. ")"
    else
        STATE.LastRamen = "skipped / missing ingredients"
        RUNTIME.LastRamenAt = clockNow() + CONFIG.Ramen.RetryDelay * 2
    end
end

-- ============================================================================
-- PETS & EGGS (ANTI-SPAM SLOT GUARD)
-- ============================================================================
local function petRarity(petInfo)
    if type(petInfo) ~= "table" then return 0 end
    local direct = tonumber(petInfo.r or petInfo.rarity)
    if direct then return direct end
    local petsMod = MODULES.Pets
    local tpl = petInfo.k or petInfo.id or petInfo.key or petInfo.pet
    if petsMod and type(petsMod.Defs) == "table" and tpl and type(petsMod.Defs[tpl]) == "table" then
        return tonumber(petsMod.Defs[tpl].r or petsMod.Defs[tpl].rarity) or 0
    end
    return 0
end

local function petPowerScore(petInfo)
    if type(petInfo) ~= "table" then return 0 end
    local r = petRarity(petInfo)
    local stars = tonumber(petInfo.st or petInfo.star or petInfo.stars) or 0
    local lv = tonumber(petInfo.lv or petInfo.level) or 1
    local mult = tonumber(petInfo.mult or petInfo.power or petInfo.atk) or 0
    return (r * 100000) + (stars * 1000) + (lv * 100) + mult
end

local function isPetLocked(uidStr, petInfo)
    if SESSION_LOCKED_PETS[uidStr] == true then return true end
    if type(petInfo) ~= "table" then return false end
    return petInfo.locked == true or petInfo.lock == true or petInfo.l == true
end

local function getExplicitPetSlot(petInfo)
    if type(petInfo) ~= "table" then return nil end
    local s = tonumber(petInfo.slot)
    if s and s >= 1 then return math.floor(s) end
    return nil
end

local function isPetAlreadyEquipped(uidStr, petInfo, data)
    if type(petInfo) == "table" and (petInfo.equipped == true or petInfo.eq == true or getExplicitPetSlot(petInfo) ~= nil) then
        return true
    end
    if type(data.petId) == "string" and tostring(data.petId) == uidStr then
        return true
    elseif type(data.petId) == "table" then
        for _, v in pairs(data.petId) do
            local id = type(v) == "table" and (v.uid or v.id) or v
            if id ~= nil and tostring(id) == uidStr then
                return true
            end
        end
    end
    for _, eqUid in pairs(SESSION_PET_SLOTS) do
        if tostring(eqUid) == uidStr then
            return true
        end
    end
    return false
end

local function collectEquippedPetIds(data, petBag)
    local equippedList = {}
    local equippedSet = {}

    local function register(uid)
        if uid == nil or uid == false or uid == "" then return end
        local key = tostring(uid)
        if petBag[key] ~= nil and not equippedSet[key] then
            equippedSet[key] = true
            equippedList[#equippedList + 1] = {
                Id = key,
                Kind = tostring(petBag[key].k or petBag[key].id or key),
                Score = petPowerScore(petBag[key]),
            }
        end
    end

    if type(data.petId) == "string" then
        register(data.petId)
    elseif type(data.petId) == "table" then
        for _, v in pairs(data.petId) do
            register(type(v) == "table" and (v.uid or v.id) or v)
        end
    end

    for uid, petInfo in pairs(petBag) do
        if type(petInfo) == "table" and (petInfo.equipped == true or petInfo.eq == true or getExplicitPetSlot(petInfo) ~= nil) then
            register(tostring(uid))
        end
    end

    local maxSlots = tonumber(CONFIG.Pets.MaxSlots) or 3
    for slot = 1, maxSlots do
        local uid = SESSION_PET_SLOTS[slot]
        if uid then
            if petBag[uid] ~= nil then
                register(uid)
            else
                SESSION_PET_SLOTS[slot] = nil
            end
        end
    end

    return equippedList, equippedSet
end

local function canAttemptPetEquip(slot, uidStr)
    local now = clockNow()
    local cd = tonumber(CONFIG.Pets.EquipCooldown) or 25
    if SESSION_PET_SLOTS[slot] == uidStr and (now - (SESSION_PET_EQUIP_COOLDOWN[slot] or 0)) < cd then
        return false
    end
    return true
end

local function runAutoPets(data)
    if not CONFIG.Pets.Enabled or not REMOTES.Pet then return false end
    if WORKERS.Pet or clockNow() < RUNTIME.LastPetAt then return false end

    local petBag = type(data.petBag) == "table" and data.petBag or {}
    local petsMod = MODULES.Pets
    local maxSlots = math.max(1, math.floor(tonumber(petsMod and (petsMod.MaxSlots or petsMod.EquipSlots)) or CONFIG.Pets.MaxSlots or 3))

    for uid, petInfo in pairs(petBag) do
        local uidStr = tostring(uid)
        if type(petInfo) == "table" and not isPetLocked(uidStr, petInfo) then
            if petRarity(petInfo) >= CONFIG.Pets.AutoLockMinRarity then
                local started = launchWorker("Pet", function()
                    local ok, res = pcall(function()
                        return REMOTES.Pet:InvokeServer("lock", uidStr, true)
                    end)
                    if ok and type(res) == "table" and res.ok == true then
                        SESSION_LOCKED_PETS[uidStr] = true
                    end
                    return res
                end, {Action = "lock", PetId = uidStr})
                if started then
                    RUNTIME.LastPetAt = clockNow() + 2
                    return true
                end
            end
        end
    end

    if CONFIG.Pets.AutoEquipAllSlots and next(petBag) ~= nil then
        local equippedList, equippedSet = collectEquippedPetIds(data, petBag)
        local unequipped = {}
        for uid, petInfo in pairs(petBag) do
            local uidStr = tostring(uid)
            if type(petInfo) == "table" and not equippedSet[uidStr] and not isPetAlreadyEquipped(uidStr, petInfo, data) then
                unequipped[#unequipped + 1] = {
                    Id = uidStr,
                    Kind = tostring(petInfo.k or petInfo.id or uidStr),
                    Score = petPowerScore(petInfo),
                }
            end
        end
        table.sort(unequipped, function(a, b)
            if a.Score ~= b.Score then return a.Score > b.Score end
            return a.Id < b.Id
        end)

        if #unequipped > 0 then
            local bestNew = unequipped[1]
            if #equippedList < maxSlots then
                local slot = #equippedList + 1
                if canAttemptPetEquip(slot, bestNew.Id) then
                    local started = launchWorker("Pet", function()
                        local ok, res = pcall(function() return REMOTES.Pet:InvokeServer("equip", bestNew.Id, slot) end)
                        if not ok or type(res) ~= "table" or res.ok ~= true then
                            ok, res = pcall(function() return REMOTES.Pet:InvokeServer("equip", bestNew.Id) end)
                        end
                        SESSION_PET_SLOTS[slot] = bestNew.Id
                        SESSION_PET_EQUIP_COOLDOWN[slot] = clockNow()
                        return res
                    end, {Action = "equip", Slot = slot, PetId = bestNew.Id, Kind = bestNew.Kind})
                    if started then
                        RUNTIME.LastPetAt = clockNow() + CONFIG.Pets.RetryDelay
                        return true
                    end
                end
            else
                table.sort(equippedList, function(a, b) return a.Score < b.Score end)
                local weakestEq = equippedList[1]
                if weakestEq and bestNew.Score > weakestEq.Score then
                    local swapSlot = 1
                    for s = 1, maxSlots do
                        if SESSION_PET_SLOTS[s] == weakestEq.Id then swapSlot = s break end
                    end
                    if canAttemptPetEquip(swapSlot, bestNew.Id) then
                        local started = launchWorker("Pet", function()
                            pcall(function() REMOTES.Pet:InvokeServer("unequip", weakestEq.Id) end)
                            task.wait(0.15)
                            local ok, res = pcall(function() return REMOTES.Pet:InvokeServer("equip", bestNew.Id, swapSlot) end)
                            if not ok or type(res) ~= "table" or res.ok ~= true then
                                ok, res = pcall(function() return REMOTES.Pet:InvokeServer("equip", bestNew.Id) end)
                            end
                            SESSION_PET_SLOTS[swapSlot] = bestNew.Id
                            SESSION_PET_EQUIP_COOLDOWN[swapSlot] = clockNow()
                            return res
                        end, {Action = "swap", Slot = swapSlot, OldPet = weakestEq.Id, PetId = bestNew.Id, Kind = bestNew.Kind})
                        if started then
                            RUNTIME.LastPetAt = clockNow() + CONFIG.Pets.RetryDelay
                            return true
                        end
                    end
                end
            end
        end
    end

    if CONFIG.Pets.AutoHatchInventory then
        local petCount = 0
        for _ in pairs(petBag) do petCount = petCount + 1 end
        local maxBag = tonumber(petsMod and (petsMod.MaxBag or petsMod.Cap)) or 100
        if petCount < maxBag then
            local eggQueues = {
                {Name = "petEggs",   Idx = 1, Qty = tonumber(data.petEggs) or 0},
                {Name = "beastEggs", Idx = 2, Qty = tonumber(data.beastEggs) or 0},
                {Name = "mapEggs",   Idx = 3, Qty = tonumber(data.mapEggs) or 0},
            }
            for _, egg in ipairs(eggQueues) do
                if egg.Qty >= 1 then
                    local started = launchWorker("Pet", function()
                        return REMOTES.Pet:InvokeServer("hatch", egg.Idx, nil)
                    end, {Action = "hatch", EggId = egg.Name, Remaining = egg.Qty - 1})
                    if started then
                        RUNTIME.LastPetAt = clockNow() + 2
                        return true
                    end
                end
            end
        end
    end

    if CONFIG.Pets.AutoFuse then
        local _, equippedSet = collectEquippedPetIds(data, petBag)
        local buckets = {}
        for uid, petInfo in pairs(petBag) do
            local uidStr = tostring(uid)
            if type(petInfo) == "table" and not equippedSet[uidStr] and not isPetLocked(uidStr, petInfo) then
                local star = tonumber(petInfo.st or petInfo.star or petInfo.stars) or 0
                local kind = tostring(petInfo.k or petInfo.id or "")
                if kind ~= "" and star < (CONFIG.Pets.MaxFuseStar or 4) then
                    local bucketKey = kind .. "_" .. tostring(star)
                    buckets[bucketKey] = buckets[bucketKey] or {}
                    table.insert(buckets[bucketKey], uidStr)
                end
            end
        end

        for bucketKey, uidList in pairs(buckets) do
            if #uidList >= 4 then
                local baseUid = uidList[1]
                local fodder = {uidList[2], uidList[3], uidList[4]}
                local started = launchWorker("Pet", function()
                    local lastRes = nil
                    for _, fUid in ipairs(fodder) do
                        local ok, res = pcall(function()
                            return REMOTES.Pet:InvokeServer("fuse", baseUid, fUid)
                        end)
                        lastRes = ok and res or {ok = false}
                        task.wait(0.15)
                    end
                    return lastRes
                end, {Action = "fuse", Bucket = bucketKey, Base = baseUid})
                if started then
                    RUNTIME.LastPetAt = clockNow() + CONFIG.Pets.RetryDelay
                    return true
                end
            end
        end
    end

    return false
end

local function processPetWorker()
    local worker = completedWorker("Pet")
    if not worker then return end
    local response = worker.Result
    local action = worker.Meta and worker.Meta.Action or "action"
    if worker.Ok and type(response) == "table" and response.ok == true then
        STATE.LastPet = action .. " ok"
        RUNTIME.LastPetAt = clockNow() + 4
    else
        STATE.LastPet = action .. " skipped"
        RUNTIME.LastPetAt = clockNow() + CONFIG.Pets.RetryDelay
    end
end

-- ============================================================================
-- AUCTION CLAIM
-- ============================================================================
local function runAutoAuction()
    if not CONFIG.Auction.AutoClaim or not REMOTES.Auction then return false end
    if WORKERS.Auction or clockNow() < RUNTIME.LastAuctionAt then return false end

    local started = launchWorker("Auction", function()
        return REMOTES.Auction:InvokeServer("claim")
    end, {})
    if started then
        RUNTIME.LastAuctionAt = clockNow() + CONFIG.Auction.ClaimDelay
        return true
    end
    return false
end

local function processAuctionWorker()
    local worker = completedWorker("Auction")
    if not worker then return end
    local res = worker.Result
    if worker.Ok and type(res) == "table" and res.ok == true then
        STATE.LastAuction = "claimed won/expired mail"
    else
        STATE.LastAuction = "no pending mail"
    end
end

-- ============================================================================
-- INITIALIZATION & MAIN SCHEDULER
-- ============================================================================
local function initialize()
    if RUNTIME.Initialized then
        refreshOptionalModules()
        refreshOptionalRemotes()
        attachRaidListeners()
        return true
    end
    if not game:IsLoaded() then return false end

    setupAntiAfk()

    local client = getChild(ReplicatedStorage, "Client")
    local shared = getChild(ReplicatedStorage, "Shared")
    if not client or not shared then
        setError("Initialization waiting: ReplicatedStorage.Client/Shared not ready")
        return false
    end

    local ui, uiErr = requireModule(client, "UI")
    if not ui then setError("Summon initialization: " .. safeText(uiErr)); return false end
    MODULES.UI = ui

    local defs, defsErr = requireModule(shared, "Defs")
    if not defs then setError("Summon initialization: " .. safeText(defsErr)); return false end
    MODULES.Defs = defs

    local roll = findRemote("Roll", "RemoteFunction")
    if not roll then
        setError("Required summon remote unavailable: ReplicatedStorage.Remotes.Roll (RemoteFunction)")
        return false
    end
    REMOTES.Roll = roll

    local ok, data = pcall(function() return MODULES.UI.Data() end)
    if not ok or type(data) ~= "table" or tonumber(data.gems) == nil then
        setError("UI.Data() or Gems field is not ready; summon core will retry")
        return false
    end

    RUNTIME.Initialized = true
    STATE.LastAction = "Summon core initialized"
    STATE.SummonDecision = "Ready; selecting the largest affordable Standard pull"
    clearError()

    startOptionalModules(client, shared)
    refreshOptionalRemotes()
    attachRaidListeners()
    return true
end

local function processFarmWorkers(data)
    processRaidWorkers()
    processWorldBossWorkers()
    processStoryWorkers()
    processScrollWorker()
    processGearWorker()
    processSalvageWorker()
    processCrestWorker()
    processReviveWorker()
    processEvolveWorker(data)
    processRamenWorker()
    processPetWorker()
    processAuctionWorker()
end

local function runStaggeredMaintenance(data, targetTeam)
    local tasks = {
        function() return runAutoGear(data, targetTeam) end,
        function() return runAutoSalvage(data) end,
        function() return runAutoLevel(data, targetTeam) end,
        function() return runAutoCrest(data, targetTeam) end,
        function() return runAutoEvolve(data, targetTeam) end,
        function() return runAutoRamen(data) end,
        function() return runAutoPets(data) end,
        function() return runAutoAuction() end,
    }
    local count = #tasks
    for offset = 0, count - 1 do
        local idx = ((RUNTIME.MaintenanceIndex - 1 + offset) % count) + 1
        if tasks[idx]() then
            RUNTIME.MaintenanceIndex = (idx % count) + 1
            return
        end
    end
    RUNTIME.MaintenanceIndex = (RUNTIME.MaintenanceIndex % count) + 1
end

local function runFarmScheduler(data, teamConfirmed, tutorialActive)
    if tutorialActive then
        STATE.LastAction = "Tutorial is active; farm scheduler paused"
        return
    end
    if not teamConfirmed then
        return
    end

    local rawWorldReady = getWorldReady()
    local power = getTeamPower(data)
    local storyInProgress = getStoryInProgress()

    if storyInProgress == true and not FARM_STATE.StoryRun then
        if FARM_STATE.StoryLeavePending or (FARM_STATE.StoryFail and clockNow() < (FARM_STATE.StoryFail.RetryAt or 0) and FARM_STATE.StoryFail.FarmDisabled) then
            exitStoryToInfiniteLobby("dangling_story_session", {Reason = "dangling_story_session"})
            return
        end

        local story = MODULES.SharedStory
        if story and type(story.Continue) == "function" and type(story.RecPower) == "function" then
            local okContinue, diff, stage = pcall(story.Continue, data)
            diff = okContinue and tonumber(diff) or nil
            stage = okContinue and tonumber(stage) or nil
            if diff and stage then
                local okPower, required = pcall(story.RecPower, stage, diff)
                FARM_STATE.StoryRun = {
                    Stage = stage,
                    Diff = diff,
                    ProgressBefore = getStoryProgress(data, diff, stage) or 0,
                    StartedAt = clockNow(),
                    PowerAtStart = power,
                    RequiredPower = okPower and tonumber(required) or nil,
                    SawBattle = true,
                    IsRepeatFarm = false,
                }
            end
        end
    end

    local specialActive = FARM_STATE.StoryRun ~= nil
        or FARM_STATE.StoryLeavePending == true
        or FARM_STATE.WorldBossRun ~= nil
        or RAID_STATE.InRaid == true
        or RAID_STATE.InLobby == true
        or WORKERS.StoryStart ~= nil
        or WORKERS.StoryLeave ~= nil
        or WORKERS.WorldBossFight ~= nil
        or WORKERS.RaidStart ~= nil
        or WORKERS.RaidLeave ~= nil
        or storyInProgress == true

    local worldReady = rawWorldReady
    if worldReady == nil then
        if specialActive then
            worldReady = false
        elseif (tonumber(data.wave) or 0) > 0 then
            worldReady = false
        else
            worldReady = true
        end
    end

    local infiniteActive = worldReady == false and not specialActive

    -- Priority: Raid (rb_twin) > World Boss > Story > Infinite Lobby
    if runAutoRaid(data, worldReady, power, infiniteActive) then return end
    if runWorldBoss(worldReady, infiniteActive) then return end
    if runStory(data, worldReady, power, infiniteActive) then return end

    ensureInfiniteLobby()
end

local function processWorkers(data)
    processOrphanedSummons(data)
    processSummonWorker(data)
    processClaimWorker()
    processCodeWorker()
    processUpgradeWorker(data)
    processFarmWorkers(data)
end

local function runCycle()
    RUNTIME.CycleCount = RUNTIME.CycleCount + 1
    STATE.Cycles = RUNTIME.CycleCount

    if not initialize() then return end
    local data = getData()
    if not data then setError("Player data unavailable"); return end
    clearError()

    ensureBattleSettings(data)
    runAutoRevive(data)

    local tutorialActive = runTutorial(data)
    local teamConfirmed = false
    if not tutorialActive then
        teamConfirmed = runTeam(data)
    end

    runClaims(data)
    runCodes(data)

    local targetTeam = STATE.TargetTeam
    processWorkers(data)

    if not tutorialActive then
        runStarUpgrade(data, targetTeam)
        if not RAID_STATE.InRaid then
            runStaggeredMaintenance(data, targetTeam)
        end
    end

    runSummon(data, tutorialActive)
    runFarmScheduler(data, teamConfirmed, tutorialActive)

    STATE.Running = RUNTIME.Running
    STATE.Player = LocalPlayer and LocalPlayer.Name or "unknown"
    STATE.Gems = tonumber(data.gems)
    STATE.AccountLevel = tonumber(data.level)
    STATE.Wave = tonumber(data.wave)
    STATE.Ore = tonumber(data.ore)
    STATE.Team = data.team or {}
    STATE.ConfirmedOwnedHeroes = #collectHeroKeys(data)
end

local function start()
    if RUNTIME.Running then return end
    RUNTIME.Running = true
    STATE.Running = true
    RUNTIME.RunToken = RUNTIME.RunToken + 1
    local token = RUNTIME.RunToken

    task.spawn(function()
        while RUNTIME.Running and token == RUNTIME.RunToken do
            local ok, err = pcall(runCycle)
            if not ok then setError(err) end
            task.wait(CONFIG.LoopDelay)
        end
        if token == RUNTIME.RunToken then
            RUNTIME.Running = false
            STATE.Running = false
        end
    end)
end

local function stop()
    RUNTIME.Running = false
    STATE.Running = false
    RUNTIME.RunToken = RUNTIME.RunToken + 1
    for i = #CONNECTIONS, 1, -1 do
        pcall(function() CONNECTIONS[i]:Disconnect() end)
        CONNECTIONS[i] = nil
    end
    RAID_STATE.ListenersAttached = false
    STATE.LastAction = "Stopped"
end

local function getLogs()
    return {}
end

local function dumpLogs()
    return ""
end

local function clearLogs()
    table.clear(LOG_BUFFER)
end

local function status()
    local data = RUNTIME.Initialized and getData() or nil
    local storyPauseLeft = FARM_STATE.StoryFail and math.max(0, math.ceil((FARM_STATE.StoryFail.RetryAt or FARM_STATE.StoryRetryAt or 0) - clockNow())) or 0
    return {
        Version = VERSION,
        Running = RUNTIME.Running,
        Mode = CONFIG.Farm.Mode,
        Cycles = RUNTIME.CycleCount,
        Player = LocalPlayer and LocalPlayer.Name or "unknown",
        Gems = data and tonumber(data.gems) or STATE.Gems,
        AccountLevel = data and tonumber(data.level) or STATE.AccountLevel,
        Wave = data and tonumber(data.wave) or STATE.Wave,
        Ore = data and tonumber(data.ore) or STATE.Ore,
        Team = data and (data.team or {}) or STATE.Team,
        TargetTeam = STATE.TargetTeam,
        ConfirmedOwnedHeroes = data and #collectHeroKeys(data) or STATE.ConfirmedOwnedHeroes,
        LastAction = STATE.LastAction,
        Tutorial = data and (tonumber(data.tut) == 2 and "complete" or (tutorialIsActive(data) and "active" or "inactive")) or "unavailable",
        LastSummon = STATE.LastSummon,
        SummonDecision = STATE.SummonDecision,
        SelectedPullSize = STATE.SelectedPullSize,
        SelectedPullCost = STATE.SelectedPullCost,
        DelayedSummonResponses = #ORPHANED_SUMMONS,
        LastClaim = STATE.LastClaim,
        LastCode = STATE.LastCode,
        LastSummonWebhook = STATE.LastSummonWebhook,
        LastDropWebhook = STATE.LastDropWebhook,
        SummonWebhookConfigured = isValidWebhook(resolveSummonWebhookUrl()),
        DropWebhookConfigured = isValidWebhook(resolveDropWebhookUrl()),
        LastRevive = STATE.LastRevive,
        LastGear = STATE.LastGear,
        LastCrest = STATE.LastCrest,
        LastEvolve = STATE.LastEvolve,
        LastRamen = STATE.LastRamen,
        LastPet = STATE.LastPet,
        LastAuction = STATE.LastAuction,
        LastError = STATE.LastError,
        LogEntries = 0,
        Raid = STATE.LastRaid,
        Story = FARM_STATE.StoryLeavePending and "exiting_to_infinite_lobby"
            or (FARM_STATE.StoryRun and (FARM_STATE.StoryRun.IsRepeatFarm and ("repeat_farming_stage_" .. tostring(FARM_STATE.StoryRun.Stage)) or "in_progress"))
            or (FARM_STATE.StoryFail and ("infinite_lobby_cooldown (" .. tostring(storyPauseLeft) .. "s)") or "monitoring"),
    }
end

GEN.RollBrawlHeadless = {
    Start = start,
    Stop = stop,
    Status = status,
    Logs = getLogs,
    Dump = dumpLogs,
    DumpModules = dumpModulesToFile,
    ClearLogs = clearLogs,
    Config = CONFIG,
    Version = VERSION,
}

if CONFIG.AutoStart then
    task.defer(start)
end
