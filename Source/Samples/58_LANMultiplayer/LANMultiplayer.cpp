//
// Copyright (c) 2008-2022 the Urho3D project.
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
//


#include <Urho3D/Core/CoreEvents.h>
#include <Urho3D/Core/Timer.h>
#include <Urho3D/Engine/Engine.h>
#include <Urho3D/Graphics/Camera.h>
#include <Urho3D/Graphics/Light.h>
#include <Urho3D/Graphics/Material.h>
#include <Urho3D/Graphics/Model.h>
#include <Urho3D/Graphics/Octree.h>
#include <Urho3D/Graphics/Renderer.h>
#include <Urho3D/Graphics/StaticModel.h>
#include <Urho3D/Graphics/Zone.h>
#include <Urho3D/Input/Input.h>
#include <Urho3D/Network/Connection.h>
#include <Urho3D/Network/Network.h>
#include <Urho3D/Network/NetworkEvents.h>
#include <Urho3D/Network/NetworkPriority.h>
#include <Urho3D/Resource/ResourceCache.h>
#include <Urho3D/Scene/Scene.h>
#include <Urho3D/UI/Button.h>
#include <Urho3D/UI/Font.h>
#include <Urho3D/UI/Text.h>
#include <Urho3D/UI/Text3D.h>
#include <Urho3D/UI/UI.h>
#include <Urho3D/UI/UIEvents.h>
#include <Urho3D/UI/Window.h>

#include "LANMultiplayer.h"

#include <Urho3D/DebugNew.h>

static const unsigned short GAME_PORT = 2350;
static const StringHash E_CLIENTOBJECTID("LANClientObjectID");
static const StringHash P_ID("ID");
static const StringHash VAR_ADDRESS("Address");
static const StringHash VAR_PORT("Port");

static const unsigned CTRL_FORWARD = 1;
static const unsigned CTRL_BACK = 2;
static const unsigned CTRL_LEFT = 4;
static const unsigned CTRL_RIGHT = 8;

static const float MOVE_SPEED = 8.0f;
static const float ARENA_HALF_SIZE = 45.0f;
static const unsigned NUM_DRONES = 24;
static const float SEARCH_INTERVAL = 2.0f;
static const float SMOOTHING_ON = 50.0f;
static const float SMOOTHING_OFF = 1000.0f;

static const int LATENCIES[] = {0, 100, 250, 500};
static const unsigned NUM_LATENCIES = 4;
static const float PACKET_LOSSES[] = {0.0f, 0.05f, 0.2f};
static const unsigned NUM_PACKET_LOSSES = 3;
static const int UPDATE_FPS[] = {30, 10, 5};
static const unsigned NUM_UPDATE_FPS = 3;

URHO3D_DEFINE_APPLICATION_MAIN(LANMultiplayer)

LANMultiplayer::LANMultiplayer(Context* context) :
    Sample(context),
    clientObjectID_(0),
    searchTimer_(0.0f),
    searching_(false),
    droneTime_(0.0f),
    latencyIndex_(0),
    packetLossIndex_(0),
    updateFpsIndex_(0),
    smoothing_(true),
    prediction_(false)
{
}

void LANMultiplayer::Start()
{
    Sample::Start();

    SetRandomSeed(Time::GetSystemTime());
    playerName_ = "Player" + String(Random(1000, 9999));

    CreateScene();
    CreateUI();
    SetupViewport();
    SubscribeToEvents();
    Sample::InitMouseMode(MM_FREE);
}

