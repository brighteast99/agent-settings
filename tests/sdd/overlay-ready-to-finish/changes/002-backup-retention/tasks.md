---
id: 002
plan: ./plan.md
status: approved   # draft | approved | done
analyze: passed
---

# 002: 백업을 하나만 유지 - 작업 목록

- [x] T-1 (D-1): 정리 단계를 최근 1개 유지로 바꿉니다.
  - 대상 파일: `src/backup.sh`
  - 완료 조건: 실행 후 백업 디렉터리에 최근 백업 하나만 남습니다.
  - 검증 방법: backup AC-3, backup AC-1
  - 선행 작업: 없음

## analyze 결과

| 점검 | 결과 | 내용 |
| --- | --- | --- |
| 추적 | 통과 | fixture에서 검토 완료 |
| 모순 | 통과 | fixture에서 검토 완료 |
| 요구사항 충돌 | 통과 | fixture에서 검토 완료 |
| 용어 | 통과 | fixture에서 검토 완료 |
| 남은 결정 | 통과 | fixture에서 검토 완료 |
| 범위 | 통과 | fixture에서 검토 완료 |

## 검수 결과

| AC | 결과 | 근거 |
| --- | --- | --- |
| backup AC-1 | 통과 | 실행 후 새 백업의 파일 목록이 `data/`와 같음 |
| backup AC-3 | 통과 | 1초 간격으로 세 번 실행 후 백업 디렉터리의 항목 수가 1 |
