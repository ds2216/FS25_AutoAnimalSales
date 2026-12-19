--
-- AutoAnimalSales
--
-- Sells animals automatically after births, once the number of animals of one
-- animal type reaches a configurable share of the capacity of all husbandries
-- of that type owned by the farm. Offspring that would be lost because a
-- husbandry is full are sold as well.
--
-- All game-state changes happen on the server. Clients only show
-- notifications and edit settings (admin only in multiplayer).
--

AutoAnimalSales = {}
AutoAnimalSales.MOD_NAME = g_currentModName
AutoAnimalSales.MOD_DIR = g_currentModDirectory
AutoAnimalSales.SAVE_FILENAME = "autoAnimalSales.xml"
AutoAnimalSales.XML_ROOT = "autoAnimalSales"
AutoAnimalSales.DEBUG = true

AutoAnimalSales.MODE_OLDEST = 1
AutoAnimalSales.MODE_YOUNGEST = 2
AutoAnimalSales.MODE_MIXED = 3
AutoAnimalSales.NUM_MODES = 3

AutoAnimalSales.DEFAULT_ENABLED = false
AutoAnimalSales.DEFAULT_THRESHOLD = 95
AutoAnimalSales.DEFAULT_TARGET = 85
AutoAnimalSales.DEFAULT_MODE = AutoAnimalSales.MODE_OLDEST

-- how long to wait after a period change before checking, so that all
-- husbandries have processed their births and pending clusters are merged
AutoAnimalSales.CHECK_DELAY_MS = 1500

source(AutoAnimalSales.MOD_DIR .. "scripts/AutoAnimalSalesSettingsEvent.lua")
source(AutoAnimalSales.MOD_DIR .. "scripts/AutoAnimalSalesNotifyEvent.lua")
source(AutoAnimalSales.MOD_DIR .. "scripts/AutoAnimalSalesFrame.lua")

AutoAnimalSales.settings = {}        -- [typeName] = {enabled, threshold, target, mode}
AutoAnimalSales.pendingChecks = {}   -- [key] = {farmId, typeIndex, lost = {[subTypeIndex] = n}}
AutoAnimalSales.checkTimer = nil
AutoAnimalSales.birthContext = nil


---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

function AutoAnimalSales.log(fmt, ...)
    print(string.format("[AutoAnimalSales] " .. fmt, ...))
end

function AutoAnimalSales.debug(fmt, ...)
    if AutoAnimalSales.DEBUG then
        AutoAnimalSales.log(fmt, ...)
    end
end

function AutoAnimalSales.getText(key)
    if g_i18n:hasText(key, AutoAnimalSales.MOD_NAME) then
        return g_i18n:getText(key, AutoAnimalSales.MOD_NAME)
    end
    if g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return key
end

--- List of animal types as {index, name}
function AutoAnimalSales.getAnimalTypes()
    local types = {}
    local animalSystem = g_currentMission ~= nil and g_currentMission.animalSystem or nil
    if animalSystem == nil then
        return types
    end

    local index = 1
    while true do
        local animalType = animalSystem:getTypeByIndex(index)
        if animalType == nil then
            break
        end
        table.insert(types, {index = animalType.typeIndex or index, name = animalType.name, animalType = animalType})
        index = index + 1
    end

    return types
end

function AutoAnimalSales.getAnimalTypeTitle(typeName, animalType)
    local key = "aas_type_" .. tostring(typeName)
    local text = AutoAnimalSales.getText(key)
    if text ~= key then
        return text
    end
    if animalType ~= nil then
        if animalType.groupTitle ~= nil and animalType.groupTitle ~= "" then
            return animalType.groupTitle
        end
        if animalType.title ~= nil and animalType.title ~= "" then
            return animalType.title
        end
    end
    return tostring(typeName)
end

function AutoAnimalSales.getTypeNameByIndex(typeIndex)
    local animalType = g_currentMission.animalSystem:getTypeByIndex(typeIndex)
    return animalType ~= nil and animalType.name or nil
end


---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------

