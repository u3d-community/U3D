#include "Scripts/Utilities/Sample.as"

const Array<float> ROLLOFF_FACTORS = {0.5f, 1.0f, 2.0f, 4.0f};

Array<SoundSource3D@> sources;
Node@ orbitPivot;
Node@ speakerNode;
Text@ statusText;
float rolloff = 2.0f;
bool musicPaused = false;
bool ambientMuted = false;

String Rounded(float value)
{
    return String(RoundToInt(value * 100.0f) / 100.0f);
}

void Start()
{
    SampleStart();
    drawDebug = true;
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
    scene_.CreateComponent("DebugRenderer");

    Node@ zoneNode = scene_.CreateChild("Zone");
    Zone@ zone = zoneNode.CreateComponent("Zone");
    zone.boundingBox = BoundingBox(-1000.0f, 1000.0f);
    zone.ambientColor = Color(0.3f, 0.3f, 0.35f);
    zone.fogColor = Color(0.5f, 0.6f, 0.7f);
    zone.fogStart = 80.0f;
    zone.fogEnd = 160.0f;

    Node@ lightNode = scene_.CreateChild("DirectionalLight");
    lightNode.direction = Vector3(0.6f, -1.0f, 0.8f);
    Light@ light = lightNode.CreateComponent("Light");
    light.lightType = LIGHT_DIRECTIONAL;
    light.castShadows = true;
    light.shadowBias = BiasParameters(0.00025f, 0.5f);
    light.shadowCascade = CascadeParameters(10.0f, 50.0f, 200.0f, 0.0f, 0.8f);

    Node@ planeNode = scene_.CreateChild("Plane");
    planeNode.scale = Vector3(120.0f, 1.0f, 120.0f);
    StaticModel@ planeObject = planeNode.CreateComponent("StaticModel");
    planeObject.model = cache.GetResource("Model", "Models/Plane.mdl");
    planeObject.material = cache.GetResource("Material", "Materials/StoneTiled.xml");

    CreateEmitter("Radio (music, streamed Ogg)", "Models/Box.mdl", Vector3(-10.0f, 0.5f, 10.0f), "Music/Ninja Gods.ogg",
        SOUND_MUSIC, 3.0f, 45.0f);

    SoundSource3D@ speaker = CreateEmitter("Speaker (ambient, directional)", "Models/Cone.mdl", Vector3(10.0f, 1.0f, 10.0f),
        "Sounds/Powerup.wav", SOUND_AMBIENT, 2.0f, 45.0f);
    speaker.SetAngleAttenuation(40.0f, 120.0f);
    speakerNode = speaker.node;
    speakerNode.GetChild("Model").rotation = Quaternion(90.0f, 0.0f, 0.0f);

    orbitPivot = scene_.CreateChild("OrbitPivot");
    SoundSource3D@ orbiter = CreateEmitter("Orbiter (effect)", "Models/Sphere.mdl", Vector3::ZERO, "Sounds/NutThrow.wav",
        SOUND_EFFECT, 1.0f, 30.0f);
    orbiter.node.parent = orbitPivot;
    orbiter.node.position = Vector3(6.0f, 1.0f, 0.0f);

    cameraNode = scene_.CreateChild("Camera");
    Camera@ camera = cameraNode.CreateComponent("Camera");
    camera.farClip = 160.0f;
    cameraNode.position = Vector3(0.0f, 10.0f, -18.0f);
    pitch = 30.0f;
    cameraNode.rotation = Quaternion(pitch, yaw, 0.0f);

    SoundListener@ listener = cameraNode.CreateComponent("SoundListener");
    audio.listener = listener;

    SetRolloff(rolloff);
}

SoundSource3D@ CreateEmitter(const String&in name, const String&in modelName, const Vector3&in position,
    const String&in soundName, const String&in soundType, float nearDistance, float farDistance)
{
    Node@ node = scene_.CreateChild(name);
    node.position = position;
    StaticModel@ model = node.CreateChild("Model").CreateComponent("StaticModel");
    model.model = cache.GetResource("Model", modelName);
    model.material = cache.GetResource("Material", "Materials/StoneEnvMapSmall.xml");
    model.castShadows = true;

    Sound@ sound = cache.GetResource("Sound", soundName);
    sound.looped = true;

    SoundSource3D@ source = node.CreateComponent("SoundSource3D");
    source.soundType = soundType;
    source.nearDistance = nearDistance;
    source.farDistance = farDistance;
    source.Play(sound);
    sources.Push(source);
    return source;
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
        "Use WASD keys to move the listener, RMB to rotate view\n"
        "LMB to play a one-shot explosion where you click\n"
        "R to cycle the rolloff factor, Up / Down for master gain\n"
        "M to pause or resume the Music sound type, N to mute the Ambient sound type\n"
        "Space to toggle the attenuation debug geometry";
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
    SubscribeToEvent("PostRenderUpdate", "HandlePostRenderUpdate");
}

