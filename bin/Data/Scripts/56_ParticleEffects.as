#include "Scripts/Utilities/Sample.as"

const Array<EmitterType> EMITTER_TYPES = {EMITTER_SPHERE, EMITTER_BOX, EMITTER_SPHEREVOLUME, EMITTER_CYLINDER, EMITTER_RING};
const Array<String> EMITTER_TYPE_NAMES = {"Sphere", "Box", "SphereVolume", "Cylinder", "Ring"};
const uint FOUNTAIN_PARTICLES = 1500;

ParticleEffect@ fountainEffect;
ParticleEffect@ orbitEffect;
ParticleEffect@ burstEffect;
ParticleEmitter@ fountainEmitter;
ParticleEmitter@ orbitEmitter;
Node@ orbitPivot;
Text@ statusText;
Array<ParticleEmitter@> galleryEmitters;
uint emitterTypeIndex = 0;
bool gravityEnabled = true;
bool emitting = true;
uint burstsSpawned = 0;
uint burstsFinished = 0;

void Start()
{
    SampleStart();
    CreateScene();
    CreateUI();
    SetupViewport();
    SubscribeToEvents();
    SampleInitMouseMode(MM_RELATIVE);
}

void CreateScene()
{
    scene_ = Scene();
    scene_.CreateComponent("Octree");

    Node@ zoneNode = scene_.CreateChild("Zone");
    Zone@ zone = zoneNode.CreateComponent("Zone");
    zone.boundingBox = BoundingBox(-1000.0f, 1000.0f);
    zone.ambientColor = Color(0.1f, 0.1f, 0.12f);
    zone.fogColor = Color(0.02f, 0.02f, 0.04f);
    zone.fogStart = 40.0f;
    zone.fogEnd = 100.0f;

    Node@ lightNode = scene_.CreateChild("DirectionalLight");
    lightNode.direction = Vector3(0.4f, -1.0f, 0.6f);
    Light@ light = lightNode.CreateComponent("Light");
    light.lightType = LIGHT_DIRECTIONAL;
    light.color = Color(0.3f, 0.3f, 0.35f);

    Node@ planeNode = scene_.CreateChild("Plane");
    planeNode.scale = Vector3(80.0f, 1.0f, 80.0f);
    StaticModel@ planeObject = planeNode.CreateComponent("StaticModel");
    planeObject.model = cache.GetResource("Model", "Models/Plane.mdl");
    planeObject.material = cache.GetResource("Material", "Materials/StoneTiled.xml");

    CreateGalleryEmitter("Fire.xml", cache.GetResource("ParticleEffect", "Particle/Fire.xml"), Vector3(-10.0f, 0.0f, 10.0f));
    CreateGalleryEmitter("SmokeStack.xml", cache.GetResource("ParticleEffect", "Particle/SmokeStack.xml"), Vector3(-5.0f, 0.0f, 10.0f));
    CreateGalleryEmitter("Disco.xml", cache.GetResource("ParticleEffect", "Particle/Disco.xml"), Vector3(0.0f, 0.0f, 10.0f));
    CreateGalleryEmitter("Dust.xml", cache.GetResource("ParticleEffect", "Particle/Dust.xml"), Vector3(5.0f, 0.0f, 10.0f));

    @fountainEffect = CreateFountainEffect();
    CreateGalleryEmitter("Built in code", fountainEffect, Vector3(10.0f, 0.0f, 10.0f));
    @fountainEmitter = galleryEmitters[galleryEmitters.length - 1];

    ParticleEffect@ burstSource = cache.GetResource("ParticleEffect", "Particle/Burst.xml");
    @burstEffect = burstSource.Clone();
    burstEffect.activeTime = 0.1f;
    burstEffect.minParticleSize = Vector2(0.1f, 0.6f);
    burstEffect.maxParticleSize = Vector2(0.15f, 1.2f);

    CreateOrbitingEmitter();

    cameraNode = scene_.CreateChild("Camera");
    Camera@ camera = cameraNode.CreateComponent("Camera");
    camera.farClip = 100.0f;
    cameraNode.position = Vector3(0.0f, 7.0f, -14.0f);
    pitch = 15.0f;
    cameraNode.rotation = Quaternion(pitch, yaw, 0.0f);
}

