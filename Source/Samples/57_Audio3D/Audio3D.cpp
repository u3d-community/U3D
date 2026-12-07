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


#include <Urho3D/Audio/Audio.h>
#include <Urho3D/Audio/AudioDefs.h>
#include <Urho3D/Audio/Sound.h>
#include <Urho3D/Audio/SoundListener.h>
#include <Urho3D/Audio/SoundSource3D.h>
#include <Urho3D/Core/CoreEvents.h>
#include <Urho3D/Engine/Engine.h>
#include <Urho3D/Engine/EngineDefs.h>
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
#include <Urho3D/UI/UI.h>

#include "Audio3D.h"

#include <Urho3D/DebugNew.h>

static const float ROLLOFF_FACTORS[] = {0.5f, 1.0f, 2.0f, 4.0f};
static const unsigned NUM_ROLLOFF_FACTORS = 4;

static String Rounded(float value)
{
    return String(RoundToInt(value * 100.0f) / 100.0f);
}

URHO3D_DEFINE_APPLICATION_MAIN(Audio3D)

Audio3D::Audio3D(Context* context) :
    Sample(context),
    rolloff_(2.0f),
    musicPaused_(false),
    ambientMuted_(false),
    drawDebug_(true)
{
}

void Audio3D::Setup()
{
    Sample::Setup();
    engineParameters_[EP_SOUND] = true;
}

void Audio3D::Start()
{
    Sample::Start();
    CreateScene();
    CreateUI();
    SetupViewport();
    SubscribeToEvents();
    Sample::InitMouseMode(MM_RELATIVE);
}

void Audio3D::CreateScene()
{
    auto* cache = GetSubsystem<ResourceCache>();

    scene_ = new Scene(context_);
    scene_->CreateComponent<Octree>();
    scene_->CreateComponent<DebugRenderer>();

    Node* zoneNode = scene_->CreateChild("Zone");
    auto* zone = zoneNode->CreateComponent<Zone>();
    zone->SetBoundingBox(BoundingBox(-1000.0f, 1000.0f));
    zone->SetAmbientColor(Color(0.3f, 0.3f, 0.35f));
    zone->SetFogColor(Color(0.5f, 0.6f, 0.7f));
    zone->SetFogStart(80.0f);
    zone->SetFogEnd(160.0f);

    Node* lightNode = scene_->CreateChild("DirectionalLight");
    lightNode->SetDirection(Vector3(0.6f, -1.0f, 0.8f));
    auto* light = lightNode->CreateComponent<Light>();
    light->SetLightType(LIGHT_DIRECTIONAL);
    light->SetCastShadows(true);
    light->SetShadowBias(BiasParameters(0.00025f, 0.5f));
    light->SetShadowCascade(CascadeParameters(10.0f, 50.0f, 200.0f, 0.0f, 0.8f));

    Node* planeNode = scene_->CreateChild("Plane");
    planeNode->SetScale(Vector3(120.0f, 1.0f, 120.0f));
    auto* planeObject = planeNode->CreateComponent<StaticModel>();
    planeObject->SetModel(cache->GetResource<Model>("Models/Plane.mdl"));
    planeObject->SetMaterial(cache->GetResource<Material>("Materials/StoneTiled.xml"));

    CreateEmitter("Radio (music, streamed Ogg)", "Models/Box.mdl", Vector3(-10.0f, 0.5f, 10.0f), "Music/Ninja Gods.ogg",
        SOUND_MUSIC, 3.0f, 45.0f);

    SoundSource3D* speaker = CreateEmitter("Speaker (ambient, directional)", "Models/Cone.mdl", Vector3(10.0f, 1.0f, 10.0f),
        "Sounds/Powerup.wav", SOUND_AMBIENT, 2.0f, 45.0f);
    speaker->SetAngleAttenuation(40.0f, 120.0f);
    speakerNode_ = speaker->GetNode();
    speakerNode_->GetChild("Model")->SetRotation(Quaternion(90.0f, 0.0f, 0.0f));

    orbitPivot_ = scene_->CreateChild("OrbitPivot");
    SoundSource3D* orbiter = CreateEmitter("Orbiter (effect)", "Models/Sphere.mdl", Vector3::ZERO, "Sounds/NutThrow.wav",
        SOUND_EFFECT, 1.0f, 30.0f);
    orbiter->GetNode()->SetParent(orbitPivot_);
    orbiter->GetNode()->SetPosition(Vector3(6.0f, 1.0f, 0.0f));

    cameraNode_ = scene_->CreateChild("Camera");
    auto* camera = cameraNode_->CreateComponent<Camera>();
    camera->SetFarClip(160.0f);
    cameraNode_->SetPosition(Vector3(0.0f, 10.0f, -18.0f));
    pitch_ = 30.0f;
    cameraNode_->SetRotation(Quaternion(pitch_, yaw_, 0.0f));

    auto* listener = cameraNode_->CreateComponent<SoundListener>();
    GetSubsystem<Audio>()->SetListener(listener);

    SetRolloff(rolloff_);
}

