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
class ParticleEffect;
class ParticleEmitter;
class Scene;
class Text;

}

class ParticleEffects : public Sample
{
    URHO3D_OBJECT(ParticleEffects, Sample);

public:
    explicit ParticleEffects(Context* context);

    void Start() override;

private:
    void CreateScene();
    void CreateGalleryEmitter(const String& label, ParticleEffect* effect, const Vector3& position);
    SharedPtr<ParticleEffect> CreateFountainEffect();
    void CreateOrbitingEmitter();
    void CreateUI();
    void SetupViewport();
    void SubscribeToEvents();
    void MoveCamera(float timeStep);
    void SpawnBurst();
    bool Raycast(float maxDistance, Vector3& hitPos);
    void ToggleEmitting();
    void UpdateStatus();
    void HandleUpdate(StringHash eventType, VariantMap& eventData);
    void HandleBurstFinished(StringHash eventType, VariantMap& eventData);

    SharedPtr<ParticleEffect> fountainEffect_;
    SharedPtr<ParticleEffect> orbitEffect_;
    SharedPtr<ParticleEffect> burstEffect_;
    WeakPtr<ParticleEmitter> fountainEmitter_;
    WeakPtr<ParticleEmitter> orbitEmitter_;
    WeakPtr<Node> orbitPivot_;
    WeakPtr<Text> statusText_;
    Vector<WeakPtr<ParticleEmitter> > galleryEmitters_;
    unsigned emitterTypeIndex_;
    bool gravityEnabled_;
    bool emitting_;
    unsigned burstsSpawned_;
    unsigned burstsFinished_;
};
