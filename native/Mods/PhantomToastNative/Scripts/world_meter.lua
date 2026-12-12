local board = {}
local models = require("meter_meshes")
local lighting = require("world_light")
local prop = "/Game/Bacchus/Art/Enviroment/Prop/"
local vectorOne = { X = 1, Y = 1, Z = 1 }
local zero = { X = 0, Y = 0, Z = 0 }
local glassAsset = prop .. "Mesh/SM_BoardTube01"
local glassMaterial = prop .. "Material/NewShader/MI_SRS_ScoreBoardTube"
local liquidAsset = prop .. "Mesh/SM_BoardLiquid_Wave"
local playerLiquid = prop .. "Material/MI_BoardLiquid_Player"
local opponentLiquid = prop .. "Material/MI_BoardLiquid_Fam"
local bubbleAsset = "/Game/Bacchus/Art/Effect/BoardLiquid/NS_BoardLiquidBubbles"
local sizeByCount = { [2] = 1.08, [3] = 0.94, [4] = 0.84 }
local liquidHeight = 39.47
local tubeRadius = 1.04
-- Authored BP_Board location in LV_Sandbox_MainGame_GamePlay. The solo show/hide
-- timeline moves the live actor high above this position, even while hidden.
local stockBoardLocation = { X = 71.063623, Y = -170.88393, Z = 170 }

local function vector(x, y, z)
    return { X = x, Y = y, Z = z }
end

local function component(actor, class, position, valid)
    local identity = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = position, Scale3D = vectorOne }
    local object = actor:AddComponentByClass(StaticFindObject(class), false, identity, false)
    if not valid(object) then error("Meter component unavailable: " .. class) end
    object:SetMobility(2)
    object:SetCollisionEnabled(0)
    return object
end

local function createBody(mesh, model)
    local vertices, normals, uv = {}, {}, {}
    for index, row in ipairs(model.verts) do
        vertices[index] = vector(row[1], row[2], row[3])
        normals[index] = vector(row[4], row[5], row[6])
        uv[index] = { X = row[7], Y = row[8] }
    end
    mesh:CreateMeshSection_LinearColor(0, vertices, model.indices, normals, uv, {}, {}, {}, {}, {}, false, false)
    if mesh:GetNumSections() < 1 then error("Meter geometry did not create a render section") end
end

local function copy(vectorValue)
    return vector(vectorValue.X, vectorValue.Y, vectorValue.Z)
end

local function copyRotation(rotation, fallback)
    return { Pitch = tonumber(rotation and rotation.Pitch) or (fallback and fallback.Pitch) or 0,
        Yaw = tonumber(rotation and rotation.Yaw) or (fallback and fallback.Yaw) or 0,
        Roll = tonumber(rotation and rotation.Roll) or (fallback and fallback.Roll) or 0 }
end

local function axes(rotation)
    local p, y, r = math.rad(rotation.Pitch), math.rad(rotation.Yaw), math.rad(rotation.Roll)
    local sp, sy, sr = math.sin(p), math.sin(y), math.sin(r)
    local cp, cy, cr = math.cos(p), math.cos(y), math.cos(r)
    return vector(cp * cy, cp * sy, sp),
        vector(sr * sp * cy - cr * sy, sr * sp * sy + cr * cy, -sr * cp),
        vector(-cr * sp * cy - sr * sy, -cr * sp * sy + sr * cy, cr * cp)
end

local function transformed(location, rotation, scale)
    local x, y, z = axes(rotation)
    return function(u, v, w)
        local a, b, c = u * scale.X, v * scale.Y, w * scale.Z
        return vector(location.X + a * x.X + b * y.X + c * z.X,
            location.Y + a * x.Y + b * y.Y + c * z.Y, location.Z + a * x.Z + b * y.Z + c * z.Z)
    end
end

local function componentOffset(body, part)
    local origin, at = body:K2_GetComponentLocation(), part:K2_GetComponentLocation()
    local x, y, z = axes(copyRotation(body:K2_GetComponentRotation()))
    local scale = body:K2_GetComponentScale()
    local dx, dy, dz = at.X - origin.X, at.Y - origin.Y, at.Z - origin.Z
    local function dot(axis) return dx * axis.X + dy * axis.Y + dz * axis.Z end
    return vector(dot(x) / scale.X, dot(y) / scale.Y, dot(z) / scale.Z)
end

