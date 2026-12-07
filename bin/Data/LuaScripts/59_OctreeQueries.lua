require "LuaScripts/Utilities/Sample"

local QUERY_SPHERE = 0
local QUERY_BOX = 1
local QUERY_FRUSTUM = 2
local QUERY_RAY = 3
local NUM_QUERY_MODES = 4

local MASK_MUSHROOM = 1
local MASK_BOX = 2
local MASK_GROUND = 4
local MASK_LABEL = 8

local QUERY_MASKS = {MASK_MUSHROOM + MASK_BOX, MASK_MUSHROOM, MASK_BOX}
local QUERY_MASK_NAMES = {"mushrooms and boxes", "mushrooms only", "boxes only"}

local VIEW_MASKS = {DEFAULT_VIEWMASK, DEFAULT_VIEWMASK - MASK_MUSHROOM, DEFAULT_VIEWMASK - MASK_BOX}
local VIEW_MASK_NAMES = {"everything", "everything but mushrooms", "everything but boxes"}

local QUERY_MODE_NAMES = {"SphereOctreeQuery", "BoxOctreeQuery", "FrustumOctreeQuery", "RayOctreeQuery (all hits)"}

local queryResult = {}
local mushrooms = {}
local probeCameraNode = nil
local maskedLight = nil
local globalZone = nil
local statusText = nil
local probePosition = Vector3(0.0, 0.0, 0.0)
local probeRay = Ray()
local queryMode = QUERY_SPHERE
local probeSize = 6.0
local queryMaskIndex = 1
local viewMaskIndex = 1
local lightMaskLimited = false
local drawDistanceLimited = false

function Start()
    SampleStart()
    CreateScene()
    CreateUI()
    SetupViewport()
    SubscribeToEvents()
    SampleInitMouseMode(MM_RELATIVE)
end

