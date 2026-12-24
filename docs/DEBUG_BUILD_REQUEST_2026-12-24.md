# Debug APK rebuild

Requested 2026-12-24. Rebuild the optimized branch using the existing push-triggered Android workflow. Preserve original signing configuration. Firebase and Maps configuration must be injected only through existing private build secrets; if absent, the debug APK is not an end-to-end cloud-verified build. No paid external browser automation.
