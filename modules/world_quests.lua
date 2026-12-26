local _, NS = ...
local Kaldo, L, DB, Data = NS.Kaldo, NS.L, NS.DB, NS.WorldQuestsData
local M = { displayName = L.WQ_TITLE }
M.events = {
  "PLAYER_LOGIN", "ADDON_LOADED", "QUEST_LOG_UPDATE", "QUEST_POI_UPDATE", "QUEST_DATA_LOAD_RESULT",
  "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT", "PLAYER_EQUIPMENT_CHANGED",
  "PLAYER_SPECIALIZATION_CHANGED", "TRANSMOG_COLLECTION_UPDATED", "SUPER_TRACKING_CHANGED", "QUEST_WATCH_LIST_CHANGED",
}

local defaults = { enabled = false, collapsed = false, visible_only = true, shift_fullscreen_map = true }
local worldQuestPinTemplate = "WorldMap_WorldQuestPinTemplate"
local panelWidth = 328
local maxAutomaticColumnWidth = 480
local minPanelHeight = 185
local columnGap = 8
local activityLabels = {}
for _, activity in ipairs(Data.activities) do
  activityLabels[activity[1]] = activity[2]
end
local rewardFilters = {
  { "all", L.WQ_ANY_REWARD }, { "item", L.WQ_ITEMS }, { "gear", L.WQ_GEAR }, { "recipe", L.WQ_RECIPES },
  { "currency", L.WQ_CURRENCIES }, { "gold", L.WQ_GOLD }, { "reputation", L.WQ_REPUTATION },
}

local function makeText(parent, template)
  local text = parent:CreateFontString(nil, "OVERLAY", template)
  text:SetJustifyH("LEFT")
  text:SetWordWrap(false)
  return text
end

local function makeButton(parent, width, label, onClick)
  local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(width, 22)
  button:SetText(label)
  button:SetScript("OnClick", onClick)
  return button
end

local function formatTime(seconds)
  if not seconds then return "" end
  local minutes = math.max(1, math.ceil(seconds / 60))
  if minutes >= 1440 then
    return L.WQ_DAYS_HOURS:format(math.floor(minutes / 1440), math.floor(minutes / 60) % 24)
  elseif minutes >= 60 then
    return L.WQ_HOURS_MINUTES:format(math.floor(minutes / 60), minutes % 60)
  end
  return L.WQ_MINUTES:format(minutes)
end

function M:EnsureDB()
  return DB:EnsureModuleState("WorldQuests", defaults)
end

function M:GetOptions()
  return {
    { type = "label", text = L.WQ_OPTION_HELP },
    { type = "toggle", key = "visible_only", label = L.WQ_VISIBLE_ONLY },
    { type = "toggle", key = "shift_fullscreen_map", label = L.WQ_SHIFT_FULLSCREEN_MAP },
  }
end

function M:ShowActivityMenu(button)
  MenuUtil.CreateContextMenu(button, function(_, menu)
    menu:CreateTitle(L.WQ_ACTIVITY)
    menu:CreateButton(L.ALL, function()
      self.filters.activities = {}
      self:Render(true)
    end)
    for _, activity in ipairs(Data.activities) do
      local key, label = activity[1], activity[2]
      menu:CreateCheckbox(label, function() return self.filters.activities[key] == true end, function()
        self.filters.activities[key] = not self.filters.activities[key] or nil
        self:Render(true)
      end)
    end
  end)
end

