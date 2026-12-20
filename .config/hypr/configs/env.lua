hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("TERMINAL", "kitty")

-- Load machine-specific variables produced by scripts/detect-hardware.sh.
local home = os.getenv("HOME") or ""
local generated = home .. "/.config/hypr/configs/hardware.generated.lua"
local file = io.open(generated, "r")
if file then
    file:close()
    local ok, err = pcall(dofile, generated)
    if not ok then
        io.stderr:write("env.lua: failed to load " .. generated .. ": " .. tostring(err) .. "\n")
    end
end
