#include "Scripts/Utilities/Sample.as"

enum QueryMode
{
    QUERY_SPHERE = 0,
    QUERY_BOX,
    QUERY_FRUSTUM,
    QUERY_RAY,
    NUM_QUERY_MODES
}

const uint MASK_MUSHROOM = 0x1;
const uint MASK_BOX = 0x2;
const uint MASK_GROUND = 0x4;
const uint MASK_LABEL = 0x8;

const Array<uint> QUERY_MASKS = {MASK_MUSHROOM | MASK_BOX, MASK_MUSHROOM, MASK_BOX};
const Array<String> QUERY_MASK_NAMES = {"mushrooms and boxes", "mushrooms only", "boxes only"};

const Array<uint> VIEW_MASKS = {DEFAULT_VIEWMASK, DEFAULT_VIEWMASK & ~MASK_MUSHROOM, DEFAULT_VIEWMASK & ~MASK_BOX};
const Array<String> VIEW_MASK_NAMES = {"everything", "everything but mushrooms", "everything but boxes"};

const Array<String> QUERY_MODE_NAMES = {"SphereOctreeQuery", "BoxOctreeQuery", "FrustumOctreeQuery", "RayOctreeQuery (all hits)"};

Array<Drawable@> queryResult;
Array<Drawable@> mushrooms;
Node@ probeCameraNode;
Light@ maskedLight;
Zone@ globalZone;
Text@ statusText;
Vector3 probePosition = Vector3::ZERO;
Ray probeRay;
int queryMode = QUERY_SPHERE;
float probeSize = 6.0f;
uint queryMaskIndex = 0;
uint viewMaskIndex = 0;
bool lightMaskLimited = false;
bool drawDistanceLimited = false;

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
    scene_.CreateComponent("DebugRenderer");

    Node@ zoneNode = scene_.CreateChild("GlobalZone");
    globalZone = zoneNode.CreateComponent("Zone");
    globalZone.boundingBox = BoundingBox(-1000.0f, 1000.0f);
    globalZone.ambientColor = Color(0.25f, 0.25f, 0.28f);
    globalZone.fogColor = Color(0.6f, 0.65f, 0.7f);
    globalZone.fogStart = 40.0f;
    globalZone.fogEnd = 120.0f;
    globalZone.fogHeight = -1.0f;
    globalZone.fogHeightScale = 0.7f;

    Node@ priorityZoneNode = scene_.CreateChild("PriorityZone");
    priorityZoneNode.position = Vector3(35.0f, 0.0f, 35.0f);
    Zone@ priorityZone = priorityZoneNode.CreateComponent("Zone");
    priorityZone.boundingBox = BoundingBox(Vector3(-10.0f, -1.0f, -10.0f), Vector3(10.0f, 20.0f, 10.0f));
    priorityZone.priority = 1;
    priorityZone.ambientColor = Color(0.6f, 0.3f, 0.1f);
    priorityZone.fogColor = Color(0.6f, 0.65f, 0.7f);
    priorityZone.fogStart = 40.0f;
    priorityZone.fogEnd = 120.0f;

    Node@ zoneLabelNode = priorityZoneNode.CreateChild("Label");
    zoneLabelNode.position = Vector3(0.0f, 6.0f, 0.0f);
    Text3D@ zoneLabel = zoneLabelNode.CreateComponent("Text3D");
    zoneLabel.text = "Zone with priority 1";
    zoneLabel.SetFont(cache.GetResource("Font", "Fonts/Anonymous Pro.ttf"), 40);
    zoneLabel.SetAlignment(HA_CENTER, VA_CENTER);
    zoneLabel.faceCameraMode = FC_ROTATE_XYZ;
    zoneLabel.viewMask = MASK_LABEL;

    Node@ lightNode = scene_.CreateChild("DirectionalLight");
    lightNode.direction = Vector3(0.6f, -1.0f, 0.8f);
    Light@ light = lightNode.CreateComponent("Light");
    light.lightType = LIGHT_DIRECTIONAL;
    light.color = Color(0.7f, 0.7f, 0.7f);
    light.castShadows = true;
    light.shadowBias = BiasParameters(0.00025f, 0.5f);
    light.shadowCascade = CascadeParameters(10.0f, 50.0f, 200.0f, 0.0f, 0.8f);

    Node@ maskedLightNode = scene_.CreateChild("MaskedLight");
    maskedLightNode.position = Vector3(0.0f, 6.0f, 0.0f);
    maskedLight = maskedLightNode.CreateComponent("Light");
    maskedLight.lightType = LIGHT_POINT;
    maskedLight.range = 30.0f;
    maskedLight.color = Color(1.5f, 0.2f, 0.2f);

    Node@ planeNode = scene_.CreateChild("Plane");
    planeNode.scale = Vector3(120.0f, 1.0f, 120.0f);
    StaticModel@ planeObject = planeNode.CreateComponent("StaticModel");
    planeObject.model = cache.GetResource("Model", "Models/Plane.mdl");
    planeObject.material = cache.GetResource("Material", "Materials/StoneTiled.xml");
    planeObject.viewMask = MASK_GROUND;

    const uint NUM_MUSHROOMS = 400;
    for (uint i = 0; i < NUM_MUSHROOMS; ++i)
    {
        Node@ mushroomNode = scene_.CreateChild("Mushroom");
        mushroomNode.position = Vector3(Random(100.0f) - 50.0f, 0.0f, Random(100.0f) - 50.0f);
        mushroomNode.rotation = Quaternion(0.0f, Random(360.0f), 0.0f);
        mushroomNode.SetScale(0.6f + Random(1.4f));
        StaticModel@ mushroom = mushroomNode.CreateComponent("StaticModel");
        mushroom.model = cache.GetResource("Model", "Models/Mushroom.mdl");
        mushroom.material = cache.GetResource("Material", "Materials/Mushroom.xml");
        mushroom.castShadows = true;
        mushroom.viewMask = MASK_MUSHROOM;
        mushroom.lightMask = MASK_MUSHROOM;
        mushrooms.Push(mushroom);
    }

    const uint NUM_BOXES = 60;
    for (uint i = 0; i < NUM_BOXES; ++i)
    {
        Node@ boxNode = scene_.CreateChild("Box");
        float size = 1.0f + Random(2.0f);
        boxNode.position = Vector3(Random(100.0f) - 50.0f, size * 0.5f, Random(100.0f) - 50.0f);
        boxNode.rotation = Quaternion(0.0f, Random(360.0f), 0.0f);
        boxNode.SetScale(size);
        StaticModel@ box = boxNode.CreateComponent("StaticModel");
        box.model = cache.GetResource("Model", "Models/Box.mdl");
        box.material = cache.GetResource("Material", "Materials/Stone.xml");
        box.castShadows = true;
        box.viewMask = MASK_BOX;
        box.lightMask = MASK_BOX;
    }

    const uint NUM_WALLS = 6;
    for (uint i = 0; i < NUM_WALLS; ++i)
    {
        Node@ wallNode = scene_.CreateChild("Wall");
        float angle = i * 360.0f / NUM_WALLS;
        wallNode.position = Vector3(Sin(angle) * 22.0f, 4.0f, Cos(angle) * 22.0f);
        wallNode.rotation = Quaternion(0.0f, angle, 0.0f);
        wallNode.scale = Vector3(14.0f, 8.0f, 1.0f);
        StaticModel@ wall = wallNode.CreateComponent("StaticModel");
        wall.model = cache.GetResource("Model", "Models/Box.mdl");
        wall.material = cache.GetResource("Material", "Materials/Stone.xml");
        wall.castShadows = true;
        wall.occluder = true;
        wall.viewMask = MASK_BOX;
        wall.lightMask = MASK_BOX;
    }

    probeCameraNode = scene_.CreateChild("ProbeCamera");
    Camera@ probeCamera = probeCameraNode.CreateComponent("Camera");
    probeCamera.fov = 50.0f;
    probeCamera.nearClip = 0.5f;
    probeCamera.farClip = 20.0f;

    cameraNode = scene_.CreateChild("Camera");
    Camera@ camera = cameraNode.CreateComponent("Camera");
    camera.farClip = 200.0f;
    cameraNode.position = Vector3(0.0f, 30.0f, -45.0f);
    pitch = 35.0f;
    cameraNode.rotation = Quaternion(pitch, yaw, 0.0f);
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
        "WASD to move, RMB to rotate view, the cursor places the query probe\n"
        "Tab query type, mouse wheel probe size, M query view mask\n"
        "V camera view mask, N red light mask, G mushroom draw distance\n"
        "PageUp / PageDown LOD bias, H height fog, 7 occlusion, Space debug geometry";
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
}

