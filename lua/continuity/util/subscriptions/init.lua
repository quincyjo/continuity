---@class SubscriptionOpts
---@field debounce? number  seconds; nil or absent -> immediate (no debounce)

---@class SubscriptionsOpts
---@field single_shot? boolean When true, the instance closes itself after completing its first even. A second
---`fire` before any pending delivery resolves still only delivers once, but will update the value and bounce
---any pending debounced subscribers.
---@field on_closed? fun() Called once, when the instance closes via `teardown`, `flush` resolving, or
---completing a single shot delivery.

---@class Subscriptions<T> A collection of subscriptions to an event.
---@field add       fun(self, cb: T, opts?: SubscriptionOpts): fun() Registers a callback.
---@field weak_add  fun(self, cb: T, opts?: SubscriptionOpts): fun() Registers callback weakly.
---@field debounced fun(self, debounce: number): DebouncedSubscriptions<T>
---@field fire      fun(self, ...) Fire an event, notifying all callbacks.
---@field bounce    fun(self, ...) Deliver a new value to every *already in-flight* debounced pool.
---@field flush     fun(self, cb?: fun()) Close this instance (further `add`/`weak_add`/`fire`/`bounce` become
---no-ops) and wait for every currently in-flight debounced pool to resolve naturally. Once resolved
---(immediately, if nothing was pending), tears itself down then calls `cb` if one was given.
---@field cancel    fun(self) Cancel all debounced events.
---@field is_empty  boolean Getter for if there are no subscriptions.
---@field non_empty boolean Getter for if there are any subscriptions.

local class = require("continuity.class")

---@class SubscriptionsClass : CombinableClass<Subscriptions<any>>
---@field debounced DebouncedSubscriptionsClass
---@field new fun<T>(opts?: SubscriptionsOpts): Subscriptions<T>
---@overload fun<T>(opts?: SubscriptionsOpts): Subscriptions<T>
local Subscriptions

Subscriptions = class.new("Subscriptions")({
	init = function(inst)
		inst._debounced = {}
		inst._strong = {}
		inst._weak = setmetatable({}, { __mode = "k" })
		inst._closing = false
		inst._flush_cbs = {}
	end,
	teardown = function(inst)
		for _, debounced in pairs(inst._debounced) do
			debounced:cancel()
		end
		inst._debounced = {}
		inst._strong = {}
		inst._weak = setmetatable({}, { __mode = "k" })
		inst._closing = true
		if inst.on_closed then
			inst.on_closed()
		end
	end,
	methods = {
		debounced = function(self, debounce)
			if self._debounced[debounce] then
				return self._debounced[debounce]
			end
			local debounced = Subscriptions.debounced(debounce, function()
				self._debounced[debounce] = nil
			end)
			self._debounced[debounce] = debounced
			return debounced
		end,
		add = function(self, cb, opts)
			if self._closing then
				return function() end
			end
			if not opts or not opts.debounce then
				self._strong[cb] = true
				return function()
					self._strong[cb] = nil
				end
			else
				return self:debounced(opts.debounce):add(cb)
			end
		end,
		weak_add = function(self, cb, opts)
			if self._closing then
				return function() end
			end
			if not opts or not opts.debounce then
				self._weak[cb] = true
				return function()
					self._weak[cb] = nil
				end
			else
				return self:debounced(opts.debounce):weak_add(cb)
			end
		end,
		fire = function(self, ...)
			if self._closing then
				if not self.single_shot then
					return
				end
				for _, debounced in pairs(self._debounced) do
					debounced:bounce(...)
				end
				return
			end
			-- Dispatch over a snapshot: a callback may subscribe or unsubscribe others, and adding to a table during a
			-- `pairs` traversal is undefined. A callback added during this fire first receives the next one; one
			-- removed during it is skipped.
			local strong, weak, pools = {}, {}, {}
			for cb in pairs(self._strong) do
				strong[#strong + 1] = cb
			end
			for cb in pairs(self._weak) do
				weak[#weak + 1] = cb
			end
			for debounce, debounced in pairs(self._debounced) do
				pools[#pools + 1] = { debounce, debounced }
			end
			for _, cb in ipairs(strong) do
				if self._strong[cb] then
					cb(...)
				end
			end
			for _, cb in ipairs(weak) do
				if self._weak[cb] then
					cb(...)
				end
			end
			for _, pool in ipairs(pools) do
				if self._debounced[pool[1]] == pool[2] then
					pool[2]:fire(...)
				end
			end
			if self.single_shot then
				self:flush()
			end
		end,
		bounce = function(self, ...)
			if self._closing then
				return
			end
			for _, debounced in pairs(self._debounced) do
				debounced:bounce(...)
			end
		end,
		flush = function(self, cb)
			if cb then
				self._flush_cbs[#self._flush_cbs + 1] = cb
			end
			if self._closing then
				-- Already waiting (either from an earlier flush() call, or because single_shot's
				-- fire already started the wait) -- our cb is queued above; nothing else to do.
				return
			end
			self._closing = true
			local remaining = 1 -- held until the loop below finishes, so a synchronous
			-- resolution mid-loop can't tear down before every pool has been asked to flush
			local function done()
				remaining = remaining - 1
				if remaining == 0 then
					Subscriptions.teardown(self)
					local cbs = self._flush_cbs
					self._flush_cbs = {}
					for _, flush_cb in ipairs(cbs) do
						flush_cb()
					end
				end
			end
			for _, debounced in pairs(self._debounced) do
				remaining = remaining + 1
				debounced:flush(done)
			end
			done()
		end,
		cancel = function(self)
			for _, debounced in pairs(self._debounced) do
				debounced:cancel()
			end
		end,
	},
	getters = {
		is_empty = function(self)
			if next(self._strong) or next(self._weak) then
				return false
			end
			for _, debounced in pairs(self._debounced) do
				if debounced.non_empty then
					return false
				end
			end
			return true
		end,
		non_empty = function(self)
			return not self.is_empty
		end,
	},
})

-- Static, not an instance method/getter.
-- The type checker can't express "a CombinableClass with one extra static field" cleanly.
---@diagnostic disable-next-line: assign-type-mismatch, inject-field
Subscriptions.debounced = require("continuity.util.subscriptions.debounced")

---@cast Subscriptions SubscriptionsClass
return Subscriptions
