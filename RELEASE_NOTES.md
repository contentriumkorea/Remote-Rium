## Remote Rium 0.8.10

4K 화면에서 서로 멀리 떨어진 두 곳만 바뀌면, 이미 선명해진 글자를 그대로 두고 바뀐 곳만 갱신합니다.

### 달라진 점

- 커서와 반대쪽의 작은 상태 표시처럼 동시에 바뀐 두 영역은 조건이 맞을 때 PNG 두 장으로 전송합니다. Mac과 Windows에서 같은 규칙을 사용합니다.
- 뒤쪽 영역을 보내기 전에 새 화면이 들어오면 최신 픽셀을 사용합니다. 변경이 멎어도 남은 영역을 보냅니다.
- 한글과 가는 색 선을 넣은 4K 합성 장면에서 반대쪽 두 표시를 바꿨을 때 전체 JPEG 2,747,852바이트 대신 PNG 두 장 715바이트를 전송했고, 복원한 전체 화면이 원본과 일치했습니다. 전송량은 장면에 따라 달라집니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.10/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.10/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

8,294,400픽셀을 비교하고, 연속 변화와 화면 회전, 빠른 영상 전환 및 불규칙한 변경 512회를 검사했습니다. Windows의 영역 계산과 WebKit·Chromium의 두 번째 영역 표시도 확인했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.10/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.10/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.10/SHA256SUMS.txt)
