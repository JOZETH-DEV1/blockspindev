--[[
    Vortex TR Legacy (The Ride) — Mobile / Delta
    - Auto Race Farm (Mountain Race $53k, Around The World $38k, GP Track $28.5k, etc.)
    - Auto Delivery Farm (OrderBoard_City -> Pads)
    - Bike Mods (TopSpeed / BA_R, Anti-DeathWobble, No TyreBlowout, Infinite Fuel)
    - Auto-Save / Auto-Load Config
]]

if getgenv().VortexTR and type(getgenv().VortexTR) == "table" and getgenv().VortexTR.Unload then
    pcall(getgenv().VortexTR.Unload)
end

local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")
local Workspace         = game:GetService("Workspace")
local TweenService      = game:GetService("TweenService")
local HttpService       = game:GetService("HttpService")
local LocalPlayer       = Players.LocalPlayer
if not LocalPlayer then
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LocalPlayer = Players.LocalPlayer
end

local Connections = {}
local function track(c) table.insert(Connections, c); return c end

local Config = {
    autoRace     = false,
    selectedRace = "Mountain Race",
    autoDelivery = false,
    travelSpeed  = 140,
    instantTP    = false,
    cpDelay      = 0.12,
    bikeBoost    = false,
    bikeSpeed    = 400,
    antiWobble   = true,
    noBlowout    = true,
    infFuel      = true,
}

local CFG_FILE = "vortex_trlegacy_cfg.json"
local function saveConfig()
    if not writefile then return end
    local data = {}
    for k, v in pairs(Config) do
        if k ~= "autoDelivery" and k ~= "autoRace" and (type(v) == "boolean" or type(v) == "number" or type(v) == "string") then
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
        if Config[k] ~= nil and k ~= "autoDelivery" and k ~= "autoRace" and type(v) == type(Config[k]) then
            Config[k] = v
        end
    end
end
pcall(loadConfig)

-- ============================================================
-- [1] BIKE HELPERS & MODS
-- ============================================================
local function getBike()
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    local seat = hum and hum.SeatPart
    if not seat then return nil, nil end
    local bike = seat:FindFirstAncestorOfClass("Model")
    return bike or seat, seat
end

local origBike = {}
local function stepBikeMods()
    local bike, seat = getBike()
    if not (bike and seat) then return end

    if Config.bikeBoost then
        if not origBike[bike] then
            origBike[bike] = {
                maxKph = bike:GetAttribute("TopSpeedKphMax"),
                baR    = seat:GetAttribute("BA_R"),
            }
        end
        pcall(function()
            bike:SetAttribute("TopSpeedKphMax", Config.bikeSpeed)
            seat:SetAttribute("BA_R", Config.bikeSpeed)
        end)
    elseif origBike[bike] then
        local o = origBike[bike]
        pcall(function()
            if o.maxKph then bike:SetAttribute("TopSpeedKphMax", o.maxKph) end
            if o.baR    then seat:SetAttribute("BA_R", o.baR) end
        end)
        origBike[bike] = nil
    end

    if Config.antiWobble then pcall(function() bike:SetAttribute("DeathWobble", false) end) end
    if Config.noBlowout  then pcall(function() bike:SetAttribute("TyreBlowout", false) end) end
    if Config.infFuel    then pcall(function() bike:SetAttribute("FuelLevel", 1) end) end
end

track(RunService.Heartbeat:Connect(stepBikeMods))

-- ============================================================
-- [2] MOVEMENT & UI HELPERS
-- ============================================================
local farmStatus = "Inactivo"

local function firePrompt(prompt)
    if not prompt or not prompt.Parent then return false end
    if fireproximityprompt then
        pcall(fireproximityprompt, prompt)
        return true
    end
    pcall(function()
        prompt:InputHoldBegin()
        task.wait((prompt.HoldDuration or 0) + 0.15)
        prompt:InputHoldEnd()
    end)
    return true
