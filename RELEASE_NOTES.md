# Remote Rium 0.5.0

Tailscale에 연결된 Mac과 Windows를 목록에서 선택해 제어합니다. 별도의 Remote Rium 로그인이나 접속 코드는 필요 없습니다.

## 처음 사용하기

1. 양쪽에서 [Tailscale](https://tailscale.com/download)을 연결합니다.
2. Mac에서는 **RemoteRium-macOS.zip**을 풀고 앱을 엽니다. Windows에서는 **RemoteRium-Windows-x64.exe**를 엽니다. **설치하고 시작**을 누르면 설치한 앱으로 이어집니다.
3. Mac에서 접속을 받으려면 **권한 설정**에서 화면 기록과 손쉬운 사용을 승인합니다. 처음 **설치하고 시작**을 선택하면 앱이 수신을 준비합니다. 기존 버전에서 업데이트했거나 앱을 직접 복사한 경우에는 **설정 → 일반**에서 수신 상태를 확인하세요.
4. 상대 기기를 선택한 뒤 **Ctrl + Shift + I**로 커맨드 모드를 켜고 끕니다. 기본 한영 전환은 오른쪽 Option·Alt 또는 F18을 짧게 누르는 방식입니다.

## 이번 버전

- **Tailscale에서 이 컴퓨터의 TCP 47831에 접근할 수 있는 기기는 별도 승인 없이 화면을 보고 제어할 수 있습니다.** 다른 계정과 공유 기기도 포함됩니다. [접속 범위와 수신 중지](https://github.com/contentriumkorea/Remote-Rium/blob/main/SECURITY.md)를 확인하세요.
- 온라인 기기 수와 접속 상태를 한 화면에서 확인합니다. 기기 이름이나 주소로 찾고 **…**에서 별칭을 붙일 수 있습니다.
- 창을 닫아도 Mac 메뉴 막대와 Windows 작업 표시줄의 알림 영역에 남습니다. 아이콘 메뉴에서 바로 연결하거나 **수신 일시 중지**를 누르세요.
- 설치된 앱은 GitHub의 업데이트 서명과 파일 해시를 검사합니다. 원격 연결이 없을 때 종료하거나 재시작하면 새 버전이 적용됩니다.
- Mac은 macOS 13 이상 Apple Silicon과 Intel 범용 앱으로 Developer ID 서명과 Apple 공증을 마쳤습니다.
- **Windows 11 x64용 실행 파일은 자체 서명한 테스트 빌드입니다.** 게시자 경고가 표시될 수 있으며 WebView2가 필요합니다. Windows 실기와 다른 컴퓨터 사이의 원격 입력, MX Master 4·3S의 장치별 버튼은 검증이 남아 있습니다.

파일의 SHA-256은 함께 제공하는 **SHA256SUMS.txt**에서 확인할 수 있습니다. **RemoteRium-Update.json**은 앱에서 사용하므로 직접 실행할 필요가 없습니다.

[설치와 사용법](https://github.com/contentriumkorea/Remote-Rium/blob/main/GUIDE.md) · [빌드와 검증 범위](https://github.com/contentriumkorea/Remote-Rium/blob/main/BUILD.md) · [MIT 라이선스](https://github.com/contentriumkorea/Remote-Rium/blob/main/LICENSE)
