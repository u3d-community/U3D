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


#include <Urho3D/Audio/Sound.h>
#include <Urho3D/Audio/SoundSource.h>
#include <Urho3D/Core/CoreEvents.h>
#include <Urho3D/Engine/Engine.h>
#include <Urho3D/Engine/EngineDefs.h>
#include <Urho3D/Graphics/AnimatedModel.h>
#include <Urho3D/Graphics/Animation.h>
#include <Urho3D/Graphics/AnimationController.h>
#include <Urho3D/Graphics/Camera.h>
#include <Urho3D/Graphics/DebugRenderer.h>
#include <Urho3D/Graphics/DrawableEvents.h>
#include <Urho3D/Graphics/Light.h>
#include <Urho3D/Graphics/Material.h>
#include <Urho3D/Graphics/Model.h>
#include <Urho3D/Graphics/Octree.h>
#include <Urho3D/Graphics/Renderer.h>
#include <Urho3D/Graphics/StaticModel.h>
#include <Urho3D/Graphics/Zone.h>
#include <Urho3D/IO/FileSystem.h>
#include <Urho3D/Input/Input.h>
#include <Urho3D/Resource/ResourceCache.h>
#include <Urho3D/Scene/Scene.h>
#include <Urho3D/Scene/SceneEvents.h>
#include <Urho3D/UI/Font.h>
#include <Urho3D/UI/Text.h>
#include <Urho3D/UI/UI.h>

#include "AnimationBlending.h"

#include <Urho3D/DebugNew.h>

static const char* IDLE_ANIMATION = "Models/Mutant/Mutant_Idle0.ani";
static const char* WALK_ANIMATION = "Models/Mutant/Mutant_Walk.ani";
static const char* RUN_ANIMATION = "Models/Mutant/Mutant_Run.ani";
static const char* PUNCH_ANIMATION = "Models/Mutant/Mutant_Punch.ani";
static const char* WAVE_ANIMATION = "Models/Mutant/Layer/Mutant_Wave_LY.ani";
static const char* THROW_ANIMATION = "Models/Mutant/Layer/Mutant_Throw_LY.ani";
static const char* BLOCK_ANIMATION = "Models/Mutant/Layer/Mutant_Block_LY.ani";
static const char* HITHEAD_ANIMATION = "Models/Mutant/Layer/Mutant_HitHead_LY.ani";
static const char* ROOTMOTION_ANIMATION = "Models/Mutant/RootMotion/Mutant_JumpAttack_RM.ani";

static const unsigned char IDLE_LAYER = 0;
static const unsigned char WALK_LAYER = 1;
static const unsigned char RUN_LAYER = 2;
static const unsigned char OVERLAY_LAYER = 3;
static const unsigned char ROOTMOTION_LAYER = 4;

static const float WALK_MOVE_SPEED = 1.2f;
static const float RUN_MOVE_SPEED = 2.1f;
static const float CIRCLE_RADIUS = 5.0f;
static const float FOOTPRINT_LIFETIME = 1.5f;

static String Rounded(float value)
{
    return String(RoundToInt(value * 100.0f) / 100.0f);
}

URHO3D_DEFINE_APPLICATION_MAIN(AnimationBlending)

AnimationBlending::AnimationBlending(Context* context) :
    Sample(context),
    hipsBindPosition_(Vector3::ZERO),
    speed_(0.0f),
    targetSpeed_(0.0f),
    rootMotionState_(RM_NONE),
    rootMotionOffset_(Vector3::ZERO),
    overlayBlendMode_(ABM_LERP),
    footstepCount_(0),
    drawDebug_(false)
{
}

void AnimationBlending::Setup()
{
    Sample::Setup();
    engineParameters_[EP_SOUND] = true;
}

void AnimationBlending::Start()
{
    Sample::Start();
    CreateScene();
    CreateInstructions();
    SetupViewport();
    SubscribeToEvents();
    Sample::InitMouseMode(MM_RELATIVE);
}