end

local function clickBtn(btn)
    if not btn then return end
    if getconnections then
        for _, sigName in ipairs({"Activated", "MouseButton1Click", "MouseButton1Down"}) do
            local ok, sig = pcall(function() return btn[sigName] end)
            if ok and sig then
                for _, c in ipairs(getconnections(sig)) do pcall(function() c:Fire() end) end
            end
        end
    end
end

local function clickMatchingIn(root, keywords)
    if not root then return false end
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("GuiButton") and d.Visible then
            local txt = ""
            if d:IsA("TextButton") then txt = d.Text end
            for _, lbl in ipairs(d:GetDescendants()) do
                if lbl:IsA("TextLabel") and lbl.Text ~= "" then txt = txt .. " " .. lbl.Text end
            end
            local low = txt:lower()
            for _, kw in ipairs(keywords) do
                if low:find(kw, 1, true) then
                    clickBtn(d)
                    return true
                end
            end
        end
    end
    return false
end

local function moveTo(targetPos, lookAtPos)
    local char = LocalPlayer.Character
    local hrp  = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end

    local bike, seat = getBike()
    local refPos = seat and seat.Position or hrp.Position
    local dist = (refPos - targetPos).Magnitude
    if dist <= 8 then return true end

    local dest = targetPos + Vector3.new(0, 3, 0)
    local rotCF
    if bike and seat then
        local cur = bike:GetPivot()
        if lookAtPos then
            local flat = Vector3.new(lookAtPos.X - dest.X, 0, lookAtPos.Z - dest.Z)
            rotCF = flat.Magnitude > 0.5 and (CFrame.lookAt(Vector3.zero, flat) ) or (cur - cur.Position)
        else
            rotCF = cur - cur.Position
        end
    end

    if Config.instantTP then
        if bike and seat then
            bike:PivotTo(CFrame.new(dest) * rotCF)
            seat.AssemblyLinearVelocity  = Vector3.zero
            seat.AssemblyAngularVelocity = Vector3.zero
        else
            hrp.CFrame = CFrame.new(dest)
            hrp.AssemblyLinearVelocity = Vector3.zero
        end
        return true
    end

    local speed = math.max(Config.travelSpeed, 30)
    local dur = math.clamp(dist / speed, 0.1, 18)
    if bike and seat then
        local startPos = bike:GetPivot().Position
        local t0 = os.clock()
        while os.clock() - t0 < dur and bike.Parent and (Config.autoRace or Config.autoDelivery) do
            local a = math.clamp((os.clock() - t0) / dur, 0, 1)
            bike:PivotTo(CFrame.new(startPos:Lerp(dest, a)) * rotCF)
            seat.AssemblyLinearVelocity  = Vector3.zero
            seat.AssemblyAngularVelocity = Vector3.zero
            RunService.Heartbeat:Wait()
        end
        if bike.Parent then
            bike:PivotTo(CFrame.new(dest) * rotCF)
            seat.AssemblyLinearVelocity  = Vector3.zero
            seat.AssemblyAngularVelocity = Vector3.zero
        end
        return true
    else
        local tw = TweenService:Create(hrp, TweenInfo.new(dur, Enum.EasingStyle.Linear), { CFrame = CFrame.new(dest) })
        tw:Play()
        tw.Completed:Wait()
        return true
    end
end

-- ============================================================
-- [3] AUTO RACE FARM (TimeTrial / Circuit)
-- ============================================================
local function scanRaces()
    local list = {}
    for _, obj in ipairs(Workspace:GetDescendants()) do
        if (obj:IsA("Folder") or obj:IsA("Model")) and obj:GetAttribute("FriendlyName") then
            local startArea = obj:FindFirstChild("StartingArea")
            local cps = obj:FindFirstChild("Checkpoints")
            if startArea and cps then
                table.insert(list, {
                    name   = tostring(obj:GetAttribute("FriendlyName")),
                    reward = tonumber(obj:GetAttribute("reward")) or 0,
                    laps   = tonumber(obj:GetAttribute("numberOfLaps")) or 1,
                    folder = obj,
                    start  = startArea,
                    cps    = cps,
                })
            end
        end
    end
    table.sort(list, function(a, b) return a.reward > b.reward end)
    return list
