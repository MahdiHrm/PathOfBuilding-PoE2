-- Run a temporary Calcs pass and compare the same fields as CalcSectionControl.
local comparison = { }

local function derive(original, fields)
	return setmetatable(fields, { __index = original })
end

-- CALCS updates display lists, skill selections and caches. Give each preview its
-- own copies so a preview cannot change the live skill controls or the other side.
function comparison.preview(tab, slotName, item)
	local build = tab.build
	local groups = { }
	for i, group in ipairs(build.skillsTab.socketGroupList) do
		local copy = copyTable(group, true)
		copy.gemList = { }
		for j, gem in ipairs(group.gemList) do
			copy.gemList[j] = copyTable(gem, true)
		end
		groups[i] = copy
	end
	local preview = derive(build, {
		skillsTab = derive(build.skillsTab, { socketGroupList = groups }),
		calcsTab = derive(tab, {
			input = copyTable(tab.input, true),
			mainEnv = derive(tab.mainEnv, { itemWarnings = { } }),
		}),
		partyTab = derive(build.partyTab, { enableExportBuffs = false }),
	})
	local cache = GlobalCache.cachedData
	GlobalCache.cachedData = { MAIN = cache.MAIN, CALCS = { }, CALCULATOR = { } }
	local ok, env = pcall(tab.calcs.buildOutput, preview, "CALCS", { repSlotName = slotName, repItem = item })
	GlobalCache.cachedData = cache
	if not ok then
		error(env)
	end
	return env
end

local function resolve(token, actor, cell)
	if not actor then
		return
	end
	local value = StripEscapes(formatCalcStr(token, actor, cell, round))
	if value ~= "" then
		return tonumber(value) or value
	end
end

local function valueText(value, unit)
	if type(value) == "number" then
		return formatNumSep(tostring(value)) .. unit
	end
	return value or "^8-"
end

-- A percentage stat has an absolute difference in percentage points, plus
-- the relative change. Going from 20% to 30% is +10 pp (+50%).
local function difference(a, b, unit)
	if type(a) ~= "number" or type(b) ~= "number" then
		return not a and "Added" or not b and "Removed" or "Changed"
	end
	local diff = round(b - a, 6)
	local text = (diff > 0 and "+" or "") .. valueText(diff, unit == "%" and " pp" or unit)
	if a ~= 0 and math.abs(a) < math.huge and math.abs(b) < math.huge then
		text = text .. formatNumSep(string.format(" (%+.1f%%)", (b - a) / math.abs(a) * 100))
	end
	-- A larger value can be beneficial or harmful depending on the row.
	return (diff > 0 and "^x83D9FF" or "^xFFBC80") .. text
end

local function addRow(rows, label, a, b, unit)
	if a ~= b then
		table.insert(rows, {
			label = label, a = valueText(a, unit), b = valueText(b, unit), change = difference(a, b, unit),
		})
	end
end

-- Resolve each placeholder independently, including both ends of a range and
-- the second number in e.g. "75% (+12%)". Never parse a localized display string.
local function compareCell(rows, label, cell, actorA, actorB, seen, haveOutput)
	local format = cell.format
	if not format:find("{", 1, true) then
		addRow(rows, label, actorA and format, actorB and format, "")
		return
	end
	local range = format:find(" to ", 1, true)
	local index = 0
	for token, unit in format:gmatch("({[^}]+})([%%a-z/]*)") do
		index = index + 1
		local suffix = ""
		if range then
			suffix = index == 1 and " (min)" or " (max)"
		elseif index > 1 then
			suffix = format:find("(+", 1, true) and " (over cap)" or " (percent)"
		elseif format:match("^x ") then
			suffix = " (x)"
		elseif format:match("} ms$") then
			unit = " ms"
		elseif format:match("} /s$") then
			unit = "/s"
		elseif format:match("} Fuses$") then
			unit = " Fuses"
		end
		local a, b = resolve(token, actorA, cell), resolve(token, actorB, cell)
		-- Calcs hides some values at zero, e.g. Life Gain on Kill. A missing
		-- skill or a disabled damage type, on the other hand, has no value.
		if haveOutput and token:match(":output:([^}]+)") == haveOutput then
			a, b = a or 0, b or 0
		end
		addRow(rows, label .. suffix, a, b, unit)
		seen[token] = true
	end
end

local function compareHeading(rows, format, actorA, actorB, seen)
	if format == "{output:DisplayDamage}" then
		-- DisplayDamage is already localized. Read the field that produced it.
		local actor = actorA or actorB
		format = actor.mainSkill.skillData.showAverage and "{1:output:AverageDamage}" or "{1:output:TotalDPS}"
	end
	for token, key, unit in format:gmatch("({%d+:output:([%a%.:]+)})([%%a-z/]*)") do
		if not seen[token] then
			local label = key:gsub("(%l)(%u)", "%1 %2")
			unit = unit:gsub("/$", "")
			addRow(rows, label, resolve(token, actorA), resolve(token, actorB), unit)
		end
	end
end

-- Use the union of both actors' visible cells. The live tab's enabled and
-- collapsed flags describe only the equipped build and must not hide changes.
function comparison.sections(tab, envA, envB)
	local actorA = tab.input.showMinion and envA.minion or envA.player
	local actorB = tab.input.showMinion and envB.minion or envB.player
	local sections = { }
	for _, section in ipairs(tab.sectionList) do
		local visibleA = tab:CheckFlag(section, actorA, envA.player)
		local visibleB = tab:CheckFlag(section, actorB, envB.player)
		local headers = { }
		for _, sub in ipairs(section.subSection) do
			local rows, seen = { }, { }
			for _, row in ipairs(sub.data) do
				if not row.label then
					-- Some subsections inherit the damage types from the previous one.
					headers = { }
					for index, cell in ipairs(row) do
						headers[index] = StripEscapes(cell.format or ""):gsub(":$", "")
					end
				else
					local rowA = visibleA and tab:CheckFlag(row, actorA, envA.player)
					local rowB = visibleB and tab:CheckFlag(row, actorB, envB.player)
					for index, cell in ipairs(row) do
						if cell.format and cell.format:match("%S") then
							local a = rowA and tab:CheckFlag(cell, actorA, envA.player) and actorA or nil
							local b = rowB and tab:CheckFlag(cell, actorB, envB.player) and actorB or nil
							if a or b then
								local label = StripEscapes(row.label)
								if #row > 1 and headers[index] then
									label = label .. " / " .. headers[index]
								end
								compareCell(rows, label, cell, a, b, seen, cell.haveOutput or row.haveOutput)
							end
						end
					end
				end
			end
			if sub.data.extra and (visibleA or visibleB) then
				compareHeading(rows, sub.data.extra, visibleA and actorA, visibleB and actorB, seen)
			end
			if #rows > 0 then
				local title = sub.label
				if section.subSection[1] ~= sub then
					title = section.subSection[1].label .. " / " .. title
				end
				table.insert(sections, { id = section.id, title = title, color = section.colour, rows = rows })
			end
		end
	end
	return sections
end

return comparison
