## Remote Rium 0.8.9

휴대폰이나 태블릿에 마우스를 연결해 Remote Rium 링크를 열었을 때, 버튼을 겹쳐 눌러도 각각의 누름과 해제를 원격 컴퓨터에 보냅니다.

### 달라진 점

- 왼쪽과 오른쪽을 누른 채 드래그하다가 한쪽을 먼저 놓아도 다른 버튼은 계속 눌려 있습니다. 브라우저가 전달하는 가운데·뒤로·앞으로 버튼도 구분합니다.
- 마우스로 더블 클릭하면 두 번째 누름과 해제에 모두 클릭 횟수를 보냅니다. 다른 위치에서 클릭하거나 드래그한 뒤에는 새로 셉니다.
- 마우스를 누른 채 창을 전환하거나 연결을 종료해도 버튼이 풀립니다. 원격 화면 여백에서 시작한 드래그는 무시합니다.
- 펜으로 드래그하는 동안 손가락이 닿아도 동작을 유지합니다. 브라우저가 지우개 버튼만 보낸 경우 왼쪽 클릭으로 바꾸지 않습니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.9/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.9/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

Chromium의 마우스 입력과 WebKit의 포인터 이벤트로 동시 누름, 더블 클릭과 종료를 재현했습니다. Mac과 Windows 수신 코드 양쪽에서 더블 클릭 횟수와 마지막 두 버튼의 해제 순서를 확인했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.9/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.9/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.9/SHA256SUMS.txt)
