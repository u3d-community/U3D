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

#include "Sample.h"

namespace Urho3D
{

class Node;
class Scene;
class SoundSource3D;
class Text;

}

class Audio3D : public Sample
{
    URHO3D_OBJECT(Audio3D, Sample);

public:
    explicit Audio3D(Context* context);

    void Setup() override;
    void Start() override;

private:
    SoundSource3D* CreateEmitter(const String& name, const String& modelName, const Vector3& position, const String& soundName,
        const String& soundType, float nearDistance, float farDistance);
    void CreateScene();
    void CreateUI();
    void SetupViewport();
    void SubscribeToEvents();
    void MoveCamera(float timeStep);
    void SpawnExplosion();
    bool Raycast(float maxDistance, Vector3& hitPos);
    void SetRolloff(float rolloff);
    void UpdateStatus();
    void HandleUpdate(StringHash eventType, VariantMap& eventData);
    void HandlePostRenderUpdate(StringHash eventType, VariantMap& eventData);

    Vector<WeakPtr<SoundSource3D> > sources_;
    WeakPtr<Node> orbitPivot_;
    WeakPtr<Node> speakerNode_;
    WeakPtr<Text> statusText_;
    float rolloff_;
    bool musicPaused_;
    bool ambientMuted_;
    bool drawDebug_;
};
