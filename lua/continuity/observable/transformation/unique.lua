local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")
local Unique = {}

---@generic T, K
---@param observable Observable<T>
---@param unique_by fun(observed: T): K
---@param strategy? UniqueStrategy
---@return Observable<Group<K, T>>
function Unique.new(observable, unique_by, strategy)
	strategy = strategy or Observable.UniqueStrategy.First
	---@type table<any, any[]?>
	local groups = {}
	---@type table<string, any?>
	local key_for = {}

	local self = Observable({
		all = function(_)
			local result = {}
			if strategy == Observable.UniqueStrategy.First then
				for _, group in pairs(groups) do
					result[#result + 1] = group[1]
				end
			else
				for _, group in pairs(groups) do
					result[#result + 1] = group[#group]
				end
			end
			return result
		end,
		get = function(_, id)
			local group = groups[key_for[id]]
			if group then
				if strategy == Observable.UniqueStrategy.First then
					return group[1]
				else
					return group[#group]
				end
			end
		end,
	})

	---@param id string
	---@param key `K`
	local function remove_from_group(id, key)
		key_for[id] = nil
		local group = groups[key]
		if group then
			for i, entry in ipairs(group) do
				if entry.id == id then
					if
						i == #group
						and #group > 1
						and (strategy == Observable.UniqueStrategy.Last or strategy == Observable.UniqueStrategy.Recent)
					then
						---@diagnostic disable-next-line: undefined-field
						self.updates:emit({ id = group[#group - 1].id, value = group[#group - 1] })
					elseif i == 1 and #group > 1 and strategy == Observable.UniqueStrategy.First then
						---@diagnostic disable-next-line: undefined-field
						self.updates:emit({ id = group[2].id, value = group[2] })
					elseif #group == 1 then
						---@diagnostic disable-next-line: undefined-field
						self.removals:emit({ id = key, value = nil })
					end
					table.remove(group, i)
					break
				end
			end
		end
	end

	local function add_to_group(observed, key)
		local group = groups[key] or {}
		if not groups[key] then
			groups[key] = group
		end
		group[#group + 1] = observed
		if
			#group > 1
			and (strategy == Observable.UniqueStrategy.Last or strategy == Observable.UniqueStrategy.Recent)
		then
			---@diagnostic disable-next-line: undefined-field
			self.updates:emit({ id = key, value = group[#group] })
		elseif #group == 1 then
			---@diagnostic disable-next-line: undefined-field
			self.additions:emit({ id = key, value = observed })
		end
	end

	local function on_addition(observed)
		local key = unique_by(observed)
		key_for[observed.id] = key
		add_to_group(observed, key)
	end

	local function on_update(observed)
		local new_key = unique_by(observed)
		local old_key = key_for[observed.id]
		if new_key ~= old_key then
			remove_from_group(observed.id, old_key)
			add_to_group(observed, new_key)
		else
			local group = groups[new_key]
			if not group then
				return
			end
			if strategy == Observable.UniqueStrategy.Recent then
				for i, entry in ipairs(group) do
					if entry == observed then
						table.remove(group, i)
						break
					end
				end
				group[#group + 1] = observed
				---@diagnostic disable-next-line: undefined-field
				self.updates:emit({ id = new_key, value = observed })
			elseif strategy == Observable.UniqueStrategy.Last and observed.id == group[#group].id then
				---@diagnostic disable-next-line: undefined-field
				self.updates:emit({ id = new_key, value = observed })
			else
				if strategy == Observable.UniqueStrategy.First and observed.id == group[1].id then
					---@diagnostic disable-next-line: undefined-field
					self.updates:emit({ id = new_key, value = observed })
				end
			end
		end
	end

	local function on_removal(id)
		local key = key_for[id]
		remove_from_group(id, key)
	end

	return Transformation.new(observable, self, {
		on_addition = on_addition,
		on_update = on_update,
		on_removal = on_removal,
	})
end

return Unique
