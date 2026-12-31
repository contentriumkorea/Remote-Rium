## Remote Rium 0.8.15

커서나 작은 표시가 계속 움직여도 화면 전체의 글자가 흐린 채로 남지 않도록 4K 화질 복원을 개선했습니다.

### 달라진 점

- 커서처럼 작은 변경을 먼저 보내고 다음 전송 기회가 바로 오면 같은 화면의 배경 일부를 무손실로 복원합니다.
- 두 곳이 함께 바뀌면 남아 있는 변경을 먼저 보냅니다. 화면이 크게 바뀌거나 전송이 지연되면 추가 복원은 보류합니다.
- 이 개선은 화면을 보내는 컴퓨터에 적용됩니다. Mac 또는 Windows에서 수신용 앱을 업데이트하면 모바일에서도 사용할 수 있습니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.15/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.15/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

4K 글자 화면에서 22×19픽셀 영역을 17ms마다 180회 바꿨습니다. 다음 전송이 3ms 뒤 가능한 합성 조건에서 변경 180회를 모두 전송하고 배경 2,160행을 복원했습니다. Mac에서 재조립한 화면의 모든 픽셀이 일치했고 .NET에서도 동일한 전송 순서를 확인했습니다. 실기 네트워크 속도는 별도 측정이 필요합니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.15/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.15/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.15/SHA256SUMS.txt)
