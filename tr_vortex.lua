--[[
    Vortex TR Legacy (The Ride) — Bike Modder & Safe Utilities
    - MotoGP Tuning (TopSpeed / BA_R, GP Grip, Anti-DeathWobble, No Blowout, Inf Fuel)
    - Visual Bike Modder (Pintura / Temas GP + Underglow Neon nativo)
    - Auto-Save / Auto-Load Config
]]

if getgenv().VortexTR and type(getgenv().VortexTR) == "table" and getgenv().VortexTR.Unload then
    pcall(getgenv().VortexTR.Unload)
end

local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService       = game:GetService("HttpService")
local LocalPlayer       = Players.LocalPlayer
if not LocalPlayer then
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LocalPlayer = Players.LocalPlayer
end

local Connections = {}
local function track(c) table.insert(Connections, c); return c end

local Config = {
    bikeBoost   = false,
    bikeSpeed   = 380,
    gpGrip      = false,
    antiWobble  = true,
    noBlowout   = true,
    infFuel     = true,
    paintTheme  = "Original",
    wrapTheme   = "Original",
    underglow   = false,
    glowPreset  = "Cyan/Morado",
}

local CFG_FILE = "vortex_trlegacy_cfg.json"
local function saveConfig()
    if not writefile then return end
    local data = {}
    for k, v in pairs(Config) do
        if type(v) == "boolean" or type(v) == "number" or type(v) == "string" then
            data[k] = v
        end
    end
    pcall(function() writefile(CFG_FILE, HttpService:JSONEncode(data)) end)
end

local function loadConfig()
    if not (isfile and readfile) then return end
    local okE, ex = pcall(isfile, CFG_FILE)
    if not (okE and ex) then return end
    local okR, raw = pcall(readfile, CFG_FILE)
    if not (okR and type(raw) == "string" and raw ~= "") then return end
    local okD, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not (okD and type(data) == "table") then return end
    for k, v in pairs(data) do
        if Config[k] ~= nil and type(v) == type(Config[k]) then
            Config[k] = v
        end
    end
end
pcall(loadConfig)

-- ============================================================
-- [1] BIKE MODDER (Tuning + Pintura + Underglow)
-- ============================================================
local PAINT_THEMES = { "Original", "MotoGP Red", "Carbon & Gold", "Neon Cyan", "Stealth Black" }
local THEME_COLORS = {
    ["MotoGP Red"]    = { body = Color3.fromRGB(220, 25, 35),  accent = Color3.fromRGB(245, 245, 245), mat = Enum.Material.SmoothPlastic },
    ["Carbon & Gold"] = { body = Color3.fromRGB(28, 30, 35),   accent = Color3.fromRGB(255, 195, 45),  mat = Enum.Material.DiamondPlate },
    ["Neon Cyan"]     = { body = Color3.fromRGB(18, 22, 30),   accent = Color3.fromRGB(0, 235, 255),   mat = Enum.Material.SmoothPlastic },
    ["Stealth Black"] = { body = Color3.fromRGB(15, 15, 18),   accent = Color3.fromRGB(60, 65, 75),    mat = Enum.Material.Metal },
}

local WRAP_THEMES = { "Original", "TrickOrTreat", "NightFlight", "StickerBomb" }
local appliedWrap = {}
local origWraps = {}

local function restoreWrap(bike)
    local saved = origWraps[bike]
    if not saved then return end
    for mp, oldSA in pairs(saved) do
        if mp and mp.Parent then
            for _, ch in ipairs(mp:GetChildren()) do
                if ch:IsA("SurfaceAppearance") and ch.Name == "VortexWrap" then ch:Destroy() end
            end
            if oldSA and oldSA.Parent == mp then oldSA.Parent = mp end
        end
    end
    origWraps[bike] = nil
    appliedWrap[bike] = nil
end

