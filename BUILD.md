# Remote Rium 빌드와 검증

## 소스 구성

| 위치 | 역할 |
| --- | --- |
| [Core](Core) | Rust로 구현한 기기 분류, 접근 조건, 키보드와 마우스 상태, 메시지 크기, 모바일 HTTP 요청과 WebSocket 형식, 업데이트 버전 판정 |
| [macOS](macOS) | Swift, AppKit, WKWebView, macOS 권한 및 입력, 화면과 재생음 전송 |
| [Windows](Windows) | .NET WinForms, WebView2, Windows 입력, 화면과 재생음 전송, 사용자별 설치 및 제거 |
| [Web](Web) | 공통 기기 목록과 설치 화면, 모바일 링크 및 QR 코드, 휴대폰 브라우저 화면, 세션 표시, 입력 테스트 |
| [Tests](Tests) | 가상 기기, 로컬 통신, 입력, 업데이트, 웹 화면과 패키지 검증 |

## 두 앱 빌드하기

검증에 사용한 환경은 macOS의 Xcode 도구, Python 3, Rust 1.101.0, .NET SDK 10.0.405입니다. Windows 11 x64 앱은 Mac에서 교차 빌드합니다. Windows 사용자는 [릴리스](https://github.com/contentriumkorea/Remote-Rium/releases/latest)의 실행 파일에 .NET이 포함돼 있어 SDK가 필요하지 않습니다.

저장소 루트에서 다음 명령을 실행하세요. 기존 결과를 덮어쓰지 않도록 비어 있는 폴더를 만듭니다. Xcode 도구와 Python 3, .NET SDK가 필요합니다.

```sh
output="$(mktemp -d)"
./build-local.sh "$output"
open "$output"
```

[전체 빌드](build-local.sh)는 공식 Rust 설치 도구의 SHA-256을 확인하고 임시 경로에서 Rust와 세 대상 플랫폼의 표준 라이브러리를 준비합니다. Microsoft 패키지는 [잠금 파일](Windows/packages.lock.json)에 따라 복원합니다. 빌드가 끝나면 임시 도구를 정리합니다. Mac 빌드는 로컬 서명을 사용하고 Windows 빌드는 배포 서명을 붙이기 전 상태입니다. 로컬 빌드에서 정식 배포 서명이 필요한 설치 검사는 통과하지 않을 수 있습니다.

도구가 이미 준비된 경우 아래 단계들을 따로 실행할 수 있습니다. Rust 대상은 `aarch64-apple-darwin`, `x86_64-apple-darwin`, `x86_64-pc-windows-msvc`입니다. Chromium과 Node.js가 PATH에 있으면 공통 화면, Windows 키 입력 어댑터와 모바일 터치 검사도 실행됩니다. 출력의 `SKIP` 줄을 확인하세요.

```sh
out="$(mktemp -d)"
Tests/run-core.sh
Tests/run-app.sh "$out"
./build-mac.sh "$out/Remote Rium.app"
./build-windows.sh "$out/Remote Rium.exe"
```

## 검증 범위

0.6.0에서 서로 다른 임시 환경으로 두 번 빌드해 서명 전 결과가 일치하는지 확인했습니다. 중복 실행한 검사를 합산하지 않았습니다.

| 대상 | 확인한 내용 |
| --- | --- |
| Rust | 19개 단위 검사. 접근 조건, 입력 상태, 기기 분류, 파일 정보와 버전 정책을 포함합니다. |
| Swift 및 .NET | Swift 55개, .NET 59개 기본 검사. 한쪽에서만 공유된 기기가 표시되고 역방향 연결이나 상태 조회는 차단되는지 확인했습니다. |
| 설치와 로그인 | [Mac](macOS/Startup.swift)과 [Windows](Windows/Startup.cs)의 네 가지 선택 조합, 재설치·업데이트 구분, 연결 대기 취소, 일반 실행과 백그라운드 실행 구분을 시험했습니다. Mac 로그인 이벤트는 합성한 Apple 이벤트로 확인했습니다. |
| 키보드 | [163개 키 대응표](Tests/KeyboardMatrix-0.6.0.md). 물리 키를 합성 이벤트로 변환해 입력 직전까지 검사했습니다. |
| 통신 | Swift와 .NET의 보내는 쪽과 받는 쪽을 바꾼 네 조합을 로컬 루프백으로 시험했습니다. 별도 승인 없이 다른 소유자의 기기에서 연결하는 과정, 신원 확인 실패, 중복 연결과 수신 중단도 검사했습니다. |
| 화면 | 실제 WKWebView 66개, 헤드리스 Chromium 79개 검사. 가상 기기로 설치와 권한 확인, 창 크기, 기기 목록, 단축키, 포인터 처리를 확인했습니다. |
| 모바일 | [WebKit](Tests/MobileWebKit.swift) 12개와 [Chromium](Tests/Mobile.mjs) 24개. 가상의 Tailscale 기기와 로컬 소켓에서 두 수신 코드의 HTTP 연결, WebSocket, 프레임 표시, 재생 예약, 터치와 한글 입력, 종료를 확인했습니다. Mac의 QR 판독기로 IPv4와 IPv6 주소가 복원되는지도 확인했습니다. |
| 업데이트 | 임시 키로 만든 동일한 데이터를 두 구현에서 확인했습니다. 다른 키와 저장소, 이전 버전, 크기와 내용이 바뀐 파일을 거부했습니다. 임시 파일 교체 후 검증 실패 시 원본 복구도 확인했습니다. |
| 배포 파일 | Mac 앱은 두 아키텍처의 서명과 공증, ZIP 재추출과 Gatekeeper 검사를 거쳤습니다. Windows 실행 파일은 x64 PE와 내장 Rust DLL, WebView2 로더, Authenticode 서명과 해시를 검사했습니다. 실제 릴리스 쌍으로 업데이트 서명 및 파일 검증을 실행했습니다. |

소리 전송은 합성 스테레오 패킷으로 방향과 내용을 비교하였으며, 첫 화면에서의 예약 재생은 가상 출력으로 확인했습니다. 모바일 환경은 Mac에서 구동한 WebKit 및 Chromium으로 재현했습니다. 실제 휴대폰 브라우저, 기기 사이의 음량과 지연은 측정하지 않았습니다.

이 검사는 실제 로그아웃 후의 자동 실행이나 별도의 Windows PC에서 설치·실행·제거, 다른 실물 컴퓨터 사이의 원격 한영 전환, MX Master 4·3S 버튼, 장시간 전송과 Windows에서 새 버전을 내려받아 재시작하는 전체 과정을 입증하지 않습니다. 운영체제와 키보드에서 앱에 전달하지 않는 입력도 있습니다.

앱의 `--check` 옵션으로 현재 Tailscale 연결과 기기 수를 로컬에서 확인할 수 있습니다. 기기 이름이나 주소는 출력하지 않습니다.

```sh
"/Applications/Remote Rium.app/Contents/MacOS/RemoteRium" --check
```

## 정식 배포

1. 앱 버전과 Mac 빌드 번호를 올리고 [배포 채널](Core/UpdateChannel.txt)과 버전을 확인합니다. `python3 Tests/ReadmeArt.py`로 소개 이미지를 만들고 새 화면과 안내 링크를 확인합니다.
2. Mac은 [아카이브 생성 코드](macOS/Archive.py)로 임시 Xcode 프로젝트를 만들고, 권한을 가진 팀에서 Developer ID Application 서명과 공증을 마친 후 공증 티켓을 확인합니다. ZIP은 최상위에 `Remote Rium.app`을 담습니다.
3. Windows용 [테스트 서명 도구](Windows/Sign.py)는 프로젝트 바깥의 사용자별 키체인과 암호화된 키 저장소를 사용합니다. 지정한 Jsign 파일의 해시를 확인합니다. 공개 배포용 신뢰 인증서가 준비되면 인증서 정책과 [검증 코드](Tests/VerifySignature.java)를 함께 갱신해야 합니다.
4. 승인된 릴리스 Mac에서 `swift SignUpdate.swift check`로 키를 확인합니다. 서명한 `Remote Rium.app`, `Remote Rium macOS.zip`, `Remote Rium.exe`가 있는 폴더를 [Release.py](Release.py)에 전달합니다. `JAVA_HOME`에 Java 경로, `JSIGN`에 확인한 Jsign 7.7 JAR 경로를 지정하세요. `--windows-certificate`에는 별도로 확인한 인증서의 공개 SHA-256 지문을 씁니다.
5. 생성한 파일 네 개를 같은 `vX.Y.Z` 태그의 GitHub 릴리스 초안에 올립니다. `RemoteRium-macOS.zip`, `RemoteRium-Windows-x64.exe`, `RemoteRium-Update.json`, `SHA256SUMS.txt` 이름을 유지하세요. 최신 정식 릴리스로 공개한 뒤 다운로드 링크와 실제 바이트를 다시 확인합니다. [GitHub 릴리스 링크 규칙](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases)을 따릅니다.

포크에서 자체 업데이트를 제공하려면 별도 저장소와 서명 키를 사용하세요. 포크의 작업 사본에서 `Core/UpdateChannel.txt`를 따로 보관한 후 파일이 없는 상태에서 `swift SignUpdate.swift init OWNER/REPOSITORY`를 한 번 실행합니다. 이 명령은 새 채널용 개인키를 이 Mac의 키체인에 저장합니다. 공개키를 포함한 새 채널을 두 앱에 빌드하고 서명하세요. 원본 프로젝트의 개인키는 제공되지 않습니다.
