require("spec.support.awesome_mocks")

local Observable = require("continuity.observable")
local Subscribable = require("continuity.class.subscribable")
local Removable = require("continuity.class.removable")
local class = require("continuity.class")

-- Creates a minimal item compatible with the internal API (Subscribable + Removable).
-- Its own `teardown` records calls so tests can assert that Observable.remove invokes the full
-- composed teardown chain.
local torn_down
local Item = class.new("Item"):with(Subscribable):with(Removable)({
	teardown = function(inst)
		torn_down[#torn_down + 1] = inst.id
	end,
})
local function make_item(id)
	return Item.new({ id = id, state = nil })
end

describe("Observable", function()
	describe("internal API", function()
		local obs

		before_each(function()
			obs = Observable()
			torn_down = {}
		end)

		describe("add", function()
			it("returns true on first add", function()
				local item = make_item("a")
				assert.is_true(obs:add("a", item))
			end)

			it("returns false when the key already exists", function()
				local item = make_item("a")
				obs:add("a", item)
				assert.is_false(obs:add("a", item))
			end)

			it("item is accessible via get after add", function()
				local item = make_item("a")
				obs:add("a", item)
				assert.equals(item, obs:get("a"))
			end)

			it("fires additions with the item", function()
				local item = make_item("a")
				local fired
				obs.additions:subscribe(function(event)
					local h = event.value
					fired = h
				end)
				obs:add("a", item)
				assert.equals(item, fired)
			end)

			it("does not fire additions for a duplicate", function()
				local item = make_item("a")
				obs:add("a", item)
				local count = 0
				obs.additions:subscribe(function()
					count = count + 1
				end)
				obs:add("a", item)
				assert.equals(0, count)
			end)
		end)

		describe("update", function()
			it("returns false when id not found", function()
				assert.is_false(obs:update("missing", {}))
			end)

			it("calls push on the item with new state", function()
				local item = make_item("a")
				obs:add("a", item)
				obs:update("a", { level = 75 })
				assert.equals(75, item.state.level)
			end)

			it("fires updates with the item", function()
				local item = make_item("a")
				obs:add("a", item)
				local fired
				obs.updates:subscribe(function(event)
					local h = event.value
					fired = h
				end)
				obs:update("a", { level = 50 })
				assert.equals(item, fired)
			end)

			it("fires updates exactly once", function()
				local item = make_item("a")
				obs:add("a", item)
				local count = 0
				obs.updates:subscribe(function()
					count = count + 1
				end)
				obs:update("a", { level = 50 })
				assert.equals(1, count)
			end)
		end)

		describe("remove", function()
			it("returns nil when id not found", function()
				assert.is_nil(obs:remove("missing"))
			end)

			it("returns the item on success", function()
				local item = make_item("a")
				obs:add("a", item)
				assert.equals(item, obs:remove("a"))
			end)

			it("item is no longer accessible via get after remove", function()
				local item = make_item("a")
				obs:add("a", item)
				obs:remove("a")
				assert.is_nil(obs:get("a"))
			end)

			it("does not tear down the removed item", function()
				local item = make_item("a")
				obs:add("a", item)
				obs:remove("a")
				assert.same({}, torn_down)
			end)

			it("does not fire the removed item's own removal", function()
				local item = make_item("a")
				obs:add("a", item)
				local calls = 0
				item.removal:subscribe(function()
					calls = calls + 1
				end)
				obs:remove("a")
				assert.equals(0, calls)
			end)

			it("stops reacting to the item's emits after removing it", function()
				local item = make_item("a")
				obs:add("a", item)
				local updates = 0
				obs.updates:subscribe(function()
					updates = updates + 1
				end)
				local own = 0
				item:subscribe(function()
					own = own + 1
				end)
				obs:remove("a")
				item:emit({ v = 1 })
				assert.equals(1, own)
				assert.equals(0, updates)
			end)

			it("removes an item that was not built by the class system", function()
				obs:add("plain", { id = "plain" })
				local received
				obs.removals:subscribe(function(event)
					received = event.id
				end)
				obs:remove("plain")
				assert.is_nil(obs:get("plain"))
				assert.equals("plain", received)
			end)

			it("fires removals with the id", function()
				local item = make_item("a")
				obs:add("a", item)
				local received
				obs.removals:subscribe(function(event)
					local id = event.id
					received = id
				end)
				obs:remove("a")
				assert.equals("a", received)
			end)

			it("fires removals exactly once", function()
				local item = make_item("a")
				obs:add("a", item)
				local count = 0
				obs.removals:subscribe(function()
					count = count + 1
				end)
				obs:remove("a")
				obs:remove("a")
				assert.equals(1, count)
			end)
		end)

		describe("items drive the observable", function()
			it("an item's own emit fires updates with its key and the item", function()
				local item = make_item("a")
				obs:add("a", item)
				local events = {}
				obs.updates:subscribe(function(event)
					events[#events + 1] = event
				end)
				item:emit({ v = 1 })
				assert.equals(1, #events)
				assert.equals("a", events[1].id)
				assert.equals(item, events[1].value)
			end)

			it("keys by the given key, not by the item's id field", function()
				local item = make_item("a")
				obs:add("other", item)
				local received
				obs.updates:subscribe(function(event)
					received = event.id
				end)
				item:emit({ v = 1 })
				assert.equals(item, obs:get("other"))
				assert.is_nil(obs:get("a"))
				assert.equals("other", received)
			end)

			it("an item torn down elsewhere is removed and fires removals once", function()
				local item = make_item("a")
				local other = make_item("b")
				obs:add("a", item)
				obs:add("b", other)
				local removed = {}
				obs.removals:subscribe(function(event)
					removed[#removed + 1] = event.id
				end)
				local removal_calls, removal_nargs = 0, nil
				item.removal:subscribe(function(...)
					removal_calls = removal_calls + 1
					removal_nargs = select("#", ...)
				end)
				class.teardown(item)
				assert.same({ "a" }, removed)
				assert.is_nil(obs:get("a"))
				assert.same({ other }, obs:all())
				assert.equals(1, removal_calls)
				assert.equals(0, removal_nargs)
			end)

			it("a dropped item replaced under the same key does not affect the new item", function()
				local old = make_item("a")
				local new = make_item("a")
				obs:add("a", old)
				obs:remove("a")
				obs:add("a", new)
				local updates, removals = 0, 0
				obs.updates:subscribe(function()
					updates = updates + 1
				end)
				obs.removals:subscribe(function()
					removals = removals + 1
				end)
				old:emit({ v = 1 })
				class.teardown(old)
				assert.equals(new, obs:get("a"))
				assert.equals(0, updates)
				assert.equals(0, removals)
			end)

			it("Observable.teardown releases its items and subscribers without tearing items down", function()
				local item = make_item("a")
				obs:add("a", item)
				local fired = 0
				local count = function()
					fired = fired + 1
				end
				obs.additions:subscribe(count)
				obs.updates:subscribe(count)
				obs.removals:subscribe(count)
				fired = 0
				Observable.teardown(obs)
				item:emit({ v = 1 })
				class.teardown(item)
				assert.equals(0, fired)
				assert.same({ "a" }, torn_down)
			end)

			it("does not keep a dropped observable alive through its items", function()
				local item = make_item("a")
				local probe = setmetatable({}, { __mode = "v" })
				do
					local view = Observable()
					view:add("a", item)
					probe[1] = view
				end
				collectgarbage()
				collectgarbage()
				assert.is_nil(probe[1])
				assert.has_no.errors(function()
					item:emit({ v = 1 })
					class.teardown(item)
				end)
			end)
		end)

		describe("all", function()
			it("returns empty table when no items", function()
				assert.equals(0, #obs:all())
			end)

			it("returns all added items", function()
				obs:add("a", make_item("a"))
				obs:add("b", make_item("b"))
				assert.equals(2, #obs:all())
			end)

			it("does not include removed items", function()
				obs:add("a", make_item("a"))
				obs:add("b", make_item("b"))
				obs:remove("a")
				assert.equals(1, #obs:all())
			end)
		end)

		describe("get", function()
			it("returns nil for unknown id", function()
				assert.is_nil(obs:get("nope"))
			end)

			it("returns the item for a known id", function()
				local item = make_item("a")
				obs:add("a", item)
				assert.equals(item, obs:get("a"))
			end)
		end)

		describe("additions:weak_subscribe / updates:weak_subscribe / removals:weak_subscribe", function()
			it("additions:weak_subscribe fires on add while callback is held", function()
				local item = make_item("a")
				local fired
				local cb = function(event)
					fired = event.value
				end
				obs.additions:weak_subscribe(cb)
				obs:add("a", item)
				assert.equals(item, fired)
			end)

			it("updates:weak_subscribe fires on update while callback is held", function()
				local item = make_item("a")
				obs:add("a", item)
				local fired
				local cb = function(event)
					fired = event.value
				end
				obs.updates:weak_subscribe(cb)
				obs:update("a", {})
				assert.equals(item, fired)
			end)

			it("removals:weak_subscribe fires on remove while callback is held", function()
				obs:add("a", make_item("a"))
				local received
				local cb = function(event)
					received = event.id
				end
				obs.removals:weak_subscribe(cb)
				obs:remove("a")
				assert.equals("a", received)
			end)

			it("additions:weak_subscribe returns an unsubscribe function", function()
				local count = 0
				local cb = function()
					count = count + 1
				end
				local unsub = obs.additions:weak_subscribe(cb)
				obs:add("a", make_item("a"))
				unsub()
				obs:add("b", make_item("b"))
				assert.equals(1, count)
			end)

			it("additions:weak_subscribe does not fire after callback is collected", function()
				local fired = false
				local cb = function()
					fired = true
				end
				obs.additions:weak_subscribe(cb)
				cb = nil -- luacheck: ignore
				collectgarbage("collect")
				obs:add("a", make_item("a"))
				assert.is_false(fired)
			end)
		end)

		describe("debounce opts", function()
			local gears

			before_each(function()
				gears = require("gears")
				gears._created = {}
			end)

			describe("updates", function()
				it("coalesces rapid updates to the same item", function()
					local received = {}
					obs:add("a", make_item("a"))
					obs.updates:subscribe(function(event)
						local h = event.value
						received[h.id] = h.state
					end, { debounce = 0.05 })
					obs:update("a", { v = 1 })
					obs:update("a", { v = 2 })
					obs:update("a", { v = 3 })
					assert.is_nil(received["a"])
					gears._created[1]:fire()
					assert.equals(3, received["a"].v)
				end)

				it("debounces items independently", function()
					local received = {}
					obs:add("a", make_item("a"))
					obs:add("b", make_item("b"))
					obs.updates:subscribe(function(event)
						local h = event.value
						received[h.id] = (received[h.id] or 0) + 1
					end, { debounce = 0.05 })
					obs:update("a", { v = 1 })
					obs:update("b", { v = 2 })
					assert.is_nil(received["a"])
					assert.is_nil(received["b"])
					gears._created[1]:fire()
					assert.equals(1, received["a"])
					assert.is_nil(received["b"])
					gears._created[2]:fire()
					assert.equals(1, received["b"])
				end)

				it("remove before timer fires suppresses callback", function()
					local count = 0
					obs:add("a", make_item("a"))
					obs.updates:subscribe(function()
						count = count + 1
					end, { debounce = 0.05 })
					obs:update("a", { v = 1 })
					obs:remove("a")
					gears._created[1]:fire()
					assert.equals(0, count)
				end)
			end)

			describe("additions", function()
				it("fires once after settle", function()
					local count = 0
					local received = {}
					obs.additions:subscribe(function(event)
						local item = event.value
						count = count + 1
						received[item.id] = item
					end, { debounce = 0.05 })
					obs:add("a", make_item("a"))
					assert.equals(0, count)
					obs:update("a", { v = 1 })
					gears._created[1]:fire()
					assert.equals(1, count)
					assert.equals(1, received["a"].state.v)
				end)

				it("debounces items independently", function()
					local received = {}
					obs.additions:subscribe(function(event)
						local h = event.value
						received[h.id] = (received[h.id] or 0) + 1
					end, { debounce = 0.05 })
					obs:add("a", make_item("a"))
					obs:add("b", make_item("b"))
					assert.is_nil(received["a"])
					assert.is_nil(received["b"])
					gears._created[1]:fire()
					assert.equals(1, received["a"])
					assert.is_nil(received["b"])
					gears._created[2]:fire()
					assert.equals(1, received["b"])
				end)

				it("remove before timer fires suppresses callback", function()
					local count = 0
					obs.additions:subscribe(function()
						count = count + 1
					end, { debounce = 0.05 })
					obs:add("a", make_item("a"))
					obs:remove("a")
					gears._created[1]:fire()
					assert.equals(0, count)
				end)

				it("does not refire after it already settled, even after further updates", function()
					local count = 0
					obs.additions:subscribe(function()
						count = count + 1
					end, { debounce = 0.05 })
					obs:add("a", make_item("a"))
					gears._created[1]:fire()
					assert.equals(1, count)
					obs:update("a", { v = 2 })
					obs:update("a", { v = 3 })
					assert.equals(1, #gears._created) -- no new timer; the id's pool is tombstoned, not reused
					assert.equals(1, count)
				end)

				it("removing then re-adding the same id fires a fresh notification", function()
					local received = {}
					obs.additions:subscribe(function(event)
						local item = event.value
						received[#received + 1] = item.id
					end, { debounce = 0.05 })
					obs:add("a", make_item("a"))
					gears._created[1]:fire()
					assert.same({ "a" }, received)
					obs:remove("a")
					obs:add("a", make_item("a"))
					gears._created[2]:fire()
					assert.same({ "a", "a" }, received)
				end)
			end)
		end)

		describe("additions / updates / removals unsub", function()
			it("additions unsub stops callbacks", function()
				local count = 0
				local unsub = obs.additions:subscribe(function()
					count = count + 1
				end)
				obs:add("a", make_item("a"))
				unsub()
				obs:add("b", make_item("b"))
				assert.equals(1, count)
			end)

			it("updates unsub stops callbacks", function()
				obs:add("a", make_item("a"))
				local count = 0
				local unsub = obs.updates:subscribe(function()
					count = count + 1
				end)
				obs:update("a", {})
				unsub()
				obs:update("a", {})
				assert.equals(1, count)
			end)

			it("removals unsub stops callbacks", function()
				obs:add("a", make_item("a"))
				obs:add("b", make_item("b"))
				local count = 0
				local unsub = obs.removals:subscribe(function()
					count = count + 1
				end)
				obs:remove("a")
				unsub()
				obs:remove("b")
				assert.equals(1, count)
			end)
		end)
	end)

	describe("deprecated on_added/on_updated/on_removed/weak_on_*", function()
		local obs

		before_each(function()
			obs = Observable()
			torn_down = {}
		end)

		it("on_added delegates to additions:subscribe", function()
			-- Subscribe via both the deprecated shim and the new attribute, then trigger one
			-- event: both firing with the same value proves they're the same underlying
			-- stream, not just that the shim independently still works.
			local via_shim, via_additions
			obs:on_added(function(h)
				via_shim = h
			end)
			obs.additions:subscribe(function(event)
				local h = event.value
				via_additions = h
			end)
			local item = make_item("a")
			obs:add("a", item)
			assert.equals(item, via_shim)
			assert.equals(via_shim, via_additions)
		end)

		it("on_updated delegates to updates:subscribe", function()
			local item = make_item("a")
			obs:add("a", item)
			local via_shim, via_updates
			obs:on_updated(function(h)
				via_shim = h
			end)
			obs.updates:subscribe(function(event)
				local h = event.value
				via_updates = h
			end)
			obs:update("a", { level = 1 })
			assert.equals(item, via_shim)
			assert.equals(via_shim, via_updates)
		end)

		it("on_removed delegates to removals:subscribe", function()
			obs:add("a", make_item("a"))
			local via_shim, via_removals
			obs:on_removed(function(id)
				via_shim = id
			end)
			obs.removals:subscribe(function(event)
				local id = event.id
				via_removals = id
			end)
			obs:remove("a")
			assert.equals("a", via_shim)
			assert.equals(via_shim, via_removals)
		end)

		it("weak_on_added delegates to additions:weak_subscribe", function()
			local via_shim, via_additions
			local cb = function(h)
				via_shim = h
			end
			obs:weak_on_added(cb)
			obs.additions:subscribe(function(event)
				local h = event.value
				via_additions = h
			end)
			local item = make_item("a")
			obs:add("a", item)
			assert.equals(item, via_shim)
			assert.equals(via_shim, via_additions)
		end)

		it("weak_on_updated delegates to updates:weak_subscribe", function()
			local item = make_item("a")
			obs:add("a", item)
			local via_shim, via_updates
			local cb = function(h)
				via_shim = h
			end
			obs:weak_on_updated(cb)
			obs.updates:subscribe(function(event)
				local h = event.value
				via_updates = h
			end)
			obs:update("a", { level = 1 })
			assert.equals(item, via_shim)
			assert.equals(via_shim, via_updates)
		end)

		it("weak_on_removed delegates to removals:weak_subscribe", function()
			obs:add("a", make_item("a"))
			local via_shim, via_removals
			local cb = function(id)
				via_shim = id
			end
			obs:weak_on_removed(cb)
			obs.removals:subscribe(function(event)
				local id = event.id
				via_removals = id
			end)
			obs:remove("a")
			assert.equals("a", via_shim)
			assert.equals(via_shim, via_removals)
		end)
	end)

	-- Scenario: legacy callers keep working (plan M1).
	describe("legacy callers", function()
		it("item on_removed/weak_on_removed and observable update keep their v0.3.0 contracts", function()
			local obs = Observable()
			torn_down = {}
			local item = make_item("a")
			obs:add("a", item)
			local via_on_removed, via_weak_on_removed
			item:on_removed(function(id)
				via_on_removed = id
			end)
			local weak_cb = function(id)
				via_weak_on_removed = id
			end
			item:weak_on_removed(weak_cb)
			local updates = 0
			obs.updates:subscribe(function()
				updates = updates + 1
			end)

			assert.is_true(obs:update("a", { v = 1 }))
			assert.same({ v = 1 }, item.state)
			assert.equals(1, updates)

			collectgarbage()
			collectgarbage()
			class.teardown(item)
			assert.equals("a", via_on_removed)
			assert.equals("a", via_weak_on_removed)
		end)
	end)
end)
