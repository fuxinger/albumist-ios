#ifndef CINEMA_SHADER_TYPES_H
#define CINEMA_SHADER_TYPES_H

#include <simd/simd.h>

// Single Source of Truth für Swift (über App-Bridging-Header) und alle Metal-Shader.
// Nur `vector_float4`, `matrix_float4x4` und `int`: diese Namen kennen Swift/Objective-C und der Metal-Compiler
// gleichermaßen (wie in Apples Metal-Vorlage von Xcode), mit derselben Größe und Ausrichtung (16 bzw. 64 Byte, int 4 Byte).
// Weltkoordinaten (rechtshändig Y-Up): X = Ost, Y = Höhe ü. M., Z = -Nord.
// Dadurch gilt für `tuscany_poc.albdem`: uv = (worldPos.xz + halfExtent) / extent.

typedef struct {
    vector_float4 roiUV;         // (uMin, vMin, uSpan, vSpan) des echten Bildes im gepaddeten Core-ML-Raster
    float         sigmaSpace;    // 1.5
    float         sigmaRange;    // 0.08 (RGB-Luminanz-Führung)
    float         _pad0;
    float         _pad1;
} CinemaUpsampleParams;

typedef struct {
    float   jumpThreshold;       // Schwellwert für Protrusion-Tiefensprünge (~0.12)
    int     dilationRadius;      // 4 px Dilatation der BG-Lochmaske gegen Farbsäume
    float   featherRadius;       // 1.5 px weiche Alpha-Kante für FG-Layer
    float   _pad0;
} CinemaLDIParams;

typedef struct {
    float extentMeters;
    float minElevation;
    float maxElevation;
    float aoRadiusMeters;
} CinemaTerrainPrepParams;

typedef struct {
    vector_float4 sunDirAndTurbidity; // xyz = normierte Sonnenrichtung (Y-Up), w = Trübung (~2.2)
    vector_float4 sunTint;            // rgb = lineare Sonnenfarbe
    vector_float4 skyTint;            // rgb = lineare Himmelsfarbe aus Zielfoto
    vector_float4 ambientTint;        // rgb = lineare Schattenfarbe
} CinemaSkyUniforms;

typedef struct {
    matrix_float4x4 viewProj;         // Infinite Reverse-Z (near -> 1.0, far -> 0.0)
    matrix_float4x4 invViewProj;      // Für Sky-Background-Strahlen
    vector_float4   cameraPos;        // xyz = Weltposition (m), w = nearPlane (0.5 m)
    vector_float4   snappedOriginXZ;  // xy = auf 30-m-Texel gerastete Kamera-XZ, z = extent, w = halfExtent
    vector_float4   elevationRange;   // x = minElev, y = maxElev, z = meshGridSize, w = maxHorizonMeters
    vector_float4   sunDirAndElev;    // xyz = sunDir, w = sin(elevation)
    vector_float4   sunTint;          // rgb = linear
    vector_float4   skyTint;          // rgb = linear
    vector_float4   ambientTint;      // rgb = linear
    vector_float4   fogParams;        // x = density, y = floorMeters, z = falloff, w = atmosphericVeil
} CinemaTerrainUniforms;

typedef struct {
    matrix_float4x4 viewProj;         // Virtuelle Foto-Kamera (Reverse-Z, near = 0.5 m)
    vector_float4   planeScale;       // x = halfWidthAtZ0, y = halfHeightAtZ0, z = refZ (10.0), w = nearPlane
    vector_float4   cameraOffset;     // xyz = 3D-Parallaxe-Versatz, w = panOffsetX
    vector_float4   blendParams;      // x = alpha, y = wipeProgress, z = isForeground (0/1), w = horizonTiltRad
    vector_float4   veilColorAndDepth;// rgb = Nebel-Wipe-Farbe, w = parallaxSafety (0.35..1.0)
} CinemaPortalUniforms;

typedef struct {
    vector_float4 viewportAndNear;    // x = width, y = height, z = invWidth, w = invHeight
    vector_float4 dofParams;          // x = focusDepthNDC, y = apertureScale, z = maxBlurPx, w = portalActive (0..1)
    vector_float4 gradeParams;        // x = fadeToBlack, y = halationStrength, z = grainStrength, w = vignetteStrength
    vector_float4 captionRect;        // xy = minUV, zw = sizeUV (0 wenn inaktiv)
    vector_float4 captionAndFrame;    // x = captionOpacity, y = frameIndex, z = timeSeconds, w = 0
} CinemaPostFXUniforms;

#endif /* CINEMA_SHADER_TYPES_H */
