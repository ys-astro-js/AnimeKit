# Phase 0 기술 계약

Phase 0는 Android 기능 구현 전에 모델·런타임 빌드·내부 분류의 계약을 고정하는 단계다. 현재 Android 앱은 화면 골격만 있으며 ML 추론과 분석 파이프라인 구현이 없으므로 해당 런타임 동작을 이 단계의 검증 대상으로 간주하지 않는다.

## 현재 상태

| 항목 | 상태 | 근거 |
| --- | --- | --- |
| 모델 해시·입출력·dtype | 완료 | `model-contract.json`, `verify_model_contract.py` |
| iOS 알고리즘 경계 계약 | 완료 | `golden/algorithm-contract.json` |
| QNN 빌드 잠금 | 완료 | `qnn-build.lock`, `qnn-aar-build-settings.json` |
| 내부 캐릭터 분류 계약 | 완료 | `ADR-0002-internal-character-classification.md` |
| ObjectBox 영속성 계약 | 완료 | `ADR-0003-objectbox-persistence.md` |
| 라이선스 검토 | 완료 | `LICENSE_DISTRIBUTION_DECISION.md`; 공개 배포 차단 |

## 모델 계약 검증

모델은 계획대로 `ios/AnimeAlbum/Resources/Models`만 사용한다. 별도 Android 복사본은 만들지 않는다.

```sh
python3 -m pip install --target /tmp/animekit-onnx-contract -r phase0/requirements-model-contract.txt
PYTHONPATH=/tmp/animekit-onnx-contract python3 scripts/phase0/verify_model_contract.py --require-onnx
```

## QNN AAR 빌드 계약

ORT 1.27.0의 공식 Android QNN AAR 방식인 `--use_qnn=static_lib`를 사용한다. [ORT Android 빌드](https://onnxruntime.ai/docs/build/android.html), [QNN Execution Provider](https://onnxruntime.ai/docs/execution-providers/QNN-ExecutionProvider.html)

`build_qnn_aar.sh`는 이후 ML 구현에서 같은 입력으로 AAR을 만들기 위한 재현 절차다. Phase 0에서는 스크립트 구문과 잠금값만 검증하며 AAR 생성이나 QNN 실행 성공을 주장하지 않는다.

필요한 ORT checkout, QAIRT SDK, Android SDK/NDK가 준비된 환경에서는 다음과 같이 실행할 수 있다.

```sh
export ORT_SOURCE_DIR=/absolute/path/to/onnxruntime
export QAIRT_SDK_ROOT=/absolute/path/to/qairt
export ANDROID_HOME=/absolute/path/to/android-sdk
./scripts/phase0/build_qnn_aar.sh
```

스크립트는 ORT commit, QAIRT `sdk.yaml`, NDK revision, Android platform을 검사한 뒤에만 빌드를 시작한다. 출력 AAR과 SHA-256은 ignored `phase0/artifacts/`에 생성된다.

## 종료 조건

다음 저장소 내부 조건으로 Phase 0를 종료한다.

1. `verify_model_contract.py --require-onnx`가 세 모델의 바이트와 graph 계약을 검증한다.
2. ORT·QAIRT·NDK·ABI와 AAR 빌드 옵션이 잠금 파일에 고정된다.
3. Android ML·내부 분류 구현이 따라야 할 알고리즘 허용 기준, 단일 원본 정책과 ObjectBox 영속성 계약이 문서화된다.
4. 모델·PDQ·런타임의 배포 가능 여부가 판정된다.
5. `assembleDebug`, `testDebugUnitTest`, `lintDebug`, `assembleDebugAndroidTest`가 통과한다.

이 종료 조건은 아직 존재하지 않는 ML 추론이나 분석 파이프라인이 동작한다고 증명하지 않는다. 해당 기능은 Phase 3과 Phase 4에서 구현한 뒤 그 코드에 대한 자동화 테스트로 검증한다.
