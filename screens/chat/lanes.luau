--!strict
-- A session's lanes: its side chats and its subagents (production's
-- session_lanes.rs), in a details card at the session page's top right,
-- shown or hidden from the title bar's "Show session details" button (the
-- shell's, screens/shell/title_bar).
--
--   lanes.on()       whether the card exists at all (tracked): off for now
--                    (`chat_lanes_enabled`, false), until how side chats are
--                    reached is settled; its title bar button hides with it.
--                    Subagent tabs (a spawn chip's) and the rows' pill don't
--                    depend on it.
--   lanes.shown()    whether the card shows (a tracked read): the button's
--                    pressed look
--   lanes.toggle()   show it, or hide it
--   lanes.badge()    the open session's count for the button's badge: its
--                    running subagents and its working side chats (tracked)
--   lanes.Overlay()  the card, at the session page's top right, while shown
--
-- What a lane is, and how one opens:
--   lanes.side(id)        a session's side chats (sessions.children), newest first
--   lanes.subagents()     the open chat's subagents, from its transcript's
--                         spawn chips ({ ref, title, status?, at? }), in order
--   lanes.view(slot)      a lane's chat as the host watches it beside the open
--                         one (src/chat.rs `chat.open_lane`): { session,
--                         messages, draft } states; `lanes.watch(slot, id)`
--   lanes.open(session, lane)  a lane in the session's panel, as a tab
--                         ({ kind = "side_chat" | "subagent", id, title })
--   lanes.new_side_chat(session, at?), lanes.fork(session)  the shipping
--                         app's "New side chat" and "Fork chat"; `at`
--                         ({ project?, device? }) where its composer's place
--                         starts instead of its parent's (the panel home's
--                         group "+")

local ds = require("@ds")
local locale = require("@ds/locale")
local SessionLanes = require("@ds/session_lanes")
local sessions = require("@account/sessions")
local route = require("@app/screens/shell/route")
local store = require("@app/screens/chat/store")
local prefs = require("@app/screens/settings/prefs")
local motion = require("@ds/motion")
local boundary = require("@app/screens/shell/boundary")

local M = {}

-- Shown or not, kept across launches as the shipping app's details are.
-- plus: 0.2.138 shows the card by default (settings.rs session_info_hidden false); a new key so a stored false does not keep it hidden
M.visible = ui.persist("chat_lanes_shown_v2", true)

-- The card, and its title bar button, at all: off by default (tests turn
-- it on).
-- plus: zeron ships the details card switched off; on here, under a key of its own, since a state keeps its value
-- when the window switches template and stock Zeron (which leaves no room for its button) would read it on
M.enabled = ui.state("plus_chat_lanes_enabled", true)

function M.on(): boolean
	return M.enabled:get()
end

-- plus: session_info.rs: the card shows beside the transcript while the column
-- has room for it (then `visible` says), else it floats over it, opened by the
-- toggle (`overlay`) and put away by a press elsewhere
M.overlay = ui.state("plus_details_overlay", false)
M.main_w = ui.state("plus_chat_main_w", 0)

-- plus: session_info.rs session_card_reserve: how far the reading column keeps
-- left of the card so the two never overlap (card 272, inset 12, least gap 24)
function M.reserve(main: number, reading: number): number
	return math.max(0, main + reading - 2 * (main - 272 - 12 - 24))
end

-- Whether the card fits beside the reading column without narrowing it
-- (tracked). Until the column's width is known, it does.
function M.fits(): boolean
	local main = M.main_w:get()
	if main <= 0 then
		return true
	end
	local reading = prefs.conversation_width:get()
	return main - M.reserve(main, reading) - 96 >= reading - 0.5
end

function M.shown(): boolean
	if not M.enabled:get() then
		return false
	end
	return if M.fits() then M.visible:get() else M.overlay:get()
end

-- The card over the transcript rather than beside it (tracked).
function M.floating(): boolean
	return M.shown() and not M.fits()
end

function M.toggle()
	local show = not M.shown()
	if M.fits() then
		M.visible:set(show)
	else
		M.overlay:set(show)
	end
