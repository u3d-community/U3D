#include "Scripts/Utilities/Sample.as"

const String IDLE_ANIMATION = "Models/Mutant/Mutant_Idle0.ani";
const String WALK_ANIMATION = "Models/Mutant/Mutant_Walk.ani";
const String RUN_ANIMATION = "Models/Mutant/Mutant_Run.ani";
const String PUNCH_ANIMATION = "Models/Mutant/Mutant_Punch.ani";
const String WAVE_ANIMATION = "Models/Mutant/Layer/Mutant_Wave_LY.ani";
const String THROW_ANIMATION = "Models/Mutant/Layer/Mutant_Throw_LY.ani";
const String BLOCK_ANIMATION = "Models/Mutant/Layer/Mutant_Block_LY.ani";
const String HITHEAD_ANIMATION = "Models/Mutant/Layer/Mutant_HitHead_LY.ani";
const String ROOTMOTION_ANIMATION = "Models/Mutant/RootMotion/Mutant_JumpAttack_RM.ani";

const uint8 IDLE_LAYER = 0;
const uint8 WALK_LAYER = 1;
const uint8 RUN_LAYER = 2;
const uint8 OVERLAY_LAYER = 3;
const uint8 ROOTMOTION_LAYER = 4;

const float WALK_MOVE_SPEED = 1.2f;
const float RUN_MOVE_SPEED = 2.1f;
const float CIRCLE_RADIUS = 5.0f;
const float FOOTPRINT_LIFETIME = 1.5f;

enum RootMotionState
{
    RM_NONE,
    RM_ACTIVE,
    RM_FADING
}

class Footprint
{
    Vector3 position;
    float age;
}

Node@ mutantNode;
Node@ modelNode;
AnimationController@ controller;
Node@ hipsNode;
Text@ statusText;
Vector3 hipsBindPosition;
float speed = 0.0f;
float targetSpeed = 0.0f;
RootMotionState rootMotionState = RM_NONE;
Vector3 rootMotionOffset;
AnimationBlendMode overlayBlendMode = ABM_LERP;
String overlayName;
uint footstepCount = 0;
Array<Footprint@> footprints;

String Rounded(float value)
{
    return String(RoundToInt(value * 100.0f) / 100.0f);
}

void Start()
{
    SampleStart();
    CreateScene();
    CreateInstructions();
    SetupViewport();
    SampleInitMouseMode(MM_RELATIVE);
    SubscribeToEvents();
}

void CreateScene()
{
    scene_ = Scene();
    scene_.CreateComponent("Octree");
    scene_.CreateComponent("DebugRenderer");

    Node@ zoneNode = scene_.CreateChild("Zone");
    Zone@ zone = zoneNode.CreateComponent("Zone");
    zone.boundingBox = BoundingBox(-1000.0f, 1000.0f);
    zone.ambientColor = Color(0.35f, 0.35f, 0.4f);
    zone.fogColor = Color(0.4f, 0.5f, 0.6f);
    zone.fogStart = 60.0f;
    zone.fogEnd = 150.0f;

    Node@ lightNode = scene_.CreateChild("DirectionalLight");
    lightNode.direction = Vector3(0.6f, -1.0f, 0.8f);
    Light@ light = lightNode.CreateComponent("Light");
    light.lightType = LIGHT_DIRECTIONAL;
    light.castShadows = true;
    light.shadowBias = BiasParameters(0.00025f, 0.5f);
    light.shadowCascade = CascadeParameters(10.0f, 50.0f, 200.0f, 0.0f, 0.8f);

    Node@ planeNode = scene_.CreateChild("Plane");
    planeNode.scale = Vector3(60.0f, 1.0f, 60.0f);
    StaticModel@ planeObject = planeNode.CreateComponent("StaticModel");
    planeObject.model = cache.GetResource("Model", "Models/Plane.mdl");
    planeObject.material = cache.GetResource("Material", "Materials/StoneTiled.xml");

    mutantNode = scene_.CreateChild("Mutant");
    mutantNode.position = Vector3(-CIRCLE_RADIUS, 0.0f, 0.0f);
    modelNode = mutantNode.CreateChild("Model");
    modelNode.rotation = Quaternion(180.0f, Vector3::UP);
    AnimatedModel@ modelObject = modelNode.CreateComponent("AnimatedModel");
    modelObject.model = cache.GetResource("Model", "Models/Mutant/Mutant.mdl");
    modelObject.material = cache.GetResource("Material", "Models/Mutant/Materials/mutant_M.xml");
    modelObject.castShadows = true;
    controller = modelNode.CreateComponent("AnimationController");

    Bone@ hipsBone = modelObject.skeleton.GetBone("Mutant:Hips");
    hipsNode = hipsBone.node;
    hipsBindPosition = hipsBone.initialPosition;

    SetupLocomotion();

    cameraNode = scene_.CreateChild("Camera");
    Camera@ camera = cameraNode.CreateComponent("Camera");
    camera.farClip = 150.0f;
    cameraNode.position = Vector3(0.0f, 4.0f, -10.0f);
    pitch = 20.0f;
    cameraNode.rotation = Quaternion(pitch, yaw, 0.0f);
}

