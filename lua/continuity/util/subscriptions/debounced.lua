---@class DebouncedSubscriptions<T> A pool of debounced subscriptions.
---@field add      fun(self, cb: T): fun() Registers a callback.
---@field weak_add fun(self, cb: T): fun() Registers callback weakly.
---@field fire     fun(self, ...)          Fire a debounced event.
---@field bounce   fun(self, ...) Re-arm an *already in-flight* pending event with a new value; a no-op if
---nothing is currently pending (never starts a timer that isn't already running).
---@field flush    fun(self, cb: fun()) Wait for a pending event to resolve naturally (its own window elapsing),
---then calls `cb`; calls `cb` immediately if nothing is pending.
---@field cancel   fun(self) Cancel all debounced events.
---@field is_empty  boolean Getter for if there are no subscriptions.
---@field non_empty boolean Getter for if there are any subscriptions.
---@field pending   boolean Getter for whether a delivery is currently scheduled (timer in-flight).

---@diagnostic disable: deprecated
local unpack = unpack or table.unpack

local gears = require("gears")

---@class DebouncedSubscriptionsClass
---@overload fun<T>(debounce: number, when_empty?: fun()): DebouncedSubscriptions<T>
local DebouncedSubscriptions = {}

local methods = {}
local getters = {}

function getters.is_empty(self)
	return not next(self._strong) and not next(self._weak)
end

function getters.non_empty(self)
	return not not (next(self._strong) or next(self._weak))
end

function getters.pending(self)
	return self._timer.started
end

--- Eagerly clear the pool once its last subscriber unsubscribes: there is
--- no one left to receive a pending event, so stop the timer and notify.
local function clear_if_empty(self)
	if getters.is_empty(self) then
		self._timer:stop()
		if self._when_empty then
			self._when_empty()
		end
	end
end

function methods.add(self, cb)
	self._strong[cb] = true
	return function()
		if self._strong[cb] then
			self._strong[cb] = nil
			clear_if_empty(self)
		end
	end
end

function methods.weak_add(self, cb)
	self._weak[cb] = true
	return function()
		if self._weak[cb] then
			self._weak[cb] = nil
			clear_if_empty(self)
		end
	end
end

function methods.fire(self, ...)
	self._event = { ... }
	self._timer:again()
end

--- Re-arm an already in-flight pending event with a new value. Never starts a
--- timer that isn't already running — a pool with nothing pending (never
--- fired, or already delivered) is left alone.
function methods.bounce(self, ...)
	if not self._timer.started then
		return
	end
	self._event = { ... }
	self._timer:again()
end

--- Wait for a pending event to resolve on its own (the subscriber's actual
--- debounce window elapsing), then call `cb`. Does not force delivery. Calls
--- `cb` immediately if nothing is currently pending. Safe to call more than
--- once while a delivery is pending — every caller's `cb` is kept and called.
function methods.flush(self, cb)
	if self._timer.started then
		self._flush_cbs[#self._flush_cbs + 1] = cb
	else
		cb()
	end
end

function methods.cancel(self)
	self._timer:stop()
end

DebouncedSubscriptions.MT = {
	__index = function(self, k)
		---@type function?
		local method = methods[k]
		if method then
			return method
		end
		local getter = getters[k]
		if getter then
			return getter(self)
		end
	end,
}

---@generic T
---@param debounce number
---@param when_empty? fun()
---@return DebouncedSubscriptions<T>
function DebouncedSubscriptions.new(debounce, when_empty)
	local debounced = setmetatable({
		_event = {},
		_strong = {},
		_weak = setmetatable({}, { __mode = "k" }),
		_when_empty = when_empty,
		_flush_cbs = {},
	}, DebouncedSubscriptions.MT)
	debounced._timer = gears.timer.new({
		timeout = debounce,
		single_shot = true,
		callback = function()
			-- Fallback for weak subscribers GC'd without unsubscribing.
			if debounced.is_empty then
				if when_empty then
					when_empty()
				end
			else
				-- Dispatch over a snapshot, as `Subscriptions.fire` does.
				local strong, weak = {}, {}
				for cb in pairs(debounced._strong) do
					strong[#strong + 1] = cb
				end
				for cb in pairs(debounced._weak) do
					weak[#weak + 1] = cb
				end
				for _, cb in ipairs(strong) do
					if debounced._strong[cb] then
						cb(unpack(debounced._event))
					end
				end
				for _, cb in ipairs(weak) do
					if debounced._weak[cb] then
						cb(unpack(debounced._event))
					end
				end
			end
			if #debounced._flush_cbs > 0 then
				local flush_cbs = debounced._flush_cbs
				debounced._flush_cbs = {}
				for _, flush_cb in ipairs(flush_cbs) do
					flush_cb()
				end
			end
		end,
	})
	return debounced
end

---@diagnostic disable-next-line: param-type-mismatch
setmetatable(DebouncedSubscriptions, {
	__call = function(self, ...)
		return self.new(...)
	end,
})

return DebouncedSubscriptions
