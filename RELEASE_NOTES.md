## Remote Rium 0.8.1

4K 화면에서 작은 글자와 얇은 선이 뭉개지던 문제를 개선했습니다. **컴퓨터끼리 연결할 때는 양쪽 모두 업데이트하세요.** 휴대폰은 접속할 컴퓨터의 앱을 업데이트하고 기존 링크를 다시 열면 됩니다.

### 화면과 조작

- 3840×2160 화면을 원래 해상도로 보냅니다. 작은 변화는 해당 부분만 전송하고, 화면이 멈추면 글자와 색 선을 한 번 더 선명하게 표시합니다.
- 영상과 빠른 스크롤에는 지원되는 H.264 또는 HEVC를 사용합니다. 영상 압축을 사용할 수 없을 때는 이미지 전송으로 이어집니다.
- 휴대폰은 기본적으로 트랙패드처럼 동작합니다. 한 손가락으로 커서를 옮기고 탭하면 클릭합니다. 길게 눌러 끌면 드래그, 두 손가락 탭은 우클릭, 두 손가락을 나란히 밀면 스크롤입니다. 상단에서 **직접 터치**로 전환할 수 있습니다.
- 화면이 뜨면 키보드와 마우스가 작동합니다. **Ctrl + Shift + I**를 누르면 커맨드 모드가 켜지고 같은 키로 끌 수 있습니다. 빠르게 전환할 때 보조 키가 원격에 남는 문제와 Windows에서 Ctrl과 Shift를 누른 채 I만 다시 두드리면 모드가 꺼지지 않을 수 있던 문제를 수정했습니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.1/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.1/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

합성 4K 화면과 로컬 연결로 영상 압축, 정지 화면 복구, 단축키와 모바일 제스처를 시험했습니다. 다른 실물 기기 사이의 재생 속도와 지연, Windows 실기 설치 및 휴대폰 브라우저는 확인이 필요합니다. [화질 비교 자료](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.1/BUILD.md#화질-비교)

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.1/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.1/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.1/SHA256SUMS.txt)
