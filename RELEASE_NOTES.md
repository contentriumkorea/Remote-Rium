## Remote Rium 0.8.24

4K 화면의 작은 창에서 영상을 볼 때 알림이나 커서가 여러 곳에서 함께 바뀌어도 주변 글자가 흐려지는 일을 줄였습니다.

### 달라진 점

- 재생 중인 영상 창과 떨어진 작은 변경을 최대 세 곳까지 따로 갱신합니다. 다른 부분을 다시 압축하는 횟수가 줄어듭니다.
- 전송이 밀리면 먼저 기다린 위치부터 최신 화면을 가져옵니다. 사라진 표시도 원래 자리에서 지웁니다.
- Mac과 Windows의 송신에 같은 기준을 적용합니다. 컴퓨터에서 이 기능을 쓰려면 보내는 쪽을 0.8.24, 보는 쪽을 0.8.17 이상으로 업데이트하세요. 모바일은 호스트를 업데이트하고 주소를 다시 여세요.

### 연결과 입력

- Mac과 Windows에서는 양쪽 앱을 열고 Tailscale 기기 목록에서 컴퓨터를 선택하세요. Remote Rium에 따로 로그인할 필요가 없습니다.
- 휴대폰에서는 Tailscale에 연결한 뒤 **모바일 연결**에서 안내하는 링크나 QR을 여세요. 포트 없는 HTTPS를 켜면 해당 이름으로 화면과 입력이 함께 연결됩니다.
- 일반 입력은 바로 쓸 수 있습니다. 데스크톱에서 **Ctrl + Shift + I**를 누르면 커맨드 모드가 켜지고, 다시 누르면 꺼집니다.
- 화면을 더 크게 보려면 **원격 화면 배율**을 열고 **원본 크기**를 선택하세요.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.24/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.24/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

합성 화면에서 H.264와 HEVC의 영역별 전송을 확인했습니다. WebKit과 Chromium에서 세 곳의 표시가 따로 나타나고 사라지는 동안 재생이 유지됐습니다. 지연과 화면 정지를 섞은 420단계 시험으로 누락 여부도 점검했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.24/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.24/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.24/SHA256SUMS.txt)
