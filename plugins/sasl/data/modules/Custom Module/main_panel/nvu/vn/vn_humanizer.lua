-- Human pacing shared by all Virtual Navigator managers.

vn_hum.switch_wait = 0

function vn_hum.action_delay()
    -- A shaped triangular sample keeps the full range while biasing toward 1.4 s.
    local sample = (math.random() + math.random()) * 0.5
    return 0.8 + 1.7 * (sample ^ 1.5)
end

function vn_hum.sequence_pause()
    return 3 + (math.random() * 5)
end

function vn_hum.begin_post_switch_wait()
    vn_hum.switch_wait = 0
    set(vn_hum_switch_wait, 0)
end

function vn_hum.post_switch_wait_ok(passed)
    vn_hum.switch_wait = vn_hum.switch_wait + math.max(passed or 0, 0)
    set(vn_hum_switch_wait, vn_hum.switch_wait)
    return (math.abs(get(roll_deg)) < 5 and get(nvu_changing_ort) == 0) or vn_hum.switch_wait >= 15
end

function vn_hum.zpu_plan(target)
    if math.random() >= 0.25 then
        return { target }
    end

    local amount = 0.2 + (math.random() * 0.3)
    local direction = math.random() < 0.5 and -1 or 1
    return { (target + direction * amount) % 360, target }
end
