## Remote Rium 0.8.6

복잡한 사진 옆의 글자도 화면이 멈추면 다시 선명해집니다. Mac과 Windows에서 화면을 보내는 방식을 함께 개선했습니다.

### 달라진 점

- 한쪽에 사진이 있어 가로로 나눈 이미지가 커지면 네 부분으로 나눠 글자가 있는 곳을 따로 복원합니다.
- 각 부분은 한 번씩만 검사하며 기존의 무손실 전송 한도를 유지합니다. 커서가 움직이면 커서 갱신이 먼저 전달됩니다.
- 새 영상이 시작되거나 화면 크기가 바뀌면 이전 화면의 보강 작업은 중단합니다. 화면 크기와 입력 좌표는 그대로입니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.6/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.6/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

Mac의 4K 합성 화면에서 오른쪽에 복잡한 이미지를 넣고 왼쪽 1,920×2,160 영역을 비교했습니다. 보강이 끝난 후 왼쪽 4,147,200픽셀이 원본과 일치했습니다. Windows용 공통 처리 코드의 분할 순서와 한도를 별도로 검사했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.6/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.6/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.6/SHA256SUMS.txt)
