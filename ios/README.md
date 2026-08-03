# AnimeKit for iOS

An iOS 18+ SwiftUI proof of concept that detects anime heads, extracts CCIP embeddings, clusters characters locally, and links existing Photos assets into character albums.

## Implemented flow

- Explicit selection for existing photos, plus a persisted cursor that only discovers photos created after the app's first launch
- YOLOv8 head detection, 10% crop padding, CCIP CAFormer-24 RandAug Pruned 384x384 preprocessing and 768D embeddings
- Exact CCIP distance matrix, OPTICS Xi clustering, medoid and official CCIP merge calculation
- Unresolved-only clustering with cluster-level character registration
- ObjectBox persistence with a 768D cosine HNSW index and exact top-five CCIP reranking
- Idempotent character-named album membership for multi-character photos
- Transactional per-photo checkpoints, Photos change observation, and modification/deletion reconciliation

## Setup

From the `ios/` directory:

1. Install full Xcode 26+, XcodeGen, CocoaPods, and Python 3 with pip.
2. Install `uv`, then run `./Scripts/bootstrap.sh` (or run the model preparation, B1 Core ML conversion, XcodeGen, CocoaPods, and ObjectBox setup commands inside it manually).
3. Open `AnimeKit.xcworkspace` and run on a physical Neural Engine device.

The checked-in workspace already has the pods and generated ObjectBox schema wired into the Xcode project. Re-run the bootstrap script after changing ObjectBox entities or regenerating the Xcode project.

The app never uploads photos or embeddings. iCloud-only originals are skipped because Photos requests explicitly disable network access.

## Runtime verification

Production runs detector and CCIP B1 on the ONNX Runtime Core ML path. The detector uses CPU + Neural Engine with CPU EP fallback disabled, and CCIP uses CPU + GPU. The pipeline keeps each photo in memory once and overlaps detector work with CCIP embedding work. Use Product > Profile in Xcode with the Core ML template to confirm detector Neural Engine activity and CCIP GPU activity on the target iPhone. See `Docs/ModelRuntimeChanges.md` for runtime details.

## Verification boundary

Source type-checking, ONNX checksums, Core ML package compilation, plist validation, and conversion-time numerical comparison can run without an iPhone. Photos integration cases, a 1,000-image performance pass, and Neural Engine/GPU activity confirmation require full Xcode plus a physical iOS 18 device.

Review `AnimeAlbum/Resources/ModelLicenses.md` and `THIRD_PARTY_NOTICES.md` before distributing the app outside an internal PoC.
