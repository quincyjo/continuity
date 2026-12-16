require("spec.support.awesome_mocks")
local Monitor = require("continuity.class.monitor")

local function make()
	return Monitor({})
end

describe("Monitor", function()
	it("state is nil before first push", function()
		local m = make()
		assert.is_nil(m.state)
	end)

	it("push sets state", function()
		local m = make()
		m:emit({ value = 1 })
		assert.equals(1, m.state.value)
	end)

	it("subscribe replays current state immediately if state is set", function()
		local m = make()
		m:emit({ value = 1 })
		local received = {}
		m:subscribe(function(s)
			received[#received + 1] = s
		end)
		assert.equals(1, #received)
		assert.equals(1, received[1].value)
	end)

	it("subscribe does not fire if state is nil", function()
		local m = make()
		local fired = false
		m:subscribe(function()
			fired = true
		end)
		assert.is_false(fired)
	end)

	it("push notifies all subscribers", function()
		local m = make()
		local a, b = {}, {}
		m:subscribe(function(s)
			a[#a + 1] = s
		end)
		m:subscribe(function(s)
			b[#b + 1] = s
		end)
		m:emit({ value = 2 })
		assert.equals(1, #a)
		assert.equals(1, #b)
		assert.equals(2, a[1].value)
	end)

	it("subscribe returns an unsubscribe function that stops future notifications", function()
		local m = make()
		local received = {}
		local unsub = m:subscribe(function(s)
			received[#received + 1] = s
		end)
		unsub()
		m:emit({ value = 3 })
		assert.equals(0, #received)
	end)

	it("unsubscribe does not affect other subscribers", function()
		local m = make()
		local a, b = {}, {}
		local unsub = m:subscribe(function(s)
			a[#a + 1] = s
		end)
		m:subscribe(function(s)
			b[#b + 1] = s
		end)
		unsub()
		m:emit({ value = 4 })
		assert.equals(0, #a)
		assert.equals(1, #b)
	end)

	describe("debounce opts", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("replays current state immediately even with debounce opts", function()
			local m = make()
			m:emit({ value = 1 })
			local received = {}
			m:subscribe(function(s)
				received[#received + 1] = s
			end, { debounce = 0.05 })
			assert.equals(1, #received)
			assert.equals(1, received[1].value)
		end)

		it("debounces subsequent pushes after replay", function()
			local m = make()
			m:emit({ value = 1 })
			local received = {}
			m:subscribe(function(s)
				received[#received + 1] = s
			end, { debounce = 0.05 })
			assert.equals(1, #received)
			m:emit({ value = 2 })
			m:emit({ value = 3 })
			assert.equals(1, #received)
			gears._created[1]:fire()
			assert.equals(2, #received)
			assert.equals(3, received[2].value)
		end)
	end)

	describe("weak_subscribe", function()
		it("replays current state immediately if state is set", function()
			local m = make()
			m:emit({ value = 1 })
			local received = {}
			local cb = function(s)
				received[#received + 1] = s
			end
			m:weak_subscribe(cb)
			assert.equals(1, #received)
			assert.equals(1, received[1].value)
		end)

		it("does not fire if state is nil", function()
			local m = make()
			local fired = false
			local cb = function()
				fired = true
			end
			m:weak_subscribe(cb)
			assert.is_false(fired)
		end)

		it("fires on subsequent pushes while callback is held", function()
			local m = make()
			local received = {}
			local cb = function(s)
				received[#received + 1] = s
			end
			m:weak_subscribe(cb)
			m:emit({ value = 2 })
			assert.equals(1, #received)
		end)

		it("returns an unsubscribe function that stops callbacks", function()
			local m = make()
			local count = 0
			local cb = function()
				count = count + 1
			end
			local unsub = m:weak_subscribe(cb)
			m:emit({})
			unsub()
			m:emit({})
			assert.equals(1, count)
		end)

		it("does not fire after the callback reference is released and GC is forced", function()
			local m = make()
			local fired = false
			local cb = function()
				fired = true
			end
			m:weak_subscribe(cb)
			cb = nil -- luacheck: ignore
			collectgarbage("collect")
			m:emit({})
			assert.is_false(fired)
		end)
	end)

	describe("map", function()
		it("does not call the mapping function before the first push", function()
			local m = make()
			local calls = 0
			m:map(function(s)
				calls = calls + 1
				return s
			end)
			assert.equals(0, calls)
		end)

		it("delivers the first push to mapped subscribers exactly once", function()
			local m = make()
			local mapped = m:map(function(s)
				return s.value * 10
			end)
			local received = {}
			mapped:subscribe(function(s)
				received[#received + 1] = s
			end)
			m:emit({ value = 1 })
			assert.same({ 10 }, received)
			assert.equals(10, mapped.state)
		end)

		it("replays the mapped state to subscribers when mapped after ready", function()
			local m = make()
			m:emit({ value = 2 })
			local mapped = m:map(function(s)
				return s.value * 10
			end)
			local received
			mapped:subscribe(function(s)
				received = s
			end)
			assert.equals(20, received)
		end)
	end)
end)
