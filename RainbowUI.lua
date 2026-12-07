--[[
	RainbowUI  -  AMOLED + animated rainbow UI library for Roblox (mobile first)

	QUICK START
		local UI  = loadstring(game:HttpGet("<url to this file>"))()
		local win = UI:Window({ Title = "Rainbow Hub", Settings = true })

		local main = win:Tab("Main")
		main:Section("Player")
		main:Toggle("God mode", false, function(on) end)
		main:Slider("Walk speed", 16, 100, 16, function(v) end)
		main:Button("Teleport", function() end)
		main:Dropdown("Mode", { "Easy", "Hard" }, "Easy", function(v) end)
		main:Input("Name", "", function(text, enter) end)
		main:ColorPicker("Color", Color3.new(1, 0, 0), function(c) end)

		UI:Notify("Loaded!", { Title = "Rainbow Hub" })

	Every element also accepts a table:  main:Toggle({ Text = "X", Default = true, Callback = f, Flag = "x" })
	Elements with a Flag are mirrored into UI.Flags[flag].
	Calling win:Toggle(...) etc. without creating a tab puts the element in an implicit page.

	MULTI-TOUCH
		Every draggable control owns the exact touch (InputObject) that started on it.
		Other fingers can never steal it, and one drag ending can never unlock scrolling
		while another finger is still dragging (scroll lock is a counter).
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local Library = {
	Version = "1.0.0",
	Themes = {
		AMOLED = {
			Background = Color3.fromRGB(0, 0, 0),
			Surface = Color3.fromRGB(6, 6, 8),
			Elevated = Color3.fromRGB(14, 14, 18),
			Track = Color3.fromRGB(48, 48, 58),
			Stroke = Color3.fromRGB(32, 32, 40),
			Text = Color3.fromRGB(246, 246, 250),
			SubText = Color3.fromRGB(138, 138, 152),
		},
		Dark = {
			Background = Color3.fromRGB(16, 16, 18),
			Surface = Color3.fromRGB(24, 24, 28),
			Elevated = Color3.fromRGB(30, 30, 36),
			Track = Color3.fromRGB(62, 62, 72),
			Stroke = Color3.fromRGB(50, 50, 58),
			Text = Color3.fromRGB(240, 240, 244),
			SubText = Color3.fromRGB(150, 150, 162),
		},
	},
	ThemeName = "AMOLED",
	NotifyMode = "Floating", -- "Floating" | "Window" | "Both"
	ToggleKey = Enum.KeyCode.RightShift,
	Launcher = true, -- draggable round button that shows/hides the UI
	Flags = {},
	Locked = false,
	Rainbow = {
		Enabled = true,
		Speed = 0.12, -- full color cycles per second
		Saturation = 0.82,
		Brightness = 1,
		Hue = 0,
		Static = Color3.fromRGB(255, 70, 130), -- used when Enabled = false
	},
	_windows = {},
	_logs = {},
	_conns = {},
	_releasers = {},
	_visible = true,
}

Library.Theme = table.clone(Library.Themes.AMOLED)
Library.Theme.Radius = 10
Library.Theme.Scale = 1

------------------------------------------------------------------------------
-- Metrics (touch-first sizes on mobile, compact on desktop)
------------------------------------------------------------------------------

local M = {}

local function configure()
	local mobile = Library.Mobile
	if mobile == nil then
		mobile = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	end
	Library.Mobile = mobile
	if mobile then
		M.Row, M.Header, M.Tab, M.Text, M.Small = 48, 46, 42, 16, 13
		M.Hit, M.Knob, M.Bar, M.Sv, M.Hue = 38, 24, 6, 130, 28
		M.SwW, M.SwH, M.Pad, M.Gap, M.Scroll = 54, 30, 12, 8, 4
		M.Width, M.Height = 370, 330
	else
		M.Row, M.Header, M.Tab, M.Text, M.Small = 34, 36, 32, 14, 12
		M.Hit, M.Knob, M.Bar, M.Sv, M.Hue = 26, 16, 4, 110, 18
		M.SwW, M.SwH, M.Pad, M.Gap, M.Scroll = 42, 22, 10, 6, 3
		M.Width, M.Height = 400, 380
	end
end

------------------------------------------------------------------------------
-- Instance helpers
------------------------------------------------------------------------------

local function new(class, props, parent)
	local i = Instance.new(class)
	if i:IsA("GuiObject") then
		i.BorderSizePixel = 0
	end
	if i:IsA("GuiButton") then
		i.AutoButtonColor = false
	end
	if class == "TextLabel" or class == "TextButton" or class == "TextBox" then
		i.BackgroundTransparency = 1
		i.Font = Enum.Font.GothamMedium
		i.TextSize = M.Text
		i.TextXAlignment = Enum.TextXAlignment.Left
	end
	for k, v in pairs(props) do
		i[k] = v
	end
	i.Parent = parent
	return i
end

local function tween(inst, seconds, props)
	TweenService:Create(inst, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
end

------------------------------------------------------------------------------
-- Theme registry
------------------------------------------------------------------------------

local themeRegistry = {}

local function themed(inst, fn)
	fn(Library.Theme)
	themeRegistry[#themeRegistry + 1] = { inst, fn }
end

local function paint(inst, prop, key)
	themed(inst, function(t)
		inst[prop] = t[key]
	end)
end

local function applyTheme()
	for i = #themeRegistry, 1, -1 do
		local r = themeRegistry[i]
		if r[1].Parent == nil then
			table.remove(themeRegistry, i)
		else
			r[2](Library.Theme)
		end
	end
end

------------------------------------------------------------------------------
-- Rainbow engine: one shared hue, pushed to every registered gradient / color
------------------------------------------------------------------------------

local gradients = {} -- [UIGradient] = true
local solids = {} -- [Instance] = property name

local function rainbowSeq(hue)
	local R = Library.Rainbow
	local keys = {}
	local n = 8
	for k = 0, n do
		keys[#keys + 1] = ColorSequenceKeypoint.new(k / n, Color3.fromHSV((hue + k / n) % 1, R.Saturation, R.Brightness))
	end
	return ColorSequence.new(keys)
end

local function currentSeq()
	local R = Library.Rainbow
	if R.Enabled then
		return rainbowSeq(R.Hue)
	end
	return ColorSequence.new(R.Static)
end

local function currentColor()
	local R = Library.Rainbow
	if R.Enabled then
		return Color3.fromHSV(R.Hue, R.Saturation, R.Brightness)
	end
	return R.Static
end

local function refreshRainbow()
	local seq, col = currentSeq(), currentColor()
	for g in pairs(gradients) do
		if g.Parent == nil then
			gradients[g] = nil
		else
			g.Color = seq
		end
	end
	for inst, prop in pairs(solids) do
		if inst.Parent == nil then
			solids[inst] = nil
		else
			inst[prop] = col
		end
	end
end

-- Adds a rainbow UIGradient to `parent` (the parent's own color must be WHITE).
local function rainbow(parent, props)
	local g = Instance.new("UIGradient")
	if props then
		for k, v in pairs(props) do
			g[k] = v
		end
	end
	g.Color = currentSeq()
	g.Parent = parent
	gradients[g] = true
	return g
end

-- For properties a gradient cannot reach (scrollbar color etc.).
local function rainbowSolid(inst, prop)
	inst[prop] = currentColor()
	solids[inst] = prop
end

------------------------------------------------------------------------------
-- Small widgets
------------------------------------------------------------------------------

local function corner(inst, delta)
	local c = new("UICorner", {}, inst)
	themed(c, function(t)
		c.CornerRadius = UDim.new(0, math.max(0, t.Radius + (delta or 0)))
	end)
end

local function pill(inst)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, inst)
end

local function outline(inst, thickness, transparency)
	local s = new("UIStroke", {
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, inst)
	paint(s, "Color", "Stroke")
	return s
end

local function rainbowStroke(inst, thickness)
	local s = new("UIStroke", {
		Thickness = thickness or 1.5,
		Color = WHITE,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, inst)
	return s, rainbow(s)
end

local function label(parent, props, key)
	local l = new("TextLabel", props, parent)
	paint(l, "TextColor3", key or "Text")
	return l
end

local zCounter = 1
local function nextZ()
	zCounter = zCounter + 1
	if zCounter > 900 then
		-- renormalize so the newest window can always stay on top
		local list = table.clone(Library._windows)
		table.sort(list, function(a, b)
			return a.Frame.ZIndex < b.Frame.ZIndex
		end)
		for i, w in ipairs(list) do
			w.Frame.ZIndex = i
		end
		zCounter = #list + 1
	end
	return zCounter
end

------------------------------------------------------------------------------
-- Pointer ownership (the multi-touch fix)
------------------------------------------------------------------------------

local function isPress(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end

local function finished(i)
	local s = i.UserInputState
	return s == Enum.UserInputState.End or s == Enum.UserInputState.Cancel
end

--[[
	Makes `target` draggable. Each call owns its own `active` InputObject, so:
	  * two fingers can drive two different controls at the same time
	  * a second finger on the same control is ignored (it can't hijack the first)
	  * a lost "touch ended" event can't wedge anything (stale inputs are detected)
	  * page scrolling is disabled with a COUNTER, so one drag ending doesn't
	    re-enable scrolling while another finger is still dragging.
]]
local function pointer(owner, target, h, lockScroll)
	local active

	local function release()
		if not active then
			return
		end
		active = nil
		if lockScroll and owner._scrollLock then
			owner:_scrollLock(-1)
		end
		if h.End then
			h.End()
		end
	end
	table.insert(owner._releasers, release)

	target.InputBegan:Connect(function(input)
		if not isPress(input) or owner.Locked then
			return
		end
		if active then
			if finished(active) then
				release() -- stale: its end event was lost
			else
				return -- this control already belongs to another finger
			end
		end
		active = input
		if lockScroll and owner._scrollLock then
			owner:_scrollLock(1)
		end
		h.Begin(input)
	end)

	table.insert(
		owner._conns,
		UserInputService.InputChanged:Connect(function(input)
			if not active then
				return
			end
			if owner.Locked or finished(active) then
				release()
				return
			end
			if active.UserInputType == Enum.UserInputType.Touch then
				if input == active then
					h.Move(input)
				end
			elseif input.UserInputType == Enum.UserInputType.MouseMovement then
				h.Move(input)
			end
		end)
	)

	table.insert(
		owner._conns,
		UserInputService.InputEnded:Connect(function(input)
			if not active then
				return
			end
			if active.UserInputType == Enum.UserInputType.Touch then
				if input == active then
					release()
				end
			elseif input.UserInputType == active.UserInputType then
				release()
			end
		end)
	)

	table.insert(
		owner._conns,
		UserInputService.WindowFocusReleased:Connect(function()
			release()
		end)
	)
end

local function releaseAll(owner)
	for _, fn in ipairs(owner._releasers) do
		fn()
	end
end

------------------------------------------------------------------------------
-- Screen helpers
------------------------------------------------------------------------------

-- Size of the usable area in "virtual" pixels (screen size / UI scale).
local function viewport()
	local gui = Library._gui
	local s = gui and gui.AbsoluteSize or Vector2.new(0, 0)
	if s.X < 2 or s.Y < 2 then
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
		s = vp - GuiService:GetGuiInset()
	end
	return s / Library.Theme.Scale
end

------------------------------------------------------------------------------
-- GUI root, launcher, toasts
------------------------------------------------------------------------------

local function buildLauncher(gui)
	local size = Library.Mobile and 54 or 42
	local btn = new("TextButton", {
		Name = "Launcher",
		Text = "",
		Size = UDim2.fromOffset(size, size),
		Position = UDim2.new(1, -(size + 10), 0.4, 0),
		BackgroundColor3 = BLACK,
		BackgroundTransparency = 0.08,
		ZIndex = 800,
	}, gui)
	pill(btn)
	rainbowStroke(btn, 2.5)
	for k = -1, 1 do
		local bar = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, k * math.floor(size / 8)),
			Size = UDim2.fromOffset(math.floor(size * 0.4), 3),
			BackgroundColor3 = WHITE,
			ZIndex = 801,
		}, btn)
		pill(bar)
	end

	local startPos, startIn, moved
	pointer(Library, btn, {
		Begin = function(i)
			startPos, startIn, moved = btn.Position, i.Position, false
		end,
		Move = function(i)
			local d = i.Position - startIn
			if d.Magnitude > 8 then
				moved = true
			end
			if moved then
				local s = gui.AbsoluteSize
				local x = math.clamp(startPos.X.Offset + d.X, 0, math.max(0, s.X - size))
				local y = math.clamp(startPos.Y.Offset + d.Y, 0, math.max(0, s.Y - size))
				btn.Position = UDim2.fromOffset(x, y)
			end
		end,
		End = function()
			if moved == false then
				Library:Toggle()
			end
		end,
	}, false)
	Library._launcher = btn
end

local function ensureGui()
	if Library._gui and Library._gui.Parent then
		return Library._gui
	end
	configure()

	local gui = Instance.new("ScreenGui")
	gui.Name = "RainbowUI"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 100
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	Library._gui = gui

	-- Root holds all windows; it is scaled by UIScale but still fills the screen.
	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, gui)
	local rootScale = new("UIScale", {}, root)
	themed(rootScale, function(t)
		rootScale.Scale = t.Scale
		root.Size = UDim2.fromScale(1 / t.Scale, 1 / t.Scale)
	end)
	Library._root = root
	root.Visible = Library._visible

	-- Toasts live outside Root so they still show while the UI is hidden.
	local toastW = Library.Mobile and 280 or 300
	local toasts = new("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(Library.Mobile and 0.5 or 1, 0),
		Position = Library.Mobile and UDim2.new(0.5, 0, 0, 8) or UDim2.new(1, -12, 0, 12),
		Size = UDim2.fromOffset(toastW, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = 1000,
	}, gui)
	local toastScale = new("UIScale", {}, toasts)
	themed(toastScale, function(t)
		toastScale.Scale = t.Scale
	end)
	new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
		HorizontalAlignment = Library.Mobile and Enum.HorizontalAlignment.Center or Enum.HorizontalAlignment.Right,
	}, toasts)
	Library._toasts = toasts

	-- Rainbow animation (~30 fps is plenty and keeps it cheap on phones)
	local acc = 0
	Library._hb = RunService.Heartbeat:Connect(function(dt)
		local R = Library.Rainbow
		if not R.Enabled then
			return
		end
		acc = acc + dt
		if acc < 1 / 30 then
			return
		end
		R.Hue = (R.Hue + acc * R.Speed) % 1
		acc = 0
		refreshRainbow()
	end)

	table.insert(
		Library._conns,
		UserInputService.InputBegan:Connect(function(input, processed)
			if not processed and Library.ToggleKey and input.KeyCode == Library.ToggleKey then
				Library:Toggle()
			end
		end)
	)
	table.insert(
		Library._conns,
		gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			for _, w in ipairs(Library._windows) do
				w:_fit()
			end
		end)
	)

	if Library.Launcher then
		buildLauncher(gui)
	end
	return gui
end

------------------------------------------------------------------------------
-- Elements
------------------------------------------------------------------------------

local Builders = {}

local function rowFrame(page, height)
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, height or M.Row) }, page.Body)
	paint(f, "BackgroundColor3", "Elevated")
	corner(f, -2)
	outline(f, 1, 0.5)
	return f
