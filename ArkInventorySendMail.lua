-- ArkInventory Send Mail
-- While the mailbox is open, every bar of the ArkInventory bag window gets a mail button
-- next to its label (labels are shown temporarily if they are hidden). The button opens a
-- recipient menu (name input plus recent/alt/friend/guild lists); picking a name mails
-- every item currently shown on that bar (12 attachments per mail) to that character.

local ADDON_NAME = ...

local LOC_BAG -- ArkInventory.Const.Location.Bag, set on load
local MAX_ATTACHMENTS = ATTACHMENTS_MAX_SEND or 12
-- the mailbox is detected through the player interaction manager;
-- MAIL_SHOW alone is not a reliable "mailbox is open" signal on WoW Forever
local MAIL_INTERACTION = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.MailInfo

local MENU_WIDTH = 230
local INPUT_HEIGHT = 26
local ROW_HEIGHT = 20
local MAX_VISIBLE_ROWS = 6
local PADDING_BOTTOM = 4

local MENU_FONT_SIZE = 12
local CHEVRON_RIGHT = "\226\128\186" -- U+203A
local CHEVRON_LEFT = "\226\128\185" -- U+2039
local MAIL_ICON = "Interface\\Icons\\INV_Letter_15"

local L
if GetLocale() == "deDE" then
	L = {
		hint = "Name des Empfängers",
		recents = "Zuletzt",
		alts = "Twinks",
		friends = "Freunde",
		guild = "Gilde",
		none = "(keine)",
		tipTitle = "Leiste \"%s\" verschicken",
		tipCount = "%d Stapel verschickbar",
		tipLast = "Zuletzt an: %s",
		sent = "%d Stapel in %d Mail(s) an %s verschickt.",
		nothing = "Auf der Leiste \"%s\" ist nichts, das sich verschicken lässt.",
		failed = "Versand an %s abgebrochen (Fehler beim Senden). %d Stapel waren schon unterwegs.",
		closed = "Briefkasten geschlossen, Versand abgebrochen. %d Stapel waren schon unterwegs.",
		noMoney = "Nicht genug Geld für das Porto. %d Stapel waren schon unterwegs.",
		busy = "Es läuft schon ein Versand.",
		self = "Du kannst dir nicht selbst Post schicken.",
	}
else
	L = {
		hint = "Recipient name",
		recents = "Recent",
		alts = "Alts",
		friends = "Friends",
		guild = "Guild",
		none = "(none)",
		tipTitle = "Mail bar \"%s\"",
		tipCount = "%d stacks can be mailed",
		tipLast = "Last sent to: %s",
		sent = "Mailed %d stacks in %d mail(s) to %s.",
		nothing = "Nothing on bar \"%s\" can be mailed.",
		failed = "Mailing to %s stopped (send error). %d stacks were already sent.",
		closed = "Mailbox closed, mailing stopped. %d stacks were already sent.",
		noMoney = "Not enough money for postage. %d stacks were already sent.",
		busy = "Already mailing.",
		self = "You cannot mail yourself.",
	}
end

local DB
local mailOpen = false
local buttons = {} -- [barFrame] = button
local sending = nil

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99ArkInventory Send Mail|r: " .. msg)
end


-- ============================================================================
-- Names and contacts
-- ============================================================================

local function HasRegionalNames()
	return RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() or false
end

local function NormalizeName(name)
	if type(name) ~= "string" then return nil end
	if issecretvalue and issecretvalue(name) then return nil end
	name = strtrim(name)
	if name == "" then return nil end
	if HasRegionalNames() then
		-- WoW Forever: characters are "Name Surname"; some sources store "Name-Surname"
		name = name:gsub("%-", " ")
	end
	return name
end

local function PlayerName()
	if HasRegionalNames() then
		return NormalizeName(GetUnitName("player", false))
	end
	return UnitName("player")
end

local function SortedKeys(set)
	local list = {}
	for name in pairs(set) do
		tinsert(list, name)
	end
	sort(list)
	return list
end

local function RecentContacts()
	local list = {}
	for name in pairs(DB.recents) do
		tinsert(list, name)
	end
	sort(list, function(a, b)
		return (DB.recents[a] or 0) > (DB.recents[b] or 0)
	end)
	return list