function CreateScene()
    scene_ = Scene()
    scene_:CreateComponent("Octree")
    scene_:CreateComponent("DebugRenderer")

    local zoneNode = scene_:CreateChild("GlobalZone")
    globalZone = zoneNode:CreateComponent("Zone")
    globalZone.boundingBox = BoundingBox(-1000.0, 1000.0)
    globalZone.ambientColor = Color(0.25, 0.25, 0.28)
    globalZone.fogColor = Color(0.6, 0.65, 0.7)
    globalZone.fogStart = 40.0
    globalZone.fogEnd = 120.0
    globalZone.fogHeight = -1.0
    globalZone.fogHeightScale = 0.7

    local priorityZoneNode = scene_:CreateChild("PriorityZone")
    priorityZoneNode.position = Vector3(35.0, 0.0, 35.0)
    local priorityZone = priorityZoneNode:CreateComponent("Zone")
    priorityZone.boundingBox = BoundingBox(Vector3(-10.0, -1.0, -10.0), Vector3(10.0, 20.0, 10.0))
    priorityZone.priority = 1
    priorityZone.ambientColor = Color(0.6, 0.3, 0.1)
    priorityZone.fogColor = Color(0.6, 0.65, 0.7)
    priorityZone.fogStart = 40.0
    priorityZone.fogEnd = 120.0

    local zoneLabelNode = priorityZoneNode:CreateChild("Label")
    zoneLabelNode.position = Vector3(0.0, 6.0, 0.0)
    local zoneLabel = zoneLabelNode:CreateComponent("Text3D")
    zoneLabel.text = "Zone with priority 1"
    zoneLabel:SetFont(cache:GetResource("Font", "Fonts/Anonymous Pro.ttf"), 40)
    zoneLabel:SetAlignment(HA_CENTER, VA_CENTER)
    zoneLabel.faceCameraMode = FC_ROTATE_XYZ
    zoneLabel.viewMask = MASK_LABEL

    local lightNode = scene_:CreateChild("DirectionalLight")
    lightNode.direction = Vector3(0.6, -1.0, 0.8)
    local light = lightNode:CreateComponent("Light")
    light.lightType = LIGHT_DIRECTIONAL
    light.color = Color(0.7, 0.7, 0.7)
    light.castShadows = true
    light.shadowBias = BiasParameters(0.00025, 0.5)
    light.shadowCascade = CascadeParameters(10.0, 50.0, 200.0, 0.0, 0.8)

    local maskedLightNode = scene_:CreateChild("MaskedLight")
    maskedLightNode.position = Vector3(0.0, 6.0, 0.0)
    maskedLight = maskedLightNode:CreateComponent("Light")
    maskedLight.lightType = LIGHT_POINT
    maskedLight.range = 30.0
    maskedLight.color = Color(1.5, 0.2, 0.2)

    local planeNode = scene_:CreateChild("Plane")
    planeNode.scale = Vector3(120.0, 1.0, 120.0)
    local planeObject = planeNode:CreateComponent("StaticModel")
    planeObject.model = cache:GetResource("Model", "Models/Plane.mdl")
    planeObject.material = cache:GetResource("Material", "Materials/StoneTiled.xml")
    planeObject.viewMask = MASK_GROUND

    local NUM_MUSHROOMS = 400
    for i = 1, NUM_MUSHROOMS do
        local mushroomNode = scene_:CreateChild("Mushroom")
        mushroomNode.position = Vector3(Random(100.0) - 50.0, 0.0, Random(100.0) - 50.0)
        mushroomNode.rotation = Quaternion(0.0, Random(360.0), 0.0)
        mushroomNode:SetScale(0.6 + Random(1.4))
        local mushroom = mushroomNode:CreateComponent("StaticModel")
        mushroom.model = cache:GetResource("Model", "Models/Mushroom.mdl")
        mushroom.material = cache:GetResource("Material", "Materials/Mushroom.xml")
        mushroom.castShadows = true
        mushroom.viewMask = MASK_MUSHROOM
        mushroom.lightMask = MASK_MUSHROOM
        table.insert(mushrooms, mushroom)
    end

    local NUM_BOXES = 60
    for i = 1, NUM_BOXES do
        local boxNode = scene_:CreateChild("Box")
        local size = 1.0 + Random(2.0)
        boxNode.position = Vector3(Random(100.0) - 50.0, size * 0.5, Random(100.0) - 50.0)
        boxNode.rotation = Quaternion(0.0, Random(360.0), 0.0)
        boxNode:SetScale(size)
        local box = boxNode:CreateComponent("StaticModel")
        box.model = cache:GetResource("Model", "Models/Box.mdl")
        box.material = cache:GetResource("Material", "Materials/Stone.xml")
        box.castShadows = true
        box.viewMask = MASK_BOX
        box.lightMask = MASK_BOX
    end

    local NUM_WALLS = 6
    for i = 0, NUM_WALLS - 1 do
        local wallNode = scene_:CreateChild("Wall")
        local angle = i * 360.0 / NUM_WALLS
        wallNode.position = Vector3(Sin(angle) * 22.0, 4.0, Cos(angle) * 22.0)
        wallNode.rotation = Quaternion(0.0, angle, 0.0)
        wallNode.scale = Vector3(14.0, 8.0, 1.0)
        local wall = wallNode:CreateComponent("StaticModel")
        wall.model = cache:GetResource("Model", "Models/Box.mdl")
        wall.material = cache:GetResource("Material", "Materials/Stone.xml")
        wall.castShadows = true
        wall.occluder = true
        wall.viewMask = MASK_BOX
        wall.lightMask = MASK_BOX
    end

    probeCameraNode = scene_:CreateChild("ProbeCamera")
    local probeCamera = probeCameraNode:CreateComponent("Camera")
    probeCamera.fov = 50.0
    probeCamera.nearClip = 0.5
    probeCamera.farClip = 20.0

    cameraNode = scene_:CreateChild("Camera")
    local camera = cameraNode:CreateComponent("Camera")
    camera.farClip = 200.0
    cameraNode.position = Vector3(0.0, 30.0, -45.0)
    pitch = 35.0
    cameraNode.rotation = Quaternion(pitch, yaw, 0.0)
end

function CreateUI()
    local font = cache:GetResource("Font", "Fonts/Anonymous Pro.ttf")

    local cursor = ui.root:CreateChild("Cursor")
    cursor:SetStyleAuto(cache:GetResource("XMLFile", "UI/DefaultStyle.xml"))
    ui.cursor = cursor
    cursor:SetPosition(graphics.width / 2, graphics.height / 2)

    local instructionText = ui.root:CreateChild("Text")
    instructionText.text =
        "WASD to move, RMB to rotate view, the cursor places the query probe\n"..
        "Tab query type, mouse wheel probe size, M query view mask\n"..
        "V camera view mask, N red light mask, G mushroom draw distance\n"..
        "PageUp / PageDown LOD bias, H height fog, 7 occlusion, Space debug geometry"
    instructionText:SetFont(font, 13)
    instructionText.textAlignment = HA_CENTER
    instructionText.horizontalAlignment = HA_CENTER
    instructionText.verticalAlignment = VA_BOTTOM
    instructionText:SetPosition(0, -20)

    statusText = ui.root:CreateChild("Text")
    statusText:SetFont(font, 13)
    statusText:SetPosition(10, 10)