end

local function fireFn(o)
	local cb = o.Callback
	return function(...)
		if o.Flag then
			Library.Flags[o.Flag] = (...)
		end
		if cb then
			task.spawn(cb, ...)
		end
	end
end

-- Expandable card (head button + body) used by Dropdown and ColorPicker
local function expandable(page)
	local box = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, page.Body)
	paint(box, "BackgroundColor3", "Elevated")
	corner(box, -2)
	outline(box, 1, 0.5)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, box)
	local head = new("TextButton", { Size = UDim2.new(1, 0, 0, M.Row), Text = "", LayoutOrder = 1 }, box)
	return box, head
end

function Builders.Section(page, o)
	local l = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, M.Small + 14),
		Text = string.upper(o.Text or "Section"),
		Font = Enum.Font.GothamBold,
		TextSize = M.Small,
		TextColor3 = WHITE,
		TextYAlignment = Enum.TextYAlignment.Bottom,
	}, page.Body)
	rainbow(l)
	new("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingBottom = UDim.new(0, 2) }, l)
	local el = { Instance = l }
	function el:Set(t)
		l.Text = string.upper(tostring(t))
	end
	return el
end

function Builders.Label(page, o)
	local l = label(page.Body, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Text = o.Text or "",
		TextWrapped = true,
		TextSize = M.Text - 1,
	}, "SubText")
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 4),
		PaddingRight = UDim.new(0, 4),
		PaddingTop = UDim.new(0, 2),
		PaddingBottom = UDim.new(0, 2),
	}, l)
	local el = { Instance = l }
	function el:Get()
		return l.Text
	end
	function el:Set(t)
		l.Text = tostring(t)
	end
	return el
