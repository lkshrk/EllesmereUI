if EUI_CLIENT_BLOCKED then return end
local _, ns = ...
local Rules = ns.Rules
if not Rules then return end

local GetItemInfo = C_Item.GetItemInfo
local ItemFacts, Define = Rules.ItemFacts, Rules.Define
local IC = Enum.ItemClass
local IC_WEAPON, IC_ARMOR = IC.Weapon or 2, IC.Armor or 4
local IC_QUEST, IC_BATTLEPET = IC.Questitem or 12, IC.Battlepet or 17

local function Retail() return EllesmereUI.IS_FOREVER ~= true end

local Instant = Rules.Instant

local function ItemID(ctx)
    return ctx.itemID or (ctx.link and tonumber(ctx.link:match("item:(%d+)")))
end

local slotLoc
local function SlotLoc(ctx)
    if not slotLoc then slotLoc = ItemLocation:CreateEmpty() end
    slotLoc:SetBagAndSlot(ctx.bag, ctx.slot)
    return slotLoc
end

-- The level the slot shows; offline items only have their link
local function ItemLevel(ctx)
    if ctx.offline then return ctx.link and C_Item.GetDetailedItemLevelInfo(ctx.link) or nil end
    local I = ns._bagsInternals
    if I and I.GetItemLevelAtLocation then return I.GetItemLevelAtLocation(SlotLoc(ctx), ctx.link) end
    return ctx.link and C_Item.GetDetailedItemLevelInfo(ctx.link) or nil
end

local function NumTest(arg)
    local op, n, lo, hi = arg.op, arg.n, arg.lo, arg.hi
    if lo then return function(v) return v >= lo and v <= hi end end
    if op == ">" then return function(v) return v > n end end
    if op == ">=" then return function(v) return v >= n end end
    if op == "<" then return function(v) return v < n end end
    if op == "<=" then return function(v) return v <= n end end
    return function(v) return v == n end
end

-- Numeric keyword over get(ctx) -> number | nil (unknown) | false (no value)
local function NumCompile(get)
    return function(arg)
        local test = NumTest(arg)
        return function(ctx)
            local v = get(ctx)
            if v == nil then return nil end
            return v ~= false and test(v)
        end
    end
end

-- A number field: get(ctx) also serves comparisons against other fields
local function DefineNum(entry, get)
    entry.value = get
    entry.compile = NumCompile(get)
    return Define(entry)
end

