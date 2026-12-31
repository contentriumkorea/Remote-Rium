## Remote Rium 0.8.12

휴대폰이나 태블릿에서 외부 키보드로 초안을 지울 때 삭제 키를 계속 누르고 있어도 원격 문서의 글자가 함께 지워지지 않습니다.

### 달라진 점

- **키보드**를 열고 빈 글자 입력칸을 선택하면 방향키, Backspace, Delete, Home, End, Page Up, Page Down을 원격 컴퓨터에서 쓸 수 있습니다.
- 쓰고 있는 글자가 있으면 입력칸에서 먼저 편집합니다. 모두 지운 뒤 원격 글자도 지우려면 삭제 키를 놓고 다시 누르세요.
- 한글을 조합하거나 보조키를 누른 동안에는 해당 키가 원격 편집을 시작하지 않습니다. 입력칸에서 벗어나면 이전 키의 자동 반복이 끊깁니다.
- 입력칸의 Return은 글자를 보냅니다. 원격에서 줄을 바꾸려면 화면의 **Enter** 버튼을 누르세요.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.12/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.12/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

WebKit과 Chromium을 Swift·.NET 테스트 호스트에 연결했습니다. 초안 삭제 후 이어지는 반복, 선택 영역 삭제, 한글 조합과 포커스 이동을 확인하고 원격 편집 키 10종의 누름과 해제 순서를 비교했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.12/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.12/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.12/SHA256SUMS.txt)
