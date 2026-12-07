#include "Scripts/Utilities/Sample.as"

const uint16 GAME_PORT = 2350;
const String EVENT_CLIENT_OBJECT_ID = "LANClientObjectID";

const uint CTRL_FORWARD = 1;
const uint CTRL_BACK = 2;
const uint CTRL_LEFT = 4;
const uint CTRL_RIGHT = 8;

const float MOVE_SPEED = 8.0f;
const float ARENA_HALF_SIZE = 45.0f;
const uint NUM_DRONES = 24;
const float SEARCH_INTERVAL = 2.0f;
const float SMOOTHING_ON = 50.0f;
const float SMOOTHING_OFF = 1000.0f;

Array<int> LATENCIES = {0, 100, 250, 500};
Array<float> PACKET_LOSSES = {0.0f, 0.05f, 0.2f};
Array<int> UPDATE_FPS = {30, 10, 5};

String playerName;
Array<Connection@> serverConnections;
Array<Node@> serverPlayers;
Node@ hostPlayer;
Array<Node@> drones;
Node@ ghostNode;
uint clientObjectID = 0;
Array<String> discoveredKeys;
Array<Button@> discoveredButtons;
UIElement@ hostList;
Text@ statusText;
Text@ connectionText;
float searchTimer = 0.0f;
bool searching = false;
float droneTime = 0.0f;
uint latencyIndex = 0;
uint packetLossIndex = 0;
uint updateFpsIndex = 0;
bool smoothing = true;
bool prediction = false;

void Start()
{
    SampleStart();

    SetRandomSeed(time.systemTime);
    playerName = "Player" + String(RandomInt(1000, 9999));

    CreateScene();
    CreateUI();
    SetupViewport();
    SubscribeToEvents();
    SampleInitMouseMode(MM_FREE);
}

void CreateScene()
{
    scene_ = Scene();
    scene_.CreateComponent("Octree", LOCAL);

    Node@ zoneNode = scene_.CreateChild("Zone", LOCAL);
    Zone@ zone = zoneNode.CreateComponent("Zone");
    zone.boundingBox = BoundingBox(-1000.0f, 1000.0f);
    zone.ambientColor = Color(0.3f, 0.3f, 0.35f);
    zone.fogColor = Color(0.5f, 0.6f, 0.7f);
    zone.fogStart = 80.0f;
    zone.fogEnd = 150.0f;

    Node@ lightNode = scene_.CreateChild("DirectionalLight", LOCAL);
    lightNode.direction = Vector3(0.6f, -1.0f, 0.8f);
    Light@ light = lightNode.CreateComponent("Light");
    light.lightType = LIGHT_DIRECTIONAL;
    light.castShadows = true;
    light.shadowBias = BiasParameters(0.00025f, 0.5f);
    light.shadowCascade = CascadeParameters(15.0f, 50.0f, 200.0f, 0.0f, 0.8f);

    Node@ planeNode = scene_.CreateChild("Plane", LOCAL);
    planeNode.scale = Vector3(ARENA_HALF_SIZE * 2.0f + 10.0f, 1.0f, ARENA_HALF_SIZE * 2.0f + 10.0f);
    StaticModel@ planeObject = planeNode.CreateComponent("StaticModel");
    planeObject.model = cache.GetResource("Model", "Models/Plane.mdl");
    planeObject.material = cache.GetResource("Material", "Materials/StoneTiled.xml");

    cameraNode = scene_.CreateChild("Camera", LOCAL);
    Camera@ camera = cameraNode.CreateComponent("Camera");
    camera.farClip = 150.0f;
    UpdateCamera();
}