end

function Builders.Button(page, o)
	local win = page.Win
	local fire = fireFn(o)
	local b = new("TextButton", {
		Size = UDim2.new(1, 0, 0, M.Row),
		Text = o.Text or "Button",
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundTransparency = 0,
	}, page.Body)
	paint(b, "BackgroundColor3", "Elevated")
	paint(b, "TextColor3", "Text")
	corner(b, -2)
	rainbowStroke(b, 1.5)
	b.Activated:Connect(function()
		if win.Locked then
			return
		end
		b.BackgroundColor3 = Library.Theme.Track
		tween(b, 0.3, { BackgroundColor3 = Library.Theme.Elevated })
		fire()
	end)
	local el = { Instance = b }
	function el:SetText(t)
		b.Text = tostring(t)
	end
	return el
end

function Builders.Toggle(page, o)
	local win = page.Win
	local fire = fireFn(o)
	local state = o.Default == true
	local r = rowFrame(page)
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), Text = "" }, r)
	label(r, {
		Position = UDim2.fromOffset(M.Pad, 0),
		Size = UDim2.new(1, -(M.Pad * 2 + M.SwW), 1, 0),
		Text = o.Text or "Toggle",
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")

	local sw = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -M.Pad, 0.5, 0),
		Size = UDim2.fromOffset(M.SwW, M.SwH),
		BackgroundColor3 = WHITE,
	}, r)
	pill(sw)
	local grad = rainbow(sw)
	local ks = M.SwH - 8
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.fromOffset(ks, ks),
	}, sw)
	pill(knob)

	local function skin(t)
		grad.Enabled = state
		sw.BackgroundColor3 = state and WHITE or t.Track
		knob.BackgroundColor3 = state and BLACK or t.SubText
	end
	themed(sw, skin)

	local function render(animate)
		skin(Library.Theme)
		local goal = UDim2.new(state and 1 or 0, state and -(ks + 4) or 4, 0.5, 0)
		if animate then
			tween(knob, 0.15, { Position = goal })
		else
			knob.Position = goal
		end
	end
	render(false)

	local el = { Instance = r }
	function el:Get()
		return state
	end
	function el:Set(v, silent)
		state = v and true or false
		render(true)
		if not silent then
			fire(state)
		end
	end
	hit.Activated:Connect(function()
		if not win.Locked then
			el:Set(not state)
		end
	end)
	return el
end

