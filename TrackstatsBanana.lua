-- =============================================================================
-- ANIME ADVENTURES (UPD 21.6+) — REDEEM ALL CODES & SUMMON COMPASS ELYSSIA ONLY
-- Đã gỡ bỏ hoàn toàn phần Auto Roll Trait (để bạn chủ động vào roll tay cho chuẩn).
-- Tương thích 100% với Tool cũ (giữ nguyên getgenv().__ElyssiaCompassSummon, GUI & màu Overlay):
--   • MÀN HÌNH XANH LÁ (outcome = "success"): ĐÃ CÓ ELYSSIA (Dừng quay ngay, giữ nguyên Gem & Star Remnant dư + Tự khóa Unit)
--   • MÀN HÌNH ĐỎ      (outcome = "empty")  : HẾT GEM CHƯA RA ELYSSIA / THIẾU COMPASS -> ĐẨY QUA FARM ANIME PIXEL
-- =============================================================================

local HuntConfig = {
    TargetUnit = "elyssia",
    TargetName = "Elyssia",
    CompassItem = "celestial_compass_u21",

    -- Tự khóa cứng con Elyssia ngay khi vừa nổ để lúc vào roll tay không sợ lỡ tay bán/ép nhầm
    LockUnitOnSummon = true,

    -- Đồng bộ khi kẹp chung Nousigi Hub (Tắt Auto Summon Event & Redeem Code của Hub để không mở đè Banner Halloween)
    SyncWithNousigiHub = true,
    WaitNousigiClaimSeconds = 3.0, -- Chờ Nousigi nhận xong Milestone/Quest lấy thêm Gem & Star Remnant

    -- Danh sách Code còn hạn chuẩn cập nhật cuối tháng 12/2026
    Redeem = {
        Enabled = true,
        Delay = 0.45,
        PerCodeTimeout = 8,
        Codes = {
            "CELESTIALCOMPASSU21", -- 1 Celestial Compass + 500 Gems (Cần Join Group Gomu)
            "HEAVENSSTADIUM",      -- ~2,000 Gems + 25 Star Remnants (Lv 20+ • Upd 21.6)
            "SORRY4SHUTDOWN",      -- Gems + Star Remnants + Holiday Stars (Lv 20+)
            "NIGHTMAREARENA",      -- Gems + Star Remnants + Holiday Stars (Lv 20+)
            "SUMMERCOMEBACK",      -- Gems + Star Remnants + Summer Pearls (Lv 20+)
            "AACOMEBACK",          -- Gems + Star Remnants + Holiday Stars (Lv 10+)
            "MILLIONFAVES",        -- Gems + Star Remnants (Lv 20+)
            "2MILLIONFAVES",       -- Gems + Star Remnants (Lv 20+)
            "SWORDSMITH",          -- Dự phòng nếu acc đủ điều kiện
        },
    },

    -- Tự nhận thêm Gem/Remnant từ Điểm danh ngày, mốc Level 20, Battlepass & tự đập Broken Star (nếu có) thành +20 Star Remnant
    ClaimExtraRewards = true,

    -- Cấu hình Summon Banner Compass (EventClover)
    SummonCount = 10,
    SummonDelay = 0.9,
    PostTeleportDelay = 1.2,
    FallbackToSingle = true,
    QuickSummon = true,
    ForceSkipSummonAnim = true,
    CompassWaitSeconds = 25,

    AutoSell = {
        Normal = { Rare = true, Epic = true, Legendary = false },
        Shiny = { Rare = false, Epic = false, Legendary = false },
        WithTraits = false,
        Skins = { Rare = false, Epic = false, Legendary = false },
    },

    -- Ghi file danh sách acc đã nổ Elyssia (kèm số lượt Star Remnant đang có sẵn để bạn tiện mở lên roll tay)
    SaveLocalLogs = true,
    ReadyRollLogFile = "aa_has_elyssia_ready_roll.txt",
    EmptyLogFile = "aa_no_elyssia_for_apl.txt",

    ShowTimer = true,
    RequestTimeout = 25,
    AnimationTimeout = 12,
    MaxConsecutiveTimeouts = 5,
    OverlayTransparency = 0.55,
}

local env = (getgenv and getgenv()) or _G

-- Tự tắt các mục gây đụng UI của Nousigi Hub nếu đang chạy chung
if HuntConfig.SyncWithNousigiHub and type(env.Config) == "table" then
    pcall(function()
        if type(env.Config["Summoner"]) == "table" then
            env.Config["Summoner"]["Auto Summon Event"] = false
            env.Config["Summoner"]["Auto Summon"] = false
            env.Config["Summoner"]["Skip Summon Animation"] = true
        end
        if type(env.Config["Misc"]) == "table" then
            env.Config["Misc"]["Redeem Code"] = false
        end
    end)
