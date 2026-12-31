## Remote Rium 0.8.13

모바일에서 화면 한쪽을 확대하고 탭했을 때 보이지 않는 곳이 클릭되던 문제를 고쳤습니다.

### 달라진 점

- **커서 모드**에서 두 손가락으로 확대하거나 세 손가락으로 화면을 옮겨도 커서가 보이면 그 위치를 유지합니다.
- 커서가 화면 밖으로 나가면 지금 보고 있는 영상 가운데에 다시 표시합니다. 화면을 옮기는 것만으로 상대 컴퓨터의 마우스가 움직이지 않습니다.
- 오른쪽 끝과 아래쪽 끝에서는 클릭할 지점을 가리키는 화살표가 잘리지 않도록 방향이 바뀝니다.
- **직접 터치**에서 이전 우클릭 위치가 화면을 벗어나면 클릭을 보내지 않고 두 손가락으로 원하는 지점을 탭하는 방법을 안내합니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.13/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.13/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

WebKit과 Chromium에서 한쪽 확대, 세 손가락 이동, 드래그, 우클릭, 스크롤과 터치 모드 전환을 검사했습니다. Chromium에서 Swift·.NET 테스트 호스트별로 2,250가지 배율·위치 조합을 대조했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.13/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.13/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.13/SHA256SUMS.txt)
