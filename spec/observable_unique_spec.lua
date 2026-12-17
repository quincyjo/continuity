require("spec.support.awesome_mocks")

local Observable = require("continuity.observable")
local support = require("spec.support.make_observable")
local make_item = support.make_item
local make_observable = support.make_observable

describe("Observable", function()
	describe("unique", function()
		local obs, add, update, remove

		before_each(function()
			obs, add, update, remove = make_observable()
		end)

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

		describe("unique_by", function()
			it("receives the upstream key and value", function()
				local seen = {}
				obs:unique(function(key, item)
					seen[#seen + 1] = { key, item.state }
					return item.state
				end)

				add(make_item("a", "x"))
				update("a", "y")

				assert.same({ { "a", "x" }, { "a", "y" } }, seen)
			end)
		end)

		describe("First strategy (default)", function()
			it("additions fires with the first item added for a key", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				local fired
				unique.additions:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				local fired_key
				unique.additions:subscribe(function(event)
					fired_key = event.id
				end)

				add(make_item("a1", "alpha"))

				assert.is_not_nil(fired)
				assert.equals("a1", fired.id)
				assert.equals("a1", fired_key)
			end)

			it("no event when a second item is added for the same key", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				local added_count, updated_count = 0, 0
				unique.additions:subscribe(function()
					added_count = added_count + 1
				end)
				unique.updates:subscribe(function()
					updated_count = updated_count + 1
				end)

				add(make_item("a1", "alpha"))
				add(make_item("a2", "alpha"))

				assert.equals(1, added_count)
				assert.equals(0, updated_count)
			end)

			it("removals fires when the only item for a key is removed", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				add(make_item("a1", "alpha"))

				local removed_key
				unique.removals:subscribe(function(event)
					local key = event.id
					removed_key = key
				end)

				remove("a1")

				assert.equals("a1", removed_key)
			end)

			it("a hand-over fires removals for the old key, then additions for the next item's key", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				add(make_item("a1", "alpha"))
				add(make_item("a2", "alpha"))
				local events = record(unique)

				remove("a1")

				assert.same({ "removed a1", "added a2" }, events)
			end)

			it("fires additions again for a key that leaves and returns", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				local a1 = make_item("a1", "alpha")
				add(a1)
				add(make_item("a2", "alpha"))
				local events = record(unique)

				remove("a1")
				add(a1)
				remove("a2")

				assert.same({ "removed a1", "added a2", "removed a2", "added a1" }, events)
			end)

			it("no event when a non-first item is removed", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				add(make_item("a1", "alpha"))
				add(make_item("a2", "alpha"))

				local called = false
				unique.updates:subscribe(function()
					called = true
				end)
				unique.removals:subscribe(function()
					called = true
				end)

				remove("a2")

				assert.is_false(called)
			end)
		end)

		describe("Last strategy", function()
			it("additions fires with the first item added for a key", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				local fired
				unique.additions:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				add(make_item("a1", "alpha"))

				assert.equals("a1", fired.id)
			end)

			it("a second item for the key replaces the first: removals then additions", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				add(make_item("a1", "alpha"))
				local events = record(unique)

				add(make_item("a2", "alpha"))

				assert.same({ "removed a1", "added a2" }, events)
			end)

			it("removals fires when the only item is removed", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				add(make_item("a1", "alpha"))

				local removed_key
				unique.removals:subscribe(function(event)
					local key = event.id
					removed_key = key
				end)

				remove("a1")

				assert.equals("a1", removed_key)
			end)

			it("removing the last-added item hands over to the previous one: removals then additions", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				add(make_item("a1", "alpha"))
				add(make_item("a2", "alpha"))
				local events = record(unique)

				remove("a2")

				assert.same({ "removed a2", "added a1" }, events)
			end)

			it("no event when a non-last item is removed", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				add(make_item("a1", "alpha"))
				add(make_item("a2", "alpha"))

				local called = false
				unique.updates:subscribe(function()
					called = true
				end)
				unique.removals:subscribe(function()
					called = true
				end)

				remove("a1")

				assert.is_false(called)
			end)
		end)

		describe("Recent strategy", function()
			it("additions fires with the first item added for a key", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Recent)
				local fired
				unique.additions:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				add(make_item("a1", "alpha"))

				assert.equals("a1", fired.id)
			end)

			it("a second item for the key replaces the first: removals then additions", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Recent)
				add(make_item("a1", "alpha"))
				local events = record(unique)

				add(make_item("a2", "alpha"))

				assert.same({ "removed a1", "added a2" }, events)
			end)

			it("updates fires when the shown item is updated", function()
				local item_a1 = make_item("a1", "alpha")
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Recent)
				add(item_a1)

				local fired
				unique.updates:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				update("a1", "alpha")

				assert.is_not_nil(fired)
				assert.equals("a1", fired.id)
			end)

			it("updating a non-shown item promotes it: removals then additions", function()
				local item_a1 = make_item("a1", "alpha")
				local item_a2 = make_item("a2", "alpha")
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Recent)
				add(item_a1)
				add(item_a2) -- a2 is now shown (most recently added)

				local events = record(unique)

				update("a1", "alpha") -- a1 becomes most recent

				assert.same({ "removed a2", "added a1" }, events)
			end)

			it("removals fires when the only item is removed", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Recent)
				add(make_item("a1", "alpha"))

				local removed_key
				unique.removals:subscribe(function(event)
					local key = event.id
					removed_key = key
				end)

				remove("a1")

				assert.equals("a1", removed_key)
			end)
		end)

		describe("all()", function()
			it("returns empty table when no items have been added", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				assert.equals(0, #unique:all())
			end)

			it("returns one item per distinct key (First strategy)", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				add(make_item("a1", "alpha"))
				add(make_item("a2", "alpha"))
				add(make_item("b1", "beta"))

				assert.equals(2, #unique:all())
			end)

			it("returns the first item for each key (First strategy)", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				add(make_item("a1", "alpha"))
				add(make_item("a2", "alpha"))

				local result = unique:all()
				assert.equals(1, #result)
				assert.equals("a1", result[1].id)
			end)

			it("returns the last item for each key (Last strategy)", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				add(make_item("a1", "alpha"))
				add(make_item("a2", "alpha"))

				local result = unique:all()
				assert.equals(1, #result)
				assert.equals("a2", result[1].id)
			end)

			it("returns the most recently updated item for each key (Recent strategy)", function()
				local item_a1 = make_item("a1", "alpha")
				local item_a2 = make_item("a2", "alpha")
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Recent)
				add(item_a1)
				add(item_a2)
				update("a1", "alpha") -- a1 is now most recent

				local result = unique:all()
				assert.equals(1, #result)
				assert.equals("a1", result[1].id)
			end)
		end)

		describe("get()", function()
			it("returns the representative item for a known id (First strategy)", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				add(make_item("a1", "alpha"))
				add(make_item("a2", "alpha"))

				assert.is_not_nil(unique:get("a1"))
				assert.is_nil(unique:get("a2"))
			end)

			it("returns the last-added item for a known id (Last strategy)", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				add(make_item("a1", "alpha"))
				add(make_item("a2", "alpha"))

				assert.is_nil(unique:get("a1"))
				assert.is_not_nil(unique:get("a2"))
			end)

			it("returns nil for an unknown id", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				assert.is_nil(unique:get("does_not_exist"))
			end)

			it("returns the next item after the representative is removed (First strategy)", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				local a2 = make_item("a2", "alpha")
				add(make_item("a1", "alpha"))
				add(a2)

				remove("a1")

				assert.is_nil(unique:get("a1"))
				assert.equals(a2, unique:get("a2"))
			end)

			it("returns the previous item after the representative is removed (Last strategy)", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				local a1 = make_item("a1", "alpha")
				add(a1)
				add(make_item("a2", "alpha"))

				remove("a2")

				assert.is_nil(unique:get("a2"))
				assert.equals(a1, unique:get("a1"))
			end)
		end)

		describe("iter()", function()
			it("yields the new representative after a hand-over", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				local a2 = make_item("a2", "alpha")
				add(make_item("a1", "alpha"))
				add(a2)

				remove("a1")

				local seen = {}
				for key, value in unique:iter() do
					seen[key] = value
				end
				assert.same({ a2 = a2 }, seen)
			end)
		end)

		describe("updates fires for the shown item when it is updated", function()
			it("fires when the First-shown item is updated", function()
				local item_a1 = make_item("a1", "alpha")
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				add(item_a1)

				local fired
				unique.updates:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				update("a1", "alpha")

				assert.is_not_nil(fired)
				assert.equals("a1", fired.id)
			end)

			it("does not fire when a non-First item is updated (First strategy)", function()
				local item_a2 = make_item("a2", "alpha")
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				add(make_item("a1", "alpha"))
				add(item_a2)

				local called = false
				unique.updates:subscribe(function()
					called = true
				end)

				update("a2", "alpha")

				assert.is_false(called)
			end)

			it("fires when the Last-shown item is updated", function()
				local item_a2 = make_item("a2", "alpha")
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				add(make_item("a1", "alpha"))
				add(item_a2)

				local fired
				unique.updates:subscribe(function(event)
					local item = event.value
					fired = item
				end)

				update("a2", "alpha")

				assert.is_not_nil(fired)
				assert.equals("a2", fired.id)
			end)

			it("does not fire when a non-Last item is updated (Last strategy)", function()
				local item_a1 = make_item("a1", "alpha")
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				add(item_a1)
				add(make_item("a2", "alpha"))

				local called = false
				unique.updates:subscribe(function()
					called = true
				end)

				update("a1", "alpha")

				assert.is_false(called)
			end)
		end)

		describe("key changes", function()
			it("removals fires for old key and additions fires for new key when item moves", function()
				local item_a = make_item("a1", "alpha")
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				add(item_a)

				local removed_key, added_item
				unique.removals:subscribe(function(event)
					local key = event.id
					removed_key = key
				end)
				unique.additions:subscribe(function(event)
					local item = event.value
					added_item = item
				end)

				update("a1", "beta")

				assert.equals("a1", removed_key)
				assert.equals("a1", added_item.id)
			end)
		end)

		describe("unsubscribe", function()
			it("additions unsub stops further callbacks", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				local count = 0
				local unsub = unique.additions:subscribe(function()
					count = count + 1
				end)

				add(make_item("a1", "alpha"))
				unsub()
				add(make_item("b1", "beta"))

				assert.equals(1, count)
			end)

			it("updates unsub stops further callbacks", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end, Observable.UniqueStrategy.Last)
				add(make_item("a1", "alpha"))

				local count = 0
				local unsub = unique.updates:subscribe(function()
					count = count + 1
				end)

				update("a1", "alpha")
				unsub()
				update("a1", "alpha")

				assert.equals(1, count)
			end)

			it("removals unsub stops further callbacks", function()
				local unique = obs:unique(function(_, item)
					return item.state
				end)
				add(make_item("a1", "alpha"))
				add(make_item("b1", "beta"))

				local count = 0
				local unsub = unique.removals:subscribe(function()
					count = count + 1
				end)

				remove("a1")
				unsub()
				remove("b1")

				assert.equals(1, count)
			end)
		end)
	end)
end)
