--[[
	LARP UI Library
	Usage:
		local Library = loadstring(readfile("LARPUI.lua"))()   -- executor
		local Library = require(path.to.LARPUI)                 -- studio
		local Window = Library:CreateWindow({ Title = "LARP", Build = "Early Build" }) -- Build: watermark tag, code-only
		local Panel = Window:AddTab("Visuals"):AddPanel("ESP")
		Panel:AddToggle({ Name = "ESP", Default = true, Module = true, Flag = "ESP", Callback = function(v) end })
		Window:AddSettingsTab("Settings") -- built-in customization + configs (call last)
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local TeleportService = game:GetService("TeleportService")
local MarketplaceService = game:GetService("MarketplaceService")

local LocalPlayer = Players.LocalPlayer

local Library = {
	Name = "LARP",
	Flags = {},
	Elements = {},
	ToggleKey = Enum.KeyCode.RightShift,
	ConfigFolder = "LARP",
	DefaultImage = "rbxassetid://125381521178915", -- character image used when CreateWindow gets no Image
	Features = { MultiDropdown = true }, -- scripts can check what this version supports
	Theme = {
		Accent = Color3.fromRGB(134, 125, 224),
		Background = Color3.fromRGB(29, 29, 43),
		Element = Color3.fromRGB(40, 40, 58),
		Text = Color3.fromRGB(240, 240, 250),
		SubText = Color3.fromRGB(135, 135, 160),
		Stroke = Color3.fromRGB(12, 12, 20),
		Font = Enum.Font.SourceSans,
		TitleFont = Enum.Font.Garamond,
		TextSize = 14,
		RowHeight = 18,
	},
	Settings = {
		Animations = true,
		Notifications = true,
		Blur = false,
		RainbowAccent = false,
		RainbowSpeed = 3,
		Scale = 1,
		Transparency = 0.05,
		PanelWidth = 190,
		TabSide = "Top", -- tab buttons: "Top", "Bottom", "Left", "Right"
		MenuAnimation = "Pop", -- open/close animation: "Pop", "Zoom", "Slide", "Drop", "None"
		Snow = true, -- snowfall behind the panels while the menu is open
		SnowAmount = 60,
		SnowSpeed = 1,
		Watermark = true,
		WatermarkFPS = true,
		WatermarkPing = true,
		ArrayList = true,
		ArrayTitle = true,
		ArraySide = "Right",
		ShowImage = true,
		ImageSize = 260,
		ImageOpacity = 1,
		ImageFade = 0.35,
		ImageFloat = true,
		ImageGlow = true,
		ImageHideWithMenu = false,
		MobileButton = UserInputService.TouchEnabled,
	},
	PresetOrder = { "LARP", "Midnight", "Crimson", "Ocean", "Mint", "Sakura", "Mono" },
	Presets = {
		LARP = { Accent = Color3.fromRGB(134, 125, 224), Background = Color3.fromRGB(29, 29, 43), Element = Color3.fromRGB(40, 40, 58), Text = Color3.fromRGB(240, 240, 250), SubText = Color3.fromRGB(135, 135, 160), Stroke = Color3.fromRGB(12, 12, 20) },
		Midnight = { Accent = Color3.fromRGB(90, 140, 255), Background = Color3.fromRGB(18, 20, 30), Element = Color3.fromRGB(30, 33, 48), Text = Color3.fromRGB(235, 240, 255), SubText = Color3.fromRGB(120, 130, 160), Stroke = Color3.fromRGB(8, 8, 14) },
		Crimson = { Accent = Color3.fromRGB(220, 60, 80), Background = Color3.fromRGB(28, 20, 24), Element = Color3.fromRGB(44, 30, 36), Text = Color3.fromRGB(245, 235, 238), SubText = Color3.fromRGB(160, 125, 135), Stroke = Color3.fromRGB(14, 8, 10) },
		Ocean = { Accent = Color3.fromRGB(50, 190, 220), Background = Color3.fromRGB(16, 28, 36), Element = Color3.fromRGB(26, 42, 54), Text = Color3.fromRGB(230, 245, 250), SubText = Color3.fromRGB(115, 150, 165), Stroke = Color3.fromRGB(6, 12, 16) },
		Mint = { Accent = Color3.fromRGB(80, 220, 160), Background = Color3.fromRGB(20, 30, 28), Element = Color3.fromRGB(30, 46, 42), Text = Color3.fromRGB(235, 250, 245), SubText = Color3.fromRGB(120, 160, 150), Stroke = Color3.fromRGB(8, 14, 12) },
		Sakura = { Accent = Color3.fromRGB(240, 140, 190), Background = Color3.fromRGB(34, 26, 34), Element = Color3.fromRGB(50, 38, 50), Text = Color3.fromRGB(250, 240, 248), SubText = Color3.fromRGB(170, 140, 160), Stroke = Color3.fromRGB(14, 10, 14) },
		Mono = { Accent = Color3.fromRGB(200, 200, 200), Background = Color3.fromRGB(22, 22, 22), Element = Color3.fromRGB(36, 36, 36), Text = Color3.fromRGB(240, 240, 240), SubText = Color3.fromRGB(130, 130, 130), Stroke = Color3.fromRGB(6, 6, 6) },
	},
	-- Watermark build tag colors (lowercase name -> color); other tags use the accent color
	BuildColors = {
		["private build"] = Color3.fromRGB(235, 80, 90),
		["developer build"] = Color3.fromRGB(235, 80, 90),
		["early build"] = Color3.fromRGB(245, 165, 60),
		["public early build"] = Color3.fromRGB(245, 200, 70),
		["beta"] = Color3.fromRGB(245, 200, 70),
		["public build"] = Color3.fromRGB(90, 210, 120),
		["fully released"] = Color3.fromRGB(90, 210, 120),
		["release"] = Color3.fromRGB(90, 210, 120),
	},
	Fonts = { "SourceSans", "SourceSansBold", "Gotham", "GothamMedium", "GothamBold", "Roboto", "RobotoMono", "Ubuntu", "Code", "Arial", "Nunito", "Montserrat", "Oswald", "Highway", "Jura", "Michroma", "Arcade", "FredokaOne" },
	_themed = {},
	_texts = {},
	_transparent = {},
	_scales = {},
	_refresh = {},
	_connections = {},
	_panels = {},
	_z = 1,
}

local Theme = Library.Theme
local Settings = Library.Settings

local Window = {}
Window.__index = Window
local Tab = {}
Tab.__index = Tab
local Panel = {}
Panel.__index = Panel

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------
local function create(class, props, children)
	local inst = Instance.new(class)
	for k, v in pairs(props or {}) do
		if k ~= "Parent" then
			inst[k] = v
		end
	end
	for _, child in ipairs(children or {}) do
		child.Parent = inst
	end
	if props and props.Parent then
		inst.Parent = props.Parent
	end
	return inst
end

-- Running tweens per object. A new tween replaces the old one, and theme changes cancel
-- color tweens so a half-finished animation can't paint the previous theme color back.
local activeTweens = setmetatable({}, { __mode = "k" })
local COLOR_PROPS = { BackgroundColor3 = true, TextColor3 = true, ImageColor3 = true, Color = true }

local function tween(obj, props, t)
	local running = activeTweens[obj]
	if running then
		running.Tween:Cancel()
		activeTweens[obj] = nil
	end
	if Settings.Animations then
		local tw = TweenService:Create(obj, TweenInfo.new(t or 0.12, Enum.EasingStyle.Quad), props)
		local entry = { Tween = tw, Props = props }
		activeTweens[obj] = entry
		tw.Completed:Connect(function()
			if activeTweens[obj] == entry then
				activeTweens[obj] = nil
			end
		end)
		tw:Play()
	else
		for k, v in pairs(props) do
			obj[k] = v
		end
	end
end

local function cancelColorTweens()
	for obj, entry in pairs(activeTweens) do
		for prop in pairs(entry.Props) do
			if COLOR_PROPS[prop] then
				entry.Tween:Cancel()
				activeTweens[obj] = nil
				-- finish instantly; the theme sweep / refresh below then repaints with the new colors
				for k, v in pairs(entry.Props) do
					pcall(function()
						obj[k] = v
					end)
				end
				break
			end
		end
	end
end

-- Binds obj[prop] to Theme[key] so it updates when the theme changes
local function theme(obj, prop, key)
	table.insert(Library._themed, { obj, prop, key })
	obj[prop] = Theme[key]
	return obj
end

local function registerText(obj, delta)
	table.insert(Library._texts, { obj, delta or 0 })
	obj.Font = Theme.Font
	obj.TextSize = Theme.TextSize + (delta or 0)
	return obj
end

local function transparent(obj)
	table.insert(Library._transparent, obj)
	obj.BackgroundTransparency = Settings.Transparency
	return obj
end

local function scaled(obj)
	local scale = create("UIScale", { Scale = Settings.Scale, Parent = obj })
	table.insert(Library._scales, scale)
	return obj
end

local function sweep(list, fn)
	for i = #list, 1, -1 do
		local entry = list[i]
		local obj = type(entry) == "table" and entry[1] or entry
		if obj.Parent == nil then
			table.remove(list, i)
		else
			fn(entry)
		end
	end
end

local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(Library._connections, c)
	return c
end

local function textLabel(props, color, delta)
	local base = { BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left }
	for k, v in pairs(props) do
		base[k] = v
	end
	local label = registerText(create("TextLabel", base), delta)
	if color ~= false then
		theme(label, "TextColor3", color or "Text")
	end
	return label
end

local SCROLL_W = 18 -- width reserved for the menu scroll strip on the right edge

local function isPress(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local function isMove(input)
	return input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch
end

-- InputObject positions exclude the top bar inset; our ScreenGui ignores it, so add it back.
local function toScreen(pos)
	local inset = GuiService:GetGuiInset()
	return Vector2.new(pos.X + inset.X, pos.Y + inset.Y)
end

-- Drags follow only the input that started them. A touch keeps the same InputObject
-- from Began to Ended, so other fingers (joystick, camera) can't move or end the drag.
-- Mouse drags start on MouseButton1 and move with MouseMovement, so they match by type.
local function sameDrag(owner, input)
	if owner.UserInputType == Enum.UserInputType.Touch then
		return input == owner
	end
	return input.UserInputType ~= Enum.UserInputType.Touch
end

local function bindDrag(target, onMove)
	local owner
	connect(target.InputBegan, function(input)
		if isPress(input) and not owner then
			owner = input
			onMove(toScreen(input.Position))
		end
	end)
	connect(UserInputService.InputChanged, function(input)
		if owner and isMove(input) and sameDrag(owner, input) then
			onMove(toScreen(input.Position))
		end
	end)
	connect(UserInputService.InputEnded, function(input)
		if owner and isPress(input) and sameDrag(owner, input) then
			owner = nil
		end
	end)
end

-- onTap(): called for a short touch tap that didn't move the frame (phones have no
-- right click). onMoved(): called once a drag actually moves the frame.
local function makeDraggable(handle, frame, onTap, onMoved)
	local owner, startInput, startPos, startTime, moved = nil, nil, nil, 0, false
	connect(handle.InputBegan, function(input)
		if isPress(input) and not owner then
			owner, startInput, startPos, startTime, moved = input, input.Position, frame.Position, os.clock(), false
			Library._z += 1
			frame.ZIndex = Library._z
		end
	end)
	connect(UserInputService.InputChanged, function(input)
		if owner and isMove(input) and sameDrag(owner, input) then
			local d = input.Position - startInput
			if not moved and math.abs(d.X) + math.abs(d.Y) >= 6 then
				moved = true
				if onMoved then
					onMoved()
				end
			end
			if moved then
				frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
			end
		end
	end)
	connect(UserInputService.InputEnded, function(input)
		if owner and isPress(input) and sameDrag(owner, input) then
			local wasTouch = owner.UserInputType == Enum.UserInputType.Touch
			owner = nil
			if onTap and wasTouch and not moved and os.clock() - startTime < 0.35 then
				onTap()
			end
		end
	end)
end

local function escapeRich(s)
	return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function textWidth(text, size)
	return TextService:GetTextSize(text, size, Theme.Font, Vector2.new(10000, 100)).X
end

local function register(o, element)
	if o.Flag then
		Library.Elements[o.Flag] = element
	end
end

--------------------------------------------------------------------------------
-- Executor environment helpers (all optional; falls back to plain Roblox APIs)
--------------------------------------------------------------------------------
local env = (getgenv and getgenv()) or _G

local function getParent()
	if gethui then
		local ok, hui = pcall(gethui)
		if ok and hui then
			return hui
		end
	end
	local ok, core = pcall(game.GetService, game, "CoreGui")
	return ok and core or LocalPlayer:WaitForChild("PlayerGui")
end

local function protect(gui)
	if syn and syn.protect_gui then
		pcall(syn.protect_gui, gui)
	elseif protectgui then
		pcall(protectgui, gui)
	end
end

local function hasFileSystem()
	return writefile and readfile and isfile and isfolder and makefolder and listfiles and true or false
end

-- Accepts "rbxassetid://..." or a path in the executor workspace folder (e.g. "larp.png")
function Library:GetAsset(image)
	if type(image) == "number" or (type(image) == "string" and image:match("^%d+$")) then
		return "rbxassetid://" .. image
	end
	if type(image) ~= "string" or image:find("^rbxasset") or image:find("^rbxthumb") or image:find("^https?://") then
		return image
	end
	local loader = getcustomasset or getsynasset
	if loader and isfile and isfile(image) then
		local ok, asset = pcall(loader, image)
		if ok then
			return asset
		end
	end
	return image
end

--------------------------------------------------------------------------------
-- Configs
--------------------------------------------------------------------------------
local function encode(v)
	local t = typeof(v)
	if t == "Color3" then
		return { __type = "Color3", value = v:ToHex() }
	elseif t == "EnumItem" then
		return { __type = "Enum", enum = tostring(v.EnumType), value = v.Name }
	end
	return v
end

local function decode(v)
	if type(v) == "table" and v.__type == "Color3" then
		return Color3.fromHex(v.value)
	elseif type(v) == "table" and v.__type == "Enum" then
		local ok, item = pcall(function()
			return Enum[v.enum][v.value]
		end)
		return ok and item or nil
	end
	return v
end

function Library:_configDir()
	local dir = self.ConfigFolder .. "/configs"
	if not isfolder(self.ConfigFolder) then
		makefolder(self.ConfigFolder)
	end
	if not isfolder(dir) then
		makefolder(dir)
	end
	return dir
end

local function panelKey(panel)
	return panel.Tab.Name .. "/" .. panel.Container.Name
end

-- Every flag value + panel positions / collapsed state + open tab
function Library:_serialize()
	local data = {}
	for flag, value in pairs(self.Flags) do
		data[flag] = encode(value)
	end
	local layout = {}
	for _, panel in ipairs(self._panels) do
		local pos = panel.Container.Position
		layout[panelKey(panel)] = {
			x = pos.X.Offset,
			y = pos.Y.Offset,
			collapsed = not panel.Frame.Visible,
			moved = panel.Tab.UserMoved == true, -- false: auto layout may re-place it
		}
	end
	if self.Window and self.Window.ActiveTab then
		layout.__tab = self.Window.ActiveTab.Name
	end
	data.__layout = layout
	return data
end

function Library:_apply(data)
	-- The preset recolors every theme picker, so it goes first and saved custom colors win
	local preset = self.Elements.LARP_ThemePreset
	if preset and data.LARP_ThemePreset ~= nil then
		pcall(preset.Set, preset, decode(data.LARP_ThemePreset))
	end
	for flag, raw in pairs(data) do
		local element = flag ~= "__layout" and flag ~= "LARP_ThemePreset" and self.Elements[flag]
		if element then
			pcall(element.Set, element, decode(raw))
		end
	end
	local layout = data.__layout
	if type(layout) == "table" then
		local unsaved, tabKeep = {}, {}
		for _, panel in ipairs(self._panels) do
			local saved = layout[panelKey(panel)]
			if type(saved) == "table" then
				panel.Container.Position = UDim2.fromOffset(saved.x or 0, saved.y or 0)
				panel:SetCollapsed(saved.collapsed == true)
				-- keep a hand-arranged tab as saved. Configs from before auto layout have no
				-- "moved" field: keep them too, unless a panel would sit off this screen
				local keep = saved.moved
				if keep == nil then
					local camera = workspace.CurrentCamera
					local viewW = camera and camera.ViewportSize.X or 1920
					keep = (saved.x or 0) + panel.Container.Size.X.Offset * Settings.Scale <= viewW
				end
				tabKeep[panel.Tab] = tabKeep[panel.Tab] ~= false and keep == true
			else
				unsaved[#unsaved + 1] = panel
			end
		end
		-- Panels with no saved slot would spawn on top of restored ones: place them
		-- to the right of the rightmost panel in their tab instead
		local tabRight = {}
		for _, panel in ipairs(self._panels) do
			if layout[panelKey(panel)] ~= nil then
				local width = panel.Container.AbsoluteSize.X
				if width <= 0 then
					width = panel.Container.Size.X.Offset * Settings.Scale
				end
				local right = panel.Container.Position.X.Offset + width
				if not tabRight[panel.Tab] or right > tabRight[panel.Tab] then
					tabRight[panel.Tab] = right
				end
			end
		end
		for _, panel in ipairs(unsaved) do
			local x = (tabRight[panel.Tab] or 4) + 6
			panel.Container.Position = UDim2.fromOffset(x, 40)
			local width = panel.Container.AbsoluteSize.X
			if width <= 0 then
				width = panel.Container.Size.X.Offset * Settings.Scale
			end
			tabRight[panel.Tab] = x + width
		end
		local window = self.Window
		for tab, keep in pairs(tabKeep) do
			tab.UserMoved = keep
		end
		if window then
			window:_scheduleLayout() -- re-places the tabs that aren't kept as saved
		end
		if window and layout.__tab then
			for _, t in ipairs(window.Tabs) do
				if t.Name == layout.__tab then
					window:SelectTab(t, true)
				end
			end
		end
	end
end

local function readJson(path)
	if not isfile(path) then
		return nil, "Config not found"
	end
	local ok, data = pcall(function()
		return HttpService:JSONDecode(readfile(path))
	end)
	if not ok or type(data) ~= "table" then
		return nil, "Config is corrupted"
	end
	return data
end

function Library:SaveConfig(name)
	if not hasFileSystem() then
		return false, "Executor has no file functions"
	end
	local ok, err = pcall(writefile, self:_configDir() .. "/" .. name .. ".json", HttpService:JSONEncode(self:_serialize()))
	return ok, err
end

function Library:LoadConfig(name)
	if not hasFileSystem() then
		return false, "Executor has no file functions"
	end
	local data, err = readJson(self:_configDir() .. "/" .. name .. ".json")
	if not data then
		return false, err
	end
	self:_apply(data)
	return true
end

--------------------------------------------------------------------------------
-- Auto save: remembers everything the user changed, restored on next execute
--------------------------------------------------------------------------------
function Library:_autoSavePath()
	self:_configDir()
	return self.ConfigFolder .. "/autosave.json"
end

function Library:IsAutoSaveEnabled()
	if not hasFileSystem() then
		return false
	end
	local path = self.ConfigFolder .. "/autosave_enabled.txt"
	return not isfile(path) or readfile(path) ~= "false"
end

function Library:SetAutoSaveEnabled(enabled)
	self._autoSave = enabled
	if hasFileSystem() then
		self:_configDir()
		pcall(writefile, self.ConfigFolder .. "/autosave_enabled.txt", enabled and "true" or "false")
	end
end

function Library:AutoSaveNow()
	if not hasFileSystem() then
		return false, "Executor has no file functions"
	end
	local ok, json = pcall(HttpService.JSONEncode, HttpService, self:_serialize())
	if not ok then
		return false, json
	end
	self._lastAutoSave = json
	return pcall(writefile, self:_autoSavePath(), json)
end

function Library:LoadAutoSave()
	if not hasFileSystem() then
		return false
	end
	local data = readJson(self:_autoSavePath())
	if not data then
		return false
	end
	self:_apply(data)
	return true
end

function Library:ClearAutoSave()
	if hasFileSystem() and delfile and isfile(self:_autoSavePath()) then
		pcall(delfile, self:_autoSavePath())
	end
end

function Library:DeleteConfig(name)
	if not hasFileSystem() or not delfile then
		return false, "Executor has no file functions"
	end
	local path = self:_configDir() .. "/" .. name .. ".json"
	if not isfile(path) then
		return false, "Config not found"
	end
	return pcall(delfile, path)
end

function Library:ListConfigs()
	local list = {}
	if hasFileSystem() then
		for _, path in ipairs(listfiles(self:_configDir())) do
			local name = path:match("([^/\\]+)%.json$")
			if name then
				table.insert(list, name)
			end
		end
	end
	return list
end

function Library:GetAutoload()
	if hasFileSystem() then
		local path = self.ConfigFolder .. "/autoload.txt"
		if isfile(path) then
			local name = readfile(path)
			return name ~= "" and name or nil
		end
	end
	return nil
end

function Library:SetAutoload(name)
	if not hasFileSystem() then
		return false, "Executor has no file functions"
	end
	self:_configDir()
	return pcall(writefile, self.ConfigFolder .. "/autoload.txt", name or "")
end

--------------------------------------------------------------------------------
-- Color picker (shared by AddColorPicker and AddToggle{Color=...})
--------------------------------------------------------------------------------
local function buildColorPicker(panel, row, o)
	local picker = { Value = o.Default or Color3.new(1, 1, 1) }
	local h, s, v = picker.Value:ToHSV()

	local swatch = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0),
		Size = UDim2.fromOffset(22, 10),
		BackgroundColor3 = picker.Value,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Parent = row,
	})
	theme(create("UIStroke", { Parent = swatch }), "Color", "Stroke")

	local holder = create("Frame", {
		Size = UDim2.new(1, 0, 0, 110),
		BorderSizePixel = 0,
		Visible = false,
		LayoutOrder = panel:_next(),
		Parent = panel.Frame,
	})
	theme(holder, "BackgroundColor3", "Element")
	transparent(holder)

	local sv = create("TextButton", {
		Position = UDim2.fromOffset(6, 6),
		Size = UDim2.new(1, -34, 1, -12),
		BackgroundColor3 = Color3.fromHSV(h, 1, 1),
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Parent = holder,
	})
	create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = sv }, {
		create("UIGradient", { Transparency = NumberSequence.new(0, 1) }),
	})
	create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Parent = sv }, {
		create("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }),
	})
	local svCursor = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(4, 4),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = sv,
	}, { create("UIStroke", { Color = Color3.new(0, 0, 0) }) })

	local keypoints = {}
	for i = 0, 6 do
		keypoints[#keypoints + 1] = ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(i / 6, 1, 1))
	end
	local hue = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 6),
		Size = UDim2.new(0, 16, 1, -12),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Parent = holder,
	}, { create("UIGradient", { Rotation = 90, Color = ColorSequence.new(keypoints) }) })
	local hueCursor = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Parent = hue,
	}, { create("UIStroke", { Color = Color3.new(0, 0, 0) }) })

	local function update(fire)
		picker.Value = Color3.fromHSV(h, s, v)
		sv.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
		swatch.BackgroundColor3 = picker.Value
		svCursor.Position = UDim2.fromScale(s, 1 - v)
		hueCursor.Position = UDim2.fromScale(0, h)
		if o.Flag then
			Library.Flags[o.Flag] = picker.Value
		end
		if fire ~= false and o.Callback then
			task.spawn(o.Callback, picker.Value)
		end
	end

	bindDrag(sv, function(p)
		s = math.clamp((p.X - sv.AbsolutePosition.X) / sv.AbsoluteSize.X, 0, 1)
		v = 1 - math.clamp((p.Y - sv.AbsolutePosition.Y) / sv.AbsoluteSize.Y, 0, 1)
		update()
	end)
	bindDrag(hue, function(p)
		h = math.clamp((p.Y - hue.AbsolutePosition.Y) / hue.AbsoluteSize.Y, 0, 1)
		update()
	end)
	connect(swatch.MouseButton1Click, function()
		holder.Visible = not holder.Visible
	end)

	function picker:Set(color)
		h, s, v = color:ToHSV()
		update()
	end

	register(o, picker)
	update(o.FireOnStart == true)
	return picker