function M:ShowRewardMenu(button)
  MenuUtil.CreateContextMenu(button, function(_, menu)
    menu:CreateTitle(L.WQ_REWARD)
    local function addReward(key, label)
      return menu:CreateRadio(label, function() return self.filters.reward == key end, function()
        self.filters.reward = key
        self:Render(true)
      end)
    end
    for _, filter in ipairs(rewardFilters) do addReward(filter[1], filter[2]) end
    local currencies = {}
    for id, name in pairs(self.currencies or {}) do
      currencies[#currencies + 1] = { id = id, name = name }
    end
    local selected = self.filters.reward
    if type(selected) == "number" and not self.currencies[selected] then
      local info = C_CurrencyInfo.GetCurrencyInfo(selected)
      if info then currencies[#currencies + 1] = { id = selected, name = info.name } end
    end
    table.sort(currencies, function(a, b)
      if a.name == b.name then return a.id < b.id end
      return a.name < b.name
    end)
    if #currencies > 0 then menu:CreateDivider() end
    for _, currency in ipairs(currencies) do addReward(currency.id, currency.name) end
  end)
end

function M:ShowSortMenu(button)
  MenuUtil.CreateContextMenu(button, function(_, menu)
    menu:CreateTitle(L.WQ_SORT)
    for _, option in ipairs({ { "expiry", L.WQ_EXPIRY }, { "upgrade", L.WQ_UPGRADE } }) do
      local key, label = option[1], option[2]
      menu:CreateRadio(label, function() return self.filters.sort == key end, function()
        self.filters.sort = key
        self:Render(true)
      end)
    end
  end)
end

function M:ClearPing()
  if self.pingTimer then
    self.pingTimer:Cancel()
    self.pingTimer = nil
  end
  if self.pingPin then
    self.pingPin:Stop()
    self.map:RemovePin(self.pingPin)
    self.pingPin = nil
  end
end

local function pingQuest(button)
  local quest, map = button.quest, M.map
  if not quest or M.mapID ~= map:GetMapID() then return end
  M:ClearPing()
  for pin in map:EnumeratePinsByTemplate(worldQuestPinTemplate) do
    if pin.questID == quest.id then
      EventRegistry:TriggerEvent("MapCanvas.PingQuestID", quest.id)
      return
    end
  end
  if quest.x and quest.y and quest.x >= 0 and quest.x <= 1 and quest.y >= 0 and quest.y <= 1 then
    -- Blizzard options can hide the native pin even when the quest is active.
    M.pingPin = map:AcquirePin("MapPinPingTemplate")
    M.pingPin:UseFrameLevelType("PIN_FRAME_LEVEL_QUEST_PING")
    M.pingPin:SetNumLoops(1)
    M.pingPin:PlayAt(quest.x, quest.y)
    M.pingTimer = C_Timer.NewTimer(1.5, function() M:ClearPing() end)
  end
end

local function isQuestWatched(questID)
  local watchType = C_QuestLog.GetQuestWatchType(questID)
  return watchType == Enum.QuestWatchType.Manual
    or (watchType == Enum.QuestWatchType.Automatic and C_SuperTrack.GetSuperTrackedQuestID() == questID)
end

local function clickQuest(button)
  if not IsShiftKeyDown() then
    pingQuest(button)
    return
  end
  local quest = button.quest
  if not quest or M.mapID ~= M.map:GetMapID() then return end
  if isQuestWatched(quest.id) then
    QuestUtil.UntrackWorldQuest(quest.id)
  else
    QuestUtil.TrackWorldQuest(quest.id, Enum.QuestWatchType.Manual)
  end
  M:QueueRefresh()
end

local function showRewardTooltip(button)
  local reward = button.reward
  GameTooltip:SetOwner(button, "ANCHOR_CURSOR_RIGHT")
  if reward.kind == "item" and reward.index then
    GameTooltip:SetQuestLogItem(reward.choice and "choice" or "reward", reward.index, button.quest.id, true)
  elseif reward.kind == "currency" then
    GameTooltip:SetCurrencyByID(reward.id)
  else
    GameTooltip:SetText(button.name:GetText())
  end
  GameTooltip:Show()
end

local function makeRow(parent)
  local row = CreateFrame("Frame", nil, parent)
  local header = CreateFrame("Button", nil, row)
  header:SetPoint("TOPLEFT")
  header:SetPoint("TOPRIGHT")
  header:SetHeight(38)
  header:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
  header:GetHighlightTexture():SetVertexColor(0.35, 0.65, 0.82, 0.12)
  header:SetScript("OnClick", clickQuest)
  row.header = header
  row.title = makeText(header, "GameFontHighlight")
  row.title:SetPoint("TOPLEFT", 5, -4)
  row.title:SetPoint("RIGHT", -5, 0)
  row.activity = makeText(header, "GameFontHighlightSmall")
  row.activity:SetPoint("BOTTOMLEFT", 5, 4)
  row.activity:SetTextColor(0.72, 0.80, 0.87)
  row.time = makeText(header, "GameFontHighlightSmall")
  row.time:SetPoint("BOTTOMRIGHT", -5, 4)
  row.rewards = {}
  local divider = row:CreateTexture(nil, "ARTWORK")
  divider:SetPoint("BOTTOMLEFT")
  divider:SetPoint("BOTTOMRIGHT")
  divider:SetHeight(1)
  divider:SetColorTexture(0.38, 0.49, 0.59, 0.34)
  return row
end

local function makeRewardButton(row, index)
  local button = CreateFrame("Button", nil, row)
  button:SetHeight(20)
  button:SetPoint("TOPLEFT", 5, -38 - (index - 1) * 20)
  button:SetPoint("RIGHT", -5, 0)
  button:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
  button:GetHighlightTexture():SetVertexColor(0.35, 0.65, 0.82, 0.12)
  button.icon = button:CreateTexture(nil, "ARTWORK")
  button.icon:SetSize(14, 14)
  button.icon:SetPoint("LEFT")
  button.tag = makeText(button, "GameFontHighlightSmall")
  button.tag:SetPoint("RIGHT")
  button.tag:SetTextColor(0.59, 0.93, 0.71)
  button.name = makeText(button, "GameFontHighlightSmall")
  button.name:SetPoint("LEFT", button.icon, "RIGHT", 5, 0)
  button.name:SetPoint("RIGHT", button.tag, "LEFT", -5, 0)
  return button
end

local function renderReward(button, reward, quest)
  local text = reward.name
  if reward.amount and (reward.amount > 1 or reward.kind ~= "item") then
    text = ("%s ×%d"):format(text, reward.amount)
  end
  if reward.choice then text = L.WQ_CHOICE:format(text) end
  local tag = reward.emptySlot and L.WQ_EMPTY_SLOT or (reward.gain and L.WQ_GAIN:format(reward.gain))
  if reward.appearance then
    tag = tag and (tag .. " · " .. L.WQ_APPEARANCE_SHORT) or L.WQ_APPEARANCE_SHORT
  end
  if not tag and reward.level then tag = L.WQ_LEVEL:format(reward.level) end
  button.tag:SetText(tag or "")
  button.tag:SetWidth(tag and (button.tag:GetStringWidth() + 1) or 1)
  button.name:SetText(text)
  button.icon:SetTexture(reward.texture)
  button.reward, button.quest = reward, quest
  button:SetScript("OnClick", pingQuest)
  button:SetScript("OnEnter", showRewardTooltip)
  button:SetScript("OnLeave", GameTooltip_Hide)
  button:Show()
  if GameTooltip:IsOwned(button) then showRewardTooltip(button) end
end

local function renderRow(row, quest)
  row.header.quest = quest
  row.title:SetText(quest.title)
  local activity = activityLabels[quest.activity] or L.WQ_LOADING
  row.activity:SetText(isQuestWatched(quest.id) and L.WQ_WATCHED_ACTIVITY:format(activity) or activity)
  row.time:SetText(formatTime(quest.time))
  if quest.time and quest.time < 3600 then
    row.time:SetTextColor(1, 0.70, 0.38)
  else
    row.time:SetTextColor(0.76, 0.83, 0.89)
  end
  local count = #quest.rewards
  for index, reward in ipairs(quest.rewards) do
    local button = row.rewards[index] or makeRewardButton(row, index)
    row.rewards[index] = button
    renderReward(button, reward, quest)
  end
  if quest.rewardPending or quest.upgradePending or quest.appearancePending then
    count = count + 1
    local button = row.rewards[count] or makeRewardButton(row, count)
    row.rewards[count] = button
    if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
    button.icon:SetTexture(nil)
    button.tag:SetText("")
    button.tag:SetWidth(1)
    button.name:SetText(L.WQ_LOADING_REWARD)
    button:SetScript("OnClick", nil)
    button:SetScript("OnEnter", nil)
    button:SetScript("OnLeave", nil)
    button:Show()
  end
  for index = count + 1, #row.rewards do
    if GameTooltip:IsOwned(row.rewards[index]) then GameTooltip:Hide() end
    row.rewards[index]:Hide()
  end
  row:SetHeight(44 + count * 20)
  row:Show()
end

function M:Render(resetScroll)
  if not self.panel or not self.panel:IsVisible() then return end
  local panel = self.panel
  local rows, waiting = Data.Filter(self.quests or {}, self.filters)
  local active = 0
  for _ in pairs(self.filters.activities) do active = active + 1 end
  panel.activity:SetText(active > 0 and L.WQ_ACTIVITY_COUNT:format(active) or L.WQ_ACTIVITY)
  local reward = self.filters.reward
  panel.reward:SetText(reward == "all" and L.WQ_REWARD or L.WQ_REWARD_FILTERED)
  panel.sort:SetText(self.filters.sort == "upgrade" and L.WQ_SORT_UPGRADE or L.WQ_SORT)
  panel.upgrade:SetChecked(self.filters.upgrade)
  panel.appearance:SetChecked(self.filters.appearance)

  local total = self.quests and #self.quests or 0
  panel.summary:SetText(L.WQ_RESULTS:format(#rows, total))
  if #rows == 0 then
    local emptyMessage = self:EnsureDB().visible_only and L.WQ_NO_VISIBLE_QUESTS or L.WQ_NO_QUESTS
    local message = waiting and L.WQ_LOADING_REWARD or (total == 0 and emptyMessage or L.WQ_NO_MATCH)
    panel.empty:SetText(message)
    panel.empty:Show()
  else
    panel.empty:Hide()
  end

  local offset = 0
  for index, quest in ipairs(rows) do
    local row = panel.rows[index] or makeRow(panel.content)
    panel.rows[index] = row
    row:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -offset)
    row:SetPoint("TOPRIGHT", panel.content, "TOPRIGHT", 0, -offset)
    renderRow(row, quest)
    offset = offset + row:GetHeight()
  end
  for index = #rows + 1, #panel.rows do
    for _, button in ipairs(panel.rows[index].rewards) do
      if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
    end
    panel.rows[index]:Hide()
  end
  panel.content:SetHeight(math.max(1, offset))
  panel.scroll:UpdateScrollChildRect()
  panel.scroll:SetVerticalScroll(resetScroll and 0 or math.min(panel.scroll:GetVerticalScroll(), panel.scroll:GetVerticalScrollRange()))
end

function M:Refresh()
  local mapID = self.map:GetMapID()
  local mapChanged = mapID ~= self.mapID
  if mapChanged then
    self:ClearPing()
    self.mapID = mapID
    self.requestedQuests, self.requestedItems = {}, {}
  end
  local mapInfo = mapID and C_Map.GetMapInfo(mapID)
  self.panel.zone:SetText(mapInfo and mapInfo.name or "")
  if mapID then
    local visibleIDs
    if self:EnsureDB().visible_only then
      visibleIDs = {}
      for pin in self.map:EnumeratePinsByTemplate(worldQuestPinTemplate) do
        if pin.questID and pin:IsVisible() then visibleIDs[pin.questID] = true end
      end
    end
    self.quests, self.currencies, self.pendingItems = Data.Collect(mapID, self.requestedQuests, self.requestedItems, visibleIDs)
  else
    self.quests, self.currencies, self.pendingItems = {}, {}, {}
  end
  self:Render(mapChanged)
end

function M:QueueRefresh()
  if self.queued or not (self.panel and self.panel:IsVisible()) then return end
  self.queued = true
  C_Timer.After(0.1, function()
    self.queued = false
    if self.panel:IsVisible() then self:Refresh() end
  end)
end

function M:StopPanelInteraction()
  local panel = self.panel
  local interaction = panel.interaction
  if not interaction then return end
  panel.interaction = nil
  panel:StopMovingOrSizing()
  local db = self:EnsureDB()
  if interaction == "size" then
    if panel.docked then
      db.fullscreen_column_width = panel:GetWidth()
    else
      db.panel_width, db.panel_height = panel:GetWidth(), panel:GetHeight()
    end
  end
  if not panel.freePosition then return end
  local left, top = panel:GetLeft(), panel:GetTop()
  if not left or not top then return end
  local scale = panel:GetEffectiveScale() / UIParent:GetEffectiveScale()
  db.fullscreen_position = {
    x = (left * scale - UIParent:GetLeft()) / UIParent:GetWidth(),
    y = (top * scale - UIParent:GetTop()) / UIParent:GetHeight(),
  }
end

function M:LayoutMapColumn(wanted, width, panelScale)
  local map, anchor = self.map, self.mapAnchor
  if not wanted and not anchor then return end
  local point, relativeTo, relativePoint, x, y = map:GetPoint()
  x, y = x or 0, y or 0
  -- The map manager can replace our anchor when it restores or maximizes the map.
  if anchor and (map:GetNumPoints() ~= 1 or point ~= anchor.point or relativeTo ~= anchor.relativeTo
    or relativePoint ~= anchor.relativePoint or x ~= anchor.x + anchor.offset or y ~= anchor.y) then
    self.mapAnchor, anchor = nil, nil
  end

  local limit, columnWidth, offset
  local left = wanted and map:GetLeft()
  if left and point and map:GetNumPoints() == 1 then
    local mapScale = map:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local screenWidth = UIParent:GetWidth()
    local mapWidth = map:GetWidth() * mapScale
    limit = (screenWidth - mapWidth - 3 * columnGap) * panelScale
    if limit >= panelWidth then
      columnWidth = math.min(width, limit)
      left = left * mapScale - UIParent:GetLeft() - (anchor and anchor.offset * mapScale or 0)
      local target = math.min(math.max(left, columnWidth / panelScale + 2 * columnGap), screenWidth - mapWidth - columnGap)
      offset = (target - left) / mapScale
    end
  end
  offset = offset or 0
  if offset ~= (anchor and anchor.offset or 0) then
    if InCombatLockdown() and map:IsProtected() then
      if not self.layoutEvents then
        self.layoutEvents = CreateFrame("Frame")
        self.layoutEvents:SetScript("OnEvent", function(frame)
          frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
          self:UpdateLayout()
        end)
      end
      self.layoutEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
      return
    end
    anchor = anchor or { point = point, relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y }
    map:ClearAllPoints()
    map:SetPoint(anchor.point, anchor.relativeTo, anchor.relativePoint, anchor.x + offset, anchor.y)
    anchor.offset = offset
    self.mapAnchor = offset ~= 0 and anchor or nil
  end
  return columnWidth, limit
end

function M:UpdateLayout()
  local panel, map = self.panel, self.map
  local maximized = map:IsMaximized()
  local db = self:EnsureDB()
  local wantsColumn = maximized and panel:IsShown() and db.shift_fullscreen_map
  if panel.interaction then
    if maximized == panel.maximized and wantsColumn == panel.wantsColumn then return end
    self:StopPanelInteraction()
  end
  panel.maximized, panel.wantsColumn = maximized, wantsColumn
  panel:ClearAllPoints()
  self.toggle:ClearAllPoints()
  local scale = UIParent:GetEffectiveScale() / panel:GetEffectiveScale()
  local maxWidth = math.max(panelWidth, UIParent:GetWidth() * scale - 16)
  local maxHeight = math.max(minPanelHeight, UIParent:GetHeight() * scale - 16)
  local width = math.max(panelWidth, math.min(db.panel_width or panelWidth, maxWidth))
  local height = math.max(minPanelHeight, math.min(db.panel_height or math.min(580, map:GetHeight() - 76), maxHeight))
  local columnWidth, columnLimit = self:LayoutMapColumn(wantsColumn, db.fullscreen_column_width or maxAutomaticColumnWidth, scale)
  panel.docked = columnWidth ~= nil
  panel.freePosition = maximized and not panel.docked
  panel:SetMovable(panel.freePosition)
  panel.dragHandle:EnableMouse(panel.freePosition)
  local position = db.fullscreen_position
  if panel.docked then
    height = math.max(minPanelHeight, (UIParent:GetHeight() - 2 * columnGap) * scale)
    panel:SetResizeBounds(panelWidth, height, columnLimit, height)
    panel:SetSize(columnWidth, height)
    panel:SetPoint("TOPLEFT", UIParent, "TOPLEFT", columnGap * scale, -columnGap * scale)
  else
    panel:SetResizeBounds(panelWidth, minPanelHeight, maxWidth, maxHeight)
    panel:SetSize(width, height)
  end
  if panel.freePosition and type(position) == "table" and type(position.x) == "number" and type(position.y) == "number" then
    panel:SetPoint("TOPLEFT", UIParent, "TOPLEFT",
      position.x * UIParent:GetWidth() * scale, position.y * UIParent:GetHeight() * scale)
  elseif not panel.docked then
    local right = map:GetRight()
    local mapRight = right and (right * map:GetEffectiveScale() / UIParent:GetEffectiveScale())
    local panelOnScreen = width / scale
    local screenRight = UIParent:GetRight()
    if mapRight and screenRight and mapRight + panelOnScreen + 12 <= screenRight then
      panel:SetPoint("TOPLEFT", map, "TOPRIGHT", 8, -32)
    else
      panel:SetPoint("TOPRIGHT", map, "TOPRIGHT", -18, -62)
    end
  end
  if panel:IsShown() then
    self.toggle:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -9, -8)
  else
    self.toggle:SetPoint("TOPRIGHT", map, "TOPRIGHT", -18, -35)
  end
end

function M:UpdateVisibility()
  if not self.panel then return end
  local db = self:EnsureDB()
  local show = db.enabled and self.map:IsShown()
  self.toggle:SetShown(show)
  self.panel:SetShown(show and not db.collapsed)
  self.toggle:SetText(db.collapsed and L.WQ_TITLE or L.WQ_COLLAPSE)
  self:UpdateLayout()
end

function M:CreatePanel(map)
  local panel = CreateFrame("Frame", nil, map, "BackdropTemplate")
  panel:SetSize(panelWidth, minPanelHeight)
  panel:SetFrameStrata("FULLSCREEN_DIALOG")
  panel:SetFrameLevel(map:GetFrameLevel() + 12)
  panel:EnableMouse(true)
  panel:SetClampedToScreen(true)
  panel:SetResizable(true)
  panel:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1,
  })
  panel:SetBackdropColor(0.065, 0.095, 0.125, 0.99)
  panel:SetBackdropBorderColor(0.31, 0.43, 0.53, 1)
  panel:Hide()
  self.panel = panel
  self.filters = { activities = {}, reward = "all", sort = "expiry" }

  local title = makeText(panel, "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -12)
  title:SetText(L.WQ_TITLE)
  local dragHandle = CreateFrame("Frame", nil, panel)
  dragHandle:SetPoint("TOPLEFT", 4, -4)
  dragHandle:SetPoint("TOPRIGHT", -118, -4)
  dragHandle:SetHeight(26)
  dragHandle:RegisterForDrag("LeftButton")
  dragHandle:SetScript("OnDragStart", function()
    if panel.freePosition and not panel.interaction then
      panel:StartMoving()
      panel.interaction = "move"
    end
  end)
  dragHandle:SetScript("OnDragStop", function() self:StopPanelInteraction() end)
  dragHandle:SetScript("OnEnter", function(handle)
    GameTooltip:SetOwner(handle, "ANCHOR_TOP")
    GameTooltip:SetText(L.WQ_MOVE_PANEL)
    GameTooltip:Show()
  end)
  dragHandle:SetScript("OnLeave", GameTooltip_Hide)
  panel.dragHandle = dragHandle
  panel.zone = makeText(panel, "GameFontHighlightSmall")
  panel.zone:SetPoint("TOPLEFT", 12, -35)
  panel.zone:SetPoint("RIGHT", -104, 0)
  panel.summary = makeText(panel, "GameFontHighlightSmall")
  panel.summary:SetPoint("TOPRIGHT", -12, -35)

  panel.activity = makeButton(panel, 92, L.WQ_ACTIVITY, function(button) self:ShowActivityMenu(button) end)
  panel.activity:SetPoint("TOPLEFT", 10, -53)
  panel.reward = makeButton(panel, 120, L.WQ_REWARD, function(button) self:ShowRewardMenu(button) end)
  panel.reward:SetPoint("LEFT", panel.activity, "RIGHT", 5, 0)
  panel.sort = makeButton(panel, 84, L.WQ_SORT, function(button) self:ShowSortMenu(button) end)
  panel.sort:SetPoint("LEFT", panel.reward, "RIGHT", 5, 0)

  panel.upgrade = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  panel.upgrade:SetPoint("TOPLEFT", 9, -79)
  panel.upgrade.Text:SetText(L.WQ_UPGRADE)
  panel.upgrade:SetHitRectInsets(0, -panel.upgrade.Text:GetStringWidth(), 0, 0)
  panel.upgrade:SetScript("OnClick", function(button)
    self.filters.upgrade = button:GetChecked()
    self:Render(true)
  end)
  panel.appearance = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  panel.appearance:SetPoint("TOPLEFT", 145, -79)
  panel.appearance.Text:SetText(L.WQ_APPEARANCE)
  panel.appearance:SetHitRectInsets(0, -panel.appearance.Text:GetStringWidth(), 0, 0)
  panel.appearance:SetScript("OnClick", function(button)
    self.filters.appearance = button:GetChecked()
    self:Render(true)
  end)

  local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -113)
  scroll:SetPoint("BOTTOMRIGHT", -28, 20)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(panelWidth - 38, 1)
  scroll:SetScrollChild(content)
  scroll:SetScript("OnSizeChanged", function(frame, width)
    content:SetWidth(width)
    frame:UpdateScrollChildRect()
    frame:SetVerticalScroll(math.min(frame:GetVerticalScroll(), frame:GetVerticalScrollRange()))
  end)
  panel.scroll, panel.content, panel.rows = scroll, content, {}
  panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  panel.empty:SetPoint("TOPLEFT", 14, -125)
  panel.empty:SetPoint("RIGHT", -14, 0)
  panel.empty:SetJustifyH("CENTER")
  panel.empty:Hide()

  local resizeHandle = CreateFrame("Button", nil, panel, "PanelResizeButtonTemplate")
  resizeHandle:SetPoint("BOTTOMRIGHT", -2, 2)
  resizeHandle:SetScript("OnMouseDown", function(_, button)
    if button == "LeftButton" and not panel.interaction then
      panel:StartSizing(panel.docked and "RIGHT" or "BOTTOMRIGHT", true)
      panel.interaction = "size"
    end
  end)
  resizeHandle:SetScript("OnMouseUp", function(_, button)
    if button == "LeftButton" and panel.interaction == "size" then
      self:StopPanelInteraction()
      self:UpdateLayout()
    end
  end)

  self.toggle = makeButton(map, 102, L.WQ_TITLE, function()
    local db = self:EnsureDB()
    db.collapsed = not db.collapsed
    self:UpdateVisibility()
  end)
  self.toggle:SetFrameStrata(panel:GetFrameStrata())
  self.toggle:SetFrameLevel(panel:GetFrameLevel() + 8)
  self.toggle:Hide()

  panel:SetScript("OnShow", function()
    self.requestedQuests, self.requestedItems = {}, {}
    self:Refresh()
    self.ticker = C_Timer.NewTicker(30, function() self:QueueRefresh() end)
  end)
  panel:SetScript("OnHide", function()
    self:StopPanelInteraction()
    self:ClearPing()
    if self.ticker then self.ticker:Cancel(); self.ticker = nil end
    local owner = GameTooltip:GetOwner()
    if owner and owner.reward and owner:GetParent():GetParent() == panel.content then GameTooltip:Hide() end
  end)
