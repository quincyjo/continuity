require("spec.support.awesome_mocks")

local Observable = require("continuity.observable")
local class = require("continuity.class")
local support = require("spec.support.make_observable")
local make_item = support.make_item
local make_observable = support.make_observable

-- Fills a table only from a view's events, the way a consumer mirroring the view would.
local function mirror(view)
	local m = {}
	view.additions:subscribe(function(event)
		m[event.id] = event.value
	end)
	view.updates:subscribe(function(event)
		m[event.id] = event.value
	end)
	view.removals:subscribe(function(event)
		m[event.id] = nil
	end)
	return m
end

local function assert_agrees(view, m, step)
	local count = 0
	for key, value in view:iter() do
		count = count + 1
		assert(rawequal(m[key], value), step .. ": mirror disagrees at key " .. tostring(key))
	end
	local mirrored = 0
	for _ in pairs(m) do
		mirrored = mirrored + 1
	end
	assert(count == mirrored, step .. ": mirror has " .. mirrored .. " keys, view has " .. count)
end

local views = {
	filter = function(obs)
		return obs:filter(function(_, v)
			return v.state ~= "y"
		end)
	end,
	["map (plain)"] = function(obs)
		return obs:map(function(_, v)
			return { state = v.state }
		end)
	end,
	["map (Subscribable)"] = function(obs)
		return obs:map(function(_, v)
			return v:map(function(s)
				return s
			end)
		end)
	end,
	["flatmap (re-keying)"] = function(obs)
		return obs:flatmap(function(key, v)
			return { [key .. ":" .. v.state] = v }
		end)
	end,
	group_by = function(obs)
		return obs:group_by(function(_, v)
			return v.state
		end)
	end,
	["unique (First)"] = function(obs)
		return obs:unique(function(_, v)
			return v.state
		end, Observable.UniqueStrategy.First)
	end,
	["unique (Last)"] = function(obs)
		return obs:unique(function(_, v)
			return v.state
		end, Observable.UniqueStrategy.Last)
	end,
	["unique (Recent)"] = function(obs)
		return obs:unique(function(_, v)
			return v.state
		end, Observable.UniqueStrategy.Recent)
	end,
}

describe("Observable views", function()
	for name, build in pairs(views) do
		it(name .. ": a mirror built from its events agrees with iter() after every step", function()
			local obs, add, update, remove = make_observable()
			local a, c = make_item("a", "x"), make_item("c", "z")
			add(a)
			add(make_item("b", "x"))
			add(c)
			local view = build(obs)
			local m = mirror(view)
			-- The mirror starts from the view's contents at subscription time.
			for key, value in view:iter() do
				m[key] = value
			end

			add(make_item("d", "x"))
			assert_agrees(view, m, "add d")
			update("b", "y")
			assert_agrees(view, m, "change b")
			update("b", "y")
			assert_agrees(view, m, "update b unchanged")
			remove("a")
			assert_agrees(view, m, "remove a")
			add(a)
			assert_agrees(view, m, "re-add a")
			class.teardown(c)
			assert_agrees(view, m, "tear down c")
		end)
	end

	describe("Observable.teardown on a view", function()
		for name, build in pairs(views) do
			it(name .. ": raises, because views are released by dropping them", function()
				local obs, add = make_observable()
				add(make_item("a", "x"))
				local view = build(obs)

				assert.has_error(function()
					Observable.teardown(view)
				end)
			end)
		end
	end)

	describe("lifetime", function()
		it("holding the end of a chain keeps the whole chain delivering", function()
			local obs, add = make_observable()
			local probe = setmetatable({}, { __mode = "v" })
			local function build()
				local filtered = obs:filter(function()
					return true
				end)
				probe[1] = filtered
				return filtered:map(function(_, v)
					return { state = v.state }
				end)
			end
			local mapped = build()

			collectgarbage()
			collectgarbage()
			add(make_item("a", 1))

			assert.is_not_nil(probe[1])
			assert.is_not_nil(mapped:get("a"))
		end)

		it("dropping the end of a chain releases every view in it", function()
			local obs = make_observable()
			local probe = setmetatable({}, { __mode = "v" })
			local function build()
				local filtered = obs:filter(function()
					return true
				end)
				probe[1] = filtered
				probe[2] = filtered:map(function(_, v)
					return { state = v.state }
				end)
			end
			build()

			collectgarbage()
			collectgarbage()

			assert.is_nil(probe[1])
			assert.is_nil(probe[2])
		end)

		it("a collected view tears down the wrappers it created", function()
			local obs, add = make_observable()
			add(make_item("a", 1))
			local wrapper
			local function build()
				local mapped = obs:map(function(_, v)
					return { state = v.state }
				end)
				wrapper = mapped:get("a")
			end
			build()
			local torn_down = false
			wrapper.removal:subscribe(function()
				torn_down = true
			end)

			collectgarbage()
			collectgarbage()

			assert.is_true(torn_down)
		end)
	end)
end)
