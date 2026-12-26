-- Run from the repository root with Lua 5.1 or newer.
local module
local NS = { Kaldo = { RegisterModule = function(_, name, value)
  assert(name == "WorldQuests")
  module = value
end } }
GetLocale = function() return "frFR" end
for _, path in ipairs({ "locales.lua", "db.lua", "modules/world_quests_data.lua", "modules/world_quests.lua" }) do
  assert(loadfile(path))("kaldo_tweaks", NS)
end
local L, Data = NS.L, NS.WorldQuestsData
assert(module.displayName == "Expéditions" and not module:EnsureDB().enabled)

Enum = {
  ItemClass = { Recipe = 9, Reagent = 5, Armor = 4 },
  QuestWatchType = { Manual = 0, Automatic = 1 },
  QuestTagType = { Normal = 2, PvP = 3, WorldBoss = 18, PetBattle = 4 },
  WorldQuestQuality = { Epic = 3 },
}
local titles = { "Hidden Hoard", "Raid the Gates", "Clash", "Old Battle", "Bonus objective", "Expired", "Unique Band" }
local tags = {
  [2] = { worldQuestType = 2, isElite = true, quality = 3 },
  [3] = { worldQuestType = 3 },
}
local questsByMap = {
  [10] = { {questID = 1, x = 0.4, y = 0.5}, {questID = 2}, {questID = 2},
    {questID = 4}, {questID = 5}, {questID = 6}, {questID = 7} },
  [20] = { {questID = 3} },
}
local requests, itemRequests, detailRequests = 0, 0, 0
local ready, itemReady, appearanceLearned, unknownActivity = false, false, false, false
local watched, shift = {}, false
IsShiftKeyDown = function() return shift end
QuestUtil = {
  TrackWorldQuest = function(id, watchType) watched[id] = watchType end,
  UntrackWorldQuest = function(id) watched[id] = nil end,
}
C_SuperTrack = { GetSuperTrackedQuestID = function() return 0 end }
C_TaskQuest = {
  GetQuestsOnMap = function(map) return questsByMap[map] end,
  GetQuestInfoByQuestID = function(id) return titles[id] end,
  GetQuestTimeLeftSeconds = function(id) return ({ 1400, 7000, 500, 60, 120, 0, 1800 })[id] end,
  RequestPreloadRewardData = function(id) assert(id == 2); requests = requests + 1 end,
}
C_QuestLog = {
  GetQuestWatchType = function(id) return watched[id] end,
  IsWorldQuest = function(id) return id ~= 5 end,
  IsQuestFlaggedCompleted = function(id) return id == 4 end,
  GetQuestTagInfo = function(id)
    if id ~= 3 or not unknownActivity then return tags[id] or { worldQuestType = 2 } end
  end,
  RequestLoadQuestByID = function(id) assert(id == 3); detailRequests = detailRequests + 1 end,
  GetQuestRewardCurrencies = function(id)
    return id == 1 and { { currencyID = 90, name = "Crests", totalRewardAmount = 8 } } or {}
  end,
  GetQuestLogMajorFactionReputationRewards = function(id)
    return id == 1 and { { factionID = 54, rewardAmount = 25 } } or {}
  end,
}
C_Reputation = { GetFactionDataByID = function() return { name = "Faction" } end }
C_CurrencyInfo = { GetCurrencyInfo = function() return { name = "Crests" } end }
C_Map = { GetMapInfo = function(map) return { name = "Zone " .. map } end }
HaveQuestRewardData = function(id) return id ~= 2 or ready end
GetNumQuestLogRewards = function() return 1 end
GetNumQuestLogChoices = function(id) return id == 2 and 2 or 0 end
GetQuestLogRewardMoney = function(id) return id == 3 and 20000 or 0 end
GetMoneyString = tostring
GetQuestLogItemLink = function(kind, index, id)
  if id == 1 then return "ring" end
  if id == 3 then return "reagent" end
  if id == 7 then return "unique" end
  if kind == "choice" then return index == 2 and "recipe" or "choice" end
  return itemReady and "cloak" or nil
end
GetQuestLogRewardInfo = function(index, id)
  if id == 1 then return "Ring", 1, 1, 3, true, 101, 260 end
  if id == 3 then return "Crafting reagent", 3, 2, 1, true, 105 end
  if id == 7 then return "Unique", 5, 1, 3, true, 114, 295 end
  return itemReady and "Cloak" or nil, 2, 1, 3, true, 102, 300
