<p align="center">
  <img src="Tests/Readme-cover.svg" alt="Remote Rium — Tailscale로 연결된 내 컴퓨터를 한곳에서" width="100%">
</p>

<h1 align="center">Remote Rium</h1>

<p align="center">
  <strong>컴퓨터를 고르고 쓰던 키보드로 바로 작업하세요.</strong><br>
  Mac과 Windows용 원격 데스크톱 앱입니다. 로그인은 Tailscale에서만 합니다.
</p>

<p align="center">
  <a href="https://github.com/contentriumkorea/Remote-Rium/releases/latest"><img src="Tests/Readme-version.svg" alt="Release v0.5.0"></a>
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

두 컴퓨터에서 [Tailscale](https://tailscale.com/download)을 연결하고, 각각의 운영체제에 맞는 앱을 받으세요.

<p align="center">
  <a href="https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-macOS.zip"><img src="Tests/Readme-mac.svg" width="290" alt="macOS 앱 다운로드 · Apple Silicon과 Intel 범용 ZIP"></a>
  <a href="https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-Windows-x64.exe"><img src="Tests/Readme-windows.svg" width="290" alt="Windows 11 x64 다운로드 · 자체 서명 EXE"></a>
</p>

1. 양쪽에서 **설치하고 시작**을 누르세요. Mac에서 접속을 받으려면 **권한 설정**에서 화면 기록과 손쉬운 사용을 허용하세요.
2. **접속 대기 중**인 컴퓨터를 목록에서 누르세요. 이름이나 Tailscale 주소를 입력하고 Enter를 눌러도 됩니다.
3. 원격 화면에서 **Ctrl + Shift + I**로 커맨드 모드를 켜거나 끕니다.

> [!IMPORTANT]
> 설치 화면에서 수신을 시작하면 Tailscale을 통해 접근할 수 있는 **다른 계정과 공유 기기도 별도 승인 없이 화면을 보고 제어**할 수 있습니다. [접속 범위](SECURITY.md)를 먼저 확인하세요. 수신은 메뉴 막대나 작업 표시줄의 알림 영역에서 즉시 멈출 수 있습니다.

**Windows 배포본은 테스트용 자체 서명입니다.** Windows에서 게시자 신뢰 경고가 표시될 수 있습니다. [파일 검증과 권한 안내 →](GUIDE.md)

## 내 컴퓨터 사이를 오가는 세 가지 기능

| 01 · 컴퓨터 목록 | 02 · 커맨드 모드 | 03 · 양방향 접속 |
| :--- | :--- | :--- |
| **이름과 주소로 찾기** | **한 번 눌러 제어하기** | **어느 쪽에서든 시작하기** |
| Tailscale에 연결된 기기를 불러옵니다. 알아보기 어려운 이름은 별칭을 붙여 구별하세요. | 단축키 하나로 제어 대상을 바꿉니다. 전환할 때 화면 상단에 ON 또는 OFF가 잠깐 나타납니다. | 창을 닫아도 메뉴 막대와 작업 표시줄에 남습니다. 아이콘 메뉴에서 바로 연결하세요. |

## 사용 모습

<p align="center">
  <img src="Tests/devices-0.5.0.png" alt="Mac과 Windows의 이름, 연결 가능 상태, 오프라인 상태를 보여 주는 Remote Rium 컴퓨터 목록" width="880">
</p>

원 안의 숫자는 온라인 기기 수입니다. **연결 가능**한 컴퓨터를 누르면 접속합니다. **수신 전용**은 공유 방향 때문에 이쪽에서 먼저 연결할 수 없는 기기입니다. 화면에는 예시 기기를 사용했습니다.

<details>
<summary><strong>설치와 권한, 키보드 설정 보기</strong></summary>

### 설치하고 시작

<img src="Tests/install-0.5.0.png" width="750" alt="앱 설치 위치와 수신 범위 안내">

### Mac에서 필요한 권한 확인

<img src="Tests/permission-0.5.0.png" width="750" alt="화면 기록과 손쉬운 사용 설정 열기">

### 원격 한영 전환

<img src="Tests/keyboard-0.5.0.png" width="800" alt="한영 전환 키와 커맨드 모드 설정">

</details>

## 운영체제별 설치와 업데이트

| 배포 파일 | 설치와 실행 |
| :--- | :--- |
| [macOS 13 이상 · 범용 ZIP](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-macOS.zip) | 압축을 풀고 앱을 여세요. 응용 프로그램에 설치한 뒤 자동으로 열립니다. Apple Developer ID 서명과 공증을 거쳤습니다. |
| [Windows 11 x64 · EXE](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/RemoteRium-Windows-x64.exe) | 사용자 계정에 설치하거나 **설치 없이 사용**을 선택하세요. .NET을 포함하며 Microsoft Edge WebView2 Runtime이 필요합니다. |
| 자동 업데이트 | 설치한 앱은 GitHub에서 새 버전을 확인하고 배포 서명과 파일을 검증합니다. 원격 연결이 없을 때 앱을 종료하거나 **지금 재시작**을 누르면 적용됩니다. |

[상세 설치 및 업데이트 안내 →](GUIDE.md) · [릴리스 파일의 SHA-256 확인](https://github.com/contentriumkorea/Remote-Rium/releases/latest/download/SHA256SUMS.txt)

## 이렇게 사용하세요

```text
노트북에서 편집실 PC를 제어하려면
  편집실 PC에서 접속 대기 → 노트북에서 ‘편집실 01’ 선택
  Ctrl + Shift + I     커맨드 모드 ON
  오른쪽 Option / Alt   짧게 눌러 원격 한영 전환
  Ctrl + Shift + I     커맨드 모드 OFF
```

## 적용 범위와 제한

- Tailscale의 접근 정책과 기기 공유 방향을 따릅니다. 연결할 상대와 방향은 [Tailscale 접근 정책](https://tailscale.com/docs/features/access-control)과 [기기 공유 설정](https://tailscale.com/docs/features/sharing)에서 관리합니다.
- 잠금이 풀린 사용자 세션의 기본 디스플레이 한 대를 대상으로 합니다. 앱을 종료하면 연결도 끊깁니다.
- 보안 화면, Ctrl + Alt + Delete, 일부 Fn·전용 버튼은 운영체제나 장치가 직접 처리합니다. [운영체제별 키 대응표](Tests/KeyboardMatrix-0.5.0.md)를 확인하세요.
- Windows 실기와 다른 컴퓨터 사이의 장시간 원격 사용, MX Master 4·3S의 물리 버튼은 검증이 남아 있습니다.

<details>
<summary><strong>상세 안내와 검증 범위</strong></summary>

Rust 공통 코어와 Swift·.NET 양쪽의 키 입력, 통신, 권한 분기, 업데이트 서명 검사를 실행했습니다. 가상 기기와 로컬 연결로 확인한 결과를 실기 검증과 구분해 기록했습니다.

[사용법과 문제 해결](GUIDE.md) · [빌드와 검증 범위](BUILD.md) · [접속과 업데이트 보안](SECURITY.md)

</details>

<details>
<summary><strong>English overview</strong></summary>

Remote Rium lets you choose a Tailscale device and control its desktop on macOS or Windows. Install it on both computers, grant macOS screen and accessibility permissions and select a device. When receiving is active, reachable Tailscale peers including other users and shared devices can control the desktop without per-device approval. Press **Ctrl + Shift + I** to toggle Command Mode. Remote Rium has no separate login or control server. The app follows Tailscale policy and host permissions.

The universal Mac app is Developer ID signed and notarized. The Windows x64 build uses a self-signed test certificate and requires WebView2. Signed updates apply when disconnected. Physical Windows hardware, cross-device sessions and vendor-specific buttons still need testing.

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