void CreateGalleryEmitter(const String&in label, ParticleEffect@ effect, const Vector3&in position)
{
    Node@ pedestalNode = scene_.CreateChild("Pedestal");
    pedestalNode.position = position + Vector3(0.0f, 0.5f, 0.0f);
    pedestalNode.scale = Vector3(1.5f, 1.0f, 1.5f);
    StaticModel@ pedestal = pedestalNode.CreateComponent("StaticModel");
    pedestal.model = cache.GetResource("Model", "Models/Box.mdl");
    pedestal.material = cache.GetResource("Material", "Materials/Stone.xml");

    Node@ emitterNode = scene_.CreateChild("Emitter");
    emitterNode.position = position + Vector3(0.0f, 1.0f, 0.0f);
    ParticleEmitter@ emitter = emitterNode.CreateComponent("ParticleEmitter");
    emitter.effect = effect;
    galleryEmitters.Push(emitter);

    Node@ labelNode = scene_.CreateChild("Label");
    labelNode.position = position + Vector3(0.0f, 0.4f, -1.2f);
    Text3D@ text = labelNode.CreateComponent("Text3D");
    text.text = label;
    text.SetFont(cache.GetResource("Font", "Fonts/Anonymous Pro.ttf"), 32);
    text.SetAlignment(HA_CENTER, VA_CENTER);
    text.faceCameraMode = FC_ROTATE_XYZ;
}

ParticleEffect@ CreateFountainEffect()
{
    ParticleEffect@ effect = ParticleEffect();
    effect.material = cache.GetResource("Material", "Materials/Particle.xml");
    effect.numParticles = FOUNTAIN_PARTICLES;
    effect.emitterType = EMITTER_TYPES[emitterTypeIndex];
    effect.emitterSize = Vector3(1.0f, 0.2f, 1.0f);
    effect.minDirection = Vector3(-0.2f, 1.0f, -0.2f);
    effect.maxDirection = Vector3(0.2f, 1.0f, 0.2f);
    effect.minVelocity = 6.0f;
    effect.maxVelocity = 8.0f;
    effect.constantForce = Vector3(0.0f, -9.81f, 0.0f);
    effect.dampingForce = 0.3f;
    effect.minEmissionRate = 300.0f;
    effect.maxEmissionRate = 300.0f;
    effect.minTimeToLive = 2.0f;
    effect.maxTimeToLive = 2.5f;
    effect.minParticleSize = Vector2(0.1f, 0.1f);
    effect.maxParticleSize = Vector2(0.2f, 0.2f);
    effect.sizeMul = 0.7f;
    effect.faceCameraMode = FC_ROTATE_XYZ;
    effect.AddColorTime(Color(0.4f, 0.7f, 1.0f, 1.0f), 0.0f);
    effect.AddColorTime(Color(0.1f, 0.3f, 0.9f, 1.0f), 1.0f);
    effect.AddColorTime(Color(0.0f, 0.0f, 0.0f, 0.0f), 2.5f);
    return effect;
}

void CreateOrbitingEmitter()
{
    ParticleEffect@ fireSource = cache.GetResource("ParticleEffect", "Particle/Fire.xml");
    @orbitEffect = fireSource.Clone();
    orbitEffect.minEmissionRate = 150.0f;
    orbitEffect.maxEmissionRate = 150.0f;

    orbitPivot = scene_.CreateChild("OrbitPivot");
    orbitPivot.position = Vector3(0.0f, 2.0f, 2.0f);

    Node@ emitterNode = orbitPivot.CreateChild("OrbitEmitter");
    emitterNode.position = Vector3(3.0f, 0.0f, 0.0f);
    emitterNode.SetScale(0.3f);
    StaticModel@ sphere = emitterNode.CreateComponent("StaticModel");
    sphere.model = cache.GetResource("Model", "Models/Sphere.mdl");
    sphere.material = cache.GetResource("Material", "Materials/Stone.xml");
    orbitEmitter = emitterNode.CreateComponent("ParticleEmitter");
    orbitEmitter.effect = orbitEffect;
}

void CreateUI()
{
    Font@ font = cache.GetResource("Font", "Fonts/Anonymous Pro.ttf");

    Cursor@ cursor = Cursor();
    cursor.SetStyleAuto(cache.GetResource("XMLFile", "UI/DefaultStyle.xml"));
    ui.cursor = cursor;
    cursor.SetPosition(graphics.width / 2, graphics.height / 2);

    Text@ instructionText = ui.root.CreateChild("Text");
    instructionText.text =
        "Use WASD keys to move, RMB to rotate view\n" +
        "LMB to spawn a one-shot burst that removes itself when finished\n" +
        "T to toggle the orbiting fire between world and local space\n" +
        "E to change the code-built emitter shape, G to toggle its gravity\n" +
        "Up / Down to change its emission rate\n" +
        "P to stop or restart emission everywhere";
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
}

