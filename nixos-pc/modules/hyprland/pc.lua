-- SUPER+1-5 -> DP-1, SUPER+6-0 -> HDMI-A-1 (also sets hyprsplit priority)
set_workspace_monitors({ "DP-1", "HDMI-A-1" })

hl.monitor({
    output = "HDMI-A-1",
    mode = "2560x1440@59.95",
    position = "0x0",
    scale = 1,
})

hl.monitor({
    output = "DP-1",
    mode = "3440x1440@174.96",
    position = "2560x0",
    scale = 1,
    bitdepth = 10,
    cm = "hdr",
    sdrbrightness = 2,
    sdrsaturation = 1.1,
    sdr_min_luminance = 0.005,
    -- VRR off since 2026-12: with kernel zen 7.3.6 (7.0.10 was fine) VRR
    -- engaging on DP-1 (175Hz, HDR, 10-bit) dropped synced presentation to
    -- ~2fps on screen while games reported 240fps - with Xwayland or native
    -- Wayland, old or new Mesa. vrr = 0 fixed vsync-on games; the kernel also
    -- logged "DC: failed to blank crtc" / REG_WAIT timeouts on a live mode
    -- change. TODO (todo.md): retry vrr = 2 after kernel updates - test with
    -- `rebuild-boot` + reboot, never a live monitor change (that hung Hyprland).
    vrr = 0,
})

hl.config({
    render = {
        direct_scanout = false,
    },
    -- Lets games that ask for it (vsync off) tear instead of waiting on
    -- Hyprland's frame timing - only windows that request tearing are
    -- affected. Found while chasing the VRR bug above (Caelestia's game mode
    -- sets this, which is why it "fixed" games); kept for low-latency games.
    general = {
        allow_tearing = true,
    },
})

-- Native workspace rules to set default layouts per monitor
hl.workspace_rule({
    workspace = "m[DP-1]",
    layout = "dwindle",
})

hl.workspace_rule({
    workspace = "m[HDMI-A-1]",
    layout = "dwindle",
})

hl.config({
    scrolling = {
        -- direction = "up",
        wrap_focus = true,
        wrap_swapcol = true,
        column_width = 0.33,
        fullscreen_on_one_column = false,
    },
    master = {
        orientation = "center",
        mfact = 0.33,
    }
})
