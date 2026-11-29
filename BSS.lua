-- BSS Sprout Hop (compact + auto-reexec)
-- queue_on_teleport so it comes back after every hop

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local VirtualUser = game:GetService("VirtualUser")
local CoreGui = game:GetService("CoreGui")

local LP = Players.LocalPlayer
local PlaceId = game.PlaceId

-- ========== paste the whole script into this string for re-exec ==========
-- (executor will re-run this exact source after teleport)
local SOURCE = [==[
-- will be replaced at runtime, see bottom
]==]

local C = {
    On = true,                 -- auto-start after hop
    HopDelay = 2.2,
    MaxPlr = 18,
    MinLoot = 10,
    Tween = 28,
    MaxServerPages = 10,
    Fields = {
        ["Sunflower Field"] = true,
        ["Dandelion Field"] = true,
        ["Mushroom Field"] = true,
        ["Blue Flower Field"] = true,
        ["Clover Field"] = true,
        ["Strawberry Field"] = true,
        ["Spider Field"] = true,
        ["Bamboo Field"] = true,
        ["Pineapple Field"] = true,
        ["Pumpkin Field"] = true,
        ["Pine Tree Forest"] = true,
        ["Rose Field"] = true,
        ["Mountain Top Field"] = true,
        ["Cactus Field"] = true,
        ["Coconut Field"] = true,
        ["Pepper Patch"] = true,
        ["Stump Field"] = true,
        ["Hub Field"] = true,
    }
}

local S = {
    busy = false,
    status = "boot",
    found = 0,
    last = "-",
    pages = 0,
    serverCount = 0,
    requestFailures = 0,
    lastError = nil
}

local FieldOrder = {
    "Sunflower Field","Dandelion Field","Mushroom Field","Blue Flower Field",
    "Clover Field","Strawberry Field","Spider Field","Bamboo Field",
    "Pineapple Field","Pumpkin Field","Pine Tree Forest","Rose Field",
    "Mountain Top Field","Cactus Field","Coconut Field","Pepper Patch",
    "Stump Field","Hub Field"
}

-- ---------- helpers ----------
local function hrp()
    local c = LP.Character
    return c and c:FindFirstChild("HumanoidRootPart")
end

LP.Idled:Connect(function()
    VirtualUser:CaptureController()
    VirtualUser:ClickButton2(Vector2.new())
end)

local function tween(pos)
    local r = hrp()
    if not r then return end
    local d = (r.Position - pos).Magnitude
    local t = math.clamp(d / C.Tween, 0.15, 3.8)
    local tw = TweenService:Create(r, TweenInfo.new(t, Enum.EasingStyle.Linear), {
        CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
    })
    tw:Play()
    tw.Completed:Wait()
end

local function fieldOf(pos)
    local best, bd = nil, 1e9
    for _, name in ipairs(FieldOrder) do
        if C.Fields[name] then
            local f = workspace:FindFirstChild(name)
            if f then
                local p = f:IsA("BasePart") and f or f:FindFirstChildWhichIsA("BasePart", true)
                if p then
                    local d = (p.Position - pos).Magnitude
                    if d < bd then bd = d; best = name end
                end
            end
        end
    end
    return best
end

-- faster scan: only look under known field folders first, then fallback
local function scanSprouts()
    local out = {}
    local function check(o)
        local n = string.lower(o.Name)
        if (string.find(n, "sprout") or string.find(n, "beanstalk"))
            and (o:IsA("Model") or o:IsA("BasePart")) then
            local pos = o:IsA("Model") and o:GetPivot().Position or o.Position
            local fld = fieldOf(pos)
            if fld and C.Fields[fld] then
                table.insert(out, {obj = o, pos = pos, field = fld})
            end
        end
    end

    for _, name in ipairs(FieldOrder) do
        if C.Fields[name] then
            local f = workspace:FindFirstChild(name)
            if f then
                for _, o in ipairs(f:GetDescendants()) do
                    check(o)
                    if #out > 0 then return out end
                end
            end
        end
    end
    -- light fallback
    for _, o in ipairs(workspace:GetChildren()) do
        check(o)
        if o:IsA("Folder") or o:IsA("Model") then
            for _, d in ipairs(o:GetDescendants()) do
                check(d)
                if #out > 0 then return out end
            end
        end
        if #out > 0 then return out end
    end
    return out
