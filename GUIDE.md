# Remote Rium 사용 안내

**Tailscale에서 로그인한 뒤 목록에서 컴퓨터를 고르세요.** 별도 계정이나 중계 서버를 만들 필요가 없습니다.

> [!IMPORTANT]
> 수신을 켜면 Tailscale에서 이 컴퓨터의 TCP 47831에 접근할 수 있는 다른 계정과 공유 기기도 별도 승인 없이 화면을 보고 제어할 수 있습니다. 신뢰하는 기기만 연결되도록 [Tailscale 접근 정책](https://tailscale.com/docs/features/access-control)과 [공유 방향](https://tailscale.com/docs/features/sharing)을 먼저 확인하세요.

[최신 릴리스](https://github.com/contentriumkorea/Remote-Rium/releases/latest) · [검증 범위](BUILD.md#검증-범위) · [접근 권한과 보안](SECURITY.md)

## 내려받고 설치하기

1. [Tailscale](https://tailscale.com/download)을 양쪽에 설치해 연결하세요. 같은 계정의 일반 기기끼리 연결하는 방법이 간단합니다. 다른 계정은 Tailscale에서 먼저 접근할 수 있어야 합니다.
2. 아래 배포 파일을 받습니다. 새 버전이 나오면 최신 릴리스에 연결됩니다.
3. **설치하고 시작**을 누르면 설치된 앱이 열립니다. Tailscale이 연결되지 않았다면 앱에서 Tailscale 또는 공식 다운로드 페이지를 여세요. Remote Rium은 자체 로그인을 요청하지 않습니다.

| 환경 | 설치 경로와 실행 |
| --- | --- |
| [macOS 13 이상](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-macOS.zip) | ZIP을 풀고 Remote Rium을 엽니다. 기본 설치 위치는 `/Applications/Remote Rium.app`입니다. 이 폴더에 쓸 수 없는 경우 사용자 응용 프로그램 폴더를 사용합니다. 이미 응용 프로그램으로 옮겼다면 설정에서 수신을 켜세요. |
| [Windows 11 x64](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-Windows-x64.exe) | 받은 EXE를 엽니다. 설치 위치는 `%LOCALAPPDATA%\Programs\Remote Rium`입니다. 바탕 화면과 시작 메뉴에 바로가기를 만듭니다. .NET을 포함하며 [WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/#download)이 필요합니다. 설치를 미루려면 **설치 없이 사용**을 선택하세요. |

![설치하고 시작 버튼과 접속 범위 안내](Tests/install-0.5.0.png)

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

## 설치와 권한

**설치하고 시작**을 선택해 처음 설치하면 앱이 열리고 Tailscale에 연결된 컴퓨터가 나타납니다. 수신도 함께 준비합니다. 앱에서 기기마다 허가하거나 접속 암호를 입력할 필요가 없습니다. 기존에 일시 중지한 수신과 구버전의 제한적인 허용 목록을 자동으로 확대하지 않습니다. 직접 복사한 앱, 기존 설치본이나 **설치 없이 사용** 중인 앱에서는 **설정 → 일반 → 이 컴퓨터로 접속 받기**를 확인하세요.

### Mac에서 제어받기

목록 위 **권한 설정** 또는 **설정 → 일반**을 엽니다. **이 Mac으로 접속 받기**가 꺼져 있으면 켜고 아래 권한을 허용하세요. 앱은 시스템 설정 창을 열고 허용 여부를 다시 읽습니다. 승인은 Mac 사용자가 직접 합니다.

| 권한 | 용도 |
| --- | --- |
| [화면 및 시스템 오디오 기록](https://support.apple.com/ko-kr/guide/mac-help/mchld6aa7d23/mac) | 상대에게 화면을 보냅니다. 재생음은 **컴퓨터 소리 공유**를 켜야 보냅니다. |
| 손쉬운 사용 | 상대가 보낸 키와 마우스 동작을 이 Mac에서 실행합니다. 접속하는 Mac에서도 시스템 단축키를 전달할 때 필요합니다. |
| 입력 모니터링 | 손쉬운 사용 승인 후 단축키를 받지 못했다는 안내가 표시될 때 **키보드 · 마우스**에서 확인하세요. |

macOS가 앱을 다시 열도록 안내하면 재실행하세요. 연결이 준비되면 **접속 대기 중**으로 바뀝니다.

![Mac 수신 설정의 화면 및 입력 권한](Tests/permission-0.5.0.png)

### Windows에서 제어받기

설치 후 알림 영역에서 **접속 대기 중**인지 확인하세요. 방화벽 확인이 필요한 경우 Tailscale을 통한 연결 범위만 허용하세요. 관리자 권한이 필요한 창이나 보안 데스크톱은 제어가 제한됩니다.

## 매번 접속할 때

1. **연결 가능**한 컴퓨터를 선택합니다. 이름, 별칭, MagicDNS 주소 또는 Tailscale IP를 입력하고 Enter를 눌러도 됩니다. 입력한 주소는 Tailscale 목록 안에서만 찾습니다.
2. 원격 화면이 뜨면 **Ctrl + Shift + I**로 커맨드 모드를 켜세요. 같은 키로 끄면 이 컴퓨터에서 다시 입력합니다. 화면 상단에 ON 또는 OFF가 잠시 뜹니다. 포커스를 잃으면 자동으로 꺼집니다.
3. 원격 창을 닫으면 연결이 끝나고 기기 목록으로 돌아옵니다. 목록 창을 닫으면 접속 대기는 계속됩니다.

기기 옆 **…**에서 별칭을 지정할 수 있습니다. 이름을 비우고 저장하면 원래 표시로 돌아갑니다. Tailscale에서 실제 이름을 숨긴 경우에는 공유받은 사용자 표시 이름과 주소 일부를 사용하고, 사용자 이름도 없으면 **공유 기기**로 표시합니다. 별칭은 지금 사용하는 컴퓨터에만 저장합니다.

![기기 이름과 연결 상태](Tests/devices-0.5.0.png)

## 원격 한영 전환

두 컴퓨터에 같은 최신 버전을 설치하세요. **키보드 · 마우스 → 원격 한영 전환**에서 전환 키를 고릅니다. 제어받는 쪽에서 [Mac 한국어와 영문 입력 소스](https://support.apple.com/ko-kr/guide/mac-help/mchlp1406/mac) 또는 [Windows 한국어 Microsoft IME](https://learn.microsoft.com/en-us/globalization/input/korean-ime)를 확인하세요.

| 커맨드 모드 ON에서 누른 키 | 원격 컴퓨터의 동작 |
|---|---|
| 오른쪽 Option 또는 오른쪽 Alt를 짧게 한 번 | 기본 한영 전환. 다른 키나 클릭과 함께 쓰면 Option 또는 Alt 조합을 보냅니다. |
| F18을 짧게 한 번 | 기본 한영 전환. 오른쪽 Option을 F18로 바꾸는 키보드 설정도 사용할 수 있습니다. |
| Windows에서 인식한 전용 한영 키 | 원격 입력기를 한 번 전환합니다. |
| Caps Lock 또는 Shift + Space | 사용자가 선택한 조합만 한영으로 바꿉니다. 두 옵션 모두 기본은 꺼짐입니다. |

짧게 누르기는 0.28초 안에 단독으로 눌렀다 떼는 동작입니다. 오른쪽 Option·Alt나 F18을 길게 누르거나 해당 옵션을 끄면 원래 키를 보냅니다. 예를 들어 Windows에서 Alt + Tab을 누르면 원격 앱 전환을 요청합니다. 키보드가 오른쪽 Alt 자체를 한영 키로 보고하는 경우에는 전용 한영 키 규칙을 따릅니다.

![원격 한영 전환의 기본 설정](Tests/keyboard-0.5.0.png)

## 시스템 단축키

[키별 대응표](Tests/KeyboardMatrix-0.5.0.md)에서 접속하는 컴퓨터가 보낼 수 있는 키와 제어받는 컴퓨터가 처리할 수 있는 키를 확인할 수 있습니다. Windows의 Help와 숫자 패드 Clear도 원격 Mac으로 보냅니다. 반대로 Mac의 Fn과 방향키는 원격 Windows의 Home·End·Page Up·Page Down으로 변환합니다. Fn 단독, 원격 Mac의 F21–F24와 Print Screen 등에는 대응 키가 없습니다.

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
| 마우스 | 기본 5버튼, 동시 누름, 드래그, 두 축 휠을 처리합니다. `키보드 · 마우스`에서 포인터 고정과 앱이 수신한 버튼 6–10의 F13–F17 변환을 설정합니다. |
| MX Master 4·3S | 엄지 휠과 부가 버튼은 운영체제가 넘겨주는 이벤트에 따라 달라집니다. 입력 테스트에 나타나지 않는 버튼은 사용 중인 Logitech 프로필에서 키 조합으로 할당해 확인합니다. 장치 자체의 햅틱, 휠 모드, 전용 제스처의 완전한 재현은 보장하지 않습니다. |

![동시 키와 마우스 조합을 확인하는 입력 테스트](Tests/input-0.5.0.png)

## 연결 상태별 확인 방법

| 표시 | 확인할 점 |
| --- | --- |
| 연결 가능 | 기기 이름이나 화살표를 누르면 연결합니다. 동시에 한 사람만 제어할 수 있습니다. |
| 온라인 | Tailscale에 연결된 상태입니다. 원격 앱이 실행 중인지 따로 확인합니다. 모바일 기기에는 연결 버튼이 없습니다. |
| 수신 전용 | 이 컴퓨터를 상대 사용자에게 공유한 상태입니다. 반대 방향으로 접속하려면 상대 쪽에서도 컴퓨터를 공유하거나 같은 네트워크에서 양방향 접근을 허용해야 합니다. |
| 연결 확인 · 준비 필요 · 응답 없음 | 양쪽의 Tailscale, Remote Rium 버전 및 수신 상태, Mac 권한, 방화벽과 TCP 47831 접근 정책을 확인하세요. |
| 사용 중 | 상대 기기의 기존 연결이 끝날 때까지 기다리세요. |
| 오프라인 | 상대 기기의 전원, 잠자기, Tailscale 연결과 만료 여부를 확인하세요. |

## 백그라운드 실행과 중지

- Mac은 메뉴 막대, Windows는 작업 표시줄의 알림 영역에서 **Remote Rium 열기**나 **컴퓨터에 연결**을 선택하세요. 바로 연결 메뉴는 접속 가능한 후보를 최대 10대까지 표시합니다. 전체 목록은 앱에서 확인할 수 있습니다.
- **수신 일시 중지**로 현재 접속을 끊고 새 접속도 막을 수 있습니다. **수신 시작**으로 다시 켭니다. 로그인 계정을 변경하면 수신 상태를 다시 확인해야 합니다.
- **설정 → 일반 → 로그인할 때 자동으로 시작**을 켜면 OS 사용자 로그인 후에 실행됩니다. 화면이 잠긴 동안에는 접속을 받지 않습니다. 로그인 전과 잠금 해제 전에는 앱을 사용할 수 없습니다.

## 자동 업데이트

- 설치한 앱은 시작 후 약 8초가 지나면 확인을 시작합니다. 이후 약 6시간마다 한 번씩, 원격 연결이 없을 때 확인합니다. 자동 업데이트가 켜져 있으면 서명과 파일을 확인하고 새 버전을 준비합니다.
- **설정 → 업데이트 → 업데이트 확인**으로 직접 확인하거나 자동 업데이트를 끌 수 있습니다. **지금 재시작**을 누르거나 연결을 종료한 상태에서 **Remote Rium 종료**를 선택하면 준비된 새 버전을 적용합니다. 목록 창만 닫으면 앱은 계속 실행됩니다.
- 설치하지 않은 앱은 **설정 → 업데이트 → 앱 설치**로 먼저 설치하세요. 0.4.0은 기존 **설정 · 사용법 → 업데이트 확인**을 이용합니다. 이보다 오래된 버전은 최신 배포 파일로 직접 설치하세요.
- 버전이나 서명 오류가 표시되면 설치를 중단하고 [최신 릴리스](https://github.com/contentriumkorea/Remote-Rium/releases/latest)와 [검증 절차](SECURITY.md)를 확인하세요.

## 종료와 삭제

- Mac에서 **Remote Rium 종료**를 누르거나 창에서 Command + Q를 누릅니다. 삭제하려면 자동 시작을 끄고 종료한 후 응용 프로그램의 앱을 휴지통으로 옮기세요.
- Windows에서는 알림 영역에서 **Remote Rium 종료**를 누른 뒤 **설정 → 앱 → 설치된 앱 → Remote Rium → 제거**로 삭제하세요. 바로가기, 앱이 만든 시작 항목 및 수신 설정을 함께 제거합니다.
- 개인별 입력 설정과 별칭은 Mac의 앱 설정 및 Windows의 `%LOCALAPPDATA%\Contentrium\Remote Rium`에 남을 수 있습니다. Tailscale 설정은 그대로 유지됩니다.