end

--------------------------------------------------------------------------------
-- Panel (a draggable column like "ESP", "Chams", "Cursor"...)
--------------------------------------------------------------------------------
function Panel:_next()
	self.Order += 1
	return self.Order
end

-- element = true gives the row the "Element" background (dropdown boxes, buttons, textboxes)
function Panel:_row(class, element, props)
	local base = {
		Size = UDim2.new(1, 0, 0, Theme.RowHeight),
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		LayoutOrder = self:_next(),
		Parent = self.Frame,
	}
	if class == "TextButton" then
		base.AutoButtonColor = false
		base.Text = ""
	end
	for k, v in pairs(props or {}) do
		base[k] = v
	end
	local row = create(class, base)
	if element then
		theme(row, "BackgroundColor3", "Element")
		transparent(row)
	end
	return row
end

function Panel:SetCollapsed(collapsed)
	self.Frame.Visible = not collapsed
end

function Panel:AddLabel(text)
	local row = self:_row("Frame")
	local label = textLabel({
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -12, 1, 0),
		Text = text,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = row,
	}, "SubText")
	return {
		Set = function(_, t)
			label.Text = t
		end,
		SetVisible = function(_, v)
			row.Visible = v and true or false
		end,
	}
end

-- Panel:AddImage({ Image = "rbxassetid://123", Height = 80 }) -> :Set(image), :SetHeight(px)
function Panel:AddImage(o)
	o = o or {}
	local row = self:_row("Frame", false, { Size = UDim2.new(1, 0, 0, o.Height or 80) })
	local image = create("ImageLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -8, 1, -6),
		BackgroundTransparency = 1,
		Image = o.Image or "",
		ScaleType = Enum.ScaleType.Fit,
		Parent = row,
	})
	return {
		Image = image,
		Set = function(_, img)
			img = tostring(img or "")
			if tonumber(img) then
				img = "rbxassetid://" .. img
			end
			if image.Image ~= img then
				image.Image = img
			end
		end,
		SetHeight = function(_, h)
			row.Size = UDim2.new(1, 0, 0, h)
		end,
		SetVisible = function(_, v)
			row.Visible = v and true or false
		end,
	}
