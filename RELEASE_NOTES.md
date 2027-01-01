## Remote Rium 0.8.20

Windows 키보드나 마우스가 보내는 뒤로, 앞으로, 새로고침, 중단 키를 원격 Mac의 브라우저에서 사용할 수 있습니다.

### 달라진 점

- Safari·Chrome·Edge·Firefox가 원격 Mac에서 맨 앞에 있을 때 전용 키를 단독으로 누르세요. 중단은 Esc에 해당하므로 열린 대화상자가 닫힐 수 있습니다.
- 마우스 버튼이나 다른 키와 함께 눌렀을 때는 단축키로 변환하지 않습니다. 길게 눌러도 같은 명령을 반복하지 않습니다.
- Windows에서 키 이름만 보내는 장치도 처리합니다. 키별 대응표에 조건이 있는 네 키를 △로 구분했습니다.

### 연결과 입력

- Mac과 Windows에서는 양쪽 앱을 열고 Tailscale 기기 목록에서 컴퓨터를 선택하세요. Remote Rium에 따로 로그인할 필요가 없습니다.
- 휴대폰에서는 Tailscale에 연결한 뒤 **모바일 연결**에서 안내하는 링크나 QR을 여세요. 포트 없는 HTTPS를 켜면 해당 이름으로 화면과 입력이 함께 연결됩니다.
- 일반 입력은 바로 쓸 수 있습니다. 데스크톱에서 **Ctrl + Shift + I**를 누르면 커맨드 모드가 켜지고, 다시 누르면 꺼집니다.
- 화면을 더 크게 보려면 **원격 화면 배율**을 열고 **원본 크기**를 선택하세요.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.20/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.20/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

Windows가 전용 키 이름과 코드를 보내는 두 경로를 확인했습니다. Mac 수신기는 모의 앱 7가지 상태에서 단축키, 반복 누름, 보조키, 마우스 버튼, 미지원 앱과 모바일 입력 거부를 이벤트 생성 단계까지 검사했습니다. 실제 브라우저별 명령 실행은 확인이 필요합니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.20/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.20/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.20/SHA256SUMS.txt)
