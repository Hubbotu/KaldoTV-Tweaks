local _, NS = ...
local L = NS.L
local Data = {}
NS.WorldQuestsData = Data

Data.activities = {
  { "Normal", L.WQ_NORMAL }, { "PvP", L.WQ_PVP }, { "WorldBoss", L.WQ_BOSS },
  { "Elite", L.WQ_ELITE }, { "Dungeon", L.WQ_DUNGEON }, { "Raid", L.WQ_RAID },
  { "Profession", L.WQ_PROFESSION }, { "PetBattle", L.WQ_PET_BATTLE }, { "Other", L.WQ_OTHER },
}

local slotsByLocation = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 },
  INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
  INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
  INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
  INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16 },
  INVTYPE_RANGED = { 16 }, INVTYPE_RANGEDRIGHT = { 16 },
  INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
}
local twoHanded = { INVTYPE_2HWEAPON = true, INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true }
local mainHand, eitherHand = { 16 }, { 16, 17 }

local function getItemLocationAndClass(item)
  if not item then return end
  local _, _, _, location, _, classID = C_Item.GetItemInfoInstant(item)
  return location, classID
end

local function trackItem(state, itemID)
  if not itemID then return end
  state.pendingItems[itemID] = true
  if not state.requestedItems[itemID] and not C_Item.IsItemDataCachedByID(itemID) then
    state.requestedItems[itemID] = true
    C_Item.RequestLoadItemDataByID(itemID)
  end
end

local function getEquipped(state, slot)
  local equipped = state.equipped[slot]
  if equipped then return equipped end
  local link = GetInventoryItemLink("player", slot)
  equipped = { id = GetInventoryItemID("player", slot), link = link }
  if link then
    equipped.location = getItemLocationAndClass(link)
    if ItemLocation then
      local itemLocation = ItemLocation:CreateFromEquipmentSlot(slot)
      if itemLocation:IsValid() then equipped.level = C_Item.GetCurrentItemLevel(itemLocation) end
    end
    if not equipped.level or equipped.level <= 0 then
      equipped.level = C_Item.GetDetailedItemLevelInfo(link)
    end
  elseif not equipped.id then
    equipped.level = 0
  end
  state.equipped[slot] = equipped
  return equipped
end

local function getUpgrade(item, level, isUsable, state)
  if not item.location or not isUsable then return end
  local slots = slotsByLocation[item.location]
  if item.location == "INVTYPE_WEAPON" then
    slots = CanDualWield and CanDualWield() and eitherHand or mainHand
  end
  if not slots then return end

  -- Compare like weapon layouts. A two-hander may replace both equipped slots.
  if slots[1] >= 16 and slots[1] <= 17 then
    local main = getEquipped(state, 16)
    if main.id and not main.location then
      trackItem(state, main.id)
      return nil, false, true
    end
    if (twoHanded[item.location] and main.id and not twoHanded[main.location])
      or (not twoHanded[item.location] and twoHanded[main.location])
      or (twoHanded[item.location] and getEquipped(state, 17).id) then return end
  end

  if not level or level <= 0 then return nil, false, true end
  local requiredSlot
  if #slots == 2 and item.id then
    local isUnique, _, limit, category = C_Item.GetItemUniquenessByID(item.id)
    for _, slot in ipairs(slots) do
      local equipped = getEquipped(state, slot)
      if equipped.id then
        local _, _, _, equippedCategory = C_Item.GetItemUniquenessByID(equipped.id)
        if (isUnique and not category and equipped.id == item.id)
          or (category and limit == 1 and category == equippedCategory) then
          requiredSlot = slot
        end
      end
    end
  end
  local lowest
  for _, slot in ipairs(slots) do
    if not requiredSlot or slot == requiredSlot then
      local equipped = getEquipped(state, slot)
      if not equipped.level or (equipped.id and equipped.level <= 0) then
        trackItem(state, equipped.id)
        return nil, false, true
      end
      if not lowest or equipped.level < lowest then lowest = equipped.level end
    end
  end
  if level > lowest then return level - lowest, lowest == 0 end
end

local function getAppearance(link)
  local collection = C_TransmogCollection
  if not collection or not link then return end
  local _, sourceID = collection.GetItemInfo(link)
  if not sourceID then return end
  local info = collection.GetAppearanceInfoBySource(sourceID)
  if not info then return nil, true end
  if info.appearanceIsCollected then return false end
  local hasItemData, canCollect = collection.PlayerCanCollectSource(sourceID)
  return hasItemData and canCollect, not hasItemData
end

