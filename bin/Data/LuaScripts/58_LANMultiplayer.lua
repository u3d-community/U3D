require "LuaScripts/Utilities/Sample"

local GAME_PORT = 2350
local EVENT_CLIENT_OBJECT_ID = "LANClientObjectID"

local CTRL_FORWARD = 1
local CTRL_BACK = 2
local CTRL_LEFT = 4
local CTRL_RIGHT = 8

local MOVE_SPEED = 8.0
local ARENA_HALF_SIZE = 45.0
local NUM_DRONES = 24
local SEARCH_INTERVAL = 2.0
local SMOOTHING_ON = 50.0
local SMOOTHING_OFF = 1000.0

local LATENCIES = {0, 100, 250, 500}
local PACKET_LOSSES = {0.0, 0.05, 0.2}
local UPDATE_FPS = {30, 10, 5}

local playerName = ""
local serverPlayers = {}
local hostPlayer = nil
local drones = {}
local ghostNode = nil
local clientObjectID = 0
local discoveredHosts = {}
local hostList = nil
local statusText = nil
local connectionText = nil
local searchTimer = 0.0
local searching = false
local droneTime = 0.0
local latencyIndex = 1
local packetLossIndex = 1
local updateFpsIndex = 1
local smoothing = true
local prediction = false

function Start()
    SampleStart()

    SetRandomSeed(Time:GetSystemTime())
    playerName = "Player" .. RandomInt(1000, 9999)

    CreateScene()
    CreateUI()
    SetupViewport()
    SubscribeToEvents()
    SampleInitMouseMode(MM_FREE)
end

function CreateScene()
    scene_ = Scene()
    scene_:CreateComponent("Octree", LOCAL)

    local zoneNode = scene_:CreateChild("Zone", LOCAL)
    local zone = zoneNode:CreateComponent("Zone")
    zone.boundingBox = BoundingBox(-1000.0, 1000.0)
    zone.ambientColor = Color(0.3, 0.3, 0.35)
    zone.fogColor = Color(0.5, 0.6, 0.7)
    zone.fogStart = 80.0
    zone.fogEnd = 150.0

    local lightNode = scene_:CreateChild("DirectionalLight", LOCAL)
    lightNode.direction = Vector3(0.6, -1.0, 0.8)
    local light = lightNode:CreateComponent("Light")
    light.lightType = LIGHT_DIRECTIONAL
    light.castShadows = true
    light.shadowBias = BiasParameters(0.00025, 0.5)
    light.shadowCascade = CascadeParameters(15.0, 50.0, 200.0, 0.0, 0.8)

    local planeNode = scene_:CreateChild("Plane", LOCAL)
    planeNode.scale = Vector3(ARENA_HALF_SIZE * 2.0 + 10.0, 1.0, ARENA_HALF_SIZE * 2.0 + 10.0)
    local planeObject = planeNode:CreateComponent("StaticModel")
    planeObject.model = cache:GetResource("Model", "Models/Plane.mdl")
    planeObject.material = cache:GetResource("Material", "Materials/StoneTiled.xml")

    cameraNode = scene_:CreateChild("Camera", LOCAL)
    local camera = cameraNode:CreateComponent("Camera")
    camera.farClip = 150.0
    UpdateCamera()
end

