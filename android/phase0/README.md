# Phase 0 기술 계약

Phase 0는 Android 기능 구현 전에 모델·런타임·내부 분류의 계약을 고정하는 단계다. Phase 3에서 custom AAR 계약은 공식 QNN AAR 계약으로 대체되었다.

## 현재 상태

| 항목 | 상태 | 근거 |
| --- | --- | --- |
| 모델 해시·입출력·dtype | 완료 | `model-contract.json`, `verify_model_contract.py` |
| iOS 알고리즘 경계 계약 | 완료 | `golden/algorithm-contract.json` |
| QNN 런타임 잠금 | 완료 | `model-contract.json`, 버전 카탈로그 |
| 내부 캐릭터 분류 계약 | 완료 | `ADR-0002-internal-character-classification.md` |
| ObjectBox 영속성 계약 | 완료 | `ADR-0003-objectbox-persistence.md` |
| 라이선스 검토 | 완료 | `LICENSE_DISTRIBUTION_DECISION.md`; 공개 배포 차단 |

## 모델 계약 검증

모델은 계획대로 `ios/AnimeAlbum/Resources/Models`만 사용한다. 별도 Android 복사본은 만들지 않는다.

```sh
python3 -m pip install --target /tmp/animekit-onnx-contract -r phase0/requirements-model-contract.txt
PYTHONPATH=/tmp/animekit-onnx-contract python3 scripts/phase0/verify_model_contract.py --require-onnx
```

## QNN AAR 계약

`com.microsoft.onnxruntime:onnxruntime-android-qnn:1.26.0`을 사용한다. 이 공식 AAR은 `com.qualcomm.qti:qnn-runtime:2.42.0`을 전이 의존성으로 제공한다. 별도 ORT checkout, QAIRT SDK 또는 custom AAR 빌드는 필요하지 않다.

arm64-v8a에서 각 모델은 `backend_type=gpu`와 `session.disable_cpu_ep_fallback=1`로 QNN 전체 그래프 할당을 먼저 시도한다. 등록, 그래프 할당 또는 워밍업 실패 시 해당 모델만 새 CPU session으로 교체하고 typed 원인을 진단 상태에 보존한다. [공식 QNN AAR](https://central.sonatype.com/artifact/com.microsoft.onnxruntime/onnxruntime-android-qnn/1.26.0), [QNN Execution Provider](https://onnxruntime.ai/docs/execution-providers/QNN-ExecutionProvider.html)

native PDQ 빌드는 다음 Android SDK 도구 버전을 사용한다.

```sh
sdkmanager "ndk;29.0.14206865" "cmake;3.31.6"
```

## 종료 조건

다음 저장소 내부 조건으로 Phase 0를 종료한다.

1. `verify_model_contract.py --require-onnx`가 세 모델의 바이트와 graph 계약을 검증한다.
2. 공식 ORT/QNN artifact, NDK, CMake와 ABI가 모델 계약 및 Gradle 설정에 고정된다.
3. Android ML·내부 분류 구현이 따라야 할 알고리즘 허용 기준, 단일 원본 정책과 ObjectBox 영속성 계약이 문서화된다.
4. 모델·PDQ·런타임의 배포 가능 여부가 판정된다.
5. `assembleDebug`, `testDebugUnitTest`, `lintDebug`, `assembleDebugAndroidTest`가 통과한다.

이 종료 조건은 아직 존재하지 않는 ML 추론이나 분석 파이프라인이 동작한다고 증명하지 않는다. 해당 기능은 Phase 3과 Phase 4에서 구현한 뒤 그 코드에 대한 자동화 테스트로 검증한다.
