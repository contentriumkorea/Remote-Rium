## Remote Rium 0.8.4

휴대폰을 가로로 돌려 키보드를 열 때 연결 종료 버튼이 가려지는 문제를 고쳤습니다. 확대해도 작업 중인 커서가 계속 보입니다.

### 달라진 점

- 주소창과 키보드를 제외한 실제 표시 영역에 맞춰 조작 버튼을 배치합니다. 공간이 좁으면 키보드와 연결 종료를 양옆에 둡니다.
- 가로와 세로를 바꿔도 전송하기 전의 글자가 남습니다. 화면이 아주 낮을 때는 키보드를 닫으면 숨은 도구를 다시 사용할 수 있습니다.
- 커서 모드에서 확대 버튼을 누르면 지금 가리키는 곳을 중심으로 확대합니다. 드래그 중 화면 크기가 바뀌면 마우스 버튼을 한 번 해제합니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.4/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.4/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

Mac에서 두 수신 코드와 WebKit 및 Chromium을 연결해 한글 입력, 가로·세로 전환, 화면 키보드가 차지한 영역, 커서를 기준으로 한 확대와 드래그 해제를 시험했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.4/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.4/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.4/SHA256SUMS.txt)
