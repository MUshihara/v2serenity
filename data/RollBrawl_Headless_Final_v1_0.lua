--[[
    ROLL BRAWL / ANIME PIXEL LEGENDS - UNIFIED HEADLESS FARM
    Version: 4.14-nonstop-standard
      - MERGED: Validated standalone Standard summon pacing & "Summoning too fast" backoff
      - FIX: Automatically request each account's maximum entitled battle speed (2x free or 3x with pass)
      - FIX: Re-check server speed and local battle clock without bypassing entitlement validation
      - FIX: Expose entitled/current/requested battle speed in Status()
      - FIX: Force all automated paid/free pulls through the Standard summon path (no limited banner IDs)
      - FIX: Remove summon cooldowns, power/star gates, and tutorial blocking for nonstop Standard summoning
      - FIX: Match the game's Standard summon UI arguments (BannerId=nil, live featured target, live tier selection)
      - FIX: Do not send the invalid hard-coded "normal" tier ID when the UI's normal tier is nil
      - FIX: Expose summon preflight, request, and server refusal details in Status()/Logs
      - FIX: Add two clearly labeled Discord webhook URL configuration fields
      - FIX: Use x1 Standard pulls when configured gem-spending batches are unaffordable
      - FIX: Bounded rare-drop alert cache and prevented duplicate summon retries while a request is unresolved
      - FIX: Track/clean anti-AFK, VFX, and raid event connections; invalidate stale worker results on Stop
      - FIX: Handle newly spawned VFX without recurring full Workspace scans
      - FIX: Report protected 3D no-render as unsupported; verify low-graphics and FPS-cap fallbacks
      - FIX: Removed blind mid-fight Boss Rush polling (only continues on rushwin event)
      - FIX: Removed "start" from Boss Rush continue fallbacks + added 60s error cooldown
      - REMOVED: WorldBoss logic
      - SAFE: Secret Boss disabled by default until remote arguments are confirmed
      - Priority Order:
        1. Gear Check (Story if any team hero has 0 gear)
        2. Boss Rush (80k+ power; auto-continues 1-10 on rushwin; win = 1h wait; defeat = 15m retry)
        3. Pixelmas / Krampus Raid (35k+ power; Diff 1 ONLY; defeat = 10m retry)
        4. Story (<30k power, 10m defeat cooldown)
        5. Infinite Lobby
]]

local VERSION = "4.14-nonstop-standard"
local GEN = (type(getgenv) == "function" and getgenv()) or _G

if type(GEN.StandaloneSummonTest) == "table" and type(GEN.StandaloneSummonTest.Stop) == "function" then
    pcall(GEN.StandaloneSummonTest.Stop)
end

if type(GEN.RollBrawlHeadless) == "table" and type(GEN.RollBrawlHeadless.Stop) == "function" then
    pcall(GEN.RollBrawlHeadless.Stop)
end

