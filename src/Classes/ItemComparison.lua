-- Path of Building
--
-- Two temporary item previews at the top of Calcs. Keep them out of the
-- build's inventory, undo history and saved calculation settings.
local tradeHelpers = LoadModule("Classes/TradeHelpers")
local comparisonCalcs = LoadModule("Modules/ItemComparisonCalcs")
local t_insert = table.insert
local rowHeight = 19
local headerHeight = 98

---@class ItemComparison: Control
local ItemComparison = newClass("ItemComparison", "Control")

function ItemComparison:ItemComparison(tab)
	self:Control({ "TOPLEFT", tab, "TOPLEFT" }, { 4, 30, tab.colWidth * 3 + 16, 0 })
	self.tab = tab
	self.shown = false

	local anchor = { "TOPLEFT", self, "TOPLEFT" }
	local controls = tab.controls
	controls.compareSlot = new("DropDownControl"):DropDownControl(anchor, { 158, 6, 154, 20 }, nil, function(_, value)
		self.slotName = value.slotName
		self.revision = nil
	end)
	controls.compareSlot.enabled = function() return #controls.compareSlot.list > 1 end
	controls.compareSlot.enableDroppedWidth = true
	controls.comparePaste = new("ButtonControl"):ButtonControl(anchor, { 320, 6, 98, 20 }, "Paste item", function()
		self:PasteItem()
	end)
	controls.compareSwap = new("ButtonControl"):ButtonControl(anchor, { 426, 6, 82, 20 }, "Swap A/B", function()
		self.first, self.second = self.second, self.first
		self.revision = nil
	end)
	controls.compareEquipped = new("ButtonControl"):ButtonControl(anchor, { 516, 6, 108, 20 }, "vs equipped", function()
		self.first = nil
		self.revision = nil
	end)
	controls.compareSwap.enabled = function() return self.first ~= nil end
	controls.compareEquipped.enabled = controls.compareSwap.enabled
	controls.compareClear = new("ButtonControl"):ButtonControl(anchor, { 632, 6, 66, 20 }, "Clear", function()
		self.first, self.second, self.slotName = nil, nil, nil
		self.shown = false
	end)
	return self
end

function ItemComparison:Compare(item)
	-- Freeze the preview including edited rolls, disabled mods and selected variants.
	-- The first paste goes against equipped gear. The second pins the first as A.
	self.first = self.first or self.second
	self.second = new("Item"):Item(item:BuildRaw())
	self.revision = nil
	self.shown = true
	self.tab:SelectControl()
	self.tab:ClearDisplayStat()
	self.tab.controls.scrollBar:SetOffset(0)
	self.tab.build.viewMode = "CALCS"
end

function ItemComparison:PasteItem()
	local raw = Paste()
	local item = raw and self.tab.build.itemsTab:CreateDisplayItemFromRaw(raw, true)
	if item then
		self:Compare(item)
	else
		main:OpenMessagePopup("Item comparison", "Copy an item from the game or PoB first.")
	end
end

-- Prefer an occupied slot for the first comparison, then respect the user's choice.
function ItemComparison:SelectSlot()
	local items = self.tab.build.itemsTab
	local slots = items:GetComparisonSlots(self.second, self.first, self.tab.calcsEnv.weaponSet)
	local list, selected = { }, nil
	for index, slot in ipairs(slots) do
		local label = slot.parentSlot and slot.slotName or slot.label
		if slot.weaponSet then
			label = label .. " (set " .. slot.weaponSet .. ")"
		end
		t_insert(list, { label = label, slotName = slot.slotName })
		if slot.slotName == self.slotName or (not selected and slot.selItemId ~= 0) then
			selected = index
		end
	end
	local control = self.tab.controls.compareSlot
	control:SetList(list[1] and list or { { label = "No active slot" } })
	control.selIndex = selected or 1
	local slot = slots[control.selIndex]
	self.slotName = slot and slot.slotName
	return slot
end

local function statValue(output, data)
	local value = output[data.stat]
	if data.childStat then
		value = value and value[data.childStat]
	end
	return value or 0
end

-- Keep the units from the sidebar, with enough precision for small differences.
local function numberText(value, unit, signed)
	value = round(value, 3)
	local sign = signed and value > 0 and "+" or ""
	return sign .. formatNumSep(tostring(value)) .. unit
