local layout = {}

local center = 960
local horizon = 460
local focal = center / math.tan(math.rad(70) / 2)
local turn = math.rad(60)
local facing, recession = math.cos(turn), math.sin(turn)

layout.side = {
    left = { direction = -1 },
    right = { direction = 1 }
}

function layout.worldPose(seat, cameraYaw, pivot)
    local direction = layout.side[seat].direction
    local camera = math.rad(cameraYaw)
    local yaw = direction * math.deg(turn)
    local lateral, nearer = direction * 132, 34
    return {
        pivot = pivot, yaw = yaw, cosine = facing, sine = direction * recession,
        X = -math.sin(camera) * lateral - math.cos(camera) * nearer,
        Y = math.cos(camera) * lateral - math.sin(camera) * nearer, Z = -29
    }
end

function layout.place(pose, point, rotation, scale)
    if not pose then
        return { X = point.X, Y = point.Y, Z = point.Z },
            { Pitch = rotation.Pitch, Yaw = rotation.Yaw, Roll = rotation.Roll },
            { X = scale.X, Y = scale.Y, Z = scale.Z }
    end
    local pivot = pose.pivot
    local x, y = point.X - pivot.X, point.Y - pivot.Y
    return {
        X = pivot.X + pose.X + x * pose.cosine - y * pose.sine,
        Y = pivot.Y + pose.Y + x * pose.sine + y * pose.cosine,
        Z = point.Z + pose.Z
    }, { Pitch = rotation.Pitch, Yaw = rotation.Yaw + pose.yaw, Roll = rotation.Roll },
        { X = scale.X * 0.9, Y = scale.Y, Z = scale.Z * 0.81 }
end

function layout.portraitTransform(seat, x, y)
    local side = layout.side[seat]
    if not side then return { X = 1, Y = 1 }, { X = 0, Y = 0 } end
    local depthChange = -side.direction * recession
    -- Project the horizontal axis of the rotated plane around the image centre.
    -- Slate can apply the resulting scale and shear while the portrait's vertical axis stays upright.
    local horizontal = facing - (x - center) / focal * depthChange
    local vertical = -(y - horizon) / focal * depthChange
    return { X = horizontal, Y = 1 }, { X = 0, Y = math.deg(math.atan(vertical, horizontal)) }
end

return layout