local function applyWrap(bike)
    if Config.wrapTheme == "Original" then
        restoreWrap(bike)
        return
    end
    if appliedWrap[bike] == Config.wrapTheme then return end
    local assetBike = ReplicatedStorage:FindFirstChild("Asset") and ReplicatedStorage.Asset:FindFirstChild("Bike")
    local template = assetBike and assetBike:FindFirstChild(Config.wrapTheme)
    if not (template and template:IsA("SurfaceAppearance")) then return end

    restoreWrap(bike)
    origWraps[bike] = {}
    for _, d in ipairs(bike:GetDescendants()) do
        if d:IsA("MeshPart") and d.Transparency < 0.9 and not d.Name:lower():find("tire") and not d.Name:lower():find("seat") then
            local existing = d:FindFirstChildOfClass("SurfaceAppearance")
            origWraps[bike][d] = existing or false
            if existing then existing.Parent = nil end
            local sa = template:Clone()
            sa.Name = "VortexWrap"
            sa.Parent = d
        end
    end
    appliedWrap[bike] = Config.wrapTheme
end
local GLOW_PRESETS = { "Cyan/Morado", "Rojo/Dorado", "Verde GP", "Blanco Puro" }
local GLOW_COLORS = {
    ["Cyan/Morado"] = { Color3.fromRGB(0, 235, 255), Color3.fromRGB(140, 60, 255), Color3.fromRGB(0, 235, 255) },
    ["Rojo/Dorado"] = { Color3.fromRGB(255, 30, 45), Color3.fromRGB(255, 195, 40), Color3.fromRGB(255, 30, 45) },
    ["Verde GP"]    = { Color3.fromRGB(40, 255, 110), Color3.fromRGB(180, 255, 60), Color3.fromRGB(40, 255, 110) },
    ["Blanco Puro"] = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(220, 235, 255), Color3.fromRGB(255, 255, 255) },
}

local function getBike()
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    local seat = hum and hum.SeatPart
    if not seat then return nil, nil end
    local bike = seat:FindFirstAncestorOfClass("Model")
    return bike or seat, seat
end

local origBike = {}
local origPaint = {}
local origGlow = {}
local appliedPaint = {}

local function restorePaint(bike)
    local saved = origPaint[bike]
    if not saved then return end
    for part, info in pairs(saved) do
        if part and part.Parent then
            pcall(function()
                part.Color = info.col
                part.Material = info.mat
            end)
        end
    end
    origPaint[bike] = nil
    appliedPaint[bike] = nil
end

local function applyPaint(bike)
    if Config.paintTheme == "Original" then
        restorePaint(bike)
        return
    end
    if appliedPaint[bike] == Config.paintTheme then return end
    local theme = THEME_COLORS[Config.paintTheme]
    if not theme then return end

    if not origPaint[bike] then
        origPaint[bike] = {}
        for _, d in ipairs(bike:GetDescendants()) do
            if d:IsA("BasePart") and d.Transparency < 0.9 and not d.Name:lower():find("tire") and not d.Name:lower():find("seat") then
                origPaint[bike][d] = { col = d.Color, mat = d.Material }
            end
        end
    end

    for part in pairs(origPaint[bike]) do
        if part and part.Parent then
            local n = part.Name:lower()
            local isAccent = n:find("rim") or n:find("wheel") or n:find("caliper") or n:find("fork") or n:find("exhaust")
            pcall(function()
                part.Color = isAccent and theme.accent or theme.body
                part.Material = isAccent and Enum.Material.Metal or theme.mat
            end)
        end
    end
    appliedPaint[bike] = Config.paintTheme
end

