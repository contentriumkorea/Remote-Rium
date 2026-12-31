## Remote Rium 0.8.5

휴대폰에서 한글을 조합하는 동안 글자가 먼저 전송되거나, 긴 글이 중간에 잘리는 문제를 고쳤습니다. 빈 입력란에서 보내기를 눌러도 원격 컴퓨터에 Enter가 입력되지 않습니다.

### 달라진 점

- 글자를 조합하는 동안은 버튼에 ‘완성’이 표시됩니다. 글자가 확정되면 ‘보내기’를 눌러 전달하세요. 원격 Enter는 별도 버튼을 사용합니다.
- 한 번에 한 줄, UTF-16 기준 최대 1,024단위까지 보낼 수 있습니다. 한글과 이모지를 섞어도 기존 수신 방식에 맞게 나눠 보냅니다.
- 제한을 넘긴 글은 입력란에 남아 수정할 수 있습니다. 줄바꿈이나 탭이 포함된 붙여넣기는 전송하지 않고 안내합니다.

### 설치하기

- **[Mac용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.5/RemoteRium-macOS.dmg)** · macOS 13 이상, Apple Silicon과 Intel. 앱을 오른쪽 응용 프로그램 폴더로 드래그한 후 설치한 앱을 여세요. 내부 앱에 Apple Developer ID 서명과 공증 티켓이 포함됩니다.
- **[Windows용 설치 EXE](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.5/RemoteRium-Windows-x64.exe)** · Windows 11 x64. **설치하고 시작**을 누르세요. 테스트용 자체 서명이라 Windows에서 게시자 경고가 표시될 수 있습니다.
- 데스크톱은 두 운영체제 모두 설치 후 실행합니다. Mac ZIP은 기존 앱의 자동 업데이트에 사용됩니다. 휴대폰은 기존처럼 Tailscale을 연결하고 호스트의 모바일 링크를 여세요.

이미 설치했다면 메뉴 막대나 작업 표시줄에서 **업데이트 확인…**을 누르세요. 수신과 로그인 시 실행 설정은 유지됩니다. 이전 버전과 연결할 때는 기존 이미지 전송 규격을 사용합니다.

### 검증 범위

Mac에서 모바일 브라우저에 한글과 이모지 1,024단위를 입력해 두 수신 코드와 운영체제 입력 직전의 이벤트를 대조했습니다. 조합 중 입력, 전송 대기, 빈 전송과 연속 탭도 시험했습니다. 별도 실물 Windows PC, 휴대폰과 다른 Mac 사이의 원격 입력은 확인이 필요합니다.

**수신 범위** · Tailscale을 통해 이 컴퓨터의 TCP 47831 또는 선택한 HTTPS의 TCP 443에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 제어할 수 있습니다. 신뢰하는 기기에만 접근을 허용하세요.

[설치 및 입력 안내](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.5/GUIDE.md) · [검증 범위와 실기 제한](https://github.com/contentriumkorea/Remote-Rium/blob/v0.8.5/BUILD.md) · [SHA-256](https://github.com/contentriumkorea/Remote-Rium/releases/download/v0.8.5/SHA256SUMS.txt)
