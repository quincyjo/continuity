require("spec.support.awesome_mocks")

local support = require("spec.support.make_observable")
local make_item = support.make_item
local make_observable = support.make_observable

describe("Observable", function()
	describe("flatmap", function()
		local obs, add, update, remove

		before_each(function()
			obs, add, update, remove = make_observable()
		end)

		describe("additions", function()
			it("fires once per output item", function()
				local flat = obs:flatmap(function(item)
					return {
						make_item(item.id .. "_1", item.state),
						make_item(item.id .. "_2", item.state),
					}
				end)
				local fired = {}
				flat.additions:subscribe(function(event)
					local item = event.value
					fired[#fired + 1] = item.id
				end)

				add(make_item("a", 1))

				assert.equals(2, #fired)
			end)

			it("wraps plain table outputs", function()
				local flat = obs:flatmap(function(item)
					return { { id = item.id .. "_1", state = item.state } }
				end)
				local fired
				flat.additions:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				add(make_item("a", 1))

				assert.is_not_nil(fired)
				assert.is_function(fired.subscribe)
				assert.is_not_nil(fired.removal)
			end)

			it("fires separately for each source item", function()
				local flat = obs:flatmap(function(item)
					return { make_item(item.id .. "_1", item.state) }
				end)
				local count = 0
				flat.additions:subscribe(function()
					count = count + 1
				end)

				add(make_item("a", 1))
				add(make_item("b", 2))

				assert.equals(2, count)
			end)
		end)

		describe("updates", function()
			it("fires updates for output ids present in both old and new", function()
				local item_a = make_item("a", { "x", "y" })
				local flat = obs:flatmap(function(item)
					local result = {}
					for _, v in ipairs(item.state) do
						result[#result + 1] = make_item(v, item.id)
					end
					return result
				end)
				add(item_a)

				local updated_ids = {}
				flat.updates:subscribe(function(event)
					local item = event.value
					updated_ids[#updated_ids + 1] = item.id
				end)

				update("a", { "x", "z" })

				local found = false
				for _, id in ipairs(updated_ids) do
					if id == "x" then
						found = true
					end
				end
				assert.is_true(found)
			end)

			it("fires removals for output ids dropped from new mapping", function()
				local item_a = make_item("a", { "x", "y" })
				local flat = obs:flatmap(function(item)
					local result = {}
					for _, v in ipairs(item.state) do
						result[#result + 1] = make_item(v, item.id)
					end
					return result
				end)
				add(item_a)

				local removed_ids = {}
				flat.removals:subscribe(function(event)
					local id = event.id
					removed_ids[#removed_ids + 1] = id
				end)

				update("a", { "x" })

				assert.equals(1, #removed_ids)
				assert.equals("y", removed_ids[1])
			end)

			it("fires additions for output ids new in updated mapping", function()
				local item_a = make_item("a", { "x" })
				local flat = obs:flatmap(function(item)
					local result = {}
					for _, v in ipairs(item.state) do
						result[#result + 1] = make_item(v, item.id)
					end
					return result
				end)
				add(item_a)

				local added_ids = {}
				flat.additions:subscribe(function(event)
					local item = event.value
					added_ids[#added_ids + 1] = item.id
				end)

				update("a", { "x", "z" })

				assert.equals(1, #added_ids)
				assert.equals("z", added_ids[1])
			end)

			it("does not fire additions or removals for unchanged ids", function()
				local item_a = make_item("a", { "x", "y" })
				local flat = obs:flatmap(function(item)
					local result = {}
					for _, v in ipairs(item.state) do
						result[#result + 1] = make_item(v, item.id)
					end
					return result
				end)
				add(item_a)

				local add_count, remove_count = 0, 0
				flat.additions:subscribe(function()
					add_count = add_count + 1
				end)
				flat.removals:subscribe(function()
					remove_count = remove_count + 1
				end)

				update("a", { "x", "y" })

				assert.equals(0, add_count)
				assert.equals(0, remove_count)
			end)
		end)

		describe("removals", function()
			it("fires for each output item when source is removed", function()
				local flat = obs:flatmap(function(item)
					return {
						make_item(item.id .. "_1", item.state),
						make_item(item.id .. "_2", item.state),
					}
				end)
				add(make_item("a", 1))

				local removed_ids = {}
				flat.removals:subscribe(function(event)
					local id = event.id
					removed_ids[#removed_ids + 1] = id
				end)

				remove("a")

				assert.equals(2, #removed_ids)
			end)

			it("does not fire for output items of a different source", function()
				local flat = obs:flatmap(function(item)
					return { make_item(item.id .. "_1", item.state) }
				end)
				add(make_item("a", 1))
				add(make_item("b", 2))

				local removed_ids = {}
				flat.removals:subscribe(function(event)
					local id = event.id
					removed_ids[#removed_ids + 1] = id
				end)

				remove("a")

				assert.equals(1, #removed_ids)
				assert.equals("a_1", removed_ids[1])
			end)
		end)

		describe("passing upstream items through", function()
			it("follows an identity mapper's item emits once, without re-emitting on the item", function()
				local item = make_item("a", 1)
				add(item)
				local flat = obs:flatmap(function(x)
					return { x }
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
