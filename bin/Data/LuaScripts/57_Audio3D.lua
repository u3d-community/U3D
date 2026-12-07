require "LuaScripts/Utilities/Sample"

local ROLLOFF_FACTORS = {0.5, 1.0, 2.0, 4.0}

local sources = {}
local orbitPivot = nil
local speakerNode = nil
local statusText = nil
local rolloff = 2.0
local musicPaused = false
local ambientMuted = false

local function Rounded(value)
    return string.format("%g", RoundToInt(value * 100.0) / 100.0)
end

function Start()
    SampleStart()
    drawDebug = true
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

    local zoneNode = scene_:CreateChild("Zone")
    local zone = zoneNode:CreateComponent("Zone")
    zone.boundingBox = BoundingBox(-1000.0, 1000.0)
    zone.ambientColor = Color(0.3, 0.3, 0.35)
    zone.fogColor = Color(0.5, 0.6, 0.7)
    zone.fogStart = 80.0
    zone.fogEnd = 160.0

    local lightNode = scene_:CreateChild("DirectionalLight")
    lightNode.direction = Vector3(0.6, -1.0, 0.8)
    local light = lightNode:CreateComponent("Light")
    light.lightType = LIGHT_DIRECTIONAL
    light.castShadows = true
    light.shadowBias = BiasParameters(0.00025, 0.5)
    light.shadowCascade = CascadeParameters(10.0, 50.0, 200.0, 0.0, 0.8)

    local planeNode = scene_:CreateChild("Plane")
    planeNode.scale = Vector3(120.0, 1.0, 120.0)
    local planeObject = planeNode:CreateComponent("StaticModel")
    planeObject.model = cache:GetResource("Model", "Models/Plane.mdl")
    planeObject.material = cache:GetResource("Material", "Materials/StoneTiled.xml")

    CreateEmitter("Radio (music, streamed Ogg)", "Models/Box.mdl", Vector3(-10.0, 0.5, 10.0), "Music/Ninja Gods.ogg",
        SOUND_MUSIC, 3.0, 45.0)

    local speaker = CreateEmitter("Speaker (ambient, directional)", "Models/Cone.mdl", Vector3(10.0, 1.0, 10.0),
        "Sounds/Powerup.wav", SOUND_AMBIENT, 2.0, 45.0)
    speaker:SetAngleAttenuation(40.0, 120.0)
    speakerNode = speaker.node
    speakerNode:GetChild("Model").rotation = Quaternion(90.0, 0.0, 0.0)

    orbitPivot = scene_:CreateChild("OrbitPivot")
    local orbiter = CreateEmitter("Orbiter (effect)", "Models/Sphere.mdl", Vector3.ZERO, "Sounds/NutThrow.wav",
        SOUND_EFFECT, 1.0, 30.0)
    orbiter.node.parent = orbitPivot
    orbiter.node.position = Vector3(6.0, 1.0, 0.0)

    cameraNode = scene_:CreateChild("Camera")
    local camera = cameraNode:CreateComponent("Camera")
    camera.farClip = 160.0
    cameraNode.position = Vector3(0.0, 10.0, -18.0)
    pitch = 30.0
    cameraNode.rotation = Quaternion(pitch, yaw, 0.0)

    local listener = cameraNode:CreateComponent("SoundListener")
    audio.listener = listener

    SetRolloff(rolloff)
end

function CreateEmitter(name, modelName, position, soundName, soundType, nearDistance, farDistance)
    local node = scene_:CreateChild(name)
    node.position = position
    local model = node:CreateChild("Model"):CreateComponent("StaticModel")
    model.model = cache:GetResource("Model", modelName)
    model.material = cache:GetResource("Material", "Materials/StoneEnvMapSmall.xml")
    model.castShadows = true

    local sound = cache:GetResource("Sound", soundName)
    sound.looped = true

    local source = node:CreateComponent("SoundSource3D")
    source.soundType = soundType
    source.nearDistance = nearDistance
    source.farDistance = farDistance
    source:Play(sound)
    table.insert(sources, source)
    return source
end

