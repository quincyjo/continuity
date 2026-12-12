---@class KeyedEmitterOpts
---@field single_shot? boolean When true, guarantees at most once delivery per key. That key can only
---emit again once it has been cleared.

---@class KeyedEvent<K, V> A single keyed emitter event: identity and payload travel together as one value.
---@field id    K
---@field value V

---@class KeyedEmitter<K, V> : Emitter<KeyedEvent<K, V>> An Emitter which exposes keyed events, each with their own debounce windows.

---@class KeyedEmitterInternal<K, V> : KeyedEmitter<K, V>, EmitterInternal<KeyedEvent<K, V>>
---@field clear fun(self, id: K) Cancels any pending (not-yet-delivered) state for `id` and removes it,
---leaving the `id` available to be claimed again. Safe no-op if `id` has no pool.

local class = require("continuity.class")
local Emitter = require("continuity.class.emitter")
local Subscriptions = require("continuity.util.subscriptions")
local Scope = require("continuity.util.scope")

---@class KeyedEmitterClass : CombinableClass<KeyedEmitterInternal<any, any>>
---@field new fun<K, V>(inst?: KeyedEmitterOpts): KeyedEmitterInternal<K, V>
---@overload fun<K, V>(inst?: KeyedEmitterOpts): KeyedEmitterInternal<K, V>
local KeyedEmitter = class.new("KeyedEmitter"):extends(Emitter)({
	init = function(inst)
		inst._pools = {}
		inst._strong_subs = {}
		inst._weak_subs = setmetatable({}, { __mode = "k" })
		-- cb -> Scope, bundling the cb's subscription to every pool.
		inst._pool_unsubs = setmetatable({}, { __mode = "k" })
	end,
	teardown = function(inst)
		for _, pool in pairs(inst._pools) do
			if pool then
				Subscriptions.teardown(pool)
			end
		end
		inst._pools = {}
		inst._strong_subs = {}
		inst._weak_subs = setmetatable({}, { __mode = "k" })
		inst._pool_unsubs = setmetatable({}, { __mode = "k" })
	end,
	methods = {
		-- A key's pool is one of three states: nil (never seen), false (single_shot delivered,
		-- not yet cleared -- tombstoned so a stray emit can't resurrect it), or a live pool.
		_pool_for = function(self, id)
			local pool = self._pools[id]
			if pool == false then
				return false
			end
			if pool then
				return pool
			end
			pool = Subscriptions({
				single_shot = self.single_shot,
				on_closed = function()
					self._pools[id] = false
				end,
			})
			for cb, sub in pairs(self._strong_subs) do
				self:_track_pool_unsub(cb, id, pool:add(cb, sub.opts))
			end
			for cb, sub in pairs(self._weak_subs) do
				self:_track_pool_unsub(cb, id, pool:weak_add(cb, sub.opts))
			end
			self._pools[id] = pool
			return pool
		end,
		_track_pool_unsub = function(self, cb, _id, unsub)
			local scope = self._pool_unsubs[cb]
			if not scope then
				scope = Scope()
				self._pool_unsubs[cb] = scope
			end
			scope:register(unsub)
		end,
		_untrack_pool_unsubs = function(self, cb)
			local scope = self._pool_unsubs[cb]
			if not scope then
				return
			end
			self._pool_unsubs[cb] = nil
			scope:dispose()
		end,
		subscribe = function(self, cb, opts)
			self._strong_subs[cb] = { opts = opts }
			for id, pool in pairs(self._pools) do
				if pool then
					self:_track_pool_unsub(cb, id, pool:add(cb, opts))
				end
			end
			return function()
				self._strong_subs[cb] = nil
				self:_untrack_pool_unsubs(cb)
			end
		end,
		weak_subscribe = function(self, cb, opts)
			self._weak_subs[cb] = { opts = opts }
			for id, pool in pairs(self._pools) do
				if pool then
					self:_track_pool_unsub(cb, id, pool:weak_add(cb, opts))
				end
			end
			return function()
				self._weak_subs[cb] = nil
				self:_untrack_pool_unsubs(cb)
			end
		end,
		emit = function(self, event)
			local pool = self:_pool_for(event.id)
			if pool then
				pool:fire(event)
			end
		end,
		clear = function(self, id)
			local pool = self._pools[id]
			if pool then
				pool:cancel()
			end
			self._pools[id] = nil
		end,
	},
})
return KeyedEmitter
