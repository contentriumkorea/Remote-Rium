## Remote Rium 0.8.7

컴퓨터 목록에서 지금 연결할 대상과 이 컴퓨터를 공유받은 기기를 구분합니다. 수신 전용 기기만 보여도 필요한 조치를 바로 확인할 수 있습니다.

### 달라진 점

- 연결할 수 있는 컴퓨터를 위에 표시합니다. 수신 전용 기기는 별도로 모아 두고 그 안에서 고정한 기기를 먼저 보여줍니다.
- 수신 전용 기기나 ‘연결 방법’을 누르면 Tailscale의 공유 방향, 상대 컴퓨터 수신 상태와 목록을 새로 확인하는 방법이 열립니다. 공유 설정은 그대로 둡니다.
- 검색창에 포트가 없는 숫자 주소나 HTTPS 링크를 넣어도 목록에서 바로 찾습니다. 주소로 연결할 때는 목록의 한 기기에 정확히 일치해야 합니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.7/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.7/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

한쪽으로만 공유된 기기 7대, 혼합 목록, 91대 목록과 작은 창에서 안내를 검사했습니다. 등록한 주소와 부분 주소, 별칭과 링크를 구분했고, 공유 방향이 바뀐 경우 사용자 선택 전에 연결하지 않는지 시험했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.7/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.7/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.7/SHA256SUMS.txt)