void SetupLocomotion()
{
    controller.Play(IDLE_ANIMATION, IDLE_LAYER, true);
    controller.Play(WALK_ANIMATION, WALK_LAYER, true);
    controller.Play(RUN_ANIMATION, RUN_LAYER, true);

    controller.SetRemoveOnCompletion(WALK_ANIMATION, false);
    controller.SetRemoveOnCompletion(RUN_ANIMATION, false);
    controller.SetWeight(WALK_ANIMATION, 0.0f);
    controller.SetWeight(RUN_ANIMATION, 0.0f);

    AddFootstepTriggers(WALK_ANIMATION, 0.225f, 0.7f);
    AddFootstepTriggers(RUN_ANIMATION, 0.35f, 0.825f);
}

void AddFootstepTriggers(const String&in animationName, float leftTime, float rightTime)
{
    Animation@ animation = cache.GetResource("Animation", animationName);
    if (animation.numTriggers == 0)
    {
        animation.AddTrigger(leftTime, true, Variant("Mutant:LeftFoot"));
        animation.AddTrigger(rightTime, true, Variant("Mutant:RightFoot"));
    }
}

void CreateInstructions()
{
    Font@ font = cache.GetResource("Font", "Fonts/Anonymous Pro.ttf");

    Text@ instructionText = ui.root.CreateChild("Text");
    instructionText.text =
        "Use WASD keys and mouse to move the camera\n" +
        "Up / Down to change locomotion speed (idle - walk - run blend)\n" +
        "Z wave, X throw, C block, V hit head (upper body layer)\n" +
        "F punch masked to the upper body with a start bone\n" +
        "M to toggle the layer blend mode (lerp / additive)\n" +
        "R to play a root motion jump attack\n" +
        "Space to toggle skeleton debug geometry";
    instructionText.SetFont(font, 13);
    instructionText.textAlignment = HA_CENTER;
    instructionText.horizontalAlignment = HA_CENTER;
    instructionText.verticalAlignment = VA_BOTTOM;
    instructionText.SetPosition(0, -20);

    statusText = ui.root.CreateChild("Text");
    statusText.SetFont(font, 13);
    statusText.SetPosition(10, 10);
}

void SetupViewport()
{
    Viewport@ viewport = Viewport(scene_, cameraNode.GetComponent("Camera"));
    renderer.viewports[0] = viewport;
}

void SubscribeToEvents()
{
    SubscribeToEvent("Update", "HandleUpdate");
    SubscribeToEvent(scene_, "SceneDrawableUpdateFinished", "HandleSceneDrawableUpdateFinished");
    SubscribeToEvent(modelNode, "AnimationTrigger", "HandleAnimationTrigger");
    SubscribeToEvent(modelNode, "AnimationFinished", "HandleAnimationFinished");
    SubscribeToEvent("PostRenderUpdate", "HandlePostRenderUpdate");
}