end

local function tokensNear(origin, radius)
    local list = {}
    for _, t in ipairs(workspace:GetDescendants()) do
        if t:IsA("BasePart") and (t.Name == "Token" or string.find(string.lower(t.Name), "token")) then
            if (t.Position - origin).Magnitude < radius then
                table.insert(list, t)
            end
        end
    end
    return list
end

local function collectTokens(origin, minTime)
    local start = os.clock()
    local r = hrp()
    if not r then return end
    while C.On do
        local elapsed = os.clock() - start
        local toks = tokensNear(origin, 50)
        if elapsed >= minTime and #toks == 0 then break end
        if elapsed > 40 then break end
        for _, tok in ipairs(toks) do
            pcall(function()
                firetouchinterest(r, tok, 0)
                firetouchinterest(r, tok, 1)
            end)
        end
        local off = Vector3.new(math.random(-9, 9), 0, math.random(-9, 9))
        tween(origin + off)
        task.wait(0.28)
    end
end

local function breakSprout(entry)
    S.status = "break"
    local origin = entry.pos
    tween(origin)
    local start = os.clock()
    while C.On and entry.obj and entry.obj.Parent and os.clock() - start < 150 do
        local off = Vector3.new(math.random(-7, 7), 0, math.random(-7, 7))
        tween(origin + off)
        task.wait(0.55)
        if not entry.obj.Parent then break end
    end
end

local function doSprout(entry)
    S.busy = true
    S.found += 1
    S.last = entry.field
    S.status = "go"
    breakSprout(entry)
    S.status = "loot"
    collectTokens(entry.pos, C.MinLoot)
    S.status = "done"
    S.busy = false
end

-- ---------- hop + reexec ----------
local function queueSelf()
    -- most executors support queue_on_teleport
    if typeof(queue_on_teleport) == "function" then
        queue_on_teleport(SOURCE)
        return true
    end
    -- some use syn.queue_on_teleport
    if syn and typeof(syn.queue_on_teleport) == "function" then
        syn.queue_on_teleport(SOURCE)
        return true
    end
    -- fluxus / others
    if typeof(queueonteleport) == "function" then
        queueonteleport(SOURCE)
        return true
    end
    return false
end

local function fetchServerPage(url)
    local req

    if type(syn) == "table" and type(syn.request) == "function" then
        req = syn.request
    elseif type(http) == "table" and type(http.request) == "function" then
        req = http.request
    elseif type(http_request) == "function" then
        req = http_request
    elseif type(request) == "function" then
        req = request
    end

    if req then
        local ok, response = pcall(req, {
            Url = url,
            Method = "GET",
            Headers = { ["Accept"] = "application/json" }
        })
        if not ok then
            return nil, "executor request: " .. tostring(response)
        end

        if type(response) == "string" then
            return response
        end
        if type(response) ~= "table" then
            return nil, "empty executor response"
        end

        local code = tonumber(response.StatusCode or response.Status or response.status_code)
        local body = response.Body or response.body
        if code and (code < 200 or code >= 300) then
            return nil, "HTTP " .. tostring(code) .. (type(body) == "string" and (": " .. body:sub(1, 100)) or "")
        end
        if type(body) ~= "string" or body == "" then
            return nil, "executor returned no body"
        end
        return body
    end

    local ok, body = pcall(function()
        return game:HttpGet(url)
    end)
    if not ok then
        return nil, "game:HttpGet: " .. tostring(body)
    end
    if type(body) ~= "string" or body == "" then
        return nil, "game:HttpGet returned empty body"
    end
    return body
end

