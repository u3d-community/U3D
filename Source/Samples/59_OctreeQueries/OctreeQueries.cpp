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
#include <Urho3D/Graphics/DebugRenderer.h>
#include <Urho3D/Graphics/Graphics.h>
#include <Urho3D/Graphics/Light.h>
#include <Urho3D/Graphics/Material.h>
#include <Urho3D/Graphics/Model.h>
#include <Urho3D/Graphics/Octree.h>
#include <Urho3D/Graphics/OctreeQuery.h>
#include <Urho3D/Graphics/Renderer.h>
#include <Urho3D/Graphics/StaticModel.h>
#include <Urho3D/Graphics/Zone.h>
#include <Urho3D/Input/Input.h>
#include <Urho3D/Resource/ResourceCache.h>
#include <Urho3D/Scene/Scene.h>
#include <Urho3D/UI/Cursor.h>
#include <Urho3D/UI/Font.h>
#include <Urho3D/UI/Text.h>
#include <Urho3D/UI/Text3D.h>
#include <Urho3D/UI/UI.h>

#include "OctreeQueries.h"

#include <Urho3D/DebugNew.h>

static const unsigned MASK_MUSHROOM = 0x1;
static const unsigned MASK_BOX = 0x2;
static const unsigned MASK_GROUND = 0x4;
static const unsigned MASK_LABEL = 0x8;

static const unsigned QUERY_MASKS[] = {MASK_MUSHROOM | MASK_BOX, MASK_MUSHROOM, MASK_BOX};
static const char* QUERY_MASK_NAMES[] = {"mushrooms and boxes", "mushrooms only", "boxes only"};
static const unsigned NUM_QUERY_MASKS = 3;

static const unsigned VIEW_MASKS[] = {DEFAULT_VIEWMASK, DEFAULT_VIEWMASK & ~MASK_MUSHROOM, DEFAULT_VIEWMASK & ~MASK_BOX};
static const char* VIEW_MASK_NAMES[] = {"everything", "everything but mushrooms", "everything but boxes"};
static const unsigned NUM_VIEW_MASKS = 3;

static const char* QUERY_MODE_NAMES[] = {"SphereOctreeQuery", "BoxOctreeQuery", "FrustumOctreeQuery", "RayOctreeQuery (all hits)"};

URHO3D_DEFINE_APPLICATION_MAIN(OctreeQueries)

OctreeQueries::OctreeQueries(Context* context) :
    Sample(context),
    probePosition_(Vector3::ZERO),
    queryMode_(QUERY_SPHERE),
    probeSize_(6.0f),
    queryMaskIndex_(0),
    viewMaskIndex_(0),
    lightMaskLimited_(false),
    drawDistanceLimited_(false),
    drawDebug_(false)
{
}

void OctreeQueries::Start()
{
    Sample::Start();
    CreateScene();
    CreateUI();
    SetupViewport();
    SubscribeToEvents();
    Sample::InitMouseMode(MM_RELATIVE);
}

