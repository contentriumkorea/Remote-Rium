## Remote Rium 0.7.1

Mac에서 컴퓨터 목록 창을 닫은 뒤에도 메뉴 막대에서 연결을 기다립니다. 앱을 완전히 종료하려면 메뉴 막대에서 **Remote Rium 종료**를 선택하세요.

원격 화면이 열리면 바로 마우스를 움직이고 키보드로 입력할 수 있습니다. 시스템 단축키를 원격 컴퓨터로 보내려면 **Ctrl + Shift + I**로 커맨드 모드를 켜세요. 같은 키로 끈 뒤에도 일반 입력은 계속됩니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.7.1/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.7.1/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

### 0.7 버전의 설치와 입력

- 0.7.0에서 Mac의 마지막 창을 닫으면 수신까지 중단될 수 있던 문제를 고쳤습니다. Windows는 기존 기능을 유지하고 업데이트 버전을 맞췄습니다.
- Mac 앱이 스스로 복사하던 단계를 없앴습니다. 앱을 여러 번 열어도 설치 경로에서 한 프로세스만 실행합니다.
- 첫 실행 때 Tailscale 연결, 화면 기록, 손쉬운 사용을 한곳에서 확인합니다. 시스템 설정에서 권한을 허용하고 돌아오면 자동으로 상태를 갱신합니다.
- 기본 모드에서 마우스 이동, 클릭, 드래그, 휠, 키 입력을 전달합니다. 원격 창을 떠나면 눌려 있던 키와 버튼을 해제합니다.
- 화면에 맞게 원격 창을 넓히고, 레티나 픽셀과 원본 비율을 기준으로 16대9는 최대 2560×1440, 16대10은 최대 2560×1600으로 전송합니다. 두 컴퓨터를 모두 업데이트하세요.
- 신규 설치는 수신과 로그인 시 백그라운드 실행이 기본으로 켜집니다. 업데이트는 기존 선택을 유지합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.7.1/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.7.1/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.7.1/SHA256SUMS.txt)
