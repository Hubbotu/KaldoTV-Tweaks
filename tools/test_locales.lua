-- Run from the repository root with Lua 5.1 or newer.
local file = assert(io.open("locales.lua", "r"))
local source = file:read("*a")
file:close()
local declared = { enUS = {}, frFR = {}, ruRU = {} }
local locale = "enUS"
for line in source:gmatch("[^\n]+") do
  local override = line:match('^if loc == "(%a+)" then')
  if override then locale = override end
  local key = line:match("^%s*L%.([%w_]+)%s*=")
  if key then
    assert(not declared[locale][key], locale .. ": duplicate key " .. key)
    declared[locale][key] = true
  end
end
local function loadLocale(name)
  GetLocale = function() return name end
  local ns = {}
  assert(loadfile("locales.lua"))("kaldo_tweaks", ns)
  return ns
end
local function specifiers(value)
  local specs = {}
  local pos = 1
  while pos <= #value do
    local start = value:find("%", pos, true)
    if not start then break end
    local token = value:sub(start):match("^%%[-+ #0]*%d*%.?%d*[cdiouxXeEfgGqs%%]")
    assert(token, "Unrecognized format specifier: " .. value)
    if token ~= "%%" then specs[#specs + 1] = token end
    pos = start + #token
  end
  return table.concat(specs, "|")
end
local english = loadLocale("enUS")
local count = 0
for key in pairs(declared.enUS) do count = count + 1 end
for _, name in ipairs({ "enUS", "frFR", "ruRU" }) do
  local ns = loadLocale(name)
  for key in pairs(declared.enUS) do
    assert(declared[name][key], name .. ": missing explicit translation for " .. key)
    local text = assert(ns.L[key], name .. ": missing runtime key " .. key)
    assert(type(text) == "string" and text ~= "", name .. ": empty translation for " .. key)
    assert(specifiers(text) == specifiers(english.L[key]), name .. ": format mismatch for " .. key)
  end
  for key in pairs(declared[name]) do
    assert(declared.enUS[key], name .. ": unexpected key " .. key)
  end
  for _, key in ipairs({ "CRAFT_COMPLETE_DEFAULT", "CRAFT_COMPLETE_TOKENS" }) do
    local tokens = {}
    for token in ns.L[key]:gmatch("{([%w_]+)}") do tokens[token] = true end
    for token in english.L[key]:gmatch("{([%w_]+)}") do
      assert(tokens[token], name .. ": missing template variable " .. token)
      tokens[token] = nil
    end
    assert(next(tokens) == nil, name .. ": unknown template variable")
  end
end
assert(loadLocale("deDE").L.WQ_TITLE == english.L.WQ_TITLE, "Unknown locale must fall back to English")
local prefix, truncated = english.UTF8Prefix("Привет", 3)
assert(prefix == "При" and truncated)
prefix, truncated = english.UTF8Prefix("Épée", 4)
assert(prefix == "Épée" and not truncated)
prefix, truncated = english.UTF8Prefix("任务世界", 2)
assert(prefix == "任务" and truncated)
assert(english.UTF8Prefix("a🙂b", 2) == "a🙂")
assert(english.UTF8Prefix("", 0) == "")
print("PASS: " .. count .. " keys per locale; duplicates, format specifiers, templates, fallback, UTF-8")