local CONFIG = {
    AutoStart = true,
    LoopDelay = 0.5,
    AntiAFK = true,

    Performance = {
        Enabled = true,
        Disable3DRendering = false,
        FPSCap = 10,
        DisableShadows = true,
        DisableParticles = true,
        DisablePostEffects = true,
    },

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
        Mode = "GEAR_CHECK(STORY) > BOSS_RUSH(80k+ 1-10) > PIXELMAS(35k+ D1) > STORY(<30K) > INFINITE",
        ResumeInfiniteIfPaused = true,
    },

    SecretBoss = {
        Enabled = false,
    },

    BossRush = {
        Enabled = true,
        RushId = "bijuu",
        MinPower = 80000,
        WinCooldownSeconds = 3600,
        LoseCooldownSeconds = 900,
        ErrorCooldownSeconds = 60,
        DisableOnLose = false,
        RetryDelay = 10,
        StartTimeout = 18.0,
        ContinueTimeout = 18.0,
        ContinuePollDelay = 3.0,
    },

    Pixelmas = {
        Enabled = true,
        BossKey = "krampus",
        MinPower = 35000,
        Diff = 1,
        FailPauseSeconds = 600,
        LoopDelay = 2.0,
        StartTimeout = 14.0,
        LobbyTimeout = 15.0,
        AutoClaimQuest = true,
        ClaimDelay = 20,
    },

    Raid = {
        Enabled = false,
        Boss = "rb_twin",
        GolemBoss = "rb_golem",
        TwinBoss = "rb_twin",
        SwitchToTwinPower = 60000,
        MaxDifficulty = 3,
        PowerBuffer = 1.00,
        RecheckSeconds = 300,
        FailPauseSeconds = 600,
        LoopDelay = 2.0,
        StartTimeout = 14.0,
        LobbyTimeout = 15.0,
    },

    Story = {
        Enabled = true,
        StopAtPower = 30000,
        PowerSlack = 5000,
        MinBattleSeconds = 28.0,
        ResultGrace = 2.5,
        StartTimeout = 105,
        RetryDelay = 10,
        FailPauseSeconds = 600,
        LeaveRetryDelay = 6,
    },

    Tutorial = {
        Enabled = true,
        PullRetryDelay = 12,
        DoneRetryDelay = 25,
    },

    Revive = {
        Enabled = true,
        UseTokenInSpecialModes = false,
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

    Reforge = {
        Enabled = true,
        TargetGrades = { A = true, S = true, X = true },
        MinQuality = 0.70,
        EquippedOnly = true,
        MinHeroStars = 6,
        BurstRolls = 10,
        RetryDelay = 1.5,
        OutOfOreDelay = 45,
    },

    Leveling = {
        Enabled = true,
        MinStars = 6,
        Batch = 50,
        RetryDelay = 1.0,
    },

    Crest = {
        Enabled = true,
        MinHeroStars = 6,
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
        AllowFiveStarIfNoSixStar = true,
        AutoCraftMedals = true,
        OnlyTopTeam = false,
        RetryDelay = 15,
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
        AutoMaxEntitledSpeed = true,
        MaxPreferredSpeed = 3,
        SpeedRetrySeconds = 30,
        AutoAbilities = true,
    },

    Summon = {
        Enabled = true,
        -- Standard-only policy: automated pulls always send bannerId=nil.
        StandardOnly = true,
        SpendAllNormalGems = true,
        UseDailyFreePull = true,
        PullSizes = {50, 10},
        -- Pacing matched to server cadence and "Summoning too fast" rate limit.
        RetryAfterSuccess = 1.0,
        DelayAfterAccepted = 1.0,
        RateLimitBackoff = 1.1,
        DefaultRetryDelay = 0.6,
        RetryAfterFailure = 0.6,
        RetryAfterAmbiguous = 0.25,
        RetryWhenShort = 0.25,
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
        OnlyTopTeam = false,
        RetryDelay = 15,
        FailureRetryDelay = 60,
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
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local LocalPlayer = Players.LocalPlayer

local RUNTIME = {
    Running = false, Initialized = false, AntiAfkConnected = false, LowLagApplied = false,
    CycleCount = 0, RunToken = 0,
    LastError = nil, LastErrorAt = 0, LastSummonAt = 0, LastTeamAt = 0, LastSpeedAt = 0,
    LastAutoAt = 0, LastUpgradeAt = 0, LastClaimAt = 0, LastCodeAt = 0, LastReviveAt = 0,
    LastEvolveAt = 0, LastRamenAt = 0, LastPetAt = 0, LastAuctionAt = 0, LastInfiniteResumeAt = 0,
    LastReforgeAt = 0, LastPixelmasClaimAt = 0,
    LastLogFlushAt = 0, NextRareDropPruneAt = 0,
    NoRenderStatus = "not supported by tested client",
    GraphicsQualityStatus = "not tested",
    FPSCapStatus = "not tested",
    EntitledBattleSpeed = nil, LastRequestedBattleSpeed = nil,
    BattleSpeedDecision = "waiting for player data",
    StandardSummonTierId = nil, StandardSummonFeatured = nil,
    LastSummonRequestAt = 0, LastSummonResult = "not attempted",
    TotalSummonAttempts = 0, TotalSummonAccepted = 0, TotalSummonRejected = 0, TotalSummonRateLimited = 0,
    NextCode = 1, TutorialNextTry = 0, MaintenanceIndex = 1,
}

local STATE = {
    Version = VERSION, Running = false, Mode = CONFIG.Farm.Mode, LastError = nil, LastAction = "Starting",
    LastSummon = nil, SummonDecision = "Waiting for player data", SelectedPullSize = nil, SelectedPullCost = nil,
    LastClaim = nil, LastCode = nil, LastSummonWebhook = nil, LastDropWebhook = nil, LastRevive = nil,
    LastGear = nil, LastReforge = nil, LastCrest = nil, LastEvolve = nil, LastRamen = nil, LastPet = nil,
    LastAuction = nil, LastRaid = "disabled (Pixelmas active)", LastBossRush = "monitoring",
    LastPixelmas = "monitoring", LastPixelmasClaim = nil,
    LastTeam = {}, TargetTeam = nil, Cycles = 0,
}

local MODULES, REMOTES, CONNECTIONS = {}, {}, {}
local OPTIONAL_MODULE_STATE, OPTIONAL_MODULE_RETRY_AT, OPTIONAL_MODULE_DEFS = {}, {}, {}
local WORKERS, ORPHANED_SUMMONS, CODE_ATTEMPTED = {}, {}, {}
local HIGH_STAR_LAST_ALERT, RARE_DROP_LAST_ALERT = {}, {}
local SALVAGE_ACTION_CACHE, RAMEN_ACTION_CACHE, EVOLVE_ACTION_CACHE = nil, nil, nil
local RUSH_ACTION_CACHE, RUSH_CONTINUE_CACHE, PIXELMAS_CLAIM_CACHE = nil, nil, nil
local CREST_USE_ROLL_FALLBACK = false
local SESSION_PET_SLOTS, SESSION_PET_EQUIP_COOLDOWN, SESSION_LOCKED_PETS = {}, {}, {}

local RAID_STATE = {
    InLobby = false, InRaid = false, LobbySince = 0, LastLobbyStartTry = 0, BusyUntil = 0,
    LastEndTick = 0, CooldownUntil = 0, CooldownReason = nil,
    ActiveBoss = nil, ActiveDiff = nil,
    BlockedDiff = {},
    TeamUnits = {}, ListenersAttached = false,
}

local BOSS_RUSH_STATE = {
    InRush = false,
    Stage = 1,
    MaxStages = 10,
    BusyUntil = 0,
    NextContinueAt = 0,
    ContinueDeadline = 0,
    PermanentlyDisabled = false,
    CooldownUntil = 0,
    CooldownReason = nil,
    LastEndTick = 0,
}

local PIXELMAS_STATE = {
    CooldownUntil = 0,
    CooldownReason = nil,
    BusyUntil = 0,
    LastEndTick = 0,
}

local UI_CACHE = { NextScanAt = 0, Root = nil, InfinitePaused = nil, RevivePanel = nil }
local DIFF_NAMES = { [1] = "Normal", [2] = "Nightmare", [3] = "Abyss" }
local FARM_STATE = {
    StoryRun = nil, StoryFail = nil, StoryPowerGate = nil, StoryRetryAt = 0,
    StoryLeavePending = false, StoryLeaveMeta = nil, StoryLeaveRetryAt = 0,
    LastStoryAutoSettingAt = 0, StoryStartPending = false, TransitionUntil = 0,
    CrestRetryAt = 0, LevelRetryAt = 0, GearRetryAt = 0, SalvageRetryAt = 0,
}

local LOG_BUFFER = {}
GEN.RollBrawlLogs = LOG_BUFFER

local function clockNow() return os.clock() end
local function safeText(value) return tostring(value or "") end

local function flushLogFile()
    if not CONFIG.Log.SaveToFile or type(writefile) ~= "function" then return false end
    local ok = pcall(writefile, CONFIG.Log.FileName, table.concat(LOG_BUFFER, "\n"))
    if ok then RUNTIME.LastLogFlushAt = clockNow() end
    return ok
end

local function logEvent(level, message)
    if not CONFIG.Log.Enabled then return end
    local line = string.format("[%s] [%s] %s", os.date("%Y-%m-%d %H:%M:%S"), tostring(level or "INFO"), safeText(message))
    LOG_BUFFER[#LOG_BUFFER + 1] = line
    local maxEntries = math.max(10, math.floor(tonumber(CONFIG.Log.MaxEntries) or 200))
    while #LOG_BUFFER > maxEntries do table.remove(LOG_BUFFER, 1) end
    if CONFIG.Log.Console then print("[RollBrawl] " .. line) end
    local flushEvery = math.max(1, tonumber(CONFIG.Log.FlushInterval) or 10)
    if CONFIG.Log.SaveToFile and clockNow() - RUNTIME.LastLogFlushAt >= flushEvery then
        flushLogFile()
    end
end

local function dumpModulesToFile()
    local lines = {"Roll Brawl module/remote status", "Version: " .. VERSION, "PlaceId: " .. tostring(game.PlaceId)}
    for name, module in pairs(MODULES) do
        lines[#lines + 1] = "MODULE " .. tostring(name) .. " = " .. type(module)
    end
    for name, remote in pairs(REMOTES) do
        lines[#lines + 1] = "REMOTE " .. tostring(name) .. " = " .. (remote and remote.ClassName or "missing")
    end
    table.sort(lines)
    local content = table.concat(lines, "\n")
    if type(writefile) == "function" then pcall(writefile, CONFIG.Log.DumpFileName, content) end
    return content
end

local function set3DRendering(enabled)
    RUNTIME.NoRenderStatus = "unsupported: protected engine API; call was not attempted"
    return false, RUNTIME.NoRenderStatus
end

local function trackConnection(connection)
    if connection then CONNECTIONS[#CONNECTIONS + 1] = connection end
    return connection
end

local function disablePerformanceInstance(obj)
    if not obj then return end
    pcall(function()
        if obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Beam")
            or obj:IsA("Fire") or obj:IsA("Smoke") or obj:IsA("Sparkles") then
            obj.Enabled = false
        elseif CONFIG.Performance.DisableShadows and obj:IsA("BasePart") then
            obj.CastShadow = false
        end
    end)
end

local function disablePostEffect(obj)
    if not obj then return end
    pcall(function()
        if obj:IsA("PostEffect") then obj.Enabled = false end
    end)
end

local function applyLowLagMode()
    local perf = CONFIG.Performance
    if not perf or not perf.Enabled or RUNTIME.LowLagApplied then return end
    RUNTIME.LowLagApplied = true

    RUNTIME.NoRenderStatus = "unavailable: Set3dRenderingEnabled is protected and had no visual effect"

    local qualityOk, qualityApplied = pcall(function()
        local rendering = settings().Rendering
        rendering.QualityLevel = Enum.QualityLevel.Level01
        return rendering.QualityLevel == Enum.QualityLevel.Level01
    end)
    RUNTIME.GraphicsQualityStatus = (qualityOk and qualityApplied)
        and "Level01 confirmed" or "Level01 request failed or could not be verified"

    if perf.DisableShadows then
        pcall(function() Lighting.GlobalShadows = false end)
        pcall(function() Lighting.FogEnd = 9e9 end)
    end

    if perf.DisablePostEffects then
        pcall(function()
            for _, obj in ipairs(Lighting:GetDescendants()) do disablePostEffect(obj) end
            trackConnection(Lighting.DescendantAdded:Connect(disablePostEffect))
        end)
    end

    if perf.DisableParticles then
        pcall(function()
            for _, obj in ipairs(workspace:GetDescendants()) do disablePerformanceInstance(obj) end
            trackConnection(workspace.DescendantAdded:Connect(disablePerformanceInstance))
        end)
    end

    if type(setfpscap) == "function" and tonumber(perf.FPSCap) then
        local capOk = pcall(function() setfpscap(tonumber(perf.FPSCap)) end)
        RUNTIME.FPSCapStatus = capOk and ("requested " .. tostring(tonumber(perf.FPSCap)) .. " FPS")
            or "FPS cap request failed"
    else
        RUNTIME.FPSCapStatus = "executor setfpscap unavailable"
    end
end

local function setupAntiAfk()
    if not CONFIG.AntiAFK or RUNTIME.AntiAfkConnected or not LocalPlayer then return end
    local ok, connection = pcall(function()
        local vu = game:GetService("VirtualUser")
        return LocalPlayer.Idled:Connect(function()
            pcall(function()
                vu:CaptureController()
                vu:ClickButton2(Vector2.new())
            end)
        end)
    end)
    if ok and connection then
        trackConnection(connection)
        RUNTIME.AntiAfkConnected = true
    end
end

local function setError(message)
    RUNTIME.LastError = safeText(message)
    STATE.LastError = RUNTIME.LastError
    RUNTIME.LastErrorAt = clockNow()
    logEvent("ERROR", RUNTIME.LastError)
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
    if not remote and remotes then
        local lowerTarget = string.lower(tostring(name))
        for _, child in ipairs(remotes:GetChildren()) do
            if string.find(string.lower(child.Name), lowerTarget, 1, true) then
                remote = child
                break
            end
        end
    end
    if not remote then
        remote = ReplicatedStorage:FindFirstChild(name, true)
    end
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
        {"Clock", client, "BattleClock"}, {"TutorialUI", client},
        {"Meta", shared}, {"SharedStory", shared, "Story"}, {"SharedRaid", shared, "Raid"},
        {"SharedBossRush", shared, "BossRush"}, {"SharedPixelmas", shared, "Pixelmas"},
        {"Equip", shared}, {"Tavern", shared}, {"ServerClock", shared}, {"Crests", shared}, {"Balance", shared},
        {"Ramen", shared}, {"Pets", shared}, {"Auction", shared},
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
        {"SetTeam", "RemoteEvent"}, {"Setting", "RemoteEvent"}, {"Claim", "RemoteFunction"}, {"Code", "RemoteFunction"},
        {"Level", "RemoteFunction"}, {"Story", "RemoteFunction"}, {"Tutorial", "RemoteFunction"}, {"Crest", "RemoteFunction"},
        {"Gear", "RemoteFunction"}, {"Revive", "RemoteFunction"}, {"Evolve", "RemoteFunction"}, {"Ramen", "RemoteFunction"},
        {"Pet", "RemoteFunction"}, {"Auction", "RemoteFunction"}, {"Raid", "RemoteFunction"}, {"Party", "RemoteEvent"},
        {"Battle", "RemoteEvent"}, {"GiveReward", "RemoteEvent"},
        {"Rush", "RemoteFunction"}, {"PixelmasClaim", "RemoteFunction"}, {"PixelmasBuy", "RemoteFunction"},
        {"Secret", "RemoteFunction"},
    }
    for _, item in ipairs(optionalRemotes) do
        if not REMOTES[item[1]] then
            REMOTES[item[1]] = findRemote(item[1], item[2])
        end
    end
end

local function getData()
    if not MODULES.UI or type(MODULES.UI.Data) ~= "function" then return nil end
    local ok, data = pcall(function() return MODULES.UI.Data() end)
    if ok and type(data) == "table" then return data end
    return nil
end

local function serverTavernNow()
    local tavern = MODULES.Tavern
    if tavern and type(tavern.Now) == "function" then
        local ok, value = pcall(tavern.Now)
        if ok and tonumber(value) then return tonumber(value) end
    end
    local sc = MODULES.ServerClock
    if sc and type(sc.Now) == "function" then
        local ok, value = pcall(sc.Now)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return os.time()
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

local function refreshUiCache()
    local now = clockNow()
    if now < UI_CACHE.NextScanAt and UI_CACHE.Root and UI_CACHE.Root.Parent then return end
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
    if MODULES.Defs and type(MODULES.Defs.LevelOf) == "function" then
        local okLv, curLv = pcall(MODULES.Defs.LevelOf, data, key)
        if okLv and tonumber(curLv) then return tonumber(curLv) end
    end
    local direct = type(stats) == "table" and tonumber(stats.level or stats.lvl or stats.lv or stats.Level) or nil
    if direct then return direct end
    local value = type(data.lv) == "table" and data.lv[key] or nil
    if type(value) == "table" then value = value.level or value.lvl or value.lv end
    return tonumber(value) or 1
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

local function hasAnySixStar(data)
    for _, key in ipairs(collectHeroKeys(data or {})) do
        if getStarRank(key, data) >= 6 then
            return true
        end
    end
    return false
end

local function measureHeroCombatPower(data, key)
    local meta = MODULES.Meta
    local dpsScore = 0
    if meta and type(meta.FighterStats) == "function" then
        local ok, stats = pcall(meta.FighterStats, data, key)
        if ok and type(stats) == "table" then
            local atk = tonumber(stats.atk) or 0
            local interval = tonumber(stats.interval) or 1.5
            local atkRate = 1 / math.max(0.1, interval)
            local sp = tonumber(stats.sp) or 1
            local crit = math.clamp(tonumber(stats.crit) or 0, 0, 1)
            local critMult = tonumber(stats.critMult) or 1.5
            local critFactor = 1 + crit * math.max(0, critMult - 1)
            local ultBudget = 1
            if type(stats.form) == "table" and type(stats.form.special) == "table"
                and type(stats.form.special.budget) == "table" then
                ultBudget = math.max(1, tonumber(stats.form.special.budget.value) or 1)
            end
            dpsScore = atk * atkRate * sp * critFactor * (1 + ultBudget * 0.15)
        end
    end
    if meta and type(meta.TeamPower) == "function" then
        local sim = table.clone(data)
        sim.team = { key }
        local ok, pwr = pcall(meta.TeamPower, sim)
        local numPwr = ok and tonumber(pwr) or 0
        if numPwr > 0 then
            return math.max(dpsScore, numPwr)
        end
    end
    return dpsScore
end

local function buildTopTeam(data)
    if not MODULES.Meta then return nil, {} end
    local candidates = {}
    for _, key in ipairs(collectHeroKeys(data)) do
        local stars = getStarRank(key, data)
        if stars > 0 then
            local isEvo = (type(data.evo) == "table" and data.evo[key] == true) and 1 or 0
            candidates[#candidates + 1] = {
                Key = key,
                Stars = stars,
                Evo = isEvo,
                Level = heroLevel(data, key, nil),
                Power = measureHeroCombatPower(data, key),
            }
        end
    end

    table.sort(candidates, function(a, b)
        if a.Stars ~= b.Stars then return a.Stars > b.Stars end
        if a.Evo ~= b.Evo then return a.Evo > b.Evo end
        if a.Power ~= b.Power then return a.Power > b.Power end
        if a.Level ~= b.Level then return a.Level > b.Level end
        return a.Key < b.Key
    end)

    local slots = tonumber(MODULES.Defs.TeamSize) or CONFIG.Team.Slots
    slots = math.max(1, math.min(CONFIG.Team.Slots, math.floor(slots)))
    if #candidates == 0 then return nil, candidates end

    local team, used, meta = {}, {}, MODULES.Meta
    while #team < math.min(slots, #candidates) do
        local bestTierIdx = nil
        for i = 1, #candidates do
            if not used[i] then bestTierIdx = i; break end
        end
        if not bestTierIdx then break end

        local tierStars, tierEvo = candidates[bestTierIdx].Stars, candidates[bestTierIdx].Evo
        local tierPool = {}
        for i = 1, #candidates do
            if not used[i] and candidates[i].Stars == tierStars and candidates[i].Evo == tierEvo then
                tierPool[#tierPool + 1] = i
            end
        end

        local chosenIdx = tierPool[1]
        if #tierPool > 1 and type(meta.TeamPower) == "function" then
            local bestPwr = -1
            for _, candIdx in ipairs(tierPool) do
                local trialTeam = table.clone(team)
                trialTeam[#trialTeam + 1] = candidates[candIdx].Key
                local sim = table.clone(data)
                sim.team = trialTeam
                local ok, pwr = pcall(meta.TeamPower, sim)
                local numPwr = ok and tonumber(pwr) or nil
                if numPwr and numPwr > bestPwr then
                    bestPwr = numPwr
                    chosenIdx = candIdx
                end
            end
        end

        used[chosenIdx] = true
        team[#team + 1] = candidates[chosenIdx].Key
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
    if not REMOTES.SetTeam or not MODULES.Meta then return false end
    local target = buildTopTeam(data)
    if not target then return false end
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
        RAID_STATE.CooldownUntil = 0
    end
    return false
end

local function ensureBattleSettings(data)
    if not REMOTES.Setting then return end

    local defs = MODULES.Defs
    if CONFIG.Battle.AutoMaxEntitledSpeed and type(defs) == "table"
        and type(defs.MaxSpeed) == "function" then
        local ok, maxSpeed = pcall(defs.MaxSpeed, data)
        local entitled = ok and tonumber(maxSpeed) or nil
        local configuredCap = math.floor(tonumber(CONFIG.Battle.MaxPreferredSpeed) or 3)

        if entitled then
            entitled = math.floor(entitled)
            local desired = math.clamp(entitled, 1, math.max(1, configuredCap))
            RUNTIME.EntitledBattleSpeed = desired

            if desired >= 2 then
                local savedSpeed = tonumber(data and data.speed)
                local localSpeed = MODULES.Clock and tonumber(MODULES.Clock.speed) or nil
                local needsApply = savedSpeed ~= desired
                if localSpeed ~= nil and localSpeed ~= desired then
                    needsApply = true
                end

                if needsApply and clockNow() >= RUNTIME.LastSpeedAt then
                    RUNTIME.LastSpeedAt = clockNow() + math.max(5, tonumber(CONFIG.Battle.SpeedRetrySeconds) or 30)
                    RUNTIME.LastRequestedBattleSpeed = desired
                    local sent, sendErr = pcall(function()
                        REMOTES.Setting:FireServer("speed", desired)
                    end)
                    if sent then
                        RUNTIME.BattleSpeedDecision = "requested " .. tostring(desired) .. "x (account maximum)"
                        logEvent("INFO", "Requested entitled battle speed " .. tostring(desired) .. "x")
                    else
                        RUNTIME.BattleSpeedDecision = "request failed for " .. tostring(desired) .. "x: " .. safeText(sendErr)
                        logEvent("WARN", RUNTIME.BattleSpeedDecision)
                    end
                elseif not needsApply then
                    RUNTIME.BattleSpeedDecision = "already at " .. tostring(desired) .. "x (account maximum)"
                else
                    RUNTIME.BattleSpeedDecision = "waiting to retry " .. tostring(desired) .. "x request"
                end
            else
                RUNTIME.BattleSpeedDecision = "account maximum is " .. tostring(desired) .. "x; no 2x/3x request"
            end
        else
            RUNTIME.BattleSpeedDecision = "could not read account speed entitlement"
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
    if not RUNTIME.Running or WORKERS[name] then return false end
    local worker = {Done = false, StartedAt = clockNow(), Meta = meta, Token = RUNTIME.RunToken}
    WORKERS[name] = worker
    task.spawn(function()
        local ok, result = pcall(fn)
        if not RUNTIME.Running or worker.Token ~= RUNTIME.RunToken then
            worker.Cancelled = true
            return
        end
        worker.Ok, worker.Result = ok, result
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
-- GEAR COVERAGE CHECK
-- ============================================================================
local function teamNeedsGear(data, targetTeam)
    local teamList = (type(data.team) == "table" and #data.team > 0) and data.team or targetTeam
    if type(teamList) ~= "table" or #teamList == 0 then return false, 0, 0 end
    local equip = type(data.equip) == "table" and data.equip or {}
    local gear = type(data.gear) == "table" and data.gear or {}
    local equippedHeroes = 0
    local total = math.min(#teamList, CONFIG.Team.Slots or 4)
    for i = 1, total do
        local hero = teamList[i]
        local slots = equip[hero]
        local hasAny = false
        if type(slots) == "table" then
            for _, gid in pairs(slots) do
                if type(gid) == "string" and gid ~= "" and gear[gid] ~= nil then
                    hasAny = true
                    break
                end
            end
        end
        if hasAny then equippedHeroes = equippedHeroes + 1 end
    end
    return equippedHeroes < total, equippedHeroes, total
end

-- ============================================================================
-- WEBHOOKS
-- ============================================================================
local function requestFunction()
    local requestFn = GEN and (GEN.request or GEN.http_request)
    if type(requestFn) ~= "function" and _G then requestFn = _G.request or _G.http_request end
    if type(requestFn) ~= "function" and GEN and type(GEN.syn) == "table" then requestFn = GEN.syn.request end
    if type(requestFn) ~= "function" and type(http) == "table" then requestFn = http.request end
    return type(requestFn) == "function" and requestFn or nil
end

local function isValidWebhook(url)
    return type(url) == "string"
        and url ~= ""
        and not string.find(url, "PASTE_", 1, true)
        and not string.find(url, "REPLACE_", 1, true)
        and not string.find(url, "YOUR_", 1, true)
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
    if not isValidWebhook(webhookUrl) then STATE.LastSummonWebhook = "not_configured"; return end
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
    task.spawn(function() postWebhookTo(webhookUrl, {content = message}, "LastSummonWebhook") end)
end

local function classifyRareRaidDrop(itemKey)
    if type(itemKey) ~= "string" or itemKey == "" then return nil, nil end
    local raidMod = MODULES.SharedRaid
    local equipMod = MODULES.Equip
    local defs = type(equipMod) == "table" and equipMod.Defs or nil
    local def = type(defs) == "table" and defs[itemKey] or nil
    local displayName = (type(def) == "table" and type(def.name) == "string" and def.name) or itemKey

    if itemKey == "glacier_leash" then return "SECRET DROP (GLACIER LEASH)", "Glacier Leash" end
    if itemKey == "eq_tw_scythe" or itemKey == "eq_gl_staff" then return "SECRET DROP", displayName end
    if type(raidMod) == "table" and type(raidMod.SecretPiece) == "table" then
        for _, secretKey in pairs(raidMod.SecretPiece) do
            if secretKey == itemKey then return "SECRET DROP", displayName end
        end
    end

    if type(def) == "table" then
        if def.limited == true then return "LIMITED DROP", displayName end
        local maps = type(equipMod) == "table" and equipMod.Maps or nil
        local mapInfo = def.map and type(maps) == "table" and maps[def.map] or nil
        if type(mapInfo) == "table" and type(mapInfo.limited) == "table" then
            for _, limKey in pairs(mapInfo.limited) do
                if limKey == itemKey then return "LIMITED DROP", displayName end
            end
        end
    end
    return nil, nil
end

local function pruneRareDropAlerts(nowAt)
    if nowAt < (RUNTIME.NextRareDropPruneAt or 0) then return end
    RUNTIME.NextRareDropPruneAt = nowAt + 120
    for key, timestamp in pairs(RARE_DROP_LAST_ALERT) do
        if type(timestamp) ~= "number" or nowAt - timestamp > 600 then
            RARE_DROP_LAST_ALERT[key] = nil
        end
    end
end

local function notifyRareRaidDrop(itemKey, bossKey, diff)
    if not CONFIG.Notify.Enabled then return end
    local webhookUrl = resolveDropWebhookUrl()
    if not isValidWebhook(webhookUrl) then STATE.LastDropWebhook = "not_configured"; return end
    local dropTag, displayName = classifyRareRaidDrop(itemKey)
    if not dropTag then return end
    local nowAt = clockNow()
    pruneRareDropAlerts(nowAt)
    local sig = itemKey .. "_" .. tostring(math.floor(nowAt / 10))
    local lastAlertAt = RARE_DROP_LAST_ALERT[sig]
    if type(lastAlertAt) == "number" and nowAt - lastAlertAt < 10 then return end
    RARE_DROP_LAST_ALERT[sig] = nowAt

    local raidMod = MODULES.SharedRaid
    local bossName = (type(raidMod) == "table" and type(raidMod.Bosses) == "table" and type(raidMod.Bosses[bossKey]) == "table" and raidMod.Bosses[bossKey].name)
        or tostring(bossKey or RAID_STATE.ActiveBoss or CONFIG.Pixelmas.BossKey)
    local diffLabel = DIFF_NAMES[diff] or tostring(diff or "?")
    local icon = string.find(dropTag, "SECRET", 1, true) and "👑" or "✨"
    local message = string.format(
        "%s **%s OBTAINED**\nAccount: `%s`\nDrop: **%s** (`%s`)\nRaid: %s (%s)\nPlace: `%s`",
        icon, dropTag, safeText(LocalPlayer and LocalPlayer.Name), displayName, itemKey, bossName, diffLabel, tostring(game.PlaceId)
    )
    task.spawn(function() postWebhookTo(webhookUrl, {content = message}, "LastDropWebhook") end)
end

local function scanTableForRareDrops(tbl, bossKey, diff, seen)
    if type(tbl) ~= "table" then return end
    seen = seen or {}
    if seen[tbl] then return end
    seen[tbl] = true
    for k, v in pairs(tbl) do
        if type(k) == "string" then notifyRareRaidDrop(k, bossKey, diff) end
        if type(v) == "string" then notifyRareRaidDrop(v, bossKey, diff)
        elseif type(v) == "table" then scanTableForRareDrops(v, bossKey, diff, seen) end
    end
end

-- ============================================================================
-- SUMMON & TUTORIAL LOGIC (NONSTOP STANDARD ONLY WITH RATE-LIMIT PACING)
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
    if type(data.owned) == "table" then for _ in pairs(data.owned) do ownedCount = ownedCount + 1 end end
    if type(data.dupes) == "table" then for _, v in pairs(data.dupes) do dupeTotal = dupeTotal + (readMapCount(v) or 0) end end
    if type(data.evo) == "table" then for _, v in pairs(data.evo) do if v == true then evoCount = evoCount + 1 end end end
    return tostring(ownedCount) .. ":" .. tostring(dupeTotal) .. ":" .. tostring(evoCount)
end

local function processOrphanedSummons(data)
    for index = #ORPHANED_SUMMONS, 1, -1 do
        local worker = ORPHANED_SUMMONS[index]
        if worker.Done then
            local response = worker.Result
            if worker.Ok and type(response) == "table" and response.ok == true then
                local results = type(response.results) == "table" and response.results or {}
                local found = highStarsFromResults(results, getData() or data)
                if #found > 0 then notifyHighStars(found, "Delayed summon response") end
                STATE.LastSummon = "delayed response later confirmed " .. tostring(#results) .. " result(s)"
            end
            table.remove(ORPHANED_SUMMONS, index)
        end
    end
end

local function getStandardSummonOptions()
    local bannerUI = MODULES.BannerUI
    local defs = MODULES.Defs
    local tierId, tier, featured = nil, nil, nil

    if type(bannerUI) == "table" then
        if type(bannerUI.TierId) == "function" then
            local ok, value = pcall(bannerUI.TierId)
            if ok then tierId = value end
        end
        if type(bannerUI.Tier) == "function" then
            local ok, value = pcall(bannerUI.Tier)
            if ok and type(value) == "table" then tier = value end
        end
        if type(bannerUI.FeaturedNow) == "function" then
            local ok, value = pcall(bannerUI.FeaturedNow)
            if ok then featured = value end
        end
    end

    if tier == nil and tierId ~= nil and type(defs) == "table" and type(defs.Tier) == "function" then
        local ok, value = pcall(defs.Tier, tierId)
        if ok and type(value) == "table" then tier = value end
    end

    RUNTIME.StandardSummonTierId = tierId
    RUNTIME.StandardSummonFeatured = featured
    return tierId, tier, featured
end

local function startSummon(count, isFree, tierId, featured, cost, data)
    -- Standard pool only: bannerId is always nil.
    local bannerId = nil
    local paidFlag = isFree and "free" or nil
    local tierArg = (not isFree) and tierId or nil
    local startedAt = clockNow()
    local label = isFree and "FREE" or "Standard"
    RUNTIME.TotalSummonAttempts = RUNTIME.TotalSummonAttempts + 1

    local meta = {
        Count = count, BannerId = nil, IsFree = isFree, Cost = cost or 0,
        TierId = tierArg, Featured = featured,
        GemsBefore = tonumber(data and data.gems),
        InventoryBefore = summonInventoryFingerprint(data or {}),
        HighStarSnapshot = ownedHeroStarSnapshot(data or {}),
        StartedAt = startedAt, LastWatchAt = startedAt, TimedOut = false,
    }
    local started = launchWorker("Summon", function()
        local roll = REMOTES.Roll
        if roll:IsA("RemoteFunction") then
            return roll:InvokeServer(count, bannerId, paidFlag, featured, tierArg)
        elseif roll:IsA("RemoteEvent") then
            roll:FireServer(count, bannerId, paidFlag, featured, tierArg)
            return { ok = true, msg = "RemoteEvent fired" }
        end
        error("Unsupported Roll class: " .. roll.ClassName)
    end, meta)
    if not started then
        STATE.LastSummon = "not started: farm worker is not running or another summon is pending"
        STATE.SummonDecision = STATE.LastSummon
        RUNTIME.LastSummonResult = STATE.LastSummon
        return false
    end
    RUNTIME.LastSummonRequestAt = startedAt
    RUNTIME.LastSummonResult = "request sent; awaiting server response"
    STATE.LastAction = isFree and ("Daily free " .. label .. " summon requested") or (label .. " x" .. tostring(count) .. " summon requested")
    STATE.LastSummon = "request in flight (" .. label .. ")"
    STATE.SummonDecision = "Nonstop Standard x" .. tostring(count) .. "; waiting for server response"
    logEvent("INFO", string.format("Standard summon request sent: count=%s free=%s tier=%s gemsBefore=%s", tostring(count), tostring(isFree), tostring(tierArg), tostring(meta.GemsBefore)))
    return true
end

local function resolveStandardSummonCost(data, count, tier)
    local defs = MODULES.Defs
    if defs and type(defs.SummonCost) == "function" then
        local ok, value = pcall(defs.SummonCost, data, count, nil, tier, nil)
        local cost = ok and tonumber(value) or nil
        if cost and cost > 0 then return cost, "Defs.SummonCost(Standard UI arguments)" end
        if not ok then logEvent("WARN", "Standard SummonCost error: " .. safeText(value)) end
    end
    return count * (tonumber(CONFIG.Summon.StandardGemCostPerPullFallback) or 100), "Standard fallback"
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
    if not tutorial then STATE.LastAction = "Tutorial active; waiting for TutorialUI module"; return true end

    local pullWorker = WORKERS.TutorialPull
    if pullWorker then
        if not pullWorker.Done then STATE.LastAction = "Tutorial free x10 pull is waiting for the server"; return true end
        pullWorker = completedWorker("TutorialPull")
        if pullWorker then
            if not pullWorker.Ok then
                if type(tutorial.PullFailed) == "function" then pcall(tutorial.PullFailed, nil) end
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
                RUNTIME.TutorialNextTry = clockNow() + 2
                return true
            end
            if type(tutorial.PullFailed) == "function" then pcall(tutorial.PullFailed, response) end
            RUNTIME.TutorialNextTry = clockNow() + CONFIG.Tutorial.PullRetryDelay
            return true
        end
    end

    local doneWorker = WORKERS.TutorialDone
    if doneWorker then
        if not doneWorker.Done then return true end
        completedWorker("TutorialDone")
        RUNTIME.TutorialNextTry = clockNow() + CONFIG.Tutorial.DoneRetryDelay
        return true
    end

    if clockNow() < RUNTIME.TutorialNextTry or type(tutorial.Step) ~= "function" then return true end
    local stepOk, step = pcall(tutorial.Step)
    if not stepOk or step == nil then RUNTIME.TutorialNextTry = clockNow() + 2; return true end

    if step == "welcome" then
        if type(tutorial.Go) == "function" then pcall(tutorial.Go) end
        RUNTIME.TutorialNextTry = clockNow() + 2
    elseif step == "summon" then
        if MODULES.UI and type(MODULES.UI.OpenRoll) == "function" then pcall(MODULES.UI.OpenRoll) end
        RUNTIME.TutorialNextTry = clockNow() + 2
    elseif step == "pull" then
        if type(tutorial.Revealing) == "function" and REMOTES.Tutorial and pcall(tutorial.Revealing) then
            launchWorker("TutorialPull", function() return REMOTES.Tutorial:InvokeServer("pull") end, {StartedAt = clockNow()})
            RUNTIME.TutorialNextTry = clockNow() + 1
        else RUNTIME.TutorialNextTry = clockNow() + 8 end
    elseif ({team = true, special = true, heroes = true, play = true, rewards = true})[step] then
        if type(tutorial.Skip) == "function" then pcall(tutorial.Skip) end
        RUNTIME.TutorialNextTry = clockNow() + 2
    elseif step == "done" then
        if type(tutorial.Go) == "function" and REMOTES.Tutorial then
            launchWorker("TutorialDone", function() return tutorial.Go() end, {StartedAt = clockNow()})
            RUNTIME.TutorialNextTry = clockNow() + 3
        else RUNTIME.TutorialNextTry = clockNow() + 10 end
    else
        RUNTIME.TutorialNextTry = clockNow() + 10
    end
    return true
end

local function getTeamPower(data)
    local meta = MODULES.Meta
    if meta and type(meta.TeamPower) == "function" then
        local ok, value = pcall(meta.TeamPower, data)
        if ok and tonumber(value) and tonumber(value) > 0 then return tonumber(value) end
    end
    if LocalPlayer then
        local attr = tonumber(LocalPlayer:GetAttribute("Power"))
        if attr and attr > 0 then return attr end
    end
    return nil
end

local function runSummon(data)
    if not CONFIG.Summon.Enabled then
        STATE.SummonDecision = "Disabled in CONFIG.Summon.Enabled"
        return
    end

    -- No tutorial, account-power, six-star, or cooldown limits: Standard summoning runs nonstop whenever gems allow.
    if WORKERS.Summon then
        STATE.SummonDecision = WORKERS.Summon.Done and "Processing Standard summon response" or "Waiting for Standard summon response"
        return
    end
    local now = clockNow()
    if now < RUNTIME.LastSummonAt then
        STATE.SummonDecision = "Summon pacing wait: " .. tostring(string.format("%.2f", RUNTIME.LastSummonAt - now)) .. "s"
        return
    end

    local gems = tonumber(data and data.gems)
    if gems == nil then
        STATE.SummonDecision = "Waiting for player gem data"
        RUNTIME.LastSummonAt = now + (tonumber(CONFIG.Summon.RetryWhenShort) or 0.25)
        return
    end

    local defs = MODULES.Defs
    if type(defs) ~= "table" then
        STATE.SummonDecision = "Waiting for summon definitions"
        RUNTIME.LastSummonAt = now + (tonumber(CONFIG.Summon.RetryWhenShort) or 0.25)
        return
    end

    local tierId, tier, featured = getStandardSummonOptions()

    if CONFIG.Summon.UseDailyFreePull and type(defs.FreeLeft) == "function" then
        local serverNow = serverTavernNow()
        local freeOk, freeLeft = pcall(defs.FreeLeft, data, serverNow)
        if freeOk and type(freeLeft) == "number" and freeLeft <= 0 then
            STATE.SummonDecision = "Standard daily free x10 available"
            startSummon(10, true, nil, featured, 0, data)
            return
        elseif not freeOk then
            logEvent("WARN", "Free-pull readiness check failed: " .. safeText(freeLeft))
        end
    end

    local sizes, seenSizes = {}, {}
    for _, size in ipairs(CONFIG.Summon.PullSizes) do
        local n = tonumber(size)
        if n and n > 0 then
            n = math.floor(n)
            if not seenSizes[n] then sizes[#sizes + 1] = n; seenSizes[n] = true end
        end
    end
    if CONFIG.Summon.SpendAllNormalGems and not seenSizes[1] then sizes[#sizes + 1] = 1 end
    table.sort(sizes, function(a, b) return a > b end)

    local selectedCount, selectedCost, selectedCostSource, cheapestCost = nil, nil, nil, nil
    for _, count in ipairs(sizes) do
        local cost, source = resolveStandardSummonCost(data, count, tier)
        if cost and cost > 0 then
            if not cheapestCost or cost < cheapestCost then cheapestCost = cost end
            if gems >= cost then
                selectedCount, selectedCost, selectedCostSource = count, cost, source
                break
            end
        end
    end

    if not selectedCount then
        STATE.SelectedPullSize, STATE.SelectedPullCost = nil, cheapestCost
        STATE.SummonDecision = "Standard: insufficient gems; have=" .. tostring(gems) .. ", need=" .. tostring(cheapestCost or "unavailable")
        RUNTIME.LastSummonAt = now + (tonumber(CONFIG.Summon.RetryWhenShort) or 0.25)
        return
    end

    STATE.SelectedPullSize, STATE.SelectedPullCost = selectedCount, selectedCost
    STATE.SummonDecision = "Nonstop Standard x" .. tostring(selectedCount) .. " (" .. tostring(selectedCost) .. " Gems via " .. tostring(selectedCostSource) .. ")"
    startSummon(selectedCount, false, tierId, featured, selectedCost, data)
end

local function processSummonWorker(data)
    local active = WORKERS.Summon
    if active and not active.Done then
        local meta = active.Meta or {}
        local age = clockNow() - (meta.StartedAt or active.StartedAt or clockNow())
        if age >= CONFIG.Summon.RequestTimeout and clockNow() - (meta.LastWatchAt or 0) >= CONFIG.Summon.WatchdogPoll then
            meta.LastWatchAt = clockNow()
            if summonInventoryFingerprint(data) ~= meta.InventoryBefore and not meta.EffectObserved then
                meta.EffectObserved = true
                local newHighStars = newlyOwnedHighStars(meta.HighStarSnapshot, getData() or data)
                if #newHighStars > 0 then notifyHighStars(newHighStars, (meta.BannerId or "Standard") .. " summon (updated before response)") end
                STATE.LastSummon = "summon effect observed; waiting for original response (no duplicate retry)"
            elseif age >= CONFIG.Summon.AmbiguousGrace and not meta.Ambiguous then
                meta.Ambiguous = true
                STATE.LastSummon = "summon request still pending; retry paused to avoid duplicate spending"
            end
        end
        return
    end

    local worker = completedWorker("Summon")
    if not worker then return end
    local now = clockNow()
    local response = worker.Result
    local bLabel = (worker.Meta and worker.Meta.BannerId) or "Standard"

    if not worker.Ok or type(response) ~= "table" or response.ok ~= true then
        RUNTIME.TotalSummonRejected = RUNTIME.TotalSummonRejected + 1
        local msg = type(response) == "table" and tostring(response.msg or "invalid") or safeText(response)
        local msgLower = string.lower(msg)
        local isRateLimited = string.find(msgLower, "too fast", 1, true) or string.find(msgLower, "wait", 1, true)

        if isRateLimited then
            RUNTIME.TotalSummonRateLimited = RUNTIME.TotalSummonRateLimited + 1
            local backoff = tonumber(CONFIG.Summon.RateLimitBackoff) or 1.1
            STATE.LastSummon = "pacing (" .. bLabel .. "): " .. msg
            STATE.SummonDecision = "Rate-limited by server; backing off " .. tostring(backoff) .. "s"
            RUNTIME.LastSummonResult = STATE.LastSummon
            RUNTIME.LastSummonAt = now + backoff
            return
        end

        STATE.LastSummon = worker.Ok and ("rejected (" .. bLabel .. "): " .. msg) or ("error: " .. msg)
        STATE.SummonDecision = STATE.LastSummon
        RUNTIME.LastSummonResult = STATE.LastSummon
        logEvent("WARN", "Standard summon was not accepted: " .. msg)

        local retryDelay
        if string.find(msgLower, "not enough gems", 1, true) then
            retryDelay = tonumber(CONFIG.Summon.RetryWhenShort) or 0.25
        elseif worker.Ok then
            retryDelay = tonumber(CONFIG.Summon.DefaultRetryDelay) or tonumber(CONFIG.Summon.RetryAfterFailure) or 0.6
        else
            retryDelay = tonumber(CONFIG.Summon.DefaultRetryDelay) or tonumber(CONFIG.Summon.RetryAfterFailure) or 0.6
        end
        RUNTIME.LastSummonAt = now + retryDelay
        return
    end

    RUNTIME.TotalSummonAccepted = RUNTIME.TotalSummonAccepted + 1
    local results = type(response.results) == "table" and response.results or {}
    local currentData = getData() or data
    local found = highStarsFromResults(results, currentData)
    local foundKeys = {}
    for _, hero in ipairs(found) do foundKeys[hero.Key] = true end
    for _, hero in ipairs(newlyOwnedHighStars(worker.Meta and worker.Meta.HighStarSnapshot, currentData)) do
        if not foundKeys[hero.Key] then foundKeys[hero.Key] = true; found[#found + 1] = hero end
    end
    if #found > 0 then notifyHighStars(found, bLabel .. " summon (" .. tostring(worker.Meta and worker.Meta.Count or #results) .. " pull)") end
    STATE.LastSummon = "accepted " .. bLabel .. " x" .. tostring(worker.Meta and worker.Meta.Count or #results)
    STATE.SummonDecision = STATE.LastSummon
    RUNTIME.LastSummonResult = STATE.LastSummon
    logEvent("INFO", STATE.LastSummon)
    local paceDelay = tonumber(CONFIG.Summon.DelayAfterAccepted) or tonumber(CONFIG.Summon.RetryAfterSuccess) or 1.0
    RUNTIME.LastSummonAt = now + paceDelay
end

-- ============================================================================
-- CLAIMS, CODES, PIXELMAS QUEST AUTO-CLAIM & STAR UPGRADES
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

local function runPixelmasClaim(data)
    if not CONFIG.Pixelmas.AutoClaimQuest or not REMOTES.PixelmasClaim or WORKERS.PixelmasClaim or clockNow() < RUNTIME.LastPixelmasClaimAt then return end
    if type(data.pixelmas) ~= "table" then return end
    local pmData = data.pixelmas
    local pmMod = MODULES.SharedPixelmas
    local rows = (type(pmMod) == "table" and type(pmMod.Rows) == "table") and pmMod.Rows or {}

    launchWorker("PixelmasClaim", function()
        local candidates = PIXELMAS_CLAIM_CACHE and {PIXELMAS_CLAIM_CACHE} or {
            {mode = "arg", arg = "all"},
            {mode = "none"},
            {mode = "arg", arg = "quest"},
        }
        local lastRes = nil
        for _, cand in ipairs(candidates) do
            local ok, res
            if cand.mode == "none" then
                ok, res = pcall(function() return REMOTES.PixelmasClaim:InvokeServer() end)
            else
                ok, res = pcall(function() return REMOTES.PixelmasClaim:InvokeServer(cand.arg) end)
            end
            lastRes = ok and res or {ok = false, msg = tostring(res)}
            if ok and type(res) == "table" and res.ok == true then
                PIXELMAS_CLAIM_CACHE = cand
                return res
            end
        end

        local mask = tonumber(pmData.mask) or 0
        local claimed = 0
        for idx, row in ipairs(rows) do
            local bit = 2 ^ (idx - 1)
            local alreadyClaimed = (math.floor(mask / bit) % 2) == 1
            if not alreadyClaimed then
                local qid = (type(row) == "table" and (row.id or row.key)) or idx
                local ok, res = pcall(function() return REMOTES.PixelmasClaim:InvokeServer(qid) end)
                if ok and type(res) == "table" and res.ok == true then
                    claimed = claimed + 1
                else
                    local ok2, res2 = pcall(function() return REMOTES.PixelmasClaim:InvokeServer("claim", qid) end)
                    if ok2 and type(res2) == "table" and res2.ok == true then claimed = claimed + 1 end
                end
                task.wait(0.1)
            end
        end
        if claimed > 0 then
            return {ok = true, msg = "claimed " .. tostring(claimed)}
        end
        return lastRes or {ok = false, msg = "none ready"}
    end, {})
    RUNTIME.LastPixelmasClaimAt = clockNow() + (tonumber(CONFIG.Pixelmas.ClaimDelay) or 20)
end

local function processPixelmasClaimWorker()
    local worker = completedWorker("PixelmasClaim")
    if not worker then return end
    local res = worker.Result
    if worker.Ok and type(res) == "table" and res.ok == true then
        STATE.LastPixelmasClaim = tostring(res.msg or "claimed")
        scanTableForRareDrops(res, CONFIG.Pixelmas.BossKey, CONFIG.Pixelmas.Diff)
    else
        local msg = type(res) == "table" and tostring(res.msg or "none ready") or "none ready"
        STATE.LastPixelmasClaim = msg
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
            launchWorker("Code", function() return REMOTES.Code:InvokeServer(code) end, entry)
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
        CODE_ATTEMPTED[code] = true; RUNTIME.NextCode = RUNTIME.NextCode + 1; STATE.LastCode = code .. " redeemed"
    elseif string.find(msg, "slow down", 1, true) then
        STATE.LastCode = code .. " rate-limited; retrying"
        RUNTIME.LastCodeAt = clockNow() + 12
    else
        CODE_ATTEMPTED[code] = true; RUNTIME.NextCode = RUNTIME.NextCode + 1; STATE.LastCode = code .. " already used / expired / rejected"
    end
end

local function runStarUpgrade(data, targetTeam)
    if not CONFIG.StarUpgrade.Enabled or not REMOTES.Level or WORKERS.Upgrade or WORKERS.Summon or clockNow() < RUNTIME.LastUpgradeAt then return end
    local pool = CONFIG.StarUpgrade.OnlyTopTeam and targetTeam or collectHeroKeys(data)
    if type(pool) ~= "table" then return end

    local dupes = type(data.dupes) == "table" and data.dupes or {}
    for _, key in ipairs(pool) do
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
        RUNTIME.LastUpgradeAt = clockNow() + 2
    else
        RUNTIME.LastUpgradeAt = clockNow() + CONFIG.StarUpgrade.FailureRetryDelay
    end
end

-- ============================================================================
-- WORLD / POWER HELPERS
-- ============================================================================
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

-- ============================================================================
-- PRIORITY 1: BOSS RUSH
-- ============================================================================
local function releaseToNextActivity(reason, cooldownSeconds)
    BOSS_RUSH_STATE.InRush = false
    BOSS_RUSH_STATE.Stage = 1
    BOSS_RUSH_STATE.BusyUntil = 0
    BOSS_RUSH_STATE.NextContinueAt = 0
    BOSS_RUSH_STATE.ContinueDeadline = 0
    BOSS_RUSH_STATE.LastEndTick = clockNow()

    if cooldownSeconds and cooldownSeconds > 0 then
        BOSS_RUSH_STATE.CooldownUntil = clockNow() + cooldownSeconds
        BOSS_RUSH_STATE.CooldownReason = reason or "cooldown"
    end

    RAID_STATE.BusyUntil = 0
    FARM_STATE.TransitionUntil = 0

    if reason then
        STATE.LastBossRush = reason
    end
end

local function sendBossRushContinue(reason)
    if not REMOTES.Rush or WORKERS.BossRushContinue then return end
    local now = clockNow()
    BOSS_RUSH_STATE.NextContinueAt = now + (tonumber(CONFIG.BossRush.ContinuePollDelay) or 3.0)

    if BOSS_RUSH_STATE.ContinueDeadline <= now then
        BOSS_RUSH_STATE.ContinueDeadline = now + (tonumber(CONFIG.BossRush.ContinueTimeout) or 18.0)
    end

    launchWorker("BossRushContinue", function()
        local actions = RUSH_CONTINUE_CACHE and {RUSH_CONTINUE_CACHE} or {"continue", "next", "keep", "fight", "yes"}
        local lastRes = nil
        for _, act in ipairs(actions) do
            local ok, res = pcall(function() return REMOTES.Rush:InvokeServer(act) end)
            lastRes = ok and res or {ok = false, msg = tostring(res)}
            if ok and type(res) == "table" and res.ok == true then
                RUSH_CONTINUE_CACHE = act
                return res
            end
            local ok2, res2 = pcall(function() return REMOTES.Rush:InvokeServer(act, CONFIG.BossRush.RushId or "bijuu") end)
            if ok2 and type(res2) == "table" and res2.ok == true then
                RUSH_CONTINUE_CACHE = act
                return res2
            end
        end
        return lastRes
    end, {Reason = reason or "rushwin"})
end

local function triggerBossRushResult(won, reason)
    if won then
        local cd = tonumber(CONFIG.BossRush.WinCooldownSeconds) or 3600
        BOSS_RUSH_STATE.PermanentlyDisabled = false
        releaseToNextActivity("cleared all " .. tostring(BOSS_RUSH_STATE.MaxStages) .. " -> Pixelmas next (Rush in " .. tostring(cd) .. "s)", cd)
    else
        local disableOnLose = (CONFIG.BossRush.DisableOnLose == true)
        BOSS_RUSH_STATE.PermanentlyDisabled = disableOnLose
        local loseCd = tonumber(CONFIG.BossRush.LoseCooldownSeconds) or 900
        if disableOnLose then
            releaseToNextActivity("DISABLED after defeat (" .. tostring(reason or "lose") .. ") -> Pixelmas next", loseCd)
        else
            releaseToNextActivity("ended (" .. tostring(reason or "lose") .. ") -> Pixelmas next (retry in " .. tostring(loseCd) .. "s)", loseCd)
        end
    end
end

local function processBossRushWorkers()
    if BOSS_RUSH_STATE.InRush
        and BOSS_RUSH_STATE.ContinueDeadline > 0
        and clockNow() >= BOSS_RUSH_STATE.ContinueDeadline then
        local errCd = tonumber(CONFIG.BossRush.ErrorCooldownSeconds) or 60
        releaseToNextActivity("continue timeout -> Pixelmas next (retry in " .. tostring(errCd) .. "s)", errCd)
        return
    end

    local startWorker = completedWorker("BossRushStart")
    if startWorker then
        local res = startWorker.Result
        if startWorker.Ok and res ~= false and (type(res) ~= "table" or res.ok ~= false) then
            BOSS_RUSH_STATE.InRush = true
            BOSS_RUSH_STATE.ContinueDeadline = 0
            BOSS_RUSH_STATE.NextContinueAt = 0
            STATE.LastBossRush = "active (1/" .. tostring(BOSS_RUSH_STATE.MaxStages) .. ")"
        else
            local msg = type(res) == "table" and tostring(res.msg or "rejected") or safeText(res)
            local lower = string.lower(msg)
            if string.find(lower, "cooldown", 1, true) or string.find(lower, "rest", 1, true) then
                releaseToNextActivity("server cooldown -> Pixelmas next", 600)
            else
                local errCd = tonumber(CONFIG.BossRush.ErrorCooldownSeconds) or 60
                releaseToNextActivity("start rejected: " .. msg, errCd)
            end
        end
    end

    local contWorker = completedWorker("BossRushContinue")
    if contWorker then
        local res = contWorker.Result
        if contWorker.Ok and type(res) == "table" and res.ok == true then
            BOSS_RUSH_STATE.ContinueDeadline = 0
            STATE.LastBossRush = string.format("continuing -> %d/%d", BOSS_RUSH_STATE.Stage + 1, BOSS_RUSH_STATE.MaxStages)
        else
            STATE.LastBossRush = string.format("continue retry (%d/%d): %s",
                BOSS_RUSH_STATE.Stage, BOSS_RUSH_STATE.MaxStages,
                type(res) == "table" and tostring(res.msg or "wait") or "wait")
            if BOSS_RUSH_STATE.InRush and clockNow() < BOSS_RUSH_STATE.ContinueDeadline then
                local runToken = RUNTIME.RunToken
                task.delay(tonumber(CONFIG.BossRush.ContinuePollDelay) or 3.0, function()
                    if RUNTIME.Running and runToken == RUNTIME.RunToken
                        and BOSS_RUSH_STATE.InRush and clockNow() < BOSS_RUSH_STATE.ContinueDeadline then
                        sendBossRushContinue("retry")
                    end
                end)
            end
        end
    end
end

local function runBossRush(data, worldReady, power, infiniteActive)
    if not CONFIG.BossRush.Enabled or not REMOTES.Rush then
        STATE.LastBossRush = "disabled"
        return false
    end
    if BOSS_RUSH_STATE.PermanentlyDisabled then
        STATE.LastBossRush = "DISABLED (defeated earlier)"
        return false
    end
    if BOSS_RUSH_STATE.InRush then
        if BOSS_RUSH_STATE.ContinueDeadline > 0 and clockNow() >= BOSS_RUSH_STATE.ContinueDeadline then
            local errCd = tonumber(CONFIG.BossRush.ErrorCooldownSeconds) or 60
            releaseToNextActivity("continue timeout -> Pixelmas next (retry in " .. tostring(errCd) .. "s)", errCd)
            return false
        end
        return true
    end
    if WORKERS.BossRushStart or WORKERS.BossRushContinue then return true end

    local now = clockNow()
    if now < (BOSS_RUSH_STATE.CooldownUntil or 0) then
        STATE.LastBossRush = string.format("cooldown (%ds)", math.ceil(BOSS_RUSH_STATE.CooldownUntil - now))
        return false
    end

    local serverNow = serverTavernNow()
    local rushClearAt = tonumber(data.rushClearAt) or 0
    local rushCd = (MODULES.SharedBossRush and tonumber(MODULES.SharedBossRush.Cooldown)) or (tonumber(CONFIG.BossRush.WinCooldownSeconds) or 3600)
    if rushClearAt > 0 and (serverNow - rushClearAt) < rushCd then
        local remain = math.ceil(rushCd - (serverNow - rushClearAt))
        BOSS_RUSH_STATE.CooldownUntil = now + remain
        STATE.LastBossRush = string.format("hourly wait (%ds)", remain)
        return false
    end

    local currentPower = tonumber(power) or (LocalPlayer and tonumber(LocalPlayer:GetAttribute("Power"))) or 0
    local reqPower = tonumber(CONFIG.BossRush.MinPower) or 80000
    if currentPower < reqPower then
        STATE.LastBossRush = string.format("need %dk power (have %dk)", math.floor(reqPower / 1000), math.floor(currentPower / 1000))
        return false
    end
    if now < (BOSS_RUSH_STATE.BusyUntil or 0) then return false end
    if worldReady ~= true and not infiniteActive then return false end

    local rushId = CONFIG.BossRush.RushId or "bijuu"
    BOSS_RUSH_STATE.BusyUntil = now + (tonumber(CONFIG.BossRush.StartTimeout) or 18.0)
    if launchWorker("BossRushStart", function()
        local actions = RUSH_ACTION_CACHE and {RUSH_ACTION_CACHE} or {"start", "enter", "join"}
        local lastRes = nil
        for _, act in ipairs(actions) do
            local ok, res = pcall(function() return REMOTES.Rush:InvokeServer(act, rushId) end)
            lastRes = ok and res or {ok = false, msg = tostring(res)}
            if ok and type(res) == "table" and res.ok == true then
                RUSH_ACTION_CACHE = act
                return res
            end
        end
        return lastRes
    end, {RushId = rushId}) then
        STATE.LastAction = "Starting Boss Rush (" .. tostring(rushId) .. ")"
        STATE.LastBossRush = "starting"
        return true
    end
    return false
end

-- ============================================================================
-- PRIORITY 2: PIXELMAS / KRAMPUS RAID
-- ============================================================================
local function blockRaidDifficulty(bossKey, diff)
    local b = tostring(bossKey or RAID_STATE.ActiveBoss or CONFIG.Raid.Boss)
    local d = tonumber(diff)
    if d and d > 1 then
        RAID_STATE.BlockedDiff[b] = RAID_STATE.BlockedDiff[b] or {}
        RAID_STATE.BlockedDiff[b][d] = true
    end
end

local function isRaidDifficultyBlocked(bossKey, diff)
    local b = tostring(bossKey or "")
    local map = RAID_STATE.BlockedDiff[b]
    return type(map) == "table" and map[diff] == true
end

local function triggerRaidFailureCooldown(failedBoss, failedDiff, reason)
    RAID_STATE.InRaid = false
    RAID_STATE.InLobby = false
    RAID_STATE.BusyUntil = 0
    local isPixelmas = (tostring(failedBoss or "") == tostring(CONFIG.Pixelmas.BossKey or "krampus"))
    local pauseSec = isPixelmas
        and (tonumber(CONFIG.Pixelmas.FailPauseSeconds) or 600)
        or (tonumber(CONFIG.Raid.FailPauseSeconds) or 600)

    if isPixelmas then
        PIXELMAS_STATE.CooldownUntil = clockNow() + pauseSec
        PIXELMAS_STATE.CooldownReason = reason or "defeat"
        PIXELMAS_STATE.LastEndTick = clockNow()
        STATE.LastPixelmas = string.format("cooldown (%s: %ds)", tostring(reason or "defeat"), pauseSec)
    else
        RAID_STATE.CooldownUntil = clockNow() + pauseSec
        RAID_STATE.CooldownReason = reason or "defeat"
        RAID_STATE.LastEndTick = clockNow()
        local b = failedBoss or RAID_STATE.ActiveBoss
        local d = tonumber(failedDiff) or RAID_STATE.ActiveDiff
        if b and d and d > 1 then
            blockRaidDifficulty(b, d)
            if b == CONFIG.Raid.TwinBoss and d == 2 then blockRaidDifficulty(b, 3) end
        end
    end

    RAID_STATE.ActiveBoss = nil
    RAID_STATE.ActiveDiff = nil

    local runToken = RUNTIME.RunToken
    task.defer(function()
        if not RUNTIME.Running or runToken ~= RUNTIME.RunToken then return end
        if REMOTES.Revive then pcall(function() REMOTES.Revive:InvokeServer("giveup") end) end
        task.wait(0.5)
        if RUNTIME.Running and runToken == RUNTIME.RunToken and REMOTES.Raid then
            pcall(function() REMOTES.Raid:InvokeServer("back") end)
        end
    end)
end

local function attachRaidListeners()
    if RAID_STATE.ListenersAttached or not REMOTES.Party or not REMOTES.Battle then return end
    RAID_STATE.ListenersAttached = true

    if LocalPlayer then
        CONNECTIONS[#CONNECTIONS + 1] = LocalPlayer.AttributeChanged:Connect(function(attr)
            if attr == "Power" or attr == "Level" then
                if RAID_STATE.CooldownReason == "below_diff1_recheck" then RAID_STATE.CooldownUntil = 0 end
            end
        end)
    end

    CONNECTIONS[#CONNECTIONS + 1] = REMOTES.Party.OnClientEvent:Connect(function(action, data)
        if action == "party" and type(data) == "table" then
            local wasLobby = RAID_STATE.InLobby
            RAID_STATE.InLobby = (data.state == "lobby")
            RAID_STATE.InRaid = (data.state == "fight")
            if RAID_STATE.InLobby and not wasLobby then RAID_STATE.LobbySince = clockNow(); RAID_STATE.LastLobbyStartTry = 0 end
            if RAID_STATE.InRaid then RAID_STATE.BusyUntil = 0 end
        elseif action == "closed" then
            RAID_STATE.InLobby = false; RAID_STATE.InRaid = false; RAID_STATE.BusyUntil = 0
            RAID_STATE.ActiveBoss = nil; RAID_STATE.ActiveDiff = nil
        end
    end)

    CONNECTIONS[#CONNECTIONS + 1] = REMOTES.Battle.OnClientEvent:Connect(function(action, data)
        if action == "state" and type(data) == "table" then
            RAID_STATE.InRaid = (data.raid ~= nil)
            if RAID_STATE.InRaid then RAID_STATE.InLobby = false; RAID_STATE.BusyUntil = 0 end
            table.clear(RAID_STATE.TeamUnits)
            if type(data.team) == "table" then
                for _, u in pairs(data.team) do
                    if type(u) == "table" and u.id then
                        RAID_STATE.TeamUnits[u.id] = { alive = (u.alive ~= false) and ((u.hp or 1) > 0), evo = u.evo, lv = u.lv }
                    end
                end
            end
        elseif action == "die" and type(data) == "table" and RAID_STATE.InRaid then
            if data.id and RAID_STATE.TeamUnits[data.id] then
                RAID_STATE.TeamUnits[data.id].alive = false
                local anyAlive = false
                for _, u in pairs(RAID_STATE.TeamUnits) do if u.alive then anyAlive = true; break end end
                if not anyAlive then triggerRaidFailureCooldown(RAID_STATE.ActiveBoss, RAID_STATE.ActiveDiff, "squad_wipe") end
            end
        elseif action == "raidend" and type(data) == "table" then
            RAID_STATE.InRaid = false; RAID_STATE.InLobby = false; RAID_STATE.BusyUntil = 0; RAID_STATE.LastEndTick = clockNow()
            local finishedBoss = data.boss or RAID_STATE.ActiveBoss
            local finishedDiff = tonumber(data.diff) or RAID_STATE.ActiveDiff
            RAID_STATE.ActiveBoss = nil
            RAID_STATE.ActiveDiff = nil
            if data.result == "win" then
                local label = "won " .. tostring(finishedBoss or "?") .. " diff " .. tostring(finishedDiff or "?")
                if tostring(finishedBoss or "") == tostring(CONFIG.Pixelmas.BossKey or "krampus") then
                    STATE.LastPixelmas = label
                    PIXELMAS_STATE.LastEndTick = clockNow()
                else
                    STATE.LastRaid = label
                end
                scanTableForRareDrops(data, finishedBoss, finishedDiff)
                local runToken = RUNTIME.RunToken
                task.delay(1.5, function()
                    if RUNTIME.Running and runToken == RUNTIME.RunToken and REMOTES.Raid then
                        pcall(function() REMOTES.Raid:InvokeServer("back") end)
                    end
                end)
            else
                triggerRaidFailureCooldown(finishedBoss, finishedDiff, tostring(data.result or "defeat"))
            end
        elseif action == "wave" and type(data) == "table" and type(data.rush) == "table" then
            BOSS_RUSH_STATE.InRush = true
            BOSS_RUSH_STATE.ContinueDeadline = 0
            BOSS_RUSH_STATE.Stage = tonumber(data.rush.idx) or BOSS_RUSH_STATE.Stage
            BOSS_RUSH_STATE.MaxStages = tonumber(data.rush.of) or 10
            STATE.LastBossRush = string.format("fighting %d/%d (%s)",
                BOSS_RUSH_STATE.Stage, BOSS_RUSH_STATE.MaxStages, tostring(data.bossKey or "boss"))
        elseif action == "rushwin" and type(data) == "table" then
            BOSS_RUSH_STATE.InRush = true
            BOSS_RUSH_STATE.Stage = tonumber(data.idx) or BOSS_RUSH_STATE.Stage
            BOSS_RUSH_STATE.MaxStages = tonumber(data.of) or 10
            STATE.LastBossRush = string.format("cleared %d/%d -> continuing to %s",
                BOSS_RUSH_STATE.Stage, BOSS_RUSH_STATE.MaxStages, tostring(data.nextKey or "next"))
            sendBossRushContinue("rushwin")
        elseif action == "rushend" and type(data) == "table" then
            local won = (data.result == "win" or data.win == true)
            if won then scanTableForRareDrops(data, "boss_rush", tonumber(data.reached) or BOSS_RUSH_STATE.Stage) end
            triggerBossRushResult(won, tostring(data.result or (won and "win" or "lose")))
        end
    end)

    if REMOTES.GiveReward and REMOTES.GiveReward:IsA("RemoteEvent") then
        CONNECTIONS[#CONNECTIONS + 1] = REMOTES.GiveReward.OnClientEvent:Connect(function(...)
            scanTableForRareDrops({...}, RAID_STATE.ActiveBoss or CONFIG.Pixelmas.BossKey, RAID_STATE.ActiveDiff or 1)
        end)
    end
end

local function processRaidWorkers()
    local lobbyStartWorker = completedWorker("RaidLobbyStart")
    if lobbyStartWorker and not lobbyStartWorker.Ok then
        STATE.LastAction = "Raid lobby start request failed: " .. safeText(lobbyStartWorker.Result)
    end

    local startWorker = completedWorker("RaidStart")
    if not startWorker then return end
    local res = startWorker.Result
    local bossKey = startWorker.Meta and startWorker.Meta.Boss or CONFIG.Pixelmas.BossKey
    local diff = startWorker.Meta and startWorker.Meta.Diff or 1
    local isPixelmas = (tostring(bossKey) == tostring(CONFIG.Pixelmas.BossKey or "krampus"))

    if startWorker.Ok and res ~= false and (type(res) ~= "table" or res.ok ~= false) then
        RAID_STATE.ActiveBoss = bossKey
        RAID_STATE.ActiveDiff = diff
        local label = "active " .. tostring(bossKey) .. " diff " .. tostring(diff)
        if isPixelmas then STATE.LastPixelmas = label else STATE.LastRaid = label end
    else
        local msg = type(res) == "table" and tostring(res.msg or "rejected") or "rejected"
        RAID_STATE.BusyUntil = clockNow() + 5
        if isPixelmas then
            PIXELMAS_STATE.CooldownUntil = clockNow() + 60
            STATE.LastPixelmas = "create rejected: " .. msg
        elseif diff > 1 then
            blockRaidDifficulty(bossKey, diff)
            STATE.LastRaid = tostring(bossKey) .. " diff " .. tostring(diff) .. " locked; stepping down"
        else
            STATE.LastRaid = "create rejected (" .. tostring(bossKey) .. ")"
        end
    end
end

local function runPixelmasRaid(data, worldReady, power, infiniteActive)
    if not CONFIG.Pixelmas.Enabled or not REMOTES.Raid or not MODULES.SharedRaid then
        STATE.LastPixelmas = "disabled"
        return false
    end
    attachRaidListeners()
    local now = clockNow()
    if RAID_STATE.InRaid then
        STATE.LastPixelmas = "fighting " .. tostring(RAID_STATE.ActiveBoss or CONFIG.Pixelmas.BossKey) .. " diff " .. tostring(RAID_STATE.ActiveDiff or 1)
        return true
    end
    if RAID_STATE.InLobby then
        local lobbyAge = now - (RAID_STATE.LobbySince or now)
        if lobbyAge > (tonumber(CONFIG.Pixelmas.LobbyTimeout) or 15) then
            RAID_STATE.InLobby = false; RAID_STATE.BusyUntil = now + 3
            launchWorker("RaidLeave", function() return REMOTES.Raid:InvokeServer("leave") end, {})
        elseif lobbyAge >= 1.2 and not WORKERS.RaidLobbyStart and (now - (RAID_STATE.LastLobbyStartTry or 0)) >= 1.5 then
            RAID_STATE.LastLobbyStartTry = now
            launchWorker("RaidLobbyStart", function() return REMOTES.Raid:InvokeServer("start") end, {Mode = "lobby_start"})
        end
        STATE.LastPixelmas = "in lobby"; return true
    end
    if WORKERS.RaidStart or WORKERS.RaidLeave then return true end
    if now < (PIXELMAS_STATE.CooldownUntil or 0) then
        STATE.LastPixelmas = string.format("cooldown (%s: %ds)", tostring(PIXELMAS_STATE.CooldownReason or "wait"), math.ceil(PIXELMAS_STATE.CooldownUntil - now))
        return false
    end
    if now < math.max((PIXELMAS_STATE.LastEndTick or 0) + (CONFIG.Pixelmas.LoopDelay or 2.0), RAID_STATE.BusyUntil or 0) then return false end
    if worldReady == false and not infiniteActive and (RAID_STATE.InRaid or BOSS_RUSH_STATE.InRush) then
        return false
    end

    local currentPower = tonumber(power) or (LocalPlayer and tonumber(LocalPlayer:GetAttribute("Power"))) or 0
    local reqPower = tonumber(CONFIG.Pixelmas.MinPower) or 35000
    if currentPower < reqPower then
        STATE.LastPixelmas = string.format("need %dk power (have %dk)", math.floor(reqPower / 1000), math.floor(currentPower / 1000))
        return false
    end

    local bossKey = CONFIG.Pixelmas.BossKey or "krampus"
    local diff = 1
    RAID_STATE.BusyUntil = now + (tonumber(CONFIG.Pixelmas.StartTimeout) or 14.0)
    if launchWorker("RaidStart", function()
        local res = REMOTES.Raid:InvokeServer("create", diff, bossKey)
        if res ~= false and (type(res) ~= "table" or res.ok ~= false) then task.wait(0.45); REMOTES.Raid:InvokeServer("start") end
        return res
    end, {Diff = diff, Boss = bossKey}) then
        STATE.LastAction = "Starting Pixelmas Raid (" .. tostring(bossKey) .. " Normal)"
        STATE.LastPixelmas = "starting " .. tostring(bossKey) .. " diff 1"
        return true
    end
    return false
end

local function getRaidRequiredPower(bossKey, diff)
    local raidMod = MODULES.SharedRaid
    local buffer = tonumber(CONFIG.Raid.PowerBuffer) or 1.00
    if type(raidMod) == "table" and type(raidMod.Rec) == "function" then
        local ok, val = pcall(raidMod.Rec, bossKey, diff)
        if ok and type(val) == "number" and val > 0 then return val * buffer end
    end
    local info = type(raidMod) == "table" and type(raidMod.Diffs) == "table" and raidMod.Diffs[diff] or nil
    if not info then return 0 end
    local scale = (type(raidMod.RecScale) == "table" and raidMod.RecScale[diff]) or 1
    return (tonumber(info.rec) or 0) * scale * buffer
end

local function chooseRaidTarget(data, power)
    local currentPower = tonumber(power) or (LocalPlayer and tonumber(LocalPlayer:GetAttribute("Power"))) or 0
    if currentPower <= 0 then return nil, nil, "loading_power" end
    local equippedCount = 0
    if type(data.team) == "table" then
        for i = 1, 4 do if type(data.team[i]) == "string" and data.team[i] ~= "" then equippedCount = equippedCount + 1 end end
    end
    if equippedCount < 1 then return nil, nil, "no_team" end

    if currentPower >= (tonumber(CONFIG.Raid.SwitchToTwinPower) or 60000) then
        local twinKey = CONFIG.Raid.TwinBoss or "rb_twin"
        for diff = math.min(tonumber(CONFIG.Raid.MaxDifficulty) or 3, 3), 1, -1 do
            if not isRaidDifficultyBlocked(twinKey, diff) and currentPower >= getRaidRequiredPower(twinKey, diff) then
                return twinKey, diff, "ready"
            end
        end
        return twinKey, 1, "ready"
    end

    local golemKey = CONFIG.Raid.GolemBoss or "rb_golem"
    for diff = math.min(tonumber(CONFIG.Raid.MaxDifficulty) or 3, 3), 1, -1 do
        if not isRaidDifficultyBlocked(golemKey, diff) and currentPower >= getRaidRequiredPower(golemKey, diff) then
            return golemKey, diff, "ready"
        end
    end
    return nil, nil, "below_golem_diff1"
end

local function runAutoRaid(data, worldReady, power, infiniteActive)
    if not CONFIG.Raid.Enabled or not REMOTES.Raid or not MODULES.SharedRaid then
        STATE.LastRaid = "disabled (Pixelmas active)"
        return false
    end
    attachRaidListeners()
    local now = clockNow()
    if RAID_STATE.InRaid then
        STATE.LastRaid = "fighting " .. tostring(RAID_STATE.ActiveBoss or "?") .. " diff " .. tostring(RAID_STATE.ActiveDiff or "?")
        return true
    end
    if RAID_STATE.InLobby then
        local lobbyAge = now - (RAID_STATE.LobbySince or now)
        if lobbyAge > (tonumber(CONFIG.Raid.LobbyTimeout) or 15) then
            RAID_STATE.InLobby = false; RAID_STATE.BusyUntil = now + 3
            launchWorker("RaidLeave", function() return REMOTES.Raid:InvokeServer("leave") end, {})
        elseif lobbyAge >= 1.2 and not WORKERS.RaidLobbyStart and (now - (RAID_STATE.LastLobbyStartTry or 0)) >= 1.5 then
            RAID_STATE.LastLobbyStartTry = now
            launchWorker("RaidLobbyStart", function() return REMOTES.Raid:InvokeServer("start") end, {Mode = "lobby_start"})
        end
        STATE.LastRaid = "in lobby"; return true
    end
    if WORKERS.RaidStart or WORKERS.RaidLeave then return true end
    if now < (RAID_STATE.CooldownUntil or 0) then
        STATE.LastRaid = string.format("cooldown (%s: %ds)", tostring(RAID_STATE.CooldownReason or "wait"), math.ceil(RAID_STATE.CooldownUntil - now))
        return false
    end
    if now < math.max((RAID_STATE.LastEndTick or 0) + (CONFIG.Raid.LoopDelay or 2.0), RAID_STATE.BusyUntil or 0) then return false end
    if worldReady ~= true and not infiniteActive then return false end

    local bossKey, diff, statusReason = chooseRaidTarget(data, power)
    if not bossKey or not diff then
        if statusReason == "loading_power" or statusReason == "no_team" then
            STATE.LastRaid = "waiting for team/power (" .. tostring(statusReason) .. ")"
            return false
        end
        RAID_STATE.CooldownUntil = now + (tonumber(CONFIG.Raid.RecheckSeconds) or 300)
        RAID_STATE.CooldownReason = "below_diff1_recheck"
        STATE.LastRaid = "below Siege Golem Diff 1 (37k); farming Story/Infinite"
        return false
    end

    RAID_STATE.BusyUntil = now + (tonumber(CONFIG.Raid.StartTimeout) or 14.0)
    if launchWorker("RaidStart", function()
        local res = REMOTES.Raid:InvokeServer("create", diff, bossKey)
        if res ~= false and (type(res) ~= "table" or res.ok ~= false) then task.wait(0.45); REMOTES.Raid:InvokeServer("start") end
        return res
    end, {Diff = diff, Boss = bossKey}) then
        STATE.LastAction = "Starting Raid (" .. tostring(bossKey) .. " " .. tostring(DIFF_NAMES[diff] or diff) .. ")"
        STATE.LastRaid = "starting " .. tostring(bossKey) .. " diff " .. tostring(diff)
        return true
    end
    return false
end

-- ============================================================================
-- AUTO STORY
-- ============================================================================
local function getStoryProgress(data, diff, stage)
    local story = MODULES.SharedStory
    if not story or type(story.Prog) ~= "function" then return nil end
    local ok, progress = pcall(story.Prog, data, diff)
    if not ok or type(progress) ~= "table" then return nil end
    return tonumber(progress[stage]) or 0
end

local function startStory(stage, diff, data, power, required)
    if WORKERS.StoryStart or WORKERS.StoryLeave or FARM_STATE.StoryLeavePending then return false end
    local progress = getStoryProgress(data, diff, stage) or 0
    local started = launchWorker("StoryStart", function()
        return REMOTES.Story:InvokeServer("start", stage, diff)
    end, {
        Stage = stage, Diff = diff, ProgressBefore = progress,
        Power = power, RequiredPower = required, StartTime = clockNow(),
    })
    if started then
        FARM_STATE.StoryStartPending = true
        FARM_STATE.TransitionUntil = clockNow() + 10
        STATE.LastAction = "Story stage start requested: " .. tostring(stage)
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
    if WORKERS.StoryLeave or clockNow() < (FARM_STATE.StoryLeaveRetryAt or 0) then return true end
    if launchWorker("StoryLeave", function() return REMOTES.Story:InvokeServer("leave") end, FARM_STATE.StoryLeaveMeta) then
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
        if startWorker.Ok and type(response) == "table" and response.ok == true then
            FARM_STATE.StoryRun = {
                Stage = startWorker.Meta.Stage, Diff = startWorker.Meta.Diff,
                ProgressBefore = startWorker.Meta.ProgressBefore, StartedAt = clockNow(),
                PowerAtStart = startWorker.Meta.Power, RequiredPower = startWorker.Meta.RequiredPower,
                SawBattle = false, ResultSince = nil,
            }
            FARM_STATE.StoryFail = nil
            FARM_STATE.StoryPowerGate = nil
            STATE.LastAction = "Story stage accepted: " .. tostring(startWorker.Meta.Stage)
        else
            local message = type(response) == "table" and response.msg or (startWorker.Ok and "request rejected" or safeText(response))
            FARM_STATE.StoryRetryAt = clockNow() + (tonumber(CONFIG.Story.FailPauseSeconds) or 600)
            local lower = string.lower(tostring(message))
            if string.find(lower, "power", 1, true) or string.find(lower, "strong", 1, true) then
                FARM_STATE.StoryPowerGate = { Stage = startWorker.Meta.Stage, Diff = startWorker.Meta.Diff, RequiredPower = startWorker.Meta.RequiredPower }
            end
            exitStoryToInfiniteLobby("story_start_rejected", {Reason = "story_start_rejected"})
        end
    end

    local leaveWorker = completedWorker("StoryLeave")
    if leaveWorker then
        local stillInStory = getStoryInProgress()
        if (leaveWorker.Ok and type(leaveWorker.Result) == "table" and leaveWorker.Result.ok == true) or stillInStory == false then
            FARM_STATE.StoryLeavePending = false
            FARM_STATE.StoryLeaveMeta = nil
            FARM_STATE.StoryLeaveRetryAt = 0
            FARM_STATE.TransitionUntil = clockNow() + 3
            STATE.LastAction = "Returned to Infinite lobby"
        else
            FARM_STATE.StoryLeavePending = true
            FARM_STATE.StoryLeaveRetryAt = clockNow() + (CONFIG.Story.LeaveRetryDelay or 6)
        end
    end
end

local function continueStoryAfterWin(data, power, needsGear)
    if not needsGear and CONFIG.Story.StopAtPower and power and power >= CONFIG.Story.StopAtPower then
        FARM_STATE.StoryPowerGate = nil
        return exitStoryToInfiniteLobby("power_cap_reached", {Reason = "power_cap_reached"})
    end
    local story = MODULES.SharedStory
    if not story or type(story.Continue) ~= "function" or type(story.RecPower) ~= "function" then
        FARM_STATE.StoryFail = nil
        return exitStoryToInfiniteLobby("story_complete", {Reason = "story_complete"})
    end
    local okContinue, nextDiff, nextStage = pcall(story.Continue, data)
    nextDiff, nextStage = okContinue and tonumber(nextDiff) or nil, okContinue and tonumber(nextStage) or nil
    if not nextDiff or not nextStage then
        FARM_STATE.StoryFail = nil
        FARM_STATE.StoryRetryAt = clockNow() + CONFIG.Story.RetryDelay
        return exitStoryToInfiniteLobby("story_all_cleared", {Reason = "story_all_cleared"})
    end
    local okRequired, value = pcall(story.RecPower, nextStage, nextDiff)
    local required = okRequired and tonumber(value) or nil
    if not required or power == nil or power + CONFIG.Story.PowerSlack < required then
        FARM_STATE.StoryPowerGate = { Stage = nextStage, Diff = nextDiff, RequiredPower = required }
        FARM_STATE.StoryRetryAt = clockNow() + CONFIG.Story.RetryDelay
        return exitStoryToInfiniteLobby("story_power_gated", {Reason = "story_power_gated"})
    end
    FARM_STATE.StoryRun = nil
    startStory(nextStage, nextDiff, data, power, required)
    return true
end

local function processStoryRun(data, worldReady, power, needsGear)
    if FARM_STATE.StoryLeavePending then
        return exitStoryToInfiniteLobby(FARM_STATE.StoryLeaveMeta and FARM_STATE.StoryLeaveMeta.Reason or "pending_exit", FARM_STATE.StoryLeaveMeta)
    end
    local run = FARM_STATE.StoryRun
    if not run then return false end
    local now = clockNow()
    local elapsed = now - (run.StartedAt or now)
    local minBattleSec = tonumber(CONFIG.Story.MinBattleSeconds) or 28.0
    local progress = getStoryProgress(data, run.Diff, run.Stage)
    local inStory, resultUi = getStoryInProgress(), detectStoryResultUi()

    if inStory == true and resultUi == nil then run.SawBattle = true; run.ResultSince = nil; return true end
    if resultUi == nil and not (progress ~= nil and progress > (run.ProgressBefore or 0)) and elapsed < minBattleSec then
        STATE.LastAction = "Story waves in progress (" .. string.format("%.0f", elapsed) .. "s)..."
        return true
    end
    if resultUi == "clear" or (progress ~= nil and progress > (run.ProgressBefore or 0)) then
        run.ResultSince = run.ResultSince or now
        if now - run.ResultSince < 1.0 then return true end
        return continueStoryAfterWin(data, power, needsGear)
    end
    if resultUi == "defeat" or (run.SawBattle and elapsed >= minBattleSec and (inStory == false or worldReady == true)) then
        run.ResultSince = run.ResultSince or now
        if now - run.ResultSince < CONFIG.Story.ResultGrace then return true end
        local retryAt = now + (tonumber(CONFIG.Story.FailPauseSeconds) or 600)
        FARM_STATE.StoryFail = { Stage = run.Stage, Diff = run.Diff, RequiredPower = run.RequiredPower, Power = power or run.PowerAtStart or 0, RetryAt = retryAt }
        FARM_STATE.StoryPowerGate = nil
        FARM_STATE.StoryRetryAt = retryAt
        return exitStoryToInfiniteLobby("story_defeat", {Reason = "story_defeat", Stage = run.Stage})
    end
    if elapsed >= CONFIG.Story.StartTimeout then
        local retryAt = now + (tonumber(CONFIG.Story.FailPauseSeconds) or 600)
        FARM_STATE.StoryFail = { Stage = run.Stage, Diff = run.Diff, RequiredPower = run.RequiredPower, Power = power or run.PowerAtStart or 0, RetryAt = retryAt }
        FARM_STATE.StoryPowerGate = nil
        FARM_STATE.StoryRetryAt = retryAt
        return exitStoryToInfiniteLobby("story_timeout", {Reason = "story_timeout"})
    end
    return true
end

local function runStory(data, worldReady, power, infiniteActive, needsGear)
    if not CONFIG.Story.Enabled or not REMOTES.Story or not MODULES.SharedStory then return false end
    if processStoryRun(data, worldReady, power, needsGear) then return true end
    if FARM_STATE.StoryLeavePending or FARM_STATE.StoryStartPending or WORKERS.StoryLeave or WORKERS.StoryStart then return true end

    if not needsGear and CONFIG.Story.StopAtPower and power and power >= CONFIG.Story.StopAtPower then
        FARM_STATE.StoryPowerGate = nil
        return false
    end

    if data.storyAuto == true or data.storyAuto == "repeat" then
        if REMOTES.Setting and clockNow() - (FARM_STATE.LastStoryAutoSettingAt or 0) >= 30 then
            FARM_STATE.LastStoryAutoSettingAt = clockNow()
            pcall(function() REMOTES.Setting:FireServer("storyAuto", false) end)
        end
        return true
    end

    local now, fail = clockNow(), FARM_STATE.StoryFail
    if fail and now < (fail.RetryAt or FARM_STATE.StoryRetryAt or 0) then
        STATE.LastAction = "Farming Infinite lobby (Story cooldown " .. tostring(math.ceil((fail.RetryAt or FARM_STATE.StoryRetryAt or 0) - now)) .. "s)"
        return false
    elseif now < (FARM_STATE.StoryRetryAt or 0) then
        return false
    end

    local story = MODULES.SharedStory
    if type(story.Continue) ~= "function" or type(story.RecPower) ~= "function" then return false end
    local okContinue, diff, stage = pcall(story.Continue, data)
    diff, stage = okContinue and tonumber(diff) or nil, okContinue and tonumber(stage) or nil
    if not diff or not stage then return false end
    local okRequired, value = pcall(story.RecPower, stage, diff)
    local required = okRequired and tonumber(value) or nil
    if not required or not power then return false end

    local failedMatch = fail and fail.Stage == stage and fail.Diff == diff
    if fail and not failedMatch then FARM_STATE.StoryFail = nil end
    local threshold = failedMatch and required or (required - CONFIG.Story.PowerSlack)
    if power < threshold then
        FARM_STATE.StoryPowerGate = {Stage = stage, Diff = diff, RequiredPower = required}
        return false
    end
    if worldReady ~= true and not infiniteActive then return false end
    return startStory(stage, diff, data, power, required)
end

-- ============================================================================
-- AUTO REVIVE
-- ============================================================================
local function availableReviveTokens(data)
    if type(data) ~= "table" then return 0 end
    for _, key in ipairs({"reviveTokens", "revives", "revive"}) do
        local n = readMapCount(data[key]); if n and n > 0 then return n end
    end
    if type(data.items) == "table" then
        for _, key in ipairs({"revive", "reviveToken", "revive_token"}) do
            local n = readMapCount(data.items[key]); if n and n > 0 then return n end
        end
    end
    return 0
end

local function runAutoRevive(data)
    if not CONFIG.Revive.Enabled or not REMOTES.Revive or WORKERS.Revive or clockNow() < RUNTIME.LastReviveAt or not revivePromptVisible() then return end
    local inRaid = RAID_STATE.InRaid == true
    local inRush = BOSS_RUSH_STATE.InRush == true
    local inStory = FARM_STATE.StoryRun ~= nil or getStoryInProgress() == true
    local tokens = availableReviveTokens(data)
    local action = CONFIG.Revive.FallbackAction or "giveup"
    if CONFIG.Revive.UseTokenInSpecialModes and (inRaid or inStory or inRush) and tokens > 0 then action = "token" end
    if launchWorker("Revive", function() return REMOTES.Revive:InvokeServer(action) end, {
        Action = action, Tokens = tokens, WasInRaid = inRaid, WasInStory = inStory, WasInRush = inRush,
    }) then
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
            if (worker.Meta and worker.Meta.WasInRush == true) or BOSS_RUSH_STATE.InRush == true then
                triggerBossRushResult(false, "revive_giveup")
            end
            if (worker.Meta and worker.Meta.WasInRaid == true) or RAID_STATE.InRaid == true then
                triggerRaidFailureCooldown(RAID_STATE.ActiveBoss, RAID_STATE.ActiveDiff, "revive_giveup")
            end
            if (worker.Meta and worker.Meta.WasInStory == true) or FARM_STATE.StoryRun ~= nil or getStoryInProgress() == true then
                local retryAt = clockNow() + (tonumber(CONFIG.Story.FailPauseSeconds) or 600)
                if FARM_STATE.StoryRun then
                    FARM_STATE.StoryFail = { Stage = FARM_STATE.StoryRun.Stage, Diff = FARM_STATE.StoryRun.Diff, RequiredPower = FARM_STATE.StoryRun.RequiredPower, RetryAt = retryAt }
                end
                FARM_STATE.StoryRetryAt = retryAt
                FARM_STATE.StoryRun = nil
                if REMOTES.Story then exitStoryToInfiniteLobby("revive_giveup", {Reason = "revive_giveup"}) end
            end
        end
    else
        STATE.LastRevive = action .. " rejected"
    end
end

-- ============================================================================
-- AUTO GEAR, SALVAGE & BURST REFORGE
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
            for _, gearId in pairs(slots) do if type(gearId) == "string" and gearId ~= "" then worn[gearId] = true end end
        end
    end
    return worn
end

local function gearRarity(gearData)
    if type(gearData) ~= "table" then return 0 end
    local r = tonumber(gearData.r or gearData.rarity or gearData.rank)
    if r then return r end
    local gearMod = MODULES.Equip
    local tplId = gearData.id or gearData.tpl or gearData.template or gearData.t
    if gearMod and type(gearMod.Defs) == "table" and tplId and type(gearMod.Defs[tplId]) == "table" then
        return tonumber(gearMod.Defs[tplId].r or gearMod.Defs[tplId].rarity) or 0
    end
    return 0
end

local function getGearGradeAndQuality(gearObj)
    local equipMod = MODULES.Equip
    if type(gearObj) ~= "table" or type(equipMod) ~= "table" then return nil, 0 end
    local q = 0
    if type(equipMod.Quality) == "function" then
        local okQ, val = pcall(equipMod.Quality, gearObj)
        if okQ and tonumber(val) then q = tonumber(val) end
    end
    local gradeId = nil
    if type(equipMod.Grade) == "function" then
        local okG, g = pcall(equipMod.Grade, gearObj)
        if okG and type(g) == "table" and type(g.id) == "string" then
            gradeId = g.id
            if q <= 0 and tonumber(g.min) then q = tonumber(g.min) end
        elseif okG and type(g) == "string" then
            gradeId = g
        end
    end
    return gradeId, q
end

local function isReforgeTargetReached(gradeId, quality)
    if gradeId and CONFIG.Reforge.TargetGrades[gradeId] == true then return true end
    if tonumber(quality) and tonumber(quality) >= (tonumber(CONFIG.Reforge.MinQuality) or 0.70) then return true end
    return false
end

local function runAutoReforge(data, targetTeam)
    if not CONFIG.Reforge.Enabled or not REMOTES.Gear or not MODULES.Equip or not MODULES.Meta then return false end
    if WORKERS.Reforge or WORKERS.Gear or WORKERS.Salvage or clockNow() < RUNTIME.LastReforgeAt then return false end

    local pending = data.smithPending
    if type(pending) == "table" and pending.id then
        local oldGear = type(data.gear) == "table" and data.gear[pending.id] or nil
        local _, oldQ = getGearGradeAndQuality(oldGear)
        local newCandidate = pending.s and { t = oldGear and oldGear.t, r = oldGear and oldGear.r, s = pending.s } or pending
        local _, newQ = getGearGradeAndQuality(newCandidate)
        local action = (newQ > oldQ) and "take" or "keep"
        if launchWorker("Reforge", function() return REMOTES.Gear:InvokeServer(action) end, {Action = action, GearId = pending.id}) then
            RUNTIME.LastReforgeAt = clockNow() + 0.5
            STATE.LastAction = "Blacksmith pending: " .. action .. " (" .. tostring(pending.id) .. ")"
            return true
        end
        return false
    end

    local teamList = (type(data.team) == "table" and #data.team > 0) and data.team or targetTeam
    if type(teamList) ~= "table" or type(data.equip) ~= "table" or type(data.gear) ~= "table" then return false end

    local minStars = tonumber(CONFIG.Reforge.MinHeroStars) or 6
    local hasEligibleHero, chosenId, chosenHero, chosenGrade, chosenQ = false, nil, nil, nil, 0
    for _, hero in ipairs(teamList) do
        if getStarRank(hero, data) >= minStars then
            hasEligibleHero = true
            local slots = data.equip[hero]
            if type(slots) == "table" then
                for _, gid in pairs(slots) do
                    if type(gid) == "string" and type(data.gear[gid]) == "table" then
                        local gObj = data.gear[gid]
                        local canReforge = true
                        if type(MODULES.Equip.Is) == "function" then
                            local okIs, v = pcall(MODULES.Equip.Is, gObj)
                            canReforge = okIs and v == true
                        end
                        if canReforge then
                            local gradeId, q = getGearGradeAndQuality(gObj)
                            if not isReforgeTargetReached(gradeId, q) then
                                chosenId, chosenHero, chosenGrade, chosenQ = gid, hero, gradeId or "?", q
                                break
                            end
                        end
                    end
                end
            end
            if chosenId then break end
        end
    end

    if not hasEligibleHero then STATE.LastReforge = "waiting for 6★+ equipped hero"; RUNTIME.LastReforgeAt = clockNow() + 20; return false end
    if not chosenId then STATE.LastReforge = "all 6★+ equipped gear A/S/X"; RUNTIME.LastReforgeAt = clockNow() + 20; return false end

    local burstCount = math.max(1, tonumber(CONFIG.Reforge.BurstRolls) or 10)
    if launchWorker("Reforge", function()
        local rolls, lastGrade, lastQ, lastMsg = 0, chosenGrade, chosenQ, "ok"
        for _ = 1, burstCount do
            local fresh = getData() or data
            local gObj = type(fresh.gear) == "table" and fresh.gear[chosenId] or nil
            if not gObj then break end
            local gId, q = getGearGradeAndQuality(gObj)
            lastGrade, lastQ = gId or "?", q
            if isReforgeTargetReached(gId, q) then return {ok = true, done = true, rolls = rolls, grade = lastGrade, q = lastQ} end

            local oreCost = nil
            if type(MODULES.Meta.ReforgeCostOf) == "function" then
                local okC, costTbl = pcall(MODULES.Meta.ReforgeCostOf, gObj)
                if okC and type(costTbl) == "table" then oreCost = tonumber(costTbl.ore) end
            end
            if oreCost and (tonumber(fresh.ore) or 0) < oreCost then
                return {ok = false, msg = "low_ore", rolls = rolls, grade = lastGrade, q = lastQ}
            end

            local okR, resR = pcall(function() return REMOTES.Gear:InvokeServer("reforge", chosenId) end)
            if not okR or type(resR) ~= "table" or resR.ok ~= true then
                lastMsg = (type(resR) == "table" and resR.msg) or tostring(resR)
                return {ok = false, msg = lastMsg, rolls = rolls, grade = lastGrade, q = lastQ}
            end

            rolls = rolls + 1
            task.wait(0.15)
            local after = getData() or fresh
            local p = after.smithPending
            if type(p) == "table" and p.id == chosenId then
                local _, oldQ = getGearGradeAndQuality(after.gear and after.gear[chosenId])
                local cand = p.s and { t = gObj.t, r = gObj.r, s = p.s } or p
                local _, newQ = getGearGradeAndQuality(cand)
                pcall(function() REMOTES.Gear:InvokeServer((newQ > oldQ) and "take" or "keep") end)
            end
            task.wait(0.2)
        end
        return {ok = true, rolls = rolls, grade = lastGrade, q = lastQ, msg = lastMsg}
    end, {Action = "burst_reforge", GearId = chosenId, Hero = chosenHero}) then
        RUNTIME.LastReforgeAt = clockNow() + (tonumber(CONFIG.Reforge.RetryDelay) or 1.5)
        STATE.LastAction = "Burst reforging " .. tostring(chosenId) .. " (" .. tostring(chosenHero) .. ")"
        return true
    end
    return false
end

local function processReforgeWorker()
    local worker = completedWorker("Reforge")
    if not worker then return end
    local res, gid = worker.Result, tostring(worker.Meta and worker.Meta.GearId or "?")
    if worker.Ok and type(res) == "table" then
        if res.ok == true then
            STATE.LastReforge = string.format("%s x%d -> %s (%.2f)%s", gid, tonumber(res.rolls) or 0, tostring(res.grade or "?"), tonumber(res.q) or 0, res.done and " [DONE]" or "")
            RUNTIME.LastReforgeAt = clockNow() + 0.8
        else
            STATE.LastReforge = string.format("%s stopped: %s", gid, tostring(res.msg or "error"))
            RUNTIME.LastReforgeAt = clockNow() + (res.msg == "low_ore" and CONFIG.Reforge.OutOfOreDelay or 5)
        end
    else
        STATE.LastReforge = gid .. " worker error: " .. safeText(res)
        RUNTIME.LastReforgeAt = clockNow() + 10
    end
end

local function buildBestGearUpgrade(data, targetTeam)
    local meta = MODULES.Meta
    if not meta or type(meta.TeamPower) ~= "function" or type(targetTeam) ~= "table" or type(data.gear) ~= "table" then return nil end
    local slotsMax = math.max(1, math.floor(tonumber(meta.GearSlots) or 2))
    local worn = collectWornGear(data)
    local candidates = {}
    for gearId, gearData in pairs(data.gear) do
        if type(gearId) == "string" and type(gearData) == "table" and not worn[gearId] then
            candidates[#candidates + 1] = { Id = gearId, Score = gearRarity(gearData) * 1000 + (tonumber(gearData.lv or gearData.level) or 0) }
        end
    end
    if #candidates == 0 then return nil end
    table.sort(candidates, function(a, b) return a.Score > b.Score end)
    local okBase, basePower = pcall(meta.TeamPower, data)
    basePower = okBase and tonumber(basePower) or nil
    if not basePower then return nil end

    local best, bestGain = nil, tonumber(CONFIG.Gear.MinPowerGain) or 0.01
    for idx = 1, math.min(#candidates, CONFIG.Gear.MaxSimCandidates or 25) do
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
                    if currentId == nil or currentId == "" then targetSlot = slot; break end
                end
            end
            if not targetSlot then targetSlot = 1 end
            if (type(currentSlots) == "table" and currentSlots[targetSlot] or nil) ~= gearId then
                local simulated = copyDataWithEquip(data)
                simulated.equip[hero] = simulated.equip[hero] or {}
                simulated.equip[hero][targetSlot] = gearId
                local okPower, newPower = pcall(meta.TeamPower, simulated)
                local gain = okPower and (tonumber(newPower) or basePower) - basePower or 0
                if gain > bestGain then bestGain = gain; best = {GearId = gearId, Hero = hero, Slot = targetSlot, Gain = gain} end
            end
        end
    end
    return best
end

local function runAutoGear(data, targetTeam)
    if not CONFIG.Gear.Enabled or not REMOTES.Gear or WORKERS.Gear or WORKERS.Reforge or clockNow() < (FARM_STATE.GearRetryAt or 0) then return false end
    local best = buildBestGearUpgrade(data, targetTeam)
    if not best then FARM_STATE.GearRetryAt = clockNow() + CONFIG.Gear.RetryDelay; return false end
    if launchWorker("Gear", function() return REMOTES.Gear:InvokeServer("equip", best.Hero, best.Slot, best.GearId) end, best) then
        FARM_STATE.GearRetryAt = clockNow() + CONFIG.Gear.RetryDelay; return true
    end
    return false
end

local function processGearWorker()
    local worker = completedWorker("Gear")
    if not worker then return end
    if worker.Ok and type(worker.Result) == "table" and worker.Result.ok == true then
        STATE.LastGear = "equipped on " .. tostring(worker.Meta and worker.Meta.Hero)
        FARM_STATE.GearRetryAt = clockNow() + 5
    else
        FARM_STATE.GearRetryAt = clockNow() + CONFIG.Gear.RetryDelay * 2
    end
end

local function invokeGearSalvageBatch(trashIds)
    local candidates = SALVAGE_ACTION_CACHE and {SALVAGE_ACTION_CACHE} or {
        {Action = "scrap", Single = false}, {Action = "scrap", Single = true}, {Action = "sellmany", Single = false},
        {Action = "salvage", Single = true}, {Action = "sell", Single = true}, {Action = "dismantle", Single = false},
        {Action = "dismantle", Single = true}, {Action = "trash", Single = false}, {Action = "delete", Single = true},
    }
    local lastRes = nil
    for _, cand in ipairs(candidates) do
        if cand.Single then
            local ok, res = pcall(function() return REMOTES.Gear:InvokeServer(cand.Action, trashIds[1]) end)
            lastRes = ok and res or {ok = false, msg = tostring(res)}
            if ok and type(res) == "table" and res.ok == true then
                SALVAGE_ACTION_CACHE = cand; local sold = 1
                for i = 2, math.min(#trashIds, 50) do
                    local ok2, res2 = pcall(function() return REMOTES.Gear:InvokeServer(cand.Action, trashIds[i]) end)
                    if ok2 and type(res2) == "table" and res2.ok == true then sold = sold + 1 else break end
                end
                return {ok = true, action = cand.Action, mode = "single", count = sold}
            end
        else
            local ok, res = pcall(function() return REMOTES.Gear:InvokeServer(cand.Action, trashIds) end)
            lastRes = ok and res or {ok = false, msg = tostring(res)}
            if ok and type(res) == "table" and res.ok == true then
                SALVAGE_ACTION_CACHE = cand; return {ok = true, action = cand.Action, mode = "batch", count = #trashIds}
            end
        end
    end
    return lastRes
end

local function runAutoSalvage(data)
    if not CONFIG.Gear.Enabled or not CONFIG.Gear.AutoSalvage or not REMOTES.Gear or WORKERS.Gear or WORKERS.Salvage or WORKERS.Reforge or clockNow() < (FARM_STATE.SalvageRetryAt or 0) then return false end
    if type(data.gear) ~= "table" then return false end
    local worn, maxRarity, trashIds = collectWornGear(data), tonumber(CONFIG.Gear.SellMaxRarity) or 2, {}
    for gearId, gearData in pairs(data.gear) do
        if type(gearId) == "string" and type(gearData) == "table" and not worn[gearId] and gearData.locked ~= true then
            local r = gearRarity(gearData)
            if r > 0 and r <= maxRarity then trashIds[#trashIds + 1] = gearId; if #trashIds >= 50 then break end end
        end
    end
    if #trashIds == 0 then FARM_STATE.SalvageRetryAt = clockNow() + CONFIG.Gear.SalvageDelay; return false end
    if launchWorker("Salvage", function() return invokeGearSalvageBatch(trashIds) end, {Count = #trashIds, MaxRarity = maxRarity}) then
        FARM_STATE.SalvageRetryAt = clockNow() + CONFIG.Gear.SalvageDelay; return true
    end
    return false
end

local function processSalvageWorker()
    local worker = completedWorker("Salvage")
    if not worker then return end
    if worker.Ok and type(worker.Result) == "table" and worker.Result.ok == true then
        STATE.LastGear = "salvaged " .. tostring(tonumber(worker.Result.count) or worker.Meta.Count) .. " item(s)"
        FARM_STATE.SalvageRetryAt = clockNow() + 6
    else
        FARM_STATE.SalvageRetryAt = clockNow() + 600
    end
end

-- ============================================================================
-- RAPID AUTO LEVELING
-- ============================================================================
local function runAutoLevel(data, targetTeam)
    if not CONFIG.Leveling.Enabled or not REMOTES.Level or not MODULES.Balance then return false end
    if WORKERS.Scroll or clockNow() < (FARM_STATE.LevelRetryAt or 0) then return false end
    if type(MODULES.Balance.Scrolls) ~= "table" or type(MODULES.Defs.LevelOf) ~= "function" then return false end

    local list = {}
    for _, key in ipairs(type(targetTeam) == "table" and targetTeam or {}) do
        if getStarRank(key, data) >= CONFIG.Leveling.MinStars then
            local okLevel, current, cap = pcall(MODULES.Defs.LevelOf, data, key)
            current, cap = okLevel and tonumber(current) or nil, okLevel and tonumber(cap) or nil
            if current and cap and current < cap then list[#list + 1] = {Key = key, Level = current, Cap = cap} end
        end
    end
    table.sort(list, function(a, b) return a.Level < b.Level end)
    if #list == 0 then return false end

    local scrolls, selected = type(data.scrolls) == "table" and data.scrolls or {}, nil
    for _, scroll in ipairs(MODULES.Balance.Scrolls) do
        if type(scroll) == "table" and type(scroll.id) == "string" then
            local amount, xp = tonumber(scrolls[scroll.id]) or 0, tonumber(scroll.xp) or 0
            if amount > 0 and xp > 0 and (not selected or xp > selected.XP) then
                selected = {Id = scroll.id, XP = xp, Amount = amount}
            end
        end
    end
    if not selected then return false end

    local hero = list[1]
    local batch = math.min(selected.Amount, math.max(1, tonumber(CONFIG.Leveling.Batch) or 50))
    if launchWorker("Scroll", function() return REMOTES.Level:InvokeServer("scroll", hero.Key, selected.Id, batch) end, {Key = hero.Key, ScrollId = selected.Id, Amount = batch}) then
        FARM_STATE.LevelRetryAt = clockNow() + (tonumber(CONFIG.Leveling.RetryDelay) or 1.0); return true
    end
    return false
end

local function processScrollWorker()
    local worker = completedWorker("Scroll")
    if not worker then return end
    local response = worker.Result
    if worker.Ok and type(response) == "table" and response.ok == true then
        STATE.LastAction = "Leveled " .. tostring(worker.Meta.Key) .. (tonumber(response.lv) and (" to " .. tostring(tonumber(response.lv))) or "")
        FARM_STATE.LevelRetryAt = clockNow() + 0.5
    else
        FARM_STATE.LevelRetryAt = clockNow() + 5
    end
end

-- ============================================================================
-- AUTO CREST
-- ============================================================================
local function resolveCrestRarityRanks()
    local crests = MODULES.Crests
    local fallback = tonumber(CONFIG.Crest.FallbackMinRarity) or 4
    if type(crests) ~= "table" then return fallback, fallback + 1 end
    local mythicRank, secretRank = nil, nil
    for _, tbl in ipairs({crests.Rarities, crests.RarityNames, crests.Ranks}) do
        if type(tbl) == "table" then
            for k, v in pairs(tbl) do
                local name = type(v) == "string" and string.lower(v) or (type(v) == "table" and string.lower(tostring(v.name or "")) or "")
                local rankNum = tonumber(k) or (type(v) == "table" and tonumber(v.r or v.rank or v.id) or nil)
                if rankNum then
                    if string.find(name, "mythic", 1, true) and (not mythicRank or rankNum < mythicRank) then mythicRank = rankNum end
                    if string.find(name, "secret", 1, true) and (not secretRank or rankNum > secretRank) then secretRank = rankNum end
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
    local id, directRank = nil, nil
    if type(crestVal) == "table" then directRank = tonumber(crestVal.r or crestVal.rarity); id = crestVal.c or crestVal.crest or crestVal.id
    else id = tostring(crestVal) end
    if id ~= nil and type(crests) == "table" and type(crests.Defs) == "table" and type(crests.Defs[tostring(id)]) == "table" then
        local defRank = tonumber(crests.Defs[tostring(id)].r or crests.Defs[tostring(id)].rarity)
        if defRank ~= nil then return tostring(id), defRank end
    end
    if directRank ~= nil then return id and tostring(id) or nil, directRank end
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
    return (tonumber(stats.atk) or 0) * 3 + (tonumber(stats.sp) or 0) * 2 + (tonumber(stats.spd) or 0) * 2
        + (tonumber(stats.crit) or 0) * 2 + (tonumber(stats.en) or 0) + (tonumber(stats.hp) or 0)
        + (tonumber(stats.dr) or 0) + (tonumber(stats.dodge) or 0) + (tonumber(stats.ls) or 0)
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
    return type(data.crests) == "table" and data.crests[key] or nil
end

local function runAutoCrest(data, targetTeam)
    if not CONFIG.Crest.Enabled or not REMOTES.Crest or not MODULES.Crests or WORKERS.Crest or clockNow() < (FARM_STATE.CrestRetryAt or 0) then return false end
    local equippedList = (type(data.team) == "table" and #data.team > 0) and data.team or targetTeam
    if type(equippedList) ~= "table" or #equippedList == 0 then return false end

    local minStars = tonumber(CONFIG.Crest.MinHeroStars) or 6
    local hasEligibleHero = false
    for _, key in ipairs(equippedList) do
        if type(key) == "string" and key ~= "" and getStarRank(key, data) >= minStars then hasEligibleHero = true; break end
    end
    if not hasEligibleHero then STATE.LastCrest = "waiting for 6★+ equipped hero"; FARM_STATE.CrestRetryAt = clockNow() + 20; return false end

    local tokens = tonumber(data.crestTokens or data.crestsTokens or data.tokens) or 0
    local cost = tonumber(MODULES.Crests.RollCost) or 1
    if tokens < cost then return false end
    local mythicRank, secretRank = resolveCrestRarityRanks()

    local pendingData = data.crestPending or data.pendingCrest or (type(data.crests) == "table" and data.crests.pending)
    if pendingData ~= nil then
        local pendingHero = type(pendingData) == "table" and (pendingData.hero or pendingData.char) or nil
        local keepPending = shouldReplaceCrest(pendingHero and getHeroCrestId(data, pendingHero) or nil, pendingData, mythicRank)
        pcall(function() REMOTES.Crest:InvokeServer(keepPending and "replace" or "keep", nil) end)
    end

    local chosenHero, chosenSlotIndex, targetRank, phaseLabel = nil, nil, mythicRank, "Mythic/Secret"
    for idx, key in ipairs(equippedList) do
        if type(key) == "string" and key ~= "" and getStarRank(key, data) >= minStars then
            local _, currentRank = extractCrestIdAndRank(getHeroCrestId(data, key))
            if currentRank < mythicRank then chosenHero, chosenSlotIndex, targetRank, phaseLabel = key, idx, mythicRank, "Mythic/Secret"; break end
        end
    end
    if not chosenHero and CONFIG.Crest.UpgradeMythicToSecret and secretRank > mythicRank then
        for idx, key in ipairs(equippedList) do
            if type(key) == "string" and key ~= "" and getStarRank(key, data) >= minStars then
                local _, currentRank = extractCrestIdAndRank(getHeroCrestId(data, key))
                if currentRank < secretRank then chosenHero, chosenSlotIndex, targetRank, phaseLabel = key, idx, secretRank, "Secret upgrade"; break end
            end
        end
    end
    if not chosenHero then STATE.LastCrest = "all 6★+ equipped heroes maxed"; FARM_STATE.CrestRetryAt = clockNow() + 60; return false end

    local maxRolls = math.min(math.floor(tokens / cost), CONFIG.Crest.MaxRollsPerRun)
    if launchWorker("Crest", function()
        local rolledCount = 0
        local currentCrest = getHeroCrestId(getData() or data, chosenHero)
        if not CREST_USE_ROLL_FALLBACK then
            local final, autoSupported = nil, true
            for _ = 1, maxRolls do
                local ok, response = pcall(function() return REMOTES.Crest:InvokeServer("auto", {chosenHero, targetRank}) end)
                if not ok or type(response) ~= "table" or response.ok ~= true or type(response.res) ~= "table" then
                    if rolledCount == 0 then autoSupported = false; CREST_USE_ROLL_FALLBACK = true else return {Outcome = "error", Raw = response, Rolled = rolledCount} end
                    break
                end
                rolledCount = rolledCount + 1; final = response.res
                if final.hit or final.out then break end
                task.wait(CONFIG.Crest.StepDelay)
            end
            if autoSupported then
                if final and final.hit and final.pending then
                    local choice = shouldReplaceCrest(final.old or currentCrest, final.crest, targetRank) and "replace" or "keep"
                    local cOk, cRes = pcall(function() return REMOTES.Crest:InvokeServer(choice) end)
                    if not cOk or type(cRes) ~= "table" or cRes.ok ~= true then return {Outcome = "choice_failed", Raw = cRes, Rolled = rolledCount} end
                    return {Outcome = choice, Rolled = rolledCount, Crest = final.crest}
                end
                if final and final.hit then return {Outcome = "hit", Rolled = rolledCount, Crest = final.crest} end
                if final and final.out == "tokens" then return {Outcome = "out_of_tokens", Rolled = rolledCount} end
                return {Outcome = "batch_done", Rolled = rolledCount}
            end
        end
        for _ = 1, maxRolls do
            local ok, response = pcall(function() return REMOTES.Crest:InvokeServer("roll", chosenHero) end)
            if not ok then return {Outcome = "error", Raw = response, Rolled = rolledCount} end
            rolledCount = rolledCount + 1
            local freshData = getData() or data
            local inspectObj = freshData.crestPending or freshData.pendingCrest or (type(freshData.crests) == "table" and freshData.crests.pending) or response
            if inspectObj == nil or type(inspectObj) == "boolean" then inspectObj = getHeroCrestId(freshData, chosenHero) end
            local accept = shouldReplaceCrest(currentCrest, inspectObj, targetRank)
            pcall(function() REMOTES.Crest:InvokeServer(accept and "replace" or "keep", nil) end)
            if accept then return {Outcome = "replace", Rolled = rolledCount, Crest = inspectObj} end
            task.wait(CONFIG.Crest.StepDelay)
        end
        return {Outcome = "batch_done", Rolled = rolledCount}
    end, {Key = chosenHero, Slot = chosenSlotIndex, MaxRolls = maxRolls, TargetRank = targetRank, Phase = phaseLabel}) then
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
-- AWAKENING / EVOLVE
-- ============================================================================
local function invokeEvolveHero(key)
    if CONFIG.Evolve.AutoCraftMedals then
        pcall(function() REMOTES.Evolve:InvokeServer(key, "craftmedal") end)
        task.wait(0.15)
    end
    local ok, res = pcall(function() return REMOTES.Evolve:InvokeServer(key) end)
    if ok and type(res) == "table" and res.ok == true then return res end
    local actions = EVOLVE_ACTION_CACHE and {EVOLVE_ACTION_CACHE} or {"evolve", "awaken", "evo"}
    local lastRes = ok and res or {ok = false, msg = tostring(res)}
    for _, act in ipairs(actions) do
        local ok2, res2 = pcall(function() return REMOTES.Evolve:InvokeServer(act, key) end)
        lastRes = ok2 and res2 or {ok = false, msg = tostring(res2)}
        if ok2 and type(res2) == "table" and res2.ok == true then EVOLVE_ACTION_CACHE = act; return res2 end
    end
    return lastRes
end

local function runAutoEvolve(data, targetTeam)
    if not CONFIG.Evolve.Enabled or not REMOTES.Evolve or WORKERS.Evolve or WORKERS.Summon or clockNow() < RUNTIME.LastEvolveAt then return false end
    local equippedList = (type(data.team) == "table" and #data.team > 0) and data.team or targetTeam
    local candidates = CONFIG.Evolve.OnlyTopTeam and (equippedList or {}) or collectHeroKeys(data)
    local hasSix = hasAnySixStar(data)
    local minStars = (CONFIG.Evolve.AllowFiveStarIfNoSixStar and not hasSix) and 5 or (tonumber(CONFIG.Evolve.MinStars) or 6)
    local ordered, seen = {}, {}
    for _, key in ipairs(equippedList or {}) do
        if type(key) == "string" and not seen[key] and getStarRank(key, data) >= minStars then seen[key] = true; ordered[#ordered + 1] = key end
    end
    for _, key in ipairs(candidates) do
        if type(key) == "string" and not seen[key] and getStarRank(key, data) >= minStars then seen[key] = true; ordered[#ordered + 1] = key end
    end
    if #ordered == 0 then RUNTIME.LastEvolveAt = clockNow() + CONFIG.Evolve.RetryDelay; return false end
    if launchWorker("Evolve", function()
        for _, key in ipairs(ordered) do
            local res = invokeEvolveHero(key)
            if type(res) == "table" and res.ok == true then return {ok = true, Key = key, Res = res} end
        end
        return {ok = false, Checked = #ordered, MinStars = minStars}
    end, {EligibleCount = #ordered, MinStars = minStars}) then
        RUNTIME.LastEvolveAt = clockNow() + CONFIG.Evolve.RetryDelay; return true
    end
    return false
end

local function processEvolveWorker(data)
    local worker = completedWorker("Evolve")
    if not worker then return end
    local response = worker.Result
    if worker.Ok and type(response) == "table" and response.ok == true and response.Key then
        local key = response.Key
        STATE.LastEvolve = "awakened " .. safeText(key) .. " (" .. tostring(getStarRank(key, getData() or data)) .. "★)"
        RUNTIME.LastEvolveAt = clockNow() + 3
    else
        local ms = tostring(type(response) == "table" and response.MinStars or (worker.Meta and worker.Meta.MinStars) or 6)
        STATE.LastEvolve = "checked " .. tostring(type(response) == "table" and response.Checked or 0) .. " " .. ms .. "★+ hero(es) — none ready"
        RUNTIME.LastEvolveAt = clockNow() + CONFIG.Evolve.RetryDelay
    end
end

-- ============================================================================
-- KITCHEN / RAMEN
-- ============================================================================
local function findBestRamenPlan(data)
    local ramenMod = MODULES.Ramen
    local defs = ramenMod and (ramenMod.MealById or ramenMod.Meals) or nil
    local foodBag, ingBag = type(data.foods) == "table" and data.foods or {}, type(data.ingr) == "table" and data.ingr or {}
    local allowed = CONFIG.Ramen.AllowedDishes or {"dragonbun", "shavedice"}
    for _, recipeId in ipairs(allowed) do
        if (readMapCount(foodBag[recipeId]) or 0) >= 1 then return {Mode = "eat", RecipeId = recipeId} end
    end
    if CONFIG.Ramen.AutoCraft and type(defs) == "table" then
        for _, recipeId in ipairs(allowed) do
            local info = defs[recipeId]
            if type(info) == "table" then
                if type(ramenMod.CanCook) == "function" then
                    local okCan, canCook = pcall(ramenMod.CanCook, data, recipeId, 1)
                    if okCan and canCook == true then return {Mode = "craft_and_eat", RecipeId = recipeId} end
                else
                    local reqTable = info.cost or info.ingredients or info.req or info.recipe
                    if (tonumber(info.gems or info.gemCost) or 0) <= 0 and type(reqTable) == "table" then
                        local canCraft = true
                        for matId, need in pairs(reqTable) do
                            if type(need) == "number" and need > 0 and (readMapCount(ingBag[matId]) or 0) < need then canCraft = false; break end
                        end
                        if canCraft then return {Mode = "craft_and_eat", RecipeId = recipeId} end
                    end
                end
            end
        end
    end
    return nil
end

local function invokeRamenCraftAndEat(plan)
    local allowed = CONFIG.Ramen.AllowedDishes or {"dragonbun", "shavedice"}
    local candidates = {plan.RecipeId}
    for _, dish in ipairs(allowed) do if dish ~= plan.RecipeId then candidates[#candidates + 1] = dish end end
    local lastRes = {ok = false}
    for _, recipeId in ipairs(candidates) do
        if plan.Mode == "craft_and_eat" then pcall(function() REMOTES.Ramen:InvokeServer("cook", recipeId, 1) end); task.wait(0.25) end
        local ok, res = pcall(function() return REMOTES.Ramen:InvokeServer("eat", recipeId, false) end)
        if ok and res ~= false and (type(res) ~= "table" or res.ok ~= false) then return type(res) == "table" and res or {ok = true}, recipeId end
        local eatActions = RAMEN_ACTION_CACHE and {RAMEN_ACTION_CACHE} or {"eat", "use", "consume", "feed"}
        lastRes = ok and res or {ok = false, msg = tostring(res)}
        for _, act in ipairs(eatActions) do
            local ok2, res2 = pcall(function() return REMOTES.Ramen:InvokeServer(act, recipeId, 1) end)
            lastRes = ok2 and res2 or {ok = false, msg = tostring(res2)}
            if ok2 and type(res2) == "table" and res2.ok == true then RAMEN_ACTION_CACHE = act; return res2, recipeId end
        end
    end
    return lastRes, plan.RecipeId
end

local function runAutoRamen(data)
    if not CONFIG.Ramen.Enabled or not REMOTES.Ramen or WORKERS.Ramen or clockNow() < RUNTIME.LastRamenAt then return false end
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
    if not plan then RUNTIME.LastRamenAt = clockNow() + CONFIG.Ramen.RetryDelay; return false end
    if launchWorker("Ramen", function()
        local res, usedDish = invokeRamenCraftAndEat(plan)
        if type(res) == "table" then res._usedDish = usedDish end
        return res
    end, plan) then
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
    if worker.Ok and type(response) == "table" and response.ok == true then STATE.LastRamen = "active (" .. safeText(recipe) .. ")"
    else STATE.LastRamen = "skipped / missing ingredients"; RUNTIME.LastRamenAt = clockNow() + CONFIG.Ramen.RetryDelay * 2 end
end

-- ============================================================================
-- PETS & EGGS
-- ============================================================================
local function petRarity(petInfo)
    if type(petInfo) ~= "table" then return 0 end
    local direct = tonumber(petInfo.r or petInfo.rarity); if direct then return direct end
    local petsMod, tpl = MODULES.Pets, petInfo.k or petInfo.id or petInfo.key or petInfo.pet
    if petsMod and type(petsMod.Defs) == "table" and tpl and type(petsMod.Defs[tpl]) == "table" then
        return tonumber(petsMod.Defs[tpl].r or petsMod.Defs[tpl].rarity) or 0
    end
    return 0
end

local function petPowerScore(petInfo)
    if type(petInfo) ~= "table" then return 0 end
    return (petRarity(petInfo) * 100000) + ((tonumber(petInfo.st or petInfo.star or petInfo.stars) or 0) * 1000)
        + ((tonumber(petInfo.lv or petInfo.level) or 1) * 100) + (tonumber(petInfo.mult or petInfo.power or petInfo.atk) or 0)
end

local function isPetLocked(uidStr, petInfo)
    if SESSION_LOCKED_PETS[uidStr] == true then return true end
    return type(petInfo) == "table" and (petInfo.locked == true or petInfo.lock == true or petInfo.l == true)
end

local function getExplicitPetSlot(petInfo)
    if type(petInfo) ~= "table" then return nil end
    local s = tonumber(petInfo.slot)
    return (s and s >= 1) and math.floor(s) or nil
end

local function isPetAlreadyEquipped(uidStr, petInfo, data)
    if type(petInfo) == "table" and (petInfo.equipped == true or petInfo.eq == true or getExplicitPetSlot(petInfo) ~= nil) then return true end
    if type(data.petId) == "string" and tostring(data.petId) == uidStr then return true
    elseif type(data.petId) == "table" then
        for _, v in pairs(data.petId) do
            local id = type(v) == "table" and (v.uid or v.id) or v
            if id ~= nil and tostring(id) == uidStr then return true end
        end
    end
    for _, eqUid in pairs(SESSION_PET_SLOTS) do if tostring(eqUid) == uidStr then return true end end
    return false
end

local function collectEquippedPetIds(data, petBag)
    local equippedList, equippedSet = {}, {}
    local function register(uid)
        if uid == nil or uid == false or uid == "" then return end
        local key = tostring(uid)
        if petBag[key] ~= nil and not equippedSet[key] then
            equippedSet[key] = true
            equippedList[#equippedList + 1] = { Id = key, Kind = tostring(petBag[key].k or petBag[key].id or key), Score = petPowerScore(petBag[key]) }
        end
    end
    if type(data.petId) == "string" then register(data.petId)
    elseif type(data.petId) == "table" then for _, v in pairs(data.petId) do register(type(v) == "table" and (v.uid or v.id) or v) end end
    for uid, petInfo in pairs(petBag) do
        if type(petInfo) == "table" and (petInfo.equipped == true or petInfo.eq == true or getExplicitPetSlot(petInfo) ~= nil) then register(tostring(uid)) end
    end
    for slot = 1, (tonumber(CONFIG.Pets.MaxSlots) or 3) do
        local uid = SESSION_PET_SLOTS[slot]
        if uid then if petBag[uid] ~= nil then register(uid) else SESSION_PET_SLOTS[slot] = nil end end
    end
    return equippedList, equippedSet
end

local function canAttemptPetEquip(slot, uidStr)
    if SESSION_PET_SLOTS[slot] == uidStr and (clockNow() - (SESSION_PET_EQUIP_COOLDOWN[slot] or 0)) < (tonumber(CONFIG.Pets.EquipCooldown) or 25) then
        return false
    end
    return true
end

local function runAutoPets(data)
    if not CONFIG.Pets.Enabled or not REMOTES.Pet or WORKERS.Pet or clockNow() < RUNTIME.LastPetAt then return false end
    local petBag, petsMod = type(data.petBag) == "table" and data.petBag or {}, MODULES.Pets
    local maxSlots = math.max(1, math.floor(tonumber(CONFIG.Pets.MaxSlots) or 3))

    for uid, petInfo in pairs(petBag) do
        local uidStr = tostring(uid)
        if type(petInfo) == "table" and not isPetLocked(uidStr, petInfo) and petRarity(petInfo) >= CONFIG.Pets.AutoLockMinRarity then
            if launchWorker("Pet", function()
                local ok, res = pcall(function() return REMOTES.Pet:InvokeServer("lock", uidStr, true) end)
                if ok and type(res) == "table" and res.ok == true then SESSION_LOCKED_PETS[uidStr] = true end
                return res
            end, {Action = "lock", PetId = uidStr}) then RUNTIME.LastPetAt = clockNow() + 2; return true end
        end
    end

    if CONFIG.Pets.AutoEquipAllSlots and next(petBag) ~= nil then
        local equippedList, equippedSet = collectEquippedPetIds(data, petBag)
        local unequipped = {}
        for uid, petInfo in pairs(petBag) do
            local uidStr = tostring(uid)
            if type(petInfo) == "table" and not equippedSet[uidStr] and not isPetAlreadyEquipped(uidStr, petInfo, data) then
                unequipped[#unequipped + 1] = { Id = uidStr, Kind = tostring(petInfo.k or petInfo.id or uidStr), Score = petPowerScore(petInfo) }
            end
        end
        table.sort(unequipped, function(a, b) if a.Score ~= b.Score then return a.Score > b.Score end; return a.Id < b.Id end)
        if #unequipped > 0 then
            local bestNew = unequipped[1]
            if #equippedList < maxSlots then
                local slot = #equippedList + 1
                if canAttemptPetEquip(slot, bestNew.Id) then
                    if launchWorker("Pet", function()
                        local ok, res = pcall(function() return REMOTES.Pet:InvokeServer("equip", bestNew.Id, slot) end)
                        if not ok or type(res) ~= "table" or res.ok ~= true then
                            ok, res = pcall(function() return REMOTES.Pet:InvokeServer("equip", bestNew.Id) end)
                        end
                        if ok and type(res) == "table" and res.ok == true then
                            SESSION_PET_SLOTS[slot] = bestNew.Id
                            SESSION_PET_EQUIP_COOLDOWN[slot] = clockNow()
                        end
                        return res
                    end, {Action = "equip", Slot = slot, PetId = bestNew.Id, Kind = bestNew.Kind}) then RUNTIME.LastPetAt = clockNow() + CONFIG.Pets.RetryDelay; return true end
                end
            else
                table.sort(equippedList, function(a, b) return a.Score < b.Score end)
                local weakestEq = equippedList[1]
                if weakestEq and bestNew.Score > weakestEq.Score then
                    local swapSlot = 1
                    for s = 1, maxSlots do if SESSION_PET_SLOTS[s] == weakestEq.Id then swapSlot = s; break end end
                    if canAttemptPetEquip(swapSlot, bestNew.Id) then
                        if launchWorker("Pet", function()
                            pcall(function() REMOTES.Pet:InvokeServer("unequip", weakestEq.Id) end)
                            SESSION_PET_SLOTS[swapSlot] = nil
                            task.wait(0.15)
                            local ok, res = pcall(function() return REMOTES.Pet:InvokeServer("equip", bestNew.Id, swapSlot) end)
                            if not ok or type(res) ~= "table" or res.ok ~= true then
                                ok, res = pcall(function() return REMOTES.Pet:InvokeServer("equip", bestNew.Id) end)
                            end
                            if ok and type(res) == "table" and res.ok == true then
                                SESSION_PET_SLOTS[swapSlot] = bestNew.Id
                                SESSION_PET_EQUIP_COOLDOWN[swapSlot] = clockNow()
                            end
                            return res
                        end, {Action = "swap", Slot = swapSlot, OldPet = weakestEq.Id, PetId = bestNew.Id, Kind = bestNew.Kind}) then RUNTIME.LastPetAt = clockNow() + CONFIG.Pets.RetryDelay; return true end
                    end
                end
            end
        end
    end

    if CONFIG.Pets.AutoHatchInventory then
        local petCount = 0; for _ in pairs(petBag) do petCount = petCount + 1 end
        local bagCap = tonumber(petsMod and petsMod.BagCap) or 100
        if petCount < bagCap then
            for _, egg in ipairs({
                {Name = "petEggs", Idx = 1, Qty = tonumber(data.petEggs) or 0},
                {Name = "beastEggs", Idx = 2, Qty = tonumber(data.beastEggs) or 0},
            }) do
                if egg.Qty >= 1 then
                    if launchWorker("Pet", function() return REMOTES.Pet:InvokeServer("hatch", egg.Idx, nil) end, {Action = "hatch", EggId = egg.Name, Remaining = egg.Qty - 1}) then
                        RUNTIME.LastPetAt = clockNow() + 2; return true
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
                local star, kind = tonumber(petInfo.st or petInfo.star or petInfo.stars) or 0, tostring(petInfo.k or petInfo.id or "")
                if kind ~= "" and star < (CONFIG.Pets.MaxFuseStar or 4) then
                    local bk = kind .. "_" .. tostring(star); buckets[bk] = buckets[bk] or {}; table.insert(buckets[bk], uidStr)
                end
            end
        end
        for bk, uidList in pairs(buckets) do
            if #uidList >= 4 then
                local baseUid, fodder = uidList[1], {uidList[2], uidList[3], uidList[4]}
                if launchWorker("Pet", function()
                    local lastRes = nil
                    for _, fUid in ipairs(fodder) do
                        local ok, res = pcall(function() return REMOTES.Pet:InvokeServer("fuse", baseUid, fUid) end)
                        lastRes = ok and res or {ok = false}; task.wait(0.15)
                    end
                    return lastRes
                end, {Action = "fuse", Bucket = bk, Base = baseUid}) then RUNTIME.LastPetAt = clockNow() + CONFIG.Pets.RetryDelay; return true end
            end
        end
    end
    return false
end

local function processPetWorker()
    local worker = completedWorker("Pet")
    if not worker then return end
    local action = worker.Meta and worker.Meta.Action or "action"
    if worker.Ok and type(worker.Result) == "table" and worker.Result.ok == true then
        STATE.LastPet = action .. " ok"; RUNTIME.LastPetAt = clockNow() + 4
    else
        STATE.LastPet = action .. " skipped"; RUNTIME.LastPetAt = clockNow() + CONFIG.Pets.RetryDelay
    end
end

-- ============================================================================
-- AUCTION CLAIM
-- ============================================================================
local function runAutoAuction()
    if not CONFIG.Auction.AutoClaim or not REMOTES.Auction or WORKERS.Auction or clockNow() < RUNTIME.LastAuctionAt then return false end
    if launchWorker("Auction", function() return REMOTES.Auction:InvokeServer("claim") end, {}) then
        RUNTIME.LastAuctionAt = clockNow() + CONFIG.Auction.ClaimDelay; return true
    end
    return false
end

local function processAuctionWorker()
    local worker = completedWorker("Auction")
    if not worker then return end
    STATE.LastAuction = (worker.Ok and type(worker.Result) == "table" and worker.Result.ok == true) and "claimed won/expired mail" or "no pending mail"
end

-- ============================================================================
-- INITIALIZATION & MAIN SCHEDULER
-- ============================================================================
local function initialize()
    if RUNTIME.Initialized then
        setupAntiAfk(); applyLowLagMode()
        refreshOptionalModules(); refreshOptionalRemotes(); attachRaidListeners(); return true
    end
    if not game:IsLoaded() then return false end
    setupAntiAfk()
    applyLowLagMode()
    local client, shared = getChild(ReplicatedStorage, "Client"), getChild(ReplicatedStorage, "Shared")
    local ui, uiErr = requireModule(client, "UI", true); if not ui then setError("Summon initialization: " .. safeText(uiErr)); return false end; MODULES.UI = ui
    local defs, defsErr = requireModule(shared, "Defs", true); if not defs then setError("Summon initialization: " .. safeText(defsErr)); return false end; MODULES.Defs = defs
    local screens = client and getChild(client, "Screens")
    local bannerUI, bannerErr = requireModule(screens, "BannerUI", true)
    if bannerUI then
        MODULES.BannerUI = bannerUI
    else
        logEvent("WARN", "BannerUI helpers unavailable; using base Standard defaults: " .. safeText(bannerErr))
    end
    local roll = findRemote("Roll", "RemoteFunction") or findRemote("Roll", "RemoteEvent")
    if not roll then setError("Required summon remote unavailable"); return false end
    REMOTES.Roll = roll
    if type(MODULES.UI.Data) ~= "function" then setError("UI.Data is not a function"); return false end
    local ok, data = pcall(function() return MODULES.UI.Data() end)
    if not ok or type(data) ~= "table" or tonumber(data.gems) == nil then setError("UI.Data() or Gems field is not ready"); return false end
    RUNTIME.Initialized = true; STATE.LastAction = "Summon core initialized"; STATE.SummonDecision = "Ready"; clearError()
    startOptionalModules(client, shared); refreshOptionalRemotes(); attachRaidListeners()
    return true
end

local function processFarmWorkers(data)
    processBossRushWorkers(); processRaidWorkers(); processStoryWorkers(); processScrollWorker()
    processGearWorker(); processSalvageWorker(); processReforgeWorker(); processCrestWorker()
    processReviveWorker(); processEvolveWorker(data); processRamenWorker(); processPetWorker()
    processAuctionWorker(); processPixelmasClaimWorker()
end

local function runStaggeredMaintenance(data, targetTeam)
    local tasks = {
        function() return runAutoGear(data, targetTeam) end,
        function() return runAutoSalvage(data) end,
        function() return runAutoCrest(data, targetTeam) end,
        function() return runAutoRamen(data) end,
        function() return runAutoPets(data) end,
        function() return runAutoAuction() end,
    }
    local count = #tasks
    for offset = 0, count - 1 do
        local idx = ((RUNTIME.MaintenanceIndex - 1 + offset) % count) + 1
        if tasks[idx]() then RUNTIME.MaintenanceIndex = (idx % count) + 1; return end
    end
    RUNTIME.MaintenanceIndex = (RUNTIME.MaintenanceIndex % count) + 1
end

local function runFarmScheduler(data, teamConfirmed, tutorialActive, targetTeam)
    if tutorialActive then STATE.LastAction = "Tutorial is active; farm scheduler paused"; return end
    if not teamConfirmed then return end
    local rawWorldReady = getWorldReady()
    local power = getTeamPower(data)
    local storyInProgress = getStoryInProgress()
    local needsGear, gearedCount, teamCount = teamNeedsGear(data, targetTeam)

    if storyInProgress == true and not FARM_STATE.StoryRun and not RAID_STATE.InRaid and not BOSS_RUSH_STATE.InRush then
        if FARM_STATE.StoryLeavePending or (FARM_STATE.StoryFail and clockNow() < (FARM_STATE.StoryFail.RetryAt or 0)) then
            exitStoryToInfiniteLobby("dangling_story_session", {Reason = "dangling_story_session"})
            return
        end
        local story = MODULES.SharedStory
        if story and type(story.Continue) == "function" and type(story.RecPower) == "function" then
            local okC, diff, stage = pcall(story.Continue, data)
            if okC and tonumber(diff) and tonumber(stage) then
                local okP, req = pcall(story.RecPower, tonumber(stage), tonumber(diff))
                FARM_STATE.StoryRun = {
                    Stage = tonumber(stage), Diff = tonumber(diff),
                    ProgressBefore = getStoryProgress(data, tonumber(diff), tonumber(stage)) or 0,
                    StartedAt = clockNow(), PowerAtStart = power,
                    RequiredPower = okP and tonumber(req) or nil, SawBattle = true,
                }
            end
        end
    end

    local storyActive = FARM_STATE.StoryRun ~= nil or FARM_STATE.StoryLeavePending == true
        or FARM_STATE.StoryStartPending == true or WORKERS.StoryStart ~= nil
        or WORKERS.StoryLeave ~= nil or storyInProgress == true

    local raidActive = RAID_STATE.InRaid == true or RAID_STATE.InLobby == true
        or WORKERS.RaidStart ~= nil or WORKERS.RaidLeave ~= nil

    local rushActive = BOSS_RUSH_STATE.InRush == true or WORKERS.BossRushStart ~= nil or WORKERS.BossRushContinue ~= nil

    local specialActive = storyActive or raidActive or rushActive
    local worldReady = rawWorldReady
    if worldReady == nil then
        if specialActive or (tonumber(data.wave) or 0) > 0 then worldReady = false else worldReady = true end
    end
    local infiniteActive = (worldReady == false and not specialActive)

    if storyActive then
        runStory(data, worldReady, power, infiniteActive, needsGear)
        return
    end

    if needsGear and not raidActive and not rushActive then
        STATE.LastPixelmas = string.format("paused (gearing team %d/%d via Story)", gearedCount, teamCount)
        if runStory(data, worldReady, power, infiniteActive, true) then return end
    end

    if not needsGear and not raidActive and runBossRush(data, worldReady, power, infiniteActive) then return end
    if not needsGear and not rushActive and runPixelmasRaid(data, worldReady, power, infiniteActive) then return end
    if not needsGear and not rushActive and runAutoRaid(data, worldReady, power, infiniteActive) then return end
    if runStory(data, worldReady, power, infiniteActive, needsGear) then return end

    ensureInfiniteLobby()
end

local function processWorkers(data)
    processOrphanedSummons(data); processSummonWorker(data); processClaimWorker()
    processCodeWorker(); processUpgradeWorker(data); processFarmWorkers(data)
end

local function runCycle()
    RUNTIME.CycleCount = RUNTIME.CycleCount + 1; STATE.Cycles = RUNTIME.CycleCount
    if not initialize() then return end
    local data = getData(); if not data then setError("Player data unavailable"); return end
    clearError()

    -- Start nonstop Standard summoning immediately whenever gems allow.
    runSummon(data)
    processSummonWorker(data)
    processOrphanedSummons(data)

    ensureBattleSettings(data)
    runAutoRevive(data)

    local tutorialActive = runTutorial(data)
    local teamConfirmed = not tutorialActive and runTeam(data) or false

    runClaims(data)
    runPixelmasClaim(data)
    runCodes(data)

    local targetTeam = STATE.TargetTeam
    processWorkers(data)

    if not tutorialActive then
        runStarUpgrade(data, targetTeam)
        runAutoLevel(data, targetTeam)
        runAutoEvolve(data, targetTeam)
        runAutoReforge(data, targetTeam)
        if not RAID_STATE.InRaid and not BOSS_RUSH_STATE.InRush then
            runStaggeredMaintenance(data, targetTeam)
        end
    end

    runFarmScheduler(data, teamConfirmed, tutorialActive, targetTeam)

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
    RUNTIME.Running = true; STATE.Running = true; RUNTIME.RunToken = RUNTIME.RunToken + 1
    local token = RUNTIME.RunToken
    logEvent("INFO", "Automation started")
    task.spawn(function()
        while RUNTIME.Running and token == RUNTIME.RunToken do
            local ok, err = pcall(runCycle)
            if not ok then setError(err) end
            task.wait(CONFIG.LoopDelay)
        end
        if token == RUNTIME.RunToken then RUNTIME.Running = false; STATE.Running = false end
    end)
end

local function stop()
    RUNTIME.Running = false; STATE.Running = false; RUNTIME.RunToken = RUNTIME.RunToken + 1
    logEvent("INFO", "Automation stopped")
    for i = #CONNECTIONS, 1, -1 do
        pcall(function() CONNECTIONS[i]:Disconnect() end)
        CONNECTIONS[i] = nil
    end
    table.clear(WORKERS)
    table.clear(ORPHANED_SUMMONS)
    table.clear(RAID_STATE.TeamUnits)
    table.clear(SESSION_PET_SLOTS)
    table.clear(SESSION_PET_EQUIP_COOLDOWN)
    table.clear(SESSION_LOCKED_PETS)
    RUNTIME.AntiAfkConnected = false
    RUNTIME.LowLagApplied = false
    RAID_STATE.ListenersAttached = false
    RAID_STATE.InRaid = false; RAID_STATE.InLobby = false
    BOSS_RUSH_STATE.InRush = false
    FARM_STATE.StoryRun = nil; FARM_STATE.StoryStartPending = false; FARM_STATE.StoryLeavePending = false
    STATE.LastAction = "Stopped"
end

local function getLogs()
    local copy = {}
    for i, line in ipairs(LOG_BUFFER) do copy[i] = line end
    return copy
end

local function dumpLogs() return table.concat(LOG_BUFFER, "\n") end
local function clearLogs() table.clear(LOG_BUFFER) end

local function status()
    local data = RUNTIME.Initialized and getData() or nil
    local storyPauseLeft = FARM_STATE.StoryFail and math.max(0, math.ceil((FARM_STATE.StoryFail.RetryAt or FARM_STATE.StoryRetryAt or 0) - clockNow())) or 0
    local needsGear, gearedCount, teamCount = false, 0, 0
    if data then needsGear, gearedCount, teamCount = teamNeedsGear(data, STATE.TargetTeam) end
    return {
        Version = VERSION, Running = RUNTIME.Running, Mode = CONFIG.Farm.Mode, Cycles = RUNTIME.CycleCount,
        Player = LocalPlayer and LocalPlayer.Name or "unknown",
        Gems = data and tonumber(data.gems) or STATE.Gems,
        AccountLevel = data and tonumber(data.level) or STATE.AccountLevel,
        Wave = data and tonumber(data.wave) or STATE.Wave,
        Ore = data and tonumber(data.ore) or STATE.Ore,
        Power = data and getTeamPower(data) or nil,
        Team = data and (data.team or {}) or STATE.Team,
        TargetTeam = STATE.TargetTeam,
        TeamGear = string.format("%d/%d%s", gearedCount, teamCount, needsGear and " (STORY)" or " (OK)"),
        ConfirmedOwnedHeroes = data and #collectHeroKeys(data) or STATE.ConfirmedOwnedHeroes,
        LastAction = STATE.LastAction,
        Tutorial = data and (tonumber(data.tut) == 2 and "complete" or (tutorialIsActive(data) and "active" or "inactive")) or "unavailable",
        LastSummon = STATE.LastSummon, SummonDecision = STATE.SummonDecision,
        SummonEnabled = CONFIG.Summon.Enabled,
        SummonInitialized = RUNTIME.Initialized,
        SummonRemoteAvailable = REMOTES.Roll ~= nil,
        SummonRequestPending = WORKERS.Summon ~= nil and not WORKERS.Summon.Done,
        SummonTierId = RUNTIME.StandardSummonTierId,
        SummonFeatured = RUNTIME.StandardSummonFeatured,
        LastSummonRequestAt = RUNTIME.LastSummonRequestAt,
        LastSummonResult = RUNTIME.LastSummonResult,
        TotalSummonAttempts = RUNTIME.TotalSummonAttempts,
        TotalSummonAccepted = RUNTIME.TotalSummonAccepted,
        TotalSummonRejected = RUNTIME.TotalSummonRejected,
        TotalSummonRateLimited = RUNTIME.TotalSummonRateLimited,
        SelectedPullSize = STATE.SelectedPullSize, SelectedPullCost = STATE.SelectedPullCost,
        DelayedSummonResponses = #ORPHANED_SUMMONS,
        LastClaim = STATE.LastClaim, LastPixelmasClaim = STATE.LastPixelmasClaim, LastCode = STATE.LastCode,
        LastSummonWebhook = STATE.LastSummonWebhook, LastDropWebhook = STATE.LastDropWebhook,
        SummonWebhookConfigured = isValidWebhook(resolveSummonWebhookUrl()),
        DropWebhookConfigured = isValidWebhook(resolveDropWebhookUrl()),
        LastRevive = STATE.LastRevive, LastGear = STATE.LastGear, LastReforge = STATE.LastReforge,
        LastCrest = STATE.LastCrest, LastEvolve = STATE.LastEvolve, LastRamen = STATE.LastRamen,
        LastPet = STATE.LastPet, LastAuction = STATE.LastAuction, LastError = STATE.LastError,
        LogEntries = #LOG_BUFFER,
        NoRender = RUNTIME.NoRenderStatus,
        GraphicsQuality = RUNTIME.GraphicsQualityStatus,
        FPSCap = RUNTIME.FPSCapStatus,
        EntitledBattleSpeed = RUNTIME.EntitledBattleSpeed,
        RequestedBattleSpeed = RUNTIME.LastRequestedBattleSpeed,
        CurrentBattleSpeed = (MODULES.Clock and tonumber(MODULES.Clock.speed)) or (data and tonumber(data.speed)),
        BattleSpeedDecision = RUNTIME.BattleSpeedDecision,
        BossRush = STATE.LastBossRush,
        Pixelmas = STATE.LastPixelmas,
        Raid = STATE.LastRaid,
        Story = FARM_STATE.StoryLeavePending and "exiting_to_infinite_lobby"
            or (FARM_STATE.StoryRun and "in_progress")
            or (FARM_STATE.StoryFail and ("cooldown (" .. tostring(storyPauseLeft) .. "s)") or "monitoring"),
    }
end

GEN.RollBrawlHeadless = {
    Start = start, Stop = stop, Status = status, Logs = getLogs, Dump = dumpLogs,
    DumpModules = dumpModulesToFile, ClearLogs = clearLogs, Set3D = set3DRendering,
    Config = CONFIG, Version = VERSION,
}

if CONFIG.AutoStart then task.defer(start) end