end

local function AltContacts()
	local set = {}
	local me = PlayerName()
	local faction = UnitFactionGroup("player")
	local data = ArkInventory.db and ArkInventory.db.player and ArkInventory.db.player.data
	if data then
		for _, player in pairs(data) do
			local info = player.info
			if info and info.isplayer and (not info.faction or info.faction == "" or info.faction == faction) then
				local name = NormalizeName(info.name)
				if name and name ~= me then
					set[name] = true
				end
			end
		end
	end
	return SortedKeys(set)
end

local function FriendContacts()
	local set = {}
	local me = PlayerName()
	if C_FriendList and C_FriendList.GetNumFriends then
		for i = 1, C_FriendList.GetNumFriends() or 0 do
			local info = C_FriendList.GetFriendInfoByIndex(i)
			local name = info and NormalizeName(info.name)
			if name and name ~= me then
				set[name] = true
			end
		end
	end
	return SortedKeys(set)
end

local function GuildContacts()
	local set = {}
	local me = PlayerName()
	if IsInGuild() then
		for i = 1, GetNumGuildMembers() or 0 do
			local name = NormalizeName((GetGuildRosterInfo(i)))
			if name and name ~= me then
				set[name] = true
			end
		end
	end
	return SortedKeys(set)
end

local CATEGORIES = {
	{ label = L.recents, func = RecentContacts },
	{ label = L.alts, func = AltContacts },
	{ label = L.friends, func = FriendContacts },
	{ label = L.guild, func = GuildContacts },
}


-- ============================================================================
-- Bar contents
-- ============================================================================

local function BarName(bar_id)
	local codex = ArkInventory.Codex.GetLocation(LOC_BAG)
	local bar = codex and codex.layout and codex.layout.bar and codex.layout.bar.data and codex.layout.bar.data[bar_id]
	local text = bar and bar.name and bar.name.text
	if text and text ~= "" then
		return text
	end
end

local function BarKey(bar_id)
	return BarName(bar_id) or ("#" .. bar_id)
end

-- Collects the bag slots ArkInventory currently shows on a bar of the bag window,
-- including all stacks hidden behind a compressed stack. Bound items are skipped.
local function GetBarSlots(bar_id)
	local result = {}
	local codex = ArkInventory.Codex.GetLocation(LOC_BAG)
	local workpad = codex and codex.workpad
	local bar = workpad and workpad.bar and workpad.bar[bar_id]
	if not bar or not bar.item then
		return result
	end

	local seen = {}
	local function add(item)
		local bag = ArkInventory.API.getBlizzardBagIdFromWindowId(item.loc_id_window, item.bag_id_window)
		local slot = item.slot_id
		if not bag or not slot then return end
		local key = bag .. ":" .. slot
		if seen[key] then return end
		seen[key] = true
		local info = C_Container.GetContainerItemInfo(bag, slot)
		if info and info.hyperlink and not info.isBound then
			tinsert(result, { bag = bag, slot = slot, link = info.hyperlink })
		end
	end

	for _, item in ipairs(bar.item) do
		local stack = item.isCompressed and item.stack_id and workpad.compress and workpad.compress[item.stack_id]
		if stack and stack.item then
			for _, sub in ipairs(stack.item) do
				add(sub)
			end
		else
			add(item)
		end
	end

	return result
end


-- ============================================================================
-- Sending
-- ============================================================================

local eventFrame = CreateFrame("Frame")

local function FinishSending(message)
	local s = sending
	if not s then return end
	sending = nil
	if s.forcedShowing and not (SendMailFrame and SendMailFrame:IsShown()) then
		SetSendMailShowing(false)
	end
	if message then
		Print(message)
	elseif s.sent > 0 then
		Print(format(L.sent, s.sent, s.mails, s.recipient))
	end
end

local function AttachBatch()
	local s = sending
	ClearCursor()
	local attached = 0
	while attached < MAX_ATTACHMENTS and s.index <= #s.queue do
		local entry = s.queue[s.index]
		s.index = s.index + 1
		local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
		if info and info.hyperlink == entry.link and not info.isLocked then
			C_Container.PickupContainerItem(entry.bag, entry.slot)
			ClickSendMailItemButton(attached + 1)
			if CursorHasItem() then
				-- the mail refused the item (e.g. bound), put it back
				ClearCursor()
			else
				attached = attached + 1
			end
		end
	end
	return attached
