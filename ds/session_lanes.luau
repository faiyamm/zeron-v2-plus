--!strict
-- A session's lanes, as the shipping app's details card lists them
-- (crates/ui shell/session_lanes.rs): its side chats and its subagents.
--
-- Side chats, newest first. With none yet, "New side chat" and "Fork chat"
-- are its two rows; once there are some, they're icon buttons on its
-- heading. Subagents (only when there are any), under a rule: the running
-- ones first, then those not yet heard from, and the finished ones folded
-- into one row, "{n} finished", that opens them. Each list shows 8 rows,
-- then "Show N more" (10 at a time). A row: its state (a spinner working, a
-- check done, a dot otherwise), its agent's mark, its title and how long
-- ago. What's folded and how far a list is shown start again for another
-- session.
--
--   SessionLanes {
--     session = function() return id end,      -- whose lanes (resets the folds)
--     side = function() return { Child } end,  -- { id, title, status?, agent?, updated }
--     subagents = function() return { Sub } end, -- { ref, title, status?, agent?, at? }
--     on_new = fn, on_fork = fn, on_open_side = fn(child), on_open_subagent = fn(sub),
--   }

local Icon = require("@self/icon")
local material = require("@self/material")
local IconButton = require("@self/icon_button").IconButton
local Mark = require("@self/mark")
local control = require("@self/control")
local status = require("@self/status")
local locale = require("@self/locale")
local FadeText = require("@self/fade_text")
local PanelHome = require("@self/panel_home")
local SessionRow = require("@self/session_row")
local ContextMenu = require("@self/context_menu")

-- plus: 0.2.138 fork.svg (crates/ui/assets/icons/fork.svg)
local FORK_SVG = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M12 15.5V12M6 8.5V10a2 2 0 0 0 2 2h8a2 2 0 0 0 2-2V8.5"/><circle cx="12" cy="17.75" r="2.25"/><circle cx="6" cy="6.25" r="2.25"/><circle cx="18" cy="6.25" r="2.25"/></svg>'
local function ForkIcon(size: number): Node
	return ui.svg { src = `code:{FORK_SVG}`, w = size, h = size, shrink = 0, aria_hidden = true, tint = "currentColor" }
end

-- plus: `pr` is a side chat's pull request ({ number, state?, title? }), drawn as the sidebar's badge; core gives none today
export type Child = { id: string, title: string, status: string?, agent: string?, updated: number?, pr: { number: number, state: string?, title: string? }? }
export type Sub = { ref: string, title: string, status: string?, agent: string?, at: number? }
export type Props = {
	session: () -> string?,
	side: () -> { Child },
	subagents: () -> { Sub },
	on_new: () -> (),
	on_fork: () -> (),
	on_open_side: (child: Child) -> (),
	on_open_subagent: (sub: Sub) -> (),
	-- plus: a side chat's menu on a secondary click (ds/context_menu's entries), the sidebar's session menu
	side_menu: ((child: Child) -> { any }?)?,
	w: number?,
	-- plus: the card's tallest (a function: the window's half)
	max_h: (() -> number)?,
}

-- Rows a list shows at first, and how many more each "Show more" adds.
local FIRST, PAGE = 8, 10
-- The card's corner and its inset: its rows' corner nests inside both.
local CARD_RADIUS = "$radius.xl"
local INSET = "$space.1"

local function row_radius(): any
	return ui.raw(control.nest(CARD_RADIUS, 1, INSET), "a row's corner, nested in the card's")
end

-- plus: spaces.rs status_dot_color: the dot's tint and strength by state; idle is the ink at 0.14
local DOT: { [string]: { color: string, alpha: number } } = {
	waiting = { color = "$zeron.status.dot.waiting", alpha = 0.55 },
	input = { color = "$zeron.status.dot.input", alpha = 0.6 },
	failed = { color = "$zeron.status.dot.failed", alpha = 0.65 },
}

