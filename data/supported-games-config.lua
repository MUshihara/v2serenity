--[[
    Chop a Tree and Grow an Egg - MARKET SNIPER FINAL

    Scope: Market-only automation plus Equip Best after successful purchases.
    Sends a Discord webhook after server-confirmed Bought or Inbox purchases.
    No tree farming, chopping, fruit pickup, feeding, hatching, training,
    questing, pet placement, or other automation is included.

    Market API recovered from the supplied MarketGroups / MarketShop source:
      Market RemoteFunction:
        InvokeServer("groups", "Pet", "Points", tier, true)
        InvokeServer("buyCheapest", "Pet", "Points", tier, groupKey, observedLowest)

    Rules:
      - Cosmic is checked first; Celestial is checked second.
      - Buy only from 10 through 20 PCoins inclusive.
      - Celestial additionally requires at least 50T/s.
      - Cosmic has no minimum income floor; among eligible groups, higher /s
        is preferred, then lower price.
      - A purchase is only considered successful for Bought or Inbox.
      - After Bought, send EquipBestPets:FireServer() with no arguments.
      - Stop purchasing when 5 owned PetId tools are visible in Backpack/Character.
      - Inbox purchases stop the loop because the pet is not available to equip.
      - 3D rendering is disabled locally; scripts/UI remain running.

    Evidence limitation:
      The current-game dump confirms EquipBestPets is a RemoteEvent but its
      exact call site is not present in the 11-script diagnostic. The no-arg
      request is therefore a best-effort action; the server does not return an
      acknowledgement through this RemoteEvent. The script logs it as SENT,
      not as a confirmed equip.

    Manual stop:
      getgenv().__CHOPTREE_MARKET_SNIPER_STOP = true
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    return
end

local function getEnvironment()
    if type(getgenv) == "function" then
        local ok, env = pcall(getgenv)
        if ok and type(env) == "table" then
            return env
        end
    end
    return _G
end

local ENV = getEnvironment()

-- Paste your Discord webhook URL here. Keep it private; anyone with this URL
-- can post messages to that Discord channel.
local WEBHOOK_URL = "https://discord.com/api/webhooks/1584592436921897062/Dl8nkOlZmJ87OaG-ailm4Fd_jS5CnZv2MbpuTJgmsIW2ZjKR0wOey5PwanImtdo1dDEg"

local TOKEN = {}
ENV.__CHOPTREE_MARKET_SNIPER_TOKEN = TOKEN
ENV.__CHOPTREE_MARKET_SNIPER_STOP = false

local function isRunning()
    return ENV.__CHOPTREE_MARKET_SNIPER_TOKEN == TOKEN
        and ENV.__CHOPTREE_MARKET_SNIPER_STOP ~= true
end

-- Console/file logging intentionally disabled for the final build.
local function log(_message)
    -- No console output.
end

local function notify(message)
    log(message)
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = "Market Sniper",
            Text = tostring(message),
            Duration = 5,
        })
    end)
end

local function safeRequire(module, label)
    if not module then
        return nil, label .. " module was not found"
    end
    local ok, result = pcall(require, module)
    if not ok or type(result) ~= "table" then
        return nil, label .. " require failed: " .. tostring(result)
    end
    return result, nil
end

-- These are separate modules in the supplied game dump.
local shared = ReplicatedStorage:WaitForChild("Shared", 15)
if not shared then
    notify("ReplicatedStorage.Shared not found; stopping.")
    return
end

local SharedConfig, sharedError = safeRequire(shared:FindFirstChild("Config"), "Shared.Config")
if not SharedConfig then
    notify(sharedError)
    return
end

local EggGame = ReplicatedStorage:WaitForChild("EggGame", 15)
if not EggGame then
    notify("ReplicatedStorage.EggGame not found; stopping.")
    return
end

local GameConfig, gameError = safeRequire(EggGame:FindFirstChild("Config"), "EggGame.Config")
if not GameConfig then
    notify(gameError)
    return
