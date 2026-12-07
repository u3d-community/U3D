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
#include <Urho3D/Engine/Engine.h>
#include <Urho3D/Graphics/Camera.h>
#include <Urho3D/Graphics/DrawableEvents.h>
#include <Urho3D/Graphics/Graphics.h>
#include <Urho3D/Graphics/Light.h>
#include <Urho3D/Graphics/Material.h>
#include <Urho3D/Graphics/Model.h>
#include <Urho3D/Graphics/Octree.h>
#include <Urho3D/Graphics/OctreeQuery.h>
#include <Urho3D/Graphics/ParticleEffect.h>
#include <Urho3D/Graphics/ParticleEmitter.h>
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

#include "ParticleEffects.h"

#include <Urho3D/DebugNew.h>

static const EmitterType EMITTER_TYPES[] = {EMITTER_SPHERE, EMITTER_BOX, EMITTER_SPHEREVOLUME, EMITTER_CYLINDER, EMITTER_RING};
static const char* EMITTER_TYPE_NAMES[] = {"Sphere", "Box", "SphereVolume", "Cylinder", "Ring"};
static const unsigned NUM_EMITTER_TYPES = 5;
static const unsigned FOUNTAIN_PARTICLES = 1500;

URHO3D_DEFINE_APPLICATION_MAIN(ParticleEffects)

ParticleEffects::ParticleEffects(Context* context) :
    Sample(context),
    emitterTypeIndex_(0),
    gravityEnabled_(true),
    emitting_(true),
    burstsSpawned_(0),
    burstsFinished_(0)
{
}

void ParticleEffects::Start()
{
    Sample::Start();
    CreateScene();
    CreateUI();
    SetupViewport();
    SubscribeToEvents();
    Sample::InitMouseMode(MM_RELATIVE);
}

void ParticleEffects::CreateScene()
{
    auto* cache = GetSubsystem<ResourceCache>();

    scene_ = new Scene(context_);
    scene_->CreateComponent<Octree>();

    Node* zoneNode = scene_->CreateChild("Zone");
    auto* zone = zoneNode->CreateComponent<Zone>();
    zone->SetBoundingBox(BoundingBox(-1000.0f, 1000.0f));
    zone->SetAmbientColor(Color(0.1f, 0.1f, 0.12f));
    zone->SetFogColor(Color(0.02f, 0.02f, 0.04f));
    zone->SetFogStart(40.0f);
    zone->SetFogEnd(100.0f);

    Node* lightNode = scene_->CreateChild("DirectionalLight");
    lightNode->SetDirection(Vector3(0.4f, -1.0f, 0.6f));
    auto* light = lightNode->CreateComponent<Light>();
    light->SetLightType(LIGHT_DIRECTIONAL);
    light->SetColor(Color(0.3f, 0.3f, 0.35f));

    Node* planeNode = scene_->CreateChild("Plane");
    planeNode->SetScale(Vector3(80.0f, 1.0f, 80.0f));
    auto* planeObject = planeNode->CreateComponent<StaticModel>();
    planeObject->SetModel(cache->GetResource<Model>("Models/Plane.mdl"));
    planeObject->SetMaterial(cache->GetResource<Material>("Materials/StoneTiled.xml"));

    CreateGalleryEmitter("Fire.xml", cache->GetResource<ParticleEffect>("Particle/Fire.xml"), Vector3(-10.0f, 0.0f, 10.0f));
    CreateGalleryEmitter("SmokeStack.xml", cache->GetResource<ParticleEffect>("Particle/SmokeStack.xml"), Vector3(-5.0f, 0.0f, 10.0f));
    CreateGalleryEmitter("Disco.xml", cache->GetResource<ParticleEffect>("Particle/Disco.xml"), Vector3(0.0f, 0.0f, 10.0f));
    CreateGalleryEmitter("Dust.xml", cache->GetResource<ParticleEffect>("Particle/Dust.xml"), Vector3(5.0f, 0.0f, 10.0f));

    fountainEffect_ = CreateFountainEffect();
    CreateGalleryEmitter("Built in code", fountainEffect_, Vector3(10.0f, 0.0f, 10.0f));
    fountainEmitter_ = galleryEmitters_.Back();

    burstEffect_ = cache->GetResource<ParticleEffect>("Particle/Burst.xml")->Clone();
    burstEffect_->SetActiveTime(0.1f);
    burstEffect_->SetMinParticleSize(Vector2(0.1f, 0.6f));
    burstEffect_->SetMaxParticleSize(Vector2(0.15f, 1.2f));

    CreateOrbitingEmitter();

    cameraNode_ = scene_->CreateChild("Camera");
    auto* camera = cameraNode_->CreateComponent<Camera>();
    camera->SetFarClip(100.0f);
    cameraNode_->SetPosition(Vector3(0.0f, 7.0f, -14.0f));
    pitch_ = 15.0f;
    cameraNode_->SetRotation(Quaternion(pitch_, yaw_, 0.0f));
}

