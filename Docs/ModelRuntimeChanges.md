# Core ML 모델 런타임 변경 기록

이 문서는 detector와 CCIP embedding 모델의 Core ML 실행 경로를 조정하면서 확인한 문제, 적용한 해결책, 검증 결과를 기록한다. 수치는 Apple M4 개발 환경의 모델 단독 측정값이며 앱 전체 처리량과는 구분해야 한다.

## 최종 실행 정책

| 모델 | 모델 준비 | Core ML compute units | CPU EP fallback | 예상 배치 |
| --- | --- | --- | --- | --- |
| Head detector | ORT Basic 최적화 후 내부 FP16 변환, FP32 입출력 유지 | `CPUAndNeuralEngine` | 비활성화 | 단일 Core ML 파티션, Neural Engine |
| CCIP feature | ORT Basic 최적화 후 내부 FP16 변환, FP32 입출력 유지 | `CPUAndGPU` | 비활성화 | 전체 feature graph, GPU |
| CCIP metrics | 기존 FP32 모델 | `CPUAndNeuralEngine` | 비활성화 | Core ML 지원 범위에 따라 배치 |

모델 변환은 `Scripts/download-models.sh`에서 재현한다. 변환 도구 버전은 `onnx==1.22.0`, `onnxconverter-common==1.16.0`, `onnxruntime==1.27.0`으로 고정했고, 결과 파일의 SHA-256도 스크립트에서 검증한다.

## Detector 성능 저하 원인과 수정

첫 FP16 변환 결과에는 정적 anchor grid를 만드는 `Expand` 노드 6개가 남았다. 이 노드들은 Core ML이 받지 못해 CPU에서 실행됐고, 나머지 그래프도 Core ML 파티션 2개로 나뉘었다. 이 그래프 분할이 detector가 이전보다 느려진 직접 원인이었다.

FP16 변환 전에 ONNX Runtime의 Basic graph optimization을 실행해 정적 anchor grid를 constant-folding하도록 변경했다. 변환 스크립트는 `Expand`가 하나라도 남으면 실패하며, 최종 그래프는 CPU EP fallback을 끈 상태에서 단일 Core ML 파티션으로 실행된다.

모델 단독 warm inference는 기존 FP32 CPU 경로의 약 14.5~15.3 ms에서 최종 FP16 Neural Engine 경로의 약 2.7~3.2 ms로 줄었다. 세션 생성 비용은 약 863 ms였으며 warm inference 수치에 포함하지 않았다.

## CCIP embedding SIGSEGV 수정

원본 FP32 feature 모델을 `CPUAndGPU` MLProgram으로 실행하면 모든 연산이 GPU에 배치됐지만 첫 inference에서 exit code 139(SIGSEGV)가 발생했다. NeuralNetwork 형식으로 우회하면 크래시는 사라졌으나 그래프가 169개 파티션으로 분할되고 warm inference가 약 645~688 ms까지 느려졌다.

ORT Basic 최적화 뒤 내부 연산과 weight를 FP16으로 변환하고 앱과 맞닿는 입출력만 FP32로 유지했다. 이 모델은 CPU EP fallback을 끈 `CPUAndGPU` MLProgram에서 크래시 없이 전체 feature graph가 GPU에 배치된다. warm inference는 약 22.8~24.5 ms로, 기존 FP32 CPU Core ML 경로의 약 87 ms보다 약 3.4배 빨랐다. 첫 inference 약 168 ms와 세션 생성 약 1.25초는 warm 수치에서 제외했다.

## 앱 처리량 회귀와 전처리 수정

초당 약 50건이던 bounding-box 처리량이 약 5건으로 떨어진 주원인은 모델 실행이 아니라 Swift Debug 빌드의 픽셀 단위 NCHW 변환이었다. 클로저 기반 구현은 1장당 약 191.7 ms(약 5.2장/s)를 사용했다.

YOLO와 CCIP 전처리를 Accelerate/vImage의 planar float 변환으로 교체했고, 투명 이미지의 배경 초기화도 Swift 픽셀 루프 대신 `CGContext` fill로 바꿨다. 같은 집중 microbenchmark에서 NCHW 변환은 약 1.47 ms(약 680장/s), 배경 초기화는 약 13.15 ms에서 1.85 ms로 줄었다. 따라서 이 회귀를 기기 발열이나 throttling 문제로 취급하지 않는다.

## 수치 검증

- Detector FP32 대비 최종 FP16, synthetic random input: bbox MAE 약 0.317, 최대 오차 약 12.95; confidence MAE 약 0.0000035, 최대 오차 약 0.000051
- CCIP FP32 CPU 대비 FP16 GPU, 정규화 random input 5개: cosine similarity 0.99999964~0.99999988, relative L2 약 0.000849~0.00103, MAE 약 0.000456~0.000550
- vImage 전처리: YOLO channel 최대 오차 0, CCIP normalization 최대 오차 약 1.64e-7

Detector bbox 오차는 synthetic input 기준이다. 배포 전에는 대표 실제 이미지 세트로 검출 box, confidence threshold 통과 여부, NMS 결과를 회귀 검증해야 한다.

## 검증 및 재현

```sh
Scripts/download-models.sh
```

현재 변경은 ONNX checker, 변환 후 hash, Core ML 실제 session 실행, CPU EP fallback 비활성 상태, Swift syntax parse, shell syntax 및 Python syntax로 확인했다. 전체 Xcode build/test는 로컬 Xcode SDK와 설치된 Simulator runtime 버전 불일치 때문에 실행하지 못했으므로, 일치하는 Xcode 환경과 실제 대상 기기에서 최종 앱 처리량 및 Instruments의 Neural Engine/GPU track을 다시 확인해야 한다.
