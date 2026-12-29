# Remote Rium 0.6.0

컴퓨터를 선택하는 화면이 먼저 열립니다. **연결 ↗**을 누르면 바로 접속합니다. 휴대폰에서는 Tailscale만 연결한 뒤 컴퓨터의 **모바일 연결**에서 만든 QR 코드나 링크를 여세요. 별도 Remote Rium 로그인이나 모바일 앱은 필요 없습니다.

## 달라진 점

- 컴퓨터 이름과 연결 상태를 카드에 표시합니다. 전체, 온라인, 연결 가능으로 걸러 보거나 이름과 Tailscale 주소를 검색할 수 있습니다.
- 휴대폰에서는 **연결하기**를 누르면 화면이 열립니다. 클릭, 드래그, 두 손가락 스크롤과 확대, 한글 입력을 지원합니다. 커맨드 모드는 양쪽 컴퓨터에 앱을 설치한 경우에 사용합니다.
- Mac과 Windows에 처음 설치하면 **원격 접속 받기**와 **로그인할 때 백그라운드에서 실행**이 기본으로 켜집니다. 설치 화면에서 두 항목을 각각 끌 수 있습니다.
- 원격 컴퓨터에서 재생되는 소리가 접속한 컴퓨터로 자동 전달됩니다. 예전에 소리 공유를 꺼 둔 경우에도 적용됩니다. 반대 방향 전송이나 마이크 입력은 없습니다.
- 첫 설치가 끝나면 기기 목록이 열립니다. 다음 로그인부터는 창을 열지 않고 Mac 메뉴 막대나 Windows 알림 영역에 표시됩니다.
- Tailscale이 늦게 연결되면 앱이 수신을 준비한 채 기다립니다. 이때도 수신을 취소할 수 있습니다.
- 기존 설치를 업데이트할 때는 수신과 자동 실행 설정을 유지합니다. 기존 사용자도 **설정 → 일반**에서 각각 켤 수 있습니다.
- Mac에서 응용 프로그램 폴더에 직접 복사한 경우 첫 실행 화면에서 **이 설정으로 시작**을 선택합니다.

**수신을 켜면 이 컴퓨터의 Tailscale TCP 47831에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 화면을 제어하고 재생음을 들을 수 있습니다.** [접속 범위와 수신 중지](https://github.com/contentriumkorea/Remote-Rium/blob/main/SECURITY.md)를 확인하세요. 운영체제 사용자 로그인 전과 잠금 화면에서는 원격 제어할 수 없습니다.

## 설치와 사용

1. 양쪽에서 [Tailscale](https://tailscale.com/download)을 연결합니다.
2. Mac은 **RemoteRium-macOS.zip**을 풀고 앱을 엽니다. Windows는 **RemoteRium-Windows-x64.exe**를 엽니다. 두 옵션을 확인하고 **설치하고 시작**을 누르세요.
3. Mac에서 수신하려면 화면 기록과 손쉬운 사용을 허용합니다. 접속할 기기를 목록에서 선택하고 **Ctrl + Shift + I**로 커맨드 모드를 전환합니다.

Mac용 범용 앱은 Developer ID 서명과 Apple 공증을 거쳤습니다. **Windows 11 x64용 실행 파일은 자체 서명한 테스트 빌드**이며 게시자 경고가 표시될 수 있습니다. WebView2가 필요합니다. 실제 Windows PC와 휴대폰에서의 연결, 로그인과 장치별 입력 검증은 남아 있습니다.

파일 해시는 **SHA256SUMS.txt**에서 확인할 수 있습니다. **RemoteRium-Update.json**은 앱이 사용합니다.

[사용법](https://github.com/contentriumkorea/Remote-Rium/blob/main/GUIDE.md) · [빌드와 검증 범위](https://github.com/contentriumkorea/Remote-Rium/blob/main/BUILD.md) · [MIT 라이선스](https://github.com/contentriumkorea/Remote-Rium/blob/main/LICENSE)