void LANMultiplayer::CreateScene()
{
    auto* cache = GetSubsystem<ResourceCache>();

    scene_ = new Scene(context_);
    scene_->CreateComponent<Octree>(LOCAL);

    Node* zoneNode = scene_->CreateChild("Zone", LOCAL);
    auto* zone = zoneNode->CreateComponent<Zone>();
    zone->SetBoundingBox(BoundingBox(-1000.0f, 1000.0f));
    zone->SetAmbientColor(Color(0.3f, 0.3f, 0.35f));
    zone->SetFogColor(Color(0.5f, 0.6f, 0.7f));
    zone->SetFogStart(80.0f);
    zone->SetFogEnd(150.0f);

    Node* lightNode = scene_->CreateChild("DirectionalLight", LOCAL);
    lightNode->SetDirection(Vector3(0.6f, -1.0f, 0.8f));
    auto* light = lightNode->CreateComponent<Light>();
    light->SetLightType(LIGHT_DIRECTIONAL);
    light->SetCastShadows(true);
    light->SetShadowBias(BiasParameters(0.00025f, 0.5f));
    light->SetShadowCascade(CascadeParameters(15.0f, 50.0f, 200.0f, 0.0f, 0.8f));

    Node* planeNode = scene_->CreateChild("Plane", LOCAL);
    planeNode->SetScale(Vector3(ARENA_HALF_SIZE * 2.0f + 10.0f, 1.0f, ARENA_HALF_SIZE * 2.0f + 10.0f));
    auto* planeObject = planeNode->CreateComponent<StaticModel>();
    planeObject->SetModel(cache->GetResource<Model>("Models/Plane.mdl"));
    planeObject->SetMaterial(cache->GetResource<Material>("Materials/StoneTiled.xml"));

    cameraNode_ = scene_->CreateChild("Camera", LOCAL);
    auto* camera = cameraNode_->CreateComponent<Camera>();
    camera->SetFarClip(150.0f);
    UpdateCamera();
}

void LANMultiplayer::CreateUI()
{
    auto* cache = GetSubsystem<ResourceCache>();
    auto* ui = GetSubsystem<UI>();
    UIElement* root = ui->GetRoot();
    auto* font = cache->GetResource<Font>("Fonts/Anonymous Pro.ttf");
    root->SetDefaultStyle(cache->GetResource<XMLFile>("UI/DefaultStyle.xml"));

    auto* window = root->CreateChild<Window>();
    window->SetStyleAuto();
    window->SetLayout(LM_VERTICAL, 6, IntRect(8, 8, 8, 8));
    window->SetAlignment(HA_RIGHT, VA_TOP);
    window->SetPosition(-10, 10);
    window->SetMinWidth(320);

    auto* nameText = window->CreateChild<Text>();
    nameText->SetStyleAuto();
    nameText->SetText("You are " + playerName_);

    Button* hostButton = CreateButton(window, "Host game", 300);
    Button* searchButton = CreateButton(window, "Search LAN", 300);
    Button* disconnectButton = CreateButton(window, "Disconnect", 300);
    SubscribeToEvent(hostButton, E_RELEASED, URHO3D_HANDLER(LANMultiplayer, HandleHostPressed));
    SubscribeToEvent(searchButton, E_RELEASED, URHO3D_HANDLER(LANMultiplayer, HandleSearchPressed));
    SubscribeToEvent(disconnectButton, E_RELEASED, URHO3D_HANDLER(LANMultiplayer, HandleDisconnectPressed));

    auto* listTitle = window->CreateChild<Text>();
    listTitle->SetStyleAuto();
    listTitle->SetText("Games found (click to join):");

    hostList_ = window->CreateChild<UIElement>();
    hostList_->SetLayout(LM_VERTICAL, 4);

    connectionText_ = window->CreateChild<Text>();
    connectionText_->SetStyleAuto();
    connectionText_->SetText("Offline");

    statusText_ = root->CreateChild<Text>();
    statusText_->SetFont(font, 13);
    statusText_->SetPosition(10, 10);

    auto* instructionText = root->CreateChild<Text>();
    instructionText->SetText(
        "WASD to move your player\n"
        "L latency, K packet loss, U server update rate (host)\n"
        "O motion smoothing, P client prediction (client)"
    );
    instructionText->SetFont(font, 13);
    instructionText->SetTextAlignment(HA_CENTER);
    instructionText->SetHorizontalAlignment(HA_CENTER);
    instructionText->SetVerticalAlignment(VA_BOTTOM);
    instructionText->SetPosition(0, -20);
}