end

local MarketKey, keyError = safeRequire(shared:FindFirstChild("MarketKey"), "Shared.MarketKey")
if not MarketKey or type(MarketKey.parse) ~= "function" then
    notify(keyError or "Shared.MarketKey.parse is unavailable; stopping.")
    return
end

local remotesRoot = EggGame:WaitForChild("Remotes", 15)
if not remotesRoot then
    notify("EggGame.Remotes not found; stopping.")
    return
end

local MarketRemote = remotesRoot:FindFirstChild("Market")
if not MarketRemote or not MarketRemote:IsA("RemoteFunction") then
    notify("Market RemoteFunction missing or wrong class; stopping.")
    return
end

local EquipBestRemote = remotesRoot:FindFirstChild("EquipBestPets")
if not EquipBestRemote or not EquipBestRemote:IsA("RemoteEvent") then
    notify("EquipBestPets RemoteEvent missing or wrong class; stopping rather than pretending auto-equip is available.")
    return
end

local MarketConfig = SharedConfig.Market
if type(MarketConfig) ~= "table" or MarketConfig.CashOff ~= true then
    notify("Market config did not confirm Points-only mode; stopping safely.")
    return
end

-- User-defined purchase limits.
local MIN_PRICE = math.max(10, tonumber(MarketConfig.MinPrice) or 10)
local MAX_PRICE = 20
local CELESTIAL_MIN_INCOME = 50 * 1e12
local MAX_OWNED_PETS = 5
local CURRENCY = "Points"
local KIND = "Pet"

local readEvery = tonumber(MarketConfig.ReadEvery) or 2
local tierRequestGap = math.max(1.05, readEvery / 2)
local liveConfig = MarketConfig.V2 and MarketConfig.V2.Live or {}
local maxBuyAttemptsPerTier = math.clamp(tonumber(liveConfig.BuyAttempts) or 3, 1, 5)

local function findTier(wanted)
    for _, tier in ipairs(GameConfig.Tiers or {}) do
        if string.lower(tostring(tier)) == string.lower(wanted) then
            return tier
        end
    end
    return nil
end

local Tiers = {
    Cosmic = findTier("Cosmic"),
    Celestial = findTier("Celestial"),
}