void OctreeQueries::CreateScene()
{
    auto* cache = GetSubsystem<ResourceCache>();

    scene_ = new Scene(context_);
    scene_->CreateComponent<Octree>();
    scene_->CreateComponent<DebugRenderer>();

    Node* zoneNode = scene_->CreateChild("GlobalZone");
    globalZone_ = zoneNode->CreateComponent<Zone>();
    globalZone_->SetBoundingBox(BoundingBox(-1000.0f, 1000.0f));
    globalZone_->SetAmbientColor(Color(0.25f, 0.25f, 0.28f));
    globalZone_->SetFogColor(Color(0.6f, 0.65f, 0.7f));
    globalZone_->SetFogStart(40.0f);
    globalZone_->SetFogEnd(120.0f);
    globalZone_->SetFogHeight(-1.0f);
    globalZone_->SetFogHeightScale(0.7f);

    Node* priorityZoneNode = scene_->CreateChild("PriorityZone");
    priorityZoneNode->SetPosition(Vector3(35.0f, 0.0f, 35.0f));
    auto* priorityZone = priorityZoneNode->CreateComponent<Zone>();
    priorityZone->SetBoundingBox(BoundingBox(Vector3(-10.0f, -1.0f, -10.0f), Vector3(10.0f, 20.0f, 10.0f)));
    priorityZone->SetPriority(1);
    priorityZone->SetAmbientColor(Color(0.6f, 0.3f, 0.1f));
    priorityZone->SetFogColor(Color(0.6f, 0.65f, 0.7f));
    priorityZone->SetFogStart(40.0f);
    priorityZone->SetFogEnd(120.0f);

    Node* zoneLabelNode = priorityZoneNode->CreateChild("Label");
    zoneLabelNode->SetPosition(Vector3(0.0f, 6.0f, 0.0f));
    auto* zoneLabel = zoneLabelNode->CreateComponent<Text3D>();
    zoneLabel->SetText("Zone with priority 1");
    zoneLabel->SetFont(cache->GetResource<Font>("Fonts/Anonymous Pro.ttf"), 40);
    zoneLabel->SetAlignment(HA_CENTER, VA_CENTER);
    zoneLabel->SetFaceCameraMode(FC_ROTATE_XYZ);
    zoneLabel->SetViewMask(MASK_LABEL);

    Node* lightNode = scene_->CreateChild("DirectionalLight");
    lightNode->SetDirection(Vector3(0.6f, -1.0f, 0.8f));
    auto* light = lightNode->CreateComponent<Light>();
    light->SetLightType(LIGHT_DIRECTIONAL);
    light->SetColor(Color(0.7f, 0.7f, 0.7f));
    light->SetCastShadows(true);
    light->SetShadowBias(BiasParameters(0.00025f, 0.5f));
    light->SetShadowCascade(CascadeParameters(10.0f, 50.0f, 200.0f, 0.0f, 0.8f));

    Node* maskedLightNode = scene_->CreateChild("MaskedLight");
    maskedLightNode->SetPosition(Vector3(0.0f, 6.0f, 0.0f));
    maskedLight_ = maskedLightNode->CreateComponent<Light>();
    maskedLight_->SetLightType(LIGHT_POINT);
    maskedLight_->SetRange(30.0f);
    maskedLight_->SetColor(Color(1.5f, 0.2f, 0.2f));

    Node* planeNode = scene_->CreateChild("Plane");
    planeNode->SetScale(Vector3(120.0f, 1.0f, 120.0f));
    auto* planeObject = planeNode->CreateComponent<StaticModel>();
    planeObject->SetModel(cache->GetResource<Model>("Models/Plane.mdl"));
    planeObject->SetMaterial(cache->GetResource<Material>("Materials/StoneTiled.xml"));
    planeObject->SetViewMask(MASK_GROUND);

    const unsigned NUM_MUSHROOMS = 400;
    for (unsigned i = 0; i < NUM_MUSHROOMS; ++i)
    {
        Node* mushroomNode = scene_->CreateChild("Mushroom");
        mushroomNode->SetPosition(Vector3(Random(100.0f) - 50.0f, 0.0f, Random(100.0f) - 50.0f));
        mushroomNode->SetRotation(Quaternion(0.0f, Random(360.0f), 0.0f));
        mushroomNode->SetScale(0.6f + Random(1.4f));
        auto* mushroom = mushroomNode->CreateComponent<StaticModel>();
        mushroom->SetModel(cache->GetResource<Model>("Models/Mushroom.mdl"));
        mushroom->SetMaterial(cache->GetResource<Material>("Materials/Mushroom.xml"));
        mushroom->SetCastShadows(true);
        mushroom->SetViewMask(MASK_MUSHROOM);
        mushroom->SetLightMask(MASK_MUSHROOM);
        mushrooms_.Push(mushroom);
    }

    const unsigned NUM_BOXES = 60;
    for (unsigned i = 0; i < NUM_BOXES; ++i)
    {
        Node* boxNode = scene_->CreateChild("Box");
        float size = 1.0f + Random(2.0f);
        boxNode->SetPosition(Vector3(Random(100.0f) - 50.0f, size * 0.5f, Random(100.0f) - 50.0f));
        boxNode->SetRotation(Quaternion(0.0f, Random(360.0f), 0.0f));
        boxNode->SetScale(size);
        auto* box = boxNode->CreateComponent<StaticModel>();
        box->SetModel(cache->GetResource<Model>("Models/Box.mdl"));
        box->SetMaterial(cache->GetResource<Material>("Materials/Stone.xml"));
        box->SetCastShadows(true);
        box->SetViewMask(MASK_BOX);
        box->SetLightMask(MASK_BOX);
    }

    const unsigned NUM_WALLS = 6;
    for (unsigned i = 0; i < NUM_WALLS; ++i)
    {
        Node* wallNode = scene_->CreateChild("Wall");
        float angle = i * 360.0f / NUM_WALLS;
        wallNode->SetPosition(Vector3(Sin(angle) * 22.0f, 4.0f, Cos(angle) * 22.0f));
        wallNode->SetRotation(Quaternion(0.0f, angle, 0.0f));
        wallNode->SetScale(Vector3(14.0f, 8.0f, 1.0f));
        auto* wall = wallNode->CreateComponent<StaticModel>();
        wall->SetModel(cache->GetResource<Model>("Models/Box.mdl"));
        wall->SetMaterial(cache->GetResource<Material>("Materials/Stone.xml"));
        wall->SetCastShadows(true);
        wall->SetOccluder(true);
        wall->SetViewMask(MASK_BOX);
        wall->SetLightMask(MASK_BOX);
    }

    probeCameraNode_ = scene_->CreateChild("ProbeCamera");
    auto* probeCamera = probeCameraNode_->CreateComponent<Camera>();
    probeCamera->SetFov(50.0f);
    probeCamera->SetNearClip(0.5f);
    probeCamera->SetFarClip(20.0f);

    cameraNode_ = scene_->CreateChild("Camera");
    auto* camera = cameraNode_->CreateComponent<Camera>();
    camera->SetFarClip(200.0f);
    cameraNode_->SetPosition(Vector3(0.0f, 30.0f, -45.0f));
    pitch_ = 35.0f;
    cameraNode_->SetRotation(Quaternion(pitch_, yaw_, 0.0f));
}

