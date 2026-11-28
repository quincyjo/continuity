require("spec.support.awesome_mocks")

local KeyedEmitter = require("continuity.class.keyed_emitter")

describe("KeyedEmitter", function()
	describe("emit", function()
		it("delivers (id, thing) to a subscriber", function()
			local inst = KeyedEmitter({})
			local id, thing
			inst:subscribe(function(i, t)
				id, thing = i, t
			end)
			inst:emit("a", { level = 1 })
			assert.equals("a", id)
			assert.same({ level = 1 }, thing)
		end)

		it("delivers to multiple subscribers", function()
			local inst = KeyedEmitter({})
			local a, b
			inst:subscribe(function(id, thing)
				a = { id, thing }
			end)
			inst:subscribe(function(id, thing)
				b = { id, thing }
			end)
			inst:emit("x", "payload")
			assert.same({ "x", "payload" }, a)
			assert.same({ "x", "payload" }, b)
		end)

		it("a subscriber registered after emit does not see the past event", function()
			local inst = KeyedEmitter({})
			inst:emit("a", "first")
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
			inst:subscribe(function(id, thing)
				received[#received + 1] = { id, thing }
			end, { debounce = 0.3 })
			inst:emit("a", "a1")
			inst:emit("b", "b1")
			assert.equals(0, #received)
			gears._created[1]:fire()
			assert.equals(1, #received)
			assert.same({ "a", "a1" }, received[1])
			gears._created[2]:fire()
			assert.equals(2, #received)
			assert.same({ "b", "b1" }, received[2])
		end)

		it("a second emit for the same key before resolution refreshes the pending value", function()
			local received
			local inst = KeyedEmitter({})
			inst:subscribe(function(id, thing)
				received = { id, thing }
			end, { debounce = 0.3 })
			inst:emit("a", "first")
			inst:emit("a", "second")
			gears._created[1]:fire()
			assert.same({ "a", "second" }, received)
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
			inst:emit("a", "x")
			inst:emit("a", "y")
			assert.equals(1, count)
		end)

		it("without single_shot, a key keeps delivering indefinitely", function()
			local count = 0
			local inst = KeyedEmitter({})
			inst:subscribe(function()
				count = count + 1
			end)
			inst:emit("a", "x")
			inst:emit("a", "y")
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
			inst:emit("a", "x")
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
			inst:subscribe(function(_, thing)
				received = thing
			end, { debounce = 0.3 })
			inst:emit("a", "a-value")
			inst:emit("b", "b-value")
			inst:clear("a")
			gears._created[2]:fire()
			assert.equals("b-value", received)
		end)

		it("after clear, a later emit for the same key builds a fresh pool", function()
			local received = {}
			---@type KeyedEmitterInternal<string, string>
			local inst = KeyedEmitter({})
			inst:subscribe(function(_, thing)
				received[#received + 1] = thing
			end, { debounce = 0.3 })
			inst:emit("a", "x")
			inst:clear("a")
			inst:emit("a", "y")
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
			inst:emit("a", "x")
			assert.is_false(fired)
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
			inst:emit("a", "x")
			KeyedEmitter.teardown(inst)
			gears._created[1]:fire()
			assert.is_false(called)
			assert.has_no.errors(function()
				inst:emit("a", "y")
			end)
		end)
	end)
end)
