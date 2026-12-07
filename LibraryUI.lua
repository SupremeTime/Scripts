local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local WHITE = Color3.new(1, 1, 1)

local Library = {
	Themes = {
		Dark = {
			Background = Color3.fromRGB(16, 16, 18),
			Surface = Color3.fromRGB(24, 24, 28),
			Elevated = Color3.fromRGB(34, 34, 40),
			Stroke = Color3.fromRGB(56, 56, 64),
			Text = Color3.fromRGB(240, 240, 244),
			SubText = Color3.fromRGB(150, 150, 162),
		},
		Light = {
			Background = Color3.fromRGB(244, 244, 247),
			Surface = Color3.fromRGB(255, 255, 255),
			Elevated = Color3.fromRGB(231, 231, 237),
			Stroke = Color3.fromRGB(205, 205, 214),
			Text = Color3.fromRGB(24, 24, 28),
			SubText = Color3.fromRGB(100, 100, 112),
		},
		AMOLED = {
			Background = Color3.fromRGB(0, 0, 0),
			Surface = Color3.fromRGB(8, 8, 10),
			Elevated = Color3.fromRGB(20, 20, 24),
			Stroke = Color3.fromRGB(44, 44, 50),
			Text = Color3.fromRGB(245, 245, 248),
			SubText = Color3.fromRGB(140, 140, 150),
		},
	},
	ThemeName = "Dark",
	NotifyMode = "Floating",
	_windows = {},
	_logs = {},
	_cursorX = 8,
	_rowY = 8,
	_bottomX = 8,
	_bottomRow = 0,
}

Library.Theme = table.clone(Library.Themes.Dark)
Library.Theme.Accent = Color3.fromRGB(230, 57, 70)
Library.Theme.Radius = 8
Library.Theme.Scale = 1

local M = {}
local registry = {}
local zCounter = 1

local function nextZ()
	zCounter = math.min(zCounter + 1, 900)
	return zCounter
end

local function configure()
	local mobile = Library.Mobile
	if mobile == nil then
		mobile = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	end
	Library.Mobile = mobile
	if mobile then
		M.Row, M.Header, M.Text, M.Width, M.Hit, M.Sv, M.Hue = 40, 40, 15, 240, 28, 120, 22
	else
		M.Row, M.Header, M.Text, M.Width, M.Hit, M.Sv, M.Hue = 30, 32, 13, 260, 22, 100, 16
	end
end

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

local function themed(inst, fn)
	fn(Library.Theme)
	registry[#registry + 1] = { inst, fn }
end

local function paint(inst, prop, key)
	themed(inst, function(t)
		inst[prop] = t[key]
	end)
end

local function applyTheme()
	local gui = Library._gui
	for i = #registry, 1, -1 do
		local r = registry[i]
		if gui and r[1]:IsDescendantOf(gui) then
			r[2](Library.Theme)
		else
			table.remove(registry, i)
		end
	end
end

local function corner(inst, delta)
	local c = new("UICorner", {}, inst)
	themed(c, function(t)
		c.CornerRadius = UDim.new(0, math.max(0, t.Radius + (delta or 0)))
	end)
end

local function pill(inst)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, inst)
end

local function outline(inst)
	local s = new("UIStroke", { Thickness = 1 }, inst)
	paint(s, "Color", "Stroke")
	return s
end

local function label(parent, props, key)
	local l = new("TextLabel", props, parent)
	paint(l, "TextColor3", key or "Text")
	return l
end

