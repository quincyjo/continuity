require("spec.support.awesome_mocks")

local KeyedEmitter = require("continuity.class.keyed_emitter")

describe("KeyedEmitter", function()
	describe("emit", function()
		it("delivers a KeyedEvent to a subscriber", function()
			local inst = KeyedEmitter({})
			local received
			inst:subscribe(function(event)
				received = event
			end)
			inst:emit({ id = "a", value = { level = 1 } })
			assert.same({ id = "a", value = { level = 1 } }, received)
		end)

		it("delivers to multiple subscribers", function()
			local inst = KeyedEmitter({})
			local a, b
			inst:subscribe(function(event)
				a = event
			end)
			inst:subscribe(function(event)
				b = event
			end)
			inst:emit({ id = "x", value = "payload" })
			assert.same({ id = "x", value = "payload" }, a)
			assert.same({ id = "x", value = "payload" }, b)
		end)

		it("a subscriber registered after emit does not see the past event", function()
			local inst = KeyedEmitter({})
			inst:emit({ id = "a", value = "first" })
			local called = false
			inst:subscribe(function()
				called = true
			end)
			assert.is_false(called)
		end)
	end)

	describe("independent per-key debounce", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("two keys' debounce windows don't interfere", function()
			local received = {}
			local inst = KeyedEmitter({})
			inst:subscribe(function(event)
				received[#received + 1] = event
			end, { debounce = 0.3 })
			inst:emit({ id = "a", value = "a1" })
			inst:emit({ id = "b", value = "b1" })
			assert.equals(0, #received)
			gears._created[1]:fire()
			assert.equals(1, #received)
			assert.same({ id = "a", value = "a1" }, received[1])
			gears._created[2]:fire()
			assert.equals(2, #received)
			assert.same({ id = "b", value = "b1" }, received[2])
		end)

		it("a second emit for the same key before resolution refreshes the pending value", function()
			local received
			local inst = KeyedEmitter({})
			inst:subscribe(function(event)
				received = event
			end, { debounce = 0.3 })
			inst:emit({ id = "a", value = "first" })
			inst:emit({ id = "a", value = "second" })
			gears._created[1]:fire()
			assert.same({ id = "a", value = "second" }, received)
		end)
	end)

	describe("single_shot", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("a key's pool delivers at most once", function()
			local count = 0
			local inst = KeyedEmitter({ single_shot = true })
			inst:subscribe(function()
				count = count + 1
			end)
			inst:emit({ id = "a", value = "x" })
			inst:emit({ id = "a", value = "y" })
			assert.equals(1, count)
		end)

		it("without single_shot, a key keeps delivering indefinitely", function()
			local count = 0
			local inst = KeyedEmitter({})
			inst:subscribe(function()
				count = count + 1
			end)
			inst:emit({ id = "a", value = "x" })
			inst:emit({ id = "a", value = "y" })
			assert.equals(2, count)
		end)
	end)

	describe("clear", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("cancels a pending debounced delivery for that key", function()
			local called = false
			local inst = KeyedEmitter({})
			inst:subscribe(function()
				called = true
			end, { debounce = 0.3 })
			inst:emit({ id = "a", value = "x" })
			inst:clear("a")
			gears._created[1]:fire()
			assert.is_false(called)
		end)

		it("is a safe no-op for a key with no pool", function()
			local inst = KeyedEmitter({})
			assert.has_no.errors(function()
				inst:clear("never-seen")
			end)
		end)

		it("does not affect a different key's pending delivery", function()
			local received
			local inst = KeyedEmitter({})
			inst:subscribe(function(event)
				received = event.value
			end, { debounce = 0.3 })
			inst:emit({ id = "a", value = "a-value" })
			inst:emit({ id = "b", value = "b-value" })
			inst:clear("a")
			gears._created[2]:fire()
			assert.equals("b-value", received)
		end)

		it("after clear, a later emit for the same key builds a fresh pool", function()
			local received = {}
			---@type KeyedEmitterInternal<string, string>
			local inst = KeyedEmitter({})
			inst:subscribe(function(event)
				received[#received + 1] = event.value
			end, { debounce = 0.3 })
			inst:emit({ id = "a", value = "x" })
			inst:clear("a")
			inst:emit({ id = "a", value = "y" })
			gears._created[2]:fire()
			assert.same({ "y" }, received)
		end)
	end)

	describe("weak_subscribe", function()
		it("does not fire after the callback is released and GC runs", function()
			local inst = KeyedEmitter({})
			local fired = false
			local cb = function()
				fired = true
			end
			inst:weak_subscribe(cb)
			cb = nil -- luacheck: ignore
			collectgarbage("collect")
			inst:emit({ id = "a", value = "x" })
			assert.is_false(fired)
		end)
	end)

	describe("map", function()
		it("transforms both the id and the value", function()
			local inst = KeyedEmitter({})
			local mapped = inst:map(function(event)
				return { id = "prefix:" .. event.id, value = event.value * 2 }
			end)
			local received
			mapped:subscribe(function(event)
				received = event
			end)
			inst:emit({ id = "a", value = 5 })
			assert.same({ id = "prefix:a", value = 10 }, received)
		end)

		it("preserves independent per-key single_shot delivery through the mapped instance", function()
			local inst = KeyedEmitter({ single_shot = true })
			local mapped = inst:map(function(event)
				return event
			end)
			local received = {}
			mapped:subscribe(function(event)
				received[#received + 1] = event
			end)
			inst:emit({ id = "a", value = 1 })
			inst:emit({ id = "a", value = 2 })
			inst:emit({ id = "b", value = 3 })
			assert.same({ { id = "a", value = 1 }, { id = "b", value = 3 } }, received)
		end)
	end)

	describe("teardown", function()
		local gears

		before_each(function()
			gears = require("gears")
			gears._created = {}
		end)

		it("drops all per-key pools so a pending delivery never fires", function()
			local called = false
			local inst = KeyedEmitter({})
			inst:subscribe(function()
				called = true
			end, { debounce = 0.3 })
			inst:emit({ id = "a", value = "x" })
			KeyedEmitter.teardown(inst)
			gears._created[1]:fire()
			assert.is_false(called)
			assert.has_no.errors(function()
				inst:emit({ id = "a", value = "y" })
			end)
		end)
	end)
end)
