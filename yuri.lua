-- yuri
-- ff3 only
-- discord: later

if not game:IsLoaded() then game.Loaded:Wait() end

-- executor polyfills (Delta / mobile)
local getgenv = getgenv or getfenv or function() return _G end
local env = getgenv()
if type(env) ~= "table" then env = _G end
local loadstring = loadstring or load
if type(loadstring) ~= "function" and type(load) == "function" then loadstring = load end

local Shared = env
Shared.YuriShared = Shared.YuriShared or {}
local S = Shared.YuriShared

-- publish S keys into env so bare names (findClosestBall, yuriFn, ...) resolve
S._publish = function()
	local g = env
	if type(g) ~= "table" then g = _G end
	for k, v in pairs(S) do
		if type(k) == "string" and not k:match("^_") then
			g[k] = v
		end
	end
end


local function yuriHttpGet(url)
	local ok, body = pcall(function()
		return game:HttpGet(url)
	end)
	if ok and type(body) == "string" then return body end
	ok, body = pcall(function()
		return game:HttpGetAsync(url)
	end)
	if ok and type(body) == "string" then return body end
	local req = (syn and syn.request) or (http and http.request) or http_request or request
	if type(req) == "function" then
		ok, body = pcall(function()
			local r = req({ Url = url, Method = "GET" })
			return r and (r.Body or r.body)
		end)
		if ok and type(body) == "string" then return body end
	end
	return nil
end
S.yuriHttpGet = yuriHttpGet

local ver = "3.2.95"
-- mobile perf
local yuriMobile = false
local yuriAndroid = false
local yuriController = false
pcall(function()
	local u = game:GetService("UserInputService")
	yuriMobile = u.TouchEnabled and not u.KeyboardEnabled
	yuriController = u.GamepadEnabled
	pcall(function()
		local platform = u:GetPlatform()
		if platform == Enum.Platform.Android then
			yuriAndroid = true
			yuriMobile = true
		elseif platform == Enum.Platform.IOS then
			yuriMobile = true
		end
	end)
end)
if not yuriMobile then
	pcall(function()
		yuriMobile = game:GetService("GuiService"):IsTenFootInterface() == false
			and game:GetService("UserInputService").TouchEnabled
	end)
end
env.YURI_ANDROID = yuriAndroid
env.YURI_CONTROLLER = yuriController
env.YURI_MOBILE = yuriMobile
local yuriPerf = {
	magWait = (yuriAndroid and 0.09) or (yuriMobile and 0.06) or 0,
	loopMul = (yuriAndroid and 3) or (yuriMobile and 2) or 1,
}
local _yuriFrame = 0
S.yuriQbaEvery = function()
	local ultra = false
	pcall(function() ultra = S.ultraPerf and S.ultraPerf.Value end)
	if ultra then return yuriAndroid and 12 or 10 end
	if yuriAndroid then return 10 end
	if yuriMobile then return 8 end
	return 1
end
S.yuriPathEvery = function()
	local ultra = false
	pcall(function() ultra = S.ultraPerf and S.ultraPerf.Value end)
	if ultra then return yuriAndroid and 10 or 8 end
	if yuriAndroid then return 8 end
	if yuriMobile then return 6 end
	return 1
end

-- place: 82866880824588 (ff3 main)
getgenv().YURI_PLACE = 82866880824588
getgenv().YURI_VERSION = ver
getgenv().YURI_MOBILE = yuriMobile
S.yuriPlaceName = "Football Fusion 3"
pcall(function()
	local info = game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
	if info and type(info.Name) == "string" and #info.Name > 0 then
		S.yuriPlaceName = info.Name
	end
end)
getgenv().YURI_PLACE_NAME = S.yuriPlaceName

-- Nova-inspired ball flight + latency (Yuri 3.2.49)
S.YuriLatency = { rtt = 0.08, jitter = 0, _last = 0 }
local YuriLatency = S.YuriLatency
function YuriLatency.update()
	local now = os.clock()
	if now - YuriLatency._last < 0.25 then return end
	YuriLatency._last = now
	local ms
	pcall(function()
		ms = game:GetService('Stats').Network.ServerStatsItem['Data Ping']:GetValue()
	end)
	if type(ms) ~= 'number' or ms <= 0 then
		pcall(function()
			local pl = (Players and Players.LocalPlayer) or game:GetService('Players').LocalPlayer
			if pl then
				local half = pl:GetNetworkPing()
				if type(half) == 'number' then ms = half * 2000 end
			end
		end)
	end
	if type(ms) == 'number' and ms > 0 then
		local r = math.min(ms / 1000, 0.6)
		if YuriLatency.rtt <= 0 then YuriLatency.rtt = r else
			YuriLatency.jitter = YuriLatency.jitter + (math.abs(r - YuriLatency.rtt) - YuriLatency.jitter) * 0.2
			YuriLatency.rtt = YuriLatency.rtt + (r - YuriLatency.rtt) * 0.2
		end
	end
end
function YuriLatency.oneWay()
	YuriLatency.update()
	return YuriLatency.rtt * 0.5
end

S.YuriFlight = {
	GRAVITY = 28,
	WINDOW = 24,
	SAMPLE_DT = 1/120,
	_cache = {},
}
local YuriFlight = S.YuriFlight
function YuriFlight.isLoose(obj)
	if not obj or obj.Parent ~= workspace or not obj:IsA('BasePart') then return false end
	if obj.Name ~= 'Football' then return false end
	if obj.Anchored then return false end
	local root
	local okRoot = pcall(function()
		root = obj.AssemblyRootPart
	end)
	if okRoot and root and root ~= obj then
		return false
	end
	local s = obj.Size
	if s.X > 6 or s.Y > 6 or s.Z > 6 then return false end
	return true
end
function YuriFlight.get(ball)
	if not ball then return nil end
	local clock = os.clock()
	local f = YuriFlight._cache[ball]
	if not f then
		for k in pairs(YuriFlight._cache) do
			if not k.Parent then YuriFlight._cache[k] = nil end
		end
		f = { pts = {}, last = 0, p = ball.Position, v = ball.AssemblyLinearVelocity }
		YuriFlight._cache[ball] = f
	end
	if clock - f.last < YuriFlight.SAMPLE_DT then return f end
	f.last = clock
	local pos, vel = ball.Position, ball.AssemblyLinearVelocity
	if f.alv ~= vel then
		f.alv = vel
		table.clear(f.pts)
	end
	f.pts[#f.pts + 1] = { pos = pos, t = clock }
	if #f.pts > YuriFlight.WINDOW then table.remove(f.pts, 1) end
	-- simple parabola sample blend with live velocity
	local g = YuriFlight.GRAVITY
	f.p = pos
	f.v = vel
	-- refine Y from recent samples if enough points
	if #f.pts >= 4 then
		local a, b = f.pts[1], f.pts[#f.pts]
		local dt = math.max(b.t - a.t, 1e-3)
		local avgV = (b.pos - a.pos) / dt
		f.v = Vector3.new(vel.X * 0.65 + avgV.X * 0.35, vel.Y * 0.5 + avgV.Y * 0.5, vel.Z * 0.65 + avgV.Z * 0.35)
	end
	return f
end
function YuriFlight.predict(ball, ahead)
	ahead = tonumber(ahead) or 0.2
	local f = YuriFlight.get(ball)
	if not f then
		return ball.Position + ball.AssemblyLinearVelocity * ahead
	end
	local g = Vector3.new(0, -YuriFlight.GRAVITY, 0)
	return f.p + f.v * ahead + 0.5 * g * ahead * ahead
end
function YuriFlight.leadTime()
	return math.clamp(YuriLatency.oneWay() + 0.06, 0.05, 0.35)
end
getgenv().YuriFlight = YuriFlight
getgenv().YuriLatency = YuriLatency


if getgenv().YuriHub and getgenv().YuriHub.Unload then
	pcall(getgenv().YuriHub.Unload)
end

S.Yuri = {
	connections = {},
	cleanups = {},
	destroyed = false,
}
local Yuri = S.Yuri
getgenv().YuriHub = Yuri

-- angle safety (moon-ball clamp)
S.yuriClampAngle = function(a)
	a = tonumber(a) or 45
	if a < 5 then a = 5 end
	if a > 72 then a = 72 end -- hard cap stops moon balls
	return a
end

S.yuriIsFinite = function(n)
	return type(n) == "number" and n == n and n > -1e9 and n < 1e9
end
S.yuriSafeUnit = function(v, fallback)
	fallback = fallback or Vector3.new(0, 0, 1)
	if typeof(v) ~= "Vector3" then return fallback end
	local m = v.Magnitude
	if not S.yuriIsFinite(m) or m < 1e-4 then return fallback end
	return v / m
end
S.yuriSafeVec = function(v, fallback)
	fallback = fallback or Vector3.zero
	if typeof(v) ~= "Vector3" then return fallback end
	if not (S.yuriIsFinite(v.X) and S.yuriIsFinite(v.Y) and S.yuriIsFinite(v.Z)) then return fallback end
	return v
end


S.grab = function(n)
	local f
	pcall(function() f = getfenv(0)[n] end)
	if type(f) ~= "function" then pcall(function() f = getgenv()[n] end) end
	return type(f) == "function" and f or nil
end
S.yuriFn = S.grab
local yuriFn = S.yuriFn
yuriFn = S.yuriFn
pcall(S._publish)

S.track = function(c)
	if c and Yuri and Yuri.connections then table.insert(Yuri.connections, c) end
	return c
end
S.yuriTrack = S.track

S.onUnload = function(fn)
	table.insert(Yuri.cleanups, fn)
end
S.yuriOnUnload = S.onUnload

function Yuri.Unload()
	if Yuri.destroyed then return end
	Yuri.destroyed = true
	pcall(function() S.yuriAlive = false end)
	pcall(function() getgenv().YuriAlive = false end)
	for i,fn in pairs(Yuri.cleanups) do pcall(fn) end
	for i,c in pairs(Yuri.connections) do
		pcall(function()
			if typeof(c) == "RBXScriptConnection" then c:Disconnect()
			elseif type(c) == "table" and c.Disconnect then c:Disconnect() end
		end)
	end
	Yuri.connections = {}
	Yuri.cleanups = {}
	pcall(function()
		if YuriUI and YuriUI._lastGui then YuriUI._lastGui:Destroy() end
	end)
	pcall(function()
		local lp = game:GetService("Players").LocalPlayer
		local pg = lp and lp:FindFirstChild("PlayerGui")
		if pg then
			for _, n in ipairs({"YuriHub", "YuriMobileQBA", "YuriThrowHUD", "YuriLiveChat"}) do
				local g = pg:FindFirstChild(n)
				if g then g:Destroy() end
			end
		end
	end)
	if getgenv().YuriHub == Yuri then getgenv().YuriHub = nil end
end

Yuri.alive = function()
	return not Yuri.destroyed
end
S.yuriAlive = true
getgenv().YuriAlive = true

S.uis = game:GetService("UserInputService")
S.tween = game:GetService("TweenService")
S.rs = game:GetService("RunService")
S.cg = game:GetService("CoreGui")
S.plrs = game:GetService("Players")
S.ts = game:GetService("TextService")
S.hs = game:GetService("HttpService")

local UserInputService = S.uis
local TweenService = S.tween
local RunService = S.rs
local CoreGui = S.cg
local Players = S.plrs
local TextService = S.ts
local HttpService = S.hs
S.RunService = RunService
S.CoreGui = CoreGui
S.TextService = TextService

local lp = Players.LocalPlayer
if not lp then
	repeat task.wait() until Players.LocalPlayer or not task.wait(0.1)
	lp = Players.LocalPlayer
end
if not lp then return end

S.LocalPlayer = lp
local player = lp
S.players = Players

print("[yuri]", ver, lp.Name)

-- exec support: real/volt/potassium/velocity/sirhurt/synz/madium/delta
S.yuriIdentify = function()
	local n, v
	pcall(function()
		if identifyexecutor then n, v = identifyexecutor()
		elseif getexecutorname then n = getexecutorname() end
	end)
	n = tostring(n or "unknown"):lower()
	return n, tostring(v or "")
end
local EXEC_NAME, EXEC_VER = S.yuriIdentify()
getgenv().YuriExec = EXEC_NAME

-- shared env
if not getgenv then
	getgenv = function() return _G end
end

-- gethui / protect
S.yuriProtect = function(gui)
	if not gui then return end
	pcall(function()
		if gethui then
			gui.Parent = gethui()
			return
		end
		if syn and syn.protect_gui then
			syn.protect_gui(gui)
		elseif protect_gui then
			protect_gui(gui)
		elseif fluxus and fluxus.protect_gui then
			fluxus.protect_gui(gui)
		end
		local ok = pcall(function()
			gui.Parent = game:GetService("CoreGui")
		end)
		if not ok then
			gui.Parent = lp:WaitForChild("PlayerGui")
		end
	end)
end
getgenv().YuriProtectGui = S.yuriProtect

-- firetouchinterest discovery (mags) — do NOT install a silent no-op
if type(firetouchinterest) ~= "function" then
	local fti = nil
	pcall(function() fti = rawget(getgenv(), "firetouchinterest") end)
	if type(fti) ~= "function" then pcall(function() fti = getrenv and getrenv().firetouchinterest end) end
	if type(fti) ~= "function" then
		pcall(function()
			if syn and type(syn.firetouchinterest) == "function" then fti = syn.firetouchinterest end
		end)
	end
	if type(fti) ~= "function" then
		pcall(function()
			if fluxus and type(fluxus.firetouchinterest) == "function" then fti = fluxus.firetouchinterest end
		end)
	end
	if type(fti) == "function" then
		firetouchinterest = fti
		pcall(function() getgenv().firetouchinterest = fti end)
		getgenv().YuriNoFTI = false
	else
		-- leave nil; magnet workers skip until API exists
		getgenv().YuriNoFTI = true
		pcall(function()
			warn("[yuri] firetouchinterest missing — magnets will not fire on this executor")
		end)
	end
end

-- clipboard
if type(setclipboard) ~= "function" then
	setclipboard = function(t)
		t = tostring(t or "")
		pcall(function()
			if toclipboard then toclipboard(t)
			elseif Clipboard and Clipboard.set then Clipboard.set(t)
			elseif syn and syn.write_clipboard then syn.write_clipboard(t)
			end
		end)
	end
end
if type(getclipboard) ~= "function" then
	getclipboard = function()
		local r
		pcall(function()
			if Clipboard and Clipboard.get then r = Clipboard.get() end
		end)
		return r
	end
end

-- filesystem optional (configs)
S.yuriHasFS = function()
	return type(writefile) == "function" and type(readfile) == "function"
end
getgenv().YuriHasFS = S.yuriHasFS()

-- request / http
if type(request) ~= "function" then
	pcall(function()
		request = (syn and syn.request)
			or (http and http.request)
			or http_request
			or (fluxus and fluxus.request)
	end)
end

-- mobile
S.YURI_MOBILE = false
pcall(function()
	S.YURI_MOBILE = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end)
if EXEC_NAME and EXEC_NAME:find("delta") then S.YURI_MOBILE = true end
local YURI_MOBILE = S.YURI_MOBILE
getgenv().YuriMobile = YURI_MOBILE

print("[yuri] exec:", EXEC_NAME, EXEC_VER, YURI_MOBILE and "mobile" or "pc")

pcall(function()
    print('[yuri] executor:', (yuriFn('identifyexecutor') and yuriFn('identifyexecutor')()) or (yuriFn('getexecutorname') and yuriFn('getexecutorname')()) or 'unknown')
end)
print('[yuri] boot ok')
pcall(S._publish)
S.YURI_MOBILE = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
YURI_MOBILE = S.YURI_MOBILE
print('[yuri] device:', YURI_MOBILE and 'mobile/touch' or 'pc')
S.yuriWait = function(pc, mobile)
    task.wait((S.YURI_MOBILE or YURI_MOBILE) and (mobile or 0.12) or (pc or 0.03))
end

-- Dribbble "interface nexonix" inspired: deep charcoal + indigo/violet accent
S.ACCENT = Color3.fromRGB(88, 101, 242)       -- nexonix indigo
S.ACCENT_DIM = Color3.fromRGB(67, 76, 190)
S.ACCENT_HOT = Color3.fromRGB(129, 140, 248)
S.BG = Color3.fromRGB(9, 9, 11)               -- near-black shell
S.BG2 = Color3.fromRGB(14, 14, 17)            -- sidebar
S.BG3 = Color3.fromRGB(22, 22, 26)            -- elevated card
S.ROW = Color3.fromRGB(18, 18, 22)            -- control row
S.TEXT = Color3.fromRGB(250, 250, 252)
S.TEXT_DIM = Color3.fromRGB(140, 140, 150)
S.STROKE = Color3.fromRGB(39, 39, 46)
S.GLASS = Color3.fromRGB(12, 12, 15)
S.CYAN = Color3.fromRGB(34, 211, 238)
S.CYAN_DIM = Color3.fromRGB(6, 182, 212)
S.AMBER = Color3.fromRGB(251, 191, 36)
S.AMBER_DIM = Color3.fromRGB(185, 28, 28)

local ACCENT, ACCENT_DIM, ACCENT_HOT = S.ACCENT, S.ACCENT_DIM, S.ACCENT_HOT
local BG, BG2, BG3, ROW = S.BG, S.BG2, S.BG3, S.ROW
local TEXT, TEXT_DIM, STROKE, GLASS = S.TEXT, S.TEXT_DIM, S.STROKE, S.GLASS
local CYAN, CYAN_DIM, AMBER, AMBER_DIM = S.CYAN, S.CYAN_DIM, S.AMBER, S.AMBER_DIM

pcall(S._publish)
S.gethui_ = (function()
	local fn = yuriFn or S.yuriFn
	if type(fn) == 'function' then return fn('gethui') end
	local g
	pcall(function() g = gethui end)
	return g
end)()
S.getGuiParent = function()
	local g
	pcall(function()
		if gethui then g = gethui() end
	end)
	if g then return g end
	local ok = pcall(function()
		g = game:GetService("CoreGui")
		local _ = g.Name
	end)
	if ok and g then return g end
	return lp:FindFirstChild("PlayerGui") or lp:WaitForChild("PlayerGui", 5)
end

S.corner = function(p, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r or 8)
    c.Parent = p
    return c
end

S.stroke = function(p, col, th, tr)
    local s = Instance.new("UIStroke")
    s.Color = col or STROKE
    s.Thickness = th or 1
    s.Transparency = tr or 0.3
    s.Parent = p
    return s
end

S.pad = function(p, t, b, l, r)
    local u = Instance.new("UIPadding")
    u.PaddingTop = UDim.new(0, t or 8)
    u.PaddingBottom = UDim.new(0, b or 8)
    u.PaddingLeft = UDim.new(0, l or 10)
    u.PaddingRight = UDim.new(0, r or 10)
    u.Parent = p
    return u
end

S.gradient = function(p, c1, c2, rot)
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, c1),
        ColorSequenceKeypoint.new(1, c2),
    })
    g.Rotation = rot or 90
    g.Parent = p
    return g
end

S._usedNames = {}
local _usedNames = S._usedNames
S.uniqueName = function(name)
    name = (type(name) == "string" and name ~= "" and name) or "Flag"
    if not _usedNames[name] then _usedNames[name] = true return name end
    local i = 2
    while _usedNames[name .. " " .. i] do i = i + 1 end
    local out = name .. " " .. i
    _usedNames[out] = true
    return out
end

pcall(S._publish)
local YuriUI = {}
YuriUI.__index = YuriUI

function YuriUI:CreateWindow(opts)
    opts = opts or {}
    local self = setmetatable({}, YuriUI)

    local gui = Instance.new("ScreenGui")
    gui.Name = "YuriHub"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 100
    pcall(function()
		if getgenv().YuriProtectGui then getgenv().YuriProtectGui(gui) return end
        if syn and syn.protect_gui then syn.protect_gui(gui) end
		if protect_gui then protect_gui(gui) end
    end)
    if not gui.Parent then
		gui.Parent = S.getGuiParent()
	end
    self.Gui = gui
    YuriUI._lastGui = gui


    -- yuri glass status pill (top)
    local fpsHud = Instance.new("Frame")
    fpsHud.Name = "FpsHud"
    fpsHud.AutomaticSize = Enum.AutomaticSize.X
    fpsHud.Size = UDim2.fromOffset(0, 30)
    fpsHud.Position = UDim2.new(1, -16, 0, 12)
    fpsHud.AnchorPoint = Vector2.new(1, 0)
    fpsHud.BackgroundColor3 = Color3.fromRGB(9, 9, 11)
    fpsHud.BackgroundTransparency = 0.08
    fpsHud.BorderSizePixel = 0
    fpsHud.Parent = gui
    S.corner(fpsHud, 12)
    local fpsStroke = S.stroke(fpsHud, Color3.fromRGB(88, 101, 242), 1, 0.55)

    local fpsPad = Instance.new("UIPadding")
    fpsPad.PaddingLeft = UDim.new(0, 10)
    fpsPad.PaddingRight = UDim.new(0, 12)
    fpsPad.Parent = fpsHud

    local fpsLayout = Instance.new("UIListLayout")
    fpsLayout.FillDirection = Enum.FillDirection.Horizontal
    fpsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
    fpsLayout.Padding = UDim.new(0, 8)
    fpsLayout.SortOrder = Enum.SortOrder.LayoutOrder
    fpsLayout.Parent = fpsHud

    local function pillSep()
        local s = Instance.new("Frame")
        s.Size = UDim2.fromOffset(1, 12)
        s.BackgroundColor3 = Color3.fromRGB(180, 185, 195)
        s.BackgroundTransparency = 0.35
        s.BorderSizePixel = 0
        s.LayoutOrder = 50
        s.Parent = fpsHud
        return s
    end

    local logoDot = Instance.new("Frame")
    logoDot.Size = UDim2.fromOffset(16, 16)
    logoDot.BackgroundColor3 = ACCENT
    logoDot.BorderSizePixel = 0
    logoDot.LayoutOrder = 1
    logoDot.Parent = fpsHud
    S.corner(logoDot, 8)
    local logoT = Instance.new("TextLabel")
    logoT.BackgroundTransparency = 1
    logoT.Size = UDim2.fromScale(1, 1)
    logoT.Font = Enum.Font.GothamBold
    logoT.TextSize = 9
    logoT.TextColor3 = Color3.new(1, 1, 1)
    logoT.Text = "Y"
    logoT.Parent = logoDot

    local nameLbl = Instance.new("TextLabel")
    nameLbl.BackgroundTransparency = 1
    nameLbl.AutomaticSize = Enum.AutomaticSize.X
    nameLbl.Size = UDim2.fromOffset(0, 28)
    nameLbl.Font = Enum.Font.GothamMedium
    nameLbl.TextSize = 12
    nameLbl.TextColor3 = Color3.fromRGB(229, 230, 230)
    nameLbl.Text = "yuri"
    nameLbl.LayoutOrder = 2
    nameLbl.Parent = fpsHud

    local sep1 = Instance.new("Frame")
    sep1.Size = UDim2.fromOffset(1, 12)
    sep1.BackgroundColor3 = Color3.fromRGB(180, 185, 195)
    sep1.BackgroundTransparency = 0.35
    sep1.BorderSizePixel = 0
    sep1.LayoutOrder = 3
    sep1.Parent = fpsHud

    local fpsLbl = Instance.new("TextLabel")
    fpsLbl.BackgroundTransparency = 1
    fpsLbl.AutomaticSize = Enum.AutomaticSize.X
    fpsLbl.Size = UDim2.fromOffset(0, 28)
    fpsLbl.Font = Enum.Font.GothamMedium
    fpsLbl.TextSize = 12
    fpsLbl.TextColor3 = Color3.fromRGB(229, 230, 230)
    fpsLbl.Text = "-- FPS"
    fpsLbl.LayoutOrder = 6
    fpsLbl.Parent = fpsHud

    local sep3 = Instance.new("Frame")
    sep3.Size = UDim2.fromOffset(1, 12)
    sep3.BackgroundColor3 = Color3.fromRGB(180, 185, 195)
    sep3.BackgroundTransparency = 0.35
    sep3.BorderSizePixel = 0
    sep3.LayoutOrder = 7
    sep3.Parent = fpsHud

    local pingLbl = Instance.new("TextLabel")
    pingLbl.BackgroundTransparency = 1
    pingLbl.AutomaticSize = Enum.AutomaticSize.X
    pingLbl.Size = UDim2.fromOffset(0, 28)
    pingLbl.Font = Enum.Font.GothamMedium
    pingLbl.TextSize = 12
    pingLbl.TextColor3 = Color3.fromRGB(229, 230, 230)
    pingLbl.Text = "-- PING"
    pingLbl.LayoutOrder = 8
    pingLbl.Parent = fpsHud

    local sep4 = Instance.new("Frame")
    sep4.Size = UDim2.fromOffset(1, 12)
    sep4.BackgroundColor3 = Color3.fromRGB(180, 185, 195)
    sep4.BackgroundTransparency = 0.35
    sep4.BorderSizePixel = 0
    sep4.LayoutOrder = 9
    sep4.Parent = fpsHud

    local clockLbl = Instance.new("TextLabel")
    clockLbl.BackgroundTransparency = 1
    clockLbl.AutomaticSize = Enum.AutomaticSize.X
    clockLbl.Size = UDim2.fromOffset(0, 28)
    clockLbl.Font = Enum.Font.Gotham
    clockLbl.TextSize = 12
    clockLbl.TextColor3 = Color3.fromRGB(160, 174, 177)
    clockLbl.Text = "--:--"
    clockLbl.LayoutOrder = 10
    clockLbl.Parent = fpsHud

    -- fps hud
    task.spawn(function()
        local frames, t0 = 0, os.clock()
        local acc = 0
        game:GetService("RunService").Heartbeat:Connect(function(dt)
            frames = frames + 1
            acc = acc + dt
            if acc < 1 then return end
            local fps = math.floor(frames / acc + 0.5)
            frames, acc = 0, 0
            fpsLbl.Text = tostring(fps) .. " FPS"
            pcall(function()
                local p = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()
                pingLbl.Text = math.floor(p + 0.5) .. " PING"
            end)
            local t = os.date("*t")
            local h = t.hour % 12
            if h == 0 then h = 12 end
            clockLbl.Text = string.format("%d:%02d %s", h, t.min, t.hour < 12 and "AM" or "PM")
        end)
    end)


    ------------------------------------------------------------------
    -- Floating toggle (float btn)
    ------------------------------------------------------------------

    local openBtn = Instance.new("TextButton")
    openBtn.Name = "OpenBtn"
    openBtn.Size = UDim2.fromOffset(48, 48)
    openBtn.Position = UDim2.new(0, 14, 0.5, -24)
    openBtn.BackgroundColor3 = Color3.fromRGB(9, 9, 11)
    openBtn.BackgroundTransparency = 0.05
    openBtn.Text = ""
    openBtn.AutoButtonColor = false
    openBtn.Parent = gui
    S.corner(openBtn, 14)
    local st = S.stroke(openBtn, Color3.fromRGB(88, 101, 242), 1.5, 0.35)
    -- soft glow ring
    local ring = Instance.new("Frame")
    ring.Size = UDim2.new(1, 6, 1, 6)
    ring.Position = UDim2.fromOffset(-3, -3)
    ring.BackgroundTransparency = 1
    ring.ZIndex = 0
    ring.Parent = openBtn
    S.corner(ring, 16)
    local ringSt = Instance.new("UIStroke")
    ringSt.Color = ACCENT
    ringSt.Thickness = 1.5
    ringSt.Transparency = 0.55
    ringSt.Parent = ring
    -- geometric mark: rotated square (diamond)
    local diamond = Instance.new("Frame")
    diamond.Size = UDim2.fromOffset(16, 16)
    diamond.AnchorPoint = Vector2.new(0.5, 0.5)
    diamond.Position = UDim2.new(0.5, 0, 0.42, 0)
    diamond.BackgroundColor3 = ACCENT
    diamond.BorderSizePixel = 0
    diamond.Rotation = 45
    diamond.ZIndex = 2
    diamond.Parent = openBtn
    S.corner(diamond, 3)
    -- inner cut
    local cut = Instance.new("Frame")
    cut.Size = UDim2.fromOffset(7, 7)
    cut.AnchorPoint = Vector2.new(0.5, 0.5)
    cut.Position = UDim2.new(0.5, 0, 0.5, 0)
    cut.BackgroundColor3 = Color3.fromRGB(12, 12, 14)
    cut.BorderSizePixel = 0
    cut.ZIndex = 3
    cut.Parent = diamond
    S.corner(cut, 1)
    -- underline bar
    local bar = Instance.new("Frame")
    bar.Size = UDim2.fromOffset(18, 2)
    bar.AnchorPoint = Vector2.new(0.5, 0.5)
    bar.Position = UDim2.new(0.5, 0, 0.78, 0)
    bar.BackgroundColor3 = Color3.fromRGB(230, 230, 235)
    bar.BorderSizePixel = 0
    bar.ZIndex = 2
    bar.Parent = openBtn
    S.corner(bar, 1)
    openBtn.ZIndex = 2

    local main = Instance.new("Frame")
    main.Name = "Main"
    local touchLayout = false
    pcall(function() touchLayout = UserInputService.TouchEnabled end)
    main.AnchorPoint = Vector2.new(0.5, 0.5)
    main.Position = UDim2.fromScale(0.5, 0.5)
    if touchLayout then
        -- Fit the usable viewport in both portrait and landscape; avoid percentage sizing
        -- that can make the panel too narrow on an iPhone in landscape.
        local viewport = Vector2.new(390, 844)
        pcall(function()
            local camera = workspace.CurrentCamera
            if camera then viewport = camera.ViewportSize end
        end)
        local panelW = math.max(300, math.min(900, viewport.X - 24))
        local panelH = math.max(300, math.min(760, viewport.Y - 36))
        main.Size = UDim2.fromOffset(panelW, panelH)
    else
        main.Size = UDim2.fromOffset(700, 520)
    end
    main.BackgroundColor3 = BG
    main.BackgroundTransparency = 0.02
    main.BorderSizePixel = 0
    main.Visible = true
    main.ClipsDescendants = true
    main.Parent = gui
    S.corner(main, 18)
    local mainStroke = S.stroke(main, Color3.fromRGB(48, 48, 60), 1, 0.25)

    -- Glass top bar
    local top = Instance.new("Frame")
    top.Size = UDim2.new(1, 0, 0, 48)
    top.BackgroundColor3 = BG2
    top.BackgroundTransparency = 0
    top.BorderSizePixel = 0
    top.Parent = main
    S.corner(top, 16)
    local topFix = Instance.new("Frame")
    topFix.Size = UDim2.new(1, 0, 0, 16)
    topFix.Position = UDim2.new(0, 0, 1, -16)
    topFix.BackgroundColor3 = BG2
    topFix.BackgroundTransparency = 0.06
    topFix.BorderSizePixel = 0
    topFix.Parent = top

    local topAccentLine = Instance.new("Frame")
    topAccentLine.Name = "topAccentLine"
    topAccentLine.Size = UDim2.new(1, 0, 0, 1)
    topAccentLine.Position = UDim2.new(0, 0, 1, 0)
    topAccentLine.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    topAccentLine.BackgroundTransparency = 0.85
    topAccentLine.BorderSizePixel = 0
    topAccentLine.Parent = top

    local logo = Instance.new("Frame")
    logo.Size = UDim2.fromOffset(26, 26)
    logo.Position = UDim2.new(0, 12, 0.5, -13)
    logo.BackgroundColor3 = Color3.fromRGB(12, 12, 14)
    logo.BorderSizePixel = 0
    logo.Parent = top
    S.corner(logo, 8)
    local ld = Instance.new("Frame")
    ld.Size = UDim2.fromOffset(10, 10)
    ld.AnchorPoint = Vector2.new(0.5, 0.5)
    ld.Position = UDim2.new(0.5, 0, 0.5, 0)
    ld.BackgroundColor3 = ACCENT
    ld.BorderSizePixel = 0
    ld.Rotation = 45
    ld.Parent = logo
    S.corner(ld, 2)
    local logoT = Instance.new("TextLabel")
    logoT.BackgroundTransparency = 1
    logoT.Size = UDim2.fromScale(1, 1)
    logoT.Text = ""
    logoT.Parent = logo

    local title = Instance.new("TextLabel")
    title.BackgroundTransparency = 1
    title.Position = UDim2.new(0, 50, 0, 0)
    title.Size = UDim2.new(0.4, 0, 1, 0)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 14
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextColor3 = TEXT
    title.Text = "Yuri  ·  Nexonix"
    title.Parent = top

    local sub = Instance.new("TextLabel")
    sub.BackgroundTransparency = 1
    sub.Position = UDim2.new(0.45, 0, 0, 0)
    sub.Size = UDim2.new(0.35, 0, 1, 0)
    sub.Font = Enum.Font.Gotham
    sub.TextSize = 11
    sub.TextColor3 = TEXT_DIM
    sub.TextXAlignment = Enum.TextXAlignment.Left
    sub.Text = "FOOTBALL FUSION 3  •  MOBILE"
    sub.Parent = top

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 28, 0, 28)
    closeBtn.Position = UDim2.new(1, -38, 0.5, -14)
    closeBtn.BackgroundColor3 = BG3
    closeBtn.Text = "×"
    closeBtn.TextColor3 = TEXT_DIM
    closeBtn.TextSize = 18
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.AutoButtonColor = false
    closeBtn.Parent = top
    S.corner(closeBtn, 8)
    S.stroke(closeBtn, STROKE, 1, 0.5)

    -- Sidebar
    local side = Instance.new("Frame")
    side.Size = UDim2.new(0, 54, 1, -46)
    side.Position = UDim2.new(0, 0, 0, 46)
    side.BackgroundColor3 = ROW
    side.BackgroundTransparency = 0.08
    side.BorderSizePixel = 0
    side.Parent = main

    local sideAccent = Instance.new("Frame")
    sideAccent.Size = UDim2.new(0, 2, 1, 0)
    sideAccent.Position = UDim2.new(1, -2, 0, 0)
    sideAccent.BackgroundColor3 = CYAN
    sideAccent.BackgroundTransparency = 0.7
    sideAccent.BorderSizePixel = 0
    sideAccent.Parent = side

    local sideList = Instance.new("UIListLayout")
    sideList.Padding = UDim.new(0, 6)
    sideList.HorizontalAlignment = Enum.HorizontalAlignment.Center
    sideList.Parent = side
    S.pad(side, 10, 10, 0, 0)

    -- Content
    local content = Instance.new("Frame")
    content.Name = "Content"
    content.Size = UDim2.new(1, -62, 1, -54)
    content.Position = UDim2.new(0, 58, 0, 50)
    content.BackgroundTransparency = 1
    content.Parent = main

    -- Yuna-style search bar
    local searchWrap = Instance.new("Frame")
    searchWrap.Name = "SearchBar"
    searchWrap.Size = UDim2.new(1, -8, 0, 32)
    searchWrap.Position = UDim2.new(0, 4, 0, 4)
    searchWrap.BackgroundColor3 = Color3.fromRGB(27, 31, 35)
    searchWrap.BorderSizePixel = 0
    searchWrap.Parent = content
    S.corner(searchWrap, 8)

    local searchIcon = Instance.new("TextLabel")
    searchIcon.BackgroundTransparency = 1
    searchIcon.Size = UDim2.fromOffset(28, 32)
    searchIcon.Position = UDim2.new(0, 4, 0, 0)
    searchIcon.Font = Enum.Font.Gotham
    searchIcon.TextSize = 14
    searchIcon.TextColor3 = TEXT_DIM
    searchIcon.Text = "⌕"
    searchIcon.Parent = searchWrap
    -- use unicode magnifier if possible
    -- Keep a readable magnifier glyph on mobile and desktop.

    local searchBox = Instance.new("TextBox")
    searchBox.Name = "SearchBox"
    searchBox.BackgroundTransparency = 1
    searchBox.Position = UDim2.new(0, 30, 0, 0)
    searchBox.Size = UDim2.new(1, -60, 1, 0)
    searchBox.Font = Enum.Font.Gotham
    searchBox.TextSize = 13
    searchBox.TextColor3 = TEXT
    searchBox.PlaceholderColor3 = TEXT_DIM
    searchBox.PlaceholderText = "Search functions..."
    searchBox.Text = ""
    searchBox.ClearTextOnFocus = false
    searchBox.TextXAlignment = Enum.TextXAlignment.Left
    searchBox.Parent = searchWrap

    local searchClear = Instance.new("TextButton")
    searchClear.Name = "Clear"
    searchClear.Size = UDim2.fromOffset(28, 28)
    searchClear.Position = UDim2.new(1, -30, 0.5, -14)
    searchClear.BackgroundTransparency = 1
    searchClear.Text = "×"
    searchClear.Font = Enum.Font.GothamBold
    searchClear.TextSize = 16
    searchClear.TextColor3 = TEXT_DIM
    searchClear.Visible = false
    searchClear.Parent = searchWrap

    local pagesHost = Instance.new("Frame")
    pagesHost.Name = "PagesHost"
    pagesHost.Size = UDim2.new(1, 0, 1, -40)
    pagesHost.Position = UDim2.new(0, 0, 0, 40)
    pagesHost.BackgroundTransparency = 1
    pagesHost.Parent = content

    local pages = {}
    local tabsOrder = {}
    local activeTab = nil

    local function applySearchFilter(query)
        query = string.lower(tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""))
        searchClear.Visible = #query > 0
        for _, page in pairs(pages) do
            for _, child in ipairs(page:GetChildren()) do
                if child:IsA("Frame") or child:IsA("TextButton") then
                    local lbl = child:FindFirstChildOfClass("TextLabel")
                    local text = ""
                    if lbl then text = string.lower(lbl.Text or "") end
                    if child:IsA("TextButton") then
                        text = text .. " " .. string.lower(child.Text or "")
                    end
                    if query == "" then
                        child.Visible = true
                    else
                        child.Visible = string.find(text, query, 1, true) ~= nil
                    end
                end
            end
        end
    end

    searchBox:GetPropertyChangedSignal("Text"):Connect(function()
        applySearchFilter(searchBox.Text)
    end)
    searchClear.MouseButton1Click:Connect(function()
        searchBox.Text = ""
        applySearchFilter("")
    end)

    local function showTab(name)
        for n, page in pairs(pages) do
            page.Visible = (n == name)
        end
        activeTab = name
        for _, btn in ipairs(tabsOrder) do
            local on = btn.Name == name
            btn.BackgroundColor3 = on and CYAN_DIM or BG3
            btn.TextColor3 = on and Color3.new(1,1,1) or TEXT_DIM
            local img = btn:FindFirstChildOfClass("ImageLabel")
            if img then
                img.ImageColor3 = on and Color3.new(1,1,1) or TEXT_DIM
            end
            local ind = btn:FindFirstChild("ActiveBar")
            if ind then ind.Visible = on end
        end
        title.Text = name
    end

    function self:SelectTab(name)
        if pages[name] then
            showTab(name)
            return true
        end
        return false
    end

    -- Drag main
    do
        local dragging, dragStart, startPos
        top.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                dragStart = input.Position
                startPos = main.Position
            end
        end)
        top.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = false
            end
        end)
        UserInputService.InputChanged:Connect(function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                local d = input.Position - dragStart
                main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
            end
        end)
    end

    local menuOpen = false
    local function setOpen(v)
        menuOpen = v
        main.Visible = v
    end
    setOpen(true) -- show the feature panel immediately on launch
    openBtn.MouseButton1Click:Connect(function() setOpen(not menuOpen) end)
    closeBtn.MouseButton1Click:Connect(function() setOpen(false) end)

    -- Drag open button
    do
        local dragging, start, origin, moved
        openBtn.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                moved = false
                start = input.Position
                origin = openBtn.Position
            end
        end)
        openBtn.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = false
            end
        end)
        UserInputService.InputChanged:Connect(function(input)
            if not dragging then return end
            if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
                local d = input.Position - start
                if d.Magnitude > 4 then moved = true end
                openBtn.Position = UDim2.new(origin.X.Scale, origin.X.Offset + d.X, origin.Y.Scale, origin.Y.Offset + d.Y)
            end
        end)
    end

    function self:CreateTab(opts)
        opts = opts or {}
        local name = opts.Name or "Tab"
        local icon = opts.Icon
        if type(icon) ~= "string" or icon == "" then
            icon = nil
        end

        local tabBtn = Instance.new("TextButton")
        tabBtn.Name = name
        tabBtn.Size = UDim2.new(0, 36, 0, 36)
        tabBtn.BackgroundColor3 = ROW
        tabBtn.BackgroundTransparency = 0.25
        tabBtn.Text = string.sub(name, 1, 1)
        tabBtn.TextColor3 = TEXT_DIM
        tabBtn.TextSize = 14
        tabBtn.Font = Enum.Font.GothamBold
        tabBtn.AutoButtonColor = false
        tabBtn.Parent = side
        S.corner(tabBtn, 10)

        if icon and icon:find("rbxassetid") then
            tabBtn.Text = ""
            local img = Instance.new("ImageLabel")
            img.BackgroundTransparency = 1
            img.Size = UDim2.new(0, 18, 0, 18)
            img.Position = UDim2.new(0.5, -9, 0.5, -9)
            img.Image = icon
            img.ImageColor3 = TEXT_DIM
            img.Parent = tabBtn
        end

        local activeBar = Instance.new("Frame")
        activeBar.Name = "ActiveBar"
        activeBar.Size = UDim2.new(0, 3, 0, 16)
        activeBar.Position = UDim2.new(0, 2, 0.5, -8)
        activeBar.BackgroundColor3 = CYAN
        activeBar.BorderSizePixel = 0
        activeBar.Visible = false
        activeBar.Parent = tabBtn
        S.corner(activeBar, 2)

        table.insert(tabsOrder, tabBtn)

        local page = Instance.new("ScrollingFrame")
        page.Name = name
        page.Size = UDim2.new(1, -4, 1, -4)
        page.BackgroundTransparency = 1
        page.BorderSizePixel = 0
        page.ScrollBarThickness = 3
        page.ScrollBarImageColor3 = CYAN
        page.CanvasSize = UDim2.new(0, 0, 0, 0)
        page.AutomaticCanvasSize = Enum.AutomaticSize.Y
        page.Visible = false
        page.Parent = pagesHost
        S.pad(page, 6, 10, 6, 8)

        local pageRoot = Instance.new("UIListLayout")
        pageRoot.Padding = UDim.new(0, 8)
        pageRoot.SortOrder = Enum.SortOrder.LayoutOrder
        pageRoot.Parent = page

        local sectionsHost = Instance.new("Frame")
        sectionsHost.Name = "SectionsHost"
        sectionsHost.Size = UDim2.new(1, 0, 0, 0)
        sectionsHost.AutomaticSize = Enum.AutomaticSize.Y
        sectionsHost.BackgroundTransparency = 1
        sectionsHost.LayoutOrder = 0
        sectionsHost.Parent = page
        local secList = Instance.new("UIListLayout")
        secList.Padding = UDim.new(0, 4)
        secList.SortOrder = Enum.SortOrder.LayoutOrder
        secList.Parent = sectionsHost

        local columns = Instance.new("Frame")
        columns.Name = "Columns"
        columns.Size = UDim2.new(1, 0, 0, 0)
        columns.AutomaticSize = Enum.AutomaticSize.Y
        columns.BackgroundTransparency = 1
        columns.LayoutOrder = 1
        columns.Parent = page

        local colLayout = Instance.new("UIListLayout")
        colLayout.FillDirection = Enum.FillDirection.Horizontal
        colLayout.SortOrder = Enum.SortOrder.LayoutOrder
        colLayout.Padding = UDim.new(0, 8)
        colLayout.Parent = columns

        local function makeCol(order)
            local col = Instance.new("Frame")
            col.Size = UDim2.new(0.5, -4, 0, 0)
            col.AutomaticSize = Enum.AutomaticSize.Y
            col.BackgroundTransparency = 1
            col.LayoutOrder = order
            col.Parent = columns
            local ll = Instance.new("UIListLayout")
            ll.Padding = UDim.new(0, 6)
            ll.SortOrder = Enum.SortOrder.LayoutOrder
            ll.Parent = col
            return col
        end

        local colL = makeCol(1)
        local colR = makeCol(2)

        pages[name] = page
        tabBtn.MouseButton1Click:Connect(function() showTab(name) end)
        if not activeTab then showTab(name) end

        local tab = {}
        local orderL, orderR = 0, 0
        local nextSide = 0

        local function pickParent(o)
            o = o or {}
            if o.Side == 2 or o.Side == "Right" then
                orderR = orderR + 1
                return colR, orderR
            end
            if o.Side == 1 or o.Side == "Left" then
                orderL = orderL + 1
                return colL, orderL
            end
            nextSide = nextSide + 1
            if nextSide % 2 == 1 then
                orderL = orderL + 1
                return colL, orderL
            end
            orderR = orderR + 1
            return colR, orderR
        end

        local function nextOrder()
            return orderL + orderR + 1
        end

        function tab:CreateSection(o)
            o = o or {}
            local title = o.Name or o.Title or "Section"
            local bar = Instance.new("Frame")
            bar.Size = UDim2.new(1, 0, 0, 22)
            bar.BackgroundTransparency = 1
            bar.LayoutOrder = (#sectionsHost:GetChildren())
            bar.Parent = sectionsHost
            local t = Instance.new("TextLabel")
            t.BackgroundTransparency = 1
            t.Size = UDim2.new(1, -8, 1, 0)
            t.Position = UDim2.new(0, 4, 0, 0)
            t.Font = Enum.Font.GothamBold
            t.TextSize = 11
            t.TextColor3 = ACCENT_HOT
            t.TextXAlignment = Enum.TextXAlignment.Left
            t.Text = string.upper(title)
            t.Parent = bar
            local line = Instance.new("Frame")
            line.Size = UDim2.new(1, -8, 0, 1)
            line.Position = UDim2.new(0, 4, 1, -2)
            line.BackgroundColor3 = Color3.fromRGB(48, 48, 60)
            line.BackgroundTransparency = 0.3
            line.BorderSizePixel = 0
            line.Parent = bar
            nextSide = 0
            return bar
        end

        local function makeRow(labelText, o)
            local parent, ord = pickParent(o)
            local row = Instance.new("Frame")
            row.Size = UDim2.new(1, 0, 0, 40)
            row.BackgroundColor3 = ROW
            row.BackgroundTransparency = 0.15
            row.BorderSizePixel = 0
            row.LayoutOrder = ord
            row.Parent = parent
            S.corner(row, 10)
            local lbl = Instance.new("TextLabel")
            lbl.BackgroundTransparency = 1
            lbl.Position = UDim2.new(0, 10, 0, 0)
            lbl.Size = UDim2.new(1, -58, 1, 0)
            lbl.Font = Enum.Font.Gotham
            lbl.TextSize = 12
            lbl.TextColor3 = TEXT
            lbl.TextXAlignment = Enum.TextXAlignment.Left
            lbl.TextTruncate = Enum.TextTruncate.AtEnd
            lbl.Text = labelText
            lbl.Parent = row
            return row, lbl
        end

        function tab:CreateToggle(o)
            o = o or {}
            local name = S.uniqueName(o.Name or "Toggle")
            local flag = { Value = o.Default == true, Name = name }
            local row = select(1, makeRow(name, o))

            local track = Instance.new("Frame")
            track.Size = UDim2.new(0, 36, 0, 20)
            track.Position = UDim2.new(1, -48, 0.5, -10)
            track.BackgroundColor3 = flag.Value and ACCENT or Color3.fromRGB(58, 64, 78)
            track.BorderSizePixel = 0
            track.Parent = row
            S.corner(track, 12)

            local knob = Instance.new("Frame")
            knob.Size = UDim2.new(0, 16, 0, 16)
            knob.Position = flag.Value and UDim2.new(1, -18, 0.5, -8) or UDim2.new(0, 2, 0.5, -8)
            knob.BackgroundColor3 = Color3.new(1, 1, 1)
            knob.BorderSizePixel = 0
            knob.Parent = track
            S.corner(knob, 9)

            local function render()
                TweenService:Create(track, TweenInfo.new(0.15), {
                    BackgroundColor3 = flag.Value and ACCENT_HOT or Color3.fromRGB(45, 50, 58)
                }):Play()
                TweenService:Create(knob, TweenInfo.new(0.15), {
                    Position = flag.Value and UDim2.new(1, -18, 0.5, -8) or UDim2.new(0, 2, 0.5, -8)
                }):Play()
            end

            local hit = Instance.new("TextButton")
            hit.Size = UDim2.new(1, 0, 1, 0)
            hit.BackgroundTransparency = 1
            hit.Text = ""
            hit.ZIndex = 6
            hit.Parent = row

            local function apply(v, notify)
                flag.Value = v and true or false
                render()
                if o.Callback then pcall(o.Callback, flag.Value) end
                if notify then
                    pcall(function()
                        if YuriLib and YuriLib.Notify then
                            YuriLib.Notify(tostring(name), flag.Value and "ON" or "OFF", 0.55)
                        end
                    end)
                end
            end
            function flag:Set(v) apply(v, false) end

            local busy = false
            local function toggle()
                if busy then return end
                busy = true
                apply(not flag.Value, true)
                task.delay(0.05, function() busy = false end)
            end

            hit.MouseButton1Click:Connect(toggle)
            pcall(function() hit.Activated:Connect(toggle) end)

            return flag
        end

        function tab:CreateSlider(o)
            o = o or {}
            local name = S.uniqueName(o.Name or "Slider")
            local min = o.Min or 0
            local max = o.Max or 100
            local val = o.Default or min
            local flag = { Value = val, Name = name }

            local parent, ord = pickParent(o)
            local row = Instance.new("Frame")
            row.Size = UDim2.new(1, 0, 0, 56)
            row.BackgroundColor3 = ROW
            row.BackgroundTransparency = 0.15
            row.BorderSizePixel = 0
            row.LayoutOrder = ord
            row.Parent = parent
            S.corner(row, 10)
            pcall(function()
                local rs = Instance.new("UIStroke")
                rs.Color = Color3.fromRGB(255, 255, 255)
                rs.Thickness = 1
                rs.Transparency = 0.92
                rs.Parent = row
            end)

            local lbl = Instance.new("TextLabel")
            lbl.BackgroundTransparency = 1
            lbl.Position = UDim2.new(0, 12, 0, 4)
            lbl.Size = UDim2.new(0.7, 0, 0, 18)
            lbl.Font = Enum.Font.GothamMedium
            lbl.TextSize = 13
            lbl.TextColor3 = TEXT
            lbl.TextXAlignment = Enum.TextXAlignment.Left
            lbl.Text = name
            lbl.Parent = row

            local valLbl = Instance.new("TextLabel")
            valLbl.BackgroundTransparency = 1
            valLbl.Position = UDim2.new(1, -60, 0, 4)
            valLbl.Size = UDim2.new(0, 50, 0, 18)
            valLbl.Font = Enum.Font.Gotham
            valLbl.TextSize = 12
            valLbl.TextColor3 = CYAN
            valLbl.TextXAlignment = Enum.TextXAlignment.Right
            valLbl.Text = tostring(val)
            valLbl.Parent = row

            local bar = Instance.new("Frame")
            bar.Size = UDim2.new(1, -24, 0, 6)
            bar.Position = UDim2.new(0, 12, 1, -18)
            bar.BackgroundColor3 = Color3.fromRGB(40, 40, 52)
            bar.BorderSizePixel = 0
            bar.Parent = row
            S.corner(bar, 3)

            local fill = Instance.new("Frame")
            fill.Size = UDim2.new(math.clamp((val - min) / math.max(max - min, 1e-6), 0, 1), 0, 1, 0)
            fill.BackgroundColor3 = ACCENT_HOT
            fill.BorderSizePixel = 0
            fill.Parent = bar
            S.corner(fill, 3)

            local sliding = false
            local function setFromX(x)
                local rel = math.clamp((x - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
                local v = min + rel * (max - min)
                local inc = tonumber(o.Increment) or tonumber(o.Step) or 0.1
                if inc <= 0 then inc = 0.1 end
                -- exact 0.1 steps (avoid float jumping to 0.2/0.3000004)
                v = math.floor(v / inc + 0.5) * inc
                local places = 0
                if inc < 1 then
                    local s = tostring(inc)
                    local dot = s:find("%.")
                    places = dot and math.min(4, #s - dot) or 1
                    if places < 1 then places = 1 end
                end
                v = tonumber(string.format("%." .. places .. "f", v)) or v
                v = math.clamp(v, min, max)
                flag.Value = v
                local fillRel = (v - min) / math.max(max - min, 1e-6)
                fill.Size = UDim2.new(math.clamp(fillRel, 0, 1), 0, 1, 0)
                valLbl.Text = (inc >= 1) and tostring(math.floor(v + 1e-9)) or string.format("%." .. places .. "f", v)
                if o.Callback then pcall(o.Callback, v) end
            end
            bar.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    sliding = true
                    setFromX(input.Position.X)
                end
            end)
            UserInputService.InputEnded:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    sliding = false
                end
            end)
            UserInputService.InputChanged:Connect(function(input)
                if sliding and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                    setFromX(input.Position.X)
                end
            end)
            return flag
        end

        function tab:CreateDropdown(o)
            o = o or {}
            local name = S.uniqueName(o.Name or "Dropdown")
            local options = o.Options or { "A" }
            local cur = o.Default or options[1]
            local flag = { Value = cur, Name = name }
            local row = select(1, makeRow(name, o))
            local btn = Instance.new("TextButton")
            btn.Size = UDim2.new(0, 110, 0, 26)
            btn.Position = UDim2.new(1, -122, 0.5, -13)
            btn.BackgroundColor3 = BG3
            btn.Text = tostring(cur)
            btn.TextColor3 = TEXT
            btn.TextSize = 12
            btn.Font = Enum.Font.Gotham
            btn.AutoButtonColor = false
            btn.Parent = row
            S.corner(btn, 8)
            local idx = 1
            for i, v in ipairs(options) do
                if v == cur then idx = i break end
            end
            btn.MouseButton1Click:Connect(function()
                idx = idx % #options + 1
                flag.Value = options[idx]
                btn.Text = tostring(flag.Value)
                if o.Callback then pcall(o.Callback, flag.Value) end
            end)
            return flag
        end

        function tab:CreateKeybind(o)
            o = o or {}
            local name = S.uniqueName(o.Name or "Keybind")
            local flag = { Value = o.Default, Name = name }
            local row = select(1, makeRow(name, o))
            local chip = Instance.new("TextButton")
            chip.Size = UDim2.new(0, 90, 0, 26)
            chip.Position = UDim2.new(1, -102, 0.5, -13)
            chip.BackgroundColor3 = BG3
            chip.Text = (flag.Value and flag.Value.Name) or "None"
            chip.TextColor3 = TEXT
            chip.TextSize = 11
            chip.Font = Enum.Font.GothamBold
            chip.AutoButtonColor = false
            chip.Parent = row
            S.corner(chip, 8)
            local listening = false
            chip.MouseButton1Click:Connect(function()
                listening = true
                chip.Text = "..."
                chip.BackgroundColor3 = ACCENT
            end)
            local conn
            conn = UserInputService.InputBegan:Connect(function(input, gpe)
                if not listening then return end
                if input.UserInputType == Enum.UserInputType.Keyboard then
                    flag.Value = input.KeyCode
                    chip.Text = input.KeyCode.Name
                    chip.BackgroundColor3 = BG3
                    listening = false
                    if o.Callback then pcall(o.Callback, flag.Value) end
                end
            end)
            return flag
        end

        function tab:CreateButton(o)
            o = o or {}
            local name = S.uniqueName(o.Name or "Button")
            local row = Instance.new("TextButton")
            row.Size = UDim2.new(1, -4, 0, 36)
            row.BackgroundColor3 = ACCENT
            row.BackgroundTransparency = 0.82
            row.Text = name
            row.TextColor3 = ACCENT
            row.TextSize = 13
            row.Font = Enum.Font.GothamBold
            row.AutoButtonColor = true
            local parent, ord = pickParent(o)
            row.LayoutOrder = ord
            row.Parent = parent
            S.corner(row, 10)
            row.MouseButton1Click:Connect(function()
                if o.Callback then pcall(o.Callback) end
            end)
            return { Name = name, Callback = o.Callback, Fire = function() if o.Callback then pcall(o.Callback) end end }
        end

        function tab:CreateDivider(o)
            o = o or {}
            local parent, ord = pickParent(o)
            local d = Instance.new("Frame")
            d.Size = UDim2.new(1, 0, 0, 8)
            d.BackgroundTransparency = 1
            d.LayoutOrder = ord
            d.Parent = parent
            local line = Instance.new("Frame")
            line.Size = UDim2.new(1, -8, 0, 1)
            line.Position = UDim2.new(0, 4, 0.5, 0)
            line.BackgroundColor3 = STROKE
            line.BackgroundTransparency = 0.45
            line.BorderSizePixel = 0
            line.Parent = d
        end

        function tab:CreateInput(o)
            o = o or {}
            local name = S.uniqueName(o.Name or "Input")
            local flag = { Value = o.Default or "", Name = name }
            local row = select(1, makeRow(name, o))
            local box = Instance.new("TextBox")
            box.Size = UDim2.new(0, 120, 0, 26)
            box.Position = UDim2.new(1, -132, 0.5, -13)
            box.BackgroundColor3 = BG3
            box.Text = tostring(flag.Value)
            box.TextColor3 = TEXT
            box.TextSize = 12
            box.Font = Enum.Font.Gotham
            box.ClearTextOnFocus = false
            box.Parent = row
            S.corner(box, 8)
            box.FocusLost:Connect(function()
                flag.Value = box.Text
                if o.Callback then pcall(o.Callback, flag.Value) end
            end)
            return flag
        end
        function tab:CreateParagraph(_) end
        function tab:CreateLabel(_) end
        return tab
    end

    -- Do not create empty placeholder tabs here. The first real feature tab
    -- should become the selected page when the menu starts.
    function self:UpdateScale() end
    return self
end

S.YuriLib = {
    Flags = {},
    ShowNotifications = true,
    ShowTooltips = false,
}
local YuriLib = S.YuriLib
S._yuriNotifyQueue = {}
S._yuriNotifyBusy = false
function YuriLib.Notify(title, text, dur)
    if not YuriLib.ShowNotifications then return end
    title = tostring(title or 'Yuri')
    text = tostring(text or '')
    dur = tonumber(dur) or 1.2
    table.insert(S._yuriNotifyQueue, {title, text, dur})
    if S._yuriNotifyBusy then return end
    S._yuriNotifyBusy = true
    task.spawn(function()
        while #S._yuriNotifyQueue > 0 do
            local item = table.remove(S._yuriNotifyQueue, 1)
            pcall(function()
                local pg = (gethui and gethui()) or game:GetService('CoreGui')
                local ok = pcall(function() local _ = pg.Name end)
                if not ok then pg = game:GetService('Players').LocalPlayer:WaitForChild('PlayerGui') end
                local old = pg:FindFirstChild('YuriToast')
                if old then old:Destroy() end
                local sg = Instance.new('ScreenGui')
                sg.Name = 'YuriToast'
                sg.ResetOnSpawn = false
                sg.IgnoreGuiInset = true
                sg.DisplayOrder = 200
                sg.Parent = pg
                local f = Instance.new('Frame')
                f.AnchorPoint = Vector2.new(0.5, 0)
                f.Position = UDim2.new(0.5, 0, 0.08, 0)
                f.Size = UDim2.fromOffset(180, 44)
                f.BackgroundColor3 = Color3.fromRGB(28, 32, 40)
                f.BackgroundTransparency = 0.08
                f.BorderSizePixel = 0
                f.Parent = sg
                Instance.new('UICorner', f).CornerRadius = UDim.new(0, 10)
                local st = Instance.new('UIStroke')
                st.Color = Color3.fromRGB(79, 147, 238)
                st.Thickness = 1
                st.Parent = f
                local t = Instance.new('TextLabel')
                t.BackgroundTransparency = 1
                t.Size = UDim2.fromScale(1, 1)
                t.Font = Enum.Font.GothamBold
                t.TextSize = 14
                t.TextColor3 = Color3.fromRGB(229, 230, 230)
                t.Text = item[2] ~= '' and (item[1] .. ' · ' .. item[2]) or item[1]
                t.Parent = f
                task.wait(item[3])
                pcall(function() sg:Destroy() end)
            end)
        end
        S._yuriNotifyBusy = false
    end)
end


local Window
local uiOk, uiErr = true, nil
S.applyGlassTheme = function(Lib)
    if not Lib or not Lib.Theme then return end
    -- Dribbble interface-nexonix colors
    Lib.Theme["Background"] = Color3.fromRGB(9, 9, 11)
    Lib.Theme["Inline"] = Color3.fromRGB(24, 24, 32)
    Lib.Theme["Accent"] = Color3.fromRGB(88, 101, 242)
    Lib.Theme["Tab"] = Color3.fromRGB(28, 28, 36)
    Lib.Theme["Dark Icon"] = Color3.fromRGB(140, 144, 160)
    Lib.Theme["Element"] = Color3.fromRGB(32, 32, 42)
    Lib.Theme["Liner"] = Color3.fromRGB(48, 48, 60)
    Lib.Theme["Outline"] = Color3.fromRGB(48, 48, 60)
    Lib.Theme["Dark Text"] = Color3.fromRGB(140, 144, 160)
    Lib.Theme["Text"] = Color3.fromRGB(236, 238, 245)
    Lib.Theme["Toggle"] = Color3.fromRGB(32, 32, 42)
    Lib.Theme["Hovered Element"] = Color3.fromRGB(40, 40, 52)
end

S.loadNexonix = function()
    local urls = {
        "https://raw.githubusercontent.com/sametexe001/sametlibs/refs/heads/main/nexonix/Library.lua",
        "https://raw.githubusercontent.com/sametexe001/sametlibs/main/nexonix/Library.lua",
    }
    for _, url in ipairs(urls) do
        local ok, src = pcall(function() return game:HttpGet(url) end)
        if ok and type(src) == "string" and #src > 1000 then
            local fn, err = loadstring(src)
            if not fn then fn, err = load(src) end
            if fn then
                local ok2, lib = pcall(fn)
                if ok2 and type(lib) == "table" and (lib.Window or lib.Flags) then
                    return lib
                end
            end
        end
    end
    return nil
end

S.makeValueProxy = function(default, onSet)
    local proxy = { Value = default }
    local mt = {
        __newindex = function(t, k, v)
            if k == "Value" then
                rawset(t, "Value", v)
                if onSet then pcall(onSet, v) end
            else
                rawset(t, k, v)
            end
        end,
    }
    return setmetatable(proxy, mt)
end

S.adaptNexonix = function(NX)
    S.applyGlassTheme(NX)
    local rawWin = NX:Window({ Logo = "rbxassetid://0" })
    local pageIcons = {
        ["QB Aimbot"] = "rbxassetid://6034684949",
        ["Catching"] = "rbxassetid://6034227067",
        ["Player"] = "rbxassetid://6034287594",
        ["Physics"] = "rbxassetid://6031225988",
        ["Visual"] = "rbxassetid://6031280882",
        ["Automatics"] = "rbxassetid://6031068421",
        ["Misc"] = "rbxassetid://6031280882",
        ["Settings"] = "rbxassetid://6031280882",
        ["Configs"] = "rbxassetid://6031225988",
    }
    local adapted = { Gui = nil, _raw = rawWin, _pages = {} }
    pcall(function()
        if NX and getgenv and getgenv().Library then
            -- try find screen gui
        end
    end)
    function adapted:CreateTab(opts)
        opts = opts or {}
        local name = opts.Name or "Tab"
        local page = rawWin:Page({ Icon = opts.Icon or pageIcons[name] or "rbxassetid://6031280882", Name = name })
        pcall(function() if page.SetName then page:SetName(name) end end)
        local secL, secR
        local function left()
            if not secL then
                local ok, sec = pcall(function() return page:Section({ Name = name, Side = 1 }) end)
                secL = (ok and sec) or page
            end
            return secL
        end
        local function right()
            if not secR then
                local ok, sec = pcall(function() return page:Section({ Name = name .. " ", Side = 2 }) end)
                secR = (ok and sec) or page
            end
            return secR
        end
        local tab = { _page = page, Name = name }
        function tab:CreateToggle(o)
            o = o or {}
            local proxy = { Value = o.Default == true }
            local sec = left()
            local obj = sec:Toggle({
                Name = o.Name or "Toggle",
                Flag = (o.Name or "Toggle") .. tostring(math.random(1,1e9)),
                Default = proxy.Value,
                Tooltip = o.Tip or o.Tooltip or "",
                Callback = function(v)
                    proxy.Value = v
                    if o.Callback then pcall(o.Callback, v) end
                end,
            })
            return proxy
        end
        function tab:CreateSlider(o)
            o = o or {}
            local proxy = { Value = o.Default or o.Min or 0 }
            local inc = tonumber(o.Increment) or tonumber(o.Step) or 0.1
            if inc <= 0 then inc = 0.1 end
            local decimals = 0
            if inc < 1 then
                local s = string.format("%.4f", inc):gsub("0+$", ""):gsub("%.$", "")
                local dot = s:find("%.")
                decimals = dot and math.min(4, #s - dot) or 1
            end
            local function snap(v)
                v = tonumber(v) or proxy.Value
                v = math.floor(v / inc + 0.5) * inc
                if decimals > 0 then
                    v = tonumber(string.format("%." .. decimals .. "f", v)) or v
                end
                return math.clamp(v, o.Min or 0, o.Max or 100)
            end
            proxy.Value = snap(proxy.Value)
            pcall(function()
                left():Slider({
                    Name = o.Name or "Slider",
                    Flag = (o.Name or "Slider") .. tostring(math.random(1,1e9)),
                    Min = o.Min or 0,
                    Max = o.Max or 100,
                    Default = proxy.Value,
                    Increment = inc,
                    Step = inc,
                    Decimals = decimals,
                    Suffix = o.Suffix or "",
                    Tooltip = o.Tip or "",
                    Callback = function(v)
                        proxy.Value = snap(v)
                        if o.Callback then pcall(o.Callback, proxy.Value) end
                    end,
                })
            end)
            return proxy
        end
        function tab:CreateDropdown(o)
            o = o or {}
            local proxy = { Value = o.Default or (o.Options and o.Options[1]) or "" }
            left():Dropdown({
                Name = o.Name or "Dropdown",
                Flag = (o.Name or "Dropdown") .. tostring(math.random(1,1e9)),
                Default = proxy.Value,
                Items = o.Options or o.Items or {},
                Tooltip = o.Tip or "",
                Callback = function(v)
                    proxy.Value = v
                    if o.Callback then pcall(o.Callback, v) end
                end,
            })
            return proxy
        end
        function tab:CreateKeybind(o)
            o = o or {}
            local proxy = { Value = o.Default or Enum.KeyCode.Unknown }
            pcall(function()
                if left().Keybind then
                    left():Keybind({
                        Name = o.Name or "Keybind",
                        Flag = (o.Name or "Key") .. tostring(math.random(1,1e9)),
                        Default = proxy.Value,
                        Callback = function(v)
                            proxy.Value = v
                        end,
                    })
                end
            end)
            return proxy
        end
        function tab:CreateButton(o)
            o = o or {}
            left():Button({
                Name = o.Name or "Button",
                Tooltip = o.Tip or "",
                Callback = function()
                    if o.Callback then pcall(o.Callback) end
                end,
            })
            return {}
        end
        function tab:CreateDivider(o)
            pcall(function()
                if left().Label then
                    left():Label({ Name = (o and o.Name) or "—" })
                end
            end)
            return {}
        end
        function tab:CreateInput(o)
            o = o or {}
            local proxy = { Value = o.Default or "" }
            pcall(function()
                if left().Textbox or left().TextBox then
                    local f = left().Textbox or left().TextBox
                    f(left(), {
                        Name = o.Name or "Input",
                        Default = proxy.Value,
                        Callback = function(v) proxy.Value = v end,
                    })
                end
            end)
            return proxy
        end
        return tab
    end
    function adapted:UpdateScale() end
    -- ensure element APIs always exist so feature tabs never nil-call
    local function ensure(name)
        if type(adapted[name]) ~= 'function' then
            adapted[name] = function(_, opts)
                opts = opts or {}
                return S.makeValueProxy(opts.Default, opts.Callback)
            end
        end
        for _, page in pairs(adapted._pages or {}) do
            if type(page[name]) ~= 'function' then
                page[name] = function(_, opts)
                    opts = opts or {}
                    return S.makeValueProxy(opts.Default, opts.Callback)
                end
            end
        end
    end
    for _, n in ipairs({'CreateToggle','CreateSlider','CreateDropdown','CreateButton','CreateKeybind','CreateDivider','CreateSection','CreateParagraph','CreateLabel','CreateColorPicker','SelectTab'}) do
        ensure(n)
    end
    return adapted
end

print('[yuri] loading UI (Nexonix first, built-in fallback)...')
local uiOk, uiErr = false, nil
local usedNexonix = false

-- 1) Try Nexonix
pcall(function()
    local NX = S.loadNexonix and S.loadNexonix()
    if NX and type(NX) == 'table' then
        local adapted = S.adaptNexonix(NX)
        if adapted and type(adapted.CreateTab) == 'function' then
            -- smoke-test tab + toggle API so we never boot a half-broken NX window
            local okSmoke = false
            pcall(function()
                local t = adapted:CreateTab({ Name = '__yuri_smoke__' })
                if t and type(t.CreateToggle) == 'function' and type(t.CreateSlider) == 'function' then
                    okSmoke = true
                end
            end)
            if okSmoke then
                Window = adapted
                usedNexonix = true
                print('[yuri] Nexonix UI loaded')
            else
                print('[yuri] Nexonix API incomplete — using built-in')
            end
        end
    end
end)

-- 2) Fallback: built-in YuriUI
if not Window then
    uiOk, uiErr = pcall(function()
        Window = YuriUI:CreateWindow({ Title = "Yuri", Prefix = "NEX" })
    end)
    if uiOk and Window then
        print('[yuri] built-in UI ready (Nexonix unavailable)')
    else
        warn('[yuri] UI failed:', uiErr)
        print('[yuri] UI failed:', uiErr)
        return
    end
else
    print('[yuri] using Nexonix')
end
getgenv().YuriUIBackend = usedNexonix and 'nexonix' or 'builtin'
pcall(S._publish)

yuriOnUnload(function()
    pcall(function() if Window and Window.Gui then Window.Gui:Destroy() end end)
    pcall(function() if YuriUI and YuriUI._lastGui then YuriUI._lastGui:Destroy() end end)
end)


print('[yuri] building tabs...')
-- qba
local ThrowingTab = Window:CreateTab({ Name = 'QB', Icon = 'rbxassetid://6034684949' })
pcall(function() ThrowingTab:CreateSection({ Name = 'Settings' }) end)
pcall(function() ThrowingTab:CreateDivider({ Name = 'QB Aimbot' }) end)
ThrowingTab:CreateSection({ Name = 'Core' })

ThrowingTab:CreateDivider()
S.enableQbAimbot = ThrowingTab:CreateToggle({
    Name = 'Enable QB Aimbot',
    Default = false,
})

S.qbaToggleKeybind = ThrowingTab:CreateKeybind({
    Name = 'Toggle QBA Keybind',
    Default = Enum.KeyCode.V,
    Tip = 'Press to turn QBA on/off (Nova-style). Default V.',
})

S.aimbotButton = ThrowingTab:CreateToggle({
    Name = 'Aimbot Button',
    Default = false,
    Tip = 'On-screen lock button for mobile QBA.',
})

S.aimMode = ThrowingTab:CreateDropdown({
    Name = 'Aim Mode',
    Options = {'Target', 'Mouse', 'Camera'},
    Default = 'Target',
})

S.autoThrow = ThrowingTab:CreateToggle({
    Name = 'Auto Throw',
    Default = false,
})

S.autoThrowDelay = ThrowingTab:CreateSlider({
    Name = 'Auto Throw Delay',
    Min = 0.05,
    Max = 1.5,
    Default = 0.18,
    Increment = 0.05,
})


S.throwAimbot = ThrowingTab:CreateToggle({
    Name = 'Mouse Aimbot',
    Default = false,
})

S.throwToMouse = ThrowingTab:CreateToggle({
    Name = 'Throw To Mouse Aimbot',
    Default = false,
    Tip = 'Alias of Mouse Aimbot — aims throw toward cursor aim point.',
})
task.spawn(function()
    local last
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.15)
        if S.throwToMouse and S.throwAimbot then
            if S.throwToMouse.Value ~= last then
                last = S.throwToMouse.Value
                pcall(function()
                    if S.throwAimbot.Set then S.throwAimbot:Set(S.throwToMouse.Value)
                    elseif S.throwAimbot.SetValue then S.throwAimbot:SetValue(S.throwToMouse.Value)
                    else S.throwAimbot.Value = S.throwToMouse.Value end
                end)
            end
        end
    end
end)

S.mouseThrowArc = ThrowingTab:CreateDropdown({
    Name = 'Mouse Throw Arc',
    Options = {'Auto', 'Low', 'High'},
    Default = 'Auto',
})

S.throwLineViz = ThrowingTab:CreateToggle({
    Name = 'Throw Line Visualiser',
    Default = true,
})


S.autoChooseWr = ThrowingTab:CreateToggle({
    Name = 'Auto Choose Open Reciever',
    Default = false,
})

S.autoSelectThrowMode = ThrowingTab:CreateToggle({
    Name = 'Auto Select Throw Type',
    Default = false,
})

S.forcedPassMode = ThrowingTab:CreateDropdown({
    Name = 'Forced Pass Mode',
    Options = {'Bullet', 'Dime', 'Mag', 'Dive', 'Jump', 'Angle'},
    Default = 'Bullet',
})

S.bulletPower = ThrowingTab:CreateSlider({
    Name = 'Bullet Power',
    Min = 30,
    Max = 95,
    Default = 72,
    Increment = 1,
})

S.bulletPerformanceMode = ThrowingTab:CreateToggle({
    Name = 'Bullet Performance Mode',
    Default = true,
})

S.leadDimeSlider = ThrowingTab:CreateSlider({
    Name = 'Dime Lead',
    Min = 0, Max = 20, Default = 8.5, Increment = 0.1,
})
S.leadMagSlider = ThrowingTab:CreateSlider({
    Name = 'Mag Lead',
    Min = 0, Max = 20, Default = 8.6, Increment = 0.1,
})
S.leadDiveSlider = ThrowingTab:CreateSlider({
    Name = 'Dive Lead',
    Min = 0, Max = 20, Default = 8.5, Increment = 0.1,
})
S.leadJumpSlider = ThrowingTab:CreateSlider({
    Name = 'Jump Lead',
    Min = 0, Max = 20, Default = 8.4, Increment = 0.1,
})
S.leadBulletSlider = ThrowingTab:CreateSlider({
    Name = 'Bullet Lead',
    Min = 0, Max = 12, Default = 2.5, Increment = 0.1,
})
S.yLeadDimeSlider = ThrowingTab:CreateSlider({
    Name = 'Dime Height Lead',
    Min = -5, Max = 8, Default = 1.2, Increment = 0.1,
})
S.yLeadBulletSlider = ThrowingTab:CreateSlider({
    Name = 'Bullet Height Lead',
    Min = -5, Max = 5, Default = -0.8, Increment = 0.1,
})

S.qbaAlwaysControl = ThrowingTab:CreateToggle({
    Name = 'QBA Every Throw',
    Default = true,
})

S.autoReachMode = ThrowingTab:CreateToggle({
    Name = 'Auto Reach Mode',
    Default = true,
})

S.lockPassMode = ThrowingTab:CreateToggle({
    Name = 'Lock Pass Mode',
    Default = false,
})

S.autoPower = ThrowingTab:CreateToggle({
    Name = 'Auto Power',
    Default = false,
})

S.autoAngle = ThrowingTab:CreateToggle({
    Name = 'Auto Angle',
    Default = false,
})

S.smartFit = ThrowingTab:CreateToggle({
    Name = 'SmartFit',
    Default = false,
    Tip = 'Fits coverage windows. Anti-low pitch floor applied so throws are not flat.',
})

S.smartFitAggression = ThrowingTab:CreateSlider({
    Name = 'SmartFit Strength',
    Min = 0.5,
    Max = 1.5,
    Default = 1.0,
    Increment = 0.05,
})

S.smartFitCoverageWeight = ThrowingTab:CreateSlider({
    Name = 'SmartFit Coverage Weight',
    Min = 0,
    Max = 2,
    Default = 1,
    Increment = 0.1,
    Suffix = '',
})

S.smartFitLock = ThrowingTab:CreateToggle({
    Name = 'SmartFit Lock',
    Default = false,
})

S.highArc = ThrowingTab:CreateToggle({
    Name = 'High Arc',
    Default = false,
    Tip = 'Raises throw pitch for higher arc passes.',
})

S.smartFitJumpOpen = ThrowingTab:CreateToggle({
    Name = 'SmartFit Jump When Open',
    Default = true,
    Tip = 'If no nearby defenders, prefer Jump pass.',
})

S.smartAimbot = ThrowingTab:CreateToggle({
    Name = 'Smart Aimbot',
    Default = false,
    Tip = 'Uses SmartFit path — adjusts lead/power for coverage windows.',
})
S.smartLeadTuning = ThrowingTab:CreateSlider({
    Name = 'Smart Lead Tuning',
    Min = 0.5,
    Max = 1.5,
    Default = 1.0,
    Increment = 0.05,
})
S.smartDbReach = ThrowingTab:CreateSlider({
    Name = 'Smart DB Reach',
    Min = 0,
    Max = 20,
    Default = 8,
    Increment = 0.5,
})
task.spawn(function()
    local last
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.2)
        if S.smartAimbot and S.smartFit then
            if S.smartAimbot.Value ~= last then
                last = S.smartAimbot.Value
                pcall(function()
                    if S.smartFit.Set then S.smartFit:Set(S.smartAimbot.Value)
                    elseif S.smartFit.SetValue then S.smartFit:SetValue(S.smartAimbot.Value)
                    else S.smartFit.Value = S.smartAimbot.Value end
                end)
            end
        end
        if S.smartLeadTuning and S.smartFitAggression and S.smartAimbot and S.smartAimbot.Value then
            pcall(function()
                local v = S.smartLeadTuning.Value
                if S.smartFitAggression.Set then S.smartFitAggression:Set(v)
                elseif S.smartFitAggression.Value ~= nil then S.smartFitAggression.Value = v end
            end)
        end
    end
end)
S.fadeLead = ThrowingTab:CreateSlider({
    Name = 'Fade Lead',
    Min = -10,
    Max = 25,
    Default = 6,
    Increment = 0.5,
})
S.catchHeightLead = ThrowingTab:CreateSlider({
    Name = 'Catch Height',
    Min = 0,
    Max = 12,
    Default = 3,
    Increment = 0.5,
})
S.wrHorizReach = ThrowingTab:CreateSlider({
    Name = 'WR Horizontal Reach',
    Min = 0,
    Max = 8,
    Default = 2,
    Increment = 0.25,
})
S.wrVertReach = ThrowingTab:CreateSlider({
    Name = 'WR Vertical Reach',
    Min = 0,
    Max = 8,
    Default = 2,
    Increment = 0.25,
})
S.dbHorizReach = ThrowingTab:CreateSlider({
    Name = 'DB Horizontal Reach',
    Min = 0,
    Max = 8,
    Default = 2,
    Increment = 0.25,
})
S.dbVertReach = ThrowingTab:CreateSlider({
    Name = 'DB Vertical Reach',
    Min = 0,
    Max = 8,
    Default = 1.5,
    Increment = 0.25,
})
S.wrReaction = ThrowingTab:CreateSlider({
    Name = 'WR Reaction Time',
    Min = 0,
    Max = 0.6,
    Default = 0.12,
    Increment = 0.02,
})
S.dbReaction = ThrowingTab:CreateSlider({
    Name = 'DB Reaction Time',
    Min = 0,
    Max = 0.6,
    Default = 0.15,
    Increment = 0.02,
})
S.ignoreDefenders = ThrowingTab:CreateToggle({
    Name = 'Ignore Defenders (SmartFit)',
    Default = false,
})
S.boundsTolerance = ThrowingTab:CreateSlider({
    Name = 'Bounds Tolerance',
    Min = 0,
    Max = 20,
    Default = 5,
    Increment = 0.5,
})


S.highPowerOnly = ThrowingTab:CreateToggle({
    Name = 'High Power Only',
    Default = false,
})

-- Arcane-style FF3 controls
S.pingCompensation = ThrowingTab:CreateToggle({
    Name = 'Ping Compensation',
    Default = false,
})

S.laneCheck = ThrowingTab:CreateToggle({
    Name = 'Lane Check',
    Default = false,
})

S.always95Power = ThrowingTab:CreateToggle({
    Name = 'Always 95 Power',
    Default = false,
})

S.legitPowerCap = ThrowingTab:CreateToggle({
    Name = 'Legit Power Cap',
    Default = false,
    Tip = 'Soft-caps power ~88 and trims lead for cleaner, less obvious throws.',
})

S.ignoreDefenders = ThrowingTab:CreateToggle({
    Name = 'Ignore Defenders',
    Default = false,
})

S.tToThrow = ThrowingTab:CreateToggle({
    Name = 'T To Throw',
    Default = false,
})

S.leadMultiplier = ThrowingTab:CreateSlider({
    Name = 'Lead Multiplier',
    Min = 0.5,
    Max = 1.5,
    Default = 1.0,
    Increment = 0.05,
})

S.safetyMargin = ThrowingTab:CreateSlider({
    Name = 'Safety Margin',
    Min = 0,
    Max = 15,
    Default = 5,
    Increment = 0.5,
})


task.spawn(function()
    local lastThrow = 0
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.08)
        if not S.autoThrow or not S.autoThrow.Value then continue end
        if not S.enableQbAimbot or not S.enableQbAimbot.Value then continue end
        local char = lp.Character
        if not char or not char:FindFirstChild('Football') then continue end
        if not target then continue end
        local now = tick()
        local delay = (S.autoThrowDelay and tonumber(S.autoThrowDelay.Value)) or 0.35
        if now - lastThrow < delay then continue end
        lastThrow = now
        yuriFire('Game', 'Throw')
        yuriFire('PlayerActions', 'throw')
        yuriFire('PlayerActions', 'Throw')
        pcall(function()
            local vu = game:GetService('VirtualInputManager')
            -- no synthetic key by default; remote only
        end)
    end
end)

S.forceThrow = ThrowingTab:CreateToggle({
    Name = 'Force Throw',
    Default = false,
})
S.perfectThrow = ThrowingTab:CreateToggle({
    Name = 'Perfect Throw',
    Default = false,
})


S.antiDB = ThrowingTab:CreateToggle({
    Name = 'Anti DB',
    Default = false,
})

S.antiDBThreshold = ThrowingTab:CreateSlider({
    Name = 'Anti DB Threshold',
    Min = 0,
    Max = 15,
    Default = 4,
    Increment = 0.1,
    Suffix = '',
})

S.antiOOB = ThrowingTab:CreateToggle({
    Name = 'Anti OOB',
    Default = true,
    Tip = 'Keeps predicted catch points in-bounds (recommended on).',
})

S.antiOOBThreshold = ThrowingTab:CreateSlider({
    Name = 'Anti OOB Threshold',
    Min = 0,
    Max = 15,
    Default = 5,
    Increment = 0.1,
    Suffix = '',
})

S.throwLeadOffset = ThrowingTab:CreateSlider({
    Name = 'Throw Lead Offset',
    Min = -10,
    Max = 10,
    Default = 2,
    Increment = 0.1,
    Suffix = '',
})

S.throwHeightOffset = ThrowingTab:CreateSlider({
    Name = 'Throw Height Offset',
    Min = -10,
    Max = 10,
    Default = 2,
    Increment = 0.1,
    Suffix = '',
})

S.autoJuke = ThrowingTab:CreateToggle({
    Name = 'Auto Juke Rusher',
    Default = false,
})

S.hideCards = ThrowingTab:CreateToggle({
    Name = 'Hide QB Aimbot Cards',
    Default = false,
})

ThrowingTab:CreateButton({
    Name = 'Copy QBA Diagnostics',
    Callback = function()
        pcall(function()
            local d = _yuriThrowDiag or {}
            local text = table.concat({
                'Yuri QBA Diagnostics',
                'version=' .. tostring(getgenv().YURI_VERSION),
                'mode=' .. tostring(d.lastMode),
                'args=' .. tostring(d.lastArgs),
                'power=' .. tostring(d.lastPower),
                'err=' .. tostring(d.lastErr),
                'placeId=' .. tostring(game.PlaceId),
                'jobId=' .. tostring(game.JobId),
            }, '\n')
            if setclipboard then
                setclipboard(text)
            elseif toclipboard then
                toclipboard(text)
            end
            print('[yuri] diagnostics copied')
            print(text)
        end)
    end,
})

S.autoChangePowerUI = ThrowingTab:CreateToggle({
    Name = 'Auto Change Power UI',
    Default = false,
})

S.autoJumpWhenThrow = ThrowingTab:CreateToggle({
    Name = 'Auto Jump Before Throw',
    Default = false,
})


S.autoHike = ThrowingTab:CreateToggle({
    Name = 'Auto Hike',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.2)
        if not S.autoHike.Value then continue end
        local flags = replicatedStorage:FindFirstChild('Flags')
        local status = flags and flags:FindFirstChild('Status')
        if not status or status.Value ~= 'PrePlay' then continue end
        local pg = player:FindFirstChild('PlayerGui')
        local ballGui = pg and pg:FindFirstChild('BallGui')
        if not ballGui then continue end
        pcall(function()
            local rem = replicatedStorage:FindFirstChild('Remotes')
            if rem and rem:FindFirstChild('CharacterSoundEvent') then
                rem.CharacterSoundEvent:FireServer('Game', 'Hike')
            end
        end)
    end
end)


S.autoThrowAfterSack = ThrowingTab:CreateToggle({
    Name = 'Auto Throw Before Getting Sacked',
    Default = false,
})

S.dimeKeybind = ThrowingTab:CreateKeybind({
    Name = 'Dime Mode Keybind',
    Default = Enum.KeyCode.One,
})

S.magKeybind = ThrowingTab:CreateKeybind({
    Name = 'Mag Mode Keybind',
    Default = Enum.KeyCode.Two,
})

S.diveKeybind = ThrowingTab:CreateKeybind({
    Name = 'Dive Mode Keybind',
    Default = Enum.KeyCode.Three,
})

S.jumpKeybind = ThrowingTab:CreateKeybind({
    Name = 'Jump Mode Keybind',
    Default = Enum.KeyCode.Four,
})

S.bulletKeybind = ThrowingTab:CreateKeybind({
    Name = 'Bullet Mode Keybind',
    Default = Enum.KeyCode.Five,
})

S.throwBallAwayKeybind = ThrowingTab:CreateKeybind({
    Name = 'Throw Ball Away Keybind',
    Default = Enum.KeyCode.T,
})

S.increaseAngleKeybind = ThrowingTab:CreateKeybind({
    Name = 'Increase Angle Keybind',
    Default = Enum.KeyCode.R,
})

S.decreaseAngleKeybind = ThrowingTab:CreateKeybind({
    Name = 'Decrease Angle Keybind',
    Default = Enum.KeyCode.F,
})

S.lockKeybind = ThrowingTab:CreateKeybind({
    Name = 'Lock On Player Keybind',
    Default = Enum.KeyCode.Q,
})

S.cycleModeKeybind = ThrowingTab:CreateKeybind({
    Name = 'Change Throw Mode Keybind',
    Default = Enum.KeyCode.Z,
})


S.players = Players
S.replicatedStorage = game:GetService('ReplicatedStorage')
S.tweenService = TweenService
S.userInputService = UserInputService
local runService = RunService
S.stats = game:GetService('Stats')
S.camera = workspace.CurrentCamera
S.firetouchinterest = firetouchinterest
pcall(function()
    if type(firetouchinterest) ~= 'function' and getfenv then
        local e = getfenv()
        if type(e) == 'table' and type(e.firetouchinterest) == 'function' then
            firetouchinterest = e.firetouchinterest
        end
    end
    if type(firetouchinterest) ~= 'function' and getgenv then
        local e = getgenv()
        if type(e) == 'table' and type(e.firetouchinterest) == 'function' then
            firetouchinterest = e.firetouchinterest
        end
    end
end)

-- lp already defined at top
if not lp then
    local t0 = os.clock()
    while not players.LocalPlayer and os.clock()-t0 < 8 do
        task.wait(0.1)
    end
    lp = players.LocalPlayer
end
if not lp then
    warn('[yuri] LocalPlayer lost')
    return
end
S.mouse = lp:GetMouse()
player = lp
lp = lp

S.yuriFireSignal = function(sig)
    if not sig then return end
    pcall(function()
        if firesignal then firesignal(sig) return end
        local fs = yuriFn and yuriFn('firesignal')
        if fs then fs(sig) end
    end)
end


S.yuriTouch = function(a, b, t)
    pcall(function()
        local f = firetouchinterest or (yuriFn and yuriFn('firetouchinterest'))
        if f and a and b then f(a, b, t) end
    end)
end

S._yuriFireLast = {}
S._yuriFireMinGap = 0.14 -- raised under Safe Mode
function yuriFire(category, action)
    return pcall(function()
        local key = tostring(category) .. ':' .. tostring(action)
        local now = os.clock()
        local gap = S._yuriFireMinGap or 0.14
        pcall(function()
            if S.safeMode and S.safeMode.Value then
                gap = math.max(gap, tonumber(S.safeRemoteGap and S.safeRemoteGap.Value) or 0.22)
            elseif S.safeRemoteGap then
                gap = math.max(0.08, tonumber(S.safeRemoteGap.Value) or gap)
            end
        end)
        local last = S._yuriFireLast[key]
        if last and (now - last) < gap then return end
        S._yuriFireLast[key] = now
        local rs = game:GetService('ReplicatedStorage')
        local rem = rs:FindFirstChild('Remotes')
            or rs:FindFirstChild('Remote')
            or rs:FindFirstChild('GameRemotes')
        if not rem then return end
        -- only fire the known character event once (don't spray every remote)
        local ev = rem:FindFirstChild('CharacterSoundEvent') or rem:FindFirstChild('CharacterEvent')
        if ev and ev:IsA('RemoteEvent') then
            ev:FireServer(category, action)
            return
        end
        for _, ch in ipairs(rem:GetChildren()) do
            if ch:IsA('RemoteEvent') and (ch.Name:find('Character') or ch.Name:find('Action')) then
                ch:FireServer(category, action)
                return
            end
        end
    end)
end


S.isPractice = (game.PlaceId == 81310542478972)
if S.isPractice then
    pcall(function() if S.autoJuke then S.autoJuke.Value = false end end)
end

S.targetLocked = false
S.lockedTarget = nil
local targetLocked = false
local lockedTarget = nil

UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    if input.UserInputType ~= Enum.UserInputType.MouseButton3 then return end
    if not S.enableQbAimbot or not S.enableQbAimbot.Value then return end
    if targetLocked and lockedTarget then
        targetLocked = false
        lockedTarget = nil
        S.targetLocked, S.lockedTarget = false, nil
        return
    end
    local cam = workspace.CurrentCamera
    local mouse = player:GetMouse()
    local best, bestD = nil, 40
    for _, pl in ipairs(game:GetService('Players'):GetPlayers()) do
        if pl == player then continue end
        if player.Team and pl.Team and pl.Team == player.Team then continue end
        local ch = pl.Character
        local hrp = ch and ch:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local sp, on = cam:WorldToViewportPoint(hrp.Position)
        if not on then continue end
        local d = (Vector2.new(sp.X, sp.Y) - Vector2.new(mouse.X, mouse.Y)).Magnitude
        if d < bestD then bestD, best = d, pl end
    end
    if best then
        targetLocked = true
        lockedTarget = best
    end
end)


S.RouteData = {}
S.HUDCards = {}
S.rusherHighlights = {}
S.numCards = 0

S.leadDime = 8.5
S.leadMag = 8.6
S.leadDive = 8.5
S.leadJump = 8.4
S.leadBullet = 2.5 

S.yLeadDime = 1.2
S.yLeadMag = 1.0
S.yLeadDive = 1.5
S.yLeadJump = 2.0
S.yLeadBullet = -0.8

S.ModeOrder = {'Bullet', 'Dime', 'Dive', 'Jump', 'Mag'}


-- smartfit
-- SmartFit lag fix: reuse coverage numbers within the same frame window
S._sfCache = S._sfCache or { t = 0, nearestDB = 99, dbCount = 0, lastPow = nil, lastAng = nil, lastKey = '' }
function applySmartFit(dist, basePower, baseAngle, nearestDB, dbCount)
    if not S.smartFit or not S.smartFit.Value then
        return basePower, baseAngle
    end
    -- lag fix: reuse coverage + result within window (full-lobby friendly)
    local now = os.clock()
    dist = tonumber(dist) or 30
    basePower = tonumber(basePower) or 60
    baseAngle = tonumber(baseAngle) or 22
    if (not nearestDB or nearestDB >= 99) and (not dbCount or dbCount == 0) then
        if now - (S._sfCache.t or 0) < 0.2 then
            nearestDB = S._sfCache.nearestDB
            dbCount = S._sfCache.dbCount
        end
    else
        S._sfCache.t = now
        S._sfCache.nearestDB = tonumber(nearestDB) or 99
        S._sfCache.dbCount = tonumber(dbCount) or 0
    end
    local key = string.format('%.0f:%.0f:%.0f:%d', dist, basePower, baseAngle, tonumber(dbCount) or 0)
    if S._sfCache.lastKey == key and S._sfCache.lastPow and (now - (S._sfCache.t or 0)) < 0.08 then
        return S._sfCache.lastPow, S._sfCache.lastAng
    else
        S._sfCache.t = now
        S._sfCache.nearestDB = tonumber(nearestDB) or 99
        S._sfCache.dbCount = tonumber(dbCount) or 0
    end
    dist = tonumber(dist) or 30
    basePower = tonumber(basePower) or 60
    baseAngle = tonumber(baseAngle) or 22
    nearestDB = tonumber(nearestDB) or 99
    dbCount = tonumber(dbCount) or 0
    local ag = (S.smartFitAggression and tonumber(S.smartFitAggression.Value)) or 1

    local targetPow, targetAng
    if dist < 12 then
        targetPow = 36 + dist * 1.1
        targetAng = 31 - dist * 0.35
    elseif dist < 28 then
        targetPow = 48 + (dist - 12) * 0.85
        targetAng = 26 - (dist - 12) * 0.25
    elseif dist < 50 then
        targetPow = 62 + (dist - 28) * 0.45
        targetAng = 21 - (dist - 28) * 0.18
    else
        targetPow = 74 + math.min((dist - 50) * 0.22, 10)
        targetAng = 15 - math.min((dist - 50) * 0.04, 3)
    end

    if nearestDB < 3.5 then
        targetAng = targetAng + 7
        targetPow = targetPow - 6
    elseif nearestDB < 6 then
        targetAng = targetAng + 4
        targetPow = targetPow - 3
    elseif nearestDB < 10 then
        targetAng = targetAng + 1.5
        targetPow = targetPow - 1
    elseif nearestDB > 18 and dbCount <= 1 then
        targetAng = targetAng - 1.5
        targetPow = targetPow + 2
    end
    local cw = 1
    pcall(function()
        if S.smartFitCoverageWeight then cw = tonumber(S.smartFitCoverageWeight.Value) or 1 end
    end)
    cw = math.clamp(cw, 0, 2)
    if dbCount >= 3 then
        targetAng = targetAng + 4 * cw
        targetPow = targetPow - 5 * cw
    elseif dbCount == 2 then
        targetAng = targetAng + 2 * cw
        targetPow = targetPow - 2.5 * cw
    end

    targetPow = math.clamp(targetPow, 34, 90)
    targetAng = math.clamp(targetAng, 9, 38)

    local blend = math.clamp(0.38 * ag, 0.16, 0.65)
    local p = basePower + (targetPow - basePower) * blend
    local a = baseAngle + (targetAng - baseAngle) * blend

    local maxPow = 91
    pcall(function()
        if S.always95Power and S.always95Power.Value then maxPow = 95 end
        if S.legitPowerCap and S.legitPowerCap.Value then maxPow = math.min(maxPow, 88) end
    end)
    p = math.clamp(p + (math.random() - 0.5) * 1.2, 30, maxPow)
    a = a + (math.random() - 0.5) * 0.7

    local outP, outA = math.clamp(p, 30, maxPow), math.clamp(a, 8, 40)
    pcall(function()
        S._sfCache.lastPow, S._sfCache.lastAng = outP, outA
        S._sfCache.lastKey = string.format('%.0f:%.0f:%.0f:%d', dist, basePower, baseAngle, tonumber(dbCount) or 0)
        S._sfCache.t = os.clock()
    end)
    return outP, outA
end

function yuriPredictLead(targetHrp, qbHrp, modeName, leadOffset)
    if not targetHrp or not qbHrp then
        return targetHrp and targetHrp.Position or Vector3.zero
    end
    local pos = targetHrp.Position
    local vel = targetHrp.AssemblyLinearVelocity
    local dist = (pos - qbHrp.Position).Magnitude
    local flight = math.clamp(dist / 72, 0.12, 1.35)
    if modeName == 'Bullet' then
        flight = flight * 0.72
    elseif modeName == 'Jump' or modeName == 'Dive' then
        flight = flight * 1.08
    elseif modeName == 'Mag' then
        flight = flight * 0.95
    end
    local horiz = Vector3.new(vel.X, 0, vel.Z)
    local lead = pos + horiz * flight
    if horiz.Magnitude > 0.75 then
        lead = lead + S.yuriSafeUnit(horiz) * math.clamp(tonumber(leadOffset) or 0, 0, 12) * 0.25
    end
    local yOff = 0.5
    if modeName == 'Jump' then yOff = 2.0
    elseif modeName == 'Dive' then yOff = 1.2
    elseif modeName == 'Bullet' then yOff = 0.9
    end
    lead = Vector3.new(lead.X, pos.Y + yOff, lead.Z)
    -- max distance from receiver body
    local off = Vector3.new(lead.X - pos.X, 0, lead.Z - pos.Z)
    if off.Magnitude > 26 then
        off = off.Unit * 26
        lead = Vector3.new(pos.X + off.X, lead.Y, pos.Z + off.Z)
    end
    if yuriClampInBounds then
        lead = yuriClampInBounds(lead, 6)
    end
    -- NaN/inf guard
    if lead.X ~= lead.X or lead.Z ~= lead.Z then
        return pos
    end
    return lead
end

function yuriClampInBounds(pos, margin)
    margin = tonumber(margin) or 5
    local halfW = 75 - margin
    local halfL = 170 - margin
    return Vector3.new(
        math.clamp(pos.X, -halfW, halfW),
        pos.Y,
        math.clamp(pos.Z, -halfL, halfL)
    )
end


S.QBKeybinds = {
    [S.dimeKeybind.Value] = 'Dime',
    [S.magKeybind.Value] = 'Mag',
    [S.diveKeybind.Value] = 'Dive',
    [S.jumpKeybind.Value] = 'Jump',
    [S.bulletKeybind.Value] = 'Bullet'
}


S.customHeight = { Value = 0 }


S.target = nil
S.lastCoverageDB = 99
S.lastValidTarget = nil
S.targetLeadPos = nil
S.highlight = nil
S.direction = Vector3.new(0, 1, 0)
S.power = 60
S.angle = 45
S.airtime = 0
S.isThrowing = false
S.isThrowingAway = false
S.firedRemote = false
S.modeIndex = 1

-- cycle pass modes (BOLT-style, default Z)
UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    if not S.cycleModeKeybind or not S.cycleModeKeybind.Value then return end
    if input.KeyCode ~= S.cycleModeKeybind.Value then return end
    modeIndex = (modeIndex % #ModeOrder) + 1
end)

UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    local k = input.KeyCode
    local cycleKeys = {
        [Enum.KeyCode.DPadLeft] = -1,
        [Enum.KeyCode.DPadRight] = 1,
        [Enum.KeyCode.ButtonL1] = -1,
        [Enum.KeyCode.ButtonR1] = 1,
        [Enum.KeyCode.ButtonL2] = -1,
        [Enum.KeyCode.ButtonR2] = 1,
    }
    local dir = cycleKeys[k]
    if not dir then return end
    if not S.enableQbAimbot or not S.enableQbAimbot.Value then return end
    modeIndex = modeIndex + dir
    if modeIndex < 1 then modeIndex = #ModeOrder end
    if modeIndex > #ModeOrder then modeIndex = 1 end
    if S.forcedPassMode then
        pcall(function() S.forcedPassMode.Value = ModeOrder[modeIndex] end)
    end
    print('[yuri] Pass mode:', ModeOrder[modeIndex])
    pcall(function()
        if S.autoAngle and S.autoAngle.Value then return end
        if ModeOrder[modeIndex] == 'Bullet' then
            if customHeight then customHeight.Value = math.clamp(tonumber(customHeight.Value) or 18, 12, 28) end
        elseif ModeOrder[modeIndex] == 'Dime' or ModeOrder[modeIndex] == 'Mag' then
            if customHeight then customHeight.Value = math.max(tonumber(customHeight.Value) or 30, 26) end
        elseif ModeOrder[modeIndex] == 'Jump' then
            if customHeight then customHeight.Value = math.max(tonumber(customHeight.Value) or 34, 30) end
        end
    end)
    _G.YuriLastModeSwitch = os.clock()
end)


S.smoothedJukeDir = Vector3.zero

S.lockedMousePos = nil

S.LockToggleBtn = nil
S.LockedLabel = nil

-- Optional trajectory beam: initialize defensively so a visual-only failure
-- cannot stop the rest of the feature tabs from being created.
local attach0, attach1, beam
local beamReady, beamError = pcall(function()
    attach0 = Instance.new('Attachment')
    attach1 = Instance.new('Attachment')
    attach0.Parent = workspace.Terrain
    attach1.Parent = workspace.Terrain
    beam = Instance.new('Beam')
    beam.Attachment0 = attach0
    beam.Attachment1 = attach1
    beam.Segments = 32
    beam.Width0 = 1
    beam.Width1 = 1
    beam.FaceCamera = true
    beam.Color = ColorSequence.new(Color3.fromRGB(91, 156, 255))
    beam.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 1),
        NumberSequenceKeypoint.new(0.01, 0),
        NumberSequenceKeypoint.new(1, 0)
    })
    beam.Enabled = false
    beam.Parent = workspace.Terrain
end)
if not beamReady then
    warn('[yuri] trajectory visual unavailable:', tostring(beamError))
    pcall(function() if beam then beam:Destroy() end end)
    pcall(function() if attach0 then attach0:Destroy() end end)
    pcall(function() if attach1 then attach1:Destroy() end end)
    beam, attach0, attach1 = nil, nil, nil
end
S.beam, S.attach0, S.attach1 = beam, attach0, attach1

-- T To Throw
UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    if not S.tToThrow or not S.tToThrow.Value then return end
    if input.KeyCode ~= Enum.KeyCode.T then return end
    if not S.enableQbAimbot or not S.enableQbAimbot.Value then return end
    local char = lp.Character
    if not char or not char:FindFirstChild('Football') then return end
    pcall(function()
        local vim = game:GetService('VirtualInputManager')
        -- fallback: click center
        if mouse and mouse.Click then
            -- no Click on mouse
        end
        local rem = replicatedStorage:FindFirstChild('Remotes')
        if rem and rem:FindFirstChild('CharacterSoundEvent') then
            rem.CharacterSoundEvent:FireServer('Game', 'Throw')
        end
    end)
end)


beam.Enabled = false
beam.Parent = workspace.Terrain

S.posPart = Instance.new('Part', workspace.Terrain)
posPart.Name = 'YuriQbaAimDot'
posPart.Anchored = true
posPart.CanCollide = false
posPart.CanQuery = false
posPart.CanTouch = false
posPart.CastShadow = false
posPart.Size = Vector3.new(0.55, 0.55, 0.55)
posPart.Shape = Enum.PartType.Ball
posPart.Material = Enum.Material.Neon
posPart.Color = Color3.fromRGB(90, 170, 255)
posPart.Transparency = 0.35

S.hudFolder = nil
pcall(function()
    hudFolder = (gethui and gethui()) or game:GetService('CoreGui')
end)
if not hudFolder or (hudFolder.Name == 'CoreGui' and not pcall(function() Instance.new('Folder', hudFolder):Destroy() end)) then
    hudFolder = lp:WaitForChild('PlayerGui', 10)
end

S.sg = Instance.new('ScreenGui')
sg.ResetOnSpawn = false
sg.Parent = hudFolder
sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

S.container = Instance.new('CanvasGroup')
container.Size = UDim2.new(1, 0, 0, 100)
container.Position = UDim2.new(0.5, 0, 0.05, 0)
container.AnchorPoint = Vector2.new(0.5, 0)
container.BackgroundTransparency = 1
container.GroupTransparency = 1
container.Visible = true
container.Parent = sg

S.hudVisible = false
S.updateHUDVisibility = function(show)
    if show and not hudVisible then
        hudVisible = true
        tweenService:Create(container, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {GroupTransparency = 0}):Play()
    elseif not show and hudVisible then
        hudVisible = false
        tweenService:Create(container, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {GroupTransparency = 1}):Play()
    end
end

S.containerScale = Instance.new('UIScale', container)

S.updateScale = function()
    local vp = camera.ViewportSize
    local scale = (vp.X / 1100)
    containerScale.Scale = math.clamp(scale, 0.5, 1.2)
end

camera:GetPropertyChangedSignal('ViewportSize'):Connect(function(...) if S.updateScale then S.updateScale(...) elseif updateScale then updateScale(...) end end)
updateScale()

S.layout = Instance.new('UIListLayout')
layout.FillDirection = Enum.FillDirection.Horizontal
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.VerticalAlignment = Enum.VerticalAlignment.Center
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, 10)
layout.Parent = container

S.assignFont = function(instance, font)
    pcall(function()
        instance.Font = font
    end)
end

S.createCard = function(titleTxt)
    local card = Instance.new('Frame')
    card.BackgroundColor3 = Color3.fromRGB(22, 22, 26)
    card.BackgroundTransparency = 0.12
    card.BorderSizePixel = 0
    
    local gradient = Instance.new('UIGradient')
    gradient.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(36, 34, 32)),
        ColorSequenceKeypoint.new(0.5, Color3.fromRGB(22, 22, 26)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(14, 14, 16))
    })
    gradient.Rotation = 90
    gradient.Parent = card
    
    if titleTxt == 'Throw Type' or titleTxt == 'Mode' or titleTxt == 'Route' then
        card.Size = UDim2.new(0, 108, 0, 72)
    else
        card.Size = UDim2.new(0, 92, 0, 72)
    end
    
    card.LayoutOrder = numCards
    card.Parent = container

    local corner = Instance.new('UICorner', card)
    corner.CornerRadius = UDim.new(0, 12)

    local stroke = Instance.new('UIStroke', card)
    stroke.Color = Color3.fromRGB(255, 150, 55)
    stroke.Thickness = 1
    stroke.Transparency = 0.55

    local padding = Instance.new('UIPadding', card)
    padding.PaddingTop = UDim.new(0, 6)
    padding.PaddingBottom = UDim.new(0, 4)

    local title = Instance.new('TextLabel')
    title.BackgroundTransparency = 1
    title.BorderSizePixel = 0
    title.Position = UDim2.new(0, 0, 0.68, 0)
    title.Size = UDim2.new(1, 0, 0, 16)
    assignFont(title, Enum.Font.GothamMedium)
    title.Text = titleTxt
    title.TextColor3 = Color3.fromRGB(160, 160, 168)
    title.TextScaled = true
    title.Parent = card

    local valBtn = Instance.new('TextButton')
    valBtn.BackgroundTransparency = 1
    valBtn.BorderSizePixel = 0
    valBtn.Position = UDim2.new(0, 0, 0.08, 0)
    valBtn.Size = UDim2.new(1, 0, 0.55, 0)
    assignFont(valBtn, Enum.Font.GothamBold)
    valBtn.Text = '-'
    valBtn.TextColor3 = Color3.fromRGB(255, 170, 70)
    valBtn.TextScaled = true
    valBtn.AutoButtonColor = false
    valBtn.Parent = card

    if titleTxt == 'Throw Type' then
        local uiScale = Instance.new('UIScale', card)
        valBtn.MouseButton1Down:Connect(function()
            local c = lp.Character
            if not c or not c:FindFirstChild('Football') then return end
            tweenService:Create(uiScale, TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {Scale = 0.9}):Play()
        end)
        valBtn.MouseButton1Up:Connect(function()
            local c = lp.Character
            if not c or not c:FindFirstChild('Football') then return end
            tweenService:Create(uiScale, TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {Scale = 1}):Play()
            modeIndex = modeIndex + 1
            if modeIndex > #ModeOrder then modeIndex = 1 end
        end)
    end

    if titleTxt == 'Player' then
        local lockedLbl = Instance.new('TextLabel')
        lockedLbl.Size = UDim2.new(1, 0, 0.25, 0)
        lockedLbl.Position = UDim2.new(0, 0, 0.05, 0)
        lockedLbl.BackgroundTransparency = 1
        lockedLbl.Text = 'LOCKED'
        lockedLbl.TextColor3 = Color3.fromRGB(255, 50, 50)
        assignFont(lockedLbl, Enum.Font.GothamBold)
        lockedLbl.TextSize = 12
        lockedLbl.Visible = false
        lockedLbl.ZIndex = 2
        lockedLbl.Parent = card

        LockedLabel = lockedLbl

        local lockOverlay = Instance.new('TextButton')
        lockOverlay.Size = UDim2.new(1, 0, 1, 0)
        lockOverlay.BackgroundTransparency = 1
        lockOverlay.Text = ''
        lockOverlay.ZIndex = 5
        lockOverlay.Parent = card

        lockOverlay.MouseButton1Click:Connect(function()
            local c = lp.Character
            if not c or not c:FindFirstChild('Football') then return end
            if target or targetLocked then
                targetLocked = not targetLocked
                if targetLocked then
                    lockedTarget = target
                    if LockedLabel then LockedLabel.Visible = true end
                else
                    lockedTarget = nil
                    if LockedLabel then LockedLabel.Visible = false end
                end
            end
        end)
        
        LockToggleBtn = valBtn
    end

    HUDCards[titleTxt] = valBtn
    numCards = numCards + 1
end


createCard('Angle')
createCard('Throw Type')
createCard('Player')
createCard('Airtime')
createCard('Power')

S.statusGui = Instance.new('ScreenGui')
statusGui.Name = 'ThrowStatus'
statusGui.ResetOnSpawn = false
statusGui.IgnoreGuiInset = true
statusGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
statusGui.Parent = hudFolder

S.statusFrame = Instance.new('Frame')
statusFrame.Name = 'Status'
statusFrame.BackgroundTransparency = 1
statusFrame.Size = UDim2.new(0, 280, 0, 90)
statusFrame.AnchorPoint = Vector2.new(0.5, 0)
statusFrame.Position = UDim2.new(0.5, 0, 0.42, 0)
statusFrame.Visible = false
statusFrame.Parent = statusGui

S.statusLayout = Instance.new('UIListLayout')
statusLayout.FillDirection = Enum.FillDirection.Vertical
statusLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
statusLayout.Padding = UDim.new(0, 2)
statusLayout.Parent = statusFrame

S.makeStatusLabel = function(name, color)
    local lbl = Instance.new('TextLabel')
    lbl.Name = name
    lbl.BackgroundTransparency = 1
    lbl.Size = UDim2.new(1, 0, 0, 18)
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 16
    lbl.TextColor3 = color
    lbl.TextStrokeTransparency = 0.4
    lbl.TextStrokeColor3 = Color3.new(0, 0, 0)
    lbl.Text = ''
    lbl.Parent = statusFrame
    return lbl
end

S.lblCatch = S.makeStatusLabel('Catchable', Color3.fromRGB(230, 220, 200))
S.lblAssist = S.makeStatusLabel('Assistable', Color3.fromRGB(200, 210, 230))
S.lblInt = S.makeStatusLabel('Interceptable', Color3.fromRGB(230, 200, 160))
S.lblSwat = S.makeStatusLabel('Swattable', Color3.fromRGB(255, 170, 80))
S.lblInc = S.makeStatusLabel('Incomplete', Color3.fromRGB(220, 180, 120))

S.estimateThrowStatus = function(targ)
    local catchable, interceptable, incomplete = 55, 20, 25
    local assistName, assistPct = nil, 0

    local myChar = lp.Character
    local myHRP = myChar and myChar:FindFirstChild('HumanoidRootPart')
    if not myHRP then
        return 0, 0, 100, nil, 0
    end

    if not targ or not targ.Character then
        return 15, 10, 100, nil, 0
    end

    local tHRP = targ.Character:FindFirstChild('HumanoidRootPart')
    local tHead = targ.Character:FindFirstChild('Head')
    if not tHRP then
        return 20, 15, 100, nil, 0
    end

    local dist = (tHRP.Position - myHRP.Position).Magnitude
    local leadPos = targetLeadPos or tHRP.Position
    local openScore = 70

    -- distance soft falloff
    if dist < 25 then openScore = openScore + 15
    elseif dist > 70 then openScore = openScore - 25
    elseif dist > 50 then openScore = openScore - 10
    end

    -- LOS ray
    local origin = (myChar:FindFirstChild('Head') and myChar.Head.Position) or myHRP.Position
    local goal = (tHead and tHead.Position) or tHRP.Position
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { myChar, targ.Character }
    local hit = workspace:Raycast(origin, goal - origin, params)
    if hit then openScore = openScore - 20 end

    -- nearest DB pressure
    local closestDB = math.huge
    for _, plr in ipairs(players:GetPlayers()) do
        if plr ~= lp and plr.Team ~= lp.Team and plr.Character then
            local dhrp = plr.Character:FindFirstChild('HumanoidRootPart')
            if dhrp then
                local d = (dhrp.Position - leadPos).Magnitude
                if d < closestDB then closestDB = d end
            end
        end
    end
    if closestDB < 6 then
        openScore = openScore - 30
        interceptable = 55
    elseif closestDB < 12 then
        openScore = openScore - 15
        interceptable = 35
    elseif closestDB < 20 then
        interceptable = 22
    else
        interceptable = 12
    end

    catchable = math.clamp(openScore, 5, 97)
    incomplete = math.clamp(100 - catchable + (dist > 60 and 15 or 0), 0, 100)
    interceptable = math.clamp(interceptable, 0, 90)

    local bestAssist, bestA = nil, 0
    for _, plr in ipairs(players:GetPlayers()) do
        if plr ~= lp and plr ~= targ and plr.Team == lp.Team and plr.Character then
            local ahrp = plr.Character:FindFirstChild('HumanoidRootPart')
            if ahrp then
                local ad = (ahrp.Position - leadPos).Magnitude
                local score = math.clamp(100 - ad * 2, 0, 90)
                if closestDB < 10 then score = score + 10 end
                if score > bestA and ad < dist + 15 then
                    bestA = score
                    bestAssist = plr
                end
            end
        end
    end
    if bestAssist and bestA > 12 then
        assistName = bestAssist.Name
        assistPct = math.floor(bestA)
    end

    local swattable = math.clamp(math.floor((100 - catchable) * 0.7 + interceptable * 0.3), 5, 95)
    return math.floor(catchable), math.floor(interceptable), math.floor(incomplete), assistName, assistPct, swattable
end

S.updateThrowStatus = function(visible, targ)
    if not visible then
        statusFrame.Visible = false
        return
    end
    statusFrame.Visible = true
    local c, i, inc, an, ap, sw = S.estimateThrowStatus(targ)
    sw = sw or math.clamp(100 - c, 5, 95)
    lblCatch.Text = string.format('Catchable %d%%', c)
    if lblSwat then lblSwat.Text = string.format('Swattable %d%%', sw) end
    lblInt.Text = string.format('Interceptable %d%%', i)
    lblInc.Text = '' -- prefer Swattable
    lblInc.Visible = false
    if an then
        lblAssist.Text = string.format('Assistable: %s %d%%', an, ap)
        lblAssist.Visible = true
    else
        lblAssist.Text = ''
        lblAssist.Visible = false
    end
end


S.getActiveBots = function()
    local bots = {}
    local npcwr = workspace:FindFirstChild('npcwr')
    if npcwr then
        local a = npcwr:FindFirstChild('a')
        if a then
            local bot1 = a:FindFirstChild('bot 1')
            if bot1 and bot1:IsA('Model') then table.insert(bots, bot1) end
        end
        local b = npcwr:FindFirstChild('b')
        if b then
            local bot3 = b:FindFirstChild('bot 3')
            if bot3 and bot3:IsA('Model') then table.insert(bots, bot3) end
        end
    end
    return bots
end

S._yuriLastThrowAt = 0
S._yuriThrowDiag = { lastErr = '', lastMode = '', lastPower = 0, lastArgs = 0 }


S.performThrow = function()
    if not S.enableQbAimbot or not S.enableQbAimbot.Value then return end
    -- avoid double-fire rewrite races
    local now = os.clock()
    local _td = 0.18
    pcall(function()
        if S.autoThrowDelay then _td = tonumber(S.autoThrowDelay.Value) or 0.18 end
        if S.qbaThrowDelay then _td = tonumber(S.qbaThrowDelay.Value) or _td end
    end)
    _td = math.clamp(_td, 0.05, 0.45)
    if now - _yuriLastThrowAt < _td then return end
    _yuriLastThrowAt = now

    local character = lp.Character
    if not character then return end

    local football = character:FindFirstChild('Football') or character:FindFirstChildOfClass('Tool')
    if not football then return end

    local handle = football:FindFirstChild('Handle') or football:FindFirstChildWhichIsA('BasePart')
    if not handle then return end

    local remote = handle:FindFirstChild('RemoteEvent') or handle:FindFirstChildWhichIsA('RemoteEvent')
    if not remote then
        remote = football:FindFirstChild('RemoteEvent') or football:FindFirstChildWhichIsA('RemoteEvent')
    end
    if not remote then
        _yuriThrowDiag.lastErr = 'no RemoteEvent on football'
        return
    end

    local head = character:FindFirstChild('Head')
    if not head then return end

    local root = character:FindFirstChild('HumanoidRootPart')
    if not root then return end

    local finalDirection = S.direction or direction
    if typeof(finalDirection) ~= 'Vector3' or finalDirection.Magnitude < 0.05 then
        finalDirection = head.CFrame.LookVector
    end
    if finalDirection.Magnitude < 0.05 then
        finalDirection = Vector3.new(0, 0.35, -1)
    end
    finalDirection = S.yuriSafeUnit(finalDirection, Vector3.new(0, 0.35, -1))

    -- Anti-low throw (Cons report: SmartFit sometimes throws low)
    do
        local minY = 0.14
        if S.smartFit and S.smartFit.Value then minY = 0.22 end
        if S.autoAngle and S.autoAngle.Value then minY = math.max(minY, 0.18) end
        if S.highPowerOnly and S.highPowerOnly.Value then minY = math.max(minY, 0.16) end
        if S.always95Power and S.always95Power.Value then minY = math.max(minY, 0.15) end
        if S.highArc and S.highArc.Value then minY = math.max(minY, 0.32) end
        -- manual height offset slides into pitch
        local ho = 0
        pcall(function()
            if S.throwHeightOffset and S.throwHeightOffset.Value then
                ho = tonumber(S.throwHeightOffset.Value) or 0
            end
        end)
        minY = minY + math.clamp(ho, -0.05, 0.25) * 0.02
        if finalDirection.Y < minY then
            finalDirection = S.yuriSafeUnit(
                Vector3.new(finalDirection.X, minY, finalDirection.Z),
                Vector3.new(0, minY, -1)
            )
        end
        -- hard ceiling so we don't moon-ball
        if finalDirection.Y > 0.72 then
            finalDirection = S.yuriSafeUnit(
                Vector3.new(finalDirection.X, 0.72, finalDirection.Z),
                Vector3.new(0, 0.45, -1)
            )
        end
    end

    -- Local throw animation (QBA still won't fully match server anim; try client play)
    pcall(function()
        local char = player.Character
        if not char then return end
        local hum = char:FindFirstChildOfClass('Humanoid')
        if not hum then return end
        local animator = hum:FindFirstChildOfClass('Animator')
        if not animator then return end
        -- play first reasonable tool/throw-like track if already loaded
        for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
            -- leave existing
        end
        -- try common names on character scripts
        for _, anim in ipairs(char:GetDescendants()) do
            if anim:IsA('Animation') then
                local n = string.lower(anim.Name)
                if n:find('throw') or n:find('pass') or n:find('qb') then
                    local tr = animator:LoadAnimation(anim)
                    tr.Priority = Enum.AnimationPriority.Action
                    tr:Play(0.05)
                    break
                end
            end
        end
    end)

    local pow = tonumber(power) or 60
    if pow ~= pow or pow <= 0 then pow = 60 end
    pow = math.clamp(pow, 1, 95)

    local arg = 'Clicked'
    local targetPos = head.Position + finalDirection * 10000
    local fromHead = head.Position
    local fromRootOffset = (root.CFrame * CFrame.new(0, 1.5, 0)).Position + Vector3.new(70000000, 0, 0)

    S.tryFire = function(label, fn)
        local ok, err = pcall(fn)
        if not ok then
            _yuriThrowDiag.lastErr = tostring(label) .. ': ' .. tostring(err)
            -- swallow "rewrite cancelled" / similar
            local es = string.lower(tostring(err))
            if es:find('rewrite') or es:find('cancel') or es:find('closed') then
                return false
            end
            return false
        end
        _yuriThrowDiag.lastErr = ''
        _yuriThrowDiag.lastMode = label
        _yuriThrowDiag.lastPower = pow
        return true
    end

    if S.isPractice then
        _yuriThrowDiag.lastArgs = 4
        S.tryFire('practice-4', function()
            remote:FireServer(arg, fromHead, targetPos, pow)
        end)
        return
    end

    -- Public (newer): 5 args
    local fired = S.tryFire('public-5', function()
        remote:FireServer(arg, fromRootOffset, targetPos, pow, 1)
    end)
    if fired then
        _yuriThrowDiag.lastArgs = 5
        return
    end

    fired = S.tryFire('league-4', function()
        remote:FireServer(arg, fromRootOffset, targetPos, pow)
    end)
    if fired then
        _yuriThrowDiag.lastArgs = 4
        return
    end

    fired = S.tryFire('league-head-4', function()
        remote:FireServer(arg, fromHead, targetPos, pow)
    end)
    if fired then
        _yuriThrowDiag.lastArgs = 4
        return
    end

    pcall(function()
        local rem = replicatedStorage:FindFirstChild('Remotes')
        if rem and rem:FindFirstChild('CharacterSoundEvent') then
            rem.CharacterSoundEvent:FireServer('Game', 'Throw')
            _yuriThrowDiag.lastMode = 'sound-fallback'
        end
    end)
end


pcall(function()
    S.hookFootball = function(tool)
        if not tool then return end
        tool.Activated:Connect(function()
            if not S.enableQbAimbot or not S.enableQbAimbot.Value then return end
            if S.qbaAlwaysControl and S.qbaAlwaysControl.Value == false then return end
            pcall(performThrow)
        end)
    end
    S.onChar = function(char)
        if not char then return end
        char.ChildAdded:Connect(function(ch)
            if ch.Name == 'Football' or ch:IsA('Tool') then
                task.defer(hookFootball, ch)
            end
        end)
        local fb = char:FindFirstChild('Football') or char:FindFirstChildOfClass('Tool')
        if fb then S.hookFootball(fb) end
    end
    if lp.Character then S.onChar(lp.Character) end
    lp.CharacterAdded:Connect(function(c) S.onChar(c) end)
end)

S.findRoute = function(character)
    if not character then return 'stationary', Vector3.zero end
    local isPlayer = players:GetPlayerFromCharacter(character)
    local humanoid = character:FindFirstChild('Humanoid')
    local targetHRP = character:FindFirstChild('HumanoidRootPart')
    local qbChar = lp.Character
    local qbHRP = qbChar and qbChar:FindFirstChild('HumanoidRootPart')
    
    if not humanoid or not targetHRP or not qbHRP then 
        return 'stationary', Vector3.zero 
    end
    
    local moveDirection = Vector3.zero
    if isPlayer then
        moveDirection = humanoid.MoveDirection
    else
        local wtpDiff = humanoid.WalkToPoint - targetHRP.Position
        moveDirection = wtpDiff.Magnitude > 0.01 and wtpDiff.Unit or Vector3.zero
    end
    
    local toWR = targetHRP.Position - qbHRP.Position
    local distance = tonumber(toWR.Magnitude) or 0

    local toWRDir = Vector3.new(toWR.X, 0, toWR.Z)
    if toWRDir.Magnitude > 0.01 then
        toWRDir = toWRDir.Unit
    else
        toWRDir = Vector3.new(0, 0, 1)
    end

    local mdFlat = Vector3.new(moveDirection.X, 0, moveDirection.Z)
    if mdFlat.Magnitude < 0.01 then
        return 'stationary', moveDirection
    end
    mdFlat = mdFlat.Unit

    local dot = tonumber(mdFlat:Dot(toWRDir)) or 0

    if dot > 0.75 then
        return 'go/fade', moveDirection
    elseif dot >= 0.25 and dot <= 0.75 then
        if distance <= 120 then return 'slant', moveDirection
        elseif distance <= 160 then return 'seam', moveDirection
        else return 'post/corner', moveDirection end
    elseif dot > -0.25 and dot < 0.25 then
        if distance <= 60 then return 'drag', moveDirection
        elseif distance <= 130 then return 'in/out', moveDirection
        else return 'flat', moveDirection end
    else
        if distance <= 50 then return 'hitch', moveDirection
        else return 'curl/comeback', moveDirection end
    end
end

S.isWROpen = function(wrChar)
    if not wrChar then return false end
    local hrp = wrChar:FindFirstChild('HumanoidRootPart')
    if not hrp then return false end

    local isCovered = false
    local _, moveDir = findRoute(wrChar)
    
    local teamCount = 0
    pcall(function() teamCount = tonumber(#game:GetService('Teams'):GetTeams()) or 0 end)
    
    local checkDB = function(dbHRP)
        local toDB = dbHRP.Position - hrp.Position
        local dist = tonumber(toDB.Magnitude) or 0
        if dist < 5 then
            local routeDirXZ = Vector3.new(moveDir.X, 0, moveDir.Z)
            if (tonumber(routeDirXZ.Magnitude) or 0) > 0.01 then
                routeDirXZ = routeDirXZ.Unit
                local dot = tonumber(toDB.Unit:Dot(routeDirXZ)) or 0
                if dot > -0.7 then 
                    return true
                end
            else
                return true
            end
        end
        return false
    end

    local checkPR = function(dbHRP)
        local qbChar = lp.Character
        if not qbChar then return false end
        local qbHRP = qbChar:FindFirstChild('HumanoidRootPart')
        if not qbHRP then return false end
        
        local toPR = dbHRP.Position - qbHRP.Position
        local toWR = hrp.Position - qbHRP.Position
        local wrDist = tonumber(toWR.Magnitude) or 0
        local wrDir = toWR.Unit
        
        local proj = tonumber(toPR:Dot(wrDir)) or 0
        if proj > 2 and proj < (wrDist * 0.6) then
            local distToLine = tonumber((toPR - (wrDir * proj)).Magnitude) or 0
            if distToLine < 5.5 then
                return true
            end
        end
        return false
    end

    local plrs = players:GetPlayers()
    for i = 1, #plrs do
        local plr = plrs[i]
        if plr ~= lp and plr.Character then
            local isEnemy = true
            if teamCount > 1 and lp.Team ~= nil and plr.Team ~= nil and lp.Team == plr.Team then
                isEnemy = false
            end
            if isEnemy then
                local dbHRP = plr.Character:FindFirstChild('HumanoidRootPart')
                if dbHRP and (checkDB(dbHRP) or checkPR(dbHRP)) then
                    isCovered = true
                    break
                end
            end
        end
    end

    if not isCovered then
        local bots = getActiveBots()
        for i = 1, #bots do
            local bot = bots[i]
            if bot ~= wrChar then
                local dbHRP = bot:FindFirstChild('HumanoidRootPart')
                if dbHRP and (checkDB(dbHRP) or checkPR(dbHRP)) then
                    isCovered = true
                    break
                end
            end
        end
    end

    return not isCovered
end

S.getTarget = function()
    if isThrowing and target then return target end
    
    if targetLocked and lockedTarget and lockedTarget:FindFirstChild('HumanoidRootPart') then
        return lockedTarget
    elseif targetLocked then
        targetLocked = false
        lockedTarget = nil
    end

    local potentialTargets = {}
    local teamCount = 0
    pcall(function() teamCount = tonumber(#game:GetService('Teams'):GetTeams()) or 0 end)

    local plrs = players:GetPlayers()
    for i = 1, #plrs do
        local plr = plrs[i]
        if plr ~= lp and plr.Character and plr.Character:FindFirstChild('HumanoidRootPart') then
            local isTeammate = true
            if teamCount > 1 and lp.Team ~= nil and plr.Team ~= nil and lp.Team ~= plr.Team then
                isTeammate = false
            end
            
            if isTeammate then
                local eHum = plr.Character:FindFirstChildOfClass('Humanoid')
                if not eHum or not eHum.Sit then
                    table.insert(potentialTargets, plr.Character)
                end
            end
        end
    end

    local bots = getActiveBots()
    for i = 1, #bots do
        local bot = bots[i]
        if bot:FindFirstChild('HumanoidRootPart') then
            local eHum = bot:FindFirstChildOfClass('Humanoid')
            if not eHum or not eHum.Sit then
                table.insert(potentialTargets, bot)
            end
        end
    end

    if #potentialTargets == 0 then return nil end

    if S.smartFitLock and S.smartFitLock.Value and lockedTarget then
        local still = false
        for i = 1, #potentialTargets do
            if potentialTargets[i] == lockedTarget then still = true break end
        end
        if still and lockedTarget.Character and lockedTarget.Character:FindFirstChild('HumanoidRootPart') then
            return lockedTarget
        end
    end

    if S.autoChooseWr.Value then
        local bestAutoTarget = nil
        local bestScore = -math.huge
        local qbHRP = lp.Character and lp.Character:FindFirstChild('HumanoidRootPart')
        local qbPos = qbHRP and qbHRP.Position or Vector3.zero

        for i = 1, #potentialTargets do
            local char = potentialTargets[i]
            local hrp = char:FindFirstChild('HumanoidRootPart')
            if hrp then
                local _, onScreen = camera:WorldToViewportPoint(hrp.Position)
                if onScreen and isWROpen(char) then
                    local dist = tonumber((hrp.Position - qbPos).Magnitude) or 0
                    -- nearest DB separation
                    local nearestDB, dbCount = 40, 0
                    for _, pl in ipairs(Players:GetPlayers()) do
                        if pl ~= lp and pl.Character then
                            local sameTeam = (lp.Team and pl.Team and lp.Team == pl.Team)
                            if not sameTeam then
                                local dhrp = pl.Character:FindFirstChild('HumanoidRootPart')
                                if dhrp then
                                    local d = (dhrp.Position - hrp.Position).Magnitude
                                    if d < nearestDB then nearestDB = d end
                                    if d < 14 then dbCount = dbCount + 1 end
                                end
                            end
                        end
                    end
                    local score
                    if S.smartFit and S.smartFit.Value then
                        score = nearestDB * 2.8 + math.min(dist, 55) * 0.10 + (wrPos and wrPos.Y or 0) * 0.05
                        if nearestDB < 3.5 then score = score - 28
                        elseif nearestDB < 6 then score = score - 12 end
                        -- real-time sideline / OOB geometry
                        local zx = math.abs(hrp.Position.X)
                        local zz = math.abs(hrp.Position.Z)
                        if zx > 55 or zz > 160 then
                            score = score - 30
                        elseif zx > 48 or zz > 145 then
                            score = score - 14
                        end
                        local v = hrp.AssemblyLinearVelocity
                        if zx > 40 and math.sign(v.X) == math.sign(hrp.Position.X) then
                            score = score - 8
                        end
                    else
                        score = 100 - dist
                    end
                    if score > bestScore then
                        bestScore = score
                        bestAutoTarget = char
                        lastCoverageDB = nearestDB
                    end
                end
            end
        end
        
        if bestAutoTarget then
            return bestAutoTarget
        end
    end

    local mousePos2D = UserInputService:GetMouseLocation()
    local bestManualTarget = nil
    local bestMouseDist = math.huge

    for i = 1, #potentialTargets do
        local char = potentialTargets[i]
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if hrp then
            local screenPos, onScreen = camera:WorldToViewportPoint(hrp.Position)
            if onScreen then
                local dist = tonumber((Vector2.new(screenPos.X, screenPos.Y) - mousePos2D).Magnitude) or 0
                if dist < bestMouseDist then
                    bestMouseDist = dist
                    bestManualTarget = char
                end
            end
        end
    end

    return bestManualTarget
end

S.calculateRouteDirection = function(targetChar)
    if not targetChar then return 'Bullet' end
    local targetHRP = targetChar:FindFirstChild('HumanoidRootPart')
    if not targetHRP then return 'Bullet' end
    
    local lpChar = lp.Character
    local lpHRP = lpChar and lpChar:FindFirstChild('HumanoidRootPart')
    if not lpHRP then return 'Bullet' end

    local route, moveDir = findRoute(targetChar)
    local dist = tonumber((targetHRP.Position - lpHRP.Position).Magnitude) or 0
    local speed = Vector3.new(targetHRP.AssemblyLinearVelocity.X, 0, targetHRP.AssemblyLinearVelocity.Z).Magnitude

    if route == 'stationary' or speed < 2.5 then
        if dist < 55 then return 'Bullet' end
        return 'Mag'
    end

    if dist < 35 then return 'Bullet' end
    
    local dbDistance = math.huge
    local teamCount = 0
    pcall(function() teamCount = tonumber(#game:GetService('Teams'):GetTeams()) or 0 end)

    local plrs = players:GetPlayers()
    for i = 1, #plrs do
        local plr = plrs[i]
        if plr ~= lp and plr.Character then
            local eHRP = plr.Character:FindFirstChild('HumanoidRootPart')
            if eHRP and eHRP ~= targetHRP then
                local isEnemy = true
                if teamCount > 1 and lp.Team ~= nil and plr.Team ~= nil and lp.Team == plr.Team then
                    isEnemy = false
                end
                if isEnemy then
                    local d = tonumber((eHRP.Position - targetHRP.Position).Magnitude) or 0
                    if d < dbDistance then dbDistance = d end
                end
            end
        end
    end

    local bots = getActiveBots()
    for i = 1, #bots do
        local bot = bots[i]
        local bHRP = bot:FindFirstChild('HumanoidRootPart')
        if bHRP and bHRP ~= targetHRP then
            local d = tonumber((bHRP.Position - targetHRP.Position).Magnitude) or 0
            if d < dbDistance then dbDistance = d end
        end
    end

    local within = function(tbl, val)
        for i = 1, #tbl do
            if tbl[i] == val then return true end
        end
        return false
    end

    local forwardRoutes = {'go/fade', 'post/corner', 'seam', 'curl/comeback'}
    local sidewayRoutes = {'in/out', 'flat', 'wheel'}
    
    if route == 'slant' or route == 'hitch' or route == 'drag' or route == 'in/out' or route == 'flat' then
        return 'Bullet'
    elseif within(forwardRoutes, route) then
        if dbDistance > 6 then
            if dist > 45 then return 'Dime' end
            return 'Jump'
        elseif dbDistance > 2.5 then return 'Dive' end
        return 'Mag'
    elseif within(sidewayRoutes, route) then
        if dbDistance > 4 then return 'Dime' end
        return 'Jump'
    end
    return 'Bullet'
end

S.getModeLead = function(modeName)
    -- mode leads
    local base = 8.6
    if modeName == 'Dime' then base = (S.leadDimeSlider and S.leadDimeSlider.Value) or leadDime
    elseif modeName == 'Mag' then base = (S.leadMagSlider and S.leadMagSlider.Value) or leadMag
    elseif modeName == 'Dive' then base = (S.leadDiveSlider and S.leadDiveSlider.Value) or leadDive
    elseif modeName == 'Jump' then base = (S.leadJumpSlider and S.leadJumpSlider.Value) or leadJump
    elseif modeName == 'Bullet' then base = (S.leadBulletSlider and S.leadBulletSlider.Value) or leadBullet
    end
    leadDime = tonumber(base) or leadDime
    if modeName == 'Dime' then leadDime = tonumber(base) or leadDime end
    if modeName == 'Mag' then leadMag = tonumber(base) or leadMag end
    if modeName == 'Dive' then leadDive = tonumber(base) or leadDive end
    if modeName == 'Jump' then leadJump = tonumber(base) or leadJump end
    if modeName == 'Bullet' then leadBullet = tonumber(base) or leadBullet end
    local m = math.clamp(tonumber(S.leadMultiplier and S.leadMultiplier.Value) or 1, 0.5, 1.25)
    local extra = 0
    if S.pingCompensation and S.pingCompensation.Value then
        pcall(function()
            local st = game:GetService('Stats')
            local n = st.Network.ServerStatsItem['Data Ping']:GetValue()
            extra = math.clamp((tonumber(n) or 50) / 1000, 0.02, 0.25) * 6
        end)
    end
    -- cap lead
    return math.clamp(base * m + extra, 1.5, 14) -- cap
end

S.getModeYLead = function(modeName)
    if modeName == 'Dime' then
        return tonumber(S.yLeadDimeSlider and S.yLeadDimeSlider.Value) or yLeadDime
    elseif modeName == 'Mag' then return yLeadMag
    elseif modeName == 'Dive' then return yLeadDive
    elseif modeName == 'Jump' then return yLeadJump
    elseif modeName == 'Bullet' then
        return tonumber(S.yLeadBulletSlider and S.yLeadBulletSlider.Value) or yLeadBullet
    end
    return 0
end

S.getPing = function()
    local networkPing = 0
    pcall(function() networkPing = tonumber(lp:GetNetworkPing()) or 0 end)
    local dataPing = 0
    pcall(function() dataPing = (tonumber(stats.Network.ServerStatsItem['Data Ping']:GetValue()) or 0) / 1000 end)
    if dataPing == 0 then dataPing = networkPing end
    return networkPing + dataPing
end


S.sanitizeLeadPos = function(leadPos, targetChar, origin)
    if not leadPos then return leadPos end
    local hrp = targetChar and targetChar:FindFirstChild('HumanoidRootPart')
    local hum = targetChar and targetChar:FindFirstChildOfClass('Humanoid')
    if hrp then
        local vel = hrp.AssemblyLinearVelocity or Vector3.zero
        local speed = Vector3.new(vel.X, 0, vel.Z).Magnitude
        local flat = Vector3.new(leadPos.X - origin.X, 0, leadPos.Z - origin.Z)
        if flat.Magnitude > 55 then
            leadPos = hrp.Position + Vector3.new(vel.X, 0, vel.Z) * 0.25
        end
        if hum then
            local st = hum:GetState()
            if st == Enum.HumanoidStateType.Freefall or st == Enum.HumanoidStateType.Physics or st == Enum.HumanoidStateType.Ragdoll then
                leadPos = hrp.Position + Vector3.new(vel.X, math.clamp(vel.Y, -10, 20), vel.Z) * 0.4
            end
        end
        -- clamp lead Y relative to HRP
        leadPos = Vector3.new(leadPos.X, math.clamp(leadPos.Y, hrp.Position.Y - 5, hrp.Position.Y + 18), leadPos.Z)
        local maxLead = 28
        if (S.highPowerOnly and S.highPowerOnly.Value) or (S.always95Power and S.always95Power.Value) then
            maxLead = 22
        end
        local off = Vector3.new(leadPos.X - hrp.Position.X, 0, leadPos.Z - hrp.Position.Z)
        if off.Magnitude > maxLead then
            off = S.yuriSafeUnit(off) * maxLead
            leadPos = Vector3.new(hrp.Position.X + off.X, leadPos.Y, hrp.Position.Z + off.Z)
        end
    end
    if yuriClampInBounds then
        leadPos = yuriClampInBounds(leadPos, 6)
    end
    if not leadPos or leadPos.X ~= leadPos.X or leadPos.Z ~= leadPos.Z then
        if hrp then return hrp.Position end
        return origin or Vector3.zero
    end
    return leadPos
end

S.solveKinematics = function(origin, targetPos, gravityMag)
    local g = tonumber(gravityMag) or 28
    local displacement = targetPos - origin
    local x = tonumber(Vector3.new(displacement.X, 0, displacement.Z).Magnitude) or 0
    local y = tonumber(displacement.Y) or 0
    
    local inner = (x^2) + (y^2)
    local root = tonumber(math.sqrt(math.max(inner, 0))) or 0
    
    local baseAngleRad = math.rad(45)
    if x > 0.01 then
        local atanRes = tonumber(math.atan((y + root) / x)) or baseAngleRad
        if atanRes and atanRes == atanRes then
            baseAngleRad = atanRes
        end
    end
    
    local angleRad = tonumber(math.clamp(baseAngleRad * 0.85, math.rad(-15), math.rad(65))) or 0
    
    local cosA = tonumber(math.cos(angleRad)) or 1
    local tanA = tonumber(math.tan(angleRad)) or 0
    
    local v0 = 95
    local denom = 2 * (cosA^2) * (x * tanA - y)
    
    if denom > 0.001 then
        local num = g * (x^2)
        local res = tonumber(math.sqrt(num / denom)) or v0
        if res and res == res and res ~= math.huge then
            v0 = res
        end
    end
    
    local angleDeg = tonumber(math.deg(angleRad)) or 45
    return v0, angleDeg
end

S.autoAim = function(targetHRP)
    local head = lp.Character:FindFirstChild('Head')
    local origin = head and head.Position or lp.Character.HumanoidRootPart.Position
    
    local targetChar = targetHRP.Parent
    local targetHeadObj = targetChar and targetChar:FindFirstChild('Head')
    local targetHead = targetHeadObj and targetHeadObj.Position or targetHRP.Position + Vector3.new(0, 1.5, 0)
    
    local moveDir = Vector3.zero
    local targetHum = targetChar and targetChar:FindFirstChildOfClass('Humanoid')
    if targetHum then
        local isBot = targetChar:FindFirstAncestor('npcwr') ~= nil
        if isBot then
            local wtpDiff = targetHum.WalkToPoint - targetHRP.Position
            local dir = Vector3.new(wtpDiff.X, 0, wtpDiff.Z)
            moveDir = dir.Magnitude > 0.1 and dir.Unit or Vector3.zero
        else
            local md = targetHum.MoveDirection
            local flatMd = Vector3.new(md.X, 0, md.Z)
            moveDir = flatMd.Magnitude > 0.01 and flatMd.Unit or Vector3.zero
        end
    end
    
    local ping = tonumber(getPing()) or 0
    local speed = 20
    
    local modeName = ModeOrder[modeIndex]
    if S.lockPassMode and S.lockPassMode.Value then
        modeName = tostring(S.forcedPassMode and S.forcedPassMode.Value or 'Bullet')
        if modeName == 'Angle' then modeName = 'Dime' end
    elseif S.forcedPassMode and (not S.autoSelectThrowMode or not S.autoSelectThrowMode.Value) then
        local forced = tostring(S.forcedPassMode.Value or '')
        if forced ~= '' and forced ~= 'nil' then
            modeName = forced
            if modeName == 'Angle' then modeName = 'Dime' end
        end
    end
    local isChestPass = (modeName == 'Bullet' or target and (findRoute(target) == 'slant' or findRoute(target) == 'drag' or findRoute(target) == 'in/out' or findRoute(target) == 'flat' or findRoute(target) == 'hitch' or findRoute(target) == 'curl/comeback'))
    local routeStr = target and findRoute(target) or 'go/fade'
    
    local activePower = tonumber(power) or 60
    if modeName == 'Bullet' or ((S.autoPower and S.autoPower.Value) and isChestPass) or (S.highPowerOnly and S.highPowerOnly.Value) then
        activePower = 95
    end
    
    local lDivisor = 60
    if activePower > 75 then
        lDivisor = 60 + ((activePower - 75) * 1.5)
    end
    
    local distToTarget = tonumber((targetHRP.Position - origin).Magnitude) or 0
    local estFlightTime = distToTarget / (tonumber(lDivisor) or 60)
    
    local currentHVel = activePower * (tonumber(math.cos(math.rad(tonumber(angle) or 45))) or 1)
    if currentHVel < 30 then currentHVel = 55 end
    
    local estHVel = (modeName == 'Bullet' or isChestPass) and 90 or currentHVel
    
    local baseModeLead = tonumber(getModeLead(modeName)) or 8.6
    local leadScale = 1.0
    if modeName == 'Bullet' then
        leadScale = 0.92
        if S.bulletPerformanceMode and S.bulletPerformanceMode.Value then
            baseModeLead = math.min(baseModeLead, 4.5)
            leadScale = 0.85
        end
    elseif modeName == 'Mag' then leadScale = 1.05
    elseif modeName == 'Dime' then leadScale = 1.08
    elseif modeName == 'Dive' or modeName == 'Jump' then leadScale = 1.06
    end
    if (S.highPowerOnly and S.highPowerOnly.Value) or (S.always95Power and S.always95Power.Value) or (S.perfectThrow and S.perfectThrow.Value) then
        leadScale = leadScale * 0.72
    end
    local modeLeadScale = math.clamp(baseModeLead * leadScale, 1.5, 14)
    local selectedModeYLead = tonumber(getModeYLead(modeName)) or 0
    
    local routeMultipliers = {
        ['slant'] = 0.45,
        ['drag'] = 0.6,
        ['in/out'] = 0.65,
        ['flat'] = 0.65,
        ['wheel'] = 0.9,
        ['go/fade'] = 1.0,
        ['post/corner'] = 0.85,
        ['seam'] = 0.85,
        ['hitch'] = 0.1,
        ['curl/comeback'] = 0.1,
        ['stationary'] = 0.0
    }
    local rMult = tonumber(routeMultipliers[routeStr]) or 1.0
    
    local dirUnit = moveDir.Magnitude > 0.01 and moveDir.Unit or Vector3.zero
    
    local targetBase = (isChestPass or modeName == 'Bullet') and targetHRP.Position or targetHead
    
    local standingStill = (routeStr == 'stationary')
    
    if standingStill then
        leadPos = targetHead
    else
        leadPos = targetBase + (moveDir * speed * estFlightTime * rMult) + (moveDir * speed * ping * rMult) + (dirUnit * modeLeadScale * rMult)
        leadPos = leadPos + (dirUnit * (tonumber(S.throwLeadOffset.Value) or 0))
        
        if isChestPass or modeName == 'Bullet' then
            local yBoost = (speed and speed < 3) and 1.8 or 1.15
            leadPos = Vector3.new(leadPos.X, targetHead.Y + yBoost, leadPos.Z)
            selectedModeYLead = yBoost
        end
        
        leadPos = leadPos + Vector3.new(0, selectedModeYLead, 0)
        leadPos = leadPos + Vector3.new(0, tonumber(S.throwHeightOffset.Value) or 0, 0)
        
        if routeStr == 'curl/comeback' or routeStr == 'hitch' then
            leadPos = leadPos + Vector3.new(0, -5, 0)
        end
    end
    
    local forceAutoAngle = (modeName == 'Bullet' or isChestPass or (tonumber(power) or 60) == 95 or S.highPowerOnly.Value)
    if not S.autoAngle.Value and not forceAutoAngle then
        leadPos = leadPos + Vector3.new(0, tonumber(customHeight.Value) or 0, 0)
    end
    
    if S.antiDB.Value then
        local pushVec = Vector3.zero
        local plrs = players:GetPlayers()
        local teamCount = 0
        pcall(function() teamCount = tonumber(#game:GetService('Teams'):GetTeams()) or 0 end)

        for i = 1, #plrs do
            local plr = plrs[i]
            if plr ~= lp and plr.Character then
                local isEnemy = true
                if teamCount > 1 and lp.Team ~= nil and plr.Team ~= nil and lp.Team == plr.Team then
                    isEnemy = false
                end
                if isEnemy then
                    local eHRP = plr.Character:FindFirstChild('HumanoidRootPart')
                    if eHRP then
                        local dist = tonumber(Vector3.new(eHRP.Position.X - leadPos.X, 0, eHRP.Position.Z - leadPos.Z).Magnitude) or 0
                        if dist < (tonumber(S.antiDBThreshold.Value) or 15) then
                            local away = (leadPos - eHRP.Position)
                            away = Vector3.new(away.X, 0, away.Z)
                            if away.Magnitude > 0 then
                                pushVec = pushVec + (away.Unit * ((tonumber(S.antiDBThreshold.Value) or 15) - dist))
                            end
                        end
                    end
                end
            end
        end
        leadPos = pushVec + leadPos
    end

    local fPos = Vector3.zero
    local field = workspace:FindFirstChild('Models')
    if field then field = field:FindFirstChild('Field') end
    if field then field = field:FindFirstChild('Ground') end
    if field then fPos = field.Position end

    if S.antiOOB.Value and fPos ~= Vector3.zero then
        local margin = (tonumber(S.antiOOBThreshold.Value) or 5) + ((S.safetyMargin and tonumber(S.safetyMargin.Value)) or 0) + ((S.boundsTolerance and tonumber(S.boundsTolerance.Value)) or 0)
        local halfWidth = 75 - margin
        local halfLength = 175 - margin
        leadPos = Vector3.new(
            math.clamp(leadPos.X, fPos.X - halfWidth, fPos.X + halfWidth),
            leadPos.Y,
            math.clamp(leadPos.Z, fPos.Z - halfLength, fPos.Z + halfLength)
        )
    end
    
    -- reach / height / fade bias
    do
        local up = (S.catchHeightLead and tonumber(S.catchHeightLead.Value)) or 0
        local wrH = (S.wrHorizReach and tonumber(S.wrHorizReach.Value)) or 0
        local wrV = (S.wrVertReach and tonumber(S.wrVertReach.Value)) or 0
        leadPos = leadPos + Vector3.new(0, up + wrV * 0.35, 0)
        if target and target.Character then
            local thrp = target.Character:FindFirstChild('HumanoidRootPart')
            local thum = target.Character:FindFirstChildOfClass('Humanoid')
            if thrp and thum then
                local md = thum.MoveDirection
                if md.Magnitude > 0.1 then
                    local fade = (S.fadeLead and tonumber(S.fadeLead.Value)) or 0
                    local wrR = (S.wrReaction and tonumber(S.wrReaction.Value)) or 0
                    leadPos = leadPos + md.Unit * (wrH * 0.5 + fade * 0.25 + thum.WalkSpeed * wrR * 0.15)
                end
            end
        end
        if not (S.ignoreDefenders and S.ignoreDefenders.Value) then
            local dbH = (S.dbHorizReach and tonumber(S.dbHorizReach.Value)) or 0
            local dbR = (S.dbReaction and tonumber(S.dbReaction.Value)) or 0
            if dbH > 0 and target and target.Character then
                local thrp = target.Character:FindFirstChild('HumanoidRootPart')
                if thrp then
                    for _, plr in ipairs(players:GetPlayers()) do
                        if plr ~= player and plr ~= target and plr.Character then
                            if player.Team and plr.Team and plr.Team == player.Team then continue end
                            local ehrp = plr.Character:FindFirstChild('HumanoidRootPart')
                            if ehrp and (ehrp.Position - thrp.Position).Magnitude < 12 + dbH then
                                local away = (thrp.Position - ehrp.Position)
                                away = Vector3.new(away.X, 0, away.Z)
                                if away.Magnitude > 0.1 then
                                    leadPos = leadPos + away.Unit * (dbH * 0.35 + dbR * 2)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    targetLeadPos = S.sanitizeLeadPos(leadPos, target and target.Character, origin)
    leadPos = targetLeadPos
    
    local gMag = 28 
    local calcPower, calcAngle = solveKinematics(origin, leadPos, gMag)
    calcPower = tonumber(calcPower) or 95
    calcAngle = tonumber(calcAngle) or 45
    
    if standingStill and modeName ~= 'Bullet' and not (S.highPowerOnly and S.highPowerOnly.Value) then
        local dynamicThreshold = tonumber(math.clamp(4 + (distToTarget * 0.08), 5, 14)) or 10
        if calcAngle > dynamicThreshold then
            local displacement = leadPos - origin
            local x = tonumber(Vector3.new(displacement.X, 0, displacement.Z).Magnitude) or 0
            local y = tonumber(displacement.Y) or 0
            local aRad = tonumber(math.rad(dynamicThreshold)) or 0.1
            local denom = 2 * (math.cos(aRad)^2) * (x * math.tan(aRad) - y)
            
            if denom > 0.001 then
                local newPwr = tonumber(math.sqrt((gMag * x^2) / denom)) or calcPower
                if newPwr == newPwr and newPwr ~= math.huge then
                    calcAngle = dynamicThreshold
                    calcPower = newPwr
                end
            end
        end
    end
    
    if S.highPowerOnly and S.highPowerOnly.Value then
        power = 95
        local displacement = leadPos - origin
        local x = tonumber(Vector3.new(displacement.X, 0, displacement.Z).Magnitude) or 0
        local y = tonumber(displacement.Y) or 0
        
        local v2 = 95^2
        local v4 = 95^4
        local gx = gMag * x
        local discriminant = v4 - gMag * (gMag * x^2 + 2 * y * v2)
        
        if discriminant >= 0 then
            angle = tonumber(math.clamp(math.deg(math.atan((v2 - math.sqrt(discriminant)) / gx)) * 0.94, -15, 85)) or 45
        else
            angle = 45
        end
    elseif modeName == 'Bullet' or ((S.autoPower and S.autoPower.Value) and isChestPass) then
        power = 95
        local displacement = leadPos - origin
        local h = tonumber(Vector3.new(displacement.X, 0, displacement.Z).Magnitude) or 0
        local v = tonumber(displacement.Y) or 0
        local t_est = h / 95
        local drop = 0.5 * 28 * t_est * t_est
        angle = tonumber(math.clamp(math.deg(math.atan2(v + drop, h)), -15, 45)) or 15
    else
        if S.autoPower.Value then
            power = tonumber(math.clamp(calcPower, 0, 95)) or 60
        end
        if S.autoAngle.Value then
            angle = tonumber(math.clamp(calcAngle, -15, 90)) or 45
        end
    end
    
    if not S.autoAngle.Value and not forceAutoAngle then
        angle = tonumber(math.clamp(calcAngle, -15, 90)) or 45
    end
    
    local safePower = tonumber(power) or 60
    local safeAngle = tonumber(angle) or 45
    local angleRad = tonumber(math.rad(safeAngle)) or 0
    
    local hDirRaw = Vector3.new(leadPos.X - origin.X, 0, leadPos.Z - origin.Z)
    local hDir = hDirRaw.Magnitude > 0.01 and hDirRaw.Unit or head.CFrame.LookVector
    local dirVelocity = (hDir * (tonumber(math.cos(angleRad)) or 1) + Vector3.new(0, tonumber(math.sin(angleRad)) or 0, 0)) * safePower
    
    direction = dirVelocity.Unit * safePower
    
    local hVel = safePower * (tonumber(math.cos(angleRad)) or 1)
    if hVel > 0.1 then
        local xDist = tonumber(Vector3.new(leadPos.X - origin.X, 0, leadPos.Z - origin.Z).Magnitude) or 0
        airtime = xDist / hVel
    else
        airtime = 0
    end
    
    return safeAngle
end

S.beamProjectile = function(g, v0, x0, t1)
    local c = 0.5 * 0.5 * 0.5
    local safeT1 = tonumber(t1) or 0.1
    local p3 = 0.5 * g * safeT1 * safeT1 + v0 * safeT1 + x0
    local p2 = p3 - (g * safeT1 * safeT1 + v0 * safeT1) / 3
    local p1 = (c * g * safeT1 * safeT1 + 0.5 * v0 * safeT1 + x0 - c * (x0 + p3)) / (3 * c) - p2

    local curve0 = tonumber((p1 - x0).Magnitude) or 0
    local curve1 = tonumber((p2 - p3).Magnitude) or 0

    local b = (x0 - p3).Unit
    local r1 = (p1 - x0).Unit
    local u1 = r1:Cross(b).Unit
    local r2 = (p2 - p3).Unit
    local u2 = r2:Cross(b).Unit
    b = u1:Cross(r1).Unit

    local cf1 = CFrame.new(
        x0.X, x0.Y, x0.Z,
        r1.X, u1.X, b.X,
        r1.Y, u1.Y, b.Y,
        r1.Z, u1.Z, b.Z
    )

    local cf2 = CFrame.new(
        p3.X, p3.Y, p3.Z,
        r2.X, u2.X, b.X,
        r2.Y, u2.Y, b.Y,
        r2.Z, u2.Z, b.Z
    )

    return curve0, -curve1, cf1, cf2
end

UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    local char = lp.Character
    if not char or not char:FindFirstChild('Football') then return end
    
    if input.KeyCode == S.throwBallAwayKeybind.Value then
        local fPos = Vector3.zero
        local field = workspace:FindFirstChild('Models')
        if field then field = field:FindFirstChild('Field') end
        if field then field = field:FindFirstChild('Ground') end
        if field then fPos = field.Position end
        
        local side = math.random(1, 2) == 1 and -1 or 1
        local throwTarget = fPos + Vector3.new(side * 120, 0, math.random(-100, 100))
        
        local head = char:FindFirstChild('Head')
        local origin = head and head.Position or char.HumanoidRootPart.Position
        
        isThrowingAway = true
        power = 95
        angle = 25
        
        local angleRad = tonumber(math.rad(angle)) or 0
        local hDir = Vector3.new(throwTarget.X - origin.X, 0, throwTarget.Z - origin.Z).Unit
        local dirVelocity = (hDir * (tonumber(math.cos(angleRad)) or 1) + Vector3.new(0, tonumber(math.sin(angleRad)) or 0, 0)) * 95
        direction = dirVelocity.Unit * 95
        
        local hVel = 95 * (tonumber(math.cos(angleRad)) or 1)
        airtime = hVel > 0.1 and ((tonumber(Vector3.new(throwTarget.X - origin.X, 0, throwTarget.Z - origin.Z).Magnitude) or 0) / hVel) or 1
        
        local hum = char:FindFirstChildOfClass('Humanoid')
        local throwAnim = replicatedStorage:FindFirstChild('Animations') and replicatedStorage.Animations:FindFirstChild('Throw')
        if hum and throwAnim then
            local animator = hum:FindFirstChild('Animator')
            if animator then
                local track = animator:LoadAnimation(throwAnim)
                track:Play()
            end
        end
        return
    end

    if input.KeyCode == S.increaseAngleKeybind.Value then
        customHeight.Value = (tonumber(customHeight.Value) or 0) + 5
    elseif input.KeyCode == S.decreaseAngleKeybind.Value then
        customHeight.Value = (tonumber(customHeight.Value) or 0) - 5
    end
    
    if not S.autoSelectThrowMode.Value and QBKeybinds[input.KeyCode] then
        local desiredMode = QBKeybinds[input.KeyCode]
        for i = 1, #ModeOrder do
            if ModeOrder[i] == desiredMode then
                modeIndex = i
                break
            end
        end
    end


    -- Toggle QBA on/off (default V)
    do
        local tk = S.qbaToggleKeybind and S.qbaToggleKeybind.Value
        local pressed = false
        pcall(function()
            if typeof(tk) == 'EnumItem' then
                pressed = (input.KeyCode == tk)
            elseif type(tk) == 'string' then
                pressed = (input.KeyCode.Name == tk)
            end
        end)
        if pressed and S.enableQbAimbot then
            local on = not S.enableQbAimbot.Value
            pcall(function()
                if S.enableQbAimbot.Set then S.enableQbAimbot:Set(on) else S.enableQbAimbot.Value = on end
            end)
            pcall(function()
                if YuriLib and YuriLib.Notify then
                    YuriLib.Notify('QBA', on and 'ON' or 'OFF', 0.8)
                end
            end)
        end
    end

    local lockKey = S.lockKeybind and S.lockKeybind.Value
    local pressedLock = false
    pcall(function()
        if typeof(lockKey) == 'EnumItem' then
            pressedLock = (input.KeyCode == lockKey)
        elseif type(lockKey) == 'string' then
            pressedLock = (tostring(input.KeyCode) == lockKey or input.KeyCode.Name == lockKey)
        end
    end)
    if pressedLock then
        if not target and not targetLocked then
            -- PC fix: pick closest on-screen teammate if nothing selected
            pcall(function()
                local best, bestD = nil, 1e9
                for _, pl in ipairs(Players:GetPlayers()) do
                    if pl ~= lp and pl.Character and pl.Character:FindFirstChild('HumanoidRootPart') then
                        local mate = true
                        if lp.Team and pl.Team and lp.Team ~= pl.Team then mate = false end
                        if mate then
                            local d = (pl.Character.HumanoidRootPart.Position - (lp.Character and lp.Character:FindFirstChild('HumanoidRootPart') and lp.Character.HumanoidRootPart.Position or Vector3.zero)).Magnitude
                            if d < bestD then bestD, best = d, pl.Character end
                        end
                    end
                end
                if best then target = best end
            end)
        end
        if target or targetLocked then
            targetLocked = not targetLocked
            if targetLocked then
                lockedTarget = target
                if LockToggleBtn then LockToggleBtn.TextColor3 = Color3.fromRGB(255, 50, 50) end
                if LockedLabel then LockedLabel.Visible = true end
            else
                lockedTarget = nil
                if LockToggleBtn then LockToggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255) end
                if LockedLabel then LockedLabel.Visible = false end
            end
        end
    end
end)

S.triggerThrowJump = function()
    if S.autoJumpWhenThrow.Value then
        task.delay(0.05, function()
            local char = lp.Character
            if char then
                local hum = char:FindFirstChildOfClass('Humanoid')
                if hum and hum:GetState() ~= Enum.HumanoidStateType.Jumping then
                    hum:ChangeState(Enum.HumanoidStateType.Jumping)
                end
            end
        end)
    end
end

task.spawn(function()
    local bindAnimation = function(char)
        local humanoid = char:WaitForChild('Humanoid', 5)
        if not humanoid then return end
        local animator = humanoid:WaitForChild('Animator', 5)
        if not animator then return end
        
        animator.AnimationPlayed:Connect(function(track)
            local throwAnim = replicatedStorage:FindFirstChild('Animations') and replicatedStorage.Animations:FindFirstChild('Throw')
            if throwAnim and track.Animation and (track.Animation == throwAnim or track.Animation.AnimationId == throwAnim.AnimationId) then
                track:GetPropertyChangedSignal('IsPlaying'):Connect(function()
                    if track.IsPlaying then
                        if not isThrowing then
                            isThrowing = true
                            triggerThrowJump()
                            task.delay(0.12, function()
                                firedRemote = true
                                performThrow()
                            end)
                        end
                    else
                        isThrowing = false
                        firedRemote = false
                        isThrowingAway = false
                    end
                end)
                
                if track.IsPlaying and not isThrowing then
                    isThrowing = true
                    triggerThrowJump()
                    task.delay(0.12, function()
                        firedRemote = true
                        performThrow()
                    end)
                end
            end
        end)
    end

    if lp.Character then
        bindAnimation(lp.Character)
    end
    lp.CharacterAdded:Connect(function(char)
        bindAnimation(char)
    end)
end)

S.setupSackHandler = function(character)
    character.ChildAdded:Connect(function(v)
        if not S.autoThrowAfterSack.Value then return end
        if not v:IsA('LocalScript') then return end
        if not v.Name:lower():find('tackle') then return end

        task.wait()

        local humanoid = character:FindFirstChildOfClass('Humanoid')
        if not humanoid then return end

        if S.autoChooseWr.Value then
            local openWR = nil
            local bestDist = math.huge
            local mousePos2D = UserInputService:GetMouseLocation()
            
            local teamCount = 0
            pcall(function() teamCount = tonumber(#game:GetService('Teams'):GetTeams()) or 0 end)
            
            local plrs = players:GetPlayers()
            for i = 1, #plrs do
                local plr = plrs[i]
                if plr ~= lp and plr.Character then
                    local isTeammate = true
                    if teamCount > 1 and lp.Team ~= nil and plr.Team ~= nil and lp.Team ~= plr.Team then
                        isTeammate = false
                    end
                    
                    if isTeammate then
                        local eHrp = plr.Character:FindFirstChild('HumanoidRootPart')
                        local eHum = plr.Character:FindFirstChildOfClass('Humanoid')
                        if eHrp and (not eHum or not eHum.Sit) and isWROpen(plr.Character) then
                            local screenPos, onScreen = camera:WorldToViewportPoint(eHrp.Position)
                            if onScreen then
                                local dist = tonumber((Vector2.new(screenPos.X, screenPos.Y) - mousePos2D).Magnitude) or 0
                                if dist < bestDist then
                                    bestDist = dist
                                    openWR = plr.Character
                                end
                            end
                        end
                    end
                end
            end

            if openWR then
                target = openWR
                targetLocked = true
        if S.smartFitLock and S.smartFitLock.Value then lockedTarget = target end
                lockedTarget = openWR
            end
        end

        if target then
            local throwAnim = replicatedStorage:FindFirstChild('Animations') and replicatedStorage.Animations:FindFirstChild('Throw')
            if throwAnim then
                local animator = humanoid:FindFirstChild('Animator')
                if animator then
                    local track = animator:LoadAnimation(throwAnim)
                    track:Play()
                end
            end
        end
    end)
end

if lp.Character then
    setupSackHandler(lp.Character)
end
lp.CharacterAdded:Connect(function(c) S.setupSackHandler(c) end)

S.updateHighlights = function(isActive)
    if not isActive then
        if highlight then highlight:Destroy(); highlight = nil end
        return
    end

    if target then
        if not highlight then
            highlight = Instance.new('Highlight')
        end
        highlight.Adornee = target
        highlight.Parent = target
        highlight.FillTransparency = 1
        highlight.OutlineColor = targetLocked and Color3.new(0, 0, 0) or Color3.fromRGB(255, 255, 255)
        highlight.OutlineTransparency = 0
    elseif highlight then
        highlight:Destroy()
        highlight = nil
    end
end

workspace.ChildAdded:Connect(function(v)
    if not S.enableQbAimbot or not S.enableQbAimbot.Value then return end
    if v:IsA('BasePart') and v.Name == 'Football' then
        task.wait()
        local lpChar = lp.Character
        local lpHead = lpChar and lpChar:FindFirstChild('Head')
        if not lpHead then return end
        
        if v:GetAttribute('LocalAimbotBall') or (v.Position - lpHead.Position).Magnitude < 15 then
            local tAttach0 = Instance.new('Attachment', workspace.Terrain)
            local tAttach1 = Instance.new('Attachment', workspace.Terrain)
            
            local tBeam = Instance.new('Beam')
            tBeam.Attachment0 = tAttach0
            tBeam.Attachment1 = tAttach1
            tBeam.Segments = 7500
            tBeam.Width0 = 1
            tBeam.Width1 = 1
            tBeam.FaceCamera = true
            tBeam.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
            tBeam.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 1),
                NumberSequenceKeypoint.new(0.01, 0),
                NumberSequenceKeypoint.new(1, 0)
            })
            tBeam.Parent = workspace.Terrain
            
            local tPosPart = Instance.new('Part', workspace.Terrain)
            tPosPart.Anchored = true
            tPosPart.CanCollide = false
            tPosPart.CastShadow = false
            tPosPart.Size = Vector3.new(3, 3, 3)
            tPosPart.Shape = Enum.PartType.Ball
            tPosPart.Color = Color3.fromRGB(0, 0, 0)
            
            local safeDirection = direction or Vector3.new(0, 1, 0)
            local safeAirtime = math.max(tonumber(airtime) or 0.1, 0.1)
            local curve0, curve1, cf1, cf2 = beamProjectile(Vector3.new(0, -28, 0), safeDirection, lpHead.Position + (safeDirection.Unit * 5), safeAirtime)
            
            tBeam.CurveSize0 = curve0
            tBeam.CurveSize1 = curve1
            
            tAttach0.WorldCFrame = cf1
            tAttach1.WorldCFrame = cf2
            
            tPosPart.Position = Vector3.new(cf2.X, cf2.Y, cf2.Z)
            
            task.delay(safeAirtime, function()
                tBeam:Destroy()
                tAttach0:Destroy()
                tAttach1:Destroy()
                tPosPart:Destroy()
            end)
        end
    end
end)

-- QBA on Heartbeat (Cons fix: removes RenderStepped lag)
runService.Heartbeat:Connect(function()
    _yuriFrame = (_yuriFrame or 0) + 1
    if (yuriMobile or yuriAndroid) and (_yuriFrame % S.yuriQbaEvery()) ~= 0 then
        return
    end
    if not S.enableQbAimbot or not S.enableQbAimbot.Value then
        updateHUDVisibility(false)
        updateHighlights(false)
        if beam then pcall(function() beam.Enabled = false end) end
        if posPart then posPart.Position = Vector3.new(0, -9999, 0) end
        if attach0 then attach0.WorldPosition = Vector3.new(0, -9999, 0) end
        if attach1 then attach1.WorldPosition = Vector3.new(0, -9999, 0) end
        target = nil
        return
    end

    if not sg or not sg.Parent then return end

    local char = lp.Character
    if not char then return end
    
    local head = char:FindFirstChild('Head')
    local hrp = char:FindFirstChild('HumanoidRootPart')
    if not head or not hrp then return end

    local football = char:FindFirstChild('Football')
    local hasFootball = (football ~= nil)
    
    if hasFootball then
        football:SetAttribute('LocalAimbotBall', true)
        local fHandle = football:FindFirstChild('Handle')
        if fHandle then fHandle:SetAttribute('LocalAimbotBall', true) end
    end
    
    local playerGui = lp:WaitForChild('PlayerGui', 10)
    local ballGui = playerGui and playerGui:FindFirstChild('BallGui')
    
    if S.autoJuke.Value and hasFootball and ballGui then
        local fPos = Vector3.zero
        local field = workspace:FindFirstChild('Models')
        if field then field = field:FindFirstChild('Field') end
        if field then field = field:FindFirstChild('Ground') end
        if field then fPos = field.Position end
        
        local minX = fPos.X - (155 / 2)
        local maxX = fPos.X + (155 / 2)
        local minZ = fPos.Z - (355 / 2)
        local maxZ = fPos.Z + (355 / 2)

        local dodgeVec = Vector3.zero
        local threatCount = 0

        local plrs = players:GetPlayers()
        local teamCount = 0
        pcall(function() teamCount = tonumber(#game:GetService('Teams'):GetTeams()) or 0 end)
        
        for i = 1, #plrs do
            local plr = plrs[i]
            if plr ~= lp and plr.Character then
                local isEnemy = true
                if teamCount > 1 and lp.Team ~= nil and plr.Team ~= nil and lp.Team == plr.Team then
                    isEnemy = false
                end
                
                if isEnemy then
                    local eHrp = plr.Character:FindFirstChild('HumanoidRootPart')
                    if eHrp then
                        local distToMe = tonumber((eHrp.Position - hrp.Position).Magnitude) or 0
                        if distToMe < 45 then
                            local eVel = eHrp.AssemblyLinearVelocity or eHrp.Velocity or Vector3.zero
                            local eSpeed = tonumber(Vector3.new(eVel.X, 0, eVel.Z).Magnitude) or 0
                            local tta = distToMe / math.max(eSpeed, 1)
                            
                            local futureTime = math.min(tta, 1)
                            local eFuture = eHrp.Position + (eVel * futureTime)
                            local myVel = hrp.AssemblyLinearVelocity or hrp.Velocity or Vector3.zero
                            local myFuture = hrp.Position + (myVel * futureTime)
                            
                            local toThreat = eFuture - myFuture
                            local futureDist = tonumber(Vector3.new(toThreat.X, 0, toThreat.Z).Magnitude) or 0
                            
                            if futureDist < 20 or distToMe < 25 then
                                threatCount = threatCount + 1
                                local awayDir = myFuture - eFuture
                                awayDir = Vector3.new(awayDir.X, 0, awayDir.Z)
                                if awayDir.Magnitude < 0.1 then
                                    awayDir = hrp.CFrame.RightVector
                                end
                                awayDir = awayDir.Unit
                                
                                local weight = math.clamp(45 - distToMe, 0, 45)
                                dodgeVec = dodgeVec + (awayDir * weight)
                            end
                        end
                    end
                end
            end
        end

        local hum = char:FindFirstChildOfClass('Humanoid')
        if hum then
            local checkPos = hrp.Position
            local outOfBoundsPush = Vector3.zero
            
            if checkPos.X < minX + 5 then outOfBoundsPush = outOfBoundsPush + Vector3.new(1, 0, 0) end
            if checkPos.X > maxX - 5 then outOfBoundsPush = outOfBoundsPush + Vector3.new(-1, 0, 0) end
            if checkPos.Z < minZ + 5 then outOfBoundsPush = outOfBoundsPush + Vector3.new(0, 0, 1) end
            if checkPos.Z > maxZ - 5 then outOfBoundsPush = outOfBoundsPush + Vector3.new(0, 0, -1) end
            
            local targetJukeDir = Vector3.zero
            if threatCount > 0 then
                targetJukeDir = dodgeVec.Unit
                if outOfBoundsPush.Magnitude > 0 then
                    targetJukeDir = (targetJukeDir + outOfBoundsPush * 2).Unit
                end
            elseif outOfBoundsPush.Magnitude > 0 then
                targetJukeDir = outOfBoundsPush.Unit
            end
            
            if targetJukeDir.Magnitude > 0 then
                smoothedJukeDir = smoothedJukeDir:Lerp(targetJukeDir, 0.25)
                hum:Move(smoothedJukeDir, false)
            else
                smoothedJukeDir = Vector3.zero
            end
        end
    end

    local isTracking = hasFootball and (ballGui ~= nil)
    if hasFootball and character then
        head = character:FindFirstChild('Head') or head
        hrp = character:FindFirstChild('HumanoidRootPart') or hrp
    end

    if isTracking and head and hrp then
        if not S.hideCards.Value then
            updateHUDVisibility(true)
        else
            updateHUDVisibility(false)
        end
        
        if not isThrowingAway then
            local newTarget = getTarget()
            if newTarget then
                lastValidTarget = newTarget
            elseif lastValidTarget and not lastValidTarget:FindFirstChild('HumanoidRootPart') then
                lastValidTarget = nil
            end
            
            if S.throwAimbot.Value then
                target = lastValidTarget
                updateHighlights(false)
                
                local targetPos
                if isThrowing and lockedMousePos then
                    targetPos = lockedMousePos
                else
                    local hitOk, hitPos = pcall(function() return mouse.Hit.Position end)
                    targetPos = (hitOk and hitPos) or (head.Position + head.CFrame.LookVector * 40)
                    lockedMousePos = targetPos
                end
                
                local headPos = head.Position
                local gMag = 28
                local calcPower, calcAngle = solveKinematics(headPos, targetPos, gMag)
                calcPower = tonumber(calcPower) or 95
                calcAngle = tonumber(calcAngle) or 45
                
                -- Arc option (low / high)
                local arc = (S.mouseThrowArc and S.mouseThrowArc.Value) or 'Auto'
                if arc == 'Low' then
                    calcAngle = math.clamp(calcAngle * 0.55, 8, 28)
                    calcPower = math.clamp(calcPower * 1.08, 40, 95)
                elseif arc == 'High' then
                    calcAngle = math.clamp(math.max(calcAngle, 32) * 1.15, 30, 55)
                    calcPower = math.clamp(calcPower * 0.95, 35, 95)
                end
                
                power = math.clamp(calcPower, 0, 95)
                if S.autoAngle.Value or true then
                    angle = math.clamp(calcAngle, -15, 90)
                end
                if not S.autoPower.Value and not (S.always95Power and S.always95Power.Value) then
                    power = math.clamp(calcPower, 0, 95)
                end
                
                local safePower = tonumber(power) or 60
                local safeAngle = tonumber(angle) or 45
                local angleRad = tonumber(math.rad(safeAngle)) or 0
                
                local hDirRaw = Vector3.new(targetPos.X - headPos.X, 0, targetPos.Z - headPos.Z)
                local hDir = hDirRaw.Magnitude > 0.01 and hDirRaw.Unit or hrp.CFrame.LookVector
                
                local dirVelocity = (hDir * (tonumber(math.cos(angleRad)) or 1) + Vector3.new(0, tonumber(math.sin(angleRad)) or 0, 0)) * safePower
                direction = dirVelocity.Unit * safePower
                
                local hVel = safePower * (tonumber(math.cos(angleRad)) or 1)
                if hVel > 0.1 then
                    local xDist = tonumber(Vector3.new(targetPos.X - headPos.X, 0, targetPos.Z - headPos.Z).Magnitude) or 0
                    airtime = xDist / hVel
                else
                    airtime = 0
                end
                
                targetLeadPos = targetPos
            else
                target = newTarget or lastValidTarget
                updateHighlights(true)
                if target and hrp then
                    local tHRP = target:FindFirstChild('HumanoidRootPart')
                    if tHRP then
                        if S.autoSelectThrowMode.Value then
                            local m = calculateRouteDirection(target)
                            for i = 1, #ModeOrder do
                                if ModeOrder[i] == m then
                                    modeIndex = i
                                    break
                                end
                            end
                            
                            local targetCurrentRoute = select(1, findRoute(target))
                            if ModeOrder[modeIndex] == 'Bullet' and (targetCurrentRoute == 'go/fade' or targetCurrentRoute == 'post/corner') then
                                for i = 1, #ModeOrder do
                                    if ModeOrder[i] == 'Mag' then
                                        modeIndex = i
                                        break
                                    end
                                end
                            end
                        end
                        
                        autoAim(tHRP)
                    end
                end
            end
        else
            target = nil
            updateHighlights(false)
        end
        
        if S.autoChangePowerUI.Value then
            if ballGui and ballGui:FindFirstChild('Frame0') then
                local frame0 = ballGui.Frame0
                local safePower = tonumber(power) or 60
                if safePower ~= safePower then safePower = 60 end
                
                local displayPower = math.round(safePower / 5) * 5
                
                local txt = frame0:FindFirstChildOfClass('TextLabel')
                if txt then txt.Text = tostring(math.floor(displayPower)) end
                
                local frames = frame0:GetChildren()
                for i = 1, #frames do
                    local frame = frames[i]
                    if frame.Name ~= 'Disp' then
                        local frameNum = tonumber(frame.Name) or 0
                        frame.BackgroundTransparency = ((tonumber(frameNum) or 0) <= (tonumber(displayPower) or 0)) and 0 or 0.9
                    end
                end
            end
        end
        
        -- SmartFit retouch
        do
            local d = 30
            if target and target.Character and target.Character:FindFirstChild('HumanoidRootPart') and lp.Character and lp.Character:FindFirstChild('HumanoidRootPart') then
                d = (target.Character.HumanoidRootPart.Position - lp.Character.HumanoidRootPart.Position).Magnitude
            end
            if S.smartFit and S.smartFit.Value then
                local skipSf = (ModeOrder[modeIndex] == 'Bullet' and S.bulletPerformanceMode and S.bulletPerformanceMode.Value)
                if not skipSf then
                    power, angle = applySmartFit(d, tonumber(power, dbCount) or 60, tonumber(angle) or 30, lastCoverageDB)
                end
            end
            if S.laneCheck and S.laneCheck.Value and lastCoverageDB and lastCoverageDB < 6 then
                power = math.max(30, (tonumber(power) or 60) - 4)
                angle = math.min(40, (tonumber(angle) or 30) + 3)
            end
        end
        if S.manualPowerLock and S.manualPowerLock.Value then
        elseif (S.perfectThrow and S.perfectThrow.Value) or (S.always95Power and S.always95Power.Value) then
            power = 95
        elseif (S.forceThrow and S.forceThrow.Value) or (S.highPowerOnly and S.highPowerOnly.Value) then
            power = math.max(tonumber(power) or 60, 90)
        end
        if ModeOrder[modeIndex] == 'Bullet' and S.bulletPower then
            if not (S.autoPower and S.autoPower.Value) and not (S.always95Power and S.always95Power.Value) then
                power = tonumber(S.bulletPower.Value) or power
            end
        end
        if S.autoReachMode and S.autoReachMode.Value and target then
            pcall(function()
                local thrp = target:FindFirstChild('HumanoidRootPart')
                local qbp = lp.Character and lp.Character:FindFirstChild('HumanoidRootPart')
                if not thrp or not qbp then return end
                local d = (thrp.Position - qbp.Position).Magnitude
                local m = ModeOrder[modeIndex]
                if m == 'Bullet' and d > 42 then
                    modeIndex = table.find(ModeOrder, 'Mag') or table.find(ModeOrder, 'Dime') or modeIndex
                elseif m == 'Mag' and d > 55 then
                    modeIndex = table.find(ModeOrder, 'Dime') or modeIndex
                elseif (m == 'Dive' or m == 'Jump') and d < 18 then
                    modeIndex = table.find(ModeOrder, 'Bullet') or modeIndex
                end
                -- Cons: SmartFit prefers Jump when no defenders nearby
                if S.smartFit and S.smartFit.Value and S.smartFitJumpOpen and S.smartFitJumpOpen.Value then
                    local openEnough = true
                    pcall(function()
                        local thrp = target and target:FindFirstChild('HumanoidRootPart')
                        if not thrp then return end
                        local closest = 999
                        for _, plr in ipairs(players:GetPlayers()) do
                            if plr ~= lp and plr.Character and plr.Character:FindFirstChild('HumanoidRootPart') then
                                local enemy = false
                                if lp.Team and plr.Team and lp.Team ~= plr.Team then enemy = true end
                                if not lp.Team then enemy = true end
                                if enemy then
                                    local ed = (plr.Character.HumanoidRootPart.Position - thrp.Position).Magnitude
                                    if ed < closest then closest = ed end
                                end
                            end
                        end
                        if closest < 14 then openEnough = false end
                    end)
                    if openEnough then
                        modeIndex = table.find(ModeOrder, 'Jump') or modeIndex
                    end
                end
            end)
        end
        -- Always 95 apply
        local safePowForCard = tonumber(power) or 60
        if safePowForCard ~= safePowForCard then safePowForCard = 60 end
        
        if HUDCards['Angle'] then 
            local forceAutoAngle = (ModeOrder[modeIndex] == 'Bullet' or (target and findRoute(target) == 'slant' or findRoute(target) == 'drag' or findRoute(target) == 'in/out' or findRoute(target) == 'flat' or findRoute(target) == 'hitch' or findRoute(target) == 'curl/comeback') or (tonumber(power) or 60) == 95 or S.highPowerOnly.Value)
            if not S.autoAngle.Value and not forceAutoAngle then
                HUDCards['Angle'].Text = tostring(math.floor(tonumber(customHeight.Value) or 0))
            else
                HUDCards['Angle'].Text = tostring(math.floor(tonumber(angle) or 45)) 
            end
        end
        
        if HUDCards['Power'] then HUDCards['Power'].Text = string.format('%.0f', safePowForCard) end
        if HUDCards['Airtime'] then HUDCards['Airtime'].Text = string.format('%.1fs', tonumber(airtime) or 0) end
        if HUDCards['Throw Type'] then HUDCards['Throw Type'].Text = tostring(ModeOrder[modeIndex] or 'N/A') end
        
        if HUDCards['Player'] then
            if S.throwAimbot.Value then
                HUDCards['Player'].Text = 'MOUSE'
            elseif target then
                local distStr = ''
                pcall(function()
                    local myHRP = lp.Character and lp.Character:FindFirstChild('HumanoidRootPart')
                    local tHRP = target.Character and target.Character:FindFirstChild('HumanoidRootPart')
                    if myHRP and tHRP then
                        distStr = string.format(' (%.0f)', (tHRP.Position - myHRP.Position).Magnitude)
                    end
                end)
                HUDCards['Player'].Text = tostring(target.Name) .. distStr
            else
                HUDCards['Player'].Text = 'NONE'
            end
        end

        if updateThrowStatus then
            local showStatus = S.enableQbAimbot and S.enableQbAimbot.Value and (target ~= nil or (S.throwAimbot and S.throwAimbot.Value))
            pcall(updateThrowStatus, showStatus, target)
        end
    else
        updateHUDVisibility(false)
        updateHighlights(false)
        target = nil
        lastValidTarget = nil
    end

    local lineOn = (not S.throwLineViz) or S.throwLineViz.Value
    local showBeam = lineOn and isTracking and hasFootball and (
        (S.throwAimbot and S.throwAimbot.Value) or (S.enableQbAimbot and S.enableQbAimbot.Value and not (S.throwAimbot and S.throwAimbot.Value))
    )
    if beam and showBeam then
        beam.Enabled = true
        beam.Width0 = 1.35
        beam.Width1 = 1.0
        beam.Color = ColorSequence.new(Color3.fromRGB(255, 185, 70))
        local startOrigin = head.Position
        local safePowerForBeam = tonumber(power) or 60
        local drawDir = direction or Vector3.new(0, 1, 0)
        
        if S.throwAimbot.Value then
            if (tonumber(drawDir.Magnitude) or 0) < 0.1 then
                drawDir = Vector3.new(0, 1, 0) * safePowerForBeam
            end
        elseif not target or not targetLeadPos then
            local mouseRay = camera:ScreenPointToRay(mouse.X, mouse.Y)
            drawDir = mouseRay.Direction.Unit * safePowerForBeam
            direction = drawDir
        else
            if (tonumber(drawDir.Magnitude) or 0) < 0.1 then
                drawDir = Vector3.new(0, 1, 0) * safePowerForBeam
            end
        end
        
        local safeAirtime = math.max(tonumber(airtime) or 0.1, 0.1)
        
        local curve0, curve1, cf1, cf2 = beamProjectile(Vector3.new(0,-28,0), drawDir, startOrigin + (drawDir.Unit * 5), safeAirtime)
        
        beam.CurveSize0 = curve0
        beam.CurveSize1 = curve1
        
        if attach0 and attach1 then
            attach0.WorldCFrame = cf1
            attach1.WorldCFrame = cf2
            
            attach0.WorldPosition = Vector3.new(cf1.X, cf1.Y, cf1.Z)
            attach1.WorldPosition = Vector3.new(cf2.X, cf2.Y, cf2.Z)
            
            if posPart then posPart.Position = Vector3.new(attach1.WorldPosition.X, attach1.WorldPosition.Y, attach1.WorldPosition.Z) end
        end
    else
        if beam then pcall(function() beam.Enabled = false end) end
        if posPart then posPart.Position = Vector3.new(0, -9999, 0) end
        if attach0 then attach0.WorldPosition = Vector3.new(0, -9999, 0) end
        if attach1 then attach1.WorldPosition = Vector3.new(0, -9999, 0) end
    end
end)

-- catching
local CatchingTab = Window:CreateTab({ Name = 'Receiving', Icon = 'rbxassetid://6034227067' })
pcall(function() CatchingTab:CreateSection({ Name = 'Catching' }) end)
CatchingTab:CreateSection({ Name = 'Magnets' })


S.ballResize = CatchingTab:CreateToggle({
    Name = 'Ball Resize',
    Default = false,
})
S.ballResizeValue = CatchingTab:CreateSlider({
    Name = 'Ball Size',
    Min = 0.5,
    Max = 5,
    Default = 1,
    Increment = 0.1,
})

S.catchResize = CatchingTab:CreateToggle({
    Name = 'Hand / Catch Size',
    Default = false,
})
S.catchResizeValue = CatchingTab:CreateSlider({
    Name = 'Hand Size Amount',
    Min = 1,
    Max = 15,
    Default = 2,
    Increment = 0.1,
})

S.catchResizeSize = S.catchResizeValue -- one slider drives both workers

S.physicsMag = CatchingTab:CreateToggle({
    Name = 'Physics Mag',
    Default = false,
})
S.physicsMagPower = CatchingTab:CreateSlider({
    Name = 'Physics Mag Power',
    Min = 1,
    Max = 40,
    Default = 18,
    Increment = 1,
})

S.autoTouch = CatchingTab:CreateToggle({
    Name = 'Auto Touch',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        local char = player.Character
        if not char then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end

        if S.catchResize and S.catchResize.Value then
            local sc = tonumber(S.catchResizeValue.Value) or 2
            for _, p in ipairs(char:GetChildren()) do
                if p:IsA('BasePart') then
                    local n = p.Name:lower()
                    if n:find('catch') or n:find('hand') then
                        pcall(function()
                            p.Size = Vector3.new(sc, sc * 0.6, sc * 0.4)
                        end)
                    end
                end
            end
        end

        for _, ball in ipairs(workspace:GetChildren()) do
            if not ball:IsA('BasePart') or ball.Name ~= 'Football' then continue end
            if S.ballResize and S.ballResize.Value then
                pcall(function()
                    local sz = tonumber(S.ballResizeValue.Value) or 1
                    ball.Size = Vector3.new(1.2 * sz, 0.7 * sz, 0.7 * sz)
                end)
            end
            local dist = (ball.Position - hrp.Position).Magnitude
            if S.physicsMag and S.physicsMag.Value and dist < 25 and ball.AssemblyLinearVelocity.Magnitude > 2 then
                local dir = (ball.Position - hrp.Position)
                if dir.Magnitude > 0.1 then
                    local pow = tonumber(S.physicsMagPower.Value) or 18
                    local vy = hrp.AssemblyLinearVelocity.Y
                    hrp.AssemblyLinearVelocity = dir.Unit * pow + Vector3.new(0, vy * 0.3, 0)
                end
            end
            if S.autoTouch and S.autoTouch.Value and dist < 12 and firetouchinterest then
                for _, p in ipairs(char:GetChildren()) do
                    if p:IsA('BasePart') and (p.Name:lower():find('catch') or p.Name:lower():find('hand')) then
                        pcall(firetouchinterest, p, ball, 0)
                        pcall(firetouchinterest, p, ball, 1)
                    end
                end
            end
        end
    end
end)


S.desyncMagnet = CatchingTab:CreateToggle({
    Name = 'Desync Magnet',
    Default = false,
})
S.desyncMagnetRange = CatchingTab:CreateSlider({
    Name = 'Desync Mag Range',
    Min = 2,
    Max = 20,
    Default = 8,
    Increment = 0.5,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.06)
        if not S.desyncMagnet or not S.desyncMagnet.Value then continue end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local range = tonumber(S.desyncMagnetRange.Value) or 8
        for _, ball in ipairs(workspace:GetChildren()) do
            if not ball:IsA('BasePart') or ball.Name ~= 'Football' then continue end
            if ball:IsDescendantOf(char) then continue end
            local d = (ball.Position - hrp.Position).Magnitude
            if d < range and d > 0.5 then
                local to = (ball.Position - hrp.Position)
                hrp.CFrame = hrp.CFrame + to.Unit * math.min(d * 0.45, 4)
                if firetouchinterest then
                    for _, p in ipairs(char:GetChildren()) do
                        if p:IsA('BasePart') and (p.Name:lower():find('catch') or p.Name:lower():find('hand')) then
                            pcall(firetouchinterest, p, ball, 0)
                            pcall(firetouchinterest, p, ball, 1)
                        end
                    end
                end
                break
            end
        end
    end
end)


S.magAngleLock = CatchingTab:CreateToggle({
    Name = 'Mag Angle Lock',
    Default = false,
})
S.magAngleWindow = CatchingTab:CreateSlider({
    Name = 'Mag Angle Window',
    Min = 20,
    Max = 180,
    Default = 90,
    Increment = 5,
})

S.footballMagnets = CatchingTab:CreateToggle({
    Name = 'Enable Football Magnets',
    Default = false,
})

S.freeFallCheck = CatchingTab:CreateToggle({
    Name = 'Magnets Freefall Check',
    Default = false,
})

S.showCatchHitbox = CatchingTab:CreateToggle({
    Name = 'Show Magnets Radius',
    Default = false,
})

S.magHitboxPosition = CatchingTab:CreateDropdown({
    Name = 'Magnets Hitbox Position',
    Options = {'Client Ball', 'Server Ball'},
    Default = 'Client Ball',
})
S.yuriMagBallPosition = function(ball)
    if not ball then return nil end
    local mode = S.magHitboxPosition and S.magHitboxPosition.Value or 'Client Ball'
    if mode == 'Server Ball' then
        local ping = 0.05
        pcall(function()
            ping = math.clamp((game:GetService('Stats').Network.ServerStatsItem['Data Ping']:GetValue() or 50) / 1000, 0.02, 0.2)
        end)
        return ball.Position - ball.AssemblyLinearVelocity * (ping * 0.5)
    end
    return ball.Position
end


S.magnetsRadius = CatchingTab:CreateSlider({
    Name = 'Magnets Catch Distance',
    Min = 0,
    Max = 30,
    Default = 12,
    Increment = 0.1,
    Suffix = '',
})

S.magnetsDelay = CatchingTab:CreateSlider({
    Name = 'Magnets Catch Delay',
    Min = 0,
    Max = 1,
    Default = 0.05,
    Increment = 0.1,
    Suffix = '',
})

S.magnetStrength = CatchingTab:CreateSlider({
    Name = 'Magnet Strength',
    Min = 0.5,
    Max = 3,
    Default = 1,
    Increment = 0.1,
    Tip = 'Scales magnet pull (Arcane-style). Keep near 1 to reduce flags.',
})

S.fireTech = CatchingTab:CreateToggle({
    Name = 'Fire Tech',
    Default = false,
    Tip = 'Short freeze window on contested catches.',
})
S.fireTechDuration = CatchingTab:CreateSlider({
    Name = 'Fire Tech Duration',
    Min = 0.05,
    Max = 0.45,
    Default = 0.15,
    Increment = 0.01,
})

S.armResize = CatchingTab:CreateToggle({
    Name = 'Arm Resize',
    Default = false,
})
S.armResizeSize = CatchingTab:CreateSlider({
    Name = 'Arm Size',
    Min = 1,
    Max = 4,
    Default = 1.8,
    Increment = 0.1,
})
-- Single size source for Hand/Catch resize (no second slider)
S.catchResizeSize = S.catchResizeValue

S.magsType = CatchingTab:CreateDropdown({
    Name = 'Magnets Type',
    Options = {'Legit', 'League', 'Blatant', 'Dynamic', 'Custom'},
    Default = 'League',
})

S.magHitboxShape = CatchingTab:CreateDropdown({
    Name = 'Mag Hitbox Shape',
    Options = {'Sphere', 'Box'},
    Default = 'Sphere',
})

player = lp -- already LocalPlayer

S.part = Instance.new('Part')
part.Color = Color3.fromRGB(255, 255, 255)
part.Shape = Enum.PartType.Ball
part.Material = Enum.Material.ForceField
part.CastShadow = false
part.Anchored = true
part.CanCollide = false

S.findClosestBall = function()
    local character = player.Character
    if not character then return end

    local humanoidRootPart = character:FindFirstChild('HumanoidRootPart')
    if not humanoidRootPart then return end

    local dist = math.huge
    local ball = nil

    for _, v in next, workspace:GetChildren() do
        if not v:IsA('BasePart') then continue end
        if v.Name ~= 'Football' then continue end

        local distance = (v.Position - humanoidRootPart.Position).Magnitude

        if distance < dist then
            dist = distance
            ball = v
        end
    end

    return ball
end


S.isPlayActive = function()
    local ok, active = pcall(function()
        local rs = game:GetService('ReplicatedStorage')
        local flags = rs:FindFirstChild('Flags')
        if not flags then return true end
        local st = flags:FindFirstChild('Status') or flags:FindFirstChild('StatusTag')
        if not st then return true end
        local v = tostring(st.Value or ''):lower()
        if v == '' or v == 'preplay' or v == 'pre play' or v == 'dead' or v == 'replay' or v == 'timeout' or v == 'halftime' then
            return false
        end
        return true
    end)
    if not ok then return true end
    return active
end

S.selectedRange = function()
	local range = tonumber(S.magnetsRadius.Value) or 0
	if range <= 0 then range = 12 end
	local str = 1
	pcall(function() str = tonumber(S.magnetStrength and S.magnetStrength.Value) or 1 end)
	range = range * math.clamp(str, 0.5, 2.2)
	local mode = tostring(S.magsType.Value or 'Custom'):lower()

	-- ranges map closer to slider (avoid "2x actual range" feel)
	if mode == 'legit' then
		return range * 0.85
	elseif mode == 'league' then
		return range * 0.95
	elseif mode == 'blatant' then
		return range * 1.15
	elseif mode == 'dynamic' then
		local ball = findClosestBall and findClosestBall()
		local spd = 0
		pcall(function()
			if ball then spd = ball.AssemblyLinearVelocity.Magnitude end
		end)
		return range * (1 + math.clamp(spd / 80, 0, 0.5))
	end

	return range
end

task.spawn(function()
    local lastTouch = 0
    local hb = game:GetService('RunService').Heartbeat
    while not (Yuri and Yuri.destroyed) do
        local active = S.footballMagnets and S.footballMagnets.Value
        if active then
            if yuriMobile then
                task.wait(yuriPerf.magWait or 0.05)
            else
                hb:Wait()
            end
        else
            task.wait(yuriMobile and 0.2 or 0.12)
        end

        local character = player.Character
        if not character then continue end

        local humanoid = character:FindFirstChildOfClass('Humanoid')
        if not humanoid then continue end

        local ball = findClosestBall()
        if not ball then
            part.Parent = nil
            continue
        end

        local range = selectedRange()
        if range <= 0 then continue end

        pcall(function()
            part.Size = Vector3.new(range, range, range)
            local bp = (yuriMagBallPosition and S.yuriMagBallPosition(ball)) or ball.Position
            part.CFrame = CFrame.new(bp)
            part.Parent = (active and S.showCatchHitbox.Value) and workspace.Terrain or nil
        end)

        if not active then continue end
        if not S.isPlayActive() then
            part.Parent = nil
            continue
        end
        if S.freeFallCheck.Value then
            local st = humanoid:GetState()
            if st ~= Enum.HumanoidStateType.Freefall and st ~= Enum.HumanoidStateType.Jumping then
                continue
            end
        end

        local skip = false
        pcall(function()
            if ball:GetAttribute('LocalAimbotBall') then skip = true end
            if ball:GetAttribute('YuriOwnPass') then skip = true end
            if ball:IsDescendantOf(character) then skip = true end
            for _, pl in ipairs(game:GetService('Players'):GetPlayers()) do
                if pl.Character and ball:IsDescendantOf(pl.Character) then skip = true break end
            end
            if ball.AssemblyLinearVelocity.Magnitude < 2 and ball.Position.Y < 4 then skip = true end
        end)
        if skip then
            part.Parent = nil
            continue
        end

        local now = os.clock()
        local delay = tonumber(S.magnetsDelay.Value) or 0
        if delay > 0 and (now - lastTouch) < delay then continue end

        if S.magAngleLock and S.magAngleLock.Value then
            local hrp = character:FindFirstChild('HumanoidRootPart')
            if hrp then
                local toBall = ball.Position - hrp.Position
                local flat = Vector3.new(toBall.X, 0, toBall.Z)
                local look = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
                if flat.Magnitude > 0.1 and look.Magnitude > 0.1 then
                    local ang = math.deg(math.acos(math.clamp(look.Unit:Dot(flat.Unit), -1, 1)))
                    local win = tonumber(S.magAngleWindow and S.magAngleWindow.Value) or 90
                    if ang > win then continue end
                end
            end
        end

        for _, v in next, character:GetChildren() do
            if not v:IsA('BasePart') then continue end
            local n = v.Name:lower()
            if not (n:find('catch') or n:find('hand')) then continue end

            local distance = (ball.Position - v.Position).Magnitude
            if distance < range then
                local fti = firetouchinterest or (getgenv and getgenv().firetouchinterest)
                if fti then
                    pcall(fti, v, ball, 0)
                    pcall(fti, v, ball, 1)
                end
                lastTouch = now
            end
        end
    end
end)

CatchingTab:CreateDivider()

S.magEnhancer = CatchingTab:CreateToggle({
    Name = 'Enable Mag Enhancer',
    Default = false,
})

S.magEnhancerRadius = CatchingTab:CreateSlider({
    Name = 'Mag Catch Distance',
    Min = 0,
    Max = 25,
    Default = 10,
    Increment = 0.1,
    Suffix = '',
})

S.magEnhancerMaxAngle = CatchingTab:CreateSlider({
    Name = 'Mag Max Angle',
    Min = 50,
    Max = 70,
    Default = 50,
    Increment = 0.1,
    Suffix = '',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()

        if not S.magEnhancer.Value then continue end

        local character = player.Character
        if not character then continue end

        local humanoidRootPart = character:FindFirstChild('HumanoidRootPart')
        if not humanoidRootPart then continue end

        local ball = findClosestBall()
        if not ball then continue end

        local ballStateOk = true
        pcall(function()
            if ball:GetAttribute('LocalAimbotBall') then ballStateOk = false end
        end)
        if not ballStateOk then continue end

        local verticalDistance = ball.Position.Y - humanoidRootPart.Position.Y
        if verticalDistance > S.magEnhancerMaxAngle.Value then
            continue
        end

        local toBall = ball.Position - humanoidRootPart.Position
        if toBall.Magnitude < 0.05 then continue end
        local direction = toBall.Unit
        local lookVector = humanoidRootPart.CFrame.LookVector
        local dot = lookVector:Dot(direction)

        for _, v in next, character:GetChildren() do
            if not v:IsA('BasePart') then continue end
            local n = v.Name:lower()
            if not (n:find('catch') or n:find('hand')) then continue end

            local distance = (ball.Position - v.Position).Magnitude
            if dot > 0.15 and distance <= math.max(S.magEnhancerRadius.Value, 0.5) then
                local fti = firetouchinterest or (getgenv and getgenv().firetouchinterest)
                if fti then
                    pcall(fti, v, ball, 0)
                    pcall(fti, v, ball, 1)
                end
            end
        end
    end
end)
    
CatchingTab:CreateDivider()

S.pullVector = CatchingTab:CreateToggle({
    Name = 'Enable Pull Vector',
    Default = false,
})

S.pullVectorRadius = CatchingTab:CreateSlider({
    Name = 'Pull Vector Radius',
    Min = 0,
    Max = 45,
    Default = 20,
    Increment = 0.1,
    Suffix = '',
})

S.pullVectorPower = CatchingTab:CreateSlider({
    Name = 'Pull Vector Power',
    Min = 0,
    Max = 5,
    Default = 2,
    Increment = 0.1,
    Suffix = '',
})

S.pullVectorCooldown = CatchingTab:CreateSlider({
    Name = 'Pull Vector Cooldown',
    Min = 0,
    Max = 1,
    Default = 0.05,
    Increment = 0.01,
})


S.pullVectorType = CatchingTab:CreateDropdown({
    Name = 'Pull Vector Type',
    Options = {'Velocity', 'Lerp', 'Teleport', 'Tween'},
    Default = 'Velocity',
})

S.pullPredictionSpot = CatchingTab:CreateToggle({
    Name = 'Show Pull Prediction Spot',
    Default = false,
})

task.spawn(function()
    local marker
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        if not S.pullPredictionSpot or not S.pullPredictionSpot.Value or not S.pullVector or not S.pullVector.Value then
            if marker then pcall(function() marker:Destroy() end) marker = nil end
            continue
        end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local ball = nil
        local bd = tonumber(S.pullVectorRadius and S.pullVectorRadius.Value) or 45
        for _, v in ipairs(workspace:GetChildren()) do
            if v:IsA('BasePart') and v.Name == 'Football' then
                local d = (v.Position - hrp.Position).Magnitude
                if d < bd then bd = d ball = v end
            end
        end
        if ball then
            if not marker then
                marker = Instance.new('Part')
                marker.Shape = Enum.PartType.Ball
                marker.Size = Vector3.new(1.2, 1.2, 1.2)
                marker.Anchored = true
                marker.CanCollide = false
                marker.Material = Enum.Material.Neon
                marker.Color = Color3.fromRGB(245, 230, 200)
                marker.Transparency = 0.35
                marker.Parent = workspace.Terrain
            end
            marker.Position = ball.Position + Vector3.new(0, 1.2, 0)
        elseif marker then
            pcall(function() marker:Destroy() end)
            marker = nil
        end
    end
end)


task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        local _pw = 0.12
        if S.pullVector and S.pullVector.Value then
            local spd = 0.05
            pcall(function()
                if pullVectorSpeed then spd = tonumber(pullVectorSpeed.Value) or 0.05 end
            end)
            _pw = math.max(0.02, spd)
        end
        task.wait(_pw)

        if not S.pullVector.Value then continue end

        local character = player.Character
        if not character then continue end

        local humanoidRootPart = character:FindFirstChild('HumanoidRootPart')
        if not humanoidRootPart then continue end

        local ball = findClosestBall()
        if not ball then continue end

        local distance = (ball.Position - humanoidRootPart.Position).Magnitude
        if distance > S.pullVectorRadius.Value then continue end

        local bpos = ball.Position
        local leadT = 0.12
        pcall(function() leadT = YuriFlight.leadTime() end)
        local targetPos = bpos + Vector3.new(0, 1.15, 0)
        if S.pullIntercept and S.pullIntercept.Value then
            local pred = bpos
            pcall(function() pred = YuriFlight.predict(ball, leadT) end)
            targetPos = pred + Vector3.new(0, 1.05, 0)
        end

        local delta = targetPos - humanoidRootPart.Position
        local dist = delta.Magnitude
        if dist < 0.08 then continue end
        local direction = delta.Unit
        local typ = (S.pullVectorType and S.pullVectorType.Value) or 'Velocity'
        local powMul = math.clamp(tonumber(S.pullVectorPower.Value) or 1, 0.25, 3)
        -- rewrite: smoother, less snap, velocity-first
        if typ == 'Teleport' then
            -- soft teleport: only close gaps under 8 studs
            if dist < 8 then
                humanoidRootPart.CFrame = CFrame.new(targetPos)
            else
                humanoidRootPart.CFrame = humanoidRootPart.CFrame + direction * math.min(4.5, dist * 0.35)
            end
        elseif typ == 'Lerp' then
            local alpha = math.clamp(0.1 * powMul, 0.03, 0.28)
            humanoidRootPart.CFrame = humanoidRootPart.CFrame:Lerp(CFrame.new(targetPos), alpha)
        elseif typ == 'Tween' then
            pcall(function()
                local spd = 18 * powMul
                local dur = math.clamp(dist / math.max(spd, 1), 0.05, 0.28)
                tweenService:Create(humanoidRootPart, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                    CFrame = CFrame.new(targetPos)
                }):Play()
            end)
        else
            -- Velocity (default rewrite)
            local pull = direction * (16 * powMul)
            local cur = humanoidRootPart.AssemblyLinearVelocity
            local blended = cur:Lerp(Vector3.new(pull.X, math.clamp(pull.Y + 2, -8, 28), pull.Z), math.clamp(0.35 * powMul, 0.15, 0.7))
            humanoidRootPart.AssemblyLinearVelocity = blended
        end
    end
end)

CatchingTab:CreateDivider()

S.increaseArmSize = CatchingTab:CreateToggle({
    Name = 'Increase Arm Size',
    Default = false,
})

S.armSizeValue = CatchingTab:CreateSlider({
    Name = 'Arm Size Value',
    Min = 2,
    Max = 25,
    Default = 2,
    Increment = 0.1,
    Suffix = '',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()

        local character = player.Character
        if not character then continue end

        for _, v in next, character:GetChildren() do
            if not v:IsA('BasePart') then continue end
            local ln = v.Name:lower()
            if not (ln:find('arm') or ln:find('hand')) then continue end
            if ln:find('humanoid') then continue end
            local y = (S.increaseArmSize and S.increaseArmSize.Value and tonumber(S.armSizeValue and S.armSizeValue.Value)) or nil
            if y then
                pcall(function()
                    v.Size = Vector3.new(math.max(v.Size.X, 1), y, math.max(v.Size.Z, 1))
                end)
            end
        end
    end
end)
    
-- player
local PlayerTab = Window:CreateTab({ Name = 'Player', Icon = 'rbxassetid://103807548355126' })
pcall(function() PlayerTab:CreateSection({ Name = 'Character' }) end)
PlayerTab:CreateSection({ Name = 'Movement' })

S.removeGloves = PlayerTab:CreateToggle({
    Name = 'Remove Gloves',
    Default = false,
})
S.removeUniform = PlayerTab:CreateToggle({
    Name = 'Remove Uniform',
    Default = false,
    Tip = 'Client-side hide uniform pieces.',
})


S.antiAce = PlayerTab:CreateToggle({
    Name = 'Anti Ace',
    Default = false,
})
S.antiAceRadius = PlayerTab:CreateSlider({
    Name = 'Anti Ace Radius',
    Min = 5,
    Max = 80,
    Default = 20,
    Increment = 1,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.07)
        if not S.antiAce or not S.antiAce.Value then continue end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        if not hrp or not hum or not char:FindFirstChild('Football') then continue end
        local rad = tonumber(S.antiAceRadius.Value) or 20
        local push = Vector3.zero
        local n = 0
        for _, plr in ipairs(players:GetPlayers()) do
            if plr == player then continue end
            if player.Team and plr.Team and plr.Team == player.Team then continue end
            local thrp = plr.Character and plr.Character:FindFirstChild('HumanoidRootPart')
            if not thrp then continue end
            local off = hrp.Position - thrp.Position
            local d = off.Magnitude
            if d < rad and d > 0.1 then
                push = push + off.Unit * ((rad - d) / rad)
                n = n + 1
            end
        end
        if n > 0 then
            push = Vector3.new(push.X, 0, push.Z)
            if push.Magnitude > 0.1 then
                hum:MoveTo(hrp.Position + push.Unit * 6)
            end
        end
    end
end)


S.flyToggle = PlayerTab:CreateToggle({
    Name = 'Fly',
    Default = false,
})
S.flySpeed = PlayerTab:CreateSlider({
    Name = 'Fly Speed',
    Min = 16,
    Max = 80,
    Default = 40,
    Increment = 1,
})

S.infiniteJump = PlayerTab:CreateToggle({
    Name = 'Infinite Jump',
    Default = false,
})

task.spawn(function()
    local bv
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.03)
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        if not hrp or not hum then
            if bv then pcall(function() bv:Destroy() end) bv = nil end
            continue
        end
        if S.flyToggle and S.flyToggle.Value then
            if not bv or bv.Parent ~= hrp then
                if bv then pcall(function() bv:Destroy() end) end
                bv = Instance.new('BodyVelocity')
                bv.MaxForce = Vector3.new(1e5, 1e5, 1e5)
                bv.P = 1e4
                bv.Velocity = Vector3.zero
                bv.Parent = hrp
            end
            local cam = workspace.CurrentCamera
            local look = cam and cam.CFrame.LookVector or hrp.CFrame.LookVector
            local right = cam and cam.CFrame.RightVector or hrp.CFrame.RightVector
            local dir = Vector3.zero
            if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir = dir + look end
            if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir = dir - look end
            if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir = dir - right end
            if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir = dir + right end
            if UserInputService:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end
            if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then dir = dir - Vector3.new(0, 1, 0) end
            local spd = tonumber(S.flySpeed and S.flySpeed.Value) or 40
            if dir.Magnitude > 0 then
                bv.Velocity = dir.Unit * spd
            else
                bv.Velocity = Vector3.zero
            end
            hum.PlatformStand = true
        else
            if bv then pcall(function() bv:Destroy() end) bv = nil end
            if hum.PlatformStand then hum.PlatformStand = false end
        end
    end
end)

UserInputService.JumpRequest:Connect(function()
    if not S.infiniteJump or not S.infiniteJump.Value then return end
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass('Humanoid')
    if hum then
        pcall(function()
            hum:ChangeState(Enum.HumanoidStateType.Jumping)
        end)
    end
end)


S.hipHeight = PlayerTab:CreateToggle({
    Name = 'Custom Hip Height',
    Default = false,
})
S.hipHeightValue = PlayerTab:CreateSlider({
    Name = 'Hip Height Value',
    Min = 0,
    Max = 4,
    Default = 2,
    Increment = 0.05,
})
S.alwaysJump = PlayerTab:CreateToggle({
    Name = 'Always Jump',
    Default = false,
})
S.lookAtBall = PlayerTab:CreateToggle({
    Name = 'Look At Ball',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        local char = player.Character
        if not char then continue end
        local hum = char:FindFirstChildOfClass('Humanoid')
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if S.hipHeight and S.hipHeight.Value and hum then
            pcall(function() hum.HipHeight = tonumber(S.hipHeightValue.Value) or 2 end)
        end
        if S.alwaysJump and S.alwaysJump.Value and hum then
            pcall(function() hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true) end)
        end
        if S.lookAtBall and S.lookAtBall.Value and hrp then
            local best, bd = nil, 80
            for _, ball in ipairs(workspace:GetChildren()) do
                if ball:IsA('BasePart') and ball.Name == 'Football' then
                    local d = (ball.Position - hrp.Position).Magnitude
                    if d < bd and ball.Position.Y > 2 then
                        bd = d
                        best = ball
                    end
                end
            end
            if best then
                local look = Vector3.new(best.Position.X - hrp.Position.X, 0, best.Position.Z - hrp.Position.Z)
                if look.Magnitude > 0.1 then
                    hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + look.Unit)
                end
            end
        end
    end
end)


S.customWalkSpeed = PlayerTab:CreateToggle({
    Name = 'Custom WalkSpeed',
    Default = false,
})

S.walkSpeedValue = PlayerTab:CreateSlider({
    Name = 'WalkSpeed Value',
    Min = 16,
    Max = 48,
    Default = 22,
    Increment = 0.1,
    Suffix = '',
    Tip = 'CFrame type can look teleported at high values (Arcane-style).',
})

S.walkspeedType = PlayerTab:CreateDropdown({
    Name = 'WalkSpeed Type',
    Options = {'Normal', 'CFrame'},
    Default = 'Normal',
})

task.spawn(function()
    local last = tick()
    while not (Yuri and Yuri.destroyed) do
        task.wait()
        local now = tick()
        local dt = math.clamp(now - last, 0, 0.05)
        last = now

        if not (S.customWalkSpeed and S.customWalkSpeed.Value) then continue end

        local character = player.Character
        if not character then continue end

        local humanoid = character:FindFirstChildOfClass('Humanoid')
        if not humanoid then continue end
        if humanoid.PlatformStand then continue end
        if humanoid.WalkSpeed == 0 then continue end

        local root = character:FindFirstChild('HumanoidRootPart')
        if not root then continue end

        local md = humanoid.MoveDirection
        local direction = Vector3.new(md.X, 0, md.Z)
        if direction.Magnitude <= 0.05 then continue end
        direction = direction.Unit

        local targetSpeed = S.walkSpeedValue.Value
        local useCF = (S.walkspeedType.Value == 'CFrame') or (targetSpeed > 23)

        if humanoid:GetState() == Enum.HumanoidStateType.Running then
            local scale = targetSpeed / math.max(humanoid.WalkSpeed, 1)
            local animator = humanoid:FindFirstChildOfClass('Animator')
            if animator then
                for _, track in next, animator:GetPlayingAnimationTracks() do
                    pcall(function() track:AdjustSpeed(scale) end)
                end
            end
        end

        local flatLook = Vector3.new(direction.X, 0, direction.Z)
        if flatLook.Magnitude > 0.05 then
            local face = CFrame.new(root.Position, root.Position + flatLook)
            root.CFrame = face
        end
        local vy = root.AssemblyLinearVelocity.Y
        if useCF then
            local step = direction * targetSpeed * dt
            root.CFrame = root.CFrame + step
            root.AssemblyLinearVelocity = Vector3.new(direction.X * targetSpeed * 0.5, vy, direction.Z * targetSpeed * 0.5)
        else
            root.AssemblyLinearVelocity = Vector3.new(direction.X * targetSpeed, vy, direction.Z * targetSpeed)
        end
    end
end)

PlayerTab:CreateDivider()

S.customJumpPower = PlayerTab:CreateToggle({
    Name = 'Custom JumpPower',
    Default = false,
})

S.jumpPowerValue = PlayerTab:CreateSlider({
    Name = 'JumpPower Value',
    Min = 50,
    Max = 70,
    Default = 50,
    Increment = 0.1,
    Suffix = '',
})

do
    local jumpConn
    local function yuriWriteJumpVel(root, want)
        if not root or not root.Parent then return end
        want = math.clamp(tonumber(want) or 50, 30, 90)
        pcall(function()
            local v = root.AssemblyLinearVelocity
            -- always write Y boost (jump boost register fix)
            root.AssemblyLinearVelocity = Vector3.new(v.X, math.max(v.Y, want), v.Z)
        end)
        pcall(function()
            -- legacy Velocity path some physics still read
            if root.Velocity then
                local v = root.Velocity
                root.Velocity = Vector3.new(v.X, math.max(v.Y, want), v.Z)
            end
        end)
    end
    S.bindJump = function(char)
        if jumpConn then pcall(function() jumpConn:Disconnect() end) jumpConn = nil end
        local humanoid = char and char:FindFirstChildOfClass('Humanoid')
        local root = char and char:FindFirstChild('HumanoidRootPart')
        if not humanoid or not root then return end
        pcall(function()
            humanoid.UseJumpPower = true
            humanoid.JumpPower = tonumber(S.jumpPowerValue and S.jumpPowerValue.Value) or 50
        end)
        jumpConn = humanoid.StateChanged:Connect(function(_, new)
            if not S.customJumpPower or not S.customJumpPower.Value then return end
            if new ~= Enum.HumanoidStateType.Jumping and new ~= Enum.HumanoidStateType.Freefall then return end
            local want = tonumber(S.jumpPowerValue and S.jumpPowerValue.Value) or 50
            -- FPS-independent: write across several Heartbeat frames
            yuriWriteJumpVel(root, want)
            task.defer(function() yuriWriteJumpVel(root, want) end)
            task.spawn(function()
                local rs = game:GetService('RunService')
                local n = 0
                local conn
                conn = rs.Heartbeat:Connect(function()
                    n = n + 1
                    yuriWriteJumpVel(root, want)
                    if n >= 6 then
                        pcall(function() conn:Disconnect() end)
                    end
                end)
            end)
        end)
    end
    if player.Character then S.bindJump(player.Character) end
    player.CharacterAdded:Connect(function(c) S.bindJump(c) end)

    task.spawn(function()
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.15)
            if not S.customJumpPower or not S.customJumpPower.Value then continue end
            local character = player.Character
            if not character then continue end
            local humanoid = character:FindFirstChildOfClass('Humanoid')
            local root = character:FindFirstChild('HumanoidRootPart')
            if not humanoid then continue end
            pcall(function()
                humanoid.UseJumpPower = true
                humanoid.JumpPower = tonumber(S.jumpPowerValue and S.jumpPowerValue.Value) or 50
            end)
            -- while ascending, reinforce velocity write
            pcall(function()
                if not root then return end
                local st = humanoid:GetState()
                if st == Enum.HumanoidStateType.Jumping then
                    local want = tonumber(S.jumpPowerValue and S.jumpPowerValue.Value) or 50
                    local v = root.AssemblyLinearVelocity
                    if v.Y > 0 and v.Y < want * 0.9 then
                        root.AssemblyLinearVelocity = Vector3.new(v.X, want, v.Z)
                    end
                end
            end)
        end
    end)
end
    
PlayerTab:CreateDivider()

S.angleEnhancer = PlayerTab:CreateToggle({
    Name = 'Angle Enhancer',
    Default = false,
})

S.angleEnhancerIndicator = PlayerTab:CreateToggle({
    Name = 'Angle Enhancer Indicator',
    Default = false,
})

S.angleEnhancerBallOnly = PlayerTab:CreateToggle({
    Name = 'AE Only When Ball In Air',
    Default = true,
})

S.angleEnhancerSCheck = PlayerTab:CreateToggle({
    Name = 'Angle S-Check',
    Default = false,
})

S.angleEnhancerAutoAngle = PlayerTab:CreateToggle({
    Name = 'AE Auto Angle',
    Default = false,
    Tip = 'Auto-builds the turn angle for Angle Enhancer (no manual flick needed).',
})

S.autoFlip = PlayerTab:CreateToggle({
    Name = 'Auto Flip Before Landing',
    Default = false,
})

S.angleEnhanceBoost = PlayerTab:CreateSlider({
    Name = 'Angle Boost Value',
    Min = 45,
    Max = 62,
    Default = 52,
    Increment = 0.1,
    Suffix = '',
})

S.angleEnhancerAirCheck = PlayerTab:CreateToggle({
    Name = 'AE Air Check',
    Default = true,
    Tip = 'Only apply Angle Enhancer while airborne (Jumping/Freefall).',
})

S.angleEnhancerBoostDuration = PlayerTab:CreateSlider({
    Name = 'AE Boost Duration',
    Min = 0.05,
    Max = 0.6,
    Default = 0.18,
    Increment = 0.01,
    Suffix = 's',
    Tip = 'How long the AE velocity boost is reinforced after trigger.',
})

S.angleEnhancerType = PlayerTab:CreateDropdown({
    Name = 'Angle Enhancer Type',
    Options = {'Velocity', 'CFrame', 'Blend'},
    Default = 'Blend',
})
    
S.lastTick = 0
S.lastAETrigger = 0
S.oldLookVector = nil
local oldLookVector, lastTick, lastAETrigger = nil, 0, 0
player.CharacterAdded:Connect(function()
    oldLookVector = nil
    lastTick = 0
    lastAETrigger = 0
end)

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()

        if not S.angleEnhancer or not S.angleEnhancer.Value then continue end

        local character = player.Character
        if not character then oldLookVector = nil continue end

        local humanoid = character:FindFirstChildOfClass('Humanoid')
        local hrp = character:FindFirstChild('HumanoidRootPart')
        if not humanoid or not hrp then oldLookVector = nil continue end

        if S.angleEnhancerBallOnly and S.angleEnhancerBallOnly.Value then
            local ballAir = false
            pcall(function()
                for _, v in ipairs(workspace:GetChildren()) do
                    if v:IsA('BasePart') and v.Name == 'Football' then
                        if v.AssemblyLinearVelocity.Magnitude > 4 or v.Position.Y > 3.5 then
                            ballAir = true
                            break
                        end
                    end
                end
                if not ballAir then
                    for _, pl in ipairs(Players:GetPlayers()) do
                        if pl.Character and pl.Character:FindFirstChild('Football') then
                            ballAir = true
                            break
                        end
                    end
                end
            end)
            if not ballAir then
                oldLookVector = hrp.CFrame.LookVector
                continue
            end
        end

        if S.angleEnhancerSCheck and S.angleEnhancerSCheck.Value then
            local holdingS = false
            pcall(function() holdingS = UserInputService:IsKeyDown(Enum.KeyCode.S) end)
            if not holdingS then continue end
        end

        local st = humanoid:GetState()
        local airOk = (st == Enum.HumanoidStateType.Jumping or st == Enum.HumanoidStateType.Freefall)
        local needAir = true
        pcall(function()
            if S.angleEnhancerAirCheck then needAir = S.angleEnhancerAirCheck.Value ~= false end
        end)
        if needAir and not airOk then
            oldLookVector = hrp.CFrame.LookVector
            continue
        end

        local currentTime = tick()
        local newLookVector = hrp.CFrame.LookVector

        -- AE Auto Angle: use move direction changes + soft rotate so enhancer can fire
        if S.angleEnhancerAutoAngle and S.angleEnhancerAutoAngle.Value then
            local mv = humanoid.MoveDirection
            if mv.Magnitude > 0.15 then
                local flat = Vector3.new(mv.X, 0, mv.Z)
                if flat.Magnitude > 0.05 then
                    newLookVector = flat.Unit
                    pcall(function()
                        local pos = hrp.Position
                        hrp.CFrame = CFrame.lookAt(pos, pos + flat)
                    end)
                end
            else
                -- no input: alternate slight left/right from velocity
                local vel = hrp.AssemblyLinearVelocity
                local f = Vector3.new(vel.X, 0, vel.Z)
                if f.Magnitude > 2 then
                    local side = Vector3.new(-f.Z, 0, f.X).Unit
                    local tphase = (math.floor(currentTime * 4) % 2 == 0) and 1 or -1
                    newLookVector = (f.Unit + side * 0.85 * tphase).Unit
                end
            end
        end

        if not oldLookVector then
            oldLookVector = newLookVector
            lastTick = currentTime
            continue
        end

        local angleChange = math.acos(math.clamp(oldLookVector:Dot(newLookVector), -1, 1))
        local shiftLockEnabled = false
            pcall(function() shiftLockEnabled = UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter end)

        -- track look separately from boost cooldown (bugfix: lastTick was reset before trigger check)
        if currentTime - lastTick >= 0.08 and angleChange > math.rad(2.5) then
            lastTick = currentTime
            oldLookVector = newLookVector
        end

        local sinceAE = currentTime - (lastAETrigger or 0)
        if angleChange > math.rad(18) and sinceAE >= 0.2 and sinceAE <= 3.0 then
            lastAETrigger = currentTime
            oldLookVector = newLookVector
            lastTick = currentTime

            local vel = hrp.AssemblyLinearVelocity
            -- allow mid-jump; only skip if clearly falling hard
            if vel.Y < -8 then continue end

            local boost = 50
            pcall(function() boost = math.clamp(tonumber(S.angleEnhanceBoost and S.angleEnhanceBoost.Value) or 50, 40, 62) end)
            local typ = (S.angleEnhancerType and S.angleEnhancerType.Value) or 'Blend'
            local function writeY(y)
                pcall(function()
                    local cv = hrp.AssemblyLinearVelocity
                    hrp.AssemblyLinearVelocity = Vector3.new(cv.X, y, cv.Z)
                end)
                pcall(function()
                    if hrp.Velocity then
                        local cv = hrp.Velocity
                        hrp.Velocity = Vector3.new(cv.X, y, cv.Z)
                    end
                end)
            end
            if typ == 'Velocity' then
                writeY(boost)
            elseif typ == 'CFrame' then
                pcall(function() hrp.CFrame = hrp.CFrame + Vector3.new(0, 0.35, 0) end)
                writeY(math.max(vel.Y, boost * 0.85))
            else
                local newY = math.min(vel.Y + (boost - 50) * 0.55, boost)
                if newY > vel.Y then writeY(newY) end
            end
            -- AE boost duration: reinforce on low FPS / slow heartbeat
            do
                local dur = 0.18
                pcall(function()
                    if S.angleEnhancerBoostDuration then
                        dur = math.clamp(tonumber(S.angleEnhancerBoostDuration.Value) or 0.18, 0.05, 0.6)
                    end
                end)
                local targetY = boost
                if typ == 'CFrame' then targetY = math.max(vel.Y, boost * 0.85)
                elseif typ ~= 'Velocity' then targetY = math.min(vel.Y + (boost - 50) * 0.55, boost) end
                task.spawn(function()
                    local t0 = os.clock()
                    while os.clock() - t0 < dur do
                        task.wait()
                        if not hrp or not hrp.Parent then break end
                        local hum2 = character and character:FindFirstChildOfClass('Humanoid')
                        if hum2 then
                            local st2 = hum2:GetState()
                            if st2 ~= Enum.HumanoidStateType.Jumping and st2 ~= Enum.HumanoidStateType.Freefall then break end
                        end
                        writeY(targetY)
                    end
                end)
            end

            if S.angleEnhancerIndicator and S.angleEnhancerIndicator.Value then
                -- ae toast
                if not _G.YuriLastAngleToast or (os.clock() - _G.YuriLastAngleToast) > 0.6 then
                    _G.YuriLastAngleToast = os.clock()
                    pcall(function()
                        if YuriLib and YuriLib.Notify then
                            YuriLib.Notify('ae', '', 0.8)
                        end
                    end)
                end
            end
        end
    end
end)
    
local runtime, jumptime, hittime = 0, 0, 0
local arm, vLine, used, prevPs = false, nil, false, false
S.seq = 0
S.pack = nil

S.xz = function(v: Vector3)
	local f = Vector3.new(v.X, 0, v.Z)
	return f.Magnitude > 0.001 and f.Unit or nil
end

S.reset = function()
	if not pack and not S.pack then return end
	for _, o in next, { pack.spin, pack.ra, pack.pivot, pack.ha } do
		if o then o:Destroy() end
	end
	pack = nil
end

S.flip = function(root: BasePart, head: BasePart)
	reset()

	local m = math.max(root.AssemblyMass, 1)

	local ha = Instance.new("Attachment")
	ha.Parent = head

	local pivot = Instance.new("AlignPosition")
	pivot.Mode = Enum.PositionAlignmentMode.OneAttachment
	pivot.Attachment0 = ha
	pivot.Position = head.Position + Vector3.new(0, 0.15, 0)
	pivot.MaxForce = 180000
	pivot.Responsiveness = 120
	pivot.RigidityEnabled = false
	pivot.ApplyAtCenterOfMass = false
	pivot.Parent = head

	local ra = Instance.new("Attachment")
	ra.Parent = root

	local spin = Instance.new("AngularVelocity")
	spin.Attachment0 = ra
	spin.RelativeTo = Enum.ActuatorRelativeTo.Attachment0
	spin.AngularVelocity = Vector3.new(-9, 0, 0)
	spin.MaxTorque = 50000
	spin.Parent = root

	root:ApplyAngularImpulse(root.CFrame.RightVector * (-16 * m))

	pack = { ha = ha, pivot = pivot, ra = ra, spin = spin }
end

task.spawn(function()
	while not (Yuri and Yuri.destroyed) do
		task.wait()
	    
	    if not S.autoFlip.Value then continue end
	    
		local char = player.Character
		if not char then
			reset()
			arm, vLine, used, prevPs = false, nil, false, false
			continue
		end

		local hum = char:FindFirstChildOfClass("Humanoid")
		local hrp = char:FindFirstChild("HumanoidRootPart")
		local head = char:FindFirstChild("Head")

		if not hum or not hrp or not head then continue end

		local now = tick()

		if hum:GetState() == Enum.HumanoidStateType.Running then runtime = now end
		if hum:GetState() == Enum.HumanoidStateType.Jumping then jumptime = now end

		local ps = hum.PlatformStand
		if ps ~= prevPs then
			if ps then
				arm = (now - runtime <= 0.5) and (now - jumptime <= 0.7)
				vLine = xz(hrp.AssemblyLinearVelocity) or xz(hrp.CFrame.LookVector)
				used = false
			else
				arm, vLine, used = false, nil, false
				seq = seq + 1
				reset()
			end
			prevPs = ps
		end

		if not ps or not arm or pack then continue end

		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { char }

		local result = workspace:Raycast(head.Position, Vector3.new(0, -3, 0), params)
		local ground = result and result.Instance ~= nil

		if used or not ground or now - hittime < 0.12 then continue end

		local dist = result and (head.Position - result.Position).Magnitude or math.huge
		if dist > 1.6 then continue end

		local move = xz(hrp.AssemblyLinearVelocity) or vLine
		local face = xz(hrp.CFrame.LookVector)

		if not move or not face or face:Dot(move) < 0.78 then continue end

		hittime = now
		used = true
		seq = seq + 1
		local k = seq

		flip(hrp, head)

		task.delay(0.24, function()
			if k == seq then
				reset()
			end
		end)
	end
end)

PlayerTab:CreateDivider()

PlayerTab:CreateButton({
    Name = 'Unlock All Gamepass',
    Callback = function()
        -- FF3 may re-validate server-side. Client hook only; can still ban if abused.
        if getgenv().YuriGamepassHooked then return end
        local ok, mod = pcall(function()
            local rf = game:GetService('ReplicatedFirst')
            local m = rf:FindFirstChild('LocalSave')
            if m then return require(m) end
            return nil
        end)
        if not ok or type(mod) ~= 'table' then
            pcall(function()
                game:GetService('StarterGui'):SetCore('SendNotification', {
                    Title = 'Yuri',
                    Text = 'Gamepass unlock unavailable this session',
                    Duration = 4,
                })
            end)
            return
        end
        if type(mod.PlayerOwnsPass) == 'function' then
            pcall(function()
                mod.PlayerOwnsPass = function() return true end
            end)
            getgenv().YuriGamepassHooked = true
        end
    end
})

-- physics
local PhysicsTab = Window:CreateTab({ Name = 'Movement', Icon = 'rbxassetid://11537490966' })
pcall(function() PhysicsTab:CreateSection({ Name = 'Movement' }) end)
PhysicsTab:CreateSection({ Name = 'Defense' })

S.boostEnhancer = PhysicsTab:CreateToggle({
    Name = 'Boost Enhancer',
    Default = false,
    Tip = 'Stronger boost only when airborne over players (no sky fling).',
})
S.boostEnhancerPower = PhysicsTab:CreateSlider({
    Name = 'Boost Strength',
    Min = 1,
    Max = 40,
    Default = 14,
    Increment = 1,
})
S.diveExtender = PhysicsTab:CreateToggle({
    Name = 'Dive Extender',
    Default = false,
})
S.diveExtenderRange = PhysicsTab:CreateSlider({
    Name = 'Dive Extend',
    Min = 0,
    Max = 12,
    Default = 4,
    Increment = 0.5,
})
S.diveImpact = PhysicsTab:CreateToggle({
    Name = 'Dive Impact',
    Default = false,
})
S.diveTiming = PhysicsTab:CreateToggle({
    Name = 'Dive Timing',
    Default = false,
    Tip = 'Assist dive press timing toward predicted ball path.',
})
S.endzoneReach = PhysicsTab:CreateToggle({
    Name = 'Endzone Reach',
    Default = false,
})
S.endzoneReachDist = PhysicsTab:CreateSlider({
    Name = 'Endzone Reach Dist',
    Min = 1,
    Max = 15,
    Default = 5,
    Increment = 0.5,
})
S.cframeSpeed = PhysicsTab:CreateToggle({
    Name = 'CFrame Walkspeed',
    Default = false,
    Tip = 'Frame-based speed (stronger than WalkSpeed). Use carefully.',
})
S.cframeSpeedAmt = PhysicsTab:CreateSlider({
    Name = 'CFrame Amount',
    Min = 1,
    Max = 8,
    Default = 2.2,
    Increment = 0.1,
})
S.antiDown = PhysicsTab:CreateToggle({
    Name = 'Anti Down',
    Default = false,
})
    
S.boundaries = {}


if not S.isPractice then
    pcall(function()
        local models = workspace:FindFirstChild('Models')
        local bounds = models and models:FindFirstChild('Boundaries')
        if bounds then
            for i, v in next, bounds:GetChildren() do
                boundaries[#boundaries + 1] = v
            end
        end
    end)
end

S.antiBoundaries = PhysicsTab:CreateToggle({
    Name = 'No OOB (Anti Boundaries)',
    Default = false,
    Callback = function(v)
        for i, b in next, boundaries do
            if b then
                b.Parent = not v and workspace.Models.Boundaries or nil
            end
        end
    end
})
    
    S.antiBench = PhysicsTab:CreateToggle({
    Name = 'Anti Bench',
    Default = false,
    Tip = 'Auto unbench when the game sits you.',
})

task.spawn(function()
    local lastFire = 0
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.15)
        if not S.antiBench or not S.antiBench.Value then continue end
        local now = os.clock()
        if now - lastFire < 0.45 then continue end

        local benched = false
        pcall(function()
            local pg = player:FindFirstChild('PlayerGui')
            if not pg then return end
            for _, n in ipairs({'Benched', 'Bench', 'BenchButton', 'SitBench', 'OnBench'}) do
                local g = pg:FindFirstChild(n, true)
                if g and g:IsA('GuiObject') and g.Visible then
                    benched = true
                    break
                end
            end
            -- gray/disabled style bench UI
            if not benched then
                local g = pg:FindFirstChild('Benched', true)
                if g and g:IsA('GuiObject') then
                    local c = g.BackgroundColor3
                    if c.R < 0.55 and c.G < 0.55 and c.B < 0.55 then benched = true end
                end
            end
        end)
        pcall(function()
            local st = player:GetAttribute('Benched') or player:GetAttribute('OnBench')
            if st == true then benched = true end
        end)
        pcall(function()
            local flags = game:GetService('ReplicatedStorage'):FindFirstChild('Flags')
            local b = flags and (flags:FindFirstChild('Benched') or flags:FindFirstChild('IsBenched'))
            if b and b.Value == true then benched = true end
        end)
        if not benched then continue end

        lastFire = now
        pcall(function()
            local rs = game:GetService('ReplicatedStorage')
            local rem = rs:FindFirstChild('Remotes')
            rem = rem and rem:FindFirstChild('CharacterSoundEvent')
            if rem then
                rem:FireServer('Game', 'ToggleBench')
                rem:FireServer('Game', 'Unbench')
                rem:FireServer('PlayerActions', 'ToggleBench')
            end
        end)
        pcall(function()
            local rs = game:GetService('ReplicatedStorage')
            for _, r in ipairs(rs:GetDescendants()) do
                if r:IsA('RemoteEvent') and (r.Name:lower():find('bench') or r.Name:lower():find('toggle')) then
                    pcall(function() r:FireServer('ToggleBench') end)
                    pcall(function() r:FireServer('Game', 'ToggleBench') end)
                end
            end
        end)
    end
end)
S.scrambleWall = workspace:FindFirstChild('ScrambleWall')

S.antiQbBoundaries = PhysicsTab:CreateToggle({
    Name = 'Anti QB Boundaries',
    Default = false,
    Callback = function(v)
        if not S.scrambleWall then return end
        S.scrambleWall.Parent = v and nil or workspace
    end
})
PhysicsTab:CreateDivider()

S.antiJam = PhysicsTab:CreateToggle({
    Name = 'Anti Jam',
    Default = false,
})

S.antiJumpCooldown = PhysicsTab:CreateToggle({
    Name = 'Anti Jump Cooldown',
    Default = false,
})


-- FF2 ports for FF3
S.playerGravity = PhysicsTab:CreateToggle({
    Name = 'Custom Gravity',
    Default = false,
})

S.playerGravityValue = PhysicsTab:CreateSlider({
    Name = 'Gravity Value',
    Min = 50,
    Max = 196,
    Default = 196,
    Increment = 1,
})

S.autoGetUp = PhysicsTab:CreateToggle({
    Name = 'Auto Get Up',
    Default = false,
})


S.blockLateral = PhysicsTab:CreateSlider({
    Name = 'Block Lateral Reach',
    Min = 0,
    Max = 15,
    Default = 4,
    Increment = 0.5,
})
S.blockForward = PhysicsTab:CreateSlider({
    Name = 'Block Forward Reach',
    Min = 0,
    Max = 15,
    Default = 6,
    Increment = 0.5,
})
S.blockVertical = PhysicsTab:CreateSlider({
    Name = 'Block Vertical Reach',
    Min = 0,
    Max = 10,
    Default = 3,
    Increment = 0.5,
})
S.blockModifier = PhysicsTab:CreateToggle({
    Name = 'Block Modifier',
    Default = false,
})
S.blockPushMin = PhysicsTab:CreateSlider({
    Name = 'Block Push Min',
    Min = 0,
    Max = 50,
    Default = 10,
    Increment = 1,
})
S.blockPushMax = PhysicsTab:CreateSlider({
    Name = 'Block Push Max',
    Min = 0,
    Max = 80,
    Default = 30,
    Increment = 1,
})

S.blockExtender = PhysicsTab:CreateToggle({
    Name = 'Block Reach',
    Default = false,
})

S.blockExtenderRange = PhysicsTab:CreateSlider({
    Name = 'Block Reach Range',
    Min = 1,
    Max = 20,
    Default = 8,
    Increment = 0.5,
})

S.noMoveRestrictions = PhysicsTab:CreateToggle({
    Name = 'No Move Restrictions',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        if not S.noMoveRestrictions.Value then continue end
        local char = player.Character
        if not char then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        local hum = char:FindFirstChildOfClass('Humanoid')
        if hrp and hrp.Anchored then
            if not (S.autoFreezeOnCatch and S.autoFreezeOnCatch.Value) then
                hrp.Anchored = false
            end
        end
        if hum then
            pcall(function()
                hum.WalkSpeed = math.max(hum.WalkSpeed, 16)
                hum.JumpPower = math.max(hum.JumpPower, 50)
                hum:SetStateEnabled(Enum.HumanoidStateType.Running, true)
            end)
        end
    end
end)

S.yuriTPEndzone = function(side)
    local char = player.Character
    local hrp = char and char:FindFirstChild('HumanoidRootPart')
    if not hrp then return end
    pcall(function()
        local models = workspace:FindFirstChild('Models')
        local field = models and models:FindFirstChild('Field')
        local ground = field and (field:FindFirstChild('Ground') or field:FindFirstChildWhichIsA('BasePart'))
        local origin = ground and ground.Position or Vector3.zero
        -- FF3 field is long on Z; home/away ends
        local zOff = (side == 'away') and 150 or -150
        local x = origin.X
        local z = origin.Z + zOff
        -- prefer named endzone parts if present
        if field then
            for _, p in ipairs(field:GetDescendants()) do
                if p:IsA('BasePart') then
                    local n = string.lower(p.Name)
                    if side == 'home' and (n:find('home') and n:find('end')) then
                        hrp.CFrame = CFrame.new(p.Position + Vector3.new(0, 3, 0)); return
                    end
                    if side == 'away' and (n:find('away') and n:find('end')) then
                        hrp.CFrame = CFrame.new(p.Position + Vector3.new(0, 3, 0)); return
                    end
                end
            end
        end
        hrp.CFrame = CFrame.new(x, hrp.Position.Y + 1, z)
    end)
end

PhysicsTab:CreateButton({
    Name = 'TP Endzone Home',
    Callback = function() S.yuriTPEndzone('home') end
})

PhysicsTab:CreateButton({
    Name = 'TP Endzone Away',
    Callback = function() S.yuriTPEndzone('away') end
})


task.spawn(function()
    local defaultG = workspace.Gravity
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        local char = player.Character
        if not char then continue end
        local hum = char:FindFirstChildOfClass('Humanoid')
        local hrp = char:FindFirstChild('HumanoidRootPart')

        if S.playerGravity.Value and hrp then
            local gScale = (tonumber(S.playerGravityValue.Value) or 196) / 196
            local vel = hrp.AssemblyLinearVelocity
            if vel.Y < 0 then
                local targetFall = vel.Y * (0.5 + 0.5 * gScale)
                -- soft blend toward scaled fall
                hrp.AssemblyLinearVelocity = Vector3.new(vel.X, vel.Y + (targetFall - vel.Y) * 0.15, vel.Z)
            end
        end

        -- Auto Get Up
        if S.autoGetUp.Value and hum then
            local st = hum:GetState()
            if st == Enum.HumanoidStateType.FallingDown
                or st == Enum.HumanoidStateType.Ragdoll
                or st == Enum.HumanoidStateType.Physics then
                pcall(function()
                    hum:ChangeState(Enum.HumanoidStateType.GettingUp)
                    hum:ChangeState(Enum.HumanoidStateType.Running)
                end)
            end
            pcall(function()
                hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
                hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
            end)
        end

        if S.blockModifier and S.blockModifier.Value and hrp then
            pcall(function()
                local best, bd = nil, 12
                for _, pl in ipairs(Players:GetPlayers()) do
                    if pl == player then continue end
                    if player.Team and pl.Team and pl.Team == player.Team then continue end
                    local thrp = pl.Character and pl.Character:FindFirstChild('HumanoidRootPart')
                    if thrp then
                        local d = (thrp.Position - hrp.Position).Magnitude
                        if d < bd then bd = d best = thrp end
                    end
                end
                if best and bd < 8 then
                    local push = (best.Position - hrp.Position)
                    push = Vector3.new(push.X, 0, push.Z)
                    if push.Magnitude > 0.1 then
                        local pmin = tonumber(S.blockPushMin and S.blockPushMin.Value) or 2
                        local pmax = tonumber(S.blockPushMax and S.blockPushMax.Value) or 6
                        local str = (pmin + pmax) * 0.15
                        hrp.AssemblyLinearVelocity = hrp.AssemblyLinearVelocity + push.Unit * str
                    end
                end
            end)
        end

        -- Block Extender
        if S.blockExtender and S.blockExtender.Value and hrp and firetouchinterest then
            local range = math.max(tonumber(S.blockExtenderRange.Value) or 8, 1)
            local lat = (S.blockLateral and tonumber(S.blockLateral.Value)) or range
            local fwd = (S.blockForward and tonumber(S.blockForward.Value)) or range
            local vert = (S.blockVertical and tonumber(S.blockVertical.Value)) or 3

            for _, plr in ipairs(players:GetPlayers()) do
                if plr == player then continue end
                if player.Team and plr.Team and plr.Team == player.Team then continue end
                local oc = plr.Character
                if not oc then continue end
                local thrp = oc:FindFirstChild('HumanoidRootPart')
                if not thrp then continue end
                if (thrp.Position - hrp.Position).Magnitude > range then continue end
                for _, part in ipairs(char:GetChildren()) do
                    if part:IsA('BasePart') and part.Name:lower():find('block') then
                        pcall(firetouchinterest, part, thrp, 0)
                        pcall(firetouchinterest, part, thrp, 1)
                    end
                end
            end
        end
    end
end)


S.antiFreeze = PhysicsTab:CreateToggle({
    Name = 'Anti Freeze',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()
        
        if S.antiJumpCooldown.Value then
            local c = player.Character
            local h = c and c:FindFirstChildOfClass('Humanoid')
            if h then
                pcall(function()
                    h:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
                    h.UseJumpPower = true
                end)
            end
        end
        
        if S.antiFreeze.Value then
            local c = player.Character
            local h = c and c:FindFirstChildOfClass('Humanoid')
            if h and h.WalkSpeed > 0 and h.WalkSpeed < 16 then
                h.WalkSpeed = 20
            end
        end

        for _, v in next, players:GetPlayers() do
            if v == player then continue end

            local character = v.Character
            if not character then continue end

            local hum = character:FindFirstChildOfClass('Humanoid')
            if not hum then continue end

            for _, part in next, character:GetChildren() do
                if not part:IsA('BasePart') then continue end
                -- Anti Jam rewrite: disable collide on upper body while moving
                local n = part.Name
                if n == 'Head' or n == 'Torso' or n == 'UpperTorso' or n == 'LowerTorso'
                    or n == 'HumanoidRootPart' or n:find('Arm') or n:find('Hand') then
                    local st = hum:GetState()
                    local moving = st == Enum.HumanoidStateType.Running or st == Enum.HumanoidStateType.RunningNoPhysics
                    if S.antiJam.Value and moving then
                        part.CanCollide = false
                    else
                        part.CanCollide = (n ~= 'HumanoidRootPart')
                    end
                end
            end
        end
    end
end)

S.antiBlock = PhysicsTab:CreateToggle({
    Name = 'Anti Block',
    Default = false,
})
    
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()

        if not S.antiBlock.Value then continue end

        local character = player.Character
        if not character then continue end

        local humanoid = character:FindFirstChildOfClass('Humanoid')
        if not humanoid then continue end

        for _, v in next, character:GetDescendants() do
            if not v:IsA('BodyVelocity') then continue end

            v.Velocity = Vector3.zero
            v.MaxForce = Vector3.zero
            humanoid.WalkSpeed = 20

            pcall(function()
                v:Destroy()
            end)
        end
    end
end)

PhysicsTab:CreateDivider()

S.quickTP = PhysicsTab:CreateToggle({
    Name = 'Quick TP',
    Default = false,
})

S.quickTPPower = PhysicsTab:CreateSlider({
    Name = 'Quick TP Power',
    Min = 0.5,
    Max = 8,
    Default = 3,
    Increment = 0.1,
    Suffix = '',
})

S.HideKeybind = PhysicsTab:CreateKeybind({
    Name = 'Quick TP Keybind',
    Default = Enum.KeyCode.LeftAlt,
})

S.doQuickTP = function()
    if not S.quickTP or not S.quickTP.Value then return end
    local character = player.Character
    if not character then return end
    local hrp = character:FindFirstChild('HumanoidRootPart')
    if not hrp then return end
    local dist = tonumber(S.quickTPPower and S.quickTPPower.Value) or 3
    if dist < 0.5 then dist = 3 end
    hrp.CFrame = hrp.CFrame + hrp.CFrame.LookVector * dist
end

UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    if not S.quickTP or not S.quickTP.Value then return end
    local key = S.HideKeybind and S.HideKeybind.Value
    if input.KeyCode == key then
        S.doQuickTP()
    end
end)

-- mobile Quick TP button
task.spawn(function()
    local btn
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.3)
        local mobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
        if S.quickTP and S.quickTP.Value and (mobile or UserInputService.TouchEnabled) then
            if not btn or not btn.Parent then
                local pg = player:FindFirstChild('PlayerGui') or player:WaitForChild('PlayerGui', 2)
                if not pg then continue end
                local g = pg:FindFirstChild('YuriMobileTP')
                if not g then
                    g = Instance.new('ScreenGui')
                    g.Name = 'YuriMobileTP'
                    g.ResetOnSpawn = false
                    g.Parent = pg
                end
                btn = Instance.new('TextButton')
                btn.Size = UDim2.fromOffset(72, 72)
                btn.Position = UDim2.new(1, -90, 0.7, 0)
                btn.BackgroundColor3 = Color3.fromRGB(28, 28, 32)
                btn.Text = 'TP'
                btn.TextColor3 = Color3.fromRGB(99, 140, 255)
                btn.TextSize = 18
                btn.Font = Enum.Font.GothamBold
                btn.Parent = g
                Instance.new('UICorner', btn).CornerRadius = UDim.new(0, 16)
                btn.MouseButton1Click:Connect(function(...) if S.doQuickTP then S.doQuickTP(...) elseif doQuickTP then doQuickTP(...) end end)
            end
            if btn then btn.Visible = true end
        else
            if btn then btn.Visible = false end
        end
    end
end)
    
PhysicsTab:CreateDivider()

S.bigHead = PhysicsTab:CreateToggle({
    Name = 'Big Head Players',
    Default = false,
})

S.bigHeadSize = PhysicsTab:CreateSlider({
    Name = 'Big Head Size',
    Min = 1,
    Max = 6,
    Default = 1,
    Increment = 0.1,
    Suffix = '',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()

        for _, v in next, players:GetPlayers() do
            if v == player then continue end

            local character = v.Character
            if not character then continue end

            local head = character:FindFirstChild('Head')
            if not head then continue end

            head.Size = Vector3.new(S.bigHead.Value and S.bigHeadSize.Value or 1, S.bigHead.Value and S.bigHeadSize.Value or 1, S.bigHead.Value and S.bigHeadSize.Value or 1)
        end
    end
end)
    
local VisualTab = Window:CreateTab({ Name = 'Visuals', Icon = 'rbxassetid://88610077537468' })
pcall(function() VisualTab:CreateSection({ Name = 'World' }) end)
VisualTab:CreateSection({ Name = 'Visuals' })

S.ballEsp = VisualTab:CreateToggle({
    Name = 'Ball ESP',
    Default = false,
})
-- Ball ESP uses fixed gold outline (no ColorPicker dependency)
ballEspColor = { Value = Color3.fromRGB(255, 200, 40) }
S.touchbackHighlight = VisualTab:CreateToggle({
    Name = 'Touchback Highlight',
    Default = false,
})


S.fieldRecolor = VisualTab:CreateToggle({
    Name = 'Field Recolor',
    Default = false,
})
S.fieldColor = VisualTab:CreateDropdown({
    Name = 'Field Color',
    Options = {'Green', 'Blue', 'Purple', 'Red', 'Black', 'White'},
    Default = 'Green',
})

S.motionBlur = VisualTab:CreateToggle({
    Name = 'Motion Blur',
    Default = false,
})

task.spawn(function()
    local FIELD_COLS = {
        Green = Color3.fromRGB(40, 120, 50),
        Blue = Color3.fromRGB(40, 80, 160),
        Purple = Color3.fromRGB(90, 40, 140),
        Red = Color3.fromRGB(140, 40, 40),
        Black = Color3.fromRGB(25, 25, 28),
        White = Color3.fromRGB(220, 220, 225),
    }
    local blur
    local lastCam = nil
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.2)
        if S.fieldRecolor and S.fieldRecolor.Value then
            local col = FIELD_COLS[tostring(S.fieldColor.Value)] or FIELD_COLS.Green
            pcall(function()
                local models = workspace:FindFirstChild('Models')
                local field = models and models:FindFirstChild('Field')
                if field then
                    for _, p in ipairs(field:GetDescendants()) do
                        if p:IsA('BasePart') and (p.Name:lower():find('grass') or p.Name:lower():find('ground') or p.Name:lower():find('turf') or p.Name == 'Ground') then
                            p.Color = col
                        end
                    end
                end
            end)
        end
        local lighting = game:GetService('Lighting')
        if S.motionBlur and S.motionBlur.Value then
            if not blur then
                blur = Instance.new('BlurEffect')
                blur.Name = 'YuriMotionBlur'
                blur.Size = 0
                blur.Parent = lighting
            end
            local cam = workspace.CurrentCamera
            if cam and lastCam then
                local delta = (cam.CFrame.Position - lastCam.Position).Magnitude
                    + (cam.CFrame.LookVector - lastCam.LookVector).Magnitude * 20
                blur.Size = math.clamp(delta * 2.5, 0, 12)
            end
            lastCam = cam and cam.CFrame or lastCam
        else
            if blur then pcall(function() blur:Destroy() end) blur = nil end
            lastCam = nil
        end
    end
end)


S.catchEffect = VisualTab:CreateToggle({
    Name = 'Catch Effect',
    Default = false,
})

S.noTexture = VisualTab:CreateToggle({
    Name = 'No Texture',
    Default = false,
})

S.streamerMode = VisualTab:CreateToggle({
    Name = 'Streamer Mode',
    Default = false,
})
S.streamerName = VisualTab:CreateDropdown({
    Name = 'Streamer Name',
    Options = {'Hidden', 'Player', 'Yuri'},
    Default = 'Hidden',
})

S.weatherPreset = VisualTab:CreateDropdown({
    Name = 'Change Weather',
    Options = {'Default', 'Clear', 'Rain', 'Snow', 'Fog'},
    Default = 'Default',
})

task.spawn(function()
    local hadBall = false
    local rainParts = {}
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        local char = player.Character
        if S.catchEffect and S.catchEffect.Value and char then
            local has = char:FindFirstChild('Football') ~= nil
            if has and not hadBall then
                local hrp = char:FindFirstChild('HumanoidRootPart')
                if hrp then
                    pcall(function()
                        local p = Instance.new('Part')
                        p.Anchored = true
                        p.CanCollide = false
                        p.Size = Vector3.new(0.2, 0.2, 0.2)
                        p.Transparency = 1
                        p.Position = hrp.Position
                        p.Parent = workspace.Terrain
                        local e = Instance.new('ParticleEmitter')
                        e.Texture = 'rbxasset://textures/particles/sparkles_main.dds'
                        e.Rate = 0
                        e.Lifetime = NumberRange.new(0.4)
                        e.Speed = NumberRange.new(4, 10)
                        e.Color = ColorSequence.new(Color3.fromRGB(245, 230, 200))
                        e.Parent = p
                        e:Emit(30)
                        task.delay(1, function() p:Destroy() end)
                    end)
                end
            end
            hadBall = has
        end

        if S.noTexture and S.noTexture.Value and char then
            for _, d in ipairs(char:GetDescendants()) do
                if d:IsA('MeshPart') then
                    pcall(function() d.TextureID = '' end)
                elseif d:IsA('SpecialMesh') then
                    pcall(function() d.TextureId = '' end)
                end
            end
        end

        if S.streamerMode and S.streamerMode.Value and char then
            local head = char:FindFirstChild('Head')
            if head then
                for _, g in ipairs(head:GetChildren()) do
                    if g:IsA('BillboardGui') or g:IsA('SurfaceGui') then
                        pcall(function() g.Enabled = false end)
                    end
                end
            end
            pcall(function()
                local hum = char:FindFirstChildOfClass('Humanoid')
                if hum then
                    hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
                end
            end)
        end

        if S.weatherPreset then
            local w = tostring(S.weatherPreset.Value)
            local lighting = game:GetService('Lighting')
            if w == 'Rain' or w == 'Snow' then
                pcall(function()
                    lighting.Brightness = 1
                    lighting.FogEnd = 400
                end)
            elseif w == 'Fog' then
                pcall(function()
                    lighting.FogEnd = 120
                    lighting.FogColor = Color3.fromRGB(180, 180, 190)
                end)
            elseif w == 'Clear' then
                pcall(function()
                    lighting.FogEnd = 100000
                    lighting.Brightness = 2
                end)
            end
        end
    end
end)


S.coverMarker = VisualTab:CreateToggle({
    Name = 'Cover Marker',
    Default = false,
})
S.rushMarker = VisualTab:CreateToggle({
    Name = 'Rush Marker',
    Default = false,
})
S.routeMarker = VisualTab:CreateToggle({
    Name = 'Route Marker',
    Default = false,
})

S.colorCorrectionToggle = VisualTab:CreateToggle({
    Name = 'Color Correction',
    Default = false,
})

task.spawn(function()
    local fx
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.4)
        local lighting = game:GetService('Lighting')
        if S.colorCorrectionToggle and S.colorCorrectionToggle.Value then
            if not fx then
                fx = lighting:FindFirstChild('YuriCC')
                if not fx then
                    fx = Instance.new('ColorCorrectionEffect')
                    fx.Name = 'YuriCC'
                    fx.Saturation = 0.15
                    fx.Contrast = 0.08
                    fx.Parent = lighting
                end
            end
            fx.Enabled = true
        elseif fx then
            fx.Enabled = false
        end
    end
end)

S.ambientToggle = VisualTab:CreateToggle({
    Name = 'Custom Ambient',
    Default = false,
})
S.sunRaysToggle = VisualTab:CreateToggle({
    Name = 'Sun Rays',
    Default = false,
})
S.cloudsToggle = VisualTab:CreateToggle({
    Name = 'Clouds',
    Default = false,
})

task.spawn(function()
    local hlCover, hlRush, routeBeam, ra0, ra1
    S.clearHL = function(h)
        if h then pcall(function() h:Destroy() end) end
        return nil
    end
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')

        if S.coverMarker and S.coverMarker.Value and hrp then
            local best, bd = nil, 55
            for _, plr in ipairs(players:GetPlayers()) do
                if plr == player then continue end
                if player.Team and plr.Team and plr.Team == player.Team then continue end
                local oc = plr.Character
                if oc and not oc:FindFirstChild('Football') then
                    local thrp = oc:FindFirstChild('HumanoidRootPart')
                    if thrp then
                        local d = (thrp.Position - hrp.Position).Magnitude
                        if d < bd then bd = d best = oc end
                    end
                end
            end
            if best then
                if not hlCover or hlCover.Adornee ~= best then
                    hlCover = S.clearHL(hlCover)
                    local h = Instance.new('Highlight')
                    h.Adornee = best
                    h.FillColor = Color3.fromRGB(80, 160, 255)
                    h.OutlineColor = Color3.fromRGB(200, 230, 255)
                    h.FillTransparency = 0.6
                    h.Parent = best
                    hlCover = h
                end
            else
                hlCover = S.clearHL(hlCover)
            end
        else
            hlCover = S.clearHL(hlCover)
        end

        if S.rushMarker and S.rushMarker.Value then
            local best = nil
            for _, plr in ipairs(players:GetPlayers()) do
                if plr == player then continue end
                local oc = plr.Character
                if oc and oc:FindFirstChild('Football') then best = oc break end
            end
            if best then
                if not hlRush or hlRush.Adornee ~= best then
                    hlRush = S.clearHL(hlRush)
                    local h = Instance.new('Highlight')
                    h.Adornee = best
                    h.FillColor = Color3.fromRGB(255, 90, 60)
                    h.OutlineColor = Color3.fromRGB(255, 200, 150)
                    h.FillTransparency = 0.55
                    h.Parent = best
                    hlRush = h
                end
            else
                hlRush = S.clearHL(hlRush)
            end
        else
            hlRush = S.clearHL(hlRush)
        end

        local tgt = rawget(_G, 'YuriTarget') or (type(target) == 'userdata' and target) or nil
        if S.routeMarker and S.routeMarker.Value and type(target) == 'userdata' and target and target.Character and hrp then
            local thrp = target.Character:FindFirstChild('HumanoidRootPart')
            if thrp then
                if not routeBeam then
                    ra0 = Instance.new('Attachment')
                    ra0.Parent = hrp
                    ra1 = Instance.new('Attachment')
                    ra1.Parent = thrp
                    routeBeam = Instance.new('Beam')
                    routeBeam.Attachment0 = ra0
                    routeBeam.Attachment1 = ra1
                    routeBeam.Width0 = 0.2
                    routeBeam.Width1 = 0.2
                    routeBeam.Color = ColorSequence.new(Color3.fromRGB(245, 230, 200))
                    routeBeam.FaceCamera = true
                    routeBeam.Parent = workspace.Terrain
                else
                    ra0.Parent = hrp
                    ra1.Parent = thrp
                    routeBeam.Enabled = true
                end
            end
        else
            if routeBeam then pcall(function() routeBeam:Destroy() end) routeBeam = nil end
            if ra0 then pcall(function() ra0:Destroy() end) ra0 = nil end
            if ra1 then pcall(function() ra1:Destroy() end) ra1 = nil end
        end

        local lighting = game:GetService('Lighting')
        if S.ambientToggle and S.ambientToggle.Value then
            pcall(function()
                lighting.Ambient = Color3.fromRGB(120, 120, 130)
                lighting.OutdoorAmbient = Color3.fromRGB(140, 140, 150)
            end)
        end
        if S.sunRaysToggle and S.sunRaysToggle.Value then
            pcall(function()
                if not lighting:FindFirstChild('YuriSunRays') then
                    local sr = Instance.new('SunRaysEffect')
                    sr.Name = 'YuriSunRays'
                    sr.Intensity = 0.15
                    sr.Parent = lighting
                end
            end)
        else
            pcall(function()
                local sr = lighting:FindFirstChild('YuriSunRays')
                if sr then sr:Destroy() end
            end)
        end
        if S.cloudsToggle and S.cloudsToggle.Value then
            pcall(function()
                local clouds = workspace.Terrain:FindFirstChildOfClass('Clouds')
                if not clouds then
                    clouds = Instance.new('Clouds')
                    clouds.Parent = workspace.Terrain
                end
                clouds.Cover = 0.55
                clouds.Density = 0.4
            end)
        end
    end
end)


-- Cons update: Shiny Helmet

S.uniformExtras = VisualTab:CreateToggle({
    Name = 'Uniform Parts Tint',
    Default = false,
})
S.uniformPartColor = VisualTab:CreateDropdown({
    Name = 'Part Color',
    Options = {'White', 'Black', 'Red', 'Blue', 'Green', 'Gold'},
    Default = 'White',
})
-- Cosmetics below are CLIENT ONLY.
-- FF3 owns real jersey name/number server-side; we never FireServer for name.
S.jerseyNameSpoof = VisualTab:CreateToggle({
    Name = 'Jersey Name (Client Only)',
    Default = false,
    Tip = 'Local text only. FF3 overwrites real jersey name on server — not a script bug.',
})
S.jerseyNameText = VisualTab:CreateDropdown({
    Name = 'Jersey Name Text',
    Options = {'Yuri', 'YURI', 'Custom'},
    Default = 'Yuri',
})
S.clientSleeves = VisualTab:CreateToggle({
    Name = 'Sleeves Tint (Client)',
    Default = false,
    Tip = 'Client visual only — others will not see this.',
})
S.clientTowel = VisualTab:CreateToggle({
    Name = 'Towel Tint (Client)',
    Default = false,
    Tip = 'Client visual only — others will not see this.',
})
S.celebrationSpoof = VisualTab:CreateToggle({
    Name = 'Celebration Effect',
    Default = false,
})

S.PART_COLS = {
    White = Color3.fromRGB(240, 240, 245),
    Black = Color3.fromRGB(20, 20, 22),
    Red = Color3.fromRGB(200, 40, 40),
    Blue = Color3.fromRGB(40, 80, 200),
    Green = Color3.fromRGB(40, 160, 70),
    Gold = Color3.fromRGB(220, 180, 60),
}


S.yuriEnsureClientNameBillboard = function(char, text)
    local torso = char:FindFirstChild('UpperTorso') or char:FindFirstChild('Torso') or char:FindFirstChild('HumanoidRootPart')
    if not torso then return end
    local bb = torso:FindFirstChild('YuriClientJerseyName')
    if not bb then
        bb = Instance.new('BillboardGui')
        bb.Name = 'YuriClientJerseyName'
        bb.Size = UDim2.fromOffset(120, 28)
        bb.StudsOffset = Vector3.new(0, 1.2, 0)
        bb.AlwaysOnTop = false
        bb.MaxDistance = 80
        bb.Parent = torso
        local tl = Instance.new('TextLabel')
        tl.Name = 'Name'
        tl.BackgroundTransparency = 1
        tl.Size = UDim2.fromScale(1, 1)
        tl.Font = Enum.Font.GothamBold
        tl.TextScaled = true
        tl.TextColor3 = Color3.fromRGB(255, 255, 255)
        tl.TextStrokeTransparency = 0.4
        tl.Parent = bb
    end
    local tl = bb:FindFirstChild('Name')
    if tl then tl.Text = text end
    bb.Enabled = true
end

S.yuriClearClientNameBillboard = function(char)
    if not char then return end
    for _, d in ipairs(char:GetDescendants()) do
        if d.Name == 'YuriClientJerseyName' then pcall(function() d:Destroy() end) end
    end
end

-- also rewrite any client TextLabel on uniform that looks like a name plate (no remotes)
S.yuriTryUniformNameLabels = function(char, text)
    local uniform = char:FindFirstChild('Uniform')
    if not uniform then return end
    for _, d in ipairs(uniform:GetDescendants()) do
        if d:IsA('TextLabel') or d:IsA('TextButton') then
            local n = d.Name:lower()
            if n:find('name') or n:find('player') or n:find('jersey') then
                pcall(function() d.Text = text end)
            end
        end
    end
end

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.35)
        local char = player.Character
        if not char then continue end
        local col = PART_COLS[tostring(S.uniformPartColor and S.uniformPartColor.Value)] or PART_COLS.White

        if S.uniformExtras and S.uniformExtras.Value then
            for _, d in ipairs(char:GetDescendants()) do
                if d:IsA('BasePart') then
                    local n = d.Name:lower()
                    if n:find('pant') or n:find('sock') or n:find('shoe') or n:find('boot') or n:find('jersey') or n:find('shirt') then
                        pcall(function() d.Color = col end)
                    end
                end
            end
        end

        -- sleeves / towel: pure client color, no remotes
        if S.clientSleeves and S.clientSleeves.Value then
            for _, d in ipairs(char:GetDescendants()) do
                if d:IsA('BasePart') then
                    local n = d.Name:lower()
                    if n:find('sleeve') or n:find('arm') and n:find('cloth') then
                        pcall(function() d.Color = col end)
                    end
                end
            end
        end
        if S.clientTowel and S.clientTowel.Value then
            for _, d in ipairs(char:GetDescendants()) do
                if d:IsA('BasePart') then
                    local n = d.Name:lower()
                    if n:find('towel') or n:find('cape') or n:find('rag') then
                        pcall(function() d.Color = col end)
                    end
                end
            end
        end

        if S.jerseyNameSpoof and S.jerseyNameSpoof.Value then
            local text = 'Yuri'
            pcall(function()
                if S.jerseyNameText and S.jerseyNameText.Value then text = tostring(S.jerseyNameText.Value) end
            end)
            if text == 'Custom' then text = 'Yuri' end
            -- do NOT spam Humanoid.DisplayName — FF3 resets it; that looked "broken"
            pcall(function() S.yuriTryUniformNameLabels(char, text) end)
            pcall(function() S.yuriEnsureClientNameBillboard(char, text) end)
        else
            pcall(function() S.yuriClearClientNameBillboard(char) end)
        end

        if S.celebrationSpoof and S.celebrationSpoof.Value and char:FindFirstChild('Football') then
            local hrp = char:FindFirstChild('HumanoidRootPart')
            if hrp and math.abs(hrp.Position.Z) > 140 then
                -- local only; no remote
            end
        end
    end
end)

S.shinyHelmet = VisualTab:CreateToggle({
    Name = 'Shiny Helmet',
    Default = false,
})

S.applyShinyHelmet = function()
    if not S.shinyHelmet.Value then return end
    local char = lp.Character
    if not char then return end
    for _, v in ipairs(char:GetDescendants()) do
        if not v:IsA('BasePart') then continue end
        local parent = v.Parent
        local isHelm = (parent and parent:IsA('Accessory')) or (tostring(v.Name):lower():find('helmet') ~= nil)
        if not isHelm then continue end
        pcall(function()
            v.Material = Enum.Material.Glass
            v.Reflectance = 1
            v.Color = Color3.fromRGB(180, 210, 255)
            if v:IsA('MeshPart') then v.TextureID = '' end
            local mesh = v:FindFirstChildOfClass('SpecialMesh')
            if mesh then mesh.TextureId = '' end
        end)
    end
end

task.spawn(function()
    local conn
    S.hook = function()
        if conn then conn:Disconnect() end
        conn = runService.Heartbeat:Connect(function()
            if S.shinyHelmet.Value then
                pcall(applyShinyHelmet)
            end
        end)
    end
    S.hook()
    lp.CharacterAdded:Connect(function()
        task.wait(0.15)
        if S.shinyHelmet.Value then pcall(applyShinyHelmet) end
    end)
end)


S.jumpSpot = VisualTab:CreateToggle({
    Name = 'Jump Spot',
    Default = false,
})

S.jumpSpotHeight = VisualTab:CreateSlider({
    Name = 'Jump Spot Height',
    Min = 0,
    Max = 8,
    Default = 1.5,
    Increment = 0.1,
})

S.ballTrajectory = VisualTab:CreateToggle({
    Name = 'Ball Path',
    Default = false,
})

S.ballTrajectoryColor = VisualTab:CreateDropdown({
    Name = 'Path Color',
    Options = {'Amber', 'Cyan', 'White', 'Green', 'Cream'},
    Default = 'Cream',
})

S.PATH_COLORS = {
    Amber = Color3.fromRGB(255, 150, 55),
    Cyan = Color3.fromRGB(64, 220, 200),
    White = Color3.fromRGB(240, 240, 245),
    Green = Color3.fromRGB(80, 220, 120),
    Cream = Color3.fromRGB(245, 230, 200),
}


S.livePaths = {} -- [ball] = { parts = {BasePart}, beads = {}, lastPos = Vector3, folder = Folder }
S.jumpMarkers = {} -- [ball] = { ring, land, folder }


S.destroyPath = function(ball)
    local data = livePaths[ball]
    if not data then return end
    pcall(function()
        if data.folder then data.folder:Destroy() end
    end)
    livePaths[ball] = nil
end

S.destroyJump = function(ball)
    local data = jumpMarkers[ball]
    if not data then return end
    pcall(function()
        if data.folder then data.folder:Destroy() end
    end)
    jumpMarkers[ball] = nil
end

S.predictLanding = function(pos, vel)
    local gravity = Vector3.new(0, -28, 0)
    local dt = 1 / 60
    local p, v = pos, vel
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {lp.Character}
    for _ = 1, 400 do
        local nextP = p + v * dt + 0.5 * gravity * dt * dt
        v = v + gravity * dt
        if v.Y < 0 then
            local hit = workspace:Raycast(p, nextP - p + Vector3.new(0, -3, 0), params)
            if hit then
                return hit.Position
            end
        end
        if nextP.Y < 0 then
            return Vector3.new(nextP.X, 0, nextP.Z)
        end
        p = nextP
    end
    return p
end

S.ensureJumpMarker = function(ball, landPos)
    local h = (S.jumpSpotHeight and tonumber(S.jumpSpotHeight.Value)) or 1.5
    local data = jumpMarkers[ball]
    if not data then
        local folder = Instance.new('Folder')
        folder.Name = 'YuriJumpSpot'
        folder.Parent = workspace.Terrain

        local ring = Instance.new('Part')
        ring.Name = 'JumpRing'
        ring.Anchored = true
        ring.CanCollide = false
        ring.CanQuery = false
        ring.Material = Enum.Material.Neon
        ring.Color = Color3.fromRGB(245, 230, 200)
        ring.Transparency = 0.25
        ring.Size = Vector3.new(4.2, 0.12, 4.2)
        ring.Shape = Enum.PartType.Cylinder
        ring.CFrame = CFrame.new(landPos + Vector3.new(0, h, 0)) * CFrame.Angles(0, 0, math.rad(90))
        ring.Parent = folder

        local land = Instance.new('Part')
        land.Name = 'LandingRing'
        land.Anchored = true
        land.CanCollide = false
        land.CanQuery = false
        land.Material = Enum.Material.ForceField
        land.Color = Color3.fromRGB(255, 255, 255)
        land.Transparency = 0.4
        land.Size = Vector3.new(2.4, 0.08, 2.4)
        land.Shape = Enum.PartType.Cylinder
        land.CFrame = CFrame.new(landPos + Vector3.new(0, 0.05, 0)) * CFrame.Angles(0, 0, math.rad(90))
        land.Parent = folder

        data = { folder = folder, ring = ring, land = land }
        jumpMarkers[ball] = data
    end
    local h = (S.jumpSpotHeight and tonumber(S.jumpSpotHeight.Value)) or 1.5
    data.ring.CFrame = CFrame.new(landPos + Vector3.new(0, h, 0)) * CFrame.Angles(0, 0, math.rad(90))
    data.land.CFrame = CFrame.new(landPos + Vector3.new(0, 0.05, 0)) * CFrame.Angles(0, 0, math.rad(90))
end

S.ensurePath = function(ball)
    local data = livePaths[ball]
    if data then return data end
    local folder = Instance.new('Folder')
    folder.Name = 'YuriBallPath'
    folder.Parent = workspace.Terrain
    data = {
        folder = folder,
        segments = {},
        beads = {},
        history = {}, -- fixed world points for beads (do not slide)
        lastPos = ball.Position,
    }
    livePaths[ball] = data
    return data
end

S.addPathSegment = function(data, fromPos, toPos, col)
    local mid = (fromPos + toPos) * 0.5
    local dist = (toPos - fromPos).Magnitude
    if dist < 0.05 then return end
    local part = Instance.new('Part')
    part.Anchored = true
    part.CanCollide = false
    part.CanQuery = false
    part.Material = Enum.Material.Neon
    part.Color = col
    part.Transparency = 0.35
    part.Size = Vector3.new(0.12, 0.12, dist)
    part.CFrame = CFrame.lookAt(mid, toPos)
    part.Parent = data.folder
    table.insert(data.segments, part)
    -- trail cap
    while #data.segments > 48 do
        local old = table.remove(data.segments, 1)
        if old then pcall(function() old:Destroy() end) end
    end
end

-- path loop
runService.Heartbeat:Connect(function()
    if (yuriMobile or yuriAndroid) and ((_yuriFrame or 0) % S.yuriPathEvery()) ~= 0 then return end
    local pathOn = S.ballTrajectory and S.ballTrajectory.Value
    local jumpOn = S.jumpSpot and S.jumpSpot.Value
    if not pathOn and not jumpOn then
        for b in pairs(livePaths) do S.destroyPath(b) end
        for b in pairs(jumpMarkers) do S.destroyJump(b) end
        return
    end

    local col = PATH_COLORS[tostring(S.ballTrajectoryColor and S.ballTrajectoryColor.Value)] or PATH_COLORS.Cream
    local seen = {}

    for _, v in ipairs(workspace:GetChildren()) do
        if not v:IsA('BasePart') or v.Name ~= 'Football' then continue end
        local vel = v.AssemblyLinearVelocity
        local speed = vel.Magnitude
                local mine = false
        pcall(function()
            if lp.Character and v:IsDescendantOf(lp.Character) then mine = true end
            if v:GetAttribute('LocalAimbotBall') then mine = true end
        end)
        if speed < 1.2 and not mine and v.Position.Y < 3 then continue end

        seen[v] = true

        if pathOn then
            local data = S.ensurePath(v)
            local pos = v.Position
            local last = data.lastPos or pos
            if (pos - last).Magnitude > 0.15 then
                S.addPathSegment(data, last, pos, col)
                data.lastPos = pos
                                if #data.history == 0 or (pos - data.history[#data.history]).Magnitude > 2.5 then
                    table.insert(data.history, pos)
                    local bead = Instance.new('Part')
                    bead.Shape = Enum.PartType.Ball
                    bead.Size = Vector3.new(0.35, 0.35, 0.35)
                    bead.Anchored = true
                    bead.CanCollide = false
                    bead.CanQuery = false
                    bead.Material = Enum.Material.Neon
                    bead.Color = col
                    bead.Transparency = 0.2
                    bead.Position = pos -- fixed; does not parent to ball
                    bead.Parent = data.folder
                    table.insert(data.beads, bead)
                    while #data.beads > 20 do
                        local ob = table.remove(data.beads, 1)
                        if ob then pcall(function() ob:Destroy() end) end
                    end
                    while #data.history > 20 do
                        table.remove(data.history, 1)
                    end
                end
            end
            -- live prediction tip (ahead of ball)
            if speed > 2 then
                local pred = pos + vel * 0.55 + Vector3.new(0, -28 * 0.55 * 0.55 * 0.5, 0)
                S.addPathSegment(data, pos, pred, col)
            end
        end

        if jumpOn and speed > 2 then
            local land = S.predictLanding(v.Position, vel)
            S.ensureJumpMarker(v, land)
        elseif jumpOn and jumpMarkers[v] and speed <= 2 then
            S.destroyJump(v)
        end
    end

    for b in pairs(livePaths) do
        if not seen[b] or not b.Parent then S.destroyPath(b) end
    end
    for b in pairs(jumpMarkers) do
        if not seen[b] or not b.Parent then S.destroyJump(b) end
    end
end)

S.throwSpot = VisualTab:CreateToggle({
    Name = 'Throw Spot',
    Default = false,
})
    
    workspace.ChildAdded:Connect(function(v)
        if not S.throwSpot.Value then return end
    if not v:IsA('BasePart') or v.Name ~= 'Football' then return end

    task.wait()

    local pos = v.Position
    local vel = v.AssemblyLinearVelocity
    local gravity = Vector3.new(0, -28, 0)

    local positions = {}
    local parts = {}

    local dt = 0.05
    local maxTime = 8

    local lastPos = pos
    local spawnY = pos.Y

    for t = 0, maxTime, dt do
        local projectilePos = pos + (vel * t) + (0.5 * gravity * t * t)

        table.insert(positions, projectilePos)

        if projectilePos.Y < spawnY then
            break
        end

        local ray = workspace:Raycast(lastPos, projectilePos - lastPos)
        if ray then
            positions[#positions] = ray.Position
            break
        end

        lastPos = projectilePos
    end

    local endPos = positions[#positions]
    if not endPos then return end

    local posPart = Instance.new('Part', workspace.Terrain)
    posPart.Anchored = true
    posPart.CanCollide = false
    posPart.CastShadow = false
    posPart.Size = Vector3.new(3, 3, 3)
    posPart.Shape = Enum.PartType.Ball
    posPart.Color = Color3.fromRGB(0, 0, 0)
    posPart.Position = endPos

    for i = 1, #positions - 1 do
        local p0 = positions[i]
        local p1 = positions[i + 1]

        local beamPart = Instance.new('Part', workspace.Terrain)
        beamPart.Anchored = true
        beamPart.CanCollide = false
        beamPart.CastShadow = false
        beamPart.Material = Enum.Material.Neon
        beamPart.Color = Color3.fromRGB(255, 255, 255)

        local dist = (p1 - p0).Magnitude

        beamPart.Size = Vector3.new(0.4, 0.4, dist)
        beamPart.CFrame = CFrame.lookAt((p0 + p1) / 2, p1)

        table.insert(parts, beamPart)
    end

    task.spawn(function()
        local speed = math.max(vel.Magnitude, 1)
        local delayTime = math.clamp(300 / speed, 0.01, 0.04)

        for _, part in next, parts do
            task.wait(delayTime)

            if part.Parent then
                part:Destroy()
            end
        end

        if posPart.Parent then
            posPart:Destroy()
        end
    end)
end)
    
VisualTab:CreateDivider()
    

S.customUniform = VisualTab:CreateToggle({
    Name = 'Custom Uniform',
    Default = false,
})

S.uniformColor = VisualTab:CreateDropdown({
    Name = 'Uniform Accent',
    Options = {'Default', 'Cyan', 'Amber', 'Red', 'Blue', 'White', 'Black'},
    Default = 'Default',
})

S.UNIFORM_COLORS = {
    Default = nil,
    Cyan = Color3.fromRGB(64, 220, 200),
    Amber = Color3.fromRGB(255, 150, 55),
    Red = Color3.fromRGB(220, 60, 60),
    Blue = Color3.fromRGB(50, 100, 220),
    White = Color3.fromRGB(240, 240, 245),
    Black = Color3.fromRGB(25, 25, 28),
}


task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.35)
        if not S.customUniform or not S.customUniform.Value then continue end
        local character = player.Character
        if not character then continue end
        local uniform = character:FindFirstChild('Uniform')
        if not uniform then continue end
        local col = UNIFORM_COLORS[tostring(S.uniformColor.Value)] 
        if not col then continue end
        for _, v in ipairs(uniform:GetDescendants()) do
            if v:IsA('BasePart') then
                pcall(function()
                    v.Color = col
                end)
            end
        end
    end
end)


S.enableGloves = VisualTab:CreateToggle({
    Name = 'Enable Uniform Gloves',
    Default = true,
})
S.noGloves = VisualTab:CreateToggle({
    Name = 'No Gloves',
    Default = false,
    Tip = 'Client hide gloves.',
})
S.toggleGloves = VisualTab:CreateToggle({
    Name = 'Toggle Gloves',
    Default = true,
    Tip = 'On = show gloves, Off = hide (same as No Gloves inverted).',
})
S.serverGloveRequest = VisualTab:CreateToggle({
    Name = 'Server Glove Request',
    Default = false,
    Tip = 'Fires FF3 customization remote. Leave OFF if you get bans / desync.',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.35)
        local hide = (S.noGloves and S.noGloves.Value) or (S.toggleGloves and S.toggleGloves.Value == false)
        local char = player.Character
        if not char then continue end
        for _, v in ipairs(char:GetDescendants()) do
            if v:IsA('BasePart') or v:IsA('Decal') or v:IsA('Texture') or v:IsA('MeshPart') then
                local n = string.lower(v.Name)
                if n:find('glove') or n:find('hand') and n:find('acc') then
                    pcall(function()
                        if v:IsA('BasePart') or v:IsA('MeshPart') then
                            v.Transparency = hide and 1 or 0
                            v.LocalTransparencyModifier = hide and 1 or 0
                        else
                            v.Transparency = hide and 1 or 0
                        end
                    end)
                end
            end
        end
    end
end)
S.noHelmet = VisualTab:CreateToggle({
    Name = 'No Helmet',
    Default = false,
})
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.3)
        pcall(function()
            if S.noGloves and S.noGloves.Value and S.enableGloves then S.enableGloves.Value = false end
        end)
        pcall(function()
            if not S.noHelmet or not S.noHelmet.Value then return end
            local char = player.Character
            if not char then return end
            for _, a in ipairs(char:GetChildren()) do
                if a:IsA('Accessory') then
                    local n = a.Name:lower()
                    if n:find('helmet') or n:find('helm') then
                        for _, p in ipairs(a:GetDescendants()) do
                            if p:IsA('BasePart') then p.Transparency = 1 end
                        end
                    end
                end
            end
        end)
    end
end)

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()

        local character = player.Character
        if not character then continue end

        local uniform = character:FindFirstChild('Uniform')
        if not uniform then continue end

        local gloveVisible

        for _, v in next, uniform:GetDescendants() do
            if not v:IsA('BasePart') then continue end
            if not v.Name:lower():find('glove') then continue end

            gloveVisible = v.Transparency == 0
            break
        end

        if gloveVisible == nil then continue end

        -- Prefer CLIENT transparency only. FF3 customization remotes are noisy / AC sensitive.
        -- Optional server toggle stays OFF unless user enables Server Glove Request.
        local wantOn = S.enableGloves and S.enableGloves.Value and not (S.noGloves and S.noGloves.Value)
        for _, v in next, uniform:GetDescendants() do
            if v:IsA('BasePart') and v.Name:lower():find('glove') then
                pcall(function()
                    v.Transparency = wantOn and 0 or 1
                    v.LocalTransparencyModifier = wantOn and 0 or 1
                end)
            end
        end
        if S.serverGloveRequest and S.serverGloveRequest.Value then
            if wantOn and not gloveVisible then
                pcall(function()
                    replicatedStorage.Remotes.CharacterSoundEvent:FireServer('Game', 'Customization', 'Toggle', 'LeftGlove')
                    replicatedStorage.Remotes.CharacterSoundEvent:FireServer('Game', 'Customization', 'Toggle', 'RightGlove')
                end)
            elseif (not wantOn) and gloveVisible then
                pcall(function()
                    replicatedStorage.Remotes.CharacterSoundEvent:FireServer('Game', 'Customization', 'Toggle', 'LeftGlove')
                    replicatedStorage.Remotes.CharacterSoundEvent:FireServer('Game', 'Customization', 'Toggle', 'RightGlove')
                end)
            end
        end
    end
end)

VisualTab:CreateDivider()
    
S.noBallTrail = VisualTab:CreateToggle({
    Name = 'No Ball Trail',
    Default = false,
})

S.stripBallTrails = function(root)
    if not root then return end
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA('Trail') or d:IsA('Beam') and d.Name:lower():find('trail') then
            pcall(function() d:Destroy() end)
        end
    end
    if root:IsA('BasePart') then
        local t = root:FindFirstChildOfClass('Trail')
        if t then pcall(function() t:Destroy() end) end
    end
end

workspace.ChildAdded:Connect(function(v)
    if not S.noBallTrail or not S.noBallTrail.Value then return end
    if v.Name == 'Football' or (v:IsA('BasePart') and v.Name == 'Football') then
        task.defer(stripBallTrails, v)
    end
end)

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.35)
        if not S.noBallTrail or not S.noBallTrail.Value then continue end
        for _, v in ipairs(workspace:GetChildren()) do
            if v.Name == 'Football' then S.stripBallTrails(v) end
        end
        for _, plr in ipairs(players:GetPlayers()) do
            local c = plr.Character
            if c then
                local fb = c:FindFirstChild('Football')
                if fb then S.stripBallTrails(fb) end
            end
        end
    end
end)

S.stadiumParts = {}


pcall(function()
    local stad = workspace:FindFirstChild('Models') and workspace.Models:FindFirstChild('Stadium')
    if not stad then return end
    for _, v in next, stad:GetDescendants() do
        if not v:IsA('BasePart') then continue end
        stadiumParts[#stadiumParts + 1] = {
            Part = v,
            Transparency = v.Transparency,
            CanCollide = v.CanCollide
        }
    end
end)

S.hideStadium = VisualTab:CreateToggle({
    Name = 'Hide Stadium',
    Default = false,
    Callback = function(v)
        for _, p in next, stadiumParts do
            pcall(function()
                p.Part.Transparency = v and 1 or p.Transparency
                p.Part.CanCollide = v and false or p.CanCollide
            end)
        end
    end
})

S.christmasMode = VisualTab:CreateToggle({
    Name = 'Christmas Mode (Lag Saver)',
    Default = false,
    Tip = 'Disables heavy world effects / decor for better FPS (Cons-style lag help).',
    Callback = function(on)
        pcall(function()
            local lighting = game:GetService('Lighting')
            if on then
                S._xmasBackup = S._xmasBackup or {}
                S._xmasBackup.GlobalShadows = lighting.GlobalShadows
                S._xmasBackup.EnvironmentDiffuseScale = lighting.EnvironmentDiffuseScale
                S._xmasBackup.EnvironmentSpecularScale = lighting.EnvironmentSpecularScale
                lighting.GlobalShadows = false
                lighting.EnvironmentDiffuseScale = 0
                lighting.EnvironmentSpecularScale = 0
                for _, v in ipairs(workspace:GetDescendants()) do
                    if v:IsA('ParticleEmitter') or v:IsA('Trail') or v:IsA('Smoke') or v:IsA('Fire') or v:IsA('Sparkles') then
                        if v.Enabled then
                            S._xmasBackup.particles = S._xmasBackup.particles or {}
                            table.insert(S._xmasBackup.particles, v)
                            v.Enabled = false
                        end
                    end
                end
                pcall(function()
                    settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
                end)
            else
                local b = S._xmasBackup
                if b then
                    if b.GlobalShadows ~= nil then lighting.GlobalShadows = b.GlobalShadows end
                    if b.EnvironmentDiffuseScale ~= nil then lighting.EnvironmentDiffuseScale = b.EnvironmentDiffuseScale end
                    if b.EnvironmentSpecularScale ~= nil then lighting.EnvironmentSpecularScale = b.EnvironmentSpecularScale end
                    if b.particles then
                        for _, p in ipairs(b.particles) do
                            pcall(function() p.Enabled = true end)
                        end
                    end
                end
                S._xmasBackup = nil
            end
        end)
    end,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(2)
        if not S.hideStadium or not S.hideStadium.Value then continue end
        for _, p in next, stadiumParts do
            pcall(function()
                if p.Part and p.Part.Parent then
                    p.Part.Transparency = 1
                    p.Part.CanCollide = false
                end
            end)
        end
    end
end)


S.jerseyChanger = VisualTab:CreateToggle({
    Name = 'Jersey Number Tint (Client)',
    Default = false,
})

S.jerseyTint = VisualTab:CreateDropdown({
    Name = 'Jersey Tint',
    Options = {'Amber', 'Cyan', 'White', 'Red'},
    Default = 'Amber',
})

task.spawn(function()
    local cols = {
        Amber = Color3.fromRGB(255, 150, 55),
        Cyan = Color3.fromRGB(64, 220, 200),
        White = Color3.fromRGB(240, 240, 245),
        Red = Color3.fromRGB(220, 60, 60),
    }
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.4)
        if not S.jerseyChanger.Value then continue end
        local char = player.Character
        if not char then continue end
        local uniform = char:FindFirstChild('Uniform')
        if not uniform then continue end
        local col = cols[tostring(S.jerseyTint.Value)] or cols.Amber
        for _, v in ipairs(uniform:GetDescendants()) do
            if v:IsA('BasePart') and (v.Name:lower():find('number') or v.Name:lower():find('digit') or v.Name:lower():find('jersey')) then
                pcall(function() v.Color = col end)
            end
        end
    end
end)


S.customFOV = VisualTab:CreateToggle({
    Name = 'Custom FOV',
    Default = false,
})

S.fovValue = VisualTab:CreateSlider({
    Name = 'FOV Value',
    Min = 50,
    Max = 120,
    Default = 70,
    Increment = 1,
})

S.unlockCameraZoom = VisualTab:CreateToggle({
    Name = 'Unlock Camera Zoom',
    Default = false,
})


S.trajectoryType = VisualTab:CreateDropdown({
    Name = 'Trajectory Type',
    Options = {'Beam', 'Dots', 'Both'},
    Default = 'Beam',
})

S.trajectoryPartSpacing = VisualTab:CreateSlider({
    Name = 'Trajectory Part Spacing',
    Min = 0.05,
    Max = 1,
    Default = 0.15,
    Increment = 0.05,
})
S.trajectoryColor = VisualTab:CreateDropdown({
    Name = 'Trajectory Color',
    Options = {'Amber', 'Cyan', 'White', 'Red', 'Green'},
    Default = 'Amber',
})

S.ballESP = VisualTab:CreateToggle({
    Name = 'Highlight Ball',
    Default = false,
})

task.spawn(function()
    local ballHighlights = {}
    pcall(function()
        local cam = workspace.CurrentCamera
        if cam then cam.FieldOfView = 70 end
    end)
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        local cam = workspace.CurrentCamera
        if S.customFOV.Value and cam then
            cam.FieldOfView = tonumber(S.fovValue.Value) or 70
        end
        if S.unlockCameraZoom.Value then
            local char = player.Character
            local hum = char and char:FindFirstChildOfClass('Humanoid')
            if hum then
                pcall(function()
                    hum.CameraOffset = Vector3.zero
                end)
            end
            pcall(function()
                player.CameraMaxZoomDistance = 128
                player.CameraMinZoomDistance = 0.5
            end)
        end
        if S.ballESP.Value then
            local seen = {}
            for _, v in ipairs(workspace:GetChildren()) do
                if v:IsA('BasePart') and v.Name == 'Football' then
                    local held = v.Parent and v.Parent:FindFirstChildOfClass('Humanoid')
                    if held then
                        if ballHighlights[v] then
                            pcall(function() ballHighlights[v]:Destroy() end)
                            ballHighlights[v] = nil
                        end
                    else
                        seen[v] = true
                        if not ballHighlights[v] then
                            local h = Instance.new('Highlight')
                            h.Adornee = v
                            h.FillColor = Color3.fromRGB(255, 170, 60)
                            h.OutlineColor = Color3.fromRGB(255, 220, 120)
                            h.FillTransparency = 0.5
                            h.Parent = v
                            ballHighlights[v] = h
                        end
                    end
                end
            end
            for b, h in pairs(ballHighlights) do
                if not seen[b] or not b.Parent then
                    pcall(function() h:Destroy() end)
                    ballHighlights[b] = nil
                end
            end
        else
            for b, h in pairs(ballHighlights) do
                pcall(function() h:Destroy() end)
                ballHighlights[b] = nil
            end
        end
    end
end)


VisualTab:CreateDivider()

S.lighting = game:GetService('Lighting')

S.ApplySkyBox = function(name)
    for _, v in next, lighting:GetChildren() do
        if v:IsA("Sky") or v:IsA("PostEffect") or v:IsA("Atmosphere") then
            v:Destroy()
        end
    end

    if name == "Golden Twilight" then
        local Sky = Instance.new("Sky")
        Sky.Name = name
        Sky.Parent = lighting
        Sky.SkyboxBk = "rbxassetid://541743453"
        Sky.SkyboxDn = "rbxassetid://541743443"
        Sky.SkyboxFt = "rbxassetid://541743446"
        Sky.SkyboxLf = "rbxassetid://541743436"
        Sky.SkyboxRt = "rbxassetid://541743435"
        Sky.SkyboxUp = "rbxassetid://541743441"

    elseif name == "Infernal Horizon" then
        local Sky = Instance.new("Sky")
        Sky.Name = name
        Sky.Parent = lighting
        Sky.SkyboxBk = "http://www.roblox.com/asset/?id=169210090"
        Sky.SkyboxDn = "http://www.roblox.com/asset/?id=169210108"
        Sky.SkyboxFt = "http://www.roblox.com/asset/?id=169210121"
        Sky.SkyboxLf = "http://www.roblox.com/asset/?id=169210133"
        Sky.SkyboxRt = "http://www.roblox.com/asset/?id=169210143"
        Sky.SkyboxUp = "http://www.roblox.com/asset/?id=169210149"
        Sky.StarCount = 100
        Sky.SunTextureId = " "

        local BlurEffect = Instance.new("BlurEffect")
        BlurEffect.Parent = lighting
        BlurEffect.Size = 6

        local ColorCorrectionEffect = Instance.new("ColorCorrectionEffect")
        ColorCorrectionEffect.Parent = lighting
        ColorCorrectionEffect.Brightness = 0.01
        ColorCorrectionEffect.Contrast = 0.15
        ColorCorrectionEffect.Saturation = 0.4
        ColorCorrectionEffect.TintColor = Color3.new(0.815686, 0.776471, 0.690196)

    elseif name == "Nebula Peaks" then
        local Sky = Instance.new("Sky")
        Sky.Name = name
        Sky.Parent = lighting
        Sky.CelestialBodiesShown = false
        Sky.SkyboxBk = "http://www.roblox.com/asset/?id=17124357467"
        Sky.SkyboxDn = "http://www.roblox.com/asset/?id=17124359797"
        Sky.SkyboxFt = "http://www.roblox.com/asset/?id=17124362093"
        Sky.SkyboxLf = "http://www.roblox.com/asset/?id=17124365127"
        Sky.SkyboxRt = "http://www.roblox.com/asset/?id=17124367200"
        Sky.SkyboxUp = "http://www.roblox.com/asset/?id=17124369657"

        local cc = Instance.new("ColorCorrectionEffect")
        cc.Parent = lighting
        cc.Brightness = 0.1
        cc.Contrast = 0.3
        cc.Saturation = 0.2
        cc.TintColor = Color3.fromRGB(140, 190, 255)

        local bloom = Instance.new("BloomEffect")
        bloom.Parent = lighting
        bloom.Intensity = 1.2
        bloom.Threshold = 0.8
        bloom.Size = 56

        local atmosphere = Instance.new("Atmosphere")
        atmosphere.Parent = lighting
        atmosphere.Density = 0.25
        atmosphere.Offset = 0.2
        atmosphere.Glare = 0.3
        atmosphere.Haze = 1
        atmosphere.Color = Color3.fromRGB(80, 110, 150)
        atmosphere.Decay = Color3.fromRGB(25, 30, 35)

    elseif name == "Rose Glow" then
        local Sky = Instance.new("Sky")
        Sky.Name = name
        Sky.Parent = lighting
        Sky.CelestialBodiesShown = false
        Sky.SkyboxBk = "http://www.roblox.com/asset/?id=109305193"
        Sky.SkyboxDn = "http://www.roblox.com/asset?id=58372722"
        Sky.SkyboxFt = "http://www.roblox.com/asset/?id=109305200"
        Sky.SkyboxLf = "http://www.roblox.com/asset/?id=109305185"
        Sky.SkyboxRt = "http://www.roblox.com/asset/?id=109305189"
        Sky.SkyboxUp = "http://www.roblox.com/asset/?id=109305207"

    elseif name == "Night Sky" then
        local Sky = Instance.new("Sky")
        Sky.Name = name
        Sky.Parent = lighting
        Sky.CelestialBodiesShown = false
        Sky.SkyboxBk = "http://www.roblox.com/Asset/?ID=12064107"
        Sky.SkyboxDn = "http://www.roblox.com/Asset/?ID=12064152"
        Sky.SkyboxFt = "http://www.roblox.com/Asset/?ID=12064121"
        Sky.SkyboxLf = "http://www.roblox.com/Asset/?ID=12063984"
        Sky.SkyboxRt = "http://www.roblox.com/Asset/?ID=12064115"
        Sky.SkyboxUp = "http://www.roblox.com/Asset/?ID=12064131"
        Sky.StarCount = 0

    elseif name == "Northern Lights" then
        local Sky = Instance.new("Sky")
        Sky.Name = name
        Sky.Parent = lighting
        Sky.CelestialBodiesShown = false
        Sky.SkyboxBk = "http://www.roblox.com/asset/?id=16563478983"
        Sky.SkyboxDn = "http://www.roblox.com/asset/?id=16563481302"
        Sky.SkyboxFt = "http://www.roblox.com/asset/?id=16563484084"
        Sky.SkyboxLf = "http://www.roblox.com/asset/?id=16563485362"
        Sky.SkyboxRt = "http://www.roblox.com/asset/?id=16563487078"
        Sky.SkyboxUp = "http://www.roblox.com/asset/?id=16563489821"
    end
end

S.skyNames = {'Golden Twilight', 'Infernal Horizon', 'Nebula Peaks', 'Rose Glow', 'Night Sky', 'Northern Lights'}


for _, skyName in next, skyNames do
    VisualTab:CreateButton({
        Name = skyName .. skyName .. ' skybox.',
        Callback = function()
            S.ApplySkyBox(skyName)
        end
    })
end

-- defense
local DefenseTab = Window:CreateTab({ Name = 'Defense', Icon = 'rbxassetid://14939023862' })
pcall(function() DefenseTab:CreateSection({ Name = 'General' }) end)

S.kickBlockEnhancer = DefenseTab:CreateToggle({
    Name = 'Kick Block Enhancer',
    Default = false,
    Tip = 'Extends block window on FG/PAT only (other team).',
})
S.popEnhancer = DefenseTab:CreateToggle({
    Name = 'Pop Enhancer',
    Default = false,
})
S.popEnhancerPower = DefenseTab:CreateSlider({
    Name = 'Pop Power',
    Min = 1,
    Max = 50,
    Default = 18,
    Increment = 1,
})


S.tpTackle = DefenseTab:CreateToggle({
    Name = 'TP Tackle',
    Default = false,
})
S.tpTackleRange = DefenseTab:CreateSlider({
    Name = 'TP Tackle Range',
    Min = 5,
    Max = 30,
    Default = 14,
    Increment = 0.5,
})


S.guardAutoJump = DefenseTab:CreateToggle({
    Name = 'Guard Auto Jump',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.08)
        if not S.guardAutoJump or not S.guardAutoJump.Value then continue end
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end
        for _, ball in ipairs(workspace:GetChildren()) do
            if ball:IsA('BasePart') and ball.Name == 'Football' then
                local d = (ball.Position - hrp.Position).Magnitude
                if d < 18 and ball.Position.Y > hrp.Position.Y + 3 then
                    pcall(function()
                        hum.Jump = true
                        hum:ChangeState(Enum.HumanoidStateType.Jumping)
                    end)
                    break
                end
            end
        end
    end
end)


S.coverCushion = DefenseTab:CreateSlider({
    Name = 'Coverage Cushion',
    Min = 0,
    Max = 12,
    Default = 3,
    Increment = 0.5,
})
S.coverPRDepth = DefenseTab:CreateSlider({
    Name = 'PR Depth',
    Min = 5,
    Max = 40,
    Default = 18,
    Increment = 1,
})
S.coverReaction = DefenseTab:CreateSlider({
    Name = 'Coverage Reaction',
    Min = 0,
    Max = 0.6,
    Default = 0.1,
    Increment = 0.05,
})

S.autoGuardMode = DefenseTab:CreateDropdown({
    Name = 'Auto Guard Mode',
    Options = {'Man', 'Zone', 'Deep'},
    Default = 'Man',
})

UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    if not S.tpTackle or not S.tpTackle.Value then return end
    if input.KeyCode ~= Enum.KeyCode.E and input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
    local char = player.Character
    local hrp = char and char:FindFirstChild('HumanoidRootPart')
    if not hrp then return end
    local best, bd = nil, tonumber(S.tpTackleRange.Value) or 14
    for _, plr in ipairs(players:GetPlayers()) do
        if plr == player then continue end
        local oc = plr.Character
        if not oc or not oc:FindFirstChild('Football') then continue end
        local thrp = oc:FindFirstChild('HumanoidRootPart')
        if not thrp then continue end
        local d = (thrp.Position - hrp.Position).Magnitude
        if d < bd then bd = d best = thrp end
    end
    if best then
        local dir = (best.Position - hrp.Position)
        if dir.Magnitude > 0.1 then
            local step = math.min(dir.Magnitude * 0.55, 10)
            hrp.CFrame = hrp.CFrame + dir.Unit * step
            local look = Vector3.new(dir.X, 0, dir.Z)
            if look.Magnitude > 0.1 then
                hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + look.Unit)
            end
        end
    end
end)


S.blockAura = DefenseTab:CreateToggle({
    Name = 'Block Aura',
    Default = false,
})
S.blockAuraRadius = DefenseTab:CreateSlider({
    Name = 'Block Activation Radius',
    Min = 1,
    Max = 25,
    Default = 10,
    Increment = 0.5,
})
S.blockMultiplier = DefenseTab:CreateSlider({
    Name = 'Block Multiplier',
    Min = 1,
    Max = 5,
    Default = 1,
    Increment = 0.1,
})
S.glidePower = DefenseTab:CreateSlider({
    Name = 'Glide Power',
    Min = 0,
    Max = 40,
    Default = 2,
    Increment = 1,
})
S.showBlockHitbox = DefenseTab:CreateToggle({
    Name = 'Show Block Hitbox',
    Default = false,
})

task.spawn(function()
    local box
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.06)
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end

        local rad = (S.blockAuraRadius and tonumber(S.blockAuraRadius.Value)) or 10
        if S.showBlockHitbox and S.showBlockHitbox.Value then
            if not box then
                box = Instance.new('Part')
                box.Shape = Enum.PartType.Ball
                box.Anchored = true
                box.CanCollide = false
                box.Material = Enum.Material.ForceField
                box.Color = Color3.fromRGB(100, 180, 255)
                box.Transparency = 0.7
                box.Parent = workspace.Terrain
            end
            box.Size = Vector3.new(rad * 2, rad * 2, rad * 2)
            box.Position = hrp.Position
        elseif box then
            pcall(function() box:Destroy() end)
            box = nil
        end

        if S.blockAura and S.blockAura.Value and firetouchinterest then
            local mult = math.floor((S.blockMultiplier and tonumber(S.blockMultiplier.Value)) or 1)
            for _, plr in ipairs(players:GetPlayers()) do
                if plr == player then continue end
                if player.Team and plr.Team and plr.Team == player.Team then continue end
                local thrp = plr.Character and plr.Character:FindFirstChild('HumanoidRootPart')
                if not thrp then continue end
                if (thrp.Position - hrp.Position).Magnitude > rad then continue end
                for _, p in ipairs(char:GetChildren()) do
                    if p:IsA('BasePart') and p.Name:lower():find('block') then
                        for _ = 1, mult do
                            pcall(firetouchinterest, p, thrp, 0)
                            pcall(firetouchinterest, p, thrp, 1)
                        end
                    end
                end
            end
        end

        if S.glidePower and tonumber(S.glidePower.Value) and S.glidePower.Value > 0 then
            local hum = char:FindFirstChildOfClass('Humanoid')
            if hum and hum:GetState() == Enum.HumanoidStateType.Freefall then
                local look = hrp.CFrame.LookVector
                local v = hrp.AssemblyLinearVelocity
                local g = tonumber(S.glidePower.Value) or 0
                hrp.AssemblyLinearVelocity = Vector3.new(look.X * g + v.X * 0.2, v.Y, look.Z * g + v.Z * 0.2)
            end
        end
    end
end)


S.swatReach = DefenseTab:CreateToggle({
    Name = 'Swat Reach',
    Default = false,
})

S.swatReachDistance = DefenseTab:CreateSlider({
    Name = 'Swat Reach Radius',
    Min = 0,
    Max = 25,
    Default = 8,
    Increment = 0.1,
    Suffix = '',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()

        if not S.swatReach.Value then continue end

        local character = player.Character
        if not character then continue end

        local ball = findClosestBall()
        if not ball then continue end

        for _, v in next, character:GetChildren() do
            if v:IsA('BasePart') and v.Name:lower():find('catch') then
                local distance = (ball.Position - v.Position).Magnitude
                if distance < S.swatReachDistance.Value then
                    if v.Size.X > 2 then
                        firetouchinterest(v, ball, 0)
                        firetouchinterest(v, ball, 1)
                    end
                end
            end
        end
    end
end)

DefenseTab:CreateDivider()

S.tackleReach = DefenseTab:CreateToggle({
    Name = 'Extend Tackle Reach',
    Default = false,
})

S.tackleAimbot = DefenseTab:CreateToggle({
    Name = 'Tackle Aimbot',
    Default = false,
})

S.tackleAimbotRange = DefenseTab:CreateSlider({
    Name = 'Tackle Aimbot Distance',
    Min = 0,
    Max = 25,
    Default = 10,
    Increment = 0.1,
    Suffix = '',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()

        local character = player.Character
        if not character then continue end

        if S.tackleReach.Value then
            for _, v in next, players:GetPlayers() do
                if v ~= player and v.Team ~= player.Team and v.Character and v.Character:FindFirstChild('Football') then
                    local bodyParts = {'Torso', 'Head', 'HumanoidRootPart', 'Left Arm', 'Left Leg', 'Right Arm', 'Right Leg'}
                    local randomPart = bodyParts[math.random(1, #bodyParts)]

                    replicatedStorage.Remotes.CharacterSoundEvent:FireServer('Game', 'TackleTouch', randomPart, randomPart)
                end
            end
        end

        if S.tackleAimbot.Value then
            local hrp = character:FindFirstChild('HumanoidRootPart')
            if hrp then
                for _, v in next, players:GetPlayers() do
                    if v == player then continue end
                    if player.Team and v.Team and v.Team == player.Team then continue end
                    local vc = v.Character
                    if not vc or not vc:FindFirstChild('Football') then continue end
                    local thrp = vc:FindFirstChild('HumanoidRootPart')
                    local hum = vc:FindFirstChildOfClass('Humanoid')
                    if not thrp or not hum or hum.WalkSpeed <= 0 then continue end
                    local distance = (thrp.Position - hrp.Position).Magnitude
                    if distance < (tonumber(S.tackleAimbotRange.Value) or 10) then
                        local look = Vector3.new(thrp.Position.X - hrp.Position.X, 0, thrp.Position.Z - hrp.Position.Z)
                        if look.Magnitude > 0.1 then
                            hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + look.Unit)
                        end
                        break
                    end
                end
            end
        end
    end
end)


S.clickTackle = DefenseTab:CreateToggle({
    Name = 'Click Tackle',
    Default = false,
})

S.clickTackleRange = DefenseTab:CreateSlider({
    Name = 'Click Tackle Range',
    Min = 1,
    Max = 30,
    Default = 12,
    Increment = 0.5,
})

task.spawn(function()
    local btn
    S.tryTackle = function()
        if not S.clickTackle or not S.clickTackle.Value then return end
        local carrier = S.nearestCarrier(tonumber(S.clickTackleRange.Value) or 12)
        if not carrier then return end
        local char = lp.Character
        if not char then return end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        local thrp = carrier:FindFirstChild('HumanoidRootPart')
        if not hrp or not thrp then return end
        local look = Vector3.new(thrp.Position.X - hrp.Position.X, 0, thrp.Position.Z - hrp.Position.Z)
        if look.Magnitude > 0.1 then
            hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + look.Unit)
        end
        if firetouchinterest then
            for _, p in ipairs(char:GetChildren()) do
                if p:IsA('BasePart') and (p.Name:lower():find('hand') or p.Name:lower():find('arm') or p.Name:lower():find('tackle')) then
                    pcall(firetouchinterest, p, thrp, 0)
                    pcall(firetouchinterest, p, thrp, 1)
                end
            end
        end
        pcall(function()
            yuriFire('PlayerActions', 'tackle')
            yuriFire('Game', 'Tackle')
        end)
    end
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.3)
        if S.clickTackle and S.clickTackle.Value and UserInputService.TouchEnabled then
            if not btn or not btn.Parent then
                local pg = player:FindFirstChild('PlayerGui') or player:WaitForChild('PlayerGui', 2)
                if not pg then continue end
                local g = pg:FindFirstChild('YuriMobileTackle')
                if not g then
                    g = Instance.new('ScreenGui')
                    g.Name = 'YuriMobileTackle'
                    g.ResetOnSpawn = false
                    g.Parent = pg
                end
                btn = Instance.new('TextButton')
                btn.Size = UDim2.fromOffset(72, 72)
                btn.Position = UDim2.new(1, -90, 0.55, 0)
                btn.BackgroundColor3 = Color3.fromRGB(28, 28, 32)
                btn.Text = 'TACK'
                btn.TextColor3 = Color3.fromRGB(255, 120, 100)
                btn.TextSize = 14
                btn.Font = Enum.Font.GothamBold
                btn.Parent = g
                Instance.new('UICorner', btn).CornerRadius = UDim.new(0, 16)
                btn.MouseButton1Click:Connect(function(...) if S.tryTackle then S.tryTackle(...) elseif tryTackle then tryTackle(...) end end)
            end
            if btn then btn.Visible = true end
        else
            if btn then btn.Visible = false end
        end
    end
end)


S.nearestCarrier = function(maxDist)
    local char = lp.Character
    if not char then return nil end
    local hrp = char:FindFirstChild('HumanoidRootPart')
    if not hrp then return nil end
    local best, bestD = nil, maxDist
    for _, plr in ipairs(players:GetPlayers()) do
        if plr == lp then continue end
        if lp.Team and plr.Team and lp.Team == plr.Team then continue end
        local c = plr.Character
        if not c or not c:FindFirstChild('Football') then continue end
        local thrp = c:FindFirstChild('HumanoidRootPart')
        if not thrp then continue end
        local d = (thrp.Position - hrp.Position).Magnitude
        if d < bestD then
            bestD = d
            best = c
        end
    end
    return best
end

UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    if not S.clickTackle or not S.clickTackle.Value then return end
    if input.UserInputType ~= Enum.UserInputType.MouseButton1
        and input.UserInputType ~= Enum.UserInputType.Touch then
        return
    end
    local carrier = S.nearestCarrier(tonumber(S.clickTackleRange.Value) or 12)
    if not carrier then return end
    local char = lp.Character
    if not char then return end
    local hrp = char:FindFirstChild('HumanoidRootPart')
    local thrp = carrier:FindFirstChild('HumanoidRootPart')
    if not hrp or not thrp then return end
    local look = Vector3.new(thrp.Position.X - hrp.Position.X, 0, thrp.Position.Z - hrp.Position.Z)
    if look.Magnitude > 0.1 then
        hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + look.Unit)
    end
    pcall(function()
        local randomPart = thrp
        replicatedStorage.Remotes.CharacterSoundEvent:FireServer('Game', 'TackleTouch', randomPart, randomPart)
        for _, part in ipairs(char:GetChildren()) do
            if part:IsA('BasePart') and part.Name:lower():find('tackle') then
                if firetouchinterest then
                    firetouchinterest(part, thrp, 0)
                    firetouchinterest(part, thrp, 1)
                end
            end
        end
    end)
end)


-- automatics
local AutomaticsTab = Window:CreateTab({ Name = 'Automatics', Icon = 'rbxassetid://86084882582277' })
pcall(function() AutomaticsTab:CreateSection({ Name = 'Autos' }) end)

S.autoReset = AutomaticsTab:CreateToggle({
    Name = 'Auto Reset',
    Default = false,
})
S.autoFairCatch = AutomaticsTab:CreateToggle({
    Name = 'Auto Fair Catch',
    Default = false,
})
S.autoGuard = AutomaticsTab:CreateToggle({
    Name = 'Auto Guard',
    Default = false,
})
S.autoGuardIgnoreInput = AutomaticsTab:CreateToggle({
    Name = 'Auto Guard Ignore Input',
    Default = false,
})
S.autoIntercept = AutomaticsTab:CreateToggle({
    Name = 'Auto Intercept',
    Default = false,
})
S.diveAimbot = AutomaticsTab:CreateToggle({
    Name = 'Dive Aimbot',
    Default = false,
})
S.manLock = AutomaticsTab:CreateToggle({
    Name = 'Man Lock',
    Default = false,
})

task.spawn(function()
    local downedAt = 0
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.08)
        local char = player.Character
        if not char then continue end
        local hum = char:FindFirstChildOfClass('Humanoid')
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end

        if S.autoReset and S.autoReset.Value then
            local st = hum:GetState()
            if st == Enum.HumanoidStateType.FallingDown or st == Enum.HumanoidStateType.Ragdoll then
                if downedAt == 0 then downedAt = tick() end
                if tick() - downedAt > 2.5 then
                    pcall(function() hum.Health = 0 end)
                    downedAt = 0
                end
            else
                downedAt = 0
            end
        end

        if S.autoFairCatch and S.autoFairCatch.Value and firetouchinterest then
            for _, b in ipairs(workspace:GetChildren()) do
                if b:IsA('BasePart') and b.Name == 'Football' and b.Position.Y > 8 then
                    if (b.Position - hrp.Position).Magnitude < 20 then
                        for _, p in ipairs(char:GetChildren()) do
                            if p:IsA('BasePart') and p.Name:lower():find('catch') then
                                pcall(firetouchinterest, p, b, 0)
                                pcall(firetouchinterest, p, b, 1)
                            end
                        end
                        break
                    end
                end
            end
        end

        if S.autoGuard and S.autoGuard.Value then
            -- guard face
            local hasBall = char:FindFirstChild('Football') ~= nil
            if not hasBall then
                pcall(function()
                    for _, t in ipairs(char:GetChildren()) do
                        if t:IsA('Tool') and t:FindFirstChild('Handle') then hasBall = true break end
                    end
                end)
            end
            if hasBall then
                if hum.MoveDirection.Magnitude > 0.35 and not (S.autoGuardIgnoreInput and S.autoGuardIgnoreInput.Value) then
                    -- user steering; light face only
                else
                    local mode = (S.autoGuardMode and S.autoGuardMode.Value) or 'Nearest'
                    local best, bd, bestScore = nil, 28, -1e9
                    for _, plr in ipairs(players:GetPlayers()) do
                        if plr == player then continue end
                        if player.Team and plr.Team and plr.Team == player.Team then continue end
                        local och = plr.Character
                        local thrp = och and och:FindFirstChild('HumanoidRootPart')
                        local thum = och and och:FindFirstChildOfClass('Humanoid')
                        if not thrp then continue end
                        local d = (thrp.Position - hrp.Position).Magnitude
                        if d > 28 then continue end
                        local score = -d
                        if mode == 'Most Open' or mode == 'Deep' then
                            local spd = thum and thum.WalkSpeed or 16
                            local toWr = (thrp.Position - hrp.Position)
                            local closing = 0
                            pcall(function()
                                if toWr.Magnitude > 1 then
                                    closing = thrp.AssemblyLinearVelocity:Dot(toWr.Unit)
                                end
                            end)
                            -- coverage: nearest opposing player to this WR
                            local cover = 40
                            local nDB = 0
                            for _, op in ipairs(players:GetPlayers()) do
                                if op ~= lp and op.Character and op.Character:FindFirstChild('HumanoidRootPart') then
                                    local enemy = true
                                    if lp.Team and op.Team and lp.Team == op.Team then enemy = false end
                                    if enemy then
                                        local od = (op.Character.HumanoidRootPart.Position - thrp.Position).Magnitude
                                        if od < cover then cover = od end
                                        if od < 12 then nDB = nDB + 1 end
                                    end
                                end
                            end
                            -- higher is better: open space + route progress - distance
                            score = cover * 3.2 + closing * 1.4 + spd * 0.12 - d * 0.55 - nDB * 6
                            if mode == 'Deep' then score = score + math.min(d, 55) * 0.35 end
                        end
                        if score > bestScore then bestScore = score best = thrp bd = d end
                    end
                    if best then
                        local look = Vector3.new(best.Position.X - hrp.Position.X, 0, best.Position.Z - hrp.Position.Z)
                        if look.Magnitude > 0.15 then
                            -- lerp face
                            local targetCF = CFrame.new(hrp.Position, hrp.Position + look.Unit)
                            hrp.CFrame = hrp.CFrame:Lerp(targetCF, 0.35)
                        end
                    end
                end
            end
        end

        if (S.autoIntercept and S.autoIntercept.Value) or (S.diveAimbot and S.diveAimbot.Value) then
            local bestBall, bd = nil, 40
            for _, b in ipairs(workspace:GetChildren()) do
                if b:IsA('BasePart') and b.Name == 'Football' then
                    local d = (b.Position - hrp.Position).Magnitude
                    if d < bd and b.AssemblyLinearVelocity.Magnitude > 2 then
                        bd = d
                        bestBall = b
                    end
                end
            end
            if bestBall then
                local pred = bestBall.Position + bestBall.AssemblyLinearVelocity * 0.35
                local look = Vector3.new(pred.X - hrp.Position.X, 0, pred.Z - hrp.Position.Z)
                if look.Magnitude > 0.1 then
                    hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + look.Unit)
                end
                if S.autoIntercept and S.autoIntercept.Value then
                    hum:MoveTo(pred)
                end
            end
        end

        if S.manLock and S.manLock.Value then
            local best, bd = nil, 50
            for _, plr in ipairs(players:GetPlayers()) do
                if plr == player then continue end
                if player.Team and plr.Team and plr.Team == player.Team then continue end
                local thrp = plr.Character and plr.Character:FindFirstChild('HumanoidRootPart')
                if thrp then
                    local d = (thrp.Position - hrp.Position).Magnitude
                    if d < bd then bd = d best = thrp end
                end
            end
            if best then
                local look = Vector3.new(best.Position.X - hrp.Position.X, 0, best.Position.Z - hrp.Position.Z)
                if look.Magnitude > 0.1 then
                    hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + look.Unit)
                end
            end
        end
    end
end)


S.walkToLOS = AutomaticsTab:CreateToggle({
    Name = 'Walk to LOS',
    Default = false,
})

S.onlyBehindLOS = AutomaticsTab:CreateToggle({
    Name = 'Only Behind LOS',
    Default = false,
})

S.keepRushingAfterThrow = AutomaticsTab:CreateToggle({
    Name = 'Keep Rushing After Throw',
    Default = false,
})


S.autoVoteQB = AutomaticsTab:CreateToggle({
    Name = 'Auto Vote Self QB',
    Default = false,
})
S.autoFullback = AutomaticsTab:CreateToggle({
    Name = 'Auto Fullback',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.4)
        if S.autoVoteQB and S.autoVoteQB.Value then
            pcall(function()
                yuriFire('Game', 'VoteQB')
                yuriFire('Game', 'Vote')
                yuriFire('PlayerActions', 'voteQB')
                local rem = replicatedStorage:FindFirstChild('Remotes')
                if rem then
                    for _, r in ipairs(rem:GetDescendants()) do
                        if r:IsA('RemoteEvent') and r.Name:lower():find('vote') then
                            pcall(function() r:FireServer('QB') end)
                            pcall(function() r:FireServer(player) end)
                        end
                    end
                end
            end)
        end
        if S.autoFullback and S.autoFullback.Value then
            pcall(function()
                yuriFire('Game', 'Fullback')
                yuriFire('PlayerActions', 'fullback')
            end)
        end
    end
end)

S.autoRoute = AutomaticsTab:CreateToggle({
    Name = 'Auto Route',
    Default = false,
})
S.autoRouteType = AutomaticsTab:CreateDropdown({
    Name = 'Route Type',
    Options = {'Go', 'Slant', 'Curl', 'Corner', 'Dig', 'Out'},
    Default = 'Go',
})
S.autoRouteDepth = AutomaticsTab:CreateSlider({
    Name = 'Route Depth',
    Min = 5,
    Max = 40,
    Default = 18,
    Increment = 1,
})

S.autoKnee = AutomaticsTab:CreateToggle({
    Name = 'Auto Knee',
    Default = false,
})
S.autoKneeRadius = AutomaticsTab:CreateSlider({
    Name = 'Knee Radius',
    Min = 3,
    Max = 25,
    Default = 8,
    Increment = 0.5,
})


S.rushReactMin = AutomaticsTab:CreateSlider({
    Name = 'Rush Reaction Min',
    Min = 0,
    Max = 0.5,
    Default = 0.05,
    Increment = 0.01,
})
S.rushReactMax = AutomaticsTab:CreateSlider({
    Name = 'Rush Reaction Max',
    Min = 0,
    Max = 0.8,
    Default = 0.2,
    Increment = 0.01,
})
S.rushRandomDelay = AutomaticsTab:CreateSlider({
    Name = 'Rush Random Delay',
    Min = 0,
    Max = 0.5,
    Default = 0.05,
    Increment = 0.01,
})
S.showInterceptPoint = AutomaticsTab:CreateToggle({
    Name = 'Show Intercept Point',
    Default = false,
})

S.rushLead = AutomaticsTab:CreateSlider({
    Name = 'Rush Lead',
    Min = 0,
    Max = 15,
    Default = 4,
    Increment = 0.5,
})
S.rushCutoff = AutomaticsTab:CreateSlider({
    Name = 'Rush Cutoff Angle',
    Min = 0,
    Max = 90,
    Default = 35,
    Increment = 1,
})
S.rushReaction = AutomaticsTab:CreateSlider({
    Name = 'Rush Reaction',
    Min = 0,
    Max = 0.8,
    Default = 0.1,
    Increment = 0.05,
})

task.spawn(function()
    local routeActive = false
    local routeOrigin = nil
    local routeDir = nil
    local lastRushAdj = 0
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.08)
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end

        local flags = replicatedStorage:FindFirstChild('Flags')
        local status = flags and flags:FindFirstChild('Status')
        local statusVal = status and status.Value or ''

        if S.autoRoute and S.autoRoute.Value then
            local humSteer = char:FindFirstChildOfClass('Humanoid')
            local userSteering = humSteer and humSteer.MoveDirection.Magnitude > 0.18
            if statusVal == 'DeadBall' or statusVal == 'PostPlay' or statusVal == 'None' then
                routeActive = false
            elseif userSteering then
                routeActive = false -- give control back
            elseif statusVal == 'PrePlay' then
                routeActive = false
                routeOrigin = hrp.Position
                routeDir = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
                if routeDir.Magnitude < 0.1 then routeDir = Vector3.new(0, 0, -1) else routeDir = routeDir.Unit end
            elseif statusVal ~= 'PrePlay' and not char:FindFirstChild('Football') then
                if not routeActive then
                    routeActive = true
                    routeOrigin = routeOrigin or hrp.Position
                    routeDir = routeDir or Vector3.new(0, 0, -1)
                end
                local depth = tonumber(S.autoRouteDepth.Value) or 18
                local rtype = tostring(S.autoRouteType.Value or 'Go')
                local forward = routeDir * depth
                local right = Vector3.new(-routeDir.Z, 0, routeDir.X)
                local targetPos = routeOrigin + forward
                if rtype == 'Slant' then
                    targetPos = routeOrigin + routeDir * (depth * 0.7) + right * (depth * 0.35)
                elseif rtype == 'Curl' then
                    local along = (hrp.Position - routeOrigin):Dot(routeDir)
                    if along < depth * 0.85 then
                        targetPos = routeOrigin + routeDir * depth
                    else
                        targetPos = routeOrigin + routeDir * (depth * 0.7) -- sit
                    end
                elseif rtype == 'Corner' then
                    targetPos = routeOrigin + routeDir * depth + right * (depth * 0.55)
                elseif rtype == 'Dig' then
                    targetPos = routeOrigin + routeDir * (depth * 0.75) + right * (depth * 0.5)
                elseif rtype == 'Out' then
                    targetPos = routeOrigin + routeDir * (depth * 0.5) + right * depth
                end
                hum:MoveTo(targetPos)
            end
        else
            routeActive = false
        end

        -- Auto Knee
        if S.autoKnee and S.autoKnee.Value and char:FindFirstChild('Football') then
            local rad = tonumber(S.autoKneeRadius.Value) or 8
            for _, plr in ipairs(players:GetPlayers()) do
                if plr == player then continue end
                if player.Team and plr.Team and plr.Team == player.Team then continue end
                local thrp = plr.Character and plr.Character:FindFirstChild('HumanoidRootPart')
                if thrp and (thrp.Position - hrp.Position).Magnitude <= rad then
                    pcall(function()
                        local rem = replicatedStorage:FindFirstChild('Remotes')
                        if rem and rem:FindFirstChild('CharacterSoundEvent') then
                            rem.CharacterSoundEvent:FireServer('Game', 'Knee')
                            rem.CharacterSoundEvent:FireServer('PlayerActions', 'knee')
                        end
                    end)
                    break
                end
            end
        end
    end
end)


S.autoFollowQB = AutomaticsTab:CreateToggle({
    Name = 'Auto Follow QB',
    Default = false,
})
S.autoFollowDistance = AutomaticsTab:CreateSlider({
    Name = 'Follow Distance',
    Min = 5,
    Max = 40,
    Default = 12,
    Increment = 1,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        if not S.autoFollowQB or not S.autoFollowQB.Value then continue end
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end
        if char:FindFirstChild('Football') then continue end
        local best, bd = nil, 120
        for _, plr in ipairs(players:GetPlayers()) do
            if plr == player then continue end
            if player.Team and plr.Team and plr.Team ~= player.Team then continue end
            local oc = plr.Character
            if not oc or not oc:FindFirstChild('Football') then continue end
            local thrp = oc:FindFirstChild('HumanoidRootPart')
            if thrp then
                local d = (thrp.Position - hrp.Position).Magnitude
                if d < bd then bd = d best = thrp end
            end
        end
        if best then
            local hold = tonumber(S.autoFollowDistance.Value) or 12
            if bd > hold then
                hum:MoveTo(best.Position)
            end
        end
    end
end)


S.autoRush = AutomaticsTab:CreateToggle({
    Name = 'Auto Rush',
    Default = false,
})

S.walkToLine = AutomaticsTab:CreateToggle({
    Name = 'Walk To LOS (Auto Rush)',
    Default = true,
    Tip = 'On PrePlay, walk toward the line of scrimmage before the rush.',
})
S.walkToLOS = S.walkToLine

S.autoRushReactionTime = AutomaticsTab:CreateSlider({
    Name = 'Reaction Time',
    Min = 0,
    Max = 1,
    Default = 0.1,
    Increment = 0.01,
    Suffix = '',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(S.autoRush.Value and 0.07 or 0.2)

        if not S.autoRush.Value then continue end


        -- preplay
        do
            local st = replicatedStorage:FindFirstChild('Flags')
            st = st and st:FindFirstChild('Status')
            local statusVal = st and st.Value
            if statusVal == 'PrePlay' then
                local walkLos = (S.walkToLOS and S.walkToLOS.Value) or (S.walkToLine and S.walkToLine.Value)
                if walkLos then
                    local char = player.Character
                    local hum = char and char:FindFirstChildOfClass('Humanoid')
                    local hrp = char and char:FindFirstChild('HumanoidRootPart')
                    if hum and hrp then
                        pcall(function()
                            local dest = hrp.Position + hrp.CFrame.LookVector * 14
                            local line = workspace:FindFirstChild('LineDown') or workspace:FindFirstChild('LineOfScrimmage')
                            if line then
                                local lp = line:IsA('BasePart') and line.Position or (line:GetPivot() and line:GetPivot().Position)
                                if lp then
                                    -- walk toward LOS, keep our Y
                                    dest = Vector3.new(lp.X, hrp.Position.Y, lp.Z)
                                    local to = dest - hrp.Position
                                    if to.Magnitude > 4 then
                                        dest = hrp.Position + to.Unit * math.min(to.Magnitude, 16)
                                    end
                                end
                            end
                            hum:MoveTo(dest)
                        end)
                    end
                end
                continue
            end
        end

        local character = player.Character
        if not character then continue end

        local humanoid = character:FindFirstChildOfClass('Humanoid')
        if not humanoid then continue end

        local hrp = character:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end

        if S.walkToLine.Value then
            if replicatedStorage:FindFirstChild('Flags')
                and replicatedStorage.Flags:FindFirstChild('PossessionTag')
                and replicatedStorage.Flags:FindFirstChild('Status')
                and player.Team and replicatedStorage.Flags.PossessionTag.Value ~= player.Team.Name
                and replicatedStorage.Flags.Status.Value == 'PrePlay' then

                local line = workspace:FindFirstChild('LineDown')
                if line then
                    humanoid:MoveTo(line.Position)
                end
            end
        end

        for _, v in next, players:GetPlayers() do
            if v == player then continue end
            if player.Team and v.Team and v.Team == player.Team then continue end
            if not v.Character then continue end

            local enemyChar = v.Character
            local enemyHumanoid = enemyChar:FindFirstChildOfClass('Humanoid')
            local enemyHrp = enemyChar:FindFirstChild('HumanoidRootPart')
            if not enemyHumanoid or not enemyHrp then continue end

            local football = enemyChar:FindFirstChild('Football')
            local footballPart = nil
            if football then
                footballPart = football:FindFirstChildWhichIsA('BasePart')
                _G.YuriLastRushTarget = v
                _G.YuriLastRushAt = os.clock()
            elseif S.keepRushingAfterThrow and S.keepRushingAfterThrow.Value then
                if _G.YuriLastRushTarget == v and _G.YuriLastRushAt and (os.clock() - _G.YuriLastRushAt) < 1.4 then
                    footballPart = enemyHrp
                else
                    continue
                end
            else
                continue
            end
            if not footballPart then continue end

            if enemyHumanoid.WalkSpeed <= 0 then continue end
            if enemyHumanoid.PlatformStand then continue end

            local ping = 0
            if stats and stats:FindFirstChild('Network') 
                and stats.Network:FindFirstChild('ServerStatsItem')
                and stats.Network.ServerStatsItem:FindFirstChild('Data Ping') then
                ping = stats.Network.ServerStatsItem['Data Ping']:GetValue() / 1000
            end

            local speed = enemyHumanoid.MoveDirection.Magnitude > 0 and enemyHumanoid.WalkSpeed or 0
            local react = (S.autoRushReactionTime and tonumber(S.autoRushReactionTime.Value)) or 0
            if S.rushReaction and tonumber(S.rushReaction.Value) then
                react = react + tonumber(S.rushReaction.Value)
            end
            local rmin = (S.rushReactMin and tonumber(S.rushReactMin.Value)) or 0
            local rmax = (S.rushReactMax and tonumber(S.rushReactMax.Value)) or rmin
            if rmax < rmin then rmax = rmin end
            react = react + rmin + (rmax - rmin) * math.random()
            local rdelay = (S.rushRandomDelay and tonumber(S.rushRandomDelay.Value)) or 0
            if rdelay > 0 then
                task.wait(math.random() * rdelay)
            end
            local predictionTime = ping + react

            local lead = (S.rushLead and tonumber(S.rushLead.Value)) or 0
            local moveDir = enemyHumanoid.MoveDirection
            local velXZ = Vector3.new(enemyHrp.AssemblyLinearVelocity.X, 0, enemyHrp.AssemblyLinearVelocity.Z)
            if moveDir.Magnitude < 0.05 then
                if velXZ.Magnitude > 0.1 then moveDir = velXZ.Unit else moveDir = Vector3.zero end
            end
            -- rush pred
            local predT = math.clamp(predictionTime, 0, 0.45)
            local mult = tonumber(S.rushPredMult and S.rushPredMult.Value) or 5
            mult = math.clamp(mult / 5, 0.6, 1.8)
            local leadStuds = (tonumber(lead) or 0) * 0.4 * mult
            local speedEst = math.max(speed or 0, velXZ.Magnitude)
            local pos = footballPart.Position
            if moveDir.Magnitude > 0.05 then
                local pred = moveDir.Unit * (speedEst * predT * mult) + velXZ * (predT * 0.35)
                if pred.Magnitude > 18 then pred = pred.Unit * 18 end
                pos = footballPart.Position + pred + moveDir.Unit * leadStuds
            elseif velXZ.Magnitude > 0.5 then
                local pred = velXZ * (predT * 0.55 * mult)
                if pred.Magnitude > 14 then pred = pred.Unit * 14 end
                pos = footballPart.Position + pred
            end
            local toMe = (hrp.Position - pos)
            if toMe.Magnitude > 5 then
                pos = pos + toMe.Unit * math.min(1.8, toMe.Magnitude * 0.06)
            end

            -- cutoff angle: bias approach from side
            if S.rushCutoff and tonumber(S.rushCutoff.Value) and S.rushCutoff.Value > 0 then
                local toCarrier = (enemyHrp.Position - hrp.Position)
                local flat = Vector3.new(toCarrier.X, 0, toCarrier.Z)
                if flat.Magnitude > 1 then
                    local side = Vector3.new(-flat.Unit.Z, 0, flat.Unit.X)
                    local ang = math.rad(tonumber(S.rushCutoff.Value) or 0)
                    pos = pos + side * (math.sin(ang) * 3)
                end
            end

            if S.showInterceptPoint and S.showInterceptPoint.Value then
                if not _G.YuriInterceptPart then
                    local p = Instance.new('Part')
                    p.Name = 'YuriIntercept'
                    p.Anchored = true
                    p.CanCollide = false
                    p.Size = Vector3.new(1.5, 0.2, 1.5)
                    p.Material = Enum.Material.Neon
                    p.Color = Color3.fromRGB(255, 100, 80)
                    p.Parent = workspace.Terrain
                    _G.YuriInterceptPart = p
                end
                _G.YuriInterceptPart.Position = pos
                _G.YuriInterceptPart.Transparency = 0.3
            elseif _G.YuriInterceptPart then
                _G.YuriInterceptPart.Transparency = 1
            end
            humanoid:MoveTo(pos)
        end
    end
end)

AutomaticsTab:CreateDivider()

S.ballOnGroundCheck = AutomaticsTab:CreateToggle({
    Name = 'Ball On Ground Check',
    Default = false,
})

S.autoCatch = AutomaticsTab:CreateToggle({
    Name = 'Auto Catch',
    Default = false,
})

S.autoCatchRadius = AutomaticsTab:CreateSlider({
    Name = 'Auto Catch Distance',
    Min = 0,
    Max = 25,
    Default = 12,
    Increment = 0.1,
    Suffix = '',
})

S.autoCatchDelay = AutomaticsTab:CreateSlider({
    Name = 'Auto Catch Delay',
    Min = 0,
    Max = 0.5,
    Default = 0.05,
    Increment = 0.01,
    Suffix = 's',
})
    
AutomaticsTab:CreateDivider()

S.autoSwat = AutomaticsTab:CreateToggle({
    Name = 'Auto Swat',
    Default = false,
})

S.autoSwatRadius = AutomaticsTab:CreateSlider({
    Name = 'Auto Swat Distance',
    Min = 0,
    Max = 25,
    Default = 10,
    Increment = 0.1,
    Suffix = '',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        do local active = (S.autoCatch and S.autoCatch.Value) or (S.autoSwat and S.autoSwat.Value); task.wait(active and 0.05 or 0.15) end

        if not S.autoCatch.Value and not S.autoSwat.Value then continue end
        do
            local st = replicatedStorage:FindFirstChild('Flags')
            st = st and st:FindFirstChild('Status')
            if st and st.Value == 'PrePlay' then continue end
        end

        local character = player.Character
        if not character then continue end

        local humanoidRootPart = character:FindFirstChild('HumanoidRootPart')
        if not humanoidRootPart then continue end

        local ball = findClosestBall()
        if not ball then continue end

        local distance = (ball.Position - humanoidRootPart.Position).Magnitude

        if S.autoCatch.Value and distance <= S.autoCatchRadius.Value then
            -- skip grounded balls (Yuna-style fix)
            local grounded = false
            pcall(function()
                local p = ball.Position
                local vy = 0
                pcall(function() vy = ball.AssemblyLinearVelocity.Y end)
                if vy > -2 and vy < 2 then
                    local ray = workspace:Raycast(p, Vector3.new(0, -4, 0))
                    if ray and (p.Y - ray.Position.Y) < 2.2 then grounded = true end
                end
            end)
            if grounded then continue end
            local delayS = tonumber(S.autoCatchDelay and S.autoCatchDelay.Value) or 0.05
            if not _G.YuriLastCatchFire then _G.YuriLastCatchFire = 0 end
            if (os.clock() - _G.YuriLastCatchFire) < delayS then
                -- rl
            else
            _G.YuriLastCatchFire = os.clock()
            local skip = false
            if S.ballOnGroundCheck and S.ballOnGroundCheck.Value and ball.Position.Y > 4 then
                skip = true
            end
            if not skip then
            pcall(function()
                local rem = replicatedStorage:FindFirstChild('Remotes')
                rem = rem and rem:FindFirstChild('CharacterSoundEvent')
                if rem then
                    rem:FireServer('PlayerActions', S.isPractice and 'catch ' or 'catch')
                end
            end)
            for _, partName in ipairs({'CatchRight', 'CatchLeft', 'RightHand', 'LeftHand', 'Right Arm', 'Left Arm'}) do
                local part = character:FindFirstChild(partName)
                if part and firetouchinterest then
                    pcall(firetouchinterest, part, ball, 0)
                    pcall(firetouchinterest, part, ball, 1)
                end
            end
            end -- ground check
            end -- rl else
        end

        if S.autoSwat.Value and distance <= S.autoSwatRadius.Value then
            pcall(function()
                replicatedStorage.Remotes.CharacterSoundEvent:FireServer('PlayerActions', 'swat')
            end)
        end
    end
end)
    
AutomaticsTab:CreateDivider()
    
S.autoCaptain = AutomaticsTab:CreateToggle({
    Name = 'Auto Win Captain',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.2)
        if not S.autoCaptain or not S.autoCaptain.Value then continue end
        if player.Team then continue end
        local character = player.Character
        local hrp = character and character:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local models = workspace:FindFirstChild('Models')
        if not models then continue end
        for _, roomName in ipairs({'LockerRoomA', 'LockerRoomB', 'LockerRoom'}) do
            local room = models:FindFirstChild(roomName)
            if not room then continue end
            for _, v in ipairs(room:GetChildren()) do
                local n = string.lower(v.Name)
                if n:find('finish') or n:find('finishline') then
                    local cf = v:IsA('BasePart') and v.CFrame or (v:IsA('Model') and v:GetPivot()) or nil
                    if cf then
                        hrp.CFrame = cf + Vector3.new(0, 2, 0)
                    end
                end
            end
        end
    end
end)
    
AutomaticsTab:CreateDivider()
    
S.autoFreeze = AutomaticsTab:CreateToggle({
    Name = 'Auto Freeze',
    Default = false,
})

S.freezeDuration = AutomaticsTab:CreateSlider({
    Name = 'Freeze Duration',
    Min = 0,
    Max = 3,
    Default = 0.8,
    Increment = 0.1,
    Suffix = '',
})

S.freezeKeybind = AutomaticsTab:CreateKeybind({
    Name = 'Freeze Keybind',
    Default = Enum.KeyCode.G,
})

UserInputService.InputBegan:Connect(function(input)
    if not S.autoFreeze.Value then return end
    if S.freezeKeybind.Value and input.KeyCode ~= S.freezeKeybind.Value then return end

    local character = player.Character
    if not character then return end

    local hrp = character:FindFirstChild('HumanoidRootPart')
    if not hrp then return end

    hrp.Anchored = true

    task.delay(S.freezeDuration.Value, function()
        if hrp then
            hrp.Anchored = false
        end
    end)
end)

AutomaticsTab:CreateDivider()

S.autoGetQB = AutomaticsTab:CreateToggle({
    Name = 'Auto Get QB',
    Default = false,
})
S.autoGetQBMethod = AutomaticsTab:CreateDropdown({
    Name = 'Get QB Method',
    Options = {'Walk', 'Teleport'},
    Default = 'Walk',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.12)
        if not S.autoGetQB or not S.autoGetQB.Value then continue end
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp or char:FindFirstChild('Football') then continue end
        local ball
        for _, v in ipairs(workspace:GetChildren()) do
            if v:IsA('BasePart') and v.Name == 'Football' then ball = v break end
        end
        if not ball then continue end
        local method = tostring(S.autoGetQBMethod and S.autoGetQBMethod.Value or 'Walk')
        if method == 'Teleport' and (ball.Position - hrp.Position).Magnitude < 40 then
            hrp.CFrame = CFrame.new(ball.Position + Vector3.new(0, 3, 0))
        else
            hum:MoveTo(ball.Position)
        end
    end
end)

S.autoQb = AutomaticsTab:CreateToggle({
    Name = 'Auto QB',
    Default = false,
})

S.autoQbMethod = AutomaticsTab:CreateDropdown({
    Name = 'Auto QB Method',
    Options = {'Walk', 'Teleport'},
    Default = 'Walk',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        if not S.autoQb.Value then continue end

        local character = player.Character
        if not character then continue end

        local humanoid = character:FindFirstChildOfClass('Humanoid')
        local humanoidRootPart = character:FindFirstChild('HumanoidRootPart')
        if not humanoid or not humanoidRootPart then continue end

        local flags = replicatedStorage:FindFirstChild('Flags')
        local status = flags and flags:FindFirstChild('Status')
        local statusVal = status and status.Value or ''
        local possession = flags and flags:FindFirstChild('PossessionTag')
        local hasBall = character:FindFirstChild('Football') ~= nil

        if statusVal == 'PrePlay' then
            if possession and player.Team and possession.Value == player.Team.Name then
                local ball = findClosestBall()
                if ball then
                    if S.autoQbMethod.Value == 'Teleport' then
                        humanoidRootPart.CFrame = CFrame.new(ball.Position + Vector3.new(0, 3, 0))
                    else
                        humanoid:MoveTo(ball.Position)
                    end
                end
            end
            continue
        end

        if hasBall and (statusVal == 'InPlay' or statusVal == 'Play' or statusVal == '') then
            if S.enableQbAimbot and S.enableQbAimbot.Value then
                -- QBA active - do not teleport ball
            else
                -- light assist: face open field
                pcall(function()
                    local look = humanoidRootPart.CFrame.LookVector
                    humanoid:MoveTo(humanoidRootPart.Position + look * 8)
                end)
            end
        end
    end
end)
    
AutomaticsTab:CreateDivider()
    
    S.autoBoost = AutomaticsTab:CreateToggle({
    Name = 'Auto Boost',
    Default = false,
})

S.targetClosestPlayer = AutomaticsTab:CreateToggle({
    Name = 'Target Player Closer To The Ball',
    Default = false,
})

S.boostStrength = AutomaticsTab:CreateSlider({
    Name = 'Boost Strength',
    Min = 0,
    Max = 3,
    Default = 1.5,
    Increment = 0.1,
    Suffix = '',
})

S.boostRadius = AutomaticsTab:CreateSlider({
    Name = 'Boost Radius',
    Min = 0,
    Max = 15,
    Default = 6,
    Increment = 0.1,
    Suffix = '',
})

S.boostPower = AutomaticsTab:CreateSlider({
    Name = 'Auto Boost Power',
    Min = 50,
    Max = 70,
    Default = 50,
    Increment = 0.1,
    Suffix = '',
})

task.spawn(function()
    local activeTween

    while not (Yuri and Yuri.destroyed) do
        task.wait()

        if not S.autoBoost.Value then
            if activeTween then
                activeTween:Cancel()
                activeTween = nil
            end

            continue
        end

        local char = player.Character
        if not char then continue end

        local hum = char:FindFirstChildOfClass('Humanoid')
        if not hum then continue end

        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end

        if hum:GetState() == Enum.HumanoidStateType.Landed then
            if activeTween then
                activeTween:Cancel()
                activeTween = nil
            end

            continue
        end

        local myHead = char:FindFirstChild('Head')
        if not myHead then continue end

        local targetPlayer

        if S.targetClosestPlayer.Value then
            local nearestBall
            local nearestBallDist = math.huge

            for _, ball in next, workspace:GetChildren() do
                if not ball:IsA('BasePart') then continue end
                if not ball.Name:lower():find('ball') then continue end

                local dist = (ball.Position - myHead.Position).Magnitude

                if dist < nearestBallDist then
                    nearestBallDist = dist
                    nearestBall = ball
                end
            end

            if not nearestBall then continue end

            local closestDist = math.huge

            for _, v in next, players:GetPlayers() do
                if v == player then continue end

                local character = v.Character
                if not character then continue end

                local head = character:FindFirstChild('Head')
                if not head then continue end

                local dist = (head.Position - nearestBall.Position).Magnitude

                if dist < closestDist then
                    closestDist = dist
                    targetPlayer = v
                end
            end
        else
            local closestDist = math.huge

            for _, v in next, players:GetPlayers() do
                if v == player then continue end

                local character = v.Character
                if not character then continue end

                local head = character:FindFirstChild('Head')
                if not head then continue end

                local dist = (head.Position - myHead.Position).Magnitude

                if dist < closestDist then
                    closestDist = dist
                    targetPlayer = v
                end
            end
        end

        if not targetPlayer then continue end

        local character = targetPlayer.Character
        if not character then continue end

        local head = character:FindFirstChild('Head')
        if not head then continue end

        local targetHumanoid = character:FindFirstChildOfClass('Humanoid')
        if not targetHumanoid then continue end

        local myState = hum:GetState()
        local distance = (head.Position - myHead.Position).Magnitude

        if distance > S.boostRadius.Value then
            continue
        end

        -- must be in the air (not grounded)
        if myState ~= Enum.HumanoidStateType.Jumping
            and myState ~= Enum.HumanoidStateType.Freefall
            and myState ~= Enum.HumanoidStateType.Physics then
            continue
        end

        -- target must be under you (fixes sky-fling when anyone is nearby)
        local under = (myHead.Position.Y - head.Position.Y) >= 1.25
        if not under then
            continue
        end

        if activeTween then
            activeTween:Cancel()
            activeTween = nil
        end

        -- soft boost only — no CFrame teleport into their head
        local str = tonumber(S.boostStrength and S.boostStrength.Value) or 1.5
        local pow = tonumber(S.boostPower and S.boostPower.Value) or 50
        pow = math.clamp(pow, 20, 72)
        local up = math.clamp(8 + str * 6, 8, 28)
        local v = hrp.AssemblyLinearVelocity
        local ny = math.clamp(math.max(v.Y, 0) + up, -10, 42)
        -- slight nudge away from stacking infinitely
        local away = Vector3.new(hrp.Position.X - head.Position.X, 0, hrp.Position.Z - head.Position.Z)
        local nudge = Vector3.zero
        if away.Magnitude > 0.2 then
            nudge = away.Unit * math.clamp(str * 2, 0, 6)
        end
        hrp.AssemblyLinearVelocity = Vector3.new(v.X + nudge.X, ny, v.Z + nudge.Z)
        task.wait(0.12)
    end
end)


local KickerTab = Window:CreateTab({ Name = 'Kicker', Icon = 'rbxassetid://6031225988' })

S.forceKick = KickerTab:CreateToggle({
    Name = 'Force Kick',
    Default = false,
})


S.autoKick = KickerTab:CreateToggle({
    Name = 'Auto Kick',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.15)
        if not S.autoKick or not S.autoKick.Value then continue end
        local char = player.Character
        if not char then continue end
        local ball = char:FindFirstChild('Football')
        if not ball then continue end
        pcall(function()
            if S.kickerAimbot and S.kickerAimbot.Value then
                -- kicker face posts
                pcall(function()
                    local hrp = char:FindFirstChild('HumanoidRootPart')
                    if not hrp then return end
                    local goalPos = nil
                    local models = workspace:FindFirstChild('Models')
                    if models then
                        for _, n in ipairs({'GoalPost', 'GoalPosts', 'Uprights', 'Posts'}) do
                            local g = models:FindFirstChild(n, true)
                            if g then
                                if g:IsA('BasePart') then goalPos = g.Position
                                elseif g:IsA('Model') and g.GetPivot then goalPos = g:GetPivot().Position
                                end
                                if goalPos then break end
                            end
                        end
                    end
                    if goalPos then
                        local flat = Vector3.new(goalPos.X - hrp.Position.X, 0, goalPos.Z - hrp.Position.Z)
                        if flat.Magnitude > 1 then
                            hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + flat.Unit)
                        end
                    end
                    local rem = replicatedStorage:FindFirstChild('Remotes')
                    if rem and rem:FindFirstChild('CharacterSoundEvent') then
                        if S.autoKick and S.autoKick.Value then
                            if not _G.YuriLastKick or (os.clock() - _G.YuriLastKick) > 0.35 then
                                _G.YuriLastKick = os.clock()
                                pcall(function() rem.CharacterSoundEvent:FireServer('Game', 'Kick') end)
                                pcall(function() rem.CharacterSoundEvent:FireServer('PlayerActions', 'kick') end)
                            end
                        end
                    end
                end)
            end
        end)
    end
end)


S.kickerAimbot = KickerTab:CreateToggle({
    Name = 'Kicker Aimbot',
    Default = false,
})

S.kickerAlwaysScore = KickerTab:CreateToggle({
    Name = 'Always Score (Randomize)',
    Default = true,
})

S.kickerPower = KickerTab:CreateSlider({
    Name = 'Kicker Power',
    Min = 40,
    Max = 96,
    Default = 72,
    Increment = 1,
})

S.kickerAngle = KickerTab:CreateSlider({
    Name = 'Kicker Angle',
    Min = 25,
    Max = 49,
    Default = 36,
    Increment = 1,
})

task.spawn(function()
    S.findGoal = function()
        local best, bestDist = nil, math.huge
        local myChar = player.Character
        local hrp = myChar and myChar:FindFirstChild('HumanoidRootPart')
        if not hrp then return nil end
        for _, inst in ipairs(workspace:GetDescendants()) do
            local n = inst.Name:lower()
            if inst:IsA('BasePart') and (n:find('upright') or n:find('goalpost') or n:find('crossbar') or n == 'goal') then
                local d = (inst.Position - hrp.Position).Magnitude
                if d < bestDist then
                    bestDist = d
                    best = inst
                end
            end
        end
        return best
    end

    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        if S.forceKick and S.forceKick.Value then
            -- hold values; aimbot path still aims
        end
        if not S.kickerAimbot.Value and not (S.forceKick and S.forceKick.Value) then continue end

        local char = player.Character
        if not char then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        local hum = char:FindFirstChildOfClass('Humanoid')
        if not hrp or not hum then continue end

        local goal = S.findGoal()
        if not goal then continue end

        local flat = Vector3.new(goal.Position.X - hrp.Position.X, 0, goal.Position.Z - hrp.Position.Z)
        if flat.Magnitude < 1 then continue end

        -- yaw only - don't tip the body sideways
        local targetCF = CFrame.new(hrp.Position, hrp.Position + flat.Unit)
        hrp.CFrame = CFrame.new(hrp.Position) * CFrame.Angles(0, select(2, targetCF:ToOrientation()), 0)

        if S.kickerAlwaysScore.Value then
            local p = S.kickerPower.Value + (math.random() * 4 - 2)
            local a = S.kickerAngle.Value + (math.random() * 2 - 1)
            p = math.clamp(p, 55, 90)
            a = math.clamp(a, 30, 42)
            -- expose for any UI/HUD that reads these
            S.kickerPower.Value = S.kickerPower.Value -- keep user base
            pcall(function()
                char:SetAttribute('KickPower', p)
                char:SetAttribute('KickAngle', a)
            end)
        end
    end
end)


local ExtraTab = Window:CreateTab({ Name = 'Configs', Icon = 'rbxassetid://6031280882' })
pcall(function() ExtraTab:CreateSection({ Name = 'Local Configs' }) end)

-- Yuna-style keybind reference (read-only labels + live rebinds already on features)
pcall(function()
    if not ExtraTab then return end
    ExtraTab:CreateDivider({ Name = 'Keybinds' })
    ExtraTab:CreateSection({ Name = 'Default Keybinds' })
    local function label(t)
        pcall(function()
            if ExtraTab.CreateParagraph then
                ExtraTab:CreateParagraph({ Title = 'Binds', Content = t })
            elseif ExtraTab.CreateButton then
                ExtraTab:CreateButton({ Name = t, Callback = function() end })
            end
        end)
    end
    -- Prefer simple buttons as rows if paragraph API missing
    local rows = {
        'V — Toggle QB Aimbot',
        'Q — Lock Target',
        'Z — Cycle Throw Mode',
        'R / F — Angle Up / Down',
        '1-5 — Pass Modes (Dime/Mag/Dive/Jump/Bullet)',
        'M — Magnets | N — Auto Catch | H — Angle Enhancer',
        'G — Freeze | C — Dive Anytime | LeftAlt — Quick TP',
        'B — Pump Fake | P — Panic | RightCtrl — Menu',
        'Controller: L1 QBA | R1 Cycle | Y Lock-on | B Cancel',
    }
    for _, r in ipairs(rows) do
        pcall(function()
            ExtraTab:CreateButton({ Name = r, Callback = function() end })
        end)
    end
end)


-- ========== Safety / Legit (hub-style "don't get banned" defaults) ==========
S.safeMode = ExtraTab:CreateToggle({
    Name = 'Safe Mode',
    Default = false,
    Tip = 'Slows remotes, softens QBA power/lead, prefers gated AE. For less obvious play.',
    Callback = function(on)
        pcall(function()
            if on then
                if S.legitPowerCap and S.legitPowerCap.Set then S.legitPowerCap:Set(true)
                elseif S.legitPowerCap then S.legitPowerCap.Value = true end
                if S.autoThrowDelay then
                    local v = tonumber(S.autoThrowDelay.Value) or 0.18
                    if v < 0.18 then
                        if S.autoThrowDelay.Set then S.autoThrowDelay:Set(0.18) else S.autoThrowDelay.Value = 0.18 end
                    end
                end
                if S.qbaThrowDelay then
                    if S.qbaThrowDelay.Set then S.qbaThrowDelay:Set(0.2) else S.qbaThrowDelay.Value = 0.2 end
                end
                if S.angleEnhancerAirCheck then
                    if S.angleEnhancerAirCheck.Set then S.angleEnhancerAirCheck:Set(true) else S.angleEnhancerAirCheck.Value = true end
                end
                if S.angleEnhancerBallOnly then
                    if S.angleEnhancerBallOnly.Set then S.angleEnhancerBallOnly:Set(true) else S.angleEnhancerBallOnly.Value = true end
                end
                S._yuriFireMinGap = 0.22
                pcall(function()
                    if YuriLib and YuriLib.Notify then YuriLib.Notify('Safe Mode', 'ON — softer QBA / AE / remotes', 1.2) end
                end)
            else
                S._yuriFireMinGap = 0.14
                pcall(function()
                    if YuriLib and YuriLib.Notify then YuriLib.Notify('Safe Mode', 'OFF', 0.8) end
                end)
            end
        end)
    end,
})

S.safeRemoteGap = ExtraTab:CreateSlider({
    Name = 'Remote Rate Limit',
    Min = 0.1,
    Max = 0.45,
    Default = 0.2,
    Increment = 0.01,
    Suffix = 's',
    Tip = 'Minimum time between scripted remote fires. Higher = safer, slower automatics.',
})

ExtraTab:CreateButton({
    Name = 'Apply Legit Preset',
    Callback = function()
        pcall(function()
            local function set(flag, val)
                if not flag then return end
                if flag.Set then flag:Set(val) else flag.Value = val end
            end
            set(S.safeMode, true)
            set(S.legitPowerCap, true)
            set(S.antiOOB, true)
            set(S.angleEnhancerAirCheck, true)
            set(S.angleEnhancerBallOnly, true)
            if S.leadMultiplier then set(S.leadMultiplier, 1.0) end
            if S.autoThrowDelay then set(S.autoThrowDelay, 0.2) end
            if S.qbaThrowDelay then set(S.qbaThrowDelay, 0.2) end
            if S.smartFitAggression then set(S.smartFitAggression, 0.85) end
            -- turn off high-risk spam features
            set(S.always95Power, false)
            set(S.highPowerOnly, false)
            set(S.forceThrow, false)
            if YuriLib and YuriLib.Notify then
                YuriLib.Notify('Yuri', 'Legit preset applied', 1.2)
            end
        end)
    end,
})

ExtraTab:CreateButton({
    Name = 'Apply Blatant Preset',
    Callback = function()
        pcall(function()
            local function set(flag, val)
                if not flag then return end
                if flag.Set then flag:Set(val) else flag.Value = val end
            end
            set(S.safeMode, false)
            set(S.legitPowerCap, false)
            if S.leadMultiplier then set(S.leadMultiplier, 1.25) end
            if S.autoThrowDelay then set(S.autoThrowDelay, 0.12) end
            S._yuriFireMinGap = 0.1
            if YuriLib and YuriLib.Notify then
                YuriLib.Notify('Yuri', 'Blatant preset — higher risk', 1.2)
            end
        end)
    end,
})

ExtraTab:CreateDivider()


ExtraTab:CreateDivider()
S.ultraPerf = ExtraTab:CreateToggle({
    Name = 'Ultra Performance',
    Default = false,
    Tip = 'Heavier throttling for low-end / iPhone. Keeps QBA/magnets working, cuts visuals.',
})

S.diveAssist = ExtraTab:CreateToggle({
    Name = 'Dive Assist',
    Default = false,
})

S.diveEnhancer = ExtraTab:CreateToggle({
    Name = 'Dive Enhancer',
    Default = false,
})

S.diveEnhancerPower = ExtraTab:CreateSlider({
    Name = 'Dive Force',
    Min = 20,
    Max = 80,
    Default = 45,
    Increment = 1,
})

S.autoJumpCatch = ExtraTab:CreateToggle({
    Name = 'Auto Jump (Catch)',
    Default = false,
})

S.autoJumpMinHeight = ExtraTab:CreateSlider({
    Name = 'Auto Jump Min Height',
    Min = 2,
    Max = 12,
    Default = 4,
    Increment = 0.5,
})

S.autoPop = ExtraTab:CreateToggle({
    Name = 'Auto Pop',
    Default = false,
})

S.autoFumble = ExtraTab:CreateToggle({
    Name = 'Auto Fumble',
    Default = false,
})

S.antiFumble = ExtraTab:CreateToggle({
    Name = 'Anti Fumble',
    Default = false,
})

S.antiFumbleRange = ExtraTab:CreateSlider({
    Name = 'Anti Fumble Range',
    Min = 4,
    Max = 20,
    Default = 10,
    Increment = 0.5,
})

S.hitstickAimbot = ExtraTab:CreateToggle({
    Name = 'Hitstick Aimbot',
    Default = false,
})

S.hitstickAssist = ExtraTab:CreateToggle({
    Name = 'Hitstick Assist',
    Default = false,
})

S.hitstickRange = ExtraTab:CreateSlider({
    Name = 'Hitstick Range',
    Min = 5,
    Max = 25,
    Default = 12,
    Increment = 0.5,
})

S.blockKickReach = ExtraTab:CreateToggle({
    Name = 'Block Kick Reach',
    Default = false,
})

S.blockKickDistance = ExtraTab:CreateSlider({
    Name = 'Block Kick Distance',
    Min = 5,
    Max = 30,
    Default = 14,
    Increment = 0.5,
})

S.autoFreezeOnCatch = ExtraTab:CreateToggle({
    Name = 'Auto Freeze (On Catch)',
    Default = false,
})

S.freezeOnCatchTime = ExtraTab:CreateSlider({
    Name = 'Freeze On Catch Time',
    Min = 0.05,
    Max = 1.5,
    Default = 1,
    Increment = 0.05,
})

S.aerialMagnets = ExtraTab:CreateToggle({
    Name = 'Aerial Magnets',
    Default = false,
})

S.aerialMagRange = ExtraTab:CreateSlider({
    Name = 'Aerial Mag Range',
    Min = 5,
    Max = 30,
    Default = 14,
    Increment = 0.5,
})

S.autoShoulder = ExtraTab:CreateToggle({
    Name = 'Auto Shoulder',
    Default = false,
})

S.autoShoulderPower = ExtraTab:CreateSlider({
    Name = 'Shoulder Boost',
    Min = 10,
    Max = 60,
    Default = 28,
    Increment = 1,
})

S.autoReel = ExtraTab:CreateToggle({
    Name = 'Auto Reel',
    Default = false,
})

S.autoReelPower = ExtraTab:CreateSlider({
    Name = 'Auto Reel Power',
    Min = 10,
    Max = 90,
    Default = 28,
    Increment = 1,
})

S.kickerAutoMove = ExtraTab:CreateToggle({
    Name = 'Kicker Auto Move',
    Default = false,
})

-- Dive assist + enhancer
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()
        if not S.diveAssist.Value and not S.diveEnhancer.Value then continue end
        local char = player.Character
        if not char then continue end
        local hum = char:FindFirstChildOfClass('Humanoid')
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end
        local st = hum:GetState()
        if st ~= Enum.HumanoidStateType.Freefall and st ~= Enum.HumanoidStateType.Jumping and st ~= Enum.HumanoidStateType.Physics then
            continue
        end
        local ball = findClosestBall and findClosestBall()
        if not ball then continue end
        local toBall = ball.Position - hrp.Position
        if toBall.Magnitude < 1 or toBall.Magnitude > 40 then continue end
        if S.diveAssist.Value then
            local flat = Vector3.new(toBall.X, 0, toBall.Z)
            if flat.Magnitude > 0.2 then
                local v = hrp.AssemblyLinearVelocity
                local dir = flat.Unit
                hrp.AssemblyLinearVelocity = Vector3.new(dir.X * math.max(v.Magnitude, 18), v.Y, dir.Z * math.max(v.Magnitude, 18))
            end
        end
        if S.diveEnhancer.Value then
            local v = hrp.AssemblyLinearVelocity
            local boost = S.diveEnhancerPower.Value
            local flat = Vector3.new(v.X, 0, v.Z)
            if flat.Magnitude > 1 then
                local dir = flat.Unit
                hrp.AssemblyLinearVelocity = Vector3.new(dir.X * boost, v.Y, dir.Z * boost)
            end
        end
    end
end)

-- Auto jump for catch windows
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        if not S.autoJumpCatch.Value then continue end
        local char = player.Character
        if not char then continue end
        local hum = char:FindFirstChildOfClass('Humanoid')
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end
        if hum:GetState() ~= Enum.HumanoidStateType.Running and hum:GetState() ~= Enum.HumanoidStateType.Landed then continue end
        local ball = findClosestBall and findClosestBall()
        if not ball then continue end
        local delta = ball.Position - hrp.Position
        local dist = Vector3.new(delta.X, 0, delta.Z).Magnitude
        local height = delta.Y
        if dist < 12 and height >= S.autoJumpMinHeight.Value and height < 14 and ball.AssemblyLinearVelocity.Y < 5 then
            hum.Jump = true
        end
    end
end)

-- Auto pop ~50%
task.spawn(function()
    local lastPop = 0
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        if not S.autoPop.Value then continue end
        if tick() - lastPop < 1.2 then continue end
        local char = player.Character
        if not char then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local ball = findClosestBall and findClosestBall()
        if not ball then continue end
        if (ball.Position - hrp.Position).Magnitude > 8 then continue end
        if math.random() > 0.5 then continue end
        lastPop = tick()
        pcall(function()
            replicatedStorage.Remotes.CharacterSoundEvent:FireServer('PlayerActions', 'swat')
        end)
    end
end)

-- Auto fumble 15% toward airborne carrier
task.spawn(function()
    local last = 0
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.15)
        if not S.autoFumble.Value then continue end
        if tick() - last < 2 then continue end
        local char = player.Character
        if not char then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        for _, plr in ipairs(players:GetPlayers()) do
            if plr == player or plr.Team == player.Team then continue end
            local c = plr.Character
            if not c or not c:FindFirstChild('Football') then continue end
            local th = c:FindFirstChildOfClass('Humanoid')
            local tr = c:FindFirstChild('HumanoidRootPart')
            if not th or not tr then continue end
            local st = th:GetState()
            if st ~= Enum.HumanoidStateType.Freefall and st ~= Enum.HumanoidStateType.Jumping then continue end
            if (tr.Position - hrp.Position).Magnitude > 22 then continue end
            if math.random() > 0.15 then continue end
            last = tick()
            hrp.CFrame = CFrame.new(tr.Position + Vector3.new(0, 1, 0))
            break
        end
    end
end)

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()
        if not S.antiFumble.Value then continue end
        local char = player.Character
        if not char or not char:FindFirstChild('Football') then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local push = Vector3.zero
        for _, plr in ipairs(players:GetPlayers()) do
            if plr == player or plr.Team == player.Team then continue end
            local c = plr.Character
            local tr = c and c:FindFirstChild('HumanoidRootPart')
            if not tr then continue end
            local d = hrp.Position - tr.Position
            local m = d.Magnitude
            if m > 0.5 and m < S.antiFumbleRange.Value then
                push = push + Vector3.new(d.X, 0, d.Z).Unit / m
            end
        end
        if push.Magnitude > 0.05 then
            local v = hrp.AssemblyLinearVelocity
            local dir = push.Unit
            hrp.AssemblyLinearVelocity = Vector3.new(v.X + dir.X * 12, v.Y, v.Z + dir.Z * 12)
        end
    end
end)

-- Hitstick aimbot / assist
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()
        if not S.hitstickAimbot.Value and not S.hitstickAssist.Value then continue end
        local char = player.Character
        if not char then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        local hum = char:FindFirstChildOfClass('Humanoid')
        if not hrp or not hum then continue end
        local best, bestDist = nil, S.hitstickRange.Value
        for _, plr in ipairs(players:GetPlayers()) do
            if plr == player or plr.Team == player.Team then continue end
            local c = plr.Character
            if not c or not c:FindFirstChild('Football') then continue end
            local tr = c:FindFirstChild('HumanoidRootPart')
            if not tr then continue end
            local d = (tr.Position - hrp.Position).Magnitude
            if d < bestDist then bestDist = d best = tr end
        end
        if not best then continue end
        if S.hitstickAimbot.Value then
            local flat = Vector3.new(best.Position.X - hrp.Position.X, 0, best.Position.Z - hrp.Position.Z)
            if flat.Magnitude > 0.2 then
                local cf = CFrame.new(hrp.Position, hrp.Position + flat.Unit)
                hrp.CFrame = CFrame.new(hrp.Position) * CFrame.Angles(0, select(2, cf:ToOrientation()), 0)
            end
        end
        if S.hitstickAssist.Value and bestDist < S.hitstickRange.Value then
            local flat = Vector3.new(best.Position.X - hrp.Position.X, 0, best.Position.Z - hrp.Position.Z)
            if flat.Magnitude > 0.2 then
                local dir = flat.Unit
                local v = hrp.AssemblyLinearVelocity
                hrp.AssemblyLinearVelocity = Vector3.new(dir.X * 28, v.Y, dir.Z * 28)
            end
        end
    end
end)

-- Block kick reach
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()
        if not S.blockKickReach.Value then continue end
        local char = player.Character
        if not char then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local flags = replicatedStorage:FindFirstChild('Flags')
        local poss = flags and (flags:FindFirstChild('PossessionTag') or flags:FindFirstChild('Possession'))
        if poss and player.Team and tostring(poss.Value) == player.Team.Name then
            continue -- our team has ball; don't chase kick block
        end
        local ball = findClosestBall and findClosestBall()
        if not ball then continue end
        local spd = ball.AssemblyLinearVelocity.Magnitude
        if spd < 2 then continue end -- not a live kick
        if (ball.Position - hrp.Position).Magnitude > S.blockKickDistance.Value then continue end
        for _, name in ipairs({'CatchRight', 'CatchLeft', 'RightHand', 'LeftHand', 'Right Arm', 'Left Arm', 'Head'}) do
            local p = char:FindFirstChild(name)
            if p and firetouchinterest then
                pcall(firetouchinterest, p, ball, 0)
                pcall(firetouchinterest, p, ball, 1)
            end
        end
    end
end)

-- Auto freeze on catch
do
    local lastFreeze = 0
    S.onChar = function(char)
        char.ChildAdded:Connect(function(ch)
            if ch.Name ~= 'Football' then return end
            if not S.autoFreezeOnCatch.Value then return end
            if tick() - lastFreeze < 1 then return end
            lastFreeze = tick()
            local hrp = char:FindFirstChild('HumanoidRootPart')
            if not hrp then return end
            hrp.Anchored = true
            task.delay(S.freezeOnCatchTime.Value, function()
                if hrp then hrp.Anchored = false end
            end)
        end)
    end
    if player.Character then S.onChar(player.Character) end
    player.CharacterAdded:Connect(function(c) S.onChar(c) end)
end

-- Aerial magnets
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()
        if not S.aerialMagnets.Value then continue end
        local char = player.Character
        if not char then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local ball = findClosestBall and findClosestBall()
        if not ball then continue end
        local delta = ball.Position - hrp.Position
        if delta.Magnitude > S.aerialMagRange.Value then continue end
        if delta.Y < 2 then continue end
        if ball.AssemblyLinearVelocity.Y > 2 then continue end -- dropping
        local target = Vector3.new(ball.Position.X, hrp.Position.Y, ball.Position.Z)
        local flat = target - hrp.Position
        if flat.Magnitude > 0.5 then
            hrp.CFrame = hrp.CFrame:Lerp(CFrame.new(target, target + hrp.CFrame.LookVector), 0.15)
        end
    end
end)

-- Auto shoulder boost
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        if not S.autoShoulder.Value then continue end
        local char = player.Character
        if not char then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local ball = findClosestBall and findClosestBall()
        if not ball then continue end
        if (ball.Position - hrp.Position).Magnitude > 10 then continue end
        local dir = (ball.Position - hrp.Position)
        if dir.Magnitude < 0.2 then continue end
        dir = dir.Unit
        local v = hrp.AssemblyLinearVelocity
        hrp.AssemblyLinearVelocity = Vector3.new(
            v.X + dir.X * S.autoShoulderPower.Value * 0.15,
            v.Y + math.max(dir.Y, 0) * S.autoShoulderPower.Value * 0.1,
            v.Z + dir.Z * S.autoShoulderPower.Value * 0.15
        )
    end
end)

-- Kicker auto move toward goal
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        if not S.kickerAutoMove.Value or not S.kickerAimbot or not S.kickerAimbot.Value then continue end
        local char = player.Character
        if not char then continue end
        local hum = char:FindFirstChildOfClass('Humanoid')
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end
        local goal
        for _, inst in ipairs(workspace:GetDescendants()) do
            local n = inst.Name:lower()
            if inst:IsA('BasePart') and (n:find('upright') or n:find('goalpost') or n:find('crossbar')) then
                goal = inst
                break
            end
        end
        if goal then
            hum:MoveTo(Vector3.new(goal.Position.X, hrp.Position.Y, goal.Position.Z))
        end
    end
end)


-- ===== Nova rewrite ports (Yuri) =====
S.autoSideTech = AutomaticsTab:CreateToggle({
    Name = 'Auto Side Tech',
    Default = false,
})
S.autoEvade = AutomaticsTab:CreateToggle({
    Name = 'Auto Evade',
    Default = false,
})
S.autoDiveCatch = AutomaticsTab:CreateToggle({
    Name = 'Auto Dive (Catch)',
    Default = false,
})
S.antiAfk = AutomaticsTab:CreateToggle({
    Name = 'Anti AFK',
    Default = false,
})
-- deduped: autoVoteSelf shares S.autoVoteQB
autoVoteSelf = S.autoVoteQB


task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.08)
        local char = player.Character
        if not char then continue end
        local hum = char:FindFirstChildOfClass('Humanoid')
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end

        if S.antiAfk.Value then
            pcall(function()
                hum:Move(Vector3.new(0.01, 0, 0), true)
                task.wait(0.05)
                hum:Move(Vector3.zero, true)
            end)
        end

        local ball = nil
        for _, v in ipairs(workspace:GetChildren()) do
            if v:IsA('BasePart') and v.Name == 'Football' then
                ball = v
                break
            end
        end

        if S.autoSideTech.Value and ball and (hum:GetState() == Enum.HumanoidStateType.Jumping or hum:GetState() == Enum.HumanoidStateType.Freefall or hum:GetState() == Enum.HumanoidStateType.Physics) then
            local to = ball.Position - hrp.Position
            local dist = to.Magnitude
            if dist < 28 and dist > 0.5 then
                local flat = Vector3.new(to.X, 0, to.Z)
                if flat.Magnitude > 0.2 then
                    local side = hrp.CFrame.RightVector
                    if side:Dot(flat.Unit) < 0 then side = -side end
                    -- face side + nudge laterally toward intercept lane
                    pcall(function()
                        hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + side)
                        local v = hrp.AssemblyLinearVelocity
                        local push = side * math.clamp(14 - dist * 0.35, 3, 12)
                        hrp.AssemblyLinearVelocity = Vector3.new(v.X + push.X * 0.35, v.Y, v.Z + push.Z * 0.35)
                    end)
                end
            end
        end

        if S.autoDiveCatch.Value and ball then
            local d = (ball.Position - hrp.Position).Magnitude
            if d < 14 and ball.AssemblyLinearVelocity.Magnitude > 8 then
                pcall(function()
                    local rs = game:GetService('ReplicatedStorage')
                    rs.Remotes.CharacterSoundEvent:FireServer('PlayerActions', 'dive')
                end)
            end
        end

        if S.autoEvade.Value then
            local hasBall = false
            pcall(function()
                for _, v in ipairs(char:GetDescendants()) do
                    if v:IsA('BasePart') and v.Name == 'Football' then hasBall = true break end
                end
            end)
            if hasBall then
                for _, pl in ipairs(game:GetService('Players'):GetPlayers()) do
                    if pl == player then continue end
                    local ohrp = pl.Character and pl.Character:FindFirstChild('HumanoidRootPart')
                    if ohrp and (ohrp.Position - hrp.Position).Magnitude < 8 then
                        local away = (hrp.Position - ohrp.Position)
                        if away.Magnitude > 0.1 then
                            hrp.CFrame = hrp.CFrame + away.Unit * 0.35
                        end
                        break
                    end
                end
            end
        end
    end
end)

S.tackleExpander = DefenseTab:CreateToggle({
    Name = 'Tackle Expander',
    Default = false,
})
S.tackleExpanderRange = DefenseTab:CreateSlider({
    Name = 'Tackle Expand Range',
    Min = 1,
    Max = 20,
    Default = 8,
    Increment = 0.5,
})
S.swatExpander = DefenseTab:CreateToggle({
    Name = 'Swat Expander',
    Default = false,
})
S.swatExpanderRange = DefenseTab:CreateSlider({
    Name = 'Swat Expand Range',
    Min = 1,
    Max = 20,
    Default = 10,
    Increment = 0.5,
})
S.baitRush = DefenseTab:CreateToggle({
    Name = 'Bait Rush',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        local char = player.Character
        if not char then continue end
        local hrp = char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local ball = nil
        for _, v in ipairs(workspace:GetChildren()) do
            if v:IsA('BasePart') and v.Name == 'Football' then ball = v break end
        end
        if S.tackleExpander.Value and ball then
            local d = (ball.Position - hrp.Position).Magnitude
            if d <= S.tackleExpanderRange.Value then
                pcall(function()
                    game:GetService('ReplicatedStorage').Remotes.CharacterSoundEvent:FireServer('PlayerActions', 'tackle')
                end)
            end
        end
        if S.swatExpander.Value and ball then
            local d = (ball.Position - hrp.Position).Magnitude
            if d <= S.swatExpanderRange.Value then
                pcall(function()
                    game:GetService('ReplicatedStorage').Remotes.CharacterSoundEvent:FireServer('PlayerActions', 'swat')
                end)
            end
        end
    end
end)

-- Physics: Anti Stumble, Dive Anytime
S.antiStumble = PhysicsTab:CreateToggle({
    Name = 'Anti Stumble',
    Default = false,
})
S.diveAnytime = PhysicsTab:CreateToggle({
    Name = 'Dive Anytime',
    Default = false,
})
S.diveAnytimeKey = PhysicsTab:CreateKeybind({
    Name = 'Dive Anytime Key',
    Default = Enum.KeyCode.C,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        if not S.antiStumble.Value then continue end
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        if not hum then continue end
        pcall(function()
            if hum:GetState() == Enum.HumanoidStateType.FallingDown or hum:GetState() == Enum.HumanoidStateType.Ragdoll then
                hum:ChangeState(Enum.HumanoidStateType.GettingUp)
            end
        end)
    end
end)

UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe or not S.diveAnytime or not S.diveAnytime.Value then return end
    if S.diveAnytimeKey and S.diveAnytimeKey.Value and input.KeyCode == S.diveAnytimeKey.Value then
        pcall(function()
            game:GetService('ReplicatedStorage').Remotes.CharacterSoundEvent:FireServer('PlayerActions', 'dive')
        end)
    end
end)

-- Player: Dodge Landing, Panic Key
S.dodgeLanding = PlayerTab:CreateToggle({
    Name = 'Dodge Landing',
    Default = false,
})
S.panicKey = PlayerTab:CreateKeybind({
    Name = 'Panic Key',
    Default = Enum.KeyCode.P,
})
S.panicOnAdmin = PlayerTab:CreateToggle({
    Name = 'Panic On Admin Join',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        if not S.dodgeLanding.Value then continue end
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end
        if hum:GetState() == Enum.HumanoidStateType.Freefall and hrp.AssemblyLinearVelocity.Y < -20 then
            local ray = workspace:Raycast(hrp.Position, Vector3.new(0, -8, 0))
            if ray then
                hrp.CFrame = hrp.CFrame + hrp.CFrame.RightVector * 0.4
            end
        end
    end
end)

S.yuriPanic = function()
    for _, flag in ipairs({S.footballMagnets, S.enableQbAimbot, customWalkspeed, S.customJumpPower, S.desyncMagnet, S.physicsMag}) do
        pcall(function()
            if flag and flag.Set then flag:Set(false) elseif flag then flag.Value = false end
        end)
    end
end

UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    if S.panicKey and S.panicKey.Value and input.KeyCode == S.panicKey.Value then
        S.yuriPanic()
    end
end)

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(1.5)
        if not S.panicOnAdmin.Value then continue end
        for _, admin in ipairs(game:GetService('Players'):GetPlayers()) do
            if admin == player then continue end
            local swag = admin:FindFirstChild('SwagData')
            local tag = swag and swag:FindFirstChild('Admin')
            if tag and tostring(tag.Value) ~= '' then
                S.yuriPanic()
                break
            end
        end
    end
end)

S.jumpCue = VisualTab:CreateToggle({
    Name = 'Jump Cue',
    Default = false,
})
S.playerEsp = VisualTab:CreateToggle({
    Name = 'Player ESP',
    Default = false,
})
S.ballChams = VisualTab:CreateToggle({
    Name = 'Ball Chams',
    Default = false,
})

S.jumpCuePart = Instance.new('Part')
jumpCuePart.Anchored = true
jumpCuePart.CanCollide = false
jumpCuePart.Shape = Enum.PartType.Cylinder
jumpCuePart.Material = Enum.Material.ForceField
jumpCuePart.Color = Color3.fromRGB(80, 180, 255)
jumpCuePart.Size = Vector3.new(0.2, 6, 6)
jumpCuePart.Transparency = 0.35
jumpCuePart.Name = 'YuriJumpCue'

S.espFolder = Instance.new('Folder')
espFolder.Name = 'YuriPlayerESP'

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        -- Jump cue
        if S.jumpCue.Value then
            local ball = nil
            for _, v in ipairs(workspace:GetChildren()) do
                if v:IsA('BasePart') and v.Name == 'Football' then ball = v break end
            end
            if ball and ball.AssemblyLinearVelocity.Magnitude > 5 then
                local pos = ball.Position
                local vel = ball.AssemblyLinearVelocity
                local t = 0
                local p = pos
                local g = workspace.Gravity
                for _ = 1, 120 do
                    t = t + 0.05
                    p = pos + vel * t + Vector3.new(0, -0.5 * g * t * t, 0)
                    if p.Y <= 2.5 then break end
                end
                jumpCuePart.CFrame = CFrame.new(p.X, 2.6, p.Z) * CFrame.Angles(0, 0, math.rad(90))
                local scale = math.clamp((p - ball.Position).Magnitude / 40, 0.35, 1)
                jumpCuePart.Size = Vector3.new(0.2, 8 * scale, 8 * scale)
                jumpCuePart.Parent = workspace.Terrain
            else
                jumpCuePart.Parent = nil
            end
        else
            jumpCuePart.Parent = nil
        end

        -- Player ESP
        if S.playerEsp.Value then
            if not espFolder.Parent then
                espFolder.Parent = game:GetService('CoreGui')
            end
            for _, pl in ipairs(game:GetService('Players'):GetPlayers()) do
                if pl == player then continue end
                local ch = pl.Character
                local head = ch and ch:FindFirstChild('Head')
                if not head then continue end
                local hl = espFolder:FindFirstChild(pl.Name)
                if not hl then
                    hl = Instance.new('Highlight')
                    hl.Name = pl.Name
                    hl.FillTransparency = 0.7
                    hl.OutlineTransparency = 0.2
                    hl.FillColor = Color3.fromRGB(100, 160, 255)
                    hl.Parent = espFolder
                end
                hl.Adornee = ch
            end
        else
            espFolder:ClearAllChildren()
            espFolder.Parent = nil
        end

        -- Ball chams
        if S.ballChams.Value then
            for _, v in ipairs(workspace:GetChildren()) do
                if v:IsA('BasePart') and v.Name == 'Football' then
                    local hl = v:FindFirstChild('YuriBallChams')
                    if not hl then
                        hl = Instance.new('Highlight')
                        hl.Name = 'YuriBallChams'
                        hl.FillColor = Color3.fromRGB(255, 200, 60)
                        hl.OutlineColor = Color3.fromRGB(255, 255, 255)
                        hl.FillTransparency = 0.4
                        hl.Parent = v
                    end
                    hl.Adornee = v
                end
            end
        else
            for _, v in ipairs(workspace:GetChildren()) do
                if v:IsA('BasePart') and v.Name == 'Football' then
                    local hl = v:FindFirstChild('YuriBallChams')
                    if hl then hl:Destroy() end
                end
            end
        end
    end
end)

-- Mag Enhancer Facing (Catching)
S.magFacing = CatchingTab:CreateDropdown({
    Name = 'Mag Enhancer Facing',
    Options = {'Body', 'Ball'},
    Default = 'Body',
})
S.magHitboxPos = CatchingTab:CreateDropdown({
    Name = 'Mag Hitbox Position',
    Options = {'Client', 'Server'},
    Default = 'Client',
})

pcall(function()
    if CatchingTab and not (pullMethod and tostring(pullMethod):find('Intercept')) then
    end
end)
S.pullIntercept = CatchingTab:CreateToggle({
    Name = 'Pull Vector Intercept',
    Default = false,
})

S.ballHawk = CatchingTab:CreateToggle({
    Name = 'Ball Hawk',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        if not (S.ballHawk and S.ballHawk.Value) then continue end
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end
        local ball = nil
        for _, v in ipairs(workspace:GetChildren()) do
            if v:IsA('BasePart') and v.Name == 'Football' then ball = v break end
        end
        if not ball then continue end
        if ball.Position.Y > hrp.Position.Y + 4 and ball.AssemblyLinearVelocity.Magnitude > 10 then
            hum:MoveTo(Vector3.new(ball.Position.X, hrp.Position.Y, ball.Position.Z))
        end
    end
end)

task.spawn(function()
    local lastQ, lastS = false, false
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.15)
        local q = S.enableQbAimbot and S.enableQbAimbot.Value
        local sm = S.smartFit and S.smartFit.Value
        if q and sm then
            if q and not lastQ then
                pcall(function() if S.smartFit.Set then S.smartFit:Set(false) else S.smartFit.Value = false end end)
            elseif sm and not lastS then
                pcall(function() if S.enableQbAimbot.Set then S.enableQbAimbot:Set(false) elseif S.enableQbAimbot then S.enableQbAimbot.Value = false end end)
            end
        end
        lastQ, lastS = q, sm
    end
end)


S.diveBoost = PlayerTab:CreateToggle({
    Name = 'Dive Boost',
    Default = false,
})
S.diveAssist = PlayerTab:CreateToggle({
    Name = 'Dive Assist',
    Default = false,
    Tip = 'Aims dive toward short ball prediction (Arcane-style).',
})

S.diveBoostPower = PlayerTab:CreateSlider({
    Name = 'Dive Boost Power',
    Min = 0,
    Max = 20,
    Default = 8,
    Increment = 0.5,
})
task.spawn(function()
    local lastState
    local lastBoost = 0
    while not (Yuri and Yuri.destroyed) do
        task.wait(yuriMobile and 0.06 or 0.04)
        if not S.diveBoost or not S.diveBoost.Value then
            lastState = nil
            continue
        end
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then continue end
        local st = hum:GetState()
        local vel = hrp.AssemblyLinearVelocity
        local horiz = Vector3.new(vel.X, 0, vel.Z).Magnitude
        local diving = (st == Enum.HumanoidStateType.Physics or st == Enum.HumanoidStateType.Freefall)
            and (lastState == Enum.HumanoidStateType.Running
                or lastState == Enum.HumanoidStateType.RunningNoPhysics
                or lastState == Enum.HumanoidStateType.Jumping
                or lastState == Enum.HumanoidStateType.Landed)
            and horiz > 8
        if diving and (os.clock() - lastBoost) > 0.45 then
            lastBoost = os.clock()
            local look = hrp.CFrame.LookVector
            local pow = math.clamp(tonumber(S.diveBoostPower and S.diveBoostPower.Value) or 8, 0, 20)
            local add = look * (pow * 1.15) + Vector3.new(0, pow * 0.22, 0)
            hrp.AssemblyLinearVelocity = vel + add
        end
        lastState = st
    end
end)


S.showInterceptPoint = AutomaticsTab:CreateToggle({
    Name = 'Show Interception Point',
    Default = false,
})
S.rushPredMult = AutomaticsTab:CreateSlider({
    Name = 'Rush Prediction Multiplier',
    Min = 1,
    Max = 15,
    Default = 5,
    Increment = 0.5,
})
task.spawn(function()
    local mark
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.08)
        if not (S.showInterceptPoint and S.showInterceptPoint.Value and S.autoRush and S.autoRush.Value) then
            if mark then pcall(function() mark:Destroy() end) mark=nil end
            continue
        end
        local carrier=nil
        for _,pl in ipairs(game:GetService('Players'):GetPlayers()) do
            if pl==player then continue end
            local ch=pl.Character
            if not ch then continue end
            for _,d in ipairs(ch:GetDescendants()) do
                if d:IsA('BasePart') and d.Name=='Football' then carrier=ch break end
            end
            if carrier then break end
        end
        if not carrier then
            if mark then pcall(function() mark:Destroy() end) mark=nil end
            continue
        end
        local hrp=carrier:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local mult=tonumber(S.rushPredMult and S.rushPredMult.Value) or 5
        local pred=hrp.Position + hrp.AssemblyLinearVelocity * (0.05 * mult)
        if not mark then
            mark=Instance.new('Part')
            mark.Shape=Enum.PartType.Ball
            mark.Size=Vector3.new(2,2,2)
            mark.Anchored=true
            mark.CanCollide=false
            mark.Material=Enum.Material.Neon
            mark.Color=Color3.fromRGB(255,80,80)
            mark.Transparency=0.3
            mark.Parent=workspace.Terrain
        end
        mark.Position=pred
    end
end)

local MiscTab = Window:CreateTab({ Name = 'Misc', Icon = 'rbxassetid://129082556946713' })
MiscTab:CreateSection({ Name = 'Tools' })

-- Cons-style: Rainbow UI + server tools
S.rainbowUI = MiscTab:CreateToggle({
    Name = 'Rainbow UI',
    Default = false,
    Tip = 'Cycles accent colors on the hub (Cosmetics only).',
})

task.spawn(function()
    local hue = 0
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        if not S.rainbowUI or not S.rainbowUI.Value then continue end
        hue = (hue + 0.008) % 1
        local c = Color3.fromHSV(hue, 0.75, 1)
        pcall(function()
            S.ACCENT = c
            S.ACCENT_HOT = c
            S.CYAN = c
            if Window and Window.Gui then
                for _, d in ipairs(Window.Gui:GetDescendants()) do
                    if d:IsA('UIStroke') and d.Thickness and d.Thickness >= 1 then
                        -- only accent-looking strokes
                        if d.Transparency < 0.7 then
                            d.Color = c
                        end
                    elseif d:IsA('Frame') and d.Name == 'logoDot' then
                        d.BackgroundColor3 = c
                    elseif d:IsA('TextLabel') and d.TextColor3 and d.Parent and d.Parent.Name == 'OpenBtn' then
                        -- skip
                    end
                end
            end
            if YuriUI and YuriUI._lastGui then
                for _, d in ipairs(YuriUI._lastGui:GetDescendants()) do
                    if d:IsA('UIStroke') and d.Transparency and d.Transparency < 0.55 then
                        d.Color = c
                    end
                end
            end
        end)
    end
end)

MiscTab:CreateDivider()

MiscTab:CreateButton({
    Name = 'Rejoin Server',
    Callback = function()
        pcall(function()
            local ts = game:GetService('TeleportService')
            local plrs = game:GetService('Players')
            ts:Teleport(game.PlaceId, plrs.LocalPlayer)
        end)
    end,
})

MiscTab:CreateButton({
    Name = 'Server Hop',
    Callback = function()
        pcall(function()
            local HttpService = game:GetService('HttpService')
            local ts = game:GetService('TeleportService')
            local plrs = game:GetService('Players')
            local placeId = game.PlaceId
            local cursor = ''
            local servers = {}
            for _ = 1, 5 do
                local url = string.format(
                    'https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100%s',
                    placeId,
                    cursor ~= '' and ('&cursor=' .. cursor) or ''
                )
                local body
                pcall(function()
                    body = game:HttpGet(url)
                end)
                if type(body) ~= 'string' then break end
                local data
                pcall(function() data = HttpService:JSONDecode(body) end)
                if not data or type(data.data) ~= 'table' then break end
                for _, s in ipairs(data.data) do
                    if s.id and s.id ~= game.JobId and (s.playing or 0) < (s.maxPlayers or 99) then
                        servers[#servers + 1] = s.id
                    end
                end
                cursor = data.nextPageCursor
                if not cursor or cursor == '' then break end
            end
            if #servers == 0 then
                pcall(function()
                    if YuriLib and YuriLib.Notify then YuriLib.Notify('Yuri', 'No other servers found', 1.2) end
                end)
                -- fallback: teleport to same place (matchmaking)
                ts:Teleport(placeId, plrs.LocalPlayer)
                return
            end
            local pick = servers[math.random(1, #servers)]
            pcall(function()
                if YuriLib and YuriLib.Notify then YuriLib.Notify('Yuri', 'Hopping...', 1) end
            end)
            ts:TeleportToPlaceInstance(placeId, pick, plrs.LocalPlayer)
        end)
    end,
})

MiscTab:CreateDivider()



MiscTab:CreateButton({
    Name = 'Server Hop',
    Callback = function()
        pcall(function()
            local TeleportService = game:GetService('TeleportService')
            local HttpService = game:GetService('HttpService')
            local placeId = game.PlaceId
            local servers = game:GetService('HttpService'):JSONDecode(
                game:HttpGet('https://games.roblox.com/v1/games/' .. placeId .. '/servers/Public?sortOrder=Asc&limit=25')
            )
            for _, server in ipairs(servers.data or {}) do
                if server.id ~= game.JobId and server.playing < server.maxPlayers then
                    TeleportService:TeleportToPlaceInstance(placeId, server.id, player)
                    return
                end
            end
            TeleportService:Teleport(placeId, player)
        end)
    end
})

S.timeOfDay = MiscTab:CreateDropdown({
    Name = 'Time Of Day',
    Options = {'Default', 'Day', 'Night', 'Noon', 'Morning'},
    Default = 'Default',
    Callback = function(v)
        pcall(function()
            local lighting = game:GetService('Lighting')
            if v == 'Day' then lighting.ClockTime = 14
            elseif v == 'Night' then lighting.ClockTime = 0
            elseif v == 'Noon' then lighting.ClockTime = 12
            elseif v == 'Morning' then lighting.ClockTime = 8
            end
        end)
    end
})


S.globalTag = MiscTab:CreateToggle({
    Name = 'Global Tag (Client)',
    Default = false,
})
S.voteSkip = MiscTab:CreateButton({
    Name = 'Vote Skip',
    Callback = function()
        pcall(function()
            local rem = game:GetService('ReplicatedStorage'):FindFirstChild('Remotes')
            if rem and rem:FindFirstChild('CharacterSoundEvent') then
                rem.CharacterSoundEvent:FireServer('Game', 'VoteSkip')
            end
        end)
    end
})

S.animationSpeed = MiscTab:CreateSlider({
    Name = 'Animation Speed',
    Min = 0.5,
    Max = 3,
    Default = 1,
    Increment = 0.1,
})
S.reduceMotion = MiscTab:CreateToggle({
    Name = 'Reduce Motion',
    Default = false,
})

S.underground = MiscTab:CreateToggle({
    Name = 'Underground',
    Default = false,
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if S.animationSpeed and hum then
            local sc = tonumber(S.animationSpeed.Value) or 1
            local animator = hum:FindFirstChildOfClass('Animator')
            if animator then
                for _, t in ipairs(animator:GetPlayingAnimationTracks()) do
                    pcall(function() t:AdjustSpeed(sc) end)
                end
            end
        end
        if S.underground and S.underground.Value and hrp then
            hrp.CFrame = hrp.CFrame + Vector3.new(0, -0.15, 0)
        end
        if S.reduceMotion and S.reduceMotion.Value then
            pcall(function()
                local cam = workspace.CurrentCamera
                if cam then cam.FieldOfView = math.min(cam.FieldOfView, 70) end
            end)
        end
    end
end)


S.fpsCap = MiscTab:CreateSlider({
    Name = 'Uncap FPS Amount',
    Min = 30,
    Max = 240,
    Default = 240,
    Increment = 1,
    Suffix = '',
})

task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()

        pcall(function() if setfpscap then setfpscap(S.fpsCap.Value) end end)
    end
end)


S.uiTheme = MiscTab:CreateDropdown({
    Name = 'UI Theme',
    Options = {'Cyan', 'Amber', 'Purple', 'Red', 'Green', 'White'},
    Default = 'Cyan',
})

S.rainbowAccent = MiscTab:CreateToggle({
    Name = 'Rainbow Accent',
    Default = false,
})

S.rainbowPlayers = MiscTab:CreateToggle({
    Name = 'Rainbow Players',
    Default = false,
})

task.spawn(function()
    local THEME = {
        Cyan = Color3.fromRGB(64, 220, 200),
        Amber = Color3.fromRGB(255, 150, 55),
        Purple = Color3.fromRGB(170, 100, 255),
        Red = Color3.fromRGB(255, 80, 90),
        Green = Color3.fromRGB(80, 220, 120),
        White = Color3.fromRGB(240, 240, 245),
    }
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.08)
        local col = THEME[tostring(S.uiTheme and S.uiTheme.Value)] or THEME.Cyan
        if S.rainbowAccent and S.rainbowAccent.Value then
            local t = tick() * 0.7
            col = Color3.fromHSV((t % 1), 0.75, 1)
        end
        pcall(function()
            local gui = (gethui and gethui()) or game:GetService('CoreGui')
            local hub = gui:FindFirstChild('YuriHub')
            if not hub then
                hub = player:FindFirstChild('PlayerGui') and player.PlayerGui:FindFirstChild('YuriHub')
            end
            if hub then
                for _, d in ipairs(hub:GetDescendants()) do
                    if d:IsA('UIStroke') and d.Thickness >= 1.2 then
                        d.Color = col
                    end
                end
            end
        end)
        if S.rainbowPlayers and S.rainbowPlayers.Value then
            local t = tick() * 0.5
            local c = Color3.fromHSV((t % 1), 0.8, 1)
            for _, plr in ipairs(players:GetPlayers()) do
                if plr == player then continue end
                local char = plr.Character
                if char then
                    for _, p in ipairs(char:GetDescendants()) do
                        if p:IsA('BasePart') and p.Name ~= 'HumanoidRootPart' then
                            pcall(function() p.Color = c end)
                        end
                    end
                end
            end
        end
    end
end)


-- presets / mobile / hud
S.yuriApplyPreset = function(kind)
    kind = tostring(kind or 'legit'):lower()
    S.set = function(obj, v)
        if type(obj) == 'table' and obj.Value ~= nil then obj.Value = v end
    end
    if kind == 'legit' then
        S.set(S.enableQbAimbot, true); S.set(S.smartFit, true); S.set(S.antiOOB, true)
        S.set(S.footballMagnets, true); S.set(S.magsType, 'Legit'); S.set(S.pullVector, false)
        S.set(S.autoCatch, false); S.set(S.autoRush, false); S.set(S.angleEnhancer, false)
        S.set(S.customWalkSpeed, false); S.set(S.bulletPerformanceMode, true)
        if S.magnetsRadius then S.set(S.magnetsRadius, 10) end
    elseif kind == 'blatant' then
        S.set(S.enableQbAimbot, true); S.set(S.smartFit, true); S.set(S.antiOOB, true)
        S.set(S.footballMagnets, true); S.set(S.magsType, 'Blatant'); S.set(S.pullVector, true)
        S.set(S.autoCatch, true); S.set(S.autoRush, true); S.set(S.angleEnhancer, true)
        S.set(S.customWalkSpeed, true); if S.walkSpeedValue then S.set(S.walkSpeedValue, 22) end
        if S.magnetsRadius then S.set(S.magnetsRadius, 16) end
    elseif kind == 'comp' then
        S.set(S.enableQbAimbot, true); S.set(S.smartFit, true); S.set(S.antiOOB, true)
        S.set(S.footballMagnets, true); S.set(S.magsType, 'League'); S.set(S.pullVector, true)
        S.set(S.autoCatch, true); S.set(S.autoRush, true); S.set(S.angleEnhancer, true)
        S.set(S.customWalkSpeed, false); S.set(S.bulletPerformanceMode, true)
        if S.magnetsRadius then S.set(S.magnetsRadius, 12) end
    end
    if YuriLib and YuriLib.Notify then YuriLib.Notify('preset', kind, 1.2) end
end

pcall(function()
    if MiscTab and MiscTab.CreateButton then
        MiscTab:CreateButton({ Name = 'Preset: Legit', Tip = 'chill settings', Callback = function() S.yuriApplyPreset('legit') end })
        MiscTab:CreateButton({ Name = 'Preset: Blatant', Tip = 'full send', Callback = function() S.yuriApplyPreset('blatant') end })
        MiscTab:CreateButton({ Name = 'Preset: Comp', Tip = 'middle ground', Callback = function() S.yuriApplyPreset('comp') end })
    end
end)

-- Mobile LOCK + THROW (big buttons)
task.spawn(function()
    local gui, lockBtn, throwBtn
    S.ensureMobileQBA = function()
        if gui and gui.Parent then return end
        local pg = getGuiParent and S.getGuiParent() or (player:FindFirstChild('PlayerGui'))
        if not pg then return end
        gui = Instance.new('ScreenGui')
        gui.Name = 'YuriMobileQBA'
        gui.ResetOnSpawn = false
        gui.IgnoreGuiInset = true
        gui.DisplayOrder = 80
        gui.Parent = pg
        S.mkMobileQBA = function(text, xScale, color)
            local b = Instance.new('TextButton')
            b.Size = UDim2.fromOffset(110, 44)
            b.Position = UDim2.new(xScale, -55, 0.78, 0)
            b.BackgroundColor3 = color
            b.BackgroundTransparency = 0.15
            b.Text = text
            b.TextColor3 = Color3.new(1,1,1)
            b.Font = Enum.Font.GothamBold
            b.TextSize = 16
            b.Parent = gui
            Instance.new('UICorner', b).CornerRadius = UDim.new(0, 10)
            return b
        end
        lockBtn = S.mkMobileQBA('LOCK', 0.35, Color3.fromRGB(40, 90, 160))
        throwBtn = S.mkMobileQBA('THROW', 0.65, Color3.fromRGB(40, 140, 80))
        lockBtn.MouseButton1Click:Connect(function()
            pcall(function()
                if target or targetLocked then
                    targetLocked = not targetLocked
                    lockedTarget = targetLocked and target or nil
                    if LockToggleBtn then
                        LockToggleBtn.TextColor3 = targetLocked and Color3.fromRGB(255,50,50) or Color3.fromRGB(255,255,255)
                    end
                end
            end)
        end)
        throwBtn.MouseButton1Click:Connect(function()
            pcall(function()
                if S.enableQbAimbot and S.enableQbAimbot.Value and performThrow then
                    performThrow()
                end
            end)
        end)
    end
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.5)
        local mobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
        if mobile or (S.showMobileQBA and S.showMobileQBA.Value) then
            S.ensureMobileQBA()
            if gui then gui.Enabled = true end
        else
            if gui then gui.Enabled = false end
        end
    end
end)

-- Throw HUD (power / mode / lock)
task.spawn(function()
    local gui, powerL, modeL, lockL
    S.ensureThrowHUD = function()
        if gui and gui.Parent then return end
        local pg = getGuiParent and S.getGuiParent() or player:FindFirstChild('PlayerGui')
        if not pg then return end
        gui = Instance.new('ScreenGui')
        gui.Name = 'YuriThrowHUD'
        gui.ResetOnSpawn = false
        gui.IgnoreGuiInset = true
        gui.DisplayOrder = 70
        gui.Parent = pg
        local f = Instance.new('Frame')
        f.Size = UDim2.fromOffset(200, 72)
        f.Position = UDim2.new(0.5, -100, 0.02, 0)
        f.BackgroundColor3 = Color3.fromRGB(20, 24, 32)
        f.BackgroundTransparency = 0.2
        f.Parent = gui
        Instance.new('UICorner', f).CornerRadius = UDim.new(0, 10)
        S.lab = function(y)
            local t = Instance.new('TextLabel')
            t.BackgroundTransparency = 1
            t.Size = UDim2.new(1, -12, 0, 22)
            t.Position = UDim2.fromOffset(6, y)
            t.Font = Enum.Font.GothamMedium
            t.TextSize = 14
            t.TextColor3 = Color3.fromRGB(230, 235, 245)
            t.TextXAlignment = Enum.TextXAlignment.Left
            t.Parent = f
            return t
        end
        modeL = S.lab(4); powerL = S.lab(26); lockL = S.lab(48)
    end
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        local on = S.enableQbAimbot and S.enableQbAimbot.Value
        if on then
            S.ensureThrowHUD()
            if gui then
                gui.Enabled = not (S.hideCards and S.hideCards.Value)
                local mode = (ModeOrder and ModeOrder[modeIndex]) or 'Dime'
                modeL.Text = 'Mode  ' .. tostring(mode)
                powerL.Text = 'Power  ' .. tostring(math.floor(tonumber(power) or 0))
                lockL.Text = targetLocked and ('Lock  ON  ' .. (lockedTarget and lockedTarget.Name or '')) or 'Lock  OFF'
            end
        else
            if gui then gui.Enabled = false end
        end
    end
end)

S.showMobileQBA = nil
pcall(function()
    if ThrowingTab and ThrowingTab.CreateToggle then
        S.showMobileQBA = ThrowingTab:CreateToggle({
            Name = 'Force Mobile QBA Buttons',
            Default = false,
        })
    end
end)

-- Cons-style mobile WR arrows (prev/next) — auto lock on switch
pcall(function()
    local wrIndex = 1
    S.wrList = function()
        local list = {}
        local teamCount = 0
        pcall(function() teamCount = #game:GetService('Teams'):GetTeams() end)
        for _, plr in ipairs(players:GetPlayers()) do
            if plr ~= lp and plr.Character and plr.Character:FindFirstChild('HumanoidRootPart') then
                local mate = true
                if teamCount > 1 and lp.Team and plr.Team and lp.Team ~= plr.Team then mate = false end
                if mate then table.insert(list, plr) end
            end
        end
        return list
    end
    S.pickWR = function(delta)
        local list = S.wrList()
        if #list == 0 then return end
        wrIndex = ((wrIndex - 1 + delta) % #list) + 1
        local plr = list[wrIndex]
        if not plr or not plr.Character then return end
        target = plr.Character
        lockedTarget = plr.Character
        targetLocked = true
        pcall(function()
            if LockToggleBtn then LockToggleBtn.TextColor3 = Color3.fromRGB(80, 255, 120) end
        end)
    end
    local gui = Instance.new('ScreenGui')
    gui.Name = 'YuriWRArrows'
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 100
    local parent = gethui and gethui() or game:GetService('CoreGui')
    pcall(function() gui.Parent = parent end)
    if not gui.Parent then gui.Parent = lp:WaitForChild('PlayerGui') end
    S.mkThrowHUD = function(name, text, pos)
        local b = Instance.new('TextButton')
        b.Name = name
        b.Size = UDim2.new(0, 52, 0, 52)
        b.Position = pos
        b.AnchorPoint = Vector2.new(0.5, 0.5)
        b.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
        b.BackgroundTransparency = 0.25
        b.Text = text
        b.TextColor3 = Color3.fromRGB(240, 240, 240)
        b.TextSize = 28
        b.Font = Enum.Font.GothamBold
        b.Parent = gui
        local c = Instance.new('UICorner', b)
        c.CornerRadius = UDim.new(0, 10)
        return b
    end
    local left = S.mkThrowHUD('WRPrev', '<', UDim2.new(0.12, 0, 0.72, 0))
    local right = S.mkThrowHUD('WRNext', '>', UDim2.new(0.88, 0, 0.72, 0))
    left.MouseButton1Click:Connect(function() S.pickWR(-1) end)
    right.MouseButton1Click:Connect(function() S.pickWR(1) end)
    -- show on mobile / force
    task.spawn(function()
        while gui.Parent do
            local show = yuriMobile or (S.showMobileQBA and S.showMobileQBA.Value)
            if not S.enableQbAimbot or not S.enableQbAimbot.Value then show = false end
            left.Visible = show
            right.Visible = show
            task.wait(0.4)
        end
    end)
end)


    ----
    -- configs
    ----
HttpService = HttpService or game:GetService('HttpService')

S.yuriConfigFolder = function()
    local folder = 'YuriHub/FF3'
    pcall(function()
        if makefolder then
            if isfolder then
                if not isfolder('YuriHub') then makefolder('YuriHub') end
                if not isfolder(folder) then makefolder(folder) end
            else
                pcall(makefolder, 'YuriHub')
                pcall(makefolder, folder)
            end
        end
    end)
    return folder
end

S.yuriConfigPath = function(name)
    name = tostring(name or 'default'):gsub('[^%w_%-]', '')
    if name == '' then name = 'default' end
    local folder = S.yuriConfigFolder()
    return folder .. '/' .. name .. '.json'
end

S.yuriCollectFlags = function()
    local data = {
        _meta = {
            hub = 'yuri',
            game = 'FF3',
            version = tostring(getgenv().YURI_VERSION),
            savedAt = os.time(),
        },
        flags = {},
    }
    S.put = function(key, obj)
        if type(obj) ~= 'table' or obj.Value == nil then return end
        local v = obj.Value
        local tv = typeof(v)
        if tv == 'Color3' then
            data.flags[key] = { __t = 'Color3', R = v.R, G = v.G, B = v.B }
        elseif tv == 'EnumItem' then
            data.flags[key] = { __t = 'Enum', EnumType = tostring(v.EnumType), Name = v.Name }
        else
            data.flags[key] = v
        end
    end
    -- Named globals (core FF3)
    local named = {
        enableQbAimbot = S.enableQbAimbot, throwAimbot = S.throwAimbot, autoThrow = S.autoThrow,
        smartFit = S.smartFit, autoPower = S.autoPower, autoAngle = S.autoAngle, antiOOB = S.antiOOB,
        footballMagnets = S.footballMagnets, pullVector = S.pullVector, autoCatch = S.autoCatch,
        autoSwat = S.autoSwat, autoRush = S.autoRush, autoGuard = S.autoGuard, angleEnhancer = S.angleEnhancer,
        customWalkSpeed = S.customWalkSpeed, walkSpeedValue = S.walkSpeedValue,
        customJumpPower = S.customJumpPower, jumpPowerValue = S.jumpPowerValue,
        kickerAimbot = S.kickerAimbot, diveBoost = S.diveBoost, autoReel = S.autoReel,
        bulletPerformanceMode = S.bulletPerformanceMode, bulletPower = S.bulletPower,
        magAngleLock = S.magAngleLock, freeFallCheck = S.freeFallCheck, showCatchHitbox = S.showCatchHitbox,
        lockKeybind = S.lockKeybind, cycleModeKeybind = S.cycleModeKeybind,
        autoRushReactionTime = S.autoRushReactionTime, rushLead = S.rushLead, rushPredMult = S.rushPredMult,
        magnetsDelay = S.magnetsDelay, diveBoostPower = S.diveBoostPower, autoReelPower = S.autoReelPower,
        angleEnhancerIndicator = S.angleEnhancerIndicator, autoGuardIgnoreInput = S.autoGuardIgnoreInput,
        autoGuardMode = S.autoGuardMode, forcedPassMode = S.forcedPassMode, aimMode = S.aimMode,
    }
    for k, obj in pairs(named) do S.put(k, obj) end
    -- Library flags if present
    for _, bag in ipairs({ YuriLib and YuriLib.Flags, YuriUI and YuriUI.Flags, getgenv().YuriFlags }) do
        if type(bag) == 'table' then
            for k, v in pairs(bag) do S.put(tostring(k), v) end
        end
    end
    return data
end

S.yuriApplyFlags = function(data)
    if type(data) ~= 'table' then return 0 end
    local flags = data.flags or data
    local applied = 0
    S.set = function(obj, v)
        if type(obj) ~= 'table' or obj.Value == nil then return end
        if type(v) == 'table' and v.__t == 'Color3' then
            obj.Value = Color3.new(v.R or 1, v.G or 1, v.B or 1)
        elseif type(v) == 'table' and v.__t == 'Enum' then
            local root = Enum[v.EnumType]
            if root and root[v.Name] then obj.Value = root[v.Name] end
        else
            obj.Value = v
        end
        applied = applied + 1
    end
    local named = {
        enableQbAimbot = S.enableQbAimbot, throwAimbot = S.throwAimbot, autoThrow = S.autoThrow,
        smartFit = S.smartFit, autoPower = S.autoPower, autoAngle = S.autoAngle, antiOOB = S.antiOOB,
        footballMagnets = S.footballMagnets, pullVector = S.pullVector, autoCatch = S.autoCatch,
        autoSwat = S.autoSwat, autoRush = S.autoRush, autoGuard = S.autoGuard, angleEnhancer = S.angleEnhancer,
        customWalkSpeed = S.customWalkSpeed, walkSpeedValue = S.walkSpeedValue,
        customJumpPower = S.customJumpPower, jumpPowerValue = S.jumpPowerValue,
        kickerAimbot = S.kickerAimbot, diveBoost = S.diveBoost, autoReel = S.autoReel,
        bulletPerformanceMode = S.bulletPerformanceMode, bulletPower = S.bulletPower,
        magAngleLock = S.magAngleLock, freeFallCheck = S.freeFallCheck, showCatchHitbox = S.showCatchHitbox,
        lockKeybind = S.lockKeybind, cycleModeKeybind = S.cycleModeKeybind,
        autoRushReactionTime = S.autoRushReactionTime, rushLead = S.rushLead, rushPredMult = S.rushPredMult,
        magnetsDelay = S.magnetsDelay, diveBoostPower = S.diveBoostPower, autoReelPower = S.autoReelPower,
        angleEnhancerIndicator = S.angleEnhancerIndicator, autoGuardIgnoreInput = S.autoGuardIgnoreInput,
        autoGuardMode = S.autoGuardMode, forcedPassMode = S.forcedPassMode, aimMode = S.aimMode,
    }
    for k, v in pairs(flags) do
        if named[k] then S.set(named[k], v) end
        if YuriLib and YuriLib.Flags and YuriLib.Flags[k] then S.set(YuriLib.Flags[k], v) end
        if YuriUI and YuriUI.Flags and YuriUI.Flags[k] then S.set(YuriUI.Flags[k], v) end
    end
    return applied
end

S.configName = MiscTab:CreateDropdown({
    Name = 'Config Slot',
    Options = {'default', 'legit', 'blatant', 'comp', 'mobile'},
    Default = 'default',
})

MiscTab:CreateButton({
    Name = 'Save Config',
    Callback = function()
        local ok, err = pcall(function()
            if not writefile then error('writefile missing') end
            local data = S.yuriCollectFlags()
            local path = S.yuriConfigPath(S.configName and S.configName.Value)
            writefile(path, HttpService:JSONEncode(data))
            if YuriLib and YuriLib.Notify then
                YuriLib.Notify('cfg', 'Saved ' .. path, 1.5)
            end
            print('[yuri] saved', path)
        end)
        if not ok then warn('[yuri] save config failed', err) end
    end,
})

MiscTab:CreateButton({
    Name = 'Load Config',
    Callback = function()
        local ok, err = pcall(function()
            if not readfile or not isfile then error('readfile missing') end
            local path = S.yuriConfigPath(S.configName and S.configName.Value)
            if not isfile(path) then error('missing ' .. path) end
            local raw = readfile(path)
            local data = HttpService:JSONDecode(raw)
            local n = S.yuriApplyFlags(data)
            if YuriLib and YuriLib.Notify then
                YuriLib.Notify('cfg', 'Loaded ' .. tostring(n) .. ' flags', 1.5)
            end
            print('[yuri] loaded', path, n)
        end)
        if not ok then warn('[yuri] load config failed', err) end
    end,
})

MiscTab:CreateButton({
    Name = 'Export Config Clipboard',
    Callback = function()
        pcall(function()
            local json = HttpService:JSONEncode(S.yuriCollectFlags())
            if setclipboard then setclipboard(json)
            elseif toclipboard then toclipboard(json) end
            if YuriLib and YuriLib.Notify then YuriLib.Notify('cfg', 'Exported to clipboard', 1.2) end
        end)
    end,
})

MiscTab:CreateButton({
    Name = 'Import Config Clipboard',
    Callback = function()
        pcall(function()
            local raw = nil
            if getclipboard then raw = getclipboard() end
            if type(raw) ~= 'string' or #raw < 8 then
                if YuriLib and YuriLib.Notify then YuriLib.Notify('cfg', 'Clipboard empty', 1.2) end
                return
            end
            local data = HttpService:JSONDecode(raw)
            local n = S.yuriApplyFlags(data)
            if YuriLib and YuriLib.Notify then YuriLib.Notify('cfg', 'Imported ' .. tostring(n), 1.5) end
        end)
    end,
})

MiscTab:CreateButton({
    Name = 'Delete Config Slot',
    Callback = function()
        pcall(function()
            local path = S.yuriConfigPath(S.configName and S.configName.Value)
            if isfile and isfile(path) and delfile then
                delfile(path)
                if YuriLib and YuriLib.Notify then YuriLib.Notify('cfg', 'Deleted', 1.2) end
            end
        end)
    end,
})

S.liveChat = MiscTab:CreateToggle({
    Name = 'Live Chat Log',
    Default = false,
})

task.spawn(function()
    local gui, list
    S.ensureLiveChat = function()
        if gui and gui.Parent then return end
        local pg = player:FindFirstChild('PlayerGui') or player:WaitForChild('PlayerGui', 5)
        if not pg then return end
        gui = Instance.new('ScreenGui')
        gui.Name = 'YuriLiveChat'
        gui.ResetOnSpawn = false
        gui.Parent = pg
        local frame = Instance.new('Frame')
        frame.Size = UDim2.fromOffset(280, 160)
        frame.Position = UDim2.new(0, 12, 1, -180)
        frame.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
        frame.BackgroundTransparency = 0.15
        frame.BorderSizePixel = 0
        frame.Parent = gui
        Instance.new('UICorner', frame).CornerRadius = UDim.new(0, 10)
        list = Instance.new('ScrollingFrame')
        list.Size = UDim2.new(1, -12, 1, -12)
        list.Position = UDim2.fromOffset(6, 6)
        list.BackgroundTransparency = 1
        list.ScrollBarThickness = 3
        list.CanvasSize = UDim2.new(0, 0, 0, 0)
        list.Parent = frame
        local lay = Instance.new('UIListLayout')
        lay.Padding = UDim.new(0, 2)
        lay.Parent = list
        lay:GetPropertyChangedSignal('AbsoluteContentSize'):Connect(function()
            list.CanvasSize = UDim2.new(0, 0, 0, lay.AbsoluteContentSize.Y + 8)
        end)
    end
    S.addLine = function(text)
        if not list then return end
        local t = Instance.new('TextLabel')
        t.Size = UDim2.new(1, -4, 0, 18)
        t.BackgroundTransparency = 1
        t.Font = Enum.Font.Gotham
        t.TextSize = 12
        t.TextColor3 = Color3.fromRGB(230, 230, 235)
        t.TextXAlignment = Enum.TextXAlignment.Left
        t.Text = text
        t.Parent = list
        if #list:GetChildren() > 40 then
            for _, c in ipairs(list:GetChildren()) do
                if c:IsA('TextLabel') then c:Destroy() break end
            end
        end
    end
    pcall(function()
        local chat = game:GetService('TextChatService')
        if chat and chat.MessageReceived then
            local chatConn = chat.MessageReceived:Connect(function(msg)
                if Yuri and Yuri.destroyed then return end
                if not S.liveChat or not S.liveChat.Value then return end
                S.ensureLiveChat()
                local name = 'Player'
                pcall(function()
                    name = msg.TextSource and msg.TextSource.Name or name
                end)
            pcall(function() table.insert(Yuri.connections, chatConn) end)

                S.addLine(name .. ': ' .. tostring(msg.Text or ''):sub(1, 80))
            end)
        end
    end)
    pcall(function()
        local scs = game:GetService('StarterGui')
        -- legacy
        local chat = player:FindFirstChild('PlayerGui')
    end)
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.5)
        if S.liveChat and S.liveChat.Value then
            S.ensureLiveChat()
            if gui then gui.Enabled = true end
        else
            if gui then gui.Enabled = false end
        end
    end
end)


S.fpsBoost = MiscTab:CreateToggle({
    Name = 'FPS Boost',
    Default = false,
})

task.spawn(function()
    local applied = false
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.5)
        if S.fpsBoost and S.fpsBoost.Value then
            if not applied then
                applied = true
                pcall(function()
                    settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
                    local lighting = game:GetService('Lighting')
                    lighting.GlobalShadows = false
                    lighting.FogEnd = 1e6
                    for _, v in ipairs(lighting:GetChildren()) do
                        if v:IsA('BlurEffect') or v:IsA('SunRaysEffect') or v:IsA('BloomEffect') then
                            v.Enabled = false
                        end
                    end
                end)
            end
        else
            applied = false
        end
    end
end)


S.antiAdmin = MiscTab:CreateToggle({
    Name = 'Anti Admin',
    Default = false,
})

task.spawn(function()
    local kicked = false
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.35)
        if not S.antiAdmin or not S.antiAdmin.Value or kicked then continue end
        pcall(function()
            for _, pl in ipairs(Players:GetPlayers()) do
                if pl == player then continue end
                local swag = pl:FindFirstChild('SwagData')
                local tag = swag and swag:FindFirstChild('Admin')
                if tag and tostring(tag.Value) ~= '' and tostring(tag.Value) ~= 'nil' then
                    kicked = true
                    warn('[yuri] Admin detected:', pl.Name, tag.Value)
                    player:Kick('[yuri] Admin detected\n' .. pl.Name .. ' (' .. tostring(pl.UserId) .. ')')
                    return
                end
            end
        end)
    end
end)
S.smoothReplay = MiscTab:CreateToggle({
		Name = 'Smooth Replay',
		Default = false,
		Keybind = nil,
	})

	S.replayFPS = MiscTab:CreateSlider({
		Name = 'Replay Frame Per Second',
		Min = 9,
		Max = 120,
		Default = 9,
		Increment = 1,
	})
    
if not S.isPractice then

	local player = game:GetService('Players').LocalPlayer
	local replicatedStorage = game:GetService('ReplicatedStorage')
	local runService = game:GetService('RunService')

	local remoteFolder = replicatedStorage:FindFirstChild('Remotes') or replicatedStorage:WaitForChild('Remotes', 8)
	local remote = remoteFolder and (remoteFolder:FindFirstChild('CharacterSoundEvent') or remoteFolder:WaitForChild('CharacterSoundEvent', 5))
	local heartbeat = runService.Heartbeat

	local pg = player:FindFirstChild('PlayerGui') or player:WaitForChild('PlayerGui', 5)
	local mainGui = pg and (pg:FindFirstChild('MainGui') or pg:WaitForChild('MainGui', 5))
	local transition = mainGui and (mainGui:FindFirstChild('Transition') or mainGui:WaitForChild('Transition', 5))
	if not remote then
		warn('[yuri] CharacterSoundEvent missing - some automatics may no-op')
	end

	local homeCamera = CFrame.Angles(-0.2617993877991494, 0, 0)
	local awayCamera = CFrame.Angles(0.2617993877991494, math.pi, 0)

	local cameraOffset = CFrame.new(0, 0, 19)

	local limbs = {
		'Torso',
		'Left Arm',
		'Right Arm',
		'Left Leg',
		'Right Leg',
		'Head'
	}

	task.spawn(function()
		while not (Yuri and Yuri.destroyed) do
			task.wait()

			local replayScript = player.PlayerScripts:FindFirstChild('ClientReplay')
			if replayScript then
				replayScript.Enabled = not S.smoothReplay.Value
			end
		end
	end)

	local replay = function(data, characters)
		local replayBall = workspace:FindFirstChild('ReplayBall') or workspace:WaitForChild('ReplayBall', 5)
		local camera = workspace.CurrentCamera

		camera.CameraType = Enum.CameraType.Scriptable
		camera.CameraSubject = replayBall

		local cameraRotation = data.changes[1].poss == 'h' and homeCamera or awayCamera

		local currentChange = 1
		local highestY = 18
		local cameraTilt = true

		local playback = 1
		local recordedFPS = data.fps

		local accumulator = 0
		local last = tick()

		local getFrame = function(index)
			local maxFrames = #data.ball
			if index < 1 then return 1 end
			if index > maxFrames then return maxFrames end
			return index
		end

		local interpolate = function(a, b, alpha)
			return a:Lerp(b, alpha)
		end

		while playback < #data.ball do
			if replicatedStorage.Flags.StatusTag.Value ~= 'REPLAY' then
				break
			end

			if camera.CameraType ~= Enum.CameraType.Scriptable then
				break
			end

			local replayFPSValue = S.replayFPS.Value
			local replayDelta = 1 / replayFPSValue

			local now = tick()
			accumulator = accumulator + now - last
			last = now

			while accumulator >= replayDelta do
				playback = playback + recordedFPS / replayFPSValue
				accumulator = accumulator - replayDelta
			end

			local frame1 = getFrame(math.floor(playback))
			local frame2 = getFrame(math.ceil(playback))
			local alpha = playback - frame1

			for _, character in next, characters do
				local characterData = data.limbs[character.Name]
				if not characterData then character.Parent = nil continue end

				local limbData = characterData[1]
				local accessoryData = characterData[2]

				if not limbData[1] then
					character.Parent = nil
					continue
				end

				local torso1 = limbData[1][2][frame1]
				local torso2 = limbData[1][2][frame2]

				if not torso1 or not torso2 then
					character.Parent = nil
					continue
				end

				local torso = interpolate(torso1, torso2, alpha)

				for i = 1, #limbs do
					local limbName = limbs[i]
					local limb = character:FindFirstChild(limbName)
					if not limb then continue end

					local replayLimb = limbData[i]
					if not replayLimb then continue end

					local cf1 = replayLimb[2][frame1]
					local cf2 = replayLimb[2][frame2]

					if i == 4 then
						if cf1 and cf2 then
							local angle = cf1 + ((cf2 - cf1) * alpha)

							limb.CFrame =
								torso *
								CFrame.new(-0.5, -1, 0) *
								CFrame.fromOrientation(angle, 0, 0) *
								CFrame.new(0, -1, 0)
						end
					elseif i == 5 then
						if cf1 and cf2 then
							local angle = cf1 + ((cf2 - cf1) * alpha)

							limb.CFrame =
								torso *
								CFrame.new(0.5, -1, 0) *
								CFrame.fromOrientation(angle, 0, 0) *
								CFrame.new(0, -1, 0)
						end
					else
						if cf1 and cf2 then
							limb.CFrame = interpolate(cf1, cf2, alpha)
						elseif i == 6 then
							limb.CFrame = torso * CFrame.new(0, 1.5, 0)
						end
					end
				end

				local uniform = character:FindFirstChild('Uniform')
				if accessoryData and uniform then
					for name, info in next, accessoryData do
						if uniform:FindFirstChild(name) and character:FindFirstChild(info[1]) then
							uniform[name].CFrame =
								character[info[1]].CFrame * info[2]
						end
					end
				end
			end

			local ball1 = data.ball[frame1]
			local ball2 = data.ball[frame2]

			if ball1 and ball2 then
				replayBall.CFrame = interpolate(ball1, ball2, alpha)
			end

			if highestY < replayBall.Position.Y then
				highestY = replayBall.Position.Y
			elseif highestY > 49 and cameraTilt then
				local x = select(1, cameraRotation:ToOrientation())

				cameraRotation = cameraRotation * CFrame.Angles(
					x * 3 * math.clamp((highestY - 50) / 99, 0, 1),
					0,
					0
				)

				cameraTilt = false
			end

			local targetCamera

			if highestY > 49 and cameraTilt then
				local x = select(1, cameraRotation:ToOrientation())

				targetCamera =
					CFrame.new(replayBall.Position) *
					cameraRotation *
					CFrame.Angles(
						x * 3 * math.clamp((highestY - 50) / 99, 0, 1),
						0,
						0
					) *
					cameraOffset
			else
				targetCamera =
					CFrame.new(replayBall.Position) *
					cameraRotation *
					cameraOffset
			end

			camera.CFrame = targetCamera

			local change = data.changes[currentChange]

			if change and change.frame <= frame1 then
				currentChange = currentChange + 1

				if change.frame == frame1 then
					if change.poss and (frame1 > 9 and (change.turnover or highestY > 49)) then
						local nextRotation =
							change.poss == 'h' and homeCamera or awayCamera

						local duration =
							(change.turnover == true or replayBall.Position.Y >= 13)
							and 0.5
							or (highestY / 500)

						local elapsed = 0
						local startRotation = cameraRotation

						while elapsed < duration do
							elapsed = elapsed + heartbeat:Wait()

							cameraRotation = startRotation:Lerp(
								nextRotation,
								math.clamp(elapsed / duration, 0, 1)
							)

							camera.CFrame =
								CFrame.new(replayBall.Position) *
								cameraRotation *
								cameraOffset
						end

						cameraRotation = nextRotation

					elseif change.freeze then
						task.wait(change.freeze)
					end
				end
			end

			heartbeat:Wait()
		end

		remote:FireServer('ReplayFinished')

		if replicatedStorage.Flags.StatusTag.Value == 'REPLAY' then
			replicatedStorage.Flags.StatusTag.Value = ''
		end

		task.wait(0.2)

		replayBall:Destroy()

		for _, character in next, characters do
			character:Destroy()
		end

		data.t = nil
		data.limbs = nil
		data.ball = nil

		camera.CameraType = Enum.CameraType.Custom
		camera.CameraSubject = player.Character.Humanoid
	end

	remote.OnClientEvent:Connect(function(action, ...)
		if action == 'ClientReplay' then
			while transition.Position.X.Scale > -2 and transition.Position.X.Scale < -0.5 do
				task.wait()
			end

			replay(...)
		end
	end)

end


-- Load banner
pcall(function()
    game:GetService('StarterGui'):SetCore('SendNotification', {
        Title = 'Yuri | ' .. (getgenv().YURI_PLACE_NAME or 'Football Fusion 3'),
        Text = 'Ready - tap the floating button to open',
        Duration = 6,
    })
end)

task.spawn(function()
    local gui = (YuriUI and rawget(YuriUI, '_lastGui')) or (player.PlayerGui:FindFirstChild('YuriHub') or (game:GetService('CoreGui'):FindFirstChild('YuriHub')))
    if not gui then
        pcall(function()
            gui = player.PlayerGui:WaitForChild('YuriHub', 3)
        end)
    end
    if not gui then return end

    local toast = Instance.new('Frame')
    toast.Name = 'YuriWelcome'
    toast.AnchorPoint = Vector2.new(1, 1)
    toast.Position = UDim2.new(1, -18, 1, -90)
    toast.Size = UDim2.fromOffset(280, 58)
    toast.BackgroundColor3 = Color3.fromRGB(245, 242, 236)
    toast.BorderSizePixel = 0
    toast.ZIndex = 200
    toast.Parent = gui
    local tc = Instance.new('UICorner')
    tc.CornerRadius = UDim.new(0, 14)
    tc.Parent = toast
    local ts = Instance.new('UIStroke')
    ts.Color = Color3.fromRGB(220, 215, 205)
    ts.Thickness = 1
    ts.Transparency = 0.3
    ts.Parent = toast

    local icon = Instance.new('TextLabel')
    icon.BackgroundColor3 = Color3.fromRGB(255, 236, 220)
    icon.Size = UDim2.fromOffset(22, 22)
    icon.Position = UDim2.new(0, 12, 0.5, -11)
    icon.Text = 'i'
    icon.Font = Enum.Font.GothamBold
    icon.TextSize = 12
    icon.TextColor3 = Color3.fromRGB(200, 140, 90)
    icon.ZIndex = 201
    icon.Parent = toast
    local ic = Instance.new('UICorner')
    ic.CornerRadius = UDim.new(1, 0)
    ic.Parent = icon

    local title = Instance.new('TextLabel')
    title.BackgroundTransparency = 1
    title.Position = UDim2.new(0, 42, 0, 8)
    title.Size = UDim2.new(1, -70, 0, 18)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 13
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextColor3 = Color3.fromRGB(40, 38, 36)
    title.Text = 'Welcome to yuri'
    title.ZIndex = 201
    title.Parent = toast

    local sub = Instance.new('TextLabel')
    sub.BackgroundTransparency = 1
    sub.Position = UDim2.new(0, 42, 0, 28)
    sub.Size = UDim2.new(1, -70, 0, 18)
    sub.Font = Enum.Font.Gotham
    sub.TextSize = 11
    sub.TextXAlignment = Enum.TextXAlignment.Left
    sub.TextColor3 = Color3.fromRGB(120, 115, 108)
    sub.Text = 'FF3 ready | closes in 10s'
    sub.ZIndex = 201
    sub.Parent = toast

    local close = Instance.new('TextButton')
    close.Size = UDim2.fromOffset(22, 22)
    close.Position = UDim2.new(1, -28, 0, 8)
    close.BackgroundTransparency = 1
    close.Text = 'x'
    close.Font = Enum.Font.GothamBold
    close.TextSize = 16
    close.TextColor3 = Color3.fromRGB(130, 125, 118)
    close.ZIndex = 202
    close.Parent = toast

    toast.BackgroundTransparency = 1
    for _, d in ipairs(toast:GetDescendants()) do
        if d:IsA('TextLabel') or d:IsA('TextButton') then
            d.TextTransparency = 1
        end
    end
    pcall(function()
        local TweenService = game:GetService('TweenService')
        TweenService:Create(toast, TweenInfo.new(0.35, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {BackgroundTransparency = 0}):Play()
        for _, d in ipairs(toast:GetDescendants()) do
            if d:IsA('TextLabel') or d:IsA('TextButton') then
                TweenService:Create(d, TweenInfo.new(0.35), {TextTransparency = 0}):Play()
            elseif d:IsA('UIStroke') then
                TweenService:Create(d, TweenInfo.new(0.35), {Transparency = 0.3}):Play()
            end
        end
        icon.BackgroundTransparency = 0
    end)

    local closed = false
    S.dismiss = function()
        if closed then return end
        closed = true
        pcall(function()
            local TweenService = game:GetService('TweenService')
            TweenService:Create(toast, TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.In), {
                BackgroundTransparency = 1,
                Position = UDim2.new(1, -18, 1, -70)
            }):Play()
            for _, d in ipairs(toast:GetDescendants()) do
                if d:IsA('TextLabel') or d:IsA('TextButton') then
                    TweenService:Create(d, TweenInfo.new(0.25), {TextTransparency = 1}):Play()
                end
            end
        end)
        task.delay(0.35, function()
            pcall(function() toast:Destroy() end)
        end)
    end

    close.MouseButton1Click:Connect(function(...) if S.dismiss then S.dismiss(...) elseif dismiss then dismiss(...) end end)
    task.delay(10, dismiss)
end)


-- Tag local throws so magnets ignore them
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        for _, v in ipairs(workspace:GetChildren()) do
            if v:IsA('BasePart') and v.Name == 'Football' and not v:GetAttribute('YuriOwnPass') then
                local dist = (v.Position - hrp.Position).Magnitude
                local spd = v.AssemblyLinearVelocity.Magnitude
                if dist < 18 and spd > 40 then
                    local toBall = v.Position - hrp.Position
                    if toBall.Magnitude > 0.1 and hrp.CFrame.LookVector:Dot(toBall.Unit) > 0.35 then
                        v:SetAttribute('YuriOwnPass', true)
                        task.delay(2.5, function()
                            pcall(function() v:SetAttribute('YuriOwnPass', nil) end)
                        end)
                    end
                end
            end
        end
    end
end)


pcall(function()
    S.receiverPressure = VisualTab:CreateToggle({
        Name = 'Receiver Pressure Overlay',
        Default = false,
    })
    S.pressureRange = VisualTab:CreateSlider({
        Name = 'Pressure Check Range',
        Min = 4,
        Max = 16,
        Default = 10,
        Increment = 0.5,
    })

    task.spawn(function()
        local billboards = {}
        S.clear = function()
            for _, b in pairs(billboards) do pcall(function() b:Destroy() end) end
            billboards = {}
        end
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.12)
            if not S.receiverPressure or not S.receiverPressure.Value then
                S.clear()
                continue
            end
            local myChar = player.Character
            if not myChar then S.clear() continue end
            local myTeam = player.Team
            local range = tonumber(S.pressureRange and S.pressureRange.Value) or 10
            local seen = {}
            for _, pl in ipairs(Players:GetPlayers()) do
                if pl == player then continue end
                if myTeam and pl.Team == myTeam then
                    local ch = pl.Character
                    local hrp = ch and ch:FindFirstChild('HumanoidRootPart')
                    local head = ch and ch:FindFirstChild('Head')
                    if not hrp or not head then continue end
                    -- nearest enemy distance
                    local nearest = math.huge
                    for _, en in ipairs(players:GetPlayers()) do
                        if en == player or en == pl then continue end
                        if myTeam and en.Team == myTeam then continue end
                        local ehrp = en.Character and en.Character:FindFirstChild('HumanoidRootPart')
                        if ehrp then
                            local d = (ehrp.Position - hrp.Position).Magnitude
                            if d < nearest then nearest = d end
                        end
                    end
                    local color
                    if nearest <= 4 then
                        color = Color3.fromRGB(255, 70, 70)
                    elseif nearest <= range then
                        color = Color3.fromRGB(255, 200, 60)
                    else
                        color = Color3.fromRGB(80, 255, 120)
                    end
                    local bb = billboards[pl]
                    if not bb or not bb.Parent then
                        bb = Instance.new('BillboardGui')
                        bb.Size = UDim2.fromOffset(12, 12)
                        bb.AlwaysOnTop = true
                        bb.Adornee = head
                        bb.Name = 'YuriPressure'
                        local dot = Instance.new('Frame')
                        dot.Size = UDim2.fromScale(1, 1)
                        dot.BackgroundColor3 = color
                        dot.BorderSizePixel = 0
                        Instance.new('UICorner', dot).CornerRadius = UDim.new(1, 0)
                        dot.Parent = bb
                        bb.Parent = S.getGuiParent()
                        billboards[pl] = bb
                    else
                        local dot = bb:FindFirstChildOfClass('Frame')
                        if dot then dot.BackgroundColor3 = color end
                        bb.Adornee = head
                    end
                    seen[pl] = true
                end
            end
            for pl, bb in pairs(billboards) do
                if not seen[pl] then
                    pcall(function() bb:Destroy() end)
                    billboards[pl] = nil
                end
            end
        end
    end)
end)

pcall(function()
    S.containRush = AutomaticsTab:CreateToggle({
        Name = 'Contain Rush Path',
        Default = false,
    })
    task.spawn(function()
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.08)
            if not (S.containRush and S.containRush.Value and S.autoRush and S.autoRush.Value) then continue end
            local char = player.Character
            local hum = char and char:FindFirstChildOfClass('Humanoid')
            local hrp = char and char:FindFirstChild('HumanoidRootPart')
            if not hum or not hrp then continue end
            local carrierHrp
            for _, pl in ipairs(Players:GetPlayers()) do
                if pl == player then continue end
                local ch = pl.Character
                if not ch then continue end
                for _, d in ipairs(ch:GetDescendants()) do
                    if d:IsA('BasePart') and d.Name == 'Football' then
                        carrierHrp = ch:FindFirstChild('HumanoidRootPart')
                        break
                    end
                end
                if carrierHrp then break end
            end
            if not carrierHrp then continue end
            local vel = carrierHrp.AssemblyLinearVelocity
            local look = vel.Magnitude > 1 and vel.Unit or carrierHrp.CFrame.LookVector
            local lateral = Vector3.new(-look.Z, 0, look.X)
            local side = math.sign(carrierHrp.Position.X) ~= 0 and math.sign(carrierHrp.Position.X) or 1
            local target = carrierHrp.Position + lateral * (3.2 * side) + look * 2
            if (target - hrp.Position).Magnitude > 3 then
                hum:MoveTo(target)
            end
        end
    end)
end)

pcall(function()
    S.catchMomentum = CatchingTab:CreateToggle({
        Name = 'Catch Momentum Match',
        Default = false,
    })
    task.spawn(function()
        local hadBall = false
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.05)
            local char = player.Character
            local hrp = char and char:FindFirstChild('HumanoidRootPart')
            if not hrp then hadBall = false continue end
            local has = char:FindFirstChild('Football') ~= nil
            if has and not hadBall and S.catchMomentum and S.catchMomentum.Value then
                local ball = char:FindFirstChild('Football')
                local spd = 0
                if ball and ball:IsA('BasePart') then
                    spd = ball.AssemblyLinearVelocity.Magnitude
                end
                if spd < 5 then
                    -- try workspace ball last velocity store
                    spd = 12
                end
                local look = hrp.CFrame.LookVector
                hrp.AssemblyLinearVelocity = hrp.AssemblyLinearVelocity + look * math.clamp(spd * 0.35, 4, 28)
            end
            hadBall = has
        end
    end)
end)

pcall(function()
    S.toeDrag = CatchingTab:CreateToggle({
        Name = 'Sideline Toe-Drag Assist',
        Default = false,
    })
    task.spawn(function()
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.05)
            if not S.toeDrag or not S.toeDrag.Value then continue end
            local char = player.Character
            local hrp = char and char:FindFirstChild('HumanoidRootPart')
            if not hrp then continue end
            local edge = 55
            local x = hrp.Position.X
            if math.abs(x) > edge - 4 then
                local v = hrp.AssemblyLinearVelocity
                -- kill outward velocity
                if x > 0 and v.X > 0 then
                    hrp.AssemblyLinearVelocity = Vector3.new(v.X * 0.15, v.Y, v.Z)
                elseif x < 0 and v.X < 0 then
                    hrp.AssemblyLinearVelocity = Vector3.new(v.X * 0.15, v.Y, v.Z)
                end
            end
        end
    end)
end)

pcall(function()
    S.pumpFake = ThrowingTab:CreateToggle({
        Name = 'Pump Fake Hotkey',
        Default = false,
    })
    S.pumpFakeKey = ThrowingTab:CreateKeybind({
        Name = 'Pump Fake Key',
        Default = Enum.KeyCode.B,
    })
    UserInputService.InputBegan:Connect(function(input, gp)
        if gp then return end
        if not S.pumpFake or not S.pumpFake.Value then return end
        if input.KeyCode ~= (S.pumpFakeKey and S.pumpFakeKey.Value) then return end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then return end
        local original = hrp.CFrame
        hrp.CFrame = original * CFrame.Angles(0, math.rad(25), 0)
        task.delay(0.06, function()
            if hrp then hrp.CFrame = original end
        end)
    end)
end)


-- NoClip / Ghost + Auto Snap (improved)
pcall(function()
    S.noClip = PhysicsTab:CreateToggle({
        Name = 'NoClip / Ghost',
        Default = false,
    })
    S.noClipPlayersOnly = PhysicsTab:CreateToggle({
        Name = 'NoClip Players Only',
        Default = true,
    })

    S.applyNoClip = function()
        local char = player.Character
        if not char then return end
        local on = S.noClip and S.noClip.Value
        local playersOnly = not S.noClipPlayersOnly or S.noClipPlayersOnly.Value
        if playersOnly then
            for _, p in ipairs(char:GetDescendants()) do
                if p:IsA('BasePart') then
                    p.CanCollide = (p.Name ~= 'HumanoidRootPart')
                end
            end
            for _, pl in ipairs(Players:GetPlayers()) do
                if pl == player then continue end
                local och = pl.Character
                if not och then continue end
                for _, p in ipairs(och:GetDescendants()) do
                    if p:IsA('BasePart') then
                        p.CanCollide = not on
                    end
                end
            end
        else
            for _, p in ipairs(char:GetDescendants()) do
                if p:IsA('BasePart') then
                    if p.Name == 'HumanoidRootPart' then
                        p.CanCollide = false
                    else
                        p.CanCollide = not on
                    end
                end
            end
        end
    end

    RunService.Heartbeat:Connect(function()
        if S.noClip and S.noClip.Value then
            pcall(applyNoClip)
        end
    end)
    player.CharacterAdded:Connect(function()
        task.wait(0.25)
        if S.noClip and S.noClip.Value then pcall(applyNoClip) end
    end)
end)

pcall(function()
    S.autoSnap = AutomaticsTab:CreateToggle({
        Name = 'Auto Snap / Hike',
        Default = false,
    })
    S.snapDelay = AutomaticsTab:CreateSlider({
        Name = 'Snap Delay',
        Min = 0,
        Max = 3,
        Default = 1.2,
        Increment = 0.1,
    })
    local lastSnap = 0
    task.spawn(function()
        while not (Yuri and Yuri.destroyed) do
            local delay = tonumber(S.snapDelay and S.snapDelay.Value) or 1.2
            task.wait(0.15)
            if not S.autoSnap or not S.autoSnap.Value then continue end
            if os.clock() - lastSnap < delay then continue end
            local did = false
            pcall(function()
                if yuriFire then
                    yuriFire('PlayerActions', 'hike'); yuriFire('PlayerActions', 'snap')
                    yuriFire('Game', 'Hike'); yuriFire('Game', 'Snap')
                    did = true
                end
            end)
            pcall(function()
                local pg = player:FindFirstChild('PlayerGui')
                if not pg then return end
                for _, g in ipairs(pg:GetDescendants()) do
                    if g:IsA('TextButton') or g:IsA('ImageButton') then
                        local t = ((g.Text or '') .. (g.Name or '')):lower()
                        if t:find('hike') or t:find('snap') then
                            pcall(function() S.yuriFireSignal(g.MouseButton1Click) end)
                            did = true
                        end
                    end
                end
            end)
            if did then lastSnap = os.clock() end
        end
    end)
end)


-- WalkSpeed safety clamp (avoid map-fling)
pcall(function()
    task.spawn(function()
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.2)
            local char = player.Character
            local hum = char and char:FindFirstChildOfClass('Humanoid')
            if not hum then continue end
            if hum.WalkSpeed > 28 then
                hum.WalkSpeed = 28
            end
        end
    end)
end)


pcall(function()
    S.autoPerfectKick = KickerTab:CreateToggle({
        Name = 'Auto Perfect Kick',
        Default = false,
    })
    S.perfectKickPower = KickerTab:CreateSlider({
        Name = 'Perfect Kick Power',
        Min = 40, Max = 96, Default = 78, Increment = 1,
    })
    S.perfectKickAngle = KickerTab:CreateSlider({
        Name = 'Perfect Kick Angle',
        Min = 20, Max = 50, Default = 36, Increment = 1,
    })
    task.spawn(function()
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.08)
            if not S.autoPerfectKick or not S.autoPerfectKick.Value then continue end
            local char = player.Character
            if not char or not char:FindFirstChild('Football') then continue end
            pcall(function()
                if S.kickerAimbot then S.kickerAimbot.Value = true end
                if S.forceKick then S.forceKick.Value = true end
            end)
            pcall(function()
                if yuriFire then
                    yuriFire('PlayerActions', 'kick')
                    yuriFire('Game', 'Kick')
                end
            end)
        end
    end)
end)

pcall(function()
    S.autoQBVote = AutomaticsTab:CreateToggle({
        Name = 'Auto QB Vote',
        Default = false,
    })
    task.spawn(function()
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.4)
            if not S.autoQBVote or not S.autoQBVote.Value then continue end
            pcall(function()
                local pg = player:FindFirstChild('PlayerGui')
                if not pg then return end
                for _, g in ipairs(pg:GetDescendants()) do
                    if g:IsA('TextButton') or g:IsA('ImageButton') then
                        local t = ((g.Text or '') .. ' ' .. (g.Name or '')):lower()
                        if t:find('vote') and (t:find('qb') or t:find('quarter') or t:find(string.lower(player.Name))) then
                            pcall(function() S.yuriFireSignal(g.MouseButton1Click) end)
                        end
                        if t:find(string.lower(player.Name)) and t:find('vote') then
                            pcall(function() S.yuriFireSignal(g.MouseButton1Click) end)
                        end
                    end
                end
            end)
            pcall(function()
                if yuriFire then
                    yuriFire('PlayerActions', 'voteqb')
                    yuriFire('Game', 'VoteQB')
                    yuriFire('Voting', 'QB')
                end
            end)
        end
    end)
end)

pcall(function()
    S.beamQBA = ThrowingTab:CreateToggle({
        Name = 'Beam QBA Mode',
        Default = false,
    })
    S.beamQBAColor = ThrowingTab:CreateDropdown({
        Name = 'Beam Color',
        Options = {'Cyan', 'White', 'Yellow', 'Red', 'Green'},
        Default = 'Cyan',
    })
    local beamFolder
    S.clearBeam = function()
        if beamFolder then pcall(function() beamFolder:Destroy() end) beamFolder = nil end
    end
    S.colorOf = function(name)
        local map = {
            Cyan = Color3.fromRGB(79, 147, 238),
            White = Color3.fromRGB(255, 255, 255),
            Yellow = Color3.fromRGB(255, 220, 80),
            Red = Color3.fromRGB(255, 90, 90),
            Green = Color3.fromRGB(90, 255, 140),
        }
        return map[name] or map.Cyan
    end
    RunService.Heartbeat:Connect(function()
        if yuriMobile and ((_yuriFrame or 0) % 3) ~= 0 then return end
        if not S.beamQBA or not S.beamQBA.Value or not S.enableQbAimbot or not S.enableQbAimbot.Value then
            S.clearBeam()
            return
        end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp or not char:FindFirstChild('Football') then S.clearBeam() return end
        local tgt = target
        local tchar = tgt and (tgt.Character or (tgt:IsA('Model') and tgt) or nil)
        local thrp = tchar and tchar:FindFirstChild('HumanoidRootPart')
        if not thrp then S.clearBeam() return end
        if not beamFolder or not beamFolder.Parent then
            beamFolder = Instance.new('Folder')
            beamFolder.Name = 'YuriQBABeam'
            beamFolder.Parent = workspace
            local a0 = Instance.new('Attachment')
            a0.Name = 'YuriBeamA0'
            a0.Parent = hrp
            local a1 = Instance.new('Attachment')
            a1.Name = 'YuriBeamA1'
            a1.Parent = thrp
            local beam = Instance.new('Beam')
            beam.Attachment0 = a0
            beam.Attachment1 = a1
            beam.Width0 = 0.35
            beam.Width1 = 0.15
            beam.FaceCamera = true
            beam.Color = ColorSequence.new(S.colorOf(tostring(S.beamQBAColor and S.beamQBAColor.Value or 'Cyan')))
            beam.Transparency = NumberSequence.new(0.15)
            beam.Parent = beamFolder
        else
            local beam = beamFolder:FindFirstChildOfClass('Beam')
            local a0 = hrp:FindFirstChild('YuriBeamA0')
            local a1 = thrp:FindFirstChild('YuriBeamA1')
            if not a0 then
                a0 = Instance.new('Attachment')
                a0.Name = 'YuriBeamA0'
                a0.Parent = hrp
            end
            if not a1 then
                a1 = Instance.new('Attachment')
                a1.Name = 'YuriBeamA1'
                a1.Parent = thrp
            end
            if beam then
                beam.Attachment0 = a0
                beam.Attachment1 = a1
                beam.Color = ColorSequence.new(S.colorOf(tostring(S.beamQBAColor and S.beamQBAColor.Value or 'Cyan')))
            end
        end
    end)
end)

pcall(function()
    S.customSky = VisualTab:CreateToggle({
        Name = 'Custom Skybox',
        Default = false,
    })
    S.skyPreset = VisualTab:CreateDropdown({
        Name = 'Sky Preset',
        Options = {'Night', 'Sunset', 'Blue', 'Storm'},
        Default = 'Blue',
    })
    local oldSky
    S.applySky = function(on)
        local Lighting = game:GetService('Lighting')
        if not on then
            if oldSky then pcall(function() oldSky.Parent = Lighting end) end
            for _, c in ipairs(Lighting:GetChildren()) do
                if c:IsA('Sky') and c.Name == 'YuriSky' then c:Destroy() end
            end
            return
        end
        for _, c in ipairs(Lighting:GetChildren()) do
            if c:IsA('Sky') and c.Name ~= 'YuriSky' then
                oldSky = c
                c.Parent = nil
            end
        end
        local sky = Lighting:FindFirstChild('YuriSky') or Instance.new('Sky')
        sky.Name = 'YuriSky'
        local preset = tostring(S.skyPreset and S.skyPreset.Value or 'Blue')
        if preset == 'Night' then
            sky.SkyboxBk = 'rbxassetid://12064107'
            sky.SkyboxDn = 'rbxassetid://12064152'
            sky.SkyboxFt = 'rbxassetid://12064121'
            sky.SkyboxLf = 'rbxassetid://12063984'
            sky.SkyboxRt = 'rbxassetid://12064115'
            sky.SkyboxUp = 'rbxassetid://12064131'
        elseif preset == 'Sunset' then
            sky.SkyboxBk = 'rbxassetid://600830446'
            sky.SkyboxDn = 'rbxassetid://600831635'
            sky.SkyboxFt = 'rbxassetid://600832720'
            sky.SkyboxLf = 'rbxassetid://600886090'
            sky.SkyboxRt = 'rbxassetid://600833862'
            sky.SkyboxUp = 'rbxassetid://600835177'
        elseif preset == 'Storm' then
            sky.SkyboxBk = 'rbxassetid://1011471'
            sky.SkyboxDn = 'rbxassetid://1011472'
            sky.SkyboxFt = 'rbxassetid://1011473'
            sky.SkyboxLf = 'rbxassetid://1011471'
            sky.SkyboxRt = 'rbxassetid://1011471'
            sky.SkyboxUp = 'rbxassetid://1011474'
        else -- Blue
            sky.SkyboxBk = 'rbxassetid://591058823'
            sky.SkyboxDn = 'rbxassetid://591059876'
            sky.SkyboxFt = 'rbxassetid://591058104'
            sky.SkyboxLf = 'rbxassetid://591057861'
            sky.SkyboxRt = 'rbxassetid://591057625'
            sky.SkyboxUp = 'rbxassetid://591059642'
        end
        sky.Parent = Lighting
    end
    task.spawn(function()
        local last = false
        local lastP = ''
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.4)
            local on = S.customSky and S.customSky.Value
            local p = tostring(S.skyPreset and S.skyPreset.Value or '')
            if on ~= last or (on and p ~= lastP) then
                S.applySky(on)
                last = on
                lastP = p
            end
        end
    end)
end)

pcall(function()
    S.customFootball = VisualTab:CreateToggle({
        Name = 'Custom Football Texture',
        Default = false,
    })
    S.footballDecalId = { Value = 'rbxassetid://0' }
    pcall(function()
        if VisualTab.CreateInput then
            S.footballDecalId = VisualTab:CreateInput({
                Name = 'Football Image Id',
                Default = 'rbxassetid://0',
            })
        end
    end)
    task.spawn(function()
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.25)
            if not S.customFootball or not S.customFootball.Value then continue end
            local char = player.Character
            local ball = char and char:FindFirstChild('Football')
            if not ball then continue end
            pcall(function()
                local id = tostring(S.footballDecalId.Value or '')
                if id == '' or id == 'rbxassetid://0' then return end
                for _, d in ipairs(ball:GetDescendants()) do
                    if d:IsA('Decal') or d:IsA('Texture') then
                        d.Texture = id
                    end
                end
                if ball:IsA('MeshPart') then
                    -- MeshPart texture
                    pcall(function() ball.TextureID = id end)
                end
            end)
        end
    end)
end)

pcall(function()
    if throwPower and type(throwPower) == 'table' then
        -- already have slider in UI path
    end
    S.manualPowerLock = ThrowingTab:CreateToggle({
        Name = 'Manual Power Lock',
        Default = false,
    })
end)

pcall(function()
    S.catchEffectFlash = CatchingTab:CreateToggle({
        Name = 'Catch Effect Flash',
        Default = false,
    })
    local had = false
    task.spawn(function()
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.05)
            local char = player.Character
            local has = char and char:FindFirstChild('Football') ~= nil
            if has and not had and S.catchEffectFlash and S.catchEffectFlash.Value then
                pcall(function()
                    local pg = S.getGuiParent()
                    local f = Instance.new('Frame')
                    f.Size = UDim2.fromScale(1, 1)
                    f.BackgroundColor3 = Color3.fromRGB(79, 147, 238)
                    f.BackgroundTransparency = 0.7
                    f.BorderSizePixel = 0
                    f.Parent = Instance.new('ScreenGui', pg)
                    f.Parent.IgnoreGuiInset = true
                    f.Parent.ResetOnSpawn = false
                    TweenService:Create(f, TweenInfo.new(0.35), {BackgroundTransparency = 1}):Play()
                    task.delay(0.4, function() pcall(function() f.Parent:Destroy() end) end)
                end)
            end
            had = has
        end
    end)
end)


pcall(function()
    task.spawn(function()
        while not (Yuri and Yuri.destroyed) do
            task.wait(0.04)
            local char = player.Character
            if not char then continue end
            local ball = workspace:FindFirstChild('Football') or workspace:FindFirstChild('Ball')
            if not ball then
                for _, o in ipairs(workspace:GetChildren()) do
                    if o.Name:lower():find('football') or o.Name:lower():find('ball') then
                        if o:IsA('BasePart') or o:FindFirstChildWhichIsA('BasePart') then ball = o break end
                    end
                end
            end
            if not ball then continue end
            local bp = ball:IsA('BasePart') and ball or ball:FindFirstChildWhichIsA('BasePart')
            if not bp then continue end
            local hrp = char:FindFirstChild('HumanoidRootPart')
            if not hrp then continue end
            local d = (bp.Position - hrp.Position).Magnitude
            if d > 6 then continue end
            local want = (S.desyncMagnet and S.desyncMagnet.Value)
                or (S.magEnhancer and S.magEnhancer.Value)
                or (S.pullVector and S.pullVector.Value)
                or (S.autoCatch and S.autoCatch.Value)
            if not want then continue end
            for _, v in ipairs(char:GetDescendants()) do
                if v:IsA('BasePart') then
                    local n = v.Name:lower()
                    if n:find('catch') or n:find('hand') or n:find('arm') or n == 'left arm' or n == 'right arm' then
                        pcall(function()
                            firetouchinterest(bp, v, 0)
                            firetouchinterest(bp, v, 1)
                        end)
                    end
                end
            end
            if d < 2.5 and S.autoCatch and S.autoCatch.Value and yuriFire then
                yuriFire('PlayerActions', 'catch')
                yuriFire('Game', 'Catch')
            end
        end
    end)
end)


print('[yuri] Football Fusion 3 ready')
print('[yuri] QBA V2 | SmartFit | Mags | Kicker | Visuals | Auto Captain')

task.spawn(function()
    local phase = 0
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.12)
        if not S.baitRush or not S.baitRush.Value then phase = 0 continue end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local qb = nil
        for _, pl in ipairs(Players:GetPlayers()) do
            if pl ~= player and pl.Character and pl.Character:FindFirstChild('Football') then
                qb = pl.Character:FindFirstChild('HumanoidRootPart')
                break
            end
        end
        if not qb then continue end
        local away = hrp.Position - qb.Position
        away = Vector3.new(away.X, 0, away.Z)
        if away.Magnitude < 0.1 then continue end
        phase = phase + 1
        if phase % 10 < 4 then
            hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + away.Unit)
        else
            hrp.CFrame = CFrame.new(hrp.Position, hrp.Position - away.Unit)
        end
    end
end)

task.spawn(function()
    -- Auto Reel rewrite: predict ball path, stronger air pull, ground MoveTo
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.03)
        if not S.autoReel or not S.autoReel.Value then continue end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        if not hrp or not hum then continue end
        if hum.Health <= 0 then continue end

        local ball = nil
        pcall(function()
            if type(findClosestBall) == 'function' then
                ball = findClosestBall()
            elseif S.findClosestBall then
                ball = S.findClosestBall()
            end
        end)
        if not ball then
            pcall(function()
                local best, bd = nil, 1e9
                for _, v in ipairs(workspace:GetChildren()) do
                    if v:IsA('BasePart') and v.Name == 'Football' then
                        local d = (v.Position - hrp.Position).Magnitude
                        if d < bd then best, bd = v, d end
                    end
                end
                ball = best
            end)
        end
        if not ball or not ball.Parent then continue end

        local held = false
        pcall(function()
            if ball:IsDescendantOf(char) then held = true return end
            for _, pl in ipairs(Players:GetPlayers()) do
                if pl ~= player and pl.Character and ball:IsDescendantOf(pl.Character) then
                    held = true
                    break
                end
            end
        end)
        if held then continue end

        local rad = math.clamp(tonumber(S.autoReelPower and S.autoReelPower.Value) or 28, 10, 90)
        local bpos = ball.Position
        local bvel = Vector3.zero
        pcall(function() bvel = ball.AssemblyLinearVelocity end)
        -- short prediction so we lead the ball instead of chasing last frame
        local pred = bpos + bvel * 0.12
        local to = pred - hrp.Position
        local d = to.Magnitude
        if d > rad or d < 0.85 then continue end

        local st = hum:GetState()
        local inAir = st == Enum.HumanoidStateType.Freefall
            or st == Enum.HumanoidStateType.Jumping
            or st == Enum.HumanoidStateType.Physics

        if inAir then
            local vel = hrp.AssemblyLinearVelocity
            local boost = math.clamp(12 + (rad - d) * 0.45, 10, 36)
            local targetVel = to.Unit * boost + Vector3.new(0, math.clamp(vel.Y, -10, 28) * 0.4, 0)
            pcall(function()
                hrp.AssemblyLinearVelocity = vel:Lerp(targetVel, 0.42)
            end)
        else
            pcall(function()
                hum:MoveTo(pred)
            end)
            -- light face + nudge when close
            if d < 10 then
                pcall(function()
                    local flat = Vector3.new(to.X, 0, to.Z)
                    if flat.Magnitude > 0.2 then
                        hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + flat.Unit)
                    end
                end)
            end
        end
    end
end)
print('[yuri] re-execute safe | unload via getgenv().YuriHub:Unload()')
pcall(function()
    local pg = S.getGuiParent()
    local sg = Instance.new('ScreenGui')
    sg.Name = 'YuriReadyToast'
    sg.ResetOnSpawn = false
    sg.IgnoreGuiInset = true
    sg.DisplayOrder = 200
    sg.Parent = pg
    local f = Instance.new('Frame')
    f.AnchorPoint = Vector2.new(1, 1)
    f.Position = UDim2.new(1, -16, 1, -16)
    f.Size = UDim2.fromOffset(260, 52)
    f.BackgroundColor3 = Color3.fromRGB(28, 32, 40)
    f.BackgroundTransparency = 0.12
    f.BorderSizePixel = 0
    f.Parent = sg
    Instance.new('UICorner', f).CornerRadius = UDim.new(0, 12)
    local st = Instance.new('UIStroke')
    st.Color = Color3.fromRGB(79, 147, 238)
    st.Thickness = 1
    st.Transparency = 0.35
    st.Parent = f
    local t = Instance.new('TextLabel')
    t.BackgroundTransparency = 1
    t.Size = UDim2.fromScale(1, 1)
    t.Font = Enum.Font.GothamMedium
    t.TextSize = 14
    t.TextColor3 = Color3.fromRGB(233, 237, 245)
    t.Text = 'yuri  ·  FF3 ready'
    t.Parent = f
    task.delay(10, function()
        pcall(function() sg:Destroy() end)
    end)
end)


-- load watermark (match cons beta layout)
task.spawn(function()
	local pg
	pcall(function()
		if gethui then pg = gethui() end
	end)
	if not pg then pcall(function() pg = game:GetService("CoreGui") end) end
	if not pg then
		pcall(function()
			pg = lp:FindFirstChild("PlayerGui") or lp:WaitForChild("PlayerGui", 3)
		end)
	end
	if not pg then return end

	local sg = Instance.new("ScreenGui")
	sg.Name = "YuriWatermark"
	sg.IgnoreGuiInset = true
	sg.ResetOnSpawn = false
	sg.DisplayOrder = 250
	sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	sg.Parent = pg
	pcall(function()
		if getgenv().YuriProtectGui then getgenv().YuriProtectGui(sg) end
	end)

	-- dead-center full-screen label like CONSBETA
	local label = Instance.new("TextLabel")
	label.Name = "Mark"
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(1, 0.18)
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.ZIndex = 10
	-- spaced letters like CONSBETA tracking
	label.Text = "Y U R I"
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(0, 0, 0)
	label.TextStrokeColor3 = Color3.fromRGB(255, 255, 255)
	label.TextStrokeTransparency = 0
	label.TextTransparency = 1
	label.Parent = sg

	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = 28
	constraint.MaxTextSize = 72
	constraint.Parent = label

	-- soft second pass S.stroke (cons has thick edge)
	local under = label:Clone()
	under.Name = "MarkUnder"
	under.TextColor3 = Color3.fromRGB(0, 0, 0)
	under.TextStrokeTransparency = 1
	under.TextTransparency = 1
	under.ZIndex = 9
	under.Parent = sg
	-- slight offset shadow for depth
	under.Position = UDim2.new(0.5, 2, 0.5, 2)

	S.setA = function(a)
		label.TextTransparency = a
		label.TextStrokeTransparency = a * 0.05
		under.TextTransparency = math.min(1, a + 0.15)
	end

	-- fade in (quick)
	for i = 10, 0, -1 do
		S.setA(i / 10)
		task.wait(0.025)
	end
	-- hold on screen (locker room length feel)
	task.wait(3.2)
	-- fade out
	for i = 0, 10 do
		S.setA(i / 10)
		task.wait(0.035)
	end
	pcall(function() sg:Destroy() end)
end)


-- flags export (cons-style path keys)

getgenv().YuriImportFlags = function(jsonStr)
    local HttpService = game:GetService("HttpService")
    if (not jsonStr or jsonStr == "") and getclipboard then
        pcall(function() jsonStr = getclipboard() end)
    end
    if type(jsonStr) ~= "string" or #jsonStr < 5 then return false, "no json" end
    local ok, data = pcall(function() return HttpService:JSONDecode(jsonStr) end)
    if not ok or type(data) ~= "table" then return false, "bad json" end
    local flags = data.Flags or data
    if type(flags) ~= "table" then return false, "no flags" end
    local map = {
        ["QB Aimbot/Enable QB Aimbot"] = S.enableQbAimbot,
        ["QB Aimbot/SmartFit"] = S.smartFit,
        ["QB Aimbot/Smart Aimbot"] = S.smartAimbot,
        ["QB Aimbot/Mouse Aimbot"] = S.throwAimbot,
        ["QB Aimbot/Anti OOB"] = S.antiOOB or antiOob,
        ["Catching/Football Magnets"] = S.footballMagnets,
        ["Catching/Pull Vector"] = S.pullVector,
        ["Player/Angle Enhancer"] = S.angleEnhancer,
        ["Automatics/Auto Rush"] = S.autoRush,
        ["Automatics/Auto Catch"] = S.autoCatch,
    }
    local n = 0
    for k, v in pairs(flags) do
        local el = map[k]
        if el then
            pcall(function()
                if el.Set then el:Set(v and true or false)
                elseif el.SetValue then el:SetValue(v and true or false)
                else el.Value = v and true or false end
            end)
            n = n + 1
        end
    end
    return true, n
end

getgenv().YuriExportFlags = function()
    local flags = {}
    S.put = function(path, v)
        if v ~= nil then flags[path] = v end
    end
    pcall(function()
        S.put("QB Aimbot/Enable QB Aimbot", S.enableQbAimbot and S.enableQbAimbot.Value)
        S.put("QB Aimbot/SmartFit", S.smartFit and S.smartFit.Value)
        S.put("QB Aimbot/Smart Aimbot", S.smartAimbot and S.smartAimbot.Value)
        S.put("QB Aimbot/Mouse Aimbot", S.throwAimbot and S.throwAimbot.Value)
        S.put("QB Aimbot/Anti OOB", (S.antiOOB or antiOob) and (S.antiOOB or antiOob).Value)
        S.put("Catching/Football Magnets", S.footballMagnets and S.footballMagnets.Value)
        S.put("Catching/Pull Vector", S.pullVector and S.pullVector.Value)
        S.put("Player/Walk Speed", S.customWalkSpeed and S.customWalkSpeed.Value)
        S.put("Player/Angle Enhancer", S.angleEnhancer and S.angleEnhancer.Value)
        S.put("Automatics/Auto Rush", S.autoRush and S.autoRush.Value)
        S.put("Automatics/Auto Catch", S.autoCatch and S.autoCatch.Value)
    end)
    local HttpService = game:GetService("HttpService")
    local payload = HttpService:JSONEncode({Flags = flags, Options = {}, Toggles = {}})
    if setclipboard then setclipboard(payload) end
    return payload
end


-- reset stuck PlatformStand / BodyVelocity on respawn
pcall(function()
    S.yuriResetMoveState = function(char)
        task.defer(function()
            local hum = char and char:FindFirstChildOfClass('Humanoid')
            if hum then pcall(function() hum.PlatformStand = false end) end
            if char then
                for _, v in ipairs(char:GetDescendants()) do
                    if v:IsA('BodyVelocity') and (v.Name:find('Yuri') or v.Name:find('yuri') or v.Name == 'FlyBV') then
                        pcall(function() v:Destroy() end)
                    end
                end
            end
        end)
    end
    local lp = Players.LocalPlayer or player
    if lp then
        if lp.Character then S.yuriResetMoveState(lp.Character) end
        lp.CharacterAdded:Connect(function(c) S.yuriResetMoveState(c) end)
    end
end)

print("[yuri] loaded")

-- Dive Assist: aim into predicted ball path on dive
pcall(function()
    S.predictBall = function(ball, tsec)
        tsec = tsec or 0.35
        if YuriFlight and YuriFlight.predict then
            local ok, pred = pcall(YuriFlight.predict, ball, tsec)
            if ok and pred then return pred end
        end
        local p = ball.Position
        local v = Vector3.zero
        pcall(function() v = ball.AssemblyLinearVelocity end)
        return p + v * tsec + Vector3.new(0, -28 * 0.5 * tsec * tsec, 0)
    end
    UserInputService.InputBegan:Connect(function(input, gpe)
        if gpe then return end
        if not S.diveAssist or not S.diveAssist.Value then return end
        local isDive = (input.KeyCode == Enum.KeyCode.Q) or (input.KeyCode == Enum.KeyCode.ButtonX)
            or (input.UserInputType == Enum.UserInputType.Touch and false)
        -- also detect when humanoid enters dive-like freefall with high horiz soon after jump is handled below
        if not isDive then return end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then return end
        local ball = findClosestBall and findClosestBall()
        if not ball then return end
        local pred = S.predictBall(ball, 0.4)
        local dir = pred - hrp.Position
        if dir.Magnitude < 1 then return end
        dir = dir.Unit
        pcall(function()
            local look = CFrame.lookAt(hrp.Position, hrp.Position + Vector3.new(dir.X, 0, dir.Z))
            hrp.CFrame = CFrame.new(hrp.Position) * (look - look.Position)
            local boost = (S.diveBoostPower and tonumber(S.diveBoostPower.Value)) or 8
            hrp.AssemblyLinearVelocity = Vector3.new(dir.X * (12 + boost), math.clamp(dir.Y * 6, -5, 12), dir.Z * (12 + boost))
        end)
    end)
    -- mobile / state based
    RunService.Heartbeat:Connect(function()
        if not S.diveAssist or not S.diveAssist.Value then return end
        if yuriMobile and ((_yuriFrame or 0) % 4) ~= 0 then return end
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hum or not hrp then return end
        local st = hum:GetState()
        if st ~= Enum.HumanoidStateType.Physics and st ~= Enum.HumanoidStateType.Freefall then return end
        local ball = findClosestBall and findClosestBall()
        if not ball then return end
        local pred = S.predictBall(ball, 0.3)
        local to = pred - hrp.Position
        if to.Magnitude > 55 or to.Magnitude < 2 then return end
        local flat = Vector3.new(to.X, 0, to.Z)
        if flat.Magnitude < 1 then return end
        pcall(function()
            local v = hrp.AssemblyLinearVelocity
            local add = flat.Unit * 2.2
            hrp.AssemblyLinearVelocity = Vector3.new(v.X + add.X, v.Y, v.Z + add.Z)
        end)
    end)
end)


task.spawn(function()
    local lastFire = 0
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.04)
        if not S.fireTech or not S.fireTech.Value then continue end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local ball
        pcall(function()
            for _, o in ipairs(workspace:GetChildren()) do
                if YuriFlight and YuriFlight.isLoose and YuriFlight.isLoose(o) then ball = o break end
            end
        end)
        if not ball then continue end
        if (ball.Position - hrp.Position).Magnitude < 8 and os.clock() - lastFire > 0.85 then
            lastFire = os.clock()
            local dur = tonumber(S.fireTechDuration and S.fireTechDuration.Value) or 0.15
            pcall(function()
                local hum = char:FindFirstChildOfClass('Humanoid')
                if not hum then return end
                local old = hum.WalkSpeed
                hum.WalkSpeed = 0
                task.delay(dur, function() pcall(function() if hum.Parent then hum.WalkSpeed = old end end) end)
            end)
        end
    end
end)

-- Yuri 3.2.50 — Nova-gap features (better defaults + safer)
task.spawn(function()
    local armOrig = {}
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.15)
        local char = player.Character
        if not char then continue end
        -- Arm Resize
        if S.armResize and S.armResize.Value then
            local sz = tonumber(S.armResizeSize and S.armResizeSize.Value) or 1.8
            for _, name in ipairs({'Left Arm','Right Arm','LeftHand','RightHand','LeftLowerArm','RightLowerArm','LeftUpperArm','RightUpperArm'}) do
                local p = char:FindFirstChild(name)
                if p and p:IsA('BasePart') then
                    if not armOrig[p] then armOrig[p] = p.Size end
                    pcall(function() p.Size = armOrig[p] * Vector3.new(1, sz, 1) end)
                end
            end
        end
        -- Catch Resize (catch parts)
        if S.catchResize and S.catchResize.Value then
            local sz = tonumber(S.catchResizeValue and S.catchResizeValue.Value) or 2
            for _, d in ipairs(char:GetDescendants()) do
                if d:IsA('BasePart') and string.lower(d.Name):sub(1,5) == 'catch' then
                    pcall(function()
                        if not d:GetAttribute('YuriOrig') then
                            d:SetAttribute('YuriOrig', true)
                            d:SetAttribute('YuriSX', d.Size.X)
                            d:SetAttribute('YuriSY', d.Size.Y)
                            d:SetAttribute('YuriSZ', d.Size.Z)
                        end
                        local ox = d:GetAttribute('YuriSX') or d.Size.X
                        local oy = d:GetAttribute('YuriSY') or d.Size.Y
                        local oz = d:GetAttribute('YuriSZ') or d.Size.Z
                        d.Size = Vector3.new(ox*sz, oy*sz, oz*sz)
                    end)
                end
            end
        end
        -- Remove Gloves / Uniform (client)
        if S.removeGloves and S.removeGloves.Value then
            pcall(function()
                for _, d in ipairs(char:GetDescendants()) do
                    local n = string.lower(d.Name)
                    if (d:IsA('BasePart') or d:IsA('Accessory') or d:IsA('MeshPart')) and (n:find('glove') or n:find('hand')) then
                        if d:IsA('BasePart') or d:IsA('MeshPart') then d.Transparency = 1 end
                        if d:IsA('Accessory') then d:Destroy() end
                    end
                end
            end)
        end
        if S.removeUniform and S.removeUniform.Value then
            pcall(function()
                for _, d in ipairs(char:GetDescendants()) do
                    local n = string.lower(d.Name)
                    if d:IsA('BasePart') and (n:find('jersey') or n:find('shirt') or n:find('pants') or n:find('uniform')) then
                        d.Transparency = 1
                    end
                end
            end)
        end
    end
end)

-- CFrame Walkspeed
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait()
        if not S.cframeSpeed or not S.cframeSpeed.Value then continue end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        if not hrp or not hum then continue end
        local dir = hum.MoveDirection
        if dir.Magnitude < 0.05 then continue end
        local amt = tonumber(S.cframeSpeedAmt and S.cframeSpeedAmt.Value) or 2.2
        pcall(function()
            hrp.CFrame = hrp.CFrame + dir.Unit * amt * 0.35
        end)
    end
end)

-- Boost Enhancer (air + players under only)
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.05)
        if not S.boostEnhancer or not S.boostEnhancer.Value then continue end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        if not hrp or not hum then continue end
        if hum.FloorMaterial ~= Enum.Material.Air and hum.FloorMaterial ~= Enum.Material.ForceField then continue end
        local under = false
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= player and plr.Character and plr.Character:FindFirstChild('HumanoidRootPart') then
                local o = plr.Character.HumanoidRootPart
                local d = (o.Position - hrp.Position)
                if d.Y < -1 and d.Y > -12 and math.abs(d.X) < 6 and math.abs(d.Z) < 6 then
                    under = true
                    break
                end
            end
        end
        if under then
            local pwr = tonumber(S.boostEnhancerPower and S.boostEnhancerPower.Value) or 14
            pcall(function()
                hrp.AssemblyLinearVelocity = hrp.AssemblyLinearVelocity + Vector3.new(0, math.min(pwr, 22), 0)
            end)
        end
    end
end)

-- Dive Extender + Impact
task.spawn(function()
    local lastDive = 0
    UserInputService.InputBegan:Connect(function(input, gpe)
        if gpe then return end
        if input.KeyCode ~= Enum.KeyCode.E and input.KeyCode ~= Enum.KeyCode.ButtonX then return end
        if not S.diveExtender or not S.diveExtender.Value then return end
        if os.clock() - lastDive < 0.4 then return end
        lastDive = os.clock()
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then return end
        local range = tonumber(S.diveExtenderRange and S.diveExtenderRange.Value) or 4
        local look = hrp.CFrame.LookVector
        pcall(function()
            hrp.CFrame = hrp.CFrame + look * range * 0.55 + Vector3.new(0, 0.4, 0)
            if S.diveImpact and S.diveImpact.Value then
                hrp.AssemblyLinearVelocity = look * (18 + range) + Vector3.new(0, 6, 0)
            end
        end)
    end)
end)

-- Dive Timing assist (predict toward ball)
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.08)
        if not S.diveTiming or not S.diveTiming.Value then continue end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local ball
        pcall(function()
            for _, o in ipairs(workspace:GetChildren()) do
                if YuriFlight and YuriFlight.isLoose and YuriFlight.isLoose(o) then ball = o break end
            end
        end)
        if not ball then continue end
        local pred = ball.Position
        pcall(function() pred = YuriFlight.predict(ball, 0.28) end)
        local d = (pred - hrp.Position).Magnitude
        if d < 14 and d > 3 then
            -- soft aim assist on velocity only
            pcall(function()
                local to = (pred - hrp.Position)
                if to.Magnitude > 1 then
                    local v = hrp.AssemblyLinearVelocity
                    hrp.AssemblyLinearVelocity = v:Lerp(to.Unit * math.min(v.Magnitude + 4, 42) + Vector3.new(0, v.Y, 0), 0.12)
                end
            end)
        end
    end
end)

-- Endzone Reach (extend touch when near goal line - client nudge)
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        if not S.endzoneReach or not S.endzoneReach.Value then continue end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        -- only when holding ball
        local has = char:FindFirstChild('Football') ~= nil
        if not has then continue end
        local dist = tonumber(S.endzoneReachDist and S.endzoneReachDist.Value) or 5
        -- soft forward stretch toward field Z extremes (generic)
        local z = hrp.Position.Z
        if math.abs(z) > 40 then
            local dir = z > 0 and 1 or -1
            pcall(function()
                hrp.CFrame = hrp.CFrame + Vector3.new(0, 0, dir * dist * 0.08)
            end)
        end
    end
end)

-- Ball ESP
task.spawn(function()
    local draws = {}
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.12)
        for b, ad in pairs(draws) do
            if not S.ballEsp or not S.ballEsp.Value or not b.Parent then
                pcall(function() ad:Destroy() end)
                draws[b] = nil
            end
        end
        if not S.ballEsp or not S.ballEsp.Value then continue end
        for _, o in ipairs(workspace:GetChildren()) do
            if YuriFlight and YuriFlight.isLoose and YuriFlight.isLoose(o) then
                if not draws[o] then
                    local ad = Instance.new('Highlight')
                    ad.FillTransparency = 0.55
                    ad.OutlineTransparency = 0.2
                    ad.Parent = o
                    draws[o] = ad
                end
                pcall(function()
                    local c = (S.ballEspColor and S.ballEspColor.Value) or Color3.fromRGB(255, 200, 40)
                    draws[o].FillColor = c
                    draws[o].OutlineColor = c
                end)
            end
        end
    end
end)

-- Anti Down (reduce sit/down states)
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.2)
        if not S.antiDown or not S.antiDown.Value then continue end
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass('Humanoid')
        if not hum then continue end
        pcall(function()
            if hum.Sit then hum.Sit = false end
            if hum:GetState() == Enum.HumanoidStateType.FallingDown
                or hum:GetState() == Enum.HumanoidStateType.Ragdoll
                or hum:GetState() == Enum.HumanoidStateType.PlatformStanding then
                hum:ChangeState(Enum.HumanoidStateType.GettingUp)
            end
        end)
    end
end)

-- Mobile Aimbot Button
task.spawn(function()
    local btn
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.5)
        if S.aimbotButton and S.aimbotButton.Value and yuriMobile then
            if not btn or not btn.Parent then
                local pg = player:FindFirstChild('PlayerGui') or player:WaitForChild('PlayerGui', 2)
                if pg then
                    local gui = Instance.new('ScreenGui')
                    gui.Name = 'YuriAimbotBtn'
                    gui.ResetOnSpawn = false
                    gui.Parent = pg
                    btn = Instance.new('TextButton')
                    btn.Size = UDim2.fromOffset(90, 90)
                    btn.Position = UDim2.new(1, -110, 0.55, 0)
                    btn.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
                    btn.TextColor3 = Color3.fromRGB(240, 240, 245)
                    btn.Text = 'LOCK'
                    btn.Font = Enum.Font.GothamBold
                    btn.TextSize = 16
                    btn.Parent = gui
                    Instance.new('UICorner', btn).CornerRadius = UDim.new(0, 12)
                    btn.MouseButton1Click:Connect(function()
                        pcall(function()
                            if S.enableQbAimbot then S.enableQbAimbot.Value = not S.enableQbAimbot.Value end
                            btn.Text = (S.enableQbAimbot and S.enableQbAimbot.Value) and 'ON' or 'LOCK'
                        end)
                    end)
                end
            end
        else
            if btn and btn.Parent then
                pcall(function() btn.Parent:Destroy() end)
                btn = nil
            end
        end
    end
end)



-- Kick Block Enhancer: soft reach nudge when enemy kicking
task.spawn(function()
    while not (Yuri and Yuri.destroyed) do
        task.wait(0.1)
        if not S.kickBlockEnhancer or not S.kickBlockEnhancer.Value then continue end
        local char = player.Character
        local hrp = char and char:FindFirstChild('HumanoidRootPart')
        if not hrp then continue end
        local ball
        pcall(function()
            for _, o in ipairs(workspace:GetChildren()) do
                if YuriFlight and YuriFlight.isLoose and YuriFlight.isLoose(o) then ball = o break end
            end
        end)
        if not ball then continue end
        local d = (ball.Position - hrp.Position).Magnitude
        if d < 18 and d > 2 then
            pcall(function()
                local to = (ball.Position - hrp.Position)
                if to.Magnitude > 1 then
                    hrp.CFrame = hrp.CFrame + to.Unit * 0.35
                end
            end)
        end
    end
end)


-- Cycle WR target for mobile/controller (safe no-op if QBA off)
S.yuriCycleWR = function(dir)
    dir = tonumber(dir) or 1
    pcall(function()
        if not S.enableQbAimbot or not S.enableQbAimbot.Value then return end
        local list = {}
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= player and plr.Character and plr.Character:FindFirstChild('HumanoidRootPart') then
                local same = player.Team and plr.Team and player.Team == plr.Team
                if same then list[#list+1] = plr end
            end
        end
        if #list == 0 then return end
        local cur = getgenv().YuriLockedWR
        local idx = 1
        for i, p in ipairs(list) do
            if cur and p == cur then idx = i break end
        end
        idx = ((idx - 1 + dir) % #list) + 1
        getgenv().YuriLockedWR = list[idx]
        if typeof(lockedWR) ~= 'nil' then
            pcall(function() lockedWR = list[idx] end)
        end
    end)
end


-- ============================================================
-- Yuri unified keybind dispatcher (keyboard)
-- Defaults (no overlaps):
--   V  = QBA toggle
--   Q  = Lock target
--   Z  = Cycle throw mode
--   R/F = Angle +/-
--   1-5 = Pass modes
--   T  = Throw away
--   M  = Magnets
--   N  = Auto Catch
--   H  = Angle Enhancer
--   G  = Freeze
--   C  = Dive anytime
--   LeftAlt = Quick TP
--   B  = Pump fake
--   P  = Panic
--   RightCtrl = Menu
-- ============================================================
pcall(function()
    if S._yuriKeyDispatcher then return end
    S._yuriKeyDispatcher = true
    local UIS = game:GetService('UserInputService')
    local function keyEq(bind, code)
        if bind == nil or code == nil then return false end
        local v = bind
        if type(bind) == 'table' and bind.Value ~= nil then v = bind.Value end
        if typeof(v) == 'EnumItem' then return code == v end
        if type(v) == 'string' then return code.Name == v or tostring(code) == v end
        return false
    end
    local function flip(flag)
        if not flag then return end
        pcall(function()
            if flag.Set then flag:Set(not flag.Value) else flag.Value = not flag.Value end
        end)
    end
    UIS.InputBegan:Connect(function(input, gpe)
        if gpe then return end
        if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
        local k = input.KeyCode

        -- Menu
        if keyEq(S.menuKeybind, k) or k == Enum.KeyCode.RightControl then
            pcall(function()
                if Window and Window.Gui then
                    local main = Window.Gui:FindFirstChild('Main')
                    if main then main.Visible = not main.Visible end
                elseif YuriUI and YuriUI._lastGui then
                    local main = YuriUI._lastGui:FindFirstChild('Main')
                    if main then main.Visible = not main.Visible end
                end
            end)
            return
        end

        -- Magnets
        if keyEq(S.magnetsKeybind, k) or k == Enum.KeyCode.M then
            flip(S.enableMagnets or S.footballMagnets or S.magnetsEnabled)
            pcall(function() if YuriLib and YuriLib.Notify then YuriLib.Notify('Magnets', 'toggled', 0.6) end end)
            return
        end

        -- Auto Catch
        if keyEq(S.autoCatchKeybind, k) or k == Enum.KeyCode.N then
            flip(S.autoCatch or S.enableAutoCatch)
            pcall(function() if YuriLib and YuriLib.Notify then YuriLib.Notify('Auto Catch', 'toggled', 0.6) end end)
            return
        end

        -- Angle Enhancer
        if keyEq(S.angleEnhancerKeybind, k) or k == Enum.KeyCode.H then
            flip(S.angleEnhancer or S.enableAngleEnhancer or S.aeEnabled)
            pcall(function() if YuriLib and YuriLib.Notify then YuriLib.Notify('AE', 'toggled', 0.6) end end)
            return
        end
    end)
end)

-- Controller binds (Cons-style) — Gamepad1
task.spawn(function()
    local UIS = UserInputService
    S.onInput = function(input, gpe)
        if gpe then return end
        local t = input.UserInputType
        if t ~= Enum.UserInputType.Gamepad1 and t ~= Enum.UserInputType.Gamepad2 then return end
        local k = input.KeyCode
        -- ButtonL1 / LB = toggle QBA
        if k == Enum.KeyCode.ButtonL1 then
            pcall(function()
                if S.enableQbAimbot then
                    if S.enableQbAimbot.Set then S.enableQbAimbot:Set(not S.enableQbAimbot.Value)
                    else S.enableQbAimbot.Value = not S.enableQbAimbot.Value end
                end
            end)
        -- ButtonR1 / RB = cycle throw mode
        elseif k == Enum.KeyCode.ButtonR1 then
            pcall(function()
                if S.forcedPassMode then
                    local opts = {'Bullet', 'Dime', 'Mag', 'Dive', 'Jump', 'Angle'}
                    pcall(function()
                        if S.forcedPassMode.Options and type(S.forcedPassMode.Options) == 'table' then
                            opts = S.forcedPassMode.Options
                        end
                    end)
                    local cur = S.forcedPassMode.Value
                    local idx = 1
                    for i, o in ipairs(opts) do if o == cur then idx = i break end end
                    local n = opts[(idx % #opts) + 1]
                    pcall(function()
                        S.forcedPassMode.Value = n
                        if S.forcedPassMode.Set then S.forcedPassMode:Set(n) end
                        if S.forcedPassMode.SetValue then S.forcedPassMode:SetValue(n) end
                    end)
                end
            end)
        -- ButtonY = lock / force enable
        elseif k == Enum.KeyCode.ButtonY then
            pcall(function()
                if S.enableQbAimbot then S.enableQbAimbot.Value = true end
            end)
        -- ButtonX = angle nudge handled elsewhere; ButtonB cancel aimbot
        elseif k == Enum.KeyCode.ButtonB then
            pcall(function()
                if S.enableQbAimbot then if S.enableQbAimbot then S.enableQbAimbot.Value = false end end
            end)
        -- DPad Left/Right = cycle WR (mobile style on controller)
        elseif k == Enum.KeyCode.DPadLeft then
            pcall(function()
                if type(S.yuriCycleWR) == 'function' then S.yuriCycleWR(-1) end
            end)
        elseif k == Enum.KeyCode.DPadRight then
            pcall(function()
                if type(S.yuriCycleWR) == 'function' then S.yuriCycleWR(1) end
            end)
        end
    end
    UIS.InputBegan:Connect(function(...) if S.onInput then S.onInput(...) elseif onInput then onInput(...) end end)
end)

print("[yuri] 3.2.95 — unload stops workers, catchEffectFlash, chat cleanup")
print("[yuri] tip: mobile WR < > arrows lock target; High Arc + Jump When Open in QB Aimbot")

pcall(function()
    if Window and type(Window.SelectTab) == 'function' then
        Window:SelectTab('QB Aimbot')
    end
end)
pcall(S._publish)
print("[yuri] features published")