local function isPress(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end

local activeDrag

local function track(win, target, begin, move, finish, lock)
	local current
	local token = { win = win }
	local function stop()
		if not current then
			return
		end
		current = nil
		if activeDrag == token then
			activeDrag = nil
		end
		if lock then
			win.Body.ScrollingEnabled = true
		end
		if finish then
			finish()
		end
	end
	token.stop = stop
	target.InputBegan:Connect(function(i)
		if current or win.Locked or not isPress(i) then
			return
		end
		if activeDrag then
			local a = activeDrag.input
			if a and (a.UserInputState == Enum.UserInputState.End or a.UserInputState == Enum.UserInputState.Cancel) then
				activeDrag.stop()
			end
			if activeDrag then
				return
			end
		end
		current = i
		token.input = i
		activeDrag = token
		if lock then
			win.Body.ScrollingEnabled = false
		end
		begin(i)
	end)
	table.insert(win._conns, UserInputService.InputChanged:Connect(function(i)
		if not current then
			return
		end
		if win.Locked then
			stop()
			return
		end
		if current.UserInputType == Enum.UserInputType.Touch then
			if i ~= current then
				return
			end
		elseif i.UserInputType ~= Enum.UserInputType.MouseMovement then
			return
		end
		move(i)
	end))
	table.insert(win._conns, UserInputService.InputEnded:Connect(function(i)
		if not current then
			return
		end
		if current.UserInputType == Enum.UserInputType.Touch then
			if i == current then
				stop()
			end
		elseif isPress(i) and i.UserInputType == current.UserInputType then
			stop()
		end
	end))
end

local function ensureGui()
	if Library._gui and Library._gui.Parent then
		return Library._gui
	end
	configure()
	local gui = Instance.new("ScreenGui")
	gui.Name = "CrimsonUI"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 100
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	Library._gui = gui

	local toasts = new("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 10),
		Size = UDim2.fromOffset(Library.Mobile and 190 or 220, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = 1000,
	}, gui)
	local scale = new("UIScale", {}, toasts)
	themed(scale, function(t)
		scale.Scale = t.Scale
	end)
	new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 4),
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
	}, toasts)
	Library._toasts = toasts
	return gui
end

local function row(win, height)
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, height or M.Row) }, win.Body)
	paint(f, "BackgroundColor3", "Elevated")
	corner(f, -2)
	return f
end

local function fireFn(o)
	local cb = o.Callback
	return function(...)
		if cb then
			task.spawn(cb, ...)
		end
	end
end

local function expandable(win)
	local box = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, win.Body)
	paint(box, "BackgroundColor3", "Elevated")
	corner(box, -2)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, box)
	local head = new("TextButton", { Size = UDim2.new(1, 0, 0, M.Row), Text = "", LayoutOrder = 1 }, box)
	return box, head
end

local Builders = {}

function Builders.Label(win, o)
	local l = label(win.Body, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Text = o.Text or "",
		TextWrapped = true,
	}, "Text")
	new("UIPadding", { PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 2) }, l)
	local el = { Instance = l }
	function el:Get()
		return l.Text
	end
	function el:Set(t)
		l.Text = tostring(t)
	end
	return el
end

function Builders.Button(win, o)
	local fire = fireFn(o)
	local b = new("TextButton", {
		Size = UDim2.new(1, 0, 0, M.Row),
		Text = o.Text or "Button",
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = WHITE,
		BackgroundTransparency = 0,
	}, win.Body)
	paint(b, "BackgroundColor3", "Accent")
	corner(b, -2)
	b.Activated:Connect(function()
		if win.Locked then
			return
		end
		b.BackgroundTransparency = 0.4
		TweenService:Create(b, TweenInfo.new(0.25), { BackgroundTransparency = 0 }):Play()
		fire()
	end)
	local el = { Instance = b }
	function el:SetText(t)
		b.Text = t
	end
	return el
end

function Builders.Toggle(win, o)
	local fire = fireFn(o)
	local state = o.Default == true
	local r = row(win)
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), Text = "" }, r)
	label(r, {
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(1, -64, 1, 0),
		Text = o.Text or "Toggle",
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	local switch = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(40, 22),
	}, r)
	pill(switch)
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = WHITE,
	}, switch)
	pill(knob)

	local function skin(t)
		switch.BackgroundColor3 = state and t.Accent or t.Stroke
	end
	themed(switch, skin)

	local function render(animate)
		skin(Library.Theme)
		local goal = UDim2.new(state and 1 or 0, state and -19 or 3, 0.5, 0)
		if animate then
			TweenService:Create(knob, TweenInfo.new(0.15), { Position = goal }):Play()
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