void CreateUI()
{
    Font@ font = cache.GetResource("Font", "Fonts/Anonymous Pro.ttf");
    ui.root.defaultStyle = cache.GetResource("XMLFile", "UI/DefaultStyle.xml");

    Window@ window = ui.root.CreateChild("Window");
    window.SetStyleAuto();
    window.SetLayout(LM_VERTICAL, 6, IntRect(8, 8, 8, 8));
    window.SetAlignment(HA_RIGHT, VA_TOP);
    window.SetPosition(-10, 10);
    window.minWidth = 320;

    Text@ nameText = window.CreateChild("Text");
    nameText.SetStyleAuto();
    nameText.text = "You are " + playerName;

    Button@ hostButton = CreateButton(window, "Host game", 300);
    Button@ searchButton = CreateButton(window, "Search LAN", 300);
    Button@ disconnectButton = CreateButton(window, "Disconnect", 300);
    SubscribeToEvent(hostButton, "Released", "HandleHostPressed");
    SubscribeToEvent(searchButton, "Released", "HandleSearchPressed");
    SubscribeToEvent(disconnectButton, "Released", "HandleDisconnectPressed");

    Text@ listTitle = window.CreateChild("Text");
    listTitle.SetStyleAuto();
    listTitle.text = "Games found (click to join):";

    hostList = window.CreateChild("UIElement");
    hostList.SetLayout(LM_VERTICAL, 4);

    connectionText = window.CreateChild("Text");
    connectionText.SetStyleAuto();
    connectionText.text = "Offline";

    statusText = ui.root.CreateChild("Text");
    statusText.SetFont(font, 13);
    statusText.SetPosition(10, 10);

    Text@ instructionText = ui.root.CreateChild("Text");
    instructionText.text =
        "WASD to move your player\n"
        "L latency, K packet loss, U server update rate (host)\n"
        "O motion smoothing, P client prediction (client)";
    instructionText.SetFont(font, 13);
    instructionText.textAlignment = HA_CENTER;
    instructionText.horizontalAlignment = HA_CENTER;
    instructionText.verticalAlignment = VA_BOTTOM;
    instructionText.SetPosition(0, -20);
}

Button@ CreateButton(UIElement@ parent, const String&in text, int width)
{
    Button@ button = parent.CreateChild("Button");
    button.SetStyleAuto();
    button.SetFixedHeight(26);
    button.SetFixedWidth(width);

    Text@ buttonText = button.CreateChild("Text");
    buttonText.SetStyleAuto();
    buttonText.SetAlignment(HA_CENTER, VA_CENTER);
    buttonText.text = text;
    return button;
}

void SetupViewport()
{
    Viewport@ viewport = Viewport(scene_, cameraNode.GetComponent("Camera"));
    renderer.viewports[0] = viewport;
}

void SubscribeToEvents()
{
    SubscribeToEvent("Update", "HandleUpdate");
    SubscribeToEvent("NetworkHostDiscovered", "HandleHostDiscovered");
    SubscribeToEvent("ServerConnected", "HandleConnectionStatus");
    SubscribeToEvent("ServerDisconnected", "HandleConnectionStatus");
    SubscribeToEvent("ConnectFailed", "HandleConnectionStatus");
    SubscribeToEvent("ClientIdentity", "HandleClientIdentity");
    SubscribeToEvent("ClientDisconnected", "HandleClientDisconnected");
    SubscribeToEvent(EVENT_CLIENT_OBJECT_ID, "HandleClientObjectID");

    network.RegisterRemoteEvent(EVENT_CLIENT_OBJECT_ID);
}

Node@ CreatePlayer(const String&in name, Connection@ owner)
{
    Node@ playerNode = scene_.CreateChild("Player");
    playerNode.position = Vector3(Random(10.0f) - 5.0f, 0.0f, Random(10.0f) - 5.0f);
    playerNode.owner = owner;

    Node@ modelNode = playerNode.CreateChild("Model");
    modelNode.position = Vector3(0.0f, 1.0f, 0.0f);
    modelNode.scale = Vector3(1.0f, 2.0f, 1.0f);
    StaticModel@ model = modelNode.CreateComponent("StaticModel");
    model.model = cache.GetResource("Model", "Models/Cylinder.mdl");
    model.material = cache.GetResource("Material", "Materials/StoneEnvMapSmall.xml");
    model.castShadows = true;

    Node@ labelNode = playerNode.CreateChild("Label");
    labelNode.position = Vector3(0.0f, 2.8f, 0.0f);
    Text3D@ label = labelNode.CreateComponent("Text3D");
    label.text = name;
    label.SetFont(cache.GetResource("Font", "Fonts/Anonymous Pro.ttf"), 30);
    label.SetAlignment(HA_CENTER, VA_CENTER);
    label.faceCameraMode = FC_ROTATE_XYZ;

    NetworkPriority@ priority = playerNode.CreateComponent("NetworkPriority");
    priority.distanceFactor = 1.0f;
    priority.minPriority = 20.0f;
    priority.alwaysUpdateOwner = true;

    return playerNode;
}