end

function Panel:AddToggle(o)
	o = o or {}
	local window = self.Window
	local toggle = { Value = o.Default == true }

	local row = self:_row("TextButton")
	local label = textLabel({
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -12, 1, 0),
		Text = o.Name or "Toggle",
		Parent = row,
	}, false)

	local function render(instant)
		local rowProps = { BackgroundColor3 = Theme.Accent, BackgroundTransparency = toggle.Value and 0 or 1 }
		local textProps = { TextColor3 = toggle.Value and Theme.Text or Theme.SubText }
		if instant then
			row.BackgroundColor3, row.BackgroundTransparency = rowProps.BackgroundColor3, rowProps.BackgroundTransparency
			label.TextColor3 = textProps.TextColor3
		else
			tween(row, rowProps)
			tween(label, textProps)
		end
	end

	function toggle:Set(value)
		self.Value = value and true or false
		if o.Flag then
			Library.Flags[o.Flag] = self.Value
		end
		render()
		if o.Module then
			window:_setModule(o.Name, self.Value)
		end
		if o.Callback then
			task.spawn(o.Callback, self.Value)
		end
	end

	connect(row.MouseButton1Click, function()
		toggle:Set(not toggle.Value)
	end)
	connect(row.MouseEnter, function()
		if not toggle.Value then
			tween(row, { BackgroundTransparency = 0.85 })
		end
	end)
	connect(row.MouseLeave, function()
		render()
	end)

	if o.Keybind then
		connect(UserInputService.InputBegan, function(input, processed)
			if not processed and input.KeyCode == o.Keybind then
				toggle:Set(not toggle.Value)
			end
		end)
	end

	if o.Color then
		toggle.ColorPicker = buildColorPicker(self, row, { Default = o.Color, Flag = o.ColorFlag, Callback = o.ColorCallback })
	end

	table.insert(Library._refresh, function()
		render(true)
	end)
	render(true)
	register(o, toggle)
	if o.Flag then
		Library.Flags[o.Flag] = toggle.Value
	end
	if toggle.Value and o.Module then
		window:_setModule(o.Name, true)
	end
	return toggle
end

function Panel:AddSlider(o)
	o = o or {}
	local min, max, inc = o.Min or 0, o.Max or 100, o.Increment or 1
	local decimals = (tostring(inc):match("%.(%d+)") or ""):len()
	local slider = { Value = nil }

	local row = self:_row("Frame", false, { Active = true })
	local fill = theme(create("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0, Parent = row }), "BackgroundColor3", "Accent")
	textLabel({
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -12, 1, 0),
		Text = o.Name or "Slider",
		ZIndex = 2,
		Parent = row,
	})
	local valueLabel = textLabel({
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -12, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 2,
		Parent = row,
	})

	local function fmt(x)
		return string.format("%." .. decimals .. "f", x) .. (o.Suffix or "")
	end

	function slider:Set(value, silent)
		value = math.clamp(math.floor((value - min) / inc + 0.5) * inc + min, min, max)
		if value == self.Value then
			return
		end
		self.Value = value
		fill.Size = UDim2.fromScale((value - min) / (max - min), 1)
		valueLabel.Text = fmt(value) .. "/" .. fmt(max)
		if o.Flag then
			Library.Flags[o.Flag] = value
		end
		if not silent and o.Callback then
			task.spawn(o.Callback, value)
		end
	end

	bindDrag(row, function(p)
		local pct = math.clamp((p.X - row.AbsolutePosition.X) / row.AbsoluteSize.X, 0, 1)
		slider:Set(min + (max - min) * pct)
	end)

	register(o, slider)
	slider:Set(o.Default or min, true)
	return slider
end

-- Multi = true: Value is a list of selected options, the list stays open while picking
function Panel:AddDropdown(o)
	o = o or {}
	local multi = o.Multi == true
	local dd = { Value = o.Default or (not multi and o.Options and o.Options[1]) or nil, Options = {}, Multi = multi }
	if multi and type(dd.Value) ~= "table" then
		dd.Value = {}
	end

	if o.Name then
		self:AddLabel(o.Name)
	end

	local box = self:_row("TextButton", true)
	local valueLabel = textLabel({
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -24, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = box,
	})
	local arrow = textLabel({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 0),
		Size = UDim2.new(0, 12, 1, 0),
		Text = "▼",
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = box,
	}, "Text", -4)
	local list = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BorderSizePixel = 0,
		Visible = false,
		LayoutOrder = self:_next(),
		Parent = self.Frame,
	}, { create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }) })
	theme(list, "BackgroundColor3", "Element")
	transparent(list)

	local buttons = {}

	local function isSelected(opt)
		if multi then
			return table.find(dd.Value, opt) ~= nil
		end
		return opt == dd.Value
	end

	local function render()
		if multi then
			valueLabel.Text = #dd.Value > 0 and table.concat(dd.Value, ", ") or "None"
		else
			valueLabel.Text = tostring(dd.Value or "")
		end
		for opt, btn in pairs(buttons) do
			btn.TextColor3 = isSelected(opt) and Theme.Accent or Theme.SubText
		end
	end

	local function setOpen(open)
		list.Visible = open
		arrow.Text = open and "▲" or "▼"
	end

	-- Keeps only known options (in option order) and drops duplicates
	local function cleanList(value)
		local picked = {}
		for _, opt in ipairs(dd.Options) do
			if type(value) == "table" and table.find(value, opt) and not table.find(picked, opt) then
				table.insert(picked, opt)
			end
		end
		return picked
	end

	function dd:Set(value, silent)
		if multi then
			value = cleanList(value)
		end
		self.Value = value
		if o.Flag then
			Library.Flags[o.Flag] = value
		end
		render()
		if not silent and o.Callback then
			task.spawn(o.Callback, value)
		end
	end

	function dd:Refresh(options)
		for _, btn in pairs(buttons) do
			btn:Destroy()
		end
		buttons = {}
		self.Options = options
		if multi then
			self.Value = cleanList(self.Value)
		elseif not table.find(options, self.Value) then
			self.Value = options[1]
		end
		for i, opt in ipairs(options) do
			local btn = registerText(create("TextButton", {
				Size = UDim2.new(1, 0, 0, Theme.RowHeight),
				BackgroundTransparency = 1,
				AutoButtonColor = false,
				TextXAlignment = Enum.TextXAlignment.Left,
				Text = "  " .. tostring(opt),
				LayoutOrder = i,
				Parent = list,
			}))
			connect(btn.MouseButton1Click, function()
				if multi then
					local picked = table.clone(dd.Value)
					local index = table.find(picked, opt)
					if index then
						table.remove(picked, index)
					else
						table.insert(picked, opt)
					end
					dd:Set(picked)
				else
					dd:Set(opt)
					setOpen(false)
				end
			end)
			buttons[opt] = btn
		end
		render()
	end

	connect(box.MouseButton1Click, function()
		setOpen(not list.Visible)
	end)

	table.insert(Library._refresh, render)
	register(o, dd)
	dd:Refresh(o.Options or {})
	dd:Set(dd.Value, true)
	return dd
