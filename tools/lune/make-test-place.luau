--[[
	Builds a local test place without touching the published one.

	  .local/bin/rojo.exe build -o build/scripts.rbxl
	  .local/bin/lune.exe run tools/lune/make-test-place.luau build/base.rbxl build/scripts.rbxl build/test-N.rbxl

	`base.rbxl` is any local place that already holds a World (for example one where
	WorldBuilder.build() was run once and saved). Every script root that Rojo maps
	(Shared, Server, Build, Client) is replaced by the fresh copy from `scripts.rbxl`; the
	World, lighting and everything else in the base place are kept.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local basePath, scriptsPath, outPath = process.args[1], process.args[2], process.args[3]
assert(basePath and scriptsPath and outPath, "usage: base.rbxl scripts.rbxl out.rbxl")

local base = roblox.deserializePlace(fs.readFile(basePath))
local scripts = roblox.deserializePlace(fs.readFile(scriptsPath))

local roots = {
	{ "ReplicatedStorage", "Shared" },
	{ "ServerScriptService", "Server" },
	{ "ServerStorage", "Build" },
	{ "StarterPlayer", "StarterPlayerScripts", "Client" },
}

local function find(root, path)
	local node = root
	for _, name in path do
		node = node:FindFirstChild(name)
		if not node then
			return nil
		end
	end
	return node
end

for _, path in roots do
	local fresh = find(scripts, path)
	assert(fresh, "Rojo output is missing " .. table.concat(path, "."))
	local parentPath = table.clone(path)
	table.remove(parentPath)
	local parent = find(base, parentPath)
	assert(parent, "base place is missing " .. table.concat(parentPath, "."))
	local old = parent:FindFirstChild(path[#path])
	if old then
		old:Destroy()
	end
	fresh.Parent = parent
end

fs.writeFile(outPath, roblox.serializePlace(base))
print("wrote " .. outPath)