void CreateDrones()
{
    for (uint i = 0; i < NUM_DRONES; ++i)
    {
        Node@ droneNode = scene_.CreateChild("Drone");
        droneNode.SetScale(0.8f);
        StaticModel@ model = droneNode.CreateComponent("StaticModel");
        model.model = cache.GetResource("Model", "Models/Box.mdl");
        model.material = cache.GetResource("Material", "Materials/Mushroom.xml");
        model.castShadows = true;

        NetworkPriority@ priority = droneNode.CreateComponent("NetworkPriority");
        priority.basePriority = 100.0f;
        priority.distanceFactor = 3.0f;
        priority.minPriority = 5.0f;

        drones.Push(droneNode);
    }
}

void UpdateBeacon()
{
    VariantMap beacon;
    beacon["Name"] = playerName + "'s game";
    beacon["Players"] = int(serverPlayers.length) + 1;
    network.SetDiscoveryBeacon(beacon);
}

void StartSearch()
{
    searching = true;
    searchTimer = 0.0f;
    hostList.RemoveAllChildren();
    discoveredKeys.Clear();
    discoveredButtons.Clear();
    network.DiscoverHosts(GAME_PORT);
}

void StopSession()
{
    serverConnections.Clear();
    serverPlayers.Clear();

    if (network.serverConnection !is null)
    {
        network.Disconnect();
    }
    if (network.serverRunning)
    {
        network.StopServer();
    }

    scene_.Clear(true, false);
    drones.Clear();
    @hostPlayer = null;
    clientObjectID = 0;
    if (ghostNode !is null)
    {
        ghostNode.Remove();
        @ghostNode = null;
    }
    connectionText.text = "Offline";
}

Controls ReadControls()
{
    Controls controls;
    if (ui.focusElement !is null)
    {
        return controls;
    }

    controls.Set(CTRL_FORWARD, input.keyDown[KEY_W]);
    controls.Set(CTRL_BACK, input.keyDown[KEY_S]);
    controls.Set(CTRL_LEFT, input.keyDown[KEY_A]);
    controls.Set(CTRL_RIGHT, input.keyDown[KEY_D]);
    return controls;
}

Vector3 GetMoveVector(const Controls&in controls)
{
    Vector3 direction = Vector3::ZERO;
    if ((controls.buttons & CTRL_FORWARD) != 0)
    {
        direction += Vector3::FORWARD;
    }
    if ((controls.buttons & CTRL_BACK) != 0)
    {
        direction += Vector3::BACK;
    }
    if ((controls.buttons & CTRL_LEFT) != 0)
    {
        direction += Vector3::LEFT;
    }
    if ((controls.buttons & CTRL_RIGHT) != 0)
    {
        direction += Vector3::RIGHT;
    }
    return direction.Normalized();
}

void ReadSettingKeys()
{
    if (ui.focusElement !is null)
    {
        return;
    }

    if (input.keyPress[KEY_L])
    {
        latencyIndex = (latencyIndex + 1) % LATENCIES.length;
        network.SetSimulatedLatency(LATENCIES[latencyIndex]);
    }
    if (input.keyPress[KEY_K])
    {
        packetLossIndex = (packetLossIndex + 1) % PACKET_LOSSES.length;
        network.SetSimulatedPacketLoss(PACKET_LOSSES[packetLossIndex]);
    }
    if (input.keyPress[KEY_U])
    {
        updateFpsIndex = (updateFpsIndex + 1) % UPDATE_FPS.length;
        network.updateFps = UPDATE_FPS[updateFpsIndex];
    }
    if (input.keyPress[KEY_O])
    {
        smoothing = !smoothing;
        scene_.smoothingConstant = smoothing ? SMOOTHING_ON : SMOOTHING_OFF;
    }
    if (input.keyPress[KEY_P])
    {
        prediction = !prediction;
    }
}

void UpdateServer(float timeStep)
{
    if (!network.serverRunning)
    {
        return;
    }

    droneTime += timeStep;
    for (uint i = 0; i < drones.length; ++i)
    {
        float radius = 6.0f + i * 1.6f;
        float angle = droneTime * MOVE_SPEED / radius * M_RADTODEG + i * 37.0f;
        drones[i].position = Vector3(Cos(angle) * radius, 0.4f, Sin(angle) * radius);
        drones[i].rotation = Quaternion(0.0f, -angle, 0.0f);
    }

    if (hostPlayer !is null)
    {
        hostPlayer.Translate(GetMoveVector(ReadControls()) * MOVE_SPEED * timeStep, TS_WORLD);
    }

    for (uint i = 0; i < serverPlayers.length; ++i)
    {
        Node@ playerNode = serverPlayers[i];
        playerNode.Translate(GetMoveVector(serverConnections[i].controls) * MOVE_SPEED * timeStep, TS_WORLD);
        Vector3 position = playerNode.position;
        position.x = Clamp(position.x, -ARENA_HALF_SIZE, ARENA_HALF_SIZE);
        position.z = Clamp(position.z, -ARENA_HALF_SIZE, ARENA_HALF_SIZE);
        playerNode.position = position;
    }
}