if not Tiers.Cosmic or not Tiers.Celestial then
    local names = {}
    for _, tier in ipairs(GameConfig.Tiers or {}) do
        names[#names + 1] = tostring(tier)
    end
    notify("Could not resolve Cosmic and Celestial tiers. Found: " .. table.concat(names, ", "))
    return
end

local function currentPoints()
    local value = LocalPlayer:GetAttribute("TimePoints")
    if type(value) == "number" and value == value then
        return value
    end
    return 0
end

local function countVisiblePetTools()
    -- Matches the supplied MarketShop bag scanner: inspect Backpack and Character
    -- for pet tools whose PetId attribute is a string.
    local seen = {}
    local count = 0
    local containers = {
        LocalPlayer:FindFirstChildOfClass("Backpack"),
        LocalPlayer.Character,
    }
    for _, container in ipairs(containers) do
        if container then
            for _, item in ipairs(container:GetChildren()) do
                if item:IsA("Tool") then
                    local petId = item:GetAttribute("PetId")
                    if type(petId) == "string" and petId ~= "" and not seen[petId] then
                        seen[petId] = true
                        count += 1
                    end
                end
            end
        end
    end
    return count
end

local initialPetCount = countVisiblePetTools()

local function formatIncome(value)
    if type(value) ~= "number" or value <= 0 then
        return "unknown /s"
    end
    return string.format("%.2fT/s", value / 1e12)
end

local function petDetails(group)
    if type(group.Key) ~= "string" then
        return nil
    end

    local ok, parsed = pcall(MarketKey.parse, KIND, group.Key)
    if not ok or type(parsed) ~= "table" then
        parsed = nil
    end

    local species = (parsed and parsed.Species) or group.Name
    local mutation = (parsed and parsed.Mutation) or group.Mutation or "Normal"
    local giant = tonumber((parsed and parsed.Giant) or group.Giant) or 0

    if type(species) ~= "string" or species == "" then
        return nil
    end
    return species, mutation, giant
end

local function petDisplayName(candidate)
    local name = tostring(candidate.Species or "Unknown Pet")
    local mutation = tostring(candidate.Mutation or "Normal")
    local giant = tonumber(candidate.Giant) or 0

    if mutation ~= "" and string.lower(mutation) ~= "normal" then
        name = mutation .. " " .. name
    end
    if giant > 0 then
        name = "Giant " .. name
    end
    return name
end

local function findHttpRequest()
    local requestFunction = ENV.request or ENV.http_request
    if type(requestFunction) == "function" then
        return requestFunction
    end

    local synTable = ENV.syn
    if type(synTable) == "table" and type(synTable.request) == "function" then
        return synTable.request
    end

    local httpTable = ENV.http
    if type(httpTable) == "table" and type(httpTable.request) == "function" then
        return httpTable.request
    end

    return nil
end

local function sendPurchaseWebhook(candidate, resultCode)
    local url = tostring(ENV.__CHOPTREE_MARKET_WEBHOOK_URL or WEBHOOK_URL)
    if url == "" then
        return
    end

    if not url:match("^https://") then
        notify("Webhook not sent: configure an HTTPS webhook URL in the script.")
        return
    end

    local requestFunction = findHttpRequest()
    if type(requestFunction) ~= "function" then
        notify("Purchase confirmed, but this executor has no supported HTTP request function for the webhook.")
        return
    end

    local petName = petDisplayName(candidate)
    local payload = {
        username = "ChopTree Market Sniper",
        embeds = {{
            title = "Market purchase confirmed",
            color = 5763719,
            fields = {
                { name = "Pet", value = petName, inline = true },
                { name = "Tier", value = tostring(candidate.TierName), inline = true },
                { name = "Income", value = formatIncome(candidate.Income), inline = true },
                { name = "Price", value = tostring(candidate.Price) .. " PCoins", inline = true },
                { name = "Purchase result", value = tostring(resultCode), inline = true },
            },
            footer = { text = "Chop a Tree and Grow an Egg" },
            timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        }},
    }

    task.spawn(function()
        local encodedOk, body = pcall(function()
            return HttpService:JSONEncode(payload)
        end)
        if not encodedOk then
            notify("Purchase confirmed, but webhook payload encoding failed.")
            return
        end

        local requestOk, response = pcall(function()
            return requestFunction({
                Url = url,
                Method = "POST",
                Headers = {
                    ["Content-Type"] = "application/json",
                },
                Body = body,
            })
        end)

        if not requestOk then
            notify("Purchase confirmed, but webhook delivery failed.")
            return
        end

        if type(response) == "table" then
            local statusCode = tonumber(response.StatusCode or response.Status)
            if response.Success == false or (statusCode and (statusCode < 200 or statusCode >= 300)) then
                notify("Purchase confirmed, but webhook endpoint rejected the notification.")
            end
        end
    end)
end

local function incomePerSecond(tier, group)
    local species, mutation, giant = petDetails(group)
    if not species or type(GameConfig.petIncome) ~= "function" then
        return nil
    end

    local ok, income = pcall(GameConfig.petIncome, tier, mutation, giant, species)
    if ok and type(income) == "number" and income == income and income > 0 then
        return income
    end
    return nil
end

local function invokeMarket(...)
    local args = table.pack(...)
    local ok, response = pcall(function()
        return MarketRemote:InvokeServer(table.unpack(args, 1, args.n))
    end)
    if not ok then
        return nil, tostring(response)
    end
    if type(response) ~= "table" then
        return nil, "Market returned a non-table response"
    end
    return response, nil
end

local function moveNearMarket()
    local lobby = workspace:WaitForChild("Lobby", 10)
    local spot = lobby and lobby:FindFirstChild("MarketSpot", true)
    if not spot or not spot:IsA("BasePart") then
        notify("workspace.Lobby.MarketSpot not found; stopping without guessing coordinates.")
        return false
    end

    local character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
    local root = character and character:WaitForChild("HumanoidRootPart", 10)
    if not root or not root:IsA("BasePart") then
        notify("HumanoidRootPart unavailable; cannot move to MarketSpot.")
        return false
    end

    local promptDistance = tonumber(MarketConfig.PromptDistance) or 18
    local flatDistance = (Vector3.new(root.Position.X, 0, root.Position.Z)
        - Vector3.new(spot.Position.X, 0, spot.Position.Z)).Magnitude

    if flatDistance > promptDistance then
        local offset = Vector3.new(0, math.max(3, spot.Size.Y / 2 + 3), 0)
        character:PivotTo(spot.CFrame + offset)
        task.wait(0.35)
        log("Teleported to live MarketSpot (previous distance " .. string.format("%.1f", flatDistance) .. " studs).")
    else
        log("Already within MarketSpot prompt range.")
    end
    return true
end

-- Rendering reduction is local; this does not disable script execution.
-- Console logging is disabled in this final release; important state changes
-- are surfaced only through on-screen notifications.
local renderingDisabled = false
pcall(function()
    RunService:Set3dRenderingEnabled(false)
    renderingDisabled = true
end)
log(renderingDisabled and "3D rendering disabled; UI and scripts remain active."
    or "3D rendering toggle unavailable; continuing without it.")

local purchaseCount = 0
local purchaseStopped = false
local marketAccessLogged = false
local equipRequestCount = 0
local retryAfter = {}
local cooldownSeconds = math.max(6.5, tonumber((MarketConfig.Index and MarketConfig.Index.Live and MarketConfig.Index.Live.CacheTTL)) or 6)

local function requestEquipBest(reason)
    if not isRunning() then
        return false
    end
    local ok, err = pcall(function()
        EquipBestRemote:FireServer()
    end)
    if ok then
        equipRequestCount += 1
        log("EquipBestPets:FireServer() sent after " .. tostring(reason)
            .. ". This RemoteEvent provides no client acknowledgement.")
        return true
    end
    log("EquipBestPets request failed locally: " .. tostring(err))
    return false
end

local function cooldownKey(candidate)
    return candidate.TierName .. "|" .. candidate.Key .. "|" .. tostring(candidate.Price)
end

local function collectCandidates(tierName, tierValue, response)
    local candidates = {}
    local now = os.clock()

    for _, group in ipairs(response.groups or {}) do
        local price = tonumber(group.Lowest)
        local count = tonumber(group.Count) or 0
        local mine = tonumber(group.Mine) or 0

        if type(group.Key) == "string"
            and price ~= nil
            and price >= MIN_PRICE
            and price <= MAX_PRICE
            and count > mine then

            local species, mutation, giant = petDetails(group)
            local candidate = {
                TierName = tierName,
                TierValue = tierValue,
                Key = group.Key,
                Price = price,
                Count = count,
                Mine = mine,
                Species = species or group.Name or "Unknown Pet",
                Mutation = mutation or group.Mutation or "Normal",
                Giant = giant or tonumber(group.Giant) or 0,
                Income = incomePerSecond(tierValue, group) or 0,
            }

            local blockedUntil = retryAfter[cooldownKey(candidate)] or 0
            if blockedUntil <= now then
                if tierName == "Cosmic" or candidate.Income >= CELESTIAL_MIN_INCOME then
                    candidates[#candidates + 1] = candidate
                end
            end
        end
    end

    table.sort(candidates, function(a, b)
        if a.Income ~= b.Income then
            return a.Income > b.Income
        end
        return a.Price < b.Price
    end)
    return candidates
end

local function readGroups(tierValue)
    local response, err = invokeMarket("groups", KIND, CURRENCY, tierValue, true)
    if not response then
        return nil, err
    end
    if response.code == "Later" then
        task.wait(1.1)
        if not isRunning() then
            return nil, "stopped"
        end
        response, err = invokeMarket("groups", KIND, CURRENCY, tierValue, true)
        if not response then
            return nil, err
        end
    end
    if response.ok ~= true then
        return nil, tostring(response.code or "Market read rejected")
    end
    return response, nil
end

local function tryTier(tierName, tierValue)
    if not isRunning() or purchaseStopped then
        return
    end

    local visibleCount = countVisiblePetTools()
    -- Use the larger of the live inventory count and the starting count plus
    -- confirmed buys, so delayed tool replication cannot exceed the cap.
    local totalCount = math.max(visibleCount, initialPetCount + purchaseCount)
    if totalCount >= MAX_OWNED_PETS then
        purchaseStopped = true
        notify("Pet limit reached (" .. tostring(totalCount) .. "/" .. tostring(MAX_OWNED_PETS)
            .. " visible/confirmed pets). Market purchasing stopped.")
        return
    end

    local response, err = readGroups(tierValue)
    if not response then
        if err ~= "stopped" then
            log(tierName .. " market read failed: " .. tostring(err))
        end
        return
    end

    if not marketAccessLogged then
        log("Market RemoteFunction access confirmed.")
        marketAccessLogged = true
    end

    local candidates = collectCandidates(tierName, tierValue, response)
    if #candidates == 0 then
        log(tierName .. ": no eligible listing (10-20 PCoins"
            .. (tierName == "Celestial" and ", income >= 50T/s" or "") .. ").")
        return
    end

    log(tierName .. ": " .. tostring(#candidates) .. " eligible group(s); best is "
        .. formatIncome(candidates[1].Income) .. " at " .. tostring(candidates[1].Price) .. " PCoins.")

    local attempts = 0
    for _, candidate in ipairs(candidates) do
        if not isRunning() or purchaseStopped then
            return
        end
        if math.max(countVisiblePetTools(), initialPetCount + purchaseCount) >= MAX_OWNED_PETS then
            purchaseStopped = true
            notify("Five-pet cap reached; market purchasing stopped.")
            return
        end

        if currentPoints() < candidate.Price then
            log("Skipping candidate; current PCoins balance is below its " .. tostring(candidate.Price) .. " price.")
            continue
        end

        attempts += 1
        if attempts > maxBuyAttemptsPerTier then
            break
        end

        log("Buying " .. candidate.TierName .. " | " .. formatIncome(candidate.Income)
            .. " | " .. tostring(candidate.Price) .. " PCoins.")

        -- This is the exact grouped-buy call from the supplied MarketGroups source.
        local buyResponse, buyError = invokeMarket(
            "buyCheapest", KIND, CURRENCY, candidate.TierValue, candidate.Key, candidate.Price
        )

        if not buyResponse then
            notify("Purchase response unclear: " .. tostring(buyError)
                .. ". Pausing purchases to avoid duplicate spending.")
            purchaseStopped = true
            return
        end

        local code = tostring(buyResponse.code or "NoCode")
        if code == "Bought" then
            purchaseCount += 1
            retryAfter[cooldownKey(candidate)] = os.clock() + cooldownSeconds
            notify("PURCHASE CONFIRMED: " .. petDisplayName(candidate) .. " | "
                .. candidate.TierName .. " | " .. formatIncome(candidate.Income)
                .. " | " .. tostring(candidate.Price) .. " PCoins.")
            sendPurchaseWebhook(candidate, "Bought")
            task.wait(0.25)
            requestEquipBest("confirmed " .. candidate.TierName .. " purchase")
            task.wait(0.55)
            return
        elseif code == "Inbox" then
            purchaseCount += 1
            notify("PURCHASE CONFIRMED IN INBOX: " .. petDisplayName(candidate) .. " | "
                .. candidate.TierName .. " | " .. formatIncome(candidate.Income)
                .. " | " .. tostring(candidate.Price) .. " PCoins.")
            sendPurchaseWebhook(candidate, "Inbox")
            notify("Auto-equip skipped because the pet is not in inventory yet; stopping to avoid inbox buildup.")
            purchaseStopped = true
            return
        elseif code == "Gone" or code == "PriceUp" then
            retryAfter[cooldownKey(candidate)] = os.clock() + cooldownSeconds
            log("Listing unavailable (" .. code .. "); cooling this group for " .. tostring(cooldownSeconds) .. "s.")
        elseif code == "Later" then
            log("Purchase request rate-limited (Later); retrying on the next market cycle.")
            return
        else
            retryAfter[cooldownKey(candidate)] = os.clock() + 2
            log("Purchase not confirmed (" .. code .. "); moving to next eligible group.")
        end
        task.wait(0.12)
    end
end

notify("Started: Cosmic first, Celestial second. Automatic market buying and Equip Best are enabled.")
if tostring(ENV.__CHOPTREE_MARKET_WEBHOOK_URL or WEBHOOK_URL) == "" then
    notify("Webhook is not configured yet. Paste your Discord webhook URL into WEBHOOK_URL to receive purchase alerts.")
end
log("Filters: 10-20 PCoins; Celestial >= 50T/s; current balance=" .. tostring(currentPoints()) .. ".")
log("Market read cadence: alternating tiers every " .. string.format("%.2f", tierRequestGap)
    .. "s; each tier about every " .. string.format("%.2f", tierRequestGap * 2) .. "s.")
log("Market source config: CallsPerSecond=" .. tostring(MarketConfig.CallsPerSecond)
    .. ", ReadEvery=" .. tostring(MarketConfig.ReadEvery)
    .. ", cache TTL=" .. tostring((MarketConfig.Index and MarketConfig.Index.Live and MarketConfig.Index.Live.CacheTTL) or "unknown") .. "s.")
log("Pet count uses PetId Tool objects in Backpack/Character, matching the MarketShop inventory scanner.")
log("No farming, egg, feeding, training, or other automation is running.")

local initialPets = initialPetCount
log("Visible pet tools=" .. tostring(initialPets) .. "/" .. tostring(MAX_OWNED_PETS)
    .. "; confirmed purchases this run=" .. tostring(purchaseCount) .. ".")

if initialPets >= MAX_OWNED_PETS then
    requestEquipBest("startup pet-cap check")
    notify("Five visible pet tools already found. Market purchasing stopped.")
    purchaseStopped = true
end

if purchaseStopped then
    log("Pet limit was already reached; not teleporting to the market.")
    return
end

if not moveNearMarket() then
    return
end

-- Keep the current best loadout equipped even when no new listing is available.
requestEquipBest("startup")

while isRunning() and not purchaseStopped do
    tryTier("Cosmic", Tiers.Cosmic)
    if purchaseStopped or not isRunning() then
        break
    end

    task.wait(tierRequestGap)
    if purchaseStopped or not isRunning() then
        break
    end

    tryTier("Celestial", Tiers.Celestial)
    if purchaseStopped or not isRunning() then
        break
    end

    task.wait(tierRequestGap)
end

if purchaseStopped then
    log("Stopped: purchase stop condition reached. Successful purchases this run=" .. tostring(purchaseCount)
        .. "; Equip Best requests sent=" .. tostring(equipRequestCount) .. ".")
elseif not isRunning() then
    log("Stopped by user or replaced by a newer script copy. Purchases this run=" .. tostring(purchaseCount) .. ".")
end
