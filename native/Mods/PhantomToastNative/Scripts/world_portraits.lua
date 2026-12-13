local portraits = {}
local materialPath = "/Game/Bacchus/Art/Shared/BaseMaterial/BaseM_UnLitMasked_RemovePostProcess"

local function vector(x, y, z)
    return { X = x, Y = y, Z = z }
end

local function create(scene, seat, face, tableMat, load)
    local valid = scene.valid
    local pivot = scene.fam.PaperFlipbook_Front:K2_GetComponentLocation()
    local side = scene.sidePoses[seat]
    local base = vector(pivot.X + (side and side.X or 0), pivot.Y + (side and side.Y or 0),
        tableMat.Z + (side and side.Z * 0.55 or 0))
    local rotation = { Pitch = 0, Yaw = tableMat.yaw + (side and side.yaw or 0), Roll = 0 }
    local actor = scene.world:SpawnActor(StaticFindObject("/Script/Engine.StaticMeshActor"), base, rotation)
    if not valid(actor) then error("Could not spawn portrait plane") end
    local head
    local ok, reason = pcall(function()
        actor:SetActorEnableCollision(false)
        actor.StaticMeshComponent:SetMobility(2)
        local mesh = actor:AddComponentByClass(StaticFindObject("/Script/ProceduralMeshComponent.ProceduralMeshComponent"),
            false, { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = vector(0, 0, 0),
                Scale3D = vector(1, 1, 1) }, false)
        if not valid(mesh) then error("Portrait render component unavailable") end
        mesh:SetMobility(2)
        mesh:SetCollisionEnabled(0)
        mesh:SetCastShadow(false)
        local height = math.min(side and 140 or 151, (side and 123 or 143) / face.aspect)
        local halfWidth = height * face.aspect / 2
        local top = math.min(height * 0.7, 102)
        head = vector(base.X, base.Y, base.Z + top)
        local bottom = top - height
        local normal = vector(-1, 0, 0)
        mesh:CreateMeshSection_LinearColor(0,
            { vector(0, -halfWidth, bottom), vector(0, -halfWidth, top),
              vector(0, halfWidth, top), vector(0, halfWidth, bottom) },
            { 0, 2, 1, 0, 3, 2 }, { normal, normal, normal, normal },
            { { X = 0, Y = 1 }, { X = 0, Y = 0 }, { X = 1, Y = 0 }, { X = 1, Y = 1 } },
            {}, {}, {}, {}, {}, false, false)
        if mesh:GetNumSections() < 1 then error("Portrait plane has no render section") end
        local material = mesh:CreateDynamicMaterialInstance(0, load(materialPath, valid), FName("None"))
        if not valid(material) then error("Portrait mask material unavailable") end
        material:SetTextureParameterValue(FName("Texture"), face.texture)
        material:SetScalarParameterValue(FName("UseFimToneMapInverse"), 0)
    end)
    if not ok then
        pcall(function() actor:K2_DestroyActor() end)
        error(reason)
    end
    return actor, head
end

function portraits.sync(scene, faces, tableMat, load)
    scene.portraitPlanes = scene.portraitPlanes or {}
    local planes, visible = scene.portraitPlanes, {}
    for seat, plane in pairs(planes) do
        if plane.face ~= faces[seat] or not scene.valid(plane.actor) then
            if scene.valid(plane.actor) then pcall(function() plane.actor:K2_DestroyActor() end) end
            planes[seat] = nil
        end
    end
    for seat, face in pairs(faces) do
        if not planes[seat] then
            local ok, actor, head = pcall(create, scene, seat, face, tableMat, load)
            if ok then
                planes[seat] = { actor = actor, face = face, head = head }
                scene.log("Custom portrait mounted in the bar at " .. seat)
            elseif scene.portraitPlaneError ~= actor then
                scene.portraitPlaneError = actor
                scene.log("Custom portrait unavailable, using original Fam: " .. tostring(actor))
            end
        end
        visible[seat] = planes[seat] ~= nil
    end
    return visible
end

return portraits
