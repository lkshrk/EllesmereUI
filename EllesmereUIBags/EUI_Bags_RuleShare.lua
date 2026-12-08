if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)

local Share = { TAG = "BagCat", MAX = 50, NAME_MAX = 30, ICON_MAX = 200, RAW_NAME_MAX = 256, GV_MAX = 1000,
                ITEMS_MAX = 1000, ITEMS_TOTAL_MAX = 5000 }
ns.RuleShare = Share

local function Mgr(mgr) return mgr or _G.EUI_CategoryManager end

local function Utf8Cut(s, maxChars)
    local out, n = {}, 0
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]?[\128-\191]?[\128-\191]?") do
        if n >= maxChars then break end
        n = n + 1
        out[n] = ch
    end
    return table.concat(out)
end

local function Trim(s) return (s:match("^%s*(.-)%s*$")) end

function Share.CleanName(s)
    if type(s) ~= "string" then return nil end
    if #s > Share.RAW_NAME_MAX then s = s:sub(1, Share.RAW_NAME_MAX) end
    s = s:gsub("|[TAK].-|[tak]", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", "")
    s = s:gsub("|[rn]", ""):gsub("[%c|]", "")
    s = Trim((Utf8Cut(s, Share.NAME_MAX)))
    if s == "" then return nil end
    return s
end

-- "Name (2)", "Name (3)", ...: the first free one, the base shortened to stay within NAME_MAX.
function Share.UniqueName(name, taken)
    if not taken[name] then return name end
    for i = 2, 10000 do
        local suffix = " (" .. i .. ")"
        local base = Trim((Utf8Cut(name, Share.NAME_MAX - #suffix)))
        local cand = base .. suffix
        if not taken[cand] then return cand end
    end
    return name
end

function Share.CleanIcon(icon)
    if type(icon) == "number" then
        if icon > 0 and icon < 2147483648 and icon == math.floor(icon) then return icon end
    elseif type(icon) == "string" then
        if icon ~= "" and #icon <= Share.ICON_MAX and not icon:find("[%c|]") then return icon end
    end
    return nil
end

local function ValidItemID(id)
    return type(id) == "number" and id >= 1 and id < 2147483648 and id == math.floor(id)
end

local function FindUserCat(mgr, key)
    local i, cat = mgr:IndexOf(key)
    if cat and cat.isUserCreated then return cat, i end
end

-- keys nil: every user category. Returns the share string, or nil when none is exported.
function Share.Export(keys, mgr)
    mgr = Mgr(mgr)
    local Rules = ns.Rules
    if not mgr or not Rules or not EllesmereUI.EncodeShareString then return nil end
    local cats = {}
    if keys then
        for _, key in ipairs(keys) do
            local cat = FindUserCat(mgr, key)
            if cat then cats[#cats + 1] = cat end
        end
    else
        for _, cat in ipairs(mgr:GetCategories()) do
            if cat.isUserCreated then cats[#cats + 1] = cat end
        end
    end
    if #cats == 0 then return nil end
    local items = {}
    for _, cat in ipairs(cats) do items[cat._defaultName] = {} end
    local shared = type(EllesmereUIDB) == "table" and EllesmereUIDB.bagItemAssignments
    if type(shared) == "table" then
        for id, key in pairs(shared) do
            local list = items[key]
            if list and ValidItemID(id) then list[#list + 1] = id end
        end
    end
    local gv, out = Rules.GRAMMAR, {}
    for i, cat in ipairs(cats) do
        local rule = type(cat.rule) == "string" and cat.rule or nil
        if rule and (tonumber(cat.gv) or 0) > gv then gv = tonumber(cat.gv) end
        local ids = items[cat._defaultName]
        table.sort(ids)
        for j = #ids, Share.ITEMS_MAX + 1, -1 do ids[j] = nil end
        out[i] = { name = cat.name, icon = Share.CleanIcon(cat.icon), rule = rule,
                   prio = cat.prio, groupBy = cat.groupBy, items = ids[1] and ids or nil }
    end
    return EllesmereUI.EncodeShareString(Share.TAG, { gv = gv, categories = out })
end

local function Decode(str)
    if type(str) ~= "string" or not EllesmereUI.DecodeShareString then return nil end
    local ok, data = pcall(EllesmereUI.DecodeShareString, Share.TAG, str)
    if not ok or type(data) ~= "table" or type(data.categories) ~= "table" then return nil end
    local gv = data.gv
    if type(gv) ~= "number" or gv < 1 or gv > Share.GV_MAX or gv ~= math.floor(gv) then return nil end
    return data.categories, gv
end

local function ImportRule(mgr, key, name, rule, gv, problems)
    local Rules = ns.Rules
    if rule == nil then return end
    if type(rule) ~= "string" then
        problems[#problems + 1] = { name = name, code = "bad_rule" }
        return
    end
    if not rule:find("%S") then return end
    if #rule > Rules.MAX_LEN then
        problems[#problems + 1] = { name = name, code = "too_long" }
        return
    end
    if gv > Rules.GRAMMAR then
        mgr:SetInertRule(key, rule, gv)
        problems[#problems + 1] = { name = name, code = "newer_grammar" }
        return
    end
    local ok, err = mgr:SetCategoryRule(key, rule)
    if ok then return end
    mgr:SetInertRule(key, rule, Rules.GRAMMAR)
    problems[#problems + 1] = { name = name, code = type(err) == "table" and tostring(err.code) or "bad_rule" }
end

-- An item already filed in an existing category or marked as junk stays there.
local function ImportItems(mgr, key, ids, keys, counts)
    if type(ids) ~= "table" then return end
    local shared = EllesmereUIDB and EllesmereUIDB.bagItemAssignments
    for i = 1, Share.ITEMS_MAX do
        local id = ids[i]
        if id == nil or counts.total >= Share.ITEMS_TOTAL_MAX then break end
        counts.total = counts.total + 1
        if not ValidItemID(id) then
            counts.invalid = counts.invalid + 1
        else
            local cur = shared and shared[id]
            if cur == nil then
                cur = mgr:GetAssignment(id)
                if not keys[cur] then cur = nil end
            end
            if cur ~= nil and cur ~= key and (cur == mgr.JUNK_KEY or keys[cur]) then
                counts.kept = counts.kept + 1
            elseif cur ~= key then
                mgr:AssignItem(id, key)
                counts.assigned = counts.assigned + 1
                shared = EllesmereUIDB.bagItemAssignments
            end
        end
    end
    for k in pairs(ids) do
        if not (type(k) == "number" and k >= 1 and k == math.floor(k)) then counts.invalid = counts.invalid + 1 end
    end
end

-- Returns added, problems ({name, code}), renamed ({from, to}) and item counts
-- ({assigned, kept, invalid}).
function Share.Import(str, mgr)
    mgr = Mgr(mgr)
    local added, problems, renamed = {}, {}, {}
    local counts = { assigned = 0, kept = 0, invalid = 0, total = 0 }
    local list, gv = Decode(str)
    if not list or not mgr or not ns.Rules then
        problems[1] = { code = "bad_string" }
        return added, problems, renamed, counts
    end
    local RC, SavedPrio = ns.RuleCats, mgr.SavedPrio
    local taken, keys = {}, {}
    for _, c in ipairs(mgr:GetCategories()) do
        if type(c.name) == "string" then taken[c.name] = true end
        if c._defaultName ~= nil then keys[c._defaultName] = true end
    end
    for i, e in ipairs(list) do
        if i > Share.MAX then
            problems[#problems + 1] = { code = "too_many" }
            break
        end
        local name = type(e) == "table" and Share.CleanName(e.name)
        if not name then
            problems[#problems + 1] = { code = "bad_name" }
        else
            local unique = Share.UniqueName(name, taken)
            if unique ~= name then renamed[#renamed + 1] = { from = name, to = unique } end
            name = unique
            taken[name] = true
            local idx = mgr:AddCustomCategory(name)
            local cat = idx and mgr:GetCategories()[idx]
            if not cat then
                problems[#problems + 1] = { name = name, code = "add_failed" }
                break
            end
            local key = cat._defaultName
            keys[key] = true
            local icon = Share.CleanIcon(e.icon)
            if icon then mgr:SetCategoryIcon(idx, icon) end
            local prio = SavedPrio(e.prio)
            if prio then mgr:SetCategoryPriority(key, prio) end
            local gb = RC.ValidGroupBy(e.groupBy)
            if gb then mgr:SetCategoryGroupBy(key, gb) end
            ImportRule(mgr, key, name, e.rule, gv, problems)
            ImportItems(mgr, key, e.items, keys, counts)
            cat = FindUserCat(mgr, key) or cat
            added[#added + 1] = { key = key, name = cat.name, icon = cat.icon, rule = cat.rule,
                                  prio = cat.prio, groupBy = cat.groupBy }
        end
    end
    return added, problems, renamed, counts
end

function Share.ProblemText(code)
    if code == "bad_string" then
        return EllesmereUI.L("This is not a bag categories string. Make sure you copied the whole string.")
    elseif code == "too_many" then
        return EllesmereUI.Lf("Only the first %1$d categories were imported.", Share.MAX)
    elseif code == "bad_name" then
        return EllesmereUI.L("A category without a valid name was skipped.")
    elseif code == "too_long" then
        return EllesmereUI.L("The rule is too long and was left out.")
    elseif code == "add_failed" then
        return EllesmereUI.L("The category could not be added; the rest of the import stopped.")
    elseif code == "newer_grammar" then
        return EllesmereUI.L("The rule needs a newer EllesmereUI. It is kept but does nothing until you save it in the editor.")
    end
    return EllesmereUI.L("The rule cannot be read. It is kept but does nothing until you fix it in the editor.")
end

function Share.Summary(added, problems, renamed, items)
    local lines = { EllesmereUI.Lf("%1$d categories added.", #added) }
    if items and items.assigned > 0 then
        lines[#lines + 1] = EllesmereUI.Lf("%1$d items assigned.", items.assigned)
    end
    if items and items.kept > 0 then
        lines[#lines + 1] = EllesmereUI.Lf("%1$d items were already in another category and stayed there.", items.kept)
    end
    if items and items.invalid > 0 then
        lines[#lines + 1] = EllesmereUI.Lf("%1$d item IDs were not valid and were skipped.", items.invalid)
    end
    for _, r in ipairs(renamed or {}) do lines[#lines + 1] = r.from .. " -> " .. r.to end
    for _, p in ipairs(problems) do
        local text = Share.ProblemText(p.code) .. " (" .. tostring(p.code) .. ")"
        lines[#lines + 1] = p.name and (p.name .. ": " .. text) or text
    end
    return table.concat(lines, "\n")
end

local EUI = EllesmereUI
local importOpts

function ns.ShowRuleCatExport(keys)
    local str = Share.Export(keys)
    if not str then
        EUI.PrintError(EllesmereUI.L("There are no categories to export."))
        return
    end
    EUI:ShowCopyPopup(EllesmereUI.L("Export Categories"), EllesmereUI.L("Copy the string below and share it"),
        str, { keep = "bagCategories" })
end

local function RunImport(str)
    local opts = importOpts or {}
    if ns.CategoryEditBlocked() then return end
    local added, problems, renamed, items
    local function apply() added, problems, renamed, items = Share.Import(str) end
    if opts.run then opts.run(apply) else apply() end
    if not added then return end
    if #added > 0 then ns.RefreshBagWindows() end
    EUI:ShowInfoPopup({ title = EllesmereUI.L("Import Categories"), content = Share.Summary(added, problems, renamed, items) })
    if opts.onDone then opts.onDone(added) end
end

-- opts: run(fn) (wraps the import, e.g. as one undo step), onDone(added).
function ns.ShowRuleCatImport(opts)
    if ns.CategoryEditBlocked() then return end
    if not Mgr() then return end
    importOpts = opts
    EUI:ShowImportPopup(RunImport, EllesmereUI.L("Import Categories"),
        EllesmereUI.L("Paste a bag categories string below"),
        { confirmLabel = EllesmereUI.L("Import"), rawPaste = true, keep = "bagCategories" })
end
