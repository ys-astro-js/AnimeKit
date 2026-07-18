# Anime Album iOS PoC

An iOS 18+ SwiftUI proof of concept that detects anime heads, extracts CCIP embeddings, clusters characters locally, and links existing Photos assets into character albums.

## Implemented flow

- Full Photos access with either explicit selection or a newest-1,000 asset cap, using device-only originals
- YOLOv8 head detection, 10% crop padding, CCIP CAFormer-24 RandAug Pruned 384x384 preprocessing and 768D embeddings
- Exact CCIP distance matrix, OPTICS Xi clustering, medoid and official CCIP merge calculation
- Cluster naming, merge/split review, unresolved assignment, and later reclassification
- ObjectBox persistence with a 768D cosine HNSW index and exact top-five CCIP reranking
- Idempotent character-named album membership for multi-character photos
- Per-photo and `AnalysisRun` checkpoints, Photos change observation, and modification/deletion reconciliation

## Setup

1. Install full Xcode 16+, XcodeGen, CocoaPods, and Python 3 with pip.
2. Run `Scripts/bootstrap.sh` (or run the model download, XcodeGen, CocoaPods, and ObjectBox setup commands inside it manually).
3. Open `AnimeAlbum.xcworkspace` and run on a physical Neural Engine device.

The checked-in workspace already has the pods and generated ObjectBox schema wired into the Xcode project. Re-run the bootstrap script after changing ObjectBox entities or regenerating the Xcode project.

The app never uploads photos or embeddings. iCloud-only originals are skipped because Photos requests explicitly disable network access.

## Runtime verification

Use Product > Profile in Xcode, choose the Core ML template, record while analyzing 10-20 selected images, and inspect the overlapping Neural Engine track. The diagnostics tab shows the selected backend for each model, processed counts, checkpoints, and total analysis time. Detector and feature-model inputs are fixed to the dimensions used by the app so ONNX Runtime can compile each graph as one Core ML MLProgram partition. Runtime sessions prefer CPU + Neural Engine and explicitly disable ONNX Runtime CPU EP fallback; app initialization fails instead of silently executing unsupported model nodes on the CPU.

## Verification boundary

Source parsing, ObjectBox generation, ONNX structural checks, checksums, plist validation, and shell-script validation can run without a device. Numerical comparison against `dghs-imgutils`, Photos integration cases, a 1,000-image performance pass, and Neural Engine confirmation require full Xcode plus a physical iOS 18 device.

Review `AnimeAlbum/Resources/ModelLicenses.md` and `THIRD_PARTY_NOTICES.md` before distributing the app outside an internal PoC.