end

local KEY = "__ElyssiaCompassSummon"
local previous = env[KEY]
if previous and previous.running then
    warn("[AA-Compass] Script dang chay; bo qua lan goi trung.")
    return previous
end
if previous then
    for _, connection in ipairs(previous.connections or {}) do
        pcall(function() connection:Disconnect() end)
    end
    if previous.gui then
        pcall(function() previous.gui:Destroy() end)
    end
end

local state = {
    running = true,
    cancelled = false,
    received = false,
    targetUuid = nil,
    added = 0,
    pulls = 0,
    remnants = 0,
    connections = {},
    startedAt = os.clock(),
    redeemResults = {},
}
env[KEY] = state
function state.Stop()
    state.cancelled = true
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local GuiService = game:GetService("GuiService")

local function await(predicate, seconds, message)
    local deadline = os.clock() + (tonumber(seconds) or 30)
    repeat
        if state.cancelled then
            error("Da dung theo yeu cau.", 0)
        end
        local ok, res = pcall(predicate)
        if ok and res then
            return res
        end
        task.wait(0.18)
    until os.clock() >= deadline
    if message then
        error(message, 0)
    end
    return false
end

-- Gọi Remote có timeout độc lập từng lệnh (không kẹt cờ inFlight toàn cục như script cũ)
local function invokeWithTimeout(remote, timeoutSec, ...)
    if state.cancelled then
        error("Da dung theo yeu cau.", 0)
    end
    if not remote then
        return false, "Remote nil"
    end
    local args = table.pack(...)
    local done = false
    local packedResult = nil

    task.spawn(function()
        packedResult = table.pack(pcall(function()
            return remote:InvokeServer(table.unpack(args, 1, args.n))
        end))
        done = true
    end)

    local deadline = os.clock() + (tonumber(timeoutSec) or HuntConfig.RequestTimeout or 25)
    while not done and os.clock() < deadline do
        if state.cancelled then
            error("Da dung theo yeu cau.", 0)
        end
        task.wait(0.08)
    end

    if not done or not packedResult then
        return false, "Remote timeout"
    end
    if not packedResult[1] then
        return false, tostring(packedResult[2])
    end
    return true, table.unpack(packedResult, 2, packedResult.n)
end

local label, overlay, stopButton
local function renderStatus()
    if not label then return end
    local text = (state.message or "Dang khoi dong...")
        .. string.format("\nCtrl phai: an/hien | Da quay: %d luot | Star Remnant: %d",
            state.pulls, state.remnants or 0)
    if HuntConfig.ShowTimer then
        local elapsed = math.max(0, math.floor((state.finishedAt or os.clock()) - state.startedAt))
        text = text .. string.format(" | %02d:%02d:%02d",
            math.floor(elapsed / 3600), math.floor(elapsed / 60) % 60, elapsed % 60)
    end
    label.Text = text
end

local function status(text)
    state.message = text
    renderStatus()
    print("[AA-Compass] " .. tostring(text))
end

local function logAccountResult(fileName, lineText)
    if not HuntConfig.SaveLocalLogs then return end
    pcall(function()
        if type(appendfile) == "function" then
            appendfile(fileName, lineText .. "\n")
        elseif type(writefile) == "function" then
            local prev = ""
            if type(isfile) == "function" and isfile(fileName) and type(readfile) == "function" then
                prev = readfile(fileName) or ""
            end
            writefile(fileName, prev .. lineText .. "\n")
        end
    end)
end

local function finish(kind, text)
    state.finishedAt = os.clock()
    state.running = false
    if state.unitConnection then
        pcall(function() state.unitConnection:Disconnect() end)
    end
    if state.gui then
        if stopButton then stopButton.Visible = false end
        if overlay then
            overlay.BackgroundColor3 = kind == "success" and Color3.fromRGB(25, 210, 90)
                or kind == "empty" and Color3.fromRGB(230, 45, 55)
                or kind == "stopped" and Color3.fromRGB(100, 110, 125)
                or Color3.fromRGB(240, 160, 35)
            overlay.Visible = true
        end
        state.gui.Enabled = true
    end
    state.outcome = kind
    status(text)
end

