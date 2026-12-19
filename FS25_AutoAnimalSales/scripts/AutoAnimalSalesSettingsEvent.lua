--
-- AutoAnimalSalesSettingsEvent
--
-- Transfers the complete settings table.
-- client -> server: an admin changed a setting (server checks permission, then broadcasts)
-- server -> client: initial sync on join and after every change
--

AutoAnimalSalesSettingsEvent = {}
local AutoAnimalSalesSettingsEvent_mt = Class(AutoAnimalSalesSettingsEvent, Event)

InitEventClass(AutoAnimalSalesSettingsEvent, "AutoAnimalSalesSettingsEvent")

function AutoAnimalSalesSettingsEvent.emptyNew()
    return Event.new(AutoAnimalSalesSettingsEvent_mt)
end

function AutoAnimalSalesSettingsEvent.new(settings)
    local self = AutoAnimalSalesSettingsEvent.emptyNew()
    self.settings = settings
    return self
end

function AutoAnimalSalesSettingsEvent:writeStream(streamId, connection)
    local typeNames = {}
    for typeName, _ in pairs(self.settings) do
        table.insert(typeNames, typeName)
    end
    streamWriteUInt8(streamId, #typeNames)
    for _, typeName in ipairs(typeNames) do
        local setting = self.settings[typeName]
        streamWriteString(streamId, typeName)
        streamWriteBool(streamId, setting.enabled)
        streamWriteUInt8(streamId, setting.threshold)
        streamWriteUInt8(streamId, setting.target)
        streamWriteUInt8(streamId, setting.mode)
    end
end

function AutoAnimalSalesSettingsEvent:readStream(streamId, connection)
    self.settings = {}
    local count = streamReadUInt8(streamId)
    for _ = 1, count do
        local typeName = streamReadString(streamId)
        self.settings[typeName] = {
            enabled = streamReadBool(streamId),
            threshold = streamReadUInt8(streamId),
            target = streamReadUInt8(streamId),
            mode = streamReadUInt8(streamId)
        }
    end
    self:run(connection)
end

function AutoAnimalSalesSettingsEvent:run(connection)
    if not connection:getIsServer() then
        -- we are the server, a client sent a change
        if not AutoAnimalSalesSettingsEvent.isAdminConnection(connection) then
            AutoAnimalSales.log("Rejected settings change from non-admin client")
            connection:sendEvent(AutoAnimalSalesSettingsEvent.new(AutoAnimalSales.settings))
            return
        end
        AutoAnimalSales:applySettings(self.settings)
        g_server:broadcastEvent(AutoAnimalSalesSettingsEvent.new(AutoAnimalSales.settings), false)
    else
        -- we are a client, the server sent the current settings
        AutoAnimalSales:applySettings(self.settings)
    end
end

function AutoAnimalSalesSettingsEvent.isAdminConnection(connection)
    local userManager = g_currentMission.userManager
    if userManager == nil or userManager.getUserByConnection == nil then
        return true
    end
    local user = userManager:getUserByConnection(connection)
    if user == nil then
        return false
    end
    if user.getIsMasterUser ~= nil then
        return user:getIsMasterUser()
    end
    return true
end