void ReadSettingKeys()
{
    if (ui.focusElement !is null)
    {
        return;
    }

    Camera@ camera = cameraNode.GetComponent("Camera");

    if (input.keyPress[KEY_TAB])
    {
        queryMode = (queryMode + 1) % NUM_QUERY_MODES;
    }
    if (input.mouseMoveWheel != 0)
    {
        probeSize = Clamp(probeSize + input.mouseMoveWheel, 1.0f, 30.0f);
    }
    if (input.keyPress[KEY_M])
    {
        queryMaskIndex = (queryMaskIndex + 1) % QUERY_MASKS.length;
    }
    if (input.keyPress[KEY_V])
    {
        viewMaskIndex = (viewMaskIndex + 1) % VIEW_MASKS.length;
        camera.viewMask = VIEW_MASKS[viewMaskIndex];
    }
    if (input.keyPress[KEY_N])
    {
        lightMaskLimited = !lightMaskLimited;
        maskedLight.lightMask = lightMaskLimited ? MASK_BOX : DEFAULT_LIGHTMASK;
    }
    if (input.keyPress[KEY_G])
    {
        drawDistanceLimited = !drawDistanceLimited;
        for (uint i = 0; i < mushrooms.length; ++i)
        {
            mushrooms[i].drawDistance = drawDistanceLimited ? 40.0f : 0.0f;
        }
    }
    if (input.keyPress[KEY_PAGEUP])
    {
        camera.lodBias = Min(camera.lodBias * 2.0f, 16.0f);
    }
    if (input.keyPress[KEY_PAGEDOWN])
    {
        camera.lodBias = Max(camera.lodBias * 0.5f, 0.0625f);
    }
    if (input.keyPress[KEY_H])
    {
        globalZone.heightFog = !globalZone.heightFog;
    }
    if (input.keyPress[KEY_SPACE])
    {
        drawDebug = !drawDebug;
    }
}