void MoveCamera(float timeStep)
{
    if (ui.focusElement !is null)
    {
        return;
    }

    const float MOVE_SPEED = 20.0f;
    const float MOUSE_SENSITIVITY = 0.1f;

    IntVector2 mouseMove = input.mouseMove;
    yaw += MOUSE_SENSITIVITY * mouseMove.x;
    pitch += MOUSE_SENSITIVITY * mouseMove.y;
    pitch = Clamp(pitch, -90.0f, 90.0f);
    cameraNode.rotation = Quaternion(pitch, yaw, 0.0f);

    if (input.keyDown[KEY_W])
    {
        cameraNode.Translate(Vector3::FORWARD * MOVE_SPEED * timeStep);
    }
    if (input.keyDown[KEY_S])
    {
        cameraNode.Translate(Vector3::BACK * MOVE_SPEED * timeStep);
    }
    if (input.keyDown[KEY_A])
    {
        cameraNode.Translate(Vector3::LEFT * MOVE_SPEED * timeStep);
    }
    if (input.keyDown[KEY_D])
    {
        cameraNode.Translate(Vector3::RIGHT * MOVE_SPEED * timeStep);
    }

    if (input.keyDown[KEY_UP])
    {
        targetSpeed = Min(targetSpeed + timeStep * 0.5f, 1.0f);
    }
    if (input.keyDown[KEY_DOWN])
    {
        targetSpeed = Max(targetSpeed - timeStep * 0.5f, 0.0f);
    }

    if (input.keyPress[KEY_Z])
    {
        PlayOverlay(WAVE_ANIMATION, "");
    }
    if (input.keyPress[KEY_X])
    {
        PlayOverlay(THROW_ANIMATION, "");
    }
    if (input.keyPress[KEY_C])
    {
        PlayOverlay(BLOCK_ANIMATION, "");
    }
    if (input.keyPress[KEY_V])
    {
        PlayOverlay(HITHEAD_ANIMATION, "");
    }
    if (input.keyPress[KEY_F])
    {
        PlayOverlay(PUNCH_ANIMATION, "Mutant:Spine");
    }
    if (input.keyPress[KEY_M])
    {
        overlayBlendMode = overlayBlendMode == ABM_LERP ? ABM_ADDITIVE : ABM_LERP;
    }
    if (input.keyPress[KEY_R])
    {
        StartRootMotion();
    }
    if (input.keyPress[KEY_SPACE])
    {
        drawDebug = !drawDebug;
    }
}

void UpdateLocomotion(float timeStep)
{
    speed += (targetSpeed - speed) * Min(timeStep * 4.0f, 1.0f);

    float walkWeight = Clamp(speed * 2.0f, 0.0f, 1.0f);
    float runWeight = Clamp(speed * 2.0f - 1.0f, 0.0f, 1.0f);
    controller.SetWeight(WALK_ANIMATION, walkWeight);
    controller.SetWeight(RUN_ANIMATION, runWeight);

    float walkLength = controller.GetLength(WALK_ANIMATION);
    float runLength = controller.GetLength(RUN_ANIMATION);
    float cyclesPerSecond = Lerp(1.0f / walkLength, 1.0f / runLength, runWeight);
    controller.SetSpeed(WALK_ANIMATION, cyclesPerSecond * walkLength);
    controller.SetSpeed(RUN_ANIMATION, cyclesPerSecond * runLength);

    if (rootMotionState != RM_NONE)
    {
        return;
    }

    float moveSpeed = Lerp(WALK_MOVE_SPEED * walkWeight, RUN_MOVE_SPEED, runWeight);
    mutantNode.Translate(Vector3::FORWARD * moveSpeed * timeStep);
    mutantNode.Yaw(moveSpeed / CIRCLE_RADIUS * M_RADTODEG * timeStep);
}

void PlayOverlay(const String&in animationName, const String&in startBoneName)
{
    if (rootMotionState != RM_NONE)
    {
        return;
    }

    controller.PlayExclusive(animationName, OVERLAY_LAYER, false, 0.2f);
    controller.SetTime(animationName, 0.0f);
    controller.SetStartBone(animationName, startBoneName);
    controller.SetBlendMode(animationName, overlayBlendMode);
    controller.SetAutoFade(animationName, 0.3f);
    overlayName = animationName;
}

void StartRootMotion()
{
    if (rootMotionState != RM_NONE)
    {
        return;
    }

    controller.StopLayer(OVERLAY_LAYER, 0.2f);
    controller.Play(ROOTMOTION_ANIMATION, ROOTMOTION_LAYER, false, 0.2f);
    controller.SetTime(ROOTMOTION_ANIMATION, 0.0f);

    Vector3 hipsPosition = hipsNode.position;
    rootMotionOffset = Vector3(hipsPosition.x - hipsBindPosition.x, 0.0f, hipsPosition.z - hipsBindPosition.z);
    rootMotionState = RM_ACTIVE;
}

void ApplyRootMotion()
{
    if (rootMotionState == RM_NONE)
    {
        return;
    }

    Vector3 hipsPosition = hipsNode.position;

    if (rootMotionState == RM_ACTIVE)
    {
        Vector3 offset(hipsPosition.x - hipsBindPosition.x, 0.0f, hipsPosition.z - hipsBindPosition.z);
        mutantNode.Translate(modelNode.rotation * (offset - rootMotionOffset));
        rootMotionOffset = offset;
        hipsNode.position = hipsPosition - offset;
        return;
    }

    if (!controller.IsPlaying(ROOTMOTION_ANIMATION))
    {
        rootMotionState = RM_NONE;
        return;
    }

    float weight = controller.GetWeight(ROOTMOTION_ANIMATION);
    hipsNode.position = hipsPosition - rootMotionOffset * weight;
}