end

function SetupViewport()
    local viewport = Viewport:new(scene_, cameraNode:GetComponent("Camera"))
    renderer:SetViewport(0, viewport)
end

function SubscribeToEvents()
    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("PostRenderUpdate", "HandlePostRenderUpdate")
end

function MoveCamera(timeStep)
    ui.cursor.visible = not input:GetMouseButtonDown(MOUSEB_RIGHT)

    if ui.focusElement ~= nil then
        return
    end

    local MOVE_SPEED = 20.0
    local MOUSE_SENSITIVITY = 0.1

    if not ui.cursor.visible then
        local mouseMove = input.mouseMove
        yaw = yaw + MOUSE_SENSITIVITY * mouseMove.x
        pitch = pitch + MOUSE_SENSITIVITY * mouseMove.y
        pitch = Clamp(pitch, -90.0, 90.0)
        cameraNode.rotation = Quaternion(pitch, yaw, 0.0)
    end

    if input:GetKeyDown(KEY_W) then
        cameraNode:Translate(Vector3.FORWARD * MOVE_SPEED * timeStep)
    end
    if input:GetKeyDown(KEY_S) then
        cameraNode:Translate(Vector3.BACK * MOVE_SPEED * timeStep)
    end
    if input:GetKeyDown(KEY_A) then
        cameraNode:Translate(Vector3.LEFT * MOVE_SPEED * timeStep)
    end
    if input:GetKeyDown(KEY_D) then
        cameraNode:Translate(Vector3.RIGHT * MOVE_SPEED * timeStep)
    end
end

function ReadSettingKeys()
    if ui.focusElement ~= nil then
        return
    end

    local camera = cameraNode:GetComponent("Camera")

    if input:GetKeyPress(KEY_TAB) then
        queryMode = (queryMode + 1) % NUM_QUERY_MODES
    end
    if input.mouseMoveWheel ~= 0 then
        probeSize = Clamp(probeSize + input.mouseMoveWheel, 1.0, 30.0)
    end
    if input:GetKeyPress(KEY_M) then
        queryMaskIndex = queryMaskIndex % #QUERY_MASKS + 1
    end
    if input:GetKeyPress(KEY_V) then
        viewMaskIndex = viewMaskIndex % #VIEW_MASKS + 1
        camera.viewMask = VIEW_MASKS[viewMaskIndex]
    end
    if input:GetKeyPress(KEY_N) then
        lightMaskLimited = not lightMaskLimited
        if lightMaskLimited then
            maskedLight.lightMask = MASK_BOX
        else
            maskedLight.lightMask = DEFAULT_LIGHTMASK
        end
    end
    if input:GetKeyPress(KEY_G) then
        drawDistanceLimited = not drawDistanceLimited
        local distance = 0.0
        if drawDistanceLimited then
            distance = 40.0
        end
        for i, mushroom in ipairs(mushrooms) do
            mushroom.drawDistance = distance
        end
    end
    if input:GetKeyPress(KEY_PAGEUP) then
        camera.lodBias = Min(camera.lodBias * 2.0, 16.0)
    end
    if input:GetKeyPress(KEY_PAGEDOWN) then
        camera.lodBias = Max(camera.lodBias * 0.5, 0.0625)
    end
    if input:GetKeyPress(KEY_H) then
        globalZone.heightFog = not globalZone.heightFog
    end
    if input:GetKeyPress(KEY_SPACE) then
        drawDebug = not drawDebug
    end
end

