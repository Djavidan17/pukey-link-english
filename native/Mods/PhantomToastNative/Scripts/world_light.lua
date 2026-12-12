local lighting = {}

local function nearest(scene, point)
    local best, bestDistance
    for _, class in ipairs({ "SpotLightComponent", "PointLightComponent" }) do
        for _, light in ipairs(FindAllOf(class) or {}) do
            if scene.valid(light) and not scene.localLights[light:GetAddress()] and
                light.Intensity > 0 and light:IsVisible() then
                local world = light:GetWorld()
                if scene.valid(world) and world:GetAddress() == scene.world:GetAddress() then
                    local position = light:K2_GetComponentLocation()
                    local distance = (point.X - position.X)^2 + (point.Y - position.Y)^2 + (point.Z - position.Z)^2
                    if not bestDistance or distance < bestDistance then best, bestDistance = light, distance end
                end
            end
        end
    end
    return best
end

function lighting.apply(component, stock, fill)
    local channels = stock.LightingChannels
    if channels then
        component:SetLightingChannels(channels.bChannel0, channels.bChannel1, fill or channels.bChannel2)
    end
    if stock.bRenderCustomDepth then
        component:SetRenderCustomDepth(true)
        component:SetCustomDepthStencilValue(stock.CustomDepthStencilValue)
    end
end

function lighting.fill(scene, actor, location, offset, radius, strength, maxIntensity)
    local ok, result = pcall(function()
        scene.localLights = scene.localLights or {}
        local stock = nearest(scene, location)
        if not stock then return false end
        local class = StaticFindObject("/Script/Engine.PointLightComponent")
        if not scene.valid(class) then return false end
        local transform = {
            Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = offset,
            Scale3D = { X = 1, Y = 1, Z = 1 }
        }
        local light = actor:AddComponentByClass(class, false, transform, false)
        if not scene.valid(light) then return false end
        scene.localLights[light:GetAddress()] = true
        light:SetVisibility(false, false)
        light:SetMobility(2)
        light:SetLightingChannels(false, false, true)
        light:SetCastShadows(false)
        light.IntensityUnits = stock.IntensityUnits
        light.bUseInverseSquaredFalloff = stock.bUseInverseSquaredFalloff
        light:SetLightColor(stock:GetLightColor(), false)
        light:SetAttenuationRadius(radius)
        light:SetIntensity(math.min(stock.Intensity * strength, maxIntensity))
        light:SetVisibility(true, false)
        scene.log(("Local light at original game color from %s, intensity %.2f → %.2f"):
            format(stock:GetFullName(), stock.Intensity, light.Intensity))
        return true
    end)
    if not ok then
        scene.log("Local game-colored light unavailable: " .. tostring(result))
        return false
    end
    return result
end

return lighting
