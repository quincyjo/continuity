---@class Observable<K, V> A keyed collection of items. V is Subscribable and Removable; the observable subscribes to
---each item, so an item's own `emit` fires `updates` and its teardown removes it.
---@field additions       KeyedEmitter<K, V> Fires a KeyedEvent (`.id` the key, `.value` the item) when an item is
---added, at most once per key lifespan. If the key is removed and then added again, a separate event will be observed.
---If the item is removed before a subscriber's debounce has elapsed, no event will be observed for that item.
---@field updates         KeyedEmitter<K, V> Fires a KeyedEvent (`.id` the key, `.value` the item) on every emit of
---the item.
---@field removals        KeyedEmitter<K, nil> Fires a KeyedEvent (`.id` the key, `.value` nil) when an item is
---removed, at most once per key lifespan. If the key is added and then removed again, a separate event will be
---observed. If the item is added and removed again before a subscriber's debounce has elapsed, no event will be
---observed for that item.
---@field on_added        fun(self: Observable<K, V>, cb: fun(handle: V), opts?: SubscriptionOpts): fun() Deprecated; use `self.additions:subscribe`.
---@field on_updated      fun(self: Observable<K, V>, cb: fun(handle: V), opts?: SubscriptionOpts): fun() Deprecated; use `self.updates:subscribe`.
---@field on_removed      fun(self: Observable<K, V>, cb: fun(id: K)): fun() Deprecated; use `self.removals:subscribe`.
---@field weak_on_added   fun(self: Observable<K, V>, cb: fun(handle: V), opts?: SubscriptionOpts): fun() Deprecated; use `self.additions:weak_subscribe`.
---@field weak_on_updated fun(self: Observable<K, V>, cb: fun(handle: V), opts?: SubscriptionOpts): fun() Deprecated; use `self.updates:weak_subscribe`.
---@field weak_on_removed fun(self: Observable<K, V>, cb: fun(id: K)): fun() Deprecated; use `self.removals:weak_subscribe`.
---@field all             fun(self: Observable<K, V>): V[]
---@field get             fun(self: Observable<K, V>, key: K): V|nil
---@field iter            fun(self: Observable<K, V>): fun(): K, V
---@field group_by        fun<G>(self: Observable<K, V>, group_by: fun(key: K, value: V): G): Observable<G, Group<G, V>>
---@field unique          fun<T>(self: Observable<K, V>, unique_by: fun(key: K, value: V): T, strategy: nil|UniqueStrategy): Observable<K, V>
---@field map             fun<V2>(self: Observable<K, V>, mapper: fun(key: K, value: V): V2): Observable<K, V2>
---@field flatmap         fun<K2, V2>(self: Observable<K, V>, mapper: fun(key: K, value: V): table<K2, V2?>): Observable<K2, V2>
---@field filter          fun(self: Observable<K, V>, predicate: fun(key: K, value: V): boolean): Observable<K, V>

---@class ObservableInternal<K, V, S> : Observable<K, V> V is a Subscribable<S> and Removable; S is its state type.
---@field items        table<K, V?>
---@field additions    KeyedEmitterInternal<K, V>
---@field updates      KeyedEmitterInternal<K, V>
---@field removals     KeyedEmitterInternal<K, nil>
---@field add          fun(self: Observable<K, V>, key: K, item: V): boolean
---@field update       fun(self: Observable<K, V>, key: K, state: S): boolean Backwards-compatible; same as `item:emit(state)`.
---@field remove       fun(self: Observable<K, V>, key: K): V|nil Drops the item without tearing it down.
---@field package _item_scopes table<K, Scope?> Per-key anchor for the observable's subscriptions to that item.
---@field package _scope Scope? A view's subscriptions to its upstream (set by `Transformation.new`).
---@field package _upstream Observable<any, any>? A view's upstream, held strongly (set by `Transformation.new`).

local class = require("continuity.class")
local KeyedEmitter = require("continuity.class.keyed_emitter")
local Subscribable = require("continuity.class.subscribable")
local Removable = require("continuity.class.removable")
local Scope = require("continuity.util.scope")