function Builders.Slider(win, o)
	local fire = fireFn(o)
	local min, max, step = o.Min or 0, o.Max or 100, o.Step or 1
	local value
	local h = M.Row + 16
	local lh = h - M.Hit - 4
	local r = row(win, h)
	label(r, {
		Position = UDim2.fromOffset(10, 2),
		Size = UDim2.new(1, -80, 0, lh),
		Text = o.Text or "Slider",
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	local val = label(r, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 2),
		Size = UDim2.fromOffset(60, lh),
		TextXAlignment = Enum.TextXAlignment.Right,
	}, "SubText")
	local hit = new("Frame", {
		Position = UDim2.new(0, 10, 1, -M.Hit - 2),
		Size = UDim2.new(1, -20, 0, M.Hit),
		BackgroundTransparency = 1,
	}, r)
	local bar = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 4),
	}, hit)
	paint(bar, "BackgroundColor3", "Stroke")
	pill(bar)
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1) }, bar)
	paint(fill, "BackgroundColor3", "Accent")
	pill(fill)
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = WHITE,
	}, bar)
	pill(knob)

	local function apply(v, silent, dedupe)
		v = math.clamp(min + math.floor((v - min) / step + 0.5) * step, min, max)
		v = math.floor(v * 10000 + 0.5) / 10000
		local changed = v ~= value
		value = v
		local a = max > min and (v - min) / (max - min) or 0
		fill.Size = UDim2.fromScale(a, 1)
		knob.Position = UDim2.fromScale(a, 0.5)
		val.Text = tostring(v)
		if not silent and (changed or not dedupe) then
			fire(v)
		end
	end
	apply(o.Default or min, true)

	local function fromInput(i)
		local a = math.clamp((i.Position.X - hit.AbsolutePosition.X) / hit.AbsoluteSize.X, 0, 1)
		apply(min + (max - min) * a, o.OnRelease == true, true)
	end
	track(win, hit, fromInput, fromInput, function()
		if o.OnRelease then
			fire(value)
		end
	end, true)

	local el = { Instance = r }
	function el:Get()
		return value
	end
	function el:Set(v, silent)
		apply(v, silent)
	end
	return el
end