local function stepBikeMods(dt)
    local bike, seat = getBike()
    if not (bike and seat) then return end

    if Config.bikeBoost then
        if not origBike[bike] then
            origBike[bike] = {
                maxKph   = bike:GetAttribute("TopSpeedKphMax"),
                stockKph = bike:GetAttribute("TopSpeedKphStock"),
                baR      = seat:GetAttribute("BA_R"),
            }
        end
        pcall(function()
            bike:SetAttribute("TopSpeedKphMax", Config.bikeSpeed)
            bike:SetAttribute("TopSpeedKphStock", Config.bikeSpeed)
            seat:SetAttribute("BA_R", Config.bikeSpeed)
        end)
        local thr = 0
        if seat:IsA("VehicleSeat") then thr = math.max(thr, seat.ThrottleFloat or 0) end
        local baT = tonumber(seat:GetAttribute("BA_T")) or 0
        if baT > 0 then thr = math.max(thr, baT) end
        if thr > 0.05 then
            local fwd = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
            if fwd.Magnitude > 0.01 then
                fwd = fwd.Unit
                local curVel = seat.AssemblyLinearVelocity
                local flatSpd = Vector3.new(curVel.X, 0, curVel.Z).Magnitude
                local targetSpd = Config.bikeSpeed * 1.15
                if flatSpd < targetSpd then
                    local nextSpd = math.min(flatSpd + (420 * math.min(dt or 0.016, 0.05)), targetSpd)
                    seat.AssemblyLinearVelocity = Vector3.new(fwd.X * nextSpd, curVel.Y, fwd.Z * nextSpd)
                end
            end
        end
    elseif origBike[bike] then
        local o = origBike[bike]
        pcall(function()
            if o.maxKph   then bike:SetAttribute("TopSpeedKphMax", o.maxKph) end
            if o.stockKph then bike:SetAttribute("TopSpeedKphStock", o.stockKph) end
            if o.baR      then seat:SetAttribute("BA_R", o.baR) end
        end)
        origBike[bike] = nil
    end

    if Config.gpGrip then
        pcall(function()
            for _, d in ipairs(bike:GetDescendants()) do
                if d:IsA("BasePart") and (d.Name:lower():find("wheel") or d.Name:lower():find("tire")) then
                    d.CustomPhysicalProperties = PhysicalProperties.new(0.7, 1.4, 0, 1, 1)
                end
            end
        end)
    end

    if Config.antiWobble then pcall(function() bike:SetAttribute("DeathWobble", false) end) end
    if Config.noBlowout  then pcall(function() bike:SetAttribute("TyreBlowout", false) end) end
    if Config.infFuel    then pcall(function() bike:SetAttribute("FuelLevel", 1) end) end

    if Config.underglow then
        if not origGlow[bike] then
            origGlow[bike] = {
                en = bike:GetAttribute("UnderglowEnabled"),
                c1 = bike:GetAttribute("UnderglowColor1"),
                c2 = bike:GetAttribute("UnderglowColor2"),
                c3 = bike:GetAttribute("UnderglowColor3"),
                br = bike:GetAttribute("UnderglowBrightness"),
            }
        end
        local cols = GLOW_COLORS[Config.glowPreset] or GLOW_COLORS["Cyan/Morado"]
        pcall(function()
            bike:SetAttribute("UnderglowEnabled", true)
            bike:SetAttribute("UnderglowMode", "Dual Tone")
            bike:SetAttribute("UnderglowBrightness", 2)
            bike:SetAttribute("UnderglowColor1", cols[1])
            bike:SetAttribute("UnderglowColor2", cols[2])
            bike:SetAttribute("UnderglowColor3", cols[3])
        end)
    elseif origGlow[bike] then
        local g = origGlow[bike]
        pcall(function()
            bike:SetAttribute("UnderglowEnabled", g.en or false)
            if g.c1 then bike:SetAttribute("UnderglowColor1", g.c1) end
            if g.c2 then bike:SetAttribute("UnderglowColor2", g.c2) end
            if g.c3 then bike:SetAttribute("UnderglowColor3", g.c3) end
            if g.br then bike:SetAttribute("UnderglowBrightness", g.br) end
        end)
        origGlow[bike] = nil
    end

    applyPaint(bike)
    applyWrap(bike)
end

track(RunService.Heartbeat:Connect(stepBikeMods))
track(RunService.Stepped:Connect(function(_, dt)
    if Config.bikeBoost then stepBikeMods(dt) end
end))