-- A lane's state, as a mark in a 16 slot: working spins, done is a 12 check,
-- the rest a 6 dot.
local function mark(kind: () -> string?): Node
	return ui.switch(function(): string
		local k = kind()
		return if k == "working" or k == "running" then "working" elseif k == "done" then "done" else "dot"
	end, {
		working = status.StatusIcon { kind = "working", size = 14 },
		done = status.StatusIcon { kind = "done", size = 12 },
		dot = ui.row {
			w = 16,
			h = 16,
			items = "center",
			justify = "center",
			ui.div {
				w = 6,
				h = 6,
				rounded = "$radius.full",
				bg = function(): string
					local d = DOT[kind() or ""]
					return if d then d.color else "$text.primary"
				end,
				opacity = function(): number
					local d = DOT[kind() or ""]
					return if d then d.alpha else 0.14
				end,
			},
		},
	})
end

-- One lane's row: what it is, whose, its title and when.
local function lane(props: {
	label: () -> string,
	name: () -> string,
	kind: () -> string?,
	agent: () -> string?,
	at: () -> number?,
	fallback_icon: Icon.Name,
	on_click: () -> (),
	pr: (() -> any?)?,
	menu: (() -> { any }?)?,
}): Node
	local hovered = ui.use_state(false)
	local row = ui.button {
		label = props.label,
		w_full = true,
		h = PanelHome.ROW_H,
		px = "$space.2",
		gap = "$space.2",
		items = "center",
		rounded = row_radius(),
		bg = function(): string
			return if hovered:get() then "$hover" else "#00000000"
		end,
		hover = {},
		active = {},
		on_hover = function(inside: boolean)
			hovered:set(inside)
		end,
		on_click = props.on_click,
		mark(props.kind),
		ui.switch(function(): string
			return if props.agent() then "mark" else "icon"
		end, {
			-- plus: session_lanes.rs harness mark, 13 at 0.8
			mark = ui.div {
				opacity = 0.8,
				Mark {
					name = function(): any
						return props.agent() or "claude"
					end,
					size = 13,
					bare = true,
				},
			},
			icon = ui.div { color = "$text.tertiary", Icon { name = props.fallback_icon, size = 15 } },
		}),
		FadeText { props.name, grow = 1, min_w = 0, text_size = "$font.size.md", color = "$text.primary" },
		if props.pr
			then ui.presence(function(): string
				local pr = (props.pr :: any)()
				return if pr then `{pr.number}:{pr.state or ""}` else ""
			end, function(key: string): Node
				local pr = (props.pr :: any)()
				return if key == "" or not pr then ui.div {} else SessionRow.pr_badge(pr)
			end, { shrink = 0 })
			else nil,
		ui.text {
			function(): string
				local at = props.at()
				return if at then status.ago(status.since(at)) else ""
			end,
			shrink = 0,
			tabular = true,
			text_size = "$font.size.xs",
			color = "$text.tertiary",
		},
	}
	local menu = props.menu
	if menu then
		return ContextMenu {
			label = locale.t("ds.sidebar.session_actions"),
			ring = "$radius.md",
			w_full = true,
			shrink = 0,
			items = function(): any
				return menu()
			end,
			row,
		}
	end
	return row
end

-- An action row (a lane list with nothing in it yet).
local function action(icon: Icon.Name | Node, words: Message, on_click: () -> ()): Node
	local hovered = ui.use_state(false)
	return ui.button {
		label = words,
		w_full = true,
		h = PanelHome.ROW_H,
		px = "$space.2",
		gap = "$space.2",
		items = "center",
		rounded = row_radius(),
		color = "$text.secondary",
		bg = function(): string
			return if hovered:get() then "$hover" else "#00000000"
		end,
		hover = {},
		active = {},
		on_hover = function(inside: boolean)
			hovered:set(inside)
		end,
		on_click = on_click,
		if type(icon) == "string" then Icon { name = icon :: Icon.Name, size = 15 } else icon :: Node,
		ui.text { words, text_size = "$font.size.md" },
	}
end

