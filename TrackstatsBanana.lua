-- Ugc: Celestial Compass -> Carrot (Super III) -> Special banner.
-- Optimized: Bypass UI lock when Compass selection popup opens, auto-pick Carrot (Super III) via UI + Remote.
local Config = {
    TargetUnit = "carrot_super_3",
    TargetName = "Carrot (Super III)",
    TargetKeyword = "carrot",
    CompassItem = "celestial_compass_u21",
    Redeem = {
        Enabled = true,
        Delay = 1,
        Codes = {
            "SUMMERCOMEBACK",
            "MILLIONFAVES",
            "2MILLIONFAVES",
            "CELESTIALCOMPASSU21",
            "APRILFOOLS",
        },
    },
    ShowTimer = true,
    SummonCount = 10,
    SummonDelay = 1.5,
    PostTeleportDelay = 1.5,
    FallbackToSingle = true,
    QuickSummon = true,
    AutoSell = {
        Normal = { Rare = true, Epic = true, Legendary = false },
        Shiny = { Rare = false, Epic = false, Legendary = false },
        WithTraits = false,
        Skins = { Rare = false, Epic = false, Legendary = false },
    },
    RequestTimeout = 60,
    AnimationTimeout = 120,
    MaxConsecutiveTimeouts = 5,
    OverlayTransparency = 0.60,
}

local env = getgenv()
local KEY = "__CarrotCompassSummon"
local previous = env[KEY]
if previous and (previous.running or previous.inFlight) then
    warn("[Compass] Script dang chay / con yeu cau dang cho; khong chay trung.")
    return
end
if previous then
    for _, connection in ipairs(previous.connections or {}) do connection:Disconnect() end
    if previous.gui then previous.gui:Destroy() end
end

local state = { running = true, inFlight = false, cancelled = false,
    received = false, added = 0, pulls = 0, connections = {},
    startedAt = os.clock(), redeemResults = {} }
env[KEY] = state
function state.Stop() state.cancelled = true end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")

local function await(predicate, seconds, message)
    local deadline = os.clock() + seconds
    repeat
        if state.cancelled then error("Da dung theo yeu cau.", 0) end
        local ok, res = pcall(predicate)
        if ok and res then return true end
        task.wait(0.5)
    until os.clock() >= deadline
    if message then
        error(message, 0)
    end
    return false
end

local label, overlay, stopButton
local function renderStatus()
    if not label then return end
    local text = (state.message or "Dang khoi dong...")
        .. "\nCtrl phai: an/hien | " .. state.pulls .. " luot"
    if Config.ShowTimer then
        local elapsed = math.max(0, math.floor((state.finishedAt or os.clock()) - state.startedAt))
        text = text .. string.format(" | Thoi gian: %02d:%02d:%02d",
            math.floor(elapsed / 3600), math.floor(elapsed / 60) % 60, elapsed % 60)
    end
    label.Text = text
end

local function status(text)
    state.message = text
    renderStatus()
    print("[Compass] " .. text)
end

local function finish(kind, text)
    state.finishedAt = os.clock()
    state.running = false
    if state.unitConnection then state.unitConnection:Disconnect() end
    if state.gui then
        stopButton.Visible = false
        overlay.BackgroundColor3 = kind == "success" and Color3.fromRGB(25, 210, 90)
            or kind == "empty" and Color3.fromRGB(230, 45, 55)
            or kind == "stopped" and Color3.fromRGB(100, 110, 125)
            or Color3.fromRGB(240, 160, 35)
        overlay.Visible = true
        state.gui.Enabled = true
    end
    state.outcome = kind
    status(text)
end

local function request(remote, ...)
    if state.cancelled then error("Da dung theo yeu cau.", 0) end
    assert(not state.inFlight, "Con remote dang cho ket qua")
    local args = table.pack(...)
    local done, result
    state.inFlight = true
    task.spawn(function()
        result = table.pack(pcall(function()
            return remote:InvokeServer(table.unpack(args, 1, args.n))
        end))
        state.inFlight = false
        done = true
    end)
    await(function() return done end, Config.RequestTimeout, "Remote timeout.")
    if not result[1] then error(tostring(result[2]), 0) end
    return table.unpack(result, 2, result.n)