-- ============================================================
-- [2] GUI
-- ============================================================
local C_BG, C_PANEL, C_ROW = Color3.fromRGB(16,18,22), Color3.fromRGB(24,27,33), Color3.fromRGB(30,34,41)
local C_ACCENT, C_TEXT, C_SUB = Color3.fromRGB(43, 200, 120), Color3.fromRGB(230,232,238), Color3.fromRGB(150,155,165)
local FONT, FONTB = Enum.Font.Gotham, Enum.Font.GothamBold

local Gui = Instance.new("ScreenGui")
Gui.Name = "VortexTRUI"
Gui.ResetOnSpawn = false
Gui.IgnoreGuiInset = true
Gui.DisplayOrder = 999
local uiP = false
if gethui then uiP = pcall(function() Gui.Parent = gethui() end) end
if not uiP then uiP = pcall(function() Gui.Parent = game:GetService("CoreGui") end) end
if not uiP then Gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end

local Root = Instance.new("Frame")
Root.Size = UDim2.fromOffset(275, 340)
Root.Position = UDim2.new(0, 24, 0, 60)
Root.BackgroundColor3 = C_BG
Root.BorderSizePixel = 0
Root.Active = true
Root.Parent = Gui
Instance.new("UICorner", Root).CornerRadius = UDim.new(0, 8)
Instance.new("UIStroke", Root).Color = Color3.fromRGB(50,55,65)
pcall(function() Instance.new("UIDragDetector").Parent = Root end)

local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 30)
Header.BackgroundColor3 = C_PANEL
Header.BorderSizePixel = 0
Header.Parent = Root
Instance.new("UICorner", Header).CornerRadius = UDim.new(0, 8)

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -60, 1, 0)
Title.Position = UDim2.new(0, 10, 0, 0)
Title.BackgroundTransparency = 1
Title.Text = "Vortex · TR Legacy"
Title.Font = FONTB
Title.TextSize = 12
Title.TextColor3 = C_TEXT
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.Parent = Header

local CloseBtn = Instance.new("TextButton")
CloseBtn.Size = UDim2.fromOffset(22, 22)
CloseBtn.Position = UDim2.new(1, -28, 0, 4)
CloseBtn.BackgroundColor3 = C_ROW
CloseBtn.BorderSizePixel = 0
CloseBtn.Text = "×"
CloseBtn.Font = FONTB
CloseBtn.TextSize = 13
CloseBtn.TextColor3 = C_TEXT
CloseBtn.Parent = Header
Instance.new("UICorner", CloseBtn).CornerRadius = UDim.new(0, 4)

local ReopenBtn = Instance.new("TextButton")
ReopenBtn.Size = UDim2.fromOffset(64, 24)
ReopenBtn.Position = UDim2.new(0, 12, 0, 56)
ReopenBtn.BackgroundColor3 = C_PANEL
ReopenBtn.BorderSizePixel = 0
ReopenBtn.Text = "Vortex"
ReopenBtn.Font = FONTB
ReopenBtn.TextSize = 11
ReopenBtn.TextColor3 = C_ACCENT
ReopenBtn.Visible = false
ReopenBtn.Parent = Gui
Instance.new("UICorner", ReopenBtn).CornerRadius = UDim.new(0, 6)
Instance.new("UIStroke", ReopenBtn).Color = C_ACCENT

CloseBtn.MouseButton1Click:Connect(function() Root.Visible = false; ReopenBtn.Visible = true end)
ReopenBtn.MouseButton1Click:Connect(function() Root.Visible = true; ReopenBtn.Visible = false end)

local Body = Instance.new("ScrollingFrame")
Body.Size = UDim2.new(1, 0, 1, -30)
Body.Position = UDim2.new(0, 0, 0, 30)
Body.BackgroundTransparency = 1
Body.BorderSizePixel = 0
Body.ScrollBarThickness = 3
Body.ScrollBarImageColor3 = C_ACCENT
Body.CanvasSize = UDim2.new(0, 0, 0, 0)
Body.AutomaticCanvasSize = Enum.AutomaticSize.Y
Body.Parent = Root
local pad = Instance.new("UIPadding")
pad.PaddingTop = UDim.new(0, 6); pad.PaddingBottom = UDim.new(0, 6)
pad.PaddingLeft = UDim.new(0, 8); pad.PaddingRight = UDim.new(0, 8)
pad.Parent = Body
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 4)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = Body