function UpdateProbe()
    if ui.cursor.visible then
        local pos = ui.cursorPosition
        local camera = cameraNode:GetComponent("Camera")
        local cameraRay = camera:GetScreenRay(pos.x / graphics.width, pos.y / graphics.height)
        probeRay = cameraRay
        local distance = cameraRay:HitDistance(Plane(Vector3.UP, Vector3.ZERO))
        if distance < M_INFINITY then
            probePosition = cameraRay.origin + cameraRay.direction * distance
        end
    end

    probeCameraNode.position = probePosition + Vector3(0.0, 2.0, 0.0)
    probeCameraNode:Yaw(30.0 * time.timeStep, TS_WORLD)
    probeCameraNode:GetComponent("Camera").farClip = probeSize * 3.0
end

function RunQuery()
    local octree = scene_:GetComponent("Octree")
    local viewMask = QUERY_MASKS[queryMaskIndex]
    local center = probePosition + Vector3(0.0, 0.5, 0.0)
    local results = nil

    if queryMode == QUERY_SPHERE then
        results = octree:GetDrawables(Sphere(center, probeSize), DRAWABLE_GEOMETRY, viewMask)
    elseif queryMode == QUERY_BOX then
        local halfSize = Vector3(probeSize, probeSize, probeSize)
        results = octree:GetDrawables(BoundingBox(center - halfSize, center + halfSize), DRAWABLE_GEOMETRY, viewMask)
    elseif queryMode == QUERY_FRUSTUM then
        results = octree:GetDrawables(probeCameraNode:GetComponent("Camera").frustum, DRAWABLE_GEOMETRY, viewMask)
    else
        results = octree:Raycast(probeRay, RAY_AABB, 250.0, DRAWABLE_GEOMETRY, viewMask)
    end

    queryResult = {}
    for i, result in ipairs(results) do
        table.insert(queryResult, result.drawable)
    end
end

function OnOff(value)
    if value then
        return "on"
    end
    return "off"
end

function UpdateStatus()
    local camera = cameraNode:GetComponent("Camera")
    local lightMaskName = "everything"
    if lightMaskLimited then
        lightMaskName = "boxes only"
    end
    local drawDistanceName = "unlimited"
    if drawDistanceLimited then
        drawDistanceName = "40"
    end

    statusText.text =
        QUERY_MODE_NAMES[queryMode + 1] .. " found " .. #queryResult .. " drawables (" ..
        QUERY_MASK_NAMES[queryMaskIndex] .. ")\n" ..
        "Camera view mask: " .. VIEW_MASK_NAMES[viewMaskIndex] .. "\n" ..
        "Red light mask: " .. lightMaskName .. "\n" ..
        "Mushroom draw distance: " .. drawDistanceName .. "\n" ..
        "LOD bias " .. camera.lodBias .. ", height fog " .. OnOff(globalZone.heightFog) ..
        ", occlusion " .. OnOff(renderer.maxOccluderTriangles > 0) .. "\n\n" ..
        "Rendered: " .. renderer:GetNumGeometries(true) .. " geometries, " .. renderer.numBatches .. " batches, " ..
        renderer:GetNumLights(true) .. " lights, " .. renderer:GetNumOccluders(true) .. " occluders"
end

function HandleUpdate(eventType, eventData)
    local timeStep = eventData["TimeStep"]:GetFloat()
    MoveCamera(timeStep)
    ReadSettingKeys()
    UpdateProbe()
    RunQuery()
    UpdateStatus()
end

function HandlePostRenderUpdate(eventType, eventData)
    local debug = scene_:GetComponent("DebugRenderer")
    local center = probePosition + Vector3(0.0, 0.5, 0.0)

    if queryMode == QUERY_SPHERE then
        debug:AddSphere(Sphere(center, probeSize), Color.CYAN, false)
    elseif queryMode == QUERY_BOX then
        local halfSize = Vector3(probeSize, probeSize, probeSize)
        debug:AddBoundingBox(BoundingBox(center - halfSize, center + halfSize), Color.CYAN, false)
    elseif queryMode == QUERY_FRUSTUM then
        debug:AddFrustum(probeCameraNode:GetComponent("Camera").frustum, Color.CYAN, false)
    else
        debug:AddLine(probeRay.origin + probeRay.direction * 2.0, probeRay.origin + probeRay.direction * 250.0, Color.CYAN, false)
    end

    for i, drawable in ipairs(queryResult) do
        debug:AddBoundingBox(drawable.worldBoundingBox, Color.YELLOW, false)
    end

    if drawDebug then
        renderer:DrawDebugGeometry(false)
    end
end