end

function M:OnOptionChanged(key)
  local map = WorldMapFrame
  if self:EnsureDB().enabled and map and not self.panel then
    self.map = map
    self:CreatePanel(map)
    map:HookScript("OnShow", function()
      self:UpdateVisibility()
      if self.panel:IsShown() and self:EnsureDB().shift_fullscreen_map then
        -- Blizzard can finish anchoring the maximized map after its OnShow.
        C_Timer.After(0, function()
          if self.panel:IsVisible() and map:IsMaximized() then self:UpdateLayout() end
        end)
      end
    end)
    map:HookScript("OnHide", function() self:UpdateVisibility() end)
    hooksecurefunc(map, "OnFrameSizeChanged", function()
      if self.toggle:IsVisible() then self:UpdateLayout() end
    end)
    hooksecurefunc(map, "OnMapChanged", function()
      self:ClearPing()
      if self.toggle:IsVisible() then self:UpdateLayout() end
      self:QueueRefresh()
    end)
    hooksecurefunc(map, "RefreshAllDataProviders", function()
      if self.panel:IsVisible() and self:EnsureDB().visible_only then self:QueueRefresh() end
    end)
  end
  self:UpdateVisibility()
  if key == "visible_only" then self:QueueRefresh() end
end

function M:OnEvent(event, id)
  if event == "PLAYER_LOGIN" or (event == "ADDON_LOADED" and id == "Blizzard_WorldMap") then
    self:OnOptionChanged()
  elseif event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
    if self.pendingItems and self.pendingItems[id] then self:QueueRefresh() end
  elseif event ~= "ADDON_LOADED" then
    self:QueueRefresh()
  end
end

Kaldo:RegisterModule("WorldQuests", M)
