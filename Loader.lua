local KING_LEGACY_SCRIPT = "https://raw.githubusercontent.com/User0145/Onion-Research/refs/heads/main/KingLegacy.lua"

local PlaceScripts = {
	[89528376983973]  = "https://raw.githubusercontent.com/User0145/Onion-Research/refs/heads/main/MazePVPOPENSRC.lua",
	[14807448145]     = "https://raw.githubusercontent.com/User0145/Onion-Research/refs/heads/main/ThaiBanCity.lua",
	[75616037906915]  = "https://raw.githubusercontent.com/User0145/Onion-Research/refs/heads/main/Projeto%20Remasterizado.lua",
	[103854444055060] = "https://raw.githubusercontent.com/User0145/Onion-Research/refs/heads/main/SilentAssassins.lua",
}

local url = PlaceScripts[game.PlaceId] or KING_LEGACY_SCRIPT
local name = (url:match("([^/]+)%.lua$") or "script"):gsub("%%20", " ")

local function fail(msg)
	warn("[Loader] " .. name .. ": " .. msg)
	pcall(function()
		game:GetService("StarterGui"):SetCore("SendNotification", {
			Title = "Loader", Text = name .. ": " .. msg:sub(1, 180), Duration = 10,
		})
	end)
end

local ok, src = pcall(function()
	return game:HttpGet(url .. "?t=" .. os.time())
end)
if not ok then
	return fail("download failed: " .. tostring(src))
end
if type(src) ~= "string" or #src == 0 then
	return fail("the download was empty")
end
if src:sub(1, 3) == "404" or src:find("^%s*<") then
	return fail("file not found on GitHub - check the file name and that it was pushed: " .. url)
end

if src:sub(1, 3) == "\239\187\191" then
	src = src:sub(4)
end

local fn, compileErr = loadstring(src, "=" .. name)
if not fn then
	return fail("doesn't compile: " .. tostring(compileErr))
end

local ran, runErr = xpcall(fn, function(e)
	return tostring(e) .. "\n" .. debug.traceback()
end)
if not ran then
	fail("error while running: " .. tostring(runErr))
end