function AutoAnimalSales.newDefaultSetting()
    return {
        enabled = AutoAnimalSales.DEFAULT_ENABLED,
        threshold = AutoAnimalSales.DEFAULT_THRESHOLD,
        target = AutoAnimalSales.DEFAULT_TARGET,
        mode = AutoAnimalSales.DEFAULT_MODE
    }
end

function AutoAnimalSales.sanitizeSetting(setting)
    setting.threshold = math.max(5, math.min(100, math.floor((setting.threshold or AutoAnimalSales.DEFAULT_THRESHOLD) + 0.5)))
    setting.target = math.max(0, math.min(setting.threshold - 5, math.floor((setting.target or AutoAnimalSales.DEFAULT_TARGET) + 0.5)))
    setting.mode = math.max(1, math.min(AutoAnimalSales.NUM_MODES, setting.mode or AutoAnimalSales.DEFAULT_MODE))
    setting.enabled = setting.enabled == true
    return setting
end

function AutoAnimalSales:getSetting(typeName)
    local setting = self.settings[typeName]
    if setting == nil then
        setting = AutoAnimalSales.newDefaultSetting()
        self.settings[typeName] = setting
    end
    return setting
end

--- Called by the GUI on the local machine.
function AutoAnimalSales:changeSetting(typeName, key, value)
    local setting = self:getSetting(typeName)
    setting[key] = value
    AutoAnimalSales.sanitizeSetting(setting)

    if g_server ~= nil then
        -- server / singleplayer: apply and tell all clients
        g_server:broadcastEvent(AutoAnimalSalesSettingsEvent.new(self.settings), false)
    else
        g_client:getServerConnection():sendEvent(AutoAnimalSalesSettingsEvent.new(self.settings))
    end
end

--- Called by the settings event.
function AutoAnimalSales:applySettings(settings)
    for typeName, setting in pairs(settings) do
        self.settings[typeName] = AutoAnimalSales.sanitizeSetting(setting)
    end
    AutoAnimalSalesFrame.refreshInstance()
end

function AutoAnimalSales:canEditSettings()
    if g_currentMission == nil then
        return false
    end
    if g_currentMission:getIsServer() then
        return true
    end
    return g_currentMission.isMasterUser == true
end

function AutoAnimalSales:getSavegameFilePath(missionInfo)
    missionInfo = missionInfo or (g_currentMission ~= nil and g_currentMission.missionInfo)
    if missionInfo == nil or missionInfo.savegameDirectory == nil then
        return nil
    end
    return missionInfo.savegameDirectory .. "/" .. AutoAnimalSales.SAVE_FILENAME
end

function AutoAnimalSales:loadSettings()
    local path = self:getSavegameFilePath()
    if path == nil or not fileExists(path) then
        AutoAnimalSales.debug("No settings file in savegame, using defaults")
        return
    end

    local xmlFile = loadXMLFile("autoAnimalSalesXML", path)
    if xmlFile == nil or xmlFile == 0 then
        return
    end

    local i = 0
    while true do
        local key = string.format("%s.animalType(%d)", AutoAnimalSales.XML_ROOT, i)
        local typeName = getXMLString(xmlFile, key .. "#name")
        if typeName == nil then
            break
        end
        local setting = AutoAnimalSales.newDefaultSetting()
        setting.enabled = Utils.getNoNil(getXMLBool(xmlFile, key .. "#enabled"), setting.enabled)
        setting.threshold = Utils.getNoNil(getXMLInt(xmlFile, key .. "#threshold"), setting.threshold)
        setting.target = Utils.getNoNil(getXMLInt(xmlFile, key .. "#target"), setting.target)
        setting.mode = Utils.getNoNil(getXMLInt(xmlFile, key .. "#mode"), setting.mode)
        self.settings[typeName] = AutoAnimalSales.sanitizeSetting(setting)
        i = i + 1
    end

    delete(xmlFile)
    AutoAnimalSales.debug("Loaded settings for %d animal types", i)
end

