--
-- AutoAnimalSalesGui
--
-- Adds a section per animal type to ESC > Settings > General by cloning
-- existing option rows of the settings frame.
--

AutoAnimalSalesGui = {}
AutoAnimalSalesGui.hooksInstalled = false
AutoAnimalSalesGui.layout = nil
AutoAnimalSalesGui.rows = {}  -- list of {option, typeName, key, kind}

AutoAnimalSalesGui.THRESHOLD_VALUES = {}
for v = 10, 100, 5 do
    table.insert(AutoAnimalSalesGui.THRESHOLD_VALUES, v)
end
AutoAnimalSalesGui.TARGET_VALUES = {}
for v = 0, 95, 5 do
    table.insert(AutoAnimalSalesGui.TARGET_VALUES, v)
end


function AutoAnimalSalesGui:install()
    if self.hooksInstalled then
        return
    end
    if InGameMenuSettingsFrame == nil or InGameMenuSettingsFrame.onFrameOpen == nil then
        AutoAnimalSales.log("Warning: InGameMenuSettingsFrame not found, no settings menu available")
        return
    end

    InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(InGameMenuSettingsFrame.onFrameOpen, function(frame)
        AutoAnimalSalesGui:onSettingsFrameOpen(frame)
    end)

    self.hooksInstalled = true
end

function AutoAnimalSalesGui:delete()
    self.layout = nil
    self.rows = {}
end

local function isMultiTextOption(element)
    return element ~= nil and element.isa ~= nil and element:isa(MultiTextOptionElement) and not element:isa(BinaryOptionElement)
end

local function isBinaryOption(element)
    return element ~= nil and element.isa ~= nil and element:isa(BinaryOptionElement)
end

--- Returns option element and title text element of an option row box.
local function getRowParts(box)
    local option, title = nil, nil
    for _, child in ipairs(box.elements) do
        if option == nil and child.isa ~= nil and child:isa(MultiTextOptionElement) then
            option = child
        elseif title == nil and child.isa ~= nil and child:isa(TextElement) then
            title = child
        end
    end
    return option, title
end

function AutoAnimalSalesGui:findTemplates(layout)
    local header, binaryBox, multiBox = nil, nil, nil
    for _, element in ipairs(layout.elements) do
        if header == nil and element.name == "sectionHeader" then
            header = element
        elseif element.elements ~= nil and element.elements[1] ~= nil then
            local first = element.elements[1]
            if binaryBox == nil and isBinaryOption(first) then
                binaryBox = element
            elseif multiBox == nil and isMultiTextOption(first) then
                multiBox = element
            end
        end
    end
    return header, binaryBox, multiBox
end

function AutoAnimalSalesGui:onSettingsFrameOpen(frame)
    local layout = frame.generalSettingsLayout
    if layout == nil then
        AutoAnimalSales.log("Warning: generalSettingsLayout not found")
        return
    end

    if self.layout ~= layout or #self.rows == 0 then
        self:createElements(frame, layout)
    end
    self:refresh()
end

