# Fix MSDF Generation Bugs

## Current Issues (from atlas_debug.png analysis)

The generated MSDF atlas shows:
- Inverted/extreme colors (cyan, magenta, yellow chaos)
- Pure black/white instead of smooth 0-1 gradients
- No proper signed distance field structure
- Characters are unrecognizable

## Root Causes

1. **Signed distance calculation is inverted** - inside/outside determination is wrong
2. **Distance normalization broken** - producing 0/1 extremes instead of smooth gradients around 0.5
3. **Edge coloring may be incorrect** - causing chaotic RGB channel assignments
4. **Quadratic Bezier distance uses sampling** - needs exact solution via cubic equation

## Phase 1: Setup Reference & Debug

### 1. Clone msdfgen Reference Repository

Clone the official msdfgen implementation for reference:

```bash
cd /Users/aaronmahlke/GIT/games/rift-engine
mkdir -p tmp
git clone https://github.com/Chlumsky/msdfgen.git tmp/msdfgen
```

**Key reference files:**
- `core/edge-coloring.cpp` - Edge coloring algorithm
- `core/edge-segments.cpp` - Signed distance calculations (lines 187-226 for Bezier)
- `core/equation-solver.cpp` - Cubic equation solver
- `core/SignedDistance.hpp` - Distance comparison logic

### 2. Add Debug Visualization

**File:** `rift-engine/src/text/font_baker.zig`

Add visualization helpers to output individual RGB channels separately after line 280.

## Phase 2: Fix Signed Distance Calculation

### 3. Fix Line Segment Signed Distance

**File:** `rift-engine/src/text/msdf_gen.zig` (lines 149-190)

Fix sign determination to be consistent with cross product orientation.

### 4. Fix Quadratic Bezier Signed Distance (CRITICAL)

**File:** `rift-engine/src/text/msdf_gen.zig` (lines 192-268)

Replace sampling approach with exact cubic equation solution.

## Phase 3: Fix Distance Normalization & Channel Assignment

### 5. Fix MSDF Point Calculation

**File:** `rift-engine/src/text/msdf_gen.zig` (lines 59-146)

Remove angle-based channel assignment, use edge colors only.

### 6. Verify Edge Color Helper Methods

**File:** `rift-engine/src/text/ttf_parser.zig`

Add hasRed/hasGreen/hasBlue helper methods.

## Phase 4: Verify Edge Coloring

### 7. Review Edge Coloring Algorithm

**File:** `rift-engine/src/text/edge_coloring.zig`

Add logging to verify color assignments.

## Phase 5: Test & Verify

### 8. Test with Simple Glyphs

Create integration test for single glyph validation.

### 9. Validate Output

After fixes, atlas should show:
- **Smooth gray gradients** (~128 at edges, lighter inside, darker outside)
- **RGB channels working together** (median of 3 produces clean edge)
- **Recognizable character shapes**

## Success Criteria

- Atlas shows smooth gray gradients, not chaotic colors
- Individual RGB channels show proper distance fields
- Test render shows crisp, anti-aliased text
- No inverted regions (black where should be white)

