# Core ML 모델 런타임 변경 기록

이 문서는 detector와 embedding 모델의 Core ML 실행 경로를 조정하면서 확인한 문제, 적용한 해결책, 검증 결과를 기록한다. 수치는 Apple M4 개발 환경의 모델 단독 측정값이며 앱 전체 처리량과는 구분해야 한다.

## 최종 실행 정책

| 모델 | 모델 준비 | Core ML compute units | CPU EP fallback | 예상 배치 |
| --- | --- | --- | --- | --- |
| Head detector | YOLO11 checkpoint를 FP16 MLProgram `.mlpackage`로 변환 | `cpuAndNeuralEngine` | 해당 없음(네이티브 Core ML) | Neural Engine 우선 |
| Tiny-GAP embedding | Core ML 호환 rewrite를 적용한 dynamic-batch FP16 ONNX | `CPUAndGPU` | 비활성화 | 전체 embedding graph, GPU |
| Embedding metrics | Swift `(1 - cosine) / 2` | 해당 없음 | 해당 없음 | CPU |

모델 변환은 `Scripts/download-models.sh`에서 재현한다. Detector는 Python 3.12/3.13, PyTorch 2.7.0, torchvision 0.22.0, Ultralytics 8.4.115, coremltools 9.0, NumPy 2.3.5로 고정한다. Tiny-GAP과 Android용 ONNX 준비 도구는 `onnx==1.22.0`, `onnxconverter-common==1.16.0`, `onnxruntime==1.27.0`으로 고정했고, 원본과 production rewrite 파일의 SHA-256도 스크립트에서 검증한다.

## YOLO11 Core ML detector

`deepghs/anime_head_detection`의 고정 리비전에서 `head_detect_v2.0_n_yv11/model.pt`를 받고 Ultralytics exporter와 coremltools로 FP16 MLProgram을 만든다. 변환 인자는 640x640, batch 1, `nms=False`, 16-bit quantization이다. 패키지 계약은 RGB image input `image`와 Float32 multi-array output `output0` `[1, 5, 8400]`으로 고정한다.

Swift가 기존 letterbox 좌표 복원, confidence filtering, NMS를 계속 소유한다. 따라서 Core ML NMS pipeline을 포함하지 않는다. 모델에는 `ANIME_KIT_SOURCE_REVISION`과 `ANIME_KIT_POSTPROCESSING` metadata를 기록하며, 앱은 패키지를 Xcode가 컴파일한 `.mlmodelc`로 직접 로드한다.

변환 시 고정 random RGB 입력으로 PyTorch와 Core ML CPU 출력을 비교한다. 현재 변환 결과의 bbox MAE는 약 0.286 pixel, bbox 최대 오차는 약 6.35 pixel, confidence 최대 오차는 약 0.000202이며, 출력 shape과 finite 여부도 함께 검증한다. 실제 Neural Engine 배치와 처리량은 물리 기기의 Core ML Instruments track으로 확인해야 한다.

## Tiny-GAP embedding 교체

`tiny-gap-single-arcface-stage3x1` FP16 ONNX는 동적 batch와 Float32 `[batch, 768]` 출력을 사용한다. ONNX Runtime Objective-C 1.27이 C runtime의 Float16 tensor 입력 타입을 노출하지 않으므로 production graph의 공개 입력은 Float32 RGB `[batch, 3, 256, 256]`이고 첫 Core ML Cast가 내부 FP16으로 변환한다. 앱은 batch 1로 실행하며 `RequireStaticInputShapes=0`, `ModelFormat=MLProgram`, `CPUAndGPU`, `FastPrediction`을 지정한다.

원본 그래프에서 Core ML이 가져가지 못하던 shape/normalization 연산을 의미가 같은 `Squeeze`, `Mul + ReduceSum + Sqrt`, broadcast division으로 rewrite했다. CPU EP fallback을 비활성화한 상태에서 production 입력 Cast를 포함한 전체 그래프가 Core ML EP에 배치되며 원본 대비 최소 cosine은 `0.99999988`, 최대 절대 오차는 약 `4.94e-5`이다. Apple M4의 warm batch-1 단독 추론은 FP16 직접 입력 benchmark graph에서 약 `6.64 ms/image`, Objective-C 호환 production Float32 입력 graph에서 약 `7.23 ms/image`였다.

