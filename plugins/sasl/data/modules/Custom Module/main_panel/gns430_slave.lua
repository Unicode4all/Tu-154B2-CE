-- Crew154 observes the aircraft command even when this panel consumes the stock GNS input.
local function sendPhase(command, phase)
    if phase == 0 then
        commandBegin(command)
    elseif phase == 2 then
        commandEnd(command)
    end
end

local function registerTssInput(name)
    local gps = findCommand("sim/GPS/g430n1_" .. name)
    local input = sasl.createCommand("tu154b2/tss/" .. name, "TSS " .. name)
    local forwarded = false
    registerCommandHandler(gps, 1, function(phase)
        if phase == 0 then
            forwarded = get(ismaster) == 1
        end
        if forwarded then
            sendPhase(input, phase)
            return 0
        end
        return 1
    end)

    local operating = false
    registerCommandHandler(input, 0, function(phase)
        if phase == 0 then
            operating = get(ismaster) ~= 1
        end
        if operating then
            sendPhase(gps, phase)
        end
        return 1
    end)
end

for i, name in ipairs({
    "cdi", "chapter_dn", "chapter_up", "clr", "coarse_down", "coarse_up",
    "com_ff", "cursor", "direct", "ent", "fine_down", "fine_up", "fpl", "menu",
    "msg", "nav_com_tog", "nav_ff", "obs", "page_dn", "page_up", "proc",
    "vnav", "zoom_in", "zoom_out"
}) do
    registerTssInput(name)
end

local device
local wasSlave = false
local textureRef
local importedId = 0
local texture

local function releaseTexture()
    if texture then
        sasl.gl.unloadImage(texture)
    end
    texture = nil
    importedId = 0
end

function updateRemoteScreen(self, slave)
    if slave == wasSlave then return end
    wasSlave = slave

    if slave then
        textureRef = sasl.findDataRef("crew154/screen/tss/texture_id", TYPE_INT, true)
        if not textureRef then return end

        local params = {
            name = "Tu154TssRemote",
            id = SASL_AV_DEVICE_GNS530_1,
            size = self.size,
            replace = true,
            components = {self}
        }
        device = avionicsDeviceOverride(params)
        if not device then sasl.logWarning("TSS: GNS530 screen override unavailable") end
    elseif device then
        device:destroy()
        device = nil
        releaseTexture()
    end
end

function draw()
    local id = sasl.getDataRef(textureRef)
    if id ~= importedId then
        releaseTexture()
        if id > 0 then
            local handle = sasl.gl.importTexture(id)
            if handle and handle > 0 then
                texture = handle
                importedId = id
            end
        end
    end

    if texture then
        sasl.gl.drawTexture(texture, 0, 0, size[1], size[2], {1, 1, 1, 1})
    else
        sasl.gl.drawRectangle(0, 0, size[1], size[2], {0, 0, 0, 1})
    end
end