local function addGauge(actor, x, meshes, valid)
    local glass = component(actor, "/Script/Engine.StaticMeshComponent", vector(x, meshes.tube.Y, meshes.tube.Z), valid)
    glass:SetStaticMesh(meshes.glass)
    glass:SetMaterial(0, meshes.glassMaterial)
    local liquid = component(actor, "/Script/Engine.StaticMeshComponent",
        vector(x + meshes.liquidOffset.X - meshes.tube.X, meshes.liquidOffset.Y, meshes.liquidOffset.Z), valid)
    liquid:SetStaticMesh(meshes.liquid)
    liquid:SetVisibility(false, false)
    local gauge = { component = liquid, x = x + meshes.liquidOffset.X - meshes.tube.X }
    if meshes.bubbles then
        pcall(function()
            local offset = meshes.bubbleOffset
            local fx = component(actor, "/Script/Niagara.NiagaraComponent",
                vector(x + offset.X - meshes.tube.X, offset.Y, offset.Z), valid)
            fx:SetAsset(meshes.bubbles, true)
            fx:SetVisibility(false, false)
            fx:SetVariableFloat(FName("User.LiquidRadius"), tubeRadius)
            fx:SetVariableFloat(FName("User.BurstSpawnRate"), 0)
            fx:SetVariableFloat(FName("User.SpawnRate"), 0)
            if fx.SetTranslucentSortPriority then fx:SetTranslucentSortPriority(2) end
            gauge.bubbles = fx
            gauge.bubbleBase = meshes.liquidOffset.Z - offset.Z
        end)
    end
    return gauge
end

