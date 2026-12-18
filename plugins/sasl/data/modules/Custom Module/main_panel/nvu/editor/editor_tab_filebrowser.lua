-- editor_tab_filebrowser.lua: Universal file browser modal dialog
-- Uses gui_modal helper functions for overlay/chrome/buttons
-- NOTE: file_browser_config, browse_path, file_browser_state, and openFileBrowser are defined in fpln_editor.lua

-- Dialog dimensions
local DIALOG_WIDTH = 650
local DIALOG_HEIGHT = 520
local ROW_HEIGHT = 28
local LIST_MARGIN = 10
local SCROLLBAR_WIDTH = 12

-- Compute max visible rows from dialog content area
-- Content height = DIALOG_HEIGHT - header(30) - footer(40) - path row(35) - filename row(35) - selected info(20) - padding(10)
local CONTENT_ROWS_HEIGHT = DIALOG_HEIGHT - GUI_MODAL_HEADER_HEIGHT - GUI_MODAL_FOOTER_HEIGHT - 35 - 35 - 20 - 10
local MAX_VISIBLE_ROWS = math.floor(CONTENT_ROWS_HEIGHT / ROW_HEIGHT)

-- Create properties for file browser state
browserProps = {
    browsePath = createProperty(""),
    filenameInput = createProperty(""),
}

-- File browser state
local fileList = {}
local selectedIndex = 0
local scrollOffset = 0
local lastActive = false
local lastBrowsePath = ""
local scrollbarState = gui_scrollbar_state()

-- Double-click detection
local lastClickTime = 0
local lastClickIndex = 0
local DOUBLE_CLICK_THRESHOLD = 0.3

-- Cached layout info from draw (used in event handlers)
local layoutInfo = nil

-- Child widget dimensions (constant — the dialog is fixed-size, only x,y change)
-- IMPORTANT: SASL initialises each child's internal `size` from the position at
-- creation time and never updates it.  If the initial w,h don't match the values
-- we later `set()`, the GL coordinate space is scaled to the stale size, which
-- stretches the widget content.  So we pre-compute the correct constant w,h here.
local PATH_BTN_GAP = 5
local UP_BTN_W = 40
local DEFAULT_BTN_W = 70
local PATH_FIELD_W = DIALOG_WIDTH - LIST_MARGIN * 2 - UP_BTN_W - DEFAULT_BTN_W - PATH_BTN_GAP * 2
local FNAME_FIELD_W = DIALOG_WIDTH - LIST_MARGIN * 2

local pos_path_field = createProperty({ 0, 0, PATH_FIELD_W, 25 })
local pos_filename_field = createProperty({ 0, 0, FNAME_FIELD_W, 25 })
local pos_up_btn = createProperty({ 0, 0, UP_BTN_W, 25 })
local pos_default_btn = createProperty({ 0, 0, DEFAULT_BTN_W, 25 })
local pos_refresh_btn = createProperty({ 0, 0, 70, 22 })

local function isVisible()
    return file_browser_state and file_browser_state.active
end

-- Get X-Plane root directory
local function getXPlaneRoot()
    local aircraftPath = sasl.getAircraftPath()
    return aircraftPath .. "/../../"
end

-- Sync properties from global state
local function syncFromGlobals()
    set(browserProps.browsePath, browse_path or "")
end

-- Apply property changes to global state
local function applyBrowsePath()
    browse_path = get(browserProps.browsePath)
end

local function applyFilenameInput()
    -- filename_input handled internally
end

-- Get current browse path
local function getBrowsePath()
    local bp = get(browserProps.browsePath)
    if bp ~= "" then return bp end
    return file_browser_config.default_path
end

-- Reset to default path
local function resetToDefaultPath()
    browse_path = file_browser_config.default_path
    set(browserProps.browsePath, browse_path)
end

