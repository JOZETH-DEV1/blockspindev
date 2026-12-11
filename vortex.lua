--[[
    Vortex v6 — BlockSpin (Delta)
    Correcciones vs v5:
      · GUI completa incluida (v5 la tenía como placeholder → script
        ejecutaba en silencio sin menu).
      · Aimbot: verifica LOS al punto PREDICHO. Si la predicción cruza
        una pared, cae al head sin predecir. Antes aimaba a través de
        estructuras porque el dot rojo quedaba del otro lado del muro.
      · Underground: noclip continuo en Stepped, plataforma sigue al
        jugador, salida con Tween (v5 ya lo tenía, se mantiene).
]]

print("[Vortex] iniciando...")
if getgenv().Vortex and type(getgenv().Vortex) == "table" and getgenv().Vortex.Unload then
    pcall(getgenv().Vortex.Unload)
end

local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")
local Workspace         = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")
local HttpService       = game:GetService("HttpService")
local LocalPlayer       = Players.LocalPlayer
if not LocalPlayer then
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LocalPlayer = Players.LocalPlayer
end

-- ============================================================
-- [1] SHIELD (ligero, sin mutar módulos del juego)
-- ============================================================
local Shield = {}

-- ============================================================
-- [2] STATE / CONFIG
-- ============================================================
local Connections = {}
local Drawings    = {}
local Tracked     = {}
local Info        = { cache = {} }
local Whitelist   = {}
local CurrentTarget = nil
local LastAimPos    = nil
local VortexGui     = nil

local Config = {
    espEnabled = false, espBox = true, espName = true, espDist = true,
    espHealth = true, espChams = false, espTeamCheck = true,
    espMaxDist = 2000, espInventory = false, espRarityColors = true,
    aimEnabled = false, silentAim = false, aimKey = Enum.KeyCode.E, aimAlwaysOn = true,
    aimFOV = 180, aimShowFOV = true, aimSmooth = 1.0, aimPart = "Head",
    aimWallCheck = true, aimSafeZoneCheck = true, aimPrediction = 0, aimBulletSpeed = 300,
    hitboxEnabled = false, hitboxScale = 2.5, hitboxVisibleOnly = true,
    voidEnabled = false, voidDepth = 6.5,
    carBoostEnabled = false, carBoostSpeed = 110, antiCrash = false,
    carHudEnabled = false, carHudEditMode = false, carHudSize = 68, carHudScale = 1.15, carHudSteer = 2.0,
    antiRagdoll = false,
    speedEnabled = false, walkSpeed = 28, slideMode = true,
    jumpEnabled = false, jumpPower = 38,
    autoMinigame = false,
}

local CFG_FILE = "vortex_blockspin_cfg.json"
local customArrowPos = nil

local function saveConfig()
    if not writefile then return end
    local data = { cfg = {}, wl = {} }
    for k, v in pairs(Config) do
        if k ~= "voidEnabled" and k ~= "carHudEditMode" then
            local tv = type(v)
            if tv == "boolean" or tv == "number" or tv == "string" then
                data.cfg[k] = v
            end
        end
    end
    if customArrowPos then
        data.arrowPos = { customArrowPos.X.Scale, customArrowPos.X.Offset, customArrowPos.Y.Scale, customArrowPos.Y.Offset }
    end
    for uid, on in pairs(Whitelist) do
        if on then table.insert(data.wl, uid) end
    end
    pcall(function()
        writefile(CFG_FILE, HttpService:JSONEncode(data))
    end)
end

local function loadConfig()
    if not (isfile and readfile) then return end
    local okExists, exists = pcall(isfile, CFG_FILE)
    if not (okExists and exists) then return end
    local okRead, raw = pcall(readfile, CFG_FILE)
    if not (okRead and type(raw) == "string" and raw ~= "") then return end
    local okDec, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not (okDec and type(data) == "table") then return end
    if type(data.cfg) == "table" then
        for k, v in pairs(data.cfg) do
            if Config[k] ~= nil and k ~= "voidEnabled" and k ~= "carHudEditMode" and type(v) == type(Config[k]) then
                Config[k] = v
            end
        end
    end
    if type(data.arrowPos) == "table" and #data.arrowPos == 4 then
        customArrowPos = UDim2.new(data.arrowPos[1], data.arrowPos[2], data.arrowPos[3], data.arrowPos[4])
    end
    if type(data.wl) == "table" then
        for _, uid in ipairs(data.wl) do
            if type(uid) == "number" then Whitelist[uid] = true end
        end
    end
end
pcall(loadConfig)
local function track(c) table.insert(Connections, c); return c end
local function cam() return Workspace.CurrentCamera end

local function newDrawing(class, props)
    local d = Drawing.new(class)
    for k, v in pairs(props or {}) do pcall(function() d[k] = v end) end
    table.insert(Drawings, d); return d
end

local function removeDrawing(d)
    pcall(function() d:Remove() end)
    for i = #Drawings, 1, -1 do
        if Drawings[i] == d then table.remove(Drawings, i) end
    end
end

local function isAlive(plr)
    local char = plr and plr.Character
    if not char then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    return hum and hum.Health > 0
end

local function getPart(plr, name)
    return plr and plr.Character and plr.Character:FindFirstChild(name) or nil
end

local function sameTeam(a, b)
    return a and a.Team and b and b.Team and a.Team == b.Team or false
end

local function isProtected(plr)
    if not plr then return false end
    if plr:GetAttribute("IsInSafeZone") or plr:GetAttribute("IsSafeZoneProtected") then
        return true
    end
    local char = plr.Character
    if char and char:GetAttribute("IsSpawnProtected") then
        return true
    end
    return false
end

local raycastGuard = false
local function raycastClear(origin, targetPos, ignoreList)
    local p = RaycastParams.new()
    p.FilterType = Enum.RaycastFilterType.Exclude
    p.FilterDescendantsInstances = ignoreList
    p.RespectCanCollide = true
    local dir = targetPos - origin
    raycastGuard = true
    local res = Workspace:Raycast(origin, dir, p)
    raycastGuard = false
    return res == nil
end

local function getCharVehicle(char)
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local seat = hum and hum.SeatPart
    if not seat then return nil end
    return seat:FindFirstAncestorOfClass("Model") or seat
end

local function buildLOSIgnore(targetChar)
    local list = {}
    local localChar = LocalPlayer.Character
    if targetChar then
        table.insert(list, targetChar)
        local tv = getCharVehicle(targetChar)
        if tv then table.insert(list, tv) end
    end
    if localChar then
        table.insert(list, localChar)
        local lv = getCharVehicle(localChar)
        if lv then table.insert(list, lv) end
    end
    return list
end

local function hasLOS(char)
    local head = char and char:FindFirstChild("Head")
    local torso = char and char:FindFirstChild("UpperTorso")
    local c = cam()
    if not c then return false end
    local ig = buildLOSIgnore(char)
    if head and raycastClear(c.CFrame.Position, head.Position, ig) then return true end
    if torso and raycastClear(c.CFrame.Position, torso.Position, ig) then return true end
    return false
end

local function losToPoint(targetChar, point)
    local c = cam()
    if not c then return false end
    return raycastClear(c.CFrame.Position, point, buildLOSIgnore(targetChar))
end

-- ============================================================
-- [3] PLAYER DATA
-- ============================================================
local MONEY_KEYS    = {"cash", "money", "coin", "balance", "bank", "bucks", "dollar"}
local MONEY_EXCLUDE = {"stamp", "time", "last", "cooldown", "percent", "increase", "max", "tries", "rate", "delay"}
local INV_FOLDERS   = {"Inventory", "Items", "Tools", "Weapons", "Hotbar", "Equipped", "Holster"}
local DATA_ROOTS    = {"PlayerData", "Players", "Data", "Profiles", "Stats", "UserData", "ClientData"}

local RARITY_RANK = {
    Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5, Omega = 6,
}
local RARITY_COLOR = {
    Common    = Color3.fromRGB(210, 215, 225),
    Uncommon  = Color3.fromRGB(80, 255, 110),
    Rare      = Color3.fromRGB(70, 160, 255),
    Epic      = Color3.fromRGB(190, 80, 255),
    Legendary = Color3.fromRGB(255, 195, 40),
    Omega     = Color3.fromRGB(255, 50, 90),
}

local function extractAssetId(img)
    if type(img) ~= "string" or img == "" then return nil end
    return img:match("%d+") or img
end

-- Mapas desde ReplicatedStorage.Items (AssetId/Descripción/Mesh -> Nombre real y Rareza)
local ItemByImage, ItemByDesc, ItemByMesh, RarityByImage, RarityByName = {}, {}, {}, {}, {}
do
    local itemsRoot = ReplicatedStorage:FindFirstChild("Items")
    if itemsRoot then
        for _, cat in ipairs(itemsRoot:GetChildren()) do
            for _, item in ipairs(cat:GetChildren()) do
                local imgKey = extractAssetId(item:GetAttribute("ImageId"))
                local rar    = item:GetAttribute("RarityName")
                local desc   = item:GetAttribute("Description")
                if type(rar) == "string" and RARITY_RANK[rar] then
                    if not RarityByName[item.Name] then RarityByName[item.Name] = rar end
                    if imgKey and not RarityByImage[imgKey] then
                        RarityByImage[imgKey] = rar
                    end
                end
                if imgKey and not ItemByImage[imgKey] then
                    ItemByImage[imgKey] = item.Name
                end
                if type(desc) == "string" and desc ~= "" and not ItemByDesc[desc] then
                    ItemByDesc[desc] = item.Name
                end
                for _, d in ipairs(item:GetDescendants()) do
                    if d:IsA("MeshPart") and d.Name ~= "Handle" and not ItemByMesh[d.Name] then
                        ItemByMesh[d.Name] = item.Name
                    end
                end
            end
        end
    end
