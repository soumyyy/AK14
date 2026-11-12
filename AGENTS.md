# Project instructions

## Terminal output

Prefer RTK for supported commands with noisy human-readable output, including `rtk git status`, `rtk git diff`, and `rtk rg`. Use ordinary commands for exact source inspection, machine-readable output, unsupported commands, or when filtering could hide needed evidence.

## Device verification

The owner prohibits simulator use. Never boot, launch, or run tests on an iOS Simulator. Use a connected physical iPhone for UI verification. macOS Swift package tests and iOS device-target builds remain appropriate.

Keep phone UI tests scoped to the seeded fixtures where possible. Do not interfere with the owner's active calls. A floating call window can cover app controls and invalidate coordinate-based test results.
