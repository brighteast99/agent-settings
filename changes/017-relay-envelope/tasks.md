---
id: 017
plan: ./plan.md
status: done   # draft | approved | done
analyze: passed   # pending | passed
---

# 017: 전달된 승인의 인식 - 작업 목록

- [x] T-1 (D-1, D-2, D-3): 감싸지 않은 전달을 봉투로 인식하고, 새 사용자 원문만 사용자 메시지로 기록합니다.
  - 대상 파일: `global/harness/scripts/agent-harness.sh`(`ENVELOPE_TEXT`, `is_envelope`, `envelope_text`, `on_user_prompt`)
  - 완료 조건: 반복된 인용과 다른 Claude의 글은 저장되지 않고, 새 사용자 원문이 없는 봉투는 기록을 남기지 않습니다.
  - 검증 방법: T-3의 사례(AC-36, AC-38).
  - 선행 작업: 없음
- [x] T-2 (D-4): 저장소 밖의 세션에서 원격 상태를 비교합니다.
  - 대상 파일: `global/harness/scripts/agent-harness.sh`(`on_user_prompt`, `approval_changes`, `decide_approval`)
  - 완료 조건: 새 브랜치의 push와, 이전에 확인한 저장소의 push는 승인대로 실행되고, 승인 뒤에 바뀐 원격 브랜치의 push는 보류됩니다.
  - 검증 방법: T-3의 사례(AC-39).
  - 선행 작업: 없음
- [x] T-3: 시험 사례를 추가하고, spec과 README를 갱신합니다.
  - 대상 파일: `tests/harness/run.sh`, `specs/approval-harness/spec.md`, `README.md`
  - 완료 조건: 전체 시험이 통과합니다.
  - 검증 방법: `bash tests/harness/run.sh`, `bash tests/install/run.sh`
  - 선행 작업: T-1, T-2

## analyze 결과

| 점검 | 결과 | 내용 |
| --- | --- | --- |
| 추적 | 통과 | FR-16은 D-1·D-2·D-3과 T-1, FR-8은 D-4와 T-2, AC-36·AC-38·AC-39는 T-3으로 이어집니다. |
| 모순 | 통과 | spec, README, plan이 새 사용자 원문이 없는 봉투를 사용자 메시지로 세지 않는다고 같게 정합니다. |
| 요구사항 충돌 | 통과 | 승인은 다음 사용자 메시지까지 유효하고 작업마다 한 번만 실행된다는 FR-3과 FR-7의 기준은 바뀌지 않습니다. |
| 남은 결정 | 통과 | Q-1은 결정 상태입니다. |

## 검수 결과

| AC | 결과 | 근거 |
| --- | --- | --- |
| approval-harness AC-36 | 통과 | 대체 검토자: `bash tests/harness/run.sh`의 사례. |
| approval-harness AC-38 | 통과 | 실제 검토자: 임시 저장소에 거절 상황을 재현해, 목록에 있는 브랜치의 push는 통과하고 목록에 없는 브랜치의 push는 보류되는 것을 확인했습니다. 인용 본문의 태그는 대체 검토자의 사례로 확인했습니다. |
| approval-harness AC-39 | 통과 | 대체 검토자의 사례. 새 브랜치의 push는 실제 검토자로도 확인했습니다. |
| 기존 AC | 통과 | Linux에서 `bash tests/harness/run.sh`, `bash tests/install/run.sh` 전체 통과. Windows와 실제 Remote Control 세션에서는 확인하지 못했습니다. |
