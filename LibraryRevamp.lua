local Players          = game:GetService("Players")
local TweenService     = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService       = game:GetService("RunService")
local SoundService     = game:GetService("SoundService")
local TextService      = game:GetService("TextService")
local HttpService      = game:GetService("HttpService")
local ContentProvider  = game:GetService("ContentProvider")
local Debris           = game:GetService("Debris")

local LocalPlayer = Players.LocalPlayer

local Library = {
	Version = "1.0.0",
	Windows = {},
	Flags = {},
	Unloaded = false,
	_listening = false,
	_unloadCallbacks = {},
}

--------------------------------------------------------------------------------
-- Theme
--------------------------------------------------------------------------------
local Theme = {
	Backdrop  = Color3.fromRGB(205, 200, 177), -- window body
	Panel     = Color3.fromRGB(214, 209, 186),
	Item      = Color3.fromRGB(181, 176, 155), -- rows / tab buttons
	Dark      = Color3.fromRGB(78, 75, 66),    -- squares, hover fill, text
	Header    = Color3.fromRGB(94, 92, 85),    -- title bar
	Text      = Color3.fromRGB(78, 75, 66),
	TextLight = Color3.fromRGB(220, 215, 192),
	Line      = Color3.fromRGB(165, 160, 140),
	Notify    = Color3.fromRGB(246, 241, 206),
}
Library.Theme = Theme

-- Muted (placeholder text) follows the other colors unless a theme sets its own.
local function mutedOf(t) return t.Item:Lerp(t.Text, 0.7) end
Theme.Muted = mutedOf(Theme)

-- Switching themes finds what each color is for (its key above) by the color itself, so no two
-- keys may share one: a color that is already taken moves by 1/255, which can't be seen.
-- White, black and Roblox's default grey stay out of it: pictures, shadows and flashes use them.
local THEME_KEYS = { "Dark", "TextLight", "Header", "Backdrop", "Panel", "Item", "Line", "Notify", "Text", "Muted" }
local roleOf = {} -- color as hex -> key
local function separateColors()
	table.clear(roleOf)
	local taken = { ffffff = true, ["000000"] = true, a3a2a5 = true }
	for _, key in ipairs(THEME_KEYS) do
		local c = Theme[key]
		local r, g, b = math.round(c.R * 255), math.round(c.G * 255), math.round(c.B * 255)
		local step = b < 128 and 1 or -1
		local color = Color3.fromRGB(r, g, b)
		while taken[color:ToHex():lower()] do
			b += step
			color = Color3.fromRGB(r, g, b)
		end
		local hex = color:ToHex():lower()
		taken[hex] = true
		roleOf[hex] = key
		Theme[key] = color
	end
end
separateColors()

-- Fonts are Font objects (FontFace), so custom font files work too.
local function makeFont(source, weight)
	local family = source
	if typeof(source) == "EnumItem" then family = Font.fromEnum(source).Family end
	return Font.new(family, weight or Enum.FontWeight.Regular)
end

-- Built-in Roblox fonts that sit closest to NieR's clean gothic UI type.
-- "Gotham" (medium weight) is the Studio default. In an executor the library swaps to
-- a NieR-style font file on load (see "Custom fonts" below).
Library.FontPresets = {
	Gotham       = Enum.Font.Gotham,
	Arimo        = Enum.Font.Arimo,
	Montserrat   = Enum.Font.Montserrat,
	Nunito       = Enum.Font.Nunito,
	Ubuntu       = Enum.Font.Ubuntu,
	TitilliumWeb = Enum.Font.TitilliumWeb,
	SourceSans   = Enum.Font.SourceSans,
}
Theme.Font     = makeFont(Enum.Font.Gotham, Enum.FontWeight.Medium)
Theme.FontBold = makeFont(Enum.Font.Gotham, Enum.FontWeight.Bold)

-- Accepts a preset name ("Montserrat"), an Enum.Font, a family path, or a Font object.
-- Call before CreateWindow.
function Library:SetFont(font, weight)
	if typeof(font) == "Font" then
		Theme.Font = Font.new(font.Family, weight or font.Weight)
		Theme.FontBold = Font.new(font.Family, Enum.FontWeight.Bold)
		return
	end
	local source = self.FontPresets[font] or font
	Theme.Font = makeFont(source, weight or Enum.FontWeight.Medium)
	Theme.FontBold = makeFont(source, Enum.FontWeight.Bold)
end

--------------------------------------------------------------------------------
-- Executor helpers (all optional; nil in Studio)
--------------------------------------------------------------------------------
local fs = {
	writefile      = writefile,
	readfile       = readfile,
	isfile         = isfile,
	isfolder       = isfolder,
	makefolder     = makefolder,
	listfiles      = listfiles,
	delfile        = delfile,
	getcustomasset = getcustomasset or getsynasset,
	request        = (syn and syn.request) or (http and http.request) or http_request or request,
}

--------------------------------------------------------------------------------
-- Utilities
--------------------------------------------------------------------------------
local function create(class, props, children)
	local inst = Instance.new(class)
	local parent
	for k, v in pairs(props or {}) do
		if k == "Parent" then parent = v else inst[k] = v end
	end
	for _, child in ipairs(children or {}) do child.Parent = inst end
	if parent then inst.Parent = parent end
	return inst
end

-- Colors that are fading right now: [instance][property] = { Tween, Role }. A theme change
-- sends them to the new color instead of letting them end on the old theme's.
local fading = {}
local function playTween(inst, info, props)
	local t = TweenService:Create(inst, info, props)
	t:Play()
	return t
end
local function tween(inst, time, props, style, dir)
	local info = TweenInfo.new(time, style or Enum.EasingStyle.Quart, dir or Enum.EasingDirection.Out)
	local colors, rest
	for prop, value in pairs(props) do
		if typeof(value) == "Color3" then
			colors = colors or {}
			colors[prop] = value
		else
			rest = rest or {}
			rest[prop] = value
		end
	end
	-- colors run on their own, so replacing a color never stops a move or a resize
	local last
	for prop, value in pairs(colors or {}) do
		local entry = { Role = roleOf[value:ToHex():lower()] }
		local t = TweenService:Create(inst, info, { [prop] = value })
		entry.Tween = t
		local mine = fading[inst]
		if not mine then
			mine = {}
			fading[inst] = mine
		end
		mine[prop] = entry
		t.Completed:Connect(function()
			if mine[prop] == entry then
				mine[prop] = nil
				if next(mine) == nil and fading[inst] == mine then fading[inst] = nil end
			end
		end)
		t:Play()
		last = t
	end
	if rest then last = playTween(inst, info, rest) end
	return last
end

local function safeCall(fn, ...)
	if type(fn) ~= "function" then return end
	local args = table.pack(...)
	task.spawn(function()
		local ok, err = pcall(fn, table.unpack(args, 1, args.n))
		if not ok then warn("[IvoryUI] callback error: " .. tostring(err)) end
	end)
end

Library._guis = setmetatable({}, { __mode = "k" }) -- every ScreenGui we made (for themes)

local function mountGui(gui)
	Library._guis[gui] = true
	if syn and syn.protect_gui then pcall(syn.protect_gui, gui) end
	if gethui then
		local ok = pcall(function() gui.Parent = gethui() end)
		if ok and gui.Parent then return end
	end
	local ok = pcall(function() gui.Parent = game:GetService("CoreGui") end)
	if ok and gui.Parent then return end
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
end

-- Phones and tablets: touch screen with no mouse.
local IS_TOUCH = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
Library.IsMobile = IS_TOUCH

-- Keeps a UIScale sized so a w x h box fits inside the ScreenGui.
-- marginX/marginY are the pixels to leave free (topbar, edges). Returns the disconnect function.
local function autoScale(gui, uiScale, w, h, marginX, marginY, maxScale)
	local function update()
		local vs = gui.AbsoluteSize
		if vs.X <= 0 or vs.Y <= 0 then return end
		local s = math.min((vs.X - marginX) / w, (vs.Y - marginY) / h)
		uiScale.Scale = math.clamp(s, 0.35, maxScale or 1)
	end
	update()
	local conn = gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	return conn
end

local function isPress(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local function isMove(input)
	return input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch
end

-- Hotkeys only stay quiet while the player is typing (chat, a textbox). They don't use
-- gameProcessedEvent: games mark keys like Shift as "processed" for shift-lock, which
-- would swallow the menu key.
local function isTyping()
	return UserInputService:GetFocusedTextBox() ~= nil
end

-- Roblox's shift-lock (PlayerModule > MouseLockController) is bound through a
-- "BoundKeys" StringValue, "LeftShift,RightShift" by default. The menu key is taken
-- out of it so pressing it doesn't also toggle shift-lock; unload puts it back.
local shiftLockOriginal = {} -- StringValue -> original value
local function freeShiftLockKey(key)
	if typeof(key) ~= "EnumItem" then return end
	local scripts = LocalPlayer:FindFirstChildOfClass("PlayerScripts")
	if not scripts then return end
	for _, v in ipairs(scripts:GetDescendants()) do
		if v:IsA("StringValue") and v.Name == "BoundKeys" then
			if shiftLockOriginal[v] == nil then shiftLockOriginal[v] = v.Value end
			local keep = {}
			for name in string.gmatch(shiftLockOriginal[v], "[^,%s]+") do
				if name ~= key.Name then table.insert(keep, name) end
			end
			pcall(function() v.Value = table.concat(keep, ",") end)
		end
	end
end
local function restoreShiftLockKeys()
	for v, original in pairs(shiftLockOriginal) do
		pcall(function() v.Value = original end)
	end
	table.clear(shiftLockOriginal)
end

-- Text size for a FontFace (cached). Falls back to Arimo metrics if the async call fails.
local measureCache = {}
local function measureText(text, size, font, width)
	width = width or 10000
	local key = table.concat({ text, size, font.Family, font.Weight.Name, width }, "|")
	if measureCache[key] then return measureCache[key] end
	local params = Instance.new("GetTextBoundsParams")
	params.Text, params.Size, params.Font, params.Width = text, size, font, width
	local ok, result = pcall(TextService.GetTextBoundsAsync, TextService, params)
	if not ok then result = TextService:GetTextSize(text, size, Enum.Font.Arimo, Vector2.new(width, 10000)) end
	measureCache[key] = result
	return result
end

-- Typewriter reveal (NieR-style text print). Cancels any previous run on the same label.
local typeTokens = setmetatable({}, { __mode = "k" })
local function typewrite(label, speed)
	local token = {}
	typeTokens[label] = token
	local count = utf8.len(label.ContentText) or #label.ContentText
	label.MaxVisibleGraphemes = 0
	task.spawn(function()
		local start = os.clock()
		while true do
			if typeTokens[label] ~= token or not label.Parent then return end
			local shown = math.floor((os.clock() - start) / (speed or 0.02)) + 1
			if shown >= count then break end
			label.MaxVisibleGraphemes = shown
			RunService.Heartbeat:Wait()
		end
		if typeTokens[label] == token then label.MaxVisibleGraphemes = -1 end
	end)
end

--------------------------------------------------------------------------------
-- Sound library
--------------------------------------------------------------------------------
local Sounds = {
	Enabled = true,
	MasterVolume = 0.6,
	Folder = "IvoryUI/sounds", -- executor workspace folder for downloaded audio
	Registry = {},
	_last = {},
}
Library.Sounds = Sounds

-- Defaults use sounds that ship inside the Roblox client, so they work everywhere.
-- Swap any of them for your own uploads with Sounds:Register / Sounds:LoadUrl.
local DEFAULT_SOUNDS = {
	Hover    = { Id = "rbxasset://sounds/clickfast.wav",           Volume = 0.22, Pitch = 1.9,  Cooldown = 0.035, Variation = 0.04 },
	Click    = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.35, Pitch = 1.35 },
	Toggle   = { Id = "rbxasset://sounds/switch.wav",              Volume = 0.45, Pitch = 1.25 },
	Slide    = { Id = "rbxasset://sounds/clickfast.wav",           Volume = 0.16, Pitch = 2.4,  Cooldown = 0.03, Variation = 0.06 },
	Tab      = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.35, Pitch = 0.95 },
	Dropdown = { Id = "rbxasset://sounds/switch.wav",              Volume = 0.35, Pitch = 1.55 },
	Type     = { Id = "rbxasset://sounds/clickfast.wav",           Volume = 0.12, Pitch = 2.8,  Cooldown = 0.02, Variation = 0.1 },
	Open     = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.45, Pitch = 0.7 },
	Close    = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.40, Pitch = 0.55 },
	Notify   = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.40, Pitch = 1.6 },
	Error    = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.45, Pitch = 0.45 },
}

local function normalizeId(id)
	if type(id) == "number" then return "rbxassetid://" .. id end
	if type(id) == "string" and id:match("^%d+$") then return "rbxassetid://" .. id end
	return id
end

function Sounds:Register(name, id, props)
	props = props or {}
	local entry = {
		Id        = normalizeId(id),
		Volume    = props.Volume or 0.4,
		Pitch     = props.Pitch or 1,
		Cooldown  = props.Cooldown or 0,
		Variation = props.Variation or 0,
	}
	self.Registry[name] = entry
	return entry
end

-- Change properties of an existing sound without replacing its id.
function Sounds:Set(name, props)
	local entry = self.Registry[name]
	if not entry then return self:Register(name, props.Id, props) end
	for k, v in pairs(props) do entry[k] = (k == "Id") and normalizeId(v) or v end
	return entry
end

function Sounds:Reset()
	self.Registry = {}
	for name, e in pairs(DEFAULT_SOUNDS) do self:Register(name, e.Id, e) end
end

function Sounds:SetEnabled(on) self.Enabled = on and true or false end
function Sounds:SetVolume(v) self.MasterVolume = math.clamp(tonumber(v) or 0, 0, 1) end

function Sounds:Play(name, overrides)
	if not self.Enabled then return end
	local e = self.Registry[name]
	if not e or not e.Id then return end
	local now = os.clock()
	if e.Cooldown > 0 and self._last[name] and now - self._last[name] < e.Cooldown then return end
	self._last[name] = now

	overrides = overrides or {}
	local pitch = overrides.Pitch or e.Pitch
	if e.Variation > 0 then pitch *= 1 + (math.random() - 0.5) * 2 * e.Variation end

	local s = Instance.new("Sound")
	s.Name = "IvoryUI_" .. name
	s.SoundId = e.Id
	s.Volume = (overrides.Volume or e.Volume) * self.MasterVolume
	s.PlaybackSpeed = pitch
	s.Parent = SoundService
	s:Play()
	s.Ended:Connect(function() s:Destroy() end)
	Debris:AddItem(s, 10)
	return s
end

function Sounds:Preload()
	local list = {}
	for _, e in pairs(self.Registry) do
		local s = Instance.new("Sound")
		s.SoundId = e.Id
		table.insert(list, s)
	end
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, list)
		for _, s in ipairs(list) do s:Destroy() end
	end)
end

-- Executor-only: custom audio files ------------------------------------------
function Sounds:CanUseFiles()
	return fs.writefile ~= nil and fs.getcustomasset ~= nil
end

local function ensureFolder(path)
	if not (fs.isfolder and fs.makefolder) then return end
	local current = ""
	for part in string.gmatch(path, "[^/]+") do
		current = (current == "") and part or (current .. "/" .. part)
		if not fs.isfolder(current) then fs.makefolder(current) end
	end
end

local function httpGet(url)
	if fs.request then
		local res = fs.request({ Url = url, Method = "GET" })
		if res and (res.StatusCode == 200 or res.Success) then return res.Body end
		error(("HTTP %s for %s"):format(res and tostring(res.StatusCode) or "?", url))
	end
	return game:HttpGet(url)
end

-- Register a sound from a file already in the executor workspace (.mp3 / .ogg / .wav).
function Sounds:LoadFile(name, path, props)
	assert(fs.getcustomasset, "[IvoryUI] getcustomasset is not supported here")
	return self:Register(name, fs.getcustomasset(path), props)
end

-- Download a sound once into Sounds.Folder, then register it.
function Sounds:LoadUrl(name, url, props)
	assert(self:CanUseFiles(), "[IvoryUI] writefile/getcustomasset are not supported here")
	ensureFolder(self.Folder)
	local ext = url:match("%.(%w+)%?") or url:match("%.(%w+)$") or "mp3"
	local path = ("%s/%s.%s"):format(self.Folder, name, ext)
	if not (fs.isfile and fs.isfile(path)) or (props and props.Redownload) then
		fs.writefile(path, httpGet(url))
	end
	return self:LoadFile(name, path, props)
end

-- pack = { Hover = "https://...", Click = { Url = "https://...", Volume = 0.5 }, ... }
-- onDone(loaded, failed) runs when finished. Runs in the background.
function Sounds:LoadPack(pack, onDone)
	task.spawn(function()
		local loaded, failed = 0, 0
		for name, v in pairs(pack) do
			local url = type(v) == "table" and v.Url or v
			local props = type(v) == "table" and v or nil
			local ok, err = pcall(self.LoadUrl, self, name, url, props)
			if ok then loaded += 1 else failed += 1; warn("[IvoryUI] sound '" .. name .. "' failed: " .. tostring(err)) end
		end
		if onDone then safeCall(onDone, loaded, failed) end
	end)
end

Sounds:Reset()

