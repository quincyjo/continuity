require("spec.support.awesome_mocks")

local Subscriptions = require("continuity.util.subscriptions")

describe("Subscriptions", function()
	describe("Strong", function()
		it("add returns an unsub function", function()
			local subs = Subscriptions()
			local unsub = subs:add(function() end)
			assert.is_function(unsub)
		end)

		it("add returns distincs unsubs", function()
			local subs = Subscriptions()
			local unsub1 = subs:add(function() end)
			local unsub2 = subs:add(function() end)
			assert.not_equals(unsub1, unsub2)
		end)

		it("fire calls all callbacks with the given arguments", function()
			local subs = Subscriptions()
			local calls = {}
			subs:add(function(v)
				calls[#calls + 1] = "a:" .. v
			end)
			subs:add(function(v)
				calls[#calls + 1] = "b:" .. v
			end)
			subs:fire("x")
			assert.equals(2, #calls)
			assert.is_true(calls[1] == "a:x" or calls[1] == "b:x")
			assert.is_true(calls[2] == "a:x" or calls[2] == "b:x")
			assert.not_equals(calls[1], calls[2])
		end)

		it("remove prevents the callback from firing", function()
			local subs = Subscriptions()
			local count = 0
			local remove = subs:add(function()
				count = count + 1
			end)
			remove()
			subs:fire()
			assert.equals(0, count)
		end)

		it("remove is idempotent", function()
			local subs = Subscriptions()
			local remove = subs:add(function() end)
			remove()
			assert.has_no.errors(function()
				remove()
			end)
		end)

		it("fire is safe after remove (no error, remaining cbs fire)", function()
			local subs = Subscriptions()
			local count = 0
			local remove = subs:add(function()
				count = count + 1
			end)
			subs:add(function()
				count = count + 1
			end)
			remove()
			assert.has_no.errors(function()
				subs:fire()
			end)
			assert.equals(1, count)
		end)

		it("fire with multiple arguments passes all to each callback", function()
			local subs = Subscriptions()
			local received
			subs:add(function(a, b, c)
				received = { a, b, c }
			end)
			subs:fire(1, 2, 3)
			assert.same({ 1, 2, 3 }, received)
		end)
	end)

	describe("subscribing during fire", function()
		-- Adding to a table during a `pairs` traversal is undefined in Lua, so a subscription made during `fire` is
		-- held back until the outermost `fire` ends.
		local function adds_many_during_fire(subs, method)
			local late_calls = 0
			local late = {}
			local first = true
			subs:add(function()
				if not first then
					return
				end
				first = false
				for i = 1, 50 do
					-- Capturing `i` keeps each closure distinct (Lua 5.3 may reuse a closure with identical upvalues).
					late[i] = function()
						late_calls = late_calls + 1 + 0 * i
					end
					subs[method](subs, late[i])
				end
			end)
			return late, function()
				return late_calls
			end
		end

		it("a callback added during fire first receives the next event", function()
			local subs = Subscriptions()
			local _, late_calls = adds_many_during_fire(subs, "add")

			subs:fire("x")
			assert.equals(0, late_calls())

			subs:fire("y")
			assert.equals(50, late_calls())
		end)

		it("a weak callback added during fire first receives the next event", function()
			local subs = Subscriptions()
			local late, late_calls = adds_many_during_fire(subs, "weak_add")

			subs:fire("x")
			assert.equals(0, late_calls())

			subs:fire("y")
			assert.equals(50, late_calls())
			assert.equals(50, #late)
		end)

		it("a callback removed by an earlier callback in the same fire is not called", function()
			local subs = Subscriptions()
			local calls = 0
			local unsub_a, unsub_b
			unsub_a = subs:add(function()
				calls = calls + 1
				unsub_b()
			end)
			unsub_b = subs:add(function()
				calls = calls + 1
				unsub_a()
			end)

			subs:fire("x")

			assert.equals(1, calls)
		end)

		it("a callback added during a nested fire first receives the event after the outermost fire", function()
			local subs = Subscriptions()
			local late_events = {}
			local nested = false
			subs:add(function(v)
				if v == "outer" and not nested then
					nested = true
					subs:add(function(e)
						late_events[#late_events + 1] = e
					end)
					subs:fire("inner")
				end
			end)

			subs:fire("outer")
			subs:fire("next")

			assert.same({ "next" }, late_events)
		end)

		it("a callback added and removed during the same fire is never called", function()
			local subs = Subscriptions()
			local late_calls = 0
			local first = true
			subs:add(function()
				if first then
					first = false
					local unsub = subs:add(function()
						late_calls = late_calls + 1
					end)
					unsub()
				end
			end)

			subs:fire("x")
			subs:fire("y")

			assert.equals(0, late_calls)
		end)

		it("counts a subscription made during fire as present", function()
			local subs = Subscriptions()
			local empty_during
			local unsub_self
			unsub_self = subs:add(function()
				unsub_self()
				subs:add(function() end)
				empty_during = subs.is_empty
			end)

			subs:fire("x")

			assert.is_false(empty_during)
			assert.is_false(subs.is_empty)
		end)

		it("a debounced pool created during fire does not receive that fire", function()
			local gears = require("gears")
			gears._created = {}
			local subs = Subscriptions()
			local received = {}
			local first = true
			subs:add(function()
				if first then
					first = false
					subs:add(function(v)
						received[#received + 1] = v
					end, { debounce = 0.05 })
				end
			end)

			subs:fire("x")
			assert.equals(0, gears._created[1].again_count or 0)

			subs:fire("y")
			gears._created[1]:fire()
			assert.same({ "y" }, received)
		end)

		it("a callback that raises does not hold back later subscriptions", function()
			local subs = Subscriptions()
			local unsub_bad = subs:add(function()
				error("boom")
			end)
			assert.has_error(function()
				subs:fire("x")
			end)
			unsub_bad()

			local calls = 0
			subs:add(function()
				calls = calls + 1
			end)
			subs:fire("y")

			assert.equals(1, calls)
		end)

		it("allocates nothing per fire when no callback subscribes during it", function()
			local subs = Subscriptions()
			for _ = 1, 5 do
				subs:add(function() end)
				subs:weak_add(function() end)
			end
			subs:fire(1) -- warm up
			collectgarbage("collect")
			collectgarbage("stop")
			local before = collectgarbage("count")
			for _ = 1, 1000 do
				subs:fire(1)
			end
			local grown = collectgarbage("count") - before
			collectgarbage("restart")

			assert.is_true(grown < 16, ("grew %.1f KiB over 1000 fires"):format(grown))
		end)
	end)

	describe("weak_add", function()
		it("add returns an unsub function", function()
			local subs = Subscriptions()
			local unsub = subs:weak_add(function() end)
			assert.is_function(unsub)
		end)

		it("weak_add returns distinct unsub", function()
			local subs = Subscriptions()
			local unsub1 = subs:weak_add(function() end)
			local unsub2 = subs:weak_add(function() end)
			assert.not_equals(unsub1, unsub2)
		end)

		it("fire calls all live callbacks with the given arguments", function()
			local subs = Subscriptions()
			local calls = {}
			local cb_a = function(v)
				calls[#calls + 1] = "a:" .. v
			end
			local cb_b = function(v)
				calls[#calls + 1] = "b:" .. v
			end
			subs:weak_add(cb_a)
			subs:weak_add(cb_b)
			subs:fire("x")
			assert.equals(2, #calls)
			assert.is_true(calls[1] == "a:x" or calls[1] == "b:x")
			assert.is_true(calls[2] == "a:x" or calls[2] == "b:x")
			assert.not_equals(calls[1], calls[2])
		end)

		it("remove prevents the callback from firing", function()
			local subs = Subscriptions()
			local count = 0
			local cb = function()
				count = count + 1
			end
			local remove = subs:weak_add(cb)
			remove()
			subs:fire()
			assert.equals(0, count)
		end)

		it("remove is idempotent", function()
			local subs = Subscriptions()
			local cb = function() end
			local remove = subs:weak_add(cb)
			remove()
			assert.has_no.errors(function()
				remove()
			end)
		end)

		it("fire is safe after remove (no error, remaining cbs fire)", function()
			local subs = Subscriptions()
			local count = 0
			local cb_a = function()
				count = count + 1
			end
			local cb_b = function()
				count = count + 1
			end
			local remove = subs:weak_add(cb_a)
			subs:weak_add(cb_b)
			remove()
			assert.has_no.errors(function()
				subs:fire()
			end)
			assert.equals(1, count)
		end)

		it("fire with multiple arguments passes all to each callback", function()
			local subs = Subscriptions()
			local received
			local cb = function(a, b, c)
				received = { a, b, c }
			end
			subs:weak_add(cb)
			subs:fire(1, 2, 3)
			assert.same({ 1, 2, 3 }, received)
		end)

		-- GC test: weak_add values are collected when the only strong reference is dropped.
		-- collectgarbage("collect") is synchronous in Lua 5.3 and LuaJIT (single-threaded);
		-- the spec does not guarantee immediate collection in all implementations.
		it("does not fire a callback after its only strong reference is released and GC is forced", function()
			local subs = Subscriptions()
			local fired = false
			local cb = function()
				fired = true
			end
			subs:weak_add(cb)
			cb = nil -- luacheck: ignore
			collectgarbage("collect")
			subs:fire()
			assert.is_false(fired)
		end)

		it("a live callback fires alongside a collected callback", function()
			local subs = Subscriptions()
			local weak_add_fired = false
			local strong_fired = false
			local weak_add_cb = function()
				weak_add_fired = true
			end
			local strong_cb = function()
				strong_fired = true
			end
			subs:weak_add(weak_add_cb)
			subs:weak_add(strong_cb)
			weak_add_cb = nil -- luacheck: ignore
			collectgarbage("collect")
			subs:fire()
			assert.is_false(weak_add_fired)
			assert.is_true(strong_fired)
		end)

		it("subscription fires when only the unsub is held", function()
			local subs = Subscriptions()
			local fired = false
			local unsub -- luacheck: ignore
			do
				local cb = function()
					fired = true
				end
				unsub = subs:weak_add(cb)
			end
			collectgarbage("collect")
			subs:fire()
			assert.is_true(fired)

			unsub = nil -- luacheck: ignore
			collectgarbage("collect")
			fired = false
			subs:fire()
			assert.is_false(fired)
		end)
	end)

	describe("debounced opts", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("add with debounce returns an unsub function", function()
			local subs = Subscriptions()
			local unsub = subs:add(function() end, { debounce = 0.3 })
			assert.is_function(unsub)
		end)

		it("fire does not call debounced cb immediately", function()
			local subs = Subscriptions()
			local called = false
			subs:add(function()
				called = true
			end, { debounce = 0.3 })
			subs:fire("x")
			assert.is_false(called)
		end)

		it("fire calls timer:again", function()
			local subs = Subscriptions()
			subs:add(function() end, { debounce = 0.3 })
			subs:fire("x")
			assert.equals(1, gears._created[1].again_count)
		end)

		it("timer callback fires cb with the event args", function()
			local subs = Subscriptions()
			local received
			subs:add(function(v)
				received = v
			end, { debounce = 0.3 })
			subs:fire("hello")
			gears._created[1]:fire()
			assert.equals("hello", received)
		end)

		it("cb receives args from the last fire when timer fires once", function()
			local subs = Subscriptions()
			local received
			subs:add(function(v)
				received = v
			end, { debounce = 0.3 })
			subs:fire("first")
			subs:fire("last")
			gears._created[1]:fire()
			assert.equals("last", received)
		end)

		it("two subs with the same debounce share one timer", function()
			local subs = Subscriptions()
			subs:add(function() end, { debounce = 0.3 })
			subs:add(function() end, { debounce = 0.3 })
			assert.equals(1, #gears._created)
		end)

		it("two subs with different debounce timeouts create separate timers", function()
			local subs = Subscriptions()
			subs:add(function() end, { debounce = 0.3 })
			subs:add(function() end, { debounce = 0.5 })
			assert.equals(2, #gears._created)
		end)

		it("unsub prevents cb from firing when timer fires", function()
			local subs = Subscriptions()
			local called = false
			local unsub = subs:add(function()
				called = true
			end, { debounce = 0.3 })
			unsub()
			subs:fire("x")
			gears._created[1]:fire()
			assert.is_false(called)
		end)

		it("pool entry removed via when_empty; re-subscribe creates a new timer", function()
			local subs = Subscriptions()
			local unsub = subs:add(function() end, { debounce = 0.3 })
			unsub()
			subs:fire("x")
			gears._created[1]:fire() -- triggers when_empty, removes pool entry
			-- re-subscribe creates a fresh timer
			subs:add(function() end, { debounce = 0.3 })
			assert.equals(2, #gears._created)
		end)

		it("pool entry removed eagerly on last unsub; re-subscribe creates a new timer", function()
			local subs = Subscriptions()
			local unsub = subs:add(function() end, { debounce = 0.3 })
			unsub()
			subs:add(function() end, { debounce = 0.3 })
			assert.equals(2, #gears._created)
		end)

		it("is_empty is true immediately after the last debounced unsub", function()
			local subs = Subscriptions()
			local unsub = subs:add(function() end, { debounce = 0.3 })
			assert.is_false(subs.is_empty)
			assert.is_true(subs.non_empty)
			unsub()
			assert.is_true(subs.is_empty)
			assert.is_false(subs.non_empty)
		end)

		it("is_empty is true when a lingering pool's only weak cb was GC'd", function()
			local subs = Subscriptions()
			local cb = function() end
			subs:weak_add(cb, { debounce = 0.3 })
			cb = nil -- luacheck: ignore
			collectgarbage("collect")
			-- The pool is still registered (no unsub, no timer fire), but holds no live cbs.
			assert.is_true(subs.is_empty)
			assert.is_false(subs.non_empty)
		end)

		it("is_empty stays false while one of several debounce pools has a subscriber", function()
			local subs = Subscriptions()
			local unsub = subs:add(function() end, { debounce = 0.3 })
			subs:add(function() end, { debounce = 0.5 })
			unsub()
			assert.is_false(subs.is_empty)
			assert.is_true(subs.non_empty)
		end)

		it("weak_add with debounce fires cb via timer while cb is alive", function()
			local subs = Subscriptions()
			local called = false
			local cb = function()
				called = true
			end
			subs:weak_add(cb, { debounce = 0.3 })
			subs:fire("x")
			gears._created[1]:fire()
			assert.is_true(called)
			cb = nil -- luacheck: ignore
		end)
	end)

	describe("bounce", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("re-arms an in-flight debounced pool with a new value", function()
			local subs = Subscriptions()
			local received
			subs:add(function(v)
				received = v
			end, { debounce = 0.3 })
			subs:fire("first")
			subs:bounce("second")
			gears._created[1]:fire()
			assert.equals("second", received)
		end)

		it("does not touch non-debounced subscribers", function()
			local subs = Subscriptions()
			local strong_called = false
			subs:add(function()
				strong_called = true
			end)
			subs:add(function() end, { debounce = 0.3 })
			subs:fire("x")
			subs:bounce("y")
			assert.is_true(strong_called)
			-- bounce never invokes the non-debounced strong cb a second time on its own.
		end)

		it("does nothing when no debounced pool is pending", function()
			local subs = Subscriptions()
			subs:add(function() end, { debounce = 0.3 })
			assert.has_no.errors(function()
				subs:bounce("x")
			end)
			assert.equals(0, gears._created[1].again_count)
		end)

		it("is a safe no-op with no debounced subscribers at all", function()
			local subs = Subscriptions()
			subs:add(function() end)
			assert.has_no.errors(function()
				subs:bounce("x")
			end)
		end)
	end)

	describe("flush", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("calls cb immediately when nothing is pending", function()
			local subs = Subscriptions()
			local called = false
			subs:flush(function()
				called = true
			end)
			assert.is_true(called)
		end)

		it("waits for a pending debounced pool to deliver naturally before calling cb", function()
			local subs = Subscriptions()
			local received
			local flushed = false
			subs:add(function(v)
				received = v
			end, { debounce = 0.3 })
			subs:fire("x")
			subs:flush(function()
				flushed = true
			end)
			assert.is_false(flushed)
			gears._created[1]:fire()
			assert.equals("x", received)
			assert.is_true(flushed)
		end)

		it("waits for all pending pools, not just the first", function()
			local subs = Subscriptions()
			local flushed = false
			subs:add(function() end, { debounce = 0.3 })
			subs:add(function() end, { debounce = 0.5 })
			subs:fire("x")
			subs:flush(function()
				flushed = true
			end)
			assert.is_false(flushed)
			gears._created[1]:fire()
			assert.is_false(flushed)
			gears._created[2]:fire()
			assert.is_true(flushed)
		end)

		it("closes while a flush is still pending", function()
			local subs = Subscriptions()
			subs:add(function() end, { debounce = 0.3 })
			subs:fire("x")
			subs:flush(function() end)

			-- Still pending (the debounce window hasn't elapsed) -- closing is in effect.
			local count = 0
			local unsub = subs:add(function()
				count = count + 1
			end)
			subs:weak_add(function()
				count = count + 1
			end)
			subs:fire("y")
			subs:bounce("z")
			assert.equals(0, count)
			assert.is_function(unsub)
			assert.has_no.errors(unsub)

			gears._created[1]:fire()

			subs:add(function()
				count = count + 1
			end)
			subs:fire()
			assert.equals(0, count)
		end)

		it("tears itself down mmediately, when nothing was pending", function()
			local subs = Subscriptions()
			local flushed = false
			subs:flush(function()
				flushed = true
			end)
			assert.is_true(flushed)

			local count = 0
			subs:add(function()
				count = count + 1
			end)
			subs:fire("x")
			assert.equals(0, count)
		end)

		it("tears itself down once a pending delivery is resolved", function()
			local subs = Subscriptions()
			local received
			subs:add(function(v)
				received = v
			end, { debounce = 0.3 })
			subs:fire("x")
			subs:flush(function() end)
			gears._created[1]:fire()
			assert.equals("x", received)

			local count = 0
			subs:add(function()
				count = count + 1
			end)
			subs:fire("y")
			assert.equals(0, count)
		end)
	end)

	describe("set semantics", function()
		it("add with the same cb twice fires the callback once", function()
			local subs = Subscriptions()
			local count = 0
			local cb = function()
				count = count + 1
			end
			subs:add(cb)
			subs:add(cb)
			subs:fire()
			assert.equals(1, count)
		end)

		it("weak_add with the same cb twice fires the callback once", function()
			local subs = Subscriptions()
			local count = 0
			local cb = function()
				count = count + 1
			end
			subs:weak_add(cb)
			subs:weak_add(cb)
			subs:fire()
			assert.equals(1, count)
		end)

		it("either unsub from duplicate add cancels the subscription", function()
			local subs = Subscriptions()
			local count = 0
			local cb = function()
				count = count + 1
			end
			local unsub_a = subs:add(cb)
			subs:add(cb)
			subs:fire()
			assert.equals(1, count)

			unsub_a()
			subs:fire()
			assert.equals(1, count)
		end)
	end)

	describe("teardown", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("is a static dot-call, not an instance method", function()
			local subs = Subscriptions()
			assert.is_nil(subs.teardown)
			assert.is_function(Subscriptions.teardown)
		end)

		it("drops strong subscriptions so fire no longer calls them", function()
			local subs = Subscriptions()
			local count = 0
			subs:add(function()
				count = count + 1
			end)
			Subscriptions.teardown(subs)
			subs:fire()
			assert.equals(0, count)
		end)

		it("drops weak subscriptions so fire no longer calls them", function()
			local subs = Subscriptions()
			local count = 0
			local cb = function()
				count = count + 1
			end
			subs:weak_add(cb)
			Subscriptions.teardown(subs)
			subs:fire()
			assert.equals(0, count)
		end)

		it("stops pending debounced timers", function()
			local subs = Subscriptions()
			subs:add(function() end, { debounce = 0.3 })
			subs:fire("x")
			Subscriptions.teardown(subs)
			assert.is_true(gears._created[1].stopped)
		end)

		it("a debounced callback never fires after teardown", function()
			local subs = Subscriptions()
			local called = false
			subs:add(function()
				called = true
			end, { debounce = 0.3 })
			subs:fire("x")
			Subscriptions.teardown(subs)
			gears._created[1]:fire()
			assert.is_false(called)
		end)

		it("closes the pool to new subscriptions", function()
			local subs = Subscriptions()
			subs:add(function() end)
			Subscriptions.teardown(subs)
			local count = 0
			subs:add(function()
				count = count + 1
			end)
			subs:fire()
			assert.equals(0, count)
		end)

		it("calls on_closed when teardown runs", function()
			local called = false
			local subs = Subscriptions({
				on_closed = function()
					called = true
				end,
			})
			Subscriptions.teardown(subs)
			assert.is_true(called)
		end)
	end)

	describe("single_shot", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("closes itself after an immediate fire, calling on_closed", function()
			local closed = false
			local subs = Subscriptions({
				single_shot = true,
				on_closed = function()
					closed = true
				end,
			})
			local count = 0
			subs:add(function()
				count = count + 1
			end)
			subs:fire("x")
			assert.equals(1, count)
			assert.is_true(closed)

			subs:fire("y")
			assert.equals(1, count)
		end)

		it("does not close until a pending debounced delivery resolves naturally", function()
			local closed = false
			local subs = Subscriptions({
				single_shot = true,
				on_closed = function()
					closed = true
				end,
			})
			local received
			subs:add(function(v)
				received = v
			end, { debounce = 0.3 })
			subs:fire("x")
			assert.is_false(closed)
			assert.is_nil(received)

			gears._created[1]:fire()
			assert.equals("x", received)
			assert.is_true(closed)
		end)

		it("a second fire before the debounce resolves still only delivers once, with the latest value", function()
			local subs = Subscriptions({ single_shot = true })
			local received = {}
			subs:add(function(v)
				received[#received + 1] = v
			end, { debounce = 0.3 })
			subs:fire("x")
			subs:fire("y")
			gears._created[1]:fire()
			assert.same({ "y" }, received)
		end)

		it("calls on_closed exactly once, even after multiple fires before resolution", function()
			local closed_count = 0
			local subs = Subscriptions({
				single_shot = true,
				on_closed = function()
					closed_count = closed_count + 1
				end,
			})
			subs:add(function() end, { debounce = 0.3 })
			subs:fire("x")
			subs:fire("y")
			subs:fire("z")
			gears._created[1]:fire()
			assert.equals(1, closed_count)
		end)

		it("without single_shot, keeps delivering indefinitely", function()
			local subs = Subscriptions()
			local count = 0
			subs:add(function()
				count = count + 1
			end)
			subs:fire("x")
			subs:fire("y")
			assert.equals(2, count)
		end)

		it("a second fire does not re-invoke an immediate subscriber while a debounced one is still pending", function()
			local immediate_count = 0
			local debounced_received = {}
			local subs = Subscriptions({ single_shot = true })
			subs:add(function()
				immediate_count = immediate_count + 1
			end)
			subs:add(function(v)
				debounced_received[#debounced_received + 1] = v
			end, { debounce = 0.3 })
			subs:fire("x")
			assert.equals(1, immediate_count)
			subs:fire("y") -- debounced pool still pending; must refresh it, not re-fire immediate
			assert.equals(1, immediate_count)
			gears._created[1]:fire()
			assert.same({ "y" }, debounced_received)
		end)

		it("a later fire does not restart a different duration's timer that already resolved", function()
			local short_count = 0
			local long_received = {}
			local subs = Subscriptions({ single_shot = true })
			subs:add(function()
				short_count = short_count + 1
			end, { debounce = 0.1 })
			subs:add(function(v)
				long_received[#long_received + 1] = v
			end, { debounce = 0.5 })
			subs:fire("x")
			gears._created[1]:fire() -- the short duration resolves; its timer is now stopped
			assert.equals(1, short_count)
			subs:fire("y") -- the long duration is still pending; must not restart the short one
			assert.equals(1, short_count)
			gears._created[2]:fire()
			assert.same({ "y" }, long_received)
		end)
	end)
end)