end

-- An overlay opened on a tighter column ends once the card fits.
ui.effect(function()
	if M.fits() and M.overlay:peek() then
		M.overlay:set(false)
	end
end)

function M.close_overlay()
	if M.overlay:peek() then
		M.overlay:set(false)
	end
end

-- A press on the card or on its toggle is not one elsewhere: the page hears
-- every press after the part pressed does, and puts the floating card away
-- unless one of those said it was theirs.
local pressed_inside = false
function M.press_inside()
	pressed_inside = true
end
function M.press_elsewhere()
	if pressed_inside then
		pressed_inside = false
		return
	end
	M.close_overlay()
end

-- The open session's row in the sidebar's list, if it has one.
local function row(): sessions.Chat?
	local s = route.session:get()
	if not s then
		return nil
	end
	for _, c in sessions.now:get().chats do
		if c.id == s.id then
			return c
		end
	end
	return nil
end

function M.badge(): number
	local c = row()
	if not c then
		return 0
	end
	return (c.running_subagents or 0) + (c.working_side_chats or 0)
end

function M.side(id: string?): { sessions.Child }
	return sessions.children(id)
end

-- A transcript's subagents: each spawn chip that names its doc, once, in
-- the order they were spawned, with when their turn began. (As the host says
-- them: for a fixture, which has no host.)
function M.subagents_of(messages: { any }): { any }
	local out, seen = {}, {}
	local function walk(tools: { any }?, at: number?)
		for _, t in tools or {} do
			local sub = t.subagent
			if sub and sub.ref and not seen[sub.ref] then
				seen[sub.ref] = true
				table.insert(out, { ref = sub.ref, title = sub.title or locale.s("chat.lanes.subagent"), status = sub.status, at = at })
			end
		end
	end
	local function blocks(list: { any }?, at: number?)
		for _, b in list or {} do
			walk(b.tools, at)
			blocks(b.blocks, at)
		end
	end
	for _, m in messages do
		walk(m.tools, m.started)
		blocks(m.blocks, m.started)
	end
	return out
end

-- (The host says them, so this doesn't read a whole transcript each time it moves.)
local published = ui.shared("chat.subagents", {} :: { any })
local subagents = ui.computed(function(): { any }
	local out: { any } = {}
	for _, s in published:get() do
		table.insert(out, { ref = s.ref, title = s.title or locale.s("chat.lanes.subagent"), status = s.status, at = s.at })
	end
	return out
end)

function M.subagents(): { any }
	return subagents:get()
end

-- A child chat in the tray (one a Zeron chat started): its task's id, the
-- chat's own after this (a subagent's is its doc).
local CHILD = "chat:"

