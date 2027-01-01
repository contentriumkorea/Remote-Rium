## Remote Rium 0.8.17

영상이 재생되는 작은 창 옆에서 글자를 읽을 때, 움직이지 않는 부분의 선명도를 유지합니다.

### 달라진 점

- 양쪽이 지원하면 움직임이 계속되는 영역만 H.264 또는 HEVC로 압축합니다. 영역이 바뀌거나 화면 전체가 움직이면 전체 전송으로 돌아갑니다.
- 재생이 멈추면 같은 위치를 원래 해상도로 다시 채웁니다. 화면 배율과 포인터 위치를 유지합니다.
- 4K 합성 화면에서 960×544 크기의 영역을 32번 갱신할 때 압축하는 픽셀 수가 약 94% 줄었습니다. 작은 창 하나가 움직인 조건의 측정값입니다.
- 데스크톱은 양쪽을 0.8.17 이상으로 업데이트하세요. 휴대폰은 화면을 보내는 컴퓨터를 업데이트한 뒤 페이지를 다시 여세요.

### 연결과 입력

- Mac과 Windows에서는 양쪽 앱을 열고 Tailscale 기기 목록에서 컴퓨터를 선택하세요. Remote Rium에 따로 로그인할 필요가 없습니다.
- 휴대폰에서는 Tailscale에 연결한 뒤 **모바일 연결**에서 안내하는 링크나 QR을 여세요. 포트 없는 HTTPS를 켜면 해당 이름으로 화면과 입력이 함께 연결됩니다.
- 일반 입력은 바로 쓸 수 있습니다. 데스크톱에서 **Ctrl + Shift + I**를 누르면 커맨드 모드가 켜지고, 다시 누르면 꺼집니다.
- 화면을 더 크게 보려면 **원격 화면 배율**을 열고 **원본 크기**를 선택하세요.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.17/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.17/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

Mac에서 H.264와 HEVC로 합성 4K 화면의 일부를 갱신했습니다. WebKit과 Chromium에서 영역 위치와 주변 글자, 전체 영상으로 복귀하는 동작을 확인했습니다. Swift와 .NET의 송수신 네 조합에서 입력을 누른 채 영상 패킷이 전달되는지 검사했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.17/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.17/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.17/SHA256SUMS.txt)