end

local function resolveToolInfo(tool)
    if tool:GetAttribute("Locked") == true or tool:GetAttribute("JobTool") == true then
        return "Fists", "Common"
    end
    local name
    local attrName = tool:GetAttribute("ItemName") or tool:GetAttribute("DisplayName") or tool:GetAttribute("Name")
    if type(attrName) == "string" and attrName ~= "" then
        name = attrName
    end
    local imgKey = extractAssetId(tool:GetAttribute("ImageId"))
    if not name and imgKey and ItemByImage[imgKey] then
        name = ItemByImage[imgKey]
    end
    local desc = tool:GetAttribute("Description")
    if not name and type(desc) == "string" and desc ~= "I HAVE NUTHINGGGGGGG" and ItemByDesc[desc] then
        name = ItemByDesc[desc]
    end
    if not name then
        for _, d in ipairs(tool:GetDescendants()) do
            if d:IsA("MeshPart") and ItemByMesh[d.Name] then
                name = ItemByMesh[d.Name]
                break
            end
        end
    end
    if not name then
        for _, d in ipairs(tool:GetDescendants()) do
            if d:IsA("MeshPart") and d.Name:find("Meshes/", 1, true) then
                local raw = d.Name:match("Meshes/([^_%.]+)")
                if raw and raw ~= "" then
                    name = raw:sub(1, 1):upper() .. raw:sub(2)
                    break
                end
            end
        end
    end

    local rar = tool:GetAttribute("RarityName")
    if not name then
        if tonumber(tool.Name) == nil then
            name = tool.Name
        elseif rar or tool:GetAttribute("ItemGUID") or tool:GetAttribute("RarityPrice") then
            name = tool:GetAttribute("AmmoType") or "Item"
        else
            return nil, nil
        end
    end

    if type(rar) ~= "string" or not RARITY_RANK[rar] then
        rar = (imgKey and RarityByImage[imgKey]) or RarityByName[name]
    end
    return name, rar
end

local function matchesAny(str, keys)
    local low = str:lower()
    for _, k in ipairs(keys) do
        if low:find(k, 1, true) then return true end
    end
    return false
end

local function getDataContainers(plr)
    local list = { plr }
    if plr.Character then table.insert(list, plr.Character) end
    local uid = tostring(plr.UserId)
    for _, rootName in ipairs(DATA_ROOTS) do
        local root = ReplicatedStorage:FindFirstChild(rootName)
        if root then
            local node = root:FindFirstChild(plr.Name) or root:FindFirstChild(uid)
            if node then table.insert(list, node) end
        end
    end
    return list
end

local function isValidMoneyValue(name, val)
    if type(val) ~= "number" or val < 0 or val >= 1e9 then return false end
    return matchesAny(name, MONEY_KEYS) and not matchesAny(name, MONEY_EXCLUDE)
end

local function readMoney(plr)
    local ls = plr:FindFirstChild("leaderstats")
    if ls then
        for _, v in ipairs(ls:GetChildren()) do
            if v:IsA("ValueBase") and isValidMoneyValue(v.Name, v.Value) then
                return v.Value
            end
        end
    end
    for _, container in ipairs(getDataContainers(plr)) do
        for attr, val in pairs(container:GetAttributes()) do
            if isValidMoneyValue(attr, val) then return val end
        end
        for _, child in ipairs(container:GetChildren()) do
            if child:IsA("ValueBase") and isValidMoneyValue(child.Name, child.Value) then
                return child.Value
            end
        end
    end
    return nil
end

local function addItem(out, seen, label)
    if label and label ~= "" and not seen[label] then
        seen[label] = true
        table.insert(out, label)
    end
end

local function readInventory(plr)
    local out, seen = {}, {}
    local bestRarity, bestRank = nil, 0

    local function considerRarity(rar, rawName)
        local r = rar or (rawName and RarityByName[rawName])
        local rk = r and RARITY_RANK[r] or 0
        if rk > bestRank then
            bestRank = rk
            bestRarity = r
        end
    end

    -- 1. Tool equipado en Character (siempre replica a todos los clientes)
    if plr.Character then
        for _, obj in ipairs(plr.Character:GetChildren()) do
            if obj:IsA("Tool") then
                local tName, tRar = resolveToolInfo(obj)
                if tName and tName ~= "Fists" then
                    considerRarity(tRar, tName)
                    addItem(out, seen, "[Eq] " .. tName)
                end
            end
        end
    end

    -- 2. Backpack (replica para LocalPlayer o si el juego lo expone)
    local bp = plr:FindFirstChildOfClass("Backpack")
    if bp then
        for _, tool in ipairs(bp:GetChildren()) do
            if tool:IsA("Tool") then
                local tName, tRar = resolveToolInfo(tool)
                if tName and tName ~= "Fists" then
                    considerRarity(tRar, tName)
                    addItem(out, seen, tName)
                end
            end
        end
    end

    -- 3. Carpetas adicionales en Player, Character y ReplicatedStorage
    for _, container in ipairs(getDataContainers(plr)) do
        for _, folderName in ipairs(INV_FOLDERS) do
            local inv = container:FindFirstChild(folderName)
            if inv then
                for _, item in ipairs(inv:GetChildren()) do
                    if item:IsA("Tool") then
                        local tName, tRar = resolveToolInfo(item)
                        if tName and tName ~= "Fists" then
                            considerRarity(tRar, tName)
                            addItem(out, seen, tName)
                        end
                    elseif item:IsA("Model") and tonumber(item.Name) == nil then
                        addItem(out, seen, item.Name)
                    elseif item:IsA("StringValue") and item.Value ~= "" and tonumber(item.Value) == nil then
                        addItem(out, seen, item.Value)
                    elseif (item:IsA("IntValue") or item:IsA("NumberValue")) and tonumber(item.Name) == nil then
                        addItem(out, seen, string.format("%s×%s", item.Name, tostring(item.Value)))
                    elseif (item:IsA("Folder") or item:IsA("Configuration")) and tonumber(item.Name) == nil then
                        local amt = item:GetAttribute("Amount") or item:GetAttribute("Count") or item:GetAttribute("Quantity")
                        addItem(out, seen, amt and (item.Name .. "×" .. tostring(amt)) or item.Name)
                    end
                end
            end
        end
    end

    return out, bestRarity
end

local function refreshInfo(plr)
    local items, bestRarity = readInventory(plr)
    Info.cache[plr] = {
        money = readMoney(plr),
        items = items,
        bestRarity = bestRarity,
        bestColor = bestRarity and RARITY_COLOR[bestRarity] or nil,
    }
end

local function debugDumpPlayer(plr)
    if not plr then return end
    print("=== [Vortex Debug] " .. plr.Name .. " ===")
    for _, c in ipairs(getDataContainers(plr)) do
        print("Container:", c:GetFullName())
        for k, v in pairs(c:GetAttributes()) do
            print("  Attr:", k, "=", tostring(v))
        end
        for _, ch in ipairs(c:GetChildren()) do
            print("  Child:", ch.Name, "(" .. ch.ClassName .. ")")
        end
    end
end

-- ============================================================
-- [4] ESP
-- ============================================================
local ESP = {}

function ESP.createEntry()
    return {
        boxFill = newDrawing("Square", { Thickness = 1,   Filled = true,  Transparency = 0.12, Color = Color3.new(0,0,0), Visible = false }),
        boxOut  = newDrawing("Square", { Thickness = 3,   Filled = false, Color = Color3.new(0,0,0), Visible = false }),
        box     = newDrawing("Square", { Thickness = 1.4, Filled = false, Visible = false }),
        hpBg    = newDrawing("Square", { Thickness = 1,   Filled = true,  Color = Color3.new(0,0,0), Visible = false }),
        hpBar   = newDrawing("Square", { Thickness = 1,   Filled = true,  Color = Color3.fromRGB(80,255,120), Visible = false }),
        name    = newDrawing("Text",   { Size = 14, Font = 2, Center = true, Outline = true, OutlineColor = Color3.new(0,0,0), Color = Color3.fromRGB(255,255,255), Visible = false }),
        dist    = newDrawing("Text",   { Size = 12, Font = 2, Center = true, Outline = true, OutlineColor = Color3.new(0,0,0), Color = Color3.fromRGB(220,220,220), Visible = false }),
        hp      = newDrawing("Text",   { Size = 12, Font = 2, Center = true, Outline = true, OutlineColor = Color3.new(0,0,0), Color = Color3.fromRGB(120,255,120), Visible = false }),
        money   = newDrawing("Text",   { Size = 12, Font = 2, Center = true, Outline = true, OutlineColor = Color3.new(0,0,0), Color = Color3.fromRGB(255,215,80), Visible = false }),
        items   = newDrawing("Text",   { Size = 13, Font = 2, Center = true, Outline = true, OutlineColor = Color3.new(0,0,0), Color = Color3.fromRGB(210,215,225), Visible = false }),
    }
end

function ESP.destroy(plr)
    local t = Tracked[plr]
    if not t then return end
    if t.cham then pcall(function() t.cham:Destroy() end) end
    if t.esp then for _, d in pairs(t.esp) do removeDrawing(d) end end
    Tracked[plr] = nil
end

