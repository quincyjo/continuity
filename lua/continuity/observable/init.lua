---@class Observable<T> A keyed collection of items. T is Subscribable and Removable.
---@field additions       KeyedEmitter<string, T> Fires a KeyedEvent (`.id`, `.value` the item) when an item is added,
---at most once per `id` lifespan. If `id` is removed and then added again, a separate event will be observed. If the
---item is removed before a subscriber's debounce has elapsed, no event will be observed for that item.
---@field updates         KeyedEmitter<string, T> Fires a KeyedEvent (`.id`, `.value` the item) on every update.
---@field removals        KeyedEmitter<string, nil> Fires a KeyedEvent (`.id`, `.value` nil) when an item is removed,
---at most once per `id` lifespan. If `id` is added and then removed again, a separate event will be observed. If the
---item is added and removed again before a subscriber's debounce has elapsed, no event will be observed for that item.
---@field on_added        fun(self: Observable<T>, cb: fun(handle: T), opts?: SubscriptionOpts): fun() Deprecated; use `self.additions:subscribe`.
---@field on_updated      fun(self: Observable<T>, cb: fun(handle: T), opts?: SubscriptionOpts): fun() Deprecated; use `self.updates:subscribe`.
---@field on_removed      fun(self: Observable<T>, cb: fun(id: string)): fun() Deprecated; use `self.removals:subscribe`.
---@field weak_on_added   fun(self: Observable<T>, cb: fun(handle: T), opts?: SubscriptionOpts): fun() Deprecated; use `self.additions:weak_subscribe`.
---@field weak_on_updated fun(self: Observable<T>, cb: fun(handle: T), opts?: SubscriptionOpts): fun() Deprecated; use `self.updates:weak_subscribe`.
---@field weak_on_removed fun(self: Observable<T>, cb: fun(id: string)): fun() Deprecated; use `self.removals:weak_subscribe`.
---@field all             fun(self: Observable<T>): T[]
---@field get             fun(self: Observable<T>, id: string): T|nil
---@field group_by        fun<K>(self: Observable<T>, group_by: fun(observed: T): K): Observable<Group<K, T>>
---@field unique          fun<K>(self: Observable<T>, unique_by: fun(observed: T): K, strategy: nil|UniqueStrategy): Observable<T>
---@field map             fun<S>(self: Observable<T>, mapper: fun(observed: T): S): Observable<S>
---@field flatmap         fun<S>(self: Observable<T>, mapper: fun(observed: T): S[]): Observable<S>
---@field filter          fun(self: Observable<T>, predicate: fun(observed: T): boolean): Observable<T>

---@class ObservableInternal<T, S> : Observable<T> T is a Subscribable<S> and Removable; S is its state type.
---@field items     table<string, T?>
---@field additions KeyedEmitterInternal<string, T>
---@field updates   KeyedEmitterInternal<string, T>
---@field removals  KeyedEmitterInternal<string, nil>
---@field add       fun(self: Observable<T>, item: T): boolean
---@field update    fun(self: Observable<T>, id: string, state: S): boolean
---@field remove    fun(self: Observable<T>, id: string): T|nil

local class = require("continuity.class")
local KeyedEmitter = require("continuity.class.keyed_emitter")

---@class ObservableClass
---@field new fun<T, S>(inst?: table): ObservableInternal<T, S>
---@overload fun<T, S>(inst?: table): ObservableInternal<T, S>
local Observable = {}

---@enum UniqueStrategy
Observable.UniqueStrategy = {
	First = "first",
	Last = "last",
	Recent = "recent",
}

Observable.MT = {
	__index = {
		on_added = function(self, cb, opts)
			return self.additions:subscribe(function(event)
				cb(event.value)
			end, opts)
		end,

		on_updated = function(self, cb, opts)
			return self.updates:subscribe(function(event)
				cb(event.value)
			end, opts)
		end,

		on_removed = function(self, cb)
			return self.removals:subscribe(function(event)
				cb(event.id)
			end)
		end,

		weak_on_added = function(self, cb, opts)
			return self.additions:weak_subscribe(function(event)
				cb(event.value)
			end, opts)
		end,

		weak_on_updated = function(self, cb, opts)
			return self.updates:weak_subscribe(function(event)
				cb(event.value)
			end, opts)
		end,

		weak_on_removed = function(self, cb)
			return self.removals:weak_subscribe(function(event)
				cb(event.id)
			end)
		end,

		add = function(self, item)
			if self.items[item.id] then
				return false
			end
			self.items[item.id] = item
			self.additions:emit({ id = item.id, value = item })
			return true
		end,

		update = function(self, id, state)
			local item = self.items[id]
			if not item then
				return false
			end
			item:emit(state)
			self.updates:emit({ id = id, value = item })
			-- Re-arms a pending "added" notification with the item's current state; a no-op once
			-- that notification already fired (additions is single_shot).
			self.additions:emit({ id = id, value = item })
			return true
		end,

		remove = function(self, id)
			local item = self.items[id]
			if not item then
				return nil
			end
			-- Cancel any pending added/updated notification for this id, and discard any closed
			-- pool left over from this id's prior lifecycle, so a future add/remove of the same id
			-- starts clean rather than inheriting stale state.
			self.additions:clear(id)
			self.updates:clear(id)
			self.removals:clear(id)
			class.teardown(item)
			self.items[id] = nil
			self.removals:emit({ id = id, value = nil })
			return item
		end,

		all = function(self)
			local result = {}
			for _, item in pairs(self.items) do
				result[#result + 1] = item
			end
			return result
		end,

		get = function(self, id)
			return self.items[id]
		end,

		---@generic T, K
		---@param self Observable<T>
		---@param group_by fun(observed: T): K
		---@return Observable<Group<K, T>>
		group_by = function(self, group_by)
			return require("continuity.observable.transformation.group_by").new(self, group_by)
		end,

		---@generic T, K
		---@param self Observable<T>
		---@param unique_by fun(observed: T): K
		---@param strategy? UniqueStrategy
		---@return Observable<T>
		unique = function(self, unique_by, strategy)
			return require("continuity.observable.transformation.unique").new(self, unique_by, strategy)
		end,

		---@generic T, S
		---@param self Observable<T>
		---@param mapper fun(observed: T): S
		---@return Observable<S>
		map = function(self, mapper)
			return require("continuity.observable.transformation.map").new(self, mapper)
		end,

		---@generic T, S
		---@param self Observable<T>
		---@param mapper fun(observed: T): S[]
		---@return Observable<S>
		flatmap = function(self, mapper)
			return require("continuity.observable.transformation.flatmap").new(self, mapper)
		end,

		---@generic T
		---@param self Observable<T>
		---@param predicate fun(observed: T): boolean
		---@return Observable<T>
		filter = function(self, predicate)
			return require("continuity.observable.transformation.filter").new(self, predicate)
		end,
	},
}

function Observable.init(inst)
	inst = inst or {}
	inst.additions = KeyedEmitter({ single_shot = true })
	inst.updates = KeyedEmitter({ single_shot = false })
	inst.removals = KeyedEmitter({ single_shot = true })
	inst.items = {}
	return inst
end

function Observable.new(inst)
	return setmetatable(Observable.init(inst), Observable.MT)
end

---@diagnostic disable-next-line: param-type-mismatch
setmetatable(Observable, {
	__call = function(self, inst)
		return self.new(inst)
	end,
})

return Observable