void UpdateProbe()
{
    if (ui.cursor.visible)
    {
        IntVector2 pos = ui.cursorPosition;
        Camera@ camera = cameraNode.GetComponent("Camera");
        Ray cameraRay = camera.GetScreenRay(float(pos.x) / graphics.width, float(pos.y) / graphics.height);
        probeRay = cameraRay;
        float distance = cameraRay.HitDistance(Plane(Vector3::UP, Vector3::ZERO));
        if (distance < M_INFINITY)
        {
            probePosition = cameraRay.origin + cameraRay.direction * distance;
        }
    }

    probeCameraNode.position = probePosition + Vector3(0.0f, 2.0f, 0.0f);
    probeCameraNode.Yaw(30.0f * time.timeStep, TS_WORLD);
    Camera@ probeCamera = probeCameraNode.GetComponent("Camera");
    probeCamera.farClip = probeSize * 3.0f;
}

void RunQuery()
{
    Octree@ octree = scene_.octree;
    uint viewMask = QUERY_MASKS[queryMaskIndex];
    Vector3 center = probePosition + Vector3(0.0f, 0.5f, 0.0f);

    if (queryMode == QUERY_SPHERE)
    {
        queryResult = octree.GetDrawables(Sphere(center, probeSize), DRAWABLE_GEOMETRY, viewMask);
    }
    else if (queryMode == QUERY_BOX)
    {
        Vector3 halfSize(probeSize, probeSize, probeSize);
        queryResult = octree.GetDrawables(BoundingBox(center - halfSize, center + halfSize), DRAWABLE_GEOMETRY, viewMask);
    }
    else if (queryMode == QUERY_FRUSTUM)
    {
        Camera@ probeCamera = probeCameraNode.GetComponent("Camera");
        queryResult = octree.GetDrawables(probeCamera.frustum, DRAWABLE_GEOMETRY, viewMask);
    }
    else
    {
        Array<RayQueryResult>@ rayResults = octree.Raycast(probeRay, RAY_AABB, 250.0f, DRAWABLE_GEOMETRY, viewMask);
        queryResult.Clear();
        for (uint i = 0; i < rayResults.length; ++i)
        {
            queryResult.Push(rayResults[i].drawable);
        }
    }
}

