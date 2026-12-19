--
-- AutoAnimalSalesFrame
--
-- Own page in the in-game menu (ESC), placed directly after the animals page.
-- Registered through the public TabbedMenu page API (registerPage/addPageTab).
-- One section per husbandry of the own farm with stock info and the four sale settings.
--

AutoAnimalSalesFrame = {}
AutoAnimalSalesFrame.PAGE_NAME = "pageAutoAnimalSales"
AutoAnimalSalesFrame.ICON_FILENAME = "menuIcon_autoAnimalSales.dds"
AutoAnimalSalesFrame.ICON_SIZE = 128

AutoAnimalSalesFrame.THRESHOLD_VALUES = {}
for v = 10, 100, 5 do
    table.insert(AutoAnimalSalesFrame.THRESHOLD_VALUES, v)
end
AutoAnimalSalesFrame.TARGET_VALUES = {}
for v = 0, 95, 5 do
    table.insert(AutoAnimalSalesFrame.TARGET_VALUES, v)
end

local AutoAnimalSalesFrame_mt = Class(AutoAnimalSalesFrame, TabbedMenuFrameElement)

AutoAnimalSalesFrame.instance = nil


function AutoAnimalSalesFrame.new()
    local self = TabbedMenuFrameElement.new(nil, AutoAnimalSalesFrame_mt)
    self.rows = {}           -- {option, absolute, placeable, kind}
    self.sectionHeaders = {} -- {element, placeable, title}
    self.elementsCreated = false
    return self
end

--- Loads the GUI and adds the page to the in-game menu. Called once per mission.
function AutoAnimalSalesFrame.setup()
    local inGameMenu = g_gui.screenControllers[InGameMenu]
    if inGameMenu == nil then
        AutoAnimalSales.log("Warning: InGameMenu not found, no menu page available")
        return
    end

    local pageName = AutoAnimalSalesFrame.PAGE_NAME
    if inGameMenu[pageName] ~= nil then
        AutoAnimalSalesFrame.instance = inGameMenu[pageName]
        AutoAnimalSalesFrame.instance:resetElements()
        return
    end

    local frame = AutoAnimalSalesFrame.new()
    g_gui:loadGui(AutoAnimalSales.MOD_DIR .. "gui/AutoAnimalSalesFrame.xml", "AutoAnimalSalesFrame", frame, true)

    -- position: directly after the animals page, otherwise at the end
    local position = #inGameMenu.pageFrames + 1
    for i, page in ipairs(inGameMenu.pageFrames) do
        if page == inGameMenu.pageAnimals then
            position = i + 1
            break
        end
    end

    inGameMenu.controlIDs[pageName] = nil
    inGameMenu[pageName] = frame
    inGameMenu.pagingElement:addElement(frame)
    inGameMenu:exposeControlsAsFields(pageName)

    -- move the new paging element and page entry to the wanted position
    local elements = inGameMenu.pagingElement.elements
    for i = 1, #elements do
        if elements[i] == frame then
            table.remove(elements, i)
            table.insert(elements, position, frame)
            break
        end
    end
    local pages = inGameMenu.pagingElement.pages
    for i = 1, #pages do
        if pages[i].element == frame then
            local entry = table.remove(pages, i)
            table.insert(pages, position, entry)
            break
        end
    end
    inGameMenu.pagingElement:updateAbsolutePosition()
    inGameMenu.pagingElement:updatePageMapping()

    inGameMenu:registerPage(frame, position, function()
        return g_currentMission ~= nil and g_currentMission:getFarmId() ~= FarmManager.SPECTATOR_FARM_ID
    end)

    local size = AutoAnimalSalesFrame.ICON_SIZE
    local iconFilename = Utils.getFilename(AutoAnimalSalesFrame.ICON_FILENAME, AutoAnimalSales.MOD_DIR)
    inGameMenu:addPageTab(frame, iconFilename, GuiUtils.getUVs({0, 0, size, size}, {size, size}))
    inGameMenu:rebuildTabList()

    frame:initialize()
    AutoAnimalSalesFrame.instance = frame
    AutoAnimalSales.debug("Menu page added at position %d", position)
end

function AutoAnimalSalesFrame:initialize()
    for _, prefab in ipairs({self.sectionHeaderPrefab, self.binaryPrefab, self.multiPrefab}) do
        prefab:unlinkElement()
        FocusManager:removeElement(prefab)
    end

    if self.headerIcon ~= nil then
        if self.headerIcon.overlay ~= nil then
            self.headerIcon.overlay.sliceId = nil -- profile uses a game icon slice, replace with our own file
        end
        self.headerIcon:setImageFilename(Utils.getFilename(AutoAnimalSalesFrame.ICON_FILENAME, AutoAnimalSales.MOD_DIR))
        self.headerIcon:setImageUVs(nil, unpack(GuiUtils.getUVs({0, 0, AutoAnimalSalesFrame.ICON_SIZE, AutoAnimalSalesFrame.ICON_SIZE},
            {AutoAnimalSalesFrame.ICON_SIZE, AutoAnimalSalesFrame.ICON_SIZE})))
    end