function CreateUI()
    local font = cache:GetResource("Font", "Fonts/Anonymous Pro.ttf")
    ui.root.defaultStyle = cache:GetResource("XMLFile", "UI/DefaultStyle.xml")

    local window = ui.root:CreateChild("Window")
    window:SetStyleAuto()
    window:SetLayout(LM_VERTICAL, 6, IntRect(8, 8, 8, 8))
    window:SetAlignment(HA_RIGHT, VA_TOP)
    window:SetPosition(-10, 10)
    window.minWidth = 320

    local nameText = window:CreateChild("Text")
    nameText:SetStyleAuto()
    nameText.text = "You are " .. playerName

    local hostButton = CreateButton(window, "Host game", 300)
    local searchButton = CreateButton(window, "Search LAN", 300)
    local disconnectButton = CreateButton(window, "Disconnect", 300)
    SubscribeToEvent(hostButton, "Released", "HandleHostPressed")
    SubscribeToEvent(searchButton, "Released", "HandleSearchPressed")
    SubscribeToEvent(disconnectButton, "Released", "HandleDisconnectPressed")

    local listTitle = window:CreateChild("Text")
    listTitle:SetStyleAuto()
    listTitle.text = "Games found (click to join):"

    hostList = window:CreateChild("UIElement")
    hostList:SetLayout(LM_VERTICAL, 4)

    connectionText = window:CreateChild("Text")
    connectionText:SetStyleAuto()
    connectionText.text = "Offline"

    statusText = ui.root:CreateChild("Text")
    statusText:SetFont(font, 13)
    statusText:SetPosition(10, 10)

    local instructionText = ui.root:CreateChild("Text")
    instructionText.text =
        "WASD to move your player\n" ..
        "L latency, K packet loss, U server update rate (host)\n" ..
        "O motion smoothing, P client prediction (client)"
    instructionText:SetFont(font, 13)
    instructionText.textAlignment = HA_CENTER
    instructionText.horizontalAlignment = HA_CENTER
    instructionText.verticalAlignment = VA_BOTTOM
    instructionText:SetPosition(0, -20)
end

function CreateButton(parent, text, width)
    local button = parent:CreateChild("Button")
    button:SetStyleAuto()
    button:SetFixedHeight(26)
    button:SetFixedWidth(width)

    local buttonText = button:CreateChild("Text")
    buttonText:SetStyleAuto()
    buttonText:SetAlignment(HA_CENTER, VA_CENTER)
    buttonText.text = text
    return button
end

function SetupViewport()
    local viewport = Viewport:new(scene_, cameraNode:GetComponent("Camera"))
    renderer:SetViewport(0, viewport)
end

function SubscribeToEvents()
    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("NetworkHostDiscovered", "HandleHostDiscovered")
    SubscribeToEvent("ServerConnected", "HandleConnectionStatus")
    SubscribeToEvent("ServerDisconnected", "HandleConnectionStatus")
    SubscribeToEvent("ConnectFailed", "HandleConnectionStatus")
    SubscribeToEvent("ClientIdentity", "HandleClientIdentity")
    SubscribeToEvent("ClientDisconnected", "HandleClientDisconnected")
    SubscribeToEvent(EVENT_CLIENT_OBJECT_ID, "HandleClientObjectID")

    network:RegisterRemoteEvent(EVENT_CLIENT_OBJECT_ID)
end

function CreatePlayer(name, owner)
    local playerNode = scene_:CreateChild("Player")
    playerNode.position = Vector3(Random(10.0) - 5.0, 0.0, Random(10.0) - 5.0)
    playerNode:SetOwner(owner)

    local modelNode = playerNode:CreateChild("Model")
    modelNode.position = Vector3(0.0, 1.0, 0.0)
    modelNode.scale = Vector3(1.0, 2.0, 1.0)
    local model = modelNode:CreateComponent("StaticModel")
    model.model = cache:GetResource("Model", "Models/Cylinder.mdl")
    model.material = cache:GetResource("Material", "Materials/StoneEnvMapSmall.xml")
    model.castShadows = true

    local labelNode = playerNode:CreateChild("Label")
    labelNode.position = Vector3(0.0, 2.8, 0.0)
    local label = labelNode:CreateComponent("Text3D")
    label.text = name
    label:SetFont(cache:GetResource("Font", "Fonts/Anonymous Pro.ttf"), 30)
    label:SetAlignment(HA_CENTER, VA_CENTER)
    label.faceCameraMode = FC_ROTATE_XYZ

    local priority = playerNode:CreateComponent("NetworkPriority")
    priority.distanceFactor = 1.0
    priority.minPriority = 20.0
    priority.alwaysUpdateOwner = true

    return playerNode
end