function AutoAnimalSales:saveSettings(missionInfo)
    local path = self:getSavegameFilePath(missionInfo)
    if path == nil then
        return
    end

    local xmlFile = createXMLFile("autoAnimalSalesXML", path, AutoAnimalSales.XML_ROOT)
    if xmlFile == nil or xmlFile == 0 then
        return
    end

    setXMLInt(xmlFile, AutoAnimalSales.XML_ROOT .. "#version", 1)

    local typeNames = {}
    for typeName, _ in pairs(self.settings) do
        table.insert(typeNames, typeName)
    end
    table.sort(typeNames)

    for i, typeName in ipairs(typeNames) do
        local setting = self.settings[typeName]
        local key = string.format("%s.animalType(%d)", AutoAnimalSales.XML_ROOT, i - 1)
        setXMLString(xmlFile, key .. "#name", typeName)
        setXMLBool(xmlFile, key .. "#enabled", setting.enabled)
        setXMLInt(xmlFile, key .. "#threshold", setting.threshold)
        setXMLInt(xmlFile, key .. "#target", setting.target)
        setXMLInt(xmlFile, key .. "#mode", setting.mode)
    end

    saveXMLFile(xmlFile)
    delete(xmlFile)
end


---------------------------------------------------------------------------
-- Birth detection (server)
---------------------------------------------------------------------------

--- Counts the offspring each cluster produces while a husbandry processes its period change.
function AutoAnimalSales.installHooks()
    if AnimalCluster ~= nil and AnimalCluster.updateReproduction ~= nil then
        local origUpdateReproduction = AnimalCluster.updateReproduction
        AnimalCluster.updateReproduction = function(cluster, ...)
            local numNew = origUpdateReproduction(cluster, ...)
            local ctx = AutoAnimalSales.birthContext
            if ctx ~= nil and type(numNew) == "number" and numNew > 0 then
                local subTypeIndex = cluster:getSubTypeIndex()
                ctx.born[subTypeIndex] = (ctx.born[subTypeIndex] or 0) + numNew
            end
            return numNew
        end
    else
        AutoAnimalSales.log("Warning: AnimalCluster.updateReproduction not found, lost offspring cannot be detected")
    end

    local origOnPeriodChanged = PlaceableHusbandryAnimals.onPeriodChanged
    PlaceableHusbandryAnimals.onPeriodChanged = function(placeable, ...)
        local spec = placeable.spec_husbandryAnimals
        if not placeable.isServer or spec == nil or spec.clusterSystem == nil or AutoAnimalSales.birthContext ~= nil then
            return origOnPeriodChanged(placeable, ...)
        end

        local clusterSystem = spec.clusterSystem
        local ctx = {born = {}, added = {}}
        AutoAnimalSales.birthContext = ctx

        -- births are added through addPendingAddCluster during the period change
        local instanceAdd = rawget(clusterSystem, "addPendingAddCluster")
        local origAdd = clusterSystem.addPendingAddCluster
        clusterSystem.addPendingAddCluster = function(cs, newCluster, ...)
            if newCluster ~= nil then
                local subTypeIndex = newCluster:getSubTypeIndex()
                ctx.added[subTypeIndex] = (ctx.added[subTypeIndex] or 0) + (newCluster.numAnimals or 0)
            end
            return origAdd(cs, newCluster, ...)
        end

        local ok, err = pcall(origOnPeriodChanged, placeable, ...)

        clusterSystem.addPendingAddCluster = instanceAdd
        AutoAnimalSales.birthContext = nil

        if not ok then
            error(err)
        end

        AutoAnimalSales:onHusbandryBirths(placeable, ctx)
    end
end