void AnimationBlending::CreateScene()
{
    auto* cache = GetSubsystem<ResourceCache>();

    scene_ = new Scene(context_);
    scene_->CreateComponent<Octree>();
    scene_->CreateComponent<DebugRenderer>();

    Node* zoneNode = scene_->CreateChild("Zone");
    auto* zone = zoneNode->CreateComponent<Zone>();
    zone->SetBoundingBox(BoundingBox(-1000.0f, 1000.0f));
    zone->SetAmbientColor(Color(0.35f, 0.35f, 0.4f));
    zone->SetFogColor(Color(0.4f, 0.5f, 0.6f));
    zone->SetFogStart(60.0f);
    zone->SetFogEnd(150.0f);

    Node* lightNode = scene_->CreateChild("DirectionalLight");
    lightNode->SetDirection(Vector3(0.6f, -1.0f, 0.8f));
    auto* light = lightNode->CreateComponent<Light>();
    light->SetLightType(LIGHT_DIRECTIONAL);
    light->SetCastShadows(true);
    light->SetShadowBias(BiasParameters(0.00025f, 0.5f));
    light->SetShadowCascade(CascadeParameters(10.0f, 50.0f, 200.0f, 0.0f, 0.8f));

    Node* planeNode = scene_->CreateChild("Plane");
    planeNode->SetScale(Vector3(60.0f, 1.0f, 60.0f));
    auto* planeObject = planeNode->CreateComponent<StaticModel>();
    planeObject->SetModel(cache->GetResource<Model>("Models/Plane.mdl"));
    planeObject->SetMaterial(cache->GetResource<Material>("Materials/StoneTiled.xml"));

    mutantNode_ = scene_->CreateChild("Mutant");
    mutantNode_->SetPosition(Vector3(-CIRCLE_RADIUS, 0.0f, 0.0f));
    modelNode_ = mutantNode_->CreateChild("Model");
    modelNode_->SetRotation(Quaternion(180.0f, Vector3::UP));
    auto* modelObject = modelNode_->CreateComponent<AnimatedModel>();
    modelObject->SetModel(cache->GetResource<Model>("Models/Mutant/Mutant.mdl"));
    modelObject->SetMaterial(cache->GetResource<Material>("Models/Mutant/Materials/mutant_M.xml"));
    modelObject->SetCastShadows(true);
    controller_ = modelNode_->CreateComponent<AnimationController>();

    Bone* hipsBone = modelObject->GetSkeleton().GetBone("Mutant:Hips");
    hipsNode_ = hipsBone->node_;
    hipsBindPosition_ = hipsBone->initialPosition_;

    SetupLocomotion();

    cameraNode_ = scene_->CreateChild("Camera");
    auto* camera = cameraNode_->CreateComponent<Camera>();
    camera->SetFarClip(150.0f);
    cameraNode_->SetPosition(Vector3(0.0f, 4.0f, -10.0f));
    pitch_ = 20.0f;
    cameraNode_->SetRotation(Quaternion(pitch_, yaw_, 0.0f));
}

void AnimationBlending::SetupLocomotion()
{
    controller_->Play(IDLE_ANIMATION, IDLE_LAYER, true);
    controller_->Play(WALK_ANIMATION, WALK_LAYER, true);
    controller_->Play(RUN_ANIMATION, RUN_LAYER, true);

    controller_->SetRemoveOnCompletion(WALK_ANIMATION, false);
    controller_->SetRemoveOnCompletion(RUN_ANIMATION, false);
    controller_->SetWeight(WALK_ANIMATION, 0.0f);
    controller_->SetWeight(RUN_ANIMATION, 0.0f);

    AddFootstepTriggers(WALK_ANIMATION, 0.225f, 0.7f);
    AddFootstepTriggers(RUN_ANIMATION, 0.35f, 0.825f);
}

void AnimationBlending::AddFootstepTriggers(const String& animationName, float leftTime, float rightTime)
{
    auto* animation = GetSubsystem<ResourceCache>()->GetResource<Animation>(animationName);
    if (animation->GetNumTriggers() == 0)
    {
        animation->AddTrigger(leftTime, true, String("Mutant:LeftFoot"));
        animation->AddTrigger(rightTime, true, String("Mutant:RightFoot"));
    }
}