void OctreeQueries::CreateUI()
{
    auto* cache = GetSubsystem<ResourceCache>();
    auto* ui = GetSubsystem<UI>();
    auto* font = cache->GetResource<Font>("Fonts/Anonymous Pro.ttf");

    SharedPtr<Cursor> cursor(new Cursor(context_));
    cursor->SetStyleAuto(cache->GetResource<XMLFile>("UI/DefaultStyle.xml"));
    ui->SetCursor(cursor);
    auto* graphics = GetSubsystem<Graphics>();
    cursor->SetPosition(graphics->GetWidth() / 2, graphics->GetHeight() / 2);

    auto* instructionText = ui->GetRoot()->CreateChild<Text>();
    instructionText->SetText(
        "WASD to move, RMB to rotate view, the cursor places the query probe\n"
        "Tab query type, mouse wheel probe size, M query view mask\n"
        "V camera view mask, N red light mask, G mushroom draw distance\n"
        "PageUp / PageDown LOD bias, H height fog, 7 occlusion, Space debug geometry"
    );
    instructionText->SetFont(font, 13);
    instructionText->SetTextAlignment(HA_CENTER);
    instructionText->SetHorizontalAlignment(HA_CENTER);
    instructionText->SetVerticalAlignment(VA_BOTTOM);
    instructionText->SetPosition(0, -20);

    statusText_ = ui->GetRoot()->CreateChild<Text>();
    statusText_->SetFont(font, 13);
    statusText_->SetPosition(10, 10);
}

void OctreeQueries::SetupViewport()
{
    auto* renderer = GetSubsystem<Renderer>();
    SharedPtr<Viewport> viewport(new Viewport(context_, scene_, cameraNode_->GetComponent<Camera>()));
    renderer->SetViewport(0, viewport);
}

void OctreeQueries::SubscribeToEvents()
{
    SubscribeToEvent(E_UPDATE, URHO3D_HANDLER(OctreeQueries, HandleUpdate));
    SubscribeToEvent(E_POSTRENDERUPDATE, URHO3D_HANDLER(OctreeQueries, HandlePostRenderUpdate));
}

