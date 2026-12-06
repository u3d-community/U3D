#include "TestUtils.h"
#include <Urho3D/Core/Timer.h>
#include <Urho3D/Network/Connection.h>
#include <Urho3D/Network/Network.h>
#include <Urho3D/Network/NetworkPriority.h>
#include <Urho3D/Resource/ResourceCache.h>
#include <Urho3D/Scene/Scene.h>
#include <Urho3D/Scene/SplinePath.h>

#include <functional>

using namespace Urho3D;
using namespace U3DTest;

TEST_CASE("NetworkPriority clamps settings and schedules updates", "[Network]")
{
    TestContext context;
    NetworkPriority priority(context);
    REQUIRE_EQ_F(priority.GetBasePriority(), 100.0f);
    priority.SetBasePriority(-1.0f);
    priority.SetDistanceFactor(-1.0f);
    priority.SetMinPriority(-1.0f);
    REQUIRE_EQ_F(priority.GetBasePriority(), 0.0f);
    REQUIRE_EQ_F(priority.GetDistanceFactor(), 0.0f);
    REQUIRE_EQ_F(priority.GetMinPriority(), 0.0f);
    priority.SetBasePriority(50.0f);
    priority.SetDistanceFactor(2.0f);
    priority.SetMinPriority(10.0f);
    priority.SetAlwaysUpdateOwner(false);
    float accumulator = 0.0f;
    REQUIRE_FALSE(priority.CheckUpdate(10.0f, accumulator));
    REQUIRE_EQ_F(accumulator, 30.0f);
    REQUIRE_FALSE(priority.CheckUpdate(10.0f, accumulator));
    REQUIRE_FALSE(priority.CheckUpdate(10.0f, accumulator));
    REQUIRE(priority.CheckUpdate(10.0f, accumulator));
    REQUIRE_EQ_F(accumulator, 20.0f);
    REQUIRE_FALSE(priority.GetAlwaysUpdateOwner());
}

TEST_CASE("Network settings and remote event allowlist", "[Network]")
{
    Network* network = HeadlessContext()->GetSubsystem<Network>();
    REQUIRE(network != nullptr);
    network->SetUpdateFps(0);
    REQUIRE(network->GetUpdateFps() == 1);
    network->SetUpdateFps(120);
    REQUIRE(network->GetUpdateFps() == 120);
    network->SetSimulatedLatency(-10);
    REQUIRE(network->GetSimulatedLatency() == 0);
    network->SetSimulatedLatency(25);
    REQUIRE(network->GetSimulatedLatency() == 25);
    network->SetSimulatedPacketLoss(-1.0f);
    REQUIRE_EQ_F(network->GetSimulatedPacketLoss(), 0.0f);
    network->SetSimulatedPacketLoss(2.0f);
    REQUIRE_EQ_F(network->GetSimulatedPacketLoss(), 1.0f);
    const StringHash eventType("UnitTestRemoteEvent");
    REQUIRE_FALSE(network->CheckRemoteEvent(eventType));
    network->RegisterRemoteEvent(eventType);
    REQUIRE(network->CheckRemoteEvent(eventType));
    network->UnregisterRemoteEvent(eventType);
    REQUIRE_FALSE(network->CheckRemoteEvent(eventType));
    network->RegisterRemoteEvent(eventType);
    network->UnregisterAllRemoteEvents();
    REQUIRE_FALSE(network->CheckRemoteEvent(eventType));
    network->SetPackageCacheDir(ScratchPath("network-cache"));
    REQUIRE(network->GetPackageCacheDir().EndsWith("/"));
    REQUIRE_FALSE(network->IsServerRunning());
    REQUIRE(network->GetServerConnection() == nullptr);
    REQUIRE(network->GetClientConnections().Empty());
}

namespace
{

class ReplicationContext
{
public:
    ReplicationContext()
    {
        context_->RegisterSubsystem(new ResourceCache(context_));
        RegisterSceneLibrary(context_);
        network_ = new Network(context_);
        context_->RegisterSubsystem(network_);
        scene_ = new Scene(context_);
    }

    TestContext context_;
    Network* network_;
    SharedPtr<Scene> scene_;
};

bool PumpUntil(ReplicationContext& server, ReplicationContext& client, const std::function<bool()>& done)
{
    for (unsigned i = 0; i < 300; ++i)
    {
        server.network_->Update(1.0f);
        client.network_->Update(1.0f);
        if (done())
        {
            return true;
        }
        server.network_->PostUpdate(1.0f);
        client.network_->PostUpdate(1.0f);
        Time::Sleep(10);
    }
    return false;
}

}

TEST_CASE("Clients drop nodes and components detached on the server while still referenced", "[Network]")
{
    const unsigned short port = 47813;
    ReplicationContext server;
    ReplicationContext client;
    REQUIRE(server.network_->StartServer(port));
    REQUIRE(client.network_->Connect("127.0.0.1", port, client.scene_));

    REQUIRE(PumpUntil(server, client, [&]() { return server.network_->GetClientConnections().Size() == 1; }));
    Connection* connection = server.network_->GetClientConnections()[0];
    connection->SetScene(server.scene_);

    SharedPtr<Node> detachedNode(server.scene_->CreateChild("Detached"));
    Node* keptNode = server.scene_->CreateChild("Kept");
    SharedPtr<SplinePath> detachedComponent(keptNode->CreateComponent<SplinePath>());
    const unsigned detachedNodeID = detachedNode->GetID();
    const unsigned keptNodeID = keptNode->GetID();

    REQUIRE(PumpUntil(server, client, [&]()
    {
        Node* replicatedKept = client.scene_->GetNode(keptNodeID);
        return client.scene_->GetNode(detachedNodeID) && replicatedKept && replicatedKept->GetComponent<SplinePath>();
    }));

    SECTION("a removed node")
    {
        detachedNode->Remove();
        REQUIRE(detachedNode->GetScene() == nullptr);
        REQUIRE(PumpUntil(server, client, [&]() { return client.scene_->GetNode(detachedNodeID) == nullptr; }));
        REQUIRE(client.scene_->GetNode(keptNodeID) != nullptr);
    }

    SECTION("a removed component")
    {
        keptNode->RemoveComponent(detachedComponent);
        REQUIRE(detachedComponent->GetNode() == nullptr);
        REQUIRE(PumpUntil(server, client, [&]() { return client.scene_->GetNode(keptNodeID)->GetComponent<SplinePath>() == nullptr; }));
        REQUIRE(client.scene_->GetNode(detachedNodeID) != nullptr);
    }

    client.network_->Disconnect();
    server.network_->StopServer();
}