function CreateDrones()
    for i = 0, NUM_DRONES - 1 do
        local droneNode = scene_:CreateChild("Drone")
        droneNode:SetScale(0.8)
        local model = droneNode:CreateComponent("StaticModel")
        model.model = cache:GetResource("Model", "Models/Box.mdl")
        model.material = cache:GetResource("Material", "Materials/Mushroom.xml")
        model.castShadows = true

        local priority = droneNode:CreateComponent("NetworkPriority")
        priority.basePriority = 100.0
        priority.distanceFactor = 3.0
        priority.minPriority = 5.0

        table.insert(drones, droneNode)
    end
end

function UpdateBeacon()
    local beacon = VariantMap()
    beacon["Name"] = playerName .. "'s game"
    beacon["Players"] = #serverPlayers + 1
    network:SetDiscoveryBeacon(beacon)
end

function StartSearch()
    searching = true
    searchTimer = 0.0
    hostList:RemoveAllChildren()
    discoveredHosts = {}
    network:DiscoverHosts(GAME_PORT)
end

function StopSession()
    if network.serverConnection ~= nil then
        network:Disconnect()
    end
    if network.serverRunning then
        network:StopServer()
    end

    scene_:Clear(true, false)
    serverPlayers = {}
    drones = {}
    hostPlayer = nil
    clientObjectID = 0
    if ghostNode ~= nil then
        ghostNode:Remove()
        ghostNode = nil
    end
    connectionText.text = "Offline"
end

function ReadControls()
    local controls = Controls()
    if ui.focusElement ~= nil then
        return controls
    end

    controls:Set(CTRL_FORWARD, input:GetKeyDown(KEY_W))
    controls:Set(CTRL_BACK, input:GetKeyDown(KEY_S))
    controls:Set(CTRL_LEFT, input:GetKeyDown(KEY_A))
    controls:Set(CTRL_RIGHT, input:GetKeyDown(KEY_D))
    return controls
end

function GetMoveVector(controls)
    local direction = Vector3.ZERO
    if controls:IsDown(CTRL_FORWARD) then
        direction = direction + Vector3.FORWARD
    end
    if controls:IsDown(CTRL_BACK) then
        direction = direction + Vector3.BACK
    end
    if controls:IsDown(CTRL_LEFT) then
        direction = direction + Vector3.LEFT
    end
    if controls:IsDown(CTRL_RIGHT) then
        direction = direction + Vector3.RIGHT
    end
    return direction:Normalized()
end

function ReadSettingKeys()
    if ui.focusElement ~= nil then
        return
    end

    if input:GetKeyPress(KEY_L) then
        latencyIndex = latencyIndex % #LATENCIES + 1
        network:SetSimulatedLatency(LATENCIES[latencyIndex])
    end
    if input:GetKeyPress(KEY_K) then
        packetLossIndex = packetLossIndex % #PACKET_LOSSES + 1
        network:SetSimulatedPacketLoss(PACKET_LOSSES[packetLossIndex])
    end
    if input:GetKeyPress(KEY_U) then
        updateFpsIndex = updateFpsIndex % #UPDATE_FPS + 1
        network.updateFps = UPDATE_FPS[updateFpsIndex]
    end
    if input:GetKeyPress(KEY_O) then
        smoothing = not smoothing
        scene_.smoothingConstant = smoothing and SMOOTHING_ON or SMOOTHING_OFF
    end
    if input:GetKeyPress(KEY_P) then
        prediction = not prediction
    end
end

function UpdateServer(timeStep)
    if not network.serverRunning then
        return
    end

    droneTime = droneTime + timeStep
    for i, drone in ipairs(drones) do
        local radius = 6.0 + (i - 1) * 1.6
        local angle = droneTime * MOVE_SPEED / radius * M_RADTODEG + (i - 1) * 37.0
        drone.position = Vector3(Cos(angle) * radius, 0.4, Sin(angle) * radius)
        drone.rotation = Quaternion(0.0, -angle, 0.0)
    end

    if hostPlayer ~= nil then
        hostPlayer:Translate(GetMoveVector(ReadControls()) * MOVE_SPEED * timeStep, TS_WORLD)
    end

    for i, player in ipairs(serverPlayers) do
        local playerNode = player.node
        playerNode:Translate(GetMoveVector(player.connection.controls) * MOVE_SPEED * timeStep, TS_WORLD)
        local position = playerNode.position
        playerNode.position = Vector3(Clamp(position.x, -ARENA_HALF_SIZE, ARENA_HALF_SIZE), position.y, Clamp(position.z, -ARENA_HALF_SIZE, ARENA_HALF_SIZE))
    end
