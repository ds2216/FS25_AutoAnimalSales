--
-- AutoAnimalSales
--
-- Sells animals automatically after births, once the number of animals in a
-- husbandry reaches a configurable share of its capacity. Settings are per
-- husbandry. Offspring that would be lost because the husbandry is full are
-- sold as well.
--
-- All game-state changes happen on the server. Clients only show
-- notifications and edit settings (farm members of the owning farm or admins).
--
-- Settings storage:
--   placeable.aasSetting  live setting on every machine
--   savegame xml          server only, keyed by the placeable's uniqueId
--   network               initial sync via the husbandry's read/write stream,
--                         changes via AutoAnimalSalesSettingsEvent
--

AutoAnimalSales = {}
AutoAnimalSales.MOD_NAME = g_currentModName
AutoAnimalSales.MOD_DIR = g_currentModDirectory
AutoAnimalSales.SAVE_FILENAME = "autoAnimalSales.xml"
AutoAnimalSales.XML_ROOT = "autoAnimalSales"
AutoAnimalSales.SAVE_VERSION = 3
AutoAnimalSales.DEBUG = false   -- true: detailed log output (menu page, sell checks)

AutoAnimalSales.MODE_OLDEST = 1
AutoAnimalSales.MODE_YOUNGEST = 2
AutoAnimalSales.MODE_MIXED = 3
AutoAnimalSales.NUM_MODES = 3

AutoAnimalSales.DEFAULT_ENABLED = false
-- defaults for threshold and target, derived from the capacity of the husbandry
AutoAnimalSales.DEFAULT_THRESHOLD_PERCENT = 95
AutoAnimalSales.DEFAULT_TARGET_PERCENT = 85
AutoAnimalSales.DEFAULT_MODE = AutoAnimalSales.MODE_OLDEST

-- how long to wait after a period change before checking, so that pending
-- clusters (newborns) are merged
AutoAnimalSales.CHECK_DELAY_MS = 1500

source(AutoAnimalSales.MOD_DIR .. "scripts/AutoAnimalSalesSettingsEvent.lua")
source(AutoAnimalSales.MOD_DIR .. "scripts/AutoAnimalSalesNotifyEvent.lua")
source(AutoAnimalSales.MOD_DIR .. "scripts/AutoAnimalSalesFrame.lua")

AutoAnimalSales.loadedSettings = {}  -- server: [uniqueId] = setting, until the husbandry asks for it
AutoAnimalSales.pendingChecks = {}   -- [placeable] = {lost = {[subTypeIndex] = n}}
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

function AutoAnimalSales.getAnimalTypeTitle(typeIndex)
    local animalType = g_currentMission.animalSystem:getTypeByIndex(typeIndex)
    local typeName = animalType ~= nil and animalType.name or tostring(typeIndex)
    local key = "aas_type_" .. typeName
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
    return typeName
end

function AutoAnimalSales.getHusbandryName(placeable)
    local name = placeable.getName ~= nil and placeable:getName() or nil
    if name == nil or name == "" then
        name = AutoAnimalSales.getAnimalTypeTitle(placeable:getAnimalTypeIndex())
    end
    return name
end

function AutoAnimalSales.isHusbandry(placeable)
    return placeable ~= nil and placeable.spec_husbandryAnimals ~= nil and not placeable.isDeleted
end

--- All husbandries with animals, optionally only those of one farm.
function AutoAnimalSales.getHusbandries(farmId)
    local result = {}
    local placeableSystem = g_currentMission.placeableSystem
    if placeableSystem == nil or placeableSystem.placeables == nil then
        return result
    end
    for _, placeable in ipairs(placeableSystem.placeables) do
        if AutoAnimalSales.isHusbandry(placeable) and (farmId == nil or placeable:getOwnerFarmId() == farmId) then
            table.insert(result, placeable)
        end
    end
    return result
end

--- Capacity of a husbandry (0 if unknown).
function AutoAnimalSales.getCapacity(placeable)
    return placeable.getMaxNumOfAnimals ~= nil and (placeable:getMaxNumOfAnimals() or 0) or 0
end


