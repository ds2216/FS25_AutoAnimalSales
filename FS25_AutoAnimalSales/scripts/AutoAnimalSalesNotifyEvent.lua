--
-- AutoAnimalSalesNotifyEvent
--
-- server -> clients: shows the info popup for an automatic sale.
-- Only numbers are sent, the text is built on the client in its own language.
--

AutoAnimalSalesNotifyEvent = {}
local AutoAnimalSalesNotifyEvent_mt = Class(AutoAnimalSalesNotifyEvent, Event)

InitEventClass(AutoAnimalSalesNotifyEvent, "AutoAnimalSalesNotifyEvent")

function AutoAnimalSalesNotifyEvent.emptyNew()
    return Event.new(AutoAnimalSalesNotifyEvent_mt)
end

function AutoAnimalSalesNotifyEvent.new(farmId, typeIndex, numSold, fromPercent, toPercent, sellPrice, numLost, lostPrice)
    local self = AutoAnimalSalesNotifyEvent.emptyNew()
    self.farmId = farmId
    self.typeIndex = typeIndex
    self.numSold = numSold
    self.fromPercent = fromPercent
    self.toPercent = toPercent
    self.sellPrice = sellPrice
    self.numLost = numLost
    self.lostPrice = lostPrice
    return self
end

function AutoAnimalSalesNotifyEvent:writeStream(streamId, connection)
    streamWriteUIntN(streamId, self.farmId, FarmManager.FARM_ID_SEND_NUM_BITS)
    streamWriteUInt8(streamId, self.typeIndex)
    streamWriteInt32(streamId, self.numSold)
    streamWriteUInt16(streamId, self.fromPercent)
    streamWriteUInt16(streamId, self.toPercent)
    streamWriteFloat32(streamId, self.sellPrice)
    streamWriteInt32(streamId, self.numLost)
    streamWriteFloat32(streamId, self.lostPrice)
end

function AutoAnimalSalesNotifyEvent:readStream(streamId, connection)
    self.farmId = streamReadUIntN(streamId, FarmManager.FARM_ID_SEND_NUM_BITS)
    self.typeIndex = streamReadUInt8(streamId)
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
    if g_currentMission ~= nil and g_currentMission:getFarmId() == e.farmId then
        AutoAnimalSales.showNotification(e.typeIndex, e.numSold, e.fromPercent, e.toPercent, e.sellPrice, e.numLost, e.lostPrice)
    end
end

--- Server side: notify the local player (singleplayer/host) and all clients.
function AutoAnimalSalesNotifyEvent.sendToFarm(farmId, typeIndex, numSold, fromPercent, toPercent, sellPrice, numLost, lostPrice)
    local event = AutoAnimalSalesNotifyEvent.new(farmId, typeIndex, numSold, fromPercent, toPercent, sellPrice, numLost, lostPrice)
    if g_client ~= nil then
        AutoAnimalSalesNotifyEvent.showIfOwnFarm(event)
    end
    if g_server ~= nil then
        g_server:broadcastEvent(event, false)
    end
end
