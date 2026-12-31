--!nonstrict
-- Evolution Sim! trait menu. Run as one script in the executor, once the game has loaded.

local UNSET = "UNSET"

local CONFIG = {
	-- Identity: apis.roblox.com, universe of root place 73997927105155, read 2026-12-31.
	UniverseId = 10778979423,

	-- From the user's report of place version 396, 2026-12-31: every trait is a boolean attribute on the
	-- player, for example TraitWings, and it is set by the server.
	TraitAttribute = "^Trait(%u%w*)$",

	-- From the user's trait code export of version 396. The game's own Client.Wings script flies the character
	-- when TraitWings is on, but gives up after 2 seconds unless WingState is set. "Fly" is one of its two states.
	WingsAttribute = "TraitWings",
	WingStateAttribute = "WingState",
	WingState = "Fly",
	-- The game describes this trait as "2x jump height."
	HighJumpAttribute = "TraitHighJump",
	HighJumpFactor = 2,
	-- The Client script blacks out or greys the screen while these are on.
	ScreenEffects = { TraitBlind = true, TraitColorblind = true } :: { [string]: boolean },

	-- Inferred, not confirmed: version 396 has no attribute or panel row under the left-hand names.
	Aliases = {
		["Very Tall Legs"] = "VeryLongLegs",
		["Habsburg Jaw"] = "HabsburgChin",
	} :: { [string]: string },

	-- From the same report: scripts and calls that can explain how traits are given.
	OwnerRemote = { "ReplicatedStorage", "OwnerPanel" },
	OwnerRead = "Get",
	SourceScripts = {
		{ "Players", "$ME", "PlayerScripts", "Client", "OwnerPanel" },
		{ "ReplicatedStorage", "Shared", "BodyTraits" },
		{ "ReplicatedStorage", "Shared", "ShopCatalog" },
		{ "Players", "$ME", "PlayerScripts", "Client", "Wings" },
	},
	SourceWindows = { { Script = { "Players", "$ME", "PlayerScripts", "Client" }, Find = "Diverge", Around = 25 } },
	MaxSourceCharacters = 90000,

	-- The remote that grants a trait. Unknown for version 396. Fill it in like this to hardcode it:
	-- { Segments = { "ReplicatedStorage", "Folder", "Remote" }, Method = "FireServer", Args = { "$TRAIT" }, PlaceVersion = 123 }
	-- Tokens: $TRAIT, $TRAIT:<style>, $ME, $CHARACTER, $NIL.
	-- Styles: key, name, attribute, pascal, camel, snake, kebab, lower, upper, squash.
	GrantRoute = UNSET :: any,

	ConfirmWait = 2.5,
	InvokeTimeout = 3,
	GrantAllDelay = 0.35,

	MaxStateNodes = 6000,
	MaxModules = 60,
	MaxHarvestNodes = 20000,
	MaxDecompiled = 80,
	DecompileBudget = 90,

	Folder = "EvolutionSim",
	RouteFile = "EvolutionSim/route.json",
	ReportFile = "EvolutionSim/report.txt",
	SourceFile = "EvolutionSim/source.txt",

	WindUI = {
		"https://github.com/Footagesus/WindUI/releases/download/1.6.65/main.lua",
		"https://raw.githubusercontent.com/Footagesus/WindUI/1.6.65/dist/main.lua",
	},
}

-- Names only. Spelling and casing are replaced by the game's own once its list has been read.
local BEST_TRAITS = {
	"Fallen Angel",
	"Neon",
	"Very Tall Legs",
	"Albino",
	"Chadish Arms",
	"Chadish Jaw",
	"Chadish Legs",
	"Chadish Torso",
	"Gigantism",
	"Fireborn",
	"Wings",
	"Unicorn Horn",
	"Ant Blood",
}

-- From the "All Traits" panel photo, 2026-12-31. The panel scrolls, so this is only its first page.
local PANEL_TRAITS = {
	{ "Air Breather", "Common", 99 },
	{ "Bipedal", "Common", 90 },
	{ "Brown Eyes", "Common", 59 },
	{ "Blue Eyes", "Uncommon", 13 },
	{ "Green Eyes", "Uncommon", 13 },
	{ "Yellow Eyes", "Uncommon", 13 },
	{ "Quadrupedal", "Uncommon", 6 },
	{ "Crawler", "Rare", 4 },
	{ "Blind", "Rare", 1 },
	{ "Blocky Head", "Rare", 1 },
	{ "Deep Sleep", "Rare", 1 },
	{ "Elongated", "Rare", 1 },
}

-- Named on the game's Roblox page.
local PAGE_TRAITS = { "Very Long Arms" }

---------------------------------------------------------------------------------------------------
-- Pure helpers: no game access, so they can be checked outside Roblox.
---------------------------------------------------------------------------------------------------

local Core = {}

function Core.norm(text: any): string
	return (string.gsub(string.lower(tostring(text)), "[^%w]", ""))
end

function Core.words(text: string): { string }
	local spaced = string.gsub(text, "(%l)(%u)", "%1 %2")
	spaced = string.gsub(spaced, "(%u)(%u%l)", "%1 %2")
	local out = {}
	for word in string.gmatch(spaced, "%w+") do
		table.insert(out, string.lower(word))
	end
	return out
end

local function capitalize(word: string): string
	return string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)
end

local STYLE_ORDER = { "key", "name", "attribute", "pascal", "camel", "snake", "kebab", "lower", "upper", "squash" }

function Core.renderTrait(trait: any, style: string?): string
	if style == nil or style == "key" then
		return trait.key or trait.name
	elseif style == "name" then
		return trait.name
	elseif style == "attribute" and trait.attributeKey then
		return trait.attributeKey
	end
	local words = Core.words(trait.name)
	if style == "pascal" or style == "camel" or style == "attribute" then
		local out = {}
		for index, word in ipairs(words) do
			out[index] = (style == "camel" and index == 1) and word or capitalize(word)
		end
		return table.concat(out)
	elseif style == "snake" then
		return table.concat(words, "_")
	elseif style == "kebab" then
		return table.concat(words, "-")
	elseif style == "lower" then
		return table.concat(words, " ")
	elseif style == "upper" then
		return string.upper(table.concat(words, "_"))
	elseif style == "squash" then
		return table.concat(words)
	end
	error("unknown trait style: " .. tostring(style))
end

function Core.styleOf(trait: any, value: string): string?
	for _, style in ipairs(STYLE_ORDER) do
		local known = (style ~= "key" or trait.key ~= nil) and (style ~= "attribute" or trait.attributeKey ~= nil)
		if known and Core.renderTrait(trait, style) == value then
			return style
		end
	end
	return nil
end

function Core.stripRich(text: string): string
	return (string.gsub(text, "<[^<>]+>", ""))
end

function Core.escapeRich(text: string): string
	text = string.gsub(text, "&", "&amp;")
	text = string.gsub(text, "<", "&lt;")
	return (string.gsub(text, ">", "&gt;"))
end

-- "Uncommon • 13%" gives "Uncommon", 13.
function Core.parseRarity(text: string): (string?, number?)
	local plain = Core.stripRich(text)
	for _, bullet in ipairs({ "•", "·" }) do
		local rarity, chance = string.match(plain, "^%s*(%a[%a ]-)%s*" .. bullet .. "%s*<?%s*([%d%.]+)%s*%%%s*$")
		if rarity and tonumber(chance) then
			return rarity, tonumber(chance)
		end
	end
	return nil, nil
end