end

local Races = scanRaces()

local function getRaceByName(name)
    if #Races == 0 then Races = scanRaces() end
    for _, r in ipairs(Races) do
        if r.name == name then return r end
    end
    return Races[1]
end

local function getSortedCheckpoints(cpsFolder)
    local arr = {}
    for _, ch in ipairs(cpsFolder:GetChildren()) do
        local n = tonumber(ch.Name:match("%d+")) or 9999
        local pos = ch:IsA("BasePart") and ch.Position or ch:GetPivot().Position
        table.insert(arr, { idx = n, inst = ch, pos = pos })
    end
    table.sort(arr, function(a, b) return a.idx < b.idx end)
    return arr
end

local function getRacingUI()
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local rui = pg and pg:FindFirstChild("RacingUI")
    local mf  = rui and rui:FindFirstChild("MainFrame")
    return rui, mf, mf and mf:FindFirstChild("MenuPanel"), mf and mf:FindFirstChild("RacePanel")
end

local function touchPart(part)
    if not firetouchinterest then return end
    local bike, seat = getBike()
    local char = LocalPlayer.Character
    local toucher = seat or (char and char:FindFirstChild("HumanoidRootPart"))
    if not toucher then return end
    local targetPart = part:IsA("BasePart") and part or part:FindFirstChildOfClass("BasePart", true)
    if targetPart then
        pcall(firetouchinterest, toucher, targetPart, 0)
        pcall(firetouchinterest, toucher, targetPart, 1)
    end
end

