local tableModel = {}
local lighting = require("world_light")
local halfSize, cupMatWidth, cupMatDepth = 94, 156, 42
local towardPlayer = 24

local function vec(x, y, z) return { X = x, Y = y, Z = z } end

local function geometry(size, legHeight)
    local vertices, triangles, normals, uv, colors = {}, {}, {}, {}, {}
    local function quad(a, b, c, d, nx, ny, nz, tint)
        local first = #vertices
        local coords = { { X = .23, Y = .12 }, { X = .49, Y = .12 },
            { X = .49, Y = .91 }, { X = .23, Y = .91 } }
        for i, p in ipairs({ a, b, c, d }) do
            vertices[#vertices + 1], normals[#normals + 1], uv[#uv + 1] = p, vec(nx, ny, nz), coords[i]
            colors[#colors + 1] = { R = tint, G = tint, B = tint, A = 1 }
        end
        for _, i in ipairs({ 0, 2, 1, 0, 3, 2 }) do triangles[#triangles + 1] = first + i end
    end
    local function box(x, y, high, low, halfX, halfY, lowerX, lowerY, shade)
        local a,b,c,d = vec(x-halfX,y-halfY,high), vec(x+halfX,y-halfY,high),
            vec(x+halfX,y+halfY,high), vec(x-halfX,y+halfY,high)
        local e,f,g,h = vec(x-lowerX,y-lowerY,low), vec(x+lowerX,y-lowerY,low),
            vec(x+lowerX,y+lowerY,low), vec(x-lowerX,y+lowerY,low)
        quad(a,b,c,d,0,0,1,shade)
        quad(e,h,g,f,0,0,-1,shade*.58)
        quad(e,f,b,a,0,-1,0,shade*.81)
        quad(f,g,c,b,1,0,0,shade*.74)
        quad(g,h,d,c,0,1,0,shade*.76)
        quad(h,e,a,d,-1,0,0,shade*.82)
    end
    -- A beveled top, square apron, and four tapered wooden legs.
    box(0,0,0,-2.5,size-1.5,size-1.5,size,size,0.82)
    box(0,0,-2.5,-8,size,size,size-0.8,size-0.8,0.68)
    box(0,0,-8,-15,size-5,size-5,size-7,size-7,0.57)
    for _, x in ipairs({ -size+15, size-15 }) do
        for _, y in ipairs({ -size+15, size-15 }) do
            box(x,y,-10,-legHeight,5.5,5.5,3.7,3.7,0.65)
        end
    end
    return vertices, triangles, normals, uv, colors
end

local function add(actor, class, at, valid)
    local transform = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 },
        Translation = at, Scale3D = vec(1, 1, 1) }
    local instance = actor:AddComponentByClass(StaticFindObject(class), false, transform, false)
    if not valid(instance) then error("Could not add square-table component " .. class) end
    instance:SetMobility(2)
    instance:SetCollisionEnabled(0)
    return instance
end

function tableModel.open(scene, stockMat, bar)
    local valid = scene.valid
    local size, angle = halfSize, stockMat.yaw
    local forwardX, forwardY = stockMat.lateralY, -stockMat.lateralX
    local top = stockMat.Z - 0.32
    local origin = vec(stockMat.X - forwardX * towardPlayer, stockMat.Y - forwardY * towardPlayer, top)
    local actor = scene.world:SpawnActor(StaticFindObject("/Script/Engine.StaticMeshActor"), origin,
        { Pitch = 0, Yaw = angle, Roll = 0 })
    if not valid(actor) then error("Could not spawn square table") end
    local ok, failure = pcall(function()
        actor:SetActorEnableCollision(false)
        actor.StaticMeshComponent:SetMobility(2)
        local surface = add(actor, "/Script/ProceduralMeshComponent.ProceduralMeshComponent", vec(0,0,0), valid)
        local legHeight = math.max(62, math.min(125, top - bar:K2_GetActorLocation().Z))
        local vertices, triangles, normals, uvs, colors = geometry(size, legHeight)
        surface:CreateMeshSection_LinearColor(0, vertices, triangles, normals, uvs,
            {}, {}, {}, colors, {}, false, false)
        if surface:GetNumSections() < 1 then error("Square tabletop has no render section") end
        local originalTable = bar.StaticMeshComponent
        local wood = originalTable:GetMaterial(0)
        if not valid(wood) then error("Original tabletop material unavailable") end
        surface:SetMaterial(0, wood)
        local fill = lighting.fill(scene, actor, origin, vec(-56, 0, 95), 200, 0.35, 46)
        lighting.apply(surface, originalTable, fill)

        local original = stockMat.actor.StaticMeshComponent
        local cloth = original:GetMaterial(0)
        if not valid(cloth) then error("Original table mat material unavailable") end
        local pad = add(actor, "/Script/Engine.StaticMeshComponent", vec(0, 0, 0.32), valid)
        pad:SetStaticMesh(original.StaticMesh)
        pad:SetMaterial(0, cloth)
        pad:SetRelativeScale3D(vec(cupMatDepth / 792, cupMatWidth / 2160, 1))
        lighting.apply(pad, original, fill)
        scene.log("Square table uses " .. wood:GetFullName() .. " and " .. cloth:GetFullName())
    end)
    if not ok then
        pcall(function() actor:K2_DestroyActor() end)
        error(failure)
    end
    return { actor = actor, forwardX = forwardX, forwardY = forwardY, moves = {}, added = {}, hidden = {},
        row = { X = origin.X, Y = origin.Y, Z = stockMat.Z,
            halfWidth = cupMatWidth / 2, halfDepth = cupMatDepth / 2,
            lateralX = stockMat.lateralX, lateralY = stockMat.lateralY } }
end

local sceneryMeshes = {
    SM_cakestand_object = "stand",
    Book_wldobay_Mid = "book", Book_wldodgk_Mid = "book", Book_wleheey_Mid = "book", Book_wleidix_Mid = "book",
    SM_Dice = "dice", SM_Dices_DND_D20 = "dice",
    SM_Candle1 = "candle", SM_Candle2 = "candle", SM_Candle7 = "candle",
    SM_Parchment = "small", SM_forceps_01 = "small", SM_forceps_02 = "small",
    SM_bottle_object = "small", SM_Goblet1 = "small"
}

local function meshKind(component, valid)
    local mesh = valid(component) and component.StaticMesh
    if not valid(mesh) then return nil end
    local name = mesh:GetFullName():match("/([^/.]+)%.[^/]+$")
    if sceneryMeshes[name] then return sceneryMeshes[name] end
    local material = component:GetMaterial(0)
    if valid(material) then
        local name = material:GetFullName()
        if name:find("MI_SRS_Prop_ItemStand1", 1, true) then return "stand" end
        if name:find("MI_SRS_Prop_Book_", 1, true) then return "book" end
    end
end

local function moveActor(tabletop, actor, location, valid)
    local root = actor.RootComponent
    if not valid(root) then return end
    local position = actor:K2_GetActorLocation()
    local record = { actor = actor, root = root, location = vec(position.X, position.Y, position.Z),
        mobility = root.Mobility }
    tabletop.moves[#tabletop.moves + 1] = record
    if root.Mobility ~= 2 then root:SetMobility(2) end
    actor:K2_SetActorLocation(location, false, {}, true)
end

function tableModel.arrange(scene, tabletop, stockMat, belongsToWorld)
    local row, valid = tabletop.row, scene.valid
    local fx, fy = tabletop.forwardX, tabletop.forwardY
    local lx, ly = row.lateralX, row.lateralY
    local groups = { stand = {}, book = {}, dice = {}, candle = {}, small = {} }
    local seen = {}
    local function collect(actor, component, kind)
        if not kind or not belongsToWorld(actor, scene.world, valid) or actor.bHidden then return end
        local address = actor:GetAddress()
        if seen[address] then return end
        local center, extent = {}, {}
        actor:GetActorBounds(false, center, extent, false)
        center = center.Z and center or actor:K2_GetActorLocation()
        local x, y = center.X - stockMat.X, center.Y - stockMat.Y
        local depth, lateral = x * fx + y * fy, x * lx + y * ly
        local base = center.Z - (extent.Z or 0)
        local decor = kind == "book" or kind == "stand"
        if math.abs(depth) < 67 and math.abs(lateral) < (decor and 185 or 148) and
            base > row.Z - (decor and 50 or 20) and base < row.Z + 55 then
            local group = groups[kind]
            group[#group + 1] = { actor = actor, component = component, center = center, lateral = lateral,
                base = base, companions = {} }
            seen[address] = true
        end
    end
    for _, actor in ipairs(FindAllOf("StaticMeshActor") or {}) do
        if valid(actor) then
            local component = actor.StaticMeshComponent
            collect(actor, component, meshKind(component, valid))
        end
    end
    for _, component in ipairs(FindAllOf("StaticMeshComponent") or {}) do
        if valid(component) then collect(component:GetOwner(), component, meshKind(component, valid)) end
    end
    for _, actor in ipairs(FindAllOf("BP_LPCandle_C") or {}) do collect(actor, nil, "candle") end

    local function nearestGroup(group, point, radius)
        local closest, nearest = nil, radius * radius
        for _, entry in ipairs(group) do
            local distance = (entry.center.X - point.X)^2 + (entry.center.Y - point.Y)^2
            if distance < nearest then closest, nearest = entry, distance end
        end
        return closest
    end
    for _, entry in ipairs(groups.book) do
        local stack = nearestGroup(groups.stand, entry.center, 21)
        if stack then stack.companions[#stack.companions + 1] = entry.actor
        else groups.stand[#groups.stand + 1] = entry end
    end
    for _, actor in ipairs(FindAllOf("PaperFlipbookActor") or {}) do
        if belongsToWorld(actor, scene.world, valid) and valid(actor.RenderComponent) then
            local clip = actor.RenderComponent:GetFlipbook()
            if valid(clip) and clip:GetFullName():find("PF_FIRE_A_TYPEA_LOOP", 1, true) then
                local point = actor:K2_GetActorLocation()
                local candle = nearestGroup(groups.candle, point, 18)
                if candle and point.Z > candle.base and point.Z < candle.base + 55 then
                    candle.companions[#candle.companions + 1] = actor
                end
            end
        end
    end

    local corners = { { 52, -51 }, { 52, 51 }, { -52, -51 }, { -52, 51 } }
    local counts = { 0, 0, 0, 0 }
    local function place(entry, corner)
        local depth, lateral = table.unpack(corners[corner])
        local index = counts[corner]
        counts[corner] = index + 1
        depth = depth + (depth > 0 and -1 or 1) * (index % 3) * 12
        lateral = lateral + (lateral > 0 and -1 or 1) * (index // 3) * 10
        local x = row.X + fx * depth + lx * lateral - entry.center.X
        local y = row.Y + fy * depth + ly * lateral - entry.center.Y
        for _, actor in ipairs({ entry.actor, table.unpack(entry.companions) }) do
            local position = actor:K2_GetActorLocation()
            moveActor(tabletop, actor, vec(position.X + x, position.Y + y, position.Z), valid)
        end
    end
    for _, name in ipairs({ "stand", "candle", "dice", "small" }) do
        local group = groups[name]
        table.sort(group, function(a, b) return a.lateral < b.lateral end)
        for _, entry in ipairs(group) do
            if name == "stand" and entry.lateral < 0 then
                for _, actor in ipairs({ entry.actor, table.unpack(entry.companions) }) do
                    tabletop.hidden[#tabletop.hidden + 1] = { actor = actor, hidden = actor.bHidden == true }
                    actor:SetActorHiddenInGame(true)
                end
            else
                local corner = entry.lateral < 0 and 3 or 4
                if counts[3] ~= counts[4] then corner = counts[3] < counts[4] and 3 or 4 end
                if name == "stand" and counts[2] == 0 then corner = 2 end
                place(entry, corner)
            end
        end
    end
    local die = groups.dice[1]
    if die and valid(die.component) then
        for corner, count in ipairs(counts) do
            if count == 0 and corner ~= 1 then
                local depth, lateral = table.unpack(corners[corner])
                local source = die.component
                local z = row.Z + source:K2_GetComponentLocation().Z - die.base
                local position = vec(row.X + fx * depth + lx * lateral, row.Y + fy * depth + ly * lateral, z)
                local actor = scene.world:SpawnActor(StaticFindObject("/Script/Engine.StaticMeshActor"),
                    position, source:K2_GetComponentRotation())
                if valid(actor) then
                    tabletop.added[#tabletop.added + 1] = actor
                    actor:SetActorEnableCollision(false)
                    actor.StaticMeshComponent:SetMobility(2)
                    actor.StaticMeshComponent:SetStaticMesh(source.StaticMesh)
                    for slot = 0, source:GetNumMaterials() - 1 do
                        actor.StaticMeshComponent:SetMaterial(slot, source:GetMaterial(slot))
                    end
                    actor:SetActorScale3D(source:K2_GetComponentScale())
                    counts[corner] = 1
                end
            end
        end
    end
    local position = scene.fam:K2_GetActorLocation()
    local lateral = (position.X - stockMat.X) * lx + (position.Y - stockMat.Y) * ly
    local shift = 8
    moveActor(tabletop, scene.fam,
        vec(position.X + fx * shift - lx * lateral, position.Y + fy * shift - ly * lateral, position.Z), valid)
    scene.log(("Original tabletop decor by corner: %d, %d, %d, %d"):format(table.unpack(counts)))
end

function tableModel.restore(tabletop, valid)
    for _, actor in ipairs(tabletop.added) do
        if valid(actor) then pcall(function() actor:K2_DestroyActor() end) end
    end
    for index = #tabletop.moves, 1, -1 do
        local record = tabletop.moves[index]
        if valid(record.actor) and valid(record.root) then
            pcall(function() record.actor:K2_SetActorLocation(record.location, false, {}, true) end)
            if record.mobility ~= 2 then pcall(function() record.root:SetMobility(record.mobility) end) end
        end
    end
    for _, record in ipairs(tabletop.hidden) do
        if valid(record.actor) then pcall(function() record.actor:SetActorHiddenInGame(record.hidden) end) end
    end
end

return tableModel