Button* LANMultiplayer::CreateButton(UIElement* parent, const String& text, int width)
{
    auto* button = parent->CreateChild<Button>();
    button->SetStyleAuto();
    button->SetFixedHeight(26);
    button->SetFixedWidth(width);

    auto* buttonText = button->CreateChild<Text>();
    buttonText->SetStyleAuto();
    buttonText->SetAlignment(HA_CENTER, VA_CENTER);
    buttonText->SetText(text);
    return button;
}

void LANMultiplayer::SetupViewport()
{
    auto* renderer = GetSubsystem<Renderer>();
    SharedPtr<Viewport> viewport(new Viewport(context_, scene_, cameraNode_->GetComponent<Camera>()));
    renderer->SetViewport(0, viewport);
}

void LANMultiplayer::SubscribeToEvents()
{
    SubscribeToEvent(E_UPDATE, URHO3D_HANDLER(LANMultiplayer, HandleUpdate));
    SubscribeToEvent(E_NETWORKHOSTDISCOVERED, URHO3D_HANDLER(LANMultiplayer, HandleHostDiscovered));
    SubscribeToEvent(E_SERVERCONNECTED, URHO3D_HANDLER(LANMultiplayer, HandleConnectionStatus));
    SubscribeToEvent(E_SERVERDISCONNECTED, URHO3D_HANDLER(LANMultiplayer, HandleConnectionStatus));
    SubscribeToEvent(E_CONNECTFAILED, URHO3D_HANDLER(LANMultiplayer, HandleConnectionStatus));
    SubscribeToEvent(E_CLIENTIDENTITY, URHO3D_HANDLER(LANMultiplayer, HandleClientIdentity));
    SubscribeToEvent(E_CLIENTDISCONNECTED, URHO3D_HANDLER(LANMultiplayer, HandleClientDisconnected));
    SubscribeToEvent(E_CLIENTOBJECTID, URHO3D_HANDLER(LANMultiplayer, HandleClientObjectID));

    GetSubsystem<Network>()->RegisterRemoteEvent(E_CLIENTOBJECTID);
}

Node* LANMultiplayer::CreatePlayer(const String& name, Connection* owner)
{
    auto* cache = GetSubsystem<ResourceCache>();

    Node* playerNode = scene_->CreateChild("Player");
    playerNode->SetPosition(Vector3(Random(10.0f) - 5.0f, 0.0f, Random(10.0f) - 5.0f));
    playerNode->SetOwner(owner);

    Node* modelNode = playerNode->CreateChild("Model");
    modelNode->SetPosition(Vector3(0.0f, 1.0f, 0.0f));
    modelNode->SetScale(Vector3(1.0f, 2.0f, 1.0f));
    auto* model = modelNode->CreateComponent<StaticModel>();
    model->SetModel(cache->GetResource<Model>("Models/Cylinder.mdl"));
    model->SetMaterial(cache->GetResource<Material>("Materials/StoneEnvMapSmall.xml"));
    model->SetCastShadows(true);

    Node* labelNode = playerNode->CreateChild("Label");
    labelNode->SetPosition(Vector3(0.0f, 2.8f, 0.0f));
    auto* label = labelNode->CreateComponent<Text3D>();
    label->SetText(name);
    label->SetFont(cache->GetResource<Font>("Fonts/Anonymous Pro.ttf"), 30);
    label->SetAlignment(HA_CENTER, VA_CENTER);
    label->SetFaceCameraMode(FC_ROTATE_XYZ);

    auto* priority = playerNode->CreateComponent<NetworkPriority>();
    priority->SetDistanceFactor(1.0f);
    priority->SetMinPriority(20.0f);
    priority->SetAlwaysUpdateOwner(true);

    return playerNode;
}

