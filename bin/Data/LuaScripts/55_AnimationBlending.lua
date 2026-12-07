require "LuaScripts/Utilities/Sample"

local IDLE_ANIMATION = "Models/Mutant/Mutant_Idle0.ani"
local WALK_ANIMATION = "Models/Mutant/Mutant_Walk.ani"
local RUN_ANIMATION = "Models/Mutant/Mutant_Run.ani"
local PUNCH_ANIMATION = "Models/Mutant/Mutant_Punch.ani"
local WAVE_ANIMATION = "Models/Mutant/Layer/Mutant_Wave_LY.ani"
local THROW_ANIMATION = "Models/Mutant/Layer/Mutant_Throw_LY.ani"
local BLOCK_ANIMATION = "Models/Mutant/Layer/Mutant_Block_LY.ani"
local HITHEAD_ANIMATION = "Models/Mutant/Layer/Mutant_HitHead_LY.ani"
local ROOTMOTION_ANIMATION = "Models/Mutant/RootMotion/Mutant_JumpAttack_RM.ani"

local IDLE_LAYER = 0
local WALK_LAYER = 1
local RUN_LAYER = 2
local OVERLAY_LAYER = 3
local ROOTMOTION_LAYER = 4

local WALK_MOVE_SPEED = 1.2
local RUN_MOVE_SPEED = 2.1
local CIRCLE_RADIUS = 5.0
local FOOTPRINT_LIFETIME = 1.5

local RM_NONE = 0
local RM_ACTIVE = 1
local RM_FADING = 2

local mutantNode = nil
local modelNode = nil
local controller = nil
local hipsNode = nil
local statusText = nil
local hipsBindPosition = Vector3(0.0, 0.0, 0.0)
local speed = 0.0
local targetSpeed = 0.0
local rootMotionState = RM_NONE
local rootMotionOffset = Vector3(0.0, 0.0, 0.0)
local overlayBlendMode = ABM_LERP
local overlayName = ""
local footstepCount = 0
local footprints = {}

local function Rounded(value)
    return tostring(RoundToInt(value * 100.0) / 100.0)
end

function Start()
    SampleStart()
    CreateScene()
    CreateInstructions()
    SetupViewport()
    SampleInitMouseMode(MM_RELATIVE)
    SubscribeToEvents()
end

function CreateScene()
    scene_ = Scene()
    scene_:CreateComponent("Octree")
    scene_:CreateComponent("DebugRenderer")

    local zoneNode = scene_:CreateChild("Zone")
    local zone = zoneNode:CreateComponent("Zone")
    zone.boundingBox = BoundingBox(-1000.0, 1000.0)
    zone.ambientColor = Color(0.35, 0.35, 0.4)
    zone.fogColor = Color(0.4, 0.5, 0.6)
    zone.fogStart = 60.0
    zone.fogEnd = 150.0

    local lightNode = scene_:CreateChild("DirectionalLight")
    lightNode.direction = Vector3(0.6, -1.0, 0.8)
    local light = lightNode:CreateComponent("Light")
    light.lightType = LIGHT_DIRECTIONAL
    light.castShadows = true
    light.shadowBias = BiasParameters(0.00025, 0.5)
    light.shadowCascade = CascadeParameters(10.0, 50.0, 200.0, 0.0, 0.8)

    local planeNode = scene_:CreateChild("Plane")
    planeNode.scale = Vector3(60.0, 1.0, 60.0)
    local planeObject = planeNode:CreateComponent("StaticModel")
    planeObject.model = cache:GetResource("Model", "Models/Plane.mdl")
    planeObject.material = cache:GetResource("Material", "Materials/StoneTiled.xml")

    mutantNode = scene_:CreateChild("Mutant")
    mutantNode.position = Vector3(-CIRCLE_RADIUS, 0.0, 0.0)
    modelNode = mutantNode:CreateChild("Model")
    modelNode.rotation = Quaternion(180.0, Vector3(0.0, 1.0, 0.0))
    local modelObject = modelNode:CreateComponent("AnimatedModel")
    modelObject.model = cache:GetResource("Model", "Models/Mutant/Mutant.mdl")
    modelObject.material = cache:GetResource("Material", "Models/Mutant/Materials/mutant_M.xml")
    modelObject.castShadows = true
    controller = modelNode:CreateComponent("AnimationController")

    local hipsBone = modelObject.skeleton:GetBone("Mutant:Hips")
    hipsNode = hipsBone.node
    hipsBindPosition = Vector3(hipsBone.initialPosition)

    SetupLocomotion()

    cameraNode = scene_:CreateChild("Camera")
    local camera = cameraNode:CreateComponent("Camera")
    camera.farClip = 150.0
    cameraNode.position = Vector3(0.0, 4.0, -10.0)
    pitch = 20.0
    cameraNode.rotation = Quaternion(pitch, yaw, 0.0)
