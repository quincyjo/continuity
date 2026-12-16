require("spec.support.awesome_mocks")

local support = require("spec.support.make_observable")
local make_item = support.make_item
local make_observable = support.make_observable

describe("Observable", function()
	describe("map", function()
		local obs, add, update, remove

		before_each(function()
			obs, add, update, remove = make_observable()
		end)

		describe("additions", function()
			it("fires with the mapped item", function()
				local mapped = obs:map(function(item)
					return make_item(item.id .. "_out", item.state)
				end)
				local fired
				mapped.additions:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				add(make_item("a", 1))

				assert.is_not_nil(fired)
				assert.equals("a_out", fired.id)
			end)

			it("wraps plain table output with Subscribable and Removable", function()
				local mapped = obs:map(function(item)
					return { id = item.id .. "_out", state = item.state }
				end)
				local fired
				mapped.additions:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				add(make_item("a", 1))

				assert.is_not_nil(fired)
				assert.is_function(fired.subscribe)
				assert.is_not_nil(fired.removal)
			end)

			it("fires separately for each added source item", function()
				local mapped = obs:map(function(item)
					return make_item(item.id .. "_out", item.state)
				end)
				local count = 0
				mapped.additions:subscribe(function()
					count = count + 1
				end)

				add(make_item("a", 1))
				add(make_item("b", 2))

				assert.equals(2, count)
			end)
		end)

		describe("updates", function()
			it("fires with updated state when output id is unchanged", function()
				local mapped = obs:map(function(item)
					return make_item(item.id .. "_out", item.state)
				end)
				add(make_item("a", 1))

				local fired
				mapped.updates:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				update("a", 2)

				assert.is_not_nil(fired)
				assert.equals("a_out", fired.id)
			end)

			it("fires removals then additions when output id changes (re-key)", function()
				local item_a = make_item("a", "sink")
				local mapped = obs:map(function(item)
					return make_item(item.state, item.id)
				end)
				add(item_a)

				local removed_id, added_id
				mapped.removals:subscribe(function(event)
					local id = event.id
					removed_id = id
				end)
				mapped.additions:subscribe(function(event)
					local item = event.value
					added_id = item.id
				end)

				update("a", "source")

				assert.equals("sink", removed_id)
				assert.equals("source", added_id)
			end)

			it("does not fire updates when output id changes", function()
				local mapped = obs:map(function(item)
					return make_item(item.state, item.id)
				end)
				add(make_item("a", "sink"))

				local called = false
				mapped.updates:subscribe(function()
					called = true
				end)

				update("a", "source")

				assert.is_false(called)
			end)
		end)

		describe("removals", function()
			it("fires with the output id when source item is removed", function()
				local mapped = obs:map(function(item)
					return make_item(item.id .. "_out", item.state)
				end)
				add(make_item("a", 1))

				local removed_id
				mapped.removals:subscribe(function(event)
					local id = event.id
					removed_id = id
				end)

				remove("a")

				assert.equals("a_out", removed_id)
			end)

			it("does not fire with the source id", function()
				local mapped = obs:map(function(item)
					return make_item(item.id .. "_out", item.state)
				end)
				add(make_item("a", 1))

				local removed_id
				mapped.removals:subscribe(function(event)
					local id = event.id
					removed_id = id
				end)

				remove("a")

				assert.not_equals("a", removed_id)
			end)
		end)

		describe("passing upstream items through", function()
			it("follows an identity mapper's item emits once, without re-emitting on the item", function()
				local item = make_item("a", 1)
				add(item)
				local mapped = obs:map(function(x)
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
				assert.equals(1, updates)
				assert.equals(1, own)
				assert.equals(item, mapped:get("a"))
			end)
		end)
	end)
end)
