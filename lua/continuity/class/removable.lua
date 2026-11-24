---@class Removable
---@field id      string
---@field removal Emitter<string> Fires exactly once, with `id`, as part of teardown. KNOWN GAP: a subscriber
---registered with `{ debounce = N }` will never fire — teardown cancels the pending debounced pool rather than
---flushing it, so the one guaranteed event is lost. No `Subscriptions:flush()` primitive exists at this point.
---@field on_removed      fun(self, cb: fun(id: string)): fun() Deprecated; use `self.removal:subscribe`.
---@field weak_on_removed fun(self, cb: fun(id: string)): fun() Deprecated; use `self.removal:weak_subscribe`.

local class = require("continuity.class")
local Emitter = require("continuity.class.emitter")

---@type CombinableClass<Removable>
local Removable
Removable = class.new("Removable")({
	init = function(inst)
		inst.removal = Emitter()
	end,
	teardown = function(inst)
		inst.removal:emit(inst.id)
		class.of(inst.removal).teardown(inst.removal)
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