void ParticleEffects::CreateGalleryEmitter(const String& label, ParticleEffect* effect, const Vector3& position)
{
    auto* cache = GetSubsystem<ResourceCache>();

    Node* pedestalNode = scene_->CreateChild("Pedestal");
    pedestalNode->SetPosition(position + Vector3(0.0f, 0.5f, 0.0f));
    pedestalNode->SetScale(Vector3(1.5f, 1.0f, 1.5f));
    auto* pedestal = pedestalNode->CreateComponent<StaticModel>();
    pedestal->SetModel(cache->GetResource<Model>("Models/Box.mdl"));
    pedestal->SetMaterial(cache->GetResource<Material>("Materials/Stone.xml"));

    Node* emitterNode = scene_->CreateChild("Emitter");
    emitterNode->SetPosition(position + Vector3(0.0f, 1.0f, 0.0f));
    auto* emitter = emitterNode->CreateComponent<ParticleEmitter>();
    emitter->SetEffect(effect);
    galleryEmitters_.Push(WeakPtr<ParticleEmitter>(emitter));

    Node* labelNode = scene_->CreateChild("Label");
    labelNode->SetPosition(position + Vector3(0.0f, 0.4f, -1.2f));
    auto* text = labelNode->CreateComponent<Text3D>();
    text->SetText(label);
    text->SetFont(cache->GetResource<Font>("Fonts/Anonymous Pro.ttf"), 32);
    text->SetAlignment(HA_CENTER, VA_CENTER);
    text->SetFaceCameraMode(FC_ROTATE_XYZ);
}

SharedPtr<ParticleEffect> ParticleEffects::CreateFountainEffect()
{
    auto* cache = GetSubsystem<ResourceCache>();

    SharedPtr<ParticleEffect> effect(new ParticleEffect(context_));
    effect->SetMaterial(cache->GetResource<Material>("Materials/Particle.xml"));
    effect->SetNumParticles(FOUNTAIN_PARTICLES);
    effect->SetEmitterType(EMITTER_TYPES[emitterTypeIndex_]);
    effect->SetEmitterSize(Vector3(1.0f, 0.2f, 1.0f));
    effect->SetMinDirection(Vector3(-0.2f, 1.0f, -0.2f));
    effect->SetMaxDirection(Vector3(0.2f, 1.0f, 0.2f));
    effect->SetMinVelocity(6.0f);
    effect->SetMaxVelocity(8.0f);
    effect->SetConstantForce(Vector3(0.0f, -9.81f, 0.0f));
    effect->SetDampingForce(0.3f);
    effect->SetMinEmissionRate(300.0f);
    effect->SetMaxEmissionRate(300.0f);
    effect->SetMinTimeToLive(2.0f);
    effect->SetMaxTimeToLive(2.5f);
    effect->SetMinParticleSize(Vector2(0.1f, 0.1f));
    effect->SetMaxParticleSize(Vector2(0.2f, 0.2f));
    effect->SetSizeMul(0.7f);
    effect->SetFaceCameraMode(FC_ROTATE_XYZ);
    effect->AddColorTime(Color(0.4f, 0.7f, 1.0f, 1.0f), 0.0f);
    effect->AddColorTime(Color(0.1f, 0.3f, 0.9f, 1.0f), 1.0f);
    effect->AddColorTime(Color(0.0f, 0.0f, 0.0f, 0.0f), 2.5f);
    return effect;
}

