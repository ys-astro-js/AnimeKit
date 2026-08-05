# Phase 3 — ML 및 알고리즘 포팅

## 구현됨

- iOS 모델 디렉터리를 Android asset 원본으로 연결하고 빌드 전 크기·SHA-256을 검증한다.
- 런타임 모델을 `noBackupFilesDir/ml-models/<sha256>/`에 원자적으로 설치한다.
- detector, feature, metrics별 독립 ORT session과 직렬 실행 경계를 제공한다.
- arm64 QNN GPU 전체 그래프 할당을 우선하고 모델별 QNN 부재·등록·그래프 할당·워밍업 실패를 typed CPU fallback으로 노출한다.
- Android와 CPU golden generator가 공유하는 half-pixel bilinear 계약으로 upright sRGB detector letterbox와 CCIP crop/normalization을 수행하고 YOLO decode/NMS를 구현한다.
- `DistanceMatrix`, `VectorMath`, medoid, mergeCCIP, OPTICS Xi predecessor correction와 noise singleton 변환을 구현한다.
- iOS에 고정된 Meta PDQ 소스를 CMake에서 직접 컴파일하는 JNI bridge와 complete-link 중복 그룹, keeper 규칙을 구현한다.
- 다중 머리 합성 fixture, 해시·생성 출처 manifest와 고정 버전 CPU golden generator를 추가한다.
- `AppContainer`에는 `InferenceEngine`을 lazy로만 주입하며 모델 준비나 분석을 자동 시작하지 않는다.

## 검증됨

- `assembleDebug`, `testDebugUnitTest`, `lintDebug`, `assembleDebugAndroidTest` 전체 빌드
- `:core:ml:testDebugUnitTest`의 21개 전처리·후처리·알고리즘·fallback 테스트
- CMake 3.31.6과 NDK 29.0.14206865를 사용한 arm64-v8a PDQ JNI 조립
- 모델 원본의 크기와 SHA-256
- 합성 fixture의 SHA-256과 생성 출처
- ONNX Runtime CPU 1.26.0, NumPy 2.5.1, Pillow 12.3.0과 `animekit-half-pixel-bilinear-v1`로 생성한 CPU pipeline golden JSON
- 전처리 차이를 배제한 고정 입력 텐서로 생성한 feature CPU backend golden JSON과 embedding cosine similarity `>= 0.999`
- CPU golden fixture의 detection 3개, production crop/normalization embedding cosine similarity `>= 0.999`, CCIP 거리·threshold decision, singleton cluster membership
- Android CPU golden instrumentation APK 조립과 fixture·golden asset 패키징
- app APK의 세 ONNX 모델, ORT/QNN 런타임, `libanimekit_pdq.so` 패키징
- QNN 부재·등록·그래프 할당·워밍업 실패의 모델별 CPU fallback 상태
- 전처리 channel/letterbox/crop/normalization, NMS 경계, CCIP/medoid/merge, OPTICS Xi, PDQ 거리·품질·complete-link·keeper 순수 알고리즘

## 남은 완료 조건

- arm64 실기기에서 CPU pipeline golden의 detection count·box·production embedding·threshold·cluster membership와 고정 입력 feature probe의 embedding cosine similarity `>= 0.999` 확인
- arm64 실기기 PDQ fixture와 QNN 등록·실행 확인

실기기 instrumentation 실행은 프로젝트 정책에 따라 사용자 검증 대상으로 남긴다. 저장소와 CI는 CMake `3.31.6`, NDK `29.0.14206865`를 고정한다.
