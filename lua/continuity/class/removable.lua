---@class Removable       Represents transient resource which may be removed in the future.
---@field id              string
---@field removal         Emitter<string> Fires exactly once, with `id`, as part of teardown.
---@field on_removed      fun(self, cb: fun(id: string)): fun() Deprecated; use `self.removal:subscribe`.
---@field weak_on_removed fun(self, cb: fun(id: string)): fun() Deprecated; use `self.removal:weak_subscribe`.

local class = require("continuity.class")
local Emitter = require("continuity.class.emitter")

---@class RemovableClass : CombinableClass<Removable>
---@field new fun(inst?: table): Removable
---@overload fun(inst?: table): Removable
local Removable = class.new("Removable")({
	init = function(inst)
		inst.removal = Emitter()
	end,
	teardown = function(inst)
		inst.removal:emit(inst.id)
		inst.removal:flush()
	end,
	methods = {
		on_removed = function(self, cb)
			return self.removal:subscribe(cb)
		end,
		weak_on_removed = function(self, cb)
			return self.removal:weak_subscribe(cb)
		end,
	},
})

return Removable
