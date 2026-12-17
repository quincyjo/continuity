require("spec.support.awesome_mocks")

local DebouncedSubscriptions = require("continuity.util.subscriptions.debounced")
local gears = require("gears")

describe("DebouncedSubscriptions", function()
	local debounced
	local when_empty_calls

	before_each(function()
		gears._created = {}
		when_empty_calls = 0
		debounced = DebouncedSubscriptions(0.3, function()
			when_empty_calls = when_empty_calls + 1
		end)
	end)

	local function timer()
		return gears._created[1]
	end

	describe("subscribing during delivery", function()
		it("a callback added during a delivery first receives the next one", function()
			local late_calls = 0
			local late = {}
			local first = true
			debounced:add(function()
				if not first then
					return
				end
				first = false
				for i = 1, 50 do
					-- Capturing `i` keeps each closure distinct (Lua 5.3 may reuse a closure with identical upvalues).
					late[i] = function()
						late_calls = late_calls + 1 + 0 * i
					end
					debounced:weak_add(late[i])
				end
			end)

			debounced:fire("x")
			timer():fire()
			assert.equals(0, late_calls)

			debounced:fire("y")
			timer():fire()
			assert.equals(50, late_calls)
		end)

		it("a callback that raises during a delivery does not hold back later subscriptions", function()
			-- Keeps the pool non-empty, so unsubscribing the raising callback does not stop the timer.
			debounced:add(function() end)
			local unsub_bad = debounced:add(function()
				error("boom")
			end)
			debounced:fire("x")
			assert.has_error(function()
				timer():fire()
			end)
			unsub_bad()

			local calls = 0
			debounced:add(function()
				calls = calls + 1
			end)
			debounced:fire("y")
			timer():fire()

			assert.equals(1, calls)
		end)
	end)

	describe("add", function()
		it("returns an unsub function", function()
			local unsub = debounced:add(function() end)
			assert.is_function(unsub)
		end)

		it("fire does not call cb immediately", function()
			local called = false
			debounced:add(function()
				called = true
			end)
			debounced:fire("x")
			assert.is_false(called)
		end)

		it("fire calls timer:again", function()
			debounced:add(function() end)
			debounced:fire("x")
			assert.equals(1, timer().again_count)
		end)

		it("timer callback fires cb with the event args", function()
			local received
			debounced:add(function(v)
				received = v
			end)
			debounced:fire("hello")
			timer():fire()
			assert.equals("hello", received)
		end)

		it("timer callback fires cb with multiple event args", function()
			local received
			debounced:add(function(a, b)
				received = { a, b }
			end)
			debounced:fire(1, 2)
			timer():fire()
			assert.same({ 1, 2 }, received)
		end)

		it("cb receives args from the last fire when timer fires once", function()
			local received
			debounced:add(function(v)
				received = v
			end)
			debounced:fire("first")
			debounced:fire("last")
			timer():fire()
			assert.equals("last", received)
		end)

		it("unsub prevents cb from firing when timer fires", function()
			local called = false
			local unsub = debounced:add(function()
				called = true
			end)
			unsub()
			debounced:fire("x")
			timer():fire()
			assert.is_false(called)
		end)

		it("unsub is idempotent", function()
			local unsub = debounced:add(function() end)
			unsub()
			assert.has_no.errors(function()
				unsub()
			end)
		end)
	end)

	describe("weak_add", function()
		it("returns an unsub function", function()
			local cb = function() end
			local unsub = debounced:weak_add(cb)
			assert.is_function(unsub)
		end)

		it("timer callback fires cb while cb is strongly held", function()
			local called = false
			local cb = function()
				called = true
			end
			debounced:weak_add(cb)
			debounced:fire("x")
			timer():fire()
			assert.is_true(called)
			cb = nil -- luacheck: ignore
		end)

		it("does not fire cb after its only strong reference is GC'd", function()
			local called = false
			local cb = function()
				called = true
			end
			debounced:weak_add(cb)
			cb = nil -- luacheck: ignore
			collectgarbage("collect")
			debounced:fire("x")
			timer():fire()
			assert.is_false(called)
		end)
	end)

	describe("when_empty", function()
		it("is called when timer fires with no subscribers", function()
			debounced:fire("x")
			timer():fire()
			assert.equals(1, when_empty_calls)
		end)

		it("is not called when timer fires with a subscriber present", function()
			debounced:add(function() end)
			debounced:fire("x")
			timer():fire()
			assert.equals(0, when_empty_calls)
		end)

		it("is called immediately when the last strong subscriber unsubscribes", function()
			local unsub = debounced:add(function() end)
			unsub()
			assert.equals(1, when_empty_calls)
		end)

		it("is called immediately when the last weak subscriber unsubscribes", function()
			local cb = function() end
			local unsub = debounced:weak_add(cb)
			unsub()
			assert.equals(1, when_empty_calls)
		end)

		it("is not called while another subscriber remains", function()
			local unsub = debounced:add(function() end)
			debounced:add(function() end)
			unsub()
			assert.equals(0, when_empty_calls)
		end)

		it("is not called again by a repeated unsub", function()
			local unsub = debounced:add(function() end)
			unsub()
			unsub()
			assert.equals(1, when_empty_calls)
		end)

		it("last unsub stops a pending timer so it does not fire", function()
			local called = false
			local unsub = debounced:add(function()
				called = true
			end)
			debounced:fire("x")
			unsub()
			timer():fire()
			assert.is_false(called)
			assert.equals(1, when_empty_calls)
		end)

		it("is not called when a weak cb is still alive", function()
			local cb = function() end
			debounced:weak_add(cb)
			debounced:fire("x")
			timer():fire()
			assert.equals(0, when_empty_calls)
			cb = nil -- luacheck: ignore
		end)
	end)

	describe("bounce", function()
		it("does nothing when nothing is pending", function()
			debounced:add(function() end)
			debounced:bounce("x")
			assert.equals(0, timer().again_count)
		end)

		it("re-arms an in-flight timer with a new value", function()
			local received
			debounced:add(function(v)
				received = v
			end)
			debounced:fire("first")
			debounced:bounce("second")
			assert.equals(2, timer().again_count)
			assert.is_nil(received)
			timer():fire()
			assert.equals("second", received)
		end)

		it("does not revive a timer that has already delivered", function()
			local calls = 0
			debounced:add(function()
				calls = calls + 1
			end)
			debounced:fire("x")
			timer():fire()
			assert.equals(1, calls)
			debounced:bounce("y")
			assert.equals(1, timer().again_count)
			assert.equals(1, calls)
		end)
	end)

	describe("flush", function()
		it("calls cb immediately when nothing is pending", function()
			local called = false
			debounced:flush(function()
				called = true
			end)
			assert.is_true(called)
		end)

		it("defers cb until the timer delivers naturally, when something is pending", function()
			local received
			local flushed = false
			debounced:add(function(v)
				received = v
			end)
			debounced:fire("x")
			debounced:flush(function()
				flushed = true
			end)
			assert.is_false(flushed)
			assert.is_nil(received)
			timer():fire()
			assert.equals("x", received)
			assert.is_true(flushed)
		end)

		it(
			"calls every caller's cb, not just the most recent, when flush is called more than once while pending",
			function()
				local flushed_a, flushed_b = false, false
				debounced:add(function() end)
				debounced:fire("x")
				debounced:flush(function()
					flushed_a = true
				end)
				debounced:flush(function()
					flushed_b = true
				end)
				timer():fire()
				assert.is_true(flushed_a)
				assert.is_true(flushed_b)
			end
		)

		it("does not force delivery before the window elapses", function()
			local called = false
			debounced:add(function()
				called = true
			end)
			debounced:fire("x")
			debounced:flush(function() end)
			assert.is_false(called)
		end)
	end)

	describe("is_empty / non_empty", function()
		it("is empty with no subscribers", function()
			assert.is_true(debounced.is_empty)
			assert.is_false(debounced.non_empty)
		end)

		it("is non-empty with a strong subscriber", function()
			debounced:add(function() end)
			assert.is_false(debounced.is_empty)
			assert.is_true(debounced.non_empty)
		end)

		it("is non-empty with a live weak subscriber", function()
			local cb = function() end
			debounced:weak_add(cb)
			assert.is_false(debounced.is_empty)
			assert.is_true(debounced.non_empty)
			cb = nil -- luacheck: ignore
		end)

		it("is empty again after the last subscriber unsubscribes", function()
			local unsub = debounced:add(function() end)
			unsub()
			assert.is_true(debounced.is_empty)
			assert.is_false(debounced.non_empty)
		end)

		it("is empty once its only weak subscriber is GC'd", function()
			local cb = function() end
			debounced:weak_add(cb)
			cb = nil -- luacheck: ignore
			collectgarbage("collect")
			assert.is_true(debounced.is_empty)
			assert.is_false(debounced.non_empty)
		end)
	end)
end)
