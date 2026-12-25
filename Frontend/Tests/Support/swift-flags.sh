# Gemeinsame Übersetzer-Einstellungen aller Testskripte: dieselbe Nebenläufigkeit wie die App.
# Quelle: Build-Einstellungen in project.xcproj (SWIFT_VERSION 5, SWIFT_DEFAULT_ACTOR_ISOLATION MainActor,
# SWIFT_APPROACHABLE_CONCURRENCY YES = die ersten fünf Funktionen, SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY YES).
# `run-layout-rules.sh` prüft, dass die Projektwerte noch dazu passen.
SWIFT_FLAGS=(-swift-version 5 -default-isolation MainActor
  -enable-upcoming-feature DisableOutwardActorInference
  -enable-upcoming-feature GlobalActorIsolatedTypesUsability
  -enable-upcoming-feature InferIsolatedConformances
  -enable-upcoming-feature InferSendableFromCaptures
  -enable-upcoming-feature NonisolatedNonsendingByDefault
  -enable-upcoming-feature MemberImportVisibility)