function ESP.update(plr)
    local t = Tracked[plr]
    if not t then return end

    local show = Config.espEnabled and isAlive(plr) and plr ~= LocalPlayer
        and not (Config.espTeamCheck and sameTeam(plr, LocalPlayer))

    if not show then
        for _, d in pairs(t.esp) do d.Visible = false end
        if t.cham and t.cham.Parent then pcall(function() t.cham:Destroy() end) t.cham = nil end
        return
    end

    local char = plr.Character
    local hrp  = char and char:FindFirstChild("HumanoidRootPart")
    local head = char and char:FindFirstChild("Head")
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    if not (hrp and head and hum) then
        for _, d in pairs(t.esp) do d.Visible = false end
        return
    end

    local hs, onH = cam():WorldToViewportPoint(head.Position + Vector3.new(0, 0.75, 0))
    local fs, onF = cam():WorldToViewportPoint(hrp.Position - Vector3.new(0, 3, 0))
    local dist = (cam().CFrame.Position - hrp.Position).Magnitude

    if not (onH and onF) or dist > Config.espMaxDist then
        for _, d in pairs(t.esp) do d.Visible = false end
        return
    end

    local hv, fv = Vector2.new(hs.X, hs.Y), Vector2.new(fs.X, fs.Y)
    local h = math.abs(fv.Y - hv.Y)
    local w = h * 0.55
    local yCursor = hv.Y + h + 2
    local data = Info.cache[plr]
    local rarColor = (Config.espRarityColors and data and data.bestColor) or nil
    local hpPct = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
    local boxColor = rarColor or (hpPct < 0.3 and Color3.fromRGB(255,60,60) or Color3.fromRGB(255,255,255))

    t.esp.boxFill.Visible  = Config.espBox
    t.esp.boxFill.Position = Vector2.new(hv.X - w/2, hv.Y)
    t.esp.boxFill.Size     = Vector2.new(w, h)
    t.esp.boxFill.Color    = boxColor

    t.esp.boxOut.Visible  = Config.espBox
    t.esp.boxOut.Position = Vector2.new(hv.X - w/2, hv.Y)
    t.esp.boxOut.Size     = Vector2.new(w, h)

    t.esp.box.Visible  = Config.espBox
    t.esp.box.Position = Vector2.new(hv.X - w/2, hv.Y)
    t.esp.box.Size     = Vector2.new(w, h)
    t.esp.box.Color    = boxColor

    local showBar = Config.espBox and Config.espHealth
    t.esp.hpBg.Visible  = showBar
    t.esp.hpBar.Visible = showBar
    if showBar then
        local bx = hv.X - w/2 - 6
        local fillH = math.max(1, h * hpPct)
        t.esp.hpBg.Position  = Vector2.new(bx - 1, hv.Y - 1)
        t.esp.hpBg.Size      = Vector2.new(4, h + 2)
        t.esp.hpBar.Position = Vector2.new(bx, hv.Y + (h - fillH))
        t.esp.hpBar.Size     = Vector2.new(2, fillH)
        t.esp.hpBar.Color    = Color3.fromRGB(math.floor(255 * (1 - hpPct)), math.floor(255 * hpPct), 70)
    end

    t.esp.name.Visible  = Config.espName or Config.espDist
    t.esp.name.Text     = (Config.espName and plr.Name or "") .. (Config.espDist and string.format(" [%dm]", math.floor(dist)) or "")
    t.esp.name.Color    = rarColor or Color3.fromRGB(255,255,255)
    t.esp.name.Position = Vector2.new(hv.X, hv.Y - 17)

    t.esp.dist.Visible  = false

    t.esp.hp.Visible  = Config.espHealth and not Config.espBox
    t.esp.hp.Text     = string.format("HP %d", math.floor(hum.Health))
    t.esp.hp.Position = Vector2.new(hv.X, yCursor)
    if t.esp.hp.Visible then yCursor = yCursor + 14 end

    if Config.espInventory then
        if data and data.money then
            t.esp.money.Visible = true
            t.esp.money.Text    = "$" .. tostring(data.money)
            t.esp.money.Position = Vector2.new(hv.X, yCursor)
            yCursor = yCursor + 14
        else
            t.esp.money.Visible = false
        end

        if data and data.items and #data.items > 0 then
            t.esp.items.Visible = true
            t.esp.items.Color   = rarColor or Color3.fromRGB(180,220,255)
            local shown = {}
            for i = 1, math.min(4, #data.items) do table.insert(shown, data.items[i]) end
            local txt = table.concat(shown, ", ")
            if #data.items > 4 then txt = txt .. " +" .. (#data.items - 4) end
            if data.bestRarity and data.bestRarity ~= "Common" then
                txt = "[" .. data.bestRarity .. "] " .. txt
            end
            t.esp.items.Text = txt
            t.esp.items.Position = Vector2.new(hv.X, yCursor)
        else
            t.esp.items.Visible = false
        end
    else
        t.esp.money.Visible = false
        t.esp.items.Visible = false
    end

    if Config.espChams then
        local chamColor = rarColor or Color3.fromRGB(255,70,70)
        if not (t.cham and t.cham.Parent) then
            local hl = Instance.new("Highlight")
            hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            hl.FillTransparency = 0.72
            hl.OutlineTransparency = 0
            hl.Adornee = char
            hl.Parent = char
            t.cham = hl
        end
        t.cham.FillColor    = chamColor
        t.cham.OutlineColor = chamColor
    elseif t.cham and t.cham.Parent then
        pcall(function() t.cham:Destroy() end)
        t.cham = nil
    end
end

for _, p in ipairs(Players:GetPlayers()) do
    if p ~= LocalPlayer then Tracked[p] = { esp = ESP.createEntry() } end
end
track(Players.PlayerAdded:Connect(function(p)
    if p ~= LocalPlayer then Tracked[p] = { esp = ESP.createEntry() } end
end))
track(Players.PlayerRemoving:Connect(ESP.destroy))

-- ============================================================
-- [5] AIMBOT
-- ============================================================
local aimDot    = newDrawing("Circle", { Thickness = 2, Radius = 6, Filled = false, Visible = false, Color = Color3.fromRGB(255,80,80) })
local fovCircle = newDrawing("Circle", { Thickness = 1.5, Radius = 150, Filled = false, Visible = false, Color = Color3.fromRGB(124,92,255) })

local function predictAimPos(targetPart)
    local pos = targetPart.Position
    local char = targetPart.Parent
    local pred = Config.aimPrediction
    if pred <= 0 and char and getCharVehicle(char) ~= nil then
        pred = 0.06
    end
    if pred <= 0 then return pos end
    local dist = (pos - cam().CFrame.Position).Magnitude
    local t    = dist / math.max(Config.aimBulletSpeed, 50)
    return pos + targetPart.AssemblyLinearVelocity * (t * pred)
end

local function isTargetValid(part, maxFov)
    if not (part and part.Parent) then return false, math.huge end
    local plr = Players:GetPlayerFromCharacter(part.Parent)
    if not (plr and plr ~= LocalPlayer and isAlive(plr)) then return false, math.huge end
    if Whitelist[plr.UserId] then return false, math.huge end
    if Config.espTeamCheck and sameTeam(plr, LocalPlayer) then return false, math.huge end
    if Config.aimSafeZoneCheck and isProtected(plr) then return false, math.huge end

    local c = cam()
    if not c then return false, math.huge end
    local s, on = c:WorldToViewportPoint(part.Position)
    if not (on and s.Z > 0) then return false, math.huge end
    local center = Vector2.new(c.ViewportSize.X/2, c.ViewportSize.Y/2)
    local d = (Vector2.new(s.X, s.Y) - center).Magnitude
    if d > maxFov then return false, math.huge end
    if Config.aimWallCheck and not hasLOS(part.Parent) then return false, math.huge end
    return true, d
end

local function pickTarget()
    -- Mantiene el objetivo actual mientras siga vivo, en FOV y visible (evita saltos cuando hay mucha gente)
    if CurrentTarget then
        local ok = isTargetValid(CurrentTarget, Config.aimFOV * 1.15)
        if ok then return CurrentTarget end
    end

    local c = cam()
    if not c then return nil end
    local camPos = c.CFrame.Position
    local best, bestScore = nil, math.huge
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and isAlive(p)
            and not Whitelist[p.UserId]
            and not (Config.espTeamCheck and sameTeam(p, LocalPlayer))
            and not (Config.aimSafeZoneCheck and isProtected(p)) then
            local part = getPart(p, Config.aimPart)
            if part then
                local ok, d = isTargetValid(part, Config.aimFOV)
                if ok then
                    local worldDist = (part.Position - camPos).Magnitude
                    local score = d + worldDist * 0.25
                    if score < bestScore then
                        best, bestScore = part, score
                    end
                end
            end
        end
    end
    return best
end

local function stepAimbot()
    local c = cam()
    local active = Config.aimEnabled or Config.silentAim
    if c and active and Config.aimShowFOV then
        fovCircle.Position = Vector2.new(c.ViewportSize.X/2, c.ViewportSize.Y/2)
        fovCircle.Radius   = Config.aimFOV
        fovCircle.Visible  = true
    else
        fovCircle.Visible = false
    end

    if not active then
        aimDot.Visible = false; CurrentTarget = nil; LastAimPos = nil; return
    end
    local keyHeld = Config.aimAlwaysOn or UserInputService:IsKeyDown(Config.aimKey)
    if not keyHeld then aimDot.Visible = false; CurrentTarget = nil; LastAimPos = nil; return end

    local target = pickTarget()
    if not target then aimDot.Visible = false; CurrentTarget = nil; LastAimPos = nil; return end
    CurrentTarget = target

    local aimPos = predictAimPos(target)
    -- Si la predicción cruza una pared, retrocede al head sin predecir.
    if Config.aimWallCheck and target.Parent then
        if not losToPoint(target.Parent, aimPos) then
            aimPos = target.Position
        end
    end
    LastAimPos = aimPos

    if Config.aimEnabled then
        local goal = CFrame.lookAt(c.CFrame.Position, aimPos)
        local alpha = math.clamp(Config.aimSmooth, 0.05, 1)
        c.CFrame   = alpha >= 0.99 and goal or c.CFrame:Lerp(goal, alpha)
    end

    local s, on = c:WorldToViewportPoint(aimPos)
    if on and s.Z > 0 then
        aimDot.Position = Vector2.new(s.X, s.Y); aimDot.Visible = true
    else
        aimDot.Visible = false
    end
end
RunService:BindToRenderStep("VortexAimbot", Enum.RenderPriority.Last.Value + 500, stepAimbot)
track(RunService.RenderStepped:Connect(stepAimbot))

-- Hook único __namecall (seguro en Delta; redirige Raycast de bala >= 120 studs e ignora el carro del objetivo)
if hookmetamethod then
    pcall(function()
        local oldNamecall
        oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
            local method = getnamecallmethod()
            if method == "Kick" then return end

            if not raycastGuard and Config.silentAim and CurrentTarget and CurrentTarget.Parent and not checkcaller() then
                if self == Workspace and method == "Raycast" then
                    local origin, dir, params = ...
                    if typeof(origin) == "Vector3" and typeof(dir) == "Vector3" and dir.Magnitude >= 120 and params ~= nil then
                        local aimPos = LastAimPos or CurrentTarget.Position
                        local newDir = (aimPos - origin).Unit * dir.Magnitude
                        local tv = getCharVehicle(CurrentTarget.Parent)
                        if tv and typeof(params) == "RaycastParams" and params.FilterType == Enum.RaycastFilterType.Exclude then
                            local okP, np = pcall(function()
                                local p = RaycastParams.new()
                                p.FilterType = params.FilterType
                                p.IgnoreWater = params.IgnoreWater
                                p.RespectCanCollide = params.RespectCanCollide
                                p.CollisionGroup = params.CollisionGroup
                                local f = params.FilterDescendantsInstances
                                table.insert(f, tv)
                                p.FilterDescendantsInstances = f
                                return p
                            end)
                            if okP and np then
                                return oldNamecall(self, origin, newDir, np)
                            end
                        end
                        return oldNamecall(self, origin, newDir, params)
                    end
                end
            end
            return oldNamecall(self, ...)
        end))
    end)