end

local function addStats(rows, stats, actor, outputA, outputB, prefix)
	local effect = actor.mainSkill.activeEffect
	local flags = (effect.statSetCalcs or effect.statSet).skillFlags or { }
	for _, data in ipairs(stats) do
		if not data.stat or not data.fmt or (data.flag and not flags[data.flag]) or flags[data.notFlag] then
			goto continue
		end
		local a, b = statValue(outputA, data), statValue(outputB, data)
		local scale = (data.mod or data.pc) and 100 or 1
		local offset = data.mod and 100 or 0
		local diff = (b - a) * scale
		if a == b or round(diff, 3) == 0 or (data.condFunc and not data.condFunc(a, outputA) and not data.condFunc(b, outputB)) then
			goto continue
		end
		local unit = data.fmt:match("[df](.*)"):gsub("%%%%", "%%")
		local better = data.lowerIsBetter and diff < 0 or not data.lowerIsBetter and diff > 0
		local delta = numberText(diff, unit, true)
		if data.compPercent and a > 0 and a < math.huge and b < math.huge then
			delta = delta .. formatNumSep(string.format(" (%+.1f%%)", (b / a - 1) * 100))
		end
		t_insert(rows, {
			label = (data.color or "^7") .. prefix .. data.label,
			a = numberText(a * scale - offset, unit, data.mod),
			b = numberText(b * scale - offset, unit, data.mod),
			change = (better and colorCodes.POSITIVE or colorCodes.NEGATIVE) .. delta,
		})
		::continue::
	end
end

local function itemLines(item, slot, level)
	local lines = { }
	if not item then
		return lines
	end
	-- Local stats can change even if the main skill doesn't use the item.
	local function property(label, value, unit)
		if value and value ~= 0 then
			t_insert(lines, "^7" .. label .. "  " .. round(value, 3) .. (unit or ""))
		end
	end
	property("Quality", item.quality, "%")
	property("Required level", item.requirements and item.requirements.level)
	if item.base.weapon then
		local weapon = item.weaponData[slot and slot.slotNum or 1]
		property("Weapon DPS", weapon.TotalDPS)
		property("Critical hit chance", weapon.CritChance, "%")
		property("Attacks per second", weapon.AttackRate)
	elseif item.base.armour then
		property("Armour", item:GetArmourDataValue("Armour", level))
		property("Evasion", item:GetArmourDataValue("Evasion", level))
		property("Energy shield", item:GetArmourDataValue("EnergyShield", level))
		property("Block chance", item.armourData.BlockChance, "%")
	elseif item.flaskData or item.charmData then
		local effect = item.flaskData or item.charmData
		property("Life recovered", effect.lifeTotal)
		property("Mana recovered", effect.manaTotal)
		property("Duration", effect.duration, "s")
		property("Charges used", effect.chargesUsed)
		property("Maximum charges", effect.chargesMax)
	end
	for _, group in ipairs({ item.runeModLines, item.enchantModLines, item.implicitModLines, item.explicitModLines, item.buffModLines }) do
		for _, mod in ipairs(group) do
			if item:CheckModLineVariant(mod) then
				local line = itemLib.formatModLine(mod)
				if line then
					t_insert(lines, (mod.disabled and "^8[Disabled] " or "") .. line)
				end
			end
		end
	end
	return lines
end

-- Cancel identical rolls one at a time, then line up changed rolls of the same mod.
local function changedMods(a, b)
	for i = #a, 1, -1 do
		local match = isValueInArray(b, a[i])
		if match then
			table.remove(a, i)
			table.remove(b, match)
		end
	end
	local rows = { }
	for _, line in ipairs(a) do
		local template = tradeHelpers.modLineTemplate(StripEscapes(line))
		local row = { a = line }
		for j, other in ipairs(b) do
			if template == tradeHelpers.modLineTemplate(StripEscapes(other)) then
				row.b = table.remove(b, j)
				break
			end
		end
		t_insert(rows, row)
	end
	for _, line in ipairs(b) do
		t_insert(rows, { b = line })
	end
	return rows
end

