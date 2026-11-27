--[[
    Rivals AimKill — Loader
    ========================
    Thay RAW_URL bên dưới bằng link raw GitHub / Pastebin của script.

    Dùng:
        loadstring(game:HttpGet("https://raw.githubusercontent.com/YOU/REPO/main/loader.lua"))()
]]

local RAW_URL = "https://raw.githubusercontent.com/TênBạn/TênRepo/main/Rivals_AimKill.lua"

-- ── Loader với retry & version check ──────────────────────────────────
local MAX_RETRY = 3
local function load(attempt)
    attempt = attempt or 1
    local ok, result = pcall(function()
        return game:HttpGet(RAW_URL, true)
    end)
    if not ok or not result or result == "" then
        if attempt < MAX_RETRY then
            warn("[Loader] Lần thử " .. attempt .. " thất bại, thử lại...")
            task.wait(1)
            return load(attempt + 1)
        else
            error("[Loader] Không tải được script sau " .. MAX_RETRY .. " lần!")
        end
    end
    return result
end

local src = load()
local fn, err = loadstring(src)
if not fn then
    error("[Loader] Lỗi compile: " .. tostring(err))
end
fn()
print("[Loader] Rivals AimKill đã tải thành công!")