function board.create(scene, source, count, load)
    local valid, model = scene.valid, models[count]
    local originalMesh = source.BoardMesh
    if not model or not valid(originalMesh) then return nil end
    local location = copy(originalMesh:K2_GetComponentLocation())
    if math.abs(location.X-stockBoardLocation.X) < 1 and math.abs(location.Y-stockBoardLocation.Y) < 1 then
        location = copy(stockBoardLocation)
    else
        local ok, placed = pcall(function() return source["Init Actor Location"] end)
        if ok and placed and type(placed.X) == "number" and
            math.abs(placed.X-location.X) < 1 and math.abs(placed.Y-location.Y) < 1 then location = copy(placed) end
    end
    local eye = scene.camera:GetCameraLocation()
    local dx, dy = eye.X - location.X, eye.Y - location.Y
    local distance = math.sqrt(dx * dx + dy * dy)
    if count > 2 and distance > 1 then
        location.X, location.Y = location.X + 10 * dx / distance, location.Y + 10 * dy / distance
        location.Z = location.Z + 5
    end
    local cameraFacing = { Yaw = math.deg(math.atan(eye.Y-location.Y, eye.X-location.X)) - 90 }
    local stockRotation = copyRotation(source:K2_GetActorRotation(), cameraFacing)
    local rotation = copyRotation(originalMesh:K2_GetComponentRotation(), stockRotation)
    local stockScale = copy(originalMesh:K2_GetComponentScale())
    local factor = sizeByCount[count]
    local scale = vector(stockScale.X * factor, stockScale.Y * factor, stockScale.Z * factor)
    local actor = scene.world:SpawnActor(StaticFindObject("/Script/Engine.StaticMeshActor"), location, rotation)
    if not valid(actor) then error("Could not create multiplayer meter") end
    local ok, result = pcall(function()
        actor:SetActorHiddenInGame(true)
        actor:SetActorEnableCollision(false)
        actor.StaticMeshComponent:SetMobility(2)
        local body
        if count == 2 then
            body = actor.StaticMeshComponent
            body:SetStaticMesh(originalMesh.StaticMesh)
        else
            body = component(actor, "/Script/ProceduralMeshComponent.ProceduralMeshComponent", zero, valid)
            createBody(body, model)
        end
        local finish = originalMesh:GetMaterial(0)
        if not valid(finish) then error("Original board material unavailable") end
        body:SetMaterial(0, finish)
        local fill = lighting.fill(scene, actor, location, vector(0, 80, 37), 166, 0.33, 132)
        lighting.apply(body, originalMesh, fill)
        scene.log("Multiplayer board uses " .. finish:GetFullName())
        local meshes = { glass = load(glassAsset, valid), glassMaterial = load(glassMaterial, valid),
            liquid = load(liquidAsset, valid), playerLiquid = load(playerLiquid, valid),
            opponentLiquid = load(opponentLiquid, valid),
            tube = vector(-20, 0, 0), liquidOffset = vector(-20, 1, -19.5), bubbleOffset = vector(-20, 1, -19.5) }
        local aligned, tube, liquid = pcall(function()
            if valid(source.SM_BoardTube_Left) and valid(source.LiquidMesh_Left) then
                return componentOffset(originalMesh, source.SM_BoardTube_Left),
                    componentOffset(originalMesh, source.LiquidMesh_Left)
            end
        end)
        if aligned and tube and liquid and math.abs(liquid.Z + 19.5) < 5 then
            meshes.tube, meshes.liquidOffset = tube, liquid
        end
        local okOffset, offset = pcall(function()
            if valid(source.BubbleFX_Left) then return componentOffset(originalMesh, source.BubbleFX_Left) end
        end)
        if okOffset and offset then
            meshes.bubbleOffset = offset
            scene.log(("Original board bubble anchor %.2f %.2f %.2f"):format(offset.X, offset.Y, offset.Z))
        end
        local loaded, bubbles = pcall(load, bubbleAsset, valid)
        if loaded then meshes.bubbles = bubbles end
        local gauges = {}
        for index, lane in ipairs(model.lanes) do gauges[index] = addGauge(actor, lane[2], meshes, valid) end
        actor:SetActorScale3D(scale)
        return { actor = actor, model = model, count = count, location = location, rotation = rotation,
            scale = scale, gauges = gauges, materials = meshes, amount = 0 }
    end)
    if not ok then
        pcall(function() actor:K2_DestroyActor() end)
        error(result)
    end
    scene.actors[#scene.actors + 1] = actor
    scene.log(("Multiplayer %d-seat board mounted at %.2f %.2f %.2f"):
        format(count, location.X, location.Y, location.Z))
    if result.gauges[1].bubbles then scene.log("Original board bubble system attached") end
    return result
end

function board.hide(object)
    if object.visible then
        object.actor:SetActorHiddenInGame(true)
        object.visible = false
    end
end

local function faceCamera(object, camera)
    if object.baseRotation then return object.baseRotation end
    local eye = camera:GetCameraLocation()
    local rotation = copyRotation(object.rotation)
    local _, front = axes(rotation)
    local dx, dy = eye.X - object.location.X, eye.Y - object.location.Y
    if dx * front.X + dy * front.Y < 0 then rotation.Yaw = rotation.Yaw + 180 end
    object.baseRotation = rotation
    return rotation
end

local function bounds(project, transform, left, right, zLow, zHigh, depth)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, x in ipairs({ left, right }) do
        for _, z in ipairs({ zLow, zHigh }) do
            local p = project(transform(x, depth, z))
            if not p then return nil end
            x0, y0, x1, y1 = math.min(x0, p.x), math.min(y0, p.y), math.max(x1, p.x), math.max(y1, p.y)
        end
    end
    if x1 <= 0 or y1 <= 0 or x0 >= 1920 or y0 >= 1080 then return nil end
    return { x = x0, y = y0, width = x1 - x0, height = y1 - y0 }
end

local function applyGauges(object, seats, reading, valid, now)
    for index, seat in ipairs(seats) do
        local id = seat.player.id
        local gauge = object.gauges[index]
        local cap = math.max(1, reading.caps[id] or seat.player.cap or 1)
        local target = math.max(0, math.min(1, (reading.values[id] or 0) / cap))
        if gauge.id ~= id then
            local stock = seat.heading == "YOU" and object.materials.playerLiquid or object.materials.opponentLiquid
            local ok, material = pcall(function()
                return gauge.component:CreateDynamicMaterialInstance(0, stock, FName("None"))
            end)
            gauge.material = ok and valid(material) and material or nil
            if not gauge.material then gauge.component:SetMaterial(0, stock) end
            if valid(gauge.bubbles) and gauge.bubbles.SetVariableLinearColor then
                local color = seat.heading == "YOU" and { R = .56, G = 1, B = .84, A = 1 } or
                    { R = 1, G = .59, B = .82, A = 1 }
                gauge.bubbles:SetVariableLinearColor(FName("User.BubbleColor"), color)
            end
            gauge.id = id
            gauge.ratio = nil
        end
        if gauge.target ~= target then
            gauge.from, gauge.target, gauge.changedAt = gauge.ratio or target, target, now
        end
        local entry = reading.queue and reading.queue[reading.index]
        local duration = entry and entry.id == id and entry.interval or 0.14
        local t = math.min(1, math.max(0, (now - gauge.changedAt) / duration))
        local ratio = gauge.from + (gauge.target - gauge.from) * (t * t * (3 - 2 * t))
        if gauge.ratio ~= ratio then
            gauge.component:SetRelativeScale3D(vector(1, 1, math.max(0.001, ratio)))
            gauge.component:SetVisibility(ratio > 0, false)
            if gauge.material then
                gauge.material:SetScalarParameterValue(FName("Fill"), ratio)
                gauge.material:SetScalarParameterValue(FName("SurfaceHeight"), ratio * liquidHeight)
            end
            if valid(gauge.bubbles) then
                local fx, visible = gauge.bubbles, ratio > 0
                fx:SetVariableFloat(FName("User.SurfaceHeight"), gauge.bubbleBase + ratio * liquidHeight)
                fx:SetVariableFloat(FName("User.SpawnRate"), visible and 10 or 0)
                if gauge.bubblesVisible ~= visible then
                    fx:SetVisibility(visible, false)
                    if visible and fx.Activate then fx:Activate(true) end
                    if not visible and fx.Deactivate then fx:Deactivate() end
                    gauge.bubblesVisible = visible
                end
            end
            gauge.ratio = ratio
        end
    end
end

function board.frame(object, camera, project, valid, seats, reading, hover, canFlip, kick, now)
    local elapsed = math.min(0.05, math.max(0, now - (object.lastFrame or now)))
    object.lastFrame = now
    local target = hover and canFlip and 1 or 0
    local delta = elapsed / 0.26
    local amount = object.amount
    object.amount = target > amount and math.min(target, amount + delta) or math.max(target, amount - delta)
    local base = faceCamera(object, camera)
    local eased = object.amount * object.amount * (3 - 2 * object.amount)
    local rotation = { Pitch = base.Pitch + kick * 1.5, Yaw = base.Yaw + 180 * eased, Roll = base.Roll + kick * 0.75 }
    local position = vector(object.location.X, object.location.Y, object.location.Z + kick * 0.25)
    if object.drawAmount ~= object.amount or object.drawKick ~= kick then
        object.actor:K2_SetActorLocationAndRotation(position, rotation, false, {}, true)
        object.drawAmount, object.drawKick = object.amount, kick
    end
    local model = object.model
    local idle = transformed(object.location, base, object.scale)
    local hit = bounds(project, idle, -model.edge, model.edge, -25.2, 25.2, 0)
    if not hit then board.hide(object); return nil end
    if not object.visible then object.actor:SetActorHiddenInGame(false); object.visible = true end
    applyGauges(object, seats, reading, valid, now)
    local transform = transformed(position, rotation, object.scale)
    local frame = { hit = hit, lanes = {}, gauges = {}, amount = object.amount }
    if eased < 0.39 then
        local halfWidth, bottom = 7.4, -13.4
        local scoreTransform = transform
        if object.count == 2 then
            -- Keep both scores inside the stock black insets, clear of their wooden lower edges.
            halfWidth, bottom = 6.6, -4.5
            if kick ~= 0 then
                scoreTransform = transformed(object.location, { Pitch = base.Pitch, Yaw = rotation.Yaw, Roll = base.Roll }, object.scale)
            end
        end
        for index, seat in ipairs(seats) do
            local x = model.lanes[index][1]
            local lane = bounds(project, scoreTransform, x - halfWidth, x + halfWidth, bottom, 18, 3.4)
            if lane then
                local soul = seat.player.soulKey and bounds(project, transform, x - 5.8, x + 5.8, -24.2, -13.4, 3.4)
                frame.lanes[index] = { area = lane, soul = soul, heading = seat.heading, player = seat.player }
            end
            local gauge, offset = object.gauges[index], object.materials.liquidOffset
            if gauge.ratio and gauge.ratio > 0 then
                local fill = bounds(project, transform, gauge.x - tubeRadius, gauge.x + tubeRadius,
                    offset.Z, offset.Z + gauge.ratio * liquidHeight, offset.Y)
                if fill then frame.gauges[index] = { area = fill, own = seat.heading == "YOU" } end
            end
        end
    elseif eased > 0.62 then
        frame.menu = bounds(project, transform, -model.menuHalf, model.menuHalf, -18.4, 18.4, -2.25)
    end
    return frame
end

return board
