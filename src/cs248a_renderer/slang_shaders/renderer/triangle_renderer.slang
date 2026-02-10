implementing "../renderer.slang";


float3 simpleShade(float3 rayDir, float3 normal, float3 albedo)
{
    float NdotL = max(dot(normalize(normal), normalize(-rayDir)), 0.0);
    return albedo * NdotL;
}

public struct RayMeshSampleResult
{
    public float t;
    public float3 normal;
    public float4 color;
}

public struct RayMeshIntersectionResult
{
    public RayHitResult closestHit;
    public Triangle hitTriangle;
}

public Optional<RayMeshSampleResult> meshSample(float2 uv, RendererUniform uniforms)
{
    // We generate a camera ray for the given uv coordinate.
    // You need to implement the `generateRay` function in `Camera` struct in `src/cs248a_renderer/slang_shaders/model/camera.slang`
    Ray ray = uniforms.camera.generateRay(uv);
    RayHitResult result;

    Optional<RayMeshSampleResult> allResult;
    // Ray mesh intersection test.
    Optional<RayMeshIntersectionResult> rayMeshIntersectionResult = rayMeshIntersection(ray, uniforms);
    if (rayMeshIntersectionResult.hasValue)
    {
        RayHitResult result = rayMeshIntersectionResult.value.closestHit;
        float3 hitPoint = ray.origin + result.t * ray.direction;
        float3 barycentricCoord = rayMeshIntersectionResult.value.hitTriangle.calculateBarycentricCoord(hitPoint);
        float3 normal = result.normal;
        float2 tex_uv = rayMeshIntersectionResult.value.hitTriangle.getUV(barycentricCoord);
        float4 color = shadeTriangle(uv, uniforms, rayMeshIntersectionResult.value.hitTriangle, ray, tex_uv, normal, barycentricCoord);
        allResult = Optional<RayMeshSampleResult>(RayMeshSampleResult(result.t, normal, color));
    }

    return allResult;
}

public Optional<RayMeshIntersectionResult> rayMeshIntersection(Ray ray, RendererUniform uniforms)
{
    Optional<RayHitResult> result = Optional<RayHitResult>();

    // IMPORTANT CHANGE: We need to store the hit triangle.
    Optional<RayMeshIntersectionResult> allResult = Optional<RayMeshIntersectionResult>();
    Optional<Triangle> hitTriangle = Optional<Triangle>();
    // IMPORTANT CHANGE: We need to store the hit triangle.

    // TODO: Student implementation starts here.

    // Use BVH if available, otherwise fall back to naive loop
    if(uniforms.useBVH) {
        Optional<BVH<Triangle>.HitResult> bvhResult = uniforms.bvh.hit(ray);
        if (bvhResult.hasValue) {
            result = bvhResult.value.rayHitResult;
            hitTriangle = Optional<Triangle>(bvhResult.value.primitive);
        }
    } else {
        for (int i = 0; i < uniforms.triangleCount; i++) {
            Triangle tri = uniforms.triangleBuf[i];

            Optional<RayHitResult> hitResult = tri.hit(ray);
            if (hitResult.hasValue && (!result.hasValue || hitResult.value.t < result.value.t)) {
                result = hitResult.value;
                hitTriangle = Optional<Triangle>(tri);
            }
        }
    }
    // TODO: Student implementation ends here.

    if (result.hasValue && hitTriangle.hasValue)
    {
        allResult = Optional<RayMeshIntersectionResult>(RayMeshIntersectionResult(result.value, hitTriangle.value));
    }

    return allResult;
}

