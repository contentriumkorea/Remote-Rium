## Remote Rium 0.8.19

Caps Lock을 길게 누르거나 첫 입력으로 사용했을 때 다음 글자의 대소문자가 잘못 바뀌는 문제를 고쳤습니다.

### 달라진 점

- 길게 누른 동안 들어오는 반복 신호를 건너뛰고, 키를 놓은 뒤 다시 누를 때만 잠금 상태를 바꿉니다.
- Windows에서 첫 입력이 Caps Lock이어도 누르기 전 상태를 기준으로 원격 입력을 시작합니다.
- 한영 전환에 Caps Lock을 사용하도록 설정한 경우에는 한 번만 전환합니다. 일반 글자 키를 길게 누르면 계속 입력됩니다.

### 연결과 입력

- Mac과 Windows에서는 양쪽 앱을 열고 Tailscale 기기 목록에서 컴퓨터를 선택하세요. Remote Rium에 따로 로그인할 필요가 없습니다.
- 휴대폰에서는 Tailscale에 연결한 뒤 **모바일 연결**에서 안내하는 링크나 QR을 여세요. 포트 없는 HTTPS를 켜면 해당 이름으로 화면과 입력이 함께 연결됩니다.
- 일반 입력은 바로 쓸 수 있습니다. 데스크톱에서 **Ctrl + Shift + I**를 누르면 커맨드 모드가 켜지고, 다시 누르면 꺼집니다.
- 화면을 더 크게 보려면 **원격 화면 배율**을 열고 **원본 크기**를 선택하세요.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.19/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.19/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

합성 키 입력으로 Caps Lock의 첫 누름, 길게 누름, 두 번째 누름, 한영 옵션, 보조키와 문자 반복, 연결 해제 시 입력 정리를 검사했습니다. 이 검사는 실제 키보드의 표시등이나 운영체제의 대소문자 설정을 바꾸지 않습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.19/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.19/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.19/SHA256SUMS.txt)