void LANMultiplayer::CreateDrones()
{
    auto* cache = GetSubsystem<ResourceCache>();

    for (unsigned i = 0; i < NUM_DRONES; ++i)
    {
        Node* droneNode = scene_->CreateChild("Drone");
        droneNode->SetScale(0.8f);
        auto* model = droneNode->CreateComponent<StaticModel>();
        model->SetModel(cache->GetResource<Model>("Models/Box.mdl"));
        model->SetMaterial(cache->GetResource<Material>("Materials/Mushroom.xml"));
        model->SetCastShadows(true);

        auto* priority = droneNode->CreateComponent<NetworkPriority>();
        priority->SetBasePriority(100.0f);
        priority->SetDistanceFactor(3.0f);
        priority->SetMinPriority(5.0f);

        drones_.Push(WeakPtr<Node>(droneNode));
    }
}

void LANMultiplayer::UpdateBeacon()
{
    VariantMap beacon;
    beacon["Name"] = playerName_ + "'s game";
    beacon["Players"] = (int)serverPlayers_.Size() + 1;
    GetSubsystem<Network>()->SetDiscoveryBeacon(beacon);
}

void LANMultiplayer::StartSearch()
{
    searching_ = true;
    searchTimer_ = 0.0f;
    hostList_->RemoveAllChildren();
    discoveredHosts_.Clear();
    GetSubsystem<Network>()->DiscoverHosts(GAME_PORT);
}

void LANMultiplayer::StopSession()
{
    auto* network = GetSubsystem<Network>();
    if (network->GetServerConnection())
    {
        network->Disconnect();
    }
    if (network->IsServerRunning())
    {
        network->StopServer();
    }

    scene_->Clear(true, false);
    serverPlayers_.Clear();
    drones_.Clear();
    hostPlayer_.Reset();
    clientObjectID_ = 0;
    if (ghostNode_)
    {
        ghostNode_->Remove();
        ghostNode_.Reset();
    }
    connectionText_->SetText("Offline");
}

Controls LANMultiplayer::ReadControls() const
{
    Controls controls;
    if (GetSubsystem<UI>()->GetFocusElement())
    {
        return controls;
    }

    auto* input = GetSubsystem<Input>();
    controls.Set(CTRL_FORWARD, input->GetKeyDown(KEY_W));
    controls.Set(CTRL_BACK, input->GetKeyDown(KEY_S));
    controls.Set(CTRL_LEFT, input->GetKeyDown(KEY_A));
    controls.Set(CTRL_RIGHT, input->GetKeyDown(KEY_D));
    return controls;
}

Vector3 LANMultiplayer::GetMoveVector(const Controls& controls) const
{
    Vector3 direction = Vector3::ZERO;
    if (controls.buttons_ & CTRL_FORWARD)
    {
        direction += Vector3::FORWARD;
    }
    if (controls.buttons_ & CTRL_BACK)
    {
        direction += Vector3::BACK;
    }
    if (controls.buttons_ & CTRL_LEFT)
    {
        direction += Vector3::LEFT;
    }
    if (controls.buttons_ & CTRL_RIGHT)
    {
        direction += Vector3::RIGHT;
    }
    return direction.Normalized();
}

void LANMultiplayer::ReadSettingKeys()
{
    if (GetSubsystem<UI>()->GetFocusElement())
    {
        return;
    }

    auto* input = GetSubsystem<Input>();
    auto* network = GetSubsystem<Network>();

    if (input->GetKeyPress(KEY_L))
    {
        latencyIndex_ = (latencyIndex_ + 1) % NUM_LATENCIES;
        network->SetSimulatedLatency(LATENCIES[latencyIndex_]);
    }
    if (input->GetKeyPress(KEY_K))
    {
        packetLossIndex_ = (packetLossIndex_ + 1) % NUM_PACKET_LOSSES;
        network->SetSimulatedPacketLoss(PACKET_LOSSES[packetLossIndex_]);
    }
    if (input->GetKeyPress(KEY_U))
    {
        updateFpsIndex_ = (updateFpsIndex_ + 1) % NUM_UPDATE_FPS;
        network->SetUpdateFps(UPDATE_FPS[updateFpsIndex_]);
    }
    if (input->GetKeyPress(KEY_O))
    {
        smoothing_ = !smoothing_;
        scene_->SetSmoothingConstant(smoothing_ ? SMOOTHING_ON : SMOOTHING_OFF);
    }
    if (input->GetKeyPress(KEY_P))
    {
        prediction_ = !prediction_;
    }
}