void UpdateStatus()
{
    Camera@ camera = cameraNode.GetComponent("Camera");
    bool occlusion = renderer.maxOccluderTriangles > 0;

    statusText.text =
        QUERY_MODE_NAMES[queryMode] + " found " + String(queryResult.length) + " drawables (" +
        QUERY_MASK_NAMES[queryMaskIndex] + ")\n" +
        "Camera view mask: " + VIEW_MASK_NAMES[viewMaskIndex] + "\n" +
        "Red light mask: " + (lightMaskLimited ? "boxes only" : "everything") + "\n" +
        "Mushroom draw distance: " + (drawDistanceLimited ? "40" : "unlimited") + "\n" +
        "LOD bias " + String(camera.lodBias) + ", height fog " + (globalZone.heightFog ? "on" : "off") +
        ", occlusion " + (occlusion ? "on" : "off") + "\n\n" +
        "Rendered: " + String(renderer.numGeometries[true]) + " geometries, " + String(renderer.numBatches) + " batches, " +
        String(renderer.numLights[true]) + " lights, " + String(renderer.numOccluders[true]) + " occluders";
}

void HandleUpdate(StringHash eventType, VariantMap& eventData)
{
    float timeStep = eventData["TimeStep"].GetFloat();
    MoveCamera(timeStep);
    ReadSettingKeys();
    UpdateProbe();
    RunQuery();
    UpdateStatus();
}

void HandlePostRenderUpdate(StringHash eventType, VariantMap& eventData)
{
    DebugRenderer@ debug = scene_.debugRenderer;
    Vector3 center = probePosition + Vector3(0.0f, 0.5f, 0.0f);

    if (queryMode == QUERY_SPHERE)
    {
        debug.AddSphere(Sphere(center, probeSize), Color::CYAN, false);
    }
    else if (queryMode == QUERY_BOX)
    {
        Vector3 halfSize(probeSize, probeSize, probeSize);
        debug.AddBoundingBox(BoundingBox(center - halfSize, center + halfSize), Color::CYAN, false);
    }
    else if (queryMode == QUERY_FRUSTUM)
    {
        Camera@ probeCamera = probeCameraNode.GetComponent("Camera");
        debug.AddFrustum(probeCamera.frustum, Color::CYAN, false);
    }
    else
    {
        debug.AddLine(probeRay.origin + probeRay.direction * 2.0f, probeRay.origin + probeRay.direction * 250.0f, Color::CYAN, false);
    }

    for (uint i = 0; i < queryResult.length; ++i)
    {
        debug.AddBoundingBox(queryResult[i].worldBoundingBox, Color::YELLOW, false);
    }

    if (drawDebug)
    {
        renderer.DrawDebugGeometry(false);
    }
}

String patchInstructions = "";