local STRONG_WORDS = {
	trait = true,
	traits = true,
	mutation = true,
	mutations = true,
	mutate = true,
	gene = true,
	genes = true,
	genetics = true,
	dna = true,
}
local TOOL_WORDS = { owner = true, admin = true, debug = true, dev = true, developer = true, cheat = true, cheats = true, command = true, commands = true, cmd = true }
local VERB_WORDS = { give = true, grant = true, add = true, set = true, apply = true, equip = true, choose = true, select = true, pick = true, unlock = true, force = true }
-- Only orders the remote list, best matches first.
function Core.scoreRemote(name: string, parentName: string): number
	local strong, tool, verb, parentStrong = false, false, false, false
	for _, word in ipairs(Core.words(name)) do
		strong = strong or STRONG_WORDS[word] == true
		tool = tool or TOOL_WORDS[word] == true
		verb = verb or VERB_WORDS[word] == true
	end
	for _, word in ipairs(Core.words(parentName)) do
		parentStrong = parentStrong or STRONG_WORDS[word] == true
	end
	return (strong and 4 or 0) + (verb and 2 or 0) + (tool and 2 or 0) + (parentStrong and 1 or 0)
end

-- "Chadish Arms / Stacy Arms" is one trait with two names.
function Core.idsOf(name: string): { string }
	local ids = { Core.norm(name) }
	if string.find(name, "/", 1, true) then
		for part in string.gmatch(name, "[^/]+") do
			local id = Core.norm(part)
			if id ~= "" then
				table.insert(ids, id)
			end
		end
	end
	return ids
end

function Core.titleFromKey(key: string): string
	local out = {}
	for index, word in ipairs(Core.words(key)) do
		out[index] = capitalize(word)
	end
	return table.concat(out, " ")
end