function AutoAnimalSalesGui:createElements(frame, layout)
    local header, binaryBox, multiBox = self:findTemplates(layout)
    if binaryBox == nil or multiBox == nil then
        AutoAnimalSales.log("Warning: no template rows found in settings (binary=%s, multi=%s)", tostring(binaryBox ~= nil), tostring(multiBox ~= nil))
        return
    end

    self.layout = layout
    self.rows = {}

    local modeTexts = {
        AutoAnimalSales.getText("aas_mode_oldest"),
        AutoAnimalSales.getText("aas_mode_youngest"),
        AutoAnimalSales.getText("aas_mode_mixed")
    }
    local thresholdTexts, targetTexts = {}, {}
    for _, v in ipairs(AutoAnimalSalesGui.THRESHOLD_VALUES) do
        table.insert(thresholdTexts, string.format("%d %%", v))
    end
    for _, v in ipairs(AutoAnimalSalesGui.TARGET_VALUES) do
        table.insert(targetTexts, string.format("%d %%", v))
    end

    for _, t in ipairs(AutoAnimalSales.getAnimalTypes()) do
        local title = AutoAnimalSales.getAnimalTypeTitle(t.name, t.animalType)

        if header ~= nil then
            local headerElement = header:clone()
            headerElement:setText(string.format(AutoAnimalSales.getText("aas_section"), title))
            layout:addElement(headerElement)
        end

        self:addRow(layout, binaryBox, t.name, "enabled", "binary", "aas_enabled", nil)
        self:addRow(layout, multiBox, t.name, "threshold", "threshold", "aas_threshold", thresholdTexts)
        self:addRow(layout, multiBox, t.name, "target", "target", "aas_target", targetTexts)
        self:addRow(layout, multiBox, t.name, "mode", "mode", "aas_mode", modeTexts)
    end

    layout:invalidateLayout()
    if frame.settingsSlider ~= nil and frame.settingsSlider.onScrollCallback ~= nil then
        frame.settingsSlider:onScrollCallback()
    end
    AutoAnimalSales.debug("Settings menu: %d rows added", #self.rows)
end

function AutoAnimalSalesGui:addRow(layout, template, typeName, key, kind, textKey, texts)
    local box = template:clone()
    local option, title = getRowParts(box)
    if option == nil then
        box:delete()
        return
    end

    if title ~= nil then
        title:setText(AutoAnimalSales.getText(textKey))
    end
    option.toolTipText = AutoAnimalSales.getText(textKey .. "_tip")

    if kind == "binary" then
        option:setTexts({g_i18n:getText("ui_off"), g_i18n:getText("ui_on")})
    else
        option:setTexts(texts)
    end

    option.target = self
    option:setCallback("onClickCallback", "onOptionChanged")
    option.aasTypeName = typeName
    option.aasKey = key
    option.aasKind = kind

    box:reloadFocusHandling(true)
    layout:addElement(box)

    table.insert(self.rows, {option = option, typeName = typeName, key = key, kind = kind})
end

local function indexOf(list, value)
    local best, bestDiff = 1, math.huge
    for i, v in ipairs(list) do
        local diff = math.abs(v - value)
        if diff < bestDiff then
            best, bestDiff = i, diff
        end
    end
    return best
end

function AutoAnimalSalesGui:refresh()
    if self.rows == nil then
        return
    end
    local canEdit = AutoAnimalSales:canEditSettings()
    for _, row in ipairs(self.rows) do
        local setting = AutoAnimalSales:getSetting(row.typeName)
        local option = row.option
        if row.kind == "binary" then
            option:setIsChecked(setting.enabled, true, false)
        elseif row.kind == "threshold" then
            option:setState(indexOf(AutoAnimalSalesGui.THRESHOLD_VALUES, setting.threshold), false)
        elseif row.kind == "target" then
            option:setState(indexOf(AutoAnimalSalesGui.TARGET_VALUES, setting.target), false)
        elseif row.kind == "mode" then
            option:setState(setting.mode, false)
        end
        option:setDisabled(not canEdit or (row.kind ~= "binary" and not setting.enabled))
    end
end

function AutoAnimalSalesGui:onOptionChanged(state, element)
    if element == nil or element.aasTypeName == nil then
        return
    end

    local value
    if element.aasKind == "binary" then
        value = state == BinaryOptionElement.STATE_RIGHT
    elseif element.aasKind == "threshold" then
        value = AutoAnimalSalesGui.THRESHOLD_VALUES[state]
    elseif element.aasKind == "target" then
        value = AutoAnimalSalesGui.TARGET_VALUES[state]
    else
        value = state
    end

    AutoAnimalSales:changeSetting(element.aasTypeName, element.aasKey, value)
    -- target may have been corrected (must stay below threshold)
    self:refresh()
end