local function servers()
    local list, seen = {}, {}
    local cursor = nil
    local pages, failures = 0, 0
    local maxPages = C.MaxServerPages or 10
    local maxRetries = 3
    S.lastError = nil

    repeat
        local query = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100")
            :format(PlaceId)
        if cursor then
            query ..= "&cursor=" .. HttpService:UrlEncode(cursor)
        end

        local body, requestError
        for attempt = 1, maxRetries do
            body, requestError = fetchServerPage(query)
            if body then break end
            failures += 1
            task.wait(0.4 * attempt)
        end

        if not body then
            S.lastError = requestError or "request failed"
            break
        end

        local decoded, data = pcall(function()
            return HttpService:JSONDecode(body)
        end)
        if not decoded or type(data) ~= "table" then
            S.lastError = "invalid JSON: " .. tostring(data)
            break
        end
        if data.errors then
            local first = data.errors[1]
            S.lastError = "Roblox API: " .. tostring(first and (first.message or first.code) or "returned errors")
            break
        end
        if type(data.data) ~= "table" then
            S.lastError = "Roblox API response missing data"
            break
        end

        pages += 1
        for _, server in ipairs(data.data) do
            local id = server.id
            local playing = tonumber(server.playing)
            local capacity = tonumber(server.maxPlayers)
            if type(id) == "string"
                and id ~= game.JobId
                and not seen[id]
                and playing
                and capacity
                and playing < capacity
                and playing <= C.MaxPlr then
                seen[id] = true
                table.insert(list, server)
            end
        end

        cursor = data.nextPageCursor
        if type(cursor) ~= "string" or cursor == "" then
            cursor = nil
        else
            task.wait(0.15)
        end
    until not cursor or pages >= maxPages

    S.pages = pages
    S.serverCount = #list
    S.requestFailures = failures

    table.sort(list, function(a, b)
        local ap, bp = tonumber(a.playing) or math.huge, tonumber(b.playing) or math.huge
        if ap == bp then
            return (tonumber(a.maxPlayers) or 0) > (tonumber(b.maxPlayers) or 0)
        end
        return ap < bp
    end)

    return list
end

