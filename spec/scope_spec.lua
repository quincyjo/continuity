require("spec.support.awesome_mocks")

local Controllable = require("continuity.class.controllable")
local Observable = require("continuity.observable")
local Removable = require("continuity.class.removable")
local Scope = require("continuity.util.scope")
local Subscribable = require("continuity.class.subscribable")
local support = require("spec.support.make_observable")
local make_item = support.make_item

-- Minimal signal source that mirrors the AwesomeWM gears.object signal API.
local function make_signal_source()
	local listeners = {}
	return {
		connect_signal = function(_, signal, cb)
			listeners[signal] = listeners[signal] or {}
			listeners[signal][cb] = true
		end,
		weak_connect_signal = function(_, signal, cb)
			listeners[signal] = listeners[signal] or {}
			listeners[signal][cb] = true
		end,
		disconnect_signal = function(_, signal, cb)
			if listeners[signal] then
				listeners[signal][cb] = nil
			end
		end,
		emit_signal = function(_, signal, ...)
			if listeners[signal] then
				for cb in pairs(listeners[signal]) do
					cb(...)
				end
			end
		end,
	}
end

local function make_subscribable()
	return Subscribable({ state = "" })
end

local function make_removable(id)
	return Removable({ id = id })
end

local function make_controllable()
	return Controllable({})
end

local function make_observable()
	return Observable()
end

