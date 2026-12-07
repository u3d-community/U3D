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

#include <Urho3D/Graphics/AnimationState.h>

#include "Sample.h"

namespace Urho3D
{

class AnimationController;
class Node;
class Text;

}

class AnimationBlending : public Sample
{
    URHO3D_OBJECT(AnimationBlending, Sample);

public:
    explicit AnimationBlending(Context* context);

    void Setup() override;
    void Start() override;

private:
    enum RootMotionState
    {
        RM_NONE,
        RM_ACTIVE,
        RM_FADING
    };

    struct Footprint
    {
        Vector3 position_;
        float age_;
    };

    void CreateScene();
    void CreateInstructions();
    void SetupViewport();
    void SubscribeToEvents();
    void SetupLocomotion();
    void AddFootstepTriggers(const String& animationName, float leftTime, float rightTime);
    void MoveCamera(float timeStep);
    void UpdateLocomotion(float timeStep);
    void PlayOverlay(const String& animationName, const String& startBoneName);
    void StartRootMotion();
    void ApplyRootMotion();
    void UpdateStatus();
    void HandleUpdate(StringHash eventType, VariantMap& eventData);
    void HandleSceneDrawableUpdateFinished(StringHash eventType, VariantMap& eventData);
    void HandleAnimationTrigger(StringHash eventType, VariantMap& eventData);
    void HandleAnimationFinished(StringHash eventType, VariantMap& eventData);
    void HandlePostRenderUpdate(StringHash eventType, VariantMap& eventData);

    SharedPtr<Node> mutantNode_;
    WeakPtr<Node> modelNode_;
    WeakPtr<AnimationController> controller_;
    WeakPtr<Node> hipsNode_;
    WeakPtr<Text> statusText_;
    Vector3 hipsBindPosition_;
    float speed_;
    float targetSpeed_;
    RootMotionState rootMotionState_;
    Vector3 rootMotionOffset_;
    AnimationBlendMode overlayBlendMode_;
    String overlayName_;
    unsigned footstepCount_;
    Vector<Footprint> footprints_;
    bool drawDebug_;
};
