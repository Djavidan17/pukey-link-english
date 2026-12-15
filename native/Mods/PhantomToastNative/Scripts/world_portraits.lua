local portraits = {}
local materialPath = "/Game/Bacchus/Art/Shared/BaseMaterial/BaseM_UnLitMasked_RemovePostProcess"

local function vector(x, y, z)
    return { X = x, Y = y, Z = z }
end

local function create(scene, seat, face, tableMat, load, walking)
    local valid = scene.valid
    local pivot = walking or scene.fam.PaperFlipbook_Front:K2_GetComponentLocation()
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
        if walking then height = math.min(174, 145 / face.aspect) end
        local halfWidth = height * face.aspect / 2
        local top = walking and (height-94) or math.min(height * 0.7, 102)
        local offset,headZ=0,top
        if face.bounds and not walking then
            -- Scale the visible silhouette once per take. Keep the entire
            -- source canvas so arms and particles can leave the sampled box.
            local b=face.bounds
            local aspect=face.aspect*b.w/b.h
            local visible=math.min(side and 145 or 160,(side and 128 or 143)/aspect)
            height=visible/b.h
            halfWidth=height*face.aspect*.5
            offset=halfWidth*(1-2*b.x)
            headZ=side and 102 or 111
            top=headZ+b.top*height
        end
        head = vector(base.X, base.Y, base.Z + headZ)
        -- Retain the foreground dimensions, excluding transparent/green padding.
        head.height = height * (face.bounds and not walking and face.bounds.h or 1)
        head.width = halfWidth * 2 * (face.bounds and not walking and face.bounds.w or 1)
        local bottom = top - height
        local normal = vector(-1, 0, 0)
        mesh:CreateMeshSection_LinearColor(0,
            { vector(0, offset-halfWidth, bottom), vector(0, offset-halfWidth, top),
              vector(0, offset+halfWidth, top), vector(0, offset+halfWidth, bottom) },
            { 0, 2, 1, 0, 3, 2 }, { normal, normal, normal, normal },
            { { X = 0, Y = 1 }, { X = 0, Y = 0 }, { X = 1, Y = 0 }, { X = 1, Y = 1 } },
            {}, {}, {}, {}, {}, false, false)
        if mesh:GetNumSections() < 1 then error("Portrait plane has no render section") end
        local baseMaterial = load(face.chroma and "/Game/Bacchus/Art/Character/Fam/MI_Fam_Movie" or materialPath, valid)
        if not valid(baseMaterial) or not baseMaterial:IsA("/Script/Engine.MaterialInterface") then
            error("Invalid portrait material")
        end
        local material = mesh:CreateDynamicMaterialInstance(0, baseMaterial, FName("None"))
        if not valid(material) then error("Portrait mask material unavailable") end
        if face.chroma then
            material:SetScalarParameterValue(FName("UseTexture01"),0)
            material:SetScalarParameterValue(FName("UseMouthOverlay"),0)
            material:SetTextureParameterValue(FName("Texture00"),face.texture)
        else
            material:SetTextureParameterValue(FName("Texture"), face.texture)
            material:SetScalarParameterValue(FName("UseFimToneMapInverse"), 0)
        end
    end)
    if not ok then
        pcall(function() actor:K2_DestroyActor() end)
        error(reason)
    end
    return actor, head
end

portraits.still = create

function portraits.walker(scene,face,base,yaw,load)
    return create(scene, "", face, {Z=base.Z,yaw=yaw},load,base)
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
