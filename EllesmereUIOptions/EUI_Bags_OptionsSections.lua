if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_OptionsSections.lua: the sections the Bags and Bank pages share; every control reads and writes through ctx.

if not EllesmereUI._ModuleNS["EllesmereUIBags"] then return end

local CreateFrame = EllesmereUI._Pool.CreateFrame
local BagsNS = EllesmereUI._ModuleNS["EllesmereUIBags"]

local Sections = {}
EllesmereUI._BagsSections = Sections

Sections.HEADERS = {
    layout = "LAYOUT",
    categories = "CATEGORIES",
    grid = "DISPLAY (GRID / COMPACT)",
    list = "DISPLAY (LIST)",
    extras = "EXTRAS",
}

local function ResetAndRefreshBagLayout()
    local bags = _G.EUI_Bags
    if not bags then return end
    bags._asCols = nil
    bags._asMaxGridW = nil
    bags._asMaxH = nil
    bags._compactCols, bags._compactW = nil, nil
    if bags.RefreshInventory then bags:RefreshInventory() end
end

local function ResetLayout(ctx)
    if ctx.win == "bank" then ctx.refresh() else ResetAndRefreshBagLayout() end
end

-- slot size / spacing: the sliders fire every step while dragging,
-- so the windows lay out once per frame at most
local relayoutQueued = false
local function Relayout()
    relayoutQueued = false
    ResetAndRefreshBagLayout()
    BagsNS.RefreshOpenBank()
end
local function RelayoutSoon()
    if relayoutQueued then return end
    relayoutQueued = true
    C_Timer.After(0, Relayout)
end

-- "grid" | "list" | "compact" (any other saved value reads as Grid)
local function DisplayValue(ctx)
    local m = ctx.get("bagDisplayMode")
    return (m == "list" or m == "compact") and m or "grid"
end

-- BLANK keeps the Bags page's pairing; the bank flows its cells two per row.
local BLANK = {}
local function Cell(cfg, only, post) return { cfg = cfg, only = only, post = post } end