function Builders.Slider(page, o)
	local win = page.Win
	local fire = fireFn(o)
	local min, max, step = o.Min or 0, o.Max or 100, o.Step or 1
	if max < min then
		min, max = max, min
	end
	if step <= 0 then
		step = 1
	end
	local value
	local lineH = M.Text + 14
	local r = rowFrame(page, lineH + M.Hit + 8)

	label(r, {
		Position = UDim2.fromOffset(M.Pad, 4),
		Size = UDim2.new(1, -(M.Pad * 2 + 80), 0, lineH),
		Text = o.Text or "Slider",
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")

	-- the value is also a TextBox: tap it to type an exact number
	local box = new("TextBox", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -M.Pad, 0, 4),
		Size = UDim2.fromOffset(76, lineH),
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Enum.Font.GothamBold,
		ClearTextOnFocus = true,
		Text = "",
	}, r)
	paint(box, "TextColor3", "SubText")
	paint(box, "PlaceholderColor3", "SubText")
	table.insert(win._onLock, function(locked)
		box.TextEditable = not locked
		if locked then
			box:ReleaseFocus()
		end
	end)

	-- touch zone (big) + visible bar (thin)
	local zone = new("Frame", {
		Position = UDim2.new(0, 0, 1, -(M.Hit + 6)),
		Size = UDim2.new(1, 0, 0, M.Hit + 4),
		BackgroundTransparency = 1,
		Active = true,
	}, r)
	local bar = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, M.Pad + M.Knob / 2, 0.5, 0),
		Size = UDim2.new(1, -(M.Pad * 2 + M.Knob), 0, M.Bar),
	}, zone)
	paint(bar, "BackgroundColor3", "Track")
	pill(bar)
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = WHITE }, bar)
	pill(fill)
	rainbow(fill)
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(M.Knob, M.Knob),
		BackgroundColor3 = WHITE,
		ZIndex = 2,
	}, bar)
	pill(knob)
	rainbowStroke(knob, 2)

	local function fmt(v)
		return tostring(v)
	end

	local function apply(v, silent, dedupe)
		v = math.clamp(min + math.floor((v - min) / step + 0.5) * step, min, max)
		v = math.floor(v * 10000 + 0.5) / 10000
		local changed = v ~= value
		value = v
		local a = max > min and (v - min) / (max - min) or 0
		fill.Size = UDim2.fromScale(a, 1)
		knob.Position = UDim2.fromScale(a, 0.5)
		box.Text = fmt(v)
		if not silent and (changed or not dedupe) then
			fire(v)
		end
	end
	apply(o.Default or min, true)

	box.FocusLost:Connect(function()
		local n = tonumber(box.Text)
		if n and not win.Locked then
			apply(n, false, false)
		else
			box.Text = fmt(value)
		end
	end)

	local function fromInput(i)
		local w = math.max(bar.AbsoluteSize.X, 1)
		local a = math.clamp((i.Position.X - bar.AbsolutePosition.X) / w, 0, 1)
		apply(min + (max - min) * a, o.OnRelease == true, true)
	end
	pointer(win, zone, {
		Begin = function(i)
			tween(knob, 0.1, { Size = UDim2.fromOffset(M.Knob + 6, M.Knob + 6) })
			fromInput(i)
		end,
		Move = fromInput,
		End = function()
			tween(knob, 0.12, { Size = UDim2.fromOffset(M.Knob, M.Knob) })
			if o.OnRelease then
				fire(value)
			end
		end,
	}, true)

	local el = { Instance = r }
	function el:Get()
		return value
	end
	function el:Set(v, silent)
		apply(v, silent)
	end
	return el
end

function Builders.Input(page, o)
	local win = page.Win
	local fire = fireFn(o)
	local lh, bh = M.Text + 10, M.Row - 6
	local r = rowFrame(page, lh + bh + 14)
	label(r, {
		Position = UDim2.fromOffset(M.Pad, 4),
		Size = UDim2.new(1, -M.Pad * 2, 0, lh),
		Text = o.Text or "Input",
	}, "Text")
	local box = new("TextBox", {
		Position = UDim2.fromOffset(M.Pad, lh + 8),
		Size = UDim2.new(1, -M.Pad * 2, 0, bh),
		BackgroundTransparency = 0,
		Text = o.Default or "",
		PlaceholderText = o.Placeholder or "Tap to type...",
		ClearTextOnFocus = false,
	}, r)
	paint(box, "BackgroundColor3", "Background")
	paint(box, "TextColor3", "Text")
	paint(box, "PlaceholderColor3", "SubText")
	corner(box, -4)
	new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, box)
	local stroke = outline(box, 1.5)
	stroke.Color = Library.Theme.Stroke
	local grad = rainbow(stroke)
	grad.Enabled = false
	-- the stroke's base color must be white while the rainbow is active
	local focused = false
	themed(stroke, function(t)
		stroke.Color = focused and WHITE or t.Stroke
	end)

	table.insert(win._onLock, function(locked)
		box.TextEditable = not locked
		if locked then
			box:ReleaseFocus()
		end
	end)
	box.Focused:Connect(function()
		focused = true
		stroke.Color = WHITE
		grad.Enabled = true
	end)
	box.FocusLost:Connect(function(enter)
		focused = false
		grad.Enabled = false
		stroke.Color = Library.Theme.Stroke
		fire(box.Text, enter)
	end)

	local el = { Instance = r }
	function el:Get()
		return box.Text
	end
	function el:Set(t, silent)
		box.Text = tostring(t)
		if not silent then
			fire(box.Text, false)
		end
	end
	return el
end