end

--- Must never fail: an error here aborts the game's cleanup when leaving a savegame (black screen).
-- The game also deletes clones of this frame which have no prefab fields.
function AutoAnimalSalesFrame:delete()
    for _, name in ipairs({"sectionHeaderPrefab", "binaryPrefab", "multiPrefab"}) do
        local prefab = self[name]
        if prefab ~= nil then
            self[name] = nil
            -- prefabs are unlinked in initialize(), so the frame does not delete them itself
            if prefab.parent == nil then
                prefab:delete()
            end
        end
    end
    if AutoAnimalSalesFrame.instance == self then
        AutoAnimalSalesFrame.instance = nil
    end
    self.rows = {}
    self.sectionHeaders = {}
    AutoAnimalSalesFrame:superClass().delete(self)
end

--- Removes the generated rows (new mission may have other animal types).
function AutoAnimalSalesFrame:resetElements()
    for _, element in ipairs(self.settingsLayout.elements) do
        FocusManager:removeElement(element)
    end
    while #self.settingsLayout.elements > 0 do
        self.settingsLayout.elements[1]:delete()
    end
    self.rows = {}
    self.sectionHeaders = {}
    self.elementsCreated = false
end

function AutoAnimalSalesFrame:onFrameOpen()
    AutoAnimalSalesFrame:superClass().onFrameOpen(self)

    -- rebuild on every open: husbandries may have been bought or sold meanwhile
    self:resetElements()
    self:createElements()
    self:refresh()

    if self.settingsSlider ~= nil then
        self.settingsSlider:setDataElement(self.settingsLayout)
    end
    FocusManager:setFocus(self.settingsLayout)
end


---------------------------------------------------------------------------
-- Element creation
---------------------------------------------------------------------------

local function getRowParts(box)
    return box:getDescendantByName("option"), box:getDescendantByName("title"), box:getDescendantByName("tooltip"),
        box:getDescendantByName("absolute")
end

