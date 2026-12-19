--
-- AutoAnimalSalesNotifyEvent
--
-- server -> clients: shows the info popup for an automatic sale.
-- Only the husbandry and numbers are sent, the text is built on the client in its own language.
--

AutoAnimalSalesNotifyEvent = {}
local AutoAnimalSalesNotifyEvent_mt = Class(AutoAnimalSalesNotifyEvent, Event)

InitEventClass(AutoAnimalSalesNotifyEvent, "AutoAnimalSalesNotifyEvent")

function AutoAnimalSalesNotifyEvent.emptyNew()
    return Event.new(AutoAnimalSalesNotifyEvent_mt)
end

function AutoAnimalSalesNotifyEvent.new(placeable, numSold, fromPercent, toPercent, sellPrice, numLost, lostPrice)
    local self = AutoAnimalSalesNotifyEvent.emptyNew()
    self.placeable = placeable
    self.numSold = numSold
    self.fromPercent = fromPercent
    self.toPercent = toPercent
    self.sellPrice = sellPrice
    self.numLost = numLost
    self.lostPrice = lostPrice
    return self
end

function AutoAnimalSalesNotifyEvent:writeStream(streamId, connection)
    NetworkUtil.writeNodeObject(streamId, self.placeable)
    streamWriteInt32(streamId, self.numSold)
    streamWriteUInt16(streamId, self.fromPercent)
    streamWriteUInt16(streamId, self.toPercent)
    streamWriteFloat32(streamId, self.sellPrice)
    streamWriteInt32(streamId, self.numLost)
    streamWriteFloat32(streamId, self.lostPrice)
end

function AutoAnimalSalesNotifyEvent:readStream(streamId, connection)
    self.placeable = NetworkUtil.readNodeObject(streamId)
    self.numSold = streamReadInt32(streamId)
    self.fromPercent = streamReadUInt16(streamId)
    self.toPercent = streamReadUInt16(streamId)
    self.sellPrice = streamReadFloat32(streamId)
    self.numLost = streamReadInt32(streamId)
    self.lostPrice = streamReadFloat32(streamId)
    self:run(connection)
end

function AutoAnimalSalesNotifyEvent:run(connection)
    if connection:getIsServer() then
        AutoAnimalSalesNotifyEvent.showIfOwnFarm(self)
    end
end

function AutoAnimalSalesNotifyEvent.showIfOwnFarm(e)
    if g_currentMission ~= nil and AutoAnimalSales.isHusbandry(e.placeable)
        and g_currentMission:getFarmId() == e.placeable:getOwnerFarmId() then
        AutoAnimalSales.showNotification(e.placeable, e.numSold, e.fromPercent, e.toPercent, e.sellPrice, e.numLost, e.lostPrice)
    end
end

--- Server side: notify the local player (singleplayer/host) and all clients.
function AutoAnimalSalesNotifyEvent.sendToFarm(placeable, numSold, fromPercent, toPercent, sellPrice, numLost, lostPrice)
    local event = AutoAnimalSalesNotifyEvent.new(placeable, numSold, fromPercent, toPercent, sellPrice, numLost, lostPrice)
    if g_client ~= nil then
        AutoAnimalSalesNotifyEvent.showIfOwnFarm(event)
    end
    if g_server ~= nil then
        g_server:broadcastEvent(event, false)
    end
end
