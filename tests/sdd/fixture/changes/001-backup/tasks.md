---
id: 001
plan: ./plan.md
status: done   # draft | approved | done
---

# 001: 백업 기능 추가 - 작업 목록

- [x] T-1 (D-1, D-2): `src/backup.sh`를 작성합니다.
  - 대상 파일: `src/backup.sh`
  - 완료 조건: 실행하면 백업이 생기고, 10개를 넘는 백업은 지워집니다.
  - 검증 방법: backup AC-1, backup AC-2
  - 선행 작업: 없음

## 검수 결과

| AC | 결과 | 근거 |
| --- | --- | --- |
| backup AC-1 | 통과 | `bash src/backup.sh` 실행 후 새 백업의 파일 목록이 `data/`와 같음 |
| backup AC-2 | 통과 | 12번 실행, 모두 종료 코드 0 |
