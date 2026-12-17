require("spec.support.awesome_mocks")

local class = require("continuity.class")
local support = require("spec.support.make_observable")
local make_item = support.make_item
local make_observable = support.make_observable

describe("Observable", function()
	describe("map", function()
		local obs, add, update, remove

		before_each(function()
			obs, add, update, remove = make_observable()
		end)

		describe("mapper", function()
			it("receives the upstream key and value", function()
				local seen = {}
				obs:map(function(key, item)
					seen[#seen + 1] = { key, item.state }
					return { state = item.state }
				end)

				add(make_item("a", 1))
				update("a", 2)

				assert.same({ { "a", 1 }, { "a", 2 } }, seen)
			end)

			it("adds nothing for a key whose mapper returns nil", function()
				local mapped = obs:map(function()
					return nil
				end)

				add(make_item("a", 1))

				assert.is_nil(mapped:get("a"))
			end)
		end)

		describe("plain results", function()
			it("keeps the upstream key and wraps the result with Subscribable and Removable", function()
				local mapped = obs:map(function(_, item)
					return { state = item.state * 10 }
				end)
				local fired
				mapped.additions:subscribe(function(event)
					fired = event
				end)

				add(make_item("a", 1))

				assert.equals("a", fired.id)
				assert.equals(10, fired.value.state)
				assert.is_function(fired.value.subscribe)
				assert.is_not_nil(fired.value.removal)
			end)

			it("emits the new state onto the same wrapper on every upstream update", function()
				local mapped = obs:map(function(_, item)
					return { state = item.state * 10 }
				end)
				add(make_item("a", 1))
				local wrapper = mapped:get("a")
				local fired = {}
				mapped.updates:subscribe(function(event)
					fired[#fired + 1] = event.value.state
				end)

				update("a", 2)
				update("a", 3)

				assert.equals(wrapper, mapped:get("a"))
				assert.same({ 20, 30 }, fired)
			end)

			it("tears its wrapper down when the upstream key is removed", function()
				local mapped = obs:map(function(_, item)
					return { state = item.state }
				end)
				add(make_item("a", 1))
				local wrapper = mapped:get("a")
				local torn_down = false
				wrapper.removal:subscribe(function()
					torn_down = true
				end)
				local removed

				mapped.removals:subscribe(function(event)
					removed = event.id
				end)
				remove("a")

				assert.equals("a", removed)
				assert.is_true(torn_down)
			end)

			it("replaces its wrapper when the mapper starts returning a Subscribable", function()
				local derived = make_item("d", "live")
				local mapped = obs:map(function(_, item)
					if item.state == "live" then
						return derived
					end
					return { state = item.state }
				end)
				add(make_item("a", "plain"))
				local wrapper = mapped:get("a")
				local wrapper_torn_down = false
				wrapper.removal:subscribe(function()
					wrapper_torn_down = true
				end)
				local events = {}
				mapped.removals:subscribe(function(event)
					events[#events + 1] = "removed " .. event.id
				end)
				mapped.additions:subscribe(function(event)
					events[#events + 1] = "added " .. event.id
				end)

				update("a", "live")

				assert.same({ "removed a", "added a" }, events)
				assert.is_true(wrapper_torn_down)
				assert.equals(derived, mapped:get("a"))
			end)
		end)

		describe("review regressions", function()
			it("treats the same plain table returned on every update as an update", function()
				local item = make_item("a", 1)
				item.info = { state = "x" }
				add(item)
				local mapped = obs:map(function(_, v)
					return v.info
				end)
				local updates, removals = 0, 0
				mapped.updates:subscribe(function()
					updates = updates + 1
				end)
				mapped.removals:subscribe(function()
					removals = removals + 1
				end)

				item:emit(2)
				item:emit(3)

				assert.equals(2, updates)
				assert.equals(0, removals)
				assert.equals(item.info, mapped:get("a"))
			end)

			it("reports upstream updates for a result that is Removable but not Subscribable", function()
				local RemovableOnly = class.new("RemovableOnly"):with(require("continuity.class.removable"))({})
				local mapped = obs:map(function()
					return RemovableOnly({})
				end)
				add(make_item("a", 1))
				local updates = 0
				mapped.updates:subscribe(function()
					updates = updates + 1
				end)

				update("a", 2)

				assert.equals(1, updates)
			end)
		end)

		describe("a mapper returning a Subscribable", function()
			it("runs once per key and is watched for updates independently of upstream updates", function()
				local input = make_item("mic", 1)
				add(input)
				local calls = 0
				local levels = obs:map(function(_, item)
					calls = calls + 1
					return item:map(function(state)
						return state * 10
					end)
				end)
				local seen = {}
				levels.updates:subscribe(function(event)
					seen[#seen + 1] = event.value.state
				end)

				input:emit(2)
				input:emit(3)
				input:emit(4)

				assert.equals(1, calls)
				assert.same({ 20, 30, 40 }, seen)
			end)

			it("is dropped, not torn down, when the upstream item is torn down", function()
				local input = make_item("mic", 1)
				add(input)
				local levels = obs:map(function(_, item)
					return item:map(function(state)
						return state
					end)
				end)
				local derived = levels:get("mic")
				local derived_torn_down = false
				derived.removal:subscribe(function()
					derived_torn_down = true
				end)
				local removals = 0
				levels.removals:subscribe(function()
					removals = removals + 1
				end)

				class.teardown(input)

				assert.equals(1, removals)
				assert.is_nil(levels:get("mic"))
				assert.is_false(derived_torn_down)
			end)

			it("drops the key when the result is torn down elsewhere, and maps again on the next update", function()
				local calls = 0
				local mapped = obs:map(function(key, item)
					calls = calls + 1
					return make_item(key .. "_out", item.state)
				end)
				add(make_item("a", 1))
				local first = mapped:get("a")
				local removals = 0
				mapped.removals:subscribe(function()
					removals = removals + 1
				end)

				class.teardown(first)

				assert.equals(1, removals)
				assert.is_nil(mapped:get("a"))

				update("a", 2)

				assert.equals(2, calls)
				assert.is_not_nil(mapped:get("a"))
				assert.not_equals(first, mapped:get("a"))
			end)
		end)

		describe("passing upstream items through", function()
			it("follows the item's emits once, without re-emitting on the item", function()
				local item = make_item("a", 1)
				add(item)
				local mapped = obs:map(function(_, x)
					return x
				end)
				local updates = 0
				mapped.updates:subscribe(function()
					updates = updates + 1
				end)
				local own = 0
				item:subscribe(function()
					own = own + 1
				end)

				item:emit(2)
				update("a", 3)

				assert.equals(2, updates)
				assert.equals(2, own)
				assert.equals(item, mapped:get("a"))
			end)

			it("never tears the upstream item down, and fires removals once on its teardown", function()
				local item = make_item("a", 1)
				add(item)
				local mapped = obs:map(function(_, x)
					return x
				end)
				local item_removed = false
				item.removal:subscribe(function()
					item_removed = true
				end)
				local removals = 0
				mapped.removals:subscribe(function()
					removals = removals + 1
				end)

				remove("a")

				assert.equals(1, removals)
				assert.is_false(item_removed)
			end)
		end)
	end)
end)