---@class ObservableClass
---@field new      fun<K, V, S>(inst?: table): ObservableInternal<K, V, S>
---@field teardown fun(inst: Observable<any, any>)
---@overload fun<K, V, S>(inst?: table): ObservableInternal<K, V, S>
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

		add = function(self, key, item)
			if self.items[key] ~= nil then
				return false
			end
			self.items[key] = item
			local scope = Scope()
			if class.instance_of(item, Subscribable) then
				scope(item:weak_subscribe(function()
					if self.items[key] ~= item then
						return
					end
					self.updates:emit({ id = key, value = item })
					-- Re-arms a pending "added" notification with the item's current state; a
					-- no-op once that notification already fired (additions is single_shot).
					self.additions:emit({ id = key, value = item })
				end))
			end
			if class.instance_of(item, Removable) then
				scope(item.removal:weak_subscribe(function()
					if self.items[key] == item then
						self:remove(key)
					end
				end))
			end
			self._item_scopes[key] = scope
			self.additions:emit({ id = key, value = item })
			return true
		end,

		update = function(self, key, state)
			local item = self.items[key]
			if item == nil then
				return false
			end
			-- The observable's subscription to the item fires updates/additions.
			item:emit(state)
			return true
		end,

		remove = function(self, key)
			local item = self.items[key]
			if item == nil then
				return nil
			end
			-- Cancel any pending added/updated notification for this key, and discard any closed
			-- pool left over from this key's prior lifecycle, so a future add/remove of the same key
			-- starts clean rather than inheriting stale state.
			self.additions:clear(key)
			self.updates:clear(key)
			self.removals:clear(key)
			local scope = self._item_scopes[key]
			if scope then
				self._item_scopes[key] = nil
				scope:dispose()
			end
			self.items[key] = nil
			self.removals:emit({ id = key, value = nil })
			return item
		end,

		all = function(self)
			local result = {}
			for _, item in pairs(self.items) do
				result[#result + 1] = item
			end
			return result
		end,

		get = function(self, key)
			return self.items[key]
		end,

		iter = function(self)
			return pairs(self.items)
		end,

		---@generic K, V, G
		---@param self Observable<K, V>
		---@param group_by fun(key: K, value: V): G
		---@return Observable<G, Group<G, V>>
		group_by = function(self, group_by)
			return require("continuity.observable.transformation.group_by").new(self, group_by)
		end,

		---@generic K, V, T
		---@param self Observable<K, V>
		---@param unique_by fun(key: K, value: V): T
		---@param strategy? UniqueStrategy
		---@return Observable<K, V>
		unique = function(self, unique_by, strategy)
			return require("continuity.observable.transformation.unique").new(self, unique_by, strategy)
		end,

		---@generic K, V, V2
		---@param self Observable<K, V>
		---@param mapper fun(key: K, value: V): V2
		---@return Observable<K, V2>
		map = function(self, mapper)
			return require("continuity.observable.transformation.map").new(self, mapper)
		end,

		---@generic K, V, K2, V2
		---@param self Observable<K, V>
		---@param mapper fun(key: K, value: V): table<K2, V2?>
		---@return Observable<K2, V2>
		flatmap = function(self, mapper)
			return require("continuity.observable.transformation.flatmap").new(self, mapper)
		end,

		---@generic K, V
		---@param self Observable<K, V>
		---@param predicate fun(key: K, value: V): boolean
		---@return Observable<K, V>
		filter = function(self, predicate)
			return require("continuity.observable.transformation.filter").new(self, predicate)
		end,
	},
}

function Observable.init(inst)
	inst = inst or {}
	inst._item_scopes = {}
	inst.additions = KeyedEmitter({ single_shot = true })
	inst.updates = KeyedEmitter({ single_shot = false })
	inst.removals = KeyedEmitter({ single_shot = true })
	inst.items = {}
	return inst
end

--- Releases the observable: drops its subscriptions to every item and every subscriber to its
--- `additions`/`updates`/`removals`, and forgets its items without firing `removals`. Does not tear the
--- items down; they belong to whoever created them. To restart, create a new observable. Raises for a
--- transformation, which is released by dropping every reference to it.
---@param inst ObservableInternal<any, any, any>
function Observable.teardown(inst)
	assert(
		inst._upstream == nil,
		"Observable.teardown: a transformation is released by dropping every reference to it, not torn down"
	)
	for _, scope in pairs(inst._item_scopes) do
		scope:dispose()
	end
	inst._item_scopes = {}
	class.teardown(inst.additions)
	class.teardown(inst.updates)
	class.teardown(inst.removals)
	inst.items = {}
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