local function Flow(parent, y, ctx, cells)
    local W = EllesmereUI.Widgets
    local list = {}
    for _, c in ipairs(cells) do
        if c == BLANK then
            if ctx.win == "bags" then list[#list + 1] = c end
        elseif not c.only or c.only == ctx.win then
            list[#list + 1] = c
        end
    end
    local h
    for i = 1, #list, 2 do
        local a, b = list[i], list[i + 1]
        if b == BLANK then b = nil end
        local row
        row, h = W:DualRow(parent, y, a.cfg, b and b.cfg or EllesmereUI.BlankRowCfg()); y = y - h
        if a.post then a.post(row._leftRegion) end
        if b and b.post then b.post(row._rightRegion) end
    end
    return y
end

local B = {}

-------------------------------------------------------------------------------
--  LAYOUT
-------------------------------------------------------------------------------
function B.layout(parent, y, ctx)
    local W = EllesmereUI.Widgets
    local G, S = ctx.get, ctx.set
    local bank = ctx.win == "bank"
    local h, _
    _, h = W:SectionHeader(parent, Sections.HEADERS.layout, y); y = y - h
    local top = y

    local isList = DisplayValue(ctx) == "list"
    -- Slot Size, Slot Spacing and Slot Background grey out while every window they size uses List
    local function NoSlotGrid()
        if DisplayValue(ctx) ~= "list" then return false end
        if bank or not BagsNS.IsBankSynced("layout") then return true end
        return BagsNS.BankGet("bagDisplayMode") == "list"
    end
    local NO_SLOT_GRID = bank and "This option requires the Grid or Compact display"
        or "This option requires the Grid or Compact display in the bags or the bank"

    local cells = {
        Cell({ type="dropdown", text=bank and "Bank Display" or "Bag Style", undoReload=true,
          values = { grid="Grid", list="List", compact="Compact" },
          order  = { "grid", "list", "compact" },
          getValue=function() return DisplayValue(ctx) end,
          setValue=function(v)
              if v == DisplayValue(ctx) then return end
              S("bagDisplayMode", v)
              -- the Bags page's slot rows grey by the bank's display
              if bank then EllesmereUI:InvalidateModulePageCache("EllesmereUIBags") end
              EllesmereUI:RefreshPage(true)
              EllesmereUI:ShowConfirmPopup({
                  title       = "Reload Required",
                  message     = bank and "Bank display changed. A UI reload is needed to apply."
                      or "Bag display changed. A UI reload is needed to apply.",
                  confirmText = "Reload Now",
                  cancelText  = "Later",
                  reload      = true,
              })
          end }),
        Cell({ type="dropdown", text="Default Selected Bag",
          values = { all="All Items", onebag="OneBag", multibag="MultiBag" },
          order  = { "all", "onebag", "multibag" },
          getValue=function()
              local t = G("bagDefaultBagType")
              if t == "all" or t == "onebag" or t == "multibag" then return t end
              return G("bagDefaultOneBag") and "onebag" or "all"
          end,
          setValue=function(v)
              S("bagDefaultBagType", v)
              if _G.EUI_Bags and _G.EUI_Bags:IsVisible() and _G.EUI_Bags.RefreshInventory then
                  _G.EUI_Bags:RefreshInventory()
              end
              EllesmereUI:RefreshPage()
          end }, "bags"),
        Cell({ type="slider", text="Window Scale", min=50, max=150, step=5,
          getValue=function() return math.floor((G("bagScale") or 1) * 100 + 0.5) end,
          setValue=function(v)
              BagsNS.SetBagScale(v / 100, ctx.win)
              -- Auto-Size's caps are in the window's scale
              RelayoutSoon()
          end }, nil, function(rgn)
            -- Anchor to Corner, in every display (on unless turned off), and the corner each window holds (unset = nearest)
            local p = EllesmereUI._bagsDB.profile
            local function CornerRow(label, key, anchorOn)
                return { type="dropdown", label=label, ddWidth=150,
                  tooltip="The corner this window grows and shrinks toward. Nearest picks the screen corner closest to it.",
                  values={ nearest="Nearest", TOPLEFT="Top Left", TOPRIGHT="Top Right",
                           BOTTOMLEFT="Bottom Left", BOTTOMRIGHT="Bottom Right" },
                  order={ "nearest", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" },
                  disabled=function() return not anchorOn() end,
                  disabledTooltip="Anchor to Corner",
                  get=function() return p[key] or "nearest" end,
                  set=function(v)
                      p[key] = v ~= "nearest" and v or nil
                      BagsNS.WindowCornerChanged()
                  end }
            end
            local rows = {
                { type="toggle", label="Anchor to Corner",
                  tooltip="Windows grow and shrink toward a screen corner: their nearest, or the one set below.",
                  get=function() return G("bagAnchorCorner") ~= false end,
                  set=function(v)
                      S("bagAnchorCorner", v and true or false)
                      BagsNS.WindowCornerChanged()
                  end },
            }
            if not bank then
                rows[#rows + 1] = CornerRow("Bags Corner", "bagCornerPoint", function() return G("bagAnchorCorner") ~= false end)
                rows[#rows + 1] = CornerRow("Bank Corner", "bankCornerPoint",
                    function() return BagsNS.BankGet("bagAnchorCorner") ~= false end)
            end
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Window Options",
                rows = rows,
            })
        end),
        -- Unset reads the retired Allow Windows Over Bags (BagFrameStrata)
        Cell({ type="dropdown", text="Frame Strata",
          tooltip="Higher strata draw above other windows.",
          values = EllesmereUI.FRAME_STRATA_LABELS,
          order = EllesmereUI.FRAME_STRATA_ORDER_BASE,
          getValue=function() return BagsNS.BagFrameStrata() end,
          setValue=function(v)
              S("bagFrameStrata", v)
              if _G.EUI_Bags and _G.EUI_Bags.ApplyWindowLayering then
                  _G.EUI_Bags:ApplyWindowLayering()
              end
          end }, "bags"),
        Cell({ type="slider", text="Slot Size", min=24, max=56, step=1,
          disabled=NoSlotGrid, disabledTooltip=NO_SLOT_GRID,
          getValue=function() return G("bagSlotSize") or 34 end,
          setValue=function(v)
              S("bagSlotSize", v)
              RelayoutSoon()
          end }),
        Cell({ type="slider", text="Slot Spacing", min=0, max=12, step=1,
          disabled=NoSlotGrid, disabledTooltip=NO_SLOT_GRID,
          getValue=function() return G("bagSlotSpacing") or 4 end,
          setValue=function(v)
              S("bagSlotSpacing", v)
              RelayoutSoon()
          end }),
    }
    -- The List display has no Auto-Size to Fit (its rows take the grip-set width)
    if not isList then
        local closeText = bank and "Resets when you close the bank." or "Resets when you close the bags."
        cells[#cells + 1] = Cell({ type="toggle", text="Auto-Size to Fit",
          -- WoW Forever and the Compact display fit the content, with no normal-size floor
          tooltip=(EllesmereUI.IS_FOREVER or G("bagDisplayMode") == "compact")
              and ("Grows the window to fit the active tab. " .. closeText)
              or ("Grows the window to fit the active tab, never below your normal size. " .. closeText),
          getValue=function() return G("bagAutoSize") == true end,
          setValue=function(v)
              S("bagAutoSize", v)
              ResetLayout(ctx)
              EllesmereUI:RefreshPage()  -- the Auto-Size cog follows it
          end }, nil, function(rgn)
            -- Shrink (follow the active tab down while open) and Max Height, the
            -- height cap as a share of the screen. Unset keeps the built-in 95%
            -- (and, outside WoW Forever and the Compact display, the normal-size
            -- floor); a set value wins over both.
            EllesmereUI.BuildInlineCog(rgn, {
                disabled = function() return G("bagAutoSize") ~= true end,
                disabledTooltip = "Auto-Size to Fit",
                title = "Auto-Size Options",
                rows = {
                    { type="toggle", label="Shrink",
                      tooltip="Also shrinks the window when the active tab needs less room.",
                      get=function() return G("bagAutoSizeShrink") == true end,
                      set=function(v)
                          -- the bank's own value is never nil: nil follows the bags
                          S("bagAutoSizeShrink", v and true or (bank and false or nil))
                          ResetLayout(ctx)
                      end },
                    { type="slider", label="Max Height (% of Screen)", min=30, max=95, step=5,
                      get=function() return G("bagAutoSizeMaxPct") or 95 end,
                      set=function(v)
                          -- the top of the range is the built-in cap: nothing saved
                          S("bagAutoSizeMaxPct", (v < 95 or bank) and v or nil)
                          RelayoutSoon()  -- the slider fires every step while dragging
                      end },
                },
            })
        end)
    end
    -- background color/opacity and slot background, each window by its own settings
    local function ApplyBackgrounds()
        local bags, bankF = _G.EUI_Bags, _G.EUI_BankFrame
        if bags then BagsNS.ApplyWindowBackground(bags.bg, bags.bgOverlay, bags._win) end
        if bankF then BagsNS.ApplyWindowBackground(bankF.bg, bankF.bgOverlay, bankF._win) end
    end
    -- The tint and its Gradient (the parent's gradient swatch): from the tint
    -- (its Start) to the Gradient color.
    cells[#cells + 1] = Cell({ type="multiSwatch", text="Background Color",
        swatches = {
            { tooltip = "Gradient", hasAlpha = true,
              getValue = function()
                  -- An end opacity never picked is the tint's, as the runtime draws it.
                  local c = G("bagBgColor")
                  local sa = c and c.a or 0.25
                  local gc = G("bagBgGradientColor")
                  if gc then return gc.r, gc.g, gc.b, gc.a or sa end
                  return 0.20, 0.20, 0.80, sa
              end,
              setValue = function(r, g, b, a)
                  S("bagBgGradientColor", { r = r, g = g, b = b, a = a })
                  ApplyBackgrounds()
              end,
              gradientPicker = EllesmereUI.GradientPickerKeys(ctx.profile, "bagBgGradientEnabled", "bagBgGradientDir",
                  ApplyBackgrounds, {
                      start = function()
                          local c = G("bagBgColor")
                          if c then return c.r, c.g, c.b, c.a or 0.25 end
                          return 0, 0, 0, 0.25
                      end,
                      setStart = function(r, g, b, a)
                          S("bagBgColor", { r = r, g = g, b = b, a = a })
                          ApplyBackgrounds()
                      end,
                      startHasAlpha = true,
                      snapshot = function()
                          return EllesmereUI.KeySnapshot(ctx.profile(), ApplyBackgrounds, "bagBgGradientEnabled",
                              "bagBgGradientDir", "bagBgGradientColor", "bagBgColor")
                      end,
                  }) },
            { tooltip = "Background Color", hasAlpha = true,
              getValue = function()
                  local c = G("bagBgColor")
                  if c then return c.r, c.g, c.b, c.a or 0.25 end
                  return 0, 0, 0, 0.25
              end,
              setValue = function(r, g, b, a)
                  S("bagBgColor", { r = r, g = g, b = b, a = a })
                  ApplyBackgrounds()
              end },
        } })
    cells[#cells + 1] = Cell({ type="slider", text="Background Opacity", min=0, max=100, step=5,
        getValue=function() return G("bagBgOpacity") or 100 end,
        setValue=function(v)
            S("bagBgOpacity", v)
            ApplyBackgrounds()
        end })
    cells[#cells + 1] = Cell({ type="colorpicker", text="Slot Background", hasAlpha=true,
        disabled=NoSlotGrid, disabledTooltip=NO_SLOT_GRID,
        getValue=function()
            local c = G("bagSlotBgColor")
            if c then return c.r, c.g, c.b, c.a or 1 end
            return 1, 1, 1, 1
        end,
        setValue=function(r, g, b, a)
            S("bagSlotBgColor", { r = r, g = g, b = b, a = a })
            -- the picker fires every frame while dragging: retint, don't re-lay out
            BagsNS.RetintSlotBackgrounds()
        end })
    -- Last: other characters' bags and banks, from the Syndicator addon, so
    -- the toggle is greyed out without it. Account-wide
    local Offline = BagsNS and BagsNS.Offline
    if Offline then
        cells[#cells + 1] = Cell({ type="toggle", text="Offline (Alt) Bags & Bank",
          tooltip=EllesmereUI.IS_FOREVER
              and "Shows your other characters' bags, bank and gold from Syndicator. Use the person button by the bags or bank title to see another character's bags or bank, and the Bank icon in the bags header for their bank, from anywhere. Applies to all characters."
              or "Shows your other characters' bags, bank and gold, and the warband bank, from Syndicator. Use the person button by the bags or bank title to see another character's bags or bank, and the Bank icon in the bags header for their bank or the warband bank, from anywhere. Applies to all characters.",
          disabled=function() return not Offline.Available() end,
          disabledTooltip="This option requires the addon \"Syndicator\" to track all your character's bags. Please install it to enable this setting.",
          rawTooltip=true,
          getValue=function() return Offline.Enabled() end,
          setValue=function(v) Offline.Set("bagOfflineBank", v) end }, "bags")
    end
    return Flow(parent, y, ctx, cells), top
