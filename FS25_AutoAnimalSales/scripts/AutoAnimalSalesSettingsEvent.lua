--
-- AutoAnimalSalesSettingsEvent
--
-- Transfers the setting of one husbandry.
-- client -> server: a player changed a setting (server checks permission, then broadcasts)
-- server -> client: after every change
-- The initial sync on join is part of the husbandry's own read/write stream.
--

AutoAnimalSalesSettingsEvent = {}
local AutoAnimalSalesSettingsEvent_mt = Class(AutoAnimalSalesSettingsEvent, Event)

InitEventClass(AutoAnimalSalesSettingsEvent, "AutoAnimalSalesSettingsEvent")

function AutoAnimalSalesSettingsEvent.emptyNew()
    return Event.new(AutoAnimalSalesSettingsEvent_mt)
end

function AutoAnimalSalesSettingsEvent.new(placeable, setting)
    local self = AutoAnimalSalesSettingsEvent.emptyNew()
    self.placeable = placeable
    self.setting = setting
    return self
end

function AutoAnimalSalesSettingsEvent:writeStream(streamId, connection)
    NetworkUtil.writeNodeObject(streamId, self.placeable)
    AutoAnimalSales.writeSettingToStream(streamId, self.setting)
end

function AutoAnimalSalesSettingsEvent:readStream(streamId, connection)
    self.placeable = NetworkUtil.readNodeObject(streamId)
    self.setting = AutoAnimalSales.readSettingFromStream(streamId)
    self:run(connection)
end

function AutoAnimalSalesSettingsEvent:run(connection)
    if not AutoAnimalSales.isHusbandry(self.placeable) then
        return
    end

    if not connection:getIsServer() then
        -- we are the server, a client sent a change
        if not AutoAnimalSalesSettingsEvent.mayEdit(connection, self.placeable) then
            AutoAnimalSales.log("Rejected settings change for '%s' from a client without permission",
                tostring(AutoAnimalSales.getHusbandryName(self.placeable)))
            connection:sendEvent(AutoAnimalSalesSettingsEvent.new(self.placeable, AutoAnimalSales:getSetting(self.placeable)))
            return
        end
        AutoAnimalSales:applySetting(self.placeable, self.setting)
        g_server:broadcastEvent(AutoAnimalSalesSettingsEvent.new(self.placeable, self.placeable.aasSetting), false)
    else
        -- we are a client, the server sent the current setting
        AutoAnimalSales:applySetting(self.placeable, self.setting)
    end
end

--- Admins and members of the farm owning the husbandry may edit its settings.
function AutoAnimalSalesSettingsEvent.mayEdit(connection, placeable)
    local userManager = g_currentMission.userManager
    if userManager == nil or userManager.getUserByConnection == nil then
        return true
    end
    local user = userManager:getUserByConnection(connection)
    if user == nil then
        return false
    end
    if user.getIsMasterUser ~= nil and user:getIsMasterUser() then
        return true
    end
    local farm = g_farmManager ~= nil and g_farmManager:getFarmByUserId(user:getId()) or nil
    return farm ~= nil and farm.farmId == placeable:getOwnerFarmId()
end
