## Remote Rium 0.8.26

영상을 보다가 다른 창을 열고 돌아와도, 영상은 계속 재생하면서 주변 글자를 다시 선명하게 표시합니다.

### 달라진 점

- 화면 전체가 바뀌면 넓은 영역을 먼저 보냅니다. 이후 같은 위치의 작은 창에서만 움직임이 이어지면 그 창만 영상으로 다시 전송합니다.
- 전송에 여유가 있으면 영상 밖을 작은 무손실 이미지로 나눠 복원합니다. 화면의 새 변경이 있거나 응답이 늦으면 복원을 미룹니다.
- 빠르게 창을 옮길 때는 영역 전환 횟수를 제한합니다. 표시 중인 화면의 크기와 입력 좌표는 그대로 유지됩니다.
- 화면을 보내는 컴퓨터를 0.8.26으로 업데이트하세요. 받는 컴퓨터는 0.8.17 이상이 필요합니다. 휴대폰에서는 기존 주소를 다시 여세요.

### 연결과 입력

- Mac과 Windows에서는 양쪽 앱을 열고 Tailscale 기기 목록에서 컴퓨터를 선택하세요. Remote Rium에 따로 로그인할 필요가 없습니다.
- 휴대폰에서는 Tailscale에 연결한 뒤 **모바일 연결**에서 안내하는 링크나 QR을 여세요. 포트 없는 HTTPS를 켜면 해당 이름으로 화면과 입력이 함께 연결됩니다.
- 일반 입력은 바로 쓸 수 있습니다. 데스크톱에서 **Ctrl + Shift + I**를 누르면 커맨드 모드가 켜지고, 다시 누르면 꺼집니다.
- 화면을 더 크게 보려면 **원격 화면 배율**을 열고 **원본 크기**를 선택하세요.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.26/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.26/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

4K 합성 화면에서 H.264와 HEVC로 전환과 복귀를 시험했습니다. 전송 여유를 가정한 조건에서 재생 중인 영역 밖의 7,772,160픽셀을 62조각으로 복원하고 원본과 비교했습니다. WebKit과 Chromium의 640×128 글자 표본이 원본과 일치했습니다. 네트워크 성능은 연결 상태와 화면 구성에 따라 달라집니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.26/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.26/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.26/SHA256SUMS.txt)
