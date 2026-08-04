# QNN HTP/NPU 후속 작업

Phase 3 v1 경로는 FP16/FP32 모델을 변환 없이 실행하는 QNN GPU만 사용한다. HTP/NPU는 양자화, 지원 operator, 수치 허용 기준과 실제 기기 성능 자료가 필요하므로 현재 session factory에 분기나 fallback 후보로 추가하지 않는다.

Phase 10에서 별도 ADR로 다음을 검토한다.

- 고정 모델별 HTP 호환 변환 또는 QDQ 양자화 필요 여부
- CPU/QNN GPU 대비 detection, embedding, clustering 수치 비교
- Snapdragon 실기기의 처리량, 메모리, 발열과 전력
- HTP context cache와 배포 artifact/라이선스 영향