local function addItems(quest, state, kind, count, getter)
  for index = 1, count do
    local name, texture, amount, _, usable, itemID, rewardLevel = getter(index, quest.id)
    local link = GetQuestLogItemLink(kind, index, quest.id)
    local location, classID = getItemLocationAndClass(link or itemID)
    local item = {
      name = name or L.WQ_LOADING, texture = texture, amount = amount, location = location,
      kind = "item", recipe = classID == Enum.ItemClass.Recipe,
      choice = kind == "choice", index = index, id = itemID,
    }
    local upgradePending, appearancePending
    if not name or (itemID and not location) then quest.rewardPending = true end
    local gear = slotsByLocation[location] or location == "INVTYPE_WEAPON"
    if gear then
      local ilvl = rewardLevel
      if not ilvl or ilvl <= 0 then ilvl = link and C_Item.GetDetailedItemLevelInfo(link) end
      item.level = ilvl and ilvl > 0 and ilvl or nil
      item.gain, item.emptySlot, upgradePending = getUpgrade(item, item.level, usable, state)
      quest.upgradePending = quest.upgradePending or upgradePending
      quest.hasGear = true
      quest.gain = math.max(quest.gain, item.gain or 0)
    end
    item.appearance, appearancePending = getAppearance(link)
    appearancePending = appearancePending or (gear and not link)
      or ((location == "INVTYPE_BODY" or location == "INVTYPE_TABARD") and not link)
    quest.appearancePending = quest.appearancePending or appearancePending
    quest.appearance = quest.appearance or item.appearance
    if not name or not location or upgradePending or appearancePending then
      trackItem(state, itemID)
    end
    quest.rewards[#quest.rewards + 1] = item
  end
end

local function collectRewards(quest, state)
  addItems(quest, state, "reward", GetNumQuestLogRewards(quest.id) or 0, GetQuestLogRewardInfo)
  addItems(quest, state, "choice", GetNumQuestLogChoices(quest.id) or 0, GetQuestLogChoiceInfo)
  for _, currency in ipairs(C_QuestLog.GetQuestRewardCurrencies(quest.id)) do
    quest.rewards[#quest.rewards + 1] = {
      kind = "currency", id = currency.currencyID, name = currency.name,
      texture = currency.texture, amount = currency.totalRewardAmount,
    }
    state.currencies[currency.currencyID] = currency.name
  end

  local money = GetQuestLogRewardMoney(quest.id) or 0
  if money > 0 then
    quest.rewards[#quest.rewards + 1] = { kind = "gold", name = GetMoneyString(money) }
  end
  for _, reputation in ipairs(C_QuestLog.GetQuestLogMajorFactionReputationRewards(quest.id) or {}) do
    local faction = C_Reputation.GetFactionDataByID(reputation.factionID)
    quest.rewards[#quest.rewards + 1] = {
      kind = "reputation", name = faction and faction.name or L.WQ_REPUTATION,
      amount = reputation.rewardAmount,
    }
  end
end

local function getActivity(questID)
  local info = C_QuestLog.GetQuestTagInfo(questID)
  local tags = Enum.QuestTagType
  if not info then return end
  if not info.worldQuestType then return "Other" end
  if info.worldQuestType == tags.WorldBoss
    or (info.worldQuestType == tags.Normal and info.isElite and info.quality == Enum.WorldQuestQuality.Epic) then
    return "WorldBoss"
  end
  if info.worldQuestType == tags.Normal and info.isElite then return "Elite" end
  for _, activity in ipairs(Data.activities) do
    if tags[activity[1]] == info.worldQuestType then return activity[1] end
  end
  return "Other"
end

function Data.Collect(mapID, requestedQuests, requestedItems, visibleIDs)
  local state = {
    equipped = {}, currencies = {}, pendingItems = {},
    requestedItems = requestedItems,
  }
  local quests, seen = {}, {}
  for _, poi in ipairs(C_TaskQuest.GetQuestsOnMap(mapID) or {}) do
    local id = poi.questID
    if id and not seen[id] and (not visibleIDs or visibleIDs[id])
      and C_QuestLog.IsWorldQuest(id) and not C_QuestLog.IsQuestFlaggedCompleted(id) then
      seen[id] = true
      local title = C_TaskQuest.GetQuestInfoByQuestID(id)
      local seconds = C_TaskQuest.GetQuestTimeLeftSeconds(id)
      if not seconds or seconds > 0 then
        local activity = getActivity(id)
        local rewardPending = not HaveQuestRewardData(id)
        if rewardPending or not title or not activity then
          local requests = requestedQuests[id] or {}
          requestedQuests[id] = requests
          if rewardPending and not requests.reward then
            requests.reward = true
            C_TaskQuest.RequestPreloadRewardData(id)
          end
          if (not title or not activity) and not requests.details then
            requests.details = true
            C_QuestLog.RequestLoadQuestByID(id)
          end
        end
        local quest = {
          id = id, x = poi.x, y = poi.y, title = title or L.WQ_LOADING, time = seconds, activity = activity,
          rewards = {}, gain = 0, rewardPending = rewardPending,
        }
        if not rewardPending then collectRewards(quest, state) end
        quests[#quests + 1] = quest
      end
    end
  end
  return quests, state.currencies, state.pendingItems
end

local function matchesReward(quest, filter)
  if filter == "all" or (filter == "gear" and quest.hasGear) then return true end
  for _, reward in ipairs(quest.rewards) do
    if reward.kind == filter or (filter == "recipe" and reward.recipe)
      or (reward.kind == "currency" and reward.id == filter) then return true end
  end
  return false
end

function Data.Filter(quests, filters)
  local rows, waiting = {}, false
  local active = next(filters.activities) ~= nil
  for _, quest in ipairs(quests) do
    if not active or filters.activities[quest.activity] then
      if matchesReward(quest, filters.reward)
        and (not filters.upgrade or quest.gain > 0)
        and (not filters.appearance or quest.appearance) then
        rows[#rows + 1] = quest
      elseif quest.rewardPending or (filters.upgrade and quest.upgradePending)
        or (filters.appearance and quest.appearancePending) then
        waiting = true
      end
    elseif not quest.activity then
      waiting = true
    end
  end
  table.sort(rows, function(a, b)
    if filters.sort == "upgrade" and a.gain ~= b.gain then return a.gain > b.gain end
    local aTime, bTime = a.time or math.huge, b.time or math.huge
    if aTime ~= bTime then return aTime < bTime end
    if a.title ~= b.title then return a.title < b.title end
    return a.id < b.id
  end)
  return rows, waiting
end