-- The NieR-style pack (sounds/*.wav, made by tools/make_sounds.py) is mixed at
-- its real pitch, so it gets its own volume/cooldown settings.
local PACK_SETTINGS = {
	Hover    = { Volume = 0.35, Cooldown = 0.035, Variation = 0.015 },
	Click    = { Volume = 0.45 },
	Toggle   = { Volume = 0.45 },
	Slide    = { Volume = 0.30, Cooldown = 0.03, Variation = 0.03 },
	Type     = { Volume = 0.30, Cooldown = 0.02, Variation = 0.05 },
	Tab      = { Volume = 0.45 },
	Dropdown = { Volume = 0.40 },
	Open     = { Volume = 0.50 },
	Close    = { Volume = 0.45 },
	Notify   = { Volume = 0.45 },
	Error    = { Volume = 0.45 },
	-- loading screen (Library:ShowLoading)
	LoadBoot     = { Volume = 0.45 },
	LoadReveal   = { Volume = 0.60 },
	LoadStart    = { Volume = 0.55 },
	LoadAmbience = { Volume = 0.22 },
}
Sounds.PackSettings = PACK_SETTINGS

local function packProps(name)
	local p = PACK_SETTINGS[name] or {}
	return { Volume = p.Volume or 0.4, Pitch = 1, Cooldown = p.Cooldown or 0, Variation = p.Variation or 0 }
end

-- Studio: upload the .wav files from the sounds folder, then pass their ids.
-- Sounds:UseIds({ Hover = 123, Click = 456, ... })
function Sounds:UseIds(ids)
	for name, id in pairs(ids) do self:Register(name, id, packProps(name)) end
end

-- Executor: load every pack file found in a workspace folder (default "IvoryUI/sounds").
-- Returns how many were loaded. Runs automatically when the library loads.
function Sounds:LoadFolder(folder)
	if not (self:CanUseFiles() and fs.isfile) then return 0 end
	folder = folder or self.Folder
	local count = 0
	for name in pairs(PACK_SETTINGS) do
		for _, ext in ipairs({ "wav", "ogg", "mp3" }) do
			local path = ("%s/%s.%s"):format(folder, name, ext)
			local okFile, exists = pcall(fs.isfile, path)
			if okFile and exists then
				if pcall(self.LoadFile, self, name, path, packProps(name)) then count += 1 end
				break
			end
		end
	end
	return count
end

-- Uploaded copies of the NieR-style pack. These are the default sounds in Studio and executors.
Sounds.DefaultIds = {
	Click    = 80820139400720,
	Close    = 81126420040673,
	Dropdown = 94000160818444,
	Error    = 139705559206886,
	Hover    = 121025534986922,
	Notify   = 113771738019627,
	Open     = 98921212242687,
	Slide    = 128308794227295,
	Tab      = 119766976410441,
	Toggle   = 71730544519791,
	Type     = 80491561493228,
	-- loading screen (Library:ShowLoading)
	LoadBoot     = 92858380882604,
	LoadReveal   = 82937701686152,
	LoadStart    = 123039464284183,
	LoadAmbience = 92108321870663,
}

-- Reset: built-in Roblox sounds first (fallback), then the uploaded pack on top.
local resetToBuiltin = Sounds.Reset
function Sounds:Reset()
	resetToBuiltin(self)
	self:UseIds(self.DefaultIds)
end
Sounds:Reset()

--------------------------------------------------------------------------------
-- Custom fonts (executor only)
--------------------------------------------------------------------------------
-- NieR: Automata's UI type is FOT-Rodin, a commercial font that can't be shipped.
-- M PLUS 1p (SIL Open Font License, Google Fonts) is drawn in the same clean
-- Japanese-gothic style, so it is the built-in stand-in. Downloaded once to
-- workspace/IvoryUI/fonts and reused from there.
local MPLUS = "https://raw.githubusercontent.com/google/fonts/main/ofl/mplus1p/MPLUS1p-%s.ttf"
Library.NierFont = {
	Name   = "IvoryNier",
	Medium = MPLUS:format("Medium"),
	Bold   = MPLUS:format("Bold"),
}

local FONT_WEIGHTS = { Regular = 400, Medium = 500, Bold = 700 }

-- A real font file starts with a TrueType / OpenType / collection signature.
local function isFontData(data)
	if type(data) ~= "string" or #data < 1024 then return false end
	local head = data:sub(1, 4)
	return head == "\0\1\0\0" or head == "OTTO" or head == "true" or head == "ttcf"
end

-- Turns a workspace path or URL into a workspace path (downloading a URL once).
local function fontFile(source, name, weight)
	if not source:match("^https?://") then return source end
	local ext = source:match("%.(%w+)%?") or source:match("%.(%w+)$") or "ttf"
	local path = ("IvoryUI/fonts/%s-%s.%s"):format(name, weight, ext)
	local cached = fs.isfile(path) and fs.readfile and fs.readfile(path)
	if not isFontData(cached) then
		local data = httpGet(source)
		assert(isFontData(data), "[IvoryUI] " .. source .. " did not return a font file")
		fs.writefile(path, data)
	end
	return path
end

-- source: one .ttf/.otf (workspace path or URL) used for every weight, or a table
-- { Regular = ..., Medium = ..., Bold = ... } with a file per weight; missing weights
-- borrow the nearest one. Returns a Font object and, unless apply == false, makes it
-- the UI font. Call before CreateWindow.
function Library:LoadFont(source, name, apply)
	assert(Sounds:CanUseFiles(), "[IvoryUI] custom fonts need writefile/getcustomasset (executor only)")
	name = name or (type(source) == "table" and source.Name) or "Custom"
	ensureFolder("IvoryUI/fonts")
	local files = {}
	if type(source) == "table" then
		for weight in pairs(FONT_WEIGHTS) do
			if source[weight] then files[weight] = fontFile(source[weight], name, weight) end
		end
	else
		local path = fontFile(source, name, "Medium")
		files = { Regular = path, Medium = path, Bold = path }
	end
	files.Medium = files.Medium or files.Regular or files.Bold
	files.Regular = files.Regular or files.Medium
	files.Bold = files.Bold or files.Medium
	assert(files.Medium, "[IvoryUI] LoadFont needs at least one font file")
	local faces = {}
	for _, weight in ipairs({ "Regular", "Medium", "Bold" }) do
		table.insert(faces, {
			name = weight, weight = FONT_WEIGHTS[weight], style = "normal",
			assetId = fs.getcustomasset(files[weight]),
		})
	end
	local familyPath = ("IvoryUI/fonts/%s.json"):format(name)
	fs.writefile(familyPath, HttpService:JSONEncode({ name = name, faces = faces }))
	local font = Font.new(fs.getcustomasset(familyPath), Enum.FontWeight.Medium)
	if apply ~= false then self:SetFont(font) end
	return font
end

-- Shortcut: Library:UseNierFont() loads the NieR-style font (see Library.NierFont).
function Library:UseNierFont(apply)
	return self:LoadFont(self.NierFont, self.NierFont.Name, apply)
end

-- Font picked automatically when the library loads (executor only; Studio keeps Gotham):
--   1. your own file at workspace/IvoryUI/fonts/Nier.ttf (or .otf), e.g. the real Rodin;
--   2. otherwise the built-in NieR-style font (Library.NierFont).
-- Set getgenv().IvoryUI_NierFont = false before loading to keep Gotham.
do
	local genv = typeof(getgenv) == "function" and getgenv() or nil
	local wanted = not (genv and genv.IvoryUI_NierFont == false)
	if wanted and Sounds:CanUseFiles() and fs.isfile then
		local own
		for _, ext in ipairs({ "ttf", "otf" }) do
			local okFile, exists = pcall(fs.isfile, "IvoryUI/fonts/Nier." .. ext)
			if okFile and exists then own = "IvoryUI/fonts/Nier." .. ext break end
		end
		local ok, err
		if own then
			ok, err = pcall(Library.LoadFont, Library, own, "Nier")
		else
			ok, err = pcall(Library.UseNierFont, Library)
		end
		if not ok then warn("[IvoryUI] NieR font not loaded, using Gotham: " .. tostring(err)) end
	end
end

--------------------------------------------------------------------------------
-- Notifications
--------------------------------------------------------------------------------
local NOTIFY_W, NOTIFY_MAX = 440, 5
local notifyHolder, notifyCount = nil, 0

local function getNotifyHolder()
	if notifyHolder and notifyHolder.Parent and notifyHolder.Parent.Parent then return notifyHolder end
	local gui = create("ScreenGui", {
		Name = "IvoryUI_Notify", ResetOnSpawn = false, IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 1000,
	})
	mountGui(gui)
	Library._notifyGui = gui
	notifyHolder = create("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 24, 1, -24), Size = UDim2.fromOffset(NOTIFY_W, 600), Parent = gui,
	})
	create("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Bottom,
		Padding = UDim.new(0, 8), Parent = notifyHolder,
	})
	-- shrink on narrow (phone) screens
	autoScale(gui, create("UIScale", { Parent = notifyHolder }), NOTIFY_W, 1, 48, -1e6, 1)
	return notifyHolder
end

local function dismissNote(note)
	if not note.Parent or note:GetAttribute("Closing") then return end
	note:SetAttribute("Closing", true)
	local group = note:FindFirstChildOfClass("CanvasGroup")
	if group then tween(group, 0.25, { GroupTransparency = 1, Position = UDim2.fromOffset(-30, 0) }) end
	tween(note, 0.3, { Size = UDim2.fromOffset(NOTIFY_W, 0) }).Completed:Connect(function()
		note:Destroy()
	end)
end

-- Library:Notify("text", seconds)
-- Library:Notify("Title", "text", seconds)
-- Library:Notify({ Title = "...", Text = "...", Duration = 4, Sound = "Notify" })
function Library:Notify(opts, text, duration)
	if type(opts) ~= "table" then
		if type(text) == "string" then
			opts = { Title = tostring(opts), Text = text, Duration = duration }
		else
			opts = { Text = tostring(opts), Duration = text }
		end
	end
	local title = opts.Title and string.upper(tostring(opts.Title)) or nil
	text = tostring(opts.Text or "")
	local holder = getNotifyHolder()
	notifyCount += 1

	local titleH = title and 18 or 0
	local textH = measureText(text, 18, Theme.Font, NOTIFY_W - 44).Y
	local H = math.max(42, textH + 22 + titleH)

	local note = create("Frame", {
		Name = "Note", BackgroundTransparency = 1, Size = UDim2.fromOffset(NOTIFY_W, H),
		LayoutOrder = notifyCount, ClipsDescendants = true, Parent = holder,
	})
	local group = create("CanvasGroup", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromOffset(-30, 0), GroupTransparency = 1, Parent = note,
	})
	create("Frame", { BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, Size = UDim2.new(0, 4, 1, 0), Parent = group })
	create("Frame", { BackgroundColor3 = Theme.Line, BorderSizePixel = 0, Position = UDim2.fromOffset(7, 0), Size = UDim2.new(0, 2, 1, 0), Parent = group })
	local box = create("Frame", {
		BackgroundColor3 = Theme.Notify, BorderSizePixel = 0,
		Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -12, 1, 0), Parent = group,
	})
	create("Frame", { BackgroundColor3 = Theme.Line, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1), Parent = box })
	if title then
		create("Frame", {
			BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(18, 16), Size = UDim2.fromOffset(6, 6), Rotation = 45, Parent = box,
		})
		create("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.fromOffset(28, 8), Size = UDim2.new(1, -38, 0, 16),
			FontFace = Theme.FontBold, TextSize = 13, TextColor3 = Theme.Text, TextTransparency = 0.15,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Text = title, Parent = box,
		})
	end
	local label = create("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(14, titleH), Size = UDim2.new(1, -24, 1, -titleH),
		FontFace = Theme.Font, TextSize = 18, TextColor3 = Theme.Text, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, Text = text, Parent = box,
	})

	-- time left: a thin bar under the note that runs out as it closes
	local life = tonumber(opts.Duration) or 4
	local lifeBar = create("Frame", {
		BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.4, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 2),
		ZIndex = 3, Parent = box,
	})
	tween(lifeBar, life, { Size = UDim2.new(0, 0, 0, 2) }, Enum.EasingStyle.Linear)

	Sounds:Play(opts.Sound or "Notify")
	tween(group, 0.3, { Position = UDim2.fromOffset(0, 0), GroupTransparency = 0 })
	typewrite(label, 0.015)

	-- keep the stack short
	local notes = {}
	for _, c in ipairs(holder:GetChildren()) do
		if c:IsA("Frame") and not c:GetAttribute("Closing") then table.insert(notes, c) end
	end
	table.sort(notes, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
	for i = 1, #notes - NOTIFY_MAX do dismissNote(notes[i]) end

	task.delay(opts.Duration or 4, dismissNote, note)
	return note
end

--------------------------------------------------------------------------------
-- Module list: a title in the top-right corner with the enabled features under it,
-- longest name first. Entries slide in from the right and type themselves out.
--------------------------------------------------------------------------------
local ModuleList = {}
ModuleList.__index = ModuleList
Library.ModuleLists = {}

local LIST_TEXT, LIST_H = 16, 22

function Library:CreateModuleList(opts)
	opts = opts or {}
	local list = setmetatable({ Entries = {}, Active = {}, Hidden = {}, Visible = true }, ModuleList)

	local gui = create("ScreenGui", {
		Name = "IvoryUI_ModuleList", ResetOnSpawn = false, IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 998,
	})
	mountGui(gui)
	list.Gui = gui

	local holder = create("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -(opts.OffsetX or 10), 0, opts.OffsetY or 8),
		Size = UDim2.fromOffset(400, 800), Parent = gui,
	})
	create("UIScale", { Scale = opts.Scale or (IS_TOUCH and 0.75 or 1), Parent = holder })
	create("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Right, Parent = holder,
	})
	list.Holder = holder

	-- title: outlined diamond + large text with a dark outline so it reads on any background
	local titleRow = create("Frame", {
		BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 42),
		LayoutOrder = 0, Parent = holder,
	})
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 10), Parent = titleRow,
	})
	create("UIPadding", { PaddingRight = UDim.new(0, 4), Parent = titleRow })
	local diamond = create("Frame", {
		BackgroundColor3 = Theme.TextLight, BorderSizePixel = 0, Size = UDim2.fromOffset(9, 9),
		Rotation = 45, LayoutOrder = 1, Parent = titleRow,
	})
	create("UIStroke", { Color = Theme.Dark, Thickness = 1, Parent = diamond })
	list.TitleLabel = create("TextLabel", {
		BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 42),
		FontFace = Theme.FontBold, TextSize = opts.TitleSize or 32, TextColor3 = Theme.TextLight,
		Text = opts.Title or "IVORY", LayoutOrder = 2, Parent = titleRow,
	})
	create("UIStroke", { Color = Theme.Dark, Thickness = 1.5, Transparency = 0.15, Parent = list.TitleLabel })
	typewrite(list.TitleLabel, 0.04)

	table.insert(Library.ModuleLists, list)
	return list
end

function ModuleList:_sort()
	local arr = {}
	for _, e in pairs(self.Entries) do table.insert(arr, e) end
	table.sort(arr, function(a, b)
		if a.Width ~= b.Width then return a.Width > b.Width end
		return a.Name < b.Name
	end)
	for i, e in ipairs(arr) do e.Row.LayoutOrder = i end
end

function ModuleList:Add(name)
	name = tostring(name)
	if self.Entries[name] then return end

	local row = create("Frame", {
		Name = name, BackgroundTransparency = 1, Size = UDim2.fromOffset(#name * 8 + 22, LIST_H),
		ClipsDescendants = true, Parent = self.Holder,
	})
	local inner = create("Frame", {
		Name = "Inner", BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.25, BorderSizePixel = 0,
		Position = UDim2.fromScale(1, 0), Size = UDim2.fromScale(1, 1), Parent = row,
	})
	create("Frame", {
		BackgroundColor3 = Theme.TextLight, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 3, 1, 0), Parent = inner,
	})
	local label = create("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 1, 0),
		FontFace = Theme.Font, TextSize = LIST_TEXT, TextColor3 = Theme.TextLight,
		TextXAlignment = Enum.TextXAlignment.Right, Text = name, Parent = inner,
	})

	local entry = { Name = name, Row = row, Width = row.Size.X.Offset }
	self.Entries[name] = entry
	self:_sort()
	tween(inner, 0.3, { Position = UDim2.fromScale(0, 0) })
	typewrite(label, 0.02)

	-- exact width (measuring can yield, so it runs in the background)
	task.spawn(function()
		local w = math.ceil(measureText(name, LIST_TEXT, Theme.Font).X) + 22
		if self.Entries[name] ~= entry then return end
		entry.Width = w
		row.Size = UDim2.fromOffset(w, LIST_H)
		self:_sort()
	end)
end

function ModuleList:Remove(name)
	name = tostring(name)
	local entry = self.Entries[name]
	if not entry then return end
	self.Entries[name] = nil
	local inner = entry.Row:FindFirstChild("Inner")
	if inner then tween(inner, 0.22, { Position = UDim2.fromScale(1, 0) }, Enum.EasingStyle.Quart, Enum.EasingDirection.In) end
	tween(entry.Row, 0.28, { Size = UDim2.fromOffset(entry.Width, 0) }).Completed:Connect(function()
		entry.Row:Destroy()
	end)
end

-- Marks a feature on/off. It is shown only while on and not hidden by the player.
function ModuleList:Set(name, on)
	name = tostring(name)
	self.Active[name] = on and true or nil
	if on and not self.Hidden[name] then self:Add(name) else self:Remove(name) end
end

-- names: an array { "Auto Farm", ... } or a set { ["Auto Farm"] = true }
function ModuleList:SetHidden(names)
	local hidden = {}
	for k, v in pairs(names or {}) do
		if type(k) == "number" then
			hidden[tostring(v)] = true
		elseif v then
			hidden[tostring(k)] = true
		end
	end
	self.Hidden = hidden
	for name in pairs(self.Active) do
		if hidden[name] then self:Remove(name) else self:Add(name) end
	end
end

function ModuleList:Has(name) return self.Entries[tostring(name)] ~= nil end

function ModuleList:Clear()
	for name in pairs(self.Entries) do self:Remove(name) end
end

function ModuleList:SetTitle(text)
	self.TitleLabel.Text = text
	typewrite(self.TitleLabel, 0.04)
end

function ModuleList:SetVisible(on)
	self.Visible = on and true or false
	self.Holder.Visible = self.Visible
end

function ModuleList:Destroy()
	if self.Gui then self.Gui:Destroy() end
	local idx = table.find(Library.ModuleLists, self)
	if idx then table.remove(Library.ModuleLists, idx) end
end

--------------------------------------------------------------------------------
-- Themes: color presets, a Custom theme built from 4 colors, and live switching.
--   Library:SetTheme("Black Box")             -- a preset by name
--   Library:SetTheme({ Dark = Color3.new(...) }) -- or any Theme keys
--   Library:MakeTheme(background, rows, accent, light) -> a full theme table
-- Switching repaints every open menu, notification, module list and the character
-- image: each old theme color fades to the new one.
--------------------------------------------------------------------------------
local rgb = Color3.fromRGB
Library.ThemePresets = {
	["YoRHa"] = { -- the default: NieR's sand and dark brown
		Backdrop = rgb(205, 200, 177), Panel = rgb(214, 209, 186), Item = rgb(181, 176, 155),
		Dark = rgb(78, 75, 66), Header = rgb(94, 92, 85), Text = rgb(78, 75, 66),
		TextLight = rgb(220, 215, 192), Line = rgb(165, 160, 140), Notify = rgb(246, 241, 206),
	},
	["Black Box"] = { -- dark mode: the menu inverted
		Backdrop = rgb(34, 33, 30), Panel = rgb(42, 41, 37), Item = rgb(56, 54, 49),
		Dark = rgb(214, 209, 186), Header = rgb(186, 181, 160), Text = rgb(214, 209, 186),
		TextLight = rgb(34, 33, 30), Line = rgb(84, 81, 72), Notify = rgb(48, 46, 42),
	},
	["Machine Lifeform"] = { -- rusty orange
		Backdrop = rgb(214, 190, 160), Panel = rgb(222, 200, 172), Item = rgb(192, 163, 128),
		Dark = rgb(104, 56, 32), Header = rgb(122, 70, 42), Text = rgb(104, 56, 32),
		TextLight = rgb(240, 222, 195), Line = rgb(176, 142, 106), Notify = rgb(250, 233, 206),
	},
	["Resistance Camp"] = { -- olive green
		Backdrop = rgb(190, 196, 170), Panel = rgb(200, 206, 181), Item = rgb(166, 173, 147),
		Dark = rgb(56, 64, 48), Header = rgb(70, 79, 60), Text = rgb(56, 64, 48),
		TextLight = rgb(224, 228, 203), Line = rgb(150, 158, 132), Notify = rgb(238, 242, 216),
	},
	["Red Girls"] = { -- crimson
		Backdrop = rgb(206, 182, 176), Panel = rgb(215, 192, 187), Item = rgb(182, 152, 146),
		Dark = rgb(118, 30, 36), Header = rgb(104, 26, 31), Text = rgb(118, 30, 36),
		TextLight = rgb(241, 216, 210), Line = rgb(171, 131, 125), Notify = rgb(250, 226, 220),
	},
	["Emil Night"] = { -- deep blue, dark mode
		Backdrop = rgb(34, 38, 50), Panel = rgb(42, 46, 60), Item = rgb(56, 61, 78),
		Dark = rgb(200, 206, 222), Header = rgb(176, 184, 204), Text = rgb(200, 206, 222),
		TextLight = rgb(34, 38, 50), Line = rgb(78, 84, 104), Notify = rgb(48, 53, 70),
	},
	["Pod White"] = { -- clean white and grey
		Backdrop = rgb(226, 226, 222), Panel = rgb(234, 234, 230), Item = rgb(204, 204, 199),
		Dark = rgb(58, 58, 56), Header = rgb(72, 72, 70), Text = rgb(58, 58, 56),
		TextLight = rgb(240, 240, 236), Line = rgb(178, 178, 173), Notify = rgb(250, 250, 246),
	},
	["A2 Crimson"] = { -- dark mode: ash black and dusty rose
		Backdrop = rgb(36, 30, 30), Panel = rgb(44, 37, 37), Item = rgb(60, 49, 49),
		Dark = rgb(222, 196, 190), Header = rgb(206, 150, 146), Text = rgb(222, 196, 190),
		TextLight = rgb(36, 30, 30), Line = rgb(92, 76, 76), Notify = rgb(52, 42, 42),
	},
	["A1"] = { -- from A1's look: silver hair, black outfit, red accent
		Backdrop = rgb(224, 217, 208), Panel = rgb(233, 227, 219), Item = rgb(199, 188, 178),
		Dark = rgb(38, 40, 40), Header = rgb(124, 20, 26), Text = rgb(38, 40, 40),
		TextLight = rgb(243, 238, 230), Line = rgb(175, 160, 148), Notify = rgb(249, 245, 239),
	},
	["Angelcore"] = { -- pearl white, pale sky blue and antique gold
		Backdrop = rgb(246, 243, 238), Panel = rgb(252, 250, 246), Item = rgb(224, 231, 244),
		Dark = rgb(78, 90, 128), Header = rgb(146, 114, 56), Text = rgb(78, 90, 128),
		TextLight = rgb(255, 252, 245), Line = rgb(214, 200, 164), Notify = rgb(255, 254, 250),
	},
}
Library.ThemeOrder = { "YoRHa", "Black Box", "Machine Lifeform", "Resistance Camp", "Red Girls", "Emil Night", "Pod White", "A2 Crimson", "A1", "Angelcore" }

-- A full theme from 4 colors: window background, option rows, accent (text, squares,
-- hover fill) and light (text on the accent, title text).
function Library:MakeTheme(background, rows, accent, light)
	local white = Color3.new(1, 1, 1)
	return {
		Backdrop = background, Panel = background:Lerp(light, 0.08), Item = rows,
		Dark = accent, Header = accent:Lerp(background, 0.12), Text = accent,
		TextLight = light, Line = background:Lerp(accent, 0.25), Notify = light:Lerp(background, 0.15):Lerp(white, 0.05),
	}
end

local THEME_FADE = 0.35
local COLOR_PROPS = {} -- class name -> its color properties
local function colorProps(inst)
	local list = COLOR_PROPS[inst.ClassName]
	if list then return list end
	list = {}
	if inst:IsA("GuiObject") then
		table.insert(list, "BackgroundColor3")
		if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
			table.insert(list, "TextColor3")
			table.insert(list, "TextStrokeColor3")
			if inst:IsA("TextBox") then table.insert(list, "PlaceholderColor3") end
		elseif inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
			table.insert(list, "ImageColor3")
		elseif inst:IsA("ScrollingFrame") then
			table.insert(list, "ScrollBarImageColor3")
		end
	elseif inst:IsA("UIStroke") then
		table.insert(list, "Color")
	end
	COLOR_PROPS[inst.ClassName] = list
	return list
end

-- Gives inst and everything in it the new theme. What is on screen fades over; the rest
-- (hidden tabs, rows scrolled out of view) changes at once, so a switch stays light.
local function repaint(inst, roles, shown)
	if shown and inst:IsA("GuiObject") then
		local parent = inst.Parent
		if not inst.Visible then
			shown = false
		elseif parent and parent:IsA("ScrollingFrame") then
			local y, top = inst.AbsolutePosition.Y, parent.AbsolutePosition.Y
			shown = y < top + parent.AbsoluteSize.Y and y + inst.AbsoluteSize.Y > top
		end
	end
	for _, prop in ipairs(colorProps(inst)) do
		local entry = fading[inst] and fading[inst][prop]
		local role = entry and entry.Role or roles[inst[prop]:ToHex():lower()]
		if role then
			if entry or shown then
				tween(inst, THEME_FADE, { [prop] = Theme[role] }, Enum.EasingStyle.Sine)
			else
				inst[prop] = Theme[role]
			end
		end
	end
	for _, child in ipairs(inst:GetChildren()) do
		pcall(repaint, child, roles, shown)
	end
end

function Library:SetTheme(theme)
	local name = "Custom"
	if type(theme) == "string" then
		name = theme
		theme = self.ThemePresets[theme]
	end
	if type(theme) ~= "table" then return false end
	self.ThemeName = name
	local old, before = table.clone(roleOf), {}
	for _, key in ipairs(THEME_KEYS) do
		before[key] = Theme[key]
		if typeof(theme[key]) == "Color3" then Theme[key] = theme[key] end
	end
	if typeof(theme.Muted) ~= "Color3" then Theme.Muted = mutedOf(Theme) end
	separateColors()
	local changed = false
	for _, key in ipairs(THEME_KEYS) do
		if Theme[key] ~= before[key] then changed = true end
	end
	if not changed then return true end
	for gui in pairs(self._guis) do
		if gui.Parent then pcall(repaint, gui, old, not gui:IsA("ScreenGui") or gui.Enabled) end
	end
	return true
end

--------------------------------------------------------------------------------
-- Shared element pieces
--------------------------------------------------------------------------------
local ROW_H = 38

-- Light from above: darkens a surface a little toward the bottom. It multiplies the
-- color under it, so themes keep working.
local function shade(parent, amount)
	local low = 1 - amount
	create("UIGradient", { Rotation = 90, Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)), ColorSequenceKeypoint.new(1, Color3.new(low, low, low)),
	}), Parent = parent })
end

local function makeRow(parent, height)
	local row = create("TextButton", {
		Name = "Row", AutoButtonColor = false, Text = "", BackgroundColor3 = Theme.Item,
		BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, height or ROW_H), ClipsDescendants = true, Parent = parent,
	})
	shade(row, 0.05)
	create("Frame", { -- thin bottom edge
		BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.82, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1), Parent = row,
	})
	local fill = create("Frame", {
		Name = "Fill", BackgroundColor3 = Theme.Dark, BorderSizePixel = 0,
		Size = UDim2.new(0, 0, 1, 0), ZIndex = 1, Parent = row,
	})
	return row, fill
end

local function makeSquare(row, size)
	size = size or 18
	return create("Frame", {
		Name = "Square", BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.5, 0), Size = UDim2.fromOffset(size, size), ZIndex = 2, Parent = row,
	})
end

local function makeLabel(row, text, x, rightSpace, size)
	x = x or 38
	return create("TextLabel", {
		Name = "Label", BackgroundTransparency = 1, Position = UDim2.new(0, x, 0, 0),
		Size = UDim2.new(1, -x - (rightSpace or 150), 1, 0), FontFace = Theme.Font, Text = text,
		TextSize = size or 17, TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 2, Parent = row,
	})
end

local function makeRightText(row, text)
	return create("TextLabel", {
		Name = "Right", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 0), Size = UDim2.new(0, 140, 1, 0), FontFace = Theme.Font, Text = text,
		TextSize = 17, TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 2, Parent = row,
	})
end

-- Invert colors: texts go light, square-like frames go light (and back).
local function paint(on, texts, frames)
	for _, t in ipairs(texts or {}) do tween(t, 0.16, { TextColor3 = on and Theme.TextLight or Theme.Text }) end
	for _, f in ipairs(frames or {}) do tween(f, 0.16, { BackgroundColor3 = on and Theme.TextLight or Theme.Dark }) end
end

-- The row under the pointer (or finger): windows draw their selection cursor next
-- to it and show its Description in the bottom bar.
Library._hoverRow = nil
Library._desc = setmetatable({}, { __mode = "k" }) -- [row] = description text

-- NieR hover: a dark bar sweeps in from the left and the colors invert.
local function bindHover(row, fill, onPaint, keep)
	local state = { Hovered = false }
	function state.Apply(on)
		tween(fill, on and 0.2 or 0.28, { Size = on and UDim2.fromScale(1, 1) or UDim2.new(0, 0, 1, 0) })
		onPaint(on)
	end
	row.MouseEnter:Connect(function() Library._hoverRow = row end)
	row.MouseLeave:Connect(function()
		if Library._hoverRow == row then Library._hoverRow = nil end
	end)
	row.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then Library._hoverRow = row end
	end)
	if IS_TOUCH then
		-- Touch screens have no hover: light the row while the finger is down, then fade back.
		row.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.Touch then return end
			state.Hovered = true
			state.Apply(true)
		end)
		row.InputEnded:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.Touch then return end
			state.Hovered = false
			task.delay(0.18, function()
				if state.Hovered or (keep and keep()) then return end
				state.Apply(false)
			end)
		end)
		return state
	end
	row.MouseEnter:Connect(function()
		state.Hovered = true
		Sounds:Play("Hover")
		state.Apply(true)
	end)
	row.MouseLeave:Connect(function()
		state.Hovered = false
		if keep and keep() then return end
		state.Apply(false)
	end)
	return state
end

local function flash(row)
	local f = create("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.45, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ZIndex = 5, Parent = row,
	})
	tween(f, 0.3, { BackgroundTransparency = 1 }).Completed:Connect(function() f:Destroy() end)
end

-- NieR "print-in": each row is covered by a backdrop-colored curtain that pulls back
-- left to right, one row after another (the first 14 rows only).
local function coverRows(rows, gap)
	for n = 1, math.min(#rows, 14) do
		local old = rows[n]:FindFirstChild("Cover")
		if old then old:Destroy() end
		local cover = create("Frame", {
			Name = "Cover", BackgroundColor3 = Theme.Backdrop, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0), Size = UDim2.fromScale(1, 1), ZIndex = 8, Parent = rows[n],
		})
		task.delay((n - 1) * gap, function()
			if cover.Parent then
				tween(cover, 0.28, { Size = UDim2.fromScale(0, 1) }).Completed:Connect(function() cover:Destroy() end)
			end
		end)
	end
end

local function dotStrip(parent, y, anchorY)
	local strip = create("Frame", {
		Name = "Dots", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, anchorY or 0),
		Position = UDim2.new(0, 6, y.Scale, y.Offset), Size = UDim2.new(1, -12, 0, 12),
		ClipsDescendants = true, Parent = parent,
	})
	create("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), FontFace = Theme.FontBold, TextSize = 14,
		TextColor3 = Theme.Dark, TextTransparency = 0.3, TextXAlignment = Enum.TextXAlignment.Left,
		Text = string.rep("·    ", 300), Parent = strip,
	})
	return strip
end

local function arc(parent, size, pos)
	local f = create("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = pos, Size = UDim2.fromOffset(size, size), Parent = parent,
	})
	create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = f })
	create("UIStroke", { Color = Theme.Dark, Transparency = 0.86, Thickness = 1, Parent = f })
	return f
end

--------------------------------------------------------------------------------
-- Tab
--------------------------------------------------------------------------------
local Tab = {}
Tab.__index = Tab

function Tab:_nextOrder()
	self._order += 1
	return self._order
end

function Tab:_row(height)
	local row, fill = makeRow(self.Page, height)
	row.LayoutOrder = self:_nextOrder()
	return row, fill
end

function Tab:Select()
	self.Window:SelectTab(self)
end

-- Help popup: opts.Description (or Desc / Tooltip) explains an element in plain words.
-- It stays out of the way and only shows in a small box next to the cursor while you
-- point at the element (on touch screens: while you hold it). Library.ShowHelp = false
-- turns every popup off (Settings tab: "Help Popups").
Library.ShowHelp = true
local TIP_W = 260
local tip = { Owner = nil }

local function getTip()
	if tip.Gui and tip.Gui.Parent then return tip end
	tip.Gui = create("ScreenGui", {
		Name = "IvoryUI_Help", ResetOnSpawn = false, IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 1100,
	})
	mountGui(tip.Gui)
	Library._tipGui = tip.Gui
	tip.Box = create("Frame", {
		Name = "Box", BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, Visible = false,
		Size = UDim2.fromOffset(TIP_W, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = tip.Gui,
	})
	create("Frame", { -- light edge, like the module list rows
		BackgroundColor3 = Theme.TextLight, BorderSizePixel = 0, Size = UDim2.new(0, 3, 1, 0), Parent = tip.Box,
	})
	tip.Label = create("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -20, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, FontFace = Theme.Font, TextSize = 14, TextColor3 = Theme.TextLight,
		TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, Text = "", Parent = tip.Box,
	})
	create("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7), Parent = tip.Label })
	return tip
end

-- Keeps the box next to the pointer and inside the screen.
local function placeTip(pos)
	local t = getTip()
	local screen = t.Gui.AbsoluteSize
	local size = t.Box.AbsoluteSize
	local x = math.clamp(pos.X + 18, 4, math.max(4, screen.X - size.X - 4))
	local y = pos.Y + 20
	if y + size.Y > screen.Y - 4 then y = pos.Y - size.Y - 10 end
	t.Box.Position = UDim2.fromOffset(x, math.max(4, y))
end

local function hideTip(owner)
	if owner and tip.Owner ~= owner then return end
	tip.Owner = nil
	if tip.Follow then tip.Follow:Disconnect() tip.Follow = nil end
	if tip.Box then tip.Box.Visible = false end
end

local function showTip(owner, text, touchPos)
	if not Library.ShowHelp or Library.Unloaded then return end
	local t = getTip()
	if t.Owner ~= owner or not t.Box.Visible then
		t.Box.BackgroundTransparency, t.Label.TextTransparency = 1, 1
		tween(t.Box, 0.16, { BackgroundTransparency = 0 })
		tween(t.Label, 0.2, { TextTransparency = 0 })
	end
	t.Owner = owner
	t.Label.Text = text
	t.Box.Visible = true
	if t.Follow then t.Follow:Disconnect() t.Follow = nil end
	if touchPos then
		placeTip(touchPos)
	else
		placeTip(UserInputService:GetMouseLocation())
		t.Follow = UserInputService.InputChanged:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseMovement then
				placeTip(UserInputService:GetMouseLocation())
			end
		end)
	end
end

function Tab:_help(opts, element)
	local text = opts.Description or opts.Desc or opts.Tooltip
	if type(text) ~= "string" or text == "" or not element then return nil end
	Library._desc[element] = text
	element.MouseEnter:Connect(function()
		if not IS_TOUCH then showTip(element, text) end
	end)
	element.MouseLeave:Connect(function() hideTip(element) end)
	element.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			showTip(element, text, Vector2.new(input.Position.X, input.Position.Y))
		end
	end)
	element.InputEnded:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.Touch then return end
		task.delay(1.5, function() hideTip(element) end)
	end)
	element:GetPropertyChangedSignal("Visible"):Connect(function()
		if not element.Visible then hideTip(element) end
	end)
	element.AncestryChanged:Connect(function(_, parent)
		if not parent then hideTip(element) end
	end)
	return element
end

local function setFlag(opts, value)
	if opts.Flag then
		Library.Flags[opts.Flag] = value
		if Library._flagChanged then Library._flagChanged() end
	end
end

-- Elements with a Flag are kept in Library.Options so configs can save and restore them.
Library.Options = {}
local function registerOption(opts, kind, element)
	if opts.Flag then Library.Options[opts.Flag] = { Type = kind, Object = element } end
	return element
end

-- Button ----------------------------------------------------------------------
function Tab:AddButton(opts)
	opts = type(opts) == "table" and opts or { Text = tostring(opts) }
	local row, fill = self:_row()
	local sq = makeSquare(row)
	local label = makeLabel(row, opts.Text or "Button", 38, 36)
	-- arrow at the right: this row does something when you click it
	local arrow = create("Frame", {
		Name = "Arrow", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(8, 12), ZIndex = 2, Parent = row,
	})
	local bars = {}
	for i = 0, 1 do
		bars[i + 1] = create("Frame", {
			BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, i == 0 and -2 or 2), Size = UDim2.fromOffset(8, 2), Rotation = i == 0 and 45 or -45, ZIndex = 2, Parent = arrow,
		})
	end

	bindHover(row, fill, function(on)
		paint(on, { label }, { sq, bars[1], bars[2] })
		tween(arrow, 0.2, { Position = UDim2.new(1, on and -11 or -16, 0.5, 0) })
	end)
	row.MouseButton1Click:Connect(function()
		Sounds:Play("Click")
		flash(row)
		safeCall(opts.Callback)
	end)

	self:_help(opts, row)
	return {
		Instance = row,
		SetText = function(_, t) label.Text = t end,
	}
end

-- Toggle ----------------------------------------------------------------------
function Tab:AddToggle(opts)
	opts = opts or {}
	local state = opts.Default == true
	local row, fill = self:_row()
	local sq = makeSquare(row)
	local check = create("Frame", {
		BackgroundColor3 = Theme.TextLight, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(0, 0), ZIndex = 3, Parent = sq,
	})
	local label = makeLabel(row, opts.Text or "Toggle", 38, 72)
	-- switch at the right: filled with the knob to the right = on, empty = off
	local switch = create("Frame", {
		Name = "Switch", BackgroundColor3 = Theme.Dark, BackgroundTransparency = 1, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0), Size = UDim2.fromOffset(38, 16), ZIndex = 2, Parent = row,
	})
	local switchLine = create("UIStroke", { Color = Theme.Dark, Thickness = 1, Transparency = 0.45, Parent = switch })
	local knob = create("Frame", {
		BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0), Size = UDim2.fromOffset(12, 10), ZIndex = 3, Parent = switch,
	})
	-- bar on the left edge while on, so active options stand out when you scan the page
	local edge = create("Frame", {
		Name = "Edge", BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5), Size = UDim2.new(0, 3, 0, 0), ZIndex = 2, Parent = row,
	})
	local lit = false

	local function render(instant)
		local t = instant and 0 or 0.18
		local front, back = lit and Theme.TextLight or Theme.Dark, lit and Theme.Dark or Theme.TextLight
		tween(check, t, { Size = state and UDim2.fromOffset(10, 10) or UDim2.fromOffset(0, 0) }, Enum.EasingStyle.Back)
		tween(switch, t, { BackgroundColor3 = front, BackgroundTransparency = state and 0 or 1 })
		tween(switchLine, t, { Color = front, Transparency = state and 0 or 0.45 })
		tween(knob, t, {
			Position = UDim2.new(0, state and 23 or 3, 0.5, 0), BackgroundColor3 = state and back or front,
			BackgroundTransparency = state and 0 or 0.45,
		})
		tween(edge, t, { Size = UDim2.new(0, 3, state and 1 or 0, 0), BackgroundColor3 = front })
	end

	bindHover(row, fill, function(on)
		lit = on
		paint(on, { label }, { sq })
		tween(check, 0.16, { BackgroundColor3 = on and Theme.Dark or Theme.TextLight })
		render()
	end)

	-- show in the window's module list while ON (opt out with ShowInList = false)
	local window = self.Window
	local listName = opts.ListName or opts.Text or "Toggle"
	if opts.ShowInList ~= false and not table.find(window.ModuleNames, listName) then
		table.insert(window.ModuleNames, listName)
	end
	local function syncList()
		if window.ModuleList and opts.ShowInList ~= false then
			window.ModuleList:Set(listName, state)
		end
	end

	local obj = { Instance = row }
	function obj:Set(v, silent)
		state = v and true or false
		render()
		setFlag(opts, state)
		syncList()
		if not silent then safeCall(opts.Callback, state) end
	end
	function obj:Get() return state end

	row.MouseButton1Click:Connect(function()
		Sounds:Play("Toggle")
		obj:Set(not state)
	end)

	setFlag(opts, state)
	syncList()
	render(true)
	self:_help(opts, obj.Instance)
	return registerOption(opts, "Toggle", obj)
end

-- Slider ----------------------------------------------------------------------
function Tab:AddSlider(opts)
	opts = opts or {}
	local window = self.Window
	local min, max = opts.Min or 0, opts.Max or 100
	local inc = opts.Increment or 1
	local value = math.clamp(opts.Default or min, min, max)
	local decimals = #(tostring(inc):match("%.(%d+)$") or "")
	local function fmt(v) return string.format("%." .. decimals .. "f", v) end
	local suffix = opts.Suffix or ""

	local row, fill = self:_row()
	local box = create("Frame", {
		Name = "Value", BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.5, 0), Size = UDim2.fromOffset(30, 20), ZIndex = 2, Parent = row,
	})
	-- the number is a TextBox: click it and type an exact value (Enter / click away to apply)
	local boxText = create("TextBox", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), FontFace = Theme.FontBold, TextSize = 14,
		TextColor3 = Theme.TextLight, Text = fmt(value) .. suffix, ZIndex = 5, ClearTextOnFocus = true,
		PlaceholderText = "", Parent = box,
	})
	local TRACK_W = opts.TrackWidth or 150
	local label = makeLabel(row, opts.Text or "Slider", 48, TRACK_W + 30)

	local track = create("Frame", {
		Name = "Track", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -18, 0.5, 0), Size = UDim2.fromOffset(TRACK_W, 18), ZIndex = 2, Parent = row,
	})
	local TICKS = math.max(8, math.floor(TRACK_W / 5))
	local ticks = {}
	for i = 1, TICKS do
		ticks[i] = create("Frame", {
			BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new((i - 1) / (TICKS - 1), 0, 0.5, 0), Size = UDim2.fromOffset(2, 2), ZIndex = 2, Parent = track,
		})
	end
	local marker = create("Frame", {
		BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(4, 18), ZIndex = 3, Parent = track,
	})
	local hit = create("TextButton", {
		Text = "", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.new(0, TRACK_W + 20, 1, 0), ZIndex = 4, Parent = row,
	})

	local lit, painted = false, false
	local full = {} -- ticks that are drawn tall (below the value)
	local function render(instant)
		local r = (max == min) and 0 or (value - min) / (max - min)
		local col = lit and Theme.TextLight or Theme.Dark
		local repaintTicks = painted ~= lit
		painted = lit
		for i, t in ipairs(ticks) do
			local on = (i - 1) / (TICKS - 1) <= r
			if full[i] ~= on then
				full[i] = on
				local size = on and UDim2.fromOffset(2, 10) or UDim2.fromOffset(2, 2)
				if instant then t.Size = size else tween(t, 0.15, { Size = size }) end
			end
			if repaintTicks then tween(t, 0.16, { BackgroundColor3 = col }) end
		end
		if instant then
			marker.Position = UDim2.fromScale(r, 0.5)
		else
			tween(marker, 0.12, { Position = UDim2.fromScale(r, 0.5) })
		end
		if repaintTicks then tween(marker, 0.16, { BackgroundColor3 = col }) end
		boxText.Text = fmt(value) .. suffix
		local w = math.max(24, measureText(boxText.Text, 14, Theme.FontBold).X + 10)
		box.Size = UDim2.fromOffset(w, 20)
		label.Position = UDim2.new(0, 10 + w + 10, 0, 0)
		label.Size = UDim2.new(1, -(20 + w) - TRACK_W - 30, 1, 0)
	end

	local dragging = false
	local hover = bindHover(row, fill, function(on)
		lit = on
		paint(on, { label }, {})
		tween(box, 0.16, { BackgroundColor3 = on and Theme.TextLight or Theme.Dark })
		tween(boxText, 0.16, { TextColor3 = on and Theme.Dark or Theme.TextLight })
		render()
	end, function() return dragging end)

	local obj = { Instance = row }
	function obj:Set(v, silent)
		v = math.clamp(tonumber(v) or min, min, max)
		v = min + math.floor((v - min) / inc + 0.5) * inc
		v = tonumber(fmt(math.clamp(v, min, max)))
		local changed = v ~= value
		value = v
		render()
		setFlag(opts, value)
		if changed and not silent then safeCall(opts.Callback, value) end
		return changed
	end
	function obj:Get() return value end

	boxText.Focused:Connect(function() hover.Apply(true) end)
	boxText.FocusLost:Connect(function()
		local n = tonumber((boxText.Text:gsub(",", "."):match("%-?%d+%.?%d*")))
		if n then obj:Set(n) end
		render()
		if not hover.Hovered then hover.Apply(false) end
	end)
	-- fine tuning: point at the slider and press Left / Right (hold Shift for 10 steps,
	-- Ctrl for 50 steps; Home / End jump to the min / max)
	window:_connect(UserInputService.InputBegan:Connect(function(input)
		if not hover.Hovered or boxText:IsFocused() or UserInputService:GetFocusedTextBox() then return end
		local k = input.KeyCode
		local step = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) and 50
			or UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) and 10 or 1
		if k == Enum.KeyCode.Left then obj:Set(value - inc * step)
		elseif k == Enum.KeyCode.Right then obj:Set(value + inc * step)
		elseif k == Enum.KeyCode.Home then obj:Set(min)
		elseif k == Enum.KeyCode.End then obj:Set(max) end
	end))

	local function fromX(x)
		local r = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
		if obj:Set(min + r * (max - min)) then Sounds:Play("Slide") end
	end

	local function isPress(input)
		return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
	end
	hit.InputBegan:Connect(function(input)
		if isPress(input) then
			dragging = true
			fromX(input.Position.X)
		end
	end)
	window:_connect(UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			fromX(input.Position.X)
		end
	end))
	window:_connect(UserInputService.InputEnded:Connect(function(input)
		if dragging and isPress(input) then
			dragging = false
			if not hover.Hovered then hover.Apply(false) end
		end
	end))

	setFlag(opts, value)
	render(true)
	self:_help(opts, obj.Instance)
	return registerOption(opts, "Slider", obj)
end

-- Dropdown --------------------------------------------------------------------
function Tab:AddDropdown(opts)
	opts = opts or {}
	local options = opts.Options or {}
	local multi = opts.Multi == true
	local selected
	if multi then
		selected = {}
		for _, v in ipairs(type(opts.Default) == "table" and opts.Default or {}) do selected[v] = true end
	else
		selected = opts.Default
	end
	local open = false
	local OPT_H, OPT_GAP = 28, 4

	local holder = create("Frame", {
		Name = "Dropdown", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, ROW_H),
		ClipsDescendants = true, LayoutOrder = self:_nextOrder(), Parent = self.Page,
	})
	local row, fill = makeRow(holder)
	local sq = makeSquare(row)
	local label = makeLabel(row, opts.Text or "Dropdown", 38, 180)
	local valueText = makeRightText(row, "")
	valueText.Position = UDim2.new(1, -34, 0, 0)
	local sign = create("TextLabel", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0),
		Size = UDim2.new(0, 16, 1, 0), FontFace = Theme.FontBold, TextSize = 18, TextColor3 = Theme.Text,
		Text = "+", ZIndex = 2, Parent = row,
	})

	local guide = create("Frame", {
		BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, Position = UDim2.fromOffset(18, ROW_H + 6),
		Size = UDim2.new(0, 2, 1, -(ROW_H + 10)), Parent = holder,
	})
	local list = create("Frame", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(28, ROW_H + 6),
		Size = UDim2.new(1, -28, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, Parent = holder,
	})
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, OPT_GAP), Parent = list })

	local optionRows = {}
	local function isSelected(o)
		if multi then return selected[o] == true end
		return selected == o
	end
	local function currentValue()
		if not multi then return selected end
		local out = {}
		for _, o in ipairs(options) do if selected[o] then table.insert(out, o) end end
		return out
	end
	local function refresh()
		if multi then
			local names = {}
			for _, o in ipairs(currentValue()) do table.insert(names, tostring(o)) end
			valueText.Text = #names == 0 and "NONE" or table.concat(names, ", ")
		else
			valueText.Text = selected ~= nil and tostring(selected) or "NONE"
		end
		for _, r in ipairs(optionRows) do
			local on = isSelected(r.Value)
			if r.On ~= on then
				local new = r.On == nil
				r.On = on
				local size = on and UDim2.fromOffset(7, 7) or UDim2.fromOffset(0, 0)
				if open and not new then tween(r.Mark, 0.18, { Size = size }) else r.Mark.Size = size end
			end
		end
	end
	local function fire(silent)
		local v = currentValue()
		setFlag(opts, v)
		if not silent then safeCall(opts.Callback, v) end
	end
	local function openHeight()
		local n = #options
		return ROW_H + 6 + n * OPT_H + math.max(0, n - 1) * OPT_GAP + 4
	end
	local function setOpen(v, quiet)
		open = v
		if not quiet then Sounds:Play("Dropdown") end
		sign.Text = open and "−" or "+"
		if open and not list.Visible then
			list.Visible = true
			if not quiet then
				local rows = {}
				for _, r in ipairs(optionRows) do table.insert(rows, r.Row) end
				coverRows(rows, 0.02)
			end
		end
		tween(holder, 0.28, { Size = UDim2.new(1, 0, 0, open and openHeight() or ROW_H) }).Completed:Connect(function()
			if not open then list.Visible = false end -- closed: nothing left to draw
		end)
	end

	local function build()
		for _, r in ipairs(optionRows) do r.Row:Destroy() end
		optionRows = {}
		for i, o in ipairs(options) do
			local orow, ofill = makeRow(list, OPT_H)
			orow.LayoutOrder = i
			orow.BackgroundColor3 = Theme.Panel
			local mark = create("Frame", {
				BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0, 16, 0.5, 0), Size = UDim2.fromOffset(7, 7), Rotation = 45, ZIndex = 2, Parent = orow,
			})
			local olabel = makeLabel(orow, tostring(o), 30, 10, 15)
			bindHover(orow, ofill, function(on) paint(on, { olabel }, { mark }) end)
			orow.MouseButton1Click:Connect(function()
				Sounds:Play("Click")
				if multi then
					selected[o] = (not selected[o]) or nil
				else
					selected = o
					setOpen(false, true)
				end
				refresh()
				fire()
			end)
			table.insert(optionRows, { Row = orow, Mark = mark, Value = o })
		end
		refresh()
	end

	bindHover(row, fill, function(on) paint(on, { label, valueText, sign }, { sq }) end)
	row.MouseButton1Click:Connect(function() setOpen(not open) end)

	local obj = { Instance = holder }
	function obj:Set(v, silent)
		if multi then
			selected = {}
			for _, x in ipairs(type(v) == "table" and v or { v }) do selected[x] = true end
		else
			selected = v
		end
		refresh()
		fire(silent)
	end
	function obj:Get() return currentValue() end
	function obj:Refresh(newOptions, keepSelection)
		options = newOptions or {}
		if not keepSelection then selected = multi and {} or nil end
		build()
		if open then setOpen(true, true) end
	end
	function obj:Open() setOpen(true) end
	function obj:Close() setOpen(false) end

	build()
	setFlag(opts, currentValue())
	self:_help(opts, row)
	return registerOption(opts, "Dropdown", obj)
end

-- Textbox ---------------------------------------------------------------------
function Tab:AddTextbox(opts)
	opts = opts or {}
	local row, fill = self:_row()
	local sq = makeSquare(row)
	local width = opts.Width or 170
	local label = makeLabel(row, opts.Text or "Textbox", 38, width + 24)
	local box = create("TextBox", {
		BackgroundColor3 = Theme.TextLight, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(width, 24), FontFace = Theme.Font,
		TextSize = 15, TextColor3 = Theme.Text, PlaceholderText = opts.Placeholder or "...",
		PlaceholderColor3 = Theme.Muted, Text = opts.Default or "", ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left, ClipsDescendants = true, ZIndex = 2, Parent = row,
	})
	create("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), Parent = box })
	local stroke = create("UIStroke", { Color = Theme.Dark, Transparency = 0.6, Thickness = 1, Parent = box })

	bindHover(row, fill, function(on) paint(on, { label }, { sq }) end)
	row.MouseButton1Click:Connect(function() box:CaptureFocus() end)

	box.Focused:Connect(function()
		Sounds:Play("Click")
		tween(stroke, 0.15, { Transparency = 0 })
	end)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		if opts.Numeric then
			local filtered = box.Text:gsub("[^%d%.%-]", "")
			if filtered ~= box.Text then box.Text = filtered return end
		end
		if box:IsFocused() then Sounds:Play("Type") end
	end)
	box.FocusLost:Connect(function(enter)
		tween(stroke, 0.15, { Transparency = 0.6 })
		if opts.EnterOnly and not enter then return end
		local v = opts.Numeric and tonumber(box.Text) or box.Text
		setFlag(opts, v)
		safeCall(opts.Callback, v, enter)
	end)

	setFlag(opts, box.Text)
	self:_help(opts, row)
	return registerOption(opts, "Textbox", {
		Instance = row,
		Set = function(_, t, silent)
			box.Text = tostring(t or "")
			local v = opts.Numeric and tonumber(box.Text) or box.Text
			setFlag(opts, v)
			if not silent then safeCall(opts.Callback, v, true) end
		end,
		Get = function() return box.Text end,
	})
end

-- Keybind ---------------------------------------------------------------------
function Tab:AddKeybind(opts)
	opts = opts or {}
	local key = opts.Default
	local listening = false
	local row, fill = self:_row()
	local sq = makeSquare(row)
	local label = makeLabel(row, opts.Text or "Keybind")
	local keyText = makeRightText(row, "")

	local function refresh()
		keyText.Text = listening and "[ ... ]" or ("[ " .. (key and key.Name or "NONE") .. " ]")
	end

	bindHover(row, fill, function(on) paint(on, { label, keyText }, { sq }) end)
	row.MouseButton1Click:Connect(function()
		if listening then return end
		Sounds:Play("Click")
		listening = true
		Library._listening = true
		refresh()
	end)

	self.Window:_connect(UserInputService.InputBegan:Connect(function(input, gp)
		if listening then
			if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
			if input.KeyCode == Enum.KeyCode.Backspace then
				key = nil
			elseif input.KeyCode ~= Enum.KeyCode.Escape then
				key = input.KeyCode
			end
			listening = false
			task.defer(function() Library._listening = false end)
			refresh()
			Sounds:Play("Toggle")
			setFlag(opts, key)
			safeCall(opts.Changed, key)
			return
		end
		if isTyping() or Library._listening then return end
		if key and input.KeyCode == key then safeCall(opts.Callback, key) end
	end))

	setFlag(opts, key)
	refresh()
	self:_help(opts, row)
	return registerOption(opts, "Keybind", {
		Instance = row,
		Set = function(_, k, silent)
			key = k
			refresh()
			setFlag(opts, key)
			if not silent then safeCall(opts.Changed, key) end
		end,
		Get = function() return key end,
	})
end

-- Label / Section -------------------------------------------------------------
function Tab:AddLabel(opts)
	local text = type(opts) == "table" and opts.Text or tostring(opts)
	local l = create("TextLabel", {
		Name = "Label", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, FontFace = Theme.Font, TextSize = 15, TextColor3 = Theme.Text,
		TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, Text = text,
		LayoutOrder = self:_nextOrder(), Parent = self.Page,
	})
	create("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 2), Parent = l })
	return { Instance = l, Set = function(_, t) l.Text = t end }
end

function Tab:AddSection(opts)
	local text = type(opts) == "table" and opts.Text or tostring(opts)
	local f = create("Frame", {
		Name = "Section", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 32),
		LayoutOrder = self:_nextOrder(), Parent = self.Page,
	})
	create("Frame", {
		BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 7, 0.5, 2), Size = UDim2.fromOffset(8, 8), Rotation = 45, Parent = f,
	})
	local t = create("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(20, 2), Size = UDim2.new(1, -20, 1, 0),
		FontFace = Theme.FontBold, TextSize = 15, TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd, Text = "", Parent = f,
	})
	local line = create("Frame", {
		BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.6, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5), Parent = f,
	})
	-- three small squares at the end of the line, like the title bar readout
	for i = 0, 2 do
		create("Frame", {
			BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.25 + i * 0.25, BorderSizePixel = 0,
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -i * 8, 0.5, 2),
			Size = UDim2.fromOffset(4, 4), Parent = f,
		})
	end
	-- the line starts where the title ends
	local function setText(str)
		t.Text = string.upper(tostring(str))
		local used = 20 + math.ceil(measureText(t.Text, 15, Theme.FontBold).X) + 12
		line.Position, line.Size = UDim2.new(1, -28, 0.5, 2), UDim2.new(1, -(used + 28), 0, 1)
	end
	setText(text)
	return { Instance = f, Set = function(_, str) setText(str) end }
end

-- Ready-made sound controls for a settings tab.
function Tab:AddSoundSettings()
	self:AddSection("Sound")
	self:AddToggle({
		Text = "UI Sounds", Description = "NieR-style sounds when you hover, click and switch tabs.", Default = Sounds.Enabled, ShowInList = false, Flag = "Ivory_UISounds",
		Callback = function(v) Sounds:SetEnabled(v) end,
	})
	self:AddSlider({
		Text = "Volume", Description = "How loud the menu sounds are.", Min = 0, Max = 100, Default = math.floor(Sounds.MasterVolume * 100), Suffix = "%", Flag = "Ivory_Volume",
		Callback = function(v) Sounds:SetVolume(v / 100) end,
	})
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local Window = {}
Window.__index = Window

function Window:_connect(conn)
	table.insert(self._connections, conn)
	return conn
end

local searchText -- (defined below, used by the search suggestions)
function Library:CreateWindow(opts)
	opts = opts or {}
	-- Loading = true, or { Subtitle = ..., Steps = { ... } }: see Library:ShowLoading
	if opts.Loading then
		local lo = type(opts.Loading) == "table" and table.clone(opts.Loading) or {}
		if lo.Title == nil then lo.Title = opts.Title end
		Library:ShowLoading(lo)
	end
	local self = setmetatable({}, Window)
	if not Library.ThemeName then -- Library.Theme may have been edited
		Theme.Muted = mutedOf(Theme)
		separateColors()
	end
	self.Title = opts.Title or "Label"
	-- phones get a smaller window, so it is shrunk less to fit and the text stays readable
	local camera = workspace.CurrentCamera
	local isPhone = IS_TOUCH and camera ~= nil and math.min(camera.ViewportSize.X, camera.ViewportSize.Y) < 500
	self.Size = opts.Size or (isPhone and Vector2.new(640, 380) or Vector2.new(680, 460))
	self.SidebarWidth = opts.SidebarWidth or (isPhone and 175 or 190)
	self.ToggleKey = opts.ToggleKey or Enum.KeyCode.RightShift
	self.FreeShiftLock = opts.FreeShiftLock ~= false
	if self.FreeShiftLock then pcall(freeShiftLockKey, self.ToggleKey) end
	self.Tabs = {}
	self.ModuleNames = {} -- names that toggles can put in the module list
	self.Visible = false
	self._connections = {}
	self._animToken = 0

	-- ModuleList = true, or { Title = "LARP", OffsetX = 10, OffsetY = 8, Scale = 1 }
	if opts.ModuleList then
		local lo = type(opts.ModuleList) == "table" and opts.ModuleList or {}
		self.ModuleList = Library:CreateModuleList({
			Title = lo.Title or self.Title, TitleSize = lo.TitleSize,
			OffsetX = lo.OffsetX, OffsetY = lo.OffsetY, Scale = lo.Scale,
		})
	end

	local W, H = self.Size.X, self.Size.Y
	local SW = self.SidebarWidth

	local gui = create("ScreenGui", {
		Name = "IvoryUI_" .. HttpService:GenerateGUID(false):sub(1, 8), ResetOnSpawn = false,
		IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999,
	})
	mountGui(gui)
	self.Gui = gui

	local holder = create("Frame", {
		Name = "Holder", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(W, H), Visible = false, Parent = gui,
	})
	local shadow = create("Frame", {
		Name = "Shadow", BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.94,
		BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 6),
		Size = UDim2.fromOffset(W, H), ZIndex = 0, Parent = holder,
	})
	for i = 1, 7 do -- soft edge: thin layers, each a little wider
		local spread = i * 4
		create("Frame", {
			BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.97, BorderSizePixel = 0,
			Position = UDim2.fromOffset(-spread, -spread), Size = UDim2.new(1, spread * 2, 1, spread * 2), Parent = shadow,
		}, { create("UICorner", { CornerRadius = UDim.new(0, spread) }) })
	end
	local main = create("Frame", {
		Name = "Main", BackgroundColor3 = Theme.Backdrop, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(W, H), ClipsDescendants = true, ZIndex = 1, Parent = holder,
	})
	shade(main, 0.08)
	local inner = create("Frame", {
		Name = "Inner", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(W, H), ZIndex = 1, Parent = main,
	})
	-- crisp 1px outline around the whole window
	create("UIStroke", {
		Color = Theme.Dark, Transparency = 0.6, Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = main,
	})
	local scan = create("Frame", {
		Name = "Scan", BackgroundColor3 = Theme.Header, BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ZIndex = 50, Parent = main,
	})
	self.Holder, self.Main, self.Shadow, self.Scan = holder, main, shadow, scan

	-- fit the screen (phones): leave room for the edges and Roblox's top bar
	self.UIScale = create("UIScale", { Parent = holder })
	if opts.Scale then
		self.UIScale.Scale = opts.Scale
	elseif opts.AutoScale ~= false then
		self:_connect(autoScale(gui, self.UIScale, W, H, 24, isPhone and 72 or 90, 1))
	end

	-- background decoration
	local decor = create("Frame", {
		Name = "Decor", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 0,
		ClipsDescendants = true, Parent = inner,
	})
	arc(decor, H * 1.5, UDim2.new(1, -30, 1, 30))
	arc(decor, H * 1.15, UDim2.new(1, 30, 1, 70))
	arc(decor, H * 2.2, UDim2.new(0, -60, 0, -90))
	for i, rot in ipairs({ -32, -38 }) do
		create("Frame", {
			BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.9, BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.25 + i * 0.2, 0.55),
			Size = UDim2.fromOffset(W * 1.4, 1), Rotation = rot, Parent = decor,
		})
	end
	-- NieR's faint square grid behind everything
	local GRID = 24
	for x = GRID, W, GRID do
		create("Frame", {
			BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.95, BorderSizePixel = 0,
			Position = UDim2.fromOffset(x, 0), Size = UDim2.new(0, 1, 1, 0), Parent = decor,
		})
	end
	for y = GRID, H, GRID do
		create("Frame", {
			BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.95, BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 1), Parent = decor,
		})
	end

	-- a faint scan line drifts down the window every few seconds (behind the rows)
	task.spawn(function()
		local line = create("Frame", {
			Name = "ScanLine", BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.88, BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 2), Position = UDim2.fromOffset(0, -4), Parent = decor,
		})
		task.wait(1.5)
		while decor.Parent do
			if self.Visible then
				line.Position = UDim2.fromOffset(0, -4)
				tween(line, 3.2, { Position = UDim2.fromOffset(0, H + 4) }, Enum.EasingStyle.Linear)
			end
			task.wait(5.5)
		end
	end)

	-- corner brackets just outside the window (shown once it has unfolded)
	self.Brackets = {}
	for _, c in ipairs({ { 0, 0, -1, -1 }, { 1, 0, 1, -1 }, { 0, 1, -1, 1 }, { 1, 1, 1, 1 } }) do
		local ax, ay, dx, dy = c[1], c[2], c[3], c[4]
		local pos = UDim2.new(ax, dx * 6, ay, dy * 6)
		local anchor = Vector2.new(ax, ay)
		for _, size in ipairs({ UDim2.fromOffset(18, 2), UDim2.fromOffset(2, 18) }) do
			table.insert(self.Brackets, create("Frame", {
				BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = anchor, Position = pos,
				Size = size, BackgroundTransparency = 1, ZIndex = 2, Parent = holder,
			}))
		end
	end

	-- title bar
	local TITLE_H = 34
	local titleBar = create("Frame", {
		Name = "TitleBar", BackgroundColor3 = Theme.Header, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, TITLE_H), Active = true, Parent = inner,
	})
	shade(titleBar, 0.16)
	local diamond = create("Frame", {
		Name = "Diamond", BackgroundColor3 = Theme.TextLight, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 18, 0.5, 0),
		Size = UDim2.fromOffset(10, 10), Rotation = 45, Parent = titleBar,
	})
	-- the diamond breathes (fades in and out, forever; it goes away with the window)
	TweenService:Create(diamond, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ BackgroundTransparency = 0.6 }):Play()
	self.TitleLabel = create("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(34, 0), Size = UDim2.new(1, -200, 1, 0),
		FontFace = Theme.FontBold, TextSize = 17, TextColor3 = Theme.TextLight,
		TextXAlignment = Enum.TextXAlignment.Left, Text = self.Title, Parent = titleBar,
	})
	-- small square ticks before the hide button, like NieR's header readouts
	for i = 0, 2 do
		create("Frame", {
			BackgroundColor3 = Theme.TextLight, BackgroundTransparency = 0.3 + i * 0.25, BorderSizePixel = 0,
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -(IS_TOUCH and 46 or 38) - i * 8, 0.5, 0),
			Size = UDim2.fromOffset(4, 4), Parent = titleBar,
		})
	end
	-- hide button (top right): a dash that inverts on hover
	local hideBtn = create("TextButton", {
		Name = "Hide", AutoButtonColor = false, Text = "", BackgroundTransparency = 1,
		BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -5, 0.5, 0),
		Size = UDim2.fromOffset(IS_TOUCH and 34 or 26, IS_TOUCH and 26 or 22), Parent = titleBar,
	})
	local hideFill = create("Frame", { BackgroundColor3 = Theme.TextLight, BorderSizePixel = 0, Size = UDim2.new(0, 0, 1, 0), Parent = hideBtn })
	local hideDash = create("Frame", {
		BackgroundColor3 = Theme.TextLight, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(12, 2), ZIndex = 2, Parent = hideBtn,
	})
	bindHover(hideBtn, hideFill, function(on)
		tween(hideDash, 0.16, { BackgroundColor3 = on and Theme.Dark or Theme.TextLight })
	end)
	hideBtn.MouseButton1Click:Connect(function() self:SetVisible(false) end)

	-- a faint light sweeps across the title bar every few seconds, like a scan pass
	local shimmer = create("Frame", {
		Name = "Shimmer", BackgroundColor3 = Theme.TextLight, BorderSizePixel = 0, ZIndex = 0,
		Position = UDim2.new(0, -120, 0, 0), Size = UDim2.new(0, 120, 1, 0), Parent = titleBar,
	})
	create("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.78), NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = shimmer,
	})
	task.spawn(function()
		task.wait(1.5)
		while gui.Parent do
			if self.Visible then
				shimmer.Position = UDim2.new(0, -120, 0, 0)
				tween(shimmer, 1.4, { Position = UDim2.new(1, 0, 0, 0) }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			end
			task.wait(6)
		end
	end)

	if opts.Subtitle then
		create("TextLabel", {
			BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -70, 0, 0),
			Size = UDim2.new(0, 160, 1, 0), FontFace = Theme.Font, TextSize = 13, TextColor3 = Theme.TextLight,
			TextTransparency = 0.4, TextXAlignment = Enum.TextXAlignment.Right, Text = opts.Subtitle, Parent = titleBar,
		})
	end

	-- dotted borders
	dotStrip(inner, UDim.new(0, TITLE_H + 3), 0)
	create("Frame", { BackgroundColor3 = Theme.Line, BorderSizePixel = 0, Position = UDim2.fromOffset(0, TITLE_H + 16), Size = UDim2.new(1, 0, 0, 1), Parent = inner })
	create("Frame", { BackgroundColor3 = Theme.Line, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -19), Size = UDim2.new(1, 0, 0, 1), Parent = inner })
	-- description bar: what the option under the pointer does (NieR's bottom help line)
	create("Frame", {
		BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 1, -9), Size = UDim2.fromOffset(6, 6), Parent = inner,
	})
	self.DescLabel = create("TextLabel", {
		Name = "Description", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 24, 1, -2), Size = UDim2.new(1, -194, 0, 15), FontFace = Theme.Font, TextSize = 12,
		TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Text = "", Parent = inner,
	})

	-- live readout at the right end of the bottom bar: frames per second and the clock
	local readout = create("TextLabel", {
		Name = "Readout", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -10, 1, -2), Size = UDim2.fromOffset(150, 15), FontFace = Theme.Font, TextSize = 12,
		TextColor3 = Theme.Text, TextTransparency = 0.4, TextXAlignment = Enum.TextXAlignment.Right, Text = "", Parent = inner,
	})
	do
		local frames, acc = 0, 0
		self:_connect(RunService.Heartbeat:Connect(function(dt)
			if not self.Visible then return end
			frames += 1
			acc += dt
			if acc >= 1 then
				readout.Text = ("%d FPS   %s"):format(math.floor(frames / acc + 0.5), os.date("%H:%M:%S"))
				frames, acc = 0, 0
			end
		end))
	end

	-- body
	local bodyTop, bodyBottom = TITLE_H + 26, 26
	local body = create("Frame", {
		Name = "Body", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, bodyTop),
		Size = UDim2.new(1, 0, 1, -(bodyTop + bodyBottom)), Parent = inner,
	})
	local sidebar = create("ScrollingFrame", {
		Name = "Sidebar", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(0, SW, 1, 0),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 0,
		ScrollingDirection = Enum.ScrollingDirection.Y, Parent = body,
	})
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 11), Parent = sidebar })
	create("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), Parent = sidebar })

	-- Search: type to show only the options whose name (or description) matches, in
	-- every tab. Tabs without a match fade; clear the box to show everything again.
	if opts.Search ~= false then
		local searchRow = create("Frame", {
			Name = "Search", BackgroundColor3 = Theme.Item, BorderSizePixel = 0, Size = UDim2.new(1, -22, 0, IS_TOUCH and 40 or 30),
			LayoutOrder = -1, Parent = sidebar,
		})
		create("Frame", { -- magnifier: a ring and a handle, drawn with frames
			BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 10, 0.5, -1),
			Size = UDim2.fromOffset(10, 10), Parent = searchRow,
		}, {
			create("UICorner", { CornerRadius = UDim.new(1, 0) }),
			create("UIStroke", { Color = Theme.Dark, Thickness = 2 }),
		})
		create("Frame", {
			BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0, 22, 0.5, 5), Size = UDim2.fromOffset(6, 2), Rotation = 45, Parent = searchRow,
		})
		self.SearchBox = create("TextBox", {
			BackgroundTransparency = 1, Position = UDim2.fromOffset(32, 0), Size = UDim2.new(1, -40, 1, 0),
			FontFace = Theme.Font, TextSize = IS_TOUCH and 17 or 14, TextColor3 = Theme.Text, PlaceholderText = "SEARCH...",
			PlaceholderColor3 = Theme.Muted, Text = "", ClearTextOnFocus = false,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = searchRow,
		})
		self.SearchBox.Size = UDim2.new(1, IS_TOUCH and -74 or -62, 1, 0)
		local clear = create("TextButton", {
			Name = "Clear", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -4, 0.5, 0),
			Size = IS_TOUCH and UDim2.fromOffset(36, 36) or UDim2.fromOffset(22, 22), FontFace = Theme.FontBold, TextSize = 16, TextColor3 = Theme.Dark,
			Text = "X", Visible = false, Parent = searchRow,
		})
		clear.MouseButton1Click:Connect(function()
			self.SearchBox.Text = ""
			self.SearchBox:CaptureFocus()
		end)
		-- Suggestions: a list under the box with the best matches ("Option  -  Tab > Section").
		-- Click one (or press Enter for the first) to jump to it: opens its tab and scrolls to it.
		-- On touch screens it opens beside the box, stays above the keyboard, scrolls, and a row is
		-- picked by a tap (not by the start of a scroll). It stays open after the keyboard closes.
		local ROW_H, MAX_ROWS = IS_TOUCH and 48 or 40, IS_TOUCH and 12 or 7
		local suggest = create("ScrollingFrame", {
			Name = "Suggest", BackgroundColor3 = Theme.Item, BorderSizePixel = 0, Visible = false, ZIndex = 60,
			Size = UDim2.fromOffset(320, 0), CanvasSize = UDim2.new(), ScrollBarThickness = IS_TOUCH and 4 or 0,
			ScrollBarImageColor3 = Theme.Dark, ScrollingDirection = Enum.ScrollingDirection.Y,
			ElasticBehavior = Enum.ElasticBehavior.Never, Active = true, Parent = self.Gui,
		})
		create("UIStroke", { Color = Theme.Dark, Thickness = 1, Parent = suggest })
		create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = suggest })
		local current = {}
		local function textOf(item)
			if item:IsA("TextLabel") and item.Text ~= "" then return item.Text end
			for _, d in ipairs(item:GetDescendants()) do
				if d:IsA("TextLabel") and (d.Name == "Label" or item.Name == "Section") and d.Text ~= "" then return d.Text end
			end
			return nil
		end
		local function collect(q)
			local list = {}
			for _, tab in ipairs(self.Tabs) do
				local items = {}
				for _, item in ipairs(tab.Page:GetChildren()) do
					if item:IsA("GuiObject") and item ~= tab.TitleLabel and item.Name ~= "Ghost" then table.insert(items, item) end
				end
				table.sort(items, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
				local sectionName
				for _, item in ipairs(items) do
					local name = textOf(item)
					if item.Name == "Section" then
						sectionName = name
					elseif name and not (self._searchSaved and self._searchSaved[item] == false) then
						local lname = string.lower(name)
						local score
						if lname == q then score = 0
						elseif lname:sub(1, #q) == q then score = 1
						elseif lname:find(q, 1, true) then score = 2
						elseif searchText(item):find(q, 1, true) then score = 3 end
						if score then
							table.insert(list, { item = item, tab = tab, name = name, section = sectionName, score = score, order = #list })
						end
					end
				end
			end
			table.sort(list, function(a, b)
				if a.score ~= b.score then return a.score < b.score end
				return a.order < b.order
			end)
			return list
		end
		local function reveal(e)
			self.SearchBox.Text = ""
			if IS_TOUCH then self.SearchBox:ReleaseFocus() end -- closes the keyboard
			self:SelectTab(e.tab, true)
			task.spawn(function()
				task.wait(0.12)
				local page = e.tab.Page
				if e.item.Parent == page then
					local y = e.item.AbsolutePosition.Y - page.AbsolutePosition.Y + page.CanvasPosition.Y - 44
					page.CanvasPosition = Vector2.new(0, math.max(0, y))
				end
			end)
		end
		local listH = 0 -- height of all the rows
		local function placeSuggest()
			local abs, gabs, gs = searchRow.AbsolutePosition, self.Gui.AbsolutePosition, self.Gui.AbsoluteSize
			local x, y = abs.X - gabs.X, abs.Y - gabs.Y + searchRow.AbsoluteSize.Y + 4
			local width, height = math.max(320, searchRow.AbsoluteSize.X), listH
			if IS_TOUCH then
				local bottom = gs.Y - 8
				local keyboard = UserInputService.OnScreenKeyboardVisible and UserInputService.OnScreenKeyboardPosition.Y or 0
				if keyboard > 0 then bottom = math.min(bottom, keyboard - 8) end
				local beside = x + searchRow.AbsoluteSize.X + 8
				if gs.X - beside - 8 >= 200 then
					x, y = beside, math.max(8, main.AbsolutePosition.Y - gabs.Y)
					width = math.min(360, gs.X - beside - 8)
				else -- upright phone: under the box
					width = math.min(360, gs.X - 16)
					x = math.clamp(x, 8, math.max(8, gs.X - width - 8))
				end
				y = math.min(y, math.max(8, bottom - math.min(listH, ROW_H * 3))) -- room for three rows
				height = math.min(listH, math.max(bottom - y, ROW_H))
			end
			suggest.Position = UDim2.fromOffset(x, y)
			suggest.Size = UDim2.fromOffset(width, height)
			suggest.CanvasSize = UDim2.fromOffset(0, listH)
		end
		local function refreshSuggest()
			for _, c in ipairs(suggest:GetChildren()) do
				if c:IsA("TextButton") then c:Destroy() end
			end
			local q = string.lower(self.SearchBox.Text):gsub("^%s+", ""):gsub("%s+$", "")
			current = {}
			if q == "" or not (IS_TOUCH or self.SearchBox:IsFocused()) then suggest.Visible = false return end
			local list = collect(q)
			for i = 1, math.min(#list, MAX_ROWS) do
				local e = list[i]
				current[i] = e
				local btn = create("TextButton", {
					Name = "Entry", AutoButtonColor = false, Text = "", BackgroundColor3 = Theme.Item, BorderSizePixel = 0,
					Size = UDim2.new(1, 0, 0, ROW_H), LayoutOrder = i, ZIndex = 61, Parent = suggest,
				})
				create("TextLabel", {
					BackgroundTransparency = 1, Position = UDim2.fromOffset(12, IS_TOUCH and 5 or 3), Size = UDim2.new(1, -20, 0, 20), FontFace = Theme.Font,
					TextSize = IS_TOUCH and 17 or 16, TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
					Text = e.name, ZIndex = 62, Parent = btn,
				})
				create("TextLabel", {
					BackgroundTransparency = 1, Position = UDim2.fromOffset(12, IS_TOUCH and 26 or 22), Size = UDim2.new(1, -20, 0, IS_TOUCH and 16 or 14), FontFace = Theme.Font,
					TextSize = IS_TOUCH and 13 or 12, TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
					Text = (e.tab.Name or "") .. (e.section and ("  >  " .. e.section) or ""), ZIndex = 62, Parent = btn,
				})
				if IS_TOUCH then
					btn.Activated:Connect(function() reveal(e) end)
				else
					btn.MouseEnter:Connect(function() btn.BackgroundColor3 = Theme.TextLight end)
					btn.MouseLeave:Connect(function() btn.BackgroundColor3 = Theme.Item end)
					btn.MouseButton1Down:Connect(function() reveal(e) end)
				end
			end
			if #list == 0 then
				local none = create("TextButton", {
					Name = "Entry", AutoButtonColor = false, Text = "No matches", FontFace = Theme.Font, TextSize = 15,
					TextColor3 = Theme.Muted, BackgroundColor3 = Theme.Item, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 32), ZIndex = 61, Parent = suggest,
				})
			end
			listH = #list == 0 and 32 or math.min(#list, MAX_ROWS) * ROW_H
			suggest.CanvasPosition = Vector2.zero
			placeSuggest()
			suggest.Visible = self.Visible or not IS_TOUCH
		end
		function self._hideSuggest() suggest.Visible = false end
		if IS_TOUCH then
			local function replace()
				if suggest.Visible then placeSuggest() end
			end
			self:_connect(UserInputService:GetPropertyChangedSignal("OnScreenKeyboardVisible"):Connect(replace))
			self:_connect(UserInputService:GetPropertyChangedSignal("OnScreenKeyboardPosition"):Connect(replace))
			self:_connect(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() task.defer(replace) end))
			-- a tap anywhere else closes the list
			self:_connect(UserInputService.InputBegan:Connect(function(input)
				if not suggest.Visible or input.UserInputType ~= Enum.UserInputType.Touch then return end
				for _, object in ipairs({ suggest, searchRow }) do
					local from, to = object.AbsolutePosition, object.AbsolutePosition + object.AbsoluteSize
					if input.Position.X >= from.X and input.Position.X <= to.X and input.Position.Y >= from.Y and input.Position.Y <= to.Y then return end
				end
				suggest.Visible = false
			end))
		end
		self.SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
			clear.Visible = self.SearchBox.Text ~= ""
			self:Search(self.SearchBox.Text)
			refreshSuggest()
		end)
		self.SearchBox.Focused:Connect(refreshSuggest)
		self.SearchBox.FocusLost:Connect(function(enter)
			if IS_TOUCH then return end -- Done only closes the keyboard: the list stays to pick from
			if enter and current[1] then reveal(current[1]) end
			task.delay(0.2, function() suggest.Visible = false end)
		end)
		-- Ctrl+F jumps to the search box; Esc inside it clears it
		self:_connect(UserInputService.InputBegan:Connect(function(input)
			if input.KeyCode == Enum.KeyCode.F and (UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl))
				and not UserInputService:GetFocusedTextBox() then
				local before = self.SearchBox.Text
				self.SearchBox:CaptureFocus()
				task.defer(function() self.SearchBox.Text = before end)
			elseif input.KeyCode == Enum.KeyCode.Escape and self.SearchBox:IsFocused() then
				self.SearchBox.Text = ""
				self.SearchBox:ReleaseFocus()
			end
		end))
	end

	create("Frame", { BackgroundColor3 = Theme.Line, BorderSizePixel = 0, Position = UDim2.new(0, SW, 0, -9), Size = UDim2.new(0, 3, 1, 18), Parent = body })
	create("Frame", { BackgroundColor3 = Theme.Line, BackgroundTransparency = 0.35, BorderSizePixel = 0, Position = UDim2.new(0, SW + 12, 0, -9), Size = UDim2.new(0, 1, 1, 18), Parent = body })

	local content = create("Frame", {
		Name = "Content", BackgroundTransparency = 1, Position = UDim2.fromOffset(SW + 28, 0),
		Size = UDim2.new(1, -(SW + 28) - 11, 1, 0), ClipsDescendants = true, Parent = body,
	})
	create("Frame", {
		BackgroundColor3 = Theme.Line, BackgroundTransparency = 0.45, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -11, 0, 4), Size = UDim2.new(0, 3, 1, -8), Parent = body,
	})
	self.Sidebar, self.Content = sidebar, content

	-- NieR selection cursor: a small square with a tail that points at the row under
	-- the pointer and gently bobs sideways
	local cursor = create("Frame", {
		Name = "Cursor", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.fromOffset(16, 10), Visible = false, ZIndex = 10, Parent = content,
	})
	create("Frame", {
		BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(8, 8), ZIndex = 10, Parent = cursor,
	})
	create("Frame", {
		BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.5, 0), Size = UDim2.fromOffset(8, 2), ZIndex = 10, Parent = cursor,
	})
	-- two thin lines that frame the row under the pointer, as NieR's menus do
	local rails = {}
	for i = 1, 2 do
		rails[i] = create("Frame", {
			Name = "Rail", BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.25, BorderSizePixel = 0,
			Size = UDim2.fromOffset(0, 1), Visible = false, ZIndex = 10, Parent = content,
		})
	end
	local lastRow, cursorY, railH, t0 = nil, nil, nil, os.clock()
	self:_connect(RunService.RenderStepped:Connect(function(dt)
		local row = Library._hoverRow
		local mine = self.Visible and row and row.Parent and row:IsDescendantOf(content) and row.AbsoluteSize.Y > 0
		if row ~= lastRow then
			lastRow = row
			local text = row and Library._desc[row] or ""
			if self.DescLabel.Text ~= text then
				self.DescLabel.Text = text
				if text ~= "" then typewrite(self.DescLabel, 0.006) end
			end
		end
		if not mine then
			cursor.Visible = false
			rails[1].Visible, rails[2].Visible = false, false
			cursorY = nil
			return
		end
		local scale = self.UIScale.Scale > 0 and self.UIScale.Scale or 1
		local y = (row.AbsolutePosition.Y - content.AbsolutePosition.Y + row.AbsoluteSize.Y / 2) / scale
		local h = row.AbsoluteSize.Y / scale
		local glide = 1 - math.exp(-24 * dt) -- the same speed at any FPS
		railH = cursorY and railH + (h - railH) * glide or h
		cursorY = cursorY and (cursorY + (y - cursorY) * glide) or y -- glide between rows
		local x, w = (row.AbsolutePosition.X - content.AbsolutePosition.X) / scale, row.AbsoluteSize.X / scale
		for i, rail in ipairs(rails) do
			rail.Position = UDim2.fromOffset(x, cursorY + (i == 1 and -railH / 2 - 3 or railH / 2 + 2))
			rail.Size = UDim2.fromOffset(w, 1)
			rail.Visible = true
		end
		cursor.Position = UDim2.fromOffset(1 + math.sin((os.clock() - t0) * 7) * 2, cursorY)
		cursor.Visible = true
	end))

	-- dragging
	local dragging, dragStart, startPos, dragTo = false, nil, nil, nil
	self:_connect(RunService.RenderStepped:Connect(function(dt) -- the window glides after the pointer
		if not dragTo then return end
		local now = holder.Position
		local dx, dy = dragTo.X.Offset - now.X.Offset, dragTo.Y.Offset - now.Y.Offset
		if math.abs(dx) < 1 and math.abs(dy) < 1 then
			holder.Position = dragTo
			if not dragging then dragTo = nil end
			return
		end
		-- offsets are whole pixels: always move at least one
		local a = 1 - math.exp(-28 * dt)
		local function go(from, d) return math.round(from + (math.abs(d * a) < 1 and math.sign(d) or d * a)) end
		holder.Position = UDim2.new(dragTo.X.Scale, go(now.X.Offset, dx), dragTo.Y.Scale, go(now.Y.Offset, dy))
	end))
	titleBar.InputBegan:Connect(function(input)
		if isPress(input) then
			dragging, dragStart, startPos = true, input.Position, holder.Position
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then dragging = false end
			end)
		end
	end)
	self:_connect(UserInputService.InputChanged:Connect(function(input)
		if dragging and isMove(input) then
			local d = input.Position - dragStart
			-- keep the title bar reachable: the window's center stays on screen
			local vs = gui.AbsoluteSize
			local x = math.clamp(startPos.X.Offset + d.X, -vs.X / 2 + 40, vs.X / 2 - 40)
			local y = math.clamp(startPos.Y.Offset + d.Y, -vs.Y / 2 + 40, vs.Y / 2 - 40)
			dragTo = UDim2.new(startPos.X.Scale, math.round(x), startPos.Y.Scale, math.round(y))
		end
	end))

	-- show / hide key
	self:_connect(UserInputService.InputBegan:Connect(function(input, gp)
		if isTyping() or Library._listening then return end
		if self.ToggleKey and input.KeyCode == self.ToggleKey then self:Toggle() end
	end))

	-- floating open/close button: "Auto" (default: phones/tablets only), true (always), or false (never)
	local wantButton = opts.ToggleButton
	if wantButton == nil or wantButton == "Auto" or wantButton == "Mobile" then wantButton = IS_TOUCH end
	if wantButton then self:_buildToggleButton(opts.ToggleButtonText or "MENU") end

	table.insert(Library.Windows, self)
	self:SetVisible(true)
	if opts.ShowHint ~= false then
		if wantButton and (IS_TOUCH or not self.ToggleKey) then
			Library:Notify(("Tap [ %s ] to show or hide GUI"):format(opts.ToggleButtonText or "MENU"), 6)
		else
			Library:Notify(("Press [ %s ] to hide GUI"):format(self.ToggleKey.Name), 6)
		end
	end
	return self
end

-- Floating NieR-style tile that opens/closes the window. Tap or click it; drag it to move it.
function Window:_buildToggleButton(text)
	local SIZE = IS_TOUCH and 66 or 60
	local box = create("Frame", {
		Name = "ToggleButton", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0), Size = UDim2.fromOffset(SIZE, SIZE), ZIndex = 20, Parent = self.Gui,
	})
	create("Frame", {
		Name = "Shadow", BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.78, BorderSizePixel = 0,
		Position = UDim2.fromOffset(4, 4), Size = UDim2.fromScale(1, 1), ZIndex = 1, Parent = box,
	})
	local btn = create("TextButton", {
		AutoButtonColor = false, Text = "", BackgroundColor3 = Theme.Backdrop, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ClipsDescendants = true, ZIndex = 2, Parent = box,
	})
	local outerStroke = create("UIStroke", { Color = Theme.Dark, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = btn })
	local fill = create("Frame", { BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, Size = UDim2.new(0, 0, 1, 0), Parent = btn })
	create("Frame", { BackgroundColor3 = Theme.Header, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 5), ZIndex = 2, Parent = btn })
	local innerBorder = create("Frame", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(4, 9), Size = UDim2.new(1, -8, 1, -13), ZIndex = 2, Parent = btn,
	})
	local innerStroke = create("UIStroke", { Color = Theme.Line, Thickness = 1, Parent = innerBorder })

	local ring = create("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, -3),
		Size = UDim2.fromOffset(20, 20), Rotation = 45, ZIndex = 3, Parent = btn,
	})
	local ringStroke = create("UIStroke", { Color = Theme.Dark, Thickness = 1.5, Parent = ring })
	local core = create("Frame", {
		BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -3), Size = UDim2.fromOffset(0, 0), Rotation = 45, ZIndex = 4, Parent = btn,
	})
	local label = create("TextLabel", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -6),
		Size = UDim2.new(1, 0, 0, 12), FontFace = Theme.FontBold, TextSize = 10, TextColor3 = Theme.Text,
		Text = string.upper(text), ZIndex = 3, Parent = btn,
	})
	-- the ring turns slowly, like a waiting cursor
	TweenService:Create(ring, TweenInfo.new(8, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 405 }):Play()

	bindHover(btn, fill, function(on)
		local c = on and Theme.TextLight or Theme.Dark
		tween(ringStroke, 0.16, { Color = c })
		tween(core, 0.16, { BackgroundColor3 = c })
		tween(label, 0.16, { TextColor3 = on and Theme.TextLight or Theme.Text })
		tween(innerStroke, 0.16, { Color = on and Theme.Item or Theme.Line })
	end)

	-- filled diamond = window open, empty ring = window hidden
	function self._updateToggleButton(open)
		tween(core, 0.25, { Size = open and UDim2.fromOffset(10, 10) or UDim2.fromOffset(0, 0) }, Enum.EasingStyle.Back)
		tween(outerStroke, 0.25, { Color = open and Theme.Dark or Theme.Header })
	end

	-- tap toggles; dragging (past 8px) moves it instead
	local pressing, moved, pressStart, boxStart = false, false, nil, nil
	btn.InputBegan:Connect(function(input)
		if not isPress(input) then return end
		pressing, moved = true, false
		pressStart, boxStart = input.Position, box.Position
	end)
	self:_connect(UserInputService.InputChanged:Connect(function(input)
		if not pressing or not isMove(input) then return end
		local d = input.Position - pressStart
		if not moved and d.Magnitude < 8 then return end
		moved = true
		local vs, s = self.Gui.AbsoluteSize, box.AbsoluteSize
		local x = math.clamp(boxStart.X.Offset + d.X, 0, math.max(0, vs.X - s.X))
		local y = math.clamp(boxStart.Y.Offset + d.Y, -vs.Y / 2 + s.Y / 2, vs.Y / 2 - s.Y / 2)
		box.Position = UDim2.new(0, x, 0.5, y)
	end))
	self:_connect(UserInputService.InputEnded:Connect(function(input)
		if not pressing or not isPress(input) then return end
		pressing = false
		if not moved then
			flash(btn)
			self:Toggle()
		end
	end))

	self.ToggleButton = box
end

function Window:SetToggleButtonVisible(on)
	if self.ToggleButton then self.ToggleButton.Visible = on and true or false end
end

-- Open: a line stretches across, then the panel unfolds vertically. Close reverses it.
function Window:SetVisible(visible)
	if self.Visible == visible then return end
	self.Visible = visible
	if not visible then hideTip() end
	if not visible and self._hideSuggest then self._hideSuggest() end
	if self._updateToggleButton then self._updateToggleButton(visible) end
	self._animToken += 1
	local token = self._animToken
	local W, H = self.Size.X, self.Size.Y
	local frames = { self.Main, self.Shadow }
	local function sizeAll(size, t, style, dir)
		local last
		for _, f in ipairs(frames) do last = tween(f, t, { Size = size }, style, dir) end
		return last
	end

	task.spawn(function()
		if visible then
			Sounds:Play("Open")
			-- opened again while it was still closing: carry on from the size it has now
			local folding = self.Holder.Visible and self.Main.Size.X.Offset >= W - 1
			if not self.Holder.Visible then
				for _, f in ipairs(frames) do f.Size = UDim2.fromOffset(0, 2) end
				self.Scan.BackgroundTransparency = 0
			end
			self.Holder.Visible = true
			if not folding then
				sizeAll(UDim2.fromOffset(W, 2), 0.18, Enum.EasingStyle.Quad).Completed:Wait()
				if token ~= self._animToken then return end
			end
			sizeAll(UDim2.fromOffset(W, H), 0.38, Enum.EasingStyle.Quint)
			tween(self.Scan, 0.35, { BackgroundTransparency = 1 })
			for _, b in ipairs(self.Brackets or {}) do tween(b, 0.3, { BackgroundTransparency = 0 }) end
			-- a short NieR glitch: thin bars flicker across the panel as it settles
			task.delay(0.12, function()
				if token ~= self._animToken or not self.Main.Parent then return end
				local bars = {}
				for i = 1, 5 do
					bars[i] = create("Frame", {
						BackgroundColor3 = i % 2 == 0 and Theme.TextLight or Theme.Dark, BackgroundTransparency = 0.35,
						BorderSizePixel = 0, Size = UDim2.fromOffset(math.random(40, math.floor(W * 0.6)), math.random(1, 3)),
						Position = UDim2.fromOffset(math.random(0, W), math.random(0, H)), ZIndex = 49, Parent = self.Main,
					})
				end
				for _ = 1, 6 do
					for _, bar in ipairs(bars) do
						bar.Position = UDim2.fromOffset(math.random(-40, W - 40), math.random(0, H))
						bar.Visible = math.random() > 0.3
					end
					task.wait(0.04)
				end
				for _, bar in ipairs(bars) do bar:Destroy() end
			end)
		else
			Sounds:Play("Close")
			for _, b in ipairs(self.Brackets or {}) do tween(b, 0.12, { BackgroundTransparency = 1 }) end
			tween(self.Scan, 0.15, { BackgroundTransparency = 0 })
			sizeAll(UDim2.fromOffset(W, 2), 0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.In).Completed:Wait()
			if token ~= self._animToken then return end
			sizeAll(UDim2.fromOffset(0, 2), 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In).Completed:Wait()
			if token ~= self._animToken then return end
			self.Holder.Visible = false
		end
	end)
end

-- Shows only the options matching `query` (name or description, any case) in every
-- tab. Sections stay when one of their options matches. "" shows everything again.
function searchText(item)
	local parts = {}
	if item:IsA("TextLabel") then table.insert(parts, item.Text) end
	if Library._desc[item] then table.insert(parts, Library._desc[item]) end
	for _, d in ipairs(item:GetDescendants()) do
		if d:IsA("TextLabel") and (d.Name == "Label" or item.Name == "Section") then
			table.insert(parts, d.Text)
		elseif d:IsA("TextButton") and Library._desc[d] then
			table.insert(parts, Library._desc[d])
		end
		if Library._desc[d] then table.insert(parts, Library._desc[d]) end
	end
	return string.lower(table.concat(parts, " "))
end

function Window:Search(query)
	query = string.lower(tostring(query or "")):gsub("^%s+", ""):gsub("%s+$", "")
	local searching = query ~= ""
	-- remember what the script itself had hidden, so clearing the box doesn't unhide it
	if searching and not self._searchSaved then
		self._searchSaved = {}
		for _, tab in ipairs(self.Tabs) do
			for _, item in ipairs(tab.Page:GetChildren()) do
				if item:IsA("GuiObject") and item ~= tab.TitleLabel then self._searchSaved[item] = item.Visible end
			end
		end
	end
	local firstHit
	for _, tab in ipairs(self.Tabs) do
		local hits = 0
		local items = {}
		for _, item in ipairs(tab.Page:GetChildren()) do
			if item:IsA("GuiObject") and item ~= tab.TitleLabel then table.insert(items, item) end
		end
		table.sort(items, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
		local section, sectionHit = nil, false
		local function closeSection()
			if section then section.Visible = sectionHit end
		end
		for _, item in ipairs(items) do
			local saved = self._searchSaved and self._searchSaved[item]
			if not searching then
				if saved ~= nil then item.Visible = saved end
			elseif item.Name == "Section" then
				closeSection()
				section, sectionHit = item, false
				-- a matching section name shows its whole section
				if searchText(item):find(query, 1, true) then sectionHit = "all" end
			else
				local match = saved ~= false and (sectionHit == "all" or searchText(item):find(query, 1, true) ~= nil)
				item.Visible = match
				if match then
					hits += 1
					if sectionHit ~= "all" then sectionHit = true end
				end
			end
		end
		if searching then closeSection() end
		if tab.Button then -- tabs with no match fade out while searching
			if tab._searchBase == nil then tab._searchBase = tab.Button.BackgroundTransparency end
			tab.Button.BackgroundTransparency = (searching and hits == 0) and 0.6 or tab._searchBase
			if not searching then tab._searchBase = nil end
		end
		if hits > 0 and not firstHit then firstHit = tab end
		tab.SearchHits = hits
	end
	if not searching then
		self._searchSaved = nil
	elseif firstHit and (not self.ActiveTab or (self.ActiveTab.SearchHits or 0) == 0) then
		self:SelectTab(firstHit, true)
	end
end

function Window:Toggle() self:SetVisible(not self.Visible) end
function Window:SetToggleKey(key)
	self.ToggleKey = key
	if self.FreeShiftLock then
		restoreShiftLockKeys()
		pcall(freeShiftLockKey, key)
	end
end
function Window:SetTitle(text) self.Title = text; self.TitleLabel.Text = text end
function Window:Notify(...) return Library:Notify(...) end

function Window:AddTab(name)
	name = tostring(name or ("Tab " .. (#self.Tabs + 1)))
	local window = self
	local tab = setmetatable({ Window = self, Name = name, _order = 0 }, Tab)

	local btn = create("TextButton", {
		Name = "Tab_" .. name, AutoButtonColor = false, Text = "", BackgroundColor3 = Theme.Item,
		BorderSizePixel = 0, Size = UDim2.new(1, -22, 0, 36), LayoutOrder = #self.Tabs + 1, Parent = self.Sidebar,
	})
	shade(btn, 0.05)
	local fill = create("Frame", { BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, Size = UDim2.new(0, 0, 1, 0), Parent = btn })
	local sq = makeSquare(btn)
	local lbl = makeLabel(btn, string.upper(name), 38, 8)
	local lineTop = create("Frame", { BackgroundColor3 = Theme.Dark, BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, -5), Size = UDim2.new(1, 0, 0, 2), Parent = btn })
	local lineBottom = create("Frame", { BackgroundColor3 = Theme.Dark, BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 0, 1, 3), Size = UDim2.new(1, 0, 0, 2), Parent = btn })

	local page = create("ScrollingFrame", {
		Name = "Page_" .. name, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
		ScrollBarImageColor3 = Theme.Dark, ScrollingDirection = Enum.ScrollingDirection.Y,
		VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar, Visible = false, Parent = self.Content,
	})
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 7), Parent = page })
	create("UIPadding", {
		PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 12),
		PaddingLeft = UDim.new(0, 22), PaddingRight = UDim.new(0, 14), Parent = page,
	})
	tab.TitleLabel = create("TextLabel", {
		Name = "Title", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 50), FontFace = Theme.Font,
		TextSize = 30, TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left,
		Text = string.upper(name), LayoutOrder = 0, Parent = page,
	})
	-- NieR's faint second copy of a title, down and to the right
	local ghost = create("TextLabel", {
		Name = "Ghost", BackgroundTransparency = 1, Position = UDim2.fromOffset(4, 4), Size = UDim2.fromScale(1, 1), FontFace = Theme.Font,
		TextSize = 30, TextColor3 = Theme.Text, TextTransparency = 0.82, TextXAlignment = Enum.TextXAlignment.Left,
		Text = tab.TitleLabel.Text, Parent = tab.TitleLabel,
	})
	for _, prop in ipairs({ "Text", "MaxVisibleGraphemes" }) do
		tab.TitleLabel:GetPropertyChangedSignal(prop):Connect(function() ghost[prop] = tab.TitleLabel[prop] end)
	end
	create("Frame", {
		BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -4), Size = UDim2.fromOffset(6, 6), Parent = tab.TitleLabel,
	})
	create("Frame", {
		BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.5, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 10, 1, -6), Size = UDim2.new(1, -10, 0, 1), Parent = tab.TitleLabel,
	})
	tab.Page, tab.Button = page, btn

	local hover = bindHover(btn, fill, function(on) paint(on, { lbl }, { sq }) end, function()
		return window.ActiveTab == tab
	end)

	function tab:_setSelected(sel, instant)
		local t = instant and 0 or 0.2
		tween(btn, t, { Size = sel and UDim2.new(1, 0, 0, 36) or UDim2.new(1, -22, 0, 36) })
		tween(lineTop, t, { BackgroundTransparency = sel and 0 or 1 })
		tween(lineBottom, t, { BackgroundTransparency = sel and 0 or 1 })
		if sel then
			hover.Apply(true)
		elseif not hover.Hovered then
			hover.Apply(false)
		end
	end

	btn.MouseButton1Click:Connect(function()
		if tab.Locked then
			Sounds:Play("Close")
			if tab.LockedReason and tab.LockedReason ~= "" then
				Library:Notify({ Title = "Locked", Text = tab.LockedReason, Duration = 4 })
			end
			return
		end
		window:SelectTab(tab)
	end)

	table.insert(self.Tabs, tab)
	if #self.Tabs == 1 then self:SelectTab(tab, true) end
	return tab
end

-- The rows of a page that are in view print in (see coverRows).
local function revealRows(page)
	local items = {}
	for _, child in ipairs(page:GetChildren()) do
		if child:IsA("GuiObject") and child.Visible and (child.Name == "Row" or child.Name == "Section" or child.Name == "Dropdown") then
			table.insert(items, child)
		end
	end
	table.sort(items, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
	local rows, y = {}, 59 -- below the page title
	for _, item in ipairs(items) do
		y += item.Size.Y.Offset + 7
		if y > page.CanvasPosition.Y then table.insert(rows, item) end
	end
	coverRows(rows, 0.025)
end

function Window:SelectTab(tab, silent)
	if self.ActiveTab == tab or (tab and tab.Locked) then return end
	local prev = self.ActiveTab
	self.ActiveTab = tab
	if prev then
		prev:_setSelected(false)
		prev.Page.Visible = false
	end
	tab:_setSelected(true, silent)
	tab.Page.Visible = true
	tab.Page.Position = UDim2.fromOffset(14, 0)
	tween(tab.Page, 0.35, { Position = UDim2.fromOffset(0, 0) })
	typewrite(tab.TitleLabel, 0.03)
	if not silent then
		Sounds:Play("Tab")
		revealRows(tab.Page)
	end
end

function Window:Destroy()
	for _, c in ipairs(self._connections) do c:Disconnect() end
	self._connections = {}
	if self.Gui then self.Gui:Destroy() end
	if self.ModuleList then self.ModuleList:Destroy() end
	local idx = table.find(Library.Windows, self)
	if idx then table.remove(Library.Windows, idx) end
end

-- Runs fn when the UI is unloaded (Unload button, Library:Destroy, or the script being run again).
-- Use it to stop loops, disconnect events and turn features off.
function Library:OnUnload(fn)
	table.insert(self._unloadCallbacks, fn)
end

function Library:Destroy()
	if self.Unloaded then return end
	-- save the latest changes first, then stop saving (unload switches features off)
	if self.AutoSave and self.AutoSave.Ready and self.AutoSave.Enabled then pcall(self.SaveNow, self) end
	if self.AutoSave then self.AutoSave.Ready = false end
	self.Unloaded = true
	for _, fn in ipairs(self._unloadCallbacks) do
		local ok, err = pcall(fn)
		if not ok then warn("[IvoryUI] unload callback error: " .. tostring(err)) end
	end
	local okEnv, env = pcall(function() return getgenv and getgenv() end)
	if okEnv and type(env) == "table" and rawget(env, "__IvoryUI") == self then env.__IvoryUI = nil end
	for i = #self.Windows, 1, -1 do self.Windows[i]:Destroy() end
	for i = #self.ModuleLists, 1, -1 do self.ModuleLists[i]:Destroy() end
	restoreShiftLockKeys()
	if self._loading then self._loading.Close() end
	if self._notifyGui then self._notifyGui:Destroy() end
	notifyHolder = nil
	hideTip()
	if self._tipGui then self._tipGui:Destroy() end
end

--------------------------------------------------------------------------------
-- Configs (executor only): save / load every element that has a Flag
--------------------------------------------------------------------------------
Library.ConfigFolder = "IvoryUI/configs"

local function configPath(name)
	return ("%s/%s.json"):format(Library.ConfigFolder, name)
end

local function cleanName(name)
	return (tostring(name or ""):gsub("[^%w%-_ ]", ""))
end

function Library:CanSaveConfigs()
	return fs.writefile ~= nil and fs.readfile ~= nil
end

function Library:SaveConfig(name)
	if not self:CanSaveConfigs() then return false, "This executor can't write files" end
	name = cleanName(name)
	if name == "" then return false, "Enter a config name first" end
	ensureFolder(self.ConfigFolder)
	local data = {}
	for flag, opt in pairs(self.Options) do
		local ok, v = pcall(opt.Object.Get, opt.Object)
		if ok then
			if opt.Type == "Keybind" then v = v and v.Name or false end
			data[flag] = { Type = opt.Type, Value = v }
		end
	end
	fs.writefile(configPath(name), HttpService:JSONEncode(data))
	return true, name
end

function Library:LoadConfig(name)
	if not self:CanSaveConfigs() then return false, "This executor can't read files" end
	name = cleanName(name)
	local path = configPath(name)
	if name == "" or (fs.isfile and not fs.isfile(path)) then return false, "Config not found: " .. name end
	local ok, data = pcall(function() return HttpService:JSONDecode(fs.readfile(path)) end)
	if not ok or type(data) ~= "table" then return false, "Config is unreadable: " .. name end
	for flag, entry in pairs(data) do
		local opt = self.Options[flag]
		if opt and type(entry) == "table" then
			local v = entry.Value
			if opt.Type == "Keybind" then
				local found, key = pcall(function() return Enum.KeyCode[v] end)
				v = (type(v) == "string" and found) and key or nil
			end
			local skip = v == nil and (opt.Type == "Toggle" or opt.Type == "Slider" or opt.Type == "Textbox")
			if not skip then pcall(opt.Object.Set, opt.Object, v) end
		end
	end
	return true, name
end

function Library:DeleteConfig(name)
	name = cleanName(name)
	if not fs.delfile or name == "" then return false, "Can't delete files here" end
	local ok = pcall(fs.delfile, configPath(name))
	if ok and self:GetAutoload() == name then self:SetAutoload(nil) end
	return ok, ok and name or ("Couldn't delete " .. name)
end

function Library:ListConfigs()
	local out = {}
	if not fs.listfiles then return out end
	pcall(ensureFolder, self.ConfigFolder)
	local ok, files = pcall(fs.listfiles, self.ConfigFolder)
	if not ok or type(files) ~= "table" then return out end
	for _, f in ipairs(files) do
		local n = f:gsub("\\", "/"):match("([^/]+)%.json$")
		if n then table.insert(out, n) end
	end
	table.sort(out)
	return out
end

local function autoloadPath() return Library.ConfigFolder .. "/autoload.txt" end

function Library:GetAutoload()
	if not (fs.readfile and fs.isfile) then return nil end
	local ok, exists = pcall(fs.isfile, autoloadPath())
	if not (ok and exists) then return nil end
	local name = cleanName(fs.readfile(autoloadPath()))
	return name ~= "" and name or nil
end

function Library:SetAutoload(name)
	if not self:CanSaveConfigs() then return false end
	ensureFolder(self.ConfigFolder)
	fs.writefile(autoloadPath(), name and cleanName(name) or "")
	return true
end

--------------------------------------------------------------------------------
-- Auto save: every change to a flagged element saves itself (1 s after the last
-- change) and is loaded again next time. It saves into the autoload config if one is
-- set, otherwise into "autosave". Saving only starts after the start-up load, so the
-- default values the UI is built with never overwrite your saved settings.
--------------------------------------------------------------------------------
Library.AutoSave = { Enabled = true, Name = "autosave", Ready = false, Delay = 1 }

function Library:AutoSaveTarget()
	return self:GetAutoload() or self.AutoSave.Name
end

function Library:SaveNow()
	if not (self.AutoSave.Ready and self:CanSaveConfigs()) then return false end
	self._saveToken = (self._saveToken or 0) + 1
	return self:SaveConfig(self:AutoSaveTarget())
end

function Library._flagChanged()
	local auto = Library.AutoSave
	if not (auto.Ready and auto.Enabled) or Library.Unloaded then return end
	Library._saveToken = (Library._saveToken or 0) + 1
	local token = Library._saveToken
	task.delay(auto.Delay, function()
		if token == Library._saveToken and auto.Ready and auto.Enabled and not Library.Unloaded then
			pcall(Library.SaveNow, Library)
		end
	end)
end

-- Start-up: load the autoload config, or else the auto save, then start saving.
function Library:LoadSavedSettings()
	if not self:CanSaveConfigs() then return nil end
	local name = self:GetAutoload()
	if not name and self.AutoSave.Enabled then
		local path = configPath(self.AutoSave.Name)
		local ok, exists = pcall(function() return not fs.isfile or fs.isfile(path) end)
		if ok and exists then name = self.AutoSave.Name end
	end
	local ok, msg = false, nil
	if name then ok, msg = self:LoadConfig(name) end
	-- let the loaded values' callbacks settle before saving starts
	task.delay(0.5, function() self.AutoSave.Ready = true end)
	return name, ok, msg
end

--------------------------------------------------------------------------------
-- Character image: a picture in a NieR-style panel in the bottom-right corner -
-- dark title bar with a square marker, beige frame, corner brackets, offset shadow,
-- footer ticks - with a line-unfold intro, bottom fade, pulsing outline, a gentle
-- float and snowfall.
--   local img = Library:CreateCharacterImage({ Image = "rbxassetid://123", Size = 260, Title = "UNIT DATA" })
--   img:SetImage(idOrFile)  img:SetTitle(text)  img:SetSize(px)  img:SetOpacity(0-1)
--   img:SetFade(0-0.8)  img:SetGlow(on)  img:SetFloat(on)  img:SetSnow(on)
--   img:SetSnowAmount(n)  img:SetSnowSpeed(x)  img:SetHideWithMenu(on)
--   img:SetVisible(on)  img:PlayIntro()  img:Destroy()
-- Image accepts "rbxassetid://123", a plain number, or a workspace file path (executor:
-- loaded with getcustomasset). Decal ids work too (shown through rbxthumb).
--------------------------------------------------------------------------------
Library.CharacterImageDefaults = {
	Enabled = true, Image = "rbxassetid://116351615466326", Title = "UNIT DATA", Size = 260, Opacity = 1,
	Fade = 0.35, Glow = true, Float = true, Snow = true, SnowAmount = 60, SnowSpeed = 1, HideWithMenu = false,
}

do
	local RunService = game:GetService("RunService")
	local CharacterImage = {}
	CharacterImage.__index = CharacterImage

	local HEADER, PAD, FOOTER, MARGIN, SHADOW = 26, 7, 16, 14, 5
	local POS_FILE = "IvoryUI/character_position.json"

	-- where the panel sits: its distance (pixels) from the screen's right and bottom
	-- edges, so it stays in the same corner area on any screen size
	local function loadPos()
		if not (fs.readfile and fs.isfile) then return nil end
		local ok, pos = pcall(function()
			if not fs.isfile(POS_FILE) then return nil end
			return HttpService:JSONDecode(fs.readfile(POS_FILE))
		end)
		if ok and type(pos) == "table" and tonumber(pos.Right) and tonumber(pos.Bottom) then
			return { Right = tonumber(pos.Right), Bottom = tonumber(pos.Bottom) }
		end
	end
	local function savePos(pos)
		if not fs.writefile then return end
		pcall(function()
			ensureFolder("IvoryUI")
			fs.writefile(POS_FILE, HttpService:JSONEncode(pos))
		end)
	end

	local function resolveImage(src)
		src = tostring(src or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if src == "" then return "" end
		if src:match("^%d+$") then return "rbxassetid://" .. src end
		if src:match("^rbxasset") or src:match("^rbxthumb") or src:match("^https?://") then return src end
		if fs.getcustomasset and fs.isfile and select(2, pcall(fs.isfile, src)) == true then
			local ok, asset = pcall(fs.getcustomasset, src)
			if ok then return asset end
		end
		return src
	end

	-- an L-shaped corner bracket (two thin bars) at one corner of `parent`
	local function bracket(parent, ax, ay, color)
		local len, th = 14, 2
		local pos = UDim2.fromScale(ax, ay)
		local anchor = Vector2.new(ax, ay)
		create("Frame", { BackgroundColor3 = color, BorderSizePixel = 0, AnchorPoint = anchor, Position = pos,
			Size = UDim2.fromOffset(len, th), ZIndex = 6, Parent = parent })
		create("Frame", { BackgroundColor3 = color, BorderSizePixel = 0, AnchorPoint = anchor, Position = pos,
			Size = UDim2.fromOffset(th, len), ZIndex = 6, Parent = parent })
	end

	function Library:CreateCharacterImage(opts)
		opts = opts or {}
		local self = setmetatable({
			Size = opts.Size or 260, Opacity = opts.Opacity or 1, Fade = opts.Fade or 0.35,
			Title = opts.Title or "UNIT DATA",
			Glow = opts.Glow ~= false, Float = opts.Float ~= false, Snow = opts.Snow ~= false,
			SnowAmount = opts.SnowAmount or 60, SnowSpeed = opts.SnowSpeed or 1,
			HideWithMenu = opts.HideWithMenu == true, Visible = true, Flakes = {},
			ShowAlpha = 1, Unfold = 1, Destroyed = false,
			Pos = opts.Position or loadPos() or { Right = MARGIN, Bottom = MARGIN }, Locked = opts.Locked == true,
		}, CharacterImage)

		self.Gui = create("ScreenGui", {
			Name = "IvoryUI_Character", ResetOnSpawn = false, IgnoreGuiInset = true,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = -1,
		})
		mountGui(self.Gui)
		self.SnowLayer = create("Frame", {
			Name = "Snow", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 1, Parent = self.Gui,
		})

		-- Root fades everything at once (opacity, hide-with-menu, intro)
		self.Root = create("CanvasGroup", {
			Name = "CharacterPanel", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1),
			ZIndex = 2, Parent = self.Gui,
		})
		self.Scale = create("UIScale", { Parent = self.Root })
		-- NieR offset shadow
		self.Shadow = create("Frame", {
			Name = "Shadow", BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.6, BorderSizePixel = 0,
			Position = UDim2.fromOffset(SHADOW, SHADOW), Size = UDim2.new(1, -SHADOW, 1, -SHADOW), ZIndex = 1,
			Parent = self.Root,
		})
		-- the panel unfolds from its title bar downwards (Clip height grows)
		self.Clip = create("Frame", {
			Name = "Clip", BackgroundTransparency = 1, ClipsDescendants = true, Size = UDim2.new(1, -SHADOW, 1, -SHADOW),
			ZIndex = 2, Parent = self.Root,
		})
		self.Panel = create("Frame", {
			Name = "Panel", BackgroundColor3 = Theme.Backdrop, BorderSizePixel = 0, ZIndex = 2, Parent = self.Clip,
			Active = true, -- clicks on the panel don't reach the game (dragging won't turn the camera)
		})
		self.Outline = create("UIStroke", { Color = Theme.TextLight, Thickness = 2, Transparency = 1, Parent = self.Panel })

		-- title bar: square marker + title
		local header = create("Frame", {
			Name = "Header", BackgroundColor3 = Theme.Header, BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, HEADER), ZIndex = 3, Parent = self.Panel,
		})
		create("Frame", {
			BackgroundColor3 = Theme.TextLight, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 9, 0.5, 0), Size = UDim2.fromOffset(8, 8), ZIndex = 4, Parent = header,
		})
		self.TitleLabel = create("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.fromOffset(25, 0), Size = UDim2.new(1, -60, 1, 0),
			FontFace = Theme.FontBold, TextSize = 14, TextColor3 = Theme.TextLight, TextXAlignment = Enum.TextXAlignment.Left,
			Text = self.Title, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 4, Parent = header,
		})
		-- three small squares on the right of the title bar
		for i = 0, 2 do
			create("Frame", {
				BackgroundColor3 = Theme.TextLight, BackgroundTransparency = 0.35 + i * 0.2, BorderSizePixel = 0,
				AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -9 - i * 8, 0.5, 0),
				Size = UDim2.fromOffset(4, 4), ZIndex = 4, Parent = header,
			})
		end

		-- picture well: lighter panel, thin line, corner brackets
		self.Well = create("Frame", {
			Name = "Well", BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, ClipsDescendants = true,
			Position = UDim2.fromOffset(PAD, HEADER + PAD), ZIndex = 3, Parent = self.Panel,
		})
		create("UIStroke", { Color = Theme.Line, Thickness = 1, Parent = self.Well })
		self.Picture = create("ImageLabel", {
			Name = "Picture", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
			ScaleType = Enum.ScaleType.Crop, ZIndex = 4, Parent = self.Well,
		})
		self.Gradient = create("UIGradient", { Rotation = 90, Parent = self.Picture })
		-- faint NieR scan lines over the picture
		for i = 1, 24 do
			create("Frame", {
				BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.93, BorderSizePixel = 0,
				Position = UDim2.fromScale(0, i / 25), Size = UDim2.new(1, 0, 0, 1), ZIndex = 5, Parent = self.Well,
			})
		end
		for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
			bracket(self.Well, c[1], c[2], Theme.Dark)
		end

		-- footer: thin rule with end ticks + image id
		local footer = create("Frame", {
			Name = "Footer", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, PAD, 1, -2), Size = UDim2.new(1, -PAD * 2, 0, FOOTER - 2), ZIndex = 3, Parent = self.Panel,
		})
		create("Frame", {
			BackgroundColor3 = Theme.Line, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5), Size = UDim2.new(1, 0, 0, 1), ZIndex = 3, Parent = footer,
		})
		for _, x in ipairs({ 0, 1 }) do
			create("Frame", {
				BackgroundColor3 = Theme.Dark, BorderSizePixel = 0, AnchorPoint = Vector2.new(x, 0.5),
				Position = UDim2.fromScale(x, 0.5), Size = UDim2.fromOffset(5, 5), ZIndex = 4, Parent = footer,
			})
		end
		self.IdLabel = create("TextLabel", {
			BackgroundColor3 = Theme.Backdrop, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0), AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 12),
			FontFace = Theme.Font, TextSize = 10, TextColor3 = Theme.Text, Text = "", ZIndex = 4, Parent = footer,
		}, { create("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }) })

		-- phones: keep the panel to under half the screen height
		local function fit()
			local gui = self.Gui
			if not gui then return end
			local h = gui.AbsoluteSize.Y
			if h > 0 then self.Scale.Scale = math.clamp(h * 0.45 / self:_height(), 0.35, 1) end
		end
		self._fit = fit
		self.FitConn = self.Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)

		self:SetImage(opts.Image or "")
		self:_applyLook()
		self:SetSnowAmount(self.SnowAmount)

		local t = 0
		self.Loop = RunService.RenderStepped:Connect(function(dt)
			if self.Destroyed then return end
			t += dt
			local menuOpen = true
			if self.HideWithMenu then
				menuOpen = false
				for _, w in ipairs(Library.Windows or {}) do
					if w.Visible then menuOpen = true break end
				end
			end
			local want = (self.Visible and menuOpen) and 1 or 0
			self.ShowAlpha += (want - self.ShowAlpha) * math.min(1, dt * 8)
			self.Root.GroupTransparency = 1 - self.Opacity * self.ShowAlpha * math.min(1, self.Unfold * 1.5)
			self.Root.Visible = self.ShowAlpha > 0.01
			-- unfold from the title bar
			local full = self:_height()
			self.Clip.Size = UDim2.new(1, -SHADOW, 0, HEADER + (full - HEADER) * self.Unfold)
			self.Shadow.Size = UDim2.new(1, -SHADOW, 0, HEADER + (full - HEADER) * self.Unfold)
			-- the float pauses while dragging so the panel stays under the finger
			local bob = (self.Float and not self.Dragging) and math.sin(t * 1.6) * 5 or 0
			self.Root.Position = UDim2.new(1, -self.Pos.Right, 1, -self.Pos.Bottom + bob)
			-- pulsing light outline
			if self.Dragging then
				self.Outline.Transparency = 0
			else
				self.Outline.Transparency = self.Glow and (0.45 + math.sin(t * 2.2) * 0.25) or 1
			end
			-- snow: small square flakes fall and drift, wrapping back to the top
			self.SnowLayer.Visible = self.Snow and self.Visible and self.ShowAlpha > 0.5
			if self.SnowLayer.Visible then
				local size = self.Gui.AbsoluteSize
				for _, f in ipairs(self.Flakes) do
					f.Y += f.Speed * self.SnowSpeed * dt
					f.X += math.sin(t * f.Sway + f.Phase) * 12 * dt
					if f.Y > size.Y + 10 then
						f.Y, f.X = -10, math.random() * size.X
					end
					f.Frame.Position = UDim2.fromOffset(f.X, f.Y)
					f.Frame.Rotation = (t * f.Spin) % 360
				end
			end
		end)

		-- drag the panel anywhere (mouse or touch); the spot is saved to a file
		self.DragConns = {}
		local dragInput, startMouse, startPos
		table.insert(self.DragConns, self.Panel.InputBegan:Connect(function(input)
			if not isPress(input) or self.Locked then return end
			self.Dragging = true
			dragInput = input.UserInputType == Enum.UserInputType.Touch and input or nil
			startMouse = Vector2.new(input.Position.X, input.Position.Y)
			startPos = { Right = self.Pos.Right, Bottom = self.Pos.Bottom }
			self.Outline.Transparency = 0
		end))
		table.insert(self.DragConns, UserInputService.InputChanged:Connect(function(input)
			if not self.Dragging or not isMove(input) then return end
			if dragInput and input ~= dragInput then return end -- another finger
			local delta = Vector2.new(input.Position.X, input.Position.Y) - startMouse
			self.Pos = { Right = startPos.Right - delta.X, Bottom = startPos.Bottom - delta.Y }
			self:_clamp()
		end))
		table.insert(self.DragConns, UserInputService.InputEnded:Connect(function(input)
			if not self.Dragging then return end
			if not (isPress(input) and (not dragInput or input == dragInput)) then return end
			self.Dragging = false
			self:_clamp()
			savePos(self.Pos)
		end))
		-- keep it on screen when the screen size changes
		table.insert(self.DragConns, self.Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			self:_clamp()
		end))

		table.insert(Library._unloadCallbacks, function() self:Destroy() end)
		if opts.Intro ~= false then self:PlayIntro() end
		task.defer(function() self:_clamp() end)
		return self
	end

	function CharacterImage:_clamp()
		if self.Destroyed then return end
		local screen = self.Gui.AbsoluteSize
		local size = self.Root.AbsoluteSize
		if screen.X <= 0 or size.X <= 0 then return end
		self.Pos = {
			Right = math.clamp(self.Pos.Right, 0, math.max(0, screen.X - size.X)),
			Bottom = math.clamp(self.Pos.Bottom, 0, math.max(0, screen.Y - size.Y)),
		}
	end

	function CharacterImage:ResetPosition()
		self.Pos = { Right = MARGIN, Bottom = MARGIN }
		savePos(self.Pos)
	end

	function CharacterImage:SetLocked(on) self.Locked = on and true or false end

	function CharacterImage:_height()
		return HEADER + PAD + self.Size + PAD + FOOTER
	end

	function CharacterImage:_applyLook()
		if self.Destroyed then return end
		local fade = math.clamp(self.Fade, 0, 0.95)
		if fade <= 0 then
			self.Gradient.Transparency = NumberSequence.new(0)
		else
			self.Gradient.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(math.max(0.001, 1 - fade - 0.001), 0),
				NumberSequenceKeypoint.new(1, 1),
			})
		end
		local w, h = self.Size + PAD * 2, self:_height()
		self.Root.Size = UDim2.fromOffset(w + SHADOW, h + SHADOW)
		self.Panel.Size = UDim2.fromOffset(w, h)
		self.Well.Size = UDim2.fromOffset(self.Size, self.Size)
		self.TitleLabel.Text = string.upper(self.Title)
		if self._fit then self._fit() end
	end

	function CharacterImage:SetImage(src)
		if self.Destroyed then return end
		self.Source = src
		self._imageToken = (self._imageToken or 0) + 1
		local token = self._imageToken
		local function show(content)
			if not self.Destroyed then self.Picture.Image = content end
		end
		local id = resolveImage(src)
		show(id)
		local num = id:match("^rbxassetid://(%d+)$") or id:match("^https?://www%.roblox%.com/asset/%?id=(%d+)$")
		self.IdLabel.Text = num and ("// " .. num) or "// LOCAL"
		if not num then return end
		-- Decal ids show nothing as rbxassetid; fall back to the thumbnail service
		task.spawn(function()
			pcall(function() game:GetService("ContentProvider"):PreloadAsync({ self.Picture }) end)
			local waited = 0
			while waited < 4 and not self.Destroyed and not self.Picture.IsLoaded do
				waited += task.wait(0.25)
			end
			if token ~= self._imageToken or self.Destroyed or self.Picture.IsLoaded then return end
			show(("rbxthumb://type=Asset&id=%s&w=420&h=420"):format(num))
		end)
	end
	function CharacterImage:SetTitle(text) self.Title = tostring(text or "") self:_applyLook() end
	function CharacterImage:SetSize(px) self.Size = px self:_applyLook() end
	function CharacterImage:SetOpacity(v) self.Opacity = math.clamp(v, 0, 1) end
	function CharacterImage:SetFade(v) self.Fade = v self:_applyLook() end
	function CharacterImage:SetGlow(on) self.Glow = on and true or false end
	function CharacterImage:SetFloat(on) self.Float = on and true or false end
	function CharacterImage:SetSnow(on) self.Snow = on and true or false end
	function CharacterImage:SetSnowSpeed(v) self.SnowSpeed = v end
	function CharacterImage:SetHideWithMenu(on) self.HideWithMenu = on and true or false end
	function CharacterImage:SetVisible(on) self.Visible = on and true or false end

	function CharacterImage:SetSnowAmount(n)
		if self.Destroyed then return end
		n = math.clamp(math.floor(n or 0), 0, 400)
		self.SnowAmount = n
		local size = self.Gui.AbsoluteSize
		local w, h = math.max(size.X, 800), math.max(size.Y, 600)
		while #self.Flakes < n do
			local d = math.random(2, 4)
			local frame = create("Frame", {
				BackgroundColor3 = Theme.Notify, BackgroundTransparency = math.random(15, 50) / 100,
				BorderSizePixel = 0, Size = UDim2.fromOffset(d, d), Parent = self.SnowLayer,
			})
			table.insert(self.Flakes, {
				Frame = frame, X = math.random() * w, Y = math.random() * h, Spin = math.random(20, 90),
				Speed = math.random(25, 70), Sway = math.random(5, 15) / 10, Phase = math.random() * 6.28,
			})
		end
		while #self.Flakes > n do
			table.remove(self.Flakes).Frame:Destroy()
		end
	end

	-- NieR line-unfold: the title bar appears, then the panel opens downwards
	function CharacterImage:PlayIntro()
		if self.Destroyed then return end
		if self.IntroConn then self.IntroConn:Disconnect() end
		self.Unfold = 0
		local start = os.clock()
		self.IntroConn = RunService.RenderStepped:Connect(function()
			if self.Destroyed then
				if self.IntroConn then self.IntroConn:Disconnect() self.IntroConn = nil end
				return
			end
			local a = math.clamp((os.clock() - start) / 0.7, 0, 1)
			self.Unfold = 1 - (1 - a) ^ 4
			if a >= 1 then
				self.IntroConn:Disconnect()
				self.IntroConn = nil
				self.Unfold = 1
			end
		end)
		Sounds:Play("Open")
	end

	function CharacterImage:Destroy()
		if self.Destroyed then return end
		self.Destroyed = true
		if self.Loop then self.Loop:Disconnect() self.Loop = nil end
		if self.IntroConn then self.IntroConn:Disconnect() self.IntroConn = nil end
		for _, c in ipairs(self.DragConns or {}) do c:Disconnect() end
		self.DragConns = {}
		self.Dragging = false
		if self.FitConn then self.FitConn:Disconnect() self.FitConn = nil end
		if self.Gui then self.Gui:Destroy() end
		self.Flakes = {}
		if Library.CharacterImage == self then Library.CharacterImage = nil end
	end
end

--------------------------------------------------------------------------------
-- Ready-made Settings tab: menu key, module list, sounds, configs, unload
--------------------------------------------------------------------------------
function Window:AddSettingsTab(name)
	local window = self
	local tab = self:AddTab(name or "Settings")

	tab:AddSection("Menu")
	tab:AddKeybind({
		Text = "Menu Key", Description = "Press this key to open or close the menu. Click the box, then press a key to change it.", Default = self.ToggleKey, Flag = "Ivory_MenuKey",
		Changed = function(k) window:SetToggleKey(k) end,
	})
	tab:AddToggle({
		Text = "Help Popups", Description = "Shows what an option does when you point at it (or hold it on a phone).",
		Default = Library.ShowHelp, ShowInList = false, Flag = "Ivory_HelpPopups",
		Callback = function(v) Library.ShowHelp = v if not v then hideTip() end end,
	})
	if self.ModuleList then
		tab:AddToggle({
			Text = "Module List", Description = "The list in the top right that shows which features are on.", Default = true, ShowInList = false, Flag = "Ivory_ModuleList",
			Callback = function(v) if window.ModuleList then window.ModuleList:SetVisible(v) end end,
		})
		if #self.ModuleNames > 0 then
			tab:AddDropdown({
				Text = "Hide From List", Description = "Features picked here stay hidden in the Module List even when on.", Options = table.clone(self.ModuleNames), Multi = true,
				Flag = "Ivory_HiddenModules",
				Callback = function(list) if window.ModuleList then window.ModuleList:SetHidden(list) end end,
			})
		end
	end
	if self.ToggleButton then
		tab:AddToggle({
			Text = "MENU Button", Description = "The floating button that opens the menu (for phones and tablets).", Default = true, ShowInList = false, Flag = "Ivory_MenuButton",
			Callback = function(v) window:SetToggleButtonVisible(v) end,
		})
	end

	-- Theme: presets plus a Custom theme from 4 hex colors
	tab:AddSection("Theme")
	local custom = { Background = "CDC8B1", Rows = "B5B09B", Accent = "4E4B42", Light = "DCD7C0" }
	local themeName = Library.ThemePresets[Library.ThemeName] and Library.ThemeName or "YoRHa"
	local function hex(text, fallback)
		local ok, c = pcall(Color3.fromHex, (tostring(text or ""):gsub("#", "")))
		return ok and c or Color3.fromHex(fallback)
	end
	local applying = false
	local function applyTheme()
		applying = false
		if Library.Unloaded then return end
		if themeName == "Custom" then
			Library:SetTheme(Library:MakeTheme(hex(custom.Background, "CDC8B1"), hex(custom.Rows, "B5B09B"),
				hex(custom.Accent, "4E4B42"), hex(custom.Light, "DCD7C0")))
			Library.ThemeName = "Custom"
		else
			Library:SetTheme(themeName)
		end
	end
	-- loading a config sets the theme and the four colors one after another: repaint once
	local function queueTheme()
		if applying then return end
		applying = true
		task.defer(applyTheme)
	end
	local themeOptions = table.clone(Library.ThemeOrder)
	table.insert(themeOptions, "Custom")
	tab:AddDropdown({
		Text = "Theme", Description = "The menu's colors. Custom uses the four colors below.",
		Options = themeOptions, Default = themeName, Flag = "Ivory_Theme",
		Callback = function(v)
			if type(v) ~= "string" then return end
			themeName = v
			queueTheme()
		end,
	})
	for _, part in ipairs({
		{ "Background", "Custom Background", "The window's main color (Custom theme). A hex code like CDC8B1." },
		{ "Rows", "Custom Rows", "The color of option rows and tab buttons (Custom theme)." },
		{ "Accent", "Custom Accent", "Text, squares and the hover bar (Custom theme). Keep it far from Background so text stays readable." },
		{ "Light", "Custom Light", "Text on top of the accent color and the title bar text (Custom theme)." },
	}) do
		local key = part[1]
		tab:AddTextbox({
			Text = part[2], Description = part[3], Default = custom[key], Placeholder = custom[key],
			Flag = "Ivory_Theme" .. key,
			Callback = function(v)
				custom[key] = v
				if themeName == "Custom" then queueTheme() end
			end,
		})
	end

	tab:AddSoundSettings()

	-- Character image (see Library:CreateCharacterImage). Library.CharacterImageDefaults
	-- can be changed before AddSettingsTab to pick another picture or look.
	tab:AddSection("Character Image")
	local cfg = table.clone(Library.CharacterImageDefaults)
	local function img() return Library.CharacterImage end
	local function apply(method, value)
		local obj = img()
		if obj then pcall(obj[method], obj, value) end
	end
	local function setShown(on)
		cfg.Enabled = on
		if on and not img() then
			Library.CharacterImage = Library:CreateCharacterImage(cfg)
		elseif not on and img() then
			img():Destroy()
		end
	end
	tab:AddToggle({
		Text = "Character Image", Description = "Shows a picture on screen. Drag it anywhere with the mouse or your finger.",
		Default = cfg.Enabled, ShowInList = false, Flag = "Ivory_CharImage", Callback = setShown,
	})
	tab:AddTextbox({
		Text = "Image", Description = "The picture: an image id (rbxassetid://123 or just 123) or a file in your executor workspace.",
		Default = cfg.Image, Placeholder = "rbxassetid://...", Flag = "Ivory_CharImageId",
		Callback = function(v) cfg.Image = v apply("SetImage", v) end,
	})
	tab:AddTextbox({
		Text = "Image Title", Description = "The text in the picture panel's title bar.",
		Default = cfg.Title, Placeholder = "UNIT DATA", Flag = "Ivory_CharImageTitle",
		Callback = function(v) cfg.Title = v apply("SetTitle", v) end,
	})
	tab:AddSlider({
		Text = "Image Size", Description = "How big the picture is, in pixels.", Min = 100, Max = 450,
		Default = cfg.Size, Flag = "Ivory_CharImageSize",
		Callback = function(v) cfg.Size = v apply("SetSize", v) end,
	})
	tab:AddSlider({
		Text = "Image Opacity", Description = "1 = solid, lower = see-through.", Min = 0, Max = 1, Increment = 0.05,
		Default = cfg.Opacity, Flag = "Ivory_CharImageOpacity",
		Callback = function(v) cfg.Opacity = v apply("SetOpacity", v) end,
	})
	tab:AddSlider({
		Text = "Image Bottom Fade", Description = "How much of the bottom of the picture fades away.", Min = 0, Max = 0.8,
		Increment = 0.05, Default = cfg.Fade, Flag = "Ivory_CharImageFade",
		Callback = function(v) cfg.Fade = v apply("SetFade", v) end,
	})
	tab:AddToggle({
		Text = "Image Glow", Description = "A soft pulsing light outline around the picture panel.", Default = cfg.Glow,
		ShowInList = false, Flag = "Ivory_CharImageGlow",
		Callback = function(v) cfg.Glow = v apply("SetGlow", v) end,
	})
	tab:AddToggle({
		Text = "Image Float", Description = "The picture slowly bobs up and down.", Default = cfg.Float,
		ShowInList = false, Flag = "Ivory_CharImageFloat",
		Callback = function(v) cfg.Float = v apply("SetFloat", v) end,
	})
	tab:AddToggle({
		Text = "Snowfall", Description = "Snow falls gently over the screen (only while the picture is on).",
		Default = cfg.Snow, ShowInList = false, Flag = "Ivory_CharImageSnow",
		Callback = function(v) cfg.Snow = v apply("SetSnow", v) end,
	})
	tab:AddSlider({
		Text = "Snow Amount", Description = "How many snowflakes.", Min = 0, Max = 200, Default = cfg.SnowAmount,
		Flag = "Ivory_CharImageSnowAmount",
		Callback = function(v) cfg.SnowAmount = v apply("SetSnowAmount", v) end,
	})
	tab:AddSlider({
		Text = "Snow Speed", Description = "How fast the snow falls.", Min = 0.2, Max = 3, Increment = 0.1,
		Default = cfg.SnowSpeed, Flag = "Ivory_CharImageSnowSpeed",
		Callback = function(v) cfg.SnowSpeed = v apply("SetSnowSpeed", v) end,
	})
	tab:AddToggle({
		Text = "Hide Image With Menu", Description = "The picture (and snow) only shows while the menu is open.",
		Default = cfg.HideWithMenu, ShowInList = false, Flag = "Ivory_CharImageHideWithMenu",
		Callback = function(v) cfg.HideWithMenu = v apply("SetHideWithMenu", v) end,
	})
	tab:AddToggle({
		Text = "Lock Image Position", Description = "Stops the picture from being dragged by accident.",
		Default = cfg.Locked == true, ShowInList = false, Flag = "Ivory_CharImageLocked",
		Callback = function(v) cfg.Locked = v apply("SetLocked", v) end,
	})
	tab:AddButton({
		Text = "Reset Image Position", Description = "Moves the picture back to the bottom-right corner.",
		Callback = function() apply("ResetPosition") end,
	})
	tab:AddButton({
		Text = "Replay Image Intro", Description = "Plays the panel's unfold animation again.",
		Callback = function() apply("PlayIntro") end,
	})
	if cfg.Enabled then setShown(true) end

	tab:AddSection("Configs")
	if Library:CanSaveConfigs() then
		local selected
		local nameBox = tab:AddTextbox({ Text = "Config Name", Description = "Type a name, then press Save to keep all your current settings.", Placeholder = "my config" })
		local configList = tab:AddDropdown({
			Text = "Saved Configs", Description = "Your saved settings. Pick one, then Load, Delete or Set As Autoload.", Options = Library:ListConfigs(),
			Callback = function(v)
				selected = v
				if v then nameBox:Set(v, true) end
			end,
		})
		tab:AddToggle({
			Text = "Auto Save", Default = Library.AutoSave.Enabled, ShowInList = false, Flag = "Ivory_AutoSave",
			Description = "Saves your settings by itself whenever you change something, and loads them next time.",
			Callback = function(v)
				Library.AutoSave.Enabled = v
				-- one last save so "off" is remembered too
				if not v and Library.AutoSave.Ready then pcall(Library.SaveNow, Library) end
			end,
		})
		local autoLabel = tab:AddLabel("Autoload: " .. (Library:GetAutoload() or "none"))
		local function chosen()
			local n = cleanName(nameBox:Get())
			if n == "" then n = selected or "" end
			return n
		end
		local function refresh()
			configList:Refresh(Library:ListConfigs())
			selected = nil
			autoLabel:Set("Autoload: " .. (Library:GetAutoload() or "none"))
		end
		local function report(ok, msg, verb)
			Library:Notify({ Title = "Config", Text = ok and (verb .. " " .. msg) or msg, Duration = 3, Sound = ok and "Notify" or "Error" })
		end

		tab:AddButton({ Text = "Save", Description = "Saves your current settings under the Config Name.", Callback = function()
			local ok, msg = Library:SaveConfig(chosen())
			report(ok, msg, "Saved")
			refresh()
		end })
		tab:AddButton({ Text = "Load", Description = "Loads the config picked in Saved Configs.", Callback = function()
			local ok, msg = Library:LoadConfig(chosen())
			report(ok, msg, "Loaded")
		end })
		tab:AddButton({ Text = "Delete", Description = "Deletes the config picked in Saved Configs.", Callback = function()
			local ok, msg = Library:DeleteConfig(chosen())
			report(ok, msg, "Deleted")
			refresh()
		end })
		tab:AddButton({ Text = "Set As Autoload", Description = "Loads the picked config by itself every time the script starts.", Callback = function()
			local n = chosen()
			if n == "" then return report(false, "Enter or pick a config first") end
			Library:SetAutoload(n)
			report(true, n, "Autoload set to")
			refresh()
		end })
		tab:AddButton({ Text = "Clear Autoload", Description = "Stops loading a config by itself at start.", Callback = function()
			Library:SetAutoload(nil)
			report(true, "cleared", "Autoload")
			refresh()
		end })
		tab:AddButton({ Text = "Refresh List", Description = "Reloads the Saved Configs list.", Callback = refresh })

		-- load the autoload config (or the auto save) once the rest of the script has
		-- built its UI; auto saving starts after that
		task.defer(function()
			local n, ok, msg = Library:LoadSavedSettings()
			if not n then return end
			if n == Library.AutoSave.Name and ok then
				report(true, "your last settings", "Loaded")
			else
				report(ok, msg, "Autoloaded")
			end
		end)
	else
		tab:AddLabel("Configs need an executor with file access (writefile/readfile).")
	end

	tab:AddSection("Unload")
	tab:AddButton({ Text = "Unload UI", Description = "Turns every feature off and closes the menu completely.", Callback = function() Library:Destroy() end })
	return tab
end

--------------------------------------------------------------------------------
-- Loading screen: boot text -> glitching letters -> white blocks -> the title over a
-- night field of lights -> loading bar -> "Press Any Button". Everything is drawn
-- with frames and text, so no images are needed.
--   Library:ShowLoading({ Title = "My Script", Steps = { { "Loading data", fn } } })
--   Library:CreateWindow({ Title = "My Script", Loading = true })   -- or Loading = { ... }
-- Waits (yields) until the screen is closed. The steps start right away, behind the intro.
--------------------------------------------------------------------------------
do
	local IVORY, INK = Color3.fromRGB(243, 240, 226), Color3.fromRGB(22, 23, 34)
	local TAN, GOLD = Color3.fromRGB(176, 168, 146), Color3.fromRGB(226, 224, 178)
	local STAGE_W, STAGE_H = 1000, 600
	local TITLE_Y, PROMPT_Y = 263, 441 -- on the stage
	local NOISE = { "-", "=", "/", "\\", "|", "_", ":", ".", "#", "+" }
	local FILES = { "LoadBoot", "LoadReveal", "LoadStart", "LoadAmbience" }

	local function rand(a, b) return a + (b - a) * math.random() end

	local function frame(parent, props)
		local f = create("Frame", { BorderSizePixel = 0, BackgroundColor3 = IVORY })
		for k, v in pairs(props) do f[k] = v end
		f.Parent = parent
		return f
	end

	local function text(parent, str, size, font, props)
		local l = create("TextLabel", {
			BackgroundTransparency = 1, Text = str, TextSize = size, FontFace = font, TextColor3 = IVORY,
			Size = UDim2.fromScale(1, 1),
		})
		for k, v in pairs(props or {}) do l[k] = v end
		l.Parent = parent
		return l
	end

	local function dot(parent, x, y, size, color, transparency)
		local f = frame(parent, {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(x, y), Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = color, BackgroundTransparency = transparency,
		})
		if size > 3 then create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = f }) end
		return f
	end

	-- sounds ---------------------------------------------------------------------
	-- The loading sounds are uploaded ids (Sounds.DefaultIds). One that doesn't load here
	-- (no permission for the audio, or offline) uses IvoryUI/sounds/Load*.wav instead
	-- (executor), and without that the normal menu sounds play the same beats.
	local function soundFile(name)
		if not (Sounds:CanUseFiles() and fs.isfile) then return end
		for _, ext in ipairs({ "wav", "ogg", "mp3" }) do
			local path = ("%s/%s.%s"):format(Sounds.Folder, name, ext)
			local ok, exists = pcall(fs.isfile, path)
			if ok and exists then
				local okAsset, asset = pcall(fs.getcustomasset, path)
				return okAsset and asset or nil
			end
		end
	end

	local FALLBACK = {
		LoadBoot = function(alive)
			for i = 1, 12 do
				task.delay(0.35 + i * 0.085, function()
					if alive() then Sounds:Play(i % 4 == 0 and "Toggle" or "Type", { Pitch = rand(0.4, 1.1), Volume = 0.35 }) end
				end)
			end
			task.delay(0.95, function()
				if alive() then Sounds:Play("Error", { Pitch = 0.6, Volume = 0.4 }) end
			end)
		end,
		LoadReveal = function(alive)
			Sounds:Play("Open", { Pitch = 0.6 })
			task.delay(0.3, function()
				if alive() then Sounds:Play("Notify", { Pitch = 0.5, Volume = 0.4 }) end
			end)
		end,
		LoadStart = function()
			Sounds:Play("Notify", { Pitch = 0.8, Volume = 0.5 })
			Sounds:Play("Tab", { Pitch = 0.6 })
		end,
	}

	-- backdrop: night sky, an old shelter, a bed of glowing flowers, and a frame of vines
	-- with a lily. Vines and shelter are drawn in a 1600 x 900 space, pinned to the left or
	-- right edge of the screen.

	-- a brush stroke along a bezier curve: c = { x0,y0, x1,y1, x2,y2, x3,y3, startWidth, middleWidth, endWidth }
	local function stroke(parent, c, color, offsetX)
		local function at(t)
			local u = 1 - t
			local a, b, d, e = u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t
			return Vector2.new(a * c[1] + b * c[3] + d * c[5] + e * c[7] - offsetX, a * c[2] + b * c[4] + d * c[6] + e * c[8])
		end
		local length, last = 0, at(0)
		for i = 1, 12 do
			local p = at(i / 12)
			length += (p - last).Magnitude
			last = p
		end
		local n = math.clamp(math.ceil(length / (IS_TOUCH and 16 or 8)), 6, 56)
		last = at(0)
		for i = 1, n do
			local p, t = at(i / n), (i - 0.5) / n
			local k = math.sin(t * math.pi)
			local width = c[9] + (c[11] - c[9]) * t + (c[10] - (c[9] + c[11]) / 2) * k
			local d, mid = p - last, (p + last) / 2
			frame(parent, {
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(mid.X, mid.Y),
				Size = UDim2.fromOffset(d.Magnitude + 2 + width * 0.12, math.max(1.5, width)), Rotation = math.deg(math.atan2(d.Y, d.X)),
				BackgroundColor3 = color:Lerp(Color3.new(0, 0, 0), rand(0, 0.07)), -- a little grain
			})
			last = p
		end
	end

	local VINE, PETAL = Color3.fromRGB(150, 167, 138), Color3.fromRGB(172, 188, 158)
	local WHITE, PALE = Color3.fromRGB(250, 255, 240), Color3.fromRGB(226, 240, 204)
	local LILY = 13 -- strokes of VINES_LEFT after this one are the flower
	local VINES_LEFT = {
		-- the big arc down the side, with its curled tip
		{ 302, 106, 312, 84, 268, 80, 222, 94, 2, 6, 7 }, { 222, 94, 64, 136, -44, 372, 62, 596, 7, 17, 12 }, { 62, 596, 136, 744, 306, 786, 474, 908, 12, 15, 9 },
		-- branches off it
		{ 24, 322, 52, 244, 136, 180, 186, 264, 3, 11, 2 }, { 118, 660, 48, 474, 122, 326, 214, 325, 8, 13, 9 }, { 214, 325, 278, 330, 264, 388, 220, 376, 9, 8, 2 },
		{ 90, 524, 92, 478, 122, 450, 160, 459, 2, 7, 1 },
		-- leaves along the bottom
		{ -4, 804, 58, 722, 142, 738, 218, 780, 2, 19, 9 }, { 218, 780, 326, 842, 432, 772, 514, 838, 9, 23, 2 }, { 98, 796, 120, 852, 224, 842, 334, 814, 1, 10, 7 },
		-- lily: stem, two leaves, petals
		{ 300, 802, 290, 742, 298, 694, 326, 650, 7, 7, 8 }, { 300, 798, 332, 736, 384, 722, 440, 744, 3, 20, 1 }, { 298, 796, 226, 744, 198, 702, 182, 648, 3, 24, 1 },
		{ 328, 662, 318, 612, 344, 580, 372, 574, 18, 46, 4, Back = true }, { 326, 664, 326, 604, 288, 566, 228, 604, 16, 34, 1 },
		{ 332, 660, 356, 604, 408, 594, 454, 648, 16, 34, 1, Back = true }, { 332, 672, 392, 640, 450, 668, 456, 740, 14, 32, 1 }, { 328, 660, 316, 690, 300, 684, 278, 668, 12, 14, 1 },
		-- petal centers
		{ 324, 640, 316, 598, 286, 580, 244, 598, 2, 3, 1, Back = true }, { 346, 660, 396, 648, 436, 668, 450, 716, 2, 3, 1, Back = true },
	}
	local VINES_RIGHT = {
		{ 1426, 259, 1544, 300, 1594, 440, 1546, 552, 2, 17, 11 }, { 1546, 552, 1482, 700, 1384, 758, 1286, 814, 11, 14, 8 }, { 1286, 814, 1222, 852, 1184, 880, 1148, 908, 8, 9, 7 },
		{ 1430, 430, 1502, 458, 1512, 562, 1494, 622, 2, 10, 7 }, { 1494, 622, 1470, 722, 1402, 782, 1338, 816, 7, 11, 9 }, { 1544, 554, 1562, 534, 1586, 530, 1612, 546, 7, 12, 7 },
		{ 1080, 848, 1162, 788, 1282, 832, 1362, 815, 1, 21, 11 }, { 1362, 815, 1444, 758, 1544, 768, 1588, 882, 11, 22, 1 }, { 1292, 818, 1352, 852, 1442, 842, 1464, 806, 7, 10, 1 },
		{ 1344, 768, 1352, 722, 1364, 694, 1371, 668, 8, 22, 1 }, { 1508, 778, 1528, 722, 1516, 692, 1507, 662, 9, 18, 1 }, { 1398, 894, 1484, 872, 1552, 802, 1588, 744, 2, 15, 1 },
		{ 1508, 776, 1500, 822, 1472, 850, 1430, 880, 6, 8, 1 },
	}
	local POST, CLOTH, SHADOW = Color3.fromRGB(19, 27, 48), Color3.fromRGB(82, 106, 112), Color3.fromRGB(41, 57, 74)
	local SHELTER = {
		-- hanging side cloth, posts and beams, then the torn roof
		{ { 384, 300, 336, 392, 268, 446, 206, 520, 8, 46, 60 }, SHADOW }, { { 372, 330, 360, 400, 350, 450, 340, 520, 20, 70, 80 }, SHADOW },
		{ { 242, 128, 214, 210, 190, 290, 166, 362, 8, 9, 9 }, POST }, { { 150, 290, 230, 298, 310, 304, 392, 312, 7, 7, 7 }, POST }, { { 160, 352, 240, 350, 320, 346, 396, 340, 6, 6, 6 }, POST },
		{ { 394, 188, 396, 290, 398, 400, 402, 520, 17, 18, 20 }, POST }, { { 762, 294, 772, 326, 784, 366, 792, 410, 7, 7, 7 }, POST }, { { 545, 176, 546, 230, 547, 290, 548, 340, 4, 4, 4 }, POST },
		{ { 400, 300, 500, 336, 600, 330, 700, 372, 4, 24, 2 }, SHADOW },
		{ { 262, 124, 372, 184, 474, 198, 586, 228, 3, 24, 1 }, CLOTH }, { { 288, 164, 404, 226, 516, 236, 634, 254, 4, 30, 1 }, SHADOW }, { { 300, 176, 416, 236, 530, 242, 650, 280, 3, 22, 1 }, CLOTH },
		{ { 316, 200, 440, 276, 586, 288, 744, 314, 4, 30, 1 }, CLOTH },
	}

	local function buildField(root, light, connections)
		local field = frame(root, { Name = "Field", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), ClipsDescendants = true, ZIndex = 1 })
		create("UIGradient", {
			Rotation = 90, Parent = field,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(20, 26, 62)), ColorSequenceKeypoint.new(0.26, Color3.fromRGB(27, 35, 68)),
				ColorSequenceKeypoint.new(0.46, Color3.fromRGB(45, 61, 80)), ColorSequenceKeypoint.new(0.57, Color3.fromRGB(78, 98, 96)),
				ColorSequenceKeypoint.new(0.7, Color3.fromRGB(72, 89, 94)), ColorSequenceKeypoint.new(0.86, Color3.fromRGB(58, 73, 92)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(38, 48, 74)),
			}),
		})

		-- a 1600 x 900 space pinned to one side of the screen
		local scales = {}
		local function side(name, anchor, zindex)
			local f = frame(field, {
				Name = name, AnchorPoint = Vector2.new(anchor, 1), Position = UDim2.fromScale(anchor, 1),
				Size = UDim2.fromOffset(800, 900), BackgroundTransparency = 1, ZIndex = zindex,
			})
			table.insert(scales, create("UIScale", { Parent = f }))
			return f
		end
		local shelter = side("Shelter", 0, 1)
		for _, part in ipairs(SHELTER) do stroke(shelter, part[1], part[2], 0) end

		-- light lying on the far edge of the flower bed
		for i = 1, 3 do
			local glow = frame(field, {
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.58), BackgroundColor3 = GOLD, Size = UDim2.fromScale(1, 0.07 * i),
			})
			create("UIGradient", { Rotation = 90, Parent = glow, Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.86), NumberSequenceKeypoint.new(1, 1),
			}) })
		end
		for i = 1, 4 do
			local glow = frame(field, {
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.57, 0.581), BackgroundColor3 = GOLD, Size = UDim2.fromScale(0.62 - i * 0.07, 0.085 - i * 0.015),
			})
			create("UIGradient", { Parent = glow, Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.8), NumberSequenceKeypoint.new(1, 1),
			}) })
			create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = glow })
		end

		local twinkle, drift = {}, {}
		-- a flower: two crossed petals
		local function flower(x, y, size, transparency)
			local turn, color = rand(0, 180), math.random() < 0.3 and PALE or WHITE
			for i = 1, size > 4 and 2 or 1 do
				local f = frame(field, {
					AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(x, y), Size = UDim2.fromOffset(size, math.max(2, size * 0.42)),
					Rotation = turn + i * rand(60, 100), BackgroundColor3 = color, BackgroundTransparency = transparency,
				})
				if math.random() < 0.2 then table.insert(twinkle, { f, transparency, rand(0, 6), rand(0.6, 1.8) }) end
			end
		end
		local unit = math.max(0.6, root.AbsoluteSize.Y / 900)
		-- packed at the far edge, then loose drifts coming toward you with dark ground between
		for _ = 1, light and 150 or 380 do
			local x = math.random() < 0.72 and 0.6 + (math.random() + math.random() - 1) * 0.27 or rand(0, 0.24)
			flower(x, 0.563 + math.random() ^ 1.6 * 0.034, rand(5, 10) * unit, rand(0, 0.25))
		end
		local placed = 0
		for _ = 1, 1200 do
			if placed >= (light and 100 or 260) then break end
			local depth = math.random() ^ 1.3
			local x, y = rand(0, 1), 0.592 + depth * 0.15
			local path = x > 0.23 and x < 0.32 - depth * 0.05
			local hollow = ((x - 0.67) / 0.21) ^ 2 + ((y - 0.71) / 0.045) ^ 2 < 1
			if not path and not hollow then
				placed += 1
				flower(x, y, (9 + depth * 11) * unit * rand(0.8, 1.2), 0.05 + depth * 0.4)
			end
		end
		-- out-of-focus flowers close to the camera
		for _ = 1, light and 18 or 50 do
			local x, y = rand(0, 1), 0.75 + math.random() * 0.26
			if x > 0.4 and x < 0.62 and y < 0.84 then y += 0.1 end
			local size = (22 + (y - 0.75) * 110) * unit
			for _ = 1, 2 do
				local px, py = x + rand(-0.012, 0.012), y + rand(-0.016, 0.016)
				for ring = 0, 2 do dot(field, px, py, size * (1 - ring * 0.25), WHITE, 0.87) end
			end
		end

		-- stars, and fireflies with a soft halo that float up
		for _ = 1, light and 12 or 26 do dot(field, rand(0, 1), rand(0, 0.5), 2, IVORY, rand(0.35, 0.75)) end
		for i = 1, light and 10 or 22 do
			local glows = i % 2 == 0
			local f = dot(field, 0, 0, (glows and 18 or math.random(2, 3)) * unit, GOLD, 0.5)
			if glows then
				dot(f, 0.5, 0.5, 9 * unit, GOLD, 0.7)
				dot(f, 0.5, 0.5, 3 * unit, IVORY, 0.1)
			end
			table.insert(drift, {
				F = f, X = rand(0, 1), Y = rand(0, 1), Speed = rand(0.012, 0.035), Phase = rand(0, 6), Base = glows and 0.88 or 0.3, Swing = glows and 0.06 or 0.2,
			})
		end

		local left, right = side("VinesLeft", 0, 3), side("VinesRight", 1, 3)
		for i, c in ipairs(VINES_LEFT) do
			stroke(left, c, c.Back and VINE:Lerp(Color3.new(0, 0, 0), 0.22) or i > LILY and PETAL or VINE, 0)
		end
		for _, c in ipairs(VINES_RIGHT) do stroke(right, c, VINE, 800) end
		local function fit()
			local size = root.AbsoluteSize
			for _, sc in ipairs(scales) do sc.Scale = math.max(0.2, math.min(size.Y / 900, size.X / 1300)) end
		end
		fit()
		table.insert(connections, root:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit))

		return field, function(t, dt)
			for _, w in ipairs(twinkle) do w[1].BackgroundTransparency = math.clamp(w[2] + math.sin(t * w[4] + w[3]) * 0.25, 0, 1) end
			for _, p in ipairs(drift) do
				p.Y -= p.Speed * dt
				if p.Y < -0.03 then p.X, p.Y = rand(0, 1), 1.03 end
				p.F.Position = UDim2.fromScale(p.X + math.sin(t * 0.5 + p.Phase) * 0.012, p.Y)
				p.F.BackgroundTransparency = math.clamp(p.Base + math.sin(t * 1.3 + p.Phase) * p.Swing, 0, 1)
			end
		end
	end

	-- darker screen edges and a fine scan grid, over the intro and the field
	local function buildVignette(root)
		local v = frame(root, { Name = "Vignette", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 2 })
		for _, e in ipairs({ { 0, 0, 0.24, 1, 0 }, { 0.76, 0, 0.24, 1, 180 }, { 0, 0, 1, 0.26, 90 }, { 0, 0.78, 1, 0.22, 270 } }) do
			local edge = frame(v, { Position = UDim2.fromScale(e[1], e[2]), Size = UDim2.fromScale(e[3], e[4]), BackgroundColor3 = Color3.fromRGB(3, 4, 12) })
			create("UIGradient", { Rotation = e[5], Transparency = NumberSequence.new(0.5, 1), Parent = edge })
		end
		if IS_TOUCH then return end
		local gap = math.max(4, math.ceil(root.AbsoluteSize.Y / 220))
		for y = 0, 219 do
			frame(v, { Position = UDim2.fromOffset(0, y * gap), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.94 })
		end
	end

	-- boot screen: "LOADING - BOOTING SYSTEM.." with check lines typed out on a dark mesh,
	-- your title as a faint watermark behind them and a turning ring in the corner.
	local CYAN, RED = Color3.fromRGB(70, 215, 205), Color3.fromRGB(255, 92, 80)
	local BOOT_START = { "Starting System Check", "Memory: Normal", "Display Calibration: Complete", "Input Devices: Ready", "Interface Modules: Loaded" }
	local BOOT_END = { "Sound Output: Normal", "Connection: Stable", "All Checks Passed", "Startup Complete" }

	local function bootScreen(root, stage, o)
		local back = frame(root, { Name = "BootBack", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(27, 24, 20), ZIndex = 2, ClipsDescendants = true })
		local view = frame(stage, { Name = "Boot", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
		-- fine mesh, then darker left and right sides
		local screen = root.AbsoluteSize
		local gap = math.max(IS_TOUCH and 6 or 4, math.ceil(screen.Y / 270))
		for y = 0, math.ceil(screen.Y / gap) do
			frame(back, { Position = UDim2.fromOffset(0, y * gap), Size = UDim2.new(1, 0, 0, math.ceil(gap / 4)), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.5 })
		end
		for x = 0, math.ceil(screen.X / (gap * 2)) do
			frame(back, { Position = UDim2.fromOffset(x * gap * 2, 0), Size = UDim2.new(0, math.ceil(gap / 4), 1, 0), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.65 })
		end
		for i = 0, 1 do
			local edge = frame(back, { Position = UDim2.fromScale(i * 0.75, 0), Size = UDim2.fromScale(0.25, 1), BackgroundColor3 = Color3.new(0, 0, 0) })
			create("UIGradient", { Rotation = i * 180, Transparency = NumberSequence.new(0.35, 1), Parent = edge })
		end

		-- watermark: a plain diamond emblem, the title and the subtitle
		local size = 84
		local width = measureText(o.Title, size, Theme.Font).X
		if width > 480 then
			size = math.max(20, math.floor(size * 480 / width))
			width = measureText(o.Title, size, Theme.Font).X
		end
		local left = 520 - width / 2
		for i, d in ipairs({ 74, 48, 18 }) do
			local mark = frame(view, {
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(left - 28, 300), Size = UDim2.fromOffset(d, d),
				Rotation = 45, BackgroundTransparency = i == 3 and 0.86 or 1,
			})
			if i < 3 then create("UIStroke", { Color = IVORY, Thickness = 3, Transparency = 0.88, Parent = mark }) end
		end
		local faint = { TextTransparency = 0.86, TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(left + 50, 300 - size / 2), Size = UDim2.fromOffset(width + 40, size) }
		text(view, o.Title, size, Theme.Font, faint)
		if o.Subtitle then
			faint.Position, faint.Size = UDim2.fromOffset(left + 54, 306 + size / 2), UDim2.fromOffset(480, 26)
			text(view, o.Subtitle, 22, Theme.Font, faint)
		end

		-- light text over cyan and red copies that fade out to the right
		local function splitText(str, textSize, x, y, shift)
			local labels = {}
			for i = 1, 3 do
				labels[i] = text(view, str, textSize, Theme.Font, {
					TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.fromOffset(560, textSize + 8),
					Position = UDim2.fromOffset(x + (i == 1 and -shift or i == 2 and shift or 0), y), TextColor3 = ({ CYAN, RED, IVORY })[i],
				})
				if i < 3 then
					create("UIGradient", { Parent = labels[i], Transparency = NumberSequence.new({
						NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(0.45, 1), NumberSequenceKeypoint.new(1, 1),
					}) })
				end
			end
			return labels
		end
		local head = splitText("LOADING", 44, 12, 20, 2)
		local sub = text(view, "", 24, Theme.Font, {
			TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.fromOffset(400, 32),
			Position = UDim2.fromOffset(12 + measureText("LOADING", 44, Theme.Font).X + 10, 37),
		})

		-- turning ring, top right
		local arcs = {}
		for i, d in ipairs({ 34, 24, 14 }) do
			for k = 1, 3 do
				local ring = frame(view, {
					AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(960 + (k == 1 and -1.5 or k == 2 and 1.5 or 0), 46),
					Size = UDim2.fromOffset(d, d), BackgroundTransparency = 1,
				})
				create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = ring })
				local stroke = create("UIStroke", { Color = ({ CYAN, RED, TAN })[k], Thickness = 3, Parent = ring })
				table.insert(arcs, { create("UIGradient", { Parent = stroke, Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.6, 0.35), NumberSequenceKeypoint.new(1, 0.9),
				}) }), i % 2 == 0 and -260 or 200 })
			end
		end
		local core = dot(view, 0, 0, 8, TAN, 0)
		core.Position = UDim2.fromOffset(960, 46)

		local t0 = os.clock()
		local function step() -- one frame
			RunService.RenderStepped:Wait()
			local t = os.clock() - t0
			sub.Text = "- BOOTING SYSTEM" .. ("."):rep(math.floor(t * 4) % 4)
			for _, a in ipairs(arcs) do a[1].Rotation = t * a[2] end
			core.BackgroundTransparency = 0.35 + math.sin(t * 8) * 0.35
			local jump = math.random() < 0.04 and 5 or 2 -- the color split jumps now and then
			head[1].Position, head[2].Position = UDim2.fromOffset(12 - jump, 20), UDim2.fromOffset(12 + jump, 20)
			return o.Alive() and not o.Skipped()
		end

		local rowH = math.min(26, 480 / #o.Lines)
		local textSize = math.clamp(math.floor(rowH * 0.7), 8, 18)
		local running = step()
		for i, line in ipairs(o.Lines) do
			if not running then break end
			local labels = splitText("", textSize, 24, 88 + (i - 1) * rowH, 1.5)
			local n, shown, began = utf8.len(line), 0, os.clock()
			local time = math.random() < 0.2 and 0.3 or 0.13 -- some checks take a little longer
			while running and shown < 1 do
				running = step()
				shown = math.min(1, (os.clock() - began) / time)
				local part = n and line:sub(1, utf8.offset(line, math.floor(n * shown) + 1) - 1) or line
				for k, l in ipairs(labels) do l.Text = part .. (k == 3 and " _" or "") end
				o.Tick()
			end
			local hold = os.clock()
			local last = i == #o.Lines
			while running and os.clock() - hold < (last and 0.7 or 0.03) do
				running = step()
				if last then labels[3].Text = line .. ((os.clock() - hold) % 0.4 < 0.2 and " _" or "") end
			end
			if not last then labels[3].Text = line end
		end
		-- blinks out
		for i = 1, 3 do
			if not running then break end
			view.Visible = i % 2 == 0
			task.wait(0.05)
		end
	end -- (ShowLoading removes BootBack and Boot, also after an error)

	-- title: light letters on the left; to the right white pixels take over and the
	-- letters on them turn dark. Each white cell holds its own clipped copy of the title.
	local function buildTitle(stage, title, font)
		local size = 124
		local bounds = measureText(title, size, font)
		if bounds.X > 660 then
			size = math.max(24, math.floor(size * 660 / bounds.X))
			bounds = measureText(title, size, font)
		end
		local ROWS = 8
		local cell = math.max(3, math.ceil(size * 0.84 / ROWS))
		local H = cell * ROWS
		local cols = math.ceil((bounds.X + cell * 2) / cell)
		local W = cols * cell
		local holder = frame(stage, {
			Name = "Title", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(STAGE_W / 2, TITLE_Y),
			Size = UDim2.fromOffset(W, H), BackgroundTransparency = 1, Visible = false,
		})
		-- red and cyan copies that fade once the title has settled
		local split = {}
		for i = 1, 2 do
			split[i] = text(holder, title, size, font, {
				TextColor3 = i == 1 and Color3.fromRGB(255, 92, 80) or Color3.fromRGB(90, 220, 235), TextTransparency = 0.25, Position = UDim2.fromOffset(i == 1 and -4 or 4, 0),
			})
		end
		text(holder, title, size, font, { Name = "Light" })

		local function addCell(parent, col, row, span, color)
			local f = frame(parent, {
				Position = UDim2.fromOffset(col * cell, row * cell), Size = UDim2.fromOffset(span * cell, cell + 1), -- +1: no gaps when scaled
				BackgroundColor3 = color or IVORY, ClipsDescendants = true, ZIndex = 3,
			})
			text(f, title, size, font, {
				Size = UDim2.fromOffset(W, H), Position = UDim2.fromOffset(-col * cell, -row * cell), TextColor3 = INK, ZIndex = 4,
			})
			return f
		end

		-- the solid part starts further right near the top, with loose pixels before it
		for row = 0, ROWS - 1 do
			local start = math.floor(cols * ({ 0.9, 0.84, 0.76, 0.7, 0.64, 0.6, 0.56, 0.53 })[row + 1]) + math.random(-1, 1)
			start = math.clamp(start, 0, cols - 1)
			addCell(holder, start, row, cols - start)
			for col = math.max(0, start - 8), start - 2 do
				if math.random() < 0.1 + (col - start + 8) * 0.04 then
					addCell(holder, col, row, 1, math.random() < 0.2 and TAN or IVORY)
				end
			end
		end
		return {
			Holder = holder, W = W, H = H, Size = size, Split = split,
			-- a short burst of extra pixels
			Glitch = function(count)
				local burst = frame(holder, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 5 })
				for _ = 1, count do
					local span = math.random(1, 4)
					addCell(burst, math.random(0, math.max(0, cols - span)), math.random(0, ROWS - 1), span, math.random() < 0.25 and TAN or IVORY)
				end
				return burst
			end,
		}
	end

	function Library:ShowLoading(opts)
		opts = type(opts) == "table" and opts or {}
		if self._loading then self._loading.Close() end

		local title = tostring(opts.Title or "Ivory UI")
		local prompt = tostring(opts.Prompt or "Press Any Button")
		local titleFont = opts.TitleFont and (typeof(opts.TitleFont) == "Font" and opts.TitleFont or makeFont(opts.TitleFont))
			or makeFont(Enum.Font.Garamond, Enum.FontWeight.Medium)
		local audio = opts.Sound ~= false
		local steps = {}
		for _, s in ipairs(opts.Steps or {}) do
			if type(s) == "table" then
				table.insert(steps, { tostring(s.Text or s[1] or "Loading"), s.Callback or s[2] })
			else
				table.insert(steps, { tostring(s) })
			end
		end
		if #steps == 0 then
			steps = {
				{ "Waiting for the game", function() if not game:IsLoaded() then game.Loaded:Wait() end end },
				{ "Loading sounds", function() Sounds:Preload() end },
				{ "Starting " .. title },
			}
		end

		local gui = create("ScreenGui", {
			Name = "IvoryUI_Loading", ResetOnSpawn = false, IgnoreGuiInset = true,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 1100,
		})
		mountGui(gui)

		local connections, sounds = {}, {}
		local open = true
		local function alive() return open and gui.Parent ~= nil end
		local function close()
			open = false
			for _, c in ipairs(connections) do c:Disconnect() end
			for _, s in pairs(sounds) do s:Destroy() end
			gui:Destroy()
			self._loading = nil
		end
		self._loading = { Gui = gui, Close = close }

		-- the real work runs behind the show
		local doneSteps, started = 0, os.clock()
		task.spawn(function()
			for i, s in ipairs(steps) do
				if not alive() then return end
				if type(s[2]) == "function" then
					local ok, err = pcall(s[2])
					if not ok then warn("[IvoryUI] loading step '" .. s[1] .. "' failed: " .. tostring(err)) end
				end
				doneSteps = i
			end
		end)

		local function play(name)
			if not (audio and alive()) then return end
			if sounds[name] and sounds[name].IsLoaded then
				if Sounds.Enabled then
					sounds[name].Volume = Sounds.Registry[name].Volume * Sounds.MasterVolume
					sounds[name]:Play()
				end
			elseif FALLBACK[name] then
				FALLBACK[name](alive)
			end
		end

		local function show()
			-- a button, so clicks don't reach the game and a locked mouse is freed
			local root = create("TextButton", {
				Name = "Root", Text = "", AutoButtonColor = false, Modal = true, BorderSizePixel = 0,
				BackgroundColor3 = Color3.fromRGB(13, 13, 18), Size = UDim2.fromScale(1, 1), Parent = gui,
			})
			local field, animate = buildField(root, IS_TOUCH, connections)
			if opts.Background then
				create("ImageLabel", {
					BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Crop,
					Image = normalizeId(opts.Background), ZIndex = 2, Parent = field,
				})
			end
			local shade = frame(root, { Name = "Shade", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(13, 13, 18), ZIndex = 2 })
			buildVignette(root)
			local stage = frame(root, {
				Name = "Stage", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(STAGE_W, STAGE_H), BackgroundTransparency = 1, ZIndex = 3,
			})
			table.insert(connections, autoScale(gui, create("UIScale", { Parent = stage }), STAGE_W, STAGE_H, 24, 24, 1.6))

			-- input: anything answers the prompt; click / Space / Enter / Esc before it skips ahead
			local skip, ready, pressed = false, false, false
			table.insert(connections, UserInputService.InputBegan:Connect(function(input)
				local kind, key = input.UserInputType, input.KeyCode
				local pad = kind.Name:match("^Gamepad") ~= nil
				local click = kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
				if ready then
					if click or pad or (kind == Enum.UserInputType.Keyboard and not isTyping()) then pressed = true end
				elseif click or key == Enum.KeyCode.Space or key == Enum.KeyCode.Return or key == Enum.KeyCode.Escape or key == Enum.KeyCode.ButtonA then
					skip = true
				end
			end))
			local function pause(seconds)
				local t = os.clock()
				while alive() and not skip and os.clock() - t < seconds do RunService.RenderStepped:Wait() end
				return alive()
			end

			-- load the sounds behind the boot screen, so they start in time with the title
			local soundsReady = not audio
			if audio then task.spawn(function()
				local waiting = {}
				for _, name in ipairs(FILES) do
					local e = Sounds.Registry[name]
					if e then
						sounds[name] = create("Sound", {
							Name = "IvoryUI_" .. name, SoundId = e.Id, Volume = 0, PlaybackSpeed = e.Pitch,
							Looped = name == "LoadAmbience", Parent = SoundService,
						})
						table.insert(waiting, sounds[name])
					end
				end
				local function waitLoaded(seconds)
					local t = os.clock()
					while alive() and os.clock() - t < seconds do
						local all = true
						for _, s in ipairs(waiting) do all = all and s.IsLoaded end
						if all then return end
						task.wait()
					end
				end
				waitLoaded(1.5)
				local swapped = false
				for name, s in pairs(sounds) do
					local file = not s.IsLoaded and soundFile(name)
					if file then s.SoundId, swapped = file, true end
				end
				if swapped then waitLoaded(0.5) end
				soundsReady = true
			end) end

			-- 0. boot screen -----------------------------------------------------------
			if opts.Boot ~= false then
				local lines = {}
				if type(opts.BootLines) == "table" and #opts.BootLines > 0 then
					for _, l in ipairs(opts.BootLines) do table.insert(lines, tostring(l)) end
				else
					for _, l in ipairs(BOOT_START) do table.insert(lines, l) end
					for _, st in ipairs(steps) do table.insert(lines, st[1]) end
					for _, l in ipairs(BOOT_END) do table.insert(lines, l) end
				end
				local booted, bootErr = pcall(bootScreen, root, stage, {
					Title = title, Subtitle = opts.Subtitle and tostring(opts.Subtitle), Lines = lines,
					Alive = alive, Skipped = function() return skip end,
					Tick = function() if audio then Sounds:Play("Type", { Volume = 0.15 }) end end,
				})
				if not alive() then return end
				if not booted then warn("[IvoryUI] boot screen error: " .. tostring(bootErr)) end
				local bootBack, bootView = root:FindFirstChild("BootBack"), stage:FindFirstChild("Boot")
				if bootBack then bootBack:Destroy() end
				if bootView then bootView:Destroy() end
			end
			local waited = os.clock()
			while alive() and not soundsReady and os.clock() - waited < 2.5 do task.wait() end
			if not alive() then return end

			local logo = buildTitle(stage, title, titleFont)
			local clock, waiting = 0, 0
			table.insert(connections, RunService.RenderStepped:Connect(function(dt)
				clock += dt
				waiting += dt
				if waiting >= 1 / 32 then -- about 30 times a second is enough for the background
					animate(clock, waiting)
					waiting = 0
				end
			end))

			-- 1. the title in small spaced letters; it doubles and flips, flashes up big in
			-- its own font, scatters, and goes dark ---------------------------------------
			play("LoadBoot")
			tween(shade, 0.3, { BackgroundColor3 = Color3.fromRGB(28, 27, 32) })
			local glitch = frame(stage, { Name = "Glitch", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
			local letters, count = {}, utf8.len(title) or #title
			local shown = math.min(count, 28)
			for layer = 1, 2 do
				local i = 0
				for _, code in utf8.codes(utf8.len(title) and title or "LOADING") do
					i += 1
					if i > shown then break end
					local char = utf8.char(code)
					local holder = frame(glitch, { Size = UDim2.fromOffset(40, 40), AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, Visible = false })
					-- red and cyan copies a few pixels apart: a cheap color split
					text(holder, char, 32, Theme.Font, { TextColor3 = Color3.fromRGB(255, 92, 80), TextTransparency = 0.35, Position = UDim2.fromOffset(-2, 0) })
					text(holder, char, 32, Theme.Font, { TextColor3 = Color3.fromRGB(90, 220, 235), TextTransparency = 0.35, Position = UDim2.fromOffset(2, 0) })
					text(holder, char, 32, Theme.Font)
					table.insert(letters, { holder, i - (shown + 1) / 2, layer })
				end
			end
			local ghosts = {}
			for i = 1, 3 do
				ghosts[i] = text(glitch, title, logo.Size, titleFont, {
					Visible = false, Position = UDim2.fromOffset(({ -4, 4, 0 })[i], TITLE_Y - STAGE_H / 2), TextColor3 = ({ Color3.fromRGB(255, 120, 100), Color3.fromRGB(120, 220, 230), IVORY })[i],
				})
			end
			local spacing = math.min(58, 640 / shown)
			local t0 = os.clock()
			while alive() and not skip and os.clock() - t0 < 1.4 do
				local t = os.clock() - t0
				local calm, big, wide, dark = t < 0.4, t > 0.85 and t < 1.1, t >= 1 and t < 1.22, t >= 1.22
				local dim = t > 0.68 and t <= 0.85
				if t > 0.68 then shade.BackgroundColor3 = Color3.fromRGB(37, 33, 34) end
				for _, l in ipairs(letters) do
					local second = l[3] == 2
					l[1].Visible = not dark and (calm and not second or dim and not second and math.random() < 0.4 or not calm and not dim and math.random() > (second and 0.35 or 0.1))
					local jitter = (calm or dim) and 0 or 1
					l[1].Position = UDim2.fromOffset(
						STAGE_W / 2 + l[2] * spacing * (wide and (second and 1 or 1.5) or 1) + (second and rand(8, 24) or rand(-7, 7)) * jitter,
						TITLE_Y + rand(-3, 3) * l[3] * jitter
					)
					l[1].Rotation = jitter == 1 and math.random() < 0.3 and 180 or 0
				end
				for _, g in ipairs(ghosts) do g.Visible = big end
				task.wait(0.055)
			end
			glitch:Destroy()
			if not alive() then return end

			-- 2. white blocks, then the title --------------------------------------------
			play("LoadReveal")
			tween(shade, 1.6, { BackgroundTransparency = 1 }, Enum.EasingStyle.Sine)
			local block = logo.H * 0.5
			for _ = 1, 3 do
				local blocks = frame(stage, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
				for col = 0, math.ceil(logo.W / block) - 1 do
					for row = 0, 1 do
						if math.random() < 0.45 then
							frame(blocks, {
								Position = UDim2.fromOffset(STAGE_W / 2 - logo.W / 2 + col * block, TITLE_Y - block + row * block),
								Size = UDim2.fromOffset(block + 1, block + 1),
							})
						end
					end
				end
				pause(0.085)
				blocks:Destroy()
				if not alive() then return end
			end
			logo.Holder.Visible = true
			for _, l in ipairs(logo.Split) do tween(l, 1, { TextTransparency = 1, Position = UDim2.fromOffset(0, 0) }, Enum.EasingStyle.Sine) end
			local line = frame(stage, {
				AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromOffset(STAGE_W / 2, TITLE_Y + logo.H / 2), Size = UDim2.fromOffset(0, 2), BackgroundColor3 = GOLD, BackgroundTransparency = 0.15,
			})
			create("UIGradient", { Parent = line, Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0), NumberSequenceKeypoint.new(0.8, 0), NumberSequenceKeypoint.new(1, 1),
			}) })
			tween(line, 0.9, { Size = UDim2.fromOffset(STAGE_W + 120, 2) })
			if opts.Subtitle then
				local sub = text(stage, tostring(opts.Subtitle), 18, Theme.Font, {
					Position = UDim2.fromOffset(0, TITLE_Y - logo.H / 2 - 34), Size = UDim2.fromOffset(STAGE_W, 24),
				})
				create("UIStroke", { Color = INK, Transparency = 0.5, Parent = sub })
				typewrite(sub, 0.03)
			end
			if opts.Footer then
				text(stage, tostring(opts.Footer), 14, Theme.Font, {
					Position = UDim2.fromOffset(0, 538), Size = UDim2.fromOffset(STAGE_W, 20), TextTransparency = 0.1,
				})
			end
			-- settle: bursts of pixels right after it lands, then one now and then
			task.spawn(function()
				for i = 1, 6 do
					if not alive() then return end
					local burst = logo.Glitch(16 - i * 2)
					task.wait(0.06)
					burst:Destroy()
				end
				while alive() do
					task.wait(rand(1.2, 3.2))
					for _ = 1, 3 do
						if not alive() then return end
						local burst = logo.Glitch(math.random(2, 7))
						task.wait(0.05)
						burst:Destroy()
					end
				end
			end)
			if sounds.LoadAmbience and Sounds.Enabled and opts.Ambience ~= false then
				sounds.LoadAmbience:Play()
				tween(sounds.LoadAmbience, 2, { Volume = Sounds.Registry.LoadAmbience.Volume * Sounds.MasterVolume }, Enum.EasingStyle.Linear)
			end
			if not pause(0.45) then return end

			-- 3. loading bar ---------------------------------------------------------
			local BAR = 264
			local bar = frame(stage, {
				Name = "Bar", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(STAGE_W / 2, PROMPT_Y), Size = UDim2.fromOffset(0, 1), BackgroundTransparency = 0.45,
			})
			for i = 0, 1 do -- a dot at each end
				local e = dot(bar, i, 0.5, 6, IVORY, 0)
				create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = e })
			end
			-- torn scan lines around the text
			local noise = {}
			for i = 1, IS_TOUCH and 8 or 18 do noise[i] = frame(stage, { Size = UDim2.fromOffset(0, 1), BackgroundTransparency = 1 }) end
			task.spawn(function()
				while alive() do
					for _, n in ipairs(noise) do
						local dir = math.random() < 0.5 and -1 or 1
						n.AnchorPoint = Vector2.new(0.5, 0)
						n.Position = UDim2.fromOffset(STAGE_W / 2 + dir * rand(40, 118), PROMPT_Y - 18 + math.random(0, 6) * 2)
						n.Size = UDim2.fromOffset(rand(8, 46), 1)
						n.BackgroundTransparency = rand(0.45, 0.95)
					end
					task.wait(0.07)
				end
			end)
			tween(bar, 0.35, { Size = UDim2.fromOffset(BAR, 1) })
			local fill = frame(bar, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.new(0, 0, 0, 3) })
			local head = frame(bar, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(6, 6), Rotation = 45 })
			local status = text(stage, "", 18, Theme.Font, {
				Position = UDim2.fromOffset(STAGE_W / 2 - BAR, PROMPT_Y - 25), Size = UDim2.fromOffset(BAR * 2, 24),
			})
			local percent = text(stage, "0%", 14, Theme.Font, {
				Position = UDim2.fromOffset(STAGE_W / 2 - BAR, PROMPT_Y + 8), Size = UDim2.fromOffset(BAR * 2, 20), TextTransparency = 0.3,
			})
			-- text appears behind a few scrambled characters
			local token = 0
			local function decode(str)
				token += 1
				local mine = token
				local n = utf8.len(str)
				if not n then status.Text = str return end
				task.spawn(function()
					for i = 0, n do
						if mine ~= token or not alive() then return end
						local noise = {}
						for j = 1, math.min(5, n - i) do noise[j] = NOISE[math.random(#NOISE)] end
						status.Text = str:sub(1, utf8.offset(str, i + 1) - 1) .. table.concat(noise)
						if i % 2 == 0 and audio then Sounds:Play("Type", { Volume = 0.15 }) end
						task.wait(0.025)
					end
				end)
			end

			local minTime, maxTime = math.max(0.1, tonumber(opts.MinTime) or 1.6), tonumber(opts.MaxTime) or 30
			local value, current = 0, 0
			while alive() and value < 1 do
				local dt = RunService.RenderStepped:Wait()
				local late = os.clock() - started > maxTime -- a stuck step never locks the screen
				local target = late and 1 or doneSteps / #steps
				-- creep a little into the running step so the bar never looks frozen
				local limit = target >= 1 and 1 or target + 0.6 / #steps
				value = math.min(value + dt / (skip and 0.25 or minTime), math.max(value, limit))
				local index = math.clamp(math.floor(value * #steps) + 1, 1, #steps)
				if index ~= current then
					current = index
					decode(steps[index][1])
				end
				fill.Size = UDim2.new(value, 0, 0, 3)
				head.Position = UDim2.fromScale(value, 0.5)
				percent.Text = math.floor(value * 100) .. "%"
			end
			if not alive() then return end

			-- 4. press any button ------------------------------------------------------
			if opts.WaitForInput ~= false then
				tween(percent, 0.25, { TextTransparency = 1 })
				tween(fill, 0.4, { BackgroundTransparency = 0, Size = UDim2.new(1, 0, 0, 1) })
				tween(head, 0.3, { BackgroundTransparency = 1 })
				decode(prompt)
				ready = true
				-- starts by itself after a while, so unattended scripts don't hang here
				local timeout = opts.Timeout
				if timeout == nil then timeout = 15 end
				local t = os.clock()
				while alive() and not pressed and not (timeout and os.clock() - t > timeout) do
					RunService.RenderStepped:Wait()
					local e = os.clock() - t
					if e > 0.8 then status.TextTransparency = 0.3 - 0.3 * math.cos((e - 0.8) * 3) end
				end
			else
				pause(0.35)
			end
			if not alive() then return end

			-- 5. out: the title breaks up, then blocks cover the screen and clear away ----
			play("LoadStart")
			token += 1
			status.Text, status.TextTransparency = opts.WaitForInput ~= false and prompt or steps[#steps][1], 0
			if sounds.LoadAmbience then tween(sounds.LoadAmbience, 0.7, { Volume = 0 }, Enum.EasingStyle.Linear) end
			for i = 1, 4 do
				local burst = logo.Glitch(8 + i * 8)
				status.Visible = i % 2 == 0
				task.wait(0.05)
				burst:Destroy()
				if not alive() then return end
			end
			local cover = frame(gui, { Name = "Cover", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 10 })
			local tiles, COLS, ROWS = {}, 12, 7
			for col = 0, COLS - 1 do
				for row = 0, ROWS - 1 do
					table.insert(tiles, frame(cover, {
						Position = UDim2.fromScale(col / COLS, row / ROWS), Size = UDim2.new(1 / COLS, 1, 1 / ROWS, 1), Visible = false,
						BackgroundColor3 = math.random() < 0.12 and TAN or IVORY,
					}))
				end
			end
			for pass = 1, 2 do
				for i = #tiles, 2, -1 do
					local j = math.random(i)
					tiles[i], tiles[j] = tiles[j], tiles[i]
				end
				for i, tile in ipairs(tiles) do
					tile.Visible = pass == 1
					if i % 7 == 0 then
						RunService.RenderStepped:Wait()
						if not alive() then return end
					end
				end
				root.Visible = false
				root.Modal = false
			end
			-- let the last sound ring out after the screen is gone
			local last = sounds.LoadStart
			if last then
				sounds.LoadStart = nil
				Debris:AddItem(last, 4)
			end
		end

		-- a broken animation must never stop your script
		local ok, err = pcall(show)
		if not ok and open then warn("[IvoryUI] loading screen error: " .. tostring(err)) end
		if open then close() end
		-- unloaded (or the script was run again) while this was up: the old run stops here
		if self.Unloaded then coroutine.yield() end
		-- closed early or failed: still wait for your steps
		while doneSteps < #steps and os.clock() - started < (tonumber(opts.MaxTime) or 30) and not self.Unloaded do task.wait() end
		if type(opts.Callback) == "function" then safeCall(opts.Callback) end
		return ok
	end
end

--------------------------------------------------------------------------------
-- Running a script again: shut down the previous copy (its windows, and every
-- Library:OnUnload callback) before this copy is used.
--------------------------------------------------------------------------------
do
	local ok, env = pcall(function() return getgenv and getgenv() end)
	if ok and type(env) == "table" then
		local old = rawget(env, "__IvoryUI")
		if old and old ~= Library and type(old.Destroy) == "function" then
			local okOld, err = pcall(old.Destroy, old)
			if not okOld then warn("[IvoryUI] couldn't unload the previous copy: " .. tostring(err)) end
		end
		env.__IvoryUI = Library
	end
end

-- Locked elements ---------------------------------------------------------------
-- Any Button / Toggle / Slider / Dropdown / Textbox / Keybind can be locked: it stays
-- visible, but a striped cover sits on top so it can't be clicked, dragged or typed in.
--   Tab:AddButton({ Text = "Sea 2", Locked = true, LockedText = "UNDER DEVELOPMENT",
--                   LockedReason = "Not finished yet." })
--   element:SetLocked(true [, text, reason])   element:SetLocked(false)   element:IsLocked()
-- Clicking a locked element shows LockedReason as a notification (when given).
local function attachLock(el, opts)
	if type(el) ~= "table" or typeof(el.Instance) ~= "Instance" then return el end
	local row = el.Instance
	local cover, coverText
	local reason = opts.LockedReason
	function el:SetLocked(on, text, why)
		if why ~= nil then reason = why end
		if not on then
			if cover then cover.Visible = false end
			return self
		end
		if not cover then
			cover = create("TextButton", {
				Name = "IvoryLock", AutoButtonColor = false, Active = true, Text = "",
				BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.35, BorderSizePixel = 0,
				Size = UDim2.fromScale(1, 1), ZIndex = 50, Parent = row,
			})
			create("UIGradient", {
				Rotation = 90,
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 0.45),
				}),
				Parent = cover,
			})
			coverText = create("TextLabel", {
				BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.new(1, -24, 1, 0),
				FontFace = Theme.FontBold, TextSize = 12, TextColor3 = Theme.TextLight,
				TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 51, Parent = cover,
			})
			cover.MouseButton1Click:Connect(function()
				Sounds:Play("Close")
				if reason and reason ~= "" then
					Library:Notify({ Title = "Locked", Text = reason, Duration = 4 })
				end
			end)
		end
		coverText.Text = "\u{25C6} " .. string.upper(text or opts.LockedText or "Locked")
		cover.Visible = true
		return self
	end
	function el:IsLocked()
		return cover ~= nil and cover.Visible
	end
	if opts.Locked then el:SetLocked(true) end
	return el
end
-- Locked tabs -------------------------------------------------------------------
-- A whole tab can be locked: its sidebar button gets a "◆ LOCKED" badge and can't be
-- opened (clicking it shows the reason). If it is the open tab, the first unlocked
-- tab opens instead.
--   tab:SetLocked(true [, text, reason])   tab:SetLocked(false)   tab:IsLocked()
function Tab:SetLocked(on, text, why)
	self.Locked = on and true or false
	if why ~= nil then self.LockedReason = why end
	local btn = self.Button
	if typeof(btn) ~= "Instance" then return self end
	if not self._lockBadge then
		self._lockBadge = create("TextLabel", {
			Name = "IvoryTabLock", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0),
			Size = UDim2.fromOffset(74, 18), BackgroundColor3 = Theme.Dark, BackgroundTransparency = 0.1,
			BorderSizePixel = 0, FontFace = Theme.FontBold, TextSize = 11, TextColor3 = Theme.TextLight,
			ZIndex = 6, Parent = btn,
		})
	end
	self._lockBadge.Text = "\u{25C6} " .. string.upper(text or "Locked")
	self._lockBadge.Visible = self.Locked
	btn.BackgroundTransparency = self.Locked and 0.35 or 0
	local window = self.Window
	if self.Locked and window and window.ActiveTab == self then
		for _, other in ipairs(window.Tabs) do
			if other ~= self and not other.Locked then
				window:SelectTab(other)
				break
			end
		end
	end
	return self
end
function Tab:IsLocked()
	return self.Locked == true
end

for _, name in ipairs({ "AddButton", "AddToggle", "AddSlider", "AddDropdown", "AddTextbox", "AddKeybind" }) do
	local orig = Tab[name]
	if orig then
		Tab[name] = function(self, opts, ...)
			return attachLock(orig(self, opts, ...), type(opts) == "table" and opts or {})
		end
	end
end

return Library