// Compute the level of the texture at the hit point.
// @param uv: The uv coordinates of the hit point.
// @param uniforms: The renderer uniforms.
// @param triangle: The triangle that was hit.
// @param tex_uv: The uv coordinates of the texture at the hit point.
// @return: The level of the texture at the hit point.
public float getLevel(float2 uv, RendererUniform uniforms, Triangle triangle, float2 tex_uv)
{
    float level = 0.0;

    // TODO: Student implementation starts here.
    float2 dudx = float2(0.0, 0.0);
    float2 dudy = float2(0.0, 0.0);
    float2 pixelStep = float2(1.0 / float(uniforms.camera.canvasSize.x), 1.0 / float(uniforms.camera.canvasSize.y));

    bool hit_dx_valid = false;
    bool hit_dy_valid = false;

    float2 uv_dx = clamp(uv + float2(pixelStep.x, 0.0), float2(0.0, 0.0), float2(1.0, 1.0));
    Ray ray_dx = uniforms.camera.generateRay(uv_dx);
    Optional<RayHitResult> hit_dx = triangle.hit(ray_dx);
    if (hit_dx.hasValue)
    {
        float3 hitPoint_dx = ray_dx.origin + hit_dx.value.t * ray_dx.direction;
        float3 barycentric_dx = triangle.calculateBarycentricCoord(hitPoint_dx);
        float2 tex_uv_dx = triangle.getUV(barycentric_dx);
        dudx = tex_uv_dx - tex_uv;
        hit_dx_valid = true;
    }

    float2 uv_dy = clamp(uv + float2(0.0, pixelStep.y), float2(0.0, 0.0), float2(1.0, 1.0));
    Ray ray_dy = uniforms.camera.generateRay(uv_dy);
    Optional<RayHitResult> hit_dy = triangle.hit(ray_dy);
    if (hit_dy.hasValue)
    {
        float3 hitPoint_dy = ray_dy.origin + hit_dy.value.t * ray_dy.direction;
        float3 barycentric_dy = triangle.calculateBarycentricCoord(hitPoint_dy);
        float2 tex_uv_dy = triangle.getUV(barycentric_dy);
        dudy = tex_uv_dy - tex_uv;
        hit_dy_valid = true;
    }
    
    // If one derivative is missing, use the other one for both
    if (!hit_dx_valid && hit_dy_valid) {
        dudx = dudy;
    } else if (!hit_dy_valid && hit_dx_valid) {
        dudy = dudx;
    }
    
    float maxDerivative = max(length(dudx), length(dudy));
    uint materialId = triangle.materialId + triangle.offset;
    PhysicsBasedMaterial material = uniforms.physicsBasedMaterialBuf[materialId];
    uint2 texSize = material.albedo.mipmap[0].size;
    float maxMipLevel = float(material.albedo.totalLevels - 1);
    level = log2(maxDerivative * float(max(texSize.x, texSize.y)));
    level = clamp(level, 0.0, maxMipLevel);

    return level;

    // TODO: Student implementation ends here.
}

public float4 shadeTriangle(float2 uv, RendererUniform uniforms, Triangle triangle, Ray ray, float2 tex_uv, float3 normal, float3 barycentricCoord)
{
    if (uniforms.visualizeBarycentricCoords)
    {
        return float4(barycentricCoord, 1.0);
    }
    if (uniforms.visualizeTexUV)
    {
        return float4(tex_uv, 0.0, 1.0);
    }
    // Get the level of detail of the texture at the hit point.
    float level = getLevel(uv, uniforms, triangle, tex_uv);
    uint discreteLevel = uint(level);

    // Sample albedo from the material at the hit point.
    uint materialId = triangle.materialId + triangle.offset;
    PhysicsBasedMaterial physicsBasedMaterial = uniforms.physicsBasedMaterialBuf[materialId];
    PhysicsBasedParameters parameters = sampleMaterial(physicsBasedMaterial, uniforms.physicsBasedMaterialTextureBuf, tex_uv, level, uniforms.visualizeLevelOfDetail);
    float3 albedo = parameters.albedo;

    if (uniforms.visualizeLevelOfDetail || uniforms.visualizeAlbedo)
    {
        return float4(float3(albedo), 1.0);
    }

    // Shade the triangle.
    float3 color = simpleShade(ray.direction, normal, albedo);
    return float4(color, 1.0);
}