end

function SetupLocomotion()
    controller:Play(IDLE_ANIMATION, IDLE_LAYER, true)
    controller:Play(WALK_ANIMATION, WALK_LAYER, true)
    controller:Play(RUN_ANIMATION, RUN_LAYER, true)

    controller:SetRemoveOnCompletion(WALK_ANIMATION, false)
    controller:SetRemoveOnCompletion(RUN_ANIMATION, false)
    controller:SetWeight(WALK_ANIMATION, 0.0)
    controller:SetWeight(RUN_ANIMATION, 0.0)

    AddFootstepTriggers(WALK_ANIMATION, 0.225, 0.7)
    AddFootstepTriggers(RUN_ANIMATION, 0.35, 0.825)
end

function AddFootstepTriggers(animationName, leftTime, rightTime)
    local animation = cache:GetResource("Animation", animationName)
    if animation:GetNumTriggers() == 0 then
        animation:AddTrigger(leftTime, true, Variant("Mutant:LeftFoot"))
        animation:AddTrigger(rightTime, true, Variant("Mutant:RightFoot"))
    end
end

function CreateInstructions()
    local font = cache:GetResource("Font", "Fonts/Anonymous Pro.ttf")

    local instructionText = ui.root:CreateChild("Text")
    instructionText.text =
        "Use WASD keys and mouse to move the camera\n" ..
        "Up / Down to change locomotion speed (idle - walk - run blend)\n" ..
        "Z wave, X throw, C block, V hit head (upper body layer)\n" ..
        "F punch masked to the upper body with a start bone\n" ..
        "M to toggle the layer blend mode (lerp / additive)\n" ..
        "R to play a root motion jump attack\n" ..
        "Space to toggle skeleton debug geometry"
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
    SubscribeToEvent(scene_, "SceneDrawableUpdateFinished", "HandleSceneDrawableUpdateFinished")
    SubscribeToEvent(modelNode, "AnimationTrigger", "HandleAnimationTrigger")
    SubscribeToEvent(modelNode, "AnimationFinished", "HandleAnimationFinished")
    SubscribeToEvent("PostRenderUpdate", "HandlePostRenderUpdate")
end

function MoveCamera(timeStep)
    if ui.focusElement ~= nil then
        return
    end

    local MOVE_SPEED = 20.0
    local MOUSE_SENSITIVITY = 0.1

    local mouseMove = input.mouseMove
    yaw = yaw + MOUSE_SENSITIVITY * mouseMove.x
    pitch = pitch + MOUSE_SENSITIVITY * mouseMove.y
    pitch = Clamp(pitch, -90.0, 90.0)
    cameraNode.rotation = Quaternion(pitch, yaw, 0.0)

    if input:GetKeyDown(KEY_W) then
        cameraNode:Translate(Vector3(0.0, 0.0, 1.0) * MOVE_SPEED * timeStep)
    end
    if input:GetKeyDown(KEY_S) then
        cameraNode:Translate(Vector3(0.0, 0.0, -1.0) * MOVE_SPEED * timeStep)
    end
    if input:GetKeyDown(KEY_A) then
        cameraNode:Translate(Vector3(-1.0, 0.0, 0.0) * MOVE_SPEED * timeStep)
    end
    if input:GetKeyDown(KEY_D) then
        cameraNode:Translate(Vector3(1.0, 0.0, 0.0) * MOVE_SPEED * timeStep)
    end

    if input:GetKeyDown(KEY_UP) then
        targetSpeed = math.min(targetSpeed + timeStep * 0.5, 1.0)
    end
    if input:GetKeyDown(KEY_DOWN) then
        targetSpeed = math.max(targetSpeed - timeStep * 0.5, 0.0)
    end

    if input:GetKeyPress(KEY_Z) then
        PlayOverlay(WAVE_ANIMATION, "")
    end
    if input:GetKeyPress(KEY_X) then
        PlayOverlay(THROW_ANIMATION, "")
    end
    if input:GetKeyPress(KEY_C) then
        PlayOverlay(BLOCK_ANIMATION, "")
    end
    if input:GetKeyPress(KEY_V) then
        PlayOverlay(HITHEAD_ANIMATION, "")
    end
    if input:GetKeyPress(KEY_F) then
        PlayOverlay(PUNCH_ANIMATION, "Mutant:Spine")
    end
    if input:GetKeyPress(KEY_M) then
        if overlayBlendMode == ABM_LERP then
            overlayBlendMode = ABM_ADDITIVE
        else
            overlayBlendMode = ABM_LERP
        end
    end
    if input:GetKeyPress(KEY_R) then
        StartRootMotion()
    end
    if input:GetKeyPress(KEY_SPACE) then
        drawDebug = not drawDebug
    end
