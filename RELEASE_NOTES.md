## Remote Rium 0.8.11

노트북에서 4K 화면의 글자가 작게 보이면 원격 화면 배율을 올려 보세요. 상대 컴퓨터의 해상도와 앱 배율은 그대로 유지됩니다.

### 달라진 점

- Mac의 **보기** 메뉴 또는 메뉴 막대의 Remote Rium 아이콘에서 **원격 화면 배율**을 여세요. Windows는 작업 표시줄의 Remote Rium 아이콘을 우클릭합니다.
- 창에 맞춤, 1.5배, 2배, 원본 크기 중에서 선택할 수 있습니다. 새로 연결하면 창에 맞춤으로 시작합니다.
- 확대한 뒤 가장자리로 포인터를 옮기면 가려진 곳을 볼 수 있습니다. 창 크기를 바꿔도 보고 있던 곳을 유지하며, 드래그 도중에는 배율을 고정합니다.
- 원격 앱의 확대·축소 조작과 Ctrl + Shift + I는 그대로 사용할 수 있습니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.11/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.11/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

Mac의 메뉴와 화면 좌표를 WKWebView로 검사했습니다. Chromium에서 4K 화면의 네 가지 배율, 마우스·스크롤 위치, 가장자리 이동, 포인터 고정, 창 크기 변경 및 입력 종료를 확인했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.11/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.11/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.11/SHA256SUMS.txt)