end

function Panel:AddColorPicker(o)
	o = o or {}
	local row = self:_row("Frame")
	textLabel({
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -40, 1, 0),
		Text = o.Name or "Color",
		Parent = row,
	})
	return buildColorPicker(self, row, o)
end

function Panel:AddButton(o)
	o = o or {}
	local row = self:_row("TextButton", true, { Text = o.Name or "Button" })
	registerText(row)
	theme(row, "TextColor3", "Text")
	connect(row.MouseButton1Click, function()
		row.BackgroundColor3 = Theme.Accent
		tween(row, { BackgroundColor3 = Theme.Element }, 0.3)
		if o.Callback then
			task.spawn(o.Callback)
		end
	end)
	return row
end

function Panel:AddTextbox(o)
	o = o or {}
	local tb = { Value = o.Default or "" }
	if o.Name then
		self:AddLabel(o.Name)
	end
	local row = self:_row("Frame", true)
	local box = registerText(create("TextBox", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -12, 1, 0),
		Text = tb.Value,
		PlaceholderText = o.Placeholder or "",
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = row,
	}))
	theme(box, "TextColor3", "Text")
	theme(box, "PlaceholderColor3", "SubText")

	function tb:Set(text, silent)
		self.Value = tostring(text or "")
		box.Text = self.Value
		if o.Flag then
			Library.Flags[o.Flag] = self.Value
		end
		if not silent and o.Callback then
			task.spawn(o.Callback, self.Value)
		end
	end

	connect(box.FocusLost, function()
		tb:Set(box.Text)
	end)

	register(o, tb)
	if o.Flag then
		Library.Flags[o.Flag] = tb.Value
	end
	return tb
end

function Panel:AddKeybind(o)
	o = o or {}
	local kb = { Value = o.Default }
	local listening = false

	local row = self:_row("TextButton")
	textLabel({
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -12, 1, 0),
		Text = o.Name or "Keybind",
		Parent = row,
	})
	local keyLabel = textLabel({
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -12, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = row,
	}, "SubText")

	function kb:Set(key)
		self.Value = key
		keyLabel.Text = "[" .. (key and key.Name or "None") .. "]"
		if o.Flag then
			Library.Flags[o.Flag] = key
		end
		if o.Changed then
			task.spawn(o.Changed, key)
		end
	end

	connect(row.MouseButton1Click, function()
		listening = true
		keyLabel.Text = "[...]"
	end)

	connect(UserInputService.InputBegan, function(input, processed)
		if listening then
			if input.UserInputType == Enum.UserInputType.Keyboard then
				listening = false
				kb:Set(input.KeyCode ~= Enum.KeyCode.Escape and input.KeyCode or nil)
			end
		elseif not processed and kb.Value and input.KeyCode == kb.Value and o.Callback then
			task.spawn(o.Callback)
		end
	end)

	register(o, kb)
	kb:Set(kb.Value)
	return kb
end