end

-- Hook limpio a Core.Net.send para shoot_gun (sin hookfunction sobre FireServer)
pcall(function()
    local Net = require(ReplicatedStorage.Modules.Core.Net)
    if type(Net) == "table" then
        for _, fnName in ipairs({"send", "Send"}) do
            if type(Net[fnName]) == "function" then
                local origSend = Net[fnName]
                Net[fnName] = function(...)
                    local args = {...}
                    if Config.silentAim and CurrentTarget and CurrentTarget.Parent and args[1] == "shoot_gun" then
                        local aimPos = LastAimPos or CurrentTarget.Position
                        if typeof(args[3]) == "CFrame" then
                            args[3] = CFrame.lookAt(args[3].Position, aimPos)
                        end
                        if type(args[4]) == "table" and typeof(args[3]) == "CFrame" then
                            local norm = (args[3].Position - aimPos).Unit
                            for _, pellet in pairs(args[4]) do
                                if type(pellet) == "table" then
                                    for _, hit in pairs(pellet) do
                                        if type(hit) == "table" and hit.Instance then
                                            hit.Instance = CurrentTarget
                                            hit.Position = aimPos
                                            hit.Normal   = norm
                                        end
                                    end
                                end
                            end
                        end
                        return origSend(table.unpack(args))
                    end
                    return origSend(...)
                end
            end
        end
    end
end)

-- ============================================================
-- [6] HITBOX
-- ============================================================
-- ============================================================
-- [6] HITBOX (Head expander — funciona con hitscan/raycast)
-- ============================================================
local Hitbox = { orig = {} }
local function restoreHitbox(plr)
    local head = getPart(plr, "Head")
    local base = Hitbox.orig[plr]
    if head and base then
        pcall(function()
            head.Size = base.size
            head.Transparency = base.trans
            head.CanCollide = base.col
        end)
    end
    Hitbox.orig[plr] = nil
end
local function stepHitbox()
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and isAlive(plr)
            and not Whitelist[plr.UserId]
            and not (Config.espTeamCheck and sameTeam(plr, LocalPlayer))
            and not (Config.aimSafeZoneCheck and isProtected(plr)) then
            local char = plr.Character
            local head = char and char:FindFirstChild("Head")
            if head then
                if not Hitbox.orig[plr] then
                    Hitbox.orig[plr] = { size = head.Size, trans = head.Transparency, col = head.CanCollide }
                end
                local shouldExpand = Config.hitboxEnabled
                if shouldExpand and Config.hitboxVisibleOnly then
                    shouldExpand = hasLOS(char)
                end
                pcall(function()
                    if shouldExpand then
                        head.Size = Hitbox.orig[plr].size * Config.hitboxScale
                        head.Transparency = 0.7
                        head.CanCollide = false
                        head.Massless = true
                        head.CanQuery = true
                    else
                        head.Size = Hitbox.orig[plr].size
                        head.Transparency = Hitbox.orig[plr].trans
                        head.CanCollide = Hitbox.orig[plr].col
                    end
                end)
            end
        else restoreHitbox(plr) end
    end
end
track(RunService.Stepped:Connect(stepHitbox))
track(Players.PlayerRemoving:Connect(restoreHitbox))

-- ============================================================
-- [7] UNDERGROUND (descenso suave sin pelear con DoubleRig)
-- ============================================================
local Void = { active = false, platform = nil, baseY = nil, origY = nil, noclipConn = nil, car = nil, carCol = {} }

local function getSeatCar()
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    local seat = hum and hum.SeatPart
    if not seat then return nil, nil end
    local model = seat:FindFirstAncestorOfClass("Model")
    return model or seat, seat
end

local function setNoclip(char, enabled)
    if not char then return end
    for _, p in ipairs(char:GetDescendants()) do
        if p:IsA("BasePart") then
            pcall(function() p.CanCollide = enabled and true or false end)
        end
    end
end

local function isWheelPart(p)
    if p.Parent and p.Parent.Name == "Wheels" then return true end
    local n = p.Name:lower()
    return n:find("wheel", 1, true) or n:find("tire", 1, true) or n:find("rim", 1, true)
end

local function setCarNoclip(car, enabled)
    if not car then return end
    for _, p in ipairs(car:GetDescendants()) do
        if p:IsA("BasePart") then
            if not enabled then
                if Void.carCol[p] == nil then Void.carCol[p] = p.CanCollide end
                -- Mantiene colisión en las ruedas para que el carro ruede sobre VortexPlatform y no caiga al vacío
                pcall(function() p.CanCollide = isWheelPart(p) and true or false end)
            else
                local orig = Void.carCol[p]
                pcall(function() p.CanCollide = (orig ~= nil) and orig or true end)
            end
        end
    end
    if enabled then Void.carCol = {} end
end

function Void.enter()
    if Void.active then return end
    local char = LocalPlayer.Character
    local hrp  = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local car, seat = getSeatCar()
    Void.car = car
    local refPos = seat and seat.Position or hrp.Position
    Void.origY = refPos.Y
    Void.baseY = refPos.Y - Config.voidDepth

    setNoclip(char, false)
    if car then setCarNoclip(car, false) end

    if Void.noclipConn then Void.noclipConn:Disconnect() end
    Void.noclipConn = RunService.Stepped:Connect(function()
        if not Void.active then return end
        if LocalPlayer.Character then setNoclip(LocalPlayer.Character, false) end
        if Void.car and Void.car.Parent then setCarNoclip(Void.car, false) end
    end)

    if Void.platform then Void.platform:Destroy() end
    local plat = Instance.new("Part")
    plat.Name         = "VortexPlatform"
    plat.Size         = Vector3.new(500, 1, 500)
    plat.Position     = Vector3.new(refPos.X, Void.baseY - 3.5, refPos.Z)
    plat.Anchored     = true
    plat.CanCollide   = true
    plat.Transparency = 1
    plat.Parent       = Workspace
    Void.platform = plat

    Void.active = true
    if car and seat then
        local steps = 6
        local stepY = Config.voidDepth / steps
        for _ = 1, steps do
            if not Void.active or not car.Parent then break end
            car:PivotTo(car:GetPivot() * CFrame.new(0, -stepY, 0))
            seat.AssemblyLinearVelocity  = Vector3.zero
            seat.AssemblyAngularVelocity = Vector3.zero
            task.wait(0.03)
        end
    else
        local goal = CFrame.new(hrp.Position.X, Void.baseY, hrp.Position.Z) * (hrp.CFrame - hrp.CFrame.Position)
        local tw = TweenService:Create(hrp, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { CFrame = goal })
        tw:Play()
    end
end

function Void.exit()
    if not Void.active then return end
    Void.active = false
    local char = LocalPlayer.Character
    local hrp  = char and char:FindFirstChild("HumanoidRootPart")

    if Void.noclipConn then Void.noclipConn:Disconnect(); Void.noclipConn = nil end

    if Void.car and Void.car.Parent then
        local cur = Void.car:GetPivot()
        local dy = (Void.origY and (Void.origY + 2 - cur.Position.Y)) or Config.voidDepth + 2
        Void.car:PivotTo(cur * CFrame.new(0, dy, 0))
        setCarNoclip(Void.car, true)
    elseif hrp and Void.origY then
        local goal = CFrame.new(hrp.Position.X, Void.origY + 2, hrp.Position.Z) * (hrp.CFrame - hrp.CFrame.Position)
        local tw = TweenService:Create(hrp, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { CFrame = goal })
        tw:Play()
        tw.Completed:Wait()
    end
    if char then setNoclip(char, true) end
    if Void.platform then Void.platform:Destroy(); Void.platform = nil end
    Void.car = nil; Void.baseY = nil; Void.origY = nil
end

local CarOrigMotors = {}
local CarOrigWheels = {}
local MOTOR_ATTRS = {"forwardMaxSpeed", "nitroMaxSpeed", "acceleration", "nitroAcceleration", "maxSpeedTorque"}

