local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")
local Unique = {}

---@generic K, V, T
---@param observable Observable<K, V>
---@param unique_by fun(observed: V): T
---@param strategy? UniqueStrategy
---@return Observable<K, V>
function Unique.new(observable, unique_by, strategy)
	strategy = strategy or Observable.UniqueStrategy.First
	-- Unique key -> the upstream keys grouped under it, in arrival order.
	---@type table<any, any[]?>
	local groups = {}
	-- Upstream key -> its unique key, and its current value.
	---@type table<any, any?>
	local key_for = {}
	---@type table<any, any?>
	local member_for = {}

	---@param group any[]
	---@return any|nil, any|nil
	---@return_overload any, any
	---@return_overload nil, nil
	local function representative(group)
		local rep_id
		if strategy == Observable.UniqueStrategy.First then
			rep_id = group[1]
		else
			rep_id = group[#group]
		end
		local rep = member_for[rep_id]
		if rep_id and rep then
			return rep_id, rep
		end
		return nil, nil
	end

	local self = Observable()

	---@param upstream_key any
	---@param key any
	local function remove_from_group(upstream_key, key)
		local group = groups[key]
		if group then
			for i, entry in ipairs(group) do
				if entry == upstream_key then
					if
						i == #group
						and #group > 1
						and (strategy == Observable.UniqueStrategy.Last or strategy == Observable.UniqueStrategy.Recent)
					then
						local next_member = member_for[group[#group - 1]]
						self.updates:emit({ id = next_member.id, value = next_member })
					elseif i == 1 and #group > 1 and strategy == Observable.UniqueStrategy.First then
						local next_member = member_for[group[2]]
						self.updates:emit({ id = next_member.id, value = next_member })
					elseif #group == 1 then
						self.removals:emit({ id = key, value = nil })
					end
					table.remove(group, i)
					self.items[upstream_key] = nil
					local rep_id, rep = representative(group)
					if rep_id ~= nil and rep ~= nil then
						self.items[rep_id] = rep
					end
					break
				end
			end
		end
		key_for[upstream_key] = nil
		member_for[upstream_key] = nil
	end

	local function add_to_group(upstream_key, observed, key)
		key_for[upstream_key] = key
		member_for[upstream_key] = observed
		local group = groups[key] or {}
		if not groups[key] then
			groups[key] = group
		end
		group[#group + 1] = upstream_key
		if
			#group > 1
			and (strategy == Observable.UniqueStrategy.Last or strategy == Observable.UniqueStrategy.Recent)
		then
			self.updates:emit({ id = key, value = observed })
			local previous_rep = group[#group - 1]
			if previous_rep then
				self.items[previous_rep] = nil
			end
			self.items[upstream_key] = observed
		elseif #group == 1 then
			self.additions:emit({ id = key, value = observed })
			self.items[upstream_key] = observed
		end
	end

	local function on_addition(upstream_key, observed)
		add_to_group(upstream_key, observed, unique_by(observed))
	end

	local function on_update(upstream_key, observed)
		local new_key = unique_by(observed)
		local old_key = key_for[upstream_key]
		if new_key ~= old_key then
			remove_from_group(upstream_key, old_key)
			add_to_group(upstream_key, observed, new_key)
		else
			local group = groups[new_key]
			if not group then
				return
			end
			member_for[upstream_key] = observed

			local function set_as_new_rep()
				local previous_rep = group[#group - 1]
				if previous_rep then
					self.items[previous_rep] = nil
				end
				self.items[upstream_key] = observed
				self.updates:emit({ id = new_key, value = observed })
			end

			if strategy == Observable.UniqueStrategy.Recent then
				for i, entry in ipairs(group) do
					if entry == upstream_key then
						table.remove(group, i)
						break
					end
				end
				group[#group + 1] = upstream_key
				set_as_new_rep()
			elseif strategy == Observable.UniqueStrategy.Last and group[#group] == upstream_key then
				set_as_new_rep()
			elseif strategy == Observable.UniqueStrategy.First and group[1] == upstream_key then
				set_as_new_rep()
			end
		end
	end

	local function on_removal(upstream_key)
		remove_from_group(upstream_key, key_for[upstream_key])
	end

	return Transformation.new(observable, self, {
		on_addition = on_addition,
		on_update = on_update,
		on_removal = on_removal,
	})
end

return Unique