end

function UpdateLocomotion(timeStep)
    speed = speed + (targetSpeed - speed) * math.min(timeStep * 4.0, 1.0)

    local walkWeight = Clamp(speed * 2.0, 0.0, 1.0)
    local runWeight = Clamp(speed * 2.0 - 1.0, 0.0, 1.0)
    controller:SetWeight(WALK_ANIMATION, walkWeight)
    controller:SetWeight(RUN_ANIMATION, runWeight)

    local walkLength = controller:GetLength(WALK_ANIMATION)
    local runLength = controller:GetLength(RUN_ANIMATION)
    local cyclesPerSecond = Lerp(1.0 / walkLength, 1.0 / runLength, runWeight)
    controller:SetSpeed(WALK_ANIMATION, cyclesPerSecond * walkLength)
    controller:SetSpeed(RUN_ANIMATION, cyclesPerSecond * runLength)

    if rootMotionState ~= RM_NONE then
        return
    end

    local moveSpeed = Lerp(WALK_MOVE_SPEED * walkWeight, RUN_MOVE_SPEED, runWeight)
    mutantNode:Translate(Vector3(0.0, 0.0, 1.0) * moveSpeed * timeStep)
    mutantNode:Yaw(moveSpeed / CIRCLE_RADIUS * M_RADTODEG * timeStep)
end

function PlayOverlay(animationName, startBoneName)
    if rootMotionState ~= RM_NONE then
        return
    end

    controller:PlayExclusive(animationName, OVERLAY_LAYER, false, 0.2)
    controller:SetTime(animationName, 0.0)
    controller:SetStartBone(animationName, startBoneName)
    controller:SetBlendMode(animationName, overlayBlendMode)
    controller:SetAutoFade(animationName, 0.3)
    overlayName = animationName
end

function StartRootMotion()
    if rootMotionState ~= RM_NONE then
        return
    end

    controller:StopLayer(OVERLAY_LAYER, 0.2)
    controller:Play(ROOTMOTION_ANIMATION, ROOTMOTION_LAYER, false, 0.2)
    controller:SetTime(ROOTMOTION_ANIMATION, 0.0)

    local hipsPosition = hipsNode.position
    rootMotionOffset = Vector3(hipsPosition.x - hipsBindPosition.x, 0.0, hipsPosition.z - hipsBindPosition.z)
    rootMotionState = RM_ACTIVE
end

function ApplyRootMotion()
    if rootMotionState == RM_NONE then
        return
    end

    local hipsPosition = hipsNode.position

    if rootMotionState == RM_ACTIVE then
        local offset = Vector3(hipsPosition.x - hipsBindPosition.x, 0.0, hipsPosition.z - hipsBindPosition.z)
        mutantNode:Translate(modelNode.rotation * (offset - rootMotionOffset))
        rootMotionOffset = offset
        hipsNode.position = hipsPosition - offset
        return
    end

    if not controller:IsPlaying(ROOTMOTION_ANIMATION) then
        rootMotionState = RM_NONE
        return
    end

    local weight = controller:GetWeight(ROOTMOTION_ANIMATION)
    hipsNode.position = hipsPosition - rootMotionOffset * weight
end

