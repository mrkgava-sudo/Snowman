# Snowman

A jailbreak tweak prototype for a small animated snowman that emerges from the Dynamic Island, reacts to device tilt, breaks into independent pieces, and reassembles piece by piece.

## Build

The project uses Theos. Run `make package` in a Theos environment, or trigger the **Build Snowman** GitHub Actions workflow.

The resulting Debian package is created in `packages/`.

## Current implementation

- SpringBoard overlay with touch pass-through
- CoreMotion tilt input
- Independent snowman-piece physics
- Delayed piece-by-piece reassembly
- No external runtime dependencies beyond UIKit and CoreMotion

This is an early prototype. Device testing is required to tune the overlay level, Dynamic Island alignment, and physics.
