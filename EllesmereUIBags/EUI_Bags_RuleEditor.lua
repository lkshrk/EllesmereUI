if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)

local Model = {}
ns.RuleEditorModel = Model

local NORMAL, DEFAULT_ICON = 3, 134400

local function Trim(s)
    return type(s) == "string" and (s:match("^%s*(.-)%s*$")) or ""
end
Model.Trim = Trim

function Model.CanSetPriority(cat)
    return not cat or ns.RuleCats.CanSetPriority(cat)
end

function Model.PrioLabels()
    return {
        EllesmereUI.L("Lowest"), EllesmereUI.L("Low"), EllesmereUI.L("Normal"),
        EllesmereUI.L("High"), EllesmereUI.L("Highest"), _noLoc = true,
    }
end

-- Dropdown values and order; "default" stands for no setting (nil).
function Model.GroupByChoices()
    local RC = ns.RuleCats
    local values, order = { default = Model.DefaultGroupByLabel(), _noLoc = true }, { "default" }
    for _, m in ipairs(RC.VisibleGroupModes()) do
        values[m] = RC.GroupByLabel(m)
        order[#order + 1] = m
    end
    return values, order
end

function Model.DefaultGroupByLabel()
    local RC = ns.RuleCats
    local g = RC.DefaultGroupBy()
    if not g then return RC.GroupByLabel(nil) end
    return EllesmereUI.Lf("Default (%1$s)", RC.GroupByLabel(g))
end

-- Relabels "default" in a GroupByChoices table after bagDefaultGroupBy changed.
function Model.RefreshDefaultChoice(values, dd)
    local label = Model.DefaultGroupByLabel()
    if values.default == label then return end
    values.default = label
    if dd and dd._invalidateMenu then dd._invalidateMenu() end
end

function Model.GroupByKey(mode)
    return ns.RuleCats.ValidGroupBy(mode) or "default"
end

function Model.GroupByFromKey(key)
    if key == "default" then return nil end
    return key
end

local function CopySet(t)
    local out = {}
    if type(t) == "table" then
        for k, v in pairs(t) do
            if v then out[k] = true end
        end
    end
    return out
end

-- seed (new category only): { name, icon }; disabled: bagDisabledCategories
function Model.Pending(mgr, key, seed, disabled)
    local p
    if key == nil then
        p = { name = seed and seed.name or "", icon = seed and seed.icon or DEFAULT_ICON, rule = "",
              prio = NORMAL, ignore = {}, user = true, ruleOK = true, prioOK = true, gbOK = true, enabled = true, offOK = true }
    else
        local idx, cat = mgr:IndexOf(key)
        if not idx then return nil end
        p = { key = key, name = cat.name or "", icon = cat.icon, rule = cat.rule ~= nil and cat.rule or cat.defaultRule or "",
              prio = mgr:GetPriority(idx) or NORMAL, ignore = CopySet(cat.ignore),
              user = cat.isUserCreated and true or false, prioOK = Model.CanSetPriority(cat),
              ruleOK = cat.isUserCreated or cat.defaultRule ~= nil,
              builtin = cat.canDelete == true, defaultRule = cat.defaultRule, builtinIcon = cat.builtinIcon,
              defaultPrio = ns.RuleCats.DefaultPrio(cat),
              groupBy = cat.groupBy, gbOK = ns.RuleCats.CanSetGroupBy(cat), gv = cat.gv,
              enabled = not mgr:IsCategoryOff(cat, disabled), offOK = mgr:CanDisableCategory(cat) and true or false }
    end
    p.orig = { name = p.name, icon = p.icon, rule = p.rule, prio = p.prio, ignore = CopySet(p.ignore),
               groupBy = p.groupBy, enabled = p.enabled }
    return p
end

-- err (a parse error table or a message) or nil, rule; positions count in the untrimmed text.
function Model.RuleError(p)
    if not (p.ruleOK or p.user) or Trim(p.rule) == "" then return nil, nil end
    local Rules = ns.Rules
    local ok, rule, err = pcall(Rules.Compile, p.rule, Rules.GRAMMAR)
    if not ok then return tostring(rule) end
    if not rule then return err end
    return nil, rule
end

-- ok, rule (nil for an empty rule) or false, err
function Model.Check(p)
    if Trim(p.name) == "" then return false, EllesmereUI.L("Enter a name.") end
    local err, rule = Model.RuleError(p)
    if err then return false, err end
    return true, rule
end

local function DefaultRename(mgr, key, name)
    local idx = mgr:IndexOf(key)
    if idx then mgr:RenameCategory(idx, name) end
end

-- Returns the category key, or nil and the error; rename(mgr, key, name) is optional.
function Model.Commit(mgr, p, rename)
    local ok, err = Model.Check(p)
    if not ok then return nil, err end
    local o, key = p.orig, p.key
    local name = Trim(p.name)
    if key == nil then
        local idx = mgr:AddCustomCategory(name)
        local cat = idx and mgr:GetCategories()[idx]
        if not cat then return nil end
        key = cat._defaultName
        p.key = key
        if p.icon ~= nil then mgr:SetCategoryIcon(idx, p.icon) end
    else
        if not mgr:IndexOf(key) then return nil, EllesmereUI.L("This category no longer exists.") end
        if name ~= o.name then (rename or DefaultRename)(mgr, key, name) end
        if p.icon ~= o.icon and p.icon ~= nil then mgr:SetCategoryIcon(mgr:IndexOf(key), p.icon) end
    end
    if p.ruleOK then
        local text = Trim(p.rule)
        if p.reset or text ~= Trim(o.rule) or (tonumber(p.gv) or 0) > ns.Rules.GRAMMAR then
            local okR, e = mgr:SetCategoryRule(key, text)
            if not okR then return nil, e end
        end
    end
    if p.user then
        for id in pairs(p.ignore) do
            if not o.ignore[id] then mgr:SetIgnored(key, id, true) end
        end
        for id in pairs(o.ignore) do
            if not p.ignore[id] then mgr:SetIgnored(key, id, false) end
        end
    end
    if p.prioOK and p.prio ~= o.prio then mgr:SetCategoryPriority(key, p.prio) end
    if p.gbOK and p.groupBy ~= o.groupBy then mgr:SetCategoryGroupBy(key, p.groupBy) end
    if p.offOK and p.enabled ~= o.enabled then mgr:SetCategoryEnabled(key, p.enabled) end
    return key
end

function Model.Reset(p)
    if not p or not p.builtin then return false end
    p.name, p.icon, p.prio, p.reset = EllesmereUI.L(p.key), p.builtinIcon, p.defaultPrio, true
    if p.ruleOK then p.rule, p.gv = p.defaultRule, nil end
    return true
end

local function Distance(a, b)
    local la, lb = #a, #b
    local prev, cur = {}, {}
    for j = 0, lb do prev[j] = j end
    for i = 1, la do
        cur[0] = i
        local ca = a:byte(i)
        for j = 1, lb do
            local cost = ca == b:byte(j) and 0 or 1
            cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
        end
        prev, cur = cur, prev
    end
    return prev[lb]
end

-- The closest keyword to word: the shortest that starts with it, else one at most 2 edits away.
function Model.Suggest(word)
    local Rules = ns.Rules
    if type(word) ~= "string" or word == "" or not Rules then return nil end
    word = word:lower()
    local best, bestLen, near, nearD
    for e in Rules.Keywords() do
        local id = e.id
        if id ~= word then
            if id:sub(1, #word) == word then
                if not bestLen or #id < bestLen then best, bestLen = id, #id end
            elseif not best then
                local d = Distance(word, id)
                if d <= 2 and d < #word and (not nearD or d < nearD) then near, nearD = id, d end
            end
        end
    end
    return best or near
end

function Model.ErrorText(err, text)
    if type(err) == "string" then return err end
    if type(err) ~= "table" then return EllesmereUI.L("This rule cannot be read.") end
    local pos, len, code = tonumber(err.pos) or 1, tonumber(err.len) or 0, err.code
    text = type(text) == "string" and text or ""
    local snippet = len > 0 and text:sub(pos, pos + len - 1) or ""
    local body = text:match("^(.-)%s*$") or ""
    if code == "unknown_kw" then
        local word = tostring(err.arg or snippet)
        local guess = Model.Suggest(word)
        if guess then
            return EllesmereUI.Lf("Unknown keyword '%1$s' at %2$d - did you mean '%3$s'?", word, pos, guess)
        end
        return EllesmereUI.Lf("Unknown keyword '%1$s' at %2$d.", word, pos)
    elseif code == "unexpected" then
        local exp = err.expected and err.expected[1]
        if pos > #body then
            if exp == "value" or exp == "number" then return EllesmereUI.L("A value is missing at the end of the rule.") end
            return EllesmereUI.L("The rule ends too early.")
        end
        if exp == ":" then return EllesmereUI.Lf("Expected ':' and a value at %1$d.", pos) end
        if exp == ")" then return EllesmereUI.Lf("Expected ')' at %1$d.", pos) end
        return EllesmereUI.Lf("Unexpected '%1$s' at %2$d.", err.arg or snippet, pos)
    elseif code == "unclosed" then
        if err.arg then return EllesmereUI.Lf("Missing closing quote for the text at %1$d.", pos) end
        return EllesmereUI.Lf("Missing ')' for the '(' at %1$d.", pos)
    elseif code == "since" or code == "unavailable" then
        return EllesmereUI.Lf("'%1$s' is not available on this client (at %2$d).", tostring(err.arg or snippet), pos)
    elseif code == "unit" then
        return EllesmereUI.Lf("'%1$s' is not a unit this keyword takes (at %2$d).", tostring(err.arg), pos)
    elseif code == "bad_value" then
        local vals = type(err.expected) == "table" and err.expected or nil
        if vals and #vals > 0 then
            local list = {}
            for i = 1, math.min(#vals, 8) do list[i] = tostring(vals[i]):lower() end
            return EllesmereUI.Lf("'%1$s' is not a valid value at %2$d. Use one of: %3$s",
                snippet, pos, table.concat(list, ", "))
        end
        return EllesmereUI.Lf("'%1$s' is not a valid value at %2$d.", snippet, pos)
    elseif code == "too_deep" then
        return EllesmereUI.Lf("Too many nested groups at %1$d.", pos)
    elseif code == "too_long" then
        return EllesmereUI.Lf("The rule is longer than %1$d characters.", ns.Rules.MAX_LEN)
    end
    return EllesmereUI.Lf("This rule cannot be read at %1$d.", pos)
end

-- WoW edit boxes return a typed "|" as "||"; the grammar wants one.
function Model.Unescape(s)
    return type(s) == "string" and (s:gsub("||", "|")) or ""
end

function Model.Escape(s)
    return type(s) == "string" and (s:gsub("|", "||")) or ""
end

-- nil when the editor may switch from mode cur to mode k, else the reason it may not
function Model.ModeBlock(cur, k, rule, builderBad)
    if k == cur then return nil end
    if k == "text" then
        if builderBad then return EllesmereUI.L("Complete or remove the unfinished condition.") end
        return nil
    end
    if Trim(rule) == "" then return nil end
    local Rules, BM = ns.Rules, ns.RuleBuilderModel
    local ok, ast = pcall(Rules.Parse, rule)
    if not ok or not ast then return EllesmereUI.L("Fix the rule text first.") end
    if not (BM and BM.FromAST(ast)) or #Rules.ToText(ast) > Rules.MAX_LEN then
        return EllesmereUI.L("This rule is too complex for the visual builder: edit as text.")
    end
    return nil
end

-- Sets item.catIdx (where the bags file it now) and item.junk on each item.
function Model.Classify(mgr, items, disabled)
    mgr:GetSetGearLookup()
    mgr:BuildWalk()
    local cats = mgr:GetCategories()
    local catchAll
    for i = 1, #items do
        local it = items[i]
        local idx = mgr:ClassifyItem(it.link, it.itemID, it.bag, it.slot, it.quality, nil, nil, nil, it.info)
        if idx and disabled and mgr:IsCategoryOff(cats[idx], disabled) then
            if catchAll == nil then catchAll = select(2, mgr:GetCatchAll()) or false end
            idx = catchAll or idx
        end
        it.catIdx = idx
        it.junk = mgr:IsJunk(it.itemID, it.quality) and true or false
    end
end

-- Sets item.match on each classified item; returns the match count.
function Model.Match(items, rule, ignore, ctx)
    local Rules = ns.Rules
    local n = 0
    for i = 1, #items do
        local it = items[i]
        local m = false
        if rule and not it.junk and not (it.itemID and ignore and ignore[it.itemID]) then
            m = Rules.Match(rule, Rules.Context(ctx, it.link, it.itemID, it.bag, it.slot, it.quality, nil, it.info)) == true
        end
        it.match = m
        if m then n = n + 1 end
    end
    return n
end

function Model.Count(items, rule, ignore, ctx)
    local Rules = ns.Rules
    local n = 0
    for i = 1, #items do
        local it = items[i]
        if not it.junk and not (it.itemID and ignore and ignore[it.itemID])
            and Rules.Match(rule, Rules.Context(ctx, it.link, it.itemID, it.bag, it.slot, it.quality, nil, it.info)) == true then
            n = n + 1
        end
    end
    return n
end

function Model.OptionRows(mgr, disabled)
    local user, builtin = {}, {}
    local cats = mgr:GetCategories()
    for i = 1, #cats do
        local c = cats[i]
        local row = { key = c._defaultName, name = c.name or "", icon = c.icon, prio = mgr:GetPriority(i),
                      off = (disabled and mgr:IsCategoryOff(c, disabled)) and true or false,
                      canOff = mgr:CanDisableCategory(c) and true or false }
        row.rule = c.rule ~= nil and c.rule or c.defaultRule or ""
        row.isUser = c.isUserCreated
        row.itemList = c.itemIDs ~= nil
        row.canDelete = mgr:CanDeleteCategory(c)
        row.specialBag = c.isSpecialBag
        if c.isUserCreated then
            user[#user + 1] = row
        elseif Model.CanSetPriority(c) or c.isSpecialBag then
            builtin[#builtin + 1] = row
        end
    end
    return user, builtin
end

local function GroupBlock(mgr, cats, idx)
    local g = cats[idx].groupName
    if not g then return idx, idx end
    local m = mgr:GetGroupMembers(g)
    return m[1] or idx, m[#m] or idx
end

-- keys: the user categories in their new order; moved: the one dragged.
function Model.MoveUserCat(mgr, keys, moved, onUngroup)
    local pos
    for i = 1, #keys do
        if keys[i] == moved then pos = i; break end
    end
    local from, cat = mgr:IndexOf(moved)
    if not (pos and from) then return false end
    local cats = mgr:GetCategories()
    local nextIdx = keys[pos + 1] and mgr:IndexOf(keys[pos + 1])
    local prevIdx = keys[pos - 1] and mgr:IndexOf(keys[pos - 1])
    local to, group
    if prevIdx and cat.groupName and cats[prevIdx].groupName == cat.groupName then
        group, to = cat.groupName, prevIdx + 1
    elseif nextIdx then
        group = cats[nextIdx].groupName
        to = (group and group == cat.groupName) and nextIdx or (GroupBlock(mgr, cats, nextIdx))
    elseif prevIdx then
        group = cats[prevIdx].groupName
        local _, last = GroupBlock(mgr, cats, prevIdx)
        to = ((group and group == cat.groupName) and prevIdx or last) + 1
    else
        return false
    end
    local selected, selectedGroup
    if ns.GetSelection then selected, selectedGroup = ns.GetSelection() end
    local selectedCat = selected and selected > 0 and cats[selected]
    local selectedKey = selectedCat and selectedCat._defaultName
    local own = cat.groupName
    if own and own ~= group then
        mgr:UngroupCategory(from)
        if onUngroup then onUngroup(own) end
        from = mgr:IndexOf(moved)
    end
    if from ~= to then mgr:ReorderCategory(from, to) end
    if selectedKey and ns.SetSelection then
        local idx = mgr:IndexOf(selectedKey)
        if idx then ns.SetSelection(idx, selectedGroup) end
    end
    return true
end

local MAX_SUGGEST = 8
local OPERATORS = { "&", "|", "!" }
local TERM_AFTER = { ["("] = true, ["!"] = true, ["&"] = true, ["|"] = true }
local VALUE_KINDS = { enum = true, text = true, id = true }

local function MapCaret(esc, caret)
    local i, n = 1, 0
    while i <= caret do
        if esc:byte(i) == 124 and esc:byte(i + 1) == 124 then
            if i + 1 > caret then break end
            i = i + 2
        else
            i = i + 1
        end
        n = n + 1
    end
    return n
end

local function InQuote(s)
    local q
    for i = 1, #s do
        local c = s:sub(i, i)
        if q then
            if c == q then q = nil end
        elseif c == '"' or c == "'" then
            q = c
        end
    end
    return q ~= nil
end

local function KeywordMatch(e, prefix)
    if e.id:sub(1, #prefix) == prefix then return 1 end
    for _, a in ipairs(e.aliases or {}) do
        if a:lower():sub(1, #prefix) == prefix then return 2 end
    end
end

local function EnumCandidates(e, p2, prefix, full, out)
    local used = {}
    for v in (p2:match(":([%w_,\128-\255]*)$") or ""):gmatch("[%w_\128-\255]+") do used[v:lower()] = true end
    for v in p2:gmatch('"([^"]*)"') do used[v:lower()] = true end
    for _, name in ipairs(e.values or {}) do
        local lv = tostring(name):lower()
        if lv:sub(1, #prefix) == prefix and not used[lv] and lv ~= full and #out < MAX_SUGGEST then
            local ins = lv:find("^[%w_\128-\255]+$") and lv or ('"' .. lv .. '"')
            out[#out + 1] = { label = lv, insert = ins, kind = "val", test = e.id .. ":" .. ins }
        end
    end
end

function Model.Candidates(esc, caret)
    local Rules = ns.Rules
    local out = {}
    if type(esc) ~= "string" or not Rules then return out, 0, 0 end
    caret = math.max(0, math.min(tonumber(caret) or #esc, #esc))
    local u = Model.Unescape(esc)
    local at = MapCaret(esc, caret)
    local left = u:sub(1, at)
    local word = left:match("[%w_\128-\255]*$")
    local right = u:sub(at + 1):match("^[%w_\128-\255]*")
    local from = #Model.Escape(u:sub(1, at - #word))
    local to = #Model.Escape(u:sub(1, at + #right))
    if InQuote(left) then return out, from, to end
    local p2 = left:sub(1, #left - #word):gsub("%s+$", "")
    local prefix, full = word:lower(), (word .. right):lower()

    local flat = (p2:gsub('"[^"]*"', "q"):gsub("'[^']*'", "q"))
    local field = flat:match("([%a_][%w_\128-\255]*):$") or flat:match("([%a_][%w_\128-\255]*):[%w_,\128-\255]*,$")
    if field then
        local e = Rules.Lookup(field)
        if e and e.kind == "enum" and Rules.Usable(e) then
            EnumCandidates(e, p2, prefix, full, out)
        end
        return out, from, to
    end
    if p2:find("[:,<>=]$") then return out, from, to end

    local termPos = p2 == "" or TERM_AFTER[p2:sub(-1)] or p2:find("%f[%w_]and$") or p2:find("%f[%w_]or$")
        or p2:find("%f[%w_]not$")
    if word == "" then
        if not termPos then
            local pad = left:sub(-1) == " " and "" or " "
            for _, op in ipairs(OPERATORS) do
                out[#out + 1] = { label = op, insert = pad .. op .. (op == "!" and "" or " "), kind = "op" }
            end
        end
        return out, from, to
    end
    if not word:find("^[%a_]") then return out, from, to end

    local found = {}
    for e in Rules.Keywords() do
        local rank = KeywordMatch(e, prefix)
        if rank then
            local ins = VALUE_KINDS[e.kind] and not e.bare and (e.id .. ":") or e.id
            if ins:lower() ~= full then
                found[#found + 1] = { label = ins, insert = ins, kind = "kw", rank = rank, len = #e.id,
                                      test = (e.kind == "flag" or e.bare) and e.id or nil }
            end
        end
    end
    table.sort(found, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.len ~= b.len then return a.len < b.len end
        return a.label < b.label
    end)
    for i = 1, math.min(#found, MAX_SUGGEST) do out[i] = found[i] end
    if not termPos then
        for _, w in ipairs({ "and", "or" }) do
            if w:sub(1, #prefix) == prefix and w ~= full and #out < MAX_SUGGEST then
                out[#out + 1] = { label = w, insert = w .. " ", kind = "op" }
            end
        end
    end
    return out, from, to
end

function Model.Accept(text, caret, cand)
    local _, from, to = Model.Candidates(text, caret)
    local ins = Model.Escape(cand.insert)
    return text:sub(1, from) .. ins .. text:sub(to + 1), from + #ins
end

local I = ns._bagsInternals
if not I or I.broken then return end

local EUI = EllesmereUI
local W, H, H_BUILTIN = 640, 520, 236
local PAD, CELL, COLS, PREVIEW_TOP = 20, 34, 17, 262
local MAX_IGNORED = 10
local BUILDER_TOP, BUILDER_H, VISUAL_EXTRA = 40, 179, 150
local BAG_KEYS = { "Backpack", "Bag_1", "Bag_2", "Bag_3", "Bag_4", "ReagentBag" }
local E = { items = {}, ctx = {}, cells = {}, ignCells = {} }

local function Mgr() return _G.EUI_CategoryManager end

local function PrioLabels()
    if not E.prioLabels then E.prioLabels = Model.PrioLabels() end
    return E.prioLabels
end

local function PaintIcon(tex, icon)
    if ns.IconIsAtlas(icon) then
        tex:SetAtlas(icon)
    else
        tex:SetTexture(EUI.ClientIcon(icon or DEFAULT_ICON))
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end
ns.PaintCategoryIcon = PaintIcon

function ns.MakeRuleBox(parent, w, h, maxLetters)
    local box = CreateFrame("EditBox", nil, parent)
    EUI.PanelPP.Size(box, w, h)
    box:SetAutoFocus(false)
    box:SetFont(EUI.EXPRESSWAY or "Fonts\\FRIZQT__.TTF", 13, "")
    box:SetTextColor(1, 1, 1, 1)
    box:SetTextInsets(8, 8, 0, 0)
    box:SetMaxLetters(maxLetters)
    EUI.SolidTex(box, "BACKGROUND", 0.10, 0.10, 0.11, 0.9):SetAllPoints()
    box._brd = EUI.MakeRoundedBorder(box, 1, 1, 1, 0.12)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
end

local function Label(parent, text, size, a)
    local fs = EUI.MakeFont(parent, size or 13, nil, 1, 1, 1, a or 0.6)
    fs:SetText(text)
    return fs
end

local function Close()
    if not E.dimmer then return end
    E.dimmer:Hide()
    E.nameBox:ClearFocus()
    E.ruleBox:ClearFocus()
    if E.builder then E.builder:ClearFocus() end
    GameTooltip:Hide()
    if E.pickHandle then EUI.CloseIconPicker(E.pickHandle) end
    E.p, E.opts, E.pickHandle = nil, nil, nil
end

local function SetSaveEnabled(on)
    E.save:SetEnabled(on)
    E.save:SetAlpha(on and 1 or 0.4)
end

local function ShowUnderline(text, err)
    local u, box = E.underline, E.ruleBox
    u:Hide()
    if type(err) ~= "table" or not err.pos then return end
    local m = E.measure
    m:SetText(Model.Escape(text))
    local avail = box:GetWidth() - 16
    if m:GetStringWidth() > avail then return end
    m:SetText(Model.Escape(text:sub(1, err.pos - 1)))
    local x = m:GetStringWidth()
    m:SetText(Model.Escape(text:sub(err.pos, err.pos + math.max((err.len or 1), 1) - 1)))
    local w = math.max(m:GetStringWidth(), 6)
    u:ClearAllPoints()
    u:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 8 + x, 5)
    u:SetSize(math.min(w, avail - x), 2)
    u:Show()
end

local function Validate()
    local p = E.p
    if not p then return end
    local ruleErr, rule = Model.RuleError(p)
    E.rule = rule
    if not ruleErr and E.builderBad and E.mode == "visual" then
        ruleErr = EllesmereUI.L("Complete or remove the unfinished condition.")
    end
    if E.modeRefresh then E.modeRefresh() end
    if ruleErr then
        E.errLine:SetText(Model.ErrorText(ruleErr, p.rule))
        E.errLine:SetTextColor(1, 0.35, 0.35, 1)
        E.ruleBox._brd:SetColor(0.9, 0.2, 0.2, 0.9)
        ShowUnderline(p.rule, ruleErr)
    else
        if (tonumber(p.gv) or 0) > ns.Rules.GRAMMAR then
            E.errLine:SetText(EllesmereUI.L("Imported for a newer version; Save to activate it here."))
        else
            E.errLine:SetText(EllesmereUI.L("Example: boe ilvl>=600 !set"))
        end
        E.errLine:SetTextColor(1, 1, 1, 0.4)
        E.ruleBox._brd:SetColor(1, 1, 1, 0.12)
        E.underline:Hide()
    end
    SetSaveEnabled(not ruleErr and Trim(p.name) ~= "")
end

local function AddBag(bag, n)
    local items = E.items
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info and info.hyperlink then
            n = n + 1
            local it = items[n]
            if not it then
                it = {}
                items[n] = it
            end
            it.link, it.itemID, it.bag, it.slot = info.hyperlink, info.itemID, bag, slot
            it.quality, it.info, it.icon = info.quality, info, info.iconFileID
        end
    end
    return n
end

local function GatherItems()
    local BI, n = Enum.BagIndex, 0
    for _, k in ipairs(BAG_KEYS) do
        if BI[k] then n = AddBag(BI[k], n) end
    end
    local bank = _G.EUI_BankFrame
    if bank and bank:IsShown() then
        for _, list in ipairs(ns.BankBagIDs) do
            for _, b in ipairs(list) do n = AddBag(b, n) end
        end
    end
    local items = E.items
    for i = #items, n + 1, -1 do items[i] = nil end
end

local function CellEnter(self)
    if not self.link then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(self.link)
    GameTooltip:Show()
end
local function CellLeave() GameTooltip:Hide() end

local function PreviewCell(i)
    local c = E.cells[i]
    if c then return c end
    c = CreateFrame("Button", nil, E.child)
    c:SetSize(CELL - 4, CELL - 4)
    EUI.SolidTex(c, "BACKGROUND", 0, 0, 0, 0.5):SetAllPoints()
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetPoint("TOPLEFT", 1, -1)
    c.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.badge = c:CreateTexture(nil, "OVERLAY")
    c.badge:SetSize(13, 13)
    c.badge:SetPoint("BOTTOMRIGHT", -1, 1)
    c:SetScript("OnEnter", CellEnter)
    c:SetScript("OnLeave", CellLeave)
    E.cells[i] = c
    return c
end

local function EnsureItems(mgr)
    if not E.stale then return end
    E.stale = false
    GatherItems()
    Model.Classify(mgr, E.items, I.BP().bagDisabledCategories)
end

local function RunPreview()
    E.queued = false
    local p, mgr = E.p, Mgr()
    if not p or not p.ruleOK or not mgr or not E.dimmer:IsShown() then return end
    local items = E.items
    EnsureItems(mgr)
    local n = Model.Match(items, E.rule, p.ignore, E.ctx)
    if p.enabled == false then
        E.countLbl:SetText(EllesmereUI.Lf("Preview: %1$d match (category turned off)", n))
    else
        E.countLbl:SetText(EllesmereUI.Lf("Preview: %1$d match", n))
    end
    local cats = mgr:GetCategories()
    local shown = 0
    for pass = 1, 2 do
        local want = pass == 1
        for i = 1, #items do
            local it = items[i]
            if it.match == want then
                shown = shown + 1
                local c = PreviewCell(shown)
                c:SetPoint("TOPLEFT", ((shown - 1) % COLS) * CELL, -math.floor((shown - 1) / COLS) * CELL)
                c.icon:SetTexture(it.icon or DEFAULT_ICON)
                c.icon:SetDesaturated(not want)
                c:SetAlpha(want and 1 or 0.35)
                local cat = it.catIdx and cats[it.catIdx]
                if cat then
                    PaintIcon(c.badge, cat.icon)
                    c.badge:Show()
                else
                    c.badge:Hide()
                end
                c.link = it.link
                c:Show()
            end
        end
    end
    for i = shown + 1, #E.cells do
        E.cells[i]:Hide()
        E.cells[i].link = nil
    end
    E.child:SetHeight(math.max(1, math.ceil(shown / COLS)) * CELL)
    if E.updateThumb then E.updateThumb() end
end

local function SchedulePreview(reclassify)
    if reclassify then E.stale = true end
    if E.queued then return end
    E.queued = true
    C_Timer.After(0, RunPreview)
end

local function IgnoredEnter(self)
    if not self.itemID then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(self.itemID)
    GameTooltip:AddLine(EllesmereUI.L("Right-click to stop ignoring it."), 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local LayoutIgnored

local function IgnoredClick(self, button)
    if button ~= "RightButton" or not self.itemID or not E.p then return end
    E.p.ignore[self.itemID] = nil
    GameTooltip:Hide()
    LayoutIgnored()
    SchedulePreview()
end

local function DropIgnored()
    local p = E.p
    local kind, itemID = GetCursorInfo()
    if not p or kind ~= "item" or not itemID then return end
    p.ignore[itemID] = true
    ClearCursor()
    LayoutIgnored()
    SchedulePreview()
end

function LayoutIgnored()
    local ids = {}
    for id in pairs(E.p.ignore) do ids[#ids + 1] = id end
    table.sort(ids)
    local prev
    for i = 1, MAX_IGNORED do
        local b = E.ignCells[i]
        local id = ids[i]
        if id and not b then
            b = CreateFrame("Button", nil, E.ruleArea)
            b:SetSize(24, 24)
            b:RegisterForClicks("RightButtonUp")
            b.icon = b:CreateTexture(nil, "ARTWORK")
            b.icon:SetAllPoints()
            b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            b:SetScript("OnEnter", IgnoredEnter)
            b:SetScript("OnLeave", CellLeave)
            b:SetScript("OnClick", IgnoredClick)
            E.ignCells[i] = b
        end
        if b then
            b.itemID = id
            if id then
                b.icon:SetTexture(C_Item.GetItemIconByID(id) or DEFAULT_ICON)
                b:ClearAllPoints()
                b:SetPoint("LEFT", prev or E.ignLbl, "RIGHT", prev and 4 or 10, 0)
                b:Show()
                prev = b
            else
                b:Hide()
            end
        end
    end
    E.ignMore:SetShown(#ids > MAX_IGNORED)
    E.ignMore:SetText("+" .. (#ids - MAX_IGNORED))
    E.ignMore:ClearAllPoints()
    E.ignMore:SetPoint("LEFT", prev or E.ignLbl, "RIGHT", 6, 0)
    E.drop:ClearAllPoints()
    E.drop:SetPoint("LEFT", #ids > MAX_IGNORED and E.ignMore or prev or E.ignLbl, "RIGHT", prev and 8 or 10, 0)
end

local function AfterUndo()
    local mgr = Mgr()
    if mgr then
        local selected, group
        if ns.GetSelection then selected, group = ns.GetSelection() end
        local cats = mgr:GetCategories()
        local cat = selected and selected > 0 and cats[selected]
        local key = cat and cat._defaultName
        mgr:InitCategories()
        if key and ns.SetSelection then
            local idx = mgr:IndexOf(key)
            if idx then ns.SetSelection(idx, group) end
        end
    end
    ns.RefreshBagWindows()
    if EUI.RefreshPage then EUI:RefreshPage() end
end
ns.RuleCatsAfterUndo = AfterUndo

local function Save()
    local p, opts, mgr = E.p, E.opts or {}, Mgr()
    if not p or not mgr then return end
    local key, err
    local function apply()
        key, err = Model.Commit(mgr, p, ns.RenameCategoryByKey and function(_, k, name) ns.RenameCategoryByKey(k, name) end)
    end
    if opts.undoFrame and EUI._UndoDo then
        EUI._UndoDo(opts.undoFrame, p.key and EllesmereUI.L("Edit Category") or EllesmereUI.L("New Category"),
            Trim(p.name), opts.undoDeep or true, AfterUndo, apply)
    else
        apply()
    end
    if not key then
        if err then
            E.errLine:SetText(Model.ErrorText(err, p.rule))
            E.errLine:SetTextColor(1, 0.35, 0.35, 1)
        end
        return
    end
    local onSave = opts.onSave
    Close()
    ns.RefreshBagWindows()
    if onSave then onSave(key) end
end

local function PickIcon()
    local p = E.p
    if not p then return end
    local lead, atlas
    if p.key and ns.CategoryIconLead then lead, atlas = ns.CategoryIconLead(p.key) end
    E.pickHandle = EUI.ShowIconPicker({
        title = EllesmereUI.L("Change Icon"),
        current = ns.IconIsAtlas(p.icon) and p.icon or EUI.ClientIcon(p.icon),
        lead = lead or {},
        atlas = atlas,
        customID = true,
        onPick = function(icon)
            if not E.p then return end
            if ns.NormalizePickedIcon then icon = ns.NormalizePickedIcon(icon, atlas) end
            E.p.icon = icon
            PaintIcon(E.iconTex, icon)
        end,
    })
end

function ns.LiftMenu(dd, popup)
    dd:HookScript("OnClick", function(self)
        local m = self._ddMenu
        if not m or not popup then return end
        local parent = m:GetParent() or UIParent
        m:SetScale(popup:GetEffectiveScale() / parent:GetEffectiveScale())
        m:SetFrameStrata("FULLSCREEN_DIALOG")
        m:SetFrameLevel(popup:GetFrameLevel() + 40)
    end)
    return dd
end

local function BuildDD(popup, values, order, get, set)
    local dd = EUI.BuildDropdownControl(popup, 130, popup:GetFrameLevel() + 5, values, order, get, set)
    return ns.LiftMenu(dd, popup)
end

local function BuildPriority(popup)
    return BuildDD(popup, PrioLabels(), { 1, 2, 3, 4, 5 },
        function() return E.p and E.p.prio or NORMAL end,
        function(v) if E.p then E.p.prio = v end end)
end

local function BuildGroupBy(popup)
    local values, order = Model.GroupByChoices()
    local dd = BuildDD(popup, values, order,
        function() return Model.GroupByKey(E.p and E.p.groupBy) end,
        function(v) if E.p then E.p.groupBy = Model.GroupByFromKey(v) end end)
    dd._gbValues = values
    return dd
end

local SUG_W, SUG_ROW_H = 240, 20

local function SuggestShown()
    return E.sug ~= nil and E.sug.frame:IsShown()
end

local function HideSuggest()
    local S = E.sug
    if not S then return end
    S.frame:Hide()
    S.list, S.sel = nil, 0
end

local function SuggestRow(i)
    local S = E.sug
    local row = S.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, S.frame)
    row:SetSize(SUG_W - 2, SUG_ROW_H)
    row:SetPoint("TOPLEFT", S.frame, "TOPLEFT", 1, -1 - (i - 1) * SUG_ROW_H)
    row.hl = EUI.SolidTex(row, "BACKGROUND", 1, 1, 1, 0.14)
    row.hl:SetAllPoints()
    row.name = EUI.MakeFont(row, 12, nil, 1, 1, 1, 1)
    row.name:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.count = EUI.MakeFont(row, 12, nil, 1, 1, 1, 0.5)
    row.count:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    S.rows[i] = row
    return row
end

local function PaintSuggestSel()
    local S = E.sug
    for i = 1, #S.rows do S.rows[i].hl:SetShown(i == S.sel) end
end

local function SuggestCount(test)
    local p = E.p
    if not test or not p then return nil end
    local Rules = ns.Rules
    local ok, rule = pcall(Rules.Compile, test, Rules.GRAMMAR)
    if not ok or not rule then return nil end
    return Model.Count(E.items, rule, p.ignore, E.ctx)
end

local function UpdateSuggest()
    local S, box, p = E.sug, E.ruleBox, E.p
    S.queued = false
    local mgr = Mgr()
    if not p or not p.user or not mgr or not E.dimmer:IsShown() or not box:HasFocus() then return HideSuggest() end
    local list = Model.Candidates(box:GetText(), box:GetCursorPosition())
    if #list == 0 then return HideSuggest() end
    EnsureItems(mgr)
    S.list = list
    local labels = S.labels
    local same = S.frame:IsShown() and #labels == #list
    for i = 1, #list do
        if labels[i] ~= list[i].label then
            same = false
            labels[i] = list[i].label
        end
    end
    for i = #labels, #list + 1, -1 do labels[i] = nil end
    if not same then S.sel = list[1].kind == "op" and 0 or 1 end
    for i = 1, #list do
        local row = SuggestRow(i)
        local n = SuggestCount(list[i].test)
        row.name:SetText(list[i].label)
        row.count:SetText(n and tostring(n) or "")
        row:Show()
    end
    for i = #list + 1, #S.rows do S.rows[i]:Hide() end
    PaintSuggestSel()
    S.frame:SetSize(SUG_W, #list * SUG_ROW_H + 2)
    local x = math.max(0, math.min(S.x or 0, box:GetWidth() - SUG_W))
    S.frame:ClearAllPoints()
    S.frame:SetPoint("TOPLEFT", box, "BOTTOMLEFT", x, -2)
    S.frame:Show()
end

local function QueueSuggest()
    local S = E.sug
    if not S or S.queued then return end
    S.queued = true
    C_Timer.After(0, UpdateSuggest)
end

local function AcceptSuggest()
    local S, box = E.sug, E.ruleBox
    local c = S.list and S.list[S.sel > 0 and S.sel or 1]
    if not c then return end
    HideSuggest()
    local text, caret = Model.Accept(box:GetText(), box:GetCursorPosition(), c)
    box:SetText(text)
    box:SetCursorPosition(caret)
end

local function BuildSuggest(box, dimmer, popup)
    local f = CreateFrame("Frame", nil, popup)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    EUI.SolidTex(f, "BACKGROUND", 0.08, 0.08, 0.09, 0.98):SetAllPoints()
    EUI.MakeRoundedBorder(f, 1, 1, 1, 0.2)
    f:Hide()
    E.sug = { frame = f, rows = {}, sel = 0, labels = {} }
    box:SetScript("OnCursorChanged", function(_, x)
        E.sug.x = x
        if E.sug.armed then QueueSuggest() end
    end)
    box:SetScript("OnEscapePressed", function(self)
        if SuggestShown() then HideSuggest() else self:ClearFocus() end
    end)
    box:SetScript("OnEnterPressed", function(self)
        if SuggestShown() and E.sug.sel > 0 then
            AcceptSuggest()
        else
            HideSuggest()
            self:ClearFocus()
        end
    end)
    box:SetScript("OnTabPressed", function()
        if SuggestShown() then AcceptSuggest() end
    end)
    box:SetScript("OnArrowPressed", function(_, key)
        local S = E.sug
        if not SuggestShown() or (key ~= "UP" and key ~= "DOWN") then return end
        local n = #S.list
        local d = key == "DOWN" and 1 or -1
        S.sel = S.sel == 0 and (d == 1 and 1 or n) or (S.sel - 1 + d) % n + 1
        PaintSuggestSel()
    end)
    local function Disarm()
        E.sug.armed = false
        HideSuggest()
    end
    box:SetScript("OnEditFocusLost", Disarm)
    dimmer:HookScript("OnHide", Disarm)
end

local function ModeBlock(k)
    local p = E.p
    if not p then return nil end
    return Model.ModeBlock(E.mode or "text", k, p.rule, E.builderBad)
end

local function ApplyMode()
    local p = E.p
    local visual = E.mode == "visual"
    local dy = visual and VISUAL_EXTRA or 0
    E.ruleLbl:SetShown(not visual)
    E.ruleBox:SetShown(not visual)
    if E.builder then E.builder.frame:SetShown(visual) end
    E.errLine:SetPoint("TOPLEFT", visual and E.builder.frame or E.ruleBox, "BOTTOMLEFT", 0, -6)
    E.ignLbl:SetPoint("TOPLEFT", E.ruleArea, "TOPLEFT", PAD, -116 - dy)
    E.countLbl:SetPoint("TOPLEFT", E.popup, "TOPLEFT", PAD, -(PREVIEW_TOP - 22) - dy)
    E.sf:SetPoint("TOPLEFT", E.popup, "TOPLEFT", PAD, -PREVIEW_TOP - dy)
    EUI.PanelPP.Size(E.popup, W, p and p.ruleOK and H + dy or H_BUILTIN)
    if E.modeRefresh then E.modeRefresh() end
end

local function OnBuilderChange(ast, ok)
    local p = E.p
    if not p or E.mode ~= "visual" then return end
    E.builderBad = not ok
    if ok then p.rule = ast and ns.Rules.ToText(ast) or "" end
    Validate()
    SchedulePreview()
end

local function EnsureBuilder()
    if not E.builder and ns.RuleBuilder then
        local B = ns.RuleBuilder.Attach(E.ruleArea, OnBuilderChange, E.popup, W - PAD * 2, BUILDER_H)
        B.frame:SetPoint("TOPLEFT", E.ruleArea, "TOPLEFT", PAD, -BUILDER_TOP)
        E.builder = B
    end
    return E.builder
end

local function SetMode(k)
    local p = E.p
    if not p or k == E.mode or ModeBlock(k) then return end
    if k == "visual" then
        local ast = Trim(p.rule) ~= "" and ns.Rules.Parse(p.rule) or nil
        local B = EnsureBuilder()
        if not B or not B:SetAST(ast) then return end
        HideSuggest()
        E.ruleBox:ClearFocus()
        E.mode = "visual"
        p.rule = ast and ns.Rules.ToText(ast) or ""
    else
        E.builder:ClearFocus()
        E.mode = "text"
        E.ruleBox:SetText(Model.Escape(p.rule))
    end
    E.builderBad = false
    ApplyMode()
    Validate()
    SchedulePreview()
end

local function Build()
    local dimmer, popup = EUI.BuildPopupShell("EUIBagsRuleEditor", {
        w = W, h = H, bump = 1, strata = "FULLSCREEN", onEscape = Close, dimAlpha = 0.2,
    })
    -- Click-through, so an item can be picked up from the bags and dropped on Ignored items.
    dimmer:EnableMouse(false)
    dimmer:EnableMouseWheel(false)
    E.dimmer, E.popup = dimmer, popup
    EUI._popupFrames[#EUI._popupFrames + 1] = { popup = popup, dimmer = dimmer }
    EUI.PopupTakeKeys(popup, dimmer)

    E.title = EUI.MakeFont(popup, 16, "", 1, 1, 1)
    E.title:SetPoint("TOP", popup, "TOP", 0, -18)

    local iconBtn = CreateFrame("Button", nil, popup)
    iconBtn:SetSize(30, 30)
    iconBtn:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -50)
    EUI.SolidTex(iconBtn, "BACKGROUND", 0, 0, 0, 0.5):SetAllPoints()
    E.iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
    E.iconTex:SetPoint("TOPLEFT", 1, -1)
    E.iconTex:SetPoint("BOTTOMRIGHT", -1, 1)
    iconBtn:SetScript("OnClick", PickIcon)
    iconBtn:SetScript("OnEnter", function(self) EUI.ShowWidgetTooltip(self, EllesmereUI.L("Change Icon")) end)
    iconBtn:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)

    local nameLbl = Label(popup, EllesmereUI.L("Name"))
    nameLbl:SetPoint("LEFT", iconBtn, "RIGHT", 12, 0)
    E.nameBox = ns.MakeRuleBox(popup, 200, 28, 30)
    E.nameBox:SetPoint("LEFT", nameLbl, "RIGHT", 8, 0)
    E.nameBox:SetScript("OnTextChanged", function(self)
        if E.p then
            E.p.name = self:GetText()
            Validate()
        end
    end)

    E.prioLbl = Label(popup, EllesmereUI.L("Priority"))
    E.prioLbl:SetPoint("LEFT", E.nameBox, "RIGHT", 16, 0)
    E.prioDD = BuildPriority(popup)
    E.prioDD:SetPoint("LEFT", E.prioLbl, "RIGHT", 8, 0)
    E.onBtn = CreateFrame("Button", nil, popup)
    E.onBtn:SetHeight(24)
    E.onBtn:SetPoint("RIGHT", popup, "TOPRIGHT", -PAD, -65)
    local onBox, _, _, applyOn = EUI.BuildCheckboxControl(E.onBtn, popup:GetFrameLevel() + 5, EUI.PP)
    onBox:SetPoint("LEFT", E.onBtn, "LEFT", 0, 0)
    local onLbl = Label(E.onBtn, EllesmereUI.L("Enabled"))
    onLbl:SetPoint("LEFT", onBox, "RIGHT", 8, 0)
    E.onBtn:SetWidth(26 + onLbl:GetStringWidth())
    E.paintOn = function(hover) applyOn(E.p ~= nil and E.p.enabled ~= false, hover) end
    E.onBtn:SetScript("OnEnter", function() E.paintOn(true) end)
    E.onBtn:SetScript("OnLeave", function() E.paintOn(false) end)
    E.onBtn:SetScript("OnClick", function()
        if not E.p then return end
        E.p.enabled = not E.p.enabled
        E.paintOn(true)
        SchedulePreview()
    end)
    E.groupByLbl = Label(popup, EllesmereUI.L("Group by"))
    E.groupByDD = BuildGroupBy(popup)

    E.builtinNote = Label(popup, EllesmereUI.L("This category has fixed matching."), 12, 0.5)
    E.builtinNote:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -134)
    E.builtinNote:SetWidth(W - PAD * 2)
    E.builtinNote:SetJustifyH("LEFT")

    local ruleArea = CreateFrame("Frame", nil, popup)
    ruleArea:SetPoint("TOPLEFT", popup, "TOPLEFT", 0, -88)
    ruleArea:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", 0, 60)
    E.ruleArea = ruleArea

    local modeLbl = Label(ruleArea, EllesmereUI.L("Mode"))
    modeLbl:SetPoint("TOPLEFT", ruleArea, "TOPLEFT", PAD, -6)
    local mode, _, modeRefresh = EUI.BuildSegmentedControl({
        parent = ruleArea, width = 180, autoWidth = true, height = 24, undo = false,
        keys = { "text", "visual" },
        labels = { text = EllesmereUI.L("Text"), visual = EllesmereUI.L("Visual") },
        getChecked = function(k) return k == (E.mode or "text") end,
        onToggle = SetMode,
        isDisabled = function(k) return ModeBlock(k) ~= nil end,
        disabledTip = ModeBlock,
    })
    mode:SetPoint("LEFT", modeLbl, "RIGHT", 10, 0)
    E.modeRefresh = modeRefresh

    local ruleLbl = Label(ruleArea, EllesmereUI.L("Rule"))
    ruleLbl:SetPoint("TOPLEFT", ruleArea, "TOPLEFT", PAD, -48)
    E.ruleLbl = ruleLbl
    E.ruleBox = ns.MakeRuleBox(ruleArea, W - PAD * 2 - 50, 28, ns.Rules.MAX_LEN)
    E.ruleBox:SetPoint("LEFT", ruleLbl, "LEFT", 50, 0)
    E.ruleBox:SetScript("OnTextChanged", function(self, userInput)
        if not E.p then return end
        E.p.rule = Model.Unescape(self:GetText())
        Validate()
        SchedulePreview()
        if userInput then E.sug.armed = true end
        if E.sug.armed then QueueSuggest() end
    end)
    BuildSuggest(E.ruleBox, dimmer, popup)
    E.underline = E.ruleBox:CreateTexture(nil, "OVERLAY")
    E.underline:SetColorTexture(1, 0.3, 0.3, 0.9)
    E.underline:Hide()
    E.measure = E.ruleBox:CreateFontString(nil, "OVERLAY")
    E.measure:SetFont(EUI.EXPRESSWAY or "Fonts\\FRIZQT__.TTF", 13, "")
    E.measure:SetAlpha(0)

    E.errLine = Label(ruleArea, "", 12)
    E.errLine:SetPoint("TOPLEFT", E.ruleBox, "BOTTOMLEFT", 0, -6)
    E.errLine:SetPoint("RIGHT", ruleArea, "RIGHT", -PAD, 0)
    E.errLine:SetJustifyH("LEFT")
    E.errLine:SetWordWrap(false)

    E.ignLbl = Label(ruleArea, EllesmereUI.L("Ignored items:"))
    E.ignLbl:SetPoint("TOPLEFT", ruleArea, "TOPLEFT", PAD, -116)
    E.ignMore = Label(ruleArea, "", 12)
    local drop = CreateFrame("Button", nil, ruleArea)
    drop:SetSize(150, 24)
    EUI.SolidTex(drop, "BACKGROUND", 1, 1, 1, 0.05):SetAllPoints()
    EUI.MakeRoundedBorder(drop, 1, 1, 1, 0.15)
    local dropLbl = Label(drop, EllesmereUI.L("+ drop an item here"), 12, 0.6)
    dropLbl:SetPoint("CENTER")
    drop:SetScript("OnReceiveDrag", DropIgnored)
    drop:SetScript("OnClick", DropIgnored)
    drop:SetScript("OnEnter", function(self)
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("Drop an item here to keep it out of this category."))
    end)
    drop:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)
    E.drop = drop

    E.countLbl = Label(ruleArea, "", 13, 0.8)
    E.countLbl:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -(PREVIEW_TOP - 22))
    local sf = CreateFrame("ScrollFrame", nil, ruleArea)
    sf:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -PREVIEW_TOP)
    sf:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -PAD, 64)
    E.sf = sf
    E.child = CreateFrame("Frame", nil, sf)
    E.child:SetSize(COLS * CELL, CELL)
    sf:SetScrollChild(E.child)
    E.updateThumb = EUI.AttachSmoothScrollbar(sf, { step = CELL, child = E.child })

    local G = EUI.ELLESMERE_GREEN
    E.save = EUI.MakePopupButton(popup, "BOTTOMRIGHT", popup, "BOTTOMRIGHT", -PAD, 18,
        G.r, G.g, G.b, 0.9, G.r, G.g, G.b, 1, G.r, G.g, G.b, 0.5, G.r, G.g, G.b, 0.9)
    E.save._lbl:SetText(EllesmereUI.L("Save"))
    E.save:SetScript("OnClick", Save)
    local cancel = EUI.MakePopupButton(popup, "RIGHT", E.save, "LEFT", -12, 0,
        1, 1, 1, 0.75, 1, 1, 1, 1, 1, 1, 1, 0.25, 1, 1, 1, 0.5)
    cancel._lbl:SetText(EllesmereUI.L("Cancel"))
    cancel:SetScript("OnClick", Close)
    E.cancel = cancel
    E.export = EUI.MakePopupButton(popup, "BOTTOMLEFT", popup, "BOTTOMLEFT", PAD, 18,
        1, 1, 1, 0.75, 1, 1, 1, 1, 1, 1, 1, 0.25, 1, 1, 1, 0.5)
    E.export._lbl:SetText(EllesmereUI.L("Export"))
    E.export:SetScript("OnClick", function()
        local key = E.p and E.p.key
        if key then ns.ShowRuleCatExport({ key }) end
    end)
    E.reset = EUI.MakePopupButton(popup, "BOTTOMLEFT", popup, "BOTTOMLEFT", PAD, 18,
        1, 1, 1, 0.75, 1, 1, 1, 1, 1, 1, 1, 0.25, 1, 1, 1, 0.5)
    E.reset._lbl:SetText(EllesmereUI.L("Reset to Default"))
    E.reset:SetScript("OnClick", function()
        if not Model.Reset(E.p) then return end
        E.nameBox:SetText(E.p.name)
        PaintIcon(E.iconTex, E.p.icon)
        if E.prioDD._refreshLabel then E.prioDD._refreshLabel() end
        E.mode, E.builderBad = "text", false
        E.ruleBox:SetText(Model.Escape(E.p.rule))
        ApplyMode()
        Validate()
        SchedulePreview()
    end)

    local function OnDataChanged()
        if E.dimmer:IsShown() and E.p and E.p.ruleOK then SchedulePreview(true) end
        if SuggestShown() then QueueSuggest() end
    end
    ns.Rules.OnChanged(OnDataChanged)
    local ev = CreateFrame("Frame")
    ev:SetScript("OnEvent", OnDataChanged)
    dimmer:HookScript("OnShow", function() ev:RegisterEvent("BAG_UPDATE_DELAYED") end)
    dimmer:HookScript("OnHide", function() ev:UnregisterEvent("BAG_UPDATE_DELAYED") end)
    dimmer:Hide()
end

-- catKey nil: a new category. opts: undoFrame, undoDeep, name, icon, onSave(key).
function ns.OpenRuleEditor(catKey, opts)
    opts = opts or {}
    if ns.CategoryEditBlocked() then return end
    local mgr = Mgr()
    if not mgr or not ns.Rules then return end
    if not EUI.BuildDropdownControl or not EUI.BuildSegmentedControl or not EUI.BuildCheckboxControl then
        if not EUI.EnsureOptionsLoaded() then return end
        EUI:EnsureLoaded()
        if not EUI.BuildDropdownControl or not EUI.BuildSegmentedControl or not EUI.BuildCheckboxControl then return end
    end
    local p = Model.Pending(mgr, catKey, opts, I.BP().bagDisabledCategories)
    if not p then return end
    if not E.dimmer then Build() end
    E.p, E.opts = p, opts

    E.title:SetText(catKey and EllesmereUI.L("Edit Category") or EllesmereUI.L("New Category"))
    PaintIcon(E.iconTex, p.icon)
    E.nameBox:SetText(p.name)
    p.name = E.nameBox:GetText()
    p.orig.name = p.name
    E.prioLbl:SetShown(p.prioOK)
    E.prioDD:SetShown(p.prioOK)
    if E.prioDD._refreshLabel then E.prioDD._refreshLabel() end
    E.onBtn:SetShown(p.offOK)
    E.paintOn(false)
    E.groupByLbl:ClearAllPoints()
    E.groupByDD:ClearAllPoints()
    if p.ruleOK then
        E.groupByDD:SetPoint("TOPRIGHT", E.popup, "TOPRIGHT", -PAD, -88)
        E.groupByLbl:SetPoint("RIGHT", E.groupByDD, "LEFT", -8, 0)
    else
        E.groupByLbl:SetPoint("TOPLEFT", E.popup, "TOPLEFT", PAD, -106)
        E.groupByDD:SetPoint("LEFT", E.groupByLbl, "RIGHT", 8, 0)
    end
    E.groupByLbl:SetShown(p.gbOK)
    E.groupByDD:SetShown(p.gbOK)
    Model.RefreshDefaultChoice(E.groupByDD._gbValues, E.groupByDD)
    if E.groupByDD._refreshLabel then E.groupByDD._refreshLabel() end
    E.ruleArea:SetShown(p.ruleOK)
    E.builtinNote:SetShown(not p.ruleOK)
    E.ignLbl:SetShown(p.user)
    E.drop:SetShown(p.user)
    E.mode, E.builderBad = "text", false
    ApplyMode()
    E.save._resetAnim()
    E.cancel._resetAnim()
    E.export._resetAnim()
    E.reset._resetAnim()
    E.export:SetShown(p.user and catKey ~= nil)
    E.reset:SetShown(p.builtin)
    E.ruleBox:SetText(Model.Escape(p.rule))
    E.dimmer:SetFrameLevel(100)
    E.dimmer:Show()
    Validate()
    if p.ruleOK then
        if p.user then LayoutIgnored() else
            E.ignMore:Hide()
            for _, cell in ipairs(E.ignCells) do cell:Hide() end
        end
        E.countLbl:SetText("")
        SchedulePreview(true)
        if catKey then E.ruleBox:SetFocus() else E.nameBox:SetFocus() end
    end
end

-- catKey: a category's group-by; else groupName: a merged group's.
function ns.AddGroupByMenu(root, catKey, groupName)
    local sub = root:CreateButton(EllesmereUI.L("Group by"))
    local values, order = Model.GroupByChoices()
    for _, k in ipairs(order) do
        local mode = Model.GroupByFromKey(k)
        sub:CreateRadio(values[k], function()
            local mgr = Mgr()
            if not mgr then return false end
            if catKey then
                local i = mgr:IndexOf(catKey)
                return i ~= nil and Model.GroupByKey(mgr:GetCategories()[i].groupBy) == k
            end
            return Model.GroupByKey(mgr:GetGroupBy(groupName)) == k
        end, function()
            local mgr = Mgr()
            if not mgr then return end
            if catKey then mgr:SetCategoryGroupBy(catKey, mode) else mgr:SetGroupGroupBy(groupName, mode) end
        end)
    end
end

function ns.AddRuleMenuEntries(root, cat)
    local key = cat._defaultName
    root:CreateButton(EllesmereUI.L("Edit Category..."), function() ns.OpenRuleEditor(key) end)
    if Model.CanSetPriority(cat) then
        local sub = root:CreateButton(EllesmereUI.L("Priority"))
        local labels = PrioLabels()
        for v = 1, 5 do
            sub:CreateRadio(labels[v], function()
                local mgr = Mgr()
                local i = mgr and mgr:IndexOf(key)
                return i ~= nil and mgr:GetPriority(i) == v
            end, function()
                local mgr = Mgr()
                if mgr then mgr:SetCategoryPriority(key, v) end
            end)
        end
    end
    if ns.RuleCats.CanSetGroupBy(cat) then ns.AddGroupByMenu(root, key) end
end