SoundSource3D* Audio3D::CreateEmitter(const String& name, const String& modelName, const Vector3& position,
    const String& soundName, const String& soundType, float nearDistance, float farDistance)
{
    auto* cache = GetSubsystem<ResourceCache>();

    Node* node = scene_->CreateChild(name);
    node->SetPosition(position);
    auto* model = node->CreateChild("Model")->CreateComponent<StaticModel>();
    model->SetModel(cache->GetResource<Model>(modelName));
    model->SetMaterial(cache->GetResource<Material>("Materials/StoneEnvMapSmall.xml"));
    model->SetCastShadows(true);

    auto* sound = cache->GetResource<Sound>(soundName);
    sound->SetLooped(true);

    auto* source = node->CreateComponent<SoundSource3D>();
    source->SetSoundType(soundType);
    source->SetNearDistance(nearDistance);
    source->SetFarDistance(farDistance);
    source->Play(sound);
    sources_.Push(WeakPtr<SoundSource3D>(source));
    return source;
}

void Audio3D::CreateUI()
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
        "Use WASD keys to move the listener, RMB to rotate view\n"
        "LMB to play a one-shot explosion where you click\n"
        "R to cycle the rolloff factor, Up / Down for master gain\n"
        "M to pause or resume the Music sound type, N to mute the Ambient sound type\n"
        "Space to toggle the attenuation debug geometry"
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

void Audio3D::SetupViewport()
{
    auto* renderer = GetSubsystem<Renderer>();
    SharedPtr<Viewport> viewport(new Viewport(context_, scene_, cameraNode_->GetComponent<Camera>()));
    renderer->SetViewport(0, viewport);
}

void Audio3D::SubscribeToEvents()
{
    SubscribeToEvent(E_UPDATE, URHO3D_HANDLER(Audio3D, HandleUpdate));
    SubscribeToEvent(E_POSTRENDERUPDATE, URHO3D_HANDLER(Audio3D, HandlePostRenderUpdate));
}

void Audio3D::MoveCamera(float timeStep)
{
    auto* ui = GetSubsystem<UI>();
    auto* input = GetSubsystem<Input>();
    auto* audio = GetSubsystem<Audio>();
    ui->GetCursor()->SetVisible(!input->GetMouseButtonDown(MOUSEB_RIGHT));

    if (ui->GetFocusElement())
    {
        return;
    }

    const float MOVE_SPEED = 10.0f;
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
        SpawnExplosion();
    }
    if (input->GetKeyPress(KEY_R))
    {
        unsigned index = 0;
        while (index < NUM_ROLLOFF_FACTORS && ROLLOFF_FACTORS[index] != rolloff_)
        {
            ++index;
        }
        SetRolloff(ROLLOFF_FACTORS[(index + 1) % NUM_ROLLOFF_FACTORS]);
    }
    if (input->GetKeyPress(KEY_UP))
    {
        audio->SetMasterGain(SOUND_MASTER, Min(audio->GetMasterGain(SOUND_MASTER) + 0.1f, 1.0f));
    }
    if (input->GetKeyPress(KEY_DOWN))
    {
        audio->SetMasterGain(SOUND_MASTER, Max(audio->GetMasterGain(SOUND_MASTER) - 0.1f, 0.0f));
    }
    if (input->GetKeyPress(KEY_M))
    {
        musicPaused_ = !musicPaused_;
        if (musicPaused_)
        {
            audio->PauseSoundType(SOUND_MUSIC);
        }
        else
        {
            audio->ResumeSoundType(SOUND_MUSIC);
        }
    }
    if (input->GetKeyPress(KEY_N))
    {
        ambientMuted_ = !ambientMuted_;
        audio->SetMasterGain(SOUND_AMBIENT, ambientMuted_ ? 0.0f : 1.0f);
    }
    if (input->GetKeyPress(KEY_SPACE))
    {
        drawDebug_ = !drawDebug_;
    }
}