-- plus: popover.rs menu_heading (ds/panel_home's), upper case and tracked
local function heading(words: Message, trail: Node?): Node
	return PanelHome.Heading { label = words, trail = trail }
end

return ui.component(function(props: Props): Node
	local side_shown = ui.use_state(FIRST)
	local subs_shown = ui.use_state(FIRST)
	local finished_open = ui.use_state(false)
	-- Another session: its lists from the top, its finished folded.
	ui.effect(function()
		props.session()
		side_shown:set(FIRST)
		subs_shown:set(FIRST)
		finished_open:set(false)
	end)

	local side = ui.computed(function(): { Child }
		local all = props.side()
		local out = {}
		for i = 1, math.min(#all, side_shown:get()) do
			table.insert(out, all[i])
		end
		return out
	end)
	-- Subagents: running first (oldest spawn first), then not yet heard
	-- from; the finished (done or failed), newest first, folded apart.
	local split = ui.computed(function(): { active: { Sub }, finished: { Sub } }
		local running, quiet, finished = {}, {}, {}
		for _, s in props.subagents() do
			if s.status == "running" then
				table.insert(running, s)
			elseif s.status == "done" or s.status == "failed" then
				table.insert(finished, 1, s)
			else
				table.insert(quiet, s)
			end
		end
		for _, s in quiet do
			table.insert(running, s)
		end
		return { active = running, finished = finished }
	end)
	local active = ui.computed(function(): { Sub }
		local all = split:get().active
		local out = {}
		for i = 1, math.min(#all, subs_shown:get()) do
			table.insert(out, all[i])
		end
		return out
	end)
	local finished = ui.computed(function(): { Sub }
		return if finished_open:get() then split:get().finished else {}
	end)

	local function side_row(_c: Child, _i: number, now: State<any>): Node
		return lane {
			label = function(): string
				return locale.s("ds.session_lanes.open_side", { title = now:get().title })
			end,
			name = function(): string
				return now:get().title
			end,
			kind = function(): string?
				return now:get().status
			end,
			agent = function(): string?
				return now:get().agent
			end,
			at = function(): number?
				return now:get().updated
			end,
			fallback_icon = "side-chat",
			pr = function(): any?
				return now:get().pr
			end,
			menu = if props.side_menu
				then function(): { any }?
					return (props.side_menu :: any)(now:peek())
				end
				else nil,
			on_click = function()
				props.on_open_side(now:peek())
			end,
		}
	end
	local function sub_row(_s: Sub, _i: number, now: State<any>): Node
		return lane {
			label = function(): string
				return locale.s("ds.session_lanes.open_subagent", { title = now:get().title })
			end,
			name = function(): string
				return now:get().title
			end,
			kind = function(): string?
				return now:get().status
			end,
			agent = function(): string?
				return now:get().agent
			end,
			at = function(): number?
				return now:get().at
			end,
			fallback_icon = "side-chat",
			on_click = function()
				props.on_open_subagent(now:peek())
			end,
		}
	end
	local function by_id(c: Child): string
		return c.id
	end
	local function by_ref(s: Sub): string
		return s.ref
	end

	local function show_more(shown: State<number>, total: () -> number): Node
		return ui.show(function(): boolean
			return total() > shown:get()
		end, ui.row {
			w_full = true,
			ui.button {
				label = function(): string
					return locale.s("ds.session_lanes.show_more", { n = math.min(total() - shown:get(), PAGE) })
				end,
				w_full = true,
				h = PanelHome.ROW_H,
				px = "$space.2",
				items = "center",
				rounded = row_radius(),
				bg = "#00000000",
				hover = { bg = "$hover" },
				on_click = function()
					shown:set(shown:peek() + PAGE)
				end,
				ui.text {
					function(): string
						return locale.s("ds.session_lanes.show_more", { n = math.min(total() - shown:get(), PAGE) })
					end,
					text_size = "$font.size.sm",
					color = "$text.secondary",
				},
			},
		})
	end

	local measured = ui.use_state(0)
	local children: { any } = {
		heading(
			locale.t("ds.session_lanes.side_chats"),
			ui.show(function(): boolean
				return #props.side() > 0
			end, ui.row {
				gap = "$zeron.space.hair",
				IconButton { icon = "plus", label = locale.t("ds.session_lanes.new_side"), tooltip = locale.s("ds.session_lanes.new_side"), size = "sm", tone = "quiet", on_click = props.on_new },
				IconButton { label = locale.t("ds.session_lanes.fork"), tooltip = locale.s("ds.session_lanes.fork"), size = "sm", tone = "quiet", on_click = props.on_fork, ForkIcon(14) },
			})
		),
		ui.show(function(): boolean
			return #props.side() == 0
		end, ui.column {
			w_full = true,
			gap = "$zeron.list.gap",
			action("plus", locale.t("ds.session_lanes.new_side"), props.on_new),
			action(ForkIcon(15), locale.t("ds.session_lanes.fork"), props.on_fork),
		}),
		ui.column { w_full = true, gap = "$zeron.list.gap", ui.each(side, side_row, { key = by_id, w_full = true }) },
		show_more(side_shown, function(): number
			return #props.side()
		end),
		ui.show(function(): boolean
			local s = split:get()
			return #s.active + #s.finished > 0
		end, ui.column {
			w_full = true,
			gap = "$zeron.list.gap",
			-- plus: picker_divider bleeds across the card's 4 inset
			ui.div { w_full = true, h = 1, my = "$zeron.space.hair", mx = ui.raw(-4, "the card's inset"), bg = "$zeron.settings.rule" },
			heading(locale.t("ds.session_lanes.subagents")),
			ui.column { w_full = true, gap = "$zeron.list.gap", ui.each(active, sub_row, { key = by_ref, w_full = true }) },
			show_more(subs_shown, function(): number
				return #split:get().active
			end),
			ui.show(function(): boolean
				return #split:get().finished > 0
			end, ui.button {
				label = function(): string
					local n = #split:get().finished
					return locale.s(if finished_open:get() then "ds.session_lanes.collapse_finished" else "ds.session_lanes.expand_finished", { n = n })
				end,
				expanded = function(): boolean
					return finished_open:get()
				end,
				w_full = true,
				h = PanelHome.ROW_H,
				px = "$space.2",
				gap = "$space.2",
				items = "center",
				rounded = row_radius(),
				bg = "#00000000",
				hover = { bg = "$hover" },
				on_click = function()
					finished_open:set(not finished_open:peek())
				end,
				ui.div {
					color = "$text.tertiary",
					rotate = ui.spring(finished_open, { from = 0, to = 90, stiffness = 380, damping = 30 }),
					Icon { name = "alt-arrow-right", size = 12 },
				},
				ui.text {
					function(): string
						return locale.s("ds.session_lanes.finished", { n = #split:get().finished })
					end,
					text_size = "$font.size.md",
					color = "$text.secondary",
				},
			}),
			ui.column { w_full = true, gap = "$zeron.list.gap", ui.each(finished, sub_row, { key = by_ref, w_full = true }) },
		}),
	}
	local card: { [any]: any } = {
		id = "session-lanes",
		w = props.w or 272,
		rounded = CARD_RADIUS,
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
	-- plus: session_lanes.rs `max_h(px(max_height))`: past it the rows scroll inside the card
	if props.max_h then
		card.max_h = props.max_h
		card.overflow = "hidden"
		-- (A scroll has no size of its own: it is as tall as its rows, to that.)
		local max_h = props.max_h :: () -> number
		table.insert(
			card,
			ui.scroll {
				w_full = true,
				h = function(): number
					local own = measured:get()
					return if own > 0 then math.min(own, max_h()) else max_h()
				end,
				overscroll = "contain",
				ui.column {
					w_full = true,
					p = INSET,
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
		card.p = INSET
		card.gap = "$zeron.list.gap"
		for _, c in children do
			table.insert(card, c)
		end
	end
	return ui.column(card)
end)
