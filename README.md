<p align="center">
  <img src="Tests/Readme-cover.svg" alt="Remote Rium — Tailscale로 연결된 컴퓨터를 한곳에서" width="100%">
</p>

<h1 align="center">Remote Rium</h1>

<p align="center">
  <strong>컴퓨터를 고르고 쓰던 키보드로 바로 작업하세요.</strong><br>
  Mac과 Windows에서 앱으로, 휴대폰에서는 링크로 연결합니다. 로그인은 Tailscale에서만 합니다.
</p>

<p align="center">
  <a href="https://github.com/contentriumkorea/Remote-Rium/releases/latest"><img src="Tests/Readme-version.svg" alt="Remote Rium v0.8.20"></a>
  <a href="#운영체제별-설치와-업데이트"><img src="Tests/Readme-platforms.svg" alt="대상 환경은 macOS 13 이상과 Windows 11 x64"></a>
  <a href="LICENSE"><img src="Tests/Readme-license.svg" alt="MIT License"></a>
</p>

<p align="center">
  <a href="#빠르게-시작하기">설치하기</a> ·
  <a href="https://github.com/contentriumkorea/Remote-Rium/releases/latest">다운로드</a> ·
  <a href="#사용-모습">사용 모습</a> ·
  <a href="GUIDE.md">상세 안내</a>
</p>

---

## 빠르게 시작하기