void ParticleEffects::CreateOrbitingEmitter()
{
    auto* cache = GetSubsystem<ResourceCache>();

    orbitEffect_ = cache->GetResource<ParticleEffect>("Particle/Fire.xml")->Clone();
    orbitEffect_->SetMinEmissionRate(150.0f);
    orbitEffect_->SetMaxEmissionRate(150.0f);

    orbitPivot_ = scene_->CreateChild("OrbitPivot");
    orbitPivot_->SetPosition(Vector3(0.0f, 2.0f, 2.0f));

    Node* emitterNode = orbitPivot_->CreateChild("OrbitEmitter");
    emitterNode->SetPosition(Vector3(3.0f, 0.0f, 0.0f));
    emitterNode->SetScale(0.3f);
    auto* sphere = emitterNode->CreateComponent<StaticModel>();
    sphere->SetModel(cache->GetResource<Model>("Models/Sphere.mdl"));
    sphere->SetMaterial(cache->GetResource<Material>("Materials/Stone.xml"));
    orbitEmitter_ = emitterNode->CreateComponent<ParticleEmitter>();
    orbitEmitter_->SetEffect(orbitEffect_);
}

void ParticleEffects::CreateUI()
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
        "Use WASD keys to move, RMB to rotate view\n"
        "LMB to spawn a one-shot burst that removes itself when finished\n"
        "T to toggle the orbiting fire between world and local space\n"
        "E to change the code-built emitter shape, G to toggle its gravity\n"
        "Up / Down to change its emission rate\n"
        "P to stop or restart emission everywhere"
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

void ParticleEffects::SetupViewport()
{
    auto* renderer = GetSubsystem<Renderer>();
    SharedPtr<Viewport> viewport(new Viewport(context_, scene_, cameraNode_->GetComponent<Camera>()));
    renderer->SetViewport(0, viewport);
}

void ParticleEffects::SubscribeToEvents()
{
    SubscribeToEvent(E_UPDATE, URHO3D_HANDLER(ParticleEffects, HandleUpdate));
}

void ParticleEffects::MoveCamera(float timeStep)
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

    if (ui->GetCursor()->IsVisible() && input->GetMouseButtonPress(MOUSEB_LEFT))
    {
        SpawnBurst();
    }

    if (input->GetKeyPress(KEY_T))
    {
        orbitEffect_->SetRelative(!orbitEffect_->IsRelative());
        orbitEmitter_->RemoveAllParticles();
    }
    if (input->GetKeyPress(KEY_E))
    {
        emitterTypeIndex_ = (emitterTypeIndex_ + 1) % NUM_EMITTER_TYPES;
        fountainEffect_->SetEmitterType(EMITTER_TYPES[emitterTypeIndex_]);
    }
    if (input->GetKeyPress(KEY_G))
    {
        gravityEnabled_ = !gravityEnabled_;
        fountainEffect_->SetConstantForce(gravityEnabled_ ? Vector3(0.0f, -9.81f, 0.0f) : Vector3::ZERO);
    }
    if (input->GetKeyPress(KEY_UP))
    {
        float rate = Min(fountainEffect_->GetMinEmissionRate() * 1.5f, 3000.0f);
        fountainEffect_->SetMinEmissionRate(rate);
        fountainEffect_->SetMaxEmissionRate(rate);
    }
    if (input->GetKeyPress(KEY_DOWN))
    {
        float rate = Max(fountainEffect_->GetMinEmissionRate() / 1.5f, 10.0f);
        fountainEffect_->SetMinEmissionRate(rate);
        fountainEffect_->SetMaxEmissionRate(rate);
    }
    if (input->GetKeyPress(KEY_P))
    {
        ToggleEmitting();
    }
}