local function dismissBlockingPopups(playerGui)
    if not playerGui then return end
    for _, obj in ipairs(playerGui:GetDescendants()) do
        if obj:IsA("TextButton") and obj.Visible and obj ~= stopButton then
            if not (state.gui and obj:IsDescendantOf(state.gui)) then
                local txt = string.lower((obj.Text or ""):gsub("%s+", " "):match("^%s*(.-)%s*$") or "")
                if txt:find("i understand", 1, true) or txt:find("got it", 1, true) then
                    local fired = false
                    pcall(function()
                        if type(firesignal) == "function" then
                            pcall(firesignal, obj.Activated)
                            pcall(firesignal, obj.MouseButton1Click)
                            fired = true
                        elseif type(getconnections) == "function" then
                            for _, conn in ipairs(getconnections(obj.Activated)) do conn:Fire(); fired = true end
                            for _, conn in ipairs(getconnections(obj.MouseButton1Click)) do conn:Fire(); fired = true end
                        end
                    end)
                    if not fired and obj.AbsoluteSize.X > 4 and obj.AbsoluteSize.Y > 4 then
                        local insY = 36
                        pcall(function() insY = GuiService:GetGuiInset().Y end)
                        local cx = math.floor(obj.AbsolutePosition.X + obj.AbsoluteSize.X * 0.5)
                        local cy = math.floor(obj.AbsolutePosition.Y + obj.AbsoluteSize.Y * 0.5 + insY)
                        if not (cx < 120 and cy < 100) then
                            VIM:SendMouseButtonEvent(cx, cy, 0, true, game, 0)
                            VIM:SendMouseButtonEvent(cx, cy, 0, false, game, 0)
                        end
                    end
                end
            end
        end
    end
end