-- Line ranges around every line containing the text, with overlaps merged.
function Core.windows(lines: { string }, needle: string, around: number): { { number } }
	local ranges: { { number } } = {}
	for index, line in ipairs(lines) do
		if string.find(line, needle, 1, true) then
			local from, to = math.max(1, index - around), math.min(#lines, index + around)
			local last = ranges[#ranges]
			if last and from <= last[2] + 1 then
				last[2] = to
			else
				table.insert(ranges, { from, to })
			end
		end
	end
	return ranges
end

local NAME_FIELDS = { "DisplayName", "displayName", "Name", "name", "Title", "title", "Id", "id", "Key", "key" }
local KEY_FIELDS = { "Id", "id", "Key", "key", "Name", "name" }

local function stringField(tbl: any, fields: { string }): string?
	for _, field in ipairs(fields) do
		local value = rawget(tbl, field)
		if type(value) == "string" and value ~= "" then
			return value
		end
	end
	return nil
end

local function plausibleName(name: any): boolean
	return type(name) == "string" and #name >= 2 and #name <= 40 and string.find(name, "%a") ~= nil
end

local function describeEntry(key: any, value: any): any
	local entry = { name = nil :: string?, key = nil :: string?, rarity = nil :: string?, chance = nil :: number? }
	if type(value) == "table" then
		entry.name = stringField(value, NAME_FIELDS)
		entry.key = type(key) == "string" and key or stringField(value, KEY_FIELDS)
		entry.rarity = stringField(value, { "Rarity", "rarity" })
	elseif type(key) == "number" and type(value) == "string" then
		entry.name = value
	end
	if type(key) == "string" then
		entry.key = key
		entry.name = entry.name or key
	end
	return plausibleName(entry.name) and entry or nil
end

-- Finds tables that list traits by looking for names already known, then returns all of their entries.
function Core.harvest(root: any, known: { [string]: any }, maxNodes: number): { any }
	local found, seen, stack, visited = {}, {}, { { root, 0 } }, 0
	while #stack > 0 and visited < maxNodes do
		local item = table.remove(stack) :: any
		local tbl, depth = item[1], item[2]
		if type(tbl) == "table" and not seen[tbl] then
			seen[tbl] = true
			local entries, hits = {}, 0
			for key, value in next, tbl do
				visited += 1
				if visited >= maxNodes then
					break
				end
				local entry = describeEntry(key, value)
				if entry then
					table.insert(entries, entry)
					if known[Core.norm(entry.name)] or (entry.key and known[Core.norm(entry.key)]) then
						hits += 1
					end
				end
				if type(value) == "table" and depth < 5 then
					table.insert(stack, { value, depth + 1 })
				end
			end
			if hits >= 2 and hits / #entries >= 0.2 then
				for _, entry in ipairs(entries) do
					table.insert(found, entry)
				end
			end
		end
	end
	return found
end

-- Turns captured arguments into a reusable template. Returns nil unless exactly one trait is named.
function Core.templatize(args: any, known: { [string]: any }, tokenFor: (any) -> string?): (any, any)
	local trait, ambiguous = nil, false
	local function convert(value: any, depth: number): any
		if type(value) == "string" then
			local match = known[Core.norm(value)]
			local style = match and Core.styleOf(match, value)
			if match and style then
				ambiguous = ambiguous or (trait ~= nil and trait ~= match)
				trait = match
				return "$TRAIT:" .. style
			end
			return value
		elseif type(value) == "table" then
			if depth > 6 then
				ambiguous = true
				return nil
			end
			local out = {}
			for key, inner in next, value do
				local newKey = convert(key, depth + 1)
				if newKey ~= nil then
					out[newKey] = convert(inner, depth + 1)
				end
			end
			return out
		end
		return tokenFor(value) or value
	end
	local template = {}
	for index = 1, args.n do
		local value = args[index]
		template[index] = if value == nil then "$NIL" else convert(value, 0)
	end
	if trait == nil or ambiguous then
		return nil, nil
	end
	return template, trait
end

function Core.buildArgs(template: any, trait: any, tokens: { [string]: any }): any
	local function fill(value: any): any
		if type(value) == "string" then
			if value == "$TRAIT" then
				return Core.renderTrait(trait, "key")
			end
			local style = string.match(value, "^%$TRAIT:(%l+)$")
			if style then
				return Core.renderTrait(trait, style)
			elseif tokens[value] ~= nil then
				return tokens[value]
			elseif value == "$ME" or value == "$CHARACTER" then
				error(value .. " is not available right now")
			end
			return value
		elseif type(value) == "table" then
			local out = {}
			for key, inner in next, value do
				out[fill(key)] = fill(inner)
			end
			return out
		end
		return value
	end
	local args = { n = #template } :: any
	for index = 1, #template do
		if template[index] ~= "$NIL" then
			args[index] = fill(template[index])
		end
	end
	return args
end

function Core.namesTrait(template: any): boolean
	if type(template) == "string" then
		return string.match(template, "^%$TRAIT") ~= nil
	elseif type(template) == "table" then
		for key, value in next, template do
			if Core.namesTrait(key) or Core.namesTrait(value) then
				return true
			end
		end
	end
	return false
end

function Core.isPlainData(value: any): boolean
	local kind = type(value)
	if kind == "table" then
		local count, strings = 0, 0
		for key, inner in next, value do
			count += 1
			strings += type(key) == "string" and 1 or 0
			if not Core.isPlainData(inner) then
				return false
			end
		end
		return strings == count or (strings == 0 and #value == count)
	end
	return kind == "string" or kind == "boolean" or (kind == "number" and value == value and math.abs(value) ~= math.huge)
end

---------------------------------------------------------------------------------------------------
-- Environment
---------------------------------------------------------------------------------------------------

local shared_: any = if type(getgenv) == "function" then getgenv() else _G
if type(shared_.EvolutionSimTraits) == "table" and type(shared_.EvolutionSimTraits.Stop) == "function" then
	pcall(shared_.EvolutionSimTraits.Stop)
end

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer

if game.GameId ~= CONFIG.UniverseId then
	local message = string.format(
		"This script is for Evolution Sim! (universe %d), but this is universe %d. Nothing was loaded.",
		CONFIG.UniverseId,
		game.GameId
	)
	pcall(function()
		game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Wrong game", Text = message, Duration = 8 })
	end)
	warn("[EvolutionSim] " .. message)
	return
end

local running = true
local connections: { any } = {}

local function decodeJson(text: string): any
	return HttpService:JSONDecode(text)
end

local function withTimeout(seconds: number, fn: (...any) -> ...any, ...: any): ...any
	local args = table.pack(...)
	local result: any = nil
	local thread = task.spawn(function()
		result = table.pack(pcall(fn, table.unpack(args, 1, args.n)))
	end)
	local started = os.clock()
	while result == nil and os.clock() - started < seconds do
		task.wait()
	end
	if result == nil then
		pcall(task.cancel, thread)
		return false, "timed out"
	end
	return table.unpack(result, 1, result.n)
end

local function segmentsOf(instance: Instance): { string }?
	local segments = {}
	local node: Instance? = instance
	while node and node ~= game do
		if node.Parent == game then
			table.insert(segments, 1, node.ClassName)
		elseif node == LocalPlayer then
			table.insert(segments, 1, "$ME")
		else
			table.insert(segments, 1, node.Name)
		end
		node = node.Parent
	end
	return node == game and segments or nil
end

local function labelOf(instance: Instance): string
	local segments = segmentsOf(instance)
	return segments and table.concat(segments, ".") or ("(nil parent)." .. instance.Name)
end

local function resolveSegments(segments: { string }): Instance?
	local ok, node = pcall(function()
		return game:GetService(segments[1])
	end)
	if not ok then
		return nil
	end
	for index = 2, #segments do
		node = if segments[index] == "$ME" then LocalPlayer else node:FindFirstChild(segments[index])
		if not node then
			return nil
		end
	end
	return node
end

local function isRemote(instance: any): boolean
	return instance:IsA("RemoteEvent") or instance:IsA("UnreliableRemoteEvent") or instance:IsA("RemoteFunction")
end

local function methodFor(remote: Instance): string
	return remote:IsA("RemoteFunction") and "InvokeServer" or "FireServer"
end

---------------------------------------------------------------------------------------------------
-- Trait catalogue
---------------------------------------------------------------------------------------------------

local Catalogue = { byId = {} :: { [string]: any }, list = {} :: { any }, onAdded = nil :: any, onChanged = nil :: any }

function Catalogue.put(name: string, fields: any): any
	local ids = Core.idsOf(name)
	if fields.key then
		table.insert(ids, Core.norm(fields.key))
	end
	local trait
	for _, id in ipairs(ids) do
		trait = trait or Catalogue.byId[id]
	end
	if trait then
		local changed = false
		for _, id in ipairs(ids) do
			Catalogue.byId[id] = Catalogue.byId[id] or trait
		end
		if fields.live then
			for _, field in ipairs({ "key", "rarity", "chance", "attribute", "attributeKey" }) do
				if fields[field] ~= nil and trait[field] ~= fields[field] then
					trait[field] = fields[field]
					changed = true
				end
			end
			-- Names made from attribute keys never replace a name the game shows.
			local replace = if fields.nameFromKey
				then not trait.live and Core.norm(trait.name) ~= Core.norm(name)
				else not trait.live or trait.name ~= name
			if replace then
				trait.name, trait.source = name, fields.source
				changed = true
			end
			trait.live = true
		end
		if changed and Catalogue.onChanged then
			Catalogue.onChanged(trait)
		end
		return trait
	end
	trait = {
		id = ids[1],
		name = name,
		key = fields.key,
		rarity = fields.rarity,
		chance = fields.chance,
		attribute = fields.attribute,
		attributeKey = fields.attributeKey,
		live = fields.live == true,
		source = fields.source,
	}
	for _, id in ipairs(ids) do
		Catalogue.byId[id] = trait
	end
	table.insert(Catalogue.list, trait)
	if Catalogue.onAdded then
		Catalogue.onAdded(trait)
	end
	return trait
end

for name, key in pairs(CONFIG.Aliases) do
	Catalogue.byId[Core.norm(key)] = Catalogue.put(name, { source = "alias" })
end
for _, name in ipairs(BEST_TRAITS) do
	Catalogue.put(name, { source = "your list" })
end
for _, row in ipairs(PANEL_TRAITS) do
	Catalogue.put(row[1] :: string, { rarity = row[2], chance = row[3], source = "your photo" })
end
for _, name in ipairs(PAGE_TRAITS) do
	Catalogue.put(name, { source = "game page" })
end

function Catalogue.readAttributes(): number
	local count = 0
	for attribute, value in pairs(LocalPlayer:GetAttributes()) do
		local key = type(value) == "boolean" and string.match(attribute, CONFIG.TraitAttribute)
		if key then
			count += 1
			Catalogue.put(Core.titleFromKey(key), {
				attribute = attribute,
				attributeKey = key,
				live = true,
				nameFromKey = true,
				source = "player attribute",
			})
		end
	end
	return count
end

Catalogue.readAttributes()

-- Reads "<name>    <rarity> • <chance>%" rows from the game's own trait panel.
function Catalogue.readPanel(): number
	local gui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not gui then
		return 0
	end
	local count = 0
	for _, label in ipairs(gui:GetDescendants()) do
		if label:IsA("TextLabel") or label:IsA("TextButton") then
			local rarity, chance = Core.parseRarity(label.Text)
			if rarity then
				local best, bestDistance = nil, math.huge
				local centre = label.AbsolutePosition.Y + label.AbsoluteSize.Y / 2
				local container = label.Parent
				for _ = 1, 2 do
					if best or not container or container == gui then
						break
					end
					for _, other in ipairs(container:GetDescendants()) do
						if other ~= label and other:IsA("TextLabel") then
							local text = Core.stripRich(other.Text)
							if plausibleName(text) and not Core.parseRarity(text) then
								local distance = math.abs(other.AbsolutePosition.Y + other.AbsoluteSize.Y / 2 - centre)
								if distance < bestDistance then
									best, bestDistance = text, distance
								end
							end
						end
					end
					container = container.Parent
				end
				if best and bestDistance <= math.max(4, label.AbsoluteSize.Y / 2) then
					count += 1
					Catalogue.put(
						(string.gsub(best, "^%s*(.-)%s*$", "%1")),
						{ rarity = rarity, chance = chance, live = true, source = "trait panel" }
					)
				end
			end
		end
	end
	return count
end

local MODULE_WORDS = {
	trait = 3,
	traits = 3,
	mutation = 3,
	mutations = 3,
	gene = 3,
	genes = 3,
	genetics = 3,
	dna = 3,
	rarity = 2,
	rarities = 2,
	evolution = 2,
	species = 2,
	creature = 2,
	config = 1,
	configs = 1,
	configuration = 1,
	constants = 1,
	data = 1,
	definitions = 1,
	settings = 1,
	shared = 1,
	catalog = 1,
	info = 1,
}

local modulesRead: { [any]: boolean } = {}

function Catalogue.readModules(): number
	local ranked = {}
	for _, module in ipairs(ReplicatedStorage:GetDescendants()) do
		if module:IsA("ModuleScript") and not modulesRead[module] then
			local score = 0
			for _, word in ipairs(Core.words(module.Name)) do
				score = math.max(score, MODULE_WORDS[word] or 0)
			end
			if score > 0 then
				table.insert(ranked, { module = module, score = score })
			end
		end
	end
	table.sort(ranked, function(a, b)
		return a.score > b.score
	end)
	local count = 0
	for index = 1, math.min(#ranked, CONFIG.MaxModules) do
		if not running then
			break
		end
		local module = ranked[index].module
		modulesRead[module] = true
		local ok, value = withTimeout(3, require, module)
		if ok and type(value) == "table" then
			for _, entry in ipairs(Core.harvest(value, Catalogue.byId, CONFIG.MaxHarvestNodes)) do
				count += 1
				Catalogue.put(entry.name, {
					key = entry.key,
					rarity = entry.rarity,
					live = true,
					source = "module " .. module.Name,
				})
			end
		end
	end
	return count
end

---------------------------------------------------------------------------------------------------
-- What the server has replicated about this player
---------------------------------------------------------------------------------------------------

local replicatedRoots: { Instance } = {}
local replicatedRootsAt = -math.huge

local function stateRoots(): { Instance }
	if os.clock() - replicatedRootsAt > 10 then
		replicatedRootsAt = os.clock()
		replicatedRoots = {}
		for _, node in ipairs(ReplicatedStorage:GetDescendants()) do
			if node.Name == LocalPlayer.Name or node.Name == tostring(LocalPlayer.UserId) then
				table.insert(replicatedRoots, node)
			end
		end
	end
	local roots: { Instance } = { LocalPlayer }
	if LocalPlayer.Character then
		table.insert(roots, LocalPlayer.Character)
	end
	return table.move(replicatedRoots, 1, #replicatedRoots, #roots + 1, roots)
end

local function eachStateNode(roots: { Instance }, visit: (Instance, boolean) -> ())
	local budget = CONFIG.MaxStateNodes
	for _, root in ipairs(roots) do
		visit(root, true)
		for _, child in ipairs(root:GetChildren()) do
			-- PlayerGui names every trait in its own list, and PlayerScripts holds only code.
			if not (child:IsA("PlayerGui") or child:IsA("PlayerScripts")) then
				visit(child, false)
				budget -= 1
				for _, node in ipairs(child:GetDescendants()) do
					budget -= 1
					if budget <= 0 then
						return
					end
					visit(node, false)
				end
			end
		end
	end
end

-- Local changes: the attribute is set on this device only. The game's client scripts may react to it, but
-- the server and other players keep the real value.
local Override = { original = {} :: { [string]: any }, value = {} :: { [string]: boolean } }

function Override.set(trait: any, on: boolean): boolean
	local attribute = trait.attribute
	if not attribute then
		return false
	end
	if Override.original[attribute] == nil then
		Override.original[attribute] = LocalPlayer:GetAttribute(attribute)
	end
	Override.value[attribute] = on
	LocalPlayer:SetAttribute(attribute, on)
	return true
end

function Override.clear(attribute: string?)
	for name, original in pairs(table.clone(Override.original)) do
		if attribute == nil or name == attribute then
			Override.original[name], Override.value[name] = nil, nil
			LocalPlayer:SetAttribute(name, original)
		end
	end
end

-- A different value arriving means the server wrote it, so the local change is over.
function Override.onChanged(attribute: string)
	if Override.value[attribute] ~= nil and LocalPlayer:GetAttribute(attribute) ~= Override.value[attribute] then
		Override.original[attribute], Override.value[attribute] = nil, nil
	end
end

-- Traits that are movement. The player's device moves their own character, so other players see the result.
local Movement = {
	notes = {
		[CONFIG.WingsAttribute] = "Others should see you fly, but not the wings.",
		[CONFIG.HighJumpAttribute] = "Others should see you jump higher.",
	} :: { [string]: string },
	wingStateSet = false,
	humanoid = nil :: any,
	jumpBase = nil :: number?,
	jumpSet = nil :: number?,
}

function Movement.isLocal(attribute: string): boolean
	return Override.value[attribute] == true and Override.original[attribute] ~= true
end

function Movement.step()
	local wingState = LocalPlayer:GetAttribute(CONFIG.WingStateAttribute)
	if Movement.isLocal(CONFIG.WingsAttribute) then
		if wingState == nil then
			Movement.wingStateSet = true
			LocalPlayer:SetAttribute(CONFIG.WingStateAttribute, CONFIG.WingState)
		end
	elseif Movement.wingStateSet then
		Movement.wingStateSet = false
		if wingState == CONFIG.WingState then
			LocalPlayer:SetAttribute(CONFIG.WingStateAttribute, nil)
		end
	end

	local character = LocalPlayer.Character
	local humanoid: any = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= Movement.humanoid then
		Movement.humanoid, Movement.jumpBase, Movement.jumpSet = humanoid, nil, nil
	end
	if not humanoid then
		return
	end
	local property = humanoid.UseJumpPower and "JumpPower" or "JumpHeight"
	if Movement.isLocal(CONFIG.HighJumpAttribute) then
		-- Any other value was written by the game, for example as the character grows, so it is the new base.
		if humanoid[property] ~= Movement.jumpSet then
			Movement.jumpBase = humanoid[property]
			-- Height grows with the square of JumpPower.
			local factor = humanoid.UseJumpPower and math.sqrt(CONFIG.HighJumpFactor) or CONFIG.HighJumpFactor
			humanoid[property] = humanoid[property] * factor
			Movement.jumpSet = humanoid[property]
		end
	elseif Movement.jumpSet then
		if humanoid[property] == Movement.jumpSet then
			humanoid[property] = Movement.jumpBase
		end
		Movement.jumpBase, Movement.jumpSet = nil, nil
	end
end

-- nil when this trait has no attribute, so nothing can be checked.
local function serverHas(trait: any): boolean?
	local attribute = trait.attribute
	if not attribute then
		return nil
	elseif Override.original[attribute] ~= nil then
		return Override.original[attribute] == true
	end
	return LocalPlayer:GetAttribute(attribute) == true
end

---------------------------------------------------------------------------------------------------
-- Remotes and the grant route
---------------------------------------------------------------------------------------------------

local Remotes = { list = {} :: { any }, byLabel = {} :: { [string]: any } }

function Remotes.scan()
	local list, byLabel, seen = {}, {}, {}
	local function consider(instance: any)
		if seen[instance] or not isRemote(instance) then
			return
		end
		seen[instance] = true
		local parentName = instance.Parent and instance.Parent.Name or ""
		local score = Core.scoreRemote(instance.Name, parentName)
		local label = labelOf(instance)
		local unique, copy = label, 2
		while byLabel[unique] do
			unique = label .. " #" .. copy
			copy += 1
		end
		local record = { instance = instance, label = unique, score = score }
		byLabel[unique] = record
		table.insert(list, record)
	end
	for _, service in ipairs({ "ReplicatedStorage", "ReplicatedFirst", "Workspace", "Players", "Lighting", "StarterGui", "StarterPlayer" }) do
		for _, instance in ipairs(game:GetService(service):GetDescendants()) do
			consider(instance)
		end
	end
	if type(getnilinstances) == "function" then
		local ok, hidden = pcall(getnilinstances)
		if ok and type(hidden) == "table" then
			for _, instance in ipairs(hidden) do
				consider(instance)
			end
		end
	end
	table.sort(list, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return a.label < b.label
	end)
	Remotes.list, Remotes.byLabel = list, byLabel
end

local Route = { current = nil :: any, onChanged = nil :: any }

function Route.describe(route: any): string
	local ok, args = pcall(HttpService.JSONEncode, HttpService, route.args)
	return string.format("%s:%s %s", route.label, route.method, ok and args or "(arguments not printable)")
end

local function ensureFolder()
	if type(isfolder) == "function" and type(makefolder) == "function" and not isfolder(CONFIG.Folder) then
		makefolder(CONFIG.Folder)
	end
end

function Route.save(route: any): (boolean, string?)
	local segments = segmentsOf(route.remote)
	if type(writefile) ~= "function" then
		return false, "this executor has no writefile"
	elseif not segments or resolveSegments(segments) ~= route.remote then
		return false, "the remote has no stable path"
	elseif not Core.isPlainData(route.args) then
		return false, "its arguments contain live objects"
	end
	return pcall(function()
		ensureFolder()
		writefile(
			CONFIG.RouteFile,
			HttpService:JSONEncode({
				UniverseId = game.GameId,
				PlaceVersion = game.PlaceVersion,
				Segments = segments,
				Method = route.method,
				Args = route.args,
				Confirmed = route.confirmed == true,
			})
		)
	end)
end

function Route.set(route: any)
	Route.current = route
	if Route.onChanged then
		Route.onChanged(route)
	end
end

function Route.fromData(data: any, source: string): (any, string?)
	if type(data) ~= "table" or type(data.Segments) ~= "table" or type(data.Args) ~= "table" then
		return nil, "the " .. source .. " route is malformed"
	end
	if not Core.namesTrait(data.Args) then
		return nil, "the " .. source .. " route never mentions $TRAIT"
	end
	local remote = resolveSegments(data.Segments)
	if not remote or not isRemote(remote) then
		return nil, "the " .. source .. " route points at a remote that is not in this version"
	end
	if data.Method ~= methodFor(remote) then
		return nil, "the " .. source .. " route uses " .. tostring(data.Method) .. " on a " .. remote.ClassName
	end
	local current = data.PlaceVersion == game.PlaceVersion
	return {
		remote = remote,
		label = labelOf(remote),
		method = data.Method,
		args = data.Args,
		source = source,
		placeVersion = data.PlaceVersion,
		confirmed = current and data.Confirmed == true,
		stale = not current,
	}
end

function Route.load(): string?
	if CONFIG.GrantRoute ~= UNSET then
		local route, problem = Route.fromData(CONFIG.GrantRoute, "config")
		Route.set(route)
		return problem
	end
	if type(isfile) ~= "function" or type(readfile) ~= "function" or not isfile(CONFIG.RouteFile) then
		return nil
	end
	local ok, data = pcall(function()
		return decodeJson(readfile(CONFIG.RouteFile))
	end)
	if not ok or type(data) ~= "table" or data.UniverseId ~= game.GameId then
		return "the saved route could not be read"
	end
	local route, problem = Route.fromData(data, "saved")
	Route.set(route)
	return problem
end

function Route.fire(route: any, trait: any): (boolean, string?)
	if not route.remote:IsDescendantOf(game) and not route.detached then
		return false, "the remote no longer exists"
	end
	local built, args = pcall(Core.buildArgs, route.args, trait, {
		["$ME"] = LocalPlayer,
		["$CHARACTER"] = LocalPlayer.Character,
	})
	if not built then
		return false, tostring(args)
	end
	-- Called with a dot so these calls never pass through the __namecall listener below.
	if route.method == "InvokeServer" then
		local ok, reply = withTimeout(CONFIG.InvokeTimeout, function()
			return route.remote.InvokeServer(route.remote, table.unpack(args, 1, args.n))
		end)
		if not ok then
			return false, tostring(reply)
		end
		if type(reply) == "table" then
			local encoded, text = pcall(HttpService.JSONEncode, HttpService, reply)
			return true, encoded and text or "a table"
		end
		return true, reply ~= nil and tostring(reply) or nil
	end
	local ok, problem = pcall(function()
		route.remote.FireServer(route.remote, table.unpack(args, 1, args.n))
	end)
	return ok, not ok and tostring(problem) or nil
end

-- "confirmed": the server turned the trait's attribute on after the call. "owned": it was on already.
-- "sent": the call went out and nothing changed. "unchecked": this trait has no attribute to check.
local function grant(route: any, trait: any, seconds: number): (string, string?)
	if trait.attribute then
		Override.clear(trait.attribute)
	end
	local before = serverHas(trait)
	local ok, detail = Route.fire(route, trait)
	if not ok then
		return "failed", detail
	elseif before == nil then
		return "unchecked", detail
	elseif before then
		return "owned", detail
	end
	local started = os.clock()
	repeat
		task.wait(0.1)
		if serverHas(trait) then
			return "confirmed", trait.attribute .. " is on"
		end
	until not running or os.clock() - started >= seconds
	return "sent", detail
end

---------------------------------------------------------------------------------------------------
-- Listening to the game's own calls
---------------------------------------------------------------------------------------------------

-- The hook stays installed after Stop: removing it could break hooks layered on top. Inactive, it only
-- forwards. It is stored globally so running the script again reuses it instead of stacking another.
local Listener = { state = nil :: any, onRoute = nil :: any }

function Listener.install(): (boolean, string?)
	if Listener.state then
		return true
	end
	if type(shared_.EvolutionSimListener) == "table" then
		Listener.state = shared_.EvolutionSimListener
		return true
	end
	if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
		return false, "This executor has no hookmetamethod or getnamecallmethod."
	end
	local state = { active = false, queue = {} :: { any } }
	local wrap = type(newcclosure) == "function" and newcclosure or function(fn)
		return fn
	end
	local original: any
	local ok, problem = pcall(function()
		original = hookmetamethod(
			game,
			"__namecall",
			wrap(function(self, ...)
				if state.active and #state.queue < 64 then
					local method = getnamecallmethod()
					if method == "FireServer" or method == "InvokeServer" then
						table.insert(state.queue, { remote = self, method = method, args = table.pack(...) })
					end
				end
				return original(self, ...)
			end)
		)
	end)
	if not ok then
		return false, tostring(problem)
	end
	shared_.EvolutionSimListener = state
	Listener.state = state
	return true
end

function Listener.drain()
	local state = Listener.state
	if not state or #state.queue == 0 then
		return
	end
	local queue = table.clone(state.queue)
	table.clear(state.queue)
	for _, call in ipairs(queue) do
		if typeof(call.remote) == "Instance" and isRemote(call.remote) then
			local template, trait = Core.templatize(call.args, Catalogue.byId, function(value)
				if value == LocalPlayer then
					return "$ME"
				elseif value == LocalPlayer.Character then
					return "$CHARACTER"
				end
				return nil
			end)
			if template and Listener.onRoute then
				Listener.onRoute({
					remote = call.remote,
					label = labelOf(call.remote),
					method = call.method,
					args = template,
					source = "game call",
					placeVersion = game.PlaceVersion,
					detached = segmentsOf(call.remote) == nil,
				}, trait)
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Report
---------------------------------------------------------------------------------------------------

local Report = {}

function Report.mask(text: string): string
	for _, private in ipairs({ LocalPlayer.Name, LocalPlayer.DisplayName, tostring(LocalPlayer.UserId) }) do
		if #private >= 3 then
			text = string.gsub(text, (string.gsub(private, "%p", "%%%0")), "(me)")
		end
	end
	return text
end

function Report.callSites(onProgress: (string) -> ()): { string }
	if type(decompile) ~= "function" then
		return { "(this executor has no decompile, so no call sites)" }
	end
	local scripts = {}
	local function collect(root: Instance?)
		if root then
			for _, node in ipairs(root:GetDescendants()) do
				if node:IsA("LocalScript") or node:IsA("ModuleScript") then
					local path = labelOf(node)
					if not string.find(path, "PlayerModule", 1, true) and not string.find(path, "RbxCharacterSounds", 1, true) then
						table.insert(scripts, { script = node, path = path })
					end
				end
			end
		end
	end
	collect(LocalPlayer:FindFirstChildOfClass("PlayerScripts"))
	collect(LocalPlayer:FindFirstChildOfClass("PlayerGui"))
	collect(ReplicatedStorage)
	collect(game:GetService("ReplicatedFirst"))

	local out, started, read = {}, os.clock(), 0
	for index, item in ipairs(scripts) do
		if not running or index > CONFIG.MaxDecompiled or os.clock() - started > CONFIG.DecompileBudget then
			table.insert(out, string.format("(stopped after %d of %d scripts)", index - 1, #scripts))
			break
		end
		onProgress(string.format("Reading script %d of %d", index, #scripts))
		local ok, source = withTimeout(8, decompile, item.script)
		if ok and type(source) == "string" then
			read += 1
			local lineNumber = 0
			for line in string.gmatch(source .. "\n", "(.-)\n") do
				lineNumber += 1
				if string.find(line, "FireServer", 1, true) or string.find(line, "InvokeServer", 1, true) then
					table.insert(out, string.format("%s:%d  %s", item.path, lineNumber, string.sub((string.gsub(line, "^%s+", "")), 1, 300)))
				end
			end
		end
	end
	table.insert(out, 1, string.format("(%d of %d scripts decompiled)", read, #scripts))
	return out
end

function Report.build(onProgress: (string) -> ()): string
	local out = {}
	local function add(format: string, ...: any)
		table.insert(out, string.format(format, ...))
	end
	local function heading(text: string)
		table.insert(out, "\n== " .. text)
	end

	local executor = "unknown"
	if type(identifyexecutor) == "function" then
		local ok, name, version = pcall(identifyexecutor)
		executor = ok and (tostring(name) .. " " .. tostring(version or "")) or executor
	end
	add("Evolution Sim report")
	add("universe %d, place %d, place version %d", game.GameId, game.PlaceId, game.PlaceVersion)
	add("executor %s", executor)
	add("has hookmetamethod: %s", tostring(type(hookmetamethod) == "function"))
	add("has getnamecallmethod: %s", tostring(type(getnamecallmethod) == "function"))
	add("has decompile: %s", tostring(type(decompile) == "function"))
	add("has getnilinstances: %s", tostring(type(getnilinstances) == "function"))
	add("has writefile: %s", tostring(type(writefile) == "function"))
	add("route: %s", Route.current and Route.describe(Route.current) or UNSET)

	heading("Remotes (score, class, path)")
	for index, record in ipairs(Remotes.list) do
		if index > 300 then
			add("(%d more)", #Remotes.list - 300)
			break
		end
		add("%d %s %s", record.score, record.instance.ClassName, record.label)
	end

	heading("Modules in ReplicatedStorage")
	local modules = 0
	for _, node in ipairs(ReplicatedStorage:GetDescendants()) do
		if node:IsA("ModuleScript") then
			modules += 1
			if modules <= 200 then
				add("%s", labelOf(node))
			end
		end
	end

	heading("Traits (name, key, attribute, rarity, source)")
	for _, trait in ipairs(Catalogue.list) do
		add("%s | %s | %s | %s | %s", trait.name, trait.key or "?", trait.attribute or "?", trait.rarity or "?", trait.source)
	end

	heading("Replicated player state")
	local lines = 0
	eachStateNode(stateRoots(), function(node: any, isRoot: boolean)
		if lines >= 250 then
			return
		end
		local attributes = {}
		for name, value in pairs(node:GetAttributes()) do
			table.insert(attributes, name .. "=" .. string.sub(tostring(value), 1, 200))
		end
		local isValue = node:IsA("ValueBase")
		if isRoot or isValue or #attributes > 0 then
			lines += 1
			add(
				"%s %s%s%s",
				node.ClassName,
				labelOf(node),
				isValue and (" = " .. string.sub(tostring(node.Value), 1, 200)) or "",
				#attributes > 0 and (" {" .. table.concat(attributes, ", ") .. "}") or ""
			)
		end
	end)

	heading("Client calls to the server")
	for _, line in ipairs(Report.callSites(onProgress)) do
		table.insert(out, line)
	end

	return Report.mask(table.concat(out, "\n"))
end

-- The code that decides how traits are given, plus the owner panel's answer to the call the game's own
-- client makes to it.
function Report.sources(onProgress: (string) -> ()): string
	local out = { string.format("Evolution Sim trait code, place version %d", game.PlaceVersion) }
	local function heading(text: string)
		table.insert(out, "\n== " .. text)
	end

	heading("Owner panel reply to " .. CONFIG.OwnerRead)
	local remote: any = resolveSegments(CONFIG.OwnerRemote)
	if remote and remote:IsA("RemoteFunction") then
		local ok, reply = withTimeout(CONFIG.InvokeTimeout, function()
			return remote.InvokeServer(remote, CONFIG.OwnerRead)
		end)
		local encoded, text = pcall(HttpService.JSONEncode, HttpService, reply)
		table.insert(out, (ok and "answered " or "error ") .. typeof(reply) .. ": " .. (encoded and text or tostring(reply)))
	else
		table.insert(out, "(remote not in this version)")
	end

	if type(decompile) ~= "function" then
		table.insert(out, "(this executor has no decompile)")
		return Report.mask(table.concat(out, "\n"))
	end

	local function linesOf(segments: { string }): { string }?
		local path = table.concat(segments, ".")
		onProgress("Reading " .. path)
		local target = resolveSegments(segments)
		if not target then
			table.insert(out, "(not in this version: " .. path .. ")")
			return nil
		end
		local ok, source = withTimeout(20, decompile, target)
		if not ok or type(source) ~= "string" then
			table.insert(out, "(could not decompile " .. path .. ": " .. tostring(source) .. ")")
			return nil
		end
		return string.split(source, "\n")
	end

	for _, window in ipairs(CONFIG.SourceWindows) do
		heading(string.format("%s, around %q", table.concat(window.Script, "."), window.Find))
		local lines = linesOf(window.Script)
		if lines then
			for _, range in ipairs(Core.windows(lines, window.Find, window.Around)) do
				table.insert(out, string.format("-- lines %d to %d", range[1], range[2]))
				table.insert(out, table.concat(lines, "\n", range[1], range[2]))
			end
			heading(table.concat(window.Script, ".") .. ", lines that read trait attributes")
			for index, line in ipairs(lines) do
				if string.find(line, '"Trait', 1, true) then
					table.insert(out, string.format("%d  %s", index, string.sub((string.gsub(line, "^%s+", "")), 1, 300)))
				end
			end
		end
	end
	for _, segments in ipairs(CONFIG.SourceScripts) do
		heading(table.concat(segments, "."))
		local lines = linesOf(segments)
		if lines then
			table.insert(out, table.concat(lines, "\n"))
		end
	end

	local text = Report.mask(table.concat(out, "\n"))
	if #text > CONFIG.MaxSourceCharacters then
		text = string.sub(text, 1, CONFIG.MaxSourceCharacters)
			.. string.format("\n(cut at %d of %d characters)", CONFIG.MaxSourceCharacters, #text)
	end
	return text
end

---------------------------------------------------------------------------------------------------
-- Interface
---------------------------------------------------------------------------------------------------

local function loadWindUI(): any
	-- Without these WindUI waits on Studio-only remotes instead of failing.
	for name, fn in pairs({ loadstring = loadstring or false, writefile = writefile or false, isfolder = isfolder or false, makefolder = makefolder or false }) do
		if not fn then
			error("[EvolutionSim] This executor has no " .. name .. ", which WindUI needs.")
		end
	end
	if not request then
		shared_.request = http_request or function()
			error("this executor has no request function")
		end
	end
	local problems = {}
	for _, url in ipairs(CONFIG.WindUI) do
		local ok, result = pcall(function()
			local source = (game :: any):HttpGet(url)
			local chunk, problem = loadstring(source)
			if not chunk then
				error(problem)
			end
			return chunk()
		end)
		if ok and type(result) == "table" and type(result.CreateWindow) == "function" then
			return result
		end
		table.insert(problems, tostring(result))
	end
	error("[EvolutionSim] WindUI did not load:\n" .. table.concat(problems, "\n"))
end

local WindUI = loadWindUI()

local function notify(title: string, content: string, icon: string?)
	WindUI:Notify({ Title = title, Content = Core.escapeRich(content), Icon = icon or "info", Duration = 6 })
end

-- WindUI swallows callback errors, so report them here.
local function guarded(label: string, fn: (...any) -> ()): (...any) -> ()
	return function(...)
		local ok, problem = xpcall(fn, debug.traceback, ...)
		if not ok then
			warn("[EvolutionSim] " .. label .. ": " .. tostring(problem))
			notify(label .. " failed", string.match(tostring(problem), "^[^\n]*") or "unknown error", "triangle-alert")
		end
	end
end

local Window = WindUI:CreateWindow({
	Title = "Evolution Sim Traits",
	Icon = "dna",
	Author = "place version " .. tostring(game.PlaceVersion),
	Folder = CONFIG.Folder,
	Size = UDim2.fromOffset(580, 430),
	Theme = "Dark",
	SideBarWidth = 150,
	HideSearchBar = false,
	OpenButton = { Title = "Traits", Icon = "dna", Enabled = true, OnlyMobile = false, Draggable = true },
})

local TraitsTab = Window:Tab({ Title = "Traits", Icon = "sparkles" })
local RouteTab = Window:Tab({ Title = "Route", Icon = "route" })
local ReportTab = Window:Tab({ Title = "Report", Icon = "clipboard-list" })

local busy: string? = nil
local cancelRequested = false

local function exclusive(label: string, fn: () -> ())
	if busy then
		notify("Still working", busy .. " is running. Stop it or wait for it to finish.", "loader")
		return
	end
	busy, cancelRequested = label, false
	local ok, problem = xpcall(fn, debug.traceback)
	busy = nil
	if not ok then
		error(problem, 0)
	end
end

local statusCard = TraitsTab:Paragraph({ Title = "Grant route", Desc = "Checking..." })
local routeCard = RouteTab:Paragraph({ Title = "Grant route", Desc = "Checking..." })

local function showRoute(problem: string?)
	local route = Route.current
	local title, text
	if not route then
		title = "Grant route: not set"
		text = "Wings and High Jump are movement, so other players should see those. The other traits only change on your device, because the server decides how your body looks."
	elseif route.confirmed then
		title = "Grant route: confirmed"
		text = Route.describe(route)
	elseif route.stale then
		title = "Grant route: from an older game version"
		text = string.format("Saved on place version %s, now %d. %s", tostring(route.placeVersion), game.PlaceVersion, Route.describe(route))
	else
		title = "Grant route: not confirmed yet"
		text = Route.describe(route)
	end
	if problem then
		text = text .. "\nNote: " .. problem .. "."
	end
	for _, card in ipairs({ statusCard, routeCard }) do
		card:SetTitle(title)
		card:SetDesc(Core.escapeRich(text))
	end
end

Route.onChanged = function()
	showRoute(nil)
end

local buttons: { [any]: { any } } = {}

local function describeTrait(trait: any): string
	local parts = {}
	if trait.rarity then
		table.insert(parts, trait.chance and string.format("%s, %g%%", trait.rarity, trait.chance) or trait.rarity)
	end
	if not trait.attribute then
		table.insert(parts, "not found in this game version")
	elseif Override.value[trait.attribute] ~= nil then
		local on = Override.value[trait.attribute]
		table.insert(parts, on and (Movement.notes[trait.attribute] or "on for you only") or "off for you only")
	elseif serverHas(trait) then
		table.insert(parts, "you have it")
	end
	if trait.result then
		table.insert(parts, trait.result)
	end
	return Core.escapeRich(#parts > 0 and table.concat(parts, " | ") or "Read from the game")
end

local function refreshButtons(trait: any)
	for _, button in ipairs(buttons[trait] or {}) do
		button:SetTitle(Core.escapeRich(trait.name))
		button:SetDesc(describeTrait(trait))
	end
end

local RESULT_TEXT = {
	confirmed = "got it",
	owned = "sent, but you already had it",
	sent = "sent, the server didn't give it",
	unchecked = "sent, can't be checked",
	failed = "call failed",
}

local function giveTrait(trait: any): string
	local route = Route.current
	local status, detail = grant(route, trait, CONFIG.ConfirmWait)
	trait.result = RESULT_TEXT[status]
	refreshButtons(trait)
	if status == "confirmed" and not route.confirmed then
		route.confirmed, route.stale, route.placeVersion = true, false, game.PlaceVersion
		Route.save(route)
		showRoute(nil)
	end
	return status .. (detail and (": " .. detail) or "")
end

local function switchLocally(trait: any, on: boolean): string
	trait.result = nil
	local ok = Override.set(trait, on)
	Movement.step()
	refreshButtons(trait)
	if not ok then
		return "This game version has no trait with that name."
	end
	if Movement.notes[trait.attribute] then
		return on and "On. " .. Movement.notes[trait.attribute] or "Off."
	end
	return (on and "On" or "Off") .. " for you only. Other players don't see it."
end

local function addTraitButton(section: any, trait: any)
	local button = section:Button({
		Title = Core.escapeRich(trait.name),
		Desc = describeTrait(trait),
		Icon = "dna",
		Callback = guarded(trait.name, function()
			if not Route.current then
				local on = trait.attribute ~= nil and LocalPlayer:GetAttribute(trait.attribute) == true
				notify(trait.name, switchLocally(trait, not on), "dna")
				return
			end
			exclusive("Getting " .. trait.name, function()
				notify(trait.name, giveTrait(trait), "dna")
			end)
		end),
	})
	buttons[trait] = buttons[trait] or {}
	table.insert(buttons[trait], button)
end

local bestSection = TraitsTab:Section({ Title = "Best ones", Icon = "star", Opened = true })
for _, name in ipairs(BEST_TRAITS) do
	addTraitButton(bestSection, Catalogue.byId[Core.norm(name)])
end

TraitsTab:Button({
	Title = "Get every trait",
	Desc = "Every trait in the list, one after another",
	Icon = "layers",
	Callback = guarded("Get every trait", function()
		if not Route.current then
			local count = 0
			for _, trait in ipairs(Catalogue.list) do
				if trait.attribute and not CONFIG.ScreenEffects[trait.attribute] then
					switchLocally(trait, true)
					count += 1
				end
			end
			notify(
				"Get every trait",
				string.format("%d traits on. Others should see Wings and High Jump, the rest is for you only. Blind and Colorblind are skipped because they cover your screen.", count),
				"layers"
			)
			return
		end
		exclusive("Get every trait", function()
			local tally = { confirmed = 0, owned = 0, sent = 0, unchecked = 0, failed = 0 }
			for _, trait in ipairs(table.clone(Catalogue.list)) do
				if cancelRequested or not running then
					break
				end
				local status = string.match(giveTrait(trait), "^%l+") :: string
				tally[status] += 1
				task.wait(CONFIG.GrantAllDelay)
			end
			notify(
				"Get every trait",
				string.format(
					"%d confirmed, %d you already had, %d the server didn't give, %d can't be checked, %d failed",
					tally.confirmed,
					tally.owned,
					tally.sent,
					tally.unchecked,
					tally.failed
				),
				"layers"
			)
		end)
	end),
})

local function stopWork()
	cancelRequested = true
end

TraitsTab:Button({ Title = "Stop", Desc = "Stops the running job after its current step", Icon = "square", Callback = stopWork })

TraitsTab:Button({
	Title = "Undo local traits",
	Desc = "Puts back what the server really gave you",
	Icon = "undo-2",
	Callback = guarded("Undo local traits", function()
		Override.clear()
		Movement.step()
		for _, trait in ipairs(Catalogue.list) do
			refreshButtons(trait)
		end
	end),
})

local refreshCatalogue
TraitsTab:Button({
	Title = "Refresh trait list",
	Desc = "Open the game's All Traits panel first so its full list can be read",
	Icon = "refresh-cw",
	Callback = guarded("Refresh trait list", function()
		local before = #Catalogue.list
		refreshCatalogue()
		local found = 0
		for _, trait in ipairs(Catalogue.list) do
			found += trait.attribute and 1 or 0
		end
		notify("Trait list", string.format("%d traits, %d in this game version, %d new", #Catalogue.list, found, #Catalogue.list - before))
	end),
})

local allSection = TraitsTab:Section({ Title = "All traits", Icon = "list", Opened = true })
for _, trait in ipairs(Catalogue.list) do
	addTraitButton(allSection, trait)
end

-- Route tab

local testTrait: any = Catalogue.byId[Core.norm("Wings")]

local function traitNames(): { string }
	local names = {}
	for _, trait in ipairs(Catalogue.list) do
		table.insert(names, trait.name)
	end
	table.sort(names)
	return names
end

local testDropdown = RouteTab:Dropdown({
	Title = "Test trait",
	Desc = "Pick one you don't have, so a change can be seen",
	Values = traitNames(),
	Value = testTrait.name,
	SearchBarEnabled = true,
	Callback = guarded("Test trait", function(name)
		testTrait = Catalogue.byId[Core.norm(name)] or testTrait
	end),
})

local capturedCard
local learnToggle
learnToggle = RouteTab:Toggle({
	Title = "Learn from the game",
	Desc = "Watches the game's own calls and keeps the last one that names a trait",
	Icon = "ear",
	Value = false,
	Callback = guarded("Learn from the game", function(enabled)
		if enabled then
			local ok, problem = Listener.install()
			if not ok then
				notify("Can't listen", tostring(problem), "triangle-alert")
				-- WindUI stores the new value after this callback returns.
				task.defer(function()
					learnToggle:Set(false, false)
				end)
				return
			end
		end
		if Listener.state then
			table.clear(Listener.state.queue)
			Listener.state.active = enabled == true
		end
	end),
})

capturedCard = RouteTab:Paragraph({ Title = "Last captured call", Desc = "Nothing yet" })
local captured: any = nil

Listener.onRoute = function(route, trait)
	captured = route
	capturedCard:SetDesc(Core.escapeRich(string.format("%s (seen with %s)", Route.describe(route), trait.name)))
end

RouteTab:Button({
	Title = "Use captured call",
	Desc = "Makes it the route for every trait button",
	Icon = "check",
	Callback = guarded("Use captured call", function()
		if not captured then
			notify("Nothing captured", "Turn on Learn from the game, then do something with a trait in the game.", "ear")
			return
		end
		Route.set(captured)
		Route.save(captured)
	end),
})

local manualSection = RouteTab:Section({ Title = "Set it by hand", Icon = "wrench", Opened = false })
local manualRemote: string? = nil
local manualArgs = '["$TRAIT"]'

local function remoteLabels(): { string }
	local labels = {}
	for index, record in ipairs(Remotes.list) do
		if index > 150 then
			break
		end
		labels[index] = record.label
	end
	return labels
end

local remoteDropdown = manualSection:Dropdown({
	Title = "Remote",
	Desc = "Best matches first",
	Values = {},
	SearchBarEnabled = true,
	MenuWidth = 300,
	Callback = guarded("Remote", function(label)
		manualRemote = label
	end),
})

manualSection:Input({
	Title = "Arguments",
	Desc = 'JSON list, for example ["GiveTrait", "$TRAIT"]',
	Value = manualArgs,
	Placeholder = '["$TRAIT"]',
	Callback = guarded("Arguments", function(text)
		manualArgs = text
	end),
})

manualSection:Button({
	Title = "Test this route",
	Desc = "Sends the test trait once and keeps the route",
	Icon = "send",
	Callback = guarded("Test this route", function()
		local record = manualRemote and Remotes.byLabel[manualRemote]
		if not record then
			notify("Pick a remote", "Choose one from the Remote list first.", "wrench")
			return
		end
		-- iOS types curly quotes by default.
		local straight = string.gsub(string.gsub(manualArgs, "“", '"'), "”", '"')
		local ok, args = pcall(decodeJson, straight)
		if not ok or type(args) ~= "table" or #args == 0 then
			notify("Arguments not valid", 'Use a JSON list such as ["$TRAIT"].', "triangle-alert")
			return
		elseif not Core.namesTrait(args) then
			notify("Arguments not valid", "Put $TRAIT where the trait name goes.", "triangle-alert")
			return
		end
		exclusive("Route test", function()
			local route = {
				remote = record.instance,
				label = record.label,
				method = methodFor(record.instance),
				args = args,
				source = "manual",
				placeVersion = game.PlaceVersion,
				detached = segmentsOf(record.instance) == nil,
			}
			Route.set(route)
			local result = giveTrait(testTrait)
			Route.save(route)
			notify(testTrait.name, result, "send")
		end)
	end),
})

-- Report tab

local reportCard = ReportTab:Paragraph({
	Title = "Game report",
	Desc = "Lists the game's remotes, trait data and client calls. Your name and user id are replaced with (me).",
})

local function deliver(text: string, file: string)
	local done = {}
	local copy = setclipboard or toclipboard
	if type(copy) == "function" and pcall(copy, text) then
		table.insert(done, "copied")
	end
	if type(writefile) == "function" and pcall(function()
		ensureFolder()
		writefile(file, text)
	end) then
		table.insert(done, "saved to " .. file)
	end
	if #done == 0 then
		print(text)
	end
	local outcome = #done > 0 and table.concat(done, " and ") or "printed to the console, because this executor can't copy or save"
	reportCard:SetDesc(string.format("%d characters, %s", #text, outcome))
	notify("Ready", outcome, "clipboard-check")
end

local function showProgress(progress: string)
	reportCard:SetDesc(Core.escapeRich(progress))
end

ReportTab:Button({
	Title = "Copy trait code",
	Desc = "Copies the game code that decides how traits are given",
	Icon = "file-code",
	Callback = guarded("Copy trait code", function()
		exclusive("Copy trait code", function()
			deliver(Report.sources(showProgress), CONFIG.SourceFile)
		end)
	end),
})

ReportTab:Button({
	Title = "Copy report",
	Desc = "Copies the list of remotes, traits and calls",
	Icon = "clipboard-copy",
	Callback = guarded("Copy report", function()
		exclusive("Copy report", function()
			Remotes.scan()
			refreshCatalogue()
			deliver(Report.build(showProgress), CONFIG.ReportFile)
		end)
	end),
})

---------------------------------------------------------------------------------------------------
-- Start and stop
---------------------------------------------------------------------------------------------------

local dropdownDirty = false

Catalogue.onAdded = function(trait)
	addTraitButton(allSection, trait)
	dropdownDirty = true
end
Catalogue.onChanged = function(trait)
	refreshButtons(trait)
	dropdownDirty = true
end

local function syncDropdown()
	if dropdownDirty then
		dropdownDirty = false
		testDropdown:Refresh(traitNames())
	end
end

refreshCatalogue = function()
	Catalogue.readAttributes()
	Catalogue.readPanel()
	Catalogue.readModules()
	syncDropdown()
end

local function stop()
	if not running then
		return
	end
	running, cancelRequested = false, true
	if Listener.state then
		Listener.state.active = false
		table.clear(Listener.state.queue)
	end
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
	Override.clear()
	Movement.step()
end

Window:OnDestroy(stop)

shared_.EvolutionSimTraits = {
	Core = Core,
	Catalogue = Catalogue,
	Route = Route,
	Remotes = Remotes,
	Stop = function()
		if running then
			stop()
			Window:Destroy()
		end
	end,
}

TraitsTab:Select()
Remotes.scan()
remoteDropdown:Refresh(remoteLabels())
showRoute(Route.load())

task.spawn(guarded("Reading the trait list", refreshCatalogue))

local traitByAttribute: { [string]: any } = {}
table.insert(
	connections,
	LocalPlayer.AttributeChanged:Connect(function(attribute)
		if not string.match(attribute, CONFIG.TraitAttribute) then
			return
		end
		Override.onChanged(attribute)
		if not traitByAttribute[attribute] then
			Catalogue.readAttributes()
			for _, trait in ipairs(Catalogue.list) do
				if trait.attribute then
					traitByAttribute[trait.attribute] = trait
				end
			end
		end
		if traitByAttribute[attribute] then
			refreshButtons(traitByAttribute[attribute])
		end
	end)
)

local panelDirtyAt: number? = nil
local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
if playerGui then
	table.insert(
		connections,
		playerGui.DescendantAdded:Connect(function(node)
			if node:IsA("TextLabel") then
				panelDirtyAt = panelDirtyAt or os.clock()
			end
		end)
	)
end

task.spawn(guarded("Background loop", function()
	while running do
		Listener.drain()
		Movement.step()
		if panelDirtyAt and os.clock() - panelDirtyAt >= 3 then
			panelDirtyAt = nil
			Catalogue.readPanel()
			syncDropdown()
		end
		task.wait(0.25)
	end
end))