local function section(text)
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, 0, 0, 18)
    l.BackgroundTransparency = 1
    l.Text = text
    l.Font = FONTB
    l.TextSize = 11
    l.TextColor3 = C_ACCENT
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.Parent = Body
end

local function toggleRow(label, key)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 24)
    row.BackgroundColor3 = C_ROW
    row.BorderSizePixel = 0
    row.Parent = Body
    Instance.new("UICorner", row).CornerRadius = UDim.new(0, 6)

    local t = Instance.new("TextLabel")
    t.Size = UDim2.new(1, -40, 1, 0)
    t.Position = UDim2.new(0, 10, 0, 0)
    t.BackgroundTransparency = 1
    t.Text = label
    t.Font = FONT
    t.TextSize = 12
    t.TextColor3 = C_TEXT
    t.TextXAlignment = Enum.TextXAlignment.Left
    t.Parent = row

    local pill = Instance.new("Frame")
    pill.Size = UDim2.fromOffset(26, 13)
    pill.Position = UDim2.new(1, -36, 0.5, -6.5)
    pill.BackgroundColor3 = Config[key] and C_ACCENT or Color3.fromRGB(60,65,75)
    pill.BorderSizePixel = 0
    pill.Parent = row
    Instance.new("UICorner", pill).CornerRadius = UDim.new(0, 7)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(9, 9)
    knob.Position = Config[key] and UDim2.new(1, -11, 0.5, -4.5) or UDim2.new(0, 2, 0.5, -4.5)
    knob.BackgroundColor3 = Color3.new(1, 1, 1)
    knob.BorderSizePixel = 0
    knob.Parent = pill
    Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 1, 0)
    btn.BackgroundTransparency = 1
    btn.Text = ""
    btn.Parent = row
    btn.MouseButton1Click:Connect(function()
        Config[key] = not Config[key]
        pill.BackgroundColor3 = Config[key] and C_ACCENT or Color3.fromRGB(60,65,75)
        knob.Position = Config[key] and UDim2.new(1, -11, 0.5, -4.5) or UDim2.new(0, 2, 0.5, -4.5)
        saveConfig()
    end)
end

local function sliderRow(label, key, min, max, step)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 36)
    row.BackgroundColor3 = C_ROW
    row.BorderSizePixel = 0
    row.Parent = Body
    Instance.new("UICorner", row).CornerRadius = UDim.new(0, 6)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -70, 0, 14)
    lbl.Position = UDim2.new(0, 10, 0, 3)
    lbl.BackgroundTransparency = 1
    lbl.Text = label
    lbl.Font = FONT
    lbl.TextSize = 11
    lbl.TextColor3 = C_TEXT
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local val = Instance.new("TextLabel")
    val.Size = UDim2.new(0, 60, 0, 14)
    val.Position = UDim2.new(1, -70, 0, 3)
    val.BackgroundTransparency = 1
    val.Text = tostring(Config[key])
    val.Font = FONT
    val.TextSize = 11
    val.TextColor3 = C_SUB
    val.TextXAlignment = Enum.TextXAlignment.Right
    val.Parent = row

    local tr = Instance.new("Frame")
    tr.Size = UDim2.new(1, -20, 0, 4)
    tr.Position = UDim2.new(0, 10, 0, 26)
    tr.BackgroundColor3 = Color3.fromRGB(60,65,75)
    tr.BorderSizePixel = 0
    tr.Parent = row
    Instance.new("UICorner", tr).CornerRadius = UDim.new(1, 0)

    local fill = Instance.new("Frame")
    fill.Size = UDim2.new((Config[key]-min)/(max-min), 0, 1, 0)
    fill.BackgroundColor3 = C_ACCENT
    fill.BorderSizePixel = 0
    fill.Parent = tr
    Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

    local function setFromX(x)
        local rel = math.clamp((x - tr.AbsolutePosition.X) / tr.AbsoluteSize.X, 0, 1)
        local v = math.floor((min + (max - min) * rel) / step + 0.5) * step
        v = math.clamp(v, min, max)
        Config[key] = v
        val.Text = tostring(v)
        fill.Size = UDim2.new((v-min)/(max-min), 0, 1, 0)
    end

    local drag = false
    local hit = Instance.new("TextButton")
    hit.Size = UDim2.new(1, 0, 0, 20)
    hit.Position = UDim2.new(0, 0, 0, 16)
    hit.BackgroundTransparency = 1
    hit.Text = ""
    hit.Parent = row
    hit.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            drag = true; setFromX(i.Position.X)
        end
    end)
    track(UserInputService.InputChanged:Connect(function(i)
        if drag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
            setFromX(i.Position.X)
        end
    end))
    track(UserInputService.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            if drag then drag = false; saveConfig() end
        end
    end))