end
GetQuestLogChoiceInfo = function(index)
  if index == 2 then return "Pattern", 7, 1, 3, false, 104 end
  return "Choice", 4, 1, 3, false, 103, 330
end

local links = { [11] = "unique", [12] = "weakRing", [15] = "oldCloak" }
local ids = { [11] = 114, [12] = 112, [15] = 115 }
local levels = { [11] = 300, [12] = 245, [15] = 270 }
GetInventoryItemLink = function(_, slot) return links[slot] end
GetInventoryItemID = function(_, slot) return ids[slot] end
ItemLocation = {
  CreateFromEquipmentSlot = function(_, slot) return { slot = slot, IsValid = function() return true end } end,
}
C_Item = {
  GetItemInfoInstant = function(item)
    if item == "recipe" then return 104, nil, nil, "", nil, Enum.ItemClass.Recipe end
    if item == "reagent" then return 105, nil, nil, "", nil, Enum.ItemClass.Reagent end
    local equip = {
      ring = "INVTYPE_FINGER", unique = "INVTYPE_FINGER", weakRing = "INVTYPE_FINGER",
      cloak = "INVTYPE_CLOAK", oldCloak = "INVTYPE_CLOAK", choice = "INVTYPE_HEAD",
    }
    return nil, nil, nil, equip[item], nil, equip[item] and Enum.ItemClass.Armor
  end,
  GetCurrentItemLevel = function(location) return levels[location.slot] end,
  GetDetailedItemLevelInfo = function() return nil end,
  GetItemUniquenessByID = function(id) return id == 114 end,
  IsItemDataCachedByID = function(id) return id ~= 102 or itemReady end,
  RequestLoadItemDataByID = function(id) assert(id == 102); itemRequests = itemRequests + 1 end,
}
C_TransmogCollection = {
  GetItemInfo = function(link) if link == "cloak" then return 51, 101 end end,
  GetAppearanceInfoBySource = function() return { appearanceIsCollected = appearanceLearned, sourceIsCollected = false } end,
  PlayerCanCollectSource = function() return true, true end,
}