function CreateUI()
    local font = cache:GetResource("Font", "Fonts/Anonymous Pro.ttf")

    local cursor = ui.root:CreateChild("Cursor")
    cursor:SetStyleAuto(cache:GetResource("XMLFile", "UI/DefaultStyle.xml"))
    ui.cursor = cursor
    cursor:SetPosition(graphics.width / 2, graphics.height / 2)

    local instructionText = ui.root:CreateChild("Text")
    instructionText.text =
        "Use WASD keys to move the listener, RMB to rotate view\n" ..
        "LMB to play a one-shot explosion where you click\n" ..
        "R to cycle the rolloff factor, Up / Down for master gain\n" ..
        "M to pause or resume the Music sound type, N to mute the Ambient sound type\n" ..
        "Space to toggle the attenuation debug geometry"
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

    local MOVE_SPEED = 10.0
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
        SpawnExplosion()
    end
    if input:GetKeyPress(KEY_R) then
        local index = 1
        while index <= #ROLLOFF_FACTORS and ROLLOFF_FACTORS[index] ~= rolloff do
            index = index + 1
        end
        SetRolloff(ROLLOFF_FACTORS[index % #ROLLOFF_FACTORS + 1])
    end
    if input:GetKeyPress(KEY_UP) then
        audio:SetMasterGain(SOUND_MASTER, Min(audio:GetMasterGain(SOUND_MASTER) + 0.1, 1.0))
    end
    if input:GetKeyPress(KEY_DOWN) then
        audio:SetMasterGain(SOUND_MASTER, Max(audio:GetMasterGain(SOUND_MASTER) - 0.1, 0.0))
    end
    if input:GetKeyPress(KEY_M) then
        musicPaused = not musicPaused
        if musicPaused then
            audio:PauseSoundType(SOUND_MUSIC)
        else
            audio:ResumeSoundType(SOUND_MUSIC)
        end
    end
    if input:GetKeyPress(KEY_N) then
        ambientMuted = not ambientMuted
        if ambientMuted then
            audio:SetMasterGain(SOUND_AMBIENT, 0.0)
        else
            audio:SetMasterGain(SOUND_AMBIENT, 1.0)
        end
    end
    if input:GetKeyPress(KEY_SPACE) then
        drawDebug = not drawDebug
    end
end

function SpawnExplosion()
    local hitPos = Raycast(250.0)
    if hitPos == nil then
        return
    end

    local node = scene_:CreateChild("Explosion")
    node.position = hitPos + Vector3(0.0, 0.25, 0.0)
    node:SetScale(0.5)
    local model = node:CreateComponent("StaticModel")
    model.model = cache:GetResource("Model", "Models/Sphere.mdl")
    model.material = cache:GetResource("Material", "Materials/Stone.xml")

    local source = node:CreateComponent("SoundSource3D")
    source.soundType = SOUND_EFFECT
    source:SetDistanceAttenuation(2.0, 60.0, rolloff)
    source.autoRemoveMode = REMOVE_NODE
    source:Play(cache:GetResource("Sound", "Sounds/BigExplosion.wav"))
end

function Raycast(maxDistance)
    local pos = ui.cursorPosition
    if not ui.cursor.visible or ui:GetElementAt(pos, true) ~= nil then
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

function SetRolloff(newRolloff)
    rolloff = newRolloff
    for i, source in ipairs(sources) do
        source.rolloffFactor = rolloff
    end
end

function UpdateStatus()
    local text = ""
    if not audio:IsInitialized() then
        text = text .. "Audio device not available, attenuation is not computed\n"
    end
    local musicState = "playing"
    if musicPaused then
        musicState = "paused"
    end
    local ambientState = "audible"
    if ambientMuted then
        ambientState = "muted"
    end
    text = text .. "Rolloff factor " .. string.format("%g", rolloff) .. ", master gain " ..
        string.format("%g", audio:GetMasterGain(SOUND_MASTER)) .. ", music " .. musicState .. ", ambient " .. ambientState .. "\n\n"

    local listenerPosition = cameraNode.worldPosition
    for i, source in ipairs(sources) do
        local distance = (source.node.worldPosition - listenerPosition):Length()
        local panning = source.panning
        local bar = "["
        local marker = RoundToInt((panning + 1.0) * 5.0)
        for j = 0, 10 do
            if j == marker then
                bar = bar .. "|"
            else
                bar = bar .. "-"
            end
        end
        bar = bar .. "]"

        text = text .. source.node.name .. "\n"
        text = text .. "    distance " .. RoundToInt(distance) .. "  attenuation " .. Rounded(source.attenuation) ..
            "  L " .. bar .. " R\n"
    end

    statusText.text = text
end

function HandleUpdate(eventType, eventData)
    local timeStep = eventData["TimeStep"]:GetFloat()
    MoveCamera(timeStep)
    orbitPivot:Yaw(45.0 * timeStep)
    speakerNode:Rotate(Quaternion(30.0 * timeStep, Vector3.UP), TS_WORLD)
    UpdateStatus()
end

function HandlePostRenderUpdate(eventType, eventData)
    if not drawDebug then
        return
    end

    local debug = scene_:GetComponent("DebugRenderer")
    for i, source in ipairs(sources) do
        source:DrawDebugGeometry(debug, true)
    end
end
