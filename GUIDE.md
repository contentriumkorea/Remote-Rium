# Remote Rium 사용 안내

**양쪽 컴퓨터에서 Tailscale과 Remote Rium을 열어 두세요.** 한쪽에서만 제어하려면 대상 컴퓨터에서 한 번 원격 접속을 허용합니다. 양쪽을 번갈아 쓰려면 두 컴퓨터에서 각각 허용합니다.

[최신 릴리스](https://github.com/contentriumkorea/Remote-Rium/releases/latest) · [검증 범위](BUILD.md#검증-범위) · [접근 권한과 보안](SECURITY.md)

## 내려받고 설치하기

1. [Tailscale](https://tailscale.com/download)을 양쪽에 설치해 연결하세요. 같은 계정의 일반 기기끼리 연결하는 방법이 간단합니다. 다른 계정은 Tailscale에서 먼저 접근할 수 있어야 합니다.
2. 아래 배포 파일을 받습니다. 새 버전이 나오면 최신 릴리스에 연결됩니다.
3. **설치하고 시작**을 누르면 설치된 앱이 열립니다. Tailscale이 연결되지 않았다면 앱에서 Tailscale 또는 공식 다운로드 페이지를 여세요. Remote Rium은 자체 로그인을 요청하지 않습니다.

| 환경 | 설치 경로와 실행 |
| --- | --- |
| [macOS 13 이상](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-macOS.zip) | ZIP을 풀고 Remote Rium을 엽니다. 기본 설치 위치는 `/Applications/Remote Rium.app`입니다. 이 폴더에 쓸 수 없는 경우 사용자 응용 프로그램 폴더를 사용합니다. 이미 응용 프로그램으로 옮겼다면 권한 설정부터 시작합니다. |
| [Windows 11 x64](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-Windows-x64.exe) | 받은 EXE를 엽니다. 설치 위치는 `%LOCALAPPDATA%\Programs\Remote Rium`입니다. 바탕 화면과 시작 메뉴에 바로가기를 만듭니다. .NET을 포함하며 [WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/#download)이 필요합니다. 설치를 미루려면 **설치 없이 사용**을 선택하세요. |

![설치하고 시작 버튼과 진행 단계](Tests/install-0.4.0.png)

Mac 배포본은 Developer ID 서명과 공증을 거쳤습니다. Windows 배포본은 자체 서명된 테스트 빌드이므로 게시자 경고가 나타날 수 있습니다. 보안 기능을 끄거나 신뢰할 수 있는 루트에 인증서를 추가할 필요가 없습니다. 파일이 예상과 다르면 실행하지 마세요.

### 첫 다운로드 검증

[SHA256SUMS.txt](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/SHA256SUMS.txt)의 같은 파일 이름 옆 값과 비교합니다. 받은 파일이 있는 폴더에서 실행하세요.

**macOS 터미널**

```sh
shasum -a 256 RemoteRium-macOS.zip
```

**Windows PowerShell**

```powershell
Get-FileHash .\RemoteRium-Windows-x64.exe -Algorithm SHA256
Get-AuthenticodeSignature .\RemoteRium-Windows-x64.exe
```

해시는 다운로드 전송 중 파일이 달라졌는지 확인하는 수단입니다. Windows의 자체 서명 인증서는 운영체제에서 신뢰된 게시자로 표시되지 않을 수 있습니다.

## 첫 실행에서 권한 정하기

**이 컴퓨터로 다른 곳에만 접속할 때**는 **다른 컴퓨터에만 접속**을 누릅니다. 이 컴퓨터의 화면은 공유되지 않습니다. Mac에서 시스템 단축키를 보내려면 손쉬운 사용을 허용하세요.

**이 컴퓨터도 원격으로 제어할 때**는 **이 Mac에 접속 허용** 또는 **이 PC에 접속 허용**을 선택합니다. 허용하면 같은 Tailscale 계정의 일반 컴퓨터가 이 화면을 보고 조작할 수 있습니다. 다른 계정, 태그가 있는 기기, 이 컴퓨터를 공유받은 기기는 **기기별 허용 설정**에서 기기 이름과 주소를 확인한 뒤 필요한 것만 선택하세요.

| Mac에서 확인하는 권한 | 필요한 이유와 다음 동작 |
| --- | --- |
| [화면 기록](https://support.apple.com/ko-kr/guide/mac-help/mchld6aa7d23/mac) | 이 Mac의 화면을 전송합니다. **화면 기록 열기**를 누르고 시스템 설정에서 Remote Rium을 켭니다. macOS에 따라 화면 및 시스템 오디오 기록으로 표시됩니다. |
| [손쉬운 사용](https://support.apple.com/ko-kr/guide/mac-help/mh43185/mac) | 원격 입력을 적용하고 커맨드 모드에서 시스템 단축키를 처리합니다. **손쉬운 사용 열기**를 눌러 Remote Rium을 허용합니다. |
| 입력 모니터링 | 손쉬운 사용을 허용했는데도 시스템 단축키 처리가 실패한 경우에만 **설정 · 사용법**에서 확인하세요. |

권한을 바꾼 뒤 돌아오면 상태를 다시 확인합니다. macOS가 재실행을 요구하면 앱을 다시 여세요. 설치된 앱에서 이어서 확인할 수 있습니다. Windows에서 방화벽 알림이 뜨면 조직 정책을 따르고 Tailscale 통신에 필요한 범위만 승인하세요. 앱에서 방화벽이나 로그인 시 자동 실행 설정을 변경하지 않습니다.

상태를 다시 점검하려면 **설정 · 사용법 → 설치 · 권한 확인**을 누릅니다. **나중에 설정**으로 목록을 먼저 볼 수 있습니다. 제어받는 컴퓨터에서 **접속 차단** 또는 **원격 접속 허용** 스위치를 사용하면 연결과 추가 기기 허용을 해제할 수 있습니다.

![허용된 기기를 선택하는 예시 화면](Tests/sharing-0.4.0.png)

## 매번 접속할 때

- 목록에서 상대 컴퓨터를 누릅니다. 검색창에 기기 이름, MagicDNS 이름 또는 Tailscale IP를 넣을 수도 있습니다. 연결할 후보가 하나일 때 Enter를 누릅니다. 주소 검색은 Tailscale이 알려 준 기기 안에서만 동작합니다.
- 화면이 열리면 **Ctrl + Shift + I**로 **커맨드 모드**를 켭니다. Mac에서도 첫 키는 Control입니다. 같은 키를 다시 누르면 꺼집니다. 전환할 때만 상단 중앙에 `커맨드 모드 ON` 또는 `커맨드 모드 OFF`가 잠시 뜹니다.
- ON에서 키보드와 포인터를 원격으로 보냅니다. OFF에서는 화면을 보면서 내 컴퓨터를 조작합니다. 처음부터 제어하려면 `설정 · 사용법 → 첫 연결에 커맨드 모드 자동 ON`을 켜세요. 창이 비활성화되면 누른 키와 버튼을 놓고 모드를 끕니다.
- 커맨드 모드를 끄고 원격 창을 닫으면 기기 목록으로 돌아옵니다. 제어를 받는 컴퓨터에서도 현재 접속 중인 기기를 확인하고 `접속 차단`을 누를 수 있습니다. 허용을 끄면 해당 컴퓨터에 저장한 게스트 선택과 소리 공유도 초기화됩니다.

![예시 기기로 확인한 컴퓨터 목록](Tests/devices-0.4.0.png)

그림은 가상의 기기를 넣어 촬영한 앱 화면입니다. 실제 목록은 Tailscale에서 현재 보이는 기기와 접속 방향을 따릅니다. 휴대폰은 목록에만 표시합니다.

## 원격 한영 전환

두 컴퓨터에 **0.4.0**을 설치하세요. 앱에서 **설정 · 사용법 → 원격 한영 전환**을 열면 전환 키를 고를 수 있습니다. **이 컴퓨터 · 한국어 입력 가능**은 지금 설정을 연 컴퓨터의 상태입니다. 제어받는 쪽에서 [Mac 한국어와 영문 입력 소스](https://support.apple.com/ko-kr/guide/mac-help/mchlp1406/mac) 또는 [Windows 한국어 Microsoft IME](https://learn.microsoft.com/en-us/globalization/input/korean-ime)를 확인하세요.

| 커맨드 모드 ON에서 누른 키 | 원격 컴퓨터의 동작 |
|---|---|
| 오른쪽 Option 또는 오른쪽 Alt를 짧게 한 번 | 기본 한영 전환. 다른 키나 클릭과 함께 쓰면 Option 또는 Alt 조합을 보냅니다. |
| F18을 짧게 한 번 | 기본 한영 전환. 오른쪽 Option을 F18로 바꾸는 키보드 설정도 사용할 수 있습니다. |
| Windows에서 인식한 전용 한영 키 | 원격 입력기를 한 번 전환합니다. |
| Caps Lock 또는 Shift + Space | 사용자가 선택한 조합만 한영으로 바꿉니다. 두 옵션 모두 기본은 꺼짐입니다. |

짧게 누르기는 0.28초 안에 단독으로 눌렀다 떼는 동작입니다. 오른쪽 Option·Alt나 F18을 길게 누르거나 해당 옵션을 끄면 원래 키를 보냅니다. 예를 들어 Windows에서 Alt + Tab을 누르면 원격 앱 전환을 요청합니다. 키보드가 오른쪽 Alt 자체를 한영 키로 보고하는 경우에는 전용 한영 키 규칙을 따릅니다.

![원격 한영 전환의 기본 설정](Tests/keyboard-0.4.0.png)

## 시스템 단축키

[키별 대응표](Tests/KeyboardMatrix-0.4.0.md)에서 접속하는 컴퓨터가 보낼 수 있는 키와 제어받는 컴퓨터가 처리할 수 있는 키를 확인할 수 있습니다. Windows의 Help와 숫자 패드 Clear도 원격 Mac으로 보냅니다. 반대로 Mac의 Fn과 방향키는 원격 Windows의 Home·End·Page Up·Page Down으로 변환합니다. Fn 단독, 원격 Mac의 F21–F24와 Print Screen 등에는 대응 키가 없습니다.

**원격 창에 포커스가 있고 커맨드 모드가 켜져 있을 때** 단축키를 보냅니다. Mac에서 접속할 때는 이쪽 Mac에서도 Remote Rium의 **손쉬운 사용** 권한을 확인하세요. 설정 화면에서 최근 연결의 단축키 경고가 보이면 안내에 따라 권한을 확인한 뒤 앱을 다시 여세요.

| 원하는 동작 | Mac 키보드에서 | Windows 키보드에서 |
|---|---|---|
| 원격 Mac의 앱 전환 | Command + Tab | Windows + Tab |
| 원격 Mac의 Spotlight | Command + Space | Windows + Space |
| 원격 Windows의 앱 전환 | Option + Tab | Alt + Tab |
| 원격 Windows의 바탕 화면 | Command + D | Windows + D |
| 원격 Windows의 작업 관리자 | Control + Shift + Esc | Ctrl + Shift + Esc |

Command와 Windows 키, Option과 Alt가 서로 대응합니다. Control은 양쪽에서 Control입니다. 실제 동작은 원격 컴퓨터의 단축키 설정을 따릅니다. **Ctrl + Shift + I**는 이 컴퓨터의 모드 전환에만 사용합니다. Windows의 Ctrl + Alt + Delete 및 보안 화면, Mac의 보안 입력, 키보드 내부에서만 처리되는 Fn과 전용 키에는 제약이 있습니다. [Windows의 입력 권한 제한](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-sendinput)도 적용됩니다.

## 키보드와 마우스

기기 목록 아래 **입력 테스트**로 들어간 뒤 Ctrl + Shift + I를 누릅니다. 여기서는 내 키보드가 앱에 전달한 키를 확인합니다. 실제 한영 전환은 연결 후 상대 컴퓨터의 입력기 표시에서 확인하세요. 원격 연결 없이 눌린 키와 버튼, 휠 방향, 핀치를 확인할 수 있습니다. 입력 이력을 파일에 저장하지 않습니다.

| 입력 | 동작과 확인할 점 |
|---|---|
| 키보드 | 좌우 Control·Shift·Option/Alt·Command/Windows 키, Caps Lock, 기능 키, 숫자 패드와 편집 키를 구분합니다. Mac은 F1–F20, Windows는 F1–F24를 처리합니다. 두 컴퓨터의 키보드에서 공통으로 인식하는 기능 키를 쓰세요. |
| Fn과 시스템 키 | 기기 펌웨어나 운영체제가 먼저 처리한 키는 앱이 받지 못할 수 있습니다. Mac에서 시스템 단축키가 로컬로 가면 접속하는 Mac의 손쉬운 사용 권한도 확인합니다. |
| 트랙패드 | 클릭, 드래그, 두 손가락 가로·세로 스크롤을 처리합니다. 핀치는 대상에 따라 Mac의 Command와 확대·축소 키, Windows의 Ctrl과 휠 조합으로 변환합니다. |
| 마우스 | 기본 5버튼, 동시 누름, 드래그, 두 축 휠을 처리합니다. `설정 · 사용법`에서 포인터 고정과 앱이 수신한 버튼 6–10의 F13–F17 변환을 설정합니다. |
| MX Master 4·3S | 엄지 휠과 부가 버튼은 운영체제가 넘겨주는 이벤트에 따라 달라집니다. 입력 테스트에 나타나지 않는 버튼은 사용 중인 Logitech 프로필에서 키 조합으로 할당해 확인합니다. 장치 자체의 햅틱, 휠 모드, 전용 제스처의 완전한 재현은 보장하지 않습니다. |

![동시 키와 마우스 조합을 확인하는 입력 테스트](Tests/input-0.4.0.png)

## 연결 상태별 확인 방법

| 화면에 보이는 내용 | 확인할 곳 |
|---|---|
| 받기만 가능 | 이 컴퓨터를 공유받은 기기입니다. 이쪽에서 접속하려면 상대 기기도 나에게 공유하거나 양쪽을 같은 Tailscale 네트워크에 연결하세요. |
| 상대가 목록에 없음 | Tailscale 로그인 계정과 기기 공유 방향을 확인합니다. [Tailscale 기기 공유](https://tailscale.com/docs/features/sharing)는 기본적으로 한 방향입니다. 내 컴퓨터만 공유한 경우 반대 방향에서 접속하려면 상대 기기도 공유받거나 같은 네트워크에서 양쪽 접근이 가능해야 합니다. |
| 오프라인 | 대상이 켜져 있고 잠금이 해제된 사용자 세션에서 Tailscale과 Remote Rium이 실행 중인지 확인합니다. |
| 허용 필요 | 대상의 `원격 접속 허용` 및 `다른 계정의 기기`를 확인합니다. 계정이나 기기 등록이 바뀌었다면 현재 기기인지 다시 확인합니다. |
| 준비 필요 또는 응답 없음 | 양쪽에 0.4.0을 실행했는지, 화면·입력 권한이 있는지, 방화벽과 Tailscale 정책이 두 기기 사이 TCP 47831을 허용하는지 확인합니다. 공유기 포트 포워딩과 공용 인터넷 공개는 필요 없습니다. |
| 사용 중 | 한 컴퓨터에 한 번에 한 명만 접속할 수 있습니다. 다른 컴퓨터를 제어하는 동안에는 이 컴퓨터로 들어오는 연결도 잠시 멈춥니다. |
| 화면만 보임 | 원격 창을 선택하고 Ctrl + Shift + I를 한 번 누릅니다. Windows 보안 화면이나 더 높은 권한으로 실행한 앱에서는 [입력 전달에 제한](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-sendinput)이 있습니다. |

## 자동 업데이트

설치한 앱은 기본적으로 실행 후 약 8초 뒤와 이후 6시간마다 [GitHub 최신 릴리스](https://github.com/contentriumkorea/Remote-Rium/releases/latest)를 확인합니다. 원격 사용 중에는 자동 확인을 미룰 수 있습니다. 확인에 실패하면 약 한 시간 뒤 다시 시도합니다.

- **설정 · 사용법 → 설치 · 업데이트**에서 자동 업데이트를 끄거나 **업데이트 확인**을 누를 수 있습니다. 수동 확인도 새 버전이 있으면 검증된 파일을 준비합니다.
- 새 버전은 서명, 파일 크기와 해시를 확인한 뒤 준비합니다. 원격 연결이 없을 때 **지금 재시작**을 누르거나 앱을 정상적으로 종료하면 적용합니다. 업데이트를 위해 사용 중인 원격 연결을 강제로 끊지 않습니다.
- 설치 없이 사용 중인 파일은 자동 교체하지 않습니다. **설치 · 권한 확인**에서 먼저 설치하세요. 0.3.x 사용자는 0.4.0 이상을 한 번 직접 설치해야 합니다.
- 업데이트 연결이 끊겨도 이미 설치한 앱의 원격 기능은 계속 사용할 수 있습니다. 새 버전 대신 현재 버전이 유지되면 네트워크와 설치 폴더의 쓰기 권한을 점검하세요.

## 종료와 삭제

- Mac에서 원격 창을 한 번 닫으면 목록으로 돌아갑니다. 목록 창을 닫거나 메뉴에서 종료하세요. 제거하려면 앱을 종료한 뒤 응용 프로그램의 Remote Rium을 휴지통으로 옮기세요.
- Windows에서는 알림 영역의 **창 열기**와 **완전히 종료**를 사용할 수 있습니다. 설치한 앱은 완전히 종료한 후 Windows의 **설정 → 앱 → 설치된 앱 → Remote Rium → 제거**에서 삭제하세요. 실행 파일과 앱이 만든 바로가기, 제거 등록 및 원격 접속 허용 내역을 정리합니다.
- 접속 허용 내역을 남기지 않으려면 삭제 전에 원격 접속 허용을 끄세요. 사용자 입력 옵션은 Mac의 앱 기본 설정과 Windows의 `%LOCALAPPDATA%\Contentrium\Remote Rium`에 남을 수 있습니다. Tailscale과 사용자 문서는 별도로 관리합니다.