-- Navigate to parent directory
local function goUpDirectory()
    local currentPath = getBrowsePath()
    if currentPath == "" then return end

    local normalized = string.gsub(currentPath, "\\", "/")
    normalized = string.gsub(normalized, "/$", "")

    local lastSlash = string.match(normalized, ".*/()")
    if lastSlash and lastSlash > 1 then
        local parentPath = string.sub(normalized, 1, lastSlash - 2)
        if parentPath == "" or string.match(parentPath, "^%a:$") then
            parentPath = parentPath .. "/"
        end
        browse_path = parentPath
        set(browserProps.browsePath, parentPath)
    end
end

-- Navigate into a folder
local function enterFolder(folderName)
    local currentPath = getBrowsePath()
    browse_path = currentPath .. "/" .. folderName
    set(browserProps.browsePath, browse_path)
end

-- Refresh the file list from disk
local function refreshFileList()
    fileList = {}
    local currentPath = getBrowsePath()
    lastBrowsePath = currentPath

    local success, files = pcall(sasl.listFiles, currentPath, false)
    if not success or not files then
        setStatusLine(t("browser.msg.cannot_read"))
        return
    end

    local ext = file_browser_config.extension
    local extPattern = "%." .. string.gsub(ext:sub(2), "%.", "%%.") .. "$"

    local folders = {}
    local matchingFiles = {}

    for _, entry in ipairs(files) do
        if entry.type == "directory" then
            table.insert(folders, { name = entry.name, isFolder = true })
        elseif entry.type == "file" then
            if string.match(entry.name, extPattern) then
                table.insert(matchingFiles, { name = entry.name, isFolder = false })
            end
        end
    end

    table.sort(folders, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
    table.sort(matchingFiles, function(a, b) return string.lower(a.name) < string.lower(b.name) end)

    for _, folder in ipairs(folders) do table.insert(fileList, folder) end
    for _, file in ipairs(matchingFiles) do table.insert(fileList, file) end

    setStatusLine(t("browser.msg.files_count", { folders = #folders, files = #matchingFiles }))

    selectedIndex = #fileList > 0 and 1 or 0
    scrollOffset = 0
end

-- Close the modal
local function closeModal()
    file_browser_state.active = false
end

-- Load the selected file
local function loadSelectedFile()
    if selectedIndex == 0 or selectedIndex > #fileList then
        setStatusLine(t("browser.msg.no_file_selected"))
        return
    end

    local entry = fileList[selectedIndex]
    if entry.isFolder then
        enterFolder(entry.name)
        return
    end

    local fullPath = getBrowsePath() .. "/" .. entry.name
    if file_browser_config.on_load then
        file_browser_config.on_load(fullPath, entry.name, getBrowsePath())
    end
    closeModal()
end

-- Save with the entered filename
local function saveWithFilename()
    local fname_input = get(browserProps.filenameInput)
    if fname_input == "" then
        setStatusLine(t("browser.msg.no_filename"))
        return
    end

    local fname = fname_input
    if not string.match(fname, file_browser_config.extension .. "$") then
        fname = fname .. file_browser_config.extension
    end

    local fullPath = getBrowsePath() .. "/" .. fname
    if file_browser_config.on_save then
        file_browser_config.on_save(fullPath, fname, getBrowsePath())
    end
    closeModal()
end

-- Reposition child components to match centered dialog position.
-- IMPORTANT: w,h values in set() MUST match the initial createProperty w,h
-- (PATH_FIELD_W, FNAME_FIELD_W, UP_BTN_W, DEFAULT_BTN_W) because SASL's
-- internal `size` is set once at creation and never updated.  A mismatch
-- between size and the runtime viewport causes GL coordinate scaling (stretch).
local function repositionChildren()
    local pos = get(position)
    local parentW, parentH = pos[3], pos[4]
    local dx = (parentW - DIALOG_WIDTH) / 2
    local dy = (parentH - DIALOG_HEIGHT) / 2

    -- Path row: inside dialog, below title bar
    local pathY = dy + DIALOG_HEIGHT - GUI_MODAL_HEADER_HEIGHT - 32
    local pathFieldX = dx + LIST_MARGIN
    local upBtnX = pathFieldX + PATH_FIELD_W + PATH_BTN_GAP
    local defaultBtnX = upBtnX + UP_BTN_W + PATH_BTN_GAP
    set(pos_path_field, { pathFieldX, pathY, PATH_FIELD_W, 25 })
    set(pos_up_btn, { upBtnX, pathY, UP_BTN_W, 25 })
    set(pos_default_btn, { defaultBtnX, pathY, DEFAULT_BTN_W, 25 })

    -- Filename row (save mode): below path row
    local fnameY = pathY - 32
    set(pos_filename_field, { dx + LIST_MARGIN, fnameY, FNAME_FIELD_W, 25 })

    -- Refresh button: bottom-left of content area, above modal footer
    set(pos_refresh_btn, { dx + LIST_MARGIN, dy + GUI_MODAL_FOOTER_HEIGHT + 2, 70, 22 })
end

-- Draw the file list rows
local function drawFileList(listX, listY, listWidth, listHeight)
    sasl.gl.drawRectangle(listX, listY, listWidth, listHeight, { 0.1, 0.1, 0.15, 1 })
    sasl.gl.drawFrame(listX, listY, listWidth, listHeight, { 0.4, 0.4, 0.5, 1 })

    local visibleRows = math.min(MAX_VISIBLE_ROWS, #fileList)
    local rowY = listY + listHeight - ROW_HEIGHT

    for i = 1, visibleRows do
        local entryIndex = i + scrollOffset
        if entryIndex <= #fileList then
            local entry = fileList[entryIndex]
            local isSelected = (entryIndex == selectedIndex)

            -- Row background
            local rowColor
            if isSelected then
                rowColor = { 0.2, 0.4, 0.6, 1 }
            elseif i % 2 == 0 then
                rowColor = { 0.12, 0.12, 0.18, 1 }
            else
                rowColor = { 0.15, 0.15, 0.2, 1 }
            end

            sasl.gl.drawRectangle(listX + 1, rowY, listWidth - 2, ROW_HEIGHT - 1, rowColor)

            local iconX = listX + 8
            local iconY = rowY + (ROW_HEIGHT - 16) / 2

            if entry.isFolder then
                sasl.gl.drawRectangle(iconX, iconY, 14, 12, { 0.7, 0.6, 0.3, 1 })
                sasl.gl.drawRectangle(iconX, iconY + 10, 6, 4, { 0.8, 0.7, 0.4, 1 })
            else
                local iconColor = { 0.6, 0.6, 0.4, 1 }
                if file_browser_config.extension == ".json" then
                    iconColor = { 0.4, 0.6, 0.5, 1 }
                elseif file_browser_config.extension == ".fms" then
                    iconColor = { 0.5, 0.5, 0.7, 1 }
                end
                sasl.gl.drawRectangle(iconX, iconY, 12, 16, iconColor)
            end

            local textColor = isSelected and { 1, 1, 1, 1 } or { 0.85, 0.85, 0.85, 1 }
            local displayName = entry.isFolder and ("[" .. entry.name .. "]") or entry.name
            sasl.gl.drawText(avia_font, listX + 28, rowY + (ROW_HEIGHT / 2) - 5, displayName, 13, false, false,
                TEXT_ALIGN_LEFT, textColor)

            rowY = rowY - ROW_HEIGHT
        end
    end

    -- Scrollbar
    if #fileList > MAX_VISIBLE_ROWS then
        local scrollbarX = listX + listWidth + 4
        sasl.gl.drawRectangle(scrollbarX, listY, SCROLLBAR_WIDTH, listHeight, { 0.2, 0.2, 0.25, 1 })

        local thumbY, thumbHeight = gui_scrollbar_thumbPos(scrollOffset, listHeight, #fileList, MAX_VISIBLE_ROWS, 30,
            "vertical")
        sasl.gl.drawRectangle(scrollbarX + 1, listY + thumbY, SCROLLBAR_WIDTH - 2, thumbHeight, { 0.4, 0.4, 0.5, 1 })
    end

    -- Empty message
    if #fileList == 0 then
        sasl.gl.drawText(avia_font, listX + listWidth / 2, listY + listHeight / 2,
            file_browser_config.no_files_message, 14, false, false, TEXT_ALIGN_CENTER, { 0.6, 0.6, 0.6, 1 })
    end
end

function draw()
    if not isVisible() then return end

    local pos = get(position)
    local parentW, parentH = pos[3], pos[4]

    -- Determine button text based on mode
    local okText = file_browser_config.mode == "save" and t("browser.btn.save") or t("browser.btn.load")

    -- Draw modal overlay + dialog chrome + footer buttons
    layoutInfo = gui_modal_draw(
        parentW, parentH,
        DIALOG_WIDTH, DIALOG_HEIGHT,
        file_browser_config.title,
        okText,
        t("browser.btn.cancel")
    )

    if layoutInfo and layoutInfo.content then
        local c = layoutInfo.content

        -- File list area: below path row (and filename row in save mode)
        local topOffset = 35 -- path row height
        if file_browser_config.mode == "save" then
            topOffset = topOffset + 32 -- filename row
        end

        local listX = c.x + LIST_MARGIN
        local listWidth = c.w - LIST_MARGIN * 2 - SCROLLBAR_WIDTH - 8
        local listBottom = c.y + 25 -- leave space for selected info + refresh btn
        local listHeight = (c.y + c.h - topOffset) - listBottom
        listHeight = math.max(listHeight, ROW_HEIGHT * 3) -- minimum 3 rows

        -- Recalculate MAX_VISIBLE_ROWS based on actual available height
        MAX_VISIBLE_ROWS = math.floor(listHeight / ROW_HEIGHT)

        drawFileList(listX, listBottom, listWidth, listHeight)

        -- Draw selected entry info
        if selectedIndex > 0 and selectedIndex <= #fileList then
            local entry = fileList[selectedIndex]
            local text = entry.isFolder and t("browser.msg.folder", { name = entry.name }) or
                t("browser.msg.selected", { name = entry.name })
            sasl.gl.drawText(avia_font, c.x + LIST_MARGIN + 80, c.y + 6, text, 11, false, false,
                TEXT_ALIGN_LEFT, { 0.8, 0.8, 0.5, 1 })
        end
    end

    -- Draw child components (textfields, buttons) on top
    drawAll(components)
end

function update()
    -- Detect modal activation (replaces tab-change detection)
    local nowActive = isVisible()
    if nowActive and not lastActive then
        syncFromGlobals()
        refreshFileList()
        if file_browser_config.mode == "save" then
            set(browserProps.filenameInput, file_browser_config.initial_filename or "")
        end
    end
    lastActive = nowActive

    if not nowActive then return end

    -- Reposition children every frame (handles window resize)
    repositionChildren()

    -- Sync browse_path from property if user edited it
    local propPath = get(browserProps.browsePath)
    if propPath ~= browse_path then
        browse_path = propPath
    end

    -- Auto-refresh when path changes
    if browse_path ~= lastBrowsePath then
        refreshFileList()
    end
end

-- Handle clicks
function onMouseDown(component, x, y, button)
    if not isVisible() then return false end
    if button ~= MB_LEFT then return true end

    -- Check if click is within dialog bounds
    if layoutInfo and layoutInfo.dialog then
        local d = layoutInfo.dialog
        if not gui_modal_hitTest(x, y, d.x, d.y, d.w, d.h) then
            return true -- Consume click outside dialog (block underlying UI)
        end
    end

    -- Check footer button clicks
    if layoutInfo and layoutInfo.dialog then
        local btn = gui_modal_hitTestButtons(x, y, layoutInfo.dialog.x, layoutInfo.dialog.y, layoutInfo.dialog.w)
        if btn == "ok" then
            if file_browser_config.mode == "save" then
                saveWithFilename()
            else
                loadSelectedFile()
            end
            return true
        elseif btn == "cancel" then
            closeModal()
            return true
        end
    end

    -- Handle file list and scrollbar clicks
    if layoutInfo and layoutInfo.content then
        local c = layoutInfo.content

        local topOffset = 35
        if file_browser_config.mode == "save" then
            topOffset = topOffset + 32
        end

        local listX = c.x + LIST_MARGIN
        local listWidth = c.w - LIST_MARGIN * 2 - SCROLLBAR_WIDTH - 8
        local listBottom = c.y + 25
        local listHeight = (c.y + c.h - topOffset) - listBottom
        listHeight = math.max(listHeight, ROW_HEIGHT * 3)

        -- Scrollbar click/drag
        if #fileList > MAX_VISIBLE_ROWS then
            local scrollbarX = listX + listWidth + 4
            local scrollbarY = listBottom

            if x >= scrollbarX and x <= scrollbarX + SCROLLBAR_WIDTH and
               y >= scrollbarY and y <= scrollbarY + listHeight then
                local relY = y - scrollbarY
                local thumbY, thumbHeight = gui_scrollbar_thumbPos(scrollOffset, listHeight, #fileList,
                    MAX_VISIBLE_ROWS, 30, "vertical")
                if relY >= thumbY and relY <= thumbY + thumbHeight then
                    gui_scrollbar_startDrag(scrollbarState, relY, scrollOffset)
                else
                    local newOffset = gui_scrollbar_offsetForClick(relY, listHeight, #fileList, MAX_VISIBLE_ROWS,
                        "vertical")
                    scrollOffset = math.floor(newOffset + 0.5)
                end
                return true
            end
        end

        -- File list row click
        if x >= listX and x <= listX + listWidth and y >= listBottom and y <= listBottom + listHeight then
            local clickedRow = math.floor((listBottom + listHeight - y) / ROW_HEIGHT) + 1
            local entryIndex = clickedRow + scrollOffset

            if entryIndex >= 1 and entryIndex <= #fileList then
                local currentTime = os.clock()
                local isDoubleClick = (entryIndex == lastClickIndex) and
                    (currentTime - lastClickTime < DOUBLE_CLICK_THRESHOLD)

                if isDoubleClick then
                    local entry = fileList[entryIndex]
                    if entry.isFolder then
                        enterFolder(entry.name)
                    else
                        if file_browser_config.mode == "save" then
                            local nameWithoutExt = string.gsub(entry.name, file_browser_config.extension .. "$", "")
                            set(browserProps.filenameInput, nameWithoutExt)
                            saveWithFilename()
                        else
                            loadSelectedFile()
                        end
                    end
                    lastClickTime = 0
                    lastClickIndex = 0
                else
                    selectedIndex = entryIndex
                    local entry = fileList[entryIndex]
                    if file_browser_config.mode == "save" and not entry.isFolder then
                        local nameWithoutExt = string.gsub(entry.name, file_browser_config.extension .. "$", "")
                        set(browserProps.filenameInput, nameWithoutExt)
                    end
                    lastClickTime = currentTime
                    lastClickIndex = entryIndex
                end
            end
            return true
        end
    end

    return true -- Always consume clicks when modal is active
end

function onMouseMove(component, x, y, button)
    if not isVisible() then return false end
    if not scrollbarState.dragging then return false end
    if #fileList <= MAX_VISIBLE_ROWS then
        gui_scrollbar_stopDrag(scrollbarState)
        return false
    end

    if layoutInfo and layoutInfo.content then
        local c = layoutInfo.content
        local topOffset = 35
        if file_browser_config.mode == "save" then topOffset = topOffset + 32 end
        local listBottom = c.y + 25
        local listHeight = (c.y + c.h - topOffset) - listBottom
        listHeight = math.max(listHeight, ROW_HEIGHT * 3)

        local relY = y - listBottom
        local newOffset = gui_scrollbar_dragOffset(scrollbarState, relY, listHeight, #fileList, MAX_VISIBLE_ROWS, 30,
            "vertical")
        if newOffset ~= nil then
            scrollOffset = math.floor(newOffset + 0.5)
        end
    end
    return true
end

function onMouseUp(component, x, y, button)
    if button == MB_LEFT and scrollbarState.dragging then
        gui_scrollbar_stopDrag(scrollbarState)
        return true
    end
    return false
end

function onMouseWheel(component, x, y, button, parentX, parentY, value)
    if not isVisible() then return false end

    local maxScroll = math.max(0, #fileList - MAX_VISIBLE_ROWS)
    if value > 0 then
        scrollOffset = math.max(0, scrollOffset - 1)
    elseif value < 0 then
        scrollOffset = math.min(maxScroll, scrollOffset + 1)
    end
    return true
end

function onKeyDown(component, char, key, shDown, ctrlDown, altOptDown)
    if not isVisible() then return false end

    -- Arrow key navigation for file list
    if key == SASL_KEY_UP or key == SASL_VK_UP then
        if selectedIndex > 1 then
            selectedIndex = selectedIndex - 1
            if selectedIndex <= scrollOffset then
                scrollOffset = selectedIndex - 1
            end
        end
        return true
    elseif key == SASL_KEY_DOWN or key == SASL_VK_DOWN then
        if selectedIndex < #fileList then
            selectedIndex = selectedIndex + 1
            if selectedIndex > scrollOffset + MAX_VISIBLE_ROWS then
                scrollOffset = selectedIndex - MAX_VISIBLE_ROWS
            end
        end
        return true
    end

    -- Modal standard keys
    local action = gui_modal_handleKey(key)
    if action == "confirm" then
        if file_browser_config.mode == "save" then
            saveWithFilename()
        else
            loadSelectedFile()
        end
        return true
    elseif action == "cancel" then
        closeModal()
        return true
    end

    return true -- Consume all keys when modal is active
end

components = {
    -- Path input field
    gui_textfield {
        position = pos_path_field,
        data = browserProps.browsePath,
        onSetData = applyBrowsePath,
        label = function() return t("browser.label.path") end,
        inputType = "string",
        max_length = 256,
        color = { 0.2, 0.25, 0.3, 1 },
        visible = isVisible,
    },
    -- Filename input field (save mode only)
    gui_textfield {
        position = pos_filename_field,
        data = browserProps.filenameInput,
        onSetData = applyFilenameInput,
        label = function() return t("browser.label.filename") end,
        inputType = "string",
        max_length = 64,
        color = { 0.25, 0.3, 0.35, 1 },
        visible = function() return isVisible() and file_browser_config.mode == "save" end,
    },
    -- Up button
    gui_button {
        position = pos_up_btn,
        text = function() return t("browser.btn.up") end,
        color = { 0.4, 0.45, 0.5, 1 },
        visible = isVisible,
        onMouseClick = goUpDirectory,
    },
    -- Default path button
    gui_button {
        position = pos_default_btn,
        text = function() return t("browser.btn.default") end,
        color = { 0.4, 0.4, 0.5, 1 },
        visible = isVisible,
        onMouseClick = resetToDefaultPath,
    },
    -- Refresh button
    gui_button {
        position = pos_refresh_btn,
        text = function() return t("browser.btn.refresh") end,
        fontSize = 10,
        color = { 0.3, 0.4, 0.5, 1 },
        visible = isVisible,
        onMouseClick = refreshFileList,
    },
}