function Builders.ColorPicker(page, o)
	local win = page.Win
	local fire = fireFn(o)
	local start = o.Default or Library.Rainbow.Static
	local h, s, v = start:ToHSV()
	local pad = M.Pad
	local box, head = expandable(page)

	label(head, {
		Position = UDim2.fromOffset(pad, 0),
		Size = UDim2.new(1, -(pad * 2 + 110), 1, 0),
		Text = o.Text or "Color",
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	local swatch = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -pad, 0.5, 0),
		Size = UDim2.fromOffset(M.Row, M.Row - 16),
	}, head)
	corner(swatch, -4)
	outline(swatch)
	local hex = label(head, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -(pad * 2 + M.Row), 0, 0),
		Size = UDim2.fromOffset(70, M.Row),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = M.Small,
	}, "SubText")

	local panel = new("Frame", {
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, M.Sv + M.Hue + 30),
		BackgroundTransparency = 1,
		Visible = false,
	}, box)

	local svHolder = new("Frame", {
		Position = UDim2.fromOffset(pad, 2),
		Size = UDim2.new(1, -pad * 2, 0, M.Sv),
		BackgroundTransparency = 1,
		Active = true,
	}, panel)
	local svBg = new("Frame", { Size = UDim2.fromScale(1, 1) }, svHolder)
	new("UICorner", { CornerRadius = UDim.new(0, 6) }, svBg)
	local white = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE }, svBg)
	new("UICorner", { CornerRadius = UDim.new(0, 6) }, white)
	new("UIGradient", { Transparency = NumberSequence.new(0, 1) }, white)
	local black = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK }, svBg)
	new("UICorner", { CornerRadius = UDim.new(0, 6) }, black)
	new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }, black)
	local svCursor = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(16, 16),
		BackgroundTransparency = 1,
	}, svHolder)
	pill(svCursor)
	new("UIStroke", { Color = WHITE, Thickness = 2 }, svCursor)

	local hueHolder = new("Frame", {
		Position = UDim2.fromOffset(pad, M.Sv + 14),
		Size = UDim2.new(1, -pad * 2, 0, M.Hue),
		BackgroundTransparency = 1,
		Active = true,
	}, panel)
	local hueBg = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE }, hueHolder)
	new("UICorner", { CornerRadius = UDim.new(0, 6) }, hueBg)
	local keys = {}
	for k = 0, 6 do
		keys[#keys + 1] = ColorSequenceKeypoint.new(k / 6, Color3.fromHSV((k / 6) % 1, 1, 1))
	end
	new("UIGradient", { Color = ColorSequence.new(keys) }, hueBg)
	local hueCursor = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(8, M.Hue + 8),
		BackgroundColor3 = WHITE,
	}, hueHolder)
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, hueCursor)
	new("UIStroke", { Color = BLACK, Thickness = 1.5 }, hueCursor)

	local function refresh()
		local c = Color3.fromHSV(h, s, v)
		swatch.BackgroundColor3 = c
		hex.Text = "#" .. string.upper(c:ToHex())
		svBg.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
		svCursor.Position = UDim2.fromScale(s, 1 - v)
		hueCursor.Position = UDim2.fromScale(h, 0.5)
		return c
	end
	refresh()

	local function svInput(i)
		s = math.clamp((i.Position.X - svHolder.AbsolutePosition.X) / math.max(svHolder.AbsoluteSize.X, 1), 0, 1)
		v = 1 - math.clamp((i.Position.Y - svHolder.AbsolutePosition.Y) / math.max(svHolder.AbsoluteSize.Y, 1), 0, 1)
		fire(refresh())
	end
	local function hueInput(i)
		h = math.clamp((i.Position.X - hueHolder.AbsolutePosition.X) / math.max(hueHolder.AbsoluteSize.X, 1), 0, 1)
		fire(refresh())
	end
	pointer(win, svHolder, { Begin = svInput, Move = svInput }, true)
	pointer(win, hueHolder, { Begin = hueInput, Move = hueInput }, true)

	head.Activated:Connect(function()
		panel.Visible = not panel.Visible
	end)

	local el = { Instance = box }
	function el:Get()
		return Color3.fromHSV(h, s, v)
	end
	function el:Set(c, silent)
		h, s, v = c:ToHSV()
		local out = refresh()
		if not silent then
			fire(out)
		end
	end
	return el
end

function Builders.List(page, o)
	local win = page.Win
	local fire = fireFn(o)
	local multi = o.Multi == true
	local items = table.clone(o.Items or {})
	local selected
	if multi then
		selected = {}
		for _, n in ipairs(type(o.Default) == "table" and o.Default or {}) do
			selected[n] = true
		end
	else
		selected = o.Default
	end
	local entries = {}
	local build

	local box, head = expandable(page)
	label(head, {
		Position = UDim2.fromOffset(M.Pad, 0),
		Size = UDim2.new(0.45, -M.Pad, 1, 0),
		Text = o.Text or "Dropdown",
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	local current = label(head, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -(M.Pad + 22), 0, 0),
		Size = UDim2.new(0.55, -(M.Pad + 22), 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "SubText")
	local arrow = label(head, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -M.Pad, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		Text = ">",
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, "SubText")

	local panel = new("ScrollingFrame", {
		LayoutOrder = 2,
		BackgroundTransparency = 1,
		ScrollBarThickness = M.Scroll,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = false,
	}, box)
	rainbowSolid(panel, "ScrollBarImageColor3")
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, panel)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
		PaddingTop = UDim.new(0, 2),
		PaddingBottom = UDim.new(0, 8),
	}, panel)

	local function isSel(n)
		if multi then
			return selected[n] == true
		end
		return selected == n
	end
	local function chosen()
		local out = {}
		for _, n in ipairs(items) do
			if selected[n] then
				table.insert(out, n)
			end
		end
		return out
	end
	local function value()
		return multi and chosen() or selected
	end
	local function summary()
		if multi then
			local l = chosen()
			return #l > 0 and table.concat(l, ", ") or "None"
		end
		return selected ~= nil and tostring(selected) or "None"
	end
	local function restyle()
		for _, e in ipairs(entries) do
			e.skin(Library.Theme)
		end
		current.Text = summary()
	end
	local function setOpen(open)
		panel.Visible = open
		tween(arrow, 0.15, { Rotation = open and 90 or 0 })
	end

	local function pick(name)
		if win.Locked then
			return
		end
		if multi then
			selected[name] = not selected[name] or nil
		else
			selected = name
			setOpen(false)
		end
		restyle()
		fire(value())
	end

	function build()
		for _, e in ipairs(entries) do
			e.btn:Destroy()
		end
		entries = {}
		local itemH = M.Row - 6
		for idx, name in ipairs(items) do
			local b = new("TextButton", {
				LayoutOrder = idx,
				Size = UDim2.new(1, 0, 0, itemH),
				Text = tostring(name),
				BackgroundTransparency = 0,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, panel)
			new("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 8) }, b)
			corner(b, -4)
			local mark = new("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, -8, 0.5, 0),
				Size = UDim2.new(0, 3, 0.6, 0),
				BackgroundColor3 = WHITE,
			}, b)
			pill(mark)
			rainbow(mark, { Rotation = 90 })
			local function skin(t)
				local on = isSel(name)
				b.BackgroundColor3 = on and t.Elevated or t.Background
				b.TextColor3 = on and t.Text or t.SubText
				mark.Visible = on
			end
			themed(b, skin)
			entries[#entries + 1] = { btn = b, skin = skin }
			b.Activated:Connect(function()
				pick(name)
			end)
		end
		local shown = math.min(#items, 5)
		panel.Size = UDim2.new(1, 0, 0, shown * itemH + math.max(0, shown - 1) * 4 + 10)
		restyle()
	end
	build()

	head.Activated:Connect(function()
		setOpen(not panel.Visible)
	end)

	local el = { Instance = box }
	function el:Get()
		return value()
	end
	function el:Set(v, silent)
		if multi then
			selected = {}
			for _, n in ipairs(v or {}) do
				selected[n] = true
			end
		else
			selected = v
		end
		restyle()
		if not silent then
			fire(value())
		end
	end
	function el:Refresh(newItems)
		items = table.clone(newItems)
		local valid = {}
		for _, n in ipairs(items) do
			valid[n] = true
		end
		if multi then
			for n in pairs(selected) do
				if not valid[n] then
					selected[n] = nil
				end
			end
		elseif not valid[selected] then
			selected = nil
		end
		build()
	end
	return el
end

function Builders.Log(page, o)
	local f = new("ScrollingFrame", {
		Size = UDim2.new(1, 0, 0, o.Height or 150),
		BackgroundTransparency = 0,
		ScrollBarThickness = M.Scroll,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, page.Body)
	paint(f, "BackgroundColor3", "Elevated")
	rainbowSolid(f, "ScrollBarImageColor3")
	corner(f, -2)
	outline(f, 1, 0.5)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, f)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
	}, f)

	local lines, count = {}, 0
	local el = { Instance = f }
	function el:Add(text, title)
		count = count + 1
		lines[#lines + 1] = label(f, {
			LayoutOrder = count,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			TextSize = M.Small + 1,
			Text = os.date("%H:%M") .. "  " .. (title and (title .. ": ") or "") .. text,
		}, "Text")
		if #lines > 60 then
			table.remove(lines, 1):Destroy()
		end
		task.delay(0.05, function()
			if f.Parent then
				f.CanvasPosition = Vector2.new(0, f.AbsoluteCanvasSize.Y)
			end
		end)
	end
	function el:Clear()
		for _, l in ipairs(lines) do
			l:Destroy()
		end
		lines = {}
	end
	if o.Id then
		Library._logs[o.Id] = el
		el._cleanup = function()
			if Library._logs[o.Id] == el then
				Library._logs[o.Id] = nil
			end
		end
	end
	return el
