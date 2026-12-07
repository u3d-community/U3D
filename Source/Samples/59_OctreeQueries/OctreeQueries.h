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

#include <Urho3D/Math/Ray.h>

#include "Sample.h"

namespace Urho3D
{

class Camera;
class Drawable;
class Light;
class Node;
class Scene;
class Text;
class Zone;

}

class OctreeQueries : public Sample
{
    URHO3D_OBJECT(OctreeQueries, Sample);

public:
    explicit OctreeQueries(Context* context);

    void Start() override;

private:
    enum QueryMode
    {
        QUERY_SPHERE = 0,
        QUERY_BOX,
        QUERY_FRUSTUM,
        QUERY_RAY,
        NUM_QUERY_MODES
    };

    void CreateScene();
    void CreateUI();
    void SetupViewport();
    void SubscribeToEvents();
    void MoveCamera(float timeStep);
    void ReadSettingKeys();
    void UpdateProbe();
    void RunQuery();
    void UpdateStatus();
    void HandleUpdate(StringHash eventType, VariantMap& eventData);
    void HandlePostRenderUpdate(StringHash eventType, VariantMap& eventData);

    PODVector<Drawable*> queryResult_;
    PODVector<Drawable*> mushrooms_;
    WeakPtr<Node> probeCameraNode_;
    WeakPtr<Light> maskedLight_;
    WeakPtr<Zone> globalZone_;
    WeakPtr<Text> statusText_;
    Vector3 probePosition_;
    Ray probeRay_;
    QueryMode queryMode_;
    float probeSize_;
    unsigned queryMaskIndex_;
    unsigned viewMaskIndex_;
    bool lightMaskLimited_;
    bool drawDistanceLimited_;
    bool drawDebug_;
};