---------------------------------------------------------------------------
-- Settings
--   threshold  number of animals at which (or above) a sale is triggered
--   target     number of animals the stock is reduced to
-- Defaults are derived from the capacity (about 95 % / 85 %).
---------------------------------------------------------------------------

function AutoAnimalSales.newDefaultSetting(capacity)
    return {
        enabled = AutoAnimalSales.DEFAULT_ENABLED,
        threshold = math.ceil(capacity * AutoAnimalSales.DEFAULT_THRESHOLD_PERCENT / 100),
        target = math.floor(capacity * AutoAnimalSales.DEFAULT_TARGET_PERCENT / 100),
        mode = AutoAnimalSales.DEFAULT_MODE
    }
end

--- Clamps the values: 1 <= threshold <= capacity, 0 <= target < threshold.
function AutoAnimalSales.sanitizeSetting(setting, capacity)
    local defaults = AutoAnimalSales.newDefaultSetting(capacity)
    local threshold = math.floor((setting.threshold or defaults.threshold) + 0.5)
    if capacity > 0 then
        threshold = math.min(threshold, capacity)
    end
    setting.threshold = math.max(1, threshold)
    setting.target = math.max(0, math.min(setting.threshold - 1, math.floor((setting.target or defaults.target) + 0.5)))
    setting.mode = math.max(1, math.min(AutoAnimalSales.NUM_MODES, setting.mode or AutoAnimalSales.DEFAULT_MODE))
    setting.enabled = setting.enabled == true
    return setting
end

function AutoAnimalSales.copySetting(setting)
    return {enabled = setting.enabled, threshold = setting.threshold, target = setting.target, mode = setting.mode}
end

function AutoAnimalSales.writeSettingToStream(streamId, setting)
    streamWriteBool(streamId, setting.enabled)
    streamWriteInt32(streamId, setting.threshold)
    streamWriteInt32(streamId, setting.target)
    streamWriteUInt8(streamId, setting.mode)
end

--- Returns the raw setting; the caller sanitizes it with the husbandry's capacity.
function AutoAnimalSales.readSettingFromStream(streamId)
    return {
        enabled = streamReadBool(streamId),
        threshold = streamReadInt32(streamId),
        target = streamReadInt32(streamId),
        mode = streamReadUInt8(streamId)
    }
end

--- Setting of a husbandry; created on first access (from savegame on the server, else defaults).
function AutoAnimalSales:getSetting(placeable)
    if placeable.aasSetting == nil then
        local capacity = AutoAnimalSales.getCapacity(placeable)
        local setting = nil
        local uniqueId = placeable.getUniqueId ~= nil and placeable:getUniqueId() or nil
        if uniqueId ~= nil and self.loadedSettings[uniqueId] ~= nil then
            setting = self.loadedSettings[uniqueId]
            self.loadedSettings[uniqueId] = nil
            if setting.isPercent then
                -- savegame from 0.4.x: values were percent of the capacity
                setting.threshold = math.ceil(capacity * setting.threshold / 100)
                setting.target = math.floor(capacity * setting.target / 100)
                setting.isPercent = nil
            end
        end
        placeable.aasSetting = AutoAnimalSales.sanitizeSetting(setting or AutoAnimalSales.newDefaultSetting(capacity), capacity)
    end
    return placeable.aasSetting
end

--- Called by the GUI on the local machine.
function AutoAnimalSales:changeSetting(placeable, key, value)
    local setting = AutoAnimalSales.copySetting(self:getSetting(placeable))
    setting[key] = value
    AutoAnimalSales.sanitizeSetting(setting, AutoAnimalSales.getCapacity(placeable))

    -- apply locally right away, the server confirms by broadcasting
    placeable.aasSetting = setting

    if g_server ~= nil then
        g_server:broadcastEvent(AutoAnimalSalesSettingsEvent.new(placeable, setting), false)
    else
        g_client:getServerConnection():sendEvent(AutoAnimalSalesSettingsEvent.new(placeable, setting))
    end
end

--- Called by the settings event.
function AutoAnimalSales:applySetting(placeable, setting)
    if not AutoAnimalSales.isHusbandry(placeable) then
        return
    end
    placeable.aasSetting = AutoAnimalSales.sanitizeSetting(setting, AutoAnimalSales.getCapacity(placeable))
    AutoAnimalSalesFrame.refreshInstance()
