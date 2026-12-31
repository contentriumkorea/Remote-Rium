## Remote Rium 0.8.0

컴퓨터 목록을 한 줄에 한 대씩 보이도록 바꿨습니다. **연결 가능**을 선택해 바로 접속할 수 있는 컴퓨터만 보거나, **온라인**에서 Tailscale에 연결된 모든 기기를 확인하세요. 자주 쓰는 컴퓨터는 **ⓘ → 목록 상단에 고정 → 저장**을 눌러 두세요. 메뉴 막대와 작업 표시줄에서도 먼저 표시됩니다.

원격 화면이 열리면 바로 마우스를 움직이고 키보드로 입력할 수 있습니다. 시스템 단축키를 원격 컴퓨터로 보내려면 **Ctrl + Shift + I**로 커맨드 모드를 켜세요. 같은 키로 끈 뒤에도 일반 입력은 계속됩니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.0/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.0/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

### 바뀐 화면

- 시스템의 라이트 모드와 다크 모드를 따릅니다. 창을 좁히면 왼쪽의 필터가 상단으로 이동합니다.
- 컴퓨터 목록에서 **⌘F**를 누르고 이름이나 Tailscale 주소를 입력하세요. Windows에서는 **Ctrl + F**를 누릅니다. 방향키로 선택하고 Return 또는 Enter로 연결할 수 있습니다.
- `ㅍㅈㅅ`으로 편집실을 찾을 수 있습니다. 이름이 겹치거나 IP 주소를 일부만 입력하면 목록에서 직접 선택합니다.
- 기기 상태를 확인하는 동안 입력 중인 검색어와 선택한 행을 유지합니다. 응답이 느린 기기가 있어도 다른 컴퓨터의 상태를 계속 확인합니다.
- 수신 전용 기기는 따로 볼 수 있습니다. 이쪽에서 먼저 접속하려면 반대 방향으로도 Tailscale에서 공유되어 있어야 합니다.
- 첫 실행 권한 확인, 키보드와 마우스 설정, 입력 테스트, 모바일 연결 화면을 정리했습니다. 기존 수신·로그인 실행·업데이트 설정은 유지됩니다.

### 입력과 업데이트

- 원격 화면 바깥의 여백에서 커서가 화면 끝으로 튀던 문제를 고쳤습니다. 여백에서 드래그를 끝내도 마우스 버튼이 풀립니다.
- 일반 모드에서 일부 Windows 키보드가 한영·한자 키를 놓았다는 신호를 보내지 않아 다음 입력이 누락되던 문제를 수정했습니다.
- Mac 메뉴 막대와 Windows 알림 영역에 **업데이트 확인…**을 추가했습니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.0/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.0/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.0/SHA256SUMS.txt)
