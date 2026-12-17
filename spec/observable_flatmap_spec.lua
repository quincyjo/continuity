require("spec.support.awesome_mocks")

local class = require("continuity.class")
local support = require("spec.support.make_observable")
local make_item = support.make_item
local make_observable = support.make_observable

-- Maps a source whose state is a list of port names to one plain entry per port, keyed `source:port`.
local function ports(key, source)
	local out = {}
	for _, port in ipairs(source.state) do
		out[key .. ":" .. port] = { state = port }
	end
	return out
end

local function record(view)
	local events = {}
	view.additions:subscribe(function(event)
		events[#events + 1] = "added " .. tostring(event.id)
	end)
	view.updates:subscribe(function(event)
		events[#events + 1] = "updated " .. tostring(event.id)
	end)
	view.removals:subscribe(function(event)
		events[#events + 1] = "removed " .. tostring(event.id)
	end)
	return events
end

describe("Observable", function()
	describe("flatmap", function()
		local obs, add, update, remove

		before_each(function()
			obs, add, update, remove = make_observable()
		end)

		describe("mapper", function()
			it("receives the upstream key and value", function()
				local seen = {}
				obs:flatmap(function(key, item)
					seen[#seen + 1] = { key, item.state }
					return {}
				end)

				add(make_item("a", 1))
				update("a", 2)

				assert.same({ { "a", 1 }, { "a", 2 } }, seen)
			end)
		end)

		describe("keys from the returned table", function()
			it("adds one wrapped output per entry, under the entry's key", function()
				local flat = obs:flatmap(ports)

				add(make_item("src", { "p1", "p2" }))

				assert.equals("p1", flat:get("src:p1").state)
				assert.equals("p2", flat:get("src:p2").state)
				assert.is_function(flat:get("src:p1").subscribe)
				assert.is_not_nil(flat:get("src:p1").removal)
			end)

			it("removes only the entries a re-map drops, and updates the rest", function()
				local flat = obs:flatmap(ports)
				add(make_item("src", { "p1", "p2" }))
				local events = record(flat)

				update("src", { "p1" })

				assert.same({ "removed src:p2", "updated src:p1" }, events)
			end)

			it("adds entries a re-map introduces", function()
				local flat = obs:flatmap(ports)
				add(make_item("src", { "p1" }))
				local events = record(flat)

				update("src", { "p1", "p3" })

				table.sort(events)
				assert.same({ "added src:p3", "updated src:p1" }, events)
			end)

			it("removes every entry of a removed source, and none of another source", function()
				local flat = obs:flatmap(ports)
				add(make_item("a", { "p1", "p2" }))
				add(make_item("b", { "p1" }))
				local events = record(flat)

				remove("a")

				table.sort(events)
				assert.same({ "removed a:p1", "removed a:p2" }, events)
				assert.is_not_nil(flat:get("b:p1"))
			end)

			it("tears its wrappers down when they leave", function()
				local flat = obs:flatmap(ports)
				add(make_item("src", { "p1" }))
				local torn_down = false
				flat:get("src:p1").removal:subscribe(function()
					torn_down = true
				end)

				update("src", {})

				assert.is_true(torn_down)
			end)
		end)

		describe("re-keying from state", function()
			it("moves an item to its new key with a removal then an addition, without touching the item", function()
				local sink = make_item("sink", "usb")
				add(sink)
				local by_conn = obs:flatmap(function(_, s)
					return { [s.state] = s }
				end)
				local events = record(by_conn)
				local own = 0
				sink:subscribe(function()
					own = own + 1
				end)
				local torn_down = false
				sink.removal:subscribe(function()
					torn_down = true
				end)

				sink:emit("bt")

				-- The view's subscription to the sink and the upstream's fire in undefined order, so an update under
				-- the old key may come first. The subscription made under the new key does not receive this emit.
				if events[1] == "updated usb" then
					table.remove(events, 1)
				end
				assert.same({ "removed usb", "added bt" }, events)
				assert.equals(sink, by_conn:get("bt"))
				assert.equals(1, own)
				assert.is_false(torn_down)
			end)

			it("raises an error when two upstream keys produce the same output key", function()
				obs:flatmap(function(_, s)
					return { [s.state] = s }
				end)
				add(make_item("a", "bt"))

				assert.has_error(function()
					add(make_item("b", "bt"))
				end)
			end)
		end)

		describe("a collision during an update", function()
			it("raises before changing the view", function()
				local a = make_item("a", "x")
				add(a)
				add(make_item("b", "y"))
				local by_state = obs:flatmap(function(_, s)
					return { [s.state] = s }
				end)

				assert.has_error(function()
					a:emit("y")
				end)
				assert.equals(a, by_state:get("x"))
			end)
		end)

		describe("a mapper returning Subscribables", function()
			it("keeps the first result for a surviving key, and follows its emits", function()
				local input = make_item("mic", 1)
				add(input)
				local calls = 0
				local flat = obs:flatmap(function(key, item)
					calls = calls + 1
					return {
						[key] = item:map(function(state)
							return state * 10
						end),
					}
				end)
				local first = flat:get("mic")
				local seen = {}
				flat.updates:subscribe(function(event)
					seen[#seen + 1] = event.value.state
				end)

				input:emit(2)
				input:emit(3)

				assert.equals(3, calls)
				assert.equals(first, flat:get("mic"))
				assert.same({ 20, 30 }, seen)
			end)

			it("drops a key whose result is torn down elsewhere, and adds it again on the next update", function()
				local flat = obs:flatmap(function(key, item)
					return { [key] = make_item(key .. "_out", item.state) }
				end)
				add(make_item("a", 1))
				local events = record(flat)

				class.teardown(flat:get("a"))
				update("a", 2)

				assert.same({ "removed a", "added a" }, events)
				assert.is_not_nil(flat:get("a"))
			end)
		end)

		describe("passing upstream items through", function()
			it("follows the item's emits once, without re-emitting on the item", function()
				local item = make_item("a", 1)
				add(item)
				local flat = obs:flatmap(function(key, x)
					return { [key] = x }
				end)
				local updates = 0
				flat.updates:subscribe(function()
					updates = updates + 1
				end)
				local own = 0
				item:subscribe(function()
					own = own + 1
				end)

				item:emit(2)

				assert.equals(1, updates)
				assert.equals(1, own)
				assert.equals(item, flat:get("a"))
			end)
		end)
	end)
end)
