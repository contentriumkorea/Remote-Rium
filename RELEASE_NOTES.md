## Remote Rium 0.8.3

GitHub에서 새 버전을 확인할 때 이전 목록이 남아 최신 버전을 놓치는 문제를 줄였습니다. 다운로드 진행률과 마지막 확인 시각이 표시되며, 취소한 뒤 다시 확인할 수 있습니다.

### 달라진 점

- Mac과 Windows가 매번 새로 발급한 시각을 붙여 서명된 업데이트 정보를 확인합니다. 기기 이름과 Tailscale 주소는 전송하지 않습니다.
- 네트워크 오류와 설치한 버전보다 오래된 배포 정보를 구분합니다. 자동 확인 중 일시적인 실패가 계속되면 2분, 10분, 60분 간격으로 재시도합니다.
- 내려받는 동안 진행률을 표시합니다. 취소하면 현재 설치본을 유지합니다. 원격 연결이 끝나기 전에는 재시작하지 않습니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.3/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.3/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

기존 0.8.2 공개 파일을 두 플랫폼의 업데이트 코드로 내려받아 서명, 파일 크기와 해시, 요청 취소, 진행률 및 같은 버전을 건너뛰는 처리를 검증했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.3/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.3/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.3/SHA256SUMS.txt)