void MoveCamera(float timeStep)
{
    ui.cursor.visible = !input.mouseButtonDown[MOUSEB_RIGHT];

    if (ui.focusElement !is null)
    {
        return;
    }

    const float MOVE_SPEED = 20.0f;
    const float MOUSE_SENSITIVITY = 0.1f;

    if (!ui.cursor.visible)
    {
        IntVector2 mouseMove = input.mouseMove;
        yaw += MOUSE_SENSITIVITY * mouseMove.x;
        pitch += MOUSE_SENSITIVITY * mouseMove.y;
        pitch = Clamp(pitch, -90.0f, 90.0f);
        cameraNode.rotation = Quaternion(pitch, yaw, 0.0f);
    }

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

    if (ui.cursor.visible && input.mouseButtonPress[MOUSEB_LEFT])
    {
        SpawnBurst();
    }

    if (input.keyPress[KEY_T])
    {
        orbitEffect.relative = !orbitEffect.relative;
        orbitEmitter.RemoveAllParticles();
    }
    if (input.keyPress[KEY_E])
    {
        emitterTypeIndex = (emitterTypeIndex + 1) % EMITTER_TYPES.length;
        fountainEffect.emitterType = EMITTER_TYPES[emitterTypeIndex];
    }
    if (input.keyPress[KEY_G])
    {
        gravityEnabled = !gravityEnabled;
        fountainEffect.constantForce = gravityEnabled ? Vector3(0.0f, -9.81f, 0.0f) : Vector3::ZERO;
    }
    if (input.keyPress[KEY_UP])
    {
        float rate = Min(fountainEffect.minEmissionRate * 1.5f, 3000.0f);
        fountainEffect.minEmissionRate = rate;
        fountainEffect.maxEmissionRate = rate;
    }
    if (input.keyPress[KEY_DOWN])
    {
        float rate = Max(fountainEffect.minEmissionRate / 1.5f, 10.0f);
        fountainEffect.minEmissionRate = rate;
        fountainEffect.maxEmissionRate = rate;
    }
    if (input.keyPress[KEY_P])
    {
        ToggleEmitting();
    }
}

void SpawnBurst()
{
    Vector3 hitPos;
    if (!Raycast(250.0f, hitPos))
    {
        return;
    }

    Node@ burstNode = scene_.CreateChild("Burst");
    burstNode.position = hitPos + Vector3(0.0f, 0.5f, 0.0f);
    ParticleEmitter@ emitter = burstNode.CreateComponent("ParticleEmitter");
    emitter.effect = burstEffect;
    emitter.autoRemoveMode = REMOVE_NODE;
    SubscribeToEvent(burstNode, "ParticleEffectFinished", "HandleBurstFinished");
    ++burstsSpawned;
}

bool Raycast(float maxDistance, Vector3&out hitPos)
{
    IntVector2 pos = ui.cursorPosition;
    if (!ui.cursor.visible || ui.GetElementAt(pos, true) !is null)
    {
        return false;
    }

    Camera@ camera = cameraNode.GetComponent("Camera");
    Ray cameraRay = camera.GetScreenRay(float(pos.x) / graphics.width, float(pos.y) / graphics.height);

    RayQueryResult result = scene_.octree.RaycastSingle(cameraRay, RAY_TRIANGLE, maxDistance, DRAWABLE_GEOMETRY);
    if (result.drawable is null)
    {
        return false;
    }

    hitPos = result.position;
    return true;
}

void ToggleEmitting()
{
    emitting = !emitting;
    for (uint i = 0; i < galleryEmitters.length; ++i)
    {
        galleryEmitters[i].emitting = emitting;
    }
    orbitEmitter.emitting = emitting;
}

void UpdateStatus()
{
    float rate = fountainEffect.minEmissionRate;
    float averageLifetime = (fountainEffect.minTimeToLive + fountainEffect.maxTimeToLive) * 0.5f;
    float needed = rate * averageLifetime;
    String budget = needed > FOUNTAIN_PARTICLES ? " (budget exhausted, emission is capped)" : "";

    statusText.text =
        "Orbiting fire simulates in " + (orbitEffect.relative ? "local space" : "world space") + "\n" +
        "Code-built emitter: shape " + EMITTER_TYPE_NAMES[emitterTypeIndex] +
        ", gravity " + (gravityEnabled ? "on" : "off") + "\n" +
        "Emission rate " + int(rate) + "/s x lifetime " + averageLifetime + "s needs " + int(needed) +
        " of " + FOUNTAIN_PARTICLES + " particles" + budget + "\n" +
        "Emitting: " + (emitting ? "yes" : "no") + "\n" +
        "Bursts spawned " + burstsSpawned + ", finished and removed " + burstsFinished;
}

void HandleUpdate(StringHash eventType, VariantMap& eventData)
{
    float timeStep = eventData["TimeStep"].GetFloat();
    MoveCamera(timeStep);
    orbitPivot.Yaw(90.0f * timeStep);
    UpdateStatus();
}

void HandleBurstFinished(StringHash eventType, VariantMap& eventData)
{
    ++burstsFinished;
}

String patchInstructions = "";