end

-------------------------------------------------------------------------------
--  CATEGORIES
-------------------------------------------------------------------------------
function B.categories(parent, y, ctx)
    local W = EllesmereUI.Widgets
    local G, S = ctx.get, ctx.set
    local bank = ctx.win == "bank"
    local h, _
    _, h = W:SectionHeader(parent, Sections.HEADERS.categories, y); y = y - h
    local top = y

    local cells = {}
    local function Add(cfg, only, post) cells[#cells + 1] = Cell(cfg, only, post) end

    Add({ type="toggle", text="Hide 'Add Category' Tab",
      getValue=function() return G("bagHideAddCategory") or false end,
      setValue=function(v)
          S("bagHideAddCategory", v)
          ctx.refresh()
      end })
    Add({ type="toggle", text=EllesmereUI.IS_FOREVER and "Separate Sets in Bank" or "Separate Sets in Bank & Warbank",
      tooltip="Off nests the sets under Item Set Gear.",
      disabled=function() return G("bagSplitSetGearBySet") ~= true end,
      disabledTooltip="Split Set Gear by Set",
      getValue=function() return G("bagSetSectionsSeparate") ~= false end,
      setValue=function(v)
          S("bagSetSectionsSeparate", v and true or false)
          ctx.refresh()
      end }, "bank")
    cells[#cells + 1] = BLANK

    -- Category Title Size (also on the Fonts page) | Hide Sidebar Icons When Collapsed
    Add({ type="slider", text="Category Title Size", min=8, max=16, step=1,
      getValue=function() return G("bagCatTitleSize") or 11 end,
      setValue=function(v)
          S("bagCatTitleSize", v)
          ctx.refresh()
      end }, "bags")
    Add({ type="toggle", text="Hide Sidebar Icons When Collapsed",
      tooltip="Expand the collapsed sidebar from the Inventory title.",
      getValue=function() return G("bagHideSidebarIconsCollapsed") == true end,
      setValue=function(v)
          S("bagHideSidebarIconsCollapsed", v and true or false)
          ctx.refresh()
      end })

    -- Nest by Expansion (the bags': in the customization panel) | Keep Layout While Taking Items Out (the List display
    -- keeps no category places to hold)
    if DisplayValue(ctx) ~= "list" then
        Add({ type="toggle", text="Nest by Expansion",
          tooltip="Only applies to the OneBank and OneWarbank views.",
          getValue=function() return G("bagNestByExpansion") == true end,
          setValue=function(v)
              S("bagNestByExpansion", v and true or false)
              ctx.refresh()
              EllesmereUI:RefreshPage()
          end }, "bank")
        Add({ type="toggle", text="Keep Layout While Taking Items Out",
          tooltip=bank and "Freed slots stay empty until you close the bank, sort or change the view."
              or "Freed slots stay empty until you close the bags, sort or change the view.",
          disabled=bank and function()
              return not (G("bagNestByExpansion") or G("bankGroupByCategory"))
          end or nil,
          disabledTooltip=bank and "Turn on Nest by Expansion or Group by Category first." or nil,
          getValue=function() return G("bagHoldLayout") == true end,
          setValue=function(v)
              S("bagHoldLayout", v and true or false)
              ctx.refresh()
          end })
    end
    return Flow(parent, y, ctx, cells), top
end
-------------------------------------------------------------------------------
--  DISPLAY (GRID / COMPACT)
-------------------------------------------------------------------------------
function B.grid(parent, y, ctx)
    if DisplayValue(ctx) == "list" then return y end
    local W = EllesmereUI.Widgets
    local G, S = ctx.get, ctx.set
    local h, _
    _, h = W:SectionHeader(parent, Sections.HEADERS.grid, y); y = y - h
    local top = y

    -- Show Item Level: Never / Default Colors / Custom Colored (+ the Gear
    -- Track Rank cog and an inline swatch left of it, live only under
    -- Custom Colored) | Item Level Text Size. A view over the saved keys:
    -- showItemlevelInBags (false = Never) and itemlevelUseCustomColor
    -- (Custom Colored); viewing the page writes nothing.
    local function IlvlMode()
        if G("showItemlevelInBags") == false then return "never" end
        return G("itemlevelUseCustomColor") and "custom" or "default"
    end
    local cells = {
        Cell({ type="dropdown", text="Show Item Level",
          values={ never = "Never", default = "Default Colors", custom = "Custom Colored" },
          order={ "never", "default", "custom" },
          getValue=IlvlMode,
          setValue=function(v)
              S("showItemlevelInBags", v ~= "never")
              if v ~= "never" then S("itemlevelUseCustomColor", v == "custom") end
              -- The first Custom Colored pick starts from white.
              if v == "custom" and not G("itemlevelCustomColor") then
                  S("itemlevelCustomColor", { r = 1, g = 1, b = 1 })
              end
              ctx.refresh()
              EllesmereUI:RefreshPage()  -- the swatch's and the cog's disabled states
          end }, nil, function(rgn)
            -- the cog nearest the control (Show Gear Track Rank, live while item
            -- levels show: the rank only renders beside them), then the Custom
            -- Colored swatch left of it
            EllesmereUI.BuildInlineCog(rgn, {
                disabled = function() return G("showItemlevelInBags") == false end,
                disabledTooltip = "Show Item Level",
                title = "Item Level Options",
                rows = {
                    { type="toggle", label="Show Gear Track Rank",
                      get=function() return G("bagShowTrackRank") or false end,
                      set=function(v)
                          S("bagShowTrackRank", v)
                          ctx.refresh()
                      end },
                },
            })

            if EllesmereUI._prebuilding then return end
            local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(rgn, rgn:GetFrameLevel() + 5,
                function()
                    local c = G("itemlevelCustomColor")
                    if c then return c.r, c.g, c.b, 1 end
                    return 1, 1, 1, 1
                end,
                function(r, g, b)
                    S("itemlevelCustomColor", { r = r, g = g, b = b })
                    ctx.refresh()
                end, false, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
            local swatchBlock = CreateFrame("Frame", nil, swatch)
            swatchBlock:SetAllPoints()
            swatchBlock:SetFrameLevel(swatch:GetFrameLevel() + 10)
            swatchBlock:EnableMouse(true)
            swatchBlock:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(swatch, EllesmereUI.DisabledTooltip("This option requires Show Item Level to be set to Custom Colored"))
            end)
            swatchBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            local function UpdateIlvlSwatch()
                local off = IlvlMode() ~= "custom"
                swatch:SetAlpha(off and 0.3 or 1)
                swatchBlock:SetShown(off)
            end
            UpdateIlvlSwatch()
            EllesmereUI.RegisterWidgetRefresh(UpdateIlvlSwatch)
            EllesmereUI.RegisterWidgetRefresh(updateSwatch)
        end),
        Cell({ type="slider", text="Item Level Text Size", min=8, max=16, step=1,
          getValue=function() return G("itemlevelFontSize") or 12 end,
          setValue=function(v)
              S("itemlevelFontSize", v)
              BagsNS.EachWindowFrame("RefreshTextSizes")
          end }, "bags"),

        -- Show BoE / Warbound Text (+ inline cog: Text Size) | Item Count Text Size
        Cell({ type="toggle", text="Show BoE / Warbound Text",
          getValue=function() return G("bagDisplayBindType") end,
          setValue=function(v)
              S("bagDisplayBindType", v)
              BagsNS.EachWindowFrame("RefreshInventory")
              EllesmereUI:RefreshPage()  -- refresh the cog's disabled state
          end }, nil, function(rgn)
            if ctx.win == "bank" then return end
            EllesmereUI.BuildInlineCog(rgn, {
                chain = false,
                disabled = function() return not G("bagDisplayBindType") end,
                disabledTooltip = "Show BoE / Warbound Text",
                title = "BoE / Warbound Text Options",
                rows = {
                    { type="slider", label="Text Size", min=8, max=16, step=1,
                      get=function() return G("bagBindTypeFontSize") or 11 end,
                      set=function(v)
                          S("bagBindTypeFontSize", v)
                          BagsNS.EachWindowFrame("RefreshTextSizes")
                      end },
                },
            })
        end),
        Cell({ type="slider", text="Item Count Text Size", min=8, max=16, step=1,
          tooltip="Also applies to keystone levels and dungeon abbreviations.",
          getValue=function() return G("bagCountFontSize") or 11 end,
          setValue=function(v)
              S("bagCountFontSize", v)
              BagsNS.EachWindowFrame("RefreshTextSizes")
          end }, "bags"),

        -- Show Set Name on Gear (+ inline cog: Text Size; the bags' and the
        -- bank's slot buttons)
        Cell({ type="toggle", text="Show Set Name on Gear",
          getValue=function() return G("bagShowSetGearName") == true end,
          setValue=function(v)
              S("bagShowSetGearName", v)
              if _G.EUI_Bags and _G.EUI_Bags.UpdateSetEventRegistration then _G.EUI_Bags.UpdateSetEventRegistration() end
              BagsNS.EachWindowFrame("RefreshInventory")
              EllesmereUI:RefreshPage()  -- refresh the cog's disabled state
          end }, nil, function(rgn)
            if ctx.win == "bank" then return end
            EllesmereUI.BuildInlineCog(rgn, {
                chain = false,
                disabled = function() return G("bagShowSetGearName") ~= true end,
                disabledTooltip = "Show Set Name on Gear",
                title = "Set Name Text Options",
                rows = {
                    { type="slider", label="Text Size", min=7, max=14, step=1,
                      get=function() return G("bagSetNameFontSize") or 9 end,
                      set=function(v)
                          S("bagSetNameFontSize", v)
                          BagsNS.EachWindowFrame("RefreshTextSizes")
                      end },
                },
            })
        end),
        BLANK,
    }
    return Flow(parent, y, ctx, cells), top
end

-------------------------------------------------------------------------------
--  DISPLAY (LIST)
-------------------------------------------------------------------------------
function B.list(parent, y, ctx)
    if DisplayValue(ctx) ~= "list" then return y end
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local G, S = ctx.get, ctx.set
    local h, _
    _, h = W:SectionHeader(parent, Sections.HEADERS.list, y); y = y - h
    local top = y

    -- Left Gap | Right Gap | Row Height | Text Size | Round Icons |
    -- Section Gold Value | Split by Type | Hide Row Stripes, two per row.
    local cells = {
        Cell({ type="slider", text="Left Gap", min=0, max=50, step=1,
          getValue=function() return G("bagListGapL") or 15 end,
          setValue=function(v)
              S("bagListGapL", v)
              BagsNS.EachWindowFrame("RefreshInventory")
          end }),
        Cell({ type="slider", text="Right Gap", min=0, max=50, step=1,
          getValue=function() return G("bagListGapR") or 23 end,
          setValue=function(v)
              S("bagListGapR", v)
              BagsNS.EachWindowFrame("RefreshInventory")
          end }),
        Cell({ type="slider", text="Row Height", min=16, max=32, step=1,
          getValue=function() return G("bagListRowHeight") or 24 end,
          setValue=function(v)
              S("bagListRowHeight", v)
              BagsNS.EachWindowFrame("RefreshInventory")
          end }),
        -- Also on the Fonts page (List Text Size)
        Cell({ type="slider", text="Text Size", min=8, max=16, step=1,
          getValue=function() return G("bagListFontSize") or 11 end,
          setValue=function(v)
              S("bagListFontSize", v)
              BagsNS.EachWindowFrame("RefreshInventory")
          end }, "bags"),
        Cell({ type="toggle", text="Round Icons",
          getValue=function() return G("bagListRoundIcons") == true end,
          setValue=function(v)
              S("bagListRoundIcons", v and true or false)
              BagsNS.EachWindowFrame("RefreshInventory")
          end }),
        Cell({ type="toggle", text="Section Gold Value",
          tooltip="Shows the total vendor sell price of each section.",
          getValue=function() return G("bagListSectionValue") == true end,
          setValue=function(v)
              S("bagListSectionValue", v and true or false)
              ctx.refresh()
          end }),
        -- Split by Type checkbox dropdown: a view over the three split toggles
        Cell({ type="label", text="Split by Type",
          tooltip="Groups checked kinds under sub-headers. Group Gear by Slot overrides it for gear." }, nil, function(splitRgn)
            if EllesmereUI._prebuilding then return end
            local SPLIT_TYPES = {
                { key = "bagListSplitArmor",       label = "Armor" },
                { key = "bagListSplitWeapons",     label = "Weapons" },
                { key = "bagListSplitProfessions", label = "Professions" },
            }
            local splitDD, splitDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                splitRgn, 210, splitRgn:GetFrameLevel() + 2, SPLIT_TYPES,
                function(key) return G(key) == true end,
                function(key, v)
                    S(key, v and true or false)
                    ctx.refresh()
                end, nil, 10, nil, nil, nil, { undo = true })
            PP.Point(splitDD, "RIGHT", splitRgn, "RIGHT", -20, 0)
            splitRgn._control = splitDD
            splitRgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(splitDDRefresh)
        end),
        Cell({ type="toggle", text="Hide Row Stripes",
          getValue=function() return G("bagListHideStripes") == true end,
          setValue=function(v)
              S("bagListHideStripes", v and true or false)
              BagsNS.EachWindowFrame("RefreshInventory")
          end }),
    }
    return Flow(parent, y, ctx, cells), top
end

-------------------------------------------------------------------------------
--  EXTRAS (every display)
-------------------------------------------------------------------------------
function B.extras(parent, y, ctx)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local G, S = ctx.get, ctx.set
    local bank = ctx.win == "bank"
    local h, _
    _, h = W:SectionHeader(parent, Sections.HEADERS.extras, y); y = y - h
    local top = y
    local isList = DisplayValue(ctx) == "list"

    local cells = {}
    local function Add(cfg, only, post) cells[#cells + 1] = Cell(cfg, only, post) end

    -- Merge Duplicate Items | Group Gear by Slot (+ inline cog: Compact Slot Groups)
    Add({ type="toggle", text="Merge Duplicate Items",
      tooltip="Shows copies of an item as one icon. Never merges gear or OneBag and MultiBag slots.",
      getValue=function() return G("bagMergeDuplicates") ~= false end,
      setValue=function(v)
          S("bagMergeDuplicates", v and true or false)
          ctx.refresh()
      end })
    -- The cog is Grid display only, so not built for any other Bag Style.
    local function SlotCogState()
        local dc = G("bagDisabledCategories")
        if dc and dc["Armor"] == true then return true, "Armor" end
        if G("bagArmoryGroupBySlot") ~= true then
            return true, "Group Gear by Slot"
        end
        return false
    end
    Add({ type="toggle", text="Group Gear by Slot",
      tooltip="Adds equip-slot sub-headers to The Armory, Weapons / Trinkets, Armor and Item Set Gear.",
      disabled=function()
          local dc = G("bagDisabledCategories")
          return dc and dc["Armor"] == true
      end,
      disabledTooltip="Armor",
      getValue=function() return G("bagArmoryGroupBySlot") == true end,
      setValue=function(v)
          S("bagArmoryGroupBySlot", v and true or false)
          ResetLayout(ctx)
          EllesmereUI:RefreshPage()
      end }, nil, DisplayValue(ctx) == "grid" and function(gearRgn)
        EllesmereUI.BuildInlineCog(gearRgn, {
            anchorTo = gearRgn._control,
            disabled = function() return (SlotCogState()) end,
            disabledTooltip = function() local _, why = SlotCogState(); return why end,
            title = "Armory Slot Group Options",
            rows = {
                { type="toggle", label="Compact Slot Groups",
                  tooltip="Places smaller slot groups side by side.",
                  get=function() return G("bagCompactArmorySlotGroups") == true end,
                  set=function(v)
                      S("bagCompactArmorySlotGroups", v and true or false)
                      ResetLayout(ctx)
                  end },
            },
        })
    end or nil)

    -- Junk Item Visuals | Quality Item Border. The coin badge is drawn only by
    -- the Grid and Compact displays, so the List display lists Desaturate alone.
    Add({ type="label", text="Junk Item Visuals" }, nil, function(junkRgn)
        if EllesmereUI._prebuilding then return end
        local JUNK_VISUALS = {
            { key = "bagDesaturateJunkItems", label = "Desaturate" },
        }
        if not isList then
            JUNK_VISUALS[2] = { key = "bagShowJunkCoin", label = "Show Coin Icon" }
        end
        local junkDD, junkDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            junkRgn, 210, junkRgn:GetFrameLevel() + 2, JUNK_VISUALS,
            function(key) return G(key) == true end,
            function(key, v)
                S(key, v and true or false)
                BagsNS.EachWindowFrame("RefreshInventory")
            end, nil, 10, nil, nil, nil, { undo = true })
        PP.Point(junkDD, "RIGHT", junkRgn, "RIGHT", -20, 0)
        junkRgn._control = junkDD
        junkRgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(junkDDRefresh)
    end)
    Add({ type="toggle", text="Quality Item Border",
      tooltip="Not shown on round list icons.",
      getValue=function() return G("bagQualityBorder") ~= false end,
      setValue=function(v)
          S("bagQualityBorder", v and true or false)
          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
          if _G.EUI_BagsReagent and _G.EUI_BagsReagent.RefreshInventory then _G.EUI_BagsReagent:RefreshInventory() end
          if _G.EUI_BagsWindow and _G.EUI_BagsWindow.RefreshBags then _G.EUI_BagsWindow:RefreshBags() end
          BagsNS.RefreshOpenBank()
      end })

    Add({ type="slider", text="Icon Zoom", min=0, max=0.20, step=0.01,
      getValue=function() return G("bagItemIconZoom") or 0.08 end,
      setValue=function(v)
          S("bagItemIconZoom", v)
          if _G.EUI_Bags and _G.EUI_Bags.RefreshIconZoom then _G.EUI_Bags:RefreshIconZoom() end
          local bankF = _G.EUI_BankFrame
          if bankF and bankF.RefreshIconZoom then bankF:RefreshIconZoom() end
      end })

    -- the customization panel holds what left this page; search finds those settings on this row by their names
    if not bank and EllesmereUI._RegisterSearchEntry then
        local L, words = EllesmereUI.L, {}
        for _, s in ipairs({ "Customization", "Top Bar Icons", "Sort to Bottom", "Gold Tracking and History",
            "Show Coins", "Factions", "Enabled Currencies", "Enabled Categories", "Hide Categories with 0 Items",
            "Show Pinned Items", "Pins per Character", "Show Recent Items", "New Items Only",
            "Show Picked-Up Amount", "Split Set Gear by Set", "Separate Sets in Bags",
            "Categorize Reagent Bag Items", "Reagent Bag Icon", "Separate Reagent Slots",
            "Nest by Expansion", "Protect", "Keyring" }) do
            words[#words + 1] = s
            local loc = L(s)
            if loc ~= s then words[#words + 1] = loc end
        end
        local label, labelLoc = "Open Customization", L("Open Customization")
        EllesmereUI._RegisterSearchEntry(label, labelLoc ~= label and labelLoc or nil, table.concat(words, " "),
            EllesmereUI._buildingModule, EllesmereUI._buildingPage, Sections.HEADERS.extras)
    end
    Add({ type="button", text="Open Customization",
      disabled=function()
          return not BagsNS.OpenCustomization or G("enhancedBags") == false
              or (BagsNS.PadUIStandDown and BagsNS.PadUIStandDown()) or false
      end,
      disabledTooltip="EllesmereUI's bags",
      onClick=function() BagsNS.OpenCustomization() end }, "bags")

    -- Stack Splitter | Open Bags with Character Window
    Add({ type="toggle", text="Stack Splitter",
      tooltip="Replaces Blizzard's split popup in OneBag, MultiBag, the reagent bag, bank and guild bank.",
      getValue=function() return G("bagStackSplitter") == true end,
      setValue=function(v) S("bagStackSplitter", v and true or false) end }, "bags")
    Add({ type="toggle", text="Open Bags with Character Window",
      getValue=function() return G("bagOpenWithCharacter") == true end,
      setValue=function(v)
          S("bagOpenWithCharacter", v and true or false)
          BagsNS.ToggleBagsWithCharacterFrame()
      end }, "bags")

    -- Auto Open Bags | Auto Close Bags: absent or true = selected
    local function AutoWindowsDropdown(setting)
        return function(rgn)
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2,
                BagsNS.BAG_AUTO_WINDOWS,
                function(key) return BagsNS.BagAutoWindowOn(setting, key) end,
                function(key, v)
                    local t = G(setting)
                    if not t then t = {}; S(setting, t) end
                    if v then t[key] = nil else t[key] = false end
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = cbDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
        end
    end
    Add({ type="label", text="Auto Open Bags" }, "bags", AutoWindowsDropdown("bagAutoOpenWindows"))
    Add({ type="label", text="Auto Close Bags" }, "bags", AutoWindowsDropdown("bagAutoCloseWindows"))

    -- Slot Count Format (+ inline cog: the count in the footer instead of the
    -- header) | Separate Reagent Slots (WoW Forever: Separate 5th Bag Slot Counter)
    Add({ type="dropdown", text="Slot Count Format",
      values={ used_total="Used / Total", free_total="Free / Total", free="Free" },
      order={ "used_total", "free_total", "free" },
      getValue=function()
          local v = G("bagSlotCountFormat")
          return (v == "free_total" or v == "free") and v or "used_total"
      end,
      setValue=function(v)
          S("bagSlotCountFormat", v)
          ctx.refresh()
      end }, nil, function(rgn)
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Slot Count Options",
            rows = {
                { type="toggle", label="Show in Footer",
                  tooltip="Moves the slot count to the bottom-left of the gold bar, including separate reagent or fifth bag counts.",
                  get=function() return G("bagSlotCountInFooter") == true end,
                  set=function(v)
                      S("bagSlotCountInFooter", v and true or false)
                      ctx.refresh()
                  end },
            },
        })
    end)
    if EllesmereUI.IS_FOREVER then
        Add({ type="toggle", text="Separate 5th Bag Slot Counter",
          tooltip="Counts the fifth bag apart from your other bags.",
          getValue=function() return G("bagSeparateFifthSlot") == true end,
          setValue=function(v)
              S("bagSeparateFifthSlot", v)
              ctx.refresh()
          end }, "bags")
    end
    return Flow(parent, y, ctx, cells), top
end

-- Returns the new y and the y below the section header (none when the window's display skips the section).
function Sections.Build(section, parent, y, ctx)
    return B[section](parent, y, ctx)
end