local function restoreCarMotors(motors)
    local orig = motors and CarOrigMotors[motors]
    if not orig then return end
    for k, v in pairs(orig) do
        pcall(function() motors:SetAttribute(k, v) end)
    end
    CarOrigMotors[motors] = nil
end

local function restoreCarWheels(wheels)
    local orig = wheels and CarOrigWheels[wheels]
    if not orig then return end
    pcall(function()
        wheels:SetAttribute("slipThreshold", orig.slip)
        wheels:SetAttribute("staticFriction", orig.sf)
        wheels:SetAttribute("kineticFriction", orig.kf)
    end)
    CarOrigWheels[wheels] = nil
end

local function applyCarBoost(car, seat, char)
    local redress = car and car:FindFirstChild("Redress")
    if redress then
        pcall(function()
            redress:SetAttribute("redressMaxTorque", 1000000)
            redress:SetAttribute("redressResponsiveness", 50)
            redress:SetAttribute("maxTimeFlipped", 0)
        end)
    end

    local wheels = car and car:FindFirstChild("Wheels")
    if wheels then
        if not CarOrigWheels[wheels] then
            CarOrigWheels[wheels] = {
                slip = wheels:GetAttribute("slipThreshold"),
                sf   = wheels:GetAttribute("staticFriction"),
                kf   = wheels:GetAttribute("kineticFriction"),
            }
        end
        pcall(function()
            wheels:SetAttribute("slipThreshold", 40)
            wheels:SetAttribute("staticFriction", 0.8)
            wheels:SetAttribute("kineticFriction", 0.65)
            for _, w in ipairs(wheels:GetChildren()) do
                if w:IsA("BasePart") then
                    w.CustomPhysicalProperties = PhysicalProperties.new(1, 0.7, 0, 1, 1)
                end
            end
        end)
    end

    local motors = car and car:FindFirstChild("Motors")
    if motors then
        if not CarOrigMotors[motors] then
            local saved = {}
            for _, k in ipairs(MOTOR_ATTRS) do saved[k] = motors:GetAttribute(k) end
            CarOrigMotors[motors] = saved
        end
        local spd = Config.carBoostSpeed
        local baseTorque = tonumber(CarOrigMotors[motors].maxSpeedTorque) or 5000
        pcall(function()
            motors:SetAttribute("forwardMaxSpeed", spd)
            motors:SetAttribute("nitroMaxSpeed", spd + 20)
            motors:SetAttribute("acceleration", math.clamp(spd * 0.45, 45, 85))
            motors:SetAttribute("nitroAcceleration", math.clamp(spd * 0.6, 65, 110))
            motors:SetAttribute("maxSpeedTorque", math.max(baseTorque, 7500))
            motors:SetAttribute("_nitro", 1)
        end)
        return
    end
    -- Fallback si el vehículo no tiene carpeta Motors
    local thr = seat:IsA("VehicleSeat") and seat.ThrottleFloat or 0
    if math.abs(thr) < 0.05 then
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum and hum.MoveDirection.Magnitude > 0.1 then
            local dot = seat.CFrame.LookVector:Dot(hum.MoveDirection)
            if math.abs(dot) > 0.2 then thr = dot > 0 and 1 or -1 end
        end
    end
    if math.abs(thr) >= 0.05 then
        local fwd = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
        if fwd.Magnitude > 0.01 then
            fwd = fwd.Unit * (thr * Config.carBoostSpeed)
            seat.AssemblyLinearVelocity = Vector3.new(fwd.X, seat.AssemblyLinearVelocity.Y, fwd.Z)
        end
    end
end

local CoreNetMod, RagdollMod
local lastRagdollFix = 0
local origWalkSpeed, origJumpPower = nil, nil

local function getCoreNet()
    if CoreNetMod then return CoreNetMod end
    local ok, m = pcall(function() return require(ReplicatedStorage.Modules.Core.Net) end)
    if ok and type(m) == "table" then CoreNetMod = m end
    return CoreNetMod
end

local function stepAntiRagdoll(char)
    if not Config.antiRagdoll or not char then return end
    if os.clock() - lastRagdollFix < 0.25 then return end

    if not RagdollMod then
        local gm = ReplicatedStorage:FindFirstChild("Modules") and ReplicatedStorage.Modules:FindFirstChild("Game")
        local rm = gm and gm:FindFirstChild("Ragdoll")
        if rm then
            local ok, m = pcall(require, rm)
            if ok and type(m) == "table" then RagdollMod = m end
        end
    end

    local isRag = false
    if RagdollMod and type(RagdollMod.is_ragdolling) == "table" then
        isRag = RagdollMod.is_ragdolling[char] == true or RagdollMod.is_ragdolling[LocalPlayer] == true
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum and (hum.PlatformStand or hum:GetState() == Enum.HumanoidStateType.Ragdoll) then
        isRag = true
    end

    if isRag then
        lastRagdollFix = os.clock()
        local net = getCoreNet()
        local sendFn = net and (net.send or net.Send or net.fire or net.Fire)
        if type(sendFn) == "function" then
            pcall(sendFn, "end_ragdoll_early")
        end
        if RagdollMod and type(RagdollMod.clear_ragdoll) == "function" then
            pcall(RagdollMod.clear_ragdoll, char)
        end
    end
end

local carHudOrig = nil
local steerLeftHeld, steerRightHeld = false, false
local CarArrowFrame, LeftArrowBtn, RightArrowBtn, ArrowDragLabel = nil, nil, nil, nil
local arrowDrag, ctrlDrag = nil, nil

local function attachSimpleDrag(frame, onMoved)
    -- Overlay encima de los botones hijos para que el dedo siempre agarre el drag
    local overlay = Instance.new("TextButton")
    overlay.Name = "VortexDragOverlay"
    overlay.Size = UDim2.new(1, 0, 1, 0)
    overlay.BackgroundColor3 = Color3.fromRGB(124, 92, 255)
    overlay.BackgroundTransparency = 0.72
    overlay.BorderSizePixel = 0
    overlay.Text = "MOVER"
    overlay.Font = Enum.Font.GothamBold
    overlay.TextSize = 11
    overlay.TextColor3 = Color3.new(1, 1, 1)
    overlay.ZIndex = 20
    overlay.Active = true
    overlay.Parent = frame

    local dragging, startInput, startPos = false, nil, nil
    local c1 = overlay.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true; startInput = i.Position; startPos = frame.Position
        end
    end)
    local c2 = UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = i.Position - startInput
            frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
            if onMoved then onMoved(frame.Position) end
        end
    end)
    local c3 = UserInputService.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end)
    return {
        Destroy = function()
            c1:Disconnect(); c2:Disconnect(); c3:Disconnect()
            pcall(function() overlay:Destroy() end)
        end
    }
end

local function layoutCarArrows()
    if not (CarArrowFrame and LeftArrowBtn and RightArrowBtn) then return end
    local sz = Config.carHudSize
    local gap = 14
    CarArrowFrame.Size = UDim2.fromOffset(sz * 2 + gap, sz)
    if not customArrowPos and not Config.carHudEditMode then
        CarArrowFrame.Position = UDim2.new(0, 20, 1, -94)
    end
    LeftArrowBtn.Size = UDim2.fromOffset(sz, sz)
    LeftArrowBtn.Position = UDim2.fromOffset(0, 0)
    RightArrowBtn.Size = UDim2.fromOffset(sz, sz)
    RightArrowBtn.Position = UDim2.fromOffset(sz + gap, 0)
end

local function ensureCarArrows()
    if CarArrowFrame or not VortexGui then return end
    CarArrowFrame = Instance.new("Frame")
    CarArrowFrame.Name = "VortexCarArrows"
    CarArrowFrame.Position = customArrowPos or UDim2.new(0, 20, 1, -94)
    CarArrowFrame.BackgroundColor3 = Color3.fromRGB(124, 92, 255)
    CarArrowFrame.BackgroundTransparency = 1
    CarArrowFrame.Visible = false
    CarArrowFrame.Parent = VortexGui

    ArrowDragLabel = Instance.new("TextLabel")
    ArrowDragLabel.Size = UDim2.new(1, 0, 0, 14)
    ArrowDragLabel.Position = UDim2.new(0, 0, 0, -16)
    ArrowDragLabel.BackgroundColor3 = Color3.fromRGB(124, 92, 255)
    ArrowDragLabel.Text = "Arrastra ◀ ▶"
    ArrowDragLabel.Font = Enum.Font.GothamBold
    ArrowDragLabel.TextSize = 10
    ArrowDragLabel.TextColor3 = Color3.new(1, 1, 1)
    ArrowDragLabel.Visible = false
    ArrowDragLabel.Parent = CarArrowFrame
    local ac = Instance.new("UICorner"); ac.CornerRadius = UDim.new(0, 4); ac.Parent = ArrowDragLabel

    local function makeArrow(txt, onHold)
        local b = Instance.new("TextButton")
        b.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
        b.BackgroundTransparency = 0.25
        b.BorderSizePixel = 0
        b.Text = txt
        b.Font = Enum.Font.GothamBold
        b.TextSize = 26
        b.TextColor3 = Color3.fromRGB(230, 232, 238)
        b.AutoButtonColor = false
        b.Parent = CarArrowFrame
        local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 14); c.Parent = b
        local s = Instance.new("UIStroke"); s.Color = Color3.fromRGB(124, 92, 255); s.Thickness = 1.5; s.Parent = b

        b.InputBegan:Connect(function(i)
            if Config.carHudEditMode then return end
            if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
                onHold(true)
                b.BackgroundColor3 = Color3.fromRGB(124, 92, 255)
            end
        end)
        b.InputEnded:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
                onHold(false)
                b.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
            end
        end)
        return b
    end

    LeftArrowBtn  = makeArrow("◀", function(v) steerLeftHeld  = v end)
    RightArrowBtn = makeArrow("▶", function(v) steerRightHeld = v end)
    layoutCarArrows()
