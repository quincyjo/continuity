require("spec.support.awesome_mocks")

local Controllable = require("continuity.class.controllable")

local function make()
	return Controllable({})
end

describe("Controllable", function()
	describe("actions", function()
		it("is an Emitter that fires on emit", function()
			local m = make()
			local received
			m.actions:subscribe(function(s)
				received = s
			end)
			m.actions:emit({ value = 1 })
			assert.equals(1, received.value)
		end)

		it("teardown drops existing subscribers", function()
			local m = make()
			local count = 0
			m.actions:subscribe(function()
				count = count + 1
			end)
			Controllable.teardown(m)
			m.actions:emit({})
			assert.equals(0, count)
		end)

		it("teardown closes the subscriptions pool", function()
			local m = make()
			Controllable.teardown(m)
			local count = 0
			m.actions:subscribe(function()
				count = count + 1
			end)
			m.actions:emit({})
			assert.equals(0, count)
		end)
	end)

	describe("deprecated on_control/weak_on_control/control_event", function()
		it("on_control delegates to actions:subscribe", function()
			-- Subscribe via both the deprecated shim and the new attribute, then emit once:
			-- both firing with the same value proves they're the same underlying stream, not
			-- just that the shim independently still works.
			local m = make()
			local via_shim, via_actions
			m:on_control(function(s)
				via_shim = s
			end)
			m.actions:subscribe(function(s)
				via_actions = s
			end)
			m.actions:emit({ value = 2 })
			assert.equals(2, via_shim.value)
			assert.equals(via_shim, via_actions)
		end)

		it("weak_on_control delegates to actions:weak_subscribe", function()
			local m = make()
			local via_shim, via_actions
			local cb = function(s)
				via_shim = s
			end
			m:weak_on_control(cb)
			m.actions:subscribe(function(s)
				via_actions = s
			end)
			m.actions:emit({ value = 3 })
			assert.equals(3, via_shim.value)
			assert.equals(via_shim, via_actions)
		end)

		it("control_event delegates to actions:emit", function()
			local m = make()
			local received = {}
			m.actions:subscribe(function(s)
				received[#received + 1] = s
			end)
			m:control_event({ value = 4 })
			assert.equals(1, #received)
			assert.equals(4, received[1].value)
		end)
	end)
end)
