-- Use monitors detected for this machine when available; otherwise fall back
-- to Hyprland's preferred/auto settings.
local home = os.getenv("HOME") or ""
local generated = home .. "/.config/hypr/configs/monitors.generated.lua"
local loaded = false
local file = io.open(generated, "r")
if file then
    file:close()
    local ok, err = pcall(dofile, generated)
    if ok then
        loaded = true
    else
        io.stderr:write("monitors.lua: failed to load " .. generated .. ": " .. tostring(err) .. "\n")
    end
end

if not loaded then
    hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
end
