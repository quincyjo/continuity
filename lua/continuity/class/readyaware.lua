---@class ReadyAware<T> : Subscribable<T> A Subscribable which may not yet have
---data. `state` may be `nil`, and `on_ready` can be used to receive the initial
---state (or immediately if known) where `subscribe` fires only when a known
---state changes.
---@field state    T|nil
---@field on_ready fun(self, cb: fun(state: T))

---@class ReadyAwareInternal<T> : ReadyAware<T>, SubscribableInternal<T>

local class = require("continuity.class")
local Emitter = require("continuity.class.emitter")
local Subscribable = require("continuity.class.subscribable")

---@class ReadyAwareClass : CombinableClass<ReadyAwareInternal<any>>
---@field new fun<T>(inst?: { state?: T }): ReadyAwareInternal<T>
---@overload fun<T>(inst?: { state?: T }): ReadyAwareInternal<T>
local ReadyAware = class.new("ReadyAware"):extends(Subscribable)(function(super)
	return {
		init = function(inst)
			inst._ready = false
			inst._ready_cbs = {}
		end,
		methods = {
			on_ready = function(self, cb)
				if self._ready then
					cb(self.state)
				else
					self._ready_cbs[#self._ready_cbs + 1] = cb
				end
			end,
			emit = function(self, state)
				self.state = state
				if not self._ready then
					self._ready = true
					for _, cb in ipairs(self._ready_cbs) do
						cb(state)
					end
					self._ready_cbs = nil
				else
					self._subs:fire(state)
				end
			end,
			map = function(self, f)
				local mapped = super(Emitter).map(self, f)
				if self._ready then
					mapped.state = f(self.state)
					mapped._ready = true
				else
					-- TODO: Strongly holds `mapped` until ready; make weak once ReadyAware supports weak callbacks.
					self:on_ready(function(state)
						mapped:emit(f(state))
					end)
				end
				return mapped
			end,
		},
	}
end)

return ReadyAware