function Builders.Input(win, o)
	local fire = fireFn(o)
	local lh, bh = M.Row - 8, M.Row - 4
	local r = row(win, lh + bh + 12)
	label(r, {
		Position = UDim2.fromOffset(10, 2),
		Size = UDim2.new(1, -20, 0, lh),
		Text = o.Text or "Input",
	}, "Text")
	local box = new("TextBox", {
		Position = UDim2.fromOffset(10, lh + 4),
		Size = UDim2.new(1, -20, 0, bh),
		BackgroundTransparency = 0,
		Text = o.Default or "",
		PlaceholderText = o.Placeholder or "",
		ClearTextOnFocus = false,
	}, r)
	paint(box, "BackgroundColor3", "Background")
	paint(box, "TextColor3", "Text")
	paint(box, "PlaceholderColor3", "SubText")
	corner(box, -4)
	new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, box)
	local stroke = outline(box)
	table.insert(win._onLock, function(locked)
		box.TextEditable = not locked
		if locked then
			box:ReleaseFocus()
		end
	end)
	box.Focused:Connect(function()
		stroke.Color = Library.Theme.Accent
	end)
	box.FocusLost:Connect(function(enter)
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

function Builders.ColorPicker(win, o)
	local fire = fireFn(o)
	local h, s, v = (o.Default or Library.Theme.Accent):ToHSV()
	local pad = 10
	local box, head = expandable(win)
	label(head, {
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(1, -64, 1, 0),
		Text = o.Text or "Color",
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	local swatch = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(38, M.Row - 12),
	}, head)
	corner(swatch, -4)
	outline(swatch)

	local panel = new("Frame", {
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, M.Sv + M.Hue + 24),
		BackgroundTransparency = 1,
		Visible = false,
	}, box)

	local svHolder = new("Frame", {
		Position = UDim2.fromOffset(pad, 2),
		Size = UDim2.new(1, -pad * 2, 0, M.Sv),
		BackgroundTransparency = 1,
	}, panel)
	local svBg = new("Frame", { Size = UDim2.fromScale(1, 1) }, svHolder)
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, svBg)
	local white = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE }, svBg)
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, white)
	new("UIGradient", { Transparency = NumberSequence.new(0, 1) }, white)
	local black = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0) }, svBg)
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, black)
	new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }, black)
	local svCursor = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(12, 12),
		BackgroundTransparency = 1,
	}, svHolder)
	pill(svCursor)
	new("UIStroke", { Color = WHITE, Thickness = 2 }, svCursor)

	local hueHolder = new("Frame", {
		Position = UDim2.fromOffset(pad, M.Sv + 12),
		Size = UDim2.new(1, -pad * 2, 0, M.Hue),
		BackgroundTransparency = 1,
	}, panel)
	local hueBg = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE }, hueHolder)
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, hueBg)
	local keys = {}
	for k = 0, 6 do
		keys[#keys + 1] = ColorSequenceKeypoint.new(k / 6, Color3.fromHSV((k / 6) % 1, 1, 1))
	end
	new("UIGradient", { Color = ColorSequence.new(keys) }, hueBg)
	local hueCursor = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(6, M.Hue + 6),
		BackgroundColor3 = WHITE,
	}, hueHolder)
	new("UICorner", { CornerRadius = UDim.new(0, 3) }, hueCursor)
	new("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1 }, hueCursor)

	local function refresh()
		local c = Color3.fromHSV(h, s, v)
		swatch.BackgroundColor3 = c
		svBg.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
		svCursor.Position = UDim2.fromScale(s, 1 - v)
		hueCursor.Position = UDim2.fromScale(h, 0.5)
		return c
	end
	refresh()

	local function svInput(i)
		s = math.clamp((i.Position.X - svHolder.AbsolutePosition.X) / svHolder.AbsoluteSize.X, 0, 1)
		v = 1 - math.clamp((i.Position.Y - svHolder.AbsolutePosition.Y) / svHolder.AbsoluteSize.Y, 0, 1)
		fire(refresh())
	end
	local function hueInput(i)
		h = math.clamp((i.Position.X - hueHolder.AbsolutePosition.X) / hueHolder.AbsoluteSize.X, 0, 1)
		fire(refresh())
	end
	track(win, svHolder, svInput, svInput, nil, true)
	track(win, hueHolder, hueInput, hueInput, nil, true)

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

function Builders.List(win, o)
	local fire = fireFn(o)
	local multi = o.Multi == true
	local items = table.clone(o.Items or {})
	local selected = multi and {} or nil
	local entries = {}
	local pick, build

	if multi then
		for _, n in ipairs(o.Default or {}) do
			selected[n] = true
		end
	else
		selected = o.Default
	end

	local box, head = expandable(win)
	label(head, {
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(0.5, -10, 1, 0),
		Text = o.Text or "List",
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	local current = label(head, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -28, 0, 0),
		Size = UDim2.new(0.5, -30, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "SubText")
	local arrow = label(head, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		Text = ">",
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, "SubText")

	local panel = new("ScrollingFrame", {
		LayoutOrder = 2,
		BackgroundTransparency = 1,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = false,
	}, box)
	paint(panel, "ScrollBarImageColor3", "Accent")
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, panel)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 6),
		PaddingTop = UDim.new(0, 2),
		PaddingBottom = UDim.new(0, 6),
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
		return selected or "None"
	end
	local function restyle()
		for _, e in ipairs(entries) do
			e.skin(Library.Theme)
		end
		current.Text = summary()
	end

	function pick(name)
		if win.Locked then
			return
		end
		if multi then
			selected[name] = not selected[name] or nil
		else
			selected = name
			panel.Visible = false
			arrow.Rotation = 0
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
				Text = name,
				BackgroundTransparency = 0,
			}, panel)
			new("UIPadding", { PaddingLeft = UDim.new(0, 8) }, b)
			corner(b, -4)
			local function skin(t)
				local on = isSel(name)
				b.BackgroundColor3 = on and t.Accent or t.Background
				b.TextColor3 = on and WHITE or t.Text
			end
			themed(b, skin)
			entries[#entries + 1] = { btn = b, skin = skin }
			b.Activated:Connect(function()
				pick(name)
			end)
		end
		local shown = math.min(#items, 5)
		panel.Size = UDim2.new(1, 0, 0, shown * itemH + math.max(0, shown - 1) * 3 + 8)
		restyle()
	end
	build()

	head.Activated:Connect(function()
		panel.Visible = not panel.Visible
		arrow.Rotation = panel.Visible and 90 or 0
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

function Builders.Log(win, o)
	local f = new("ScrollingFrame", {
		Size = UDim2.new(1, 0, 0, o.Height or 140),
		BackgroundTransparency = 0,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, win.Body)
	paint(f, "BackgroundColor3", "Elevated")
	paint(f, "ScrollBarImageColor3", "Accent")
	corner(f, -2)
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
		count += 1
		lines[#lines + 1] = label(f, {
			LayoutOrder = count,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			TextSize = M.Text - 1,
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

local Window = {}
Window.__index = Window

for name, build in pairs(Builders) do
	Window[name] = function(self, opts)
		if type(opts) ~= "table" then
			opts = { Text = opts ~= nil and tostring(opts) or nil }
		end
		local el = build(self, opts)
		table.insert(self._items, { Type = name, Opts = opts, El = el })
		el.Instance.LayoutOrder = #self._items
		return el
	end
end

function Window:Minimize(state)
	if state == nil then
		state = not self.Minimized
	end
	self.Minimized = state
	self.BodyFrame.Visible = not state
	self.MinButton.Text = state and "+" or "–"
end

function Window:Lock(state)
	if state == nil then
		state = not self.Locked
	end
	self.Locked = state
	self._skinLock(self.Library.Theme)
	for _, fn in ipairs(self._onLock) do
		fn(state)
	end
end

function Window:SetTitle(t)
	self.Title = t
	self.TitleLabel.Text = t
end

function Window:Destroy()
	if activeDrag and activeDrag.win == self then
		activeDrag = nil
	end
	for _, c in ipairs(self._conns) do
		c:Disconnect()
	end
	for _, it in ipairs(self._items) do
		if it.El._cleanup then
			it.El._cleanup()
		end
	end
	local idx = table.find(self.Library._windows, self)
	if idx then
		table.remove(self.Library._windows, idx)
	end
	self.Frame:Destroy()
end

function Library:Window(opts)
	opts = opts or {}
	local gui = ensureGui()
	local win = setmetatable({
		Library = self,
		Title = opts.Title or "Window",
		TopBar = opts.TopBar == "Bottom" and "Bottom" or "Top",
		Locked = false,
		_items = {},
		_conns = {},
		_onLock = {},
	}, Window)
	local bottom = win.TopBar == "Bottom"
	local width = opts.Width or M.Width
	local sc = self.Theme.Scale

	local vw, vh = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
	if vw == 0 or vh == 0 then
		vw, vh = workspace.CurrentCamera.ViewportSize.X, workspace.CurrentCamera.ViewportSize.Y
	end
	local pos
	if opts.Position then
		local p = opts.Position
		if typeof(p) == "UDim2" then
			pos = UDim2.fromOffset(p.X.Offset, p.Y.Offset)
		else
			pos = UDim2.fromOffset(p.X, p.Y)
		end
	elseif bottom then
		if self._bottomX + width * sc > vw - 8 and self._bottomX > 8 then
			self._bottomX = 8
			self._bottomRow += (M.Header + 12) * sc
		end
		pos = UDim2.fromOffset(self._bottomX, vh - 12 - self._bottomRow)
		self._bottomX += width * sc + 8
	else
		if self._cursorX + width * sc > vw - 8 and self._cursorX > 8 then
			self._cursorX = 8
			self._rowY += (M.Header + 12) * sc
		end
		pos = UDim2.fromOffset(self._cursorX, self._rowY)
		self._cursorX += width * sc + 8
	end

	local frame = new("Frame", {
		Name = win.Title,
		AnchorPoint = Vector2.new(0, bottom and 1 or 0),
		Position = pos,
		Size = UDim2.fromOffset(width, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Active = true,
		Visible = not self.Hidden,
		ZIndex = nextZ(),
	}, gui)
	local scale = new("UIScale", {}, frame)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, frame)

	local header = new("Frame", {
		LayoutOrder = bottom and 2 or 0,
		Size = UDim2.new(1, 0, 0, M.Header),
	}, frame)
	paint(header, "BackgroundColor3", "Surface")
	corner(header)
	outline(header)
	local line = new("Frame", {
		AnchorPoint = Vector2.new(0.5, bottom and 0 or 1),
		Position = UDim2.new(0.5, 0, bottom and 0 or 1, 0),
	}, header)
	themed(line, function(t)
		line.BackgroundColor3 = t.Accent
		line.Size = UDim2.new(1, -2 * (t.Radius + 2), 0, 2)
	end)

	local titleLabel = label(header, {
		Position = UDim2.fromOffset(M.Header, 0),
		Size = UDim2.new(1, -M.Header * 2, 1, 0),
		Text = win.Title,
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	local dragArea = new("Frame", {
		Position = UDim2.fromOffset(M.Header, 0),
		Size = UDim2.new(1, -M.Header * 2, 1, 0),
		BackgroundTransparency = 1,
	}, header)
	local minButton = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(M.Header, M.Header),
		Text = "–",
		TextSize = M.Text + 6,
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, header)
	paint(minButton, "TextColor3", "SubText")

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
		local c = win.Locked and t.Accent or t.SubText
		lockBody.BackgroundColor3 = c
		shackleStroke.Color = c
		shackle.Position = UDim2.new(0.5, 0, 0, win.Locked and 10 or 6)
	end
	themed(lockBody, win._skinLock)
	lockButton.Activated:Connect(function()
		win:Lock()
	end)

	local bodyFrame = new("Frame", { LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 0) }, frame)
	paint(bodyFrame, "BackgroundColor3", "Background")
	corner(bodyFrame)
	outline(bodyFrame)
	local body = new("ScrollingFrame", {
		Position = UDim2.fromOffset(4, 4),
		Size = UDim2.new(1, -8, 1, -8),
		BackgroundTransparency = 1,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, bodyFrame)
	paint(body, "ScrollBarImageColor3", "Accent")
	local layout = new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, body)
	new("UIPadding", {
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}, body)

	win.Frame, win.Body, win.BodyFrame, win.MinButton, win.TitleLabel = frame, body, bodyFrame, minButton, titleLabel

	local function resize()
		local s = self.Theme.Scale
		local maxH = opts.MaxHeight or math.max(140, gui.AbsoluteSize.Y * 0.6 / s)
		bodyFrame.Size = UDim2.new(1, 0, 0, math.min(layout.AbsoluteContentSize.Y / s + 16, maxH) + 8)
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(resize)
	themed(scale, function(t)
		scale.Scale = t.Scale
		task.defer(resize)
	end)
	resize()

	minButton.Activated:Connect(function()
		win:Minimize()
	end)
	frame.InputBegan:Connect(function(i)
		if isPress(i) then
			frame.ZIndex = nextZ()
		end
	end)

	local function place(x, y)
		local size, fs = gui.AbsoluteSize, frame.AbsoluteSize
		if size.X > 0 and size.Y > 0 then
			x = math.clamp(x, 60 - fs.X, size.X - 60)
			if bottom then
				y = math.clamp(y, math.min(fs.Y, size.Y), size.Y)
			else
				y = math.clamp(y, 0, math.max(0, size.Y - fs.Y))
			end
		end
		frame.Position = UDim2.fromOffset(x, y)
	end
	frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		place(frame.Position.X.Offset, frame.Position.Y.Offset)
	end)

	local startPos, startIn
	track(win, dragArea, function(i)
		frame.ZIndex = nextZ()
		startPos, startIn = frame.Position, i.Position
	end, function(i)
		local d = i.Position - startIn
		place(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
	end, nil, false)

	if opts.Minimized then
		win:Minimize(true)
	end
	if opts.Locked then
		win:Lock(true)
	end
	table.insert(self._windows, win)
	return win
end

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
	outline(card)
	local bar = new("Frame", { Size = UDim2.new(0, 2, 1, 0) }, card)
	paint(bar, "BackgroundColor3", "Accent")

	local content = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, card)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 8),
		PaddingTop = UDim.new(0, 5),
		PaddingBottom = UDim.new(0, 5),
	}, content)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, content)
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
		local tween = TweenService:Create(card, TweenInfo.new(0.2), { GroupTransparency = 1 })
		tween.Completed:Connect(function()
			card:Destroy()
		end)
		tween:Play()
	end
	hit.Activated:Connect(close)
	TweenService:Create(card, TweenInfo.new(0.2), { GroupTransparency = 0 }):Play()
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