end

local function fireGuiButton(btn)
    if not btn then return false end
    pcall(function()
        if type(getconnections) == "function" then
            if btn.Activated then
                for _, conn in ipairs(getconnections(btn.Activated)) do conn:Fire() end
            end
            if btn.MouseButton1Click then
                for _, conn in ipairs(getconnections(btn.MouseButton1Click)) do conn:Fire() end
            end
        end
    end)
    local pos = btn.AbsolutePosition
    local size = btn.AbsoluteSize
    if size.X > 0 and size.Y > 0 then
        local cx = math.floor(pos.X + size.X * 0.5)
        local cy = math.floor(pos.Y + size.Y * 0.5 + 36)
        VIM:SendMouseButtonEvent(cx, cy, 0, true, game, 0)
        VIM:SendMouseButtonEvent(cx, cy, 0, false, game, 0)
        return true
    end
    return false
end

local function dismissNoticePopup(playerGui)
    if not playerGui then return end
    for _, obj in ipairs(playerGui:GetDescendants()) do
        if obj:IsA("TextButton") and obj.Visible then
            local txt = string.lower((obj.Text or ""):gsub("%s+", " "))
            if txt:find("i understand", 1, true) then
                fireGuiButton(obj)
            end
        end
    end
end

-- Tự động bấm chọn Carrot (Super III) + Pick nếu bảng CELESTIAL COMPASS đang hiện trên màn hình
local function tryPickCompassViaUI(playerGui)
    if not playerGui then return false end
    local foundCompassTitle = false
    local carrotBtn = nil
    local pickBtn = nil
    local kw = string.lower(Config.TargetKeyword or "carrot")

    for _, obj in ipairs(playerGui:GetDescendants()) do
        if (obj:IsA("TextLabel") or obj:IsA("TextButton")) and obj.Visible then
            local raw = (obj.Text or ""):gsub("%s+", " ")
            local low = string.lower(raw)
            if low:find("celestial compass", 1, true) then
                foundCompassTitle = true
            end
            if low:find(kw, 1, true) then
                carrotBtn = obj:IsA("GuiButton") and obj or obj:FindFirstAncestorWhichIsA("GuiButton") or obj
            end
            if low == "pick" then
                pickBtn = obj:IsA("GuiButton") and obj or obj:FindFirstAncestorWhichIsA("GuiButton") or obj
            end
        end
    end

    if foundCompassTitle and carrotBtn then
        fireGuiButton(carrotBtn)
        task.wait(0.35)
        if pickBtn then
            fireGuiButton(pickBtn)
            task.wait(0.5)
        end
        return true
    end
    return false
end