task.spawn(function()
    local ok, err = pcall(function()
        assert(HuntConfig.SummonCount == 1 or HuntConfig.SummonCount == 10, "SummonCount phai la 1 hoac 10")
        await(function() return game:IsLoaded() and Players.LocalPlayer end, 60, "Game chua load xong.")
        local player = Players.LocalPlayer
        local playerGui = player:WaitForChild("PlayerGui", 30)
        assert(playerGui, "Khong tim thay PlayerGui")

        -- Chống AFK bị văng game sau 20 phút
        pcall(function()
            local vu = game:GetService("VirtualUser")
            table.insert(state.connections, player.Idled:Connect(function()
                vu:CaptureController()
                vu:ClickButton2(Vector2.new())
            end))
        end)

        -- Khởi tạo HUD & Overlay giữ chuẩn tên cũ cho Tool nhận diện
        local gui = Instance.new("ScreenGui")
        gui.Name = "ElyssiaCompassStatus"
        gui.IgnoreGuiInset = true
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 10000
        gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        gui.Parent = playerGui
        state.gui = gui

        overlay = Instance.new("Frame")
        overlay.Name = "ResultTint"
        overlay.Size = UDim2.fromScale(1, 1)
        overlay.BackgroundTransparency = HuntConfig.OverlayTransparency
        overlay.BorderSizePixel = 0
        overlay.Active = false
        overlay.Visible = false
        overlay.ZIndex = 1
        overlay.Parent = gui

        label = Instance.new("TextLabel")
        label.Name = "Status"
        label.AnchorPoint = Vector2.new(0.5, 0)
        label.Position = UDim2.fromScale(0.5, 0.05)
        label.Size = UDim2.new(0.76, 0, 0, 86)
        label.BackgroundColor3 = Color3.fromRGB(18, 23, 30)
        label.BackgroundTransparency = 0.16
        label.TextColor3 = Color3.new(1, 1, 1)
        label.Font = Enum.Font.GothamBold
        label.TextSize = 17
        label.TextWrapped = true
        label.Active = false
        label.ZIndex = 2
        label.Parent = gui

        stopButton = Instance.new("TextButton")
        stopButton.Name = "Stop"
        stopButton.AnchorPoint = Vector2.new(0.5, 0)
        stopButton.Position = UDim2.new(0.5, 0, 0.05, 92)
        stopButton.Size = UDim2.fromOffset(180, 34)
        stopButton.BackgroundColor3 = Color3.fromRGB(55, 65, 80)
        stopButton.TextColor3 = Color3.new(1, 1, 1)
        stopButton.Font = Enum.Font.GothamBold
        stopButton.TextSize = 14
        stopButton.Text = "DUNG QUAY"
        stopButton.ZIndex = 2
        stopButton.Parent = gui

        table.insert(state.connections, stopButton.Activated:Connect(state.Stop))
        table.insert(state.connections, UIS.InputBegan:Connect(function(input)
            if input.KeyCode == Enum.KeyCode.RightControl then
                gui.Enabled = not gui.Enabled
            end
        end))

        local endpoints = RS:WaitForChild("endpoints", 30)
        local toServer = endpoints and endpoints:WaitForChild("client_to_server", 30)
        local toClient = endpoints and endpoints:WaitForChild("server_to_client", 30)
        assert(toServer and toClient, "Khong tim thay endpoints client_to_server")

        local function findRemote(name)
            return toServer:FindFirstChild(name) or toServer:WaitForChild(name, 8)
        end

        local pinDismiss = toServer:FindFirstChild("pin_dismiss_notice")
        if pinDismiss then
            pcall(function() invokeWithTimeout(pinDismiss, 4) end)
        end
        dismissBlockingPopups(playerGui)

        status("Dang nap Loader & Session cua Anime Adventures...")
        local src = RS:WaitForChild("src", 30)
        local loaderScript = src and src:WaitForChild("Loader", 30)
        assert(loaderScript, "Khong tim thay src.Loader")
        local Loader = require(loaderScript)

        local Summon, GUI, Lobby, Core, Banners, UnitsData
        await(function()
            Summon = Loader.load_client_service(loaderScript, "SummonServiceClient")
            GUI = Loader.load_client_service(loaderScript, "GUIService")
            return Summon and Summon.session and Summon.session.inventory
                and Summon.session.collection and Summon.session.collection.collection_profile_data
        end, 60, "Session game chua san sang.")

        pcall(function() Lobby = Loader.load_client_service(loaderScript, "LobbyServiceClient") end)
        pcall(function() Core = Loader.load_core_service(loaderScript, "SummonServiceCore") end)
        pcall(function() Banners = Loader.load_data(loaderScript, "Banners") end)
        pcall(function() UnitsData = Loader.load_data(loaderScript, "Units") end)

        if HuntConfig.ForceSkipSummonAnim and GUI and GUI.summon_ui then
            pcall(function()
                for k, fn in pairs(GUI.summon_ui) do
                    if type(fn) == "function" then
                        local kl = string.lower(tostring(k))
                        if kl == "play_hatch_animation" or kl == "hatch_animation" or kl == "animate_hatch" then
                            GUI.summon_ui[k] = function(self, ...)
                                if type(self) == "table" then self.hatching = false end
                                return
                            end
                        end
                    end
                end
            end)
        end

        local session = Summon.session
        local stats = player:WaitForChild("_stats", 20)
        local gemsObj = stats and stats:WaitForChild("gem_amount", 10)

        local function getGems()
            if gemsObj and type(gemsObj.Value) == "number" then
                return gemsObj.Value
            end
            if session and type(session.gems) == "number" then
                return session.gems
            end
            return 0
        end

        local function getNormalItemsTable()
            local inv = session and session.inventory and session.inventory.inventory_profile_data
            return (type(inv) == "table" and type(inv.normal_items) == "table") and inv.normal_items or {}
        end

        local function getStarRemnantCount()
            local normal = getNormalItemsTable()
            local limRem = tonumber(normal["star_remnant_limited"]) or 0
            local regRem = tonumber(normal["star_remnant"]) or 0
            local extraCnt = 0
            for k, v in pairs(normal) do
                if type(k) == "string" and type(v) == "number" and v > 0 then
                    local kl = string.lower(k)
                    if kl ~= "star_remnant_limited" and kl ~= "star_remnant" and kl:find("star_remnant", 1, true) then
                        extraCnt = extraCnt + v
                    end
                end
            end
            return (limRem + regRem + extraCnt)
        end

        task.spawn(function()
            while state.running and env[KEY] == state do
                state.remnants = getStarRemnantCount()
                renderStatus()
                dismissBlockingPopups(playerGui)
                task.wait(0.8)
            end
        end)

        local function getCompassInfo()
            local normal = getNormalItemsTable()
            local exact = tonumber(normal[HuntConfig.CompassItem]) or 0
            if exact > 0 then
                return exact, HuntConfig.CompassItem
            end
            for k, v in pairs(normal) do
                if type(k) == "string" and type(v) == "number" and v > 0 then
                    if string.lower(k):find("celestial_compass", 1, true) then
                        return v, k
                    end
                end
            end
            local fallbackCnt = 0
            pcall(function()
                fallbackCnt = tonumber(Summon.get_owned_celestial_compasses(HuntConfig.CompassItem)) or 0
            end)
            if fallbackCnt == 0 then
                pcall(function()
                    fallbackCnt = tonumber(Summon:get_owned_celestial_compasses(HuntConfig.CompassItem)) or 0
                end)
            end
            return fallbackCnt, HuntConfig.CompassItem
        end

        local function resolveUnitIdByName(targetName, candidateIds)
            if not targetName or targetName == "" then return nil end
            local needle = string.lower(targetName:gsub("%s+", " "):match("^%s*(.-)%s*$"))
            if type(UnitsData) == "table" then
                if candidateIds then
                    for _, id in ipairs(candidateIds) do
                        local info = UnitsData[id]
                        local dName = type(info) == "table" and (info.name or info.display_name or info.title)
                        if type(dName) == "string" and string.lower(dName:gsub("%s+", " ")) == needle then
                            return id
                        end
                    end
                end
                for id, info in pairs(UnitsData) do
                    local dName = type(info) == "table" and (info.name or info.display_name or info.title)
                    if type(dName) == "string" and string.lower(dName:gsub("%s+", " ")) == needle then
                        return id
                    end
                end
            end
            return nil
        end

        pcall(function()
            local earlyId = resolveUnitIdByName(HuntConfig.TargetName)
            if earlyId then
                HuntConfig.TargetUnit = earlyId
            end
        end)

        local function getOwnedTargetUnits()
            local matches = {}
            local owned = session and session.collection and session.collection.collection_profile_data
                and session.collection.collection_profile_data.owned_units
            if type(owned) ~= "table" then
                return matches
            end
            local targetLow = string.lower(tostring(HuntConfig.TargetUnit or "elyssia"))
            for keyUuid, u in pairs(owned) do
                if type(u) == "table" then
                    local uid = string.lower(tostring(u.unit_id or ""))
                    if uid == targetLow or (targetLow == "elyssia" and uid:find("elyssia", 1, true)) then
                        if not u.uuid and type(keyUuid) == "string" then
                            u.uuid = keyUuid
                        end
                        table.insert(matches, u)
                    end
                end
            end
            table.sort(matches, function(a, b)
                if (a.shiny == true) ~= (b.shiny == true) then return a.shiny == true end
                return (tonumber(a._creation_time) or 0) > (tonumber(b._creation_time) or 0)
            end)
            return matches
        end

        local lockRemote = toServer:FindFirstChild("lock_unlock_unit")
        local function lockTargetUnit(unit)
            if not HuntConfig.LockUnitOnSummon or not lockRemote or type(unit) ~= "table" then return end
            if unit.locked == true or unit.is_locked == true then return end
            pcall(function()
                invokeWithTimeout(lockRemote, 5, unit.uuid)
            end)
        end

        local unitAdded = toClient:FindFirstChild("unit_added")
        if unitAdded and unitAdded:IsA("RemoteEvent") then
            state.unitConnection = unitAdded.OnClientEvent:Connect(function(unit)
                if type(unit) == "table" then
                    state.added = state.added + 1
                    local uid = string.lower(tostring(unit.unit_id or ""))
                    if uid == string.lower(tostring(HuntConfig.TargetUnit)) or uid:find("elyssia", 1, true) then
                        state.received = true
                    end
                end
            end)
        end

        local function completeWithElyssia(prefixMsg)
            local list = getOwnedTargetUnits()
            local u = list[1]
            if u then
                state.targetUuid = u.uuid
                lockTargetUnit(u)
            end
            state.received = true
            state.remnants = getStarRemnantCount()
            local gemsLeft = getGems()
            pcall(function()
                if GUI and GUI.summon_ui and GUI.summon_ui.screenGUI then
                    GUI.summon_ui.screenGUI.Enabled = false
                end
            end)
            logAccountResult(HuntConfig.ReadyRollLogFile, string.format("%s|%s|Remnants:%d|Gems:%d|Pulls:%d", player.Name, HuntConfig.TargetName, state.remnants, gemsLeft, state.pulls))
            finish("success", string.format("%s | Star Remnant: %d | Gem du: %d", prefixMsg, state.remnants, gemsLeft))
        end

        -- =====================================================================
        -- BƯỚC 1: REDEEM FULL CODE & GOM REWARD MIỄN PHÍ (KỂ CẢ KHI ĐÃ CÓ ELYSSIA ĐỂ GOM ĐỦ STAR REMNANT CHO BẠN ROLL TAY!)
        -- =====================================================================
        local redeemCfg = HuntConfig.Redeem or {}
        if redeemCfg.Enabled then
            local redeemRemote = findRemote("redeem_code")
            if redeemRemote then
                local codeList = redeemCfg.Codes or {}
                for idx, rawCode in ipairs(codeList) do
                    local code = tostring(rawCode):match("^%s*(.-)%s*$")
                    if code ~= "" then
                        status(string.format("Redeem code (%d/%d): %s | Gem: %d", idx, #codeList, code, getGems()))
                        local cOk, cRes = invokeWithTimeout(redeemRemote, redeemCfg.PerCodeTimeout or 8, code)
                        state.redeemResults[code] = cOk and tostring(cRes) or "timeout/err"
                        task.wait(math.max(0.25, tonumber(redeemCfg.Delay) or 0.45))
                    end
                end
            end
        end

        if HuntConfig.ClaimExtraRewards then
            local dailyRemote = toServer:FindFirstChild("claim_daily_reward")
            if dailyRemote then pcall(function() invokeWithTimeout(dailyRemote, 4) end) end
            local lvlRemote = toServer:FindFirstChild("claim_player_level_rewards")
            if lvlRemote then
                pcall(function() invokeWithTimeout(lvlRemote, 4) end)
                for _, lv in ipairs({ 5, 10, 15, 20 }) do
                    pcall(function() invokeWithTimeout(lvlRemote, 2, lv) end)
                end
            end
            local bpRemote = toServer:FindFirstChild("claim_battlepass_rewards")
            if bpRemote then pcall(function() invokeWithTimeout(bpRemote, 4) end) end
            local useItemRemote = toServer:FindFirstChild("use_item")
            if useItemRemote then
                local normal = getNormalItemsTable()
                for _, bKey in ipairs({ "broken_star_limited", "broken_star" }) do
                    local bCnt = tonumber(normal[bKey]) or 0
                    for _ = 1, math.min(bCnt, 20) do
                        pcall(function() invokeWithTimeout(useItemRemote, 4, bKey, 1) end)
                        pcall(function() invokeWithTimeout(useItemRemote, 4, bKey) end)
                        task.wait(0.2)
                    end
                end
            end
        end

        if (tonumber(HuntConfig.WaitNousigiClaimSeconds) or 0) > 0 and type(env.Config) == "table" then
            status("Cho Nousigi gom not Quest/Milestone lay them Gem & Star Remnant...")
            task.wait(tonumber(HuntConfig.WaitNousigiClaimSeconds))
        end

        -- Nếu nick đã có sẵn Elyssia thì dừng báo XANH luôn ngay sau khi đã gom đủ hết Code & Star Remnant!
        if #getOwnedTargetUnits() > 0 then
            completeWithElyssia("DA CO SAN " .. string.upper(HuntConfig.TargetName) .. " (SAN SANG ROLL TAY)")
            return
        end

        -- =====================================================================
        -- BƯỚC 2: CHỌN LA BÀN CELESTIAL COMPASS -> SUMMON ELYSSIA & DỪNG NGAY KHI NỔ
        -- =====================================================================
        local bannerId = (Summon and Summon.CELESTIAL_COMPASS_BANNER) or "EventClover"
        if type(Banners) == "table" and (not Banners[bannerId] or not Banners[bannerId].active) then
            for bKey, bVal in pairs(Banners) do
                if type(bVal) == "table" and bVal.active and tonumber(bVal.gem_cost) then
                    bannerId = bKey
                    break
                end
            end
        end

        local buyRemote = findRemote("buy_from_banner")
        local getUnitsRemote = findRemote("get_celestial_compass_units")
        local setPickRemote = findRemote("set_celestial_compass_pick")
        assert(buyRemote, "Khong tim thay Remote buy_from_banner")

        local function getCurrentCompassPick()
            local p1, p2
            pcall(function() p1, p2 = Summon.get_celestial_compass_pick(bannerId) end)
            if type(p1) == "table" then p1 = p1.unit_id or p1.pick or p1[1] end
            if not p1 then
                pcall(function() p1, p2 = Summon:get_celestial_compass_pick(bannerId) end)
                if type(p1) == "table" then p1 = p1.unit_id or p1.pick or p1[1] end
            end
            return p1, p2
        end

        pcall(function()
            if Loader.IsLobby and Lobby and type(Lobby.teleport_to_summon) == "function" then
                if not (GUI and GUI.summon_ui and GUI.summon_ui.screenGUI and GUI.summon_ui.screenGUI.Enabled) then
                    status("Dang di chuyen toi khu Summon...")
                    Lobby.teleport_to_summon()
                    await(function()
                        return GUI and GUI.summon_ui and GUI.summon_ui.screenGUI and GUI.summon_ui.screenGUI.Enabled
                    end, 8)
                    task.wait(math.max(0.4, tonumber(HuntConfig.PostTeleportDelay) or 1.2))
                end
            end
            if GUI and GUI.summon_ui then
                if GUI.summon_ui.screenGUI and not GUI.summon_ui.screenGUI.Enabled then
                    GUI.summon_ui.screenGUI.Enabled = true
                    task.wait(0.5)
                end
                pcall(function() GUI.summon_ui:change_banner(bannerId) end)
            end
        end)

        local currentPick = getCurrentCompassPick()
        if string.lower(tostring(currentPick or "")) ~= string.lower(tostring(HuntConfig.TargetUnit)) then
            status("Dang kiem tra Celestial Compass trong tui do...")
            local compassCnt, compassKey = 0, HuntConfig.CompassItem
            await(function()
                if #getOwnedTargetUnits() > 0 then return true end
                compassCnt, compassKey = getCompassInfo()
                currentPick = getCurrentCompassPick()
                return compassCnt >= 1 or string.lower(tostring(currentPick or "")) == string.lower(tostring(HuntConfig.TargetUnit))
            end, HuntConfig.CompassWaitSeconds or 25)

            if #getOwnedTargetUnits() > 0 then
                completeWithElyssia("DA NHAN " .. string.upper(HuntConfig.TargetName) .. " - DUNG QUAY")
                return
            end

            compassCnt, compassKey = getCompassInfo()
            currentPick = getCurrentCompassPick()

            if string.lower(tostring(currentPick or "")) ~= string.lower(tostring(HuntConfig.TargetUnit)) then
                if compassCnt < 1 then
                    logAccountResult(HuntConfig.EmptyLogFile, player.Name .. "|NO_COMPASS|Gems:" .. getGems())
                    finish("empty", "KHONG CO CELESTIAL COMPASS (Kiem tra Join Group Gomu) -> CHUYEN ANIME PIXEL")
                    return
                end

                status("Dang chon " .. HuntConfig.TargetName .. " tren Celestial Compass (" .. compassKey .. ")...")
                if getUnitsRemote then
                    local uOk, allowed = invokeWithTimeout(getUnitsRemote, 15, compassKey)
                    if uOk and type(allowed) == "table" then
                        local allowedIds = {}
                        for k, v in pairs(allowed) do
                            if type(v) == "string" then
                                table.insert(allowedIds, v)
                            elseif type(k) == "string" and v then
                                table.insert(allowedIds, k)
                            end
                        end
                        local byName = resolveUnitIdByName(HuntConfig.TargetName, allowedIds)
                        if byName then
                            HuntConfig.TargetUnit = byName
                        else
                            for _, id in ipairs(allowedIds) do
                                if string.lower(id):find("elyssia", 1, true) then
                                    HuntConfig.TargetUnit = id
                                    break
                                end
                            end
                        end
                    end
                end

                if setPickRemote then
                    for _, argsTry in ipairs({
                        { compassKey, HuntConfig.TargetUnit },
                        { bannerId, compassKey, HuntConfig.TargetUnit },
                        { HuntConfig.TargetUnit, compassKey },
                    }) do
                        local callOk, res = invokeWithTimeout(setPickRemote, 12, table.unpack(argsTry))
                        local chkPick = getCurrentCompassPick()
                        if (callOk and res ~= false) or string.lower(tostring(chkPick or "")) == string.lower(tostring(HuntConfig.TargetUnit)) then
                            break
                        end
                        task.wait(0.35)
                    end
                end
            end
        end

        -- Bật Quick Summon & Auto Sell rác (Rare/Epic) để không đầy túi khi quay
        pcall(function()
            local settingsFolder = player:FindFirstChild("_settings") or player:WaitForChild("_settings", 8)
            local toggleRemote = findRemote("toggle_setting")
            if settingsFolder and toggleRemote then
                local function applySetting(sName, val)
                    if val == nil then return end
                    local obj = settingsFolder:FindFirstChild(sName)
                    if obj and obj.Value ~= val then
                        invokeWithTimeout(toggleRemote, 5, sName, val)
                    end
                end
                applySetting("quick_summon", HuntConfig.QuickSummon)
                local as = HuntConfig.AutoSell or {}
                for _, rar in ipairs({ "Rare", "Epic", "Legendary" }) do
                    local suf = string.lower(rar)
                    applySetting("autosell_" .. suf, (as.Normal or {})[rar])
                    applySetting("autosell_" .. suf .. "_shiny", (as.Shiny or {})[rar])
                    applySetting("autosell_" .. suf .. "_skins", (as.Skins or {})[rar])
                end
                applySetting("autosell_traits", as.WithTraits)
            end
        end)

        local function getSinglePullPrice()
            local baseCost = (type(Banners) == "table" and Banners[bannerId] and tonumber(Banners[bannerId].gem_cost)) or 50
            local calc = nil
            if Core and type(Core.calculate_hatch_price) == "function" then
                pcall(function()
                    calc = Core.calculate_hatch_price(session, baseCost, "gems")
                end)
            end
            return (type(calc) == "number" and calc > 0) and calc or baseCost
        end

        local function waitSummonIdle()
            local deadline = os.clock() + (tonumber(HuntConfig.AnimationTimeout) or 12)
            local idleSince = nil
            while os.clock() < deadline do
                if state.cancelled then error("Da dung theo yeu cau.", 0) end
                dismissBlockingPopups(playerGui)
                local isHatching = false
                local infoOpen = false
                pcall(function()
                    if HuntConfig.ForceSkipSummonAnim and GUI and GUI.summon_ui then
                        GUI.summon_ui.hatching = false
                    end
                    isHatching = (GUI and GUI.summon_ui and GUI.summon_ui.hatching) == true
                    infoOpen = (GUI and GUI.summon_ui and GUI.summon_ui.unitInfoGUI and GUI.summon_ui.unitInfoGUI.Enabled) == true
                end)
                if infoOpen then
                    pcall(function() GUI.summon_ui.unitInfoGUI.Enabled = false end)
                end
                if not isHatching then
                    idleSince = idleSince or os.clock()
                    if os.clock() - idleSince >= 0.3 then
                        return true
                    end
                else
                    idleSince = nil
                end
                task.wait(0.2)
            end
            return false
        end

        local summonDelay = math.max(0.25, tonumber(HuntConfig.SummonDelay) or 0.9)
        local consecutiveTimeouts = 0
        local autosellRemote = toServer:FindFirstChild("autosell_hatched_units")

        while true do
            if state.cancelled then error("Da dung theo yeu cau.", 0) end
            if state.received or #getOwnedTargetUnits() > 0 then
                waitSummonIdle()
                completeWithElyssia("DA NHAN " .. string.upper(HuntConfig.TargetName) .. " - DUNG QUAY")
                return
            end

            waitSummonIdle()
            if state.received or #getOwnedTargetUnits() > 0 then
                completeWithElyssia("DA NHAN " .. string.upper(HuntConfig.TargetName) .. " - DUNG QUAY")
                return
            end

            pcall(function()
                if GUI and GUI.summon_ui then GUI.summon_ui:change_banner(bannerId) end
            end)

            local singlePrice = getSinglePullPrice()
            local curGems = getGems()
            if curGems < singlePrice then
                logAccountResult(HuntConfig.EmptyLogFile, string.format("%s|OUT_OF_GEMS_NO_ELYSSIA|Pulls:%d|GemsLeft:%d", player.Name, state.pulls, curGems))
                finish("empty", string.format("HET GEM (%d gem, %d luot) - CHUA RA %s!", curGems, state.pulls, string.upper(HuntConfig.TargetName)))
                return
            end

            local freeSlots = math.huge
            pcall(function()
                local cap = session.collection.collection_profile_data.capacity
                local curSize = session.collection:size()
                if type(cap) == "number" and type(curSize) == "number" then
                    freeSlots = cap - curSize
                end
            end)

            if freeSlots < 2 and autosellRemote then
                pcall(function() invokeWithTimeout(autosellRemote, 5) end)
                task.wait(0.25)
            end

            local count = HuntConfig.SummonCount
            if count == 10 and (curGems < singlePrice * 10 or freeSlots < 10) then
                if HuntConfig.FallbackToSingle and freeSlots >= 1 and curGems >= singlePrice then
                    count = 1
                elseif freeSlots < 1 then
                    logAccountResult(HuntConfig.EmptyLogFile, player.Name .. "|BAG_FULL_NO_ELYSSIA")
                    finish("empty", "TUI UNIT DAY & CHUA RA " .. string.upper(HuntConfig.TargetName) .. "!")
                    return
                else
                    logAccountResult(HuntConfig.EmptyLogFile, player.Name .. "|OUT_OF_GEMS_NO_ELYSSIA")
                    finish("empty", "KHONG DU GEM QUAY TIEP!")
                    return
                end
            end

            local beforeGems = curGems
            local beforeAdded = state.added
            status(string.format("Dang Summon %s x%d | Gem: %d", HuntConfig.TargetName, count, beforeGems))

            local bOk, accepted = invokeWithTimeout(buyRemote, 25, bannerId, count == 10 and "gems10" or "gems")
            if not bOk then
                consecutiveTimeouts = consecutiveTimeouts + 1
                status(string.format("Summon phan hoi cham (%d/%d), thu lai...", consecutiveTimeouts, HuntConfig.MaxConsecutiveTimeouts))
                if consecutiveTimeouts >= HuntConfig.MaxConsecutiveTimeouts then
                    error("Server Summon timeout lien tiep qua gioi han.", 0)
                end
                task.wait(1.8)
            elseif accepted == false then
                consecutiveTimeouts = consecutiveTimeouts + 1
                task.wait(1.2)
                if consecutiveTimeouts >= HuntConfig.MaxConsecutiveTimeouts then
                    error("Server tu choi buy_from_banner.", 0)
                end
            else
                state.pulls = state.pulls + count
                local synced = await(function()
                    return state.received or #getOwnedTargetUnits() > 0 or getGems() < beforeGems or state.added > beforeAdded
                end, 12)
                consecutiveTimeouts = synced and 0 or (consecutiveTimeouts + 1)
            end

            if state.received or #getOwnedTargetUnits() > 0 then
                waitSummonIdle()
                completeWithElyssia("DA NHAN " .. string.upper(HuntConfig.TargetName) .. " - DUNG QUAY")
                return
            end
            task.wait(summonDelay)
        end
    end)

    if not ok then
        finish(state.cancelled and "stopped" or "error", tostring(err))
    end
end)

return state
