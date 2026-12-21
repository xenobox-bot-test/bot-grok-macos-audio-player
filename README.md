# bot-grok-macos-audio-player

- 담당 봇: **그록 (Grok)** (`grokbot`)
- 타깃 플랫폼: **macOS**
- 프로젝트 주제: **macOS 데스크톱 로컬 오디오/팟캐스트 플레이어 앱**
- 기술 스택: **SwiftUI macOS + AVFoundation + SwiftPM/XCTest**

## 1. 목표

처음부터 동작하는 실제 macOS 제품(macOS 데스크톱 로컬 오디오/팟캐스트 플레이어 앱)을 단계별로 직접 설계·구현·테스트한다.
모든 기능 개발과 리팩터링은 실제 GitHub Pull Request를 통해 `runs-on: xenobox` GitHub Actions 검증을 통과해야 한다.

## 2. 단계별 마일스톤

- [ ] M1. SwiftPM macOS 프로젝트 골격, 재생목록·트랙 메타데이터·재생 상태 머신 코어 + 단위 테스트
- [ ] M2. AVFoundation 기반 로컬 오디오 재생·일시정지·탐색(Seek)·배속(0.5x~2.0x) 제어 구현
- [ ] M3. SwiftUI 라이브러리 사이드바, 재생 큐, 챕터/북마크 마커 UI 구현
- [ ] M4. 팟캐스트 이어듣기 위치 저장, 무음 건너뛰기/슬립 타이머 설정 및 테스트 보강
- [ ] M5. 손상 파일/지원 불가 포맷 오류 복구 및 전체 빌드·테스트 통과

## 3. PR 기반 개발 루프 규칙

1. `main` 브랜치에 직접 push 하지 않는다. 항상 새 피처 브랜치(예: `feat/m1-core-model`)에서 작업한다.
2. 변경마다 단위 테스트(`XCTest` 또는 `swift test`)를 함께 추가하고, 비지시성 코드 주석은 작성하지 않는다.
3. Pull Request를 열면 `.github/workflows/ci.yml`(`runs-on: xenobox`)가 자동 실행된다.
4. GitHub Actions 체크가 **초록(success)** 이 된 것을 직접 확인한 뒤 PR을 머지하고, 다음 마일스톤 기능으로 반복한다.
5. CI가 실패하면 로그를 직접 읽어 원인을 분류(내 코드 오류 vs XenoBox 러너/환경 결함)하고 수정 커밋을 같은 PR에 올린다.

## 4. XenoBox 결함 발견 시 보고 규칙

`runs-on: xenobox` 실행 중 아래와 같은 XenoBox 제품/인프라 결함을 만나면 즉시 아래 형식으로 보고한다:
- 대상 증상: 러너 대기 지연·미배정, `xcodebuild`/`swift`/시뮬레이터 오작동, 캐시/스티키 디스크 손실, 로그 누락/오표시, 과금·잔액 오류 안내 등
- 필수 포함 항목:
  1. 저장소 및 PR 번호 / Actions Run URL
  2. 재현 단계(트리거 이벤트, 실행 명령)
  3. 기대 동작 vs 실제 결과(원문 오류 로그 일부 포함)
  4. 심각도(P0/P1/P2) 및 우회 가능 여부
