if EUI_CLIENT_BLOCKED then return end
local EllesmereUI = _G.EllesmereUI
if not (EllesmereUI and EllesmereUI._ModuleNS and EllesmereUI._ModuleNS["EllesmereUIBags"]) then return end

local CreateFrame = EllesmereUI._Pool.CreateFrame
local ROW_H, DD_W, EDIT_W, DEL_W, GAP = 34, 120, 56, 64, 8
local NAME_W, ICON, CB_W = 160, 18, 26
local undoRoot = {}

local function BagsNS() return EllesmereUI._ModuleNS["EllesmereUIBags"] end
local function Mgr() return _G.EUI_CategoryManager end
local function Disabled()
    local db = EllesmereUI._bagsDB
    return db and db.profile and db.profile.bagDisabledCategories
end

-- One table for the session so an undo step keeps its root.
local function UndoRoot()
    local db = EllesmereUI._bagsDB
    local p = db and db.profile
    if type(p) ~= "table" then return nil end
    local sv = _G.EllesmereUIDB
    undoRoot.p = p
    undoRoot.a = type(sv) == "table" and sv.bagItemAssignments or nil
    undoRoot.j = type(sv) == "table" and sv.bagJunkPrev or nil
    return undoRoot
end

local function RefreshBags()
    local ns = BagsNS()
    if ns and ns.RefreshBagWindows then ns.RefreshBagWindows() end
end

local function OffTip(user)
    if user then return EllesmereUI.L("Turned off: its items fall through to the next match.") end
    local mgr = Mgr()
    local catchAll = mgr and mgr:GetCatchAll()
    return EllesmereUI.Lf("Turned off: its items go to %1$s.", catchAll and catchAll.name or EllesmereUI.L("Miscellaneous"))
end

local function AfterUndo()
    local ns = BagsNS()
    if ns and ns.RuleCatsAfterUndo then
        ns.RuleCatsAfterUndo()
        return
    end
    local mgr = Mgr()
    if mgr then mgr:InitCategories() end
    RefreshBags()
end

local function Step(frame, label, tag, fn)
    if EllesmereUI._UndoDo then
        EllesmereUI._UndoDo(frame, label, tag, UndoRoot, AfterUndo, fn)
    else
        fn()
    end
end