end

function UpdateClient(timeStep)
    local serverConnection = network.serverConnection
    if serverConnection == nil then
        return
    end

    local controls = ReadControls()
    serverConnection.controls = controls

    local ownNode = scene_:GetNode(clientObjectID)
    if ownNode == nil then
        return
    end
    serverConnection.position = ownNode.position

    if not prediction then
        if ghostNode ~= nil then
            ghostNode:Remove()
            ghostNode = nil
        end
        return
    end

    if ghostNode == nil then
        ghostNode = scene_:CreateChild("PredictedPlayer", LOCAL)
        ghostNode.position = ownNode.position
        local modelNode = ghostNode:CreateChild("Model", LOCAL)
        modelNode.position = Vector3(0.0, 1.0, 0.0)
        modelNode.scale = Vector3(1.1, 2.05, 1.1)
        local model = modelNode:CreateComponent("StaticModel")
        model.model = cache:GetResource("Model", "Models/Cylinder.mdl")
        model.material = cache:GetResource("Material", "Materials/GreenTransparent.xml")
    end

    ghostNode:Translate(GetMoveVector(controls) * MOVE_SPEED * timeStep, TS_WORLD)

    local predictionError = ownNode.position - ghostNode.position
    if predictionError:Length() > 5.0 then
        ghostNode.position = ownNode.position
    elseif controls.buttons == 0 then
        ghostNode:Translate(predictionError * Min(timeStep * 5.0, 1.0), TS_WORLD)
    end
end

function UpdateCamera()
    local target = Vector3.ZERO
    local ownNode = scene_:GetNode(clientObjectID)
    if hostPlayer ~= nil then
        target = hostPlayer.position
    elseif prediction and ghostNode ~= nil then
        target = ghostNode.position
    elseif ownNode ~= nil then
        target = ownNode.position
    end

    cameraNode.position = target + Vector3(0.0, 16.0, -14.0)
    cameraNode:LookAt(target)
end

function UpdateStatus()
    local text = ""
    local serverConnection = network.serverConnection

    if network.serverRunning then
        text = text .. "Hosting on port " .. GAME_PORT .. ", " .. #serverPlayers .. " client(s)\n"
        for i, player in ipairs(serverPlayers) do
            local connection = player.connection
            text = text .. "    " .. connection:ToString() .. "  ping " .. math.floor(connection.roundTripTime) .. " ms  out " ..
                math.floor(connection.bytesOutPerSec) .. " B/s\n"
        end
    elseif serverConnection ~= nil then
        text = text .. "Client of " .. serverConnection:ToString() .. "\n"
        text = text .. "    ping " .. math.floor(serverConnection.roundTripTime) .. " ms  in " ..
            math.floor(serverConnection.bytesInPerSec) .. " B/s  out " .. math.floor(serverConnection.bytesOutPerSec) ..
            " B/s\n"
        local ownNode = scene_:GetNode(clientObjectID)
        if prediction and ghostNode ~= nil and ownNode ~= nil then
            text = text .. "    prediction error " .. string.format("%g", (ownNode.position - ghostNode.position):Length()) .. " m\n"
        end
    elseif searching then
        text = text .. "Searching the LAN...\n"
    else
        text = text .. "Offline\n"
    end

    text = text .. "\nSimulated latency " .. LATENCIES[latencyIndex] .. " ms, packet loss " ..
        math.floor(PACKET_LOSSES[packetLossIndex] * 100.0) .. " %\n"
    text = text .. "Server update rate " .. network.updateFps .. " fps\n"
    text = text .. "Motion smoothing " .. (smoothing and "on" or "off") .. ", client prediction " .. (prediction and "on" or "off") .. "\n"
    text = text .. "Drones far from you update less often (NetworkPriority)"

    statusText.text = text
