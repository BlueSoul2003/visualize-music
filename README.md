# Resonance Sanctuary

An interactive **WebGL2 SDF Raymarching + Web Audio API** bi-directional audio-visual instrument built with [shader-skills](https://github.com/gokayfem/shader-skills).

Every touch on the water, temple pillars, or floating crystal core synthesizes real-time musical harmonics (quantized to Pentatonic / Hirajoshi / Lydian scales with procedural stereo hall reverb) while feeding the live audio spectrum back into the 3D shader's lighting, rings, and expanding water ripples.

## Controls
- **Click / Drag on Water**: Trigger expanding 3D glowing ripples & water-harp plucks
- **Click Pillars / Keys `A`–`K`**: Illuminate individual fluted columns & strike FM bronze/glass chimes
- **Click Floating Crystal / `Space`**: Resonant singing-bowl chord + golden shockwave pulse
- **Keys `1` / `2` / `3`**: Switch musical scale & twilight color mood (Golden Pentatonic · Indigo Hirajoshi · Aurora Lydian)
- **Right-click Drag / `Shift` + Drag / Scroll**: Orbit & zoom camera

## Tech Stack
- **Rendering**: Pure WebGL2 / GLSL ES 3.00 SDF raymarching, bounding-volume culling, analytic water ripples, PBR shading, AgX tonemapping, and adaptive 60 FPS resolution scaling
- **Audio**: Zero-dependency procedural Web Audio synthesizer (FM bell, water-harp pluck, binaural singing bowl, ambient drone pad, 3.2s convolution reverb, and real-time `AnalyserNode` visual feedback)
- **Deployment**: Zero-build static site (`index.html`) ready for Vercel / any static host