end

------------------------------------------------------------------------------
-- Argument parsing: positional OR table
------------------------------------------------------------------------------

local SIGNATURES = {
	Section = { "Text" },
	Label = { "Text" },
	Button = { "Text", "Callback" },
	Toggle = { "Text", "Default", "Callback" },
	Slider = { "Text", "Min", "Max", "Default", "Callback" },
	Input = { "Text", "Default", "Callback" },
	ColorPicker = { "Text", "Default", "Callback" },
	List = { "Text", "Items", "Default", "Callback" },
	Log = { "Height" },
}

local ALIASES = {
	Dropdown = "List",
	Color = "ColorPicker",
	TextBox = "Input",
	Textbox = "Input",
	Header = "Section",
}

local function normalize(kind, first, ...)
	if type(first) == "table" then
		return first
	end
	local o = {}
	local args = table.pack(first, ...)
	for idx, key in ipairs(SIGNATURES[kind]) do
		local v = args[idx]
		if type(v) == "function" and key ~= "Callback" then
			o.Callback = v -- allows e.g. Toggle("Name", function() end)
		elseif v ~= nil then
			o[key] = v
		end
	end
	if o.Text ~= nil and type(o.Text) ~= "string" then
		o.Text = tostring(o.Text)
	end
	return o
end

------------------------------------------------------------------------------
-- Page (a tab's content)
------------------------------------------------------------------------------

local Page = {}
Page.__index = Page

for name, build in pairs(Builders) do
	Page[name] = function(self, ...)
		local o = normalize(name, ...)
		local el = build(self, o)
		self._count = self._count + 1
		el.Instance.LayoutOrder = self._count
		if o.Flag and el.Get then
			Library.Flags[o.Flag] = el:Get()
		end
		table.insert(self.Win._items, el)
		return el
	end
end
for alias, target in pairs(ALIASES) do
	Page[alias] = Page[target]
end

function Page:Select()
	self.Win:_select(self)
end

------------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------------

local Window = {}
Window.__index = Window

for name in pairs(Builders) do
	Window[name] = function(self, ...)
		local p = self:_default()
		return p[name](p, ...)
	end
end
for alias, target in pairs(ALIASES) do
	Window[alias] = Window[target]
end

function Window:_default()
	if #self._pages == 0 then
		self:Tab("Main")
	end
	return self._pages[#self._pages]
end

function Window:_scrollLock(delta)
	self._scrollLocks = math.max(0, self._scrollLocks + delta)
	for _, p in ipairs(self._pages) do
		p.Body.ScrollingEnabled = self._scrollLocks == 0
	end
end

function Window:_layout()
	local showTabs = #self._pages > 1
	self._tabBar.Visible = showTabs
	local top = M.Header + (showTabs and M.Tab or 0)
	self._content.Position = UDim2.fromOffset(0, top)
	self._content.Size = UDim2.new(1, 0, 1, -top)
end

function Window:_place(x, y)
	local v = viewport()
	local w = self.Frame.Size.X.Offset
	x = math.clamp(x, 90 - w, math.max(90 - w, v.X - 90))
	y = math.clamp(y, 0, math.max(0, v.Y - M.Header))
	self.Frame.Position = UDim2.fromOffset(x, y)
end

function Window:_fit(animate)
	local v = viewport()
	local w = math.max(220, math.min(self._desiredW, v.X - 12))
	local h = self.Minimized and M.Header or math.max(M.Header + 90, math.min(self._desiredH, v.Y - 12))
	local goal = UDim2.fromOffset(w, h)
	if animate then
		tween(self.Frame, 0.18, { Size = goal })
	else
		self.Frame.Size = goal
	end
	local pos = self.Frame.Position
	local y = pos.Y.Offset
	if not self.Minimized and y + h > v.Y then
		y = math.max(0, v.Y - h)
	end
	local x = math.clamp(pos.X.Offset, 90 - w, math.max(90 - w, v.X - 90))
	self.Frame.Position = UDim2.fromOffset(x, y)
end

function Window:_select(page)
	self._active = page
	for _, p in ipairs(self._pages) do
		local on = p == page
		p.Body.Visible = on
		p._skin(Library.Theme)
	end
end

function Window:Tab(name)
	name = tostring(name or "Tab")
	local page = setmetatable({ Win = self, Name = name, _count = 0 }, Page)

	local body = new("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ScrollBarThickness = M.Scroll,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Visible = false,
	}, self._content)
	rainbowSolid(body, "ScrollBarImageColor3")
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, M.Gap) }, body)
	new("UIPadding", {
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 14),
		PaddingLeft = UDim.new(0, M.Gap + 2),
		PaddingRight = UDim.new(0, M.Gap + 2),
	}, body)
	page.Body = body

	local tb = new("TextButton", {
		Name = name,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Text = name,
		Font = Enum.Font.GothamBold,
		TextSize = M.Text - 1,
		TextXAlignment = Enum.TextXAlignment.Center,
		LayoutOrder = #self._pages + 1,
	}, self._tabBar)
	new("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, tb)
	local underline = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -2),
		Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = WHITE,
	}, tb)
	pill(underline)
	rainbow(underline)
	page._skin = function(t)
		local on = self._active == page
		tb.TextColor3 = on and t.Text or t.SubText
		underline.Visible = on
	end
	themed(tb, page._skin)
	tb.Activated:Connect(function()
		self:_select(page)
	end)

	table.insert(self._pages, page)
	body.ScrollingEnabled = self._scrollLocks == 0
	if #self._pages == 1 then
		self:_select(page)
	end
	self:_layout()
	return page
end

function Window:Minimize(state)
	if state == nil then
		state = not self.Minimized
	end
	self.Minimized = state
	self._plus.Visible = state
	self:_fit(true)
end