end

--- Local player may edit the settings of this husbandry.
function AutoAnimalSales:canEditSettings(placeable)
    if g_currentMission == nil then
        return false
    end
    if g_currentMission:getIsServer() or g_currentMission.isMasterUser == true then
        return true
    end
    return placeable ~= nil and placeable:getOwnerFarmId() == g_currentMission:getFarmId()
end

function AutoAnimalSales:getSavegameFilePath(missionInfo)
    missionInfo = missionInfo or (g_currentMission ~= nil and g_currentMission.missionInfo)
    if missionInfo == nil or missionInfo.savegameDirectory == nil then
        return nil
    end
    return missionInfo.savegameDirectory .. "/" .. AutoAnimalSales.SAVE_FILENAME
end

function AutoAnimalSales:loadSettings()
    self.loadedSettings = {}

    local path = self:getSavegameFilePath()
    if path == nil or not fileExists(path) then
        AutoAnimalSales.debug("No settings file in savegame, using defaults")
        return
    end

    local xmlFile = loadXMLFile("autoAnimalSalesXML", path)
    if xmlFile == nil or xmlFile == 0 then
        return
    end

    -- version 2 stored percent values, version 3 absolute numbers of animals
    local version = Utils.getNoNil(getXMLInt(xmlFile, AutoAnimalSales.XML_ROOT .. "#version"), 1)

    local count = 0
    local i = 0
    while version >= 2 do
        local key = string.format("%s.husbandry(%d)", AutoAnimalSales.XML_ROOT, i)
        if not hasXMLProperty(xmlFile, key) then
            break
        end
        local uniqueId = getXMLString(xmlFile, key .. "#uniqueId")
        if uniqueId ~= nil then
            self.loadedSettings[uniqueId] = {
                enabled = Utils.getNoNil(getXMLBool(xmlFile, key .. "#enabled"), AutoAnimalSales.DEFAULT_ENABLED),
                threshold = getXMLInt(xmlFile, key .. "#threshold"),
                target = getXMLInt(xmlFile, key .. "#target"),
                mode = getXMLInt(xmlFile, key .. "#mode"),
                isPercent = version < 3
            }
            count = count + 1
        end
        i = i + 1
    end

    delete(xmlFile)
    AutoAnimalSales.debug("Loaded settings for %d husbandries (save version %d)", count, version)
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

    setXMLInt(xmlFile, AutoAnimalSales.XML_ROOT .. "#version", AutoAnimalSales.SAVE_VERSION)

    local i = 0
    for _, placeable in ipairs(AutoAnimalSales.getHusbandries(nil)) do
        local uniqueId = placeable:getUniqueId()
        if uniqueId ~= nil then
            local setting = self:getSetting(placeable)
            local key = string.format("%s.husbandry(%d)", AutoAnimalSales.XML_ROOT, i)
            setXMLString(xmlFile, key .. "#uniqueId", uniqueId)
            setXMLString(xmlFile, key .. "#name", tostring(AutoAnimalSales.getHusbandryName(placeable))) -- for readability only
            setXMLBool(xmlFile, key .. "#enabled", setting.enabled)
            setXMLInt(xmlFile, key .. "#threshold", setting.threshold)
            setXMLInt(xmlFile, key .. "#target", setting.target)
            setXMLInt(xmlFile, key .. "#mode", setting.mode)
            i = i + 1
        end
    end

    saveXMLFile(xmlFile)
    delete(xmlFile)
end


---------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------