end

local function buttonRow(label, cb, color)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 24)
    btn.BackgroundColor3 = color or C_ROW
    btn.BorderSizePixel = 0
    btn.Text = label
    btn.Font = FONTB
    btn.TextSize = 11
    btn.TextColor3 = C_TEXT
    btn.Parent = Body
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
    btn.MouseButton1Click:Connect(cb)
    return btn
end

section("MotoGP Tuning (Seguro)")
toggleRow("Top Speed Boost", "bikeBoost")
sliderRow("Velocidad Máx (KPH)", "bikeSpeed", 250, 800, 10)
toggleRow("Agarre GP (Grip)", "gpGrip")
toggleRow("Anti-DeathWobble", "antiWobble")
toggleRow("Sin pinchazos (No Blowout)", "noBlowout")
toggleRow("Gasolina infinita", "infFuel")

section("Modear Moto (Visual)")
local pIdx = 1
for i, v in ipairs(PAINT_THEMES) do if v == Config.paintTheme then pIdx = i end end
local paintBtn
paintBtn = buttonRow("Pintura: " .. Config.paintTheme, function()
    pIdx = (pIdx % #PAINT_THEMES) + 1
    Config.paintTheme = PAINT_THEMES[pIdx]
    paintBtn.Text = "Pintura: " .. Config.paintTheme
    saveConfig()
end)

toggleRow("Underglow Neon", "underglow")
local wIdx = 1
for i, v in ipairs(WRAP_THEMES) do if v == Config.wrapTheme then wIdx = i end end
local wrapBtn
wrapBtn = buttonRow("Textura Wrap: " .. Config.wrapTheme, function()
    wIdx = (wIdx % #WRAP_THEMES) + 1
    Config.wrapTheme = WRAP_THEMES[wIdx]
    wrapBtn.Text = "Textura Wrap: " .. Config.wrapTheme
    saveConfig()
end)
local gIdx = 1
for i, v in ipairs(GLOW_PRESETS) do if v == Config.glowPreset then gIdx = i end end
local glowBtn
glowBtn = buttonRow("Color Neon: " .. Config.glowPreset, function()
    gIdx = (gIdx % #GLOW_PRESETS) + 1
    Config.glowPreset = GLOW_PRESETS[gIdx]
    glowBtn.Text = "Color Neon: " .. Config.glowPreset
    saveConfig()
end)

section("Sistema")
buttonRow("Unload script", function()
    if getgenv().VortexTR and getgenv().VortexTR.Unload then
        getgenv().VortexTR.Unload()
    end
end, Color3.fromRGB(80, 30, 40))

local function unload()
    Config.bikeBoost = false
    Config.underglow = false
    Config.paintTheme = "Original"
    Config.wrapTheme = "Original"
    pcall(stepBikeMods)
    for b in pairs(origPaint) do restorePaint(b) end
    for b in pairs(origWraps) do restoreWrap(b) end
    for _, c in ipairs(Connections) do pcall(function() c:Disconnect() end) end
    Connections = {}
    pcall(function() Gui:Destroy() end)
    getgenv().VortexTR = nil
end

getgenv().VortexTR = { Unload = unload }
print("[Vortex TR Legacy] loaded")