function Window:Lock(state)
	if state == nil then
		state = not self.Locked
	end
	self.Locked = state
	if state then
		releaseAll(self)
	end
	self._skinLock(self.Library.Theme)
	for _, fn in ipairs(self._onLock) do
		fn(state)
	end
end

function Window:SetTitle(t)
	self.Title = tostring(t)
	self.TitleLabel.Text = self.Title
end

function Window:Destroy()
	releaseAll(self)
	for _, c in ipairs(self._conns) do
		c:Disconnect()
	end
	for _, el in ipairs(self._items) do
		if el._cleanup then
			el._cleanup()
		end
	end
	local idx = table.find(self.Library._windows, self)
	if idx then
		table.remove(self.Library._windows, idx)
	end
	self.Frame:Destroy()
end

-- Adds a ready-made "Settings" tab (rainbow, theme, scale, notifications).
function Window:Settings()
	if self._settings then
		return self._settings
	end
	local lib = self.Library
	local t = self:Tab("Settings")
	self._settings = t

	t:Section("Rainbow")
	local rb = t:Toggle("Rainbow accent", lib.Rainbow.Enabled, function(on)
		lib:SetRainbow(on)
	end)
	t:Slider({
		Text = "Rainbow speed",
		Min = 1,
		Max = 100,
		Default = math.clamp(math.floor(lib.Rainbow.Speed / 0.6 * 100 + 0.5), 1, 100),
		Callback = function(v)
			lib:SetSpeed(v / 100 * 0.6)
		end,
	})
	t:ColorPicker("Static color (turns rainbow off)", lib.Rainbow.Static, function(c)
		lib:SetAccent(c)
		rb:Set(false, true)
	end)

	t:Section("Look")
	t:Dropdown("Theme", { "AMOLED", "Dark" }, lib.ThemeName, function(v)
		lib:SetTheme(v)
	end)
	t:Slider("Corner radius", 0, 18, lib.Theme.Radius, function(n)
		lib:SetRadius(n)
	end)
	t:Slider({
		Text = "UI scale",
		Min = 0.6,
		Max = 1.6,
		Step = 0.05,
		Default = lib.Theme.Scale,
		OnRelease = true, -- apply when you let go, so the slider doesn't move under your finger
		Callback = function(n)
			lib:SetScale(n)
		end,
	})

	t:Section("Notifications")
	t:Dropdown("Show in", { "Floating", "Window", "Both" }, lib.NotifyMode, function(v)
		lib.NotifyMode = v
	end)
	local log = t:Log({ Id = "notify.log", Height = 130 })
	t:Button("Clear log", function()
		log:Clear()
	end)

	t:Section("Danger zone")
	local armed = false
	local btn
	btn = t:Button("Destroy UI", function()
		if not armed then
			armed = true
			btn:SetText("Tap again to confirm")
			task.delay(3, function()
				if armed and btn.Instance.Parent then
					armed = false
					btn:SetText("Destroy UI")
				end
			end)
			return
		end
		lib:Destroy()
	end)
	return t
end

function Library:Window(opts)
	if type(opts) == "string" then
		opts = { Title = opts }
	end
	opts = opts or {}
	local gui = ensureGui()
	local root = self._root

	local win = setmetatable({
		Library = self,
		Title = opts.Title or "Window",
		Locked = false,
		Minimized = false,
		_pages = {},
		_items = {},
		_conns = {},
		_onLock = {},
		_releasers = {},
		_scrollLocks = 0,
		_desiredW = opts.Width or M.Width,
		_desiredH = opts.Height or M.Height,
	}, Window)

	-- initial placement: centered, cascading for extra windows
	local v = viewport()
	local w0 = math.max(220, math.min(win._desiredW, v.X - 12))
	local h0 = math.max(M.Header + 90, math.min(win._desiredH, v.Y - 12))
	local n = #self._windows
	local px, py = (v.X - w0) / 2 + n * 26, (v.Y - h0) / 2 + n * 26
	if opts.Position then
		local p = opts.Position
		if typeof(p) == "UDim2" then
			px, py = p.X.Offset, p.Y.Offset
		else
			px, py = p.X, p.Y
		end
	end

	local frame = new("Frame", {
		Name = win.Title,
		Position = UDim2.fromOffset(px, py),
		Size = UDim2.fromOffset(w0, h0),
		ClipsDescendants = true,
		Active = true,
		ZIndex = nextZ(),
	}, root)
	paint(frame, "BackgroundColor3", "Background")
	corner(frame)
	rainbowStroke(frame, 2)
	win.Frame = frame

	-- header (transparent: keeps the AMOLED black seamless, no square corners)
	local header = new("Frame", { Size = UDim2.new(1, 0, 0, M.Header), BackgroundTransparency = 1 }, frame)
	local line = new("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = WHITE,
	}, header)
	rainbow(line)

	local titleLabel = new("TextLabel", {
		Position = UDim2.fromOffset(M.Header, 0),
		Size = UDim2.new(1, -M.Header * 2, 1, 0),
		Text = win.Title,
		Font = Enum.Font.GothamBold,
		TextSize = M.Text + 1,
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, header)
	rainbow(titleLabel)
	win.TitleLabel = titleLabel

	local dragArea = new("Frame", {
		Position = UDim2.fromOffset(M.Header, 0),
		Size = UDim2.new(1, -M.Header * 2, 1, 0),
		BackgroundTransparency = 1,
		Active = true,
	}, header)

	-- minimize button (drawn with frames so no font glyphs are needed)
	local minButton = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(M.Header, M.Header),
		Text = "",
	}, header)
	local hBar = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(14, 2),
	}, minButton)
	pill(hBar)
	paint(hBar, "BackgroundColor3", "SubText")
	local vBar = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(2, 14),
		Visible = false,
	}, minButton)
	pill(vBar)
	paint(vBar, "BackgroundColor3", "SubText")
	win._plus = vBar
	minButton.Activated:Connect(function()
		win:Minimize()
	end)

	-- lock button (blocks accidental input; this button always works)
	local lockButton = new("TextButton", { Size = UDim2.fromOffset(M.Header, M.Header), Text = "" }, header)
	local icon = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(14, 16),
		BackgroundTransparency = 1,
	}, lockButton)
	local shackle = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(8, 8),
		BackgroundTransparency = 1,
	}, icon)
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, shackle)
	local shackleStroke = new("UIStroke", { Thickness = 2 }, shackle)
	local lockBody = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromOffset(14, 9),
	}, icon)
	new("UICorner", { CornerRadius = UDim.new(0, 2) }, lockBody)
	function win._skinLock(t)
		local c = win.Locked and currentColor() or t.SubText
		lockBody.BackgroundColor3 = c
		shackleStroke.Color = c
		shackle.Position = UDim2.new(0.5, 0, 0, win.Locked and 10 or 6)
	end
	themed(lockBody, win._skinLock)
	lockButton.Activated:Connect(function()
		win:Lock()
	end)

	-- tab bar + content
	local tabBar = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, M.Header),
		Size = UDim2.new(1, 0, 0, M.Tab),
		BackgroundTransparency = 1,
		ScrollBarThickness = 0,
		ScrollingDirection = Enum.ScrollingDirection.X,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		CanvasSize = UDim2.new(),
		Visible = false,
	}, frame)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 2),
	}, tabBar)
	new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }, tabBar)
	win._tabBar = tabBar

	local content = new("Frame", {
		Position = UDim2.fromOffset(0, M.Header),
		Size = UDim2.new(1, 0, 1, -M.Header),
		BackgroundTransparency = 1,
	}, frame)
	win._content = content

	-- bring to front when touched anywhere
	frame.InputBegan:Connect(function(i)
		if isPress(i) and frame.ZIndex < zCounter then
			frame.ZIndex = nextZ()
		end
	end)

	-- dragging the window by its header
	local startPos, startIn
	pointer(win, dragArea, {
		Begin = function(i)
			frame.ZIndex = nextZ()
			startPos, startIn = frame.Position, i.Position
		end,
		Move = function(i)
			local d = (i.Position - startIn) / Library.Theme.Scale
			win:_place(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
		end,
	}, false)

	table.insert(self._windows, win)

	task.defer(function()
		if frame.Parent then
			win:_fit()
			-- added after the caller's own tabs so "Settings" is always last
			if opts.Settings then
				win:Settings()
			end
		end
	end)
	if opts.Minimized then
		win:Minimize(true)
	end
	if opts.Locked then
		win:Lock(true)
	end
	return win
end

------------------------------------------------------------------------------
-- Notifications
------------------------------------------------------------------------------

local function floating(text, o)
	ensureGui()
	local small = M.Text - 2
	local card = new("CanvasGroup", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		GroupTransparency = 1,
	}, Library._toasts)
	paint(card, "BackgroundColor3", "Surface")
	corner(card, -2)
	rainbowStroke(card, 1.5)

	local bar = new("Frame", { Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = WHITE }, card)
	rainbow(bar, { Rotation = 90 })

	local content = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, card)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 14),
		PaddingRight = UDim.new(0, 10),
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
	}, content)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, content)
	if o.Title then
		label(content, {
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Text = o.Title,
			Font = Enum.Font.GothamBold,
			TextSize = small + 1,
			TextWrapped = true,
		}, "Text")
	end
	label(content, {
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Text = text,
		TextSize = small,
		TextWrapped = true,
	}, o.Title and "SubText" or "Text")
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), Text = "", ZIndex = 5 }, card)

	local closed = false
	local function close()
		if closed or not card.Parent then
			return
		end
		closed = true
		local t = TweenService:Create(card, TweenInfo.new(0.2), { GroupTransparency = 1 })
		t.Completed:Connect(function()
			card:Destroy()
		end)
		t:Play()
	end
	hit.Activated:Connect(close) -- tap to dismiss
	tween(card, 0.2, { GroupTransparency = 0 })
	task.delay(o.Duration or 3.5, close)