function Library:SetAccent(color)
	self.Theme.Accent = color
	applyTheme()
end

function Library:SetRadius(n)
	self.Theme.Radius = n
	applyTheme()
end

function Library:SetScale(n)
	self.Theme.Scale = math.clamp(n, 0.5, 2)
	applyTheme()
end

local function alive(win)
	return win and win.Frame.Parent ~= nil
end

function Library:_styleWindow(opts)
	local win = self:Window({ Title = opts.Title or "Style", Position = opts.Position, TopBar = opts.TopBar })
	win:List({
		Text = "Theme",
		Items = { "Dark", "Light", "AMOLED" },
		Default = self.ThemeName,
		Callback = function(v)
			self:SetTheme(v)
		end,
	})
	win:ColorPicker({
		Text = "Accent",
		Default = self.Theme.Accent,
		Callback = function(c)
			self:SetAccent(c)
		end,
	})
	win:Slider({
		Text = "Corner radius",
		Min = 0,
		Max = 14,
		Default = self.Theme.Radius,
		Callback = function(n)
			self:SetRadius(n)
		end,
	})
	win:Slider({
		Text = "UI scale",
		Min = 0.6,
		Max = 1.6,
		Step = 0.05,
		Default = self.Theme.Scale,
		OnRelease = true,
		Callback = function(n)
			self:SetScale(n)
		end,
	})
	local armed = false
	local btn
	btn = win:Button({
		Text = "Destroy UI",
		Callback = function()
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
			self:Destroy()
		end,
	})
	self._styleWin = win
	return win