void Audio3D::SpawnExplosion()
{
    Vector3 hitPos;
    if (!Raycast(250.0f, hitPos))
    {
        return;
    }

    auto* cache = GetSubsystem<ResourceCache>();
    Node* node = scene_->CreateChild("Explosion");
    node->SetPosition(hitPos + Vector3(0.0f, 0.25f, 0.0f));
    node->SetScale(0.5f);
    auto* model = node->CreateComponent<StaticModel>();
    model->SetModel(cache->GetResource<Model>("Models/Sphere.mdl"));
    model->SetMaterial(cache->GetResource<Material>("Materials/Stone.xml"));

    auto* source = node->CreateComponent<SoundSource3D>();
    source->SetSoundType(SOUND_EFFECT);
    source->SetDistanceAttenuation(2.0f, 60.0f, rolloff_);
    source->SetAutoRemoveMode(REMOVE_NODE);
    source->Play(cache->GetResource<Sound>("Sounds/BigExplosion.wav"));
}

bool Audio3D::Raycast(float maxDistance, Vector3& hitPos)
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

void Audio3D::SetRolloff(float rolloff)
{
    rolloff_ = rolloff;
    for (WeakPtr<SoundSource3D>& source : sources_)
    {
        source->SetRolloffFactor(rolloff_);
    }
}

void Audio3D::UpdateStatus()
{
    auto* audio = GetSubsystem<Audio>();

    String text;
    if (!audio->IsInitialized())
    {
        text += "Audio device not available, attenuation is not computed\n";
    }
    text += "Rolloff factor " + String(rolloff_) + ", master gain " + String(audio->GetMasterGain(SOUND_MASTER)) +
        ", music " + String(musicPaused_ ? "paused" : "playing") + ", ambient " + String(ambientMuted_ ? "muted" : "audible") + "\n\n";

    Vector3 listenerPosition = cameraNode_->GetWorldPosition();
    for (WeakPtr<SoundSource3D>& source : sources_)
    {
        float distance = (source->GetNode()->GetWorldPosition() - listenerPosition).Length();
        float panning = source->GetPanning();
        String bar = "[";
        int marker = RoundToInt((panning + 1.0f) * 5.0f);
        for (int i = 0; i <= 10; ++i)
        {
            bar += i == marker ? "|" : "-";
        }
        bar += "]";

        text += source->GetNode()->GetName() + "\n";
        text += "    distance " + String(RoundToInt(distance)) + "  attenuation " + Rounded(source->GetAttenuation()) +
            "  L " + bar + " R\n";
    }

    statusText_->SetText(text);
}

void Audio3D::HandleUpdate(StringHash eventType, VariantMap& eventData)
{
    using namespace Update;

    float timeStep = eventData[P_TIMESTEP].GetFloat();
    MoveCamera(timeStep);
    orbitPivot_->Yaw(45.0f * timeStep);
    speakerNode_->Rotate(Quaternion(30.0f * timeStep, Vector3::UP), TS_WORLD);
    UpdateStatus();
}

void Audio3D::HandlePostRenderUpdate(StringHash eventType, VariantMap& eventData)
{
    if (!drawDebug_)
    {
        return;
    }

    auto* debug = scene_->GetComponent<DebugRenderer>();
    for (WeakPtr<SoundSource3D>& source : sources_)
    {
        source->DrawDebugGeometry(debug, true);
    }
}