--------------------------------------------------------------------------------
-- Tab
--------------------------------------------------------------------------------
function Tab:AddPanel(name, opts)
	opts = opts or {}
	local width = opts.Width or Settings.PanelWidth

	Library._z += 1
	local frame = create("Frame", {
		Name = name,
		Position = opts.Position or UDim2.fromOffset(self.NextX, 40),
		Size = UDim2.fromOffset(width, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BorderSizePixel = 0,
		ZIndex = Library._z,
		Parent = self.Page,
	}, { create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }) })
	theme(frame, "BackgroundColor3", "Background")
	transparent(frame)
	scaled(frame)
	theme(create("UIStroke", { Parent = frame }), "Color", "Stroke")
	self.NextX += width * Settings.Scale + 6

	local header = create("TextButton", {
		Size = UDim2.new(1, 0, 0, Theme.RowHeight),
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = name,
		LayoutOrder = 0,
		Parent = frame,
	})
	theme(header, "BackgroundColor3", "Accent")
	theme(header, "TextColor3", "Text")
	registerText(header)

	local content = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 1,
		Parent = frame,
	}, { create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }) })

	local function toggleContent()
		content.Visible = not content.Visible
	end
	-- right click collapses on desktop, a short tap collapses on touch screens;
	-- once the user drags a panel, auto layout leaves this tab alone
	makeDraggable(header, frame, toggleContent, function()
		self.UserMoved = true
	end)
	connect(header.MouseButton2Click, toggleContent)

	local panel = setmetatable({
		Window = self.Window,
		Tab = self,
		Frame = content,
		Container = frame,
		Order = 0,
		CustomWidth = opts.Width,
		FixedPosition = opts.Position ~= nil,
	}, Panel)
	table.insert(self.Panels, panel)
	table.insert(Library._panels, panel)
	-- heights change as elements are added, dropdowns open or panels collapse
	connect(frame:GetPropertyChangedSignal("AbsoluteSize"), function()
		self.Window:_scheduleLayout()
	end)
	self.Window:_scheduleLayout()
	return panel
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
function Library:CreateWindow(config)
	config = config or {}
	if config.Accent then
		Theme.Accent = config.Accent
	end
	if config.ToggleKey then
		Library.ToggleKey = config.ToggleKey
	end
	if config.ConfigFolder then
		Library.ConfigFolder = config.ConfigFolder
	end

	-- Re-executing the script unloads the previous instance instead of stacking UIs
	if env.LARPUIWindow and env.LARPUIWindow.Destroy then
		pcall(env.LARPUIWindow.Destroy, env.LARPUIWindow)
	end

	local window = setmetatable({
		Title = config.Title or Library.Name,
		GameName = config.GameName or "",
		Build = config.Build, -- developer-only build tag, e.g. "Early Build" (not in the settings menu)
		ImageSource = config.Image or Library.DefaultImage,
		Tabs = {},
		Modules = {},
		Open = true,
	}, Window)
	Library.Window = window

	local gui = create("ScreenGui", {
		Name = config.GuiName or "LARPUI",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 100,
	})
	protect(gui)
	if not pcall(function()
		gui.Parent = config.Parent or getParent()
	end) then
		gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	end
	window.Gui = gui
	env.LARPUIWindow = window

	-- Top tab bar
	window.TabBar = scaled(create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(0, Theme.RowHeight + 6),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 4),
		}),
	}))

	window:SetTabSide(config.TabSide or Settings.TabSide)

	-- Snowfall (behind everything else, only while the menu is open)
	local snow = create("Frame", {
		Name = "Snow",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 0,
		Visible = false,
		Parent = gui,
	})
	window.SnowFrame = snow
	local flakes = {}
	local function newFlake(top)
		local size = math.random(2, 6)
		local flake = {
			X = math.random(),
			Y = top and -0.05 or math.random(),
			Speed = 0.04 + math.random() * 0.08 + size * 0.01, -- bigger flakes fall a bit faster
			Sway = math.random() * 0.015,
			Phase = math.random() * math.pi * 2,
			Frame = create("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(size, size),
				BackgroundColor3 = Color3.new(1, 1, 1),
				BackgroundTransparency = 0.15 + math.random() * 0.45,
				BorderSizePixel = 0,
				ZIndex = 0,
				Parent = snow,
			}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) }),
		}
		return flake
	end
	connect(RunService.RenderStepped, function(dt)
		local show = Settings.Snow and window.Open
		snow.Visible = show
		if not show then
			return
		end
		local amount = math.floor(Settings.SnowAmount)
		while #flakes < amount do
			table.insert(flakes, newFlake(false))
		end
		while #flakes > amount do
			table.remove(flakes).Frame:Destroy()
		end
		local now = os.clock()
		for i, f in ipairs(flakes) do
			f.Y += f.Speed * Settings.SnowSpeed * dt
			if f.Y > 1.05 then
				f.Frame:Destroy()
				flakes[i] = newFlake(true)
				f = flakes[i]
			end
			f.Frame.Position = UDim2.fromScale(f.X + math.sin(now + f.Phase) * f.Sway, f.Y)
		end
	end)

	-- Centered so the open/close animation scales around the middle of the screen
	window.Pages = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = gui,
	})
	window.PagesScale = create("UIScale", { Parent = window.Pages })

	-- Watermark
	local watermark = create("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 8),
		Size = UDim2.fromOffset(0, Theme.RowHeight + 2),
		AutomaticSize = Enum.AutomaticSize.X,
		BorderSizePixel = 0,
		Visible = Settings.Watermark,
		Parent = gui,
	}, { create("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }) })
	theme(watermark, "BackgroundColor3", "Background")
	transparent(watermark)
	theme(create("UIStroke", { Parent = watermark }), "Color", "Stroke")
	theme(create("Frame", { Size = UDim2.new(1, 12, 0, 1), Position = UDim2.fromOffset(-6, 0), BorderSizePixel = 0, Parent = watermark }), "BackgroundColor3", "Accent")
	window.WatermarkFrame = watermark
	window.Watermark = textLabel({
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		RichText = true,
		Parent = watermark,
	})

	-- Module list (enabled modules)
	window.ArrayHolder = create("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0.2, 0),
		Size = UDim2.fromOffset(250, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = gui,
	})
	window.ArrayHolderLayout = create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Right, Parent = window.ArrayHolder })
	window.ArrayTitle = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		Font = Theme.TitleFont,
		TextSize = 34,
		Text = window.Title,
		TextXAlignment = Enum.TextXAlignment.Right,
		LayoutOrder = 0,
		Parent = window.ArrayHolder,
	})
	theme(window.ArrayTitle, "TextColor3", "Text")
	theme(create("UIStroke", { Thickness = 1.5, Parent = window.ArrayTitle }), "Color", "Accent")
	window.ArrayList = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 1,
		Parent = window.ArrayHolder,
	})
	window.ArrayListLayout = create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Right, Parent = window.ArrayList })

	-- Character image (bottom right): accent glow + soft edge fades + fade-in + idle float
	local imageHolder = create("Frame", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -10, 1, -10),
		BackgroundTransparency = 1,
		Parent = gui,
	})
	local imageGroup = create("CanvasGroup", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		GroupTransparency = 1,
		Parent = imageHolder,
	})
	local bottomFade = create("UIGradient", { Rotation = 90, Parent = imageGroup })
	local glow = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Size = UDim2.fromScale(1, 1),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		BackgroundTransparency = 1,
		Parent = imageGroup,
	})
	local glowScale = create("UIScale", { Parent = glow })
	for i = 1, 10 do
		local ring = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(i / 10, i / 10),
			BackgroundTransparency = 0.96,
			BorderSizePixel = 0,
			Parent = glow,
		}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) })
		theme(ring, "BackgroundColor3", "Accent")
	end
	local image = create("ImageLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Parent = imageGroup,
	})
	create("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.6),
			NumberSequenceKeypoint.new(0.15, 0),
			NumberSequenceKeypoint.new(1, 0),
		}),
		Parent = image,
	})
	window.ImageLabel = image
	window.ImageParts = {
		Holder = imageHolder,
		Group = imageGroup,
		Image = image,
		Glow = glow,
		GlowScale = glowScale,
		BottomFade = bottomFade,
		Intro = Instance.new("NumberValue"),
	}
	if config.ImageSize then
		Settings.ImageSize = config.ImageSize
	end
	window:SetImage(config.Image or Library.DefaultImage)

	-- Notifications (bottom left)
	window.Notifications = create("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 10, 1, -10),
		Size = UDim2.new(0, 240, 1, -20),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Bottom, Padding = UDim.new(0, 6) }),
	})

	-- Mobile / touch open button
	local mobile = create("TextButton", {
		Position = UDim2.new(0, 10, 0.5, 0),
		Size = UDim2.fromOffset(46, 46),
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = window.Title,
		Visible = Settings.MobileButton,
		Parent = gui,
	})
	theme(mobile, "BackgroundColor3", "Background")
	theme(mobile, "TextColor3", "Accent")
	registerText(mobile)
	theme(create("UIStroke", { Thickness = 1, Parent = mobile }), "Color", "Accent")
	makeDraggable(mobile, mobile)
	local pressPos
	connect(mobile.InputBegan, function(input)
		if isPress(input) then
			pressPos = mobile.Position
		end
	end)
	connect(mobile.Activated, function()
		local p = mobile.Position
		if not pressPos or (math.abs(p.X.Offset - pressPos.X.Offset) + math.abs(p.Y.Offset - pressPos.Y.Offset)) < 6 then
			window:Toggle()
		end
	end)
	window.MobileButton = mobile

	-- Scroll strip (right edge). Shown only while the menu is open and the active tab's
	-- panels reach below the screen (phones). Dragging it shifts the active page up.
	-- A full-screen ScrollingFrame would swallow joystick/camera touches, this doesn't.
	local strip = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.new(0, SCROLL_W - 6, 1, -90),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 50,
		Parent = gui,
	}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	theme(strip, "BackgroundColor3", "Element")
	transparent(strip)
	theme(create("UIStroke", { Parent = strip }), "Color", "Stroke")
	local thumb = create("Frame", {
		Size = UDim2.new(1, 0, 0, 40),
		BorderSizePixel = 0,
		ZIndex = 51,
		Parent = strip,
	}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	theme(thumb, "BackgroundColor3", "Accent")
	window.ScrollStrip = strip
	window.Scroll = 0

	local function viewSize()
		local camera = workspace.CurrentCamera
		return camera and camera.ViewportSize or Vector2.new(1920, 1080)
	end

	-- how far the active tab's lowest panel reaches past the bottom of the screen
	local function maxScroll()
		local tab = window.ActiveTab
		if not tab then
			return 0
		end
		local zoom = window.PagesScale.Scale > 0 and window.PagesScale.Scale or 1
		local bottom = 0
		for _, panel in ipairs(tab.Panels) do
			local c = panel.Container
			bottom = math.max(bottom, c.Position.Y.Offset + c.AbsoluteSize.Y / zoom)
		end
		return math.max(0, bottom + 10 - viewSize().Y)
	end

	local function thumbHeight(max)
		local h = strip.AbsoluteSize.Y
		local viewH = viewSize().Y
		return math.clamp(h * viewH / (viewH + max), 24, h), h
	end

	bindDrag(strip, function(pos)
		local max = maxScroll()
		if max <= 0 then
			return
		end
		local th, h = thumbHeight(max)
		local rel = (pos.Y - strip.AbsolutePosition.Y - th / 2) / math.max(1, h - th)
		window.Scroll = math.clamp(rel, 0, 1) * max
	end)

	local lastView = viewSize()
	connect(RunService.RenderStepped, function()
		local view = viewSize()
		if view ~= lastView then -- rotation / window resize: re-fit the panels
			lastView = view
			window:_scheduleLayout()
		end
		local max = maxScroll()
		window.Scroll = math.clamp(window.Scroll, 0, max)
		for _, t in ipairs(window.Tabs) do
			t.Page.Position = UDim2.fromOffset(0, t == window.ActiveTab and -window.Scroll or 0)
		end
		strip.Visible = window.Open and max > 0
		if strip.Visible then
			local th, h = thumbHeight(max)
			thumb.Size = UDim2.new(1, 0, 0, th)
			thumb.Position = UDim2.fromOffset(0, (h - th) * window.Scroll / max)
		end
	end)

	-- Watermark / rainbow updater
	if window.GameName == "" then
		task.spawn(function()
			local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, game.PlaceId)
			window.GameName = ok and info and info.Name or "Unknown"
		end)
	end
	local frames, last, lastRainbow = 0, os.clock(), 0
	connect(RunService.RenderStepped, function()
		frames += 1
		local now = os.clock()
		if now - last >= 0.5 then
			window:_updateWatermark(math.floor(frames / (now - last) + 0.5))
			frames, last = 0, now
		end
		local parts = window.ImageParts
		if parts.Holder.Visible then
			local bob = Settings.ImageFloat and math.sin(now * 1.6) * 5 or 0
			parts.Group.Position = UDim2.fromOffset(0, parts.Intro.Value + bob)
			parts.GlowScale.Scale = Settings.ImageGlow and 1 + math.sin(now * 1.2) * 0.05 or 1
		end
		if Settings.RainbowAccent and now - lastRainbow >= 0.05 then
			lastRainbow = now
			window:SetTheme("Accent", Color3.fromHSV((now * Settings.RainbowSpeed * 0.05) % 1, 0.55, 0.95))
		end
	end)

	connect(UserInputService.InputBegan, function(input, processed)
		if not processed and Library.ToggleKey and input.KeyCode == Library.ToggleKey then
			window:Toggle()
		end
	end)

	-- Loading screen (on by default; LoadingScreen = false to skip). The menu opens when it's done.
	if config.LoadingScreen ~= false then
		window:Toggle(false)
		local loader = window:ShowLoading({ Title = config.LoadingTitle })
		local steps = config.LoadingSteps or { "loading", "building interface", "loading settings", "almost ready" }
		local stepTime = (config.LoadingTime or 2.4) / #steps
		task.spawn(function()
			for i, text in ipairs(steps) do
				loader:SetProgress((i - 1) / #steps, text)
				task.wait(stepTime)
			end
			loader:Finish(function()
				if window.Gui.Parent and not window.Open then
					window:Toggle(true)
				end
			end)
		end)
	end

	return window
end

function Window:_updateWatermark(fps)
	local watermark = self.WatermarkFrame
	watermark.Visible = Settings.Watermark
	if not Settings.Watermark then
		return
	end
	local t = os.date("*t")
	local hour = t.hour % 12
	local hex = Theme.Accent:ToHex()
	local parts = { escapeRich(self.Title) }
	if self.Build and self.Build ~= "" then
		local color = Library.BuildColors[self.Build:lower()]
		table.insert(parts, string.format('<font color="#%s"><b>%s</b></font>', color and color:ToHex() or hex, escapeRich(self.Build)))
	end
	table.insert(parts, string.format("%d:%02d (%s)", hour == 0 and 12 or hour, t.min, t.hour < 12 and "AM" or "PM"))
	if Settings.WatermarkPing then
		local ok, ping = pcall(function()
			return LocalPlayer:GetNetworkPing()
		end)
		table.insert(parts, string.format('<font color="#%s">%dms</font>', hex, ok and math.floor(ping * 1000) or 0))
	end
	if Settings.WatermarkFPS then
		table.insert(parts, string.format('<font color="#%s">%dfps</font>', hex, fps))
	end
	table.insert(parts, escapeRich(LocalPlayer.Name))
	table.insert(parts, escapeRich(self.GameName))
	self.Watermark.Text = table.concat(parts, " | ")
end

-- Developer-only: change the build tag from code (users can't edit it in the menu)
function Window:SetBuild(text)
	self.Build = text and tostring(text) or nil
end

function Window:_setModule(name, enabled)
	local entries = self.Modules
	if enabled and not entries[name] then
		local frame = create("Frame", { BackgroundTransparency = 0.35, BorderSizePixel = 0, Parent = self.ArrayList })
		theme(frame, "BackgroundColor3", "Background")
		local label = textLabel({ Size = UDim2.new(1, -6, 1, 0), Text = name, Parent = frame }, "Accent", 1)
		local bar = theme(create("Frame", { Size = UDim2.new(0, 2, 1, 0), BorderSizePixel = 0, Parent = frame }), "BackgroundColor3", "Accent")
		entries[name] = { Name = name, Frame = frame, Label = label, Bar = bar }
	elseif not enabled and entries[name] then
		entries[name].Frame:Destroy()
		entries[name] = nil
	end
	self:_renderModules()
end

function Window:_renderModules()
	local right = Settings.ArraySide ~= "Left"
	local align = right and Enum.HorizontalAlignment.Right or Enum.HorizontalAlignment.Left
	local textAlign = right and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
	self.ArrayHolder.Visible = Settings.ArrayList
	self.ArrayHolder.AnchorPoint = Vector2.new(right and 1 or 0, 0)
	self.ArrayHolder.Position = right and UDim2.new(1, -10, 0.2, 0) or UDim2.new(0, 10, 0.2, 0)
	self.ArrayHolderLayout.HorizontalAlignment = align
	self.ArrayListLayout.HorizontalAlignment = align
	self.ArrayTitle.Visible = Settings.ArrayTitle
	self.ArrayTitle.Text = self.Title
	self.ArrayTitle.TextXAlignment = textAlign

	local sorted = {}
	for _, e in pairs(self.Modules) do
		e.Width = textWidth(e.Name, Theme.TextSize + 1) + 14
		table.insert(sorted, e)
	end
	table.sort(sorted, function(a, b)
		return a.Width > b.Width
	end)
	for i, e in ipairs(sorted) do
		e.Frame.LayoutOrder = i
		e.Frame.Size = UDim2.fromOffset(e.Width, Theme.TextSize + 3)
		e.Label.TextXAlignment = textAlign
		e.Label.Position = right and UDim2.new() or UDim2.fromOffset(6, 0)
		e.Bar.AnchorPoint = Vector2.new(right and 1 or 0, 0)
		e.Bar.Position = UDim2.fromScale(right and 1 or 0, 0)
	end
end

function Window:AddTab(name)
	local btn = create("TextButton", {
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = name,
		LayoutOrder = #self.Tabs + 1,
		Parent = self.TabBar,
	})
	registerText(btn)
	transparent(btn)
	theme(create("UIStroke", { Parent = btn }), "Color", "Stroke")
	local function resize()
		btn.Size = UDim2.fromOffset(textWidth(name, Theme.TextSize) + 20, Theme.RowHeight + 2)
	end
	resize()
	table.insert(Library._refresh, resize)

	local page = create("Frame", {
		Name = name,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = self.Pages,
	})

	local tab = setmetatable({ Window = self, Name = name, Button = btn, Page = page, Panels = {}, NextX = 10 }, Tab)
	table.insert(self.Tabs, tab)
	connect(btn.MouseButton1Click, function()
		self:SelectTab(tab)
	end)
	if not self.ActiveTab then
		self:SelectTab(tab, true)
	else
		btn.BackgroundColor3, btn.TextColor3 = Theme.Element, Theme.SubText
	end
	return tab
end

function Window:SelectTab(tab, instant)
	if self.ActiveTab ~= tab then
		self.Scroll = 0
	end
	self.ActiveTab = tab
	if self._scheduleLayout then
		self:_scheduleLayout() -- sizes of a page that was hidden may only be known now
	end
	for _, t in ipairs(self.Tabs) do
		local active = t == tab
		t.Page.Visible = active
		local props = {
			BackgroundColor3 = active and Theme.Accent or Theme.Element,
			TextColor3 = active and Theme.Text or Theme.SubText,
		}
		if instant then
			t.Button.BackgroundColor3, t.Button.TextColor3 = props.BackgroundColor3, props.TextColor3
		else
			tween(t.Button, props)
		end
	end
end

-- Menu open/close animations (Settings.MenuAnimation). Scale = hidden size, Offset = hidden Y shift
local MENU_ANIMATIONS = {
	Pop = { Scale = 0.85, Easing = Enum.EasingStyle.Back },
	Zoom = { Scale = 1.15, Easing = Enum.EasingStyle.Quint },
	Slide = { Offset = -80, Easing = Enum.EasingStyle.Quint },
	Drop = { Offset = 80, Easing = Enum.EasingStyle.Back },
}
Library.MenuAnimations = { "Pop", "Zoom", "Slide", "Drop", "None" }

function Window:Toggle(state)
	if state == nil then
		state = not self.Open
	end
	self.Open = state
	self:_updateBlur()
	self:_fadeImage()

	local pages, scale = self.Pages, self.PagesScale
	local style = MENU_ANIMATIONS[Settings.MenuAnimation]
	if self._menuTween then
		self._menuTween:Cancel()
		self._menuTween = nil
	end
	if not (Settings.Animations and style) then
		scale.Scale = 1
		pages.Position = UDim2.fromScale(0.5, 0.5)
		self.TabBar.Visible = state
		pages.Visible = state
		return
	end

	local shown = { Scale = 1, Position = UDim2.fromScale(0.5, 0.5) }
	local hidden = { Scale = style.Scale or 1, Position = UDim2.new(0.5, 0, 0.5, style.Offset or 0) }
	local from, to = state and hidden or shown, state and shown or hidden
	if state then
		self.TabBar.Visible = true
		pages.Visible = true
		scale.Scale, pages.Position = from.Scale, from.Position
	end
	local info = TweenInfo.new(
		state and 0.35 or 0.2,
		state and style.Easing or Enum.EasingStyle.Quad,
		state and Enum.EasingDirection.Out or Enum.EasingDirection.In
	)
	TweenService:Create(scale, info, { Scale = to.Scale }):Play()
	local tw = TweenService:Create(pages, info, { Position = to.Position })
	self._menuTween = tw
	tw.Completed:Connect(function(playback)
		if playback == Enum.PlaybackState.Completed and not self.Open then
			self.TabBar.Visible = false
			pages.Visible = false
		end
	end)
	tw:Play()
end

function Window:Notify(title, text, duration)
	if not Settings.Notifications or not self.Gui.Parent then
		return
	end
	duration = duration or 4
	local frame = create("Frame", {
		Size = UDim2.fromOffset(240, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BorderSizePixel = 0,
		LayoutOrder = math.floor(os.clock() * 100),
		Parent = self.Notifications,
	})
	theme(frame, "BackgroundColor3", "Background")
	transparent(frame)
	theme(create("UIStroke", { Parent = frame }), "Color", "Stroke")
	theme(create("Frame", { Size = UDim2.new(0, 2, 1, 0), BorderSizePixel = 0, Parent = frame }), "BackgroundColor3", "Accent")
	local body = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = frame,
	}, {
		create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }),
		create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 8) }),
	})
	textLabel({ Size = UDim2.new(1, 0, 0, 18), Text = tostring(title), LayoutOrder = 1, Parent = body }, "Text", 1)
	textLabel({
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		Text = tostring(text or ""),
		LayoutOrder = 2,
		Parent = body,
	}, "SubText")
	local progress = theme(create("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 2),
		BorderSizePixel = 0,
		Parent = frame,
	}), "BackgroundColor3", "Accent")
	TweenService:Create(progress, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = UDim2.new(0, 0, 0, 2) }):Play()
	task.delay(duration, function()
		frame:Destroy()
	end)