function UpdateStatus()
    local walkWeight = controller:GetWeight(WALK_ANIMATION)
    local runWeight = controller:GetWeight(RUN_ANIMATION)
    local runShare = runWeight
    local walkShare = walkWeight * (1.0 - runWeight)
    local idleShare = 1.0 - runShare - walkShare

    local overlay = "none"
    if controller:IsPlaying(overlayName) then
        overlay = GetFileName(overlayName) .. " weight " .. Rounded(controller:GetWeight(overlayName))
    end

    local rootMotion = "idle"
    if rootMotionState == RM_ACTIVE then
        rootMotion = "extracting, offset " .. Rounded(rootMotionOffset.x) .. " " .. Rounded(rootMotionOffset.z)
    elseif rootMotionState == RM_FADING then
        rootMotion = "fading out"
    end

    local blendModeName = "additive"
    if overlayBlendMode == ABM_LERP then
        blendModeName = "lerp"
    end

    statusText.text =
        "Speed " .. Rounded(speed) .. "\n" ..
        "Pose share: idle " .. Rounded(idleShare) .. "  walk " .. Rounded(walkShare) .. "  run " .. Rounded(runShare) .. "\n" ..
        "Layer weights: walk " .. Rounded(walkWeight) .. "  run " .. Rounded(runWeight) .. "\n" ..
        "Walk phase " .. Rounded(controller:GetTime(WALK_ANIMATION) / controller:GetLength(WALK_ANIMATION)) ..
        "  run phase " .. Rounded(controller:GetTime(RUN_ANIMATION) / controller:GetLength(RUN_ANIMATION)) .. "\n" ..
        "Overlay: " .. overlay .. "\n" ..
        "Overlay blend mode: " .. blendModeName .. "\n" ..
        "Root motion: " .. rootMotion .. "\n" ..
        "Footsteps: " .. footstepCount
end

function HandleUpdate(eventType, eventData)
    local timeStep = eventData["TimeStep"]:GetFloat()

    MoveCamera(timeStep)
    UpdateLocomotion(timeStep)

    local i = 1
    while i <= #footprints do
        footprints[i].age = footprints[i].age + timeStep
        if footprints[i].age > FOOTPRINT_LIFETIME then
            table.remove(footprints, i)
        else
            i = i + 1
        end
    end

    UpdateStatus()
end

function HandleSceneDrawableUpdateFinished(eventType, eventData)
    ApplyRootMotion()
end

function HandleAnimationTrigger(eventType, eventData)
    if rootMotionState ~= RM_NONE then
        return
    end

    local animation = eventData["Animation"]:GetPtr("Animation")
    local runWeight = controller:GetWeight(RUN_ANIMATION)
    local share = runWeight
    if animation.name == WALK_ANIMATION then
        share = controller:GetWeight(WALK_ANIMATION) * (1.0 - runWeight)
    end
    if share < 0.5 then
        return
    end

    local footNode = mutantNode:GetChild(eventData["Data"]:GetString(), true)
    if footNode == nil then
        return
    end

    local position = footNode.worldPosition
    position.y = 0.02
    table.insert(footprints, { position = position, age = 0.0 })
    footstepCount = footstepCount + 1

    local sound = cache:GetResource("Sound", "Sounds/PlayerLand.wav")
    local source = mutantNode:CreateComponent("SoundSource")
    source.autoRemoveMode = REMOVE_COMPONENT
    source.gain = 0.25
    source:Play(sound)
end

function HandleAnimationFinished(eventType, eventData)
    local animation = eventData["Animation"]:GetPtr("Animation")
    if animation.name == ROOTMOTION_ANIMATION and rootMotionState == RM_ACTIVE then
        controller:Stop(ROOTMOTION_ANIMATION, 0.4)
        rootMotionState = RM_FADING
    end
end

function HandlePostRenderUpdate(eventType, eventData)
    local debug = scene_:GetComponent("DebugRenderer")
    for i, footprint in ipairs(footprints) do
        local fade = 1.0 - footprint.age / FOOTPRINT_LIFETIME
        debug:AddCircle(footprint.position, Vector3(0.0, 1.0, 0.0), 0.15 + 0.2 * (1.0 - fade), Color(1.0, 0.8, 0.2, fade), 16, false)
    end

    if drawDebug then
        modelNode:GetComponent("AnimatedModel"):DrawDebugGeometry(debug, false)
    end
end

function GetScreenJoystickPatchString()
    return ""
end
