if RequiredScript == "lib/managers/player/snipergrazedamage" then

	local trail_effect = Idstring("effects/particles/weapons/sniper_trail")
	local trail_ids = Idstring("trail")
	local simulator_length_ids = Idstring("simulator_length")
	local size_ids = Idstring("size")
	local trail_length

	local civ_dmg_class = Network:is_server() and CivilianDamage or HuskCivilianDamage

	function SniperGrazeDamage:on_weapon_fired(weapon_unit, result)
		if not alive(weapon_unit) or weapon_unit ~= managers.player:equipped_weapon_unit() or not result.hit_enemy then
			return
		end

		local weapon_base = weapon_unit:base()
		if not weapon_base:is_category("snp", "assault_rifle", "smg") or weapon_base:fire_mode() ~= "single" then
			return
		end

		local player_unit = managers.player:player_unit()
		if not player_unit then
			return
		end

		local upgrade_value = managers.player:upgrade_value("snp", "graze_damage")
		local sentry_mask = managers.slot:get_mask("sentry_gun")
		local ally_mask = managers.slot:get_mask("all_criminals")
		local hit_enemies = {}
		local ignored_enemies = {}

		for _, hit in ipairs(result.rays) do
			local is_turret = hit.unit:in_slot(sentry_mask)
			local is_ally = hit.unit:in_slot(ally_mask)

			local res = hit.damage_result
			local attack_data = res and res.attack_data
			if attack_data and attack_data.headshot and not is_turret and not is_ally then
				local multiplier = (res.type == "death" or res.type == "healed") and upgrade_value.damage_factor_kill or upgrade_value.damage_factor
				local key = hit.unit:key()
				local damage = math.min(attack_data.raw_damage or attack_data.damage, hit.unit:character_damage()._HEALTH_INIT or attack_data.damage)
				ignored_enemies[key] = true
				hit_enemies[key] = {
					position = hit.position,
					damage = damage * multiplier
				}
			end
		end

		local damage_step = math.floor(math.max(weapon_base._damage - upgrade_value.damage_threshold, 0) / upgrade_value.damage_step)
		local num_bounces = math.min(1 + damage_step, upgrade_value.extra_bounces + 1)
		for _, hit in pairs(hit_enemies) do
			self:find_closest_hit(
				hit.position,
				hit.damage,
				upgrade_value.radius,
				num_bounces,
				ignored_enemies,
				player_unit,
				weapon_unit
			)
		end

	end

	function SniperGrazeDamage:find_closest_hit(from_pos, damage, radius, num_bounces, ignored_enemies, player_unit, weapon_unit)
		if num_bounces <= 0 then
			return
		end

		DelayedCalls:Add("grazehit" .. tostring(from_pos), 0.05, function()
			if not alive(player_unit) then
				return
			end

			local geometry_mask = managers.slot:get_mask("bullet_blank_impact_targets")
			local closest_unit, closest_dis_sq = nil, math.huge
			local function check_unit(unit)
				if ignored_enemies[unit:key()] then
					return
				end

				local anim = unit:anim_data()
				local is_hostage = anim.hands_back or anim.surrender or anim.hands_tied or getmetatable(unit:character_damage()) == civ_dmg_class
				if is_hostage then
					return
				end

				local dis_sq = mvector3.distance_sq(from_pos, unit:movement():m_head_pos())
				if dis_sq > closest_dis_sq then
					return
				end

				local ray = World:raycast("ray", from_pos, unit:movement():m_head_pos(), "slot_mask", geometry_mask)
				if ray and ray.unit and (not ray.unit:in_slot(8) or alive(ray.unit:parent())) then
					return
				end

				return dis_sq
			end

			local units = World:find_units_quick("sphere", from_pos, radius, managers.slot:get_mask("enemies"))
			for _, unit in pairs(units) do
				local dis_sq = check_unit(unit)
				if dis_sq then
					closest_unit = unit
					closest_dis_sq = dis_sq
				end
			end

			if not closest_unit then
				return
			end

			ignored_enemies[closest_unit:key()] = true

			if not trail_length then
				trail_length = World:effect_manager():get_initial_simulator_var_vector2(trail_effect, trail_ids, simulator_length_ids, size_ids)
			end

			local to_pos = mvector3.copy(closest_unit:movement():m_head_pos())
			local trail = World:effect_manager():spawn({
				effect = trail_effect,
				position = from_pos,
				normal = to_pos - from_pos
			})
			mvector3.set_y(trail_length, math.sqrt(closest_dis_sq))
			World:effect_manager():set_simulator_var_vector2(trail, trail_ids, simulator_length_ids, size_ids, trail_length)

			closest_unit:character_damage():damage_simple({
				variant = "graze",
				damage = damage,
				attacker_unit = player_unit,
				weapon_unit = weapon_unit,
				pos = to_pos,
				attack_dir = to_pos - from_pos
			})

			self:find_closest_hit(
				to_pos,
				damage,
				radius,
				num_bounces - 1,
				ignored_enemies,
				player_unit,
				weapon_unit
			)
		end)
	end

elseif RequiredScript == "lib/tweak_data/upgradestweakdata" then

	Hooks:PostHook(UpgradesTweakData, "_weapon_definitions", "_weapon_definitions_graze_rework", function(self)
		self.values.snp.graze_damage = {
			{
				radius = 400,
				extra_bounces = 0,
				damage_factor = 0.5,
				damage_factor_kill = 0.5,
				damage_threshold = 10,
				damage_step = 10
			},
			{
				radius = 400,
				extra_bounces = 5,
				damage_factor = 0.5,
				damage_factor_kill = 1,
				damage_threshold = 10,
				damage_step = 10
			}
		}
	end)

end

Hooks:Add("LocalizationManagerPostInit", "LocalizationManagerPostInitGrazeRework", function(loc)
	loc:add_localized_strings({
		menu_sniper_graze_damage = "Chain Reaction",
		menu_sniper_graze_damage_desc = "BASIC: ##$basic##\nHeadshots deal ##50%## of the damage to the closest enemy in a ##4m## radius. Can only be triggered by SMGs, Assault Rifles and Sniper Rifles fired in single shot fire mode.\n\nACE: ##$pro##\nFor every ##100## points of weapon damage above ##100## the damage chains to one more enemy, up to ##5## more times.\n\nKilling headshots now deal ##100%## of the damage to enemies in the chain."
	})
end)