function AutoAnimalSales.installHooks()
    -- count the offspring each cluster produces while a husbandry processes its period change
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
        if not placeable.isServer or spec == nil or spec.clusterSystem == nil then
            return origOnPeriodChanged(placeable, ...)
        end

        -- A context left over here means an earlier period change raised an error (shown in the log)
        -- before its hook was removed: undo that hook, so the error does not disable the mod for good.
        local stale = AutoAnimalSales.birthContext
        if stale ~= nil then
            stale.clusterSystem.addPendingAddCluster = stale.instanceAdd
            AutoAnimalSales.birthContext = nil
        end

        local clusterSystem = spec.clusterSystem
        local ctx = {born = {}, added = {}, clusterSystem = clusterSystem,
                     instanceAdd = rawget(clusterSystem, "addPendingAddCluster")}
        AutoAnimalSales.birthContext = ctx

        -- births are added through addPendingAddCluster during the period change
        local origAdd = clusterSystem.addPendingAddCluster
        clusterSystem.addPendingAddCluster = function(cs, newCluster, ...)
            if newCluster ~= nil then
                local subTypeIndex = newCluster:getSubTypeIndex()
                ctx.added[subTypeIndex] = (ctx.added[subTypeIndex] or 0) + (newCluster.numAnimals or 0)
            end
            return origAdd(cs, newCluster, ...)
        end

        origOnPeriodChanged(placeable, ...)

        clusterSystem.addPendingAddCluster = ctx.instanceAdd
        AutoAnimalSales.birthContext = nil

        AutoAnimalSales:onHusbandryBirths(placeable, ctx)
    end

    -- initial multiplayer sync of the setting, appended to the husbandry's own stream
    local origWriteStream = PlaceableHusbandryAnimals.onWriteStream
    PlaceableHusbandryAnimals.onWriteStream = function(placeable, streamId, connection, ...)
        origWriteStream(placeable, streamId, connection, ...)
        AutoAnimalSales.writeSettingToStream(streamId, AutoAnimalSales:getSetting(placeable))
    end

    local origReadStream = PlaceableHusbandryAnimals.onReadStream
    PlaceableHusbandryAnimals.onReadStream = function(placeable, streamId, connection, ...)
        origReadStream(placeable, streamId, connection, ...)
        placeable.aasSetting = AutoAnimalSales.sanitizeSetting(AutoAnimalSales.readSettingFromStream(streamId),
            AutoAnimalSales.getCapacity(placeable))
    end
end


---------------------------------------------------------------------------
-- Births and selling (server)
---------------------------------------------------------------------------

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

    AutoAnimalSales.debug("Births in '%s' (farm %d): %d added, %d lost",
        tostring(AutoAnimalSales.getHusbandryName(placeable)), placeable:getOwnerFarmId(), numAdded, numLost)

    if not self:getSetting(placeable).enabled then
        return
    end

    local entry = self.pendingChecks[placeable]
    if entry == nil then
        entry = {lost = {}}
        self.pendingChecks[placeable] = entry
    end
    for subTypeIndex, n in pairs(lost) do
        entry.lost[subTypeIndex] = (entry.lost[subTypeIndex] or 0) + n
    end
    self.checkTimer = AutoAnimalSales.CHECK_DELAY_MS
end

function AutoAnimalSales:processPendingChecks()
    local checks = self.pendingChecks
    self.pendingChecks = {}
    for placeable, check in pairs(checks) do
        if AutoAnimalSales.isHusbandry(placeable) then
            self:checkAndSell(placeable, check.lost)
        end
    end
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