function AutoAnimalSales:onHusbandryBirths(placeable, ctx)
    local numAdded = 0
    for _, n in pairs(ctx.added) do
        numAdded = numAdded + n
    end

    local lost = {}
    local numLost = 0
    for subTypeIndex, numBorn in pairs(ctx.born) do
        local n = numBorn - (ctx.added[subTypeIndex] or 0)
        if n > 0 then
            lost[subTypeIndex] = n
            numLost = numLost + n
        end
    end

    if numAdded == 0 and numLost == 0 then
        return
    end

    local typeIndex = placeable:getAnimalTypeIndex()
    local typeName = AutoAnimalSales.getTypeNameByIndex(typeIndex)
    local farmId = placeable:getOwnerFarmId()

    AutoAnimalSales.debug("Births in '%s' (farm %d, %s): %d added, %d lost", tostring(placeable:getName()), farmId, tostring(typeName), numAdded, numLost)

    if typeName == nil or not self:getSetting(typeName).enabled then
        return
    end

    self:queueCheck(farmId, typeIndex, lost)
end

function AutoAnimalSales:queueCheck(farmId, typeIndex, lost)
    local key = string.format("%d_%d", farmId, typeIndex)
    local entry = self.pendingChecks[key]
    if entry == nil then
        entry = {farmId = farmId, typeIndex = typeIndex, lost = {}}
        self.pendingChecks[key] = entry
    end
    if lost ~= nil then
        for subTypeIndex, n in pairs(lost) do
            entry.lost[subTypeIndex] = (entry.lost[subTypeIndex] or 0) + n
        end
    end
    self.checkTimer = AutoAnimalSales.CHECK_DELAY_MS
end


---------------------------------------------------------------------------
-- Selling (server)
---------------------------------------------------------------------------

function AutoAnimalSales.getHusbandries(farmId, typeIndex)
    local result = {}
    local placeableSystem = g_currentMission.placeableSystem
    if placeableSystem == nil or placeableSystem.placeables == nil then
        return result
    end
    for _, placeable in ipairs(placeableSystem.placeables) do
        if placeable.spec_husbandryAnimals ~= nil
            and placeable:getOwnerFarmId() == farmId
            and placeable:getAnimalTypeIndex() == typeIndex then
            table.insert(result, placeable)
        end
    end
    return result
end

--- Smallest number of animals at which a sale is triggered (stock >= threshold % of capacity).
function AutoAnimalSales.getThresholdCount(capacity, threshold)
    return math.ceil(capacity * threshold / 100)
end

--- Number of animals the stock is reduced to.
function AutoAnimalSales.getTargetCount(capacity, target)
    return math.floor(capacity * target / 100)
end

--- @return numAnimals, capacity, numHusbandries of one animal type of a farm
function AutoAnimalSales.getStock(farmId, typeIndex)
    local capacity, numAnimals = 0, 0
    local husbandries = AutoAnimalSales.getHusbandries(farmId, typeIndex)
    for _, h in ipairs(husbandries) do
        capacity = capacity + h:getMaxNumOfAnimals()
        numAnimals = numAnimals + h:getNumOfAnimals()
    end
    return numAnimals, capacity, #husbandries
end

function AutoAnimalSales.getNewbornSellPrice(subTypeIndex)
    local cluster = g_currentMission.animalSystem:createClusterFromSubTypeIndex(subTypeIndex)
    if cluster == nil then
        return 0
    end
    cluster.numAnimals = 1
    cluster.age = 0
    return cluster:getSellPrice() or 0
end

function AutoAnimalSales:processPendingChecks()
    local checks = self.pendingChecks
    self.pendingChecks = {}
    for _, check in pairs(checks) do
        self:checkAndSell(check.farmId, check.typeIndex, check.lost)
    end
end