end

function Library:Notify(...)
	if self.Window then
		self.Window:Notify(...)
	end
end

--------------------------------------------------------------------------------
-- Loading screen: glowing title + progress bar
--   local loader = Window:ShowLoading({ Title = "LARP" })
--   loader:SetProgress(0.5)                       -- 0..1
--   loader:Finish(function() end)                 -- fills the bar, fades out, then calls back
--------------------------------------------------------------------------------
local function loadingFont()
	local ok, font = pcall(function()
		return Font.new(Font.fromEnum(Enum.Font.Bodoni).Family, Enum.FontWeight.Bold, Enum.FontStyle.Normal)
	end)
	return ok and font or nil
end

function Window:ShowLoading(o)
	o = o or {}
	local title = o.Title or Library.Name
	local accent = Theme.Accent
	local light = accent:Lerp(Color3.new(1, 1, 1), 0.6)
	local dark = accent:Lerp(Color3.new(0, 0, 0), 0.45)
	local W, H = 560, 300
	local loader = { Progress = 0, Status = o.Status or "loading" }

	local holder = create("Frame", {
		Name = "Loading",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Size = UDim2.fromOffset(W, H),
		BackgroundTransparency = 1,
		ZIndex = 50,
		Parent = self.Gui,
	})
	local scale = create("UIScale", { Scale = Settings.Scale * 0.85, Parent = holder })
	local group = create("CanvasGroup", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		GroupTransparency = 1,
		Parent = holder,
	})

	-- Title: faint thick strokes behind for the glow, then the main white-to-accent text
	local font = loadingFont()
	local titleY = 135
	local function titleLabel(textColor, textTransparency)
		local label = create("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(W / 2, titleY),
			Size = UDim2.fromOffset(W, 140),
			BackgroundTransparency = 1,
			Text = title,
			TextSize = 112,
			Font = Theme.TitleFont,
			TextColor3 = textColor,
			TextTransparency = textTransparency,
			Parent = group,
		})
		if font then
			label.FontFace = font
		end
		return label
	end
	for _, glow in ipairs({ { 22, 0.93 }, { 15, 0.88 }, { 9, 0.8 }, { 5, 0.65 } }) do
		create("UIStroke", {
			Thickness = glow[1],
			Color = light,
			Transparency = glow[2],
			LineJoinMode = Enum.LineJoinMode.Round,
			Parent = titleLabel(light, 0.6),
		})
	end
	local main = titleLabel(Color3.new(1, 1, 1), 0)
	create("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
			ColorSequenceKeypoint.new(0.55, Color3.new(1, 1, 1)),
			ColorSequenceKeypoint.new(1, light),
		}),
		Parent = main,
	})
	create("UIStroke", { Thickness = 3, Color = dark, LineJoinMode = Enum.LineJoinMode.Round, Parent = main })

	-- Progress bar
	local barY = titleY + 80
	local bar = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(W / 2, barY),
		Size = UDim2.fromOffset(190, 3),
		BackgroundColor3 = Theme.Element,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Parent = group,
	})
	local fill = create("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Parent = bar,
	}, {
		create("UIGradient", { Color = ColorSequence.new(light, accent) }),
	})

	-- Animate: smooth bar
	local shown = 0
	local conn
	conn = connect(RunService.RenderStepped, function(dt)
		if not holder.Parent then
			return conn:Disconnect()
		end
		shown += (loader.Progress - shown) * math.min(1, dt * 8)
		fill.Size = UDim2.fromScale(shown, 1)
	end)

	local info = TweenInfo.new(0.5, Enum.EasingStyle.Quint)
	TweenService:Create(group, info, { GroupTransparency = 0 }):Play()
	TweenService:Create(scale, info, { Scale = Settings.Scale }):Play()

	function loader:SetProgress(p, text)
		self.Progress = math.clamp(tonumber(p) or 0, 0, 1)
		if text then
			self.Status = tostring(text)
		end
	end

	function loader:SetStatus(text)
		self.Status = tostring(text)
	end

	function loader:Finish(callback)
		if self.Done then
			return
		end
		self.Done = true
		self.Progress = 1
		task.delay(0.35, function()
			local out = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			TweenService:Create(group, out, { GroupTransparency = 1 }):Play()
			TweenService:Create(scale, out, { Scale = Settings.Scale * 1.08 }):Play()
			task.delay(0.45, function()
				conn:Disconnect()
				holder:Destroy()
				if callback then
					callback()
				end
			end)
		end)
	end

	self.Loader = loader
	return loader
end

--------------------------------------------------------------------------------
-- Customization API
--------------------------------------------------------------------------------
function Window:_refresh()
	for _, fn in ipairs(Library._refresh) do
		fn()
	end
	if self.ActiveTab then
		self:SelectTab(self.ActiveTab, true)
	end
	self:_renderModules()
end

function Window:SetTheme(key, color)
	Theme[key] = color
	cancelColorTweens()
	sweep(Library._themed, function(e)
		if e[3] == key then
			e[1][e[2]] = color
		end
	end)
	self:_refresh()
end

function Window:ApplyPreset(name)
	local preset = Library.Presets[name]
	if preset then
		for key, color in pairs(preset) do
			self:SetTheme(key, color)
		end
	end
end

function Window:SetFont(font)
	Theme.Font = font
	sweep(Library._texts, function(e)
		e[1].Font = font
	end)
	self:_refresh()
end

function Window:SetTextSize(size)
	Theme.TextSize = size
	sweep(Library._texts, function(e)
		e[1].TextSize = size + e[2]
	end)
	self:_refresh()
end

function Window:SetTransparency(t)
	Settings.Transparency = t
	sweep(Library._transparent, function(obj)
		obj.BackgroundTransparency = t
	end)
end

function Window:SetScale(scale)
	Settings.Scale = scale
	sweep(Library._scales, function(obj)
		obj.Scale = scale
	end)
	self:ResetLayout()
end

