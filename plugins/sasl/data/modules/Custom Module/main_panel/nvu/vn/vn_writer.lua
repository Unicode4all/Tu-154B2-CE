-- Shared writer policy. The core retains the property writes and lifecycle so
-- readiness faults can stop controls synchronously; batching, target tracking,
-- pacing, and low-FPS safeguards live here.

function VN.writer.expand_steps(steps)
    local expanded = {}
    for _, step in ipairs(steps or {}) do
        if step.kind == "zpu" and not step.no_overshoot then
            for _, target in ipairs(vn_hum.zpu_plan(step.target)) do
                local copy = {}
                for key, value in pairs(step) do
                    copy[key] = value
                end
                copy.target = target
                copy.no_overshoot = true
                expanded[#expanded + 1] = copy
            end
        else
            expanded[#expanded + 1] = step
        end
    end
    return expanded
end

function VN.writer.batch_pause()
    return vn_hum.sequence_pause()
end

function VN.writer.completion_grace()
    return vn_hum.action_delay() + 0.5
end

function VN.writer.target(step, elapsed)
    return step.target_fn and step.target_fn(elapsed) or step.target
end

function VN.writer.counter_fast(delta, step, passed)
    return math.abs(delta) > math.max(step.fast_threshold or 5, 20 * passed * 2)
end