void UpdateClient(float timeStep)
{
    Connection@ serverConnection = network.serverConnection;
    if (serverConnection is null)
    {
        return;
    }

    Controls controls = ReadControls();
    serverConnection.controls = controls;

    Node@ ownNode = scene_.GetNode(clientObjectID);
    if (ownNode is null)
    {
        return;
    }
    serverConnection.position = ownNode.position;

    if (!prediction)
    {
        if (ghostNode !is null)
        {
            ghostNode.Remove();
            @ghostNode = null;
        }
        return;
    }

    if (ghostNode is null)
    {
        @ghostNode = scene_.CreateChild("PredictedPlayer", LOCAL);
        ghostNode.position = ownNode.position;
        Node@ modelNode = ghostNode.CreateChild("Model", LOCAL);
        modelNode.position = Vector3(0.0f, 1.0f, 0.0f);
        modelNode.scale = Vector3(1.1f, 2.05f, 1.1f);
        StaticModel@ model = modelNode.CreateComponent("StaticModel");
        model.model = cache.GetResource("Model", "Models/Cylinder.mdl");
        model.material = cache.GetResource("Material", "Materials/GreenTransparent.xml");
    }

    ghostNode.Translate(GetMoveVector(controls) * MOVE_SPEED * timeStep, TS_WORLD);

    Vector3 error = ownNode.position - ghostNode.position;
    if (error.length > 5.0f)
    {
        ghostNode.position = ownNode.position;
    }
    else if (controls.buttons == 0)
    {
        ghostNode.Translate(error * Min(timeStep * 5.0f, 1.0f), TS_WORLD);
    }
}

void UpdateCamera()
{
    Vector3 target = Vector3::ZERO;
    Node@ ownNode = scene_.GetNode(clientObjectID);
    if (hostPlayer !is null)
    {
        target = hostPlayer.position;
    }
    else if (prediction && ghostNode !is null)
    {
        target = ghostNode.position;
    }
    else if (ownNode !is null)
    {
        target = ownNode.position;
    }

    cameraNode.position = target + Vector3(0.0f, 16.0f, -14.0f);
    cameraNode.LookAt(target);
}

void UpdateStatus()
{
    String text;

    if (network.serverRunning)
    {
        text += "Hosting on port " + String(uint(GAME_PORT)) + ", " + String(serverPlayers.length) + " client(s)\n";
        Array<Connection@>@ connections = network.clientConnections;
        for (uint i = 0; i < connections.length; ++i)
        {
            Connection@ connection = connections[i];
            text += "    " + connection.ToString() + "  ping " + String(int(connection.roundTripTime)) + " ms  out " +
                String(int(connection.bytesOutPerSec)) + " B/s\n";
        }
    }
    else if (network.serverConnection !is null)
    {
        Connection@ serverConnection = network.serverConnection;
        text += "Client of " + serverConnection.ToString() + "\n";
        text += "    ping " + String(int(serverConnection.roundTripTime)) + " ms  in " +
            String(int(serverConnection.bytesInPerSec)) + " B/s  out " + String(int(serverConnection.bytesOutPerSec)) +
            " B/s\n";
        Node@ ownNode = scene_.GetNode(clientObjectID);
        if (prediction && ghostNode !is null && ownNode !is null)
        {
            text += "    prediction error " + String((ownNode.position - ghostNode.position).length) + " m\n";
        }
    }
    else
    {
        text += searching ? "Searching the LAN...\n" : "Offline\n";
    }

    text += "\nSimulated latency " + String(LATENCIES[latencyIndex]) + " ms, packet loss " +
        String(int(PACKET_LOSSES[packetLossIndex] * 100.0f)) + " %\n";
    text += "Server update rate " + String(network.updateFps) + " fps\n";
    text += "Motion smoothing " + (smoothing ? "on" : "off") + ", client prediction " + (prediction ? "on" : "off") + "\n";
    text += "Drones far from you update less often (NetworkPriority)";

    statusText.text = text;
}