local function OrderedItems(mgr, user, builtin)
    local byKey, items = {}, {}
    for _, list in ipairs({ user, builtin }) do
        for _, item in ipairs(list) do byKey[item.key] = item end
    end
    for _, cat in ipairs(mgr:GetCategories()) do
        local item = byKey[cat._defaultName]
        if item then items[#items + 1] = item end
    end
    return items
end

local function Signature(items)
    local parts = {}
    for i = 1, #items do
        local r = items[i]
        parts[#parts + 1] = r.key .. "\1" .. r.name .. "\1" .. r.rule .. "\1" .. tostring(r.icon) .. tostring(r.off)
    end
    return table.concat(parts, "\3")
end

local function OpenEditor(frame, key)
    local ns = BagsNS()
    if not (ns and ns.OpenRuleEditor) then return end
    ns.OpenRuleEditor(key, {
        undoFrame = frame,
        undoDeep = UndoRoot,
        onSave = function() EllesmereUI:RefreshPage(true) end,
    })
end

local function DimText(parent, size, a)
    local fs = EllesmereUI.MakeFont(parent, size, nil, 1, 1, 1, a)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs:SetMaxLines(1)
    return fs
end

local function SmallButton(parent, w, text, onClick)
    local b = CreateFrame("Button", nil, parent)
    EllesmereUI.PanelPP.Size(b, w, 24)
    b:SetFrameLevel(parent:GetFrameLevel() + 3)
    EllesmereUI.MakeStyledButton(b, text, 11, EllesmereUI.WB_COLOURS, onClick)
    return b
end

-- Contents follow row._item (a drop repaints them).
local function AddDD(row, ctx, label, values, order, rel, relPoint, x, get, set)
    local mgr, Model = ctx.mgr, ctx.Model
    local dd = EllesmereUI.BuildDropdownControl(row, DD_W, row:GetFrameLevel() + 3, values, order,
        function()
            local it = row._item
            return get(it and mgr:IndexOf(it.key))
        end,
        function(v)
            local it = row._item
            if not it then return end
            Step(row, label, it.name, function() set(it.key, v) end)
        end)
    EllesmereUI.PanelPP.Point(dd, "RIGHT", rel, relPoint, x, 0)
    local lbl = DimText(row, 12, 0.5)
    lbl:SetPoint("RIGHT", dd, "LEFT", -GAP, 0)
    lbl:SetText(label)
    return dd, lbl
end

local function BuildRow(parent, user, ctx)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row:SetFrameLevel(parent:GetFrameLevel() + 2)
    local hl = row:CreateTexture(nil, "BACKGROUND")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.04)
    hl:Hide()

    local x = 8
    if user then
        for g = 1, 3 do
            local bar = row:CreateTexture(nil, "ARTWORK")
            bar:SetSize(10, 1)
            bar:SetPoint("LEFT", row, "LEFT", 8, (2 - g) * 3)
            bar:SetColorTexture(1, 1, 1, 0.35)
        end
        x = 24
    end
    local onBtn = CreateFrame("Button", nil, row)
    onBtn:SetSize(CB_W - 6, ROW_H)
    onBtn:SetPoint("LEFT", row, "LEFT", x, 0)
    onBtn:SetFrameLevel(row:GetFrameLevel() + 3)
    local onBox, _, _, applyOn = EllesmereUI.BuildCheckboxControl(onBtn, onBtn:GetFrameLevel() + 1)
    onBox:SetPoint("LEFT", onBtn, "LEFT", 0, 0)
    x = x + CB_W
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ICON, ICON)
    icon:SetPoint("LEFT", row, "LEFT", x, 0)
    local name = DimText(row, 13, 0.9)
    name:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    name:SetWidth(NAME_W)

    local right = -4
    local edit, del
    do
        del = SmallButton(row, DEL_W, EllesmereUI.L("Delete"), function()
            local it = row._item
            local ns = BagsNS()
            if not (it and ns and ns.AskDeleteCategory) then return end
            ns.AskDeleteCategory(it.key, function(remove)
                Step(row, EllesmereUI.L("Delete Category"), it.name, remove)
                EllesmereUI:RefreshPage(true)
            end)
        end)
        del:SetPoint("RIGHT", row, "RIGHT", right, 0)
        edit = SmallButton(row, EDIT_W, EllesmereUI.L("Edit"), function()
            if row._item then OpenEditor(row, row._item.key) end
        end)
        edit:SetPoint("RIGHT", del, "LEFT", -GAP, 0)
    end
    right = right - DEL_W - EDIT_W - GAP * 2

    local mgr, Model = ctx.mgr, ctx.Model
    local dd, prioLbl = AddDD(row, ctx, EllesmereUI.L("Priority"), ctx.prioValues, { 1, 2, 3, 4, 5 }, row, "RIGHT", right,
        function(idx) return idx and mgr:GetPriority(idx) or 3 end,
        function(key, v) mgr:SetCategoryPriority(key, v) end)
    local gbDD, gbLbl = AddDD(row, ctx, EllesmereUI.L("Group by"), ctx.gbValues, ctx.gbOrder, prioLbl, "LEFT", -12,
        function(idx) return Model.GroupByKey(idx and mgr:GetCategories()[idx].groupBy) end,
        function(key, v) mgr:SetCategoryGroupBy(key, Model.GroupByFromKey(v)) end)

    local rule = DimText(row, 12, 0.55)
    rule:SetPoint("LEFT", name, "RIGHT", 10, 0)
    rule:SetPoint("RIGHT", gbLbl, "LEFT", -12, 0)

    local function PaintOn(hover)
        local it = row._item
        if it then applyOn(not it.off, hover) end
    end
    onBtn:SetScript("OnEnter", function()
        hl:Show()
        PaintOn(true)
        local it = row._item
        if it and it.off then EllesmereUI.ShowWidgetTooltip(onBtn, it.specialBag and EllesmereUI.L("Turned off: its items fall through to the next match.") or OffTip(it.isUser)) end
    end)
    onBtn:SetScript("OnLeave", function()
        hl:Hide()
        PaintOn(false)
        EllesmereUI.HideWidgetTooltip()
    end)
    onBtn:SetScript("OnClick", function()
        local it = row._item
        if not (it and it.canOff) then return end
        local on = it.off
        Step(row, on and EllesmereUI.L("Turn Category On") or EllesmereUI.L("Turn Category Off"), it.name, function()
            mgr:SetCategoryEnabled(it.key, on)
        end)
        EllesmereUI:RefreshPage(true)
    end)

    row._paint = function()
        local it = row._item
        if not it then return end
        row._labelText = it.name
        del:SetShown(it.canDelete)
        edit:SetShown(not it.specialBag)
        dd:SetShown(not it.specialBag)
        prioLbl:SetShown(not it.specialBag)
        gbDD:SetShown(not it.specialBag)
        gbLbl:SetShown(not it.specialBag)
        rule:SetShown(not it.specialBag or it.off)
        onBtn:SetShown(it.canOff)
        PaintOn(false)
        if ctx.paintIcon then ctx.paintIcon(icon, it.icon) end
        name:SetText(it.name)
        local a = it.off and 0.45 or 1
        icon:SetAlpha(a)
        name:SetAlpha(a)
        rule:SetAlpha(a)
        if it.off then
            rule:SetText(EllesmereUI.L("(turned off)"))
        elseif it.itemList then
            rule:SetText(EllesmereUI.L("(item list)"))
        elseif it.rule == "" then
            rule:SetText(EllesmereUI.L("(no rule)"))
        else
            rule:SetText(Model.Escape(it.rule))
        end
        if dd._refreshLabel then dd._refreshLabel() end
        if gbDD._refreshLabel then gbDD._refreshLabel() end
    end
    row._dd, row._gbDD = dd, gbDD
    row:SetScript("OnEnter", function(self)
        if ctx.drag and ctx.drag.dragging then return end
        hl:Show()
        local it = self._item
        if it and it.off then
            EllesmereUI.ShowWidgetTooltip(rule, it.specialBag and EllesmereUI.L("Turned off: its items fall through to the next match.") or OffTip(it.isUser))
        elseif it and it.rule ~= "" then
            EllesmereUI.ShowWidgetTooltip(rule, Model.Escape(it.rule))
        end
    end)
    row:SetScript("OnLeave", function()
        hl:Hide()
        EllesmereUI.HideWidgetTooltip()
    end)
    return row