local function hop()
    if S.busy or not C.On then return end
    S.status = "hop"
    local list = servers()
    if #list == 0 then
        S.status = S.lastError and "api error" or "no srv"
        return
    end

    queueSelf()  -- critical: schedule re-run on next server

    for i = 1, math.min(4, #list) do
        local ok = pcall(function()
            TeleportService:TeleportToPlaceInstance(PlaceId, list[i].id, LP)
        end)
        if ok then
            task.wait(5)
            break
        end
        task.wait(0.25)
    end
end

-- ---------- main ----------
task.spawn(function()
    -- short settle so character / workspace exist after hop
    task.wait(1.1)
    while true do
        if C.On and not S.busy then
            local hits = scanSprouts()
            if #hits > 0 then
                doSprout(hits[1])
                if C.On then hop() end
            else
                hop()
            end
        end
        task.wait(C.HopDelay)
    end
end)

-- ---------- ui ----------
pcall(function() if CoreGui:FindFirstChild("SH") then CoreGui.SH:Destroy() end end)

local function obj(c, p, parent)
    local i = Instance.new(c)
    for k, v in pairs(p) do i[k] = v end
    if parent then i.Parent = parent end
    return i
end

local gui = obj("ScreenGui", {Name = "SH", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling}, CoreGui)

local box = obj("Frame", {
    Size = UDim2.fromOffset(200, 250),
    Position = UDim2.new(0, 14, 0.38, 0),
    BackgroundColor3 = Color3.fromRGB(20, 20, 24),
    BorderSizePixel = 0,
    Active = true,
    Draggable = true
}, gui)
obj("UICorner", {CornerRadius = UDim.new(0, 7)}, box)
obj("UIStroke", {Color = Color3.fromRGB(55, 55, 65), Thickness = 1}, box)

obj("TextLabel", {
    Size = UDim2.new(1, -10, 0, 20),
    Position = UDim2.fromOffset(7, 5),
    BackgroundTransparency = 1,
    Text = "sprout hop",
    Font = Enum.Font.Code,
    TextSize = 13,
    TextColor3 = Color3.fromRGB(195, 195, 205),
    TextXAlignment = Enum.TextXAlignment.Left
}, box)

local st = obj("TextLabel", {
    Size = UDim2.new(1, -10, 0, 14),
    Position = UDim2.fromOffset(7, 24),
    BackgroundTransparency = 1,
    Text = "status  boot",
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Color3.fromRGB(120, 165, 120),
    TextXAlignment = Enum.TextXAlignment.Left
}, box)

local info = obj("TextLabel", {
    Size = UDim2.new(1, -10, 0, 13),
    Position = UDim2.fromOffset(7, 38),
    BackgroundTransparency = 1,
    Text = "found 0  |  -",
    Font = Enum.Font.Code,
    TextSize = 10,
    TextColor3 = Color3.fromRGB(135, 135, 145),
    TextXAlignment = Enum.TextXAlignment.Left
}, box)

local tog = obj("TextButton", {
    Size = UDim2.new(1, -14, 0, 24),
    Position = UDim2.fromOffset(7, 56),
    BackgroundColor3 = Color3.fromRGB(42, 70, 48),
    Text = "on",
    Font = Enum.Font.Code,
    TextSize = 12,
    TextColor3 = Color3.fromRGB(220, 220, 230),
    BorderSizePixel = 0
}, box)
obj("UICorner", {CornerRadius = UDim.new(0, 5)}, tog)

tog.MouseButton1Click:Connect(function()
    C.On = not C.On
    tog.Text = C.On and "on" or "off"
    tog.BackgroundColor3 = C.On and Color3.fromRGB(42, 70, 48) or Color3.fromRGB(38, 38, 46)
    S.status = C.On and "run" or "off"
end)

local sc = obj("ScrollingFrame", {
    Size = UDim2.new(1, -14, 0, 150),
    Position = UDim2.fromOffset(7, 88),
    BackgroundColor3 = Color3.fromRGB(26, 26, 32),
    BorderSizePixel = 0,
    ScrollBarThickness = 3,
    CanvasSize = UDim2.fromOffset(0, #FieldOrder * 20)
}, box)
obj("UICorner", {CornerRadius = UDim.new(0, 5)}, sc)

for i, name in ipairs(FieldOrder) do
    local short = name:gsub(" Field", ""):gsub(" Forest", ""):gsub(" Patch", "")
    local b = obj("TextButton", {
        Size = UDim2.new(1, -5, 0, 18),
        Position = UDim2.fromOffset(2, (i - 1) * 20),
        BackgroundColor3 = C.Fields[name] and Color3.fromRGB(36, 54, 40) or Color3.fromRGB(40, 30, 30),
        Text = (C.Fields[name] and "● " or "○ ") .. short,
        Font = Enum.Font.Code,
        TextSize = 10,
        TextColor3 = Color3.fromRGB(195, 195, 205),
        TextXAlignment = Enum.TextXAlignment.Left,
        BorderSizePixel = 0
    }, sc)
    b.MouseButton1Click:Connect(function()
        C.Fields[name] = not C.Fields[name]
        b.Text = (C.Fields[name] and "● " or "○ ") .. short
        b.BackgroundColor3 = C.Fields[name] and Color3.fromRGB(36, 54, 40) or Color3.fromRGB(40, 30, 30)
    end)
end

task.spawn(function()
    while gui.Parent do
        st.Text = "status  " .. S.status
        info.Text = ("found %d | %s | srv %d/%d"):format(S.found, S.last, S.serverCount, S.pages)
        task.wait(0.35)
    end
end)

-- bind SOURCE so queue_on_teleport has the full script
-- (this file itself)
SOURCE = [[
loadstring(game:HttpGet("https://raw.githubusercontent.com/HolyRevo/BSS/refs/heads/main/BSS.lua"))()
]]

-- if you don't host it, use local autoexec / save the script in your executor's autoexec folder instead.
-- fallback: many executors keep autoexec scripts and re-run them on teleport when "auto execute" is on.

print("[sprout hop] loaded — queue_on_teleport ready")
