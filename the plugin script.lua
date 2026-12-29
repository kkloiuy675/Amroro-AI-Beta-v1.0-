-- AMRORO AI Studio Plugin Pro (3 Tabs: Studio [Smart Build], Chat, Settings)
-- Logo ID: rbxassetid://139640585049969
local HttpService = game:GetService("HttpService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local LogService = game:GetService("LogService")
local RunService = game:GetService("RunService")

if not RunService:IsEdit() then
	return
end

local LOGO_ID = "rbxassetid://139640585049969"
local DEFAULT_BASE_URL = "http://127.0.0.1:3000"
local DEFAULT_PIN = "1234"
local POLL_INTERVAL_SEC = 0.35

local THEMES = {
	{
		name = "Midnight Violet",
		bg = Color3.fromRGB(15, 18, 30),
		panel = Color3.fromRGB(27, 32, 51),
		card = Color3.fromRGB(22, 26, 42),
		input = Color3.fromRGB(12, 15, 26),
		stroke = Color3.fromRGB(64, 75, 114),
		accent = Color3.fromRGB(109, 93, 246),
		accentAlt = Color3.fromRGB(16, 185, 129),
		text = Color3.fromRGB(244, 247, 255),
		muted = Color3.fromRGB(165, 182, 224),
	},
	{
		name = "Cyber Cyan",
		bg = Color3.fromRGB(10, 20, 28),
		panel = Color3.fromRGB(16, 34, 48),
		card = Color3.fromRGB(13, 27, 39),
		input = Color3.fromRGB(8, 16, 23),
		stroke = Color3.fromRGB(42, 120, 152),
		accent = Color3.fromRGB(14, 165, 233),
		accentAlt = Color3.fromRGB(45, 212, 191),
		text = Color3.fromRGB(236, 250, 255),
		muted = Color3.fromRGB(145, 205, 225),
	},
	{
		name = "Ember Gold",
		bg = Color3.fromRGB(24, 17, 14),
		panel = Color3.fromRGB(40, 28, 22),
		card = Color3.fromRGB(32, 23, 18),
		input = Color3.fromRGB(17, 12, 10),
		stroke = Color3.fromRGB(125, 86, 56),
		accent = Color3.fromRGB(234, 88, 12),
		accentAlt = Color3.fromRGB(245, 158, 11),
		text = Color3.fromRGB(255, 247, 237),
		muted = Color3.fromRGB(220, 188, 162),
	},
}

local FONTS = {
	{ name = "Gotham", ui = Enum.Font.Gotham, bold = Enum.Font.GothamBold, code = Enum.Font.Code },
	{ name = "BuilderSans", ui = Enum.Font.BuilderSans, bold = Enum.Font.BuilderSansBold, code = Enum.Font.Code },
	{ name = "RobotoMono", ui = Enum.Font.RobotoMono, bold = Enum.Font.RobotoMono, code = Enum.Font.RobotoMono },
}

local MODEL_LIMITS = {
	["qwen2.5-coder:1.5b"] = { min = 1, max = 3, defaultCount = 2 },
	["qwen2.5-coder:3b"] = { min = 1, max = 4, defaultCount = 2 },
}

local toolbar = plugin:CreateToolbar("AMRORO AI")
local toggleButton = toolbar:CreateButton("AMRORO AI", "Open AMRORO AI Studio Pro", LOGO_ID)

local widgetInfo = DockWidgetPluginGuiInfo.new(
	Enum.InitialDockState.Right,
	false,
	false,
	410,
	670,
	240,
	320
)
local widget = plugin:CreateDockWidgetPluginGui("AMRORO_AI_Pro_DockWidget", widgetInfo)
widget.Title = "AMRORO AI Studio Pro"

local function loadJsonSetting(key, fallback)
	local raw = plugin:GetSetting(key)
	if type(raw) ~= "string" or raw == "" then return fallback end
	local ok, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
	return (ok and type(decoded) == "table") and decoded or fallback
end

local function saveJsonSetting(key, tbl)
	local ok, encoded = pcall(function() return HttpService:JSONEncode(tbl) end)
	if ok then plugin:SetSetting(key, encoded) end
end

local function getLimitsForModel(modelName)
	local m = string.lower(tostring(modelName or ""))
	if MODEL_LIMITS[m] then return MODEL_LIMITS[m] end
	if m:find("1.5b") then return MODEL_LIMITS["qwen2.5-coder:1.5b"] end
	if m:find("3b") then return MODEL_LIMITS["qwen2.5-coder:3b"] end
	return { min = 1, max = 6, defaultCount = 3 }
end

local savedCount = tonumber(plugin:GetSetting("Amroro_MultiScriptCount")) or 2
local state = {
	baseUrl = plugin:GetSetting("Amroro_BaseUrl") or DEFAULT_BASE_URL,
	pin = plugin:GetSetting("Amroro_Pin") or DEFAULT_PIN,
	providerMode = plugin:GetSetting("Amroro_ProviderMode") or "local",
	cloudKey = plugin:GetSetting("Amroro_CloudKey") or "",
	localModel = plugin:GetSetting("Amroro_LocalModel") or "qwen2.5-coder:1.5b",
	speedMode = plugin:GetSetting("Amroro_SpeedMode") or "fast",
	multiScriptCount = savedCount,
	themeIndex = tonumber(plugin:GetSetting("Amroro_ThemeIndex")) or 1,
	fontIndex = tonumber(plugin:GetSetting("Amroro_FontIndex")) or 1,
	activeTab = "studio",
	activeJobId = nil,
	activePrompt = "",
	polling = false,
	recentErrors = {},
	chatHistory = loadJsonSetting("Amroro_ChatHistory", {}),
	questionHistory = loadJsonSetting("Amroro_QuestionHistory", {}),
	buildHistory = loadJsonSetting("Amroro_BuildHistory", {}),
}

LogService.MessageOut:Connect(function(message, messageType)
	if messageType == Enum.MessageType.MessageError or messageType == Enum.MessageType.MessageWarning then
		table.insert(state.recentErrors, 1, {
			type = messageType == Enum.MessageType.MessageError and "Error" or "Warning",
			message = tostring(message),
			line = 0,
		})
		if #state.recentErrors > 25 then table.remove(state.recentErrors) end
	end
end)

local themedPanels, themedCards, themedInputs, themedStrokes = {}, {}, {}, {}
local themedAccents, themedAccentAlts, themedTexts, themedMutedTexts = {}, {}, {}, {}
local fontUiObjects, fontBoldObjects, fontCodeObjects, textScaleObjects = {}, {}, {}, {}

local function addCorner(inst, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 7)
	c.Parent = inst
	return c
end

local function addStroke(inst, thickness)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness or 1
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = inst
	table.insert(themedStrokes, s)
	return s
end

local function registerText(inst, baseSize, minSize, kind)
	inst:SetAttribute("BaseTextSize", baseSize)
	inst:SetAttribute("MinTextSize", minSize or 11)
	inst.TextScaled = false
	inst.TextSize = baseSize
	table.insert(textScaleObjects, inst)
	if kind == "bold" then table.insert(fontBoldObjects, inst)
	elseif kind == "code" then table.insert(fontCodeObjects, inst)
	else table.insert(fontUiObjects, inst) end
end

local function scrollToBottom(scrollFrame)
	if not scrollFrame then return end
	task.defer(function()
		local maxY = math.max(0, scrollFrame.CanvasSize.Y.Offset - scrollFrame.AbsoluteSize.Y)
		scrollFrame.CanvasPosition = Vector2.new(0, maxY)
	end)
end

local root = Instance.new("Frame")
root.Size = UDim2.fromScale(1, 1)
root.BorderSizePixel = 0
root.Parent = widget

local pad = Instance.new("UIPadding")
pad.PaddingTop = UDim.new(0, 8)
pad.PaddingBottom = UDim.new(0, 8)
pad.PaddingLeft = UDim.new(0, 8)
pad.PaddingRight = UDim.new(0, 8)
pad.Parent = root

local toast = Instance.new("TextLabel")
toast.Size = UDim2.new(1, 0, 0, 32)
toast.BackgroundColor3 = Color3.fromRGB(16, 185, 129)
toast.TextColor3 = Color3.new(1, 1, 1)
toast.Text = ""
toast.Visible = false
toast.ZIndex = 25
toast.Parent = root
registerText(toast, 13, 11, "bold")
addCorner(toast, 7)

local function showNotification(msg, isError)
	toast.Text = tostring(msg)
	toast.BackgroundColor3 = isError and Color3.fromRGB(220, 53, 69) or Color3.fromRGB(16, 185, 129)
	toast.Visible = true
	print("[AMRORO AI] " .. tostring(msg))
	task.delay(3.0, function()
		if toast.Text == tostring(msg) then toast.Visible = false end
	end)
end

local tabsFrame = Instance.new("Frame")
tabsFrame.Size = UDim2.new(1, 0, 0, 38)
tabsFrame.BackgroundTransparency = 1
tabsFrame.Parent = root

local tab1Btn = Instance.new("TextButton")
tab1Btn.Size = UDim2.new(0.34, -4, 1, 0)
tab1Btn.Text = "1. Studio"
tab1Btn.TextColor3 = Color3.new(1, 1, 1)
tab1Btn.Parent = tabsFrame
registerText(tab1Btn, 13, 10, "bold")
addCorner(tab1Btn, 8)

local tab2Btn = Instance.new("TextButton")
tab2Btn.Size = UDim2.new(0.32, -4, 1, 0)
tab2Btn.Position = UDim2.new(0.34, 2, 0, 0)
tab2Btn.Text = "2. Chat"
tab2Btn.TextColor3 = Color3.new(1, 1, 1)
tab2Btn.Parent = tabsFrame
registerText(tab2Btn, 13, 10, "bold")
addCorner(tab2Btn, 8)

local tab3Btn = Instance.new("TextButton")
tab3Btn.Size = UDim2.new(0.34, -2, 1, 0)
tab3Btn.Position = UDim2.new(0.66, 2, 0, 0)
tab3Btn.Text = "3. Settings"
tab3Btn.TextColor3 = Color3.new(1, 1, 1)
tab3Btn.Parent = tabsFrame
registerText(tab3Btn, 13, 10, "bold")
addCorner(tab3Btn, 8)

-- TAB 1: STUDIO
local tab1Scroll = Instance.new("ScrollingFrame")
tab1Scroll.Size = UDim2.new(1, 0, 1, -46)
tab1Scroll.Position = UDim2.new(0, 0, 0, 46)
tab1Scroll.BackgroundTransparency = 1
tab1Scroll.BorderSizePixel = 0
tab1Scroll.ScrollBarThickness = 5
tab1Scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
tab1Scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
tab1Scroll.Parent = root

local tab1List = Instance.new("UIListLayout")
tab1List.Padding = UDim.new(0, 8)
tab1List.SortOrder = Enum.SortOrder.LayoutOrder
tab1List.Parent = tab1Scroll

local tab1Pad = Instance.new("UIPadding")
tab1Pad.PaddingRight = UDim.new(0, 4)
tab1Pad.PaddingBottom = UDim.new(0, 14)
tab1Pad.Parent = tab1Scroll

local header = Instance.new("Frame")
header.LayoutOrder = 1
header.Size = UDim2.new(1, 0, 0, 46)
header.BorderSizePixel = 0
header.Parent = tab1Scroll
addCorner(header, 9)
addStroke(header)
table.insert(themedPanels, header)

local logoImg = Instance.new("ImageLabel")
logoImg.Size = UDim2.new(0, 34, 0, 34)
logoImg.Position = UDim2.new(0, 6, 0.5, -17)
logoImg.Image = LOGO_ID
logoImg.ScaleType = Enum.ScaleType.Crop
logoImg.Parent = header
addCorner(logoImg, 7)
table.insert(themedInputs, logoImg)

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(0.42, -42, 1, 0)
titleLabel.Position = UDim2.new(0, 46, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "AMRORO AI"
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
titleLabel.Parent = header
registerText(titleLabel, 14, 11, "bold")
table.insert(themedTexts, titleLabel)

local timerLabel = Instance.new("TextLabel")
timerLabel.Size = UDim2.new(0.18, 0, 0, 26)
timerLabel.Position = UDim2.new(0.48, 0, 0.5, -13)
timerLabel.Text = "0.0s"
timerLabel.TextColor3 = Color3.fromRGB(110, 240, 190)
timerLabel.Parent = header
registerText(timerLabel, 12, 10, "code")
addCorner(timerLabel, 6)
table.insert(themedInputs, timerLabel)

local statusBtn = Instance.new("TextButton")
statusBtn.Size = UDim2.new(0.29, -4, 0, 30)
statusBtn.Position = UDim2.new(0.69, 0, 0.5, -15)
statusBtn.Text = "Refresh AI"
statusBtn.TextColor3 = Color3.new(1, 1, 1)
statusBtn.TextTruncate = Enum.TextTruncate.AtEnd
statusBtn.Parent = header
registerText(statusBtn, 12, 10, "bold")
addCorner(statusBtn, 7)
table.insert(themedAccents, statusBtn)

local providerFrame = Instance.new("Frame")
providerFrame.LayoutOrder = 2
providerFrame.Size = UDim2.new(1, 0, 0, 36)
providerFrame.BorderSizePixel = 0
providerFrame.Parent = tab1Scroll
addCorner(providerFrame, 8)
addStroke(providerFrame)
table.insert(themedCards, providerFrame)

local localToggle = Instance.new("TextButton")
localToggle.Size = UDim2.new(0.5, -4, 1, -6)
localToggle.Position = UDim2.new(0, 3, 0, 3)
localToggle.Text = "LOCAL (Roblox AI)"
localToggle.TextColor3 = Color3.new(1, 1, 1)
localToggle.TextTruncate = Enum.TextTruncate.AtEnd
localToggle.Parent = providerFrame
registerText(localToggle, 12, 10, "bold")
addCorner(localToggle, 6)

local cloudToggle = Instance.new("TextButton")
cloudToggle.Size = UDim2.new(0.5, -4, 1, -6)
cloudToggle.Position = UDim2.new(0.5, 1, 0, 3)
cloudToggle.Text = "CLOUD (API Key)"
cloudToggle.TextColor3 = Color3.new(1, 1, 1)
cloudToggle.TextTruncate = Enum.TextTruncate.AtEnd
cloudToggle.Parent = providerFrame
registerText(cloudToggle, 12, 10, "bold")
addCorner(cloudToggle, 6)

local speedBtn = Instance.new("TextButton")
speedBtn.LayoutOrder = 3
speedBtn.Size = UDim2.new(1, 0, 0, 34)
speedBtn.TextTruncate = Enum.TextTruncate.AtEnd
speedBtn.Parent = tab1Scroll
registerText(speedBtn, 12, 10, "bold")
addCorner(speedBtn, 7)
addStroke(speedBtn)

local syncServerState

local function updateSpeedButton()
	local isSmart = state.speedMode == "smart"
	speedBtn.Text = isSmart
		and "Mode: SLOW (Very Smart)  [Click -> Fast Normal]"
		or "Mode: FAST (Normal)  [Click -> Slow Very Smart]"
	speedBtn.BackgroundColor3 = isSmart and Color3.fromRGB(48, 38, 92) or Color3.fromRGB(24, 58, 52)
	speedBtn.TextColor3 = isSmart and Color3.fromRGB(210, 195, 255) or Color3.fromRGB(110, 240, 190)
	plugin:SetSetting("Amroro_SpeedMode", state.speedMode)
end
updateSpeedButton()
speedBtn.MouseButton1Click:Connect(function()
	state.speedMode = state.speedMode == "smart" and "fast" or "smart"
	updateSpeedButton()
	if syncServerState then syncServerState() end
end)

local providerPanel = Instance.new("Frame")
providerPanel.LayoutOrder = 4
providerPanel.Size = UDim2.new(1, 0, 0, 34)
providerPanel.BackgroundTransparency = 1
providerPanel.Parent = tab1Scroll

local localModelBtn = Instance.new("TextButton")
localModelBtn.Size = UDim2.new(1, 0, 1, 0)
localModelBtn.TextTruncate = Enum.TextTruncate.AtEnd
localModelBtn.Parent = providerPanel
registerText(localModelBtn, 12, 10, "code")
addCorner(localModelBtn, 7)
addStroke(localModelBtn)
table.insert(themedPanels, localModelBtn)

local cloudKeyBox = Instance.new("TextBox")
cloudKeyBox.Size = UDim2.new(1, 0, 1, 0)
cloudKeyBox.TextColor3 = Color3.fromRGB(255, 215, 130)
cloudKeyBox.PlaceholderText = "Paste API key (optional)"
cloudKeyBox.Text = state.cloudKey
cloudKeyBox.ClearTextOnFocus = false
cloudKeyBox.Visible = false
cloudKeyBox.Parent = providerPanel
registerText(cloudKeyBox, 12, 10, "code")
addCorner(cloudKeyBox, 7)
addStroke(cloudKeyBox)
table.insert(themedPanels, cloudKeyBox)

local multiLimitsLabel

local function updateLocalModelButton()
	local isFast = state.localModel:find("1.5b") ~= nil
	localModelBtn.Text = isFast and "Engine: 1.5B  [Click -> 3B]" or "Engine: 3B  [Click -> 1.5B]"
	localModelBtn.TextColor3 = isFast and Color3.fromRGB(110, 240, 190) or Color3.fromRGB(140, 200, 255)
	if multiLimitsLabel then
		local lim = getLimitsForModel(state.localModel)
		multiLimitsLabel.Text = string.format("Model limits (%s): min %d, max %d scripts", state.localModel, lim.min, lim.max)
	end
end
updateLocalModelButton()

local function updateProviderUI()
	local isLocal = state.providerMode == "local"
	localToggle.BackgroundColor3 = isLocal and Color3.fromRGB(16, 185, 129) or Color3.fromRGB(32, 38, 60)
	cloudToggle.BackgroundColor3 = (not isLocal) and Color3.fromRGB(245, 158, 11) or Color3.fromRGB(32, 38, 60)
	localModelBtn.Visible = isLocal
	cloudKeyBox.Visible = not isLocal
	plugin:SetSetting("Amroro_ProviderMode", state.providerMode)
end
updateProviderUI()
localToggle.MouseButton1Click:Connect(function() state.providerMode = "local"; updateProviderUI(); if syncServerState then syncServerState() end end)
cloudToggle.MouseButton1Click:Connect(function() state.providerMode = "cloud"; updateProviderUI(); if syncServerState then syncServerState() end end)

local connFrame = Instance.new("Frame")
connFrame.LayoutOrder = 5
connFrame.Size = UDim2.new(1, 0, 0, 32)
connFrame.BackgroundTransparency = 1
connFrame.Parent = tab1Scroll

local urlBox = Instance.new("TextBox")
urlBox.Size = UDim2.new(0.70, -4, 1, 0)
urlBox.Text = state.baseUrl
urlBox.ClearTextOnFocus = false
urlBox.Parent = connFrame
registerText(urlBox, 12, 10, "code")
addCorner(urlBox, 6)
addStroke(urlBox)
table.insert(themedInputs, urlBox)
table.insert(themedTexts, urlBox)

local pinBox = Instance.new("TextBox")
pinBox.Size = UDim2.new(0.30, 0, 1, 0)
pinBox.Position = UDim2.new(0.70, 0, 0, 0)
pinBox.Text = state.pin
pinBox.ClearTextOnFocus = false
pinBox.Parent = connFrame
registerText(pinBox, 12, 10, "code")
addCorner(pinBox, 6)
addStroke(pinBox)
table.insert(themedInputs, pinBox)
table.insert(themedTexts, pinBox)

local smartBanner = Instance.new("Frame")
smartBanner.LayoutOrder = 6
smartBanner.Size = UDim2.new(1, 0, 0, 42)
smartBanner.BorderSizePixel = 0
smartBanner.Parent = tab1Scroll
addCorner(smartBanner, 8)
addStroke(smartBanner)
table.insert(themedCards, smartBanner)

local smartTitle = Instance.new("TextLabel")
smartTitle.Size = UDim2.new(1, -16, 1, 0)
smartTitle.Position = UDim2.new(0, 8, 0, 0)
smartTitle.BackgroundTransparency = 1
smartTitle.Text = "Smart Build: Type rig (R6/R15), animation, build, or fix in the box below."
smartTitle.TextWrapped = true
smartTitle.TextXAlignment = Enum.TextXAlignment.Left
smartTitle.Parent = smartBanner
registerText(smartTitle, 12, 10, "bold")
table.insert(themedTexts, smartTitle)

local promptBox = Instance.new("TextBox")
promptBox.LayoutOrder = 7
promptBox.Size = UDim2.new(1, 0, 0, 112)
promptBox.PlaceholderText = "Example: R6 wave animation + glowing interactive part with E surprise..."
promptBox.Text = ""
promptBox.MultiLine = true
promptBox.TextWrapped = true
promptBox.TextXAlignment = Enum.TextXAlignment.Left
promptBox.TextYAlignment = Enum.TextYAlignment.Top
promptBox.ClearTextOnFocus = false
promptBox.Parent = tab1Scroll
registerText(promptBox, 14, 11, "ui")
addCorner(promptBox, 8)
addStroke(promptBox)
table.insert(themedInputs, promptBox)
table.insert(themedTexts, promptBox)

local runRow = Instance.new("Frame")
runRow.LayoutOrder = 8
runRow.Size = UDim2.new(1, 0, 0, 42)
runRow.BackgroundTransparency = 1
runRow.Parent = tab1Scroll

local runBtn = Instance.new("TextButton")
runBtn.Size = UDim2.new(0.72, -4, 1, 0)
runBtn.Text = "Smart Build"
runBtn.TextColor3 = Color3.new(1, 1, 1)
runBtn.Parent = runRow
registerText(runBtn, 15, 12, "bold")
addCorner(runBtn, 8)
table.insert(themedAccents, runBtn)

local stopBtn = Instance.new("TextButton")
stopBtn.Size = UDim2.new(0.28, 0, 1, 0)
stopBtn.Position = UDim2.new(0.72, 4, 0, 0)
stopBtn.BackgroundColor3 = Color3.fromRGB(185, 48, 72)
stopBtn.Text = "Stop"
stopBtn.TextColor3 = Color3.new(1, 1, 1)
stopBtn.Parent = runRow
registerText(stopBtn, 14, 11, "bold")
addCorner(stopBtn, 8)

local progressBg = Instance.new("Frame")
progressBg.LayoutOrder = 9
progressBg.Size = UDim2.new(1, 0, 0, 9)
progressBg.BorderSizePixel = 0
progressBg.Parent = tab1Scroll
addCorner(progressBg, 5)
table.insert(themedPanels, progressBg)

local progressFill = Instance.new("Frame")
progressFill.Size = UDim2.new(0, 0, 1, 0)
progressFill.BorderSizePixel = 0
progressFill.Parent = progressBg
addCorner(progressFill, 5)
table.insert(themedAccentAlts, progressFill)

local logFrame = Instance.new("Frame")
logFrame.LayoutOrder = 10
logFrame.Size = UDim2.new(1, 0, 0, 108)
logFrame.BorderSizePixel = 0
logFrame.Parent = tab1Scroll
addCorner(logFrame, 8)
addStroke(logFrame)
table.insert(themedInputs, logFrame)

local logLabel = Instance.new("TextLabel")
logLabel.Size = UDim2.new(1, -18, 1, -12)
logLabel.Position = UDim2.new(0, 9, 0, 6)
logLabel.BackgroundTransparency = 1
logLabel.Text = "Ready."
logLabel.TextWrapped = true
logLabel.TextXAlignment = Enum.TextXAlignment.Left
logLabel.TextYAlignment = Enum.TextYAlignment.Top
logLabel.Parent = logFrame
registerText(logLabel, 13, 11, "ui")
table.insert(themedTexts, logLabel)

local buildHistoryHeader = Instance.new("TextLabel")
buildHistoryHeader.LayoutOrder = 11
buildHistoryHeader.Size = UDim2.new(1, 0, 0, 26)
buildHistoryHeader.BackgroundTransparency = 1
buildHistoryHeader.Text = "Build History (Re-apply or Make New)"
buildHistoryHeader.TextXAlignment = Enum.TextXAlignment.Left
buildHistoryHeader.Parent = tab1Scroll
registerText(buildHistoryHeader, 13, 11, "bold")
table.insert(themedMutedTexts, buildHistoryHeader)

local buildHistoryContainer = Instance.new("Frame")
buildHistoryContainer.LayoutOrder = 12
buildHistoryContainer.Size = UDim2.new(1, 0, 0, 0)
buildHistoryContainer.AutomaticSize = Enum.AutomaticSize.Y
buildHistoryContainer.BackgroundTransparency = 1
buildHistoryContainer.Parent = tab1Scroll

local buildHistoryList = Instance.new("UIListLayout")
buildHistoryList.Padding = UDim.new(0, 6)
buildHistoryList.SortOrder = Enum.SortOrder.LayoutOrder
buildHistoryList.Parent = buildHistoryContainer

-- TAB 2: CHAT
local tab2Frame = Instance.new("Frame")
tab2Frame.Size = UDim2.new(1, 0, 1, -46)
tab2Frame.Position = UDim2.new(0, 0, 0, 46)
tab2Frame.BackgroundTransparency = 1
tab2Frame.Visible = false
tab2Frame.Parent = root

local qHistoryScroll = Instance.new("ScrollingFrame")
qHistoryScroll.Size = UDim2.new(1, 0, 0, 74)
qHistoryScroll.BorderSizePixel = 0
qHistoryScroll.ScrollBarThickness = 4
qHistoryScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
qHistoryScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
qHistoryScroll.Parent = tab2Frame
addCorner(qHistoryScroll, 8)
addStroke(qHistoryScroll)
table.insert(themedCards, qHistoryScroll)

local qHistoryLayout = Instance.new("UIListLayout")
qHistoryLayout.Padding = UDim.new(0, 4)
qHistoryLayout.SortOrder = Enum.SortOrder.LayoutOrder
qHistoryLayout.Parent = qHistoryScroll

local qHistoryPad = Instance.new("UIPadding")
qHistoryPad.PaddingTop = UDim.new(0, 5)
qHistoryPad.PaddingBottom = UDim.new(0, 5)
qHistoryPad.PaddingLeft = UDim.new(0, 6)
qHistoryPad.PaddingRight = UDim.new(0, 10)
qHistoryPad.Parent = qHistoryScroll

local chatScroll = Instance.new("ScrollingFrame")
chatScroll.Size = UDim2.new(1, 0, 1, -206)
chatScroll.Position = UDim2.new(0, 0, 0, 80)
chatScroll.BorderSizePixel = 0
chatScroll.ScrollBarThickness = 6
chatScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
chatScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
chatScroll.Parent = tab2Frame
addCorner(chatScroll, 8)
addStroke(chatScroll)
table.insert(themedInputs, chatScroll)

local chatPad = Instance.new("UIPadding")
chatPad.PaddingTop = UDim.new(0, 10)
chatPad.PaddingBottom = UDim.new(0, 14)
chatPad.PaddingLeft = UDim.new(0, 10)
chatPad.PaddingRight = UDim.new(0, 16)
chatPad.Parent = chatScroll

local chatTextLabel = Instance.new("TextLabel")
chatTextLabel.Size = UDim2.new(1, 0, 0, 0)
chatTextLabel.BackgroundTransparency = 1
chatTextLabel.Text = "AMRORO AI Roblox Assistant ready."
chatTextLabel.TextWrapped = true
chatTextLabel.RichText = false
chatTextLabel.TextXAlignment = Enum.TextXAlignment.Left
chatTextLabel.TextYAlignment = Enum.TextYAlignment.Top
chatTextLabel.AutomaticSize = Enum.AutomaticSize.Y
chatTextLabel.Parent = chatScroll
registerText(chatTextLabel, 15, 12, "ui")
table.insert(themedTexts, chatTextLabel)

local chatInput = Instance.new("TextBox")
chatInput.Size = UDim2.new(1, 0, 0, 68)
chatInput.Position = UDim2.new(0, 0, 1, -116)
chatInput.PlaceholderText = "Ask Roblox AI..."
chatInput.Text = ""
chatInput.MultiLine = true
chatInput.TextWrapped = true
chatInput.TextXAlignment = Enum.TextXAlignment.Left
chatInput.TextYAlignment = Enum.TextYAlignment.Top
chatInput.ClearTextOnFocus = false
chatInput.Parent = tab2Frame
registerText(chatInput, 15, 12, "ui")
addCorner(chatInput, 8)
addStroke(chatInput)
table.insert(themedInputs, chatInput)
table.insert(themedTexts, chatInput)

local sendChatBtn = Instance.new("TextButton")
sendChatBtn.Size = UDim2.new(1, 0, 0, 40)
sendChatBtn.Position = UDim2.new(0, 0, 1, -40)
sendChatBtn.Text = "Send"
sendChatBtn.TextColor3 = Color3.new(1, 1, 1)
sendChatBtn.Parent = tab2Frame
registerText(sendChatBtn, 15, 12, "bold")
addCorner(sendChatBtn, 8)
table.insert(themedAccentAlts, sendChatBtn)

-- TAB 3: SETTINGS
local tab3Scroll = Instance.new("ScrollingFrame")
tab3Scroll.Size = UDim2.new(1, 0, 1, -46)
tab3Scroll.Position = UDim2.new(0, 0, 0, 46)
tab3Scroll.BackgroundTransparency = 1
tab3Scroll.BorderSizePixel = 0
tab3Scroll.ScrollBarThickness = 5
tab3Scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
tab3Scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
tab3Scroll.Visible = false
tab3Scroll.Parent = root

local tab3List = Instance.new("UIListLayout")
tab3List.Padding = UDim.new(0, 9)
tab3List.SortOrder = Enum.SortOrder.LayoutOrder
tab3List.Parent = tab3Scroll

local tab3Pad = Instance.new("UIPadding")
tab3Pad.PaddingRight = UDim.new(0, 4)
tab3Pad.PaddingBottom = UDim.new(0, 16)
tab3Pad.Parent = tab3Scroll

local creditsCard = Instance.new("Frame")
creditsCard.LayoutOrder = 1
creditsCard.Size = UDim2.new(1, 0, 0, 94)
creditsCard.BorderSizePixel = 0
creditsCard.Parent = tab3Scroll
addCorner(creditsCard, 9)
addStroke(creditsCard)
table.insert(themedPanels, creditsCard)

local creditsTitle = Instance.new("TextLabel")
creditsTitle.Size = UDim2.new(1, -16, 0, 24)
creditsTitle.Position = UDim2.new(0, 8, 0, 6)
creditsTitle.BackgroundTransparency = 1
creditsTitle.Text = "Credits"
creditsTitle.TextXAlignment = Enum.TextXAlignment.Left
creditsTitle.Parent = creditsCard
registerText(creditsTitle, 14, 11, "bold")
table.insert(themedMutedTexts, creditsTitle)

local progCredit = Instance.new("TextLabel")
progCredit.Size = UDim2.new(1, -16, 0, 26)
progCredit.Position = UDim2.new(0, 8, 0, 32)
progCredit.BackgroundTransparency = 1
progCredit.Text = "For The Programmer = THE SWORDFIRE1999 IS ME"
progCredit.TextXAlignment = Enum.TextXAlignment.Left
progCredit.TextTruncate = Enum.TextTruncate.AtEnd
progCredit.Parent = creditsCard
registerText(progCredit, 13, 10, "bold")
table.insert(themedTexts, progCredit)

local styleCredit = Instance.new("TextLabel")
styleCredit.Size = UDim2.new(1, -16, 0, 26)
styleCredit.Position = UDim2.new(0, 8, 0, 58)
styleCredit.BackgroundTransparency = 1
styleCredit.Text = "For Style = Mahmmoud"
styleCredit.TextXAlignment = Enum.TextXAlignment.Left
styleCredit.TextTruncate = Enum.TextTruncate.AtEnd
styleCredit.Parent = creditsCard
registerText(styleCredit, 13, 10, "bold")
table.insert(themedTexts, styleCredit)

local multiCard = Instance.new("Frame")
multiCard.LayoutOrder = 2
multiCard.Size = UDim2.new(1, 0, 0, 116)
multiCard.BorderSizePixel = 0
multiCard.Parent = tab3Scroll
addCorner(multiCard, 9)
addStroke(multiCard)
table.insert(themedCards, multiCard)

local multiTitle = Instance.new("TextLabel")
multiTitle.Size = UDim2.new(0.68, -8, 0, 32)
multiTitle.Position = UDim2.new(0, 8, 0, 8)
multiTitle.BackgroundTransparency = 1
multiTitle.Text = "generateMultiScripts Count:"
multiTitle.TextXAlignment = Enum.TextXAlignment.Left
multiTitle.Parent = multiCard
registerText(multiTitle, 13, 10, "bold")
table.insert(themedTexts, multiTitle)

local multiCountBox = Instance.new("TextBox")
multiCountBox.Size = UDim2.new(0.28, -4, 0, 32)
multiCountBox.Position = UDim2.new(0.70, 0, 0, 8)
multiCountBox.Text = tostring(state.multiScriptCount)
multiCountBox.ClearTextOnFocus = false
multiCountBox.Parent = multiCard
registerText(multiCountBox, 13, 11, "code")
addCorner(multiCountBox, 6)
addStroke(multiCountBox)
table.insert(themedInputs, multiCountBox)
table.insert(themedTexts, multiCountBox)

multiLimitsLabel = Instance.new("TextLabel")
multiLimitsLabel.Size = UDim2.new(1, -16, 0, 22)
multiLimitsLabel.Position = UDim2.new(0, 8, 0, 46)
multiLimitsLabel.BackgroundTransparency = 1
multiLimitsLabel.TextXAlignment = Enum.TextXAlignment.Left
multiLimitsLabel.TextTruncate = Enum.TextTruncate.AtEnd
multiLimitsLabel.Parent = multiCard
registerText(multiLimitsLabel, 11, 10, "code")
table.insert(themedMutedTexts, multiLimitsLabel)
updateLocalModelButton()

local allModelsInfo = Instance.new("TextLabel")
allModelsInfo.Size = UDim2.new(1, -16, 0, 34)
allModelsInfo.Position = UDim2.new(0, 8, 0, 72)
allModelsInfo.BackgroundTransparency = 1
allModelsInfo.Text = "All models: 1.5b (min 1, max 3) | 3b (min 1, max 4) | Cloud/Other (min 1, max 6)"
allModelsInfo.TextWrapped = true
allModelsInfo.TextXAlignment = Enum.TextXAlignment.Left
allModelsInfo.Parent = multiCard
registerText(allModelsInfo, 11, 10, "ui")
table.insert(themedMutedTexts, allModelsInfo)

local function syncMultiScriptCount()
	local lim = getLimitsForModel(state.localModel)
	local num = tonumber(multiCountBox.Text) or lim.defaultCount
	local clamped = math.clamp(math.floor(num + 0.5), lim.min, lim.max)
	state.multiScriptCount = clamped
	multiCountBox.Text = tostring(clamped)
	plugin:SetSetting("Amroro_MultiScriptCount", clamped)
	return clamped
end
multiCountBox.FocusLost:Connect(function()
	local c = syncMultiScriptCount()
	if syncServerState then syncServerState() end
	showNotification("generateMultiScripts set to " .. c, false)
end)

local styleCard = Instance.new("Frame")
styleCard.LayoutOrder = 3
styleCard.Size = UDim2.new(1, 0, 0, 108)
styleCard.BorderSizePixel = 0
styleCard.Parent = tab3Scroll
addCorner(styleCard, 9)
addStroke(styleCard)
table.insert(themedCards, styleCard)

local themeBtn = Instance.new("TextButton")
themeBtn.Size = UDim2.new(1, -16, 0, 40)
themeBtn.Position = UDim2.new(0, 8, 0, 10)
themeBtn.TextColor3 = Color3.new(1, 1, 1)
themeBtn.Parent = styleCard
registerText(themeBtn, 13, 11, "bold")
addCorner(themeBtn, 7)
table.insert(themedAccents, themeBtn)

local fontBtn = Instance.new("TextButton")
fontBtn.Size = UDim2.new(1, -16, 0, 40)
fontBtn.Position = UDim2.new(0, 8, 0, 58)
fontBtn.TextColor3 = Color3.new(1, 1, 1)
fontBtn.Parent = styleCard
registerText(fontBtn, 13, 11, "bold")
addCorner(fontBtn, 7)
table.insert(themedAccentAlts, fontBtn)

local function applyThemeAndFont()
	local t = THEMES[((state.themeIndex - 1) % #THEMES) + 1]
	local f = FONTS[((state.fontIndex - 1) % #FONTS) + 1]

	root.BackgroundColor3 = t.bg
	for _, p in ipairs(themedPanels) do if p and p.Parent then p.BackgroundColor3 = t.panel end end
	for _, c in ipairs(themedCards) do if c and c.Parent then c.BackgroundColor3 = t.card end end
	for _, i in ipairs(themedInputs) do if i and i.Parent then i.BackgroundColor3 = t.input end end
	for _, s in ipairs(themedStrokes) do if s and s.Parent then s.Color = t.stroke end end
	for _, a in ipairs(themedAccents) do if a and a.Parent then a.BackgroundColor3 = t.accent end end
	for _, a in ipairs(themedAccentAlts) do if a and a.Parent then a.BackgroundColor3 = t.accentAlt end end
	for _, lbl in ipairs(themedTexts) do if lbl and lbl.Parent then lbl.TextColor3 = t.text end end
	for _, lbl in ipairs(themedMutedTexts) do if lbl and lbl.Parent then lbl.TextColor3 = t.muted end end

	for _, obj in ipairs(fontUiObjects) do if obj and obj.Parent then obj.Font = f.ui end end
	for _, obj in ipairs(fontBoldObjects) do if obj and obj.Parent then obj.Font = f.bold end end
	for _, obj in ipairs(fontCodeObjects) do if obj and obj.Parent then obj.Font = f.code end end

	themeBtn.Text = "Theme / Colors: " .. t.name .. "  [Click to Cycle]"
	fontBtn.Text = "Text Font: " .. f.name .. "  [Click to Cycle]"

	tab1Btn.BackgroundColor3 = state.activeTab == "studio" and t.accent or t.card
	tab2Btn.BackgroundColor3 = state.activeTab == "chat" and t.accent or t.card
	tab3Btn.BackgroundColor3 = state.activeTab == "settings" and t.accent or t.card

	plugin:SetSetting("Amroro_ThemeIndex", state.themeIndex)
	plugin:SetSetting("Amroro_FontIndex", state.fontIndex)
end

themeBtn.MouseButton1Click:Connect(function()
	state.themeIndex = (state.themeIndex % #THEMES) + 1
	applyThemeAndFont()
	if syncServerState then syncServerState() end
end)

fontBtn.MouseButton1Click:Connect(function()
	state.fontIndex = (state.fontIndex % #FONTS) + 1
	applyThemeAndFont()
	if syncServerState then syncServerState() end
end)

local function applyResponsiveScale()
	local w = widget.AbsoluteSize.X
	if w <= 0 then w = 410 end
	local factor = math.clamp(w / 410, 0.72, 1.25)
	for _, inst in ipairs(textScaleObjects) do
		if inst and inst.Parent then
			local base = inst:GetAttribute("BaseTextSize") or 14
			local minS = inst:GetAttribute("MinTextSize") or 11
			inst.TextSize = math.max(minS, math.floor(base * factor + 0.5))
		end
	end
end
widget:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyResponsiveScale)

local function httpJson(method, route, bodyTbl)
	local base = urlBox.Text:gsub("/+$", "")
	state.baseUrl = base
	state.pin = pinBox.Text
	state.cloudKey = cloudKeyBox.Text
	plugin:SetSetting("Amroro_BaseUrl", state.baseUrl)
	plugin:SetSetting("Amroro_Pin", state.pin)
	plugin:SetSetting("Amroro_CloudKey", state.cloudKey)

	local req = {
		Url = base .. route,
		Method = method,
		Headers = { ["Content-Type"] = "application/json" },
	}
	if bodyTbl ~= nil then req.Body = HttpService:JSONEncode(bodyTbl) end

	local ok, resp = pcall(function() return HttpService:RequestAsync(req) end)
	if not ok then return false, nil, tostring(resp) end
	if not resp.Success then return false, nil, string.format("HTTP %d", resp.StatusCode) end
	local decOk, decoded = pcall(function() return HttpService:JSONDecode(resp.Body) end)
	if not decOk then return false, nil, "Invalid JSON" end
	return true, decoded, nil
end

syncServerState = function()
	httpJson("POST", "/state", {
		pin = pinBox.Text,
		settings = {
			baseUrl = urlBox.Text,
			providerMode = state.providerMode,
			localModel = state.localModel,
			speedMode = state.speedMode,
			multiScriptCount = state.multiScriptCount,
			themeIndex = state.themeIndex,
			fontIndex = state.fontIndex,
			questionHistory = state.questionHistory,
			buildHistory = state.buildHistory,
			chatHistory = state.chatHistory,
			lastPrompt = promptBox.Text,
		},
	})
end

local function renderChat()
	local lines = {}
	for _, m in ipairs(state.chatHistory) do
		table.insert(lines, (m.role == "user" and "You: " or "AMRORO: ") .. tostring(m.text))
	end
	chatTextLabel.Text = #lines > 0 and table.concat(lines, "\n\n") or "AMRORO AI Roblox Assistant ready."
	scrollToBottom(chatScroll)
end

local function loadServerState()
	local ok, data = httpJson("GET", "/state")
	if not ok or not data or type(data.settings) ~= "table" then return end
	local s = data.settings
	if type(s.providerMode) == "string" then state.providerMode = s.providerMode end
	if type(s.localModel) == "string" then state.localModel = s.localModel end
	if type(s.speedMode) == "string" then state.speedMode = s.speedMode end
	if tonumber(s.multiScriptCount) then state.multiScriptCount = tonumber(s.multiScriptCount) end
	if tonumber(s.themeIndex) then state.themeIndex = tonumber(s.themeIndex) end
	if tonumber(s.fontIndex) then state.fontIndex = tonumber(s.fontIndex) end
	if type(s.lastPrompt) == "string" and s.lastPrompt ~= "" and promptBox.Text == "" then
		promptBox.Text = s.lastPrompt
	end
	if type(s.chatHistory) == "table" and #s.chatHistory > 0 then
		state.chatHistory = s.chatHistory
		saveJsonSetting("Amroro_ChatHistory", state.chatHistory)
		renderChat()
	end
	if type(s.questionHistory) == "table" then
		state.questionHistory = s.questionHistory
		saveJsonSetting("Amroro_QuestionHistory", state.questionHistory)
	end
	if type(s.buildHistory) == "table" then
		state.buildHistory = s.buildHistory
		saveJsonSetting("Amroro_BuildHistory", state.buildHistory)
	end
	multiCountBox.Text = tostring(state.multiScriptCount)
	updateProviderUI()
	updateSpeedButton()
	updateLocalModelButton()
	applyThemeAndFont()
end

local function sendChatMessage(rawText)
	local text = tostring(rawText or "")
	if text:gsub("%s+", "") == "" then return end

	table.insert(state.questionHistory, 1, text)
	while #state.questionHistory > 20 do table.remove(state.questionHistory) end
	saveJsonSetting("Amroro_QuestionHistory", state.questionHistory)

	table.insert(state.chatHistory, { role = "user", text = text })
	saveJsonSetting("Amroro_ChatHistory", state.chatHistory)
	renderChat()

	local t0 = os.clock()
	timerLabel.Text = "0.0s"
	local ok, decoded = httpJson("POST", "/generate", {
		pin = pinBox.Text,
		action = "chat",
		mode = state.providerMode,
		model = state.localModel,
		speedMode = state.speedMode,
		multiScriptCount = syncMultiScriptCount(),
		cloudKey = cloudKeyBox.Text,
		prompt = text,
		history = state.chatHistory,
	})
	timerLabel.Text = string.format("%.1fs", os.clock() - t0)
	if not ok or not decoded then
		table.insert(state.chatHistory, { role = "assistant", text = "Error connecting to AMRORO server." })
		renderChat()
		return
	end
	local reply = (decoded.response and decoded.response.message) or "No reply."
	table.insert(state.chatHistory, { role = "assistant", text = tostring(reply) })
	saveJsonSetting("Amroro_ChatHistory", state.chatHistory)
	renderChat()
	syncServerState()
end

local function renderQuestionHistory()
	for _, child in ipairs(qHistoryScroll:GetChildren()) do
		if child:IsA("TextButton") or child:IsA("TextLabel") then child:Destroy() end
	end
	if #state.questionHistory == 0 then
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, 0, 0, 24)
		lbl.BackgroundTransparency = 1
		lbl.Text = "Question History: ask a question to save it here."
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Parent = qHistoryScroll
		registerText(lbl, 12, 10, "ui")
		table.insert(themedMutedTexts, lbl)
		return
	end
	for i, q in ipairs(state.questionHistory) do
		local btn = Instance.new("TextButton")
		btn.LayoutOrder = i
		btn.Size = UDim2.new(1, 0, 0, 26)
		btn.TextXAlignment = Enum.TextXAlignment.Left
		btn.TextTruncate = Enum.TextTruncate.AtEnd
		btn.Text = "  #" .. i .. " " .. tostring(q)
		btn.Parent = qHistoryScroll
		registerText(btn, 12, 10, "ui")
		addCorner(btn, 5)
		table.insert(themedPanels, btn)
		table.insert(themedTexts, btn)
		btn.MouseButton1Click:Connect(function()
			chatInput.Text = tostring(q)
			sendChatMessage(tostring(q))
		end)
	end
end

local function switchTab(tabName)
	state.activeTab = tabName
	tab1Scroll.Visible = tabName == "studio"
	tab2Frame.Visible = tabName == "chat"
	tab3Scroll.Visible = tabName == "settings"
	applyThemeAndFont()
	if tabName == "chat" then
		renderQuestionHistory()
		scrollToBottom(chatScroll)
	end
end
tab1Btn.MouseButton1Click:Connect(function() switchTab("studio") end)
tab2Btn.MouseButton1Click:Connect(function() switchTab("chat") end)
tab3Btn.MouseButton1Click:Connect(function() switchTab("settings") end)

localModelBtn.MouseButton1Click:Connect(function()
	state.localModel = state.localModel:find("1.5b") and "qwen2.5-coder:3b" or "qwen2.5-coder:1.5b"
	updateLocalModelButton()
	syncMultiScriptCount()
	plugin:SetSetting("Amroro_LocalModel", state.localModel)
	syncServerState()
end)

local function resolveParent(parentPath)
	if type(parentPath) ~= "string" or parentPath == "" or parentPath == "Lua" then
		return game:GetService("ServerScriptService")
	end
	local normalized = parentPath:gsub("^workspace%.", "Workspace.")
	if normalized == "workspace" then normalized = "Workspace" end

	local current = game
	local first = true
	for segment in string.gmatch(normalized, "[^%.]+") do
		if first then
			first = false
			local okSvc, svc = pcall(function() return game:GetService(segment) end)
			if okSvc and svc then current = svc
			else current = workspace:FindFirstChild(segment, true) or workspace end
		else
			local child = current:FindFirstChild(segment)
			if not child then
				if current == game:GetService("StarterPlayer") and segment == "StarterPlayerScripts" then
					child = current:FindFirstChildOfClass("StarterPlayerScripts")
				end
				if not child then
					child = Instance.new("Folder")
					child.Name = segment
					child.Parent = current
				end
			end
			current = child
		end
	end
	return current
end

local function applyResultPayload(payload, elapsedSec, promptText, recordHistory)
	if type(payload) ~= "table" then return end
	ChangeHistoryService:SetWaypoint("AMRORO_BeforeApply")

	local objCount = 0
	for _, obj in ipairs(payload.objects or {}) do
		local okNew, inst = pcall(function() return Instance.new(tostring(obj.className or "Part")) end)
		if okNew and inst then
			local parentInst = resolveParent(obj.parent)
			inst.Name = tostring(obj.name or "AI_Part")

			if inst:IsA("BasePart") then
				if type(obj.size) == "table" and #obj.size == 3 then inst.Size = Vector3.new(obj.size[1], obj.size[2], obj.size[3]) end
				if type(obj.position) == "table" and #obj.position == 3 then inst.Position = Vector3.new(obj.position[1], obj.position[2], obj.position[3]) end
				if type(obj.orientation) == "table" and #obj.orientation == 3 then inst.Orientation = Vector3.new(obj.orientation[1], obj.orientation[2], obj.orientation[3]) end
				if type(obj.color) == "table" and #obj.color == 3 then inst.Color = Color3.fromRGB(obj.color[1], obj.color[2], obj.color[3]) end
				if type(obj.material) == "string" then pcall(function() inst.Material = Enum.Material[obj.material] end) end
				if type(obj.shape) == "string" then pcall(function() inst.Shape = Enum.PartType[obj.shape] end) end
				if obj.canCollide ~= nil then inst.CanCollide = obj.canCollide == true end
				inst.Anchored = obj.anchored ~= false
			elseif inst:IsA("PointLight") then
				if type(obj.color) == "table" and #obj.color == 3 then inst.Color = Color3.fromRGB(obj.color[1], obj.color[2], obj.color[3]) end
				inst.Brightness = tonumber(obj.brightness) or 3
				inst.Range = tonumber(obj.range) or 20
			elseif inst:IsA("ClickDetector") then
				inst.MaxActivationDistance = tonumber(obj.maxActivationDistance) or 32
			elseif inst:IsA("ProximityPrompt") then
				inst.ActionText = tostring(obj.actionText or "Interact")
				inst.ObjectText = tostring(obj.objectText or parentInst.Name)
				inst.MaxActivationDistance = tonumber(obj.maxActivationDistance) or 16
				local okKey, kc = pcall(function() return Enum.KeyCode[tostring(obj.keyboardKeyCode or "E")] end)
				if okKey and kc then inst.KeyboardKeyCode = kc end
			elseif inst:IsA("ParticleEmitter") then
				inst.Rate = tonumber(obj.rate) or 20
			elseif inst:IsA("Sound") then
				local sid = tostring(obj.soundId or "rbxassetid://12222005")
				if not sid:find("^rbxassetid://") then sid = "rbxassetid://12222005" end
				inst.SoundId = sid
				inst.Volume = tonumber(obj.volume) or 0.7
				inst.Looped = obj.looped == true
			elseif inst:IsA("BillboardGui") then
				local pxW = type(obj.size) == "table" and tonumber(obj.size[1]) or 220
				local pxH = type(obj.size) == "table" and tonumber(obj.size[2]) or 60
				if pxW <= 10 then pxW = 220 end
				if pxH <= 10 then pxH = 60 end
				inst.Size = UDim2.fromOffset(pxW, pxH)
				inst.MaxDistance = 80
				inst.AlwaysOnTop = obj.alwaysOnTop ~= false
				if parentInst:IsA("BasePart") then
					inst.Adornee = parentInst
					local off = type(obj.studsOffset) == "table" and #obj.studsOffset == 3
						and Vector3.new(obj.studsOffset[1], obj.studsOffset[2], obj.studsOffset[3])
						or Vector3.new(0, parentInst.Size.Y * 0.5 + 2.5, 0)
					inst.StudsOffset = off
				end
				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.fromScale(1, 1)
				lbl.BackgroundColor3 = Color3.fromRGB(18, 22, 36)
				lbl.BackgroundTransparency = 0.2
				lbl.TextColor3 = Color3.new(1, 1, 1)
				lbl.Font = Enum.Font.GothamBold
				lbl.TextScaled = true
				lbl.Text = tostring(obj.labelText or parentInst.Name)
				lbl.Parent = inst
				addCorner(lbl, 8)
			end

			inst.Parent = parentInst
			objCount += 1
		end
	end

	local scriptCount = 0
	for _, sc in ipairs(payload.scripts or {}) do
		local code = tostring(sc.code or "")
		if #code > 0 then
			local sType = sc.scriptType == "LocalScript" and "LocalScript" or (sc.scriptType == "ModuleScript" and "ModuleScript" or "Script")
			local newScript = Instance.new(sType)
			newScript.Name = tostring(sc.name or "AIScript")
			newScript.Source = code
			newScript.Parent = resolveParent(sc.parent)
			scriptCount += 1
		end
	end

	ChangeHistoryService:SetWaypoint("AMRORO_AfterApply")
	local sec = tonumber(elapsedSec or payload.elapsedSec) or 0
	showNotification(string.format("Applied in %.1fs (%d scripts, %d objects)", sec, scriptCount, objCount), false)
	logLabel.Text = string.format("%s\n\nTime: %.1fs | %s", tostring(payload.message or "Done."), sec, tostring(payload.whatIDid or ""))

	if recordHistory ~= false then
		table.insert(state.buildHistory, 1, { prompt = tostring(promptText or "Smart Build"), elapsedSec = sec, payload = payload })
		while #state.buildHistory > 15 do table.remove(state.buildHistory) end
		saveJsonSetting("Amroro_BuildHistory", state.buildHistory)
		renderBuildHistory()
		syncServerState()
	end
end

local function attachJobPoller(jobId, promptText, initialElapsed)
	if state.polling and state.activeJobId == jobId then return end
	state.polling = true
	state.activeJobId = jobId
	state.activePrompt = tostring(promptText or "")
	local anchorClock = os.clock() - (tonumber(initialElapsed) or 0)

	task.spawn(function()
		local failStreak = 0
		while state.polling and state.activeJobId == jobId do
			local sOk, sData = httpJson("GET", "/status/" .. HttpService:UrlEncode(jobId))
			if not sOk then
				failStreak += 1
				logLabel.Text = string.format("Holding for Node.js/link (retry #%d)...", failStreak)
				task.wait(2.0)
				continue
			end
			failStreak = 0

			local serverSec = tonumber(sData.elapsedSec) or (os.clock() - anchorClock)
			anchorClock = os.clock() - serverSec
			timerLabel.Text = string.format("%.1fs", serverSec)

			local steps = sData.steps or {}
			local doneSteps = tonumber(sData.completedSteps) or 0
			progressFill.Size = UDim2.new(#steps > 0 and math.clamp(doneSteps / #steps, 0, 1) or 0.5, 0, 1, 0)
			logLabel.Text = string.format("[%s] %s", tostring(sData.status), tostring(sData.statusText or ""))

			if sData.status == "paused_net" then
				httpJson("POST", "/resume/" .. HttpService:UrlEncode(jobId), { pin = pinBox.Text })
				task.wait(2.0)
				continue
			elseif sData.status == "done" then
				progressFill.Size = UDim2.new(1, 0, 1, 0)
				applyResultPayload(sData.result, serverSec, state.activePrompt, true)
				break
			elseif sData.status == "error" or sData.status == "cancelled" then
				showNotification(tostring(sData.status), true)
				logLabel.Text = tostring(sData.error or sData.statusText or sData.status)
				break
			end
			task.wait(POLL_INTERVAL_SEC)
		end
		state.polling = false
		state.activeJobId = nil
	end)
end

local function resumeSavedJobIfAny()
	local ok, data = httpJson("GET", "/active-job")
	if not ok or not data or type(data.job) ~= "table" then return end
	local j = data.job

	if type(j.meta) == "table" then
		if j.meta.prompt then promptBox.Text = tostring(j.meta.prompt) end
		if j.meta.speedMode then state.speedMode = tostring(j.meta.speedMode); updateSpeedButton() end
		if j.meta.localModel or j.meta.model then
			state.localModel = tostring(j.meta.localModel or j.meta.model)
			updateLocalModelButton()
		end
		if j.meta.multiScriptCount or j.meta.scriptCount then
			state.multiScriptCount = tonumber(j.meta.multiScriptCount or j.meta.scriptCount) or state.multiScriptCount
			multiCountBox.Text = tostring(state.multiScriptCount)
		end
	end
	timerLabel.Text = string.format("%.1fs", tonumber(j.elapsedSec) or 0)

	if j.status == "running" or j.status == "paused_net" then
		httpJson("POST", "/resume/" .. HttpService:UrlEncode(tostring(j.jobId)), { pin = pinBox.Text })
		showNotification(string.format("Resuming from %.1fs", tonumber(j.elapsedSec) or 0), false)
		attachJobPoller(tostring(j.jobId), promptBox.Text, tonumber(j.elapsedSec) or 0)
	end
end

local function startBuildJob(promptText, forceNewSeed)
	if tostring(promptText or ""):gsub("%s+", "") == "" then
		showNotification("Enter a prompt first", true)
		return
	end
	local countToSend = syncMultiScriptCount()
	progressFill.Size = UDim2.new(0.08, 0, 1, 0)
	timerLabel.Text = "0.0s"

	local ok, data, err = httpJson("POST", "/generate", {
		pin = pinBox.Text,
		action = "build",
		mode = state.providerMode,
		model = state.localModel,
		speedMode = state.speedMode,
		multiScriptCount = countToSend,
		cloudKey = cloudKeyBox.Text,
		prompt = promptText,
		history = state.chatHistory,
		variationSeed = forceNewSeed and math.random(1, 2000000000) or nil,
	})
	if not ok then showNotification("Start failed", true); logLabel.Text = tostring(err); return end
	if not data.jobId then return end

	attachJobPoller(tostring(data.jobId), promptText, 0)
end

function renderBuildHistory()
	for _, child in ipairs(buildHistoryContainer:GetChildren()) do
		if child:IsA("Frame") then child:Destroy() end
	end
	for i, item in ipairs(state.buildHistory) do
		local card = Instance.new("Frame")
		card.LayoutOrder = i
		card.Size = UDim2.new(1, 0, 0, 72)
		card.BorderSizePixel = 0
		card.Parent = buildHistoryContainer
		addCorner(card, 7)
		addStroke(card)
		table.insert(themedCards, card)

		local info = Instance.new("TextLabel")
		info.Size = UDim2.new(1, -12, 0, 34)
		info.Position = UDim2.new(0, 6, 0, 4)
		info.BackgroundTransparency = 1
		info.Text = string.format("#%d %s  (%.1fs)", i, tostring(item.prompt), tonumber(item.elapsedSec) or 0)
		info.TextXAlignment = Enum.TextXAlignment.Left
		info.TextTruncate = Enum.TextTruncate.AtEnd
		info.Parent = card
		registerText(info, 12, 10, "bold")
		table.insert(themedTexts, info)

		local reapplyBtn = Instance.new("TextButton")
		reapplyBtn.Size = UDim2.new(0.48, -6, 0, 26)
		reapplyBtn.Position = UDim2.new(0, 6, 0, 40)
		reapplyBtn.BackgroundColor3 = Color3.fromRGB(59, 130, 246)
		reapplyBtn.Text = "Re-apply"
		reapplyBtn.TextColor3 = Color3.new(1, 1, 1)
		reapplyBtn.Parent = card
		registerText(reapplyBtn, 11, 10, "bold")
		addCorner(reapplyBtn, 5)
		reapplyBtn.MouseButton1Click:Connect(function() applyResultPayload(item.payload, item.elapsedSec, item.prompt, false) end)

		local makeNewBtn = Instance.new("TextButton")
		makeNewBtn.Size = UDim2.new(0.48, -6, 0, 26)
		makeNewBtn.Position = UDim2.new(0.5, 2, 0, 40)
		makeNewBtn.BackgroundColor3 = Color3.fromRGB(16, 185, 129)
		makeNewBtn.Text = "Make New"
		makeNewBtn.TextColor3 = Color3.new(1, 1, 1)
		makeNewBtn.Parent = card
		registerText(makeNewBtn, 11, 10, "bold")
		addCorner(makeNewBtn, 5)
		makeNewBtn.MouseButton1Click:Connect(function()
			promptBox.Text = tostring(item.prompt)
			startBuildJob(tostring(item.prompt), true)
		end)
	end
end

local function refreshLocalModels()
	local ok, data, err = httpJson("GET", "/local-models")
	if not ok then showNotification("Server offline! Run node indeex.js", true); logLabel.Text = tostring(err); return end
	if type(data.limits) == "table" then
		for k, v in pairs(data.limits) do
			if type(v) == "table" then MODEL_LIMITS[string.lower(k)] = v end
		end
	end
	updateLocalModelButton()
	syncMultiScriptCount()
	loadServerState()
	showNotification("Connected (" .. #(data.models or {}) .. " engines)", false)
end

statusBtn.MouseButton1Click:Connect(refreshLocalModels)
stopBtn.MouseButton1Click:Connect(function()
	local jid = state.activeJobId
	state.polling = false
	state.activeJobId = nil
	if jid then
		httpJson("POST", "/cancel/" .. HttpService:UrlEncode(jid), { pin = pinBox.Text })
	end
	showNotification("Stopped", false)
end)
runBtn.MouseButton1Click:Connect(function() startBuildJob(promptBox.Text, true) end)

sendChatBtn.MouseButton1Click:Connect(function()
	local t = chatInput.Text
	chatInput.Text = ""
	sendChatMessage(t)
	renderQuestionHistory()
end)

toggleButton.Click:Connect(function()
	widget.Enabled = not widget.Enabled
	if widget.Enabled then
		applyResponsiveScale()
		applyThemeAndFont()
		refreshLocalModels()
		renderBuildHistory()
		renderQuestionHistory()
		resumeSavedJobIfAny()
		scrollToBottom(chatScroll)
	end
end)

applyResponsiveScale()
applyThemeAndFont()
renderChat()
renderBuildHistory()
renderQuestionHistory()

task.defer(function()
	local ok = select(1, httpJson("GET", "/local-models"))
	if ok then
		loadServerState()
		renderBuildHistory()
		renderQuestionHistory()
		resumeSavedJobIfAny()
	end
end)
