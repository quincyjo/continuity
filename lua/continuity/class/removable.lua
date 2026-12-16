---@class Removable       Represents transient resource which may be removed in the future.
---@field id              string Read only by the deprecated `on_removed`/`weak_on_removed` shims.
---@field removal         Emitter<nil> Fires exactly once, with no argument, as part of teardown.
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
		-- Weak shim cb -> the wrapper subscribed on its behalf. Ties the wrapper's lifetime to cb's,
		-- as weak_subscribe ties a subscription to its own cb. Weak-keyed so cb can still be
		-- collected; the wrapper reaches cb through a weak reference rather than capturing it,
		-- since LuaJIT has no ephemeron tables.
		inst._weak_removed_shims = setmetatable({}, { __mode = "k" })
	end,
	teardown = function(inst)
		inst.removal:emit()
		inst.removal:flush()
	end,
	methods = {
		on_removed = function(self, cb)
			return self.removal:subscribe(function()
				cb(self.id)
			end)
		end,
		weak_on_removed = function(self, cb)
			local wrapper = self._weak_removed_shims[cb]
			if not wrapper then
				local ref = setmetatable({ cb }, { __mode = "v" })
				wrapper = function()
					local held = ref[1]
					if held then
						held(self.id)
					end
				end
				self._weak_removed_shims[cb] = wrapper
			end
			return self.removal:weak_subscribe(wrapper)
		end,
	},
})

return Removable