void LANMultiplayer::UpdateServer(float timeStep)
{
    if (!GetSubsystem<Network>()->IsServerRunning())
    {
        return;
    }

    droneTime_ += timeStep;
    for (unsigned i = 0; i < drones_.Size(); ++i)
    {
        if (!drones_[i])
        {
            continue;
        }
        float radius = 6.0f + i * 1.6f;
        float angle = droneTime_ * MOVE_SPEED / radius * M_RADTODEG + i * 37.0f;
        drones_[i]->SetPosition(Vector3(Cos(angle) * radius, 0.4f, Sin(angle) * radius));
        drones_[i]->SetRotation(Quaternion(0.0f, -angle, 0.0f));
    }

    if (hostPlayer_)
    {
        hostPlayer_->Translate(GetMoveVector(ReadControls()) * MOVE_SPEED * timeStep, TS_WORLD);
    }

    for (HashMap<Connection*, WeakPtr<Node> >::Iterator i = serverPlayers_.Begin(); i != serverPlayers_.End(); ++i)
    {
        Node* playerNode = i->second_;
        if (playerNode)
        {
            playerNode->Translate(GetMoveVector(i->first_->GetControls()) * MOVE_SPEED * timeStep, TS_WORLD);
            Vector3 position = playerNode->GetPosition();
            position.x_ = Clamp(position.x_, -ARENA_HALF_SIZE, ARENA_HALF_SIZE);
            position.z_ = Clamp(position.z_, -ARENA_HALF_SIZE, ARENA_HALF_SIZE);
            playerNode->SetPosition(position);
        }
    }
}

void LANMultiplayer::UpdateClient(float timeStep)
{
    Connection* serverConnection = GetSubsystem<Network>()->GetServerConnection();
    if (!serverConnection)
    {
        return;
    }

    Controls controls = ReadControls();
    serverConnection->SetControls(controls);

    Node* ownNode = scene_->GetNode(clientObjectID_);
    if (!ownNode)
    {
        return;
    }
    serverConnection->SetPosition(ownNode->GetPosition());

    if (!prediction_)
    {
        if (ghostNode_)
        {
            ghostNode_->Remove();
            ghostNode_.Reset();
        }
        return;
    }

    if (!ghostNode_)
    {
        auto* cache = GetSubsystem<ResourceCache>();
        ghostNode_ = scene_->CreateChild("PredictedPlayer", LOCAL);
        ghostNode_->SetPosition(ownNode->GetPosition());
        Node* modelNode = ghostNode_->CreateChild("Model", LOCAL);
        modelNode->SetPosition(Vector3(0.0f, 1.0f, 0.0f));
        modelNode->SetScale(Vector3(1.1f, 2.05f, 1.1f));
        auto* model = modelNode->CreateComponent<StaticModel>();
        model->SetModel(cache->GetResource<Model>("Models/Cylinder.mdl"));
        model->SetMaterial(cache->GetResource<Material>("Materials/GreenTransparent.xml"));
    }

    ghostNode_->Translate(GetMoveVector(controls) * MOVE_SPEED * timeStep, TS_WORLD);

    Vector3 error = ownNode->GetPosition() - ghostNode_->GetPosition();
    if (error.Length() > 5.0f)
    {
        ghostNode_->SetPosition(ownNode->GetPosition());
    }
    else if (!controls.buttons_)
    {
        ghostNode_->Translate(error * Min(timeStep * 5.0f, 1.0f), TS_WORLD);
    }
}