-- Where the tab buttons (Farm, Bosses, ...) sit: "Top", "Bottom", "Left" or "Right"
local TAB_SIDES = {
	Top = { Anchor = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8) },
	Bottom = { Anchor = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -8) },
	Left = { Anchor = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, 0), Vertical = true },
	Right = { Anchor = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Vertical = true },
}

function Window:SetTabSide(side)
	local info = TAB_SIDES[side] or TAB_SIDES.Top
	Settings.TabSide = TAB_SIDES[side] and side or "Top"
	local bar = self.TabBar
	bar.AnchorPoint = info.Anchor
	bar.Position = info.Position
	bar.Size = info.Vertical and UDim2.new() or UDim2.fromOffset(0, Theme.RowHeight + 6)
	bar.AutomaticSize = info.Vertical and Enum.AutomaticSize.XY or Enum.AutomaticSize.X
	local layout = bar:FindFirstChildOfClass("UIListLayout")
	if layout then
		layout.FillDirection = info.Vertical and Enum.FillDirection.Vertical or Enum.FillDirection.Horizontal
		layout.HorizontalAlignment = side == "Right" and Enum.HorizontalAlignment.Right or Enum.HorizontalAlignment.Left
	end
end

function Window:SetPanelWidth(width)
	Settings.PanelWidth = width
	for _, panel in ipairs(Library._panels) do
		if not panel.CustomWidth then
			panel.Container.Size = UDim2.fromOffset(width, 0)
		end
	end
	self:ResetLayout()
end

-- Panel layout. If every panel fits in one row it is the classic row (desktop).
-- Otherwise (phones, small windows) panels go into columns, each panel into the
-- currently shortest column, so the tab grows downward instead of off the right edge;
-- the scroll strip then reaches whatever is below the screen.
local function layoutTab(window, tab, viewW)
	local gap, top, left = 6, 40, 10
	local zoom = window.PagesScale.Scale > 0 and window.PagesScale.Scale or 1
	local panels, rowWidth = {}, left
	for _, panel in ipairs(tab.Panels) do
		if not panel.FixedPosition then
			table.insert(panels, panel)
			rowWidth += (panel.CustomWidth or Settings.PanelWidth) * Settings.Scale + gap
		end
	end
	local avail = viewW - SCROLL_W - 4
	if rowWidth <= avail then
		local x = left
		for _, panel in ipairs(panels) do
			panel.Container.Position = UDim2.fromOffset(x, top)
			x += (panel.CustomWidth or Settings.PanelWidth) * Settings.Scale + gap
		end
		tab.NextX = x
		return
	end
	local colW = Settings.PanelWidth * Settings.Scale + gap
	local cols = math.max(1, math.floor((avail - left) / colW))
	local heights = table.create(cols, top)
	for _, panel in ipairs(panels) do
		local best = 1
		for i = 2, cols do
			if heights[i] < heights[best] then
				best = i
			end
		end
		panel.Container.Position = UDim2.fromOffset(left + (best - 1) * colW, heights[best])
		-- AbsoluteSize includes the open/close animation zoom; undo it
		heights[best] += panel.Container.AbsoluteSize.Y / zoom + gap
	end
	tab.NextX = left
end

function Window:_layout()
	local camera = workspace.CurrentCamera
	local viewW = camera and camera.ViewportSize.X or 1920
	for _, tab in ipairs(self.Tabs) do
		if not tab.UserMoved then
			layoutTab(self, tab, viewW)
		end
	end
end

-- Coalesces many layout requests (every element added, every size change) into one
function Window:_scheduleLayout()
	if self._layoutQueued then
		return
	end
	self._layoutQueued = true
	task.defer(function()
		self._layoutQueued = false
		if self.Gui and self.Gui.Parent then
			self:_layout()
		end
	end)
end

-- Puts every panel back in the automatic layout (also undoes user drags)
function Window:ResetLayout()
	for _, tab in ipairs(self.Tabs) do
		tab.UserMoved = false
	end
	self:_layout()
end

function Window:SetCollapsed(collapsed)
	for _, panel in ipairs(Library._panels) do
		panel:SetCollapsed(collapsed)
	end
end

function Window:SetTitle(title)
	self.Title = title ~= "" and title or Library.Name
	self.MobileButton.Text = self.Title
	self:_renderModules()
end

function Window:SetImage(source)
	self.ImageSource = source
	local parts = self.ImageParts
	local label = parts.Image
	local image = source and Library:GetAsset(source) or ""
	label.Image = image
	parts.Group.GroupTransparency = 1
	self:_updateImage()
	if image == "" then
		return
	end

	local ContentProvider = game:GetService("ContentProvider")
	task.spawn(function()
		local ok = pcall(ContentProvider.PreloadAsync, ContentProvider, { label })
		if label.Image ~= image then
			return
		end
		-- Decal IDs (from the Creator Store/dashboard) aren't image IDs; fall back to the asset thumbnail
		local id = image:match("^rbxassetid://(%d+)$")
		if id and (not ok or not label.IsLoaded) then
			label.Image = "rbxthumb://type=Asset&id=" .. id .. "&w=420&h=420"
			pcall(ContentProvider.PreloadAsync, ContentProvider, { label })
		end
		self:_playImageIntro()
	end)
end

function Window:_imageAlpha()
	if Settings.ImageHideWithMenu and not self.Open then
		return 1
	end
	return 1 - Settings.ImageOpacity
end

function Window:_playImageIntro()
	local parts = self.ImageParts
	local target = self:_imageAlpha()
	if not Settings.Animations then
		parts.Group.GroupTransparency, parts.Intro.Value = target, 0
		return
	end
	parts.Group.GroupTransparency, parts.Intro.Value = 1, 40
	TweenService:Create(parts.Group, TweenInfo.new(0.9, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { GroupTransparency = target }):Play()
	TweenService:Create(parts.Intro, TweenInfo.new(1.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Value = 0 }):Play()
end

function Window:_fadeImage()
	tween(self.ImageParts.Group, { GroupTransparency = self:_imageAlpha() }, 0.4)
end

function Window:_updateImage()
	local parts = self.ImageParts
	local size = Settings.ImageSize
	parts.Holder.Size = UDim2.fromOffset(math.floor(size * 0.85), size)
	parts.Holder.Visible = Settings.ShowImage and self.ImageSource ~= nil and self.ImageSource ~= ""
	parts.Glow.Visible = Settings.ImageGlow
	local fade = Settings.ImageFade
	parts.BottomFade.Transparency = fade > 0
			and NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(1 - fade, 0),
				NumberSequenceKeypoint.new(1, 1),
			})
		or NumberSequence.new(0)
end

function Window:_updateBlur()
	local enabled = Settings.Blur and self.Open
	if enabled and not self.Blur then
		self.Blur = create("BlurEffect", { Name = "LARPBlur", Size = 14, Parent = Lighting })
	end
	if self.Blur then
		self.Blur.Enabled = enabled
	end
end

function Window:Destroy()
	if Library._autoSaveReady and Library._autoSave then
		Library:AutoSaveNow()
	end
	Library._autoSaveReady = false
	for _, c in ipairs(Library._connections) do
		c:Disconnect()
	end
	for _, list in ipairs({ Library._connections, Library._themed, Library._texts, Library._transparent, Library._scales, Library._refresh, Library._panels }) do
		table.clear(list)
	end
	table.clear(Library.Elements)
	if self.Blur then
		self.Blur:Destroy()
	end
	self.Gui:Destroy()
	if env.LARPUIWindow == self then
		env.LARPUIWindow = nil
	end
end

