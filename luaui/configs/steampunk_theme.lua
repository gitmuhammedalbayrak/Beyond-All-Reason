-- BAR-TR-Steampunk Optional UI & Faction Theme Configuration
-- License: GNU GPL, v2 or later
-- NOTE: Optional theme configuration; disabled by default to preserve upstream visuals
-- until explicitly opted in by widgets or players.

local theme = {
	name = "BAR-TR-Steampunk",
	version = "0.1.0-mvp",
	enabled_by_default = false,

	factions = {
		arm = {
			id = "arm",
			label = "Türkler",
			label_en = "Turks",
			-- Normalized RGBA (0..1)
			primary = { 0.722, 0.451, 0.200, 1.0 },   -- #B87333 (Copper / Bakır)
			secondary = { 0.549, 0.353, 0.169, 1.0 }, -- #8C5A2B (Bronze / Bronz)
			accent = { 0.055, 0.302, 0.392, 1.0 },    -- #0E4D64 (Deep Turquoise / Koyu Turkuaz)
			deep = { 0.075, 0.161, 0.239, 1.0 },      -- #13293D (Navy / Lacivert)
			hex = {
				primary = "#B87333",
				secondary = "#8C5A2B",
				accent = "#0E4D64",
				deep = "#13293D",
			},
		},
		cor = {
			id = "cor",
			label = "Siyonistler",
			label_en = "Zionists",
			-- Normalized RGBA (0..1)
			primary = { 0.773, 0.627, 0.349, 1.0 },   -- #C5A059 (Brass / Pirinç)
			secondary = { 0.651, 0.518, 0.243, 1.0 }, -- #A6843E (Aged Gold / Eskitilmiş Altın)
			accent = { 0.863, 0.890, 0.918, 1.0 },    -- #DCE3EA (Silver White / Gümüşi Beyaz)
			deep = { 0.165, 0.145, 0.118, 1.0 },      -- #2A251E (Dark Brass Shadow)
			hex = {
				primary = "#C5A059",
				secondary = "#A6843E",
				accent = "#DCE3EA",
				deep = "#2A251E",
			},
		},
	},

	ui = {
		surface = { 0.110, 0.090, 0.071, 0.92 },        -- #1C1712 (Dark hammered bronze panel)
		surface_alt = { 0.149, 0.118, 0.090, 0.94 },    -- #261E17 (Raised copper-slate panel)
		border = { 0.549, 0.353, 0.169, 0.85 },         -- #8C5A2B (Antique bronze frame)
		border_strong = { 0.773, 0.627, 0.349, 0.95 },  -- #C5A059 (Burnished brass trim)
		highlight = { 0.722, 0.451, 0.200, 1.0 },       -- #B87333 (Copper hover/active)
		highlight_alt = { 0.055, 0.302, 0.392, 0.95 },  -- #0E4D64 (Patina turquoise focus)
		text = { 0.941, 0.910, 0.851, 1.0 },            -- #F0E8D9 (Warm parchment text)
		muted = { 0.667, 0.600, 0.502, 1.0 },           -- #AA9980 (Aged brass secondary text)
		danger = { 0.745, 0.235, 0.180, 1.0 },          -- #BE3C2E (Oxidized iron warning)
		success = { 0.251, 0.549, 0.471, 1.0 },         -- #408C78 (Verdigris patina OK)
		hex = {
			surface = "#1C1712",
			surface_alt = "#261E17",
			border = "#8C5A2B",
			border_strong = "#C5A059",
			highlight = "#B87333",
			highlight_alt = "#0E4D64",
			text = "#F0E8D9",
			muted = "#AA9980",
			danger = "#BE3C2E",
			success = "#408C78",
		},
	},
}

return theme
