local Scope = require("continuity.util.scope")

local ObservableTransformation = {}

---@generic K, V, K2, V2
---@param origin Observable<K, V>
---@param transformation Observable<K2, V2>
---@param binding { on_addition: fun(key: K, observed: V), on_update: fun(key: K, observed: V), on_removal: fun(key: K) }
---@return Observable<K2, V2>
function ObservableTransformation.new(origin, transformation, binding)
	---@diagnostic disable-next-line: undefined-field
	for key, observed in origin:iter() do
		binding.on_addition(key, observed)
	end

	local scope = Scope()

	scope(origin.additions:weak_subscribe(function(event)
		binding.on_addition(event.id, event.value)
	end))
	scope(origin.updates:weak_subscribe(function(event)
		binding.on_update(event.id, event.value)
	end))
	scope(origin.removals:weak_subscribe(function(event)
		binding.on_removal(event.id)
	end))

	-- Anchors the weak subscriptions to the transformation's lifetime.
	---@diagnostic disable-next-line: inject-field
	transformation._scope = scope
	-- A view keeps its upstream alive, so holding the end of a chain keeps every link delivering. The upstream
	-- reaches the view only through weak subscriptions, so dropping the end releases the chain.
	---@diagnostic disable-next-line: inject-field
	transformation._upstream = origin

	return transformation
end

-- A view follows its upstream's events and does not subscribe to its items, so it inserts and
-- notifies directly rather than through `add`/`update` (which observe and emit on the item).

--- Inserts `value` under `key` in a view and fires its `additions`, without subscribing to `value`.
---@param view Observable<any, any>
---@param key any
---@param value any
function ObservableTransformation.insert(view, key, value)
	---@cast view ObservableInternal<any, any, any>
	view.items[key] = value
	view.additions:emit({ id = key, value = value })
end

--- Fires a view's `updates` for `key`, and refreshes a pending debounced `additions` entry, as an
--- observable does when an item it subscribes to emits.
---@param view Observable<any, any>
---@param key any
---@param value any
function ObservableTransformation.notify_update(view, key, value)
	---@cast view ObservableInternal<any, any, any>
	view.updates:emit({ id = key, value = value })
	view.additions:emit({ id = key, value = value })
end

return setmetatable(ObservableTransformation, {
	__call = function(self, ...)
		return self.new(...)
	end,
})