--- Checks the stock of one husbandry and sells if needed.
-- @return number of animals sold (not counting lost offspring)
function AutoAnimalSales:checkAndSell(placeable, lost)
    local setting = self:getSetting(placeable)
    if not setting.enabled then
        return 0
    end

    local clusterSystem = placeable.spec_husbandryAnimals.clusterSystem
    -- make sure newborns are merged into the clusters before counting
    clusterSystem:updateNow()

    local capacity = placeable:getMaxNumOfAnimals()
    local numAnimals = 0
    local entries = {}
    for _, cluster in ipairs(placeable:getClusters()) do
        local n = cluster:getNumAnimals()
        if n > 0 then
            numAnimals = numAnimals + n
            table.insert(entries, {cluster = cluster, age = cluster:getAge(), remaining = n, sell = 0})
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
    if numAnimals >= setting.threshold then
        numToSell = math.max(numAnimals - setting.target, 0)
    end

    local name = AutoAnimalSales.getHusbandryName(placeable)
    AutoAnimalSales.debug("Check '%s': %d/%d animals, threshold %d, target %d, sell %d, lost %d",
        tostring(name), numAnimals, capacity, setting.threshold, setting.target, numToSell, numLost)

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

        for _, entry in ipairs(entries) do
            if entry.sell > 0 then
                sellPrice = sellPrice + entry.cluster:getSellPrice() * entry.sell
                entry.cluster:changeNumAnimals(-entry.sell)
                numSold = numSold + entry.sell
            end
        end
        clusterSystem:updateNow()
    end

    local totalPrice = sellPrice + lostPrice
    local farmId = placeable:getOwnerFarmId()

    if totalPrice > 0 then
        g_currentMission:addMoney(totalPrice, farmId, MoneyType.SOLD_ANIMALS, true)
    end

    if numSold > 0 or numLost > 0 then
        AutoAnimalSales.log("'%s' (farm %d): sold %d animals for %.0f, %d lost offspring for %.0f",
            tostring(name), farmId, numSold, sellPrice, numLost, lostPrice)
        AutoAnimalSalesNotifyEvent.sendToFarm(placeable, numSold, numAnimals, numAnimals - numSold, sellPrice, numLost, lostPrice)
    end

    return numSold
end

--- Money in the style of the game's money change messages ("+ 207 €").
function AutoAnimalSales.formatMoneyChange(amount)
    local sign = amount < 0 and "- " or "+ "
    return sign .. g_i18n:formatMoney(math.abs(amount), 0, true, false)
end

--- Shows the notification on this machine (client side), styled like the game's money changes (green).
function AutoAnimalSales.showNotification(placeable, numSold, fromCount, toCount, sellPrice, numLost, lostPrice)
    local name = AutoAnimalSales.getHusbandryName(placeable)
    local notificationType = FSBaseMission.INGAME_NOTIFICATION_OK or FSBaseMission.INGAME_NOTIFICATION_INFO

    if numSold > 0 then
        local text = string.format(AutoAnimalSales.getText("aas_notify_sold"), AutoAnimalSales.formatMoneyChange(sellPrice),
            name, numSold, fromCount, toCount)
        g_currentMission:addIngameNotification(notificationType, text)
    end
    if numLost > 0 then
        local text = string.format(AutoAnimalSales.getText("aas_notify_lost"), AutoAnimalSales.formatMoneyChange(lostPrice),
            name, numLost)
        g_currentMission:addIngameNotification(notificationType, text)
    end
end


---------------------------------------------------------------------------
-- Mod event listener
---------------------------------------------------------------------------

function AutoAnimalSales:loadMap(filename)
    if g_currentMission:getIsServer() then
        self:loadSettings()
    end

    addConsoleCommand("aasStatus", "AutoAnimalSales: show stock, capacity and settings of your husbandries", "consoleStatus", self)
    addConsoleCommand("aasCheck", "AutoAnimalSales: run the sell check now for all enabled husbandries of your farm", "consoleCheck", self)
end

function AutoAnimalSales:deleteMap()
    removeConsoleCommand("aasStatus")
    removeConsoleCommand("aasCheck")
    self.loadedSettings = {}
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
    local lines = {}
    for _, placeable in ipairs(AutoAnimalSales.getHusbandries(g_currentMission:getFarmId())) do
        local s = self:getSetting(placeable)
        table.insert(lines, string.format("%s [%s]: %d/%d animals | enabled=%s threshold=%d target=%d mode=%d",
            tostring(AutoAnimalSales.getHusbandryName(placeable)), tostring(placeable:getUniqueId()),
            placeable:getNumOfAnimals(), placeable:getMaxNumOfAnimals(),
            tostring(s.enabled), s.threshold, s.target, s.mode))
    end
    if #lines == 0 then
        return "No husbandries"
    end
    return table.concat(lines, "\n")
end

function AutoAnimalSales:consoleCheck()
    if not g_currentMission:getIsServer() then
        return "Only available on the server"
    end
    local total = 0
    for _, placeable in ipairs(AutoAnimalSales.getHusbandries(g_currentMission:getFarmId())) do
        total = total + self:checkAndSell(placeable, nil)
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

addModEventListener(AutoAnimalSales)