-- The open chat's subagents as the composer's Running tray lists them (its
-- tasks, ds/composer_dock): running first, in the order they were spawned,
-- the finished (done or failed) after, newest first, as the lanes card
-- orders them. A subagent not heard from yet counts as running, as it does
-- there. Each task's id is the subagent's doc (`ref`). With the chat
-- (`session`), its child chats a Zeron chat started (`child_kind`, a
-- subagent's or a side chat's, made through Zeron's tools) are among them,
-- listed as a subagent is; those the person started aren't. A child chat's
-- says what it runs on and, when that's another device than the chat's own,
-- where; what it asks the person, answered on its row; and can be stopped.
local asks = ui.shared("chat.asks", {} :: { [string]: string })
local ask_details = ui.shared("chat.ask_details", {} :: { [string]: any })
-- What a child asks, as its row shows it: an approval, what it would do, to
-- allow or not; a question, its words (the parent answers those it can;
-- whoever does, it's answered in the child's chat).
local OPTION = "option:"
local function ask_of(child: string): any
	local kind = asks:get()[child]
	local ask = ask_details:get()[child]
	if not kind or not ask then
		return nil
	end
	if ask.kind == "approval" then
		return {
			id = ask.request,
			code = ask.command,
			words = ask.detail,
			answers = {
				{ id = "deny", label = locale.s("chat.delegates.deny") },
				{ id = "once", label = locale.s("chat.delegates.allow"), primary = true },
			},
		}
	end
	local answers = {}
	for _, option in ask.options or {} do
		table.insert(answers, { id = OPTION .. option, label = option })
	end
	local picks = #answers > 0
	-- (Its words are its chat's to write: the press that gets there says so.)
	table.insert(answers, { id = "open", label = locale.s(if picks then "chat.delegates.other" else "chat.delegates.answer"), primary = not picks })
	return { id = ask.request, words = ask.detail, options = picks, answers = answers }
end
function M.tasks(session: string?): { any }
	local asking, active, finished = {}, {}, {}
	for _, s in subagents:get() do
		local task = { id = s.ref, kind = "agent", name = s.title }
		if s.status == "done" or s.status == "failed" then
			task.ended = s.status
			task.failed = s.status == "failed" or nil
			table.insert(finished, 1, task)
		else
			table.insert(active, task)
		end
	end
	-- (Oldest first, as subagents are spawned; at work, running; else how
	-- it ended, a chat at rest done.)
	local children = table.clone(sessions.children(session))
	table.sort(children, function(a: any, b: any): boolean
		return (a.created or 0) < (b.created or 0)
	end)
	for _, c in children do
		if c.child_kind ~= nil then
			local task: any = {
				id = CHILD .. c.id,
				kind = "agent",
				name = c.title,
				detail = sessions.ran_on(c),
			}
			local st = c.status
			if st == "working" or st == "waiting" or st == "input" then
				task.since = c.since
				task.stops = true
				if st == "input" then
					task.state = if asks:get()[c.id] == "approval" then "approval" else "input"
					task.ask = ask_of(c.id)
				elseif st == "waiting" then
					task.state = "waiting"
				end
				-- (What needs the person, first: a long list keeps it in view.)
				table.insert(if task.state == "approval" or task.state == "input" then asking else active, task)
			else
				task.ended = if st == "failed" then "failed" else "done"
				task.failed = st == "failed" or nil
				table.insert(finished, 1, task)
			end
		end
	end
	table.move(active, 1, #active, #asking + 1, asking)
	table.move(finished, 1, #finished, #asking + 1, asking)
	return asking
end

-- A tray row's subagent, opened as a tab of the session's panel; a child
-- chat's, as a side chat's tab, as the panel's own list opens one.
function M.open_task(session: string, ref: string)
	if string.sub(ref, 1, #CHILD) == CHILD then
		local id = string.sub(ref, #CHILD + 1)
		for _, c in sessions.children(session) do
			if c.id == id then
				M.open(session, { kind = "side_chat", id = c.id, title = c.title })
				return
			end
		end
		return
	end
	for _, s in subagents:peek() do
		if s.ref == ref then
			M.open_subagent(session, s)
			return
		end
	end
end

-- The child chat a tray row stands for, nil for a subagent of its own.
function M.child_of(ref: string): string?
	return if string.sub(ref, 1, #CHILD) == CHILD then string.sub(ref, #CHILD + 1) else nil
end

-- An answer picked on a child's row ("once", "deny", an option; "open" its chat).
-- `failed`: it didn't reach it.
function M.answer_task(session: string, ref: string, answer: string, failed: () -> ())
	local child = M.child_of(ref)
	if answer == "open" then
		M.open_task(session, ref)
	elseif child then
		local ask = ask_details:peek()[child]
		local option = if string.sub(answer, 1, #OPTION) == OPTION then string.sub(answer, #OPTION + 1) else nil
		store.respond_child(child, if ask then ask.request else "", if option then "option" else answer, option):after(function() end, failed)
	end
end

-- A lane's chat, as the host watches it in `slot`.
local views: { [string]: any } = {}
function M.view(slot: string): any
	if not views[slot] then
		views[slot] = {
			session = ui.shared(`chat.lane.{slot}.session`, nil :: any),
			messages = ui.shared(`chat.lane.{slot}.messages`, {} :: { any }),
			draft = ui.shared(`chat.lane.{slot}.draft`, { id = "", text = "" } :: any),
		}
	end
	return views[slot]
end

-- Watch `id` in `slot` (none: let it go). A finished subagent (`frozen`,
-- under `chat`) is read from its upload first, as the shipping app does.
function M.watch(slot: string, id: string?, frozen: boolean?, chat: string?)
	ui.invoke("chat.open_lane", {
		slot = slot,
		id = if id then id else ui.null,
		frozen = frozen == true,
		chat = if chat then chat else ui.null,
	})
end

-- A chat id made here (a side chat's tab, open before the engine has it):
-- version 4's shape, as the engine's own.
function M.new_id(): string
	local function hex(n: number): string
		local out = {}
		for _ = 1, n do
			table.insert(out, string.format("%x", math.random(0, 15)))
		end
		return table.concat(out)
	end
	return `{hex(8)}-{hex(4)}-4{hex(3)}-{string.format("%x", math.random(8, 11))}{hex(3)}-{hex(12)}`
end

-- Where lanes open: the panel's (screens/panel), given by it as it loads,
-- so this module needs no panel to load.
M.opener = nil :: ((session: string, lane: { kind: string, id: string, title: string, data: any? }) -> ())?

function M.open(session: string, lane: { kind: string, id: string, title: string, data: any? })
	local opener = M.opener
	if opener then
		opener(session, lane)
	end
end

-- A subagent's tab: a finished one (done or failed) is read from its
-- upload first.
function M.open_subagent(session: string, sub: any)
	local frozen = sub.status == "done" or sub.status == "failed"
	M.open(session, { kind = "subagent", id = sub.ref, title = sub.title or locale.s("chat.lanes.subagent"), data = { frozen = frozen, parent = session } })
end

-- Side chats opened and not yet sent to, by id: their parent. The engine
-- has nothing of one until its first message (the shipping app's
-- `create_child_chat` writes nothing until then).
M.unsent = ui.state("chat_lanes_unsent", {} :: { [string]: string })
M.take_keys = ui.state("chat_lanes_take_keys", {} :: { [string]: boolean })
-- Where an unsent side chat's composer starts, where it isn't its
-- parent's (screens/chat/lane_tab reads it once, as it seeds the place).
M.starts = ui.state("chat_lanes_starts", {} :: { [string]: { project: string?, device: string? } })

local function set_in(s: State<any>, key: string, value: any)
	local now = table.clone(s:peek())
	now[key] = value
	s:set(now)
end

-- The shipping app's "New side chat": a side chat of the session, opened in
-- its panel; made, where its parent is, as its first message is sent.
function M.new_side_chat(session: string?, at: { project: string?, device: string? }?)
	if not session then
		ds.toast.show { title = locale.s("chat.lanes.need_conversation"), tone = "warning" }
		return
	end
	local id = M.new_id()
	if at and (at.project or at.device) then
		set_in(M.starts, id, { project = at.project, device = at.device })
	end
	set_in(M.unsent, id, session)
	-- (Its composer takes the keys as it's made: nothing to read yet.)
	set_in(M.take_keys, id, true)
	M.open(session, { kind = "side_chat", id = id, title = locale.s("chat.lanes.new_side_chat") })
end

-- A side chat's first message: the chat made, then the message sent to it
-- with what its composer picked (`picks`: model, harness, effort, access).
-- Made where its parent is, unless `place` says otherwise (a new chat's
-- plan, screens/chat/where: project or none, device, branch, folder, a
-- worktree made off the branch as it starts). A promise of nothing, or of
-- why not.
function M.send_first(id: string, text: string, picks: { [string]: any }?, place: { [string]: any }?): any
	local parent = M.unsent:peek()[id]
	local result = { ok = nil :: boolean?, err = nil :: any, waiting = {} :: { any } }
	local promise = {
		after = function(_self: any, done: (any) -> (), failed: ((any) -> ())?)
			if result.ok == true then
				done(nil)
			elseif result.ok == false then
				if failed then
					failed(result.err)
				end
			else
				table.insert(result.waiting, { done = done, failed = failed })
			end
		end,
	}
	local function settle(ok: boolean, err: any)
		result.ok, result.err = ok, err
		for _, w in result.waiting do
			if ok then
				w.done(nil)
			elseif w.failed then
				w.failed(err)
			end
		end
	end
	local made: { [string]: any } = { parent = parent, id = id }
	if place then
		made.project, made.device, made.branch, made.cwd = place.project, place.device, place.branch, place.cwd
		-- (No project: none of the parent's, nor its folder.)
		made.no_project = place.project == nil or nil
	end
	sessions.create(made):after(function()
		set_in(M.unsent, id, nil)
		local req: { [string]: any } = if picks then table.clone(picks) else {}
		req.session, req.text, req.fresh = id, text, true
		if place then
			req.project, req.branch, req.cwd = place.project, place.branch, place.cwd
			req.worktree = place.worktree or nil
		end
		store.send(req :: any):after(function()
			settle(true, nil)
		end, function(err: any)
			settle(false, err)
		end)
	end, function(err: any)
		settle(false, { message = locale.s("chat.lanes.couldnt_create") })
	end)
	return promise
end

-- Forks under way or failed, by the new chat's id: { source, state =
-- "forking" | "failed", error? }. Its tab says so meanwhile.
M.forks = ui.state("chat_lanes_forks", {} :: { [string]: any })

local function start_fork(id: string, source: string)
	set_in(M.forks, id, { source = source, state = "forking" })
	sessions.fork(source, nil, id):after(function()
		set_in(M.forks, id, nil)
	end, function(err: any)
		local why = if type(err) == "table" and err.message then tostring(err.message) else tostring(err)
		set_in(M.forks, id, { source = source, state = "failed", error = why })
	end)
end

-- The shipping app's "Fork chat": a side chat that starts as this one up
-- to its last finished reply, its tab open at once ("Forking…"), with the
-- engine's words for why not and Retry, the same fork again.
function M.fork(session: string?)
	if not session then
		ds.toast.show { title = locale.s("chat.lanes.need_conversation"), tone = "warning" }
		return
	end
	local id = M.new_id()
	M.open(session, { kind = "side_chat", id = id, title = locale.s("chat.lanes.side_chat") })
	start_fork(id, session)
end

function M.retry_fork(id: string)
	local f = M.forks:peek()[id]
	if f then
		start_fork(id, f.source)
	end
end

-- The window's height (the card's stops are fractions of it), 0 until known.
local function window_h(): number
	local window = (ui :: any).window
	local state = if type(window) == "table" or type(window) == "userdata" then window.size else nil
	local ok, v = pcall(function(): any
		return if state ~= nil then state:get() else nil
	end)
	return if ok and type(v) == "table" and type(v.height) == "number" then v.height else 0
end

-- The card, for the open session.
function M.Card(): Node
	local function session(): string?
		local s = route.session:get()
		return if s then s.id else nil
	end
	return SessionLanes {
		session = session,
		side = function(): { any }
			return M.side(session())
		end,
		subagents = function(): { any }
			-- (The open chat's: its transcript is the session shown.)
			local s = store.session:get()
			return if s and s.id == session() then M.subagents() else {}
		end,
		on_new = function()
			M.new_side_chat(session())
		end,
		on_fork = function()
			M.fork(session())
		end,
		on_open_side = function(child: any)
			local s = session()
			M.close_overlay()
			if s then
				M.open(s, { kind = "side_chat", id = child.id, title = child.title })
			end
		end,
		on_open_subagent = function(sub: any)
			local s = session()
			M.close_overlay()
			if s then
				M.open_subagent(s, sub)
			end
		end,
		-- plus: session_lanes.rs: a side chat's right-click is the sidebar's chat menu
		side_menu = function(child: any): { any }?
			local sidebar: any = boundary.load("@app/screens/shell/sidebar")
			if sidebar and sidebar.session_menu then
				return sidebar.session_menu(child.id)
			end
			return nil
		end,
		-- plus: session_info.rs: the lanes card stops at half the window
		max_h = function(): number
			return math.max(240, window_h() / 2)
		end,
	}
end

-- The room the docked card takes from the page's right now (tracked): none
-- while it is hidden, or when the column would be squeezed under its reading
-- width (then the card floats over it, as 0.2.138's does when opened).
function M.docked_reserve(): number
	if not M.shown() or not M.fits() then
		return 0
	end
	local main = M.main_w:get()
	if main <= 0 then
		return 0
	end
	return M.reserve(main, prefs.conversation_width:get())
end

-- plus: the stack's height as far as it can grow, from the window (0.2.138:
-- window - title bar - docked composer - 24; the composer's height is not known
-- here, so it is taken as 140)
local function stack_cap(): number
	local h = window_h()
	if h <= 1 then
		return 560
	end
	return math.max(240, h - 38 - 12 - 140 - 24)
end

local stack_h = ui.state("plus_details_stack_h", 0)

-- The cards at the page's top right, while shown: where the session runs and
-- its actions, its ports, then its lanes, 8 apart (session_info.rs
-- SESSION_CARDS_GAP). Beside the transcript they ease in from the right,
-- floating over it from just above (12 and -6, session_info.rs); a press
-- elsewhere puts a floating one away.
function M.Overlay(): Node
	local ok, Details = pcall(function(): any
		return (require :: any)("@app/screens/panel/details")
	end)
	if not ok then
		print(`zeron-zgx: the session details didn't load: {Details}`)
		return ui.show(M.shown, ui.column {
			absolute = true,
			top = ui.raw(12, "the card's inset from the page's corner"),
			right = ui.raw(12, "the card's inset from the page's corner"),
			M.Card(),
		})
	end
	local function sid(): string?
		local s = route.session:get()
		return if s then s.id else nil
	end
	local function stack(): Node
		return ui.scroll {
			w_full = true,
			h_full = true,
			overscroll = "contain",
			on_press = M.press_inside,
			ui.column {
				w_full = true,
				gap = ui.raw(8, "session_info.rs SESSION_CARDS_GAP"),
				on_resize = function(size: { w: number, h: number })
					if stack_h:peek() ~= size.h then
						stack_h:set(size.h)
					end
				end,
				Details.Info { session = sid },
				Details.Ports {
					session = sid,
					open_url = function(session_id: string, url: string)
						M.close_overlay()
						;(require :: any)("@app/screens/panel").open_url(session_id, url)
					end,
					-- plus: session_info.rs: a third of the window before the ports scroll
					max_h = function(): number
						return math.max(120, window_h() / 3)
					end,
				},
				M.Card(),
			},
		}
	end
	local function layer(mode: string, slide: { [string]: any }, away: { [string]: any }): Node
		local enter: { [string]: any } = { opacity = { 0, 1 }, duration = motion.ms(motion.BASE), ease = motion.EASE }
		local exit: { [string]: any } = { opacity = { 1, 0 }, duration = motion.ms(motion.BASE), ease = motion.EASE }
		for k, v in slide do
			enter[k] = v
		end
		for k, v in away do
			exit[k] = v
		end
		return ui.presence(function(): string?
			if not M.shown() then
				return nil
			end
			return if (if M.fits() then "docked" else "floating") == mode then mode else nil
		end, function(_: string): Node
			return stack()
		end, {
			absolute = true,
			top = ui.raw(12, "the card's inset from the page's corner"),
			right = ui.raw(12, "the card's inset from the page's corner"),
			w = Details.WIDTH,
			h = function(): number
				local cap = stack_cap()
				local own = stack_h:get()
				return if own > 0 then math.min(own, cap) else cap
			end,
			enter = enter,
			exit = exit,
		})
	end
	return ui.div {
		absolute = true,
		left = 0,
		right = 0,
		top = 0,
		bottom = 0,
		pointer_events = "none",
		layer("docked", { x = { 12, 0 } }, { x = { 0, 12 } }),
		layer("floating", { y = { -6, 0 } }, { y = { 0, -6 } }),
	}
end

return M