end

local function SendBatch()
	local s = sending
	if not s then return end
	s.waiting = nil
	local attached = AttachBatch()
	if attached == 0 then
		FinishSending()
		return
	end
	if GetSendMailPrice() > GetMoney() then
		ClearSendMail()
		FinishSending(format(L.noMoney, s.sent))
		return
	end
	s.batch = attached
	s.waiting = "mail"
	SendMail(s.recipient, s.subject, "")
end

local function ContinueAfterSend(token)
	if sending and sending.waiting == "bags" and sending.token == token then
		SendBatch()
	end
end

local function StartSending(bar_id, recipient)
	if sending then
		Print(L.busy)
		return
	end
	recipient = strtrim(recipient or "")
	if recipient == "" then return end
	if recipient == PlayerName() then
		Print(L.self)
		return
	end

	-- remember the choice even if there is nothing to send right now
	DB.bars[BarKey(bar_id)] = recipient
	DB.recents[recipient] = time()
	DB.last = recipient

	local barName = BarName(bar_id) or ("#" .. bar_id)
	local queue = GetBarSlots(bar_id)
	if #queue == 0 then
		Print(format(L.nothing, barName))
		return
	end

	ClearCursor()
	ClearSendMail()
	local forcedShowing = false
	if not (SendMailFrame and SendMailFrame:IsShown()) then
		if MailFrame and MailFrame:IsShown() and MailFrameTab_OnClick then
			pcall(MailFrameTab_OnClick, nil, 2)
		end
		if not (SendMailFrame and SendMailFrame:IsShown()) then
			forcedShowing = true
		end
		SetSendMailShowing(true)
	end

	sending = {
		recipient = recipient,
		subject = barName,
		queue = queue,
		index = 1,
		sent = 0,
		mails = 0,
		batch = 0,
		token = 0,
		forcedShowing = forcedShowing,
	}
	SendBatch()
end

local function OnMailSendSuccess()
	local s = sending
	if not s or s.waiting ~= "mail" then return end
	s.sent = s.sent + s.batch
	s.mails = s.mails + 1
	s.batch = 0
	s.waiting = "bags"
	s.token = s.token + 1
	local token = s.token
	-- continue once the bags have updated, or after a short fallback delay
	C_Timer.After(1.5, function() ContinueAfterSend(token) end)
end

local function OnBagUpdateDelayed()
	if sending and sending.waiting == "bags" then
		local token = sending.token
		C_Timer.After(0.1, function() ContinueAfterSend(token) end)
	end
end

local function OnMailFailed()
	local s = sending
	if not s or s.waiting ~= "mail" then return end
	ClearSendMail()
	FinishSending(format(L.failed, s.recipient, s.sent))
end


-- ============================================================================
-- Recipient menu
-- ============================================================================

local font = CreateFont("ArkInventorySendMailFont")
local hintFont = CreateFont("ArkInventorySendMailHintFont")
-- Use the font ArkInventory is set to for its windows, so the menu matches the bags.
local function UpdateMenuFont()
	local path
	local lsm = ArkInventory.Lib and ArkInventory.Lib.SharedMedia
	local face = ArkInventory.db and ArkInventory.db.option and ArkInventory.db.option.font and ArkInventory.db.option.font.face
	if lsm and face then
		path = lsm:Fetch(lsm.MediaType.FONT, face, true)
	end
	font:SetFont(path or STANDARD_TEXT_FONT, MENU_FONT_SIZE, "")
	if not font:GetFont() then
		font:SetFont(STANDARD_TEXT_FONT, MENU_FONT_SIZE, "")
	end
	font:SetTextColor(1, 1, 1)
	hintFont:CopyFontObject(font)
	hintFont:SetTextColor(0.45, 0.47, 0.47)
end
UpdateMenuFont()