describe("Scope", function()
	describe("__call", function()
		it("registers an unsub called on dispose", function()
			local scope = Scope()
			local src = make_subscribable()
			local count = 0
			scope(src:subscribe(function()
				count = count + 1
			end))
			src:emit("x")
			assert.equals(1, count)
			scope:dispose()
			src:emit("y")
			assert.equals(1, count)
		end)

		it("accepts unsubs from different source types", function()
			local scope = Scope()
			local src = make_subscribable()
			local ctrl = make_controllable()
			local count = 0
			scope(src:subscribe(function()
				count = count + 1
			end))
			scope(ctrl.actions:subscribe(function()
				count = count + 1
			end))
			src:emit("x")
			ctrl.actions:emit({})
			assert.equals(2, count)
			scope:dispose()
			src:emit("y")
			ctrl.actions:emit({})
			assert.equals(2, count)
		end)

		it("holds a weak_subscribe callback alive while scope is alive", function()
			local scope = Scope()
			local src = make_subscribable()
			local count = 0
			do
				local cb = function()
					count = count + 1
				end
				scope(src:weak_subscribe(cb))
				-- cb goes out of scope; scope → unsub → cb keeps it alive
			end
			collectgarbage("collect")
			src:emit("x")
			assert.equals(1, count)
		end)

		it("weak_subscribe callback stops firing after dispose", function()
			local scope = Scope()
			local src = make_subscribable()
			local count = 0
			scope(src:weak_subscribe(function()
				count = count + 1
			end))
			src:emit("x")
			scope:dispose()
			src:emit("y")
			assert.equals(1, count)
		end)
	end)

	describe("removal (Removable) via __call", function()
		it("callback fires while scope is alive", function()
			local scope = Scope()
			local item = make_removable("dev-1")
			local count = 0
			scope(item.removal:subscribe(function()
				count = count + 1
			end))
			Removable.teardown(item)
			assert.equals(1, count)
		end)

		it("callback stops firing after dispose", function()
			local scope = Scope()
			local item = make_removable("dev-1")
			local count = 0
			scope(item.removal:subscribe(function()
				count = count + 1
			end))
			scope:dispose()
			Removable.teardown(item)
			assert.equals(0, count)
		end)
	end)

	describe("actions (Controllable) via __call", function()
		it("callback fires while scope is alive", function()
			local scope = Scope()
			local ctrl = make_controllable()
			local received
			scope(ctrl.actions:subscribe(function(s)
				received = s
			end))
			ctrl.actions:emit({ value = 1 })
			assert.equals(1, received.value)
		end)

		it("callback stops firing after dispose", function()
			local scope = Scope()
			local ctrl = make_controllable()
			local count = 0
			scope(ctrl.actions:subscribe(function()
				count = count + 1
			end))
			ctrl.actions:emit({})
			scope:dispose()
			ctrl.actions:emit({})
			assert.equals(1, count)
		end)
	end)

	describe("Observable events via __call", function()
		it("additions fires while scope is alive", function()
			local scope = Scope()
			local obs = make_observable()
			local fired
			scope(obs.additions:subscribe(function(event)
				local item = event.value
				fired = item
			end))
			local item_a = make_item("a", 1)
			obs:add("a", item_a)
			assert.equals(item_a, fired)
		end)

		it("updates fires while scope is alive", function()
			local scope = Scope()
			local obs = make_observable()
			local item_a = make_item("a", 1)
			obs:add("a", item_a)
			local fired
			scope(obs.updates:subscribe(function(event)
				local item = event.value
				fired = item
			end))
			obs:update("a", 2)
			assert.equals(item_a, fired)
		end)

		it("removals fires while scope is alive", function()
			local scope = Scope()
			local obs = make_observable()
			local item_a = make_item("a", 1)
			obs:add("a", item_a)
			local received
			scope(obs.removals:subscribe(function(event)
				local id = event.id
				received = id
			end))
			obs:remove("a")
			assert.equals("a", received)
		end)

		it("all three stop firing after dispose", function()
			local scope = Scope()
			local obs = make_observable()
			local count = 0
			local cb = function()
				count = count + 1
			end
			scope(obs.additions:subscribe(cb))
			scope(obs.updates:subscribe(cb))
			scope(obs.removals:subscribe(cb))

			obs:add("a", make_item("a", 1))
			obs:update("a", 2)
			obs:remove("a")
			assert.equals(3, count)

			scope:dispose()
			obs:add("b", make_item("b", 1))
			obs:update("b", 2)
			obs:remove("b")
			assert.equals(3, count)
		end)
	end)

	describe("connect_signal", function()
		it("callback fires while scope is alive", function()
			local scope = Scope()
			local src = make_signal_source()
			local received
			scope:connect_signal(src, "my::event", function(v)
				received = v
			end)
			src:emit_signal("my::event", 42)
			assert.equals(42, received)
		end)

		it("callback stops firing after dispose", function()
			local scope = Scope()
			local src = make_signal_source()
			local count = 0
			scope:connect_signal(src, "my::event", function()
				count = count + 1
			end)
			src:emit_signal("my::event")
			scope:dispose()
			src:emit_signal("my::event")
			assert.equals(1, count)
		end)

		it("dispose calls disconnect_signal with the original callback", function()
			local scope = Scope()
			local src = make_signal_source()
			local count = 0
			local cb = function()
				count = count + 1
			end
			scope:connect_signal(src, "my::event", cb)
			src:emit_signal("my::event")
			scope:dispose()
			src:emit_signal("my::event")
			assert.equals(1, count)
		end)
	end)

	describe("weak_connect_signal", function()
		it("holds the callback alive while scope is alive", function()
			local scope = Scope()
			local src = make_signal_source()
			local count = 0
			do
				local cb = function()
					count = count + 1
				end
				scope:weak_connect_signal(src, "my::event", cb)
			end
			collectgarbage("collect")
			src:emit_signal("my::event")
			assert.equals(1, count)
		end)

		it("callback stops firing after dispose", function()
			local scope = Scope()
			local src = make_signal_source()
			local count = 0
			scope:weak_connect_signal(src, "my::event", function()
				count = count + 1
			end)
			src:emit_signal("my::event")
			scope:dispose()
			src:emit_signal("my::event")
			assert.equals(1, count)
		end)

		it("multiple signals on the same source are each disconnected on dispose", function()
			local scope = Scope()
			local src = make_signal_source()
			local count = 0
			scope:weak_connect_signal(src, "event::a", function()
				count = count + 1
			end)
			scope:weak_connect_signal(src, "event::b", function()
				count = count + 1
			end)
			src:emit_signal("event::a")
			src:emit_signal("event::b")
			assert.equals(2, count)
			scope:dispose()
			src:emit_signal("event::a")
			src:emit_signal("event::b")
			assert.equals(2, count)
		end)
	end)

	describe("dispose", function()
		it("releases multiple subscriptions across different source types", function()
			local scope = Scope()
			local src = make_subscribable()
			local ctrl = make_controllable()
			local count = 0
			scope(src:subscribe(function()
				count = count + 1
			end))
			scope(ctrl.actions:subscribe(function()
				count = count + 1
			end))
			src:emit("x")
			ctrl.actions:emit({})
			assert.equals(2, count)

			scope:dispose()
			src:emit("y")
			ctrl.actions:emit({})
			assert.equals(2, count)
		end)

		it("second call does not error", function()
			local scope = Scope()
			local src = make_subscribable()
			scope(src:subscribe(function() end))
			scope:dispose()
			assert.has_no.errors(function()
				scope:dispose()
			end)
		end)

		it("callbacks do not fire after second dispose", function()
			local scope = Scope()
			local src = make_subscribable()
			local count = 0
			scope(src:subscribe(function()
				count = count + 1
			end))
			scope:dispose()
			scope:dispose()
			src:emit("x")
			assert.equals(0, count)
		end)

		it("clears subscriptions added after a prior dispose", function()
			local scope = Scope()
			local src = make_subscribable()
			local count = 0
			scope(src:subscribe(function()
				count = count + 1
			end))
			scope:dispose()
			scope(src:subscribe(function()
				count = count + 1
			end))
			src:emit("x")
			assert.equals(1, count)
			scope:dispose()
			src:emit("y")
			assert.equals(1, count)
		end)
	end)

	describe("auto-dispose on GC", function()
		-- collectgarbage("collect") is synchronous in Lua 5.3 and LuaJIT.
		-- On LuaJIT the newproxy mechanism is used; may need two GC cycles for proxy cycle.
		it("callback does not fire after scope is dropped and GC is forced", function()
			local src = make_subscribable()
			local count = 0
			do
				local scope = Scope()
				scope(src:subscribe(function()
					count = count + 1
				end))
			end
			collectgarbage("collect")
			collectgarbage("collect")
			src:emit("x")
			assert.equals(0, count)
		end)
	end)

	describe("__call metamethod", function()
		it("Scope instance is callable", function()
			local scope = Scope()
			assert.is_function(getmetatable(scope).__call)
		end)
	end)

	describe("individual subscription handles", function()
		describe("__call", function()
			it("returns a callable handle", function()
				local scope = Scope()
				local src = make_subscribable()
				local handle = scope(src:subscribe(function() end))
				assert.is_function(handle)
			end)

			it("calling the handle cancels the subscription immediately", function()
				local scope = Scope()
				local src = make_subscribable()
				local count = 0
				local handle = scope(src:subscribe(function()
					count = count + 1
				end))
				src:emit("x")
				handle()
				src:emit("y")
				assert.equals(1, count)
			end)

			it("calling the handle deregisters from scope so dispose does not re-invoke unsub", function()
				local scope = Scope()
				local calls = 0
				local unsub = function()
					calls = calls + 1
				end
				local handle = scope(unsub)
				handle()
				assert.equals(1, calls)
				scope:dispose()
				assert.equals(1, calls)
			end)
		end)

		describe("register", function()
			it("returns a callable handle", function()
				local scope = Scope()
				local src = make_subscribable()
				local handle = scope:register(src:subscribe(function() end))
				assert.is_function(handle)
			end)

			it("calling the handle cancels the subscription immediately", function()
				local scope = Scope()
				local src = make_subscribable()
				local count = 0
				local handle = scope:register(src:subscribe(function()
					count = count + 1
				end))
				src:emit("x")
				handle()
				src:emit("y")
				assert.equals(1, count)
			end)

			it("calling the handle deregisters from scope so dispose does not re-invoke unsub", function()
				local scope = Scope()
				local calls = 0
				local unsub = function()
					calls = calls + 1
				end
				local handle = scope:register(unsub)
				handle()
				assert.equals(1, calls)
				scope:dispose()
				assert.equals(1, calls)
			end)
		end)

		describe("connect_signal", function()
			it("returns a callable handle", function()
				local scope = Scope()
				local src = make_signal_source()
				local handle = scope:connect_signal(src, "my::event", function() end)
				assert.is_function(handle)
			end)

			it("calling the handle disconnects the signal immediately", function()
				local scope = Scope()
				local src = make_signal_source()
				local count = 0
				local handle = scope:connect_signal(src, "my::event", function()
					count = count + 1
				end)
				src:emit_signal("my::event")
				handle()
				src:emit_signal("my::event")
				assert.equals(1, count)
			end)

			it("calling the handle deregisters from scope so dispose does not re-disconnect", function()
				local scope = Scope()
				local src = make_signal_source()
				local disconnects = 0
				local original_disconnect = src.disconnect_signal
				src.disconnect_signal = function(self, signal, cb)
					disconnects = disconnects + 1
					original_disconnect(self, signal, cb)
				end
				local handle = scope:connect_signal(src, "my::event", function() end)
				handle()
				assert.equals(1, disconnects)
				scope:dispose()
				assert.equals(1, disconnects)
			end)
		end)
	end)
end)