void OctreeQueries::MoveCamera(float timeStep)
{
    auto* ui = GetSubsystem<UI>();
    auto* input = GetSubsystem<Input>();
    ui->GetCursor()->SetVisible(!input->GetMouseButtonDown(MOUSEB_RIGHT));

    if (ui->GetFocusElement())
    {
        return;
    }

    const float MOVE_SPEED = 20.0f;
    const float MOUSE_SENSITIVITY = 0.1f;

    if (!ui->GetCursor()->IsVisible())
    {
        IntVector2 mouseMove = input->GetMouseMove();
        yaw_ += MOUSE_SENSITIVITY * mouseMove.x_;
        pitch_ += MOUSE_SENSITIVITY * mouseMove.y_;
        pitch_ = Clamp(pitch_, -90.0f, 90.0f);
        cameraNode_->SetRotation(Quaternion(pitch_, yaw_, 0.0f));
    }

    if (input->GetKeyDown(KEY_W))
    {
        cameraNode_->Translate(Vector3::FORWARD * MOVE_SPEED * timeStep);
    }
    if (input->GetKeyDown(KEY_S))
    {
        cameraNode_->Translate(Vector3::BACK * MOVE_SPEED * timeStep);
    }
    if (input->GetKeyDown(KEY_A))
    {
        cameraNode_->Translate(Vector3::LEFT * MOVE_SPEED * timeStep);
    }
    if (input->GetKeyDown(KEY_D))
    {
        cameraNode_->Translate(Vector3::RIGHT * MOVE_SPEED * timeStep);
    }
}

void OctreeQueries::ReadSettingKeys()
{
    if (GetSubsystem<UI>()->GetFocusElement())
    {
        return;
    }

    auto* input = GetSubsystem<Input>();
    auto* camera = cameraNode_->GetComponent<Camera>();

    if (input->GetKeyPress(KEY_TAB))
    {
        queryMode_ = (QueryMode)((queryMode_ + 1) % NUM_QUERY_MODES);
    }
    if (input->GetMouseMoveWheel())
    {
        probeSize_ = Clamp(probeSize_ + input->GetMouseMoveWheel(), 1.0f, 30.0f);
    }
    if (input->GetKeyPress(KEY_M))
    {
        queryMaskIndex_ = (queryMaskIndex_ + 1) % NUM_QUERY_MASKS;
    }
    if (input->GetKeyPress(KEY_V))
    {
        viewMaskIndex_ = (viewMaskIndex_ + 1) % NUM_VIEW_MASKS;
        camera->SetViewMask(VIEW_MASKS[viewMaskIndex_]);
    }
    if (input->GetKeyPress(KEY_N))
    {
        lightMaskLimited_ = !lightMaskLimited_;
        maskedLight_->SetLightMask(lightMaskLimited_ ? MASK_BOX : DEFAULT_LIGHTMASK);
    }
    if (input->GetKeyPress(KEY_G))
    {
        drawDistanceLimited_ = !drawDistanceLimited_;
        for (Drawable* mushroom : mushrooms_)
        {
            mushroom->SetDrawDistance(drawDistanceLimited_ ? 40.0f : 0.0f);
        }
    }
    if (input->GetKeyPress(KEY_PAGEUP))
    {
        camera->SetLodBias(Min(camera->GetLodBias() * 2.0f, 16.0f));
    }
    if (input->GetKeyPress(KEY_PAGEDOWN))
    {
        camera->SetLodBias(Max(camera->GetLodBias() * 0.5f, 0.0625f));
    }
    if (input->GetKeyPress(KEY_H))
    {
        globalZone_->SetHeightFog(!globalZone_->GetHeightFog());
    }
    if (input->GetKeyPress(KEY_SPACE))
    {
        drawDebug_ = !drawDebug_;
    }
}

void OctreeQueries::UpdateProbe()
{
    auto* ui = GetSubsystem<UI>();
    if (ui->GetCursor()->IsVisible())
    {
        IntVector2 pos = ui->GetCursorPosition();
        auto* graphics = GetSubsystem<Graphics>();
        auto* camera = cameraNode_->GetComponent<Camera>();
        Ray cameraRay = camera->GetScreenRay((float)pos.x_ / graphics->GetWidth(), (float)pos.y_ / graphics->GetHeight());
        probeRay_ = cameraRay;
        float distance = cameraRay.HitDistance(Plane(Vector3::UP, Vector3::ZERO));
        if (distance < M_INFINITY)
        {
            probePosition_ = cameraRay.origin_ + cameraRay.direction_ * distance;
        }
    }

    probeCameraNode_->SetPosition(probePosition_ + Vector3(0.0f, 2.0f, 0.0f));
    probeCameraNode_->Yaw(30.0f * GetSubsystem<Time>()->GetTimeStep(), TS_WORLD);
    probeCameraNode_->GetComponent<Camera>()->SetFarClip(probeSize_ * 3.0f);
}