void UpdateStatus()
{
    float walkWeight = controller.GetWeight(WALK_ANIMATION);
    float runWeight = controller.GetWeight(RUN_ANIMATION);
    float runShare = runWeight;
    float walkShare = walkWeight * (1.0f - runWeight);
    float idleShare = 1.0f - runShare - walkShare;

    String overlay = "none";
    if (controller.IsPlaying(overlayName))
    {
        overlay = GetFileName(overlayName) + " weight " + Rounded(controller.GetWeight(overlayName));
    }

    String rootMotion = "idle";
    if (rootMotionState == RM_ACTIVE)
    {
        rootMotion = "extracting, offset " + Rounded(rootMotionOffset.x) + " " + Rounded(rootMotionOffset.z);
    }
    else if (rootMotionState == RM_FADING)
    {
        rootMotion = "fading out";
    }

    statusText.text =
        "Speed " + Rounded(speed) + "\n" +
        "Pose share: idle " + Rounded(idleShare) + "  walk " + Rounded(walkShare) + "  run " + Rounded(runShare) + "\n" +
        "Layer weights: walk " + Rounded(walkWeight) + "  run " + Rounded(runWeight) + "\n" +
        "Walk phase " + Rounded(controller.GetTime(WALK_ANIMATION) / controller.GetLength(WALK_ANIMATION)) +
        "  run phase " + Rounded(controller.GetTime(RUN_ANIMATION) / controller.GetLength(RUN_ANIMATION)) + "\n" +
        "Overlay: " + overlay + "\n" +
        "Overlay blend mode: " + (overlayBlendMode == ABM_LERP ? "lerp" : "additive") + "\n" +
        "Root motion: " + rootMotion + "\n" +
        "Footsteps: " + String(footstepCount);
}

void HandleUpdate(StringHash eventType, VariantMap& eventData)
{
    float timeStep = eventData["TimeStep"].GetFloat();

    MoveCamera(timeStep);
    UpdateLocomotion(timeStep);

    uint i = 0;
    while (i < footprints.length)
    {
        footprints[i].age += timeStep;
        if (footprints[i].age > FOOTPRINT_LIFETIME)
        {
            footprints.Erase(i);
        }
        else
        {
            ++i;
        }
    }

    UpdateStatus();
}

void HandleSceneDrawableUpdateFinished(StringHash eventType, VariantMap& eventData)
{
    ApplyRootMotion();
}

void HandleAnimationTrigger(StringHash eventType, VariantMap& eventData)
{
    if (rootMotionState != RM_NONE)
    {
        return;
    }

    Animation@ animation = eventData["Animation"].GetPtr();
    float runWeight = controller.GetWeight(RUN_ANIMATION);
    float share = runWeight;
    if (animation.name == WALK_ANIMATION)
    {
        share = controller.GetWeight(WALK_ANIMATION) * (1.0f - runWeight);
    }
    if (share < 0.5f)
    {
        return;
    }

    Node@ footNode = mutantNode.GetChild(eventData["Data"].GetString(), true);
    if (footNode is null)
    {
        return;
    }

    Footprint footprint;
    footprint.position = footNode.worldPosition;
    footprint.position.y = 0.02f;
    footprint.age = 0.0f;
    footprints.Push(footprint);
    ++footstepCount;

    Sound@ sound = cache.GetResource("Sound", "Sounds/PlayerLand.wav");
    SoundSource@ source = mutantNode.CreateComponent("SoundSource");
    source.autoRemoveMode = REMOVE_COMPONENT;
    source.gain = 0.25f;
    source.Play(sound);
}

void HandleAnimationFinished(StringHash eventType, VariantMap& eventData)
{
    Animation@ animation = eventData["Animation"].GetPtr();
    if (animation.name == ROOTMOTION_ANIMATION && rootMotionState == RM_ACTIVE)
    {
        controller.Stop(ROOTMOTION_ANIMATION, 0.4f);
        rootMotionState = RM_FADING;
    }
}

void HandlePostRenderUpdate(StringHash eventType, VariantMap& eventData)
{
    DebugRenderer@ debug = scene_.GetComponent("DebugRenderer");
    for (uint i = 0; i < footprints.length; ++i)
    {
        float fade = 1.0f - footprints[i].age / FOOTPRINT_LIFETIME;
        debug.AddCircle(footprints[i].position, Vector3::UP, 0.15f + 0.2f * (1.0f - fade), Color(1.0f, 0.8f, 0.2f, fade), 16, false);
    }

    if (drawDebug)
    {
        modelNode.GetComponent("AnimatedModel").DrawDebugGeometry(debug, false);
    }
}

String patchInstructions = "";
