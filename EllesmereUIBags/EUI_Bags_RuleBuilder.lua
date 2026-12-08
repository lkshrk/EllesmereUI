if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)

local M = {}
ns.RuleBuilderModel = M
M.MAX_LEVEL = 3

local function Lookup(id) return ns.Rules and ns.Rules.Lookup(id) end

function M.Cond(id, arg, neg)
    return { k = "cond", id = id, arg = arg, neg = neg and true or false }
end

function M.Group(op, items, neg)
    return { k = "group", op = op or "and", items = items or {}, neg = neg and true or false }
end

function M.CanAddGroup(level) return level < M.MAX_LEVEL end

function M.IsNumeric(e)
    return e ~= nil and (e.kind == "num" or e.kind == "money" or (e.kind == "flag" and e.suffix ~= nil))
end

function M.OpOf(arg)
    if not arg then return "any" end
    if arg.lo then return "range" end
    return arg.op or "="
end

function M.DefaultArg(e)
    if e and e.kind == "enum" and e.values and e.values[1] then
        return { values = { tostring(e.values[1]):lower() } }
    end
    return nil
end

local function Fill(g, node, level, neg)
    local k = node.k
    if k == "not" then return node[1] ~= nil and Fill(g, node[1], level, not neg) end
    if k == "term" then
        local e = Lookup(node.id)
        if not e or (e.kind ~= "flag" and node.arg == nil) then return false end
        local c = M.Cond(e.id, node.arg, neg)
        if M.IsNumeric(e) then c.op = M.OpOf(node.arg) end
        g.items[#g.items + 1] = c
        return true
    end
    if k ~= "and" and k ~= "or" then return false end
    local target = g
    if neg or k ~= g.op then
        if not M.CanAddGroup(level) then return false end
        target = M.Group(k, {}, neg)
        g.items[#g.items + 1] = target
        level = level + 1
    end
    for i = 1, #node do
        if not Fill(target, node[i], level, false) then return false end
    end
    return true
end

-- Root group of the rule, or nil when the builder cannot show it
function M.FromAST(ast)
    local root = M.Group("and")
    if ast == nil then return root end
    if ast.k == "or" then root.op = "or" end
    if not Fill(root, ast, 1, false) then return nil end
    return root
end

-- ast (nil for an empty builder), ok (false while a condition is unfinished)
function M.ToAST(node)
    if node.k == "cond" then
        local e = Lookup(node.id)
        if not e or node.bad or (e.kind ~= "flag" and node.arg == nil) then return nil, false end
        local t = { k = "term", id = e.id, arg = node.arg }
        if node.neg then t = { k = "not", t } end
        return t, true
    end
    local list = {}
    for _, item in ipairs(node.items) do
        local a, ok = M.ToAST(item)
        if not ok then return nil, false end
        if a then list[#list + 1] = a end
    end
    if #list == 0 then return nil, true end
    local out = list[1]
    if #list > 1 then
        list.k = node.op
        out = list
    end
    if node.neg then out = { k = "not", out } end
    return out, true
end


-- ok, arg: the value box text read the way the rule text would read it
function M.ParseValue(e, op, s)
    s = type(s) == "string" and s:match("^%s*(.-)%s*$") or ""
    local kind = e.kind
    local numeric = M.IsNumeric(e)
    if numeric and op == "any" then
        if kind == "flag" then return true, nil end
        return false
    end
    if s == "" then return false end
    local q
    if numeric then
        q = e.id .. (op == "range" and " " or (op or "=")) .. s
    else
        q = e.id .. ":" .. s
    end
    local ok, ast = pcall(ns.Rules.Parse, q)
    if ok and ast and ast.k == "term" and ast.id == e.id and ast.arg then
        local arg = ast.arg
        if numeric and ((op == "range") ~= (arg.lo ~= nil)) then return false end
        return true, arg
    end
    if kind == "text" and not (s:find('"', 1, true) and s:find("'", 1, true)) then
        return true, { text = s:lower() }
    end
    return false
end

function M.Reparse(node)
    local e = Lookup(node.id)
    if not node.text then node.text = M.ValueText(e, node.arg) end
    local ok, arg = M.ParseValue(e, node.op, node.text)
    node.bad = not ok
    node.arg = ok and arg or nil
end

function M.ValueText(e, arg)
    if not arg then return "" end
    local Rules = ns.Rules
    if arg.lo then return Rules.ArgText(e, arg):sub(2) end
    if arg.op then return Rules.ArgText(e, arg):sub(#arg.op + 1) end
    local t = arg.text
    if e.kind == "text" and t and not t:find("^[\"']") and not t:find(",", 1, true) then return t end
    return (Rules.ArgText(e, arg):sub(2))
end

local I = ns._bagsInternals
if not I or I.broken then return end

local EUI = EllesmereUI
local ROW_H, INDENT, BAR_H = 30, 18, 30
local OPS = { "=", "!=", ">", ">=", "<", "<=" }

local Builder = {}
Builder.__index = Builder
ns.RuleBuilder = {}

local function Escape(s) return ns.RuleEditorModel.Escape(s) end
local function Unescape(s) return ns.RuleEditorModel.Unescape(s) end

local function ButtonEnter(self)
    self.bg:SetColorTexture(1, 1, 1, 0.12)
    if self.tip then EUI.ShowWidgetTooltip(self, self.tip) end
end

local function ButtonLeave(self)
    self.bg:SetColorTexture(1, 1, 1, 0.06)
    EUI.HideWidgetTooltip()
end

local function SmallButton(parent, w, text, tip)
    local b = CreateFrame("Button", nil, parent)
    EUI.PanelPP.Size(b, w, 24)
    b.bg = EUI.SolidTex(b, "BACKGROUND", 1, 1, 1, 0.06)
    b.bg:SetAllPoints()
    b.brd = EUI.MakeRoundedBorder(b, 1, 1, 1, 0.15)
    b.lbl = EUI.MakeFont(b, 12, nil, 1, 1, 1, 0.8)
    b.lbl:SetPoint("CENTER")
    b.lbl:SetText(text)
    b.tip = tip
    b:SetScript("OnEnter", ButtonEnter)
    b:SetScript("OnLeave", ButtonLeave)
    return b
end

local function Dropdown(B, parent, w, values, order, get, set)
    local dd, lbl = EUI.BuildDropdownControl(parent, w, parent:GetFrameLevel() + 2, values, order, get, set)
    EUI.PanelPP.Size(dd, w, 26)
    dd._euiLbl = lbl
    return ns.LiftMenu(dd, B.popup)
end

local function FillKeywords(values, order, onSelect)
    wipe(values)
    wipe(order)
    values._noLoc = true
    for e in ns.Rules.Keywords() do
        local g = e.group or EllesmereUI.L("Other")
        local key = "g:" .. g
        local v = values[key]
        if not v then
            v = { text = g, subnav = { order = {}, values = {}, onSelect = onSelect } }
            values[key] = v
            order[#order + 1] = key
        end
        local sn = v.subnav
        sn.order[#sn.order + 1] = e.id
        sn.values[e.id] = e.id
    end
end

local function PaintNot(row)
    local b, on = row.neg, row.node and row.node.neg
    local G = EUI.ELLESMERE_GREEN
    if on then
        b.lbl:SetTextColor(G.r, G.g, G.b, 1)
        b.brd:SetColor(G.r, G.g, G.b, 0.8)
    else
        b.lbl:SetTextColor(1, 1, 1, 0.35)
        b.brd:SetColor(1, 1, 1, 0.15)
    end
end

local function PaintBox(row)
    if row.node and row.node.bad then
        row.box._brd:SetColor(0.9, 0.2, 0.2, 0.9)
    else
        row.box._brd:SetColor(1, 1, 1, 0.12)
    end
end

function Builder:Changed()
    local ast, ok = M.ToAST(self.root)
    if self.onChange then self.onChange(ast, ok) end
end

function Builder:Queue()
    if self.queued then return end
    self.queued = true
    C_Timer.After(0, self.flush)
end

function Builder:NewCond()
    local first = ns.Rules.Keywords()()
    if not first then return nil end
    return M.Cond(first.id, M.DefaultArg(first))
end

function Builder:AddCond(g)
    local c = self:NewCond()
    if not c then return end
    g.items[#g.items + 1] = c
    self:Layout()
    self:Changed()
end

function Builder:AddGroup(g, level)
    local c = self:NewCond()
    if not c or not M.CanAddGroup(level) then return end
    g.items[#g.items + 1] = M.Group(g.op == "and" and "or" or "and", { c })
    self:Layout()
    self:Changed()
end

function Builder:Remove(row)
    local items = row.parent and row.parent.items
    if not items then return end
    for i = 1, #items do
        if items[i] == row.node then
            table.remove(items, i)
            break
        end
    end
    self:Layout()
    self:Changed()
end

function Builder:ToggleOp(g)
    if not g then return end
    g.op = g.op == "and" and "or" or "and"
    self:Layout()
    self:Changed()
end

function Builder:SetKeyword(node, id)
    local e = node and Lookup(id)
    if not e then return end
    node.id, node.arg, node.op, node.text, node.bad = e.id, M.DefaultArg(e), nil, nil, false
    self:Queue()
    self:Changed()
end

function Builder:Reparse(node) M.Reparse(node) end

function Builder:SetOp(node, op)
    if not node then return end
    node.op = op
    self:Reparse(node)
    self:Queue()
    self:Changed()
end

function Builder:SetEnum(node, v)
    if not node or v == "_multi" then return end
    node.arg = { values = { v } }
    self:Changed()
end

function Builder:SetValueText(row, raw)
    local node = row.node
    if not node then return end
    node.text = Unescape(raw)
    self:Reparse(node)
    PaintBox(row)
    self:Changed()
end

function Builder:Row(i)
    local row = self.rows[i]
    if row then return row end
    local B = self
    row = CreateFrame("Frame", nil, self.child)
    row:SetSize(self.w, ROW_H)

    row.conn = SmallButton(row, 40, "", EllesmereUI.L("Click to switch between AND and OR."))
    row.conn:SetScript("OnClick", function() B:ToggleOp(row.parent) end)
    row.neg = SmallButton(row, 40, EllesmereUI.L("NOT"), EllesmereUI.L("Match items that do not meet this."))
    row.neg:SetPoint("LEFT", row.conn, "RIGHT", 4, 0)
    row.neg:SetScript("OnClick", function()
        local n = row.node
        if not n then return end
        n.neg = not n.neg
        PaintNot(row)
        B:Changed()
    end)

    row.kwValues, row.kwOrder = {}, {}
    row.kwSelect = function(id) B:SetKeyword(row.node, id) end
    row.kw = Dropdown(self, row, 170, row.kwValues, row.kwOrder,
        function() return row.node and row.node.id end, function() end)
    row.kw:SetPoint("LEFT", row.neg, "RIGHT", 4, 0)

    row.opValues, row.opOrder = { _noLoc = true }, {}
    row.op = Dropdown(self, row, 90, row.opValues, row.opOrder,
        function() return row.node and row.node.op end, function(v) B:SetOp(row.node, v) end)
    row.op:SetPoint("LEFT", row.kw, "RIGHT", 4, 0)

    row.box = ns.MakeRuleBox(row, 130, 26, ns.Rules.MAX_LEN)
    row.box:SetScript("OnTextChanged", function(box, userInput)
        if userInput then B:SetValueText(row, box:GetText()) end
    end)

    row.enValues, row.enOrder = { _noLoc = true }, {}
    row.enum = Dropdown(self, row, 180, row.enValues, row.enOrder, function()
        local a = row.node and row.node.arg
        local v = a and a.values
        if not v then return nil end
        return #v > 1 and "_multi" or v[1]
    end, function(v) B:SetEnum(row.node, v) end)
    row.enum:SetPoint("LEFT", row.kw, "RIGHT", 4, 0)

    row.title = EUI.MakeFont(row, 12, nil, 1, 1, 1, 0.6)
    row.title:SetPoint("LEFT", row.neg, "RIGHT", 10, 0)
    row.title:SetText(EllesmereUI.L("Group"))
    row.addCond = SmallButton(row, 100, EllesmereUI.L("+ Condition"))
    row.gop = SmallButton(row, 40, "", EllesmereUI.L("Click to switch between AND and OR."))
    row.gop:SetPoint("LEFT", row.title, "RIGHT", 8, 0)
    row.gop:SetScript("OnClick", function() B:ToggleOp(row.node) end)
    row.addCond:SetPoint("LEFT", row.gop, "RIGHT", 8, 0)
    row.addCond:SetScript("OnClick", function() B:AddCond(row.node) end)
    row.addGroup = SmallButton(row, 80, EllesmereUI.L("+ Group"))
    row.addGroup:SetPoint("LEFT", row.addCond, "RIGHT", 4, 0)
    row.addGroup:SetScript("OnClick", function() B:AddGroup(row.node, row.level + 1) end)

    row.remove = SmallButton(row, 24, "x", EllesmereUI.L("Remove"))
    row.remove:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.remove:SetScript("OnClick", function() B:Remove(row) end)

    self.rows[i] = row
    return row
end

function Builder:BindCond(row, node)
    local e = Lookup(node.id)
    local kind = e and e.kind
    local numeric = M.IsNumeric(e)
    if row.kwGen ~= self.kwGen then
        FillKeywords(row.kwValues, row.kwOrder, row.kwSelect)
        row.kwGen = self.kwGen
        row.kw._invalidateMenu()
    end
    row.kw._euiLbl:SetText(node.id or "")

    if numeric then
        if not node.op then node.op = node.arg and M.OpOf(node.arg) or (kind == "flag" and "any" or ">=") end
        if row.opSig ~= kind then
            local vals, order = row.opValues, row.opOrder
            wipe(order)
            if kind == "flag" then
                order[1] = "any"
                vals.any = EllesmereUI.L("any level")
            end
            for _, op in ipairs(OPS) do
                order[#order + 1] = op
                vals[op] = op
            end
            if kind ~= "money" then
                order[#order + 1] = "range"
                vals.range = EllesmereUI.L("between")
            end
            row.opSig = kind
            row.op._invalidateMenu()
        else
            row.op._refreshLabel()
        end
    end
    row.op:SetShown(numeric)

    local boxed = (numeric and node.op ~= "any") or kind == "text" or kind == "id"
    row.box:SetShown(boxed)
    if boxed then
        row.box:ClearAllPoints()
        row.box:SetPoint("LEFT", numeric and row.op or row.kw, "RIGHT", 4, 0)
        row.box:SetText(Escape(node.text or M.ValueText(e, node.arg)))
        PaintBox(row)
    end

    row.enum:SetShown(kind == "enum")
    if kind == "enum" then
        local vals, order = row.enValues, row.enOrder
        local cur = node.arg and node.arg.values
        vals._multi = cur and table.concat(cur, ", ") or ""
        if row.enSig ~= e.id then
            wipe(order)
            for i, name in ipairs(e.values) do
                local v = tostring(name):lower()
                order[i] = v
                vals[v] = v
            end
            row.enSig = e.id
            row.enum._invalidateMenu()
        else
            row.enum._refreshLabel()
        end
    end
end

function Builder:Bind(row, node, parent, index, level)
    row.node, row.parent, row.level = node, parent, level
    row.conn:ClearAllPoints()
    row.conn:SetPoint("LEFT", row, "LEFT", (level - 1) * INDENT, 0)
    row.conn.lbl:SetText(parent.op == "or" and EllesmereUI.L("OR") or EllesmereUI.L("AND"))
    row.conn:SetShown(index > 1)
    PaintNot(row)
    local isGroup = node.k == "group"
    row.title:SetShown(isGroup)
    row.gop:SetShown(isGroup)
    if isGroup then row.gop.lbl:SetText(node.op == "or" and EllesmereUI.L("OR") or EllesmereUI.L("AND")) end
    row.addCond:SetShown(isGroup)
    row.addGroup:SetShown(isGroup and M.CanAddGroup(level + 1))
    row.kw:SetShown(not isGroup)
    if isGroup then
        row.op:Hide()
        row.box:Hide()
        row.enum:Hide()
    else
        self:BindCond(row, node)
    end
end

function Builder:Walk(g, level, y)
    for i, node in ipairs(g.items) do
        self.n = self.n + 1
        local row = self:Row(self.n)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.child, "TOPLEFT", 0, -y)
        self:Bind(row, node, g, i, level)
        row:Show()
        y = y + ROW_H
        if node.k == "group" then y = self:Walk(node, level + 1, y) end
    end
    return y
end

function Builder:Layout()
    self.queued = false
    self.n = 0
    local y = self:Walk(self.root, 1, 0)
    for i = self.n + 1, #self.rows do
        local row = self.rows[i]
        row:Hide()
        row.node, row.parent = nil, nil
    end
    self.child:SetHeight(math.max(1, y))
    if self.updateThumb then self.updateThumb() end
    self.addGroup:SetShown(M.CanAddGroup(1))
end

-- false when the rule is unsupported; the builder keeps its old rule then
function Builder:SetAST(ast)
    local root = M.FromAST(ast)
    if not root then return false end
    self.root = root
    self.kwGen = self.kwGen + 1
    self:Layout()
    return true
end

function Builder:ClearFocus()
    for i = 1, #self.rows do self.rows[i].box:ClearFocus() end
end

-- onChange(ast, ok) runs after every edit; popup lifts the dropdown menus above it
function ns.RuleBuilder.Attach(parent, onChange, popup, w, h)
    local B = setmetatable({ rows = {}, onChange = onChange, popup = popup, w = w - 14, kwGen = 0,
                             root = M.Group("and") }, Builder)
    B.flush = function() if B.queued then B:Layout() end end
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    B.frame = f
    local sf = CreateFrame("ScrollFrame", nil, f)
    sf:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, BAR_H)
    B.child = CreateFrame("Frame", nil, sf)
    B.child:SetSize(B.w, 1)
    sf:SetScrollChild(B.child)
    B.updateThumb = EUI.AttachSmoothScrollbar(sf, { step = ROW_H, child = B.child })
    B.addCond = SmallButton(f, 110, EllesmereUI.L("+ Condition"))
    B.addCond:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 2)
    B.addCond:SetScript("OnClick", function() B:AddCond(B.root) end)
    B.addGroup = SmallButton(f, 90, EllesmereUI.L("+ Group"))
    B.addGroup:SetPoint("LEFT", B.addCond, "RIGHT", 6, 0)
    B.addGroup:SetScript("OnClick", function() B:AddGroup(B.root, 1) end)
    f:Hide()
    return B
end