void AnimationBlending::CreateInstructions()
{
    auto* cache = GetSubsystem<ResourceCache>();
    auto* ui = GetSubsystem<UI>();
    auto* font = cache->GetResource<Font>("Fonts/Anonymous Pro.ttf");

    auto* instructionText = ui->GetRoot()->CreateChild<Text>();
    instructionText->SetText(
        "Use WASD keys and mouse to move the camera\n"
        "Up / Down to change locomotion speed (idle - walk - run blend)\n"
        "Z wave, X throw, C block, V hit head (upper body layer)\n"
        "F punch masked to the upper body with a start bone\n"
        "M to toggle the layer blend mode (lerp / additive)\n"
        "R to play a root motion jump attack\n"
        "Space to toggle skeleton debug geometry"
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

void AnimationBlending::SetupViewport()
{
    auto* renderer = GetSubsystem<Renderer>();
    SharedPtr<Viewport> viewport(new Viewport(context_, scene_, cameraNode_->GetComponent<Camera>()));
    renderer->SetViewport(0, viewport);
}

void AnimationBlending::SubscribeToEvents()
{
    SubscribeToEvent(E_UPDATE, URHO3D_HANDLER(AnimationBlending, HandleUpdate));
    SubscribeToEvent(scene_, E_SCENEDRAWABLEUPDATEFINISHED, URHO3D_HANDLER(AnimationBlending, HandleSceneDrawableUpdateFinished));
    SubscribeToEvent(modelNode_, E_ANIMATIONTRIGGER, URHO3D_HANDLER(AnimationBlending, HandleAnimationTrigger));
    SubscribeToEvent(modelNode_, E_ANIMATIONFINISHED, URHO3D_HANDLER(AnimationBlending, HandleAnimationFinished));
    SubscribeToEvent(E_POSTRENDERUPDATE, URHO3D_HANDLER(AnimationBlending, HandlePostRenderUpdate));
}

void AnimationBlending::MoveCamera(float timeStep)
{
    if (GetSubsystem<UI>()->GetFocusElement())
    {
        return;
    }

    auto* input = GetSubsystem<Input>();
    const float MOVE_SPEED = 20.0f;
    const float MOUSE_SENSITIVITY = 0.1f;

    IntVector2 mouseMove = input->GetMouseMove();
    yaw_ += MOUSE_SENSITIVITY * mouseMove.x_;
    pitch_ += MOUSE_SENSITIVITY * mouseMove.y_;
    pitch_ = Clamp(pitch_, -90.0f, 90.0f);
    cameraNode_->SetRotation(Quaternion(pitch_, yaw_, 0.0f));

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

    if (input->GetKeyDown(KEY_UP))
    {
        targetSpeed_ = Min(targetSpeed_ + timeStep * 0.5f, 1.0f);
    }
    if (input->GetKeyDown(KEY_DOWN))
    {
        targetSpeed_ = Max(targetSpeed_ - timeStep * 0.5f, 0.0f);
    }

    if (input->GetKeyPress(KEY_Z))
    {
        PlayOverlay(WAVE_ANIMATION, String::EMPTY);
    }
    if (input->GetKeyPress(KEY_X))
    {
        PlayOverlay(THROW_ANIMATION, String::EMPTY);
    }
    if (input->GetKeyPress(KEY_C))
    {
        PlayOverlay(BLOCK_ANIMATION, String::EMPTY);
    }
    if (input->GetKeyPress(KEY_V))
    {
        PlayOverlay(HITHEAD_ANIMATION, String::EMPTY);
    }
    if (input->GetKeyPress(KEY_F))
    {
        PlayOverlay(PUNCH_ANIMATION, "Mutant:Spine");
    }
    if (input->GetKeyPress(KEY_M))
    {
        overlayBlendMode_ = overlayBlendMode_ == ABM_LERP ? ABM_ADDITIVE : ABM_LERP;
    }
    if (input->GetKeyPress(KEY_R))
    {
        StartRootMotion();
    }
    if (input->GetKeyPress(KEY_SPACE))
    {
        drawDebug_ = !drawDebug_;
    }
}

void AnimationBlending::UpdateLocomotion(float timeStep)
{
    speed_ += (targetSpeed_ - speed_) * Min(timeStep * 4.0f, 1.0f);

    float walkWeight = Clamp(speed_ * 2.0f, 0.0f, 1.0f);
    float runWeight = Clamp(speed_ * 2.0f - 1.0f, 0.0f, 1.0f);
    controller_->SetWeight(WALK_ANIMATION, walkWeight);
    controller_->SetWeight(RUN_ANIMATION, runWeight);

    float walkLength = controller_->GetLength(WALK_ANIMATION);
    float runLength = controller_->GetLength(RUN_ANIMATION);
    float cyclesPerSecond = Lerp(1.0f / walkLength, 1.0f / runLength, runWeight);
    controller_->SetSpeed(WALK_ANIMATION, cyclesPerSecond * walkLength);
    controller_->SetSpeed(RUN_ANIMATION, cyclesPerSecond * runLength);

    if (rootMotionState_ != RM_NONE)
    {
        return;
    }

    float moveSpeed = Lerp(WALK_MOVE_SPEED * walkWeight, RUN_MOVE_SPEED, runWeight);
    mutantNode_->Translate(Vector3::FORWARD * moveSpeed * timeStep);
    mutantNode_->Yaw(moveSpeed / CIRCLE_RADIUS * M_RADTODEG * timeStep);
}

void AnimationBlending::PlayOverlay(const String& animationName, const String& startBoneName)
{
    if (rootMotionState_ != RM_NONE)
    {
        return;
    }

    controller_->PlayExclusive(animationName, OVERLAY_LAYER, false, 0.2f);
    controller_->SetTime(animationName, 0.0f);
    controller_->SetStartBone(animationName, startBoneName);
    controller_->SetBlendMode(animationName, overlayBlendMode_);
    controller_->SetAutoFade(animationName, 0.3f);
    overlayName_ = animationName;
}

void AnimationBlending::StartRootMotion()
{
    if (rootMotionState_ != RM_NONE)
    {
        return;
    }

    controller_->StopLayer(OVERLAY_LAYER, 0.2f);
    controller_->Play(ROOTMOTION_ANIMATION, ROOTMOTION_LAYER, false, 0.2f);
    controller_->SetTime(ROOTMOTION_ANIMATION, 0.0f);

    Vector3 hipsPosition = hipsNode_->GetPosition();
    rootMotionOffset_ = Vector3(hipsPosition.x_ - hipsBindPosition_.x_, 0.0f, hipsPosition.z_ - hipsBindPosition_.z_);
    rootMotionState_ = RM_ACTIVE;
}

void AnimationBlending::ApplyRootMotion()
{
    if (rootMotionState_ == RM_NONE)
    {
        return;
    }

    Vector3 hipsPosition = hipsNode_->GetPosition();

    if (rootMotionState_ == RM_ACTIVE)
    {
        Vector3 offset(hipsPosition.x_ - hipsBindPosition_.x_, 0.0f, hipsPosition.z_ - hipsBindPosition_.z_);
        mutantNode_->Translate(modelNode_->GetRotation() * (offset - rootMotionOffset_));
        rootMotionOffset_ = offset;
        hipsNode_->SetPosition(hipsPosition - offset);
        return;
    }

    if (!controller_->IsPlaying(ROOTMOTION_ANIMATION))
    {
        rootMotionState_ = RM_NONE;
        return;
    }

    float weight = controller_->GetWeight(ROOTMOTION_ANIMATION);
    hipsNode_->SetPosition(hipsPosition - rootMotionOffset_ * weight);
}

void AnimationBlending::UpdateStatus()
{
    float walkWeight = controller_->GetWeight(WALK_ANIMATION);
    float runWeight = controller_->GetWeight(RUN_ANIMATION);
    float runShare = runWeight;
    float walkShare = walkWeight * (1.0f - runWeight);
    float idleShare = 1.0f - runShare - walkShare;

    String overlay = "none";
    if (controller_->IsPlaying(overlayName_))
    {
        overlay = GetFileName(overlayName_) + " weight " + Rounded(controller_->GetWeight(overlayName_));
    }

    String rootMotion = "idle";
    if (rootMotionState_ == RM_ACTIVE)
    {
        rootMotion = "extracting, offset " + Rounded(rootMotionOffset_.x_) + " " + Rounded(rootMotionOffset_.z_);
    }
    else if (rootMotionState_ == RM_FADING)
    {
        rootMotion = "fading out";
    }

    statusText_->SetText(
        "Speed " + Rounded(speed_) + "\n"
        "Pose share: idle " + Rounded(idleShare) + "  walk " + Rounded(walkShare) + "  run " + Rounded(runShare) + "\n"
        "Layer weights: walk " + Rounded(walkWeight) + "  run " + Rounded(runWeight) + "\n"
        "Walk phase " + Rounded(controller_->GetTime(WALK_ANIMATION) / controller_->GetLength(WALK_ANIMATION)) +
        "  run phase " + Rounded(controller_->GetTime(RUN_ANIMATION) / controller_->GetLength(RUN_ANIMATION)) + "\n"
        "Overlay: " + overlay + "\n"
        "Overlay blend mode: " + String(overlayBlendMode_ == ABM_LERP ? "lerp" : "additive") + "\n"
        "Root motion: " + rootMotion + "\n"
        "Footsteps: " + String(footstepCount_)
    );
}

void AnimationBlending::HandleUpdate(StringHash eventType, VariantMap& eventData)
{
    using namespace Update;

    float timeStep = eventData[P_TIMESTEP].GetFloat();

    MoveCamera(timeStep);
    UpdateLocomotion(timeStep);

    for (unsigned i = 0; i < footprints_.Size();)
    {
        footprints_[i].age_ += timeStep;
        if (footprints_[i].age_ > FOOTPRINT_LIFETIME)
        {
            footprints_.Erase(i);
        }
        else
        {
            ++i;
        }
    }

    UpdateStatus();
}

void AnimationBlending::HandleSceneDrawableUpdateFinished(StringHash eventType, VariantMap& eventData)
{
    ApplyRootMotion();
}

void AnimationBlending::HandleAnimationTrigger(StringHash eventType, VariantMap& eventData)
{
    using namespace AnimationTrigger;

    if (rootMotionState_ != RM_NONE)
    {
        return;
    }

    auto* animation = static_cast<Animation*>(eventData[P_ANIMATION].GetPtr());
    float runWeight = controller_->GetWeight(RUN_ANIMATION);
    float share = runWeight;
    if (animation->GetName() == WALK_ANIMATION)
    {
        share = controller_->GetWeight(WALK_ANIMATION) * (1.0f - runWeight);
    }
    if (share < 0.5f)
    {
        return;
    }

    Node* footNode = mutantNode_->GetChild(eventData[P_DATA].GetString(), true);
    if (!footNode)
    {
        return;
    }

    Vector3 position = footNode->GetWorldPosition();
    position.y_ = 0.02f;
    footprints_.Push(Footprint{position, 0.0f});
    ++footstepCount_;

    auto* sound = GetSubsystem<ResourceCache>()->GetResource<Sound>("Sounds/PlayerLand.wav");
    auto* source = mutantNode_->CreateComponent<SoundSource>();
    source->SetAutoRemoveMode(REMOVE_COMPONENT);
    source->SetGain(0.25f);
    source->Play(sound);
}

void AnimationBlending::HandleAnimationFinished(StringHash eventType, VariantMap& eventData)
{
    using namespace AnimationFinished;

    auto* animation = static_cast<Animation*>(eventData[P_ANIMATION].GetPtr());
    if (animation->GetName() == ROOTMOTION_ANIMATION && rootMotionState_ == RM_ACTIVE)
    {
        controller_->Stop(ROOTMOTION_ANIMATION, 0.4f);
        rootMotionState_ = RM_FADING;
    }
}

void AnimationBlending::HandlePostRenderUpdate(StringHash eventType, VariantMap& eventData)
{
    auto* debug = scene_->GetComponent<DebugRenderer>();
    for (const Footprint& footprint : footprints_)
    {
        float fade = 1.0f - footprint.age_ / FOOTPRINT_LIFETIME;
        debug->AddCircle(footprint.position_, Vector3::UP, 0.15f + 0.2f * (1.0f - fade), Color(1.0f, 0.8f, 0.2f, fade), 16, false);
    }

    if (drawDebug_)
    {
        modelNode_->GetComponent<AnimatedModel>()->DrawDebugGeometry(debug, false);
    }
}