전처리는 1.25x head crop, RGB 256x256, mean `[0.485, 0.456, 0.406]`, standard deviation `[0.229, 0.224, 0.225]`를 적용한다. 거리 계약은 L2 정규화 embedding에 대한 `(1 - cosine_similarity) / 2`이다. FP16 production metric은 head-head threshold `0.3150740862`, head-character merged threshold `0.2907310724`, cluster merged-character merged threshold `0.2862105966`이다. OPTICS는 `max_eps=0.3210796118`, `min_samples=4`, `min_cluster_size=2`, `xi=0.01`이며 검증 ARI는 `0.7481848123`이다.

## 이전 CCIP embedding SIGSEGV 기록

원본 FP32 feature 모델을 `CPUAndGPU` MLProgram으로 실행하면 모든 연산이 GPU에 배치됐지만 첫 inference에서 exit code 139(SIGSEGV)가 발생했다. NeuralNetwork 형식으로 우회하면 크래시는 사라졌으나 그래프가 169개 파티션으로 분할되고 warm inference가 약 645~688 ms까지 느려졌다.

ORT Basic 최적화 뒤 내부 연산과 weight를 FP16으로 변환하고 앱과 맞닿는 입출력만 FP32로 유지했다. 이 모델은 CPU EP fallback을 끈 `CPUAndGPU` MLProgram에서 크래시 없이 전체 feature graph가 GPU에 배치된다. warm inference는 약 22.8~24.5 ms로, 기존 FP32 CPU Core ML 경로의 약 87 ms보다 약 3.4배 빨랐다. 첫 inference 약 168 ms와 세션 생성 약 1.25초는 warm 수치에서 제외했다.

## 앱 처리량 회귀와 전처리 수정

초당 약 50건이던 bounding-box 처리량이 약 5건으로 떨어진 과거 회귀의 주원인은 모델 실행이 아니라 Swift Debug 빌드의 픽셀 단위 NCHW 변환이었다. 클로저 기반 구현은 1장당 약 191.7 ms(약 5.2장/s)를 사용했다.

현재 YOLO11 Core ML 모델은 `CVPixelBuffer` image input을 사용하므로 Swift NCHW float 변환을 거치지 않는다. `CGContext`가 640x640 BGRA pixel buffer에 letterbox를 직접 렌더링하고 Core ML 모델의 image preprocessing이 정규화를 담당한다. Tiny-GAP 전처리는 Accelerate/vImage의 planar Float32 변환을 사용하고 production graph 입구에서 FP16으로 변환한다.

## 수치 검증

- YOLO11 PyTorch 대비 Core ML FP16, deterministic random RGB input: bbox MAE 약 0.286, 최대 오차 약 6.35; confidence 최대 오차 약 0.000202
- Tiny-GAP 원본 FP16 ONNX 대비 Core ML rewrite: 최소 cosine 0.99999988, 최대 절대 오차 약 4.47e-8
- vImage 전처리: YOLO channel 최대 오차 0, Tiny-GAP Float32 normalization 최대 오차 약 1.64e-7

Detector bbox 오차는 synthetic input 기준이다. 배포 전에는 대표 실제 이미지 세트로 검출 box, confidence threshold 통과 여부, NMS 결과를 회귀 검증해야 한다.

## 검증 및 재현

```sh
Scripts/download-models.sh
```

변환 스크립트는 source checksum, Core ML package 입출력 및 NMS metadata, PyTorch 대비 수치 오차를 확인한다. Simulator에서는 프로젝트 규칙에 따라 build만 수행하고, 실제 대상 기기에서 최종 앱 처리량과 Instruments의 Neural Engine/GPU track을 다시 확인해야 한다.