local menu = CreateFrame("Frame", "ArkInventorySendMailMenu", UIParent, "BackdropTemplate")
menu:SetFrameStrata("FULLSCREEN_DIALOG")
menu:SetClampedToScreen(true)
menu:EnableMouse(true)
menu:EnableMouseWheel(true)
menu:SetWidth(MENU_WIDTH)
menu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
menu:SetBackdropColor(0.047, 0.071, 0.071, 0.98)
menu:SetBackdropBorderColor(0.72, 0.72, 0.72, 1)
menu:Hide()
tinsert(UISpecialFrames, "ArkInventorySendMailMenu")

menu.entries = {}
menu.offset = 0

local input = CreateFrame("EditBox", nil, menu)
input:SetPoint("TOPLEFT", 9, 0)
input:SetPoint("TOPRIGHT", -9, 0)
input:SetHeight(INPUT_HEIGHT)
input:SetAutoFocus(false)
input:SetFontObject(font)
input:SetMaxLetters(40)

local hint = input:CreateFontString(nil, "ARTWORK")
hint:SetFontObject(hintFont)
hint:SetPoint("LEFT")
hint:SetPoint("RIGHT")
hint:SetJustifyH("LEFT")
hint:SetText(L.hint)

input:SetScript("OnTextChanged", function(self)
	hint:SetShown(self:GetText() == "")
end)
input:SetScript("OnEscapePressed", function(self)
	self:ClearFocus()
	menu:Hide()
end)
input:SetScript("OnEnterPressed", function(self)
	local name = strtrim(self:GetText() or "")
	self:ClearFocus()
	if name ~= "" then
		local bar_id = menu.bar_id
		menu:Hide()
		StartSending(bar_id, name)
	end
end)

local rows = {}

local function RowOnClick(row)
	local entry = row.entry
	if not entry then return end
	if entry.kind == "category" then
		menu:ShowCategory(entry.value)
	elseif entry.kind == "back" then
		menu:ShowRoot()
	elseif entry.kind == "name" then
		local bar_id = menu.bar_id
		menu:Hide()
		StartSending(bar_id, entry.value)
	end
end

for i = 1, MAX_VISIBLE_ROWS do
	local row = CreateFrame("Button", nil, menu)
	row:SetHeight(ROW_HEIGHT)
	row:SetPoint("TOPLEFT", 1, -(INPUT_HEIGHT + (i - 1) * ROW_HEIGHT))
	row:SetPoint("TOPRIGHT", -1, -(INPUT_HEIGHT + (i - 1) * ROW_HEIGHT))

	local highlight = row:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.08)

	row.icon = row:CreateFontString(nil, "ARTWORK")
	row.icon:SetFontObject(font)

	row.text = row:CreateFontString(nil, "ARTWORK")
	row.text:SetFontObject(font)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)

	row.separator = row:CreateTexture(nil, "ARTWORK")
	row.separator:SetHeight(1)
	row.separator:SetPoint("BOTTOMLEFT", 8, 0)
	row.separator:SetPoint("BOTTOMRIGHT", -8, 0)
	row.separator:SetColorTexture(0.72, 0.72, 0.72, 0.35)

	row:SetScript("OnClick", RowOnClick)
	rows[i] = row
end