void MoveCamera(float timeStep)
{
    ui.cursor.visible = !input.mouseButtonDown[MOUSEB_RIGHT];

    if (ui.focusElement !is null)
    {
        return;
    }

    const float MOVE_SPEED = 10.0f;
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
        SpawnExplosion();
    }
    if (input.keyPress[KEY_R])
    {
        uint index = 0;
        while (index < ROLLOFF_FACTORS.length && ROLLOFF_FACTORS[index] != rolloff)
        {
            ++index;
        }
        SetRolloff(ROLLOFF_FACTORS[(index + 1) % ROLLOFF_FACTORS.length]);
    }
    if (input.keyPress[KEY_UP])
    {
        audio.masterGain[SOUND_MASTER] = Min(audio.masterGain[SOUND_MASTER] + 0.1f, 1.0f);
    }
    if (input.keyPress[KEY_DOWN])
    {
        audio.masterGain[SOUND_MASTER] = Max(audio.masterGain[SOUND_MASTER] - 0.1f, 0.0f);
    }
    if (input.keyPress[KEY_M])
    {
        musicPaused = !musicPaused;
        if (musicPaused)
        {
            audio.PauseSoundType(SOUND_MUSIC);
        }
        else
        {
            audio.ResumeSoundType(SOUND_MUSIC);
        }
    }
    if (input.keyPress[KEY_N])
    {
        ambientMuted = !ambientMuted;
        audio.masterGain[SOUND_AMBIENT] = ambientMuted ? 0.0f : 1.0f;
    }
    if (input.keyPress[KEY_SPACE])
    {
        drawDebug = !drawDebug;
    }
}

void SpawnExplosion()
{
    Vector3 hitPos;
    if (!Raycast(250.0f, hitPos))
    {
        return;
    }

    Node@ node = scene_.CreateChild("Explosion");
    node.position = hitPos + Vector3(0.0f, 0.25f, 0.0f);
    node.SetScale(0.5f);
    StaticModel@ model = node.CreateComponent("StaticModel");
    model.model = cache.GetResource("Model", "Models/Sphere.mdl");
    model.material = cache.GetResource("Material", "Materials/Stone.xml");

    SoundSource3D@ source = node.CreateComponent("SoundSource3D");
    source.soundType = SOUND_EFFECT;
    source.SetDistanceAttenuation(2.0f, 60.0f, rolloff);
    source.autoRemoveMode = REMOVE_NODE;
    source.Play(cache.GetResource("Sound", "Sounds/BigExplosion.wav"));
}

bool Raycast(float maxDistance, Vector3& hitPos)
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

void SetRolloff(float newRolloff)
{
    rolloff = newRolloff;
    for (uint i = 0; i < sources.length; ++i)
    {
        sources[i].rolloffFactor = rolloff;
    }
}

void UpdateStatus()
{
    String text;
    if (!audio.initialized)
    {
        text += "Audio device not available, attenuation is not computed\n";
    }
    text += "Rolloff factor " + String(rolloff) + ", master gain " + String(audio.masterGain[SOUND_MASTER]) +
        ", music " + (musicPaused ? "paused" : "playing") + ", ambient " + (ambientMuted ? "muted" : "audible") + "\n\n";

    Vector3 listenerPosition = cameraNode.worldPosition;
    for (uint i = 0; i < sources.length; ++i)
    {
        SoundSource3D@ source = sources[i];
        float distance = (source.node.worldPosition - listenerPosition).length;
        float panning = source.panning;
        String bar = "[";
        int marker = RoundToInt((panning + 1.0f) * 5.0f);
        for (int j = 0; j <= 10; ++j)
        {
            bar += j == marker ? "|" : "-";
        }
        bar += "]";

        text += source.node.name + "\n";
        text += "    distance " + String(RoundToInt(distance)) + "  attenuation " + Rounded(source.attenuation) +
            "  L " + bar + " R\n";
    }

    statusText.text = text;
}

void HandleUpdate(StringHash eventType, VariantMap& eventData)
{
    float timeStep = eventData["TimeStep"].GetFloat();
    MoveCamera(timeStep);
    orbitPivot.Yaw(45.0f * timeStep);
    speakerNode.Rotate(Quaternion(30.0f * timeStep, Vector3::UP), TS_WORLD);
    UpdateStatus();
}

void HandlePostRenderUpdate(StringHash eventType, VariantMap& eventData)
{
    if (!drawDebug)
    {
        return;
    }

    DebugRenderer@ debug = scene_.debugRenderer;
    for (uint i = 0; i < sources.length; ++i)
    {
        sources[i].DrawDebugGeometry(debug, true);
    }
}

String patchInstructions = "";