void LANMultiplayer::UpdateCamera()
{
    Vector3 target = Vector3::ZERO;
    if (hostPlayer_)
    {
        target = hostPlayer_->GetPosition();
    }
    else if (prediction_ && ghostNode_)
    {
        target = ghostNode_->GetPosition();
    }
    else if (Node* ownNode = scene_->GetNode(clientObjectID_))
    {
        target = ownNode->GetPosition();
    }

    cameraNode_->SetPosition(target + Vector3(0.0f, 16.0f, -14.0f));
    cameraNode_->LookAt(target);
}

void LANMultiplayer::UpdateStatus()
{
    auto* network = GetSubsystem<Network>();
    String text;

    if (network->IsServerRunning())
    {
        text += "Hosting on port " + String(GAME_PORT) + ", " + String(serverPlayers_.Size()) + " client(s)\n";
        Vector<SharedPtr<Connection> > connections = network->GetClientConnections();
        for (const SharedPtr<Connection>& connection : connections)
        {
            text += "    " + connection->ToString() + "  ping " + String((int)connection->GetRoundTripTime()) + " ms  out " +
                String((int)connection->GetBytesOutPerSec()) + " B/s\n";
        }
    }
    else if (Connection* serverConnection = network->GetServerConnection())
    {
        text += "Client of " + serverConnection->ToString() + "\n";
        text += "    ping " + String((int)serverConnection->GetRoundTripTime()) + " ms  in " +
            String((int)serverConnection->GetBytesInPerSec()) + " B/s  out " + String((int)serverConnection->GetBytesOutPerSec()) +
            " B/s\n";
        Node* ownNode = scene_->GetNode(clientObjectID_);
        if (prediction_ && ghostNode_ && ownNode)
        {
            text += "    prediction error " + String((ownNode->GetPosition() - ghostNode_->GetPosition()).Length()) + " m\n";
        }
    }
    else
    {
        text += searching_ ? "Searching the LAN...\n" : "Offline\n";
    }

    text += "\nSimulated latency " + String(LATENCIES[latencyIndex_]) + " ms, packet loss " +
        String((int)(PACKET_LOSSES[packetLossIndex_] * 100.0f)) + " %\n";
    text += "Server update rate " + String(network->GetUpdateFps()) + " fps\n";
    text += "Motion smoothing " + String(smoothing_ ? "on" : "off") + ", client prediction " + String(prediction_ ? "on" : "off") + "\n";
    text += "Drones far from you update less often (NetworkPriority)";

    statusText_->SetText(text);
}

void LANMultiplayer::HandleUpdate(StringHash eventType, VariantMap& eventData)
{
    using namespace Update;

    float timeStep = eventData[P_TIMESTEP].GetFloat();

    if (searching_)
    {
        searchTimer_ += timeStep;
        if (searchTimer_ >= SEARCH_INTERVAL)
        {
            searchTimer_ = 0.0f;
            GetSubsystem<Network>()->DiscoverHosts(GAME_PORT);
        }
    }

    ReadSettingKeys();
    UpdateServer(timeStep);
    UpdateClient(timeStep);
    UpdateCamera();
    UpdateStatus();
}

void LANMultiplayer::HandleHostPressed(StringHash eventType, VariantMap& eventData)
{
    auto* network = GetSubsystem<Network>();
    if (network->IsServerRunning() || network->GetServerConnection())
    {
        return;
    }

    searching_ = false;
    if (!network->StartServer(GAME_PORT))
    {
        connectionText_->SetText("Could not start the server");
        return;
    }

    network->SetUpdateFps(UPDATE_FPS[updateFpsIndex_]);
    scene_->SetSmoothingConstant(smoothing_ ? SMOOTHING_ON : SMOOTHING_OFF);
    hostPlayer_ = CreatePlayer(playerName_, nullptr);
    CreateDrones();
    UpdateBeacon();
    connectionText_->SetText("Hosting");
}

void LANMultiplayer::HandleSearchPressed(StringHash eventType, VariantMap& eventData)
{
    auto* network = GetSubsystem<Network>();
    if (network->IsServerRunning() || network->GetServerConnection())
    {
        return;
    }

    StartSearch();
}