-- Wrap each side separately, keeping the next pair on the same baseline.
local function wrapLine(text, width)
	if not text then
		return "^8-", 1
	end
	local lines = { }
	local color = text:match("^%^x%x%x%x%x%x%x") or text:match("^%^%d") or "^7"
	for paragraph in text:gmatch("[^\n]+") do
		local line = ""
		for word in paragraph:gmatch("%S+") do
			local nextLine = line == "" and word or line .. " " .. word
			if line ~= "" and DrawStringWidth(14, "VAR", nextLine) > width then
				t_insert(lines, line)
				line = color .. word
			else
				line = nextLine
			end
		end
		t_insert(lines, line)
	end
	return table.concat(lines, "\n"), #lines
end

function ItemComparison:Update()
	local build = self.tab.build
	if self.revision == build.outputRevision and self.showMinion == self.tab.input.showMinion then
		return
	end
	local slot = self:SelectSlot()
	local itemA = self.first or slot and build.itemsTab.items[slot.selItemId]
	local itemB = self.second
	self.nameA = itemA and colorCodes[itemA.rarity] .. itemA.name .. (self.first and "" or "   ^8(equipped)") or "^8Empty slot"
	self.nameB = colorCodes[itemB.rarity] .. itemB.name
	self.rows = { }
	self.sections = { }
	self.message = nil
	if slot then
		local envA = self.first and comparisonCalcs.preview(self.tab, slot.slotName, self.first) or self.tab.calcsEnv
		local envB = comparisonCalcs.preview(self.tab, slot.slotName, itemB)
		self.sections = comparisonCalcs.sections(self.tab, envA, envB)
		addStats(self.rows, build.displayStats, envA.player, envA.player.output, envB.player.output, "")
		if envA.minion and envB.minion then
			addStats(self.rows, build.minionDisplayStats, envA.minion, envA.minion.output, envB.minion.output, "Minion ")
		end
		if #self.sections == 0 then
			self.message = "^8No Calcs values changed for the selected skill and mode."
		end
	else
		self.message = colorCodes.WARNING .. (self.first and "These items have no active slot in common." or "This build has no active slot for this item.")
	end
	self.mods = changedMods(itemLines(itemA, slot, build.characterLevel), itemLines(itemB, slot, build.characterLevel))
	self.height = headerHeight + (self.message and rowHeight or 0)
	self.modHeight = 0
	if #self.mods > 0 then
		self.modHeight = rowHeight + 4
		for _, row in ipairs(self.mods) do
			local countA, countB
			row.a, countA = wrapLine(row.a, self.width / 2 - 20)
			row.b, countB = wrapLine(row.b, self.width / 2 - 20)
			row.height = rowHeight + 14 * (math.max(countA, countB) - 1)
			self.modHeight = self.modHeight + row.height
		end
	end
	self.summary = #self.rows > 0 and { title = "Build summary", rows = self.rows, color = colorCodes.NORMAL } or nil
	self.revision = build.outputRevision
	self.showMinion = self.tab.input.showMinion
end

local function prepareRows(section)
	section.height = rowHeight + 4
	for _, row in ipairs(section.rows) do
		local labelLines, aLines, bLines, changeLines
		row.label, labelLines = wrapLine(row.label, 256)
		row.a, aLines = wrapLine(row.a, 114)
		row.b, bLines = wrapLine(row.b, 114)
		row.change, changeLines = wrapLine(row.change, 178)
		row.height = rowHeight + 14 * (math.max(labelLines, aLines, bLines, changeLines) - 1)
		section.height = section.height + row.height
	end
end

-- Retain the live skill controls, but replace all ordinary result sections.
-- On wide windows put the differences next to the item and skill controls.
function ItemComparison:ArrangeSections(viewPort)
	self:Update()
	local skill = self.tab.sectionList[1]
	for _, section in ipairs(self.tab.sectionList) do
		if section ~= skill and not section.isOverlay then
			section.enabled = false
		end
	end
	skill:UpdateSize(true)
	skill.x = viewPort.x + 4
	skill.y = viewPort.y + 30 + self.height + 8
	local columns = math.max(1, math.floor((viewPort.width - 18) / (self.width + 8)))
	local heights = { self.height + skill.height + 16 }
	for col = 2, columns do
		heights[col] = 0
	end

	local function place(section, col)
		if not section.height then
			prepareRows(section)
		end
		section.x = (col - 1) * (self.width + 8)
		section.y = heights[col]
		heights[col] = heights[col] + section.height + 8
	end
	local function placeSummary()
		if self.modHeight > 0 then
			self.modsY = heights[1]
			heights[1] = heights[1] + self.modHeight + 8
		end
		if self.summary then
			place(self.summary, 1)
		end
	end
	if columns > 1 then
		placeSummary()
	end
	for _, section in ipairs(self.sections) do
		local col = 1
		for i = 2, columns do
			if heights[i] < heights[col] then
				col = i
			end
		end
		place(section, col)
	end
	if columns == 1 then
		placeSummary()
	end
	return 30 + math.max(unpack(heights))
