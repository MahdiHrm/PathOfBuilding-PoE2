describe("Item comparison in Calcs", function()
	local items, calcs, panel
	local function ring(name, mods)
		return "Rarity: Rare\n" .. name .. "\nGold Ring\nImplicits: 0\n" .. mods
	end
	local first = ring("Dragon Loop", "+47 to maximum Life\n+23% to Fire Resistance\n10% increased Movement Speed")
	local second = ring("Hero Loop", "+90 to maximum Life\n+29% to Fire Resistance")

	before_each(function()
		newBuild()
		items, calcs = build.itemsTab, build.calcsTab
		panel = calcs.itemComparison
	end)

	local function compare(raw)
		build.viewMode = "ITEMS"
		items:CreateDisplayItemFromRaw(raw, true)
		items.controls.compareDisplayItem:Click()
		runCallback("OnFrame")
	end

	local function row(label)
		for _, entry in ipairs(panel.rows) do
			if StripEscapes(entry.label) == label then
				return entry
			end
		end
	end

	local function detail(title, label)
		for _, section in ipairs(panel.sections) do
			if section.title == title then
				for _, entry in ipairs(section.rows) do
					if entry.label == label then
						return entry
					end
				end
			end
		end
	end

	it("uses the skill selected in Calcs and compares both ends of each hit range", function()
		build.skillsTab:PasteSocketGroup("Spark 10/0  1")
		build.mainSocketGroup = #build.skillsTab.socketGroupList
		build.skillsTab:PasteSocketGroup("Essence Drain 10/0  1")
		calcs.input.skill_number = #build.skillsTab.socketGroupList
		calcs.input.misc_buffMode = "UNBUFFED"
		build.buildFlag = true
		runCallback("OnFrame")
		local group = build.skillsTab.socketGroupList[calcs.input.skill_number]
		local live, skills, cache = calcs.calcsEnv, group.displaySkillListCalcs, GlobalCache.cachedData.CALCS
		compare("Rarity: Rare\nChaos Wand\nAttuned Wand\nImplicits: 0\n30% more Spell Damage\n+2 to Level of all Chaos Spell Skills")
		compare("Rarity: Rare\nSpell Wand\nAttuned Wand\nImplicits: 0\n+2 to Level of all Spell Skills\n7% increased Cast Speed")
		assert.are.equal(live, calcs.calcsEnv)
		assert.are.equal(skills, group.displaySkillListCalcs)
		assert.are.equal(cache, GlobalCache.cachedData.CALCS)
		local min = detail("Skill Hit Damage", "Skill Hit Damage / Chaos (min)")
		local max = detail("Skill Hit Damage", "Skill Hit Damage / Chaos (max)")
		assert.is_true(tonumber(min.a) > tonumber(min.b))
		assert.is_true(tonumber(max.a) > tonumber(max.b))
		assert.are.equal(min.a, detail("Skill Hit Damage", "Skill Hit Damage / All Types (min)").a)
		assert.are.equal(max.b, detail("Skill Hit Damage", "Skill Hit Damage / All Types (max)").b)
		assert.is_nil(detail("Skill Hit Damage", "Skill Hit Damage / Fire (min)"))
		assert.are.equal("-30 pp (-100.0%)", StripEscapes(detail("Skill Hit Damage", "Total More / All Types").change))
		assert.are.equal("+7 pp", StripEscapes(detail("Attack/Cast Rate", "Inc. Cast Speed").change))
		assert.is_not_nil(detail("Skill Hit Damage", "Skill DPS"))
		calcs.controls.compareSwap:Click()
		runCallback("OnFrame")
		assert.are.equal(min.a, detail("Skill Hit Damage", "Skill Hit Damage / Chaos (min)").b)
		assert.are.equal(max.b, detail("Skill Hit Damage", "Skill Hit Damage / Chaos (max)").a)
	end)

	it("reports only changed damage types and includes changes inside collapsed sections", function()
		for _, section in ipairs(calcs.sectionList) do
			if section.id == "DamageTaken" then
				section.subSection[1].collapsed = true
			end
		end
		compare(ring("One", "+10% to Fire Resistance"))
		compare(ring("Two", "+30% to Fire Resistance"))
		local hits = "Damage Taken / Damaging Hits"
		assert.is_not_nil(detail(hits, "Hit taken / Total"))
		assert.is_not_nil(detail(hits, "Hit taken / Fire"))
		assert.is_nil(detail(hits, "Hit taken / Cold"))
		assert.is_not_nil(detail("Damage Taken / Maximum Hit Taken", "Maximum Hit Taken / Fire"))
		assert.is_not_nil(detail("Damage Taken / Dots and Build Degens", "DoT taken / Fire (x)"))
		assert.is_truthy(StripEscapes(detail(hits, "Hit taken / Fire").change):match("^%-.*%%%)$"))
		for _, section in ipairs(panel.sections) do
			assert.is_true(#section.rows > 0)
			assert.is_false(section.id == "HitDamage")
			for _, entry in ipairs(section.rows) do
				assert.is_false(entry.a == entry.b)
			end
		end
	end)

	it("computes a numeric change for values hidden at zero", function()
		compare(ring("One", "Gain 15 Life per enemy Killed"))
		compare(ring("Two", "+4 to Dexterity"))
		local gain = detail("Leech & Gain on Hit", "Life Gain on Kill")
		assert.are.equal("15", gain.a)
		assert.are.equal("0", gain.b)
		assert.are.equal("-15 (-100.0%)", StripEscapes(gain.change))
		calcs.controls.compareSwap:Click()
		runCallback("OnFrame")
		assert.are.equal("+15", StripEscapes(detail("Leech & Gain on Hit", "Life Gain on Kill").change))
	end)

	it("hides unchanged Calcs sections and restores the original layout on Clear", function()
		compare(first)
		compare(first)
		assert.are.equal(0, #panel.sections)
		assert.is_nil(panel.summary)
		assert.is_true(calcs.sectionList[1]:IsShown())
		for i = 2, #calcs.sectionList do
			assert.is_falsy(calcs.sectionList[i]:IsShown())
		end
		calcs.controls.compareClear:Click()
		runCallback("OnFrame")
		for _, section in ipairs(calcs.sectionList) do
			if section.id == "HitDamage" then
				assert.is_true(section:IsShown())
			end
		end
	end)

	it("previews against equipped gear without changing inventory, undo history or the current build", function()
		items:CreateDisplayItemFromRaw(first, true)
		items.controls.addDisplayItem:Click()
		runCallback("OnFrame")
		local equippedId = items.slots["Ring 1"].selItemId
		local life, undoCount = calcs.mainOutput.Life, #items.undo
		compare(second)
		assert.are.equal("CALCS", build.viewMode)
		assert.are.equal("Ring 1", panel.slotName)
		assert.are.equal(tostring(life), row("Total Life").a)
		assert.are.equal("+6%", StripEscapes(row("Fire Resistance").change))
		assert.are.equal(colorCodes.NEGATIVE .. "-10%", row("Movement Speed Modifier").change)
		assert.are.equal(life, calcs.mainOutput.Life)
		assert.are.equal(1, #items.itemOrderList)
		assert.are.equal(equippedId, items.slots["Ring 1"].selItemId)
		assert.are.equal(undoCount, #items.undo)
		assert.are.equal("Hero Loop", items.displayItem.title)
	end)

	it("compares pasted snapshots in an empty slot, swaps them and clears the section", function()
		local skillSection = calcs.sectionList[1]
		compare(first)
		local _, top = panel:GetPos()
		assert.is_true(skillSection.y >= top + panel.height)
		compare(second)
		assert.are.equal("Dragon Loop", panel.first.title)
		assert.are.equal("Hero Loop", panel.second.title)
		assert.are.equal("+6%", StripEscapes(row("Fire Resistance").change))
		assert.are.equal(0, #items.itemOrderList)
		calcs.controls.compareSwap:Click()
		runCallback("OnFrame")
		assert.are.equal("-6%", StripEscapes(row("Fire Resistance").change))
		calcs.controls.compareEquipped:Click()
		runCallback("OnFrame")
		assert.is_nil(panel.first)
		assert.are.equal("+23%", StripEscapes(row("Fire Resistance").change))
		calcs.controls.compareClear:Click()
		runCallback("OnFrame")
		assert.is_false(panel:IsShown())
		assert.is_false(calcs.controls.comparePaste:IsShown())
		assert.are.equal(top, skillSection.y)
	end)

	it("uses unrounded values for the relative change in DPS", function()
		compare("Rarity: Rare\nTest Bow\nGemini Bow\nImplicits: 0\nAdds 53 to 86 Fire Damage")
		local calc, base = calcs:GetMiscCalculator()
		local result = calc({ repSlotName = "Weapon 1", repItem = items.displayItem })
		local percent = formatNumSep(string.format(" (%+.1f%%)", (result.TotalDPS / base.TotalDPS - 1) * 100))
		assert.is_truthy(row("Hit DPS").change:find(percent, 1, true))
	end)

	it("accepts a second paste in Calcs and keeps the first snapshot for later comparisons", function()
		compare(first)
		local paste = stub(_G, "Paste", function() return second end)
		calcs.controls.comparePaste:Click()
		paste:revert()
		runCallback("OnFrame")
		assert.are.equal("Hero Loop", panel.second.title)
		assert.are.equal("+6%", StripEscapes(row("Fire Resistance").change))
		compare(ring("Third", "+33% to Fire Resistance"))
		assert.are.equal("Dragon Loop", panel.first.title)
		assert.are.equal("+10%", StripEscapes(row("Fire Resistance").change))
	end)

	it("uses the same selected slot for both previews and refreshes with the build", function()
		items:CreateDisplayItemFromRaw(ring("Equipped", "+10 to Strength"))
		items:AddDisplayItem()
		runCallback("OnFrame")
		local strength = calcs.mainOutput.Str
		compare(ring("One", "+5 to Strength"))
		compare(ring("Two", "+8 to Strength"))
		assert.are.equal(2, #calcs.controls.compareSlot.list)
		assert.are.equal(tostring(strength - 5), row("Strength").a)
		calcs.controls.compareSlot:SetSel(2)
		runCallback("OnFrame")
		assert.are.equal("Ring 2", panel.slotName)
		assert.are.equal(tostring(strength + 5), row("Strength").a)
		assert.are.equal(tostring(strength + 8), row("Strength").b)
		items.slots["Ring 1"]:SetSelItemId(0)
		build.buildFlag = true
		runCallback("OnFrame")
		assert.are.equal(tostring(strength - 5), row("Strength").a)
		assert.are.equal(tostring(strength - 2), row("Strength").b)
	end)

	it("keeps exact roll differences visible when the resistance is capped", function()
		compare(ring("One", "+150% to Fire Resistance\n+15 to Dexterity"))
		compare(ring("Two", "+160% to Fire Resistance\n+15 to Dexterity"))
		assert.is_nil(row("Fire Resistance"))
		assert.is_nil(detail("Resists", "Fire Resist"))
		assert.is_truthy(StripEscapes(detail("Resists", "Fire Resist (over cap)").change):find("+10 pp", 1, true))
		assert.are.equal("+10%", StripEscapes(row("Fire Res. Over Max").change))
		assert.are.equal(1, #panel.mods)
		assert.are.equal("+150% to Fire Resistance", StripEscapes(panel.mods[1].a))
		assert.are.equal("+160% to Fire Resistance", StripEscapes(panel.mods[1].b))
	end)

	it("does not report a build delta for incompatible slots or identical items", function()
		compare(first)
		compare(first)
		assert.are.equal(0, #panel.rows)
		assert.are.equal(0, #panel.mods)
		compare("Rarity: Rare\nTest Robe\nElementalist Robe\n+95 to maximum Life")
		assert.is_nil(panel.slotName)
		assert.are.equal(0, #panel.rows)
		assert.is_truthy(panel.message:find("no active slot in common"))
		assert.is_true(#panel.mods > 0)
	end)
end)