void OctreeQueries::RunQuery()
{
    auto* octree = scene_->GetComponent<Octree>();
    unsigned viewMask = QUERY_MASKS[queryMaskIndex_];
    Vector3 center = probePosition_ + Vector3(0.0f, 0.5f, 0.0f);

    queryResult_.Clear();
    if (queryMode_ == QUERY_SPHERE)
    {
        SphereOctreeQuery query(queryResult_, Sphere(center, probeSize_), DRAWABLE_GEOMETRY, viewMask);
        octree->GetDrawables(query);
    }
    else if (queryMode_ == QUERY_BOX)
    {
        Vector3 halfSize(probeSize_, probeSize_, probeSize_);
        BoxOctreeQuery query(queryResult_, BoundingBox(center - halfSize, center + halfSize), DRAWABLE_GEOMETRY, viewMask);
        octree->GetDrawables(query);
    }
    else if (queryMode_ == QUERY_FRUSTUM)
    {
        FrustumOctreeQuery query(queryResult_, probeCameraNode_->GetComponent<Camera>()->GetFrustum(), DRAWABLE_GEOMETRY, viewMask);
        octree->GetDrawables(query);
    }
    else
    {
        PODVector<RayQueryResult> rayResults;
        RayOctreeQuery query(rayResults, probeRay_, RAY_AABB, 250.0f, DRAWABLE_GEOMETRY, viewMask);
        octree->Raycast(query);
        for (const RayQueryResult& result : rayResults)
        {
            queryResult_.Push(result.drawable_);
        }
    }
}

void OctreeQueries::UpdateStatus()
{
    auto* renderer = GetSubsystem<Renderer>();
    auto* camera = cameraNode_->GetComponent<Camera>();
    bool occlusion = renderer->GetMaxOccluderTriangles() > 0;

    statusText_->SetText(
        String(QUERY_MODE_NAMES[queryMode_]) + " found " + String(queryResult_.Size()) + " drawables (" +
        QUERY_MASK_NAMES[queryMaskIndex_] + ")\n"
        "Camera view mask: " + VIEW_MASK_NAMES[viewMaskIndex_] + "\n"
        "Red light mask: " + String(lightMaskLimited_ ? "boxes only" : "everything") + "\n"
        "Mushroom draw distance: " + String(drawDistanceLimited_ ? "40" : "unlimited") + "\n"
        "LOD bias " + String(camera->GetLodBias()) + ", height fog " + String(globalZone_->GetHeightFog() ? "on" : "off") +
        ", occlusion " + String(occlusion ? "on" : "off") + "\n\n"
        "Rendered: " + String(renderer->GetNumGeometries(true)) + " geometries, " + String(renderer->GetNumBatches()) + " batches, " +
        String(renderer->GetNumLights(true)) + " lights, " + String(renderer->GetNumOccluders(true)) + " occluders"
    );
}

void OctreeQueries::HandleUpdate(StringHash eventType, VariantMap& eventData)
{
    using namespace Update;

    float timeStep = eventData[P_TIMESTEP].GetFloat();
    MoveCamera(timeStep);
    ReadSettingKeys();
    UpdateProbe();
    RunQuery();
    UpdateStatus();
}

void OctreeQueries::HandlePostRenderUpdate(StringHash eventType, VariantMap& eventData)
{
    auto* debug = scene_->GetComponent<DebugRenderer>();
    Vector3 center = probePosition_ + Vector3(0.0f, 0.5f, 0.0f);

    if (queryMode_ == QUERY_SPHERE)
    {
        debug->AddSphere(Sphere(center, probeSize_), Color::CYAN, false);
    }
    else if (queryMode_ == QUERY_BOX)
    {
        Vector3 halfSize(probeSize_, probeSize_, probeSize_);
        debug->AddBoundingBox(BoundingBox(center - halfSize, center + halfSize), Color::CYAN, false);
    }
    else if (queryMode_ == QUERY_FRUSTUM)
    {
        debug->AddFrustum(probeCameraNode_->GetComponent<Camera>()->GetFrustum(), Color::CYAN, false);
    }
    else
    {
        debug->AddLine(probeRay_.origin_ + probeRay_.direction_ * 2.0f, probeRay_.origin_ + probeRay_.direction_ * 250.0f, Color::CYAN, false);
    }

    for (Drawable* drawable : queryResult_)
    {
        debug->AddBoundingBox(drawable->GetWorldBoundingBox(), Color::YELLOW, false);
    }

    if (drawDebug_)
    {
        GetSubsystem<Renderer>()->DrawDebugGeometry(false);
    }
}