제어할 컴퓨터와 접속할 기기에서 [Tailscale](https://tailscale.com/download)을 연결하세요. 컴퓨터끼리 연결할 때는 양쪽에 Remote Rium을 설치합니다. **휴대폰은 [모바일 연결](#휴대폰에서-접속하기) 링크만 열면 됩니다.**

<p align="center">
  <a href="https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-macOS.dmg"><img src="Tests/Readme-mac.svg" width="290" alt="macOS 앱 다운로드 · Apple Silicon과 Intel 범용 DMG"></a>
  <a href="https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-Windows-x64.exe"><img src="Tests/Readme-windows.svg" width="290" alt="Windows 11 x64 다운로드 · 자체 서명 EXE"></a>
</p>

1. **Mac**에서는 DMG를 열고 Remote Rium을 **응용 프로그램** 폴더로 드래그하세요. 복사한 앱을 열고 화면 기록과 손쉬운 사용을 허용합니다. **Windows**에서는 EXE를 열고 **설치하고 시작**을 누르세요.
2. **연결 가능**한 컴퓨터를 누르세요. 이름이나 Tailscale 주소로도 찾을 수 있습니다. 화면이 뜨면 바로 마우스를 움직이고 글자를 입력할 수 있습니다.
3. 지원되는 시스템 단축키를 원격 컴퓨터에 보내려면 **Ctrl + Shift + I**로 커맨드 모드를 켜세요. 다시 눌러도 일반 키와 마우스는 계속 작동합니다.

> [!IMPORTANT]
> 수신이 켜져 있으면 Tailscale을 통해 접근할 수 있는 **다른 계정과 공유 기기도 별도 승인 없이 화면을 제어하고 재생 소리를 들을 수 있습니다.** [접속 범위](SECURITY.md)를 먼저 확인하세요. 수신은 메뉴 막대나 작업 표시줄의 알림 영역에서 즉시 멈출 수 있습니다.

**Windows 배포본은 테스트용 자체 서명입니다.** Windows에서 게시자 신뢰 경고가 표시될 수 있습니다. [파일 검증과 권한 안내 →](GUIDE.md)

**이번 버전**　Windows에서 원격 Mac의 Safari·Chrome·Edge·Firefox를 사용할 때 뒤로·앞으로·새로고침·중단 전용 키를 지원합니다. [적용 조건](GUIDE.md#시스템-단축키)을 확인하세요.

## 내 컴퓨터 사이를 오가는 세 가지 기능

| 01 · 컴퓨터 목록 | 02 · 커맨드 모드 | 03 · 양방향 접속 |
| :--- | :--- | :--- |
| **초성 검색과 상단 고정** | **한 번 눌러 제어하기** | **어느 쪽에서든 시작하기** |
| `ㅍㅈㅅ`을 입력해 편집실을 찾고, 자주 쓰는 컴퓨터는 목록 맨 위에 고정하세요. | 일반 입력은 연결 직후 작동합니다. 시스템 단축키 전송을 바꿀 때만 화면 위에 ON 또는 OFF가 잠깐 나타납니다. | 창을 닫아도 메뉴 막대와 작업 표시줄에 남습니다. 아이콘 메뉴에서 바로 연결하세요. |

## 사용 모습

<p align="center">
  <img src="Tests/devices-0.8.20.png" alt="Mac과 Windows의 이름, 연결 가능 상태, 오프라인 상태를 보여 주는 Remote Rium 컴퓨터 목록" width="880">
</p>

**연결 가능**을 누르면 바로 접속할 수 있는 컴퓨터만 모아 봅니다. 원하는 컴퓨터의 이름이나 **연결**을 누르세요. 검색은 Mac에서 **⌘F**, Windows에서 **Ctrl + F**로 열고 방향키와 Enter로 선택할 수 있습니다. 모든 화면에는 예시 기기를 사용했습니다.

<details>
<summary><strong>기기 고정과 별칭, 다크 모드, 수신 전용 목록 보기</strong></summary>

기기 옆 **ⓘ**에서 **목록 상단에 고정**을 켜고 **저장**을 누르세요. 이 컴퓨터에서만 쓸 별칭도 지정할 수 있습니다.

<img src="Tests/device-details-0.8.20.png" alt="기기 정보의 별칭 입력과 목록 상단에 고정 스위치" width="700">

고정한 기기는 별표와 함께 먼저 표시됩니다. 메뉴 막대나 작업 표시줄에서 바로 연결할 때도 고정한 컴퓨터가 먼저 나옵니다.

<img src="Tests/pinned-0.8.20.png" alt="맨 위에 고정한 스튜디오 Mac Studio와 다른 두 컴퓨터" width="880">

창을 좁히면 사이드바가 상단 필터로 바뀝니다.

<img src="Tests/devices-dark-0.8.20.png" alt="다크 모드의 컴퓨터 목록" width="880">

**수신 전용**은 이쪽 컴퓨터를 공유받은 기기입니다. 이 컴퓨터에서 연결해야 한다면 **연결 방법**을 누르세요. 서로 다른 Tailscale 네트워크에서는 상대 컴퓨터도 이쪽 계정에 [공유](https://tailscale.com/docs/features/sharing)해야 합니다.

<img src="Tests/incoming-0.8.20.png" alt="수신 전용 필터와 기기 정보 버튼" width="880">

</details>

## 4K 화면과 작은 글자

양쪽 컴퓨터를 **0.8.1 이상**으로 업데이트하세요. 3840×2160 화면을 같은 해상도로 전송합니다. 움직임이 이어질 때는 지원되는 영상 압축을 자동으로 사용하고, 멈추면 글자와 가는 선을 다시 선명하게 표시합니다. [화질과 연결 속도](GUIDE.md#화질과-연결-속도)

작은 화면에서는 Mac의 **보기** 메뉴나 Windows의 작업 표시줄 아이콘에서 **원격 화면 배율**을 선택합니다. 창에 맞춤, 1.5배, 2배, 원본 크기가 있습니다. 포인터를 가장자리로 옮기면 가려진 영역을 볼 수 있습니다. 상대 컴퓨터의 해상도는 바뀌지 않습니다.

<details>
<summary><strong>같은 글자와 색 선을 1대1로 비교하기</strong></summary>

기존 전송 크기인 2560×1440으로 줄였다가 4K로 확대한 모습입니다.

<img src="Tests/baseline-0.8.20.png" width="640" alt="기존 QHD 전송을 재현한 합성 글자와 가는 선">

아래는 새 버전에서 첫 4K 화면이 표시된 뒤, 움직임이 멈춰 색 선까지 보강된 모습입니다.

<img src="Tests/settled-0.8.20.png" width="640" alt="새 버전에서 정지 화면 보강을 마친 동일한 640×128 영역">

두 이미지는 같은 합성 화면에서 잘라냈습니다. 실제 선명도와 재생 속도는 기기와 연결 상태에 따라 달라집니다. [첫 화면 원본](Tests/native-0.8.20.png) · [검사 방법과 측정값](BUILD.md#화질-비교)

</details>

## 휴대폰에서 접속하기

1. 제어할 컴퓨터에서 **접속 대기 중**을 확인하고 **모바일 연결**을 누릅니다.
2. 휴대폰에서 Tailscale을 연결하고 표시된 주소를 브라우저에 입력하거나 QR 코드를 스캔하세요. 주소창에서 직접 열면 바로 원격 화면이 나옵니다. 다른 웹사이트에서 연 링크는 **연결하기**를 한 번 더 누를 수 있습니다.
3. 휴대폰이 트랙패드처럼 동작합니다. 한 손가락으로 커서를 옮기고 한 번 탭하면 클릭, 길게 누른 채 움직이면 드래그입니다. 두 손가락으로 탭하면 우클릭, 나란히 밀면 스크롤, 벌리면 확대됩니다.
4. 손가락으로 누른 위치를 클릭하려면 상단 **커서 모드**를 눌러 **직접 터치**로 전환하세요.

<p align="center">
  <img src="Tests/link-0.8.20.png" width="63%" alt="컴퓨터에서 모바일 연결을 눌러 여는 예시 QR 코드와 접속 주소">
  <img src="Tests/mobile-session-0.8.20.png" width="25%" alt="연결 직후 휴대폰에 나타나는 원격 화면">
</p>

**포트 없이 접속하려면** 컴퓨터의 **모바일 연결 → 포트 없는 HTTPS 주소 사용**을 켜세요. 준비가 끝나면 QR과 복사 링크가 HTTPS로 바뀝니다. 숫자 주소도 함께 표시되면 `http://` 뒤에 Tailscale IP만 입력해 같은 화면을 열 수 있습니다. 켜기 전에 [443 포트의 제어 범위](SECURITY.md#모바일-접속-링크)를 확인하세요.

휴대폰에는 Remote Rium을 설치할 필요가 없습니다. 모바일에서는 터치와 화면 키보드를 쓰거나, 브라우저가 지원하는 외부 마우스와 키보드를 사용할 수 있습니다. **커맨드 모드**는 양쪽 컴퓨터의 앱에서 사용하세요. [모바일 입력과 연결 문제 해결](GUIDE.md#휴대폰에서-접속하기)

<details>
<summary><strong>설치와 권한, 키보드 설정 보기</strong></summary>

### 첫 실행과 권한

처음 설치할 때 수신과 로그인 시 실행을 각각 끌 수 있습니다. 다음 로그인부터 Mac은 메뉴 막대, Windows는 작업 표시줄 알림 영역에서 창을 열지 않고 시작합니다. **설정 → 일반**에서 언제든 변경할 수 있습니다. 업데이트는 이 두 설정을 유지합니다. 재생음은 예전 소리 설정과 관계없이 접속한 쪽에서 자동으로 들립니다. 마이크는 사용하지 않습니다.

<img src="Tests/install-0.8.20.png" width="750" alt="수신과 로그인 시 백그라운드 실행이 기본으로 켜진 설치 화면">

### Mac에서 필요한 권한 확인

<img src="Tests/permission-0.8.20.png" width="750" alt="화면 기록과 손쉬운 사용 설정 열기">

### 원격 한영 전환

<img src="Tests/keyboard-0.8.20.png" width="800" alt="한영 전환 키와 커맨드 모드 설정">

</details>

## 운영체제별 설치와 업데이트

| 배포 파일 | 설치와 실행 |
| :--- | :--- |
| [macOS 13 이상 · 범용 DMG](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-macOS.dmg) | DMG에서 앱을 응용 프로그램으로 옮긴 뒤 그곳에서 여세요. 내부 앱은 Apple Developer ID 서명과 공증을 거쳤습니다. |
| [Windows 11 x64 · EXE](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-Windows-x64.exe) | 현재 사용자 계정에 설치한 뒤 앱이 열립니다. .NET을 포함하며 Microsoft Edge WebView2 Runtime이 필요합니다. |
| 자동 업데이트 | 설치한 앱이 GitHub에서 새 버전을 찾고 배포 서명과 파일을 검증합니다. 메뉴 막대나 작업 표시줄의 **업데이트 확인…**으로 직접 확인할 수도 있습니다. 원격 연결이 없을 때 앱을 종료하거나 **지금 재시작**을 누르면 적용됩니다. |

[상세 설치 및 업데이트 안내 →](GUIDE.md) · [릴리스 파일의 SHA-256 확인](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/SHA256SUMS.txt)

## 이렇게 사용하세요

```text
노트북에서 편집실 PC를 제어하려면
  편집실 PC에서 접속 대기 → 노트북에서 ‘편집실 01’ 선택
  바로 클릭하고 입력 → 시스템 단축키가 필요할 때
  Ctrl + Shift + I     커맨드 모드 ON
  오른쪽 Option / Alt   짧게 눌러 원격 한영 전환
  Ctrl + Shift + I     커맨드 모드 OFF
```

## 적용 범위와 제한

- Tailscale의 접근 정책과 기기 공유 방향을 따릅니다. 연결할 상대와 방향은 [Tailscale 접근 정책](https://tailscale.com/docs/features/access-control)과 [기기 공유 설정](https://tailscale.com/docs/features/sharing)에서 관리합니다.
- 잠금이 풀린 기본 디스플레이 한 대를 전송합니다. 긴 변은 최대 4096픽셀, 짧은 변은 최대 2400픽셀입니다. 이전 버전과 연결하면 기존 해상도 제한이 적용됩니다. 앱을 종료하면 연결도 끊깁니다.
- 보안 화면, Ctrl + Alt + Delete, 일부 Fn·전용 버튼은 운영체제나 장치가 직접 처리합니다. [운영체제별 키 대응표](Tests/KeyboardMatrix-0.8.20.md)를 확인하세요.
- Windows와 휴대폰 실기, 다른 컴퓨터 사이의 장시간 원격 사용, MX Master 4·3S의 물리 버튼은 검증이 남아 있습니다.

<details>
<summary><strong>상세 안내와 검증 범위</strong></summary>

두 운영체제의 키 입력, 통신, 권한 처리와 업데이트 서명 검사를 실행했습니다. 가상 기기와 로컬 연결로 확인한 결과를 실기 검증과 구분해 기록했습니다.

[사용법과 문제 해결](GUIDE.md) · [빌드와 검증 범위](BUILD.md) · [접속과 업데이트 보안](SECURITY.md)

</details>

<details>
<summary><strong>English overview</strong></summary>

Remote Rium lets you choose a Tailscale device and control its desktop on macOS or Windows. A phone with Tailscale can also open the link or QR code under **모바일 연결** on the computer in its browser. Direct navigation starts the session automatically. Hosts can enable a port-free HTTPS address with private Tailscale Serve. This also allows control by eligible peers with access to TCP 443.  The phone works like a trackpad by default. Tap with two fingers to right-click, hold to drag, or switch to direct touch. Update both computers to 0.8.1 or later for 4K, adaptive video and crisp stills. Command Mode requires the desktop app at both ends. Install it on both computers, grant macOS screen recording and accessibility permissions and select a device. On a fresh installation, receiving and background launch at user login are on by default. Both can be disabled independently. Updates preserve both choices. The host’s playback audio now follows its screen automatically, regardless of the former audio setting. There is no reverse audio or microphone capture. When receiving is active, reachable Tailscale peers including other users and shared devices can control the desktop without per-device approval. Press **Ctrl + Shift + I** to toggle Command Mode. Remote Rium has no separate login or control server. The app follows Tailscale policy and host permissions.

The universal Mac app is Developer ID signed and notarized. The Windows x64 build uses a self-signed test certificate and requires WebView2. Signed updates apply when disconnected. Physical phones, Windows hardware, cross-device sessions and vendor-specific buttons still need testing.

</details>

---

<p align="center">
  <strong>Contentrium</strong><br>
  <a href="LICENSE">MIT License</a> ·
  <a href="https://github.com/contentriumkorea/Remote-Rium/releases/latest">Latest release</a>
</p>

<sub>© 2026 Contentrium. Tailscale, Apple, Microsoft, Logitech 등 각 상표는 해당 소유자에게 귀속됩니다.</sub>

<p align="center">
  <a href="https://contentrium.com/"><img src="Tests/Readme-home.svg" alt="콘텐츠리움 홈페이지 바로가기" width="260" height="52"></a>
</p>