end

function Library:_notificationsWindow(opts)
	local win = self:Window({ Title = opts.Title or "Notifications", Position = opts.Position, TopBar = opts.TopBar })
	win:List({
		Text = "Mode",
		Items = { "Floating", "Window", "Both" },
		Default = self.NotifyMode,
		Callback = function(v)
			self.NotifyMode = v
		end,
	})
	local log = win:Log({ Id = "notify.log", Height = 140 })
	win:Button({
		Text = "Clear",
		Callback = function()
			log:Clear()
		end,
	})
	self._notifWin = win
	return win
end

function Library:Configure(cfg)
	cfg = cfg or {}
	ensureGui()
	if cfg.Theme then
		self:SetTheme(cfg.Theme)
	end
	if cfg.Accent then
		self:SetAccent(cfg.Accent)
	end
	if cfg.Scale then
		self:SetScale(cfg.Scale)
	end
	if cfg.NotifyMode then
		self.NotifyMode = cfg.NotifyMode
	end
	if cfg.OnDestroy then
		self.OnDestroy = cfg.OnDestroy
	end
	if cfg.HideButton and not (self._hideButton and self._hideButton.Parent) then
		self:_createHideButton()
	end
	if cfg.Style and not alive(self._styleWin) then
		self:_styleWindow(type(cfg.Style) == "table" and cfg.Style or {})
	end
	if cfg.Notifications and not alive(self._notifWin) then
		self:_notificationsWindow(type(cfg.Notifications) == "table" and cfg.Notifications or {})
	end
	return self
