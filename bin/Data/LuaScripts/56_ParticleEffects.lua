require "LuaScripts/Utilities/Sample"

local EMITTER_TYPES = {EMITTER_SPHERE, EMITTER_BOX, EMITTER_SPHEREVOLUME, EMITTER_CYLINDER, EMITTER_RING}
local EMITTER_TYPE_NAMES = {"Sphere", "Box", "SphereVolume", "Cylinder", "Ring"}
local FOUNTAIN_PARTICLES = 1500

local fountainEffect = nil
local orbitEffect = nil
local fountainEmitter = nil
local orbitEmitter = nil
local orbitPivot = nil
local statusText = nil
local galleryEmitters = {}
local emitterTypeIndex = 1
local gravityEnabled = true
local emitting = true
local burstsSpawned = 0
local burstsFinished = 0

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

    local zoneNode = scene_:CreateChild("Zone")
    local zone = zoneNode:CreateComponent("Zone")
    zone.boundingBox = BoundingBox(-1000.0, 1000.0)
    zone.ambientColor = Color(0.1, 0.1, 0.12)
    zone.fogColor = Color(0.02, 0.02, 0.04)
    zone.fogStart = 40.0
    zone.fogEnd = 100.0

    local lightNode = scene_:CreateChild("DirectionalLight")
    lightNode.direction = Vector3(0.4, -1.0, 0.6)
    local light = lightNode:CreateComponent("Light")
    light.lightType = LIGHT_DIRECTIONAL
    light.color = Color(0.3, 0.3, 0.35)

    local planeNode = scene_:CreateChild("Plane")
    planeNode.scale = Vector3(80.0, 1.0, 80.0)
    local planeObject = planeNode:CreateComponent("StaticModel")
    planeObject.model = cache:GetResource("Model", "Models/Plane.mdl")
    planeObject.material = cache:GetResource("Material", "Materials/StoneTiled.xml")

    CreateGalleryEmitter("Fire.xml", cache:GetResource("ParticleEffect", "Particle/Fire.xml"), Vector3(-10.0, 0.0, 10.0))
    CreateGalleryEmitter("SmokeStack.xml", cache:GetResource("ParticleEffect", "Particle/SmokeStack.xml"), Vector3(-5.0, 0.0, 10.0))
    CreateGalleryEmitter("Disco.xml", cache:GetResource("ParticleEffect", "Particle/Disco.xml"), Vector3(0.0, 0.0, 10.0))
    CreateGalleryEmitter("Dust.xml", cache:GetResource("ParticleEffect", "Particle/Dust.xml"), Vector3(5.0, 0.0, 10.0))

    fountainEffect = CreateFountainEffect()
    CreateGalleryEmitter("Built in code", fountainEffect, Vector3(10.0, 0.0, 10.0))
    fountainEmitter = galleryEmitters[#galleryEmitters]

    CreateOrbitingEmitter()

    cameraNode = scene_:CreateChild("Camera")
    local camera = cameraNode:CreateComponent("Camera")
    camera.farClip = 100.0
    cameraNode.position = Vector3(0.0, 7.0, -14.0)
    pitch = 15.0
    cameraNode.rotation = Quaternion(pitch, yaw, 0.0)
end

function CreateGalleryEmitter(label, effect, position)
    local pedestalNode = scene_:CreateChild("Pedestal")
    pedestalNode.position = position + Vector3(0.0, 0.5, 0.0)
    pedestalNode.scale = Vector3(1.5, 1.0, 1.5)
    local pedestal = pedestalNode:CreateComponent("StaticModel")
    pedestal.model = cache:GetResource("Model", "Models/Box.mdl")
    pedestal.material = cache:GetResource("Material", "Materials/Stone.xml")

    local emitterNode = scene_:CreateChild("Emitter")
    emitterNode.position = position + Vector3(0.0, 1.0, 0.0)
    local emitter = emitterNode:CreateComponent("ParticleEmitter")
    emitter.effect = effect
    table.insert(galleryEmitters, emitter)

    local labelNode = scene_:CreateChild("Label")
    labelNode.position = position + Vector3(0.0, 0.4, -1.2)
    local text = labelNode:CreateComponent("Text3D")
    text.text = label
    text:SetFont(cache:GetResource("Font", "Fonts/Anonymous Pro.ttf"), 32)
    text:SetAlignment(HA_CENTER, VA_CENTER)
    text.faceCameraMode = FC_ROTATE_XYZ
end

function CreateFountainEffect()
    local effect = ParticleEffect:new()
    effect.material = cache:GetResource("Material", "Materials/Particle.xml")
    effect.numParticles = FOUNTAIN_PARTICLES
    effect.emitterType = EMITTER_TYPES[emitterTypeIndex]
    effect.emitterSize = Vector3(1.0, 0.2, 1.0)
    effect.minDirection = Vector3(-0.2, 1.0, -0.2)
    effect.maxDirection = Vector3(0.2, 1.0, 0.2)
    effect.minVelocity = 6.0
    effect.maxVelocity = 8.0
    effect.constantForce = Vector3(0.0, -9.81, 0.0)
    effect.dampingForce = 0.3
    effect.minEmissionRate = 300.0
    effect.maxEmissionRate = 300.0
    effect.minTimeToLive = 2.0
    effect.maxTimeToLive = 2.5
    effect.minParticleSize = Vector2(0.1, 0.1)
    effect.maxParticleSize = Vector2(0.2, 0.2)
    effect.sizeMul = 0.7
    effect.faceCameraMode = FC_ROTATE_XYZ
    effect:AddColorTime(Color(0.4, 0.7, 1.0, 1.0), 0.0)
    effect:AddColorTime(Color(0.1, 0.3, 0.9, 1.0), 1.0)
    effect:AddColorTime(Color(0.0, 0.0, 0.0, 0.0), 2.5)
    return effect
end

function CreateBurstEffect()
    local effect = cache:GetResource("ParticleEffect", "Particle/Burst.xml"):Clone()
    effect.activeTime = 0.1
    effect.minParticleSize = Vector2(0.1, 0.6)
    effect.maxParticleSize = Vector2(0.15, 1.2)
    return effect
end

function CreateOrbitingEmitter()
    orbitEffect = cache:GetResource("ParticleEffect", "Particle/Fire.xml"):Clone()
    orbitEffect.minEmissionRate = 150.0
    orbitEffect.maxEmissionRate = 150.0

    orbitPivot = scene_:CreateChild("OrbitPivot")
    orbitPivot.position = Vector3(0.0, 2.0, 2.0)

    local emitterNode = orbitPivot:CreateChild("OrbitEmitter")
    emitterNode.position = Vector3(3.0, 0.0, 0.0)
    emitterNode:SetScale(0.3)
    local sphere = emitterNode:CreateComponent("StaticModel")
    sphere.model = cache:GetResource("Model", "Models/Sphere.mdl")
    sphere.material = cache:GetResource("Material", "Materials/Stone.xml")
    orbitEmitter = emitterNode:CreateComponent("ParticleEmitter")
    orbitEmitter.effect = orbitEffect
end

function CreateUI()
    local font = cache:GetResource("Font", "Fonts/Anonymous Pro.ttf")

    local cursor = ui.root:CreateChild("Cursor")
    cursor:SetStyleAuto(cache:GetResource("XMLFile", "UI/DefaultStyle.xml"))
    ui.cursor = cursor
    cursor:SetPosition(graphics.width / 2, graphics.height / 2)

    local instructionText = ui.root:CreateChild("Text")
    instructionText.text =
        "Use WASD keys to move, RMB to rotate view\n" ..
        "LMB to spawn a one-shot burst that removes itself when finished\n" ..
        "T to toggle the orbiting fire between world and local space\n" ..
        "E to change the code-built emitter shape, G to toggle its gravity\n" ..
        "Up / Down to change its emission rate\n" ..
        "P to stop or restart emission everywhere"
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

    if ui.cursor.visible and input:GetMouseButtonPress(MOUSEB_LEFT) then
        SpawnBurst()
    end

    if input:GetKeyPress(KEY_T) then
        orbitEffect.relative = not orbitEffect.relative
        orbitEmitter:RemoveAllParticles()
    end
    if input:GetKeyPress(KEY_E) then
        emitterTypeIndex = emitterTypeIndex % #EMITTER_TYPES + 1
        fountainEffect.emitterType = EMITTER_TYPES[emitterTypeIndex]
    end
    if input:GetKeyPress(KEY_G) then
        gravityEnabled = not gravityEnabled
        if gravityEnabled then
            fountainEffect.constantForce = Vector3(0.0, -9.81, 0.0)
        else
            fountainEffect.constantForce = Vector3.ZERO
        end
    end
    if input:GetKeyPress(KEY_UP) then
        local rate = Min(fountainEffect.minEmissionRate * 1.5, 3000.0)
        fountainEffect.minEmissionRate = rate
        fountainEffect.maxEmissionRate = rate
    end
    if input:GetKeyPress(KEY_DOWN) then
        local rate = Max(fountainEffect.minEmissionRate / 1.5, 10.0)
        fountainEffect.minEmissionRate = rate
        fountainEffect.maxEmissionRate = rate
    end
    if input:GetKeyPress(KEY_P) then
        ToggleEmitting()
    end
end

function SpawnBurst()
    local hitPos = Raycast(250.0)
    if hitPos == nil then
        return
    end

    local burstNode = scene_:CreateChild("Burst")
    burstNode.position = hitPos + Vector3(0.0, 0.5, 0.0)
    local emitter = burstNode:CreateComponent("ParticleEmitter")
    emitter.effect = CreateBurstEffect()
    emitter.autoRemoveMode = REMOVE_NODE
    SubscribeToEvent(burstNode, "ParticleEffectFinished", "HandleBurstFinished")
    burstsSpawned = burstsSpawned + 1
end

function Raycast(maxDistance)
    local pos = ui.cursorPosition
    if (not ui.cursor.visible) or (ui:GetElementAt(pos, true) ~= nil) then
        return nil
    end

    local camera = cameraNode:GetComponent("Camera")
    local cameraRay = camera:GetScreenRay(pos.x / graphics.width, pos.y / graphics.height)

    local octree = scene_:GetComponent("Octree")
    local result = octree:RaycastSingle(cameraRay, RAY_TRIANGLE, maxDistance, DRAWABLE_GEOMETRY)
    if result.drawable == nil then
        return nil
    end

    return result.position
end

function ToggleEmitting()
    emitting = not emitting
    for i, emitter in ipairs(galleryEmitters) do
        emitter.emitting = emitting
    end
    orbitEmitter.emitting = emitting
end

function UpdateStatus()
    local rate = fountainEffect.minEmissionRate
    local averageLifetime = (fountainEffect.minTimeToLive + fountainEffect.maxTimeToLive) * 0.5
    local needed = rate * averageLifetime
    local budget = ""
    if needed > FOUNTAIN_PARTICLES then
        budget = " (budget exhausted, emission is capped)"
    end
    local space = "world space"
    if orbitEffect.relative then
        space = "local space"
    end
    local gravity = "off"
    if gravityEnabled then
        gravity = "on"
    end
    local emittingText = "no"
    if emitting then
        emittingText = "yes"
    end

    statusText.text =
        "Orbiting fire simulates in " .. space .. "\n" ..
        "Code-built emitter: shape " .. EMITTER_TYPE_NAMES[emitterTypeIndex] ..
        ", gravity " .. gravity .. "\n" ..
        "Emission rate " .. math.floor(rate) .. "/s x lifetime " .. averageLifetime .. "s needs " .. math.floor(needed) ..
        " of " .. FOUNTAIN_PARTICLES .. " particles" .. budget .. "\n" ..
        "Emitting: " .. emittingText .. "\n" ..
        "Bursts spawned " .. burstsSpawned .. ", finished and removed " .. burstsFinished
end

function HandleUpdate(eventType, eventData)
    local timeStep = eventData["TimeStep"]:GetFloat()
    MoveCamera(timeStep)
    orbitPivot:Yaw(90.0 * timeStep)
    UpdateStatus()
end

function HandleBurstFinished(eventType, eventData)
    burstsFinished = burstsFinished + 1
end
