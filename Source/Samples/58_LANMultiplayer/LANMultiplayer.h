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


#pragma once

#include <Urho3D/Input/Controls.h>

#include "Sample.h"

namespace Urho3D
{

class Button;
class Connection;
class Node;
class Scene;
class Text;
class UIElement;

}

class LANMultiplayer : public Sample
{
    URHO3D_OBJECT(LANMultiplayer, Sample);

public:
    explicit LANMultiplayer(Context* context);

    void Start() override;

private:
    void CreateScene();
    void CreateUI();
    Button* CreateButton(UIElement* parent, const String& text, int width);
    void SetupViewport();
    void SubscribeToEvents();
    Node* CreatePlayer(const String& name, Connection* owner);
    void CreateDrones();
    void UpdateBeacon();
    void StartSearch();
    void StopSession();
    Controls ReadControls() const;
    Vector3 GetMoveVector(const Controls& controls) const;
    void ReadSettingKeys();
    void UpdateServer(float timeStep);
    void UpdateClient(float timeStep);
    void UpdateCamera();
    void UpdateStatus();
    void HandleUpdate(StringHash eventType, VariantMap& eventData);
    void HandleHostPressed(StringHash eventType, VariantMap& eventData);
    void HandleSearchPressed(StringHash eventType, VariantMap& eventData);
    void HandleDisconnectPressed(StringHash eventType, VariantMap& eventData);
    void HandleJoinPressed(StringHash eventType, VariantMap& eventData);
    void HandleHostDiscovered(StringHash eventType, VariantMap& eventData);
    void HandleConnectionStatus(StringHash eventType, VariantMap& eventData);
    void HandleClientIdentity(StringHash eventType, VariantMap& eventData);
    void HandleClientDisconnected(StringHash eventType, VariantMap& eventData);
    void HandleClientObjectID(StringHash eventType, VariantMap& eventData);

    String playerName_;
    HashMap<Connection*, WeakPtr<Node> > serverPlayers_;
    WeakPtr<Node> hostPlayer_;
    Vector<WeakPtr<Node> > drones_;
    SharedPtr<Node> ghostNode_;
    unsigned clientObjectID_;
    HashMap<String, WeakPtr<Button> > discoveredHosts_;
    WeakPtr<UIElement> hostList_;
    WeakPtr<Text> statusText_;
    WeakPtr<Text> connectionText_;
    float searchTimer_;
    bool searching_;
    float droneTime_;
    unsigned latencyIndex_;
    unsigned packetLossIndex_;
    unsigned updateFpsIndex_;
    bool smoothing_;
    bool prediction_;
};