function AutoAnimalSalesFrame:createElements()
    local texts = {
        binary = {g_i18n:getText("ui_off"), g_i18n:getText("ui_on")},
        threshold = {},
        target = {},
        mode = {
            AutoAnimalSales.getText("aas_mode_oldest"),
            AutoAnimalSales.getText("aas_mode_youngest"),
            AutoAnimalSales.getText("aas_mode_mixed")
        }
    }
    for _, v in ipairs(AutoAnimalSalesFrame.THRESHOLD_VALUES) do
        table.insert(texts.threshold, string.format("%d %%", v))
    end
    for _, v in ipairs(AutoAnimalSalesFrame.TARGET_VALUES) do
        table.insert(texts.target, string.format("%d %%", v))
    end

    -- husbandries of the own farm, sorted by animal type and name
    local husbandries = AutoAnimalSales.getHusbandries(g_currentMission:getFarmId())
    local entries = {}
    for _, placeable in ipairs(husbandries) do
        table.insert(entries, {placeable = placeable, typeIndex = placeable:getAnimalTypeIndex(),
            name = tostring(AutoAnimalSales.getHusbandryName(placeable))})
    end
    table.sort(entries, function(a, b)
        if a.typeIndex ~= b.typeIndex then
            return a.typeIndex < b.typeIndex
        end
        return a.name < b.name
    end)

    -- number husbandries with identical names
    local nameCount, nameIndex = {}, {}
    for _, e in ipairs(entries) do
        nameCount[e.name] = (nameCount[e.name] or 0) + 1
    end
    for _, e in ipairs(entries) do
        if nameCount[e.name] > 1 then
            nameIndex[e.name] = (nameIndex[e.name] or 0) + 1
            e.title = string.format("%s (%d)", e.name, nameIndex[e.name])
        else
            e.title = e.name
        end
    end

    for _, e in ipairs(entries) do
        self:addSection(e.placeable, e.title, texts)
    end

    if #self.sectionHeaders == 0 then
        local header = self.sectionHeaderPrefab:clone(self.settingsLayout)
        header:setText(AutoAnimalSales.getText("aas_noHusbandries"))
    end

    self.settingsLayout:invalidateLayout()
    self.elementsCreated = true
    AutoAnimalSales.debug("Menu page: %d husbandries, %d rows", #self.sectionHeaders, #self.rows)
end

function AutoAnimalSalesFrame:addSection(placeable, title, texts)
    local header = self.sectionHeaderPrefab:clone(self.settingsLayout)
    header:setText(title)
    table.insert(self.sectionHeaders, {element = header, placeable = placeable, title = title})

    self.isEvenRow = false
    self:addRow(self.binaryPrefab, placeable, "binary", "aas_enabled", texts.binary)
    self:addRow(self.multiPrefab, placeable, "threshold", "aas_threshold", texts.threshold)
    self:addRow(self.multiPrefab, placeable, "target", "aas_target", texts.target)
    self:addRow(self.multiPrefab, placeable, "mode", "aas_mode", texts.mode)
end

function AutoAnimalSalesFrame:addRow(prefab, placeable, kind, textKey, texts)
    local box = prefab:clone(self.settingsLayout)
    local option, title, tooltip, absolute = getRowParts(box)

    -- alternating row background like the game's settings page (the profile itself has no color)
    local colors = InGameMenuSettingsFrame ~= nil and InGameMenuSettingsFrame.COLOR_ALTERNATING or nil
    if colors ~= nil and colors[self.isEvenRow] ~= nil then
        box:setImageColor(nil, unpack(colors[self.isEvenRow]))
    else
        box:setImageColor(nil, 0, 0, 0, 0)
    end
    self.isEvenRow = not self.isEvenRow

    title:setText(AutoAnimalSales.getText(textKey))
    if tooltip ~= nil then
        tooltip:setText(AutoAnimalSales.getText(textKey .. "_tip"))
    end
    option:setTexts(texts)
    option.aasPlaceable = placeable
    option.aasKind = kind

    FocusManager:loadElementFromCustomValues(box)
    if absolute ~= nil then
        absolute:setText("")
    end

    table.insert(self.rows, {option = option, absolute = absolute, placeable = placeable, kind = kind})
end


---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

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

function AutoAnimalSalesFrame:refresh()
    if not self.elementsCreated then
        return
    end

    -- stock info in the section headers
    for _, h in ipairs(self.sectionHeaders) do
        if AutoAnimalSales.isHusbandry(h.placeable) then
            local numAnimals = h.placeable:getNumOfAnimals()
            local capacity = h.placeable:getMaxNumOfAnimals()
            h.element:setText(string.format(AutoAnimalSales.getText("aas_section_stock"), h.title, numAnimals, capacity,
                math.floor(numAnimals * 100 / math.max(capacity, 1) + 0.5)))
        end
    end

    for _, row in ipairs(self.rows) do
        local placeable = row.placeable
        if AutoAnimalSales.isHusbandry(placeable) then
            local setting = AutoAnimalSales:getSetting(placeable)
            local option = row.option
            if row.kind == "binary" then
                option:setIsChecked(setting.enabled, true, false)
            elseif row.kind == "threshold" then
                option:setState(indexOf(AutoAnimalSalesFrame.THRESHOLD_VALUES, setting.threshold), false)
            elseif row.kind == "target" then
                option:setState(indexOf(AutoAnimalSalesFrame.TARGET_VALUES, setting.target), false)
            elseif row.kind == "mode" then
                option:setState(setting.mode, false)
            end
            option:setDisabled(not AutoAnimalSales:canEditSettings(placeable) or (row.kind ~= "binary" and not setting.enabled))

            -- absolute number of animals for the percent values
            if row.absolute ~= nil then
                local capacity = placeable:getMaxNumOfAnimals()
                local text = ""
                if row.kind == "threshold" then
                    text = string.format(AutoAnimalSales.getText("aas_absolute"), AutoAnimalSales.getThresholdCount(capacity, setting.threshold))
                elseif row.kind == "target" then
                    text = string.format(AutoAnimalSales.getText("aas_absolute"), AutoAnimalSales.getTargetCount(capacity, setting.target))
                end
                row.absolute:setText(text)
                row.absolute:setDisabled(not setting.enabled)
            end
        end
    end
end

function AutoAnimalSalesFrame:onOptionChanged(state, element)
    if element == nil or not AutoAnimalSales.isHusbandry(element.aasPlaceable) then
        return
    end

    local key, value
    if element.aasKind == "binary" then
        key, value = "enabled", state == BinaryOptionElement.STATE_RIGHT
    elseif element.aasKind == "threshold" then
        key, value = "threshold", AutoAnimalSalesFrame.THRESHOLD_VALUES[state]
    elseif element.aasKind == "target" then
        key, value = "target", AutoAnimalSalesFrame.TARGET_VALUES[state]
    else
        key, value = "mode", state
    end

    AutoAnimalSales:changeSetting(element.aasPlaceable, key, value)
    -- target may have been corrected (must stay below threshold)
    self:refresh()
end

--- Called when settings arrive from the server.
function AutoAnimalSalesFrame.refreshInstance()
    if AutoAnimalSalesFrame.instance ~= nil then
        AutoAnimalSalesFrame.instance:refresh()
    end
end
