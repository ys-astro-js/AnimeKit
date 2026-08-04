# Phase 0 라이선스 배포 판정

- 판정일: 2026-08-03
- 판정: 내부 기술 검증만 허용, 공개 바이너리 배포 차단
- 성격: 엔지니어링 배포 게이트이며 법률 자문이 아니다.

## 모델

`deepghs/anime_head_detection`의 고정 리비전은 Hugging Face 메타데이터에서 MIT로 표시된다. 그러나 실제 배포 대상 detector ONNX에는 `author=Ultralytics`와 `license=AGPL-3.0 https://ultralytics.com/license`가 포함되어 있다. 저장소 메타데이터와 artifact 내부 고지가 충돌하므로, 권리 보유자의 명시적 설명 또는 법률 검토 없이 detector를 포함한 공개 앱을 배포하지 않는다. [고정 모델 저장소](https://huggingface.co/deepghs/anime_head_detection/tree/06604feee81983792a57c21081e539c0ae229833)

`deepghs/ccip_onnx`의 고정 리비전은 `openrail`로 표시되지만 저장소에 완전한 라이선스 원문이 포함되어 있지 않다. OpenRAIL이라는 계열명만으로 재배포 의무와 사용 제한을 확정할 수 없으므로, 원문 확보와 검토 전에는 CCIP 모델도 공개 배포하지 않는다. 해당 리비전에서 라이선스 메타데이터가 OpenRAIL로 바뀐 사실은 upstream commit에 남아 있다. [CCIP 라이선스 변경](https://huggingface.co/deepghs/ccip_onnx/commit/eb2acdd29af1703388d3d0c04221add322bc9110)

## 코드와 런타임

Meta PDQ 고정 소스는 BSD 조건으로 재배포할 수 있다. Android 배포물에는 저작권 고지, 조건, 면책 조항을 문서 또는 기타 배포 자료에 포함해야 하며 Meta/Facebook 이름을 홍보에 사용하면 안 된다. 원문은 `ios/ThirdParty/PDQ/pdq/cpp/LICENSE`에 고정되어 있다.

ONNX Runtime QNN AAR은 MIT로 배포되며 공식 Maven artifact가 Qualcomm `qnn-runtime:2.42.0`을 포함한다. QNN runtime POM의 라이선스 표기는 Qualcomm AI Hub Model License를 가리키므로, 공개 배포 전에 해당 바이너리의 실제 재배포 권리와 적용 조건을 별도로 승인받아야 한다. custom AAR이나 로컬 QAIRT SDK는 앱 빌드에 사용하지 않는다.

ObjectBox 소스는 Apache 2.0이지만 Android 앱에 포함되는 사전 빌드 native library에는 [ObjectBox Binary License](https://objectbox.io/0209-ob-binary-license/)가 적용된다. iOS와 동일한 core database 용도로 사용하며, 공개 배포 전 확정 dependency의 고지와 바이너리 라이선스 조건을 함께 검토한다.

## 공개 배포 해제 조건

다음 조건이 모두 충족되어야 이 판정을 변경할 수 있다.

1. detector artifact의 MIT/AGPL 충돌에 대한 서면 근거 확보
2. CCIP 고정 리비전에 적용되는 완전한 OpenRAIL 원문 확보와 의무 검토
3. 공식 Maven QNN Android runtime 바이너리 재배포 권리 확인
4. PDQ BSD 및 확정된 모델·런타임 고지를 Android 앱 배포 자료에 포함
5. ObjectBox Android binary license 조건과 필수 고지 확인

조건 충족 전 CI/CD는 내부 빌드까지만 허용해야 한다.