end

function Library:SetHidden(state)
	if state == nil then
		state = not self.Hidden
	end
	self.Hidden = state and true or false
	for _, w in ipairs(self._windows) do
		w.Frame.Visible = not self.Hidden
	end
	if self._hideButton then
		self._hideButton.Text = self.Hidden and "Show" or "Hide"
	end
end

function Library:_createHideButton()
	local gui = ensureGui()
	local w, h = Library.Mobile and 64 or 54, M.Row
	local vw, vh = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
	if vw == 0 or vh == 0 then
		vw, vh = workspace.CurrentCamera.ViewportSize.X, workspace.CurrentCamera.ViewportSize.Y
	end
	local btn = new("TextButton", {
		Name = "HideAll",
		Size = UDim2.fromOffset(w, h),
		Position = UDim2.fromOffset(vw - w - 8, vh * 0.4),
		Text = self.Hidden and "Show" or "Hide",
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundTransparency = 0,
		Active = true,
		ZIndex = 950,
	}, gui)
	paint(btn, "BackgroundColor3", "Surface")
	paint(btn, "TextColor3", "Text")
	pill(btn)
	local stroke = new("UIStroke", { Thickness = 1.5 }, btn)
	paint(stroke, "Color", "Accent")

	self._hubConns = {}
	local startPos, startIn, moved
	track({ _conns = self._hubConns, Locked = false }, btn, function(i)
		startPos, startIn, moved = btn.Position, i.Position, false
	end, function(i)
		local d = i.Position - startIn
		if d.Magnitude > 6 then
			moved = true
		end
		if moved then
			local size = gui.AbsoluteSize
			btn.Position = UDim2.fromOffset(
				math.clamp(startPos.X.Offset + d.X, 0, size.X - w),
				math.clamp(startPos.Y.Offset + d.Y, 0, size.Y - h)
			)
		end
	end, function()
		if not moved then
			self:SetHidden()
		end
	end, false)
	self._hideButton = btn
end

function Library:SetLocked(state)
	for _, w in ipairs(self._windows) do
		w:Lock(state)
	end
end

function Library:Clear()
	for _, w in ipairs(table.clone(self._windows)) do
		w:Destroy()
	end
	self._cursorX, self._rowY = 8, 8
	self._bottomX, self._bottomRow = 8, 0
end

function Library:Destroy()
	if self.OnDestroy then
		pcall(self.OnDestroy)
	end
	self:Clear()
	for _, c in ipairs(self._hubConns or {}) do
		c:Disconnect()
	end
	if self._gui then
		self._gui:Destroy()
		self._gui = nil
	end
	activeDrag = nil
	self.Hidden = false
	self._hubConns, self._hideButton = nil, nil
	self._toasts, self._styleWin, self._notifWin = nil, nil, nil
	self._logs = {}
end

return Library