end

function EllesmereUI._BuildBagRuleCats(parent, y)
    local W = EllesmereUI.Widgets
    local _, h = W:SectionHeader(parent, EllesmereUI.L("RULE CATEGORIES"), y)
    y = y - h
    if EllesmereUI._prebuilding then return y end
    local ns, mgr = BagsNS(), Mgr()
    local Model = ns and ns.RuleEditorModel
    if not (mgr and Model and Model.OptionRows and EllesmereUI.BuildDropdownControl) then return y end

    local pad = EllesmereUI.CONTENT_PAD or 20
    local width = parent:GetWidth() - pad * 2
    local user, builtin = Model.OptionRows(mgr, Disabled())
    local items = OrderedItems(mgr, user, builtin)
    local gbValues, gbOrder = Model.GroupByChoices()
    local ctx = { mgr = mgr, Model = Model, prioValues = Model.PrioLabels(), paintIcon = ns.PaintCategoryIcon,
                  gbValues = gbValues, gbOrder = gbOrder, drag = { dragging = false } }

    local function Block(height)
        local f = CreateFrame("Frame", nil, parent)
        EllesmereUI.PanelPP.Size(f, width, height)
        EllesmereUI.PanelPP.Point(f, "TOPLEFT", parent, "TOPLEFT", pad, y)
        f._isSpacer = true
        y = y - height
        return f
    end

    local bar = Block(40)
    local hint = DimText(bar, 12, 0.45)
    hint:SetPoint("LEFT", bar, "LEFT", 8, 0)
    hint:SetText(#items > 0 and EllesmereUI.L("Drag to Reorder") or EllesmereUI.L("No rule categories yet."))
    local newBtn = SmallButton(bar, 110, EllesmereUI.L("+ New"), function() OpenEditor(bar, nil) end)
    newBtn:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    newBtn:SetEnabled(ns.OpenRuleEditor ~= nil)
    local exportBtn = SmallButton(bar, 90, EllesmereUI.L("Export all"), function()
        ns.ShowRuleCatExport()
    end)
    exportBtn:SetPoint("RIGHT", newBtn, "LEFT", -GAP, 0)
    exportBtn:SetEnabled(#user > 0)
    local importBtn = SmallButton(bar, 90, EllesmereUI.L("Import"), function()
        ns.ShowRuleCatImport({
            run = function(fn)
                local sv = _G.EllesmereUIDB
                -- undo writes the old assignments back into this table, so it must exist before the step
                if type(sv) == "table" and sv.bagItemAssignments == nil then sv.bagItemAssignments = {} end
                Step(bar, EllesmereUI.L("Import Categories"), false, fn)
            end,
            onDone = function() EllesmereUI:RefreshPage(true) end,
        })
    end)
    importBtn:SetPoint("RIGHT", exportBtn, "LEFT", -GAP, 0)
    importBtn:SetEnabled(true)

    local function SlotY(i) return -(i - 1) * ROW_H end
    local function AddRows(list, isUser, out)
        local host = Block(#list * ROW_H)
        for i = 1, #list do
            local r = BuildRow(host, isUser, ctx)
            r._item, r._slotY = list[i], SlotY(i)
            r:SetPoint("TOPLEFT", host, "TOPLEFT", 1, r._slotY)
            r:SetPoint("TOPRIGHT", host, "TOPRIGHT", -1, r._slotY)
            r._paint()
            out[i] = r
        end
        return host
    end

    local rows = {}
    if #items > 0 then
        local host = AddRows(items, true, rows)
        if EllesmereUI.AttachRowReorder and #items > 1 then
            local insLine = host:CreateTexture(nil, "OVERLAY", nil, 7)
            insLine:SetHeight(2)
            local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
            insLine:SetColorTexture(EG.r, EG.g, EG.b, 0.9)
            insLine:Hide()
            local moved
            EllesmereUI.AttachRowReorder(host, {
                rows = rows, items = items, itemH = ROW_H, slotY = SlotY,
                insLine = insLine, state = ctx.drag,
                refresh = function()
                    for i = 1, #rows do
                        rows[i]._item = items[i]
                        rows[i]._paint()
                    end
                end,
                onDragStart = function(r) moved = r._item and r._item.key end,
                onDrop = function(keys)
                    local key = moved
                    if not key then return end
                    local I = ns._bagsInternals
                    local clear = I and I.ClearGroupOrder
                    Step(host, EllesmereUI.L("Reorder Categories"), false, function()
                        Model.MoveUserCat(mgr, keys, key, clear)
                    end)
                    RefreshBags()
                    local nowUser, nowBuiltin = Model.OptionRows(mgr)
                    local present = {}
                    for _, list in ipairs({ nowUser, nowBuiltin }) do
                        for _, item in ipairs(list) do present[item.key] = true end
                    end
                    local now = {}
                    for _, cat in ipairs(mgr:GetCategories()) do
                        if present[cat._defaultName] then now[#now + 1] = cat._defaultName end
                    end
                    for i = 1, #keys do
                        if now[i] ~= keys[i] then
                            C_Timer.After(0, function() EllesmereUI:RefreshPage(true) end)
                            break
                        end
                    end
                end,
            })
        end
    end

    local restore = Block(36)
    local restoreBtn = SmallButton(restore, 200, EllesmereUI.L("Restore Built-in Categories"), function()
        Step(restore, EllesmereUI.L("Restore Built-in Categories"), false, function() mgr:RestoreBuiltinCategories() end)
        RefreshBags()
        EllesmereUI:RefreshPage(true)
    end)
    restoreBtn:SetPoint("LEFT", restore, "LEFT", 8, 0)
    restoreBtn:SetEnabled(mgr:HasDeletedBuiltins())

    local foot = Block(36)
    local note = DimText(foot, 12, 0.45)
    note:SetPoint("LEFT", foot, "LEFT", 8, 0)
    note:SetPoint("RIGHT", foot, "RIGHT", -8, 0)
    note:SetText(EllesmereUI.L("Higher priority wins; ties follow the sidebar order. Hand-assigned items always win."))

    local built, queued = Signature(items), false
    EllesmereUI.RegisterWidgetRefresh(function()
        local defaultLabel = Model.DefaultGroupByLabel()
        local relabel = gbValues.default ~= defaultLabel
        gbValues.default = defaultLabel
        for _, list in ipairs({ rows }) do
            for i = 1, #list do
                local dd, gbDD = list[i]._dd, list[i]._gbDD
                if relabel and gbDD and gbDD._invalidateMenu then gbDD._invalidateMenu() end
                if dd and dd._refreshLabel then dd._refreshLabel() end
                if gbDD and gbDD._refreshLabel then gbDD._refreshLabel() end
            end
        end
        if queued then return end
        local u, b = Model.OptionRows(mgr, Disabled())
        if Signature(OrderedItems(mgr, u, b)) ~= built then
            queued = true
            C_Timer.After(0, function() EllesmereUI:RefreshPage(true) end)
        end
    end)
    return y
end