end

function HandleUpdate(eventType, eventData)
    local timeStep = eventData["TimeStep"]:GetFloat()

    if searching then
        searchTimer = searchTimer + timeStep
        if searchTimer >= SEARCH_INTERVAL then
            searchTimer = 0.0
            network:DiscoverHosts(GAME_PORT)
        end
    end

    ReadSettingKeys()
    UpdateServer(timeStep)
    UpdateClient(timeStep)
    UpdateCamera()
    UpdateStatus()
end

function HandleHostPressed(eventType, eventData)
    if network.serverRunning or network.serverConnection ~= nil then
        return
    end

    searching = false
    if not network:StartServer(GAME_PORT) then
        connectionText.text = "Could not start the server"
        return
    end

    network.updateFps = UPDATE_FPS[updateFpsIndex]
    scene_.smoothingConstant = smoothing and SMOOTHING_ON or SMOOTHING_OFF
    hostPlayer = CreatePlayer(playerName, nil)
    CreateDrones()
    UpdateBeacon()
    connectionText.text = "Hosting"
end

function HandleSearchPressed(eventType, eventData)
    if network.serverRunning or network.serverConnection ~= nil then
        return
    end

    StartSearch()
end

function HandleDisconnectPressed(eventType, eventData)
    searching = false
    StopSession()
end

function HandleJoinPressed(eventType, eventData)
    if network.serverRunning or network.serverConnection ~= nil then
        return
    end

    local button = tolua.cast(GetEventSender(), "Button")
    local address = button:GetVar(StringHash("Address")):GetString()
    local port = button:GetVar(StringHash("Port")):GetInt()

    local identity = VariantMap()
    identity["PlayerName"] = playerName

    searching = false
    connectionText.text = "Connecting to " .. address .. "..."
    network:Connect(address, port, scene_, identity)
end

function HandleHostDiscovered(eventType, eventData)
    if not searching then
        return
    end

    local address = eventData["Address"]:GetString()
    local port = eventData["Port"]:GetInt()
    local beacon = eventData["Beacon"]:GetVariantMap()

    local label = beacon["Name"]:GetString() .. " (" .. beacon["Players"]:GetInt() .. " players) " .. address
    local key = address .. ":" .. port

    local existing = discoveredHosts[key]
    if existing ~= nil then
        local buttonText = tolua.cast(existing:GetChild(0), "Text")
        buttonText.text = label
        return
    end

    local button = CreateButton(hostList, label, 300)
    button:SetVar(StringHash("Address"), Variant(address))
    button:SetVar(StringHash("Port"), Variant(port))
    SubscribeToEvent(button, "Released", "HandleJoinPressed")
    discoveredHosts[key] = button
end

function HandleConnectionStatus(eventType, eventData)
    if eventType == StringHash("ServerConnected") then
        connectionText.text = "Connected"
        hostList:RemoveAllChildren()
        discoveredHosts = {}
    elseif eventType == StringHash("ConnectFailed") then
        connectionText.text = "Connection failed"
    elseif clientObjectID ~= 0 then
        StopSession()
        connectionText.text = "Disconnected from the host"
    end
end

function HandleClientIdentity(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local name = eventData["PlayerName"]:GetString()
    if name == "" then
        name = "Guest"
    end

    local playerNode = CreatePlayer(name, connection)
    table.insert(serverPlayers, { connection = connection, node = playerNode })
    connection.scene = scene_

    local remoteEventData = VariantMap()
    remoteEventData["ID"] = playerNode.ID
    connection:SendRemoteEvent(EVENT_CLIENT_OBJECT_ID, true, remoteEventData)

    UpdateBeacon()
end

function HandleClientDisconnected(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    for i, player in ipairs(serverPlayers) do
        if player.connection == connection then
            player.node:Remove()
            table.remove(serverPlayers, i)
            break
        end
    end

    UpdateBeacon()
end

function HandleClientObjectID(eventType, eventData)
    clientObjectID = eventData["ID"]:GetUInt()
end