-- Enum lists are {name, value} pairs; one name may carry several values
local function EnumDef(list)
    local names, map = {}, {}
    for _, p in ipairs(list) do
        if not map[p[1]] then names[#names + 1] = p[1]; map[p[1]] = {} end
        local m = map[p[1]]
        m[#m + 1] = p[2]
    end
    return names, map
end

local function EnumCompile(map, get)
    return function(arg)
        local want = {}
        for _, v in ipairs(arg.values) do
            for _, x in ipairs(map[v] or {}) do want[x] = true end
        end
        return function(ctx)
            local v = get(ctx)
            if v == nil then return nil end
            return want[v] == true
        end
    end
end

local function TextList(arg)
    return arg.values or { arg.text }
end

local function AnyFind(text, list)
    for i = 1, #list do
        if text:find(list[i], 1, true) then return true end
    end
    return false
end

do
    local BIND = Enum.ItemBind

    local function BindMatch(k, ctx, f)
        local bt = f.bindType
        if k == "bop" then return bt == BIND.OnAcquire end
        if k == "boa" then return bt == BIND.ToWoWAccount end
        local bound = ctx.info and ctx.info.isBound
        local acct = bt == BIND.ToWoWAccount or bt == BIND.ToBnetAccount
        if k == "soulbound" then return bound and not acct end
        if k == "warbound" then return bound and acct end
        if bound then return false end
        -- WuE reads as OnEquip from GetItemInfo; the account check tells it from BoE
        local wue = C_Item.IsBoundToAccountUntilEquip(SlotLoc(ctx)) and true or false
        if k == "wue" then return wue end
        return not wue and bt == BIND.OnEquip
    end

    local function Bind(id, offline)
        Define({ id = id, kind = "flag", tier = 2, offline = offline,
            compile = function()
                return function(ctx)
                    local f = ItemFacts(ctx)
                    if not f then return nil end
                    return BindMatch(id, ctx, f) and true or false
                end
            end })
    end

    Bind("bop", "partial")
    Bind("boe", false)
    Bind("wue", false)
    Bind("boa", "partial")
    Bind("soulbound", false)
    Bind("warbound", false)
    Define({ id = "binding", kind = "enum", members = { "bop", "boe", "wue", "boa", "soulbound", "warbound" },
        group = EllesmereUI.L("Binding"), example = "binding:boe ilvl>=600",
        help = EllesmereUI.L("How the item binds: bop, boe, wue (warbound until equipped), boa, soulbound or warbound.") })
end

do
    local function ClassFlag(id, classID, subclassID)
        Define({ id = id, kind = "flag",
            classes = { [classID] = true },
            compile = function()
                return function(ctx)
                    local c, s = Instant(ctx)
                    if c == nil then return false end
                    return c == classID and (subclassID == nil or s == subclassID)
                end
            end })
    end

    ClassFlag("cloth", IC_ARMOR, 1)
    ClassFlag("leather", IC_ARMOR, 2)
    ClassFlag("mail", IC_ARMOR, 3)
    ClassFlag("plate", IC_ARMOR, 4)
    Define({ id = "armor", kind = "enum", members = { "cloth", "leather", "mail", "plate" },
        group = EllesmereUI.L("Type"), example = "armor:plate ilvl>=600",
        help = EllesmereUI.L("Armor type: cloth, leather, mail or plate.") })

    local typeNames, typeMap = EnumDef({
        { "consumable", 0 }, { "container", 1 }, { "weapon", 2 }, { "gem", 3 }, { "armor", 4 },
        { "reagent", 5 }, { "projectile", 6 }, { "tradegoods", 7 }, { "enhancement", 8 },
        { "recipe", 9 }, { "quiver", 11 }, { "quest", 12 }, { "key", 13 }, { "misc", 15 },
        { "glyph", 16 }, { "battlepet", 17 }, { "token", 18 }, { "profession", 19 }, { "housing", 20 },
    })
    local function HasReagent(arg)
        for _, v in ipairs(arg.values) do
            if v == "reagent" then return true end
        end
        return false
    end
    local typeCompile = EnumCompile(typeMap, function(ctx) return Instant(ctx) or false end)
    Define({ id = "type", kind = "enum", values = typeNames,
        group = EllesmereUI.L("Type"), example = "type:recipe,glyph",
        help = EllesmereUI.L("Item class. Separate several with commas. reagent also takes every crafting reagent."),
        classes = function(arg)
            if HasReagent(arg) then return nil end
            local set = {}
            for _, v in ipairs(arg.values) do
                for _, c in ipairs(typeMap[v] or {}) do set[c] = true end
            end
            return set
        end,
        compile = function(arg)
            local fn = typeCompile(arg)
            if not HasReagent(arg) then return fn end
            return function(ctx)
                local r = fn(ctx)
                if r then return r end
                local f = ItemFacts(ctx)
                if f and f.reagent then return true end
                return r
            end
        end })

    -- value = classID * 256 + subclassID
    local W, A, C, T = IC_WEAPON * 256, IC_ARMOR * 256, (IC.Consumable or 0) * 256, (IC.Tradegoods or 7) * 256
    local subNames, subMap = EnumDef({
        { "axe1h", W + 0 }, { "axe2h", W + 1 }, { "bow", W + 2 }, { "gun", W + 3 }, { "mace1h", W + 4 },
        { "mace2h", W + 5 }, { "polearm", W + 6 }, { "sword1h", W + 7 }, { "sword2h", W + 8 },
        { "warglaive", W + 9 }, { "staff", W + 10 }, { "fist", W + 13 }, { "dagger", W + 15 },
        { "thrown", W + 16 }, { "crossbow", W + 18 }, { "wand", W + 19 }, { "fishingpole", W + 20 },
        { "cloth", A + 1 }, { "leather", A + 2 }, { "mail", A + 3 }, { "plate", A + 4 },
        { "cosmetic", A + 5 }, { "shield", A + 6 }, { "libram", A + 7 }, { "idol", A + 8 },
        { "totem", A + 9 }, { "sigil", A + 10 }, { "relic", A + 11 },
        { "potion", C + 1 }, { "elixir", C + 2 }, { "flask", C + 3 }, { "scroll", C + 4 },
        { "food", C + 5 }, { "bandage", C + 7 }, { "rune", C + 9 },
        { "parts", T + 1 }, { "jewelcrafting", T + 4 }, { "cloth", T + 5 }, { "leather", T + 6 },
        { "metal", T + 7 }, { "cooking", T + 8 }, { "herb", T + 9 }, { "elemental", T + 10 },
        { "enchanting", T + 12 }, { "inscription", T + 16 }, { "optional", T + 18 },
        { "finishing", T + 19 },
    })
    Define({ id = "subtype", kind = "enum", values = subNames,
        group = EllesmereUI.L("Type"), example = "subtype:sword1h,dagger",
        help = EllesmereUI.L("Item subclass, such as sword1h, potion or herb. cloth and leather match both armor and trade goods."),
        compile = EnumCompile(subMap, function(ctx)
            local c, s = Instant(ctx)
            return c and c * 256 + (s or 0) or false
        end) })

    local slotNames, slotMap = EnumDef({
        { "head", "INVTYPE_HEAD" }, { "neck", "INVTYPE_NECK" }, { "shoulder", "INVTYPE_SHOULDER" },
        { "shirt", "INVTYPE_BODY" }, { "chest", "INVTYPE_CHEST" }, { "chest", "INVTYPE_ROBE" },
        { "waist", "INVTYPE_WAIST" }, { "legs", "INVTYPE_LEGS" }, { "feet", "INVTYPE_FEET" },
        { "wrist", "INVTYPE_WRIST" }, { "hands", "INVTYPE_HAND" }, { "finger", "INVTYPE_FINGER" },
        { "trinket", "INVTYPE_TRINKET" }, { "back", "INVTYPE_CLOAK" }, { "onehand", "INVTYPE_WEAPON" },
        { "twohand", "INVTYPE_2HWEAPON" }, { "mainhand", "INVTYPE_WEAPONMAINHAND" },
        { "offhand", "INVTYPE_WEAPONOFFHAND" }, { "offhand", "INVTYPE_HOLDABLE" },
        { "shield", "INVTYPE_SHIELD" }, { "ranged", "INVTYPE_RANGED" }, { "ranged", "INVTYPE_RANGEDRIGHT" },
        { "ranged", "INVTYPE_THROWN" }, { "relic", "INVTYPE_RELIC" }, { "tabard", "INVTYPE_TABARD" },
        { "bag", "INVTYPE_BAG" }, { "quiver", "INVTYPE_QUIVER" }, { "ammo", "INVTYPE_AMMO" },
    })
    Define({ id = "slot", kind = "enum", values = slotNames,
        group = EllesmereUI.L("Type"), example = "slot:finger,trinket",
        help = EllesmereUI.L("Equipment slot. Separate several with commas."),
        compile = EnumCompile(slotMap, function(ctx)
            local _, _, loc = Instant(ctx)
            return loc or false
        end) })

    local QUALITY = { "poor", "common", "uncommon", "rare", "epic", "legendary", "artifact", "heirloom" }
    local qList = {}
    for i, n in ipairs(QUALITY) do qList[i] = { n, i - 1 } end
    local qNames, qMap = EnumDef(qList)
    local function Quality(ctx)
        local q = ctx.quality
        if q ~= nil then return q end
        local f = ItemFacts(ctx)
        return f and f.q
    end
    Define({ id = "quality", kind = "enum", tier = 1, values = qNames,
        group = EllesmereUI.L("Quality"), example = "quality:rare,epic",
        help = EllesmereUI.L("Item quality. Separate several with commas."),
        compile = EnumCompile(qMap, Quality) })
end

do
    local OVERRIDES = { [180653] = 11 }

    -- Expansion ID for items whose own data has it wrong, else nil
    function Rules.ExpansionOverride(link)
        local itemID = tonumber(link:match("item:(%d+)")) or tonumber(link:match("keystone:(%d+)"))
        return itemID and OVERRIDES[itemID] or nil
    end

    -- expansion ID or nil (unknown/uncached); second value true for the 254/255 classic sentinels
    function Rules.ExpansionOf(link)
        if not link then return nil end
        local _, _, _, ilvl, _, _, _, _, _, _, _, _, _, _, expID = GetItemInfo(link)
        if ilvl and ilvl >= 180 then return 11 end
        local id = tonumber(Rules.ExpansionOverride(link) or expID)
        if id == nil then return nil end
        if id == 254 or id == 255 then return 0, true end
        return id
    end

    local names, map = EnumDef({
        { "classic", 0 }, { "tbc", 1 }, { "wotlk", 2 }, { "cata", 3 }, { "mop", 4 }, { "wod", 5 },
        { "legion", 6 }, { "bfa", 7 }, { "sl", 8 }, { "df", 9 }, { "tww", 10 }, { "midnight", 11 },
    })
    Define({ id = "expansion", kind = "enum", tier = 1, avail = Retail, values = names,
        group = EllesmereUI.L("Item"), example = "expansion:tww,midnight",
        help = EllesmereUI.L("Expansion the item comes from: classic, tbc, wotlk, cata, mop, wod, legion, bfa, sl, df, tww, midnight."),
        compile = EnumCompile(map, function(ctx)
            local f = ItemFacts(ctx)
            if not f or f.pet then return nil end
            return Rules.ExpansionOf(ctx.link) or false
        end) })
end

do
    Define({ id = "id", kind = "id",
        group = EllesmereUI.L("Item"), example = "id:6948,141605",
        help = EllesmereUI.L("Item ID. Separate several with commas."),
        compile = function(arg)
            local want = {}
            for _, v in ipairs(arg.values) do want[v] = true end
            return function(ctx)
                local id = ItemID(ctx)
                return id ~= nil and want[id] == true
            end
        end })

    Define({ id = "name", kind = "text", tier = 1,
        group = EllesmereUI.L("Item"), example = 'name:"hearth stone"',
        help = EllesmereUI.L("Part of the item name. Quote values with spaces, hyphens or apostrophes."),
        compile = function(arg)
            local list = TextList(arg)
            return function(ctx)
                local f = ItemFacts(ctx)
                if not f then return nil end
                return AnyFind((f.name or ""):lower(), list)
            end
        end })

    DefineNum({ id = "ilvl", kind = "num", tier = 2, offline = "partial",
        group = EllesmereUI.L("Item"), example = "ilvl>=600",
        help = EllesmereUI.L("Item level: ilvl:600, a range such as ilvl:600-650, or compared with > >= < <=."),
    }, function(ctx)
        local lv = ItemLevel(ctx)
        if lv then return lv end
        if not ItemFacts(ctx) then return nil end
        return false
    end)

    DefineNum({ id = "count", kind = "num", tier = 2, offline = "partial",
        group = EllesmereUI.L("Item"), example = "count>=20",
        help = EllesmereUI.L("Stack size of the slot."),
    }, function(ctx)
        local info = ctx.info
        return info and info.stackCount or nil
    end)

    DefineNum({ id = "vendor", kind = "money", tier = 1,
        group = EllesmereUI.L("Item"), example = "vendor>=1g50s",
        help = EllesmereUI.L("Vendor sell price of one item, compared with > >= < <=, in g, s and c (1g50s); a bare number is copper."),
    }, function(ctx)
        local f = ItemFacts(ctx)
        if not f then return nil end
        return f.sellPrice or false
    end)

    DefineNum({ id = "reqlevel", kind = "num", tier = 1,
        has = function(ctx)
            local f = ItemFacts(ctx)
            if not f then return nil end
            return type(f.minLevel) == "number" and f.minLevel > 1
        end,
        group = EllesmereUI.L("Item"), example = "reqlevel>=70",
        help = EllesmereUI.L("Character level the item requires: reqlevel:70, a range such as reqlevel:60-70, or compared with > >= < <=."),
    }, function(ctx)
        local f = ItemFacts(ctx)
        if not f then return nil end
        local lv = f.minLevel
        return type(lv) == "number" and lv > 0 and lv or false
    end)

    local names, map = EnumDef({
        { "explorer", "Explorer" }, { "adventurer", "Adventurer" }, { "veteran", "Veteran" },
        { "champion", "Champion" }, { "hero", "Hero" }, { "myth", "Myth" },
    })
    Define({ id = "track", kind = "enum", tier = 1, values = names,
        avail = function() return Retail() and C_Item.GetItemUpgradeInfo ~= nil end,
        group = EllesmereUI.L("Item"), example = "track:hero,myth",
        help = EllesmereUI.L("Upgrade track: explorer, adventurer, veteran, champion, hero, myth."),
        has = function(ctx)
            if not ItemFacts(ctx) then return nil end
            local get = EllesmereUI.GetUpgradeTrackKey
            return get ~= nil and get(ctx.link) ~= nil
        end,
        compile = EnumCompile(map, function(ctx)
            if not ItemFacts(ctx) then return nil end
            local get = EllesmereUI.GetUpgradeTrackKey
            return get and get(ctx.link) or false
        end) })

    local function CanUseAPI() return C_PlayerInfo ~= nil and C_PlayerInfo.CanUseItem ~= nil end
    local queued = false
    local function Flush()
        queued = false
        Rules.Notify("player")
    end
    Rules.WatchDep("player", function()
        local f = CreateFrame("Frame")
        f:SetScript("OnEvent", function()
            if queued then return end
            queued = true
            C_Timer.After(0, Flush)
        end)
        for _, ev in ipairs({ "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED" }) do
            pcall(f.RegisterEvent, f, ev)
        end
    end)
    Define({ id = "usable", kind = "flag", tier = 1, offline = false, deps = { "player" }, avail = CanUseAPI,
        compile = function()
            return function(ctx)
                if ctx.link and ctx.link:find("battlepet:", 1, true) then return nil end
                local id = ItemID(ctx)
                if not id or not ItemFacts(ctx) then return nil end
                return C_PlayerInfo.CanUseItem(id) and true or false
            end
        end })
end

do
    Define({ id = "set", kind = "flag", tier = 2, offline = false, deps = { "sets" },
        avail = function() return C_EquipmentSet ~= nil end,
        compile = function()
            return function(ctx)
                local cm = _G.EUI_CategoryManager
                return cm ~= nil and cm.GetSetIDAt ~= nil and cm:GetSetIDAt(ctx.bag, ctx.slot) ~= nil
            end
        end })

    Define({ id = "equipset", kind = "text", tier = 2, offline = false, deps = { "sets" },
        avail = function() return C_EquipmentSet ~= nil end,
        group = EllesmereUI.L("Item"), example = 'equipset:"tank"',
        help = EllesmereUI.L("Part of the name of an equipment set the item is in."),
        has = function(ctx)
            if ctx.offline or not (ctx.bag and ctx.slot) then return nil end
            local cm = _G.EUI_CategoryManager
            local names = cm and cm.GetSetNamesAt and cm:GetSetNamesAt(ctx.bag, ctx.slot)
            return names ~= nil and #names > 0
        end,
        compile = function(arg)
            local list = TextList(arg)
            return function(ctx)
                local cm = _G.EUI_CategoryManager
                local names = cm and cm.GetSetNamesAt and cm:GetSetNamesAt(ctx.bag, ctx.slot)
                if not names then return false end
                for i = 1, #names do
                    if AnyFind(names[i], list) then return true end
                end
                return false
            end
        end })

    Define({ id = "junk", kind = "flag", tier = 1, pure = false,
        compile = function()
            return function(ctx)
                local cm = _G.EUI_CategoryManager
                if not cm then return false end
                local q = ctx.quality
                if q == nil then
                    local f = ItemFacts(ctx)
                    if not f then return nil end
                    q = f.q
                end
                return cm:IsJunk(ItemID(ctx), q, ctx.owner) and true or false
            end
        end })

    Define({ id = "quest", kind = "flag", tier = 2, offline = "partial",
        compile = function()
            return function(ctx)
                if not ctx.offline and ns.GetSlotQuestFlags and ns.GetSlotQuestFlags(ctx.bag, ctx.slot) then
                    return true
                end
                return Instant(ctx) == IC_QUEST
            end
        end })

    Define({ id = "pinned", kind = "flag", pure = false,
        compile = function()
            return function(ctx)
                local I = ns._bagsInternals
                local set = I and I.PinnedItems and I.PinnedItems(false)
                return ns.IsItemPinned ~= nil and ns.IsItemPinned(set, ctx.link, ItemID(ctx)) and true or false
            end
        end })

    local entry = {}
    Define({ id = "new", kind = "flag", tier = 2, offline = false, pure = false,
        compile = function()
            return function(ctx)
                local bags = _G.EUI_Bags
                if not (bags and bags.IsRecentEntry) then return false end
                entry.info, entry.bag, entry.slot = ctx.info, ctx.bag, ctx.slot
                return bags.IsRecentEntry(entry) and true or false
            end
        end })
end

do
    local function ToyAPI() return C_ToyBox ~= nil and C_ToyBox.GetToyInfo ~= nil end
    local function MountAPI() return C_MountJournal ~= nil and C_MountJournal.GetMountFromItem ~= nil end
    local function PetAPI() return C_PetJournal ~= nil and C_PetJournal.GetPetInfoByItemID ~= nil end
    local function TransmogAPI()
        return C_TransmogCollection ~= nil and C_TransmogCollection.PlayerHasTransmogByItemInfo ~= nil
    end

    local function IsToy(id) return ToyAPI() and C_ToyBox.GetToyInfo(id) ~= nil end
    local function MountOf(id) return MountAPI() and C_MountJournal.GetMountFromItem(id) or nil end
    -- caged pets: the species is in the link, no item data needed
    local function LinkSpecies(ctx) return ctx.link and tonumber(ctx.link:match("battlepet:(%d+)")) end
    local function SpeciesOf(id) return PetAPI() and id and select(13, C_PetJournal.GetPetInfoByItemID(id)) or nil end
    local function PetCollected(species)
        return C_PetJournal ~= nil and (C_PetJournal.GetNumCollectedInfo(species) or 0) > 0
    end

    local NO_LOOK = { INVTYPE_FINGER = true, INVTYPE_TRINKET = true, INVTYPE_NECK = true,
                      INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true, [""] = true }

    -- true / false for a collectible item, "none" for any other; nil while unloaded
    local function Collected(ctx)
        local linked = LinkSpecies(ctx)
        if linked then return PetCollected(linked) end
        local id = ItemID(ctx)
        local f = ItemFacts(ctx)
        if not f then return nil end
        if id and IsToy(id) then return PlayerHasToy ~= nil and PlayerHasToy(id) == true end
        local mount = id and MountOf(id)
        if mount then return select(11, C_MountJournal.GetMountInfoByID(mount)) == true end
        local species = SpeciesOf(id)
        if species then return PetCollected(species) end
        if f.isGear and not NO_LOOK[f.equipLoc or ""] and TransmogAPI() then
            return C_TransmogCollection.PlayerHasTransmogByItemInfo(ctx.link) == true
        end
        return "none"
    end

    local EVENTS = {
        { ToyAPI, "NEW_TOY_ADDED" }, { ToyAPI, "TOYS_UPDATED" }, { MountAPI, "NEW_MOUNT_ADDED" },
        { PetAPI, "NEW_PET_ADDED" }, { PetAPI, "PET_JOURNAL_PET_DELETED" },
        { TransmogAPI, "TRANSMOG_COLLECTION_SOURCE_ADDED" },
        { TransmogAPI, "TRANSMOG_COLLECTION_SOURCE_REMOVED" },
    }
    local queued = false
    local function Flush()
        queued = false
        Rules.Notify("collect")
    end
    Rules.WatchDep("collect", function()
        local f = CreateFrame("Frame")
        f:SetScript("OnEvent", function()
            if queued then return end
            queued = true
            C_Timer.After(0, Flush)
        end)
        for _, ev in ipairs(EVENTS) do
            -- an event this client lacks errors in RegisterEvent
            if ev[1]() then pcall(f.RegisterEvent, f, ev[2]) end
        end
    end)

    local function KindFlag(id, avail, test)
        Define({ id = id, kind = "flag", tier = 1, avail = avail,
            compile = function()
                return function(ctx)
                    if LinkSpecies(ctx) then return id == "pet" end
                    local itemID = ItemID(ctx)
                    if not ItemFacts(ctx) then return nil end
                    return test(ctx, itemID) and true or false
                end
            end })
    end
    KindFlag("toy", ToyAPI, function(_, id) return id and IsToy(id) end)
    KindFlag("mount", MountAPI, function(_, id) return id and MountOf(id) end)
    KindFlag("pet", function() return PetAPI() or Enum.ItemClass.Battlepet ~= nil end, function(ctx, id)
        return Instant(ctx) == IC_BATTLEPET or SpeciesOf(id)
    end)
    Define({ id = "collection", kind = "enum", members = { "toy", "mount", "pet" },
        group = EllesmereUI.L("Collections"), example = "collection:mount,pet",
        help = EllesmereUI.L("Collectible kind: toy, mount or pet.") })

    local function AnyAPI() return ToyAPI() or MountAPI() or PetAPI() or TransmogAPI() end
    local function CollectedFlag(id, want)
        Define({ id = id, kind = "flag", tier = 1, deps = { "collect" }, avail = AnyAPI,
            compile = function()
                return function(ctx)
                    local c = Collected(ctx)
                    if c == nil then return nil end
                    return c == want
                end
            end })
    end
    CollectedFlag("collected", true)
    CollectedFlag("uncollected", false)
end

do
    local function Avail() return EllesmereUI.AuctionatorAPI() ~= nil or EllesmereUI.PriceBroker() ~= nil end

    DefineNum({ id = "auction", kind = "money", tier = 2, pure = false, deps = { "auction" }, avail = Avail,
        has = function(ctx)
            if not ctx.link or not ItemFacts(ctx) then return nil end
            return EllesmereUI.AuctionPrice(ctx.link) ~= nil
        end,
        group = EllesmereUI.L("Item"), example = "auction>=2*vendor",
        help = EllesmereUI.L("Auction price of one item from Auctionator or BootyBayBroker, compared with > >= < <=, in g, s and c (1g50s)."),
    }, function(ctx)
        if not ctx.link or not ItemFacts(ctx) then return nil end
        return EllesmereUI.AuctionPrice(ctx.link) or false
    end)

    -- Auctionator has no unregister, so the callback is added once, when a rule first needs it
    Rules.WatchDep("auction", function()
        local api = EllesmereUI.AuctionatorAPI()
        if not (api and api.RegisterForDBUpdate) then return end
        pcall(api.RegisterForDBUpdate, "EllesmereUI", function() Rules.Notify("auction") end)
    end)
end

do
    local SKILLS = {
        { "alchemy", 171 }, { "blacksmithing", 164 }, { "enchanting", 333 }, { "engineering", 202 },
        { "herbalism", 182 }, { "inscription", 773 }, { "jewelcrafting", 755 }, { "leatherworking", 165 },
        { "mining", 186 }, { "skinning", 393 }, { "tailoring", 197 }, { "cooking", 185 },
        { "fishing", 356 }, { "firstaid", 129 }, { "archaeology", 794 },
    }
    local keys = {}
    for i, s in ipairs(SKILLS) do keys[i] = s[1] end
    local TIP = C_TooltipInfo
    local DisplayName = C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName
    local FMT = ITEM_MIN_SKILL

    local function Avail() return TIP ~= nil and TIP.GetHyperlink ~= nil and DisplayName ~= nil and type(FMT) == "string" end

    local pattern, names
    local function Pattern()
        if pattern then return pattern end
        local p = FMT:gsub("%%%d*%$?s", "\1"):gsub("%%%d*%$?d", "\2")
        p = p:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
        pattern = "^" .. p:gsub("\1", "(.-)"):gsub("\2", "(%%d+)") .. "$"
        return pattern
    end

    -- Localized profession names; nil until the client has any of them
    local function Names()
        if names then return names end
        local out = {}
        for _, s in ipairs(SKILLS) do
            local n = DisplayName(s[2])
            if type(n) == "string" and n ~= "" then out[#out + 1] = { s[1], n } end
        end
        if #out == 0 then return nil end
        names = out
        return names
    end

    local reqs = {}
    -- { key, level } of the item's profession requirement, false for none, nil while unknown
    local function Req(ctx)
        local id = ItemID(ctx)
        if not id or not ctx.link then return nil end
        local r = reqs[id]
        if r ~= nil then return r end
        if not ItemFacts(ctx) then return nil end
        local data = TIP.GetHyperlink(ctx.link)
        local lines, list = data and data.lines, Names()
        if not lines or #lines == 0 or not list then return nil end
        r = false
        local pat = Pattern()
        for _, line in ipairs(lines) do
            local name, lv = (line.leftText or ""):match(pat)
            if name then
                for _, s in ipairs(list) do
                    if name:find(s[2], 1, true) then r = { s[1], tonumber(lv) } break end
                end
                if r then break end
            end
        end
        reqs[id] = r
        return r
    end

    Define({ id = "skill", kind = "enum", tier = 3, values = keys, avail = Avail,
        group = EllesmereUI.L("Item"), example = "skill:tailoring skilllevel>=300",
        help = EllesmereUI.L("Profession the item requires, read from its tooltip."),
        has = function(ctx)
            local r = Req(ctx)
            if r == nil then return nil end
            return r ~= false
        end,
        compile = function(arg)
            local want = {}
            for _, v in ipairs(arg.values) do want[v] = true end
            return function(ctx)
                local r = Req(ctx)
                if r == nil then return nil end
                return r ~= false and want[r[1]] == true
            end
        end })

    DefineNum({ id = "skilllevel", kind = "num", tier = 3, avail = Avail,
        group = EllesmereUI.L("Item"), example = "skilllevel>=300",
        help = EllesmereUI.L("Profession skill the item requires, read from its tooltip."),
    }, function(ctx)
        local r = Req(ctx)
        if r == nil then return nil end
        return r and r[2] or false
    end)
end

-- Only the game's Quest Item flag of the slot; quest also takes every item of the Quest type
Define({ id = "questitem", kind = "flag", tier = 2, offline = false,
    compile = function()
        return function(ctx)
            if not (ctx.bag and ctx.slot) then return nil end
            -- the game's Quest Item flag alone: quest starters carry only a questID
            local info = C_Container.GetContainerItemQuestInfo(ctx.bag, ctx.slot)
            return info ~= nil and info.isQuestItem == true
        end
    end })

DefineNum({ id = "maxstack", kind = "num", tier = 1,
    group = EllesmereUI.L("Item"), example = "type:quest maxstack>=100",
    help = EllesmereUI.L("How many of the item fit in one stack: maxstack:1, a range such as maxstack:20-200, or compared with > >= < <=."),
}, function(ctx)
    local f = ItemFacts(ctx)
    if not f then return nil end
    return type(f.maxStack) == "number" and f.maxStack > 0 and f.maxStack or false
end)

local function SetID(ctx)
    local f = ItemFacts(ctx)
    if not f then return nil end
    return type(f.setID) == "number" and f.setID > 0 and f.setID or false
end

Define({ id = "itemset", kind = "text", tier = 1,
    avail = function() return C_Item.GetItemSetInfo ~= nil end,
    has = function(ctx)
        local id = SetID(ctx)
        if id == nil then return nil end
        return id ~= false
    end,
    group = EllesmereUI.L("Item"), example = 'itemset:"wrath"',
    help = EllesmereUI.L("Part of the name of the item set (tier set) the item belongs to."),
    compile = function(arg)
        local list = TextList(arg)
        return function(ctx)
            local id = SetID(ctx)
            if not id then return id end
            local name = C_Item.GetItemSetInfo(id)
            return type(name) == "string" and AnyFind(name:lower(), list)
        end
    end })

Define({ id = "is", kind = "enum", members = { "usable", "quest", "questitem", "set", "pinned", "new", "collected", "uncollected", "junk" },
    group = EllesmereUI.L("Item"), example = "is:uncollected binding:boe",
    help = EllesmereUI.L("usable (by this character), quest (a quest item or any item of the Quest type), questitem (only items the game marks Quest Item), set (equipment set), pinned, new (Recent Items), collected or uncollected (toys, mounts, pets and appearances), junk (search box only: junk items never reach category rules).") })

-- The has: results stand for the fields' own, so it carries their deps and is never memoized
Define({ id = "has", kind = "enum", tier = 2, pure = false, values = Rules.HasFields, fieldValues = true,
    deps = { "sets", "auction", "lists" },
    group = EllesmereUI.L("Item"), example = "has:itemset and not has:auction",
    help = EllesmereUI.L("The item has any value for the field, such as has:itemset or has:skill."),
    compile = function(arg)
        local tests = {}
        for _, v in ipairs(arg.values) do
            local e = Rules.Lookup(v)
            if e and e.has then tests[#tests + 1] = e.has end
        end
        return function(ctx)
            local unknown = false
            for i = 1, #tests do
                local r = tests[i](ctx)
                if r then return true end
                if r == nil then unknown = true end
            end
            if unknown then return nil end
            return false
        end
    end })
