-- The Moonlight player clock, as in the Jellyfin theme: a pill in the top right with the
-- time of day and, in a sub-pill, the time left. It steps aside while uosc's top bar
-- shows, since that bar carries its own title and controls. It shows in fullscreen
-- while uosc's thin progress bar is up (uosc/toggle-progress), which
-- patches/uosc-timeline-progress.patch publishes.

local function bgr(hex)
    return hex:sub(5, 6) .. hex:sub(3, 4) .. hex:sub(1, 2)
end

-- The TV pill's colours: a faint dark glass and dimmed text, readable on a bright scene
-- without pulling the eye. ASS alpha is the inverse of CSS opacity (00 is opaque).
local PILL = { fill = bgr("0D0E17"), fill_a = "A6", text = bgr("EEEEFA"), text_a = "73" }
local LEFT = { fill = bgr("0D0E17"), fill_a = "BF", text = bgr("EEEEFA"), text_a = "94" }

local overlay = mp.create_osd_overlay("ass-events")
-- Never shown: it renders a string off screen so its real width sizes the pill.
local ruler = mp.create_osd_overlay("ass-events")
ruler.hidden, ruler.compute_bounds = true, true

local function text_width(tags, text, w, h)
    ruler.res_x, ruler.res_y = w, h
    ruler.data = string.format("{\\an7\\pos(0,0)\\bord0\\shad0%s}%s", tags, text)
    local b = ruler:update()
    return b and b.x1 and b.x1 - b.x0 or 0
end

local function round(x)
    return math.floor(x + 0.5)
end

-- the Counter cut holds digits only, so ':' and '-' come from Allo Moonlight
local function counter_digits(s)
    return (s:gsub("%d+", "{\\fnAllo Moonlight Counter}%0{\\fnAllo Moonlight}"))
end

local function rrect_draw(w, h, r)
    r = math.min(r, w / 2, h / 2)
    local k = r * 0.4477
    return string.format(
        "m %.1f 0 l %.1f 0 b %.1f 0 %.1f %.1f %.1f %.1f l %.1f %.1f b %.1f %.1f %.1f %.1f %.1f %.1f "
            .. "l %.1f %.1f b %.1f %.1f 0 %.1f 0 %.1f l 0 %.1f b 0 %.1f %.1f 0 %.1f 0",
        r, w - r, w - k, w, k, w, r,
        w, h - r, w, h - k, w - k, h, w - r, h,
        r, h, k, h, h - k, h - r,
        r, k, k, r
    )
end

-- The patched uosc top bar publishes its drawn bottom edge; without the patch, uosc shows
-- its bar while the pointer is near the top, so that stands in.
local function top_bar_shown(s)
    local drawn = mp.get_property_native("user-data/moonlight/top_bar_bottom")
    if drawn then
        return drawn > 0
    end
    local mouse = mp.get_property_native("mouse-pos")
    return mouse and mouse.hover and mouse.y < round(120 * s) or false
end

-- -37:10, or -1:02:05 past an hour; at 2x speed the time left halves, as the wall clock sees it.
local function time_left()
    local left = mp.get_property_number("playtime-remaining")
    if not left or left < 0 then
        return nil
    end
    left = math.floor(left)
    local h, m, sec = math.floor(left / 3600), math.floor(left / 60) % 60, left % 60
    return h > 0 and string.format("-%d:%02d:%02d", h, m, sec) or string.format("-%d:%02d", m, sec)
end

-- pause-indicator.lua shares the corner and steps below this edge, as it does below the top bar.
local published
local function publish(bottom)
    if bottom ~= published then
        published = bottom
        mp.set_property_native("user-data/moonlight/clock_bottom", bottom)
    end
end

local function hide()
    overlay:remove()
    publish(0)
end

local function draw()
    local dim = mp.get_property_native("osd-dimensions")
    -- Only in fullscreen, where the taskbar clock is hidden, and with the progress bar.
    local shown = mp.get_property_native("fullscreen") and mp.get_property_native("user-data/moonlight/progress_shown")
    if not shown or mp.get_property_native("idle-active") or not dim or not dim.w or dim.w == 0 then
        return hide()
    end
    local w, h = dim.w, dim.h
    -- Sizes are px at 1080 window lines, as the Jellyfin pill is a fixed share of the screen.
    local s = h / 1080
    if top_bar_shown(s) then
        return hide()
    end
    -- Allo at 15 px with equal-width Counter digits, so the pill keeps one width; the bold clock beside the regular time left.
    local fs = round(15 * s)
    local clock_tags = string.format("\\fnAllo Moonlight\\fs%d\\b1", fs)
    local left_tags = string.format("\\fnAllo Moonlight\\fs%d\\b0", fs)
    local clock, left = counter_digits(os.date("%H:%M")), time_left()
    left = left and counter_digits(left)
    local pad, inset, gap, left_pad = round(9 * s), round(3 * s), round(6 * s), round(8 * s)
    local clock_w = text_width(clock_tags, clock, w, h)
    local left_w = left and round(text_width(left_tags, left, w, h) + 2 * left_pad) or 0
    local ph = round(fs * 1.25 + 2 * inset)
    local pw = round(pad + clock_w + (left and gap + left_w + inset or pad))
    local x, y = w - round(18 * s) - pw, round(14 * s)

    local a = {}
    a[#a + 1] = string.format("{\\an7\\pos(%d,%d)\\bord0\\shad0\\4a&HFF&\\1c&H%s&\\1a&H%s&\\p1}%s{\\p0}",
        x, y, PILL.fill, PILL.fill_a, rrect_draw(pw, ph, round(8 * s)))
    a[#a + 1] = string.format("{\\an4\\pos(%d,%d)%s\\bord0\\shad0\\4a&HFF&\\q2\\1c&H%s&\\1a&H%s&}%s",
        x + pad, y + round(ph / 2), clock_tags, PILL.text, PILL.text_a, clock)
    if left then
        -- 8 px outer corner minus the inset, as the Jellyfin sub-pill.
        local lx, lh = x + pw - inset - left_w, ph - 2 * inset
        a[#a + 1] = string.format("{\\an7\\pos(%d,%d)\\bord0\\shad0\\4a&HFF&\\1c&H%s&\\1a&H%s&\\p1}%s{\\p0}",
            lx, y + inset, LEFT.fill, LEFT.fill_a, rrect_draw(left_w, lh, round(5 * s)))
        a[#a + 1] = string.format("{\\an5\\pos(%d,%d)%s\\bord0\\shad0\\4a&HFF&\\q2\\1c&H%s&\\1a&H%s&}%s",
            lx + round(left_w / 2), y + round(ph / 2), left_tags, LEFT.text, LEFT.text_a, left)
    end
    overlay.res_x, overlay.res_y = w, h
    overlay.data = table.concat(a, "\n")
    overlay:update()
    publish(y + ph)
end

mp.add_periodic_timer(1, draw)
for _, prop in ipairs({ "fullscreen", "osd-dimensions", "idle-active", "mouse-pos", "user-data/moonlight/top_bar_bottom", "user-data/moonlight/progress_shown", "speed", "seeking" }) do
    mp.observe_property(prop, "native", draw)
end