end

local function stepCarHud(car, seat)
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local vg = pg and pg:FindFirstChild("VehicleGui")
    local tg = vg and vg:FindFirstChild("VehicleTouchGui")

    if VortexGui then ensureCarArrows() end
    if CarArrowFrame then
        layoutCarArrows()
        CarArrowFrame.Visible = (Config.carHudEnabled and seat ~= nil) or (Config.carHudEnabled and Config.carHudEditMode)
        if ArrowDragLabel then ArrowDragLabel.Visible = Config.carHudEditMode end
        CarArrowFrame.BackgroundTransparency = Config.carHudEditMode and 0.75 or 1

        if Config.carHudEditMode and not arrowDrag then
            arrowDrag = attachSimpleDrag(CarArrowFrame, function(p) customArrowPos = p end)
        elseif not Config.carHudEditMode and arrowDrag then
            customArrowPos = CarArrowFrame.Position
            pcall(function() arrowDrag:Destroy() end)
            arrowDrag = nil
            saveConfig()
        end
    end

    if not (Config.carHudEnabled and car and seat) or Config.carHudEditMode then
        steerLeftHeld, steerRightHeld = false, false
    end

    if not tg then return end
    local sc = tg:FindFirstChildOfClass("UIScale")
    local ctrls = tg:FindFirstChild("Controls")
    local wheel = tg:FindFirstChild("Wheel")

    if Config.carHudEnabled then
        if not carHudOrig then
            carHudOrig = {
                scale = sc and sc.Scale or 1,
                cPos  = ctrls and ctrls.Position or nil,
                wVis  = wheel and wheel.Visible,
            }
        end
        if sc then pcall(function() sc.Scale = Config.carHudScale end) end
        if wheel then pcall(function() wheel.Visible = false end) end
        if ctrls then
            if Config.carHudEditMode and not ctrlDrag then
                ctrlDrag = attachSimpleDrag(ctrls)
            elseif not Config.carHudEditMode and ctrlDrag then
                pcall(function() ctrlDrag:Destroy() end)
                ctrlDrag = nil
            end
        end
    elseif carHudOrig then
        if ctrlDrag then pcall(function() ctrlDrag:Destroy() end) ctrlDrag = nil end
        if sc and carHudOrig.scale then pcall(function() sc.Scale = carHudOrig.scale end) end
        if ctrls and carHudOrig.cPos then pcall(function() ctrls.Position = carHudOrig.cPos end) end
        if wheel and carHudOrig.wVis ~= nil then pcall(function() wheel.Visible = carHudOrig.wVis end) end
        carHudOrig = nil
    end
end

track(RunService.Stepped:Connect(function()
    if not Config.carHudEnabled then return end
    local car, seat = getSeatCar()
    if not (car and seat) then return end
    local steer = (steerRightHeld and 1 or 0) - (steerLeftHeld and 1 or 0)
    if steer == 0 then return end

    if seat:IsA("VehicleSeat") then
        pcall(function() seat.SteerFloat = steer end)
    end
    local steering = car:FindFirstChild("Steering")
    local rack = steering and steering:FindFirstChild("Rack")
    if rack and rack:IsA("PrismaticConstraint") then
        local len = tonumber(steering:GetAttribute("steeringRackLength")) or 1
        pcall(function() rack.TargetPosition = steer * len end)
    end
    -- Giro directo sobre el eje Y mientras se mueve el vehículo
    local spd = seat.AssemblyLinearVelocity.Magnitude
    if spd > 0.5 then
        local dirSign = (seat.CFrame.LookVector:Dot(seat.AssemblyLinearVelocity) >= 0) and 1 or -1
        local av = seat.AssemblyAngularVelocity
        seat.AssemblyAngularVelocity = Vector3.new(av.X, -steer * Config.carHudSteer * dirSign, av.Z)
    end
end))

local function stepMobility(char, hrp, seat, dt)
    if not char or seat then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return end

    if Config.speedEnabled and hrp and hum.MoveDirection.Magnitude > 0.05 then
        local extra = math.max(Config.walkSpeed - 12, 0)
        if extra > 0 and dt then
            local step = hum.MoveDirection.Unit * (extra * math.min(dt, 0.05))
            hrp.CFrame = hrp.CFrame + Vector3.new(step.X, 0, step.Z)
        end
    end

    if Config.jumpEnabled then
        if origJumpPower == nil then
            origJumpPower = hum:GetAttribute("DefaultJumpPower") or hum.JumpPower or 23
        end
        pcall(function()
            hum.UseJumpPower = true
            hum.JumpPower = Config.jumpPower
            hum:SetAttribute("DefaultJumpPower", Config.jumpPower)
        end)
    elseif origJumpPower ~= nil then
        pcall(function()
            hum.JumpPower = origJumpPower
            hum:SetAttribute("DefaultJumpPower", origJumpPower)
        end)
        origJumpPower = nil
    end
end

local function stepAntiCrash(car, seat)
    if not (Config.antiCrash and car and seat) then return end
    local vel = seat.AssemblyLinearVelocity
    local flatVel = Vector3.new(vel.X, 0, vel.Z)
    local spd = flatVel.Magnitude
    if spd < 18 then return end

    local dirUnit = flatVel.Unit
    if dirUnit:Dot(seat.CFrame.LookVector) < 0.25 then return end

    local lookAhead = math.clamp(spd * 0.22, 6, 22)
    local origin = seat.Position + Vector3.new(0, 1.4, 0)
    local rightVec = seat.CFrame.RightVector * 2.2

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { car, LocalPlayer.Character }
    params.RespectCanCollide = true

    for _, offset in ipairs({ Vector3.zero, rightVec, -rightVec }) do
        local res = Workspace:Raycast(origin + offset, dirUnit * lookAhead, params)
        if res and res.Instance and res.Normal.Y <= 0.65 then
            local hitModel = res.Instance:FindFirstAncestorOfClass("Model")
            local isPlr = hitModel and Players:GetPlayerFromCharacter(hitModel) ~= nil
            if not isPlr then
                seat.AssemblyLinearVelocity  = Vector3.new(0, vel.Y, 0)
                seat.AssemblyAngularVelocity = Vector3.zero
                if seat:IsA("VehicleSeat") then
                    pcall(function() seat.ThrottleFloat = 0 end)
                end
                return
            end
        end
    end
end

track(RunService.Heartbeat:Connect(function(dt)
    local char = LocalPlayer.Character
    local hrp  = char and char:FindFirstChild("HumanoidRootPart")
    local car, seat = getSeatCar()

    stepAntiRagdoll(char)
    stepMobility(char, hrp, seat, dt)
    stepCarHud(car, seat)
    stepAntiCrash(car, seat)

    if Config.carBoostEnabled and car and seat then
        applyCarBoost(car, seat, char)
    else
        for m in pairs(CarOrigMotors) do restoreCarMotors(m) end
        for w in pairs(CarOrigWheels) do restoreCarWheels(w) end
    end

    if not Void.active then return end
    if not (hrp and Void.platform) then return end

    local ref = seat or hrp
    Void.platform.Position = Vector3.new(ref.Position.X, Void.baseY - 3.5, ref.Position.Z)

    -- Evita que DoubleRig (AlignPosition / MoveForce) acumule impulso y lance al jugador lejos
    ref.AssemblyAngularVelocity = Vector3.zero
    if not seat and ref.AssemblyLinearVelocity.Magnitude > 65 then
        ref.AssemblyLinearVelocity = Vector3.zero
    end
end))

-- ============================================================
-- [7b] AUTO MINIGAMES (ATM / Pesca / Cocina)
-- ============================================================
local VIM = pcall(function() return game:GetService("VirtualInputManager") end) and game:GetService("VirtualInputManager") or nil
local lastMiniFire = 0

local function triggerMinigameInput(guiObj)
    local now = os.clock()
    if now - lastMiniFire < 0.12 then return end
    lastMiniFire = now

    if guiObj and getconnections then
        for _, sigName in ipairs({"Activated", "MouseButton1Click", "MouseButton1Down"}) do
            local ok, sig = pcall(function() return guiObj[sigName] end)
            if ok and sig then
                for _, conn in ipairs(getconnections(sig)) do
                    pcall(function() conn:Fire() end)
                end
            end
        end
    end
    if VIM then
        pcall(function()
            local camObj = Workspace.CurrentCamera
            local vp = camObj and camObj.ViewportSize or Vector2.new(800, 600)
            VIM:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 0, true, game, 1)
            VIM:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
            task.defer(function()
                pcall(function()
                    VIM:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 0, false, game, 1)
                    VIM:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
                end)
            end)
        end)
    end
end

local function overlaps1D(aPos, aSize, bPos, bSize, pad)
    local aCenter = aPos + aSize * 0.5
    return aCenter >= (bPos - pad) and aCenter <= (bPos + bSize + pad)
end

-- Estructura real de SliderMinigame (nombres numéricos aleatorios):
-- Track Frame -> tiene 2 Frames hijos: uno con ConsoleButton (zona objetivo) y otro fino (cursor)
local function findSliderPair(root)
    local cursor, zone, btn
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("GuiButton") and d.Visible then btn = btn or d end
        if d:IsA("Frame") and d.Visible and d.AbsoluteSize.X > 20 then
            local childFrames = {}
            for _, ch in ipairs(d:GetChildren()) do
                if ch:IsA("Frame") and ch.Visible and ch.AbsoluteSize.X > 0 and ch.AbsoluteSize.Y > 0 then
                    table.insert(childFrames, ch)
                end
            end
            if #childFrames == 2 then
                local f1, f2 = childFrames[1], childFrames[2]
                if f1:FindFirstChild("ConsoleButton") or f1.AbsoluteSize.X > f2.AbsoluteSize.X then
                    zone, cursor = f1, f2
                else
                    zone, cursor = f2, f1
                end
                break
            end
        end
    end
    return cursor, zone, btn
