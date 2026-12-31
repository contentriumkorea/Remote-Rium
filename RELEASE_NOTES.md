## Remote Rium 0.8.14

모바일 브라우저에서 외부 마우스의 휠을 한 줄이나 한 페이지씩 돌려도 화면이 거의 움직이지 않던 문제를 고쳤습니다.

### 달라진 점

- 모바일과 Windows 앱이 줄 단위 스크롤을 Mac 앱과 같은 크기로 전달합니다. 트랙패드에서 온 작은 픽셀 이동은 소수점까지 유지합니다.
- 페이지 단위 스크롤은 보이는 영상의 가로 길이와 세로 길이를 따로 사용합니다. 화면을 둘러싼 여백과 확대해서 가려진 부분은 뺍니다.
- 가로 휠과 세로 휠을 함께 사용해도 각 방향을 유지합니다. 실제 문서에서 이동하는 거리는 원격 앱과 운영체제의 스크롤 설정에 따라 달라집니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.14/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.14/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

모바일 WebKit·Chromium과 Windows용 입력 코드에서 픽셀, 줄, 페이지 단위를 대조했습니다. Swift·.NET 테스트 호스트가 두 축을 모두 받는지 확인하고 실제 장치로 전송하지 않은 상태에서 Mac과 Windows용 이벤트의 크기와 부호를 검사했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.14/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.14/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.14/SHA256SUMS.txt)
