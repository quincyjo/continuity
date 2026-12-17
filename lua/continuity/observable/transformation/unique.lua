local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")
local Unique = {}

---@generic K, V, T
---@param observable Observable<K, V>
---@param unique_by fun(key: K, value: V): T
---@param strategy? UniqueStrategy
---@return Observable<K, V>
function Unique.new(observable, unique_by, strategy)
	strategy = strategy or Observable.UniqueStrategy.First
	---@type ObservableInternal<any, any, any>
	local self = Observable()
	-- Unique value -> the upstream keys grouped under it, in arrival (or, for Recent, update) order.
	---@type table<any, any[]?>
	local groups = {}
	-- Upstream key -> its unique value, and its current value.
	---@type table<any, any?>
	local unique_for = {}
	---@type table<any, any?>
	local member_for = {}

	--- The upstream key the view shows for a unique value, or nil.
	local function shown(unique_value)
		local group = groups[unique_value]
		if not group then
			return nil
		end
		if strategy == Observable.UniqueStrategy.First then
			return group[1]
		end
		return group[#group]
	end

	local function join(key, value, unique_value)
		unique_for[key] = unique_value
		member_for[key] = value
		local group = groups[unique_value] or {}
		groups[unique_value] = group
		group[#group + 1] = key
	end

	local function leave(key)
		local unique_value = unique_for[key]
		local group = groups[unique_value]
		if group then
			for i, entry in ipairs(group) do
				if entry == key then
					table.remove(group, i)
					break
				end
			end
			if #group == 0 then
				groups[unique_value] = nil
			end
		end
		unique_for[key] = nil
	end

	--- Brings the view in line after a change to `unique_value`'s group. A different shown key is a removal of
	--- the old one, then an addition of the new one; the same shown key fires `updates` only when it was the key
	--- that updated.
	local function reconcile(unique_value, before, updated_key)
		local after = shown(unique_value)
		if before ~= after then
			if before ~= nil then
				self:remove(before)
			end
			if after ~= nil then
				Transformation.insert(self, after, member_for[after])
			end
		elseif after ~= nil and after == updated_key then
			self.items[after] = member_for[after]
			Transformation.notify_update(self, after, member_for[after])
		end
	end

	local function on_addition(key, value)
		local unique_value = unique_by(key, value)
		local before = shown(unique_value)
		join(key, value, unique_value)
		reconcile(unique_value, before, nil)
	end

	local function on_update(key, value)
		local new_unique = unique_by(key, value)
		local old_unique = unique_for[key]
		if new_unique ~= old_unique then
			local before_old = shown(old_unique)
			leave(key)
			reconcile(old_unique, before_old, nil)
			local before_new = shown(new_unique)
			join(key, value, new_unique)
			reconcile(new_unique, before_new, nil)
			return
		end

		member_for[key] = value
		local before = shown(new_unique)
		if strategy == Observable.UniqueStrategy.Recent then
			leave(key)
			join(key, value, new_unique)
		end
		reconcile(new_unique, before, key)
	end

	local function on_removal(key)
		local unique_value = unique_for[key]
		local before = shown(unique_value)
		leave(key)
		reconcile(unique_value, before, nil)
		member_for[key] = nil
	end

	return Transformation.new(observable, self, {
		on_addition = on_addition,
		on_update = on_update,
		on_removal = on_removal,
	})
end

return Unique