end

-- Estructura real de PinTumblerGui:
-- PinTumblerPanel -> PinTumblerPins (contiene los pines dinámicos) + PinTumblerArrow / PinTumblerHand
local function checkPinTumbler(pinGui)
    local panel = pinGui:FindFirstChild("PinTumblerPanel")
    if not panel or not panel.Visible then return end
    local pinsFolder = panel:FindFirstChild("PinTumblerPins")
    local arrow = panel:FindFirstChild("PinTumblerArrow") or panel:FindFirstChild("PinTumblerHand")
    if not pinsFolder then return end

    for _, d in ipairs(pinsFolder:GetDescendants()) do
        if d:IsA("GuiObject") and d.Visible and d.AbsoluteSize.X > 0 and d.AbsoluteSize.Y > 0 then
            local c = d.BackgroundColor3
            local isGreen = c.G > 0.55 and c.G > (c.R + 0.15) and c.G > (c.B + 0.15)
            if isGreen then
                if arrow and arrow.Visible then
                    local ap, as = arrow.AbsolutePosition, arrow.AbsoluteSize
                    local dp, ds = d.AbsolutePosition, d.AbsoluteSize
                    if overlaps1D(ap.X, as.X, dp.X, ds.X, 4) or overlaps1D(ap.Y, as.Y, dp.Y, ds.Y, 4) then
                        triggerMinigameInput(nil)
                        return
                    end
                else
                    triggerMinigameInput(nil)
                    return
                end
            end
        end
    end
end

track(RunService.RenderStepped:Connect(function()
    if not Config.autoMinigame then return end
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    if not pg then return end

    local sliderGui = pg:FindFirstChild("SliderMinigame")
    if sliderGui and sliderGui.Enabled then
        local cursor, zone, btn = findSliderPair(sliderGui)
        if cursor and zone then
            local cp, cs = cursor.AbsolutePosition, cursor.AbsoluteSize
            local zp, zs = zone.AbsolutePosition, zone.AbsoluteSize
            if overlaps1D(cp.X, cs.X, zp.X, zs.X, 0) and overlaps1D(cp.Y, cs.Y, zp.Y, zs.Y, 0) then
                triggerMinigameInput(btn)
            end
        end
    end

    local pinGui = pg:FindFirstChild("PinTumblerGui")
    if pinGui and pinGui.Enabled then
        checkPinTumbler(pinGui)
    end
end))

local function dumpMinigames()
    local lines = {}
    local function dump(inst, depth, maxD)
        if not inst or depth > maxD then return end
        table.insert(lines, string.rep("  ", depth) .. "- " .. inst.Name .. " [" .. inst.ClassName .. "]")
        if depth < maxD then
            for _, ch in ipairs(inst:GetChildren()) do dump(ch, depth + 1, maxD) end
        end
    end
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    if pg then
        dump(pg:FindFirstChild("PinTumblerGui"), 0, 5)
        dump(pg:FindFirstChild("SliderMinigame"), 0, 5)
    end
    local gameMod = ReplicatedStorage:FindFirstChild("Modules") and ReplicatedStorage.Modules:FindFirstChild("Game")
    if gameMod then
        for _, fn in ipairs({"ATM", "Fishing", "Minigames", "Jobs"}) do
            dump(gameMod:FindFirstChild(fn), 0, 4)
        end
    end
    local out = table.concat(lines, "\n")
    if setclipboard then pcall(setclipboard, out) end
    if writefile then pcall(writefile, "minigames_dump.txt", out) end
    print("[Vortex] Minigames dump copiado (" .. #lines .. " lineas)")
end

-- ============================================================
-- [8] GUI — completa
-- ============================================================
local C_BG, C_PANEL, C_ROW = Color3.fromRGB(16,18,22), Color3.fromRGB(24,27,33), Color3.fromRGB(30,34,41)
local C_ACCENT, C_TEXT, C_SUB = Color3.fromRGB(124,92,255), Color3.fromRGB(230,232,238), Color3.fromRGB(150,155,165)
local C_ACTIVE_TAB = Color3.fromRGB(50, 40, 90)
local FONT, FONTB = Enum.Font.Gotham, Enum.Font.GothamBold

local Gui = Instance.new("ScreenGui")
Gui.Name = "VortexUI"
Gui.ResetOnSpawn = false
Gui.IgnoreGuiInset = true
Gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
Gui.DisplayOrder = 999
VortexGui = Gui
local uiParented = false
if gethui then
    uiParented = pcall(function() Gui.Parent = gethui() end)
end
if not uiParented then
    uiParented = pcall(function() Gui.Parent = game:GetService("CoreGui") end)
end
if not uiParented then
    Gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
end
print("[Vortex] GUI montada en:", Gui.Parent and Gui.Parent.Name or "nil")

local Root = Instance.new("Frame")
Root.Size = UDim2.fromOffset(280, 340)
Root.Position = UDim2.new(0, 30, 0, 60)
Root.BackgroundColor3 = C_BG
Root.BorderSizePixel = 0
Root.Active = true
Root.Parent = Gui
local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(0, 8); rc.Parent = Root
local rs = Instance.new("UIStroke"); rs.Color = Color3.fromRGB(50,55,65); rs.Parent = Root

pcall(function()
    local dd = Instance.new("UIDragDetector")
    dd.Parent = Root
end)

local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 30)
Header.BackgroundColor3 = C_PANEL
Header.BorderSizePixel = 0
Header.Parent = Root
local hcorner = Instance.new("UICorner"); hcorner.CornerRadius = UDim.new(0, 8); hcorner.Parent = Header

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -90, 1, 0)
Title.Position = UDim2.new(0, 10, 0, 0)
Title.BackgroundTransparency = 1
Title.Text = "Vortex v6"
Title.Font = FONTB
Title.TextSize = 12
Title.TextColor3 = C_TEXT
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.Parent = Header

local MinBtn = Instance.new("TextButton")
MinBtn.Size = UDim2.fromOffset(22, 22)
MinBtn.Position = UDim2.new(1, -54, 0, 4)
MinBtn.BackgroundColor3 = C_ROW
MinBtn.BorderSizePixel = 0
MinBtn.Text = "—"
MinBtn.Font = FONTB
MinBtn.TextSize = 12
MinBtn.TextColor3 = C_TEXT
MinBtn.Parent = Header
local mbc = Instance.new("UICorner"); mbc.CornerRadius = UDim.new(0, 4); mbc.Parent = MinBtn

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
local cbc = Instance.new("UICorner"); cbc.CornerRadius = UDim.new(0, 4); cbc.Parent = CloseBtn

local TabBar = Instance.new("Frame")
TabBar.Size = UDim2.new(1, 0, 0, 26)
TabBar.Position = UDim2.new(0, 0, 0, 30)
TabBar.BackgroundColor3 = C_PANEL
TabBar.BorderSizePixel = 0
TabBar.Parent = Root
local tbLayout = Instance.new("UIListLayout")
tbLayout.FillDirection = Enum.FillDirection.Horizontal
tbLayout.SortOrder = Enum.SortOrder.LayoutOrder
tbLayout.Parent = TabBar

local Body = Instance.new("ScrollingFrame")
Body.Size = UDim2.new(1, 0, 1, -56)
Body.Position = UDim2.new(0, 0, 0, 56)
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

-- Drag fallback
local hasDragDetector = false
for _, c in ipairs(Root:GetChildren()) do
    if c:IsA("UIDragDetector") then hasDragDetector = true break end
end
if not hasDragDetector then
    local dragging, dragStart, startPos = false, nil, nil
    Header.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging = true; dragStart = i.Position; startPos = Root.Position
        end
    end)
    track(UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
            local d = i.Position - dragStart
            Root.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
    track(UserInputService.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
end

local minimized = false
MinBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    if minimized then
        Root.Size = UDim2.fromOffset(280, 30)
        TabBar.Visible = false
        Body.Visible   = false
        MinBtn.Text    = "+"
    else
        Root.Size = UDim2.fromOffset(280, 340)
        TabBar.Visible = true
        Body.Visible   = true
        MinBtn.Text    = "—"
    end
end)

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
local rbc = Instance.new("UICorner"); rbc.CornerRadius = UDim.new(0, 6); rbc.Parent = ReopenBtn
local rbs = Instance.new("UIStroke"); rbs.Color = C_ACCENT; rbs.Parent = ReopenBtn

CloseBtn.MouseButton1Click:Connect(function()
    Root.Visible = false
    ReopenBtn.Visible = true
end)
ReopenBtn.MouseButton1Click:Connect(function()
    Root.Visible = true
    ReopenBtn.Visible = false
end)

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

local function toggleRow(label, key, cb)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 24)
    row.BackgroundColor3 = C_ROW
    row.BorderSizePixel = 0
    row.Parent = Body
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 6); c.Parent = row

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
    local pc = Instance.new("UICorner"); pc.CornerRadius = UDim.new(0, 7); pc.Parent = pill

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(9, 9)
    knob.Position = Config[key] and UDim2.new(1, -11, 0.5, -4.5) or UDim2.new(0, 2, 0.5, -4.5)
    knob.BackgroundColor3 = Color3.fromRGB(255,255,255)
    knob.BorderSizePixel = 0
    knob.Parent = pill
    local kc = Instance.new("UICorner"); kc.CornerRadius = UDim.new(1, 0); kc.Parent = knob

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 1, 0)
    btn.BackgroundTransparency = 1
    btn.Text = ""
    btn.Parent = row

    btn.MouseButton1Click:Connect(function()
        Config[key] = not Config[key]
        pill.BackgroundColor3 = Config[key] and C_ACCENT or Color3.fromRGB(60,65,75)
        knob.Position = Config[key] and UDim2.new(1, -11, 0.5, -4.5) or UDim2.new(0, 2, 0.5, -4.5)
        if cb then pcall(cb, Config[key]) end
        saveConfig()
    end)