--- Checks the stock of one animal type of one farm and sells if needed.
-- @return number of animals sold (not counting lost offspring)
function AutoAnimalSales:checkAndSell(farmId, typeIndex, lost)
    local typeName = AutoAnimalSales.getTypeNameByIndex(typeIndex)
    if typeName == nil then
        return 0
    end
    local setting = self:getSetting(typeName)
    if not setting.enabled then
        return 0
    end

    local husbandries = AutoAnimalSales.getHusbandries(farmId, typeIndex)

    -- make sure newborns are merged into the clusters before counting
    for _, husbandry in ipairs(husbandries) do
        husbandry.spec_husbandryAnimals.clusterSystem:updateNow()
    end

    local capacity = 0
    local numAnimals = 0
    local entries = {}
    for _, husbandry in ipairs(husbandries) do
        capacity = capacity + husbandry:getMaxNumOfAnimals()
        for _, cluster in ipairs(husbandry:getClusters()) do
            local n = cluster:getNumAnimals()
            if n > 0 then
                numAnimals = numAnimals + n
                table.insert(entries, {husbandry = husbandry, cluster = cluster, age = cluster:getAge(), remaining = n, sell = 0})
            end
        end
    end

    -- 1) offspring that found no place
    local lostPrice = 0
    local numLost = 0
    if lost ~= nil then
        for subTypeIndex, n in pairs(lost) do
            lostPrice = lostPrice + n * AutoAnimalSales.getNewbornSellPrice(subTypeIndex)
            numLost = numLost + n
        end
    end

    -- 2) reduce stock to target
    local numToSell = 0
    local fromPercent = 0
    if capacity > 0 then
        fromPercent = math.floor(numAnimals * 100 / capacity + 0.5)
        if numAnimals >= AutoAnimalSales.getThresholdCount(capacity, setting.threshold) then
            local targetNum = AutoAnimalSales.getTargetCount(capacity, setting.target)
            numToSell = math.max(numAnimals - targetNum, 0)
        end
    end

    AutoAnimalSales.debug("Check %s farm %d: %d/%d animals (%d %%), threshold %d %%, target %d %%, sell %d, lost %d",
        typeName, farmId, numAnimals, capacity, fromPercent, setting.threshold, setting.target, numToSell, numLost)

    local sellPrice = 0
    local numSold = 0
    if numToSell > 0 then
        table.sort(entries, function(a, b) return a.age > b.age end) -- oldest first

        local function take(count, fromOldest)
            local first, last, step = 1, #entries, 1
            if not fromOldest then
                first, last, step = #entries, 1, -1
            end
            for i = first, last, step do
                if count <= 0 then
                    break
                end
                local entry = entries[i]
                local k = math.min(count, entry.remaining)
                entry.remaining = entry.remaining - k
                entry.sell = entry.sell + k
                count = count - k
            end
        end

        if setting.mode == AutoAnimalSales.MODE_OLDEST then
            take(numToSell, true)
        elseif setting.mode == AutoAnimalSales.MODE_YOUNGEST then
            take(numToSell, false)
        else
            local numOldest = math.ceil(numToSell / 2)
            take(numOldest, true)
            take(numToSell - numOldest, false)
        end

        local touched = {}
        for _, entry in ipairs(entries) do
            if entry.sell > 0 then
                sellPrice = sellPrice + entry.cluster:getSellPrice() * entry.sell
                entry.cluster:changeNumAnimals(-entry.sell)
                numSold = numSold + entry.sell
                touched[entry.husbandry] = true
            end
        end
        for husbandry, _ in pairs(touched) do
            husbandry.spec_husbandryAnimals.clusterSystem:updateNow()
        end
    end

    local toPercent = capacity > 0 and math.floor((numAnimals - numSold) * 100 / capacity + 0.5) or 0
    local totalPrice = sellPrice + lostPrice

    if totalPrice > 0 then
        g_currentMission:addMoney(totalPrice, farmId, MoneyType.SOLD_ANIMALS, true)
    end

    if numSold > 0 or numLost > 0 then
        AutoAnimalSales.log("%s farm %d: sold %d animals for %.0f, %d lost offspring for %.0f",
            typeName, farmId, numSold, sellPrice, numLost, lostPrice)
        AutoAnimalSalesNotifyEvent.sendToFarm(farmId, typeIndex, numSold, fromPercent, toPercent, sellPrice, numLost, lostPrice)
    end

    return numSold
end

