require("spec.support.awesome_mocks")

local class = require("continuity.class")
local Emitter = require("continuity.class.emitter")

describe("Emitter", function()
	describe("subscribe", function()
		it("calls callback when emit is called", function()
			local inst = Emitter({})
			local received
			inst:subscribe(function(s)
				received = s
			end)
			inst:emit("hello")
			assert.equals("hello", received)
		end)

		it("calls multiple subscribers", function()
			local inst = Emitter({})
			local a, b
			inst:subscribe(function(s)
				a = s
			end)
			inst:subscribe(function(s)
				b = s
			end)
			inst:emit(42)
			assert.equals(42, a)
			assert.equals(42, b)
		end)

		it("returns an unsubscribe function that stops callbacks", function()
			local inst = Emitter({})
			local count = 0
			local unsub = inst:subscribe(function()
				count = count + 1
			end)
			inst:emit(1)
			unsub()
			inst:emit(2)
			assert.equals(1, count)
		end)

		it("does not replay the last emission on new subscribe", function()
			local inst = Emitter({})
			inst:emit("existing")
			local called = false
			inst:subscribe(function()
				called = true
			end)
			assert.is_false(called)
		end)
	end)

	describe("debounce opts", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("fires debounced callback once with last emitted value", function()
			local received = {}
			local inst = Emitter({})
			inst:subscribe(function(s)
				received[#received + 1] = s
			end, { debounce = 0.05 })
			inst:emit("A")
			inst:emit("B")
			inst:emit("C")
			assert.equals(0, #received)
			gears._created[1]:fire()
			assert.equals(1, #received)
			assert.equals("C", received[1])
		end)

		it("unsub stops debounced callback from firing", function()
			local count = 0
			local inst = Emitter({})
			local unsub = inst:subscribe(function()
				count = count + 1
			end, { debounce = 0.05 })
			inst:emit("A")
			unsub()
			gears._created[1]:fire()
			assert.equals(0, count)
		end)
	end)

	describe("flush", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("calls cb immediately when nothing is pending", function()
			local inst = Emitter({})
			local called = false
			inst:flush(function()
				called = true
			end)
			assert.is_true(called)
		end)

		it("works with no cb at all", function()
			local inst = Emitter({})
			assert.has_no.errors(function()
				inst:flush()
			end)
			local count = 0
			inst:subscribe(function()
				count = count + 1
			end)
			inst:emit("x")
			assert.equals(0, count)
		end)

		it("waits for a pending debounced subscriber to deliver naturally before calling cb", function()
			local inst = Emitter({})
			local received
			local flushed = false
			inst:subscribe(function(s)
				received = s
			end, { debounce = 0.05 })
			inst:emit("x")
			inst:flush(function()
				flushed = true
			end)
			assert.is_false(flushed)
			assert.is_nil(received)
			gears._created[1]:fire()
			assert.equals("x", received)
			assert.is_true(flushed)
		end)
	end)

	describe("map", function()
		it("returns a new Emitter with no state", function()
			local inst = Emitter({})
			local mapped = inst:map(function(s)
				return s
			end)
			assert.not_equals(inst, mapped)
			assert.is_function(mapped.subscribe)
			assert.is_nil(mapped.state)
		end)

		it("falls back to building an Emitter when the instance's class cannot be resolved", function()
			local inst = Emitter({})
			inst._class = nil
			local mapped = inst:map(function(s)
				return s .. "!"
			end)
			assert.equals(Emitter, class.of(mapped))
			local received
			mapped:subscribe(function(s)
				received = s
			end)
			inst:emit("hello")
			assert.equals("hello!", received)
		end)

		it("forwards mapped values to subscribers on source emit", function()
			local inst = Emitter({})
			local mapped = inst:map(function(s)
				return s .. "!"
			end)
			local received
			mapped:subscribe(function(s)
				received = s
			end)
			inst:emit("hello")
			assert.equals("hello!", received)
		end)

		it("chained maps compose correctly", function()
			local inst = Emitter({})
			local received
			inst:map(function(s)
				return s + 1
			end)
				:map(function(s)
					return s * 2
				end)
				:subscribe(function(s)
					received = s
				end)
			inst:emit(4)
			assert.equals(10, received)
		end)

		it("the relay survives GC as long as the caller retains the mapped instance", function()
			local inst = Emitter({})
			local mapped = inst:map(function(s)
				return s .. "!"
			end)
			collectgarbage("collect")
			local received
			mapped:subscribe(function(s)
				received = s
			end)
			inst:emit("hello")
			assert.equals("hello!", received)
		end)
	end)

	describe("init", function()
		it("sets _subs to empty subscriptions", function()
			local inst = {}
			Emitter.init(inst)
			local count = 0
			inst._subs:fire()
			assert.equals(0, count)
		end)
	end)

	describe("teardown", function()
		it("drops existing subscribers", function()
			local inst = Emitter({})
			local count = 0
			inst:subscribe(function()
				count = count + 1
			end)
			Emitter.teardown(inst)
			inst:emit("x")
			assert.equals(0, count)
		end)

		it("closes the pool to new subscriptions", function()
			local inst = Emitter({})
			Emitter.teardown(inst)
			local count = 0
			inst:subscribe(function()
				count = count + 1
			end)
			inst:emit("x")
			assert.equals(0, count)
		end)
	end)

	describe("weak_subscribe", function()
		it("calls the callback on emit while the callback is held", function()
			local inst = Emitter({})
			local received
			local cb = function(s)
				received = s
			end
			inst:weak_subscribe(cb)
			inst:emit("hello")
			assert.equals("hello", received)
		end)

		it("returns an unsubscribe function that stops callbacks", function()
			local inst = Emitter({})
			local count = 0
			local cb = function()
				count = count + 1
			end
			local unsub = inst:weak_subscribe(cb)
			inst:emit(1)
			unsub()
			inst:emit(2)
			assert.equals(1, count)
		end)

		it("does not fire after the callback reference is released and GC is forced", function()
			local inst = Emitter({})
			local fired = false
			local cb = function()
				fired = true
			end
			inst:weak_subscribe(cb)
			cb = nil -- luacheck: ignore
			collectgarbage("collect")
			inst:emit("x")
			assert.is_false(fired)
		end)

		it("strong and weak subscribers coexist; dropping weak does not affect strong", function()
			local inst = Emitter({})
			local strong_count = 0
			local weak_fired = false
			inst:subscribe(function()
				strong_count = strong_count + 1
			end)
			local weak_cb = function()
				weak_fired = true
			end
			inst:weak_subscribe(weak_cb)
			weak_cb = nil -- luacheck: ignore
			collectgarbage("collect")
			inst:emit("x")
			assert.equals(1, strong_count)
			assert.is_false(weak_fired)
		end)
	end)
end)
