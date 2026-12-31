## Remote Rium 0.8.8

트랙패드에서 손을 뗐다가 다시 움직일 때 이전 동작이 남아 갑자기 확대되던 문제를 고쳤습니다.

### 달라진 점

- 손가락을 벌리거나 모으는 동안에만 같은 방향의 움직임을 합산합니다. 움직임을 반대로 바꾸거나 손을 떼면 이전 동작에서 남은 양은 지웁니다.
- 마우스 버튼과 키를 누른 상태에서도 확대·축소를 따로 처리합니다. Windows에서 누르고 있던 Ctrl이나 Mac에서 누른 확대·축소 키가 중간에 풀리지 않습니다.
- Windows 입력 테스트에서 터치패드 핀치는 확대·축소 방향으로 표시합니다. 실제 Ctrl 키와 휠은 각각의 입력으로 볼 수 있습니다. 휴대폰 핀치는 계속 휴대폰 화면만 확대합니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.8/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.8/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

두 수신 코드에서 5%씩 따로 실행한 두 동작과 한 번에 이어지는 입력, 방향 전환, 버튼과 보조키를 동시에 누른 상태 및 해제를 검사했습니다. Windows용 입력 테스트 화면은 Chromium에서 확인했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.8/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.8/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.8/SHA256SUMS.txt)
