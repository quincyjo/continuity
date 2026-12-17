require("spec.support.awesome_mocks")

local Removable = require("continuity.class.removable")

describe("Removable", function()
	describe("removal", function()
		it("is an Emitter that fires once, with no argument, at teardown", function()
			local inst = Removable({ id = "dev-1" })
			local calls, nargs = 0, nil
			inst.removal:subscribe(function(...)
				calls = calls + 1
				nargs = select("#", ...)
			end)
			Removable.teardown(inst)
			assert.equals(1, calls)
			assert.equals(0, nargs)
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
			inst.removal:emit()
			assert.equals(1, count)
		end)

		it(
			"fires a debounced subscriber exactly once, via its own window, with teardown deferred until then",
			function()
				local gears = require("gears")
				gears._created = {}
				local inst = Removable({ id = "dev-1" })
				local calls = 0
				inst.removal:subscribe(function()
					calls = calls + 1
				end, { debounce = 0.05 })
				Removable.teardown(inst)
				assert.equals(0, calls)
				gears._created[1]:fire()
				assert.equals(1, calls)
			end
		)
	end)

	describe("deprecated on_removed/weak_on_removed", function()
		it("on_removed calls cb with the instance's id, alongside a removal subscriber", function()
			local inst = Removable({ id = "dev-1" })
			local via_shim
			local via_removal_calls = 0
			inst:on_removed(function(id)
				via_shim = id
			end)
			inst.removal:subscribe(function()
				via_removal_calls = via_removal_calls + 1
			end)
			Removable.teardown(inst)
			assert.equals("dev-1", via_shim)
			assert.equals(1, via_removal_calls)
		end)

		it("on_removed returns a working unsubscribe", function()
			local inst = Removable({ id = "dev-1" })
			local calls = 0
			local unsub = inst:on_removed(function()
				calls = calls + 1
			end)
			unsub()
			Removable.teardown(inst)
			assert.equals(0, calls)
		end)

		it("weak_on_removed calls a held cb with the instance's id, even after a collection", function()
			local inst = Removable({ id = "dev-1" })
			local via_shim
			local cb = function(id)
				via_shim = id
			end
			inst:weak_on_removed(cb)
			collectgarbage()
			collectgarbage()
			Removable.teardown(inst)
			assert.equals("dev-1", via_shim)
		end)

		it("weak_on_removed does not keep an unreferenced cb alive", function()
			local inst = Removable({ id = "dev-1" })
			local probe = setmetatable({}, { __mode = "v" })
			do
				local cb = function() end
				probe[1] = cb
				inst:weak_on_removed(cb)
			end
			collectgarbage()
			collectgarbage()
			assert.is_nil(probe[1])
		end)

		it("weak_on_removed returns a working unsubscribe", function()
			local inst = Removable({ id = "dev-1" })
			local calls = 0
			local cb = function()
				calls = calls + 1
			end
			local unsub = inst:weak_on_removed(cb)
			unsub()
			Removable.teardown(inst)
			assert.equals(0, calls)
		end)
	end)
end)
