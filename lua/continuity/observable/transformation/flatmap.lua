local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")
local Subscribable = require("continuity.class.subscribable")
local Removable = require("continuity.class.removable")
local Scope = require("continuity.util.scope")
local class = require("continuity.class")

local Wrapped = class.union("FlatmapWrapper", Subscribable, Removable)

local Flatmap = {}

--- The core shared by `map` and `flatmap`. `expand(key, value)` returns the view's entries for one upstream key.
--- With `keep_mapped` set (`map`), an upstream update does not call `expand` again for a key whose output is a
--- `Subscribable` the view did not create.
---@generic K, V, K2, V2
---@param observable Observable<K, V>
---@param expand fun(key: any, value: any): table<K2, V2>
---@param keep_mapped boolean
---@return Observable<K2, V2>
function Flatmap.core(observable, expand, keep_mapped)
	---@type ObservableInternal<any, any, any>
	local self = Observable({})
	-- Upstream key -> the set of output keys it produced, and output key -> the upstream key that produced it.
	---@type table<any, table<any, true>?>
	local claims = {}
	---@type table<any, any>
	local claimant = {}
	-- The wrappers this view created, each mapped to the function that tears it down and forgets it. The scope
	-- tears down every wrapper still registered when the view is collected.
	local wrappers = Scope()
	---@type table<any, fun()?>
	local owned = {}
	---@diagnostic disable-next-line: inject-field
	self._wrappers = wrappers

	local function drop(output_key)
		local upstream_key = claimant[output_key]
		claimant[output_key] = nil
		if upstream_key ~= nil and claims[upstream_key] then
			claims[upstream_key][output_key] = nil
		end
		local removed = self:remove(output_key)
		local release = removed ~= nil and owned[removed]
		if release then
			owned[removed] = nil
			release()
		end
	end

	local function check_claim(upstream_key, output_key)
		local other = claimant[output_key]
		assert(
			other == nil or other == upstream_key,
			"flatmap: output key "
				.. tostring(output_key)
				.. " is produced by upstream keys "
				.. tostring(other)
				.. " and "
				.. tostring(upstream_key)
		)
	end

	local function insert(upstream_key, upstream_value, output_key, value)
		check_claim(upstream_key, output_key)
		local is_subscribable = class.instance_of(value, Subscribable)
		local is_removable = class.instance_of(value, Removable)
		local output = value
		if not is_subscribable and not is_removable then
			local wrapped = Wrapped(value)
			output = wrapped
			owned[wrapped] = wrappers(function()
				class.teardown(wrapped)
			end)
		end
		claimant[output_key] = upstream_key
		claims[upstream_key] = claims[upstream_key] or {}
		claims[upstream_key][output_key] = true

		if not owned[output] then
			-- A result the view did not create is watched for its own updates and, unless it is the upstream item
			-- (whose removal arrives from upstream), its teardown. The scope is disposed when the key is removed.
			local scope = Scope()
			if is_subscribable then
				scope(output:weak_subscribe(function()
					if self.items[output_key] == output then
						Transformation.notify_update(self, output_key, output)
					end
				end))
			end
			if is_removable and output ~= upstream_value then
				scope(output.removal:weak_subscribe(function()
					if self.items[output_key] == output then
						drop(output_key)
					end
				end))
			end
			self._item_scopes[output_key] = scope
		end
		Transformation.insert(self, output_key, output)
	end

	local function on_addition(key, value)
		for output_key, output in pairs(expand(key, value)) do
			insert(key, value, output_key, output)
		end
	end

	local function on_update(key, value)
		if keep_mapped then
			local current = self.items[key]
			if current ~= nil and not owned[current] then
				-- Mapped once. A Subscribable reports its own updates; anything else is reported from upstream.
				if not class.instance_of(current, Subscribable) then
					Transformation.notify_update(self, key, current)
				end
				return
			end
		end

		local entries = expand(key, value)
		-- A collision raises before the view changes.
		for output_key in pairs(entries) do
			check_claim(key, output_key)
		end
		local gone = {}
		for output_key in pairs(claims[key] or {}) do
			if entries[output_key] == nil then
				gone[#gone + 1] = output_key
			end
		end
		for _, output_key in ipairs(gone) do
			drop(output_key)
		end

		for output_key, entry in pairs(entries) do
			local current = self.items[output_key]
			if current == nil or claimant[output_key] ~= key then
				insert(key, value, output_key, entry)
			elseif owned[current] then
				if entry == current then
					-- The function returned the same table it returned before, which is now this view's wrapper.
					Transformation.notify_update(self, output_key, current)
				elseif class.instance_of(entry, Subscribable) or class.instance_of(entry, Removable) then
					drop(output_key)
					insert(key, value, output_key, entry)
				else
					current:emit(entry.state)
					Transformation.notify_update(self, output_key, current)
				end
			elseif not class.instance_of(current, Subscribable) then
				-- Kept, but it cannot report its own updates, so the upstream update is reported for it.
				Transformation.notify_update(self, output_key, current)
			end
			-- Otherwise the current output is a Subscribable the view did not create: it is kept, and its own
			-- emits drive `updates`.
		end
	end

	local function on_removal(key)
		local output_keys = {}
		for output_key in pairs(claims[key] or {}) do
			output_keys[#output_keys + 1] = output_key
		end
		for _, output_key in ipairs(output_keys) do
			drop(output_key)
		end
		claims[key] = nil
	end

	return Transformation.new(observable, self, {
		on_addition = on_addition,
		on_update = on_update,
		on_removal = on_removal,
	})
end

---@generic K, V, K2, V2
---@param observable Observable<K, V>
---@param mapper fun(key: K, value: V): table<K2, V2?>
---@return Observable<K2, V2>
function Flatmap.new(observable, mapper)
	return Flatmap.core(observable, mapper, false)
end

return Flatmap
