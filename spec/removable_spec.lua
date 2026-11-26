require("spec.support.awesome_mocks")

local Removable = require("continuity.class.removable")

describe("Removable", function()
	describe("removal", function()
		it("is an Emitter that fires with the instance's id at teardown", function()
			local inst = Removable({ id = "dev-1" })
			local received
			inst.removal:subscribe(function(id)
				received = id
			end)
			Removable.teardown(inst)
			assert.equals("dev-1", received)
		end)

		it("does not error when the instance has no id", function()
			local inst = Removable({})
			assert.has_no.errors(function()
				Removable.teardown(inst)
			end)
		end)

		it("leaves no subscribers after teardown", function()
			local inst = Removable({ id = "dev-1" })
			local count = 0
			inst.removal:subscribe(function()
				count = count + 1
			end)
			Removable.teardown(inst)
			inst.removal:emit("dev-1")
			assert.equals(1, count)
		end)

		it(
			"fires a debounced subscriber exactly once, via its own window, with teardown deferred until then",
			function()
				local gears = require("gears")
				gears._created = {}
				local inst = Removable({ id = "dev-1" })
				local received
				inst.removal:subscribe(function(id)
					received = id
				end, { debounce = 0.05 })
				Removable.teardown(inst)
				assert.is_nil(received)
				gears._created[1]:fire()
				assert.equals("dev-1", received)
			end
		)
	end)

	describe("deprecated on_removed/weak_on_removed", function()
		it("on_removed delegates to removal:subscribe", function()
			local inst = Removable({ id = "dev-1" })
			local via_shim, via_removal
			inst:on_removed(function(id)
				via_shim = id
			end)
			inst.removal:subscribe(function(id)
				via_removal = id
			end)
			Removable.teardown(inst)
			assert.equals("dev-1", via_shim)
			assert.equals(via_shim, via_removal)
		end)

		it("weak_on_removed delegates to removal:weak_subscribe", function()
			local inst = Removable({ id = "dev-1" })
			local via_shim, via_removal
			local cb = function(id)
				via_shim = id
			end
			inst:weak_on_removed(cb)
			inst.removal:weak_subscribe(function(id)
				via_removal = id
			end)
			Removable.teardown(inst)
			assert.equals("dev-1", via_shim)
			assert.equals(via_shim, via_removal)
		end)
	end)
end)