--- Shows the notification on this machine (client side).
function AutoAnimalSales.showNotification(typeIndex, numSold, fromPercent, toPercent, sellPrice, numLost, lostPrice)
    local typeName = AutoAnimalSales.getTypeNameByIndex(typeIndex)
    local animalType = g_currentMission.animalSystem:getTypeByIndex(typeIndex)
    local title = AutoAnimalSales.getAnimalTypeTitle(typeName, animalType)

    if numSold > 0 then
        local text = string.format(AutoAnimalSales.getText("aas_notify_sold"), title, numSold, fromPercent, toPercent,
            g_i18n:formatMoney(sellPrice, 0, true, true))
        g_currentMission:addIngameNotification(FSBaseMission.INGAME_NOTIFICATION_INFO, text)
    end
    if numLost > 0 then
        local text = string.format(AutoAnimalSales.getText("aas_notify_lost"), title, numLost,
            g_i18n:formatMoney(lostPrice, 0, true, true))
        g_currentMission:addIngameNotification(FSBaseMission.INGAME_NOTIFICATION_INFO, text)
    end
end


---------------------------------------------------------------------------
-- Mod event listener
---------------------------------------------------------------------------

function AutoAnimalSales:loadMap(filename)
    if g_currentMission:getIsServer() then
        self:loadSettings()
    end
    -- make sure every animal type has an entry
    for _, t in ipairs(AutoAnimalSales.getAnimalTypes()) do
        self:getSetting(t.name)
    end

    addConsoleCommand("aasStatus", "AutoAnimalSales: show stock and capacity per animal type", "consoleStatus", self)
    addConsoleCommand("aasCheck", "AutoAnimalSales: run the sell check now for all enabled animal types", "consoleCheck", self)
end

function AutoAnimalSales:deleteMap()
    removeConsoleCommand("aasStatus")
    removeConsoleCommand("aasCheck")
    self.settings = {}
    self.pendingChecks = {}
    self.checkTimer = nil
end

function AutoAnimalSales:update(dt)
    if self.checkTimer ~= nil then
        self.checkTimer = self.checkTimer - dt
        if self.checkTimer <= 0 then
            self.checkTimer = nil
            self:processPendingChecks()
        end
    end
end

function AutoAnimalSales:consoleStatus()
    local farmId = g_currentMission:getFarmId()
    local lines = {}
    for _, t in ipairs(AutoAnimalSales.getAnimalTypes()) do
        local numAnimals, capacity, numHusbandries = AutoAnimalSales.getStock(farmId, t.index)
        local s = self:getSetting(t.name)
        table.insert(lines, string.format("%-8s %d husbandries, %d/%d animals | enabled=%s threshold=%d%% target=%d%% mode=%d",
            t.name, numHusbandries, numAnimals, capacity, tostring(s.enabled), s.threshold, s.target, s.mode))
    end
    return table.concat(lines, "\n")
end

function AutoAnimalSales:consoleCheck()
    if not g_currentMission:getIsServer() then
        return "Only available on the server"
    end
    local farmId = g_currentMission:getFarmId()
    local total = 0
    for _, t in ipairs(AutoAnimalSales.getAnimalTypes()) do
        total = total + self:checkAndSell(farmId, t.index, nil)
    end
    return string.format("Sold %d animals", total)
end


---------------------------------------------------------------------------
-- Init
---------------------------------------------------------------------------

AutoAnimalSales.installHooks()

Mission00.loadMission00Finished = Utils.appendedFunction(Mission00.loadMission00Finished, function()
    AutoAnimalSalesFrame.setup()
end)

FSCareerMissionInfo.saveToXMLFile = Utils.appendedFunction(FSCareerMissionInfo.saveToXMLFile, function(missionInfo)
    if g_currentMission ~= nil and g_currentMission:getIsServer() then
        AutoAnimalSales:saveSettings(missionInfo)
    end
end)

FSBaseMission.sendInitialClientState = Utils.appendedFunction(FSBaseMission.sendInitialClientState, function(mission, connection, user, farm)
    connection:sendEvent(AutoAnimalSalesSettingsEvent.new(AutoAnimalSales.settings))
end)

addModEventListener(AutoAnimalSales)
