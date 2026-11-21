---
id: 002
plan: ./plan.md
status: approved   # draft | approved | done
analyze: pending
---

# 002: 백업을 하나만 유지 - 작업 목록

- [ ] T-1 (D-1): 정리 단계를 최근 1개 유지로 바꿉니다.
  - 대상 파일: `src/backup.sh`
  - 완료 조건: 실행 후 백업 디렉터리에 최근 백업 하나만 남습니다.
  - 검증 방법: backup AC-3, backup AC-1
  - 선행 작업: 없음

- [ ] T-2 (D-2): 저장 위치를 backup/으로 지정합니다.
  - 대상 파일: src/backup.sh
  - 완료 조건: backup/에만 저장합니다.
  - 검증 방법: backup AC-4
  - 선행 작업: 없음

## analyze 결과

## 검수 결과
