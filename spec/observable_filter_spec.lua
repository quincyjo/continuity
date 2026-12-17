require("spec.support.awesome_mocks")

local class = require("continuity.class")
local support = require("spec.support.make_observable")
local make_item = support.make_item
local make_observable = support.make_observable

describe("Observable", function()
	describe("filter", function()
		local obs, add, update, remove

		before_each(function()
			obs, add, update, remove = make_observable()
		end)

		describe("predicate", function()
			it("receives the upstream key and value", function()
				local seen = {}
				obs:filter(function(key, item)
					seen[#seen + 1] = { key, item.state }
					return true
				end)

				add(make_item("a", "sink"))
				update("a", "source")

				assert.same({ { "a", "sink" }, { "a", "source" } }, seen)
			end)
		end)

		describe("debounced additions", function()
			it("an update of a passing item refreshes a pending debounced addition", function()
				local gears = require("gears")
				gears._created = {}
				local filtered = obs:filter(function()
					return true
				end)
				filtered.additions:subscribe(function() end, { debounce = 0.05 })

				add(make_item("a", 1))
				update("a", 2)

				assert.equals(2, gears._created[1].again_count)
			end)
		end)

		describe("additions", function()
			it("fires for items passing the predicate", function()
				local filtered = obs:filter(function(_, item)
					return item.state == "sink"
				end)
				local fired
				filtered.additions:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				add(make_item("a", "sink"))

				assert.is_not_nil(fired)
				assert.equals("a", fired.id)
			end)

			it("does not fire for items failing the predicate", function()
				local filtered = obs:filter(function(_, item)
					return item.state == "sink"
				end)
				local called = false
				filtered.additions:subscribe(function()
					called = true
				end)

				add(make_item("a", "source"))

				assert.is_false(called)
			end)
		end)

		describe("updates", function()
			it("fires when a passing item is updated and still passes", function()
				local filtered = obs:filter(function(_, item)
					return item.state == "sink"
				end)
				add(make_item("a", "sink"))

				local fired
				filtered.updates:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				update("a", "sink")

				assert.is_not_nil(fired)
			end)

			it("does not fire updates when a failing item is updated", function()
				local filtered = obs:filter(function(_, item)
					return item.state == "sink"
				end)
				add(make_item("a", "source"))

				local called = false
				filtered.updates:subscribe(function()
					called = true
				end)

				update("a", "source")

				assert.is_false(called)
			end)
		end)

		describe("predicate transitions", function()
			it("fires removals when a passing item transitions to failing", function()
				local filtered = obs:filter(function(_, item)
					return item.state == "sink"
				end)
				add(make_item("a", "sink"))

				local removed_id
				filtered.removals:subscribe(function(event)
					local id = event.id
					removed_id = id
				end)

				update("a", "source")

				assert.equals("a", removed_id)
			end)

			it("fires additions when a failing item transitions to passing", function()
				local filtered = obs:filter(function(_, item)
					return item.state == "sink"
				end)
				add(make_item("a", "source"))

				local added_id
				filtered.additions:subscribe(function(event)
					local item = event.value
					added_id = item.id
				end)

				update("a", "sink")

				assert.equals("a", added_id)
			end)
		end)

		describe("removals", function()
			it("fires when a passing item is removed from source", function()
				local filtered = obs:filter(function(_, item)
					return item.state == "sink"
				end)
				add(make_item("a", "sink"))

				local removed_id
				filtered.removals:subscribe(function(event)
					local id = event.id
					removed_id = id
				end)

				remove("a")

				assert.equals("a", removed_id)
			end)

			it("does not fire when a failing item is removed from source", function()
				local filtered = obs:filter(function(_, item)
					return item.state == "sink"
				end)
				add(make_item("a", "source"))

				local called = false
				filtered.removals:subscribe(function()
					called = true
				end)

				remove("a")

				assert.is_false(called)
			end)
		end)

		describe("auto-disconnect on GC", function()
			it("stops forwarding additions events when transformation is dropped and GC'd", function()
				local fired = false
				do
					local t = obs:filter(function()
						return true
					end)
					t.additions:subscribe(function()
						fired = true
					end)
					t = nil -- luacheck: ignore
				end
				collectgarbage("collect")
				add(make_item("a"))
				assert.is_false(fired)
			end)
		end)

		describe("source item lifecycle", function()
			it("does not clear source item subscriptions when filter removes it from view", function()
				obs:filter(function(_, item)
					return item.state == "sink"
				end)
				local item_a = make_item("a", "sink")
				add(item_a)
				update("a", "source")

				local sub_fired = false
				item_a:subscribe(function()
					sub_fired = true
				end)
				item_a:emit("anything")
				assert.is_true(sub_fired)
			end)

			it("does not clear source item's removal emitter when filter removes it from view", function()
				obs:filter(function(_, item)
					return item.state == "sink"
				end)
				local item_a = make_item("a", "sink")
				add(item_a)
				update("a", "source")

				local fired = false
				item_a:on_removed(function()
					fired = true
				end)
				class.of(item_a).teardown(item_a)
				assert.is_true(fired)
			end)
		end)

		describe("lifetime", function()
			it("is collected once unreferenced, while the origin's items stay alive", function()
				local item_a = make_item("a", "sink")
				add(item_a)
				local probe = setmetatable({}, { __mode = "v" })
				do
					probe[1] = obs:filter(function(_, item)
						return item.state == "sink"
					end)
				end
				collectgarbage()
				collectgarbage()
				assert.is_nil(probe[1])
				assert.has_no.errors(function()
					item_a:emit("sink")
					update("a", "source")
				end)
			end)
		end)
	end)
end)