--------------------------------------------------------------------------------
-- Built-in settings tab
--------------------------------------------------------------------------------
function Window:AddSettingsTab(name)
	local window = self
	local tab = self:AddTab(name or "Settings")

	-- Menu
	local menu = tab:AddPanel("Menu")
	menu:AddKeybind({ Name = "Menu key", Default = Library.ToggleKey, Flag = "LARP_MenuKey", Changed = function(key)
		Library.ToggleKey = key
	end })
	menu:AddToggle({ Name = "Mobile button", Default = Settings.MobileButton, Flag = "LARP_MobileButton", Callback = function(v)
		Settings.MobileButton = v
		window.MobileButton.Visible = v
	end })
	menu:AddToggle({ Name = "Blur background", Default = Settings.Blur, Flag = "LARP_Blur", Callback = function(v)
		Settings.Blur = v
		window:_updateBlur()
	end })
	menu:AddToggle({ Name = "Animations", Default = Settings.Animations, Flag = "LARP_Animations", Callback = function(v)
		Settings.Animations = v
	end })
	menu:AddDropdown({ Name = "Open / close animation", Options = Library.MenuAnimations, Default = Settings.MenuAnimation, Flag = "LARP_MenuAnimation", Callback = function(v)
		Settings.MenuAnimation = v
	end })
	menu:AddButton({ Name = "Preview animation", Callback = function()
		window:Toggle(false)
		task.delay(0.45, function()
			window:Toggle(true)
		end)
	end })
	menu:AddToggle({ Name = "Notifications", Default = Settings.Notifications, Flag = "LARP_Notifications", Callback = function(v)
		Settings.Notifications = v
	end })
	menu:AddButton({ Name = "Reset layout", Callback = function()
		window:ResetLayout()
	end })
	menu:AddButton({ Name = "Collapse all", Callback = function()
		window:SetCollapsed(true)
	end })
	menu:AddButton({ Name = "Expand all", Callback = function()
		window:SetCollapsed(false)
	end })
	menu:AddButton({ Name = "Rejoin server", Callback = function()
		if not pcall(TeleportService.TeleportToPlaceInstance, TeleportService, game.PlaceId, game.JobId, LocalPlayer) then
			TeleportService:Teleport(game.PlaceId, LocalPlayer)
		end
	end })
	menu:AddButton({ Name = "Unload", Callback = function()
		window:Destroy()
	end })

	-- Theme
	local themePanel = tab:AddPanel("Theme")
	local pickers = {}
	local presetDropdown
	local function close(a, b)
		return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 0.02
	end
	-- Shows the preset that matches the current colors, or "Custom" if none does
	local function syncPreset()
		if not presetDropdown then
			return
		end
		for _, name in ipairs(Library.PresetOrder) do
			local matches = true
			for key, color in pairs(Library.Presets[name]) do
				local picker = pickers[key]
				if picker and typeof(picker.Value) == "Color3" and not close(picker.Value, color) then
					matches = false
					break
				end
			end
			if matches then
				return presetDropdown:Set(name, true)
			end
		end
		presetDropdown:Set("Custom", true)
	end
	presetDropdown = themePanel:AddDropdown({ Name = "Preset", Options = Library.PresetOrder, Default = "LARP", Flag = "LARP_ThemePreset", Callback = function(preset)
		for key, color in pairs(Library.Presets[preset] or {}) do
			if pickers[key] then
				pickers[key]:Set(color)
			end
		end
	end })
	local themeKeys = {
		{ "Accent", "Accent" },
		{ "Background", "Background" },
		{ "Element", "Element" },
		{ "Text", "Text" },
		{ "SubText", "Dim text" },
		{ "Stroke", "Outline" },
	}
	for _, info in ipairs(themeKeys) do
		local key = info[1]
		pickers[key] = themePanel:AddColorPicker({ Name = info[2], Default = Theme[key], Flag = "LARP_Theme_" .. key, Callback = function(c)
			window:SetTheme(key, c)
			syncPreset()
		end })
	end
	syncPreset()
	themePanel:AddToggle({ Name = "Rainbow accent", Default = Settings.RainbowAccent, Flag = "LARP_RainbowAccent", Callback = function(v)
		Settings.RainbowAccent = v
		if not v then
			window:SetTheme("Accent", pickers.Accent.Value)
		end
	end })
	themePanel:AddSlider({ Name = "Rainbow speed", Min = 1, Max = 10, Default = Settings.RainbowSpeed, Flag = "LARP_RainbowSpeed", Callback = function(v)
		Settings.RainbowSpeed = v
	end })

	-- Interface
	local ui = tab:AddPanel("Interface")
	ui:AddDropdown({ Name = "Font", Options = Library.Fonts, Default = Theme.Font.Name, Flag = "LARP_Font", Callback = function(fontName)
		local ok, font = pcall(function()
			return Enum.Font[fontName]
		end)
		if ok and font then
			window:SetFont(font)
		end
	end })
	ui:AddSlider({ Name = "Text size", Min = 10, Max = 18, Default = Theme.TextSize, Flag = "LARP_TextSize", Callback = function(v)
		window:SetTextSize(v)
	end })
	ui:AddSlider({ Name = "UI scale", Min = 0.5, Max = 1.5, Increment = 0.05, Default = Settings.Scale, Flag = "LARP_Scale", Callback = function(v)
		window:SetScale(v)
	end })
	ui:AddSlider({ Name = "Transparency", Min = 0, Max = 0.9, Increment = 0.05, Default = Settings.Transparency, Flag = "LARP_Transparency", Callback = function(v)
		window:SetTransparency(v)
	end })
	ui:AddSlider({ Name = "Panel width", Min = 150, Max = 280, Increment = 5, Default = Settings.PanelWidth, Flag = "LARP_PanelWidth", Callback = function(v)
		window:SetPanelWidth(v)
	end })
	ui:AddDropdown({ Name = "Tab buttons", Options = { "Top", "Bottom", "Left", "Right" }, Default = Settings.TabSide, Flag = "LARP_TabSide", Callback = function(v)
		window:SetTabSide(v)
	end })

	-- Overlay
	local overlay = tab:AddPanel("Overlay")
	overlay:AddTextbox({ Name = "Title", Default = window.Title, Placeholder = Library.Name, Flag = "LARP_Title", Callback = function(t)
		window:SetTitle(t)
	end })
	overlay:AddToggle({ Name = "Watermark", Default = Settings.Watermark, Flag = "LARP_Watermark", Callback = function(v)
		Settings.Watermark = v
		window.WatermarkFrame.Visible = v
	end })
	overlay:AddToggle({ Name = "Watermark FPS", Default = Settings.WatermarkFPS, Flag = "LARP_WatermarkFPS", Callback = function(v)
		Settings.WatermarkFPS = v
	end })
	overlay:AddToggle({ Name = "Watermark ping", Default = Settings.WatermarkPing, Flag = "LARP_WatermarkPing", Callback = function(v)
		Settings.WatermarkPing = v
	end })
	overlay:AddToggle({ Name = "Module list", Default = Settings.ArrayList, Flag = "LARP_ArrayList", Callback = function(v)
		Settings.ArrayList = v
		window:_renderModules()
	end })
	overlay:AddToggle({ Name = "Module list title", Default = Settings.ArrayTitle, Flag = "LARP_ArrayTitle", Callback = function(v)
		Settings.ArrayTitle = v
		window:_renderModules()
	end })
	overlay:AddDropdown({ Name = "Module list side", Options = { "Right", "Left" }, Default = Settings.ArraySide, Flag = "LARP_ArraySide", Callback = function(v)
		Settings.ArraySide = v
		window:_renderModules()
	end })
	overlay:AddToggle({ Name = "Character image", Default = Settings.ShowImage, Flag = "LARP_ShowImage", Callback = function(v)
		Settings.ShowImage = v
		window:_updateImage()
	end })
	overlay:AddSlider({ Name = "Image size", Min = 100, Max = 450, Increment = 10, Default = Settings.ImageSize, Flag = "LARP_ImageSize", Callback = function(v)
		Settings.ImageSize = v
		window:_updateImage()
	end })
	overlay:AddSlider({ Name = "Image opacity", Min = 0.1, Max = 1, Increment = 0.05, Default = Settings.ImageOpacity, Flag = "LARP_ImageOpacity", Callback = function(v)
		Settings.ImageOpacity = v
		window:_fadeImage()
	end })
	overlay:AddSlider({ Name = "Image bottom fade", Min = 0, Max = 0.8, Increment = 0.05, Default = Settings.ImageFade, Flag = "LARP_ImageFade", Callback = function(v)
		Settings.ImageFade = v
		window:_updateImage()
	end })
	overlay:AddToggle({ Name = "Image glow", Default = Settings.ImageGlow, Flag = "LARP_ImageGlow", Callback = function(v)
		Settings.ImageGlow = v
		window:_updateImage()
	end })
	overlay:AddToggle({ Name = "Image float", Default = Settings.ImageFloat, Flag = "LARP_ImageFloat", Callback = function(v)
		Settings.ImageFloat = v
	end })
	overlay:AddToggle({ Name = "Snowfall", Default = Settings.Snow, Flag = "LARP_Snow", Callback = function(v)
		Settings.Snow = v
	end })
	overlay:AddSlider({ Name = "Snow amount", Min = 10, Max = 200, Increment = 5, Default = Settings.SnowAmount, Flag = "LARP_SnowAmount", Callback = function(v)
		Settings.SnowAmount = v
	end })
	overlay:AddSlider({ Name = "Snow speed", Min = 0.2, Max = 3, Increment = 0.1, Default = Settings.SnowSpeed, Flag = "LARP_SnowSpeed", Callback = function(v)
		Settings.SnowSpeed = v
	end })
	overlay:AddToggle({ Name = "Hide image with menu", Default = Settings.ImageHideWithMenu, Flag = "LARP_ImageHideWithMenu", Callback = function(v)
		Settings.ImageHideWithMenu = v
		window:_fadeImage()
	end })
	overlay:AddButton({ Name = "Replay image intro", Callback = function()
		window:_playImageIntro()
	end })
	overlay:AddTextbox({ Name = "Image (asset id / file)", Default = window.ImageSource or "", Placeholder = "rbxassetid://... or larp.png", Flag = "LARP_Image", Callback = function(t)
		window:SetImage(t)
	end })

	-- Configs
	local configs = tab:AddPanel("Configs")
	local nameBox = configs:AddTextbox({ Name = "Config name", Placeholder = "my config" })
	local list = configs:AddDropdown({ Name = "Configs", Options = Library:ListConfigs() })
	local autoLabel = configs:AddLabel("Autoload: " .. (Library:GetAutoload() or "none"))

	local function refreshList()
		list:Refresh(Library:ListConfigs())
		autoLabel:Set("Autoload: " .. (Library:GetAutoload() or "none"))
	end
	local function report(ok, err, success)
		window:Notify("Configs", ok and success or tostring(err))
		refreshList()
	end

	configs:AddButton({ Name = "Save", Callback = function()
		local cfg = nameBox.Value ~= "" and nameBox.Value or list.Value
		if not cfg or cfg == "" then
			return window:Notify("Configs", "Enter a config name first")
		end
		local ok, err = Library:SaveConfig(cfg)
		report(ok, err, "Saved '" .. cfg .. "'")
	end })
	configs:AddButton({ Name = "Load", Callback = function()
		if not list.Value then
			return window:Notify("Configs", "Select a config first")
		end
		local ok, err = Library:LoadConfig(list.Value)
		report(ok, err, "Loaded '" .. list.Value .. "'")
	end })
	configs:AddButton({ Name = "Delete", Callback = function()
		if not list.Value then
			return window:Notify("Configs", "Select a config first")
		end
		local cfg = list.Value
		local ok, err = Library:DeleteConfig(cfg)
		report(ok, err, "Deleted '" .. cfg .. "'")
	end })
	configs:AddButton({ Name = "Set as autoload", Callback = function()
		if not list.Value then
			return window:Notify("Configs", "Select a config first")
		end
		local ok, err = Library:SetAutoload(list.Value)
		report(ok, err, "Autoload set to '" .. list.Value .. "'")
	end })
	configs:AddButton({ Name = "Clear autoload", Callback = function()
		local ok, err = Library:SetAutoload("")
		report(ok, err, "Autoload cleared")
	end })
	configs:AddButton({ Name = "Refresh list", Callback = refreshList })

	-- Auto save (remembers every toggle / slider / color / keybind / panel position)
	local save = tab:AddPanel("Save")
	local fs = hasFileSystem()
	Library._autoSave = Library:IsAutoSaveEnabled()
	save:AddLabel(fs and "Your changes save automatically" or "Needs executor file functions")
	save:AddToggle({ Name = "Auto save", Default = Library._autoSave, Callback = function(v)
		Library:SetAutoSaveEnabled(v)
		window:Notify("Save", v and "Auto save on" or "Auto save off", 2)
	end })
	save:AddButton({ Name = "Save now", Callback = function()
		local ok, err = Library:AutoSaveNow()
		window:Notify("Save", ok and "Saved" or tostring(err), 2)
	end })
	save:AddButton({ Name = "Restore last save", Callback = function()
		window:Notify("Save", Library:LoadAutoSave() and "Restored" or "Nothing saved yet", 2)
	end })
	save:AddButton({ Name = "Reset to defaults", Callback = function()
		if Library._defaults then
			Library:_apply(Library._defaults)
		end
		Library:ClearAutoSave()
		window:Notify("Save", "Everything reset to default", 3)
	end })

	-- Snapshot defaults, then restore: auto save wins, otherwise the autoload config
	local auto = Library:GetAutoload()
	task.defer(function()
		Library._defaults = Library:_serialize()
		if Library._autoSave and Library:LoadAutoSave() then
			window:Notify("Save", "Restored your last settings", 3)
		elseif auto and Library:LoadConfig(auto) then
			window:Notify("Configs", "Autoloaded '" .. auto .. "'")
		end
		Library._autoSaveReady = true
		Library._lastAutoSave = nil
	end)

	-- Writes to disk (at most once per second) whenever something changed
	if fs then
		task.spawn(function()
			while window.Gui.Parent do
				task.wait(1)
				if Library._autoSaveReady and Library._autoSave then
					local ok, json = pcall(HttpService.JSONEncode, HttpService, Library:_serialize())
					if ok and json ~= Library._lastAutoSave then
						Library._lastAutoSave = json
						pcall(writefile, Library:_autoSavePath(), json)
					end
				end
			end
		end)
	end

	return tab
end

return Library