local function runAutoRace()
    local race = getRaceByName(Config.selectedRace)
    if not race then
        farmStatus = "No se encontraron carreras"
        task.wait(2)
        return
    end

    local _, _, menuPanel, racePanel = getRacingUI()
    if not (racePanel and racePanel.Visible) then
        farmStatus = "Yendo a " .. race.name
        local sPos = race.start:IsA("BasePart") and race.start.Position or race.start:GetPivot().Position
        moveTo(sPos)
        touchPart(race.start)
        task.wait(0.6)

        _, _, menuPanel, racePanel = getRacingUI()
        if menuPanel and menuPanel.Visible then
            farmStatus = "Iniciando Time Trial..."
            clickMatchingIn(menuPanel, {"time trial", "timetrial", "solo"})
            task.wait(0.35)
            clickMatchingIn(menuPanel, {"start", "begin", "race", "play", "create"})
            task.wait(0.6)
        end
        return
    end

    -- Carrera activa: recorrer checkpoints en orden
    local cps = getSortedCheckpoints(race.cps)
    if #cps == 0 then
        farmStatus = "Sin checkpoints"
        task.wait(1)
        return
    end

    for lap = 1, math.max(race.laps, 1) do
        if not Config.autoRace then break end
        for i, cp in ipairs(cps) do
            if not Config.autoRace then break end
            _, _, _, racePanel = getRacingUI()
            if not (racePanel and racePanel.Visible) then return end

            farmStatus = string.format("%s · L%d CP %d/%d", race.name, lap, i, #cps)
            local nextCp = cps[i + 1] or cps[1]
            moveTo(cp.pos, nextCp and nextCp.pos or nil)
            touchPart(cp.inst)
            task.wait(Config.cpDelay)
        end
    end
    task.wait(0.5)
end

-- ============================================================
-- [4] AUTO DELIVERY FARM
-- ============================================================
local function isOrderActive()
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local dui = pg and pg:FindFirstChild("DeliveryUI")
    if not dui then return false, nil end
    local hud = dui:FindFirstChild("Hud")
    local strip = dui:FindFirstChild("HudStrip")
    local active = (hud and hud.Visible) or (strip and strip.Visible)
    return active, dui
end

local function acceptOrder(dui)
    local ds = Workspace:FindFirstChild("DeliverySystem")
    local pickups = ds and ds:FindFirstChild("Pickups")
    local board = pickups and pickups:FindFirstChild("OrderBoard_City")
    local prompt = board and board:FindFirstChild("DeliveryBoardPrompt")
    if not (board and prompt) then
        farmStatus = "OrderBoard no encontrado"
        task.wait(2)
        return
    end

    farmStatus = "Yendo a OrderBoard..."
    local pos = board:IsA("BasePart") and board.Position or board:GetPivot().Position
    moveTo(pos)
    task.wait(0.25)
    firePrompt(prompt)
    task.wait(0.6)

    local boardFrame = dui and dui:FindFirstChild("Board")
    local orders = boardFrame and boardFrame:FindFirstChild("Orders")
    if boardFrame and boardFrame.Visible and orders then
        farmStatus = "Aceptando pedido..."
        for _, d in ipairs(orders:GetDescendants()) do
            if d:IsA("GuiButton") and d.Visible then
                clickBtn(d)
                task.wait(0.3)
                if isOrderActive() then break end
            end
        end
    end
end

local function findTargetPad(dui)
    local ds = Workspace:FindFirstChild("DeliverySystem")
    local pads = ds and ds:FindFirstChild("Pads")
    if not pads then return nil, nil end

    local npcs = ds:FindFirstChild("ActiveNPCs")
    local npcPos = nil
    if npcs then
        for _, n in ipairs(npcs:GetChildren()) do
            local ok, p = pcall(function() return n:GetPivot().Position end)
            if ok and p then npcPos = p; break end
        end
    end

    local hud = dui and dui:FindFirstChild("Hud")
    local strip = dui and dui:FindFirstChild("HudStrip")
    local distLbl = (hud and hud.Visible and hud:FindFirstChild("Dist")) or (strip and strip:FindFirstChild("Dist"))
    local targetDist = distLbl and tonumber((distLbl.Text:gsub("[^%d%.]", ""))) or nil

    local char = LocalPlayer.Character
    local hrp  = char and char:FindFirstChild("HumanoidRootPart")
    local bestPrompt, bestPos, bestScore = nil, nil, math.huge

    for _, pad in ipairs(pads:GetChildren()) do
        local pr = pad:FindFirstChildOfClass("ProximityPrompt", true)
        if pr and pr.Enabled then
            local pPos = pad:IsA("BasePart") and pad.Position or pad:GetPivot().Position
            if npcPos then
                local d = (pPos - npcPos).Magnitude
                if d < bestScore then bestPrompt, bestPos, bestScore = pr, pPos, d end
            elseif targetDist and hrp then
                local diff = math.abs((pPos - hrp.Position).Magnitude - targetDist)
                if diff < bestScore then bestPrompt, bestPos, bestScore = pr, pPos, diff end
            elseif hrp then
                local d = (pPos - hrp.Position).Magnitude
                if d < bestScore then bestPrompt, bestPos, bestScore = pr, pPos, d end
            end
        end
    end
    return bestPrompt, bestPos
end

task.spawn(function()
    while true do
        task.wait(0.35)
        if Config.autoRace then
            local ok, err = pcall(runAutoRace)
            if not ok then
                farmStatus = "Error Race: " .. tostring(err):sub(1, 24)
                task.wait(1.5)
            end
        elseif Config.autoDelivery then
            local ok, err = pcall(function()
                local active, dui = isOrderActive()
                if not active then
                    acceptOrder(dui)
                else
                    local pr, pos = findTargetPad(dui)
                    if pr and pos then
                        farmStatus = "Entregando pedido..."
                        moveTo(pos)
                        task.wait(0.25)
                        firePrompt(pr)
                        task.wait(0.6)
                    else
                        farmStatus = "Buscando Pad activo..."
                        task.wait(1)
                    end
                end
            end)
            if not ok then
                farmStatus = "Error Deliv: " .. tostring(err):sub(1, 24)
                task.wait(1.5)
            end
        else
            farmStatus = "Inactivo"
        end
    end
end)

-- ============================================================
-- [5] GUI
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
Root.Size = UDim2.fromOffset(275, 360)
Root.Position = UDim2.new(0, 24, 0, 60)
Root.BackgroundColor3 = C_BG
Root.BorderSizePixel = 0
Root.Active = true
Root.Parent = Gui
local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(0, 8); rc.Parent = Root
local rs = Instance.new("UIStroke"); rs.Color = Color3.fromRGB(50,55,65); rs.Parent = Root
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

section("Auto Race Farm (Carreras)")
toggleRow("Auto Carreras (Time Trial)", "autoRace")
local raceBtn
local function formatRaceBtn()
    local r = getRaceByName(Config.selectedRace)
    return r and string.format("Pista: %s ($%d)", r.name, r.reward) or ("Pista: " .. Config.selectedRace)
end
local raceIdx = 1
for i, r in ipairs(Races) do if r.name == Config.selectedRace then raceIdx = i end end
raceBtn = buttonRow(formatRaceBtn(), function()
    if #Races == 0 then Races = scanRaces() end
    if #Races == 0 then return end
    raceIdx = (raceIdx % #Races) + 1
    Config.selectedRace = Races[raceIdx].name
    raceBtn.Text = formatRaceBtn()
    saveConfig()
end)

toggleRow("TP Instantáneo (vs Suave)", "instantTP")
sliderRow("Velocidad viaje", "travelSpeed", 40, 280, 10)
sliderRow("Delay Checkpoint (s)", "cpDelay", 0.05, 0.5, 0.05)

local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, 0, 0, 18)
statusLbl.BackgroundTransparency = 1
statusLbl.Text = "Estado: Inactivo"
statusLbl.Font = FONT
statusLbl.TextSize = 11
statusLbl.TextColor3 = C_SUB
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.Parent = Body

task.spawn(function()
    while Gui.Parent do
        statusLbl.Text = "Estado: " .. farmStatus
        task.wait(0.35)
    end
end)

section("Auto Delivery (Opcional)")
toggleRow("Auto Entregas (Delivery)", "autoDelivery")

section("Moto Mods")
toggleRow("Top Speed Boost", "bikeBoost")
sliderRow("Velocidad Máx (KPH)", "bikeSpeed", 250, 600, 10)
toggleRow("Anti-DeathWobble", "antiWobble")
toggleRow("Sin pinchazos (No Blowout)", "noBlowout")
toggleRow("Gasolina infinita", "infFuel")

section("Teleports")
buttonRow("Ir a carrera seleccionada", function()
    task.spawn(function()
        local r = getRaceByName(Config.selectedRace)
        if r and r.start then
            moveTo(r.start:IsA("BasePart") and r.start.Position or r.start:GetPivot().Position)
        end
    end)
end)

section("Sistema")
buttonRow("Unload script", function()
    if getgenv().VortexTR and getgenv().VortexTR.Unload then
        getgenv().VortexTR.Unload()
    end
end, Color3.fromRGB(80, 30, 40))

local function unload()
    Config.autoRace = false
    Config.autoDelivery = false
    Config.bikeBoost = false
    pcall(stepBikeMods)
    for _, c in ipairs(Connections) do pcall(function() c:Disconnect() end) end
    Connections = {}
    pcall(function() Gui:Destroy() end)
    getgenv().VortexTR = nil
end

getgenv().VortexTR = { Unload = unload }
print("[Vortex TR Legacy] loaded")