end

local function border(x, y, width, height, color)
	SetDrawColor(color)
	DrawImage(nil, x, y, width, height)
	SetDrawColor(0.10, 0.10, 0.10)
	DrawImage(nil, x + 2, y + 2, width - 4, height - 4)
	SetDrawColor(1, 1, 1)
end

local function stripe(x, y, width, index, height)
	local shade = index == 0 and 0.22 or index % 2 == 1 and 0.06 or 0.10
	SetDrawColor(shade, shade, shade)
	DrawImage(nil, x + 2, y, width - 4, height)
	SetDrawColor(1, 1, 1)
end

local function drawSection(section, left, top, width, search)
	local x, y = left + section.x, top + section.y
	border(x, y, width, section.height, section.color)
	y = y + 2
	local titleMatch = search ~= "" and section.title:lower():find(search, 1, true)
	local function drawRow(index, label, a, b, change, height)
		stripe(x, y, width, index, height)
		local font = index == 0 and "VAR BOLD" or "VAR"
		if titleMatch or search ~= "" and label:lower():find(search, 1, true) then
			label = colorCodes.HIGHLIGHT .. StripEscapes(label)
		end
		DrawString(x + 9, y + 2, "LEFT", 14, font, label)
		DrawString(x + 385, y + 2, "RIGHT_X", 14, font, a)
		DrawString(x + 508, y + 2, "RIGHT_X", 14, font, b)
		DrawString(x + width - 9, y + 2, "RIGHT_X", 14, font, change)
		y = y + height
	end
	drawRow(0, section.title, "A", "B", "Change (B - A)", rowHeight)
	for index, row in ipairs(section.rows) do
		drawRow(index, row.label, row.a, row.b, row.change, row.height)
	end
end

function ItemComparison:Draw()
	local x, y = self:GetPos()
	local width = self.width
	border(x, y, width, self.height, colorCodes.NORMAL)
	DrawString(x + 10, y + 8, "LEFT", 16, "VAR BOLD", "^7Item comparison")
	DrawString(x + 10, y + 33, "LEFT", 16, "VAR", "^7A   " .. self.nameA)
	DrawString(x + 10, y + 53, "LEFT", 16, "VAR", "^7B   " .. self.nameB)
	local hint = self.first and "Ctrl+V replaces B and keeps A." or "Ctrl+V compares this preview with a second item."
	DrawString(x + 10, y + 76, "LEFT", 14, "VAR", colorCodes.TIP .. hint .. "   ^8Only changed values shown.  pp = percentage points.")
	if self.message then
		DrawString(x + 10, y + headerHeight - 1, "LEFT", 14, "VAR", self.message)
	end

	local search = self.tab.controls.search.buf:lower()
	for _, section in ipairs(self.sections) do
		drawSection(section, x, y, width, search)
	end
	if self.summary then
		drawSection(self.summary, x, y, width, search)
	end
	if self.modHeight > 0 then
		local rowY = y + self.modsY
		border(x, rowY, width, self.modHeight, colorCodes.NORMAL)
		rowY = rowY + 2
		stripe(x, rowY, width, 0, rowHeight)
		DrawString(x + 10, rowY + 2, "LEFT", 15, "VAR BOLD", "A   Item differences")
		DrawString(x + width / 2 + 10, rowY + 2, "LEFT", 15, "VAR BOLD", "B   Item differences")
		rowY = rowY + rowHeight
		for index, row in ipairs(self.mods) do
			stripe(x, rowY, width, index, row.height)
			DrawString(x + 10, rowY + 2, "LEFT", 14, "VAR", row.a)
			DrawString(x + width / 2 + 10, rowY + 2, "LEFT", 14, "VAR", row.b)
			rowY = rowY + row.height
		end
	end
end
