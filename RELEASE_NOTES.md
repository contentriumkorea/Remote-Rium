## Remote Rium 0.8.16

4K에서 커서, 시계, 상태 표시 등이 함께 바뀌어도 글자와 가는 선의 선명도를 유지하도록 화면 전송을 개선했습니다.

### 달라진 점

- 멀리 떨어진 작은 변경을 최대 네 곳까지 구분합니다. 바뀌지 않은 부분은 그대로 두고 필요한 영역만 무손실 이미지로 보냅니다.
- 보내기 전에 화면이 다시 바뀌면 최신 화면을 사용합니다. 보낼 곳이 겹치거나 너무 크면 한 번에 더 넓은 영역을 갱신합니다.
- 같은 4K 합성 화면의 네 곳을 갱신할 때 전체 JPEG는 2,748,627바이트, 작은 PNG 네 장은 합쳐서 1,707바이트였습니다. 적용 후 8,294,400픽셀이 모두 원본과 일치했습니다. 실제 전송량은 화면 내용에 따라 다릅니다.
- 화면을 보내는 컴퓨터에 0.8.16을 설치해 주세요. 이미 설치한 기기는 메뉴에서 **업데이트 확인…**을 선택할 수 있습니다.

### 연결과 입력

- Mac과 Windows에서는 양쪽 앱을 열고 Tailscale 기기 목록에서 컴퓨터를 선택하세요. Remote Rium에 따로 로그인할 필요가 없습니다.
- 휴대폰에서는 Tailscale에 연결한 뒤 **모바일 연결**에서 안내하는 링크나 QR을 여세요. 포트 없는 HTTPS를 켜면 해당 이름으로 화면과 입력이 함께 연결됩니다.
- 일반 입력은 바로 쓸 수 있습니다. 데스크톱에서 **Ctrl + Shift + I**를 누르면 커맨드 모드가 켜지고, 다시 누르면 꺼집니다.
- 화면을 더 크게 보려면 **원격 화면 배율**을 열고 **원본 크기**를 선택하세요.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.16/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.16/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

Mac에서 합성 4K 화면을 다시 조립해 원본과 비교했습니다. WebKit과 Chromium으로 네 곳의 표시를 확인하고, Rust와 .NET에서 모서리, 다섯 곳 이상이 바뀔 때의 처리, 전송 순서와 화면 변경을 검사했습니다. 전송량은 화면 패킷 기준이며 인터넷 지연과 통신 부가 비용은 포함하지 않습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.16/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.16/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.16/SHA256SUMS.txt)