local requestQuests, requestItems = {}, {}
local filters = { activities = {}, reward = "all", sort = "expiry" }
local quests, currencies = Data.Collect(10, requestQuests, requestItems)
assert(#quests == 3 and currencies[90] == "Crests" and requests == 1)
assert(quests[1].gain == 15 and quests[1].rewards[2].amount == 8 and quests[1].rewards[3].amount == 25)
assert(quests[2].activity == "WorldBoss" and quests[2].rewardPending)
assert(quests[3].gain == 0, "A unique-equipped ring cannot replace the other ring")
Data.Collect(10, requestQuests, requestItems)
assert(requests == 1, "Do not repeat the same preload request")
filters.activities, filters.appearance = { WorldBoss = true }, true
local rows, waiting = Data.Filter(quests, filters)
assert(#rows == 0 and waiting, "An unresolved reward is not a negative result")
ready = true
local pending
quests, currencies, pending = Data.Collect(10, requestQuests, requestItems)
assert(pending[102] and itemRequests == 1)
Data.Collect(10, requestQuests, requestItems)
assert(itemRequests == 1)
itemReady = true
quests = Data.Collect(10, requestQuests, requestItems)
rows, waiting = Data.Filter(quests, filters)
assert(#rows == 1 and rows[1].id == 2 and not waiting)
assert(rows[1].gain == 30 and rows[1].rewards[2].choice and not rows[1].rewards[2].gain)
appearanceLearned = true
rows, waiting = Data.Filter(Data.Collect(10, {}, {}), filters)
assert(#rows == 0 and not waiting, "An appearance collected from another source is already known")
appearanceLearned = false
filters.activities, filters.appearance, filters.sort = {}, false, "upgrade"
rows = Data.Filter(quests, filters)
assert(rows[1].id == 2 and rows[2].id == 1)
filters.reward = 90
rows = Data.Filter(quests, filters)
assert(#rows == 1 and rows[1].id == 1)
filters.reward = "recipe"
rows = Data.Filter(quests, filters)
assert(#rows == 1 and rows[1].id == 2 and rows[1].rewards[3].recipe)
assert(#Data.Filter(Data.Collect(20, {}, {}), filters) == 0, "Materials are not recipes")
unknownActivity = true
filters.activities, filters.reward = { PvP = true }, "all"
rows, waiting = Data.Filter(Data.Collect(20, requestQuests, requestItems), filters)
assert(#rows == 0 and waiting and detailRequests == 1)
Data.Collect(20, requestQuests, requestItems)
assert(detailRequests == 1)
unknownActivity = false
rows = Data.Filter(Data.Collect(20, requestQuests, requestItems), filters)
assert(#rows == 1 and rows[1].activity == "PvP")

-- Drive the module through the map hooks and the actual panel controls.
local frameMethods = {}
for _, name in ipairs({ "ClearAllPoints", "EnableMouse", "SetClampedToScreen", "SetBackdrop",
  "SetBackdropColor", "SetBackdropBorderColor", "SetJustifyH", "SetWordWrap", "SetTextColor",
  "SetColorTexture", "SetTexture", "SetVertexColor", "SetScrollChild", "UpdateScrollChildRect",
  "SetHitRectInsets", "RegisterForDrag" }) do
  frameMethods[name] = function() end
end
function frameMethods:SetPoint(point, relativeTo, relativePoint, x, y)
  self.point, self.relativeTo, self.relativePoint, self.x, self.y = point, relativeTo, relativePoint, x, y
end
function frameMethods:GetLeft() return self.left end
function frameMethods:GetTop() return self.top end
function frameMethods:SetMovable(movable) self.movable = movable end
function frameMethods:StartMoving() assert(self.movable); self.moving = true end
function frameMethods:SetResizable(resizable) self.resizable = resizable end
function frameMethods:SetResizeBounds(...) self.resizeBounds = { ... } end
function frameMethods:StartSizing(edge)
  assert(self.resizable and (edge == "BOTTOMRIGHT" or edge == "RIGHT"))
  self.sizingEdge = edge
  self.sizing = true
end
function frameMethods:StopMovingOrSizing() self.moving, self.sizing = false, false end
function frameMethods:GetWidth() return self.width end
function frameMethods:GetHeight() return self.height end
function frameMethods:GetRight() return self.right end
function frameMethods:GetEffectiveScale() return 1 end
function frameMethods:SetSize(width, height) self.width, self.height = width, height end
function frameMethods:SetWidth(width) self.width = width end
function frameMethods:SetHeight(height) self.height = height end
function frameMethods:SetFrameLevel(level) self.level = level end
function frameMethods:GetFrameLevel() return self.level or 1 end
function frameMethods:SetFrameStrata(strata) self.strata = strata end
function frameMethods:GetFrameStrata() return self.strata end
function frameMethods:SetVerticalScroll(offset) self.offset = offset end
function frameMethods:GetVerticalScroll() return self.offset or 0 end
function frameMethods:GetVerticalScrollRange() return 100 end
function frameMethods:SetText(text) self.text = text end
function frameMethods:GetText() return self.text end
function frameMethods:GetStringWidth() return #(self.text or "") * 5 end
function frameMethods:SetChecked(checked) self.checked = checked end
function frameMethods:GetChecked() return self.checked end
function frameMethods:GetParent() return self.parent end
function frameMethods:SetHighlightTexture() self.highlight = self:CreateTexture() end
function frameMethods:GetHighlightTexture() return self.highlight end
function frameMethods:SetScript(event, run) self.scripts[event] = run end
function frameMethods:HookScript(event, run) self.scripts[event] = run end
function frameMethods:RegisterEvent(event) self.registeredEvent = event end
function frameMethods:UnregisterEvent(event)
  assert(self.registeredEvent == event)
  self.registeredEvent = nil
end
function frameMethods:IsShown() return self.shown end
function frameMethods:IsVisible()
  return self.shown and (not self.parent or self.parent:IsVisible())
end
function frameMethods:SetShown(shown)
  if self.shown == not not shown then return end
  self.shown = not not shown
  local script = self.scripts[shown and "OnShow" or "OnHide"]
  if script then script(self) end
end
function frameMethods:Show() self:SetShown(true) end
function frameMethods:Hide() self:SetShown(false) end
local resizeHandle
function CreateFrame(kind, name, parent, template)
  local frame = setmetatable({ shown = true, parent = parent, scripts = {} }, { __index = frameMethods })
  if template == "UICheckButtonTemplate" then frame.Text = frame:CreateFontString() end
  if template == "PanelResizeButtonTemplate" then resizeHandle = frame end
  return frame
end
function frameMethods:CreateFontString() return CreateFrame("FontString", nil, self) end
function frameMethods:CreateTexture() return CreateFrame("Texture", nil, self) end
local timers = {}
local function makeTimer(callback) return { run = callback, Cancel = function(timer) timer.cancelled = true end } end
C_Timer = {
  After = function(_, callback) timers[#timers + 1] = callback end,
  NewTicker = function(_, callback) return makeTimer(callback) end,
  NewTimer = function(_, callback) return makeTimer(callback) end,
}
local function runRefresh()
  assert(#timers == 1)
  table.remove(timers, 1)()
end

UIParent = CreateFrame("Frame")
UIParent:SetSize(1500, 900)
UIParent.left, UIParent.right, UIParent.top = 0, 1500, 900
WorldMapFrame = CreateFrame("Frame", nil, UIParent)
WorldMapFrame.right, WorldMapFrame.height, WorldMapFrame.mapID = 900, 600, 10
function WorldMapFrame:GetPoint() return self.point, self.relativeTo, self.relativePoint, self.x, self.y end
function WorldMapFrame:GetNumPoints() return 1 end
function WorldMapFrame:GetLeft() return (UIParent:GetWidth() - self:GetWidth()) / 2 + self.x end
local inCombat = false
InCombatLockdown = function() return inCombat end
function WorldMapFrame:IsProtected() return true end
function WorldMapFrame:GetMapID() return self.mapID end
function WorldMapFrame:OnMapChanged() end
function WorldMapFrame:IsMaximized() return self.maximized == true end
function WorldMapFrame:OnFrameSizeChanged() end
function WorldMapFrame:RefreshAllDataProviders() end
local function makePin(questID, visible)
  return { questID = questID, visible = visible, IsVisible = function(self) return self.visible end }
end
local nativePins = { makePin(2, true), makePin(7, false) }
function WorldMapFrame:EnumeratePinsByTemplate(template)
  assert(template == "WorldMap_WorldQuestPinTemplate")
  local index = 0
  return function() index = index + 1; return nativePins[index] end
end
function WorldMapFrame:AcquirePin(template)
  assert(template == "MapPinPingTemplate")
  return { UseFrameLevelType = function() end, SetNumLoops = function() end,
    PlayAt = function(pin, x, y) pin.x, pin.y = x, y end,
    Stop = function(pin) pin.stopped = true end }
end
function WorldMapFrame:RemovePin(pin) assert(pin.stopped); self.removedPin = pin end
hooksecurefunc = function(frame, key, hook)
  local original = frame[key]
  frame[key] = function(...) original(...); hook(...) end
end
EventRegistry = {
  TriggerEvent = function(self, event, id) assert(event == "MapCanvas.PingQuestID"); self.ping = id end,
}
GameTooltip = {
  IsOwned = function(self, owner) return self.owner == owner end,
  GetOwner = function(self) return self.owner end,
  SetOwner = function(self, owner) self.owner = owner end,
  SetQuestLogItem = function(self, kind, index, id) self.item = { kind, index, id } end,
  Show = function() end,
  Hide = function(self) self.owner = nil end,
}
GameTooltip_Hide = function() GameTooltip:Hide() end
local menuEntries
MenuUtil = {
  CreateContextMenu = function(button, populate)
    menuEntries = {}
    local function add(_, label, isSelected, select) menuEntries[label] = select or isSelected end
    populate(button, { CreateTitle = function() end, CreateDivider = function() end, CreateButton = add,
      CreateCheckbox = add, CreateRadio = add })
  end,
}
local function click(control) control.scripts.OnClick(control) end

module:OnOptionChanged()
assert(not module.panel)
module:EnsureDB().enabled = true
module:OnOptionChanged()
local panel = module.panel
assert(panel:IsVisible() and panel.point == "TOPLEFT" and panel.zone:GetText() == "Zone 10")
assert(panel.strata == "FULLSCREEN_DIALOG" and module.toggle.strata == panel.strata)
local option = module:GetOptions()[2]
assert(option.type == "toggle" and option.key == "visible_only" and module:EnsureDB()[option.key])
assert(panel.summary:GetText() == "1 / 1" and panel.rows[1].header.quest.id == 2)
assert(not module.currencies[90], "Rewards from quests without a visible pin are excluded")
nativePins[1].visible = false
WorldMapFrame:RefreshAllDataProviders()
runRefresh()
assert(panel.summary:GetText() == "0 / 0" and panel.empty:GetText() == L.WQ_NO_VISIBLE_QUESTS)
nativePins[1].visible = true
WorldMapFrame:RefreshAllDataProviders()
runRefresh()
assert(panel.summary:GetText() == "1 / 1")
module:EnsureDB()[option.key] = false
module:OnOptionChanged(option.key)
runRefresh()
assert(panel.summary:GetText() == "3 / 3")
click(panel.rows[1].header)
assert(module.pingPin.x == 0.4 and module.pingPin.y == 0.5)
click(panel.activity)
menuEntries[L.WQ_BOSS]()
assert(panel.summary:GetText() == "1 / 3")
click(panel.rows[1].header)
assert(WorldMapFrame.removedPin and EventRegistry.ping == 2)
shift = true
click(panel.rows[1].header)
runRefresh()
assert(watched[2] == Enum.QuestWatchType.Manual)
assert(panel.rows[1].activity:GetText() == L.WQ_WATCHED_ACTIVITY:format(L.WQ_BOSS))
click(panel.rows[1].header)
runRefresh()
assert(not watched[2] and panel.rows[1].activity:GetText() == L.WQ_BOSS)
shift = false
local reward = panel.rows[1].rewards[1]
reward.scripts.OnEnter(reward)
assert(GameTooltip.item[1] == "reward" and GameTooltip.item[3] == 2)
click(panel.reward)
menuEntries["Crests"]()
assert(panel.summary:GetText() == "0 / 3" and panel.empty:IsShown())
click(panel.activity)
menuEntries[L.ALL]()
assert(panel.summary:GetText() == "1 / 3")
click(panel.reward)
menuEntries[L.WQ_RECIPES]()
assert(panel.summary:GetText() == "1 / 3" and panel.rows[1].header.quest.id == 2)
click(panel.reward)
menuEntries["Crests"]()

module:EnsureDB()[option.key] = true
module:OnOptionChanged(option.key)
WorldMapFrame.mapID = 20
nativePins = { makePin(3, true) }
WorldMapFrame:OnMapChanged()
module:OnEvent("QUEST_LOG_UPDATE")
module:OnEvent("GET_ITEM_INFO_RECEIVED", 999)
runRefresh()
assert(panel.zone:GetText() == "Zone 20" and module.filters.reward == 90)
click(panel.reward)
menuEntries[L.WQ_GOLD]()
assert(panel.summary:GetText() == "1 / 1")
WorldMapFrame.right = 1460
WorldMapFrame:OnFrameSizeChanged()
assert(panel.point == "TOPRIGHT")
local handle = panel.dragHandle
handle.scripts.OnDragStart()
assert(not panel.movable and not panel.moving)
local db = module:EnsureDB()
local layoutOption = module:GetOptions()[3]
assert(layoutOption.key == "shift_fullscreen_map" and db[layoutOption.key])
db[layoutOption.key] = false
WorldMapFrame.maximized = true
WorldMapFrame:OnFrameSizeChanged()
handle.scripts.OnDragStart()
assert(panel.moving)
panel.left, panel.top = 300, 720
WorldMapFrame:OnFrameSizeChanged()
assert(panel.moving and module:EnsureDB().fullscreen_position == nil)
handle.scripts.OnDragStop()
assert(not panel.moving)
local position = module:EnsureDB().fullscreen_position
assert(position.x == 0.2 and position.y == -0.2)
WorldMapFrame.right, WorldMapFrame.maximized = 900, false
WorldMapFrame:OnFrameSizeChanged()
assert(not panel.movable and panel.point == "TOPLEFT" and panel.relativeTo == WorldMapFrame)
WorldMapFrame.maximized = true
WorldMapFrame:OnFrameSizeChanged()
assert(panel.movable and panel.relativeTo == UIParent and panel.x == 300 and panel.y == -180)

resizeHandle.scripts.OnMouseDown(resizeHandle, "LeftButton")
assert(panel.sizing)
panel:SetSize(430, 400)
panel.scroll.scripts.OnSizeChanged(panel.scroll, 392)
assert(panel.content:GetWidth() == 392)
resizeHandle.scripts.OnMouseUp(resizeHandle, "LeftButton")
assert(not panel.sizing and panel:GetWidth() == 430 and panel:GetHeight() == 400)
assert(db.panel_width == 430 and db.panel_height == 400)
assert(panel.relativeTo == UIParent and panel.x == 300 and panel.y == -180)
WorldMapFrame.maximized = false
WorldMapFrame:OnFrameSizeChanged()
assert(panel.relativeTo == WorldMapFrame and panel.point == "TOPLEFT")
resizeHandle.scripts.OnMouseDown(resizeHandle, "LeftButton")
assert(panel.sizing)
panel:SetSize(390, 350)
resizeHandle.scripts.OnMouseUp(resizeHandle, "LeftButton")
assert(not panel.sizing and panel.relativeTo == WorldMapFrame and db.panel_width == 390 and db.panel_height == 350)

WorldMapFrame.maximized = true
WorldMapFrame:SetSize(1100, 900)
WorldMapFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
db[layoutOption.key] = true
module:OnOptionChanged(layoutOption.key)
assert(panel.docked and not panel.movable and panel.x == 8 and panel.y == -8)
assert(panel:GetWidth() == 376 and panel:GetHeight() == 884 and WorldMapFrame.x == 192)
assert(WorldMapFrame:GetWidth() == 1100 and WorldMapFrame:GetHeight() == 900)
assert(db.panel_width == 390 and db.panel_height == 350)

resizeHandle.scripts.OnMouseDown(resizeHandle, "LeftButton")
assert(panel.sizing and panel.sizingEdge == "RIGHT")
panel:SetWidth(350)
resizeHandle.scripts.OnMouseUp(resizeHandle, "LeftButton")
assert(db.fullscreen_column_width == 350 and db.panel_width == 390 and db.panel_height == 350 and WorldMapFrame.x == 166)

-- A native reanchor becomes the new base. Repeated refreshes do not accumulate shifts.
WorldMapFrame:SetPoint("CENTER", UIParent, "CENTER", 0, -12)
WorldMapFrame:OnFrameSizeChanged()
WorldMapFrame:OnFrameSizeChanged()
assert(WorldMapFrame.x == 166 and WorldMapFrame.y == -12)
click(module.toggle)
assert(not panel:IsVisible() and WorldMapFrame.x == 0 and WorldMapFrame.y == -12)
click(module.toggle)
assert(panel.docked and WorldMapFrame.x == 166)
db[layoutOption.key] = false
module:OnOptionChanged(layoutOption.key)
assert(not panel.docked and panel.movable and WorldMapFrame.x == 0 and panel:GetHeight() == 350)
db[layoutOption.key] = true
WorldMapFrame:SetWidth(1300)
WorldMapFrame:OnFrameSizeChanged()
assert(not panel.docked and panel.movable and WorldMapFrame.x == 0)

WorldMapFrame:SetWidth(1100)
inCombat = true
WorldMapFrame:OnFrameSizeChanged()
assert(not panel.docked and WorldMapFrame.x == 0)
local layoutEvents = module.layoutEvents
assert(layoutEvents.registeredEvent == "PLAYER_REGEN_ENABLED")
inCombat = false
layoutEvents.scripts.OnEvent(layoutEvents)
assert(panel.docked and WorldMapFrame.x == 166 and not layoutEvents.registeredEvent)

-- A manual column size never changes the overlay width, and automatic sizing
-- expands beyond the overlay width until it reaches its ultrawide cap.
db.fullscreen_column_width = nil
UIParent:SetWidth(1560)
WorldMapFrame:OnFrameSizeChanged()
assert(panel:GetWidth() == 436 and WorldMapFrame.x == 222)
UIParent:SetWidth(2400)
WorldMapFrame:OnFrameSizeChanged()
assert(panel:GetWidth() == 480 and WorldMapFrame.x == 0)
UIParent:SetWidth(1500)
WorldMapFrame:OnFrameSizeChanged()
db.fullscreen_column_width = 350
WorldMapFrame:OnFrameSizeChanged()

local ticker = module.ticker
click(module.toggle)
assert(not panel:IsVisible() and ticker.cancelled and module:EnsureDB().collapsed)
module:OnEvent("QUEST_LOG_UPDATE")
assert(#timers == 0)
click(module.toggle)
module:OnEvent("QUEST_DATA_LOAD_RESULT", 3)
local activeTicker = module.ticker
WorldMapFrame:Hide()
assert(not panel:IsVisible() and activeTicker.cancelled)
runRefresh()
WorldMapFrame.maximized = false
WorldMapFrame:Show()
-- The native window manager can center the map after our OnShow hook.
WorldMapFrame.maximized = true
WorldMapFrame:SetPoint("TOP", UIParent, "TOP", 0, 0)
runRefresh()
assert(panel.docked and WorldMapFrame.point == "TOP" and WorldMapFrame.x == 166)
module:EnsureDB().enabled = false
module:OnOptionChanged()
assert(not panel:IsVisible() and not module.toggle:IsVisible() and WorldMapFrame.x == 0)
print("PASS: world quests, filters, tracking, dragging and resizing, and fullscreen column placement and restoration")