end

local function sliderRow(label, key, min, max, step, cb)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 36)
    row.BackgroundColor3 = C_ROW
    row.BorderSizePixel = 0
    row.Parent = Body
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 6); c.Parent = row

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
    local tc = Instance.new("UICorner"); tc.CornerRadius = UDim.new(1, 0); tc.Parent = tr

    local fill = Instance.new("Frame")
    fill.Size = UDim2.new((Config[key]-min)/(max-min), 0, 1, 0)
    fill.BackgroundColor3 = C_ACCENT
    fill.BorderSizePixel = 0
    fill.Parent = tr
    local fc = Instance.new("UICorner"); fc.CornerRadius = UDim.new(1, 0); fc.Parent = fill

    local function setFromX(x)
        local rel = math.clamp((x - tr.AbsolutePosition.X) / tr.AbsoluteSize.X, 0, 1)
        local v = min + (max - min) * rel
        v = math.floor(v / step + 0.5) * step
        v = math.clamp(v, min, max)
        Config[key] = v
        val.Text = tostring(v)
        fill.Size = UDim2.new((v-min)/(max-min), 0, 1, 0)
        if cb then pcall(cb, v) end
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
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 6); c.Parent = btn
    btn.MouseButton1Click:Connect(cb)
    return btn
end

-- Tab contents
local function clearBody()
    for _, c in ipairs(Body:GetChildren()) do
        if c:IsA("Frame") or c:IsA("TextLabel") or c:IsA("TextButton") then c:Destroy() end
    end
end

local Tabs = {}
Tabs.esp = function()
    section("ESP")
    toggleRow("Enable ESP", "espEnabled")
    toggleRow("Box", "espBox")
    toggleRow("Name", "espName")
    toggleRow("Distance", "espDist")
    toggleRow("Health", "espHealth")
    toggleRow("Chams", "espChams")
    toggleRow("Team check", "espTeamCheck")
    sliderRow("Max dist", "espMaxDist", 100, 5000, 50)
    section("Inventory ESP")
    toggleRow("Show money/items", "espInventory", function(v)
        if v then for plr in pairs(Tracked) do refreshInfo(plr) end end
    end)
    toggleRow("Rarity colors", "espRarityColors")
end

Tabs.aim = function()
    section("Aimbot")
    toggleRow("Silent Aim (Head)", "silentAim")
    toggleRow("Camera Aimbot", "aimEnabled")
    toggleRow("Always on (no key)", "aimAlwaysOn")
    local partBtn
    partBtn = buttonRow("Target: " .. Config.aimPart, function()
        Config.aimPart = (Config.aimPart == "Head") and "UpperTorso" or "Head"
        partBtn.Text = "Target: " .. Config.aimPart
        saveConfig()
    end)
    toggleRow("Show FOV circle", "aimShowFOV")
    toggleRow("Wall check", "aimWallCheck")
    toggleRow("SafeZone check", "aimSafeZoneCheck")
    sliderRow("FOV", "aimFOV", 20, 500, 5)
    sliderRow("Smoothing", "aimSmooth", 0.05, 1.0, 0.05)
    sliderRow("Prediction", "aimPrediction", 0, 1.5, 0.1)
    sliderRow("Bullet speed", "aimBulletSpeed", 100, 800, 25)
    section("Hitbox")
    toggleRow("Enable hitbox", "hitboxEnabled")
    toggleRow("Visible only", "hitboxVisibleOnly")
    sliderRow("Scale", "hitboxScale", 1.2, 6.0, 0.1)
    section("Ignorar jugadores (Whitelist)")
    buttonRow("Actualizar lista de jugadores", function()
        showTab("aim")
    end)
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local uid = plr.UserId
            local b
            local function syncLbl()
                if Whitelist[uid] then
                    b.Text = "[IGN] " .. plr.Name
                    b.BackgroundColor3 = Color3.fromRGB(45, 75, 55)
                else
                    b.Text = plr.Name
                    b.BackgroundColor3 = C_ROW
                end
            end
            b = buttonRow(plr.Name, function()
                Whitelist[uid] = not Whitelist[uid] or nil
                syncLbl()
                saveConfig()
            end)
            syncLbl()
        end
    end
end

Tabs.misc = function()
    section("Vehículo")
    toggleRow("Boost de velocidad", "carBoostEnabled")
    sliderRow("Velocidad Boost", "carBoostSpeed", 60, 115, 5)
    toggleRow("Freno Anti-Choque", "antiCrash")
    toggleRow("HUD Vehículo (Flechas ◀ ▶)", "carHudEnabled")
    toggleRow("Mover HUD (Arrastrar)", "carHudEditMode")
    sliderRow("Tamaño Flechas", "carHudSize", 48, 96, 4)
    sliderRow("Escala Gas/Freno", "carHudScale", 0.8, 1.6, 0.05)
    sliderRow("Fuerza de giro", "carHudSteer", 1.0, 4.0, 0.2)
    section("Underground")
    toggleRow("Bajo el mapa", "voidEnabled", function(v)
        task.spawn(function()
            if v then Void.enter() else Void.exit() end
        end)
    end)
    sliderRow("Profundidad", "voidDepth", 5, 15, 0.5)
    section("Movilidad")
    toggleRow("Velocidad / Slide", "speedEnabled")
    sliderRow("Velocidad", "walkSpeed", 12, 50, 2)
    toggleRow("Salto mejorado", "jumpEnabled")
    sliderRow("Fuerza de salto", "jumpPower", 23, 55, 2)
    section("Combate")
    toggleRow("Anti-Ragdoll (golpes)", "antiRagdoll")
    section("Minijuegos")
    toggleRow("Auto ATM / Pesca / Cocina", "autoMinigame")
    buttonRow("Dump Minigames (Clipboard)", dumpMinigames)
    section("Player Info")
    buttonRow("Refrescar inventarios", function()
        for plr in pairs(Tracked) do refreshInfo(plr) end
    end)
    buttonRow("Debug player data (F9)", function()
        debugDumpPlayer(LocalPlayer)
        for plr in pairs(Tracked) do debugDumpPlayer(plr); break end
    end)
    section("Sistema")
    local saveBtn
    saveBtn = buttonRow("Guardar config ahora", function()
        saveConfig()
        saveBtn.Text = "Config guardada!"
        task.delay(1.2, function()
            if saveBtn and saveBtn.Parent then saveBtn.Text = "Guardar config ahora" end
        end)
    end)
    buttonRow("Resetear config", function()
        if delfile and isfile and pcall(isfile, CFG_FILE) then pcall(delfile, CFG_FILE) end
        customArrowPos = nil
        Whitelist = {}
        showTab("misc")
    end)
    buttonRow("Unload script", function()
        if getgenv().Vortex and getgenv().Vortex.Unload then
            getgenv().Vortex.Unload()
        end
    end, Color3.fromRGB(80, 30, 40))
end

local TabButtons = {}
local function showTab(name)
    clearBody()
    Tabs[name]()
    for tabName, btn in pairs(TabButtons) do
        btn.BackgroundColor3 = (tabName == name) and C_ACTIVE_TAB or C_PANEL
        btn.TextColor3 = (tabName == name) and C_ACCENT or C_SUB
    end
end

for _, info in ipairs({{"esp","ESP"},{"aim","Aim"},{"misc","Misc"}}) do
    local key, label = info[1], info[2]
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1/3, 0, 1, 0)
    btn.BackgroundColor3 = C_PANEL
    btn.BorderSizePixel = 0
    btn.Text = label
    btn.Font = FONTB
    btn.TextSize = 11
    btn.TextColor3 = C_SUB
    btn.Parent = TabBar
    TabButtons[key] = btn
    btn.MouseButton1Click:Connect(function() showTab(key) end)
end

showTab("esp")

-- ============================================================
-- [9] LOOPS
-- ============================================================
task.spawn(function()
    while true do
        task.wait(1)
        if Config.espInventory then
            for plr in pairs(Tracked) do refreshInfo(plr) end
        end
    end
end)

track(RunService.RenderStepped:Connect(function()
    for plr in pairs(Tracked) do ESP.update(plr) end
end))

-- ============================================================
-- [10] UNLOAD
-- ============================================================
local function unload()
    pcall(function() RunService:UnbindFromRenderStep("VortexAimbot") end)
    for _, c in ipairs(Connections) do pcall(function() c:Disconnect() end) end
    Connections = {}
    for _, d in ipairs(Drawings) do pcall(function() d:Remove() end) end
    Drawings = {}
    for plr in pairs(Hitbox.orig) do restoreHitbox(plr) end
    Hitbox.orig = {}
    for m in pairs(CarOrigMotors) do restoreCarMotors(m) end
    for w in pairs(CarOrigWheels) do restoreCarWheels(w) end
    Config.carHudEnabled = false; pcall(stepCarHud)
    if origWalkSpeed ~= nil then pcall(function() LocalPlayer:SetAttribute("MaxWalkSpeed", origWalkSpeed) end) end
    if origJumpPower ~= nil and LocalPlayer.Character then
        local hum = LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if hum then pcall(function() hum.JumpPower = origJumpPower; hum:SetAttribute("DefaultJumpPower", origJumpPower) end) end
    end
    pcall(Void.exit)
    for _, t in pairs(Tracked) do
        if t.cham then pcall(function() t.cham:Destroy() end) end
    end
    Tracked = {}
    pcall(function() Gui:Destroy() end)
    getgenv().Vortex = nil
end

getgenv().Vortex = { Unload = unload }
print("[Vortex v6] loaded · BlockSpin")