void ParticleEffects::SpawnBurst()
{
    Vector3 hitPos;
    if (!Raycast(250.0f, hitPos))
    {
        return;
    }

    Node* burstNode = scene_->CreateChild("Burst");
    burstNode->SetPosition(hitPos + Vector3(0.0f, 0.5f, 0.0f));
    auto* emitter = burstNode->CreateComponent<ParticleEmitter>();
    emitter->SetEffect(burstEffect_);
    emitter->SetAutoRemoveMode(REMOVE_NODE);
    SubscribeToEvent(burstNode, E_PARTICLEEFFECTFINISHED, URHO3D_HANDLER(ParticleEffects, HandleBurstFinished));
    ++burstsSpawned_;
}

bool ParticleEffects::Raycast(float maxDistance, Vector3& hitPos)
{
    auto* ui = GetSubsystem<UI>();
    IntVector2 pos = ui->GetCursorPosition();
    if (!ui->GetCursor()->IsVisible() || ui->GetElementAt(pos, true))
    {
        return false;
    }

    auto* graphics = GetSubsystem<Graphics>();
    auto* camera = cameraNode_->GetComponent<Camera>();
    Ray cameraRay = camera->GetScreenRay((float)pos.x_ / graphics->GetWidth(), (float)pos.y_ / graphics->GetHeight());

    PODVector<RayQueryResult> results;
    RayOctreeQuery query(results, cameraRay, RAY_TRIANGLE, maxDistance, DRAWABLE_GEOMETRY);
    scene_->GetComponent<Octree>()->RaycastSingle(query);
    if (results.Empty())
    {
        return false;
    }

    hitPos = results[0].position_;
    return true;
}

void ParticleEffects::ToggleEmitting()
{
    emitting_ = !emitting_;
    for (WeakPtr<ParticleEmitter>& emitter : galleryEmitters_)
    {
        emitter->SetEmitting(emitting_);
    }
    orbitEmitter_->SetEmitting(emitting_);
}

void ParticleEffects::UpdateStatus()
{
    float rate = fountainEffect_->GetMinEmissionRate();
    float averageLifetime = (fountainEffect_->GetMinTimeToLive() + fountainEffect_->GetMaxTimeToLive()) * 0.5f;
    float needed = rate * averageLifetime;
    String budget = needed > FOUNTAIN_PARTICLES ? " (budget exhausted, emission is capped)" : "";

    statusText_->SetText(
        "Orbiting fire simulates in " + String(orbitEffect_->IsRelative() ? "local space" : "world space") + "\n"
        "Code-built emitter: shape " + String(EMITTER_TYPE_NAMES[emitterTypeIndex_]) +
        ", gravity " + String(gravityEnabled_ ? "on" : "off") + "\n"
        "Emission rate " + String((int)rate) + "/s x lifetime " + String(averageLifetime) + "s needs " + String((int)needed) +
        " of " + String(FOUNTAIN_PARTICLES) + " particles" + budget + "\n"
        "Emitting: " + String(emitting_ ? "yes" : "no") + "\n"
        "Bursts spawned " + String(burstsSpawned_) + ", finished and removed " + String(burstsFinished_)
    );
}

void ParticleEffects::HandleUpdate(StringHash eventType, VariantMap& eventData)
{
    using namespace Update;

    float timeStep = eventData[P_TIMESTEP].GetFloat();
    MoveCamera(timeStep);
    orbitPivot_->Yaw(90.0f * timeStep);
    UpdateStatus();
}

void ParticleEffects::HandleBurstFinished(StringHash eventType, VariantMap& eventData)
{
    ++burstsFinished_;
}