function menu:Draw()
	local entries = self.entries
	local numVisible = min(#entries, MAX_VISIBLE_ROWS)
	self.offset = max(0, min(self.offset, #entries - numVisible))
	for i, row in ipairs(rows) do
		local entry = entries[i + self.offset]
		row.entry = entry
		if entry then
			row.text:ClearAllPoints()
			row.icon:ClearAllPoints()
			row.text:SetText(entry.text)
			if entry.kind == "back" then
				row.icon:SetPoint("LEFT", 8, 0)
				row.icon:SetText(CHEVRON_LEFT)
				row.icon:Show()
				row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
				row.text:SetPoint("RIGHT", -8, 0)
			elseif entry.kind == "category" then
				row.text:SetPoint("LEFT", 8, 0)
				row.text:SetPoint("RIGHT", -28, 0)
				local width = min(row.text:GetUnboundedStringWidth(), MENU_WIDTH - 40)
				row.icon:SetPoint("LEFT", 8 + width + 6, 0)
				row.icon:SetText(CHEVRON_RIGHT)
				row.icon:Show()
			else
				row.text:SetPoint("LEFT", 8, 0)
				row.text:SetPoint("RIGHT", -8, 0)
				row.icon:Hide()
			end
			if entry.kind == "empty" then
				row.text:SetFontObject(hintFont)
			else
				row.text:SetFontObject(font)
			end
			row.separator:SetShown(entry.separator and true or false)
			row:SetEnabled(entry.kind ~= "empty")
			row:Show()
		else
			row:Hide()
		end
	end
	self:SetHeight(INPUT_HEIGHT + numVisible * ROW_HEIGHT + PADDING_BOTTOM)
end

function menu:ShowRoot()
	local entries = {}
	-- direct entries: the recipient this bar went to last, then the overall last recipient
	local direct = {}
	local barLast = DB.bars[BarKey(self.bar_id)]
	if barLast then
		tinsert(direct, barLast)
	end
	if DB.last and DB.last ~= barLast then
		tinsert(direct, DB.last)
	end
	for i, name in ipairs(direct) do
		tinsert(entries, { kind = "name", text = name, value = name, separator = (i == #direct) })
	end
	for i, category in ipairs(CATEGORIES) do
		tinsert(entries, { kind = "category", text = category.label, value = i })
	end
	self.entries = entries
	self.offset = 0
	self:Draw()
end

function menu:ShowCategory(index)
	local category = CATEGORIES[index]
	local entries = { { kind = "back", text = category.label } }
	local names = category.func()
	if #names == 0 then
		tinsert(entries, { kind = "empty", text = L.none })
	end
	for _, name in ipairs(names) do
		tinsert(entries, { kind = "name", text = name, value = name })
	end
	self.entries = entries
	self.offset = 0
	self:Draw()
end

menu:SetScript("OnMouseWheel", function(self, delta)
	self.offset = self.offset - delta
	self:Draw()
end)

menu:SetScript("OnShow", function(self)
	pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN")
end)
menu:SetScript("OnHide", function(self)
	pcall(self.UnregisterEvent, self, "GLOBAL_MOUSE_DOWN")
	input:ClearFocus()
	self.owner = nil
end)
menu:SetScript("OnEvent", function(self, event)
	if event == "GLOBAL_MOUSE_DOWN" then
		if not self:IsMouseOver() and not (self.owner and self.owner:IsMouseOver()) then
			self:Hide()
		end
	end
end)

local function ToggleMenu(button)
	if menu:IsShown() and menu.owner == button then
		menu:Hide()
		return
	end
	UpdateMenuFont()
	menu.owner = button
	menu.bar_id = button.bar_id
	input:SetText("")
	input:ClearFocus()
	menu:ClearAllPoints()
	menu:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -2)
	menu:ShowRoot()
	menu:Show()
	if IsInGuild() then
		if C_GuildInfo and C_GuildInfo.GuildRoster then
			C_GuildInfo.GuildRoster()
		elseif GuildRoster then
			GuildRoster()
		end
	end
end


-- ============================================================================
-- Bar buttons
-- ============================================================================

local function ButtonOnEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:AddLine(format(L.tipTitle, BarName(self.bar_id) or ("#" .. self.bar_id)))
	GameTooltip:AddLine(format(L.tipCount, #GetBarSlots(self.bar_id)), 1, 1, 1)
	local last = DB.bars[BarKey(self.bar_id)]
	if last then
		GameTooltip:AddLine(format(L.tipLast, last), 1, 1, 1)
	end
	GameTooltip:Show()
end

local function GetButton(frame)
	local button = buttons[frame]
	if button then return button end

	button = CreateFrame("Button", nil, frame)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetAllPoints()
	button.icon:SetTexture(MAIL_ICON)
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	button:SetScript("OnClick", ToggleMenu)
	button:SetScript("OnEnter", ButtonOnEnter)
	button:SetScript("OnLeave", GameTooltip_Hide)
	buttons[frame] = button
	return button
end

local function ShouldShowButtons()
	local loc = ArkInventory.Global and ArkInventory.Global.Location and ArkInventory.Global.Location[LOC_BAG]
	return mailOpen and loc and not loc.isOffline
end

-- post-hook of ArkInventory.Frame_Bar_Label, runs whenever a bar label is laid out
local function UpdateBarButton(frame)
	local data = frame and frame.ARK_Data
	if not data or data.loc_id ~= LOC_BAG then return end

	if not ShouldShowButtons() then
		if buttons[frame] then
			buttons[frame]:Hide()
		end
		return
	end

	local codex = ArkInventory.Codex.GetLocation(LOC_BAG)
	local pad = codex.style.bar.pad.internal or 0
	local button = GetButton(frame)
	button.bar_id = data.bar_id
	button:SetFrameLevel(frame:GetFrameLevel() + 10)
	button:ClearAllPoints()

	local header = frame.Header
	if header and header:IsShown() then
		local size = max(14, min((codex.style.bar.name.height or 12) + 2, 20))
		button:SetSize(size, size)
		-- shrink the label so it never runs under the button
		header:SetPoint("RIGHT", frame, -pad - size - 2, 0)
		button:SetPoint("LEFT", header, "RIGHT", 2, 0)
	else
		-- bar without a name (or list view): put the button in the top right corner
		button:SetSize(16, 16)
		button:SetPoint("TOPRIGHT", frame, -pad, -pad)
	end
	button:Show()
end

local function SafeUpdateBarButton(frame)
	local ok, err = pcall(UpdateBarButton, frame)
	if not ok then
		geterrorhandler()(err)
	end
end

local function RedrawBags()
	ArkInventory.Frame_Main_Generate(LOC_BAG, ArkInventory.Const.Window.Draw.Recalculate)
end

local function RestoreLabels()
	if DB.restoreStyle then
		local style = ArkInventory.ConfigInternalDesignGet(DB.restoreStyle)
		if style and style.bar and style.bar.name then
			style.bar.name.show = false
		end
		DB.restoreStyle = nil
	end
end

local function OnMailShow()
	mailOpen = true
	local codex = ArkInventory.Codex.GetLocation(LOC_BAG)
	if codex and codex.style and codex.style.bar and not codex.style.bar.name.show then
		-- show the bar labels while the mailbox is open
		codex.style.bar.name.show = true
		DB.restoreStyle = codex.style_id
	end
	RedrawBags()
end

local function OnMailClosed()
	if sending then
		FinishSending(format(L.closed, sending.sent))
	end
	if not mailOpen then return end
	mailOpen = false
	menu:Hide()
	for _, button in pairs(buttons) do
		button:Hide()
	end
	RestoreLabels()
	RedrawBags()
end


-- ============================================================================
-- Events
-- ============================================================================

eventFrame:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON_NAME then return end
		self:UnregisterEvent("ADDON_LOADED")
		ArkInventorySendMailDB = ArkInventorySendMailDB or {}
		DB = ArkInventorySendMailDB
		DB.bars = DB.bars or {}
		DB.recents = DB.recents or {}
		if not DB.last then
			-- fall back to the most recent entry of the recents list
			local newest = 0
			for name, t in pairs(DB.recents) do
				if t > newest then
					newest, DB.last = t, name
				end
			end
		end
		LOC_BAG = ArkInventory.Const.Location.Bag
		hooksecurefunc(ArkInventory, "Frame_Bar_Label", SafeUpdateBarButton)
	elseif event == "PLAYER_LOGIN" then
		-- labels may still be forced on if the last session ended at the mailbox
		RestoreLabels()
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- loading screens always leave the mailbox
		OnMailClosed()
	elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
		if arg1 == MAIL_INTERACTION then
			OnMailShow()
		end
	elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
		if arg1 == MAIL_INTERACTION then
			OnMailClosed()
		end
	elseif event == "MAIL_SHOW" then
		-- only used on clients without the interaction manager
		if not MAIL_INTERACTION then
			OnMailShow()
		end
	elseif event == "MAIL_CLOSED" then
		OnMailClosed()
	elseif event == "MAIL_SEND_SUCCESS" then
		OnMailSendSuccess()
	elseif event == "MAIL_FAILED" then
		OnMailFailed()
	elseif event == "BAG_UPDATE_DELAYED" then
		OnBagUpdateDelayed()
	end
end)

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
if MAIL_INTERACTION then
	eventFrame:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
	eventFrame:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
end
eventFrame:RegisterEvent("MAIL_SHOW")
eventFrame:RegisterEvent("MAIL_CLOSED")
eventFrame:RegisterEvent("MAIL_SEND_SUCCESS")
eventFrame:RegisterEvent("MAIL_FAILED")
eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