end

function Library:Notify(text, opts)
	if type(text) == "table" then
		opts, text = text, text.Text
	end
	opts = opts or {}
	text = tostring(text)
	local mode = opts.Mode or self.NotifyMode
	local log = self._logs["notify.log"]
	if log and (mode == "Window" or mode == "Both") then
		log:Add(text, opts.Title)
	end
	if mode == "Floating" or mode == "Both" or not log then
		floating(text, opts)
	end
end

------------------------------------------------------------------------------
-- Global controls
------------------------------------------------------------------------------

function Library:SetTheme(t)
	if type(t) == "string" then
		assert(self.Themes[t], "Unknown theme: " .. t)
		self.ThemeName = t
		t = self.Themes[t]
	end
	for k, v in pairs(t) do
		self.Theme[k] = v
	end
	applyTheme()
end

function Library:SetRainbow(on)
	self.Rainbow.Enabled = on and true or false
	refreshRainbow()
end

function Library:SetSpeed(cyclesPerSecond)
	self.Rainbow.Speed = math.clamp(cyclesPerSecond, 0, 2)
end

-- Switches to a single fixed accent color (turns the rainbow off).
function Library:SetAccent(color)
	self.Rainbow.Static = color
	self.Rainbow.Enabled = false
	refreshRainbow()
end

function Library:SetRadius(n)
	self.Theme.Radius = n
	applyTheme()
end

function Library:SetScale(n)
	self.Theme.Scale = math.clamp(n, 0.5, 2)
	applyTheme()
	task.defer(function()
		for _, w in ipairs(self._windows) do
			w:_fit()
		end
	end)
end

function Library:SetVisible(state)
	self._visible = state and true or false
	if self._root then
		self._root.Visible = self._visible
	end
	if not self._visible then
		for _, w in ipairs(self._windows) do
			releaseAll(w)
		end
	end
end

function Library:Toggle()
	self:SetVisible(not self._visible)
end

function Library:SetLocked(state)
	for _, w in ipairs(self._windows) do
		w:Lock(state)
	end
end

function Library:Configure(cfg)
	cfg = cfg or {}
	if cfg.Launcher ~= nil then
		self.Launcher = cfg.Launcher
	end
	if cfg.Mobile ~= nil then
		self.Mobile = cfg.Mobile
	end
	ensureGui()
	if cfg.Theme then
		self:SetTheme(cfg.Theme)
	end
	if cfg.Accent then
		self:SetAccent(cfg.Accent)
	end
	if cfg.Rainbow ~= nil then
		self:SetRainbow(cfg.Rainbow)
	end
	if cfg.RainbowSpeed then
		self:SetSpeed(cfg.RainbowSpeed)
	end
	if cfg.Scale then
		self:SetScale(cfg.Scale)
	end
	if cfg.NotifyMode then
		self.NotifyMode = cfg.NotifyMode
	end
	if cfg.ToggleKey then
		self.ToggleKey = cfg.ToggleKey
	end
	if cfg.OnDestroy then
		self.OnDestroy = cfg.OnDestroy
	end
	return self
end

function Library:Clear()
	for _, w in ipairs(table.clone(self._windows)) do
		w:Destroy()
	end
end

function Library:Destroy()
	if self.OnDestroy then
		pcall(self.OnDestroy)
	end
	self:Clear()
	releaseAll(self)
	for _, c in ipairs(self._conns) do
		c:Disconnect()
	end
	self._conns, self._releasers = {}, {}
	if self._hb then
		self._hb:Disconnect()
		self._hb = nil
	end
	if self._gui then
		self._gui:Destroy()
		self._gui = nil
	end
	table.clear(themeRegistry)
	table.clear(gradients)
	table.clear(solids)
	self._root, self._toasts, self._launcher = nil, nil, nil
	self._logs = {}
	self._visible = true
end

return Library