void LANMultiplayer::HandleDisconnectPressed(StringHash eventType, VariantMap& eventData)
{
    searching_ = false;
    StopSession();
}

void LANMultiplayer::HandleJoinPressed(StringHash eventType, VariantMap& eventData)
{
    auto* network = GetSubsystem<Network>();
    if (network->IsServerRunning() || network->GetServerConnection())
    {
        return;
    }

    auto* button = static_cast<Button*>(GetEventSender());
    String address = button->GetVar(VAR_ADDRESS).GetString();
    auto port = (unsigned short)button->GetVar(VAR_PORT).GetInt();

    VariantMap identity;
    identity["PlayerName"] = playerName_;

    searching_ = false;
    connectionText_->SetText("Connecting to " + address + "...");
    network->Connect(address, port, scene_, identity);
}

void LANMultiplayer::HandleHostDiscovered(StringHash eventType, VariantMap& eventData)
{
    using namespace NetworkHostDiscovered;

    if (!searching_)
    {
        return;
    }

    String address = eventData[P_ADDRESS].GetString();
    int port = eventData[P_PORT].GetInt();
    VariantMap beacon = eventData[P_BEACON].GetVariantMap();

    String label = beacon["Name"].GetString() + " (" + String(beacon["Players"].GetInt()) + " players) " + address;
    String key = address + ":" + String(port);

    HashMap<String, WeakPtr<Button> >::Iterator existing = discoveredHosts_.Find(key);
    if (existing != discoveredHosts_.End() && existing->second_)
    {
        existing->second_->GetChildStaticCast<Text>(0)->SetText(label);
        return;
    }

    Button* button = CreateButton(hostList_, label, 300);
    button->SetVar(VAR_ADDRESS, address);
    button->SetVar(VAR_PORT, port);
    SubscribeToEvent(button, E_RELEASED, URHO3D_HANDLER(LANMultiplayer, HandleJoinPressed));
    discoveredHosts_[key] = button;
}

void LANMultiplayer::HandleConnectionStatus(StringHash eventType, VariantMap& eventData)
{
    if (eventType == E_SERVERCONNECTED)
    {
        connectionText_->SetText("Connected");
        hostList_->RemoveAllChildren();
        discoveredHosts_.Clear();
    }
    else if (eventType == E_CONNECTFAILED)
    {
        connectionText_->SetText("Connection failed");
    }
    else if (clientObjectID_)
    {
        StopSession();
        connectionText_->SetText("Disconnected from the host");
    }
}

void LANMultiplayer::HandleClientIdentity(StringHash eventType, VariantMap& eventData)
{
    using namespace ClientIdentity;

    auto* connection = static_cast<Connection*>(eventData[P_CONNECTION].GetPtr());
    String name = eventData["PlayerName"].GetString();
    if (name.Empty())
    {
        name = "Guest";
    }

    Node* playerNode = CreatePlayer(name, connection);
    serverPlayers_[connection] = playerNode;
    connection->SetScene(scene_);

    VariantMap remoteEventData;
    remoteEventData[P_ID] = playerNode->GetID();
    connection->SendRemoteEvent(E_CLIENTOBJECTID, true, remoteEventData);

    UpdateBeacon();
}

void LANMultiplayer::HandleClientDisconnected(StringHash eventType, VariantMap& eventData)
{
    using namespace ClientDisconnected;

    auto* connection = static_cast<Connection*>(eventData[P_CONNECTION].GetPtr());
    HashMap<Connection*, WeakPtr<Node> >::Iterator i = serverPlayers_.Find(connection);
    if (i != serverPlayers_.End())
    {
        if (i->second_)
        {
            i->second_->Remove();
        }
        serverPlayers_.Erase(i);
    }

    UpdateBeacon();
}

void LANMultiplayer::HandleClientObjectID(StringHash eventType, VariantMap& eventData)
{
    clientObjectID_ = eventData[P_ID].GetUInt();
}
