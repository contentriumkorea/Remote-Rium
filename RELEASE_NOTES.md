## Remote Rium 0.8.2

휴대폰에서 Tailscale을 연결하고 주소를 열면 원격 화면이 바로 나옵니다. **컴퓨터의 모바일 연결**에서 표시된 주소를 복사하거나 QR 코드를 스캔하세요.

### 달라진 점

- 컴퓨터에서 **포트 없는 HTTPS 주소 사용**을 켜면 화면과 입력도 HTTPS 주소를 통해 연결합니다. 숫자 주소가 표시되면 `http://` 뒤에 Tailscale IP만 입력해도 같은 화면이 열립니다.
- 기존 47831 주소는 그대로 동작합니다. 다른 프로그램에서 사용하는 포트와 설정은 유지합니다.
- 브라우저의 자동 재생 제한이 있어도 화면이 먼저 열리고 첫 터치로 소리 재생을 시작합니다. 미리보기와 외부 사이트에서 열린 일부 링크는 **연결하기**를 누른 뒤 연결합니다.
- 기본 커서 모드에서 한 손가락으로 이동하고 탭해서 클릭하세요. 두 손가락 탭은 우클릭입니다. 화면 위에서 **직접 터치**로 전환할 수 있습니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.2/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.2/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

합성 4K 화면과 로컬 연결로 영상 압축, 정지 화면 복구, 단축키와 모바일 제스처를 시험했습니다. 다른 실물 기기 사이의 재생 속도와 지연, Windows 실기 설치 및 휴대폰 브라우저는 확인이 필요합니다. [화질 비교 자료](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.2/BUILD.md#화질-비교)

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.2/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.2/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.2/SHA256SUMS.txt)