task.spawn(function()
    local ok, err = pcall(function()
        assert(Config.SummonCount == 1 or Config.SummonCount == 10, "SummonCount phai la 1 hoac 10")
        await(function() return game:IsLoaded() and Players.LocalPlayer end, 60, "Game chua load xong.")
        local player = Players.LocalPlayer
        local playerGui = player:WaitForChild("PlayerGui", 30)
        assert(playerGui, "Khong tim thay PlayerGui")

        local gui = Instance.new("ScreenGui")
        gui.Name = "CarrotCompassStatus"
        gui.IgnoreGuiInset = true
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 10000
        gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        gui.Parent = playerGui
        state.gui = gui

        overlay = Instance.new("Frame")
        overlay.Name = "ResultTint"
        overlay.Size = UDim2.fromScale(1, 1)
        overlay.BackgroundTransparency = Config.OverlayTransparency
        overlay.BorderSizePixel = 0
        overlay.Active = false
        overlay.Visible = false
        overlay.ZIndex = 1
        overlay.Parent = gui

        label = Instance.new("TextLabel")
        label.Name = "Status"
        label.AnchorPoint = Vector2.new(0.5, 0)
        label.Position = UDim2.fromScale(0.5, 0.06)
        label.Size = UDim2.new(0.75, 0, 0, 84)
        label.BackgroundColor3 = Color3.fromRGB(18, 23, 30)
        label.BackgroundTransparency = 0.20
        label.TextColor3 = Color3.new(1, 1, 1)
        label.Font = Enum.Font.GothamBold
        label.TextSize = 18
        label.TextWrapped = true
        label.ZIndex = 2
        label.Parent = gui

        stopButton = Instance.new("TextButton")
        stopButton.Name = "Stop"
        stopButton.AnchorPoint = Vector2.new(0.5, 0)
        stopButton.Position = UDim2.new(0.5, 0, 0.06, 90)
        stopButton.Size = UDim2.fromOffset(180, 34)
        stopButton.BackgroundColor3 = Color3.fromRGB(55, 65, 80)
        stopButton.TextColor3 = Color3.new(1, 1, 1)
        stopButton.Text = "DUNG QUAY"
        stopButton.ZIndex = 2
        stopButton.Parent = gui
        table.insert(state.connections, stopButton.Activated:Connect(state.Stop))
        table.insert(state.connections, UIS.InputBegan:Connect(function(input)
            if input.KeyCode == Enum.KeyCode.RightControl then gui.Enabled = not gui.Enabled end
        end))
        task.spawn(function()
            while state.running and env[KEY] == state do
                renderStatus()
                dismissNoticePopup(playerGui)
                task.wait(1)
            end
        end)

        dismissNoticePopup(playerGui)
        for i = 1, 2 do
            VIM:SendMouseButtonEvent(400, 300, 0, true, game, 0)
            VIM:SendMouseButtonEvent(400, 300, 0, false, game, 0)
            task.wait(0.3)
        end

        status("Dang nap du lieu game...")
        local src = RS:WaitForChild("src", 30)
        local loaderScript = src and src:WaitForChild("Loader", 30)
        assert(loaderScript, "Khong tim thay Loader cua game.")
        local Loader = require(loaderScript)

        local Summon, GUI, Lobby, Core, Banners, UnitsData
        await(function()
            Summon = Loader.load_client_service(loaderScript, "SummonServiceClient")
            GUI = Loader.load_client_service(loaderScript, "GUIService")
            return Summon and Summon.session and Summon.session.inventory
                and Summon.session.collection and GUI and GUI.summon_ui
                and GUI.summon_ui.screenGUI and Summon.BANNER_UNITS
        end, 60, "Du lieu Summon chua san sang.")

        pcall(function() Lobby = Loader.load_client_service(loaderScript, "LobbyServiceClient") end)
        Core = Loader.load_core_service(loaderScript, "SummonServiceCore")
        Banners = Loader.load_data(loaderScript, "Banners")
        pcall(function() UnitsData = Loader.load_data(loaderScript, "Units") end)

        local function resolveUnitIdByName(targetName, candidateIds)
            if not targetName or targetName == "" then return nil end
            local needle = string.lower(targetName:gsub("%s+", " "):match("^%s*(.-)%s*$"))
            local keyword = string.lower((Config.TargetKeyword or "carrot"):gsub("%s+", " "):match("^%s*(.-)%s*$"))
            if type(UnitsData) == "table" then
                if candidateIds then
                    for _, id in ipairs(candidateIds) do
                        local info = UnitsData[id]
                        local displayName = type(info) == "table" and (info.name or info.display_name or info.title)
                        if type(displayName) == "string" and string.lower(displayName:gsub("%s+", " ")) == needle then
                            return id
                        end
                    end
                    for _, id in ipairs(candidateIds) do
                        local info = UnitsData[id]
                        local displayName = type(info) == "table" and (info.name or info.display_name or info.title)
                        if (type(displayName) == "string" and string.lower(displayName):find(keyword, 1, true))
                            or string.lower(id):find(keyword, 1, true) then
                            return id
                        end
                    end
                end
                for id, info in pairs(UnitsData) do
                    local displayName = type(info) == "table" and (info.name or info.display_name or info.title)
                    if type(displayName) == "string" and string.lower(displayName:gsub("%s+", " ")) == needle then
                        return id
                    end
                end
            end
            return nil
        end

        local resolvedEarly
        pcall(function() resolvedEarly = resolveUnitIdByName(Config.TargetName) end)
        if resolvedEarly then
            Config.TargetUnit = resolvedEarly
            print("[Compass] Da do duoc TargetUnit ID:", Config.TargetUnit)
        end

        local bannerId = Summon.CELESTIAL_COMPASS_BANNER
        assert(bannerId and Banners[bannerId] and Banners[bannerId].active, "Banner Compass khong hoat dong.")

        local session = Summon.session
        local lastDismiss = -math.huge

        local function waitForAnimation()
            local idleSince
            await(function()
                dismissNoticePopup(playerGui)
                if not GUI.summon_ui.hatching then
                    idleSince = idleSince or os.clock()
                    return os.clock() - idleSince >= 1
                end
                idleSince = nil
                if GUI.summon_ui.unitInfoGUI.Enabled and os.clock() - lastDismiss >= 1 then
                    lastDismiss = os.clock()
                    VIM:SendMouseButtonEvent(1, 1, 0, true, game, 0)
                    VIM:SendMouseButtonEvent(1, 1, 0, false, game, 0)
                end
                return false
            end, Config.AnimationTimeout, "Animation chua ket thuc.")
        end

        local function hasTarget()
            if state.received then return true end
            if session and session.collection and session.collection.collection_profile_data then
                for _, unit in pairs(session.collection.collection_profile_data.owned_units or {}) do
                    if type(unit) == "table" and unit.unit_id == Config.TargetUnit then
                        state.received = true
                        return true
                    end
                end
            end
            return false
        end

        local function won()
            status("Da nhan " .. (Config.TargetName or Config.TargetUnit) .. " - dang dong man hinh reveal...")
            task.wait(1)
            pcall(waitForAnimation)
            finish("success", "DA NHAN " .. string.upper(Config.TargetName or Config.TargetUnit) .. " - DUNG QUAY!")
        end

        local stats = player:WaitForChild("_stats", 30)
        local gemsObj = stats and stats:WaitForChild("gem_amount", 15)

        local function getGems()
            if gemsObj and type(gemsObj.Value) == "number" then
                return gemsObj.Value
            end
            if session and session.gems then
                return session.gems
            end
            return 0
        end

        local endpoints = RS:WaitForChild("endpoints", 30)
        local toServer = endpoints and endpoints:WaitForChild("client_to_server", 30)
        local toClient = endpoints and endpoints:WaitForChild("server_to_client", 30)
        assert(toServer and toClient, "Khong tim thay remote endpoints")

        local function getRemote(name)
            local remote = toServer:WaitForChild(name, 15)
            assert(remote and remote:IsA("RemoteFunction"), "Remote khong hop le: " .. name)
            return remote
        end

        local buy = getRemote("buy_from_banner")
        local getUnits = getRemote("get_celestial_compass_units")
        local setPick = getRemote("set_celestial_compass_pick")
        local unitAdded = toClient:WaitForChild("unit_added", 15)
        if unitAdded and unitAdded:IsA("RemoteEvent") then
            state.unitConnection = unitAdded.OnClientEvent:Connect(function(unit)
                if type(unit) == "table" then
                    state.added = state.added + 1
                    if unit.unit_id == Config.TargetUnit then
                        state.received = true
                    end
                end
            end)
        end

        if hasTarget() then finish("success", "Tai khoan da co " .. (Config.TargetName or Config.TargetUnit) .. "."); return end

        local redeemConfig = Config.Redeem or {}
        if redeemConfig.Enabled then
            local redeemRemote = toServer:WaitForChild("redeem_code", 15)
            if redeemRemote then
                for _, rawCode in ipairs(redeemConfig.Codes or {}) do
                    local code = rawCode:match("^%s*(.-)%s*$")
                    if code ~= "" then
                        status("Dang redeem code: " .. code)
                        pcall(function() request(redeemRemote, code) end)
                        task.wait(math.max(0.5, tonumber(redeemConfig.Delay) or 1))
                    end
                end
            end
        end

        status("Dang cho du lieu Compass dong bo vao kho...")
        await(function()
            if hasTarget() then return true end
            local owned = 0
            pcall(function()
                owned = Summon.get_owned_celestial_compasses(Config.CompassItem)
            end)
            return owned >= 1
        end, 120, "Chua thay Compass. Hay chac chan ban da join group/favorite de nhan code SUMMERCOMEBACK.")

        if hasTarget() then finish("success", "Tai khoan da co " .. (Config.TargetName or Config.TargetUnit) .. "."); return end

        local function price()
            local amount = Core.calculate_hatch_price(session, Banners[bannerId].gem_cost, "gems")
            assert(type(amount) == "number" and amount > 0, "Gia summon khong hop le")
            return amount
        end

        -- Đi tới khu vực Summon nhưng không cho kẹt cứng nếu popup Compass bật đè làm generic_locked = true
        if Loader.IsLobby and Lobby and type(Lobby.teleport_to_summon) == "function" and not GUI.summon_ui.screenGUI.Enabled then
            status("Da co Compass! Dang di den khu vuc Summon...")
            pcall(function() Lobby.teleport_to_summon() end)
            await(function()
                tryPickCompassViaUI(playerGui)
                return GUI.summon_ui.screenGUI.Enabled or not Lobby.generic_locked
            end, 12)
            task.wait(math.max(0, tonumber(Config.PostTeleportDelay) or 1.5))
        end

        -- Bấm chọn qua UI nếu popup Compass đang mở sẵn
        tryPickCompassViaUI(playerGui)

        if not GUI.summon_ui.screenGUI.Enabled then
            GUI.summon_ui.screenGUI.Enabled = true
            task.wait(0.8)
        end
        pcall(function() GUI.summon_ui:change_banner(bannerId) end)
        task.wait(0.8)

        -- Đồng bộ & xác nhận chọn Carrot (Super III) qua Remote
        local pick, item = Summon.get_celestial_compass_pick(bannerId)
        status("Dang tim va thiet lap Compass cho " .. (Config.TargetName or Config.TargetUnit) .. "...")
        local allowed = request(getUnits, Config.CompassItem)
        assert(type(allowed) == "table", "Khong doc duoc danh sach unit cua Compass")

        local allowedIds = {}
        for k, v in pairs(allowed) do
            if type(v) == "string" then
                table.insert(allowedIds, v)
            elseif type(k) == "string" and v then
                table.insert(allowedIds, k)
            end
        end

        local matchedByName
        pcall(function() matchedByName = resolveUnitIdByName(Config.TargetName, allowedIds) end)
        if matchedByName then
            Config.TargetUnit = matchedByName
        else
            local kw = string.lower(Config.TargetKeyword or "carrot")
            for _, id in ipairs(allowedIds) do
                local low = string.lower(id)
                if low:find(kw, 1, true) then
                    Config.TargetUnit = id
                    break
                end
            end
        end

        local eligible = false
        for _, id in ipairs(allowedIds) do
            if id == Config.TargetUnit then eligible = true; break end
        end
        assert(eligible, "Khong tim thay ID hop le cho " .. (Config.TargetName or Config.TargetUnit) .. " (DS: " .. table.concat(allowedIds, ", ") .. ")")

        if pick ~= Config.TargetUnit or item ~= Config.CompassItem then
            request(setPick, Config.CompassItem, Config.TargetUnit)
            await(function()
                tryPickCompassViaUI(playerGui)
                pick, item = Summon.get_celestial_compass_pick(bannerId)
                return pick == Config.TargetUnit and item == Config.CompassItem
            end, 15, "Server chua xac nhan chon Compass cho Carrot.")
        end

        status("Ap dung Quick Summon va Auto Sell...")
        local settings = player:WaitForChild("_settings", 30)
        local toggleSetting = getRemote("toggle_setting")
        local function setSetting(name, value)
            if value == nil then return end
            local setting = settings:WaitForChild(name, 15)
            if setting and setting.Value ~= value then
                pcall(function() request(toggleSetting, name, value) end)
                setting.Value = value
            end
        end
        setSetting("quick_summon", Config.QuickSummon)
        local autosell = Config.AutoSell or {}
        for _, rarity in ipairs({ "Rare", "Epic", "Legendary" }) do
            local suffix = string.lower(rarity)
            setSetting("autosell_" .. suffix, (autosell.Normal or {})[rarity])
            setSetting("autosell_" .. suffix .. "_shiny", (autosell.Shiny or {})[rarity])
            setSetting("autosell_" .. suffix .. "_skins", (autosell.Skins or {})[rarity])
        end
        setSetting("autosell_traits", autosell.WithTraits)

        local summonDelay = math.max(0.2, tonumber(Config.SummonDelay) or 1.5)
        local consecutiveTimeouts = 0

        while true do
            if state.cancelled then error("Da dung theo yeu cau.", 0) end
            if hasTarget() then won(); return end
            waitForAnimation()
            if hasTarget() then won(); return end

            local singlePrice = price()
            local currentGems = getGems()

            if currentGems < singlePrice then
                finish("empty", "HET GEM QUAY - CHUA RA " .. string.upper(Config.TargetName or Config.TargetUnit) .. ". Con lai: " .. currentGems .. " gem."); return
            end

            local capacity = session.collection.collection_profile_data.capacity
            local freeSlots = type(capacity) == "number" and capacity - session.collection:size() or math.huge
            local count = Config.SummonCount
            if count == 10 and (currentGems < singlePrice * 10 or freeSlots < 10) then
                if Config.FallbackToSingle then
                    count = 1
                    if currentGems < singlePrice then
                        finish("empty", "HET GEM QUAY - CHUA RA " .. string.upper(Config.TargetName or Config.TargetUnit) .. ". Con lai: " .. currentGems .. " gem."); return
                    end
                else
                    finish("empty", "Khong du gem de quay x10."); return
                end
            end
            assert(freeSlots >= count, "Kho unit khong du cho cho x" .. count)

            local beforeGems = currentGems
            local beforeAdded = state.added
            status("Dang quay " .. (Config.TargetName or Config.TargetUnit) .. " x" .. count .. " | Gem: " .. beforeGems)

            local reqOk, accepted = pcall(function()
                return request(buy, bannerId, count == 10 and "gems10" or "gems")
            end)

            if not reqOk then
                consecutiveTimeouts = consecutiveTimeouts + 1
                status("Server phan hoi cham (" .. consecutiveTimeouts .. "/" .. Config.MaxConsecutiveTimeouts .. "), dang dong bo lai...")
                if consecutiveTimeouts >= Config.MaxConsecutiveTimeouts then
                    error("Server khong phan hoi qua nhieu lan lien tiep.", 0)
                end
                task.wait(3)
            else
                assert(accepted ~= false, "Server tu choi summon.")
                state.pulls = state.pulls + count

                local confirmed = await(function()
                    if hasTarget() then return true end
                    return getGems() < beforeGems or state.added > beforeAdded
                end, Config.RequestTimeout)

                if confirmed then
                    consecutiveTimeouts = 0
                else
                    consecutiveTimeouts = consecutiveTimeouts + 1
                    status("Luot quay dong bo cham (" .. consecutiveTimeouts .. "/" .. Config.MaxConsecutiveTimeouts .. "), tiep tuc kiem tra...")
                    if consecutiveTimeouts >= Config.MaxConsecutiveTimeouts then
                        error("Mat dong bo ket qua quay qua nhieu lan.", 0)
                    end
                end
            end

            if hasTarget() then won(); return end
            task.wait(summonDelay)
        end
    end)
    if not ok then
        finish(state.cancelled and "stopped" or "error", tostring(err))
    end
end)

return state
