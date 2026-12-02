--!strict
-- plus: 0.2.138's session cards (shell/session_info.rs), drawn with the panel
-- home's own rows: where the session runs (device, project, branch) and its
-- project's actions in one card, its running dev servers (ports) in another.
-- The lanes card (side chats, subagents) stands under them, screens/chat/lanes.
--
--   Details.Info { session = fn }    device, project, branch, then Actions
--   Details.Ports { session = fn }   a row a server, 3 first then "Show N more"
--   Details.Card(id, children)       the solid card both stand in
--   Details.WIDTH                    session_info.rs SESSION_CARD_WIDTH

local Home = require("@app/screens/panel/home")
local Previews = require("@app/screens/panel/previews")
local PanelHome = require("@ds/panel_home")
local locale = require("@ds/locale")
local material = require("@ds/material")

local M = {}

M.WIDTH = 272

-- ports shown first, and how many more each "Show more" adds (session_info.rs)
local PORTS_INITIAL, PORTS_PAGE = 3, 10

function M.Card(id: string, children: { Node }, max_h: (() -> number)?, measured: State<number>?): Node
	local box: { [any]: any } = {
		id = id,
		w = M.WIDTH,
		shrink = 0,
		rounded = "$radius.xl",
		border = 1,
		border_color = "$zeron.settings.edge",
		-- plus: the menus' frosted glass, as 0.2.138's cards are (session_info.rs `popover::surface_bg` under
		-- `frost::frosted`); solid where menus can't see through
		bg = function(): string
			return if material.menus_see_through() then "$zeron.menu.tint" else "$zeron.menu.solid"
		end,
		backdrop_blur = function(): any
			return if material.menus_see_through() then "$zeron.menu.blur" else 0
		end,
	}
	if max_h and measured then
		-- plus: session_info.rs render_session_ports: past a third of the window the rows scroll inside
		box.max_h = max_h
		box.overflow = "hidden"
		-- (A scroll has no size of its own: it is as tall as its rows, to that.)
		table.insert(
			box,
			ui.scroll {
				w_full = true,
				h = function(): number
					local own = measured:get()
					return if own > 0 then math.min(own, max_h()) else max_h()
				end,
				overscroll = "contain",
				ui.column {
					w_full = true,
					p = "$space.1",
					gap = "$zeron.list.gap",
					on_resize = function(size: { w: number, h: number })
						if measured:peek() ~= size.h then
							measured:set(size.h)
						end
					end,
					table.unpack(children),
				},
			}
		)
	else
		box.p = "$space.1"
		box.gap = "$zeron.list.gap"
		for _, c in children do
			table.insert(box, c)
		end
	end
	return ui.column(box)
end

M.Info = ui.component(function(props: { session: () -> string? }): Node
	return ui.presence(function(): string
		return props.session() or ""
	end, function(sid: string): Node
		if sid == "" then
			return ui.div {}
		end
		local home = {
			open_action = function(title: string, run: { [string]: any })
				(require :: any)("@app/screens/panel").open_action(sid, title, run)
			end,
		}
		return M.Card("session-info", { Home.Info(sid), Home.Actions(home :: any, sid) })
	end)
end)

M.Ports = ui.component(function(props: { session: () -> string?, open_url: (session: string, url: string) -> (), max_h: (() -> number)? }): Node
	local shown = ui.use_state(PORTS_INITIAL)
	local measured = ui.use_state(0)
	ui.effect(function()
		local s = props.session()
		shown:set(PORTS_INITIAL)
		if s then
			ui.on_cleanup(Previews.use(s))
		end
	end)
	local held = Previews.hold(props.session)
	local rows = ui.computed(function(): { any }
		local out = {}
		for i, sv in held() do
			if i <= shown:get() then
				table.insert(out, sv)
			end
		end
		return out
	end)
	local function row(_sv: any, _i: State<number>, now: State<any>): Node
		return PanelHome.Row {
			icon = "global",
			label = function(): string
				local sv = now:get()
				return if sv.name and sv.name ~= "" then sv.name else (string.match(sv.url or "", "^%a+://([^/]+)") or "")
			end,
			tooltip = function(): string
				return now:get().url or ""
			end,
			trail = ui.text {
				function(): string
					return `:{now:get().port}`
				end,
				shrink = 0,
				font = "$font.mono",
				text_size = ui.raw(11, "plus: session_info.rs port label"),
				color = "$text.secondary",
			},
			on_click = function()
				local s, url = props.session(), now:peek().url
				if s and url then
					props.open_url(s, url)
				end
			end,
		}
	end
	return ui.show(function(): boolean
		return #held() > 0
	end, M.Card("session-ports", {
		PanelHome.Heading { label = locale.t("panel.home.ports") },
		ui.each(rows, row, {
			key = function(sv: any): string
				return `{sv.id}:{sv.port}`
			end,
			w_full = true,
			gap = "$zeron.list.gap",
		}),
		ui.show(function(): boolean
			return #held() > shown:get()
		end, PanelHome.Row {
			label = function(): string
				return locale.s("ds.session_lanes.show_more", { n = math.min(#held() - shown:get(), PORTS_PAGE) })
			end,
			tone = "muted",
			on_click = function()
				shown:set(shown:peek() + PORTS_PAGE)
			end,
		}),
	}, props.max_h, measured))
end)

return M