void HandleUpdate(StringHash eventType, VariantMap& eventData)
{
    float timeStep = eventData["TimeStep"].GetFloat();

    if (searching)
    {
        searchTimer += timeStep;
        if (searchTimer >= SEARCH_INTERVAL)
        {
            searchTimer = 0.0f;
            network.DiscoverHosts(GAME_PORT);
        }
    }

    ReadSettingKeys();
    UpdateServer(timeStep);
    UpdateClient(timeStep);
    UpdateCamera();
    UpdateStatus();
}

void HandleHostPressed(StringHash eventType, VariantMap& eventData)
{
    if (network.serverRunning || network.serverConnection !is null)
    {
        return;
    }

    searching = false;
    if (!network.StartServer(GAME_PORT))
    {
        connectionText.text = "Could not start the server";
        return;
    }

    network.updateFps = UPDATE_FPS[updateFpsIndex];
    scene_.smoothingConstant = smoothing ? SMOOTHING_ON : SMOOTHING_OFF;
    @hostPlayer = CreatePlayer(playerName, null);
    CreateDrones();
    UpdateBeacon();
    connectionText.text = "Hosting";
}

void HandleSearchPressed(StringHash eventType, VariantMap& eventData)
{
    if (network.serverRunning || network.serverConnection !is null)
    {
        return;
    }

    StartSearch();
}

void HandleDisconnectPressed(StringHash eventType, VariantMap& eventData)
{
    searching = false;
    StopSession();
}

void HandleJoinPressed(StringHash eventType, VariantMap& eventData)
{
    if (network.serverRunning || network.serverConnection !is null)
    {
        return;
    }

    Button@ button = GetEventSender();
    String address = button.vars["Address"].GetString();
    uint16 port = uint16(button.vars["Port"].GetInt());

    VariantMap identity;
    identity["PlayerName"] = playerName;

    searching = false;
    connectionText.text = "Connecting to " + address + "...";
    network.Connect(address, port, scene_, identity);
}

void HandleHostDiscovered(StringHash eventType, VariantMap& eventData)
{
    if (!searching)
    {
        return;
    }

    String address = eventData["Address"].GetString();
    int port = eventData["Port"].GetInt();
    VariantMap beacon = eventData["Beacon"].GetVariantMap();

    String label = beacon["Name"].GetString() + " (" + String(beacon["Players"].GetInt()) + " players) " + address;
    String key = address + ":" + String(port);

    int existing = discoveredKeys.Find(key);
    if (existing >= 0)
    {
        Text@ buttonText = discoveredButtons[existing].GetChild(0);
        buttonText.text = label;
        return;
    }

    Button@ button = CreateButton(hostList, label, 300);
    button.vars["Address"] = address;
    button.vars["Port"] = port;
    SubscribeToEvent(button, "Released", "HandleJoinPressed");
    discoveredKeys.Push(key);
    discoveredButtons.Push(button);
}

void HandleConnectionStatus(StringHash eventType, VariantMap& eventData)
{
    if (eventType == StringHash("ServerConnected"))
    {
        connectionText.text = "Connected";
        hostList.RemoveAllChildren();
        discoveredKeys.Clear();
        discoveredButtons.Clear();
    }
    else if (eventType == StringHash("ConnectFailed"))
    {
        connectionText.text = "Connection failed";
    }
    else if (clientObjectID != 0)
    {
        StopSession();
        connectionText.text = "Disconnected from the host";
    }
}

void HandleClientIdentity(StringHash eventType, VariantMap& eventData)
{
    Connection@ connection = eventData["Connection"].GetPtr();
    String name = eventData["PlayerName"].GetString();
    if (name.empty)
    {
        name = "Guest";
    }

    Node@ playerNode = CreatePlayer(name, connection);
    serverConnections.Push(connection);
    serverPlayers.Push(playerNode);
    connection.scene = scene_;

    VariantMap remoteEventData;
    remoteEventData["ID"] = playerNode.id;
    connection.SendRemoteEvent(EVENT_CLIENT_OBJECT_ID, true, remoteEventData);

    UpdateBeacon();
}

void HandleClientDisconnected(StringHash eventType, VariantMap& eventData)
{
    Connection@ connection = eventData["Connection"].GetPtr();
    for (uint i = 0; i < serverConnections.length; ++i)
    {
        if (serverConnections[i] is connection)
        {
            serverPlayers[i].Remove();
            serverConnections.Erase(i);
            serverPlayers.Erase(i);
            break;
        }
    }

    UpdateBeacon();
}

void HandleClientObjectID(StringHash eventType, VariantMap& eventData)
{
    clientObjectID = eventData["ID"].GetUInt();
}

String patchInstructions = "";
