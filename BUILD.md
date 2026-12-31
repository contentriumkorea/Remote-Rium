# Remote Rium 빌드와 검증

## 소스 구성

| 위치 | 역할 |
| --- | --- |
| [Core](Core) | Rust로 구현한 기기 분류, 접근 조건, 키보드와 마우스 상태, 화면 크기와 변경 영역, 전송 방식 선택, 메시지 크기, 모바일 HTTP 요청과 WebSocket 형식, 업데이트 버전 판정 |
| [macOS](macOS) | Swift, AppKit, WKWebView, macOS 권한 및 입력, 화면과 재생음 전송 |
| [Windows](Windows) | .NET WinForms, WebView2, Windows 입력, 화면과 재생음 전송, 사용자별 설치 및 제거 |
| [Web](Web) | 공통 기기 목록과 설치 화면, 모바일 링크 및 QR 코드, 휴대폰 브라우저 화면, 세션 표시, 입력 테스트 |
| [Tests](Tests) | 가상 기기, 로컬 통신, 입력, 업데이트, 웹 화면과 패키지 검증 |

## 두 앱 빌드하기

검증에 사용한 환경은 macOS의 Xcode 도구, Python 3, Rust 1.101.0, .NET SDK 10.0.405입니다. Windows 11 x64 앱은 Mac에서 교차 빌드합니다. Windows 사용자는 [릴리스](https://github.com/contentriumkorea/Remote-Rium/releases/latest)의 실행 파일에 .NET이 포함돼 있어 SDK가 필요하지 않습니다.

저장소 루트에서 아래 명령을 실행합니다. Xcode 명령줄 도구와 Python 3.9 이상이 필요합니다. 패키지와 버전별 해시는 [BuildTools.py](BuildTools.py)에 있습니다.

```sh
output="$(mktemp -d)"
bash build-local.sh "$output"
open "$output"
```

[빌드 도구](BuildTools.py)가 현재 CPU용 공식 Rust 도구와 세 빌드 대상을 임시 경로에 준비합니다. .NET SDK 10.0.405를 찾지 못하면 Microsoft의 같은 버전을 가져와 SHA-512를 확인합니다. Windows 패키지는 [잠금 파일](Windows/packages.lock.json)에 맞춰 복원합니다. DMG 창에 필요한 ds-store와 mac-alias도 버전과 해시를 확인해 빌드 중에만 읽습니다. 원본 프로젝트의 위치나 이전 Mac의 개인 설정 파일을 빌드에 사용하지 않습니다.

결과물은 테스트용 DMG와 Windows 설치 EXE입니다. 두 앱 모두 설치한 위치에서만 사용할 수 있습니다. 로컬 빌드는 배포 서명과 공증을 포함하지 않습니다. 기존 정식 설치본을 교체하지 말고 별도의 테스트 환경에서 확인하세요. 빌드만 검증하고 결과를 남기지 않으려면 `python3 -B BuildTools.py test`를 실행합니다.

도구가 이미 준비된 경우 아래 단계들을 따로 실행할 수 있습니다. Rust 대상은 `aarch64-apple-darwin`, `x86_64-apple-darwin`, `x86_64-pc-windows-msvc`입니다. Chromium과 Node.js가 PATH에 있으면 공통 화면, Windows 키 입력 어댑터와 모바일 터치 검사도 실행됩니다. 출력의 `SKIP` 줄을 확인하세요.

```sh
out="$(mktemp -d)"
Tests/run-core.sh
Tests/run-app.sh "$out"
./build-mac.sh "$out/Remote Rium.app"
./build-windows.sh "$out/Remote Rium.exe"
```

## 검증 범위

**이번 변경 확인**　[WheelEvent의 단위](https://w3c.github.io/pointerevents/#dom-wheelevent-deltamode)를 먼저 읽고 줄당 32 전송 단위를 적용합니다. 693×390에서 한 페이지, 확대 후 760×390에서 한 페이지, 세로 390×219에서 한 페이지를 비교합니다. 두 호스트에서 소수 이동과 가로·세로 동시 입력을 검사하고 [Windows 휠](https://learn.microsoft.com/en-us/windows/win32/inputdev/wm-mousewheel)의 한 단계가 120으로 생성되는지 확인합니다. 실제 장치로 이벤트를 보내지 않습니다.

0.8.14의 검증에는 가상 기기와 로컬 연결을 사용했습니다. 반복 검사는 합산하지 않았습니다.

| 대상 | 확인한 내용 |
| --- | --- |
| Rust | 39개 단위 검사. 화면 비율, 행 패딩, 변경 위치, 정지 화면 복구, 영상 크기, 접근 조건, 입력 상태, 기기 분류, 파일 정보와 버전 정책을 포함합니다. |
| Swift 및 .NET | Swift 63개, .NET 87개 기본 검사. 계정별 고정, 상태 확인 순서와 만료, 주소 변경을 검사했습니다. 한쪽에서만 공유된 기기가 표시되고 역방향 연결이나 상태 조회는 차단되는지 확인했습니다. |
| 설치와 로그인 | [Mac](macOS/Startup.swift)과 [Windows](Windows/Startup.cs)의 네 가지 선택 조합, 재설치·업데이트 구분, 연결 대기 취소, 일반 실행과 백그라운드 실행 구분을 시험했습니다. Mac 로그인 이벤트는 합성한 Apple 이벤트로 확인했습니다. 마지막 창을 닫을 때 메뉴와 업데이트 처리가 유지되는지, 종료 시 메뉴가 제거되는지 검사했습니다. |
| 키보드 | [163개 키 대응표](Tests/KeyboardMatrix-0.8.14.md). 물리 키를 합성 이벤트로 변환해 입력 직전까지 검사했습니다. |
| 통신 | Swift와 .NET의 보내는 쪽과 받는 쪽을 바꾼 네 조합을 로컬 루프백으로 시험했습니다. 키와 마우스 버튼을 누른 채 4K 화면, 부분 갱신, 동영상과 복구 프레임을 순서대로 주고받았습니다. 다른 소유자의 기기에서 연결하는 과정, 신원 확인 실패, 중복 연결과 수신 중단도 검사했습니다. |
| 화면 | 실제 WKWebView와 AppKit 120개, 헤드리스 Chromium 155개 검사. 별도로 WebKit에서 고해상도 프레임과 영상 복구 19개를 검사했습니다. 라이트·다크 전환, 445×386 창, 91대 목록, 긴 한글 이름, IPv6 주소, 공유 방향, 초성 검색과 목록 고정, 조합 중인 한글과 목록 선택, 일반 모드 한영·한자 반복 입력과 화면 경계에서의 포인터 동작을 확인했습니다. |
| 모바일 | [WebKit](Tests/MobileWebKit.swift) 52개와 [Chromium](Tests/Mobile.mjs) 173개. 가상의 Tailscale 기기와 로컬 소켓에서 두 수신 코드의 HTTP 연결, WebSocket, 프레임 표시, 재생 예약, 터치와 한글 입력, 종료를 확인했습니다. Mac의 QR 판독기로 IPv4, IPv6 및 긴 HTTPS 이름을 복원했습니다. 직접 진입, 숨겨진 탭, 미리보기, 종료 후 재진입과 첫 터치 재생을 구분했습니다. |
| 업데이트 | 임시 키로 만든 동일한 데이터를 두 구현에서 확인했습니다. 다른 키와 저장소, 이전 버전, 크기와 내용이 바뀐 파일을 거부했습니다. 임시 파일 교체 후 검증 실패 시 원본 복구도 확인했습니다. |
| 설치 파일 | Mac용 Apple Silicon·Intel 두 아키텍처와 DMG의 설치 경로, 읽기 전용 마운트, Windows의 x64 PE, 내장 Rust DLL, WebView2 로더와 실제 화면 파일을 검사합니다. 개발 빌드로 공개 서명이나 공증 여부를 판정하지 않습니다. |

추가로 한 Mac에서 전용 합성 프레임만 응답하도록 제한하고 실제 Tailscale 숫자 주소에서 HTTPS 이동, 인증서 확인, WSS 프레임, 우클릭 수신과 종료를 검증했습니다. IPv4에서는 80을 통해 HTTPS 이름으로 이동했습니다. IPv6에서는 HTTPS 응답을 확인했으나 숫자 주소의 80 연결은 시간 초과가 발생해 IPv6만 있을 때 이 경로를 안내하지 않습니다. 시험 뒤 기존 Serve 구성이 유지됐습니다. 이 검사는 다른 실물 기기에서의 접근 정책이나 동작을 보장하지 않습니다.

소리 전송은 합성 스테레오 패킷으로 방향과 내용을 비교하였으며, 첫 화면에서의 예약 재생은 가상 출력으로 확인했습니다. 모바일 환경은 Mac에서 구동한 WebKit 및 Chromium으로 재현했습니다. 실제 휴대폰 브라우저, 기기 사이의 음량과 지연은 측정하지 않았습니다.

이 검사는 실제 로그아웃 후의 자동 실행이나 별도의 Windows PC에서 설치·실행·제거, 다른 실물 컴퓨터 사이의 원격 한영 전환, MX Master 4·3S 버튼, 장시간 전송과 Windows에서 새 버전을 내려받아 재시작하는 전체 과정을 입증하지 않습니다. 운영체제와 키보드에서 앱에 전달하지 않는 입력도 있습니다.

앱의 `--check` 옵션으로 현재 Tailscale 연결과 기기 수를 로컬에서 확인할 수 있습니다. 기기 이름이나 주소는 출력하지 않습니다.

```sh
"/Applications/Remote Rium.app/Contents/MacOS/RemoteRium" --check
```

## 화질 비교

[합성 화면 생성과 측정](Tests/Video.swift) · [WebKit 복호화 검사](Tests/Motion.swift) · [이 버전의 측정값](Tests/VideoQuality-0.8.14.json)

한글과 얇은 색 선을 넣은 3840×2160 합성 화면을 사용했습니다. 왼쪽 아래 640×128 영역의 81,920픽셀을 원본과 비교했습니다. 표의 값은 0부터 255까지인 빨강·초록·파랑 각 성분의 절대 오차를 평균한 값입니다. 원본과 같으면 0입니다.

| 시험 조건 | 평균 오차 |
| --- | ---: |
| [종전 전송 크기와 JPEG 품질 재현](Tests/baseline-0.8.14.png) | 8.19 |
| [첫 4K 이미지](Tests/native-0.8.14.png) | 1.37 |
| 움직이는 화면을 H.264로 전송해 WebKit에서 표시 | 2.06 |
| 움직이는 화면을 HEVC로 전송해 WebKit에서 표시 | 2.97 |
| [정지 후 보강된 영역](Tests/settled-0.8.14.png) | 0.00 |

### 4K 화면 양쪽이 조금씩 바뀔 때

글자까지 선명하게 복원한 뒤 왼쪽 위에 22×19픽셀, 오른쪽 아래에 18×20픽셀의 표시를 동시에 그렸습니다. 같은 장면을 두 방법으로 보냈습니다.

| 방식 | 전송한 영역 | 전송량 |
| --- | ---: | ---: |
| 전체 화면 JPEG | 8,294,400픽셀 | 2,747,852바이트 |
| 변경한 부분만 PNG 두 장 | 2,048픽셀 | 715바이트 |

두 PNG를 적용한 뒤 3,840×2,160 전체 픽셀의 RGBA 값이 원본과 일치했습니다. 표는 이 합성 장면을 Mac에서 측정한 결과이며 각 화면 패킷의 18바이트 헤더를 포함합니다. 네트워크 전송 계층의 크기와 지연은 측정하지 않았습니다.

두 영역의 합이 65,536픽셀 이하이면서 한 영역으로 묶은 면적의 4분의 1 이하일 때만 분할을 고려합니다. 두 번째 영역은 좌표만 보관하고 최신 화면에서 다시 잘라냅니다. 넓게 바뀌는 영상은 기존 영상 압축 경로를 사용합니다.

### 글자 옆에 복잡한 이미지가 있을 때

아래 두 장은 4K 합성 화면에서 왼쪽 아래 같은 곳을 잘라낸 것입니다. 오른쪽에는 압축이 잘 안 되는 색상 노이즈를 넣었습니다. 전에는 보강 영역 전체가 한도를 초과해 PNG가 전송되지 않았습니다. 이제는 작은 영역으로 나눠 왼쪽 1,920×2,160의 모든 픽셀을 원본과 일치시켰습니다. 이때 전송한 PNG 32개는 헤더를 포함해 748,792바이트였습니다.

| 조건 | 640×128 표본의 평균 오차 |
| --- | ---: |
| [첫 이미지](Tests/mixed-first-0.8.14.png) | 2.30 |
| [보강 후](Tests/mixed-restored-0.8.14.png) | 0.00 |

이 결과는 Mac에서 만든 합성 화면에 해당합니다. 사진 전체가 무손실로 전송되는 것은 아닙니다.

### 측정 방법

종전 조건은 화면을 2560×1440으로 축소해 JPEG 품질 0.93으로 저장하고 4K로 다시 확대한 결과입니다. 영상은 글자의 가로 위치를 바꾼 32프레임을 Mac 하드웨어로 압축한 뒤 원래 위치로 돌아온 세 번째 프레임을 WebKit에서 읽었습니다. 수치는 이 합성 장면과 시험 기기에 한정됩니다. 실제 네트워크의 대역폭, 지연, 재생 프레임 수를 나타내지는 않습니다.

[공통 전송 규칙](Core/video.rs)은 화면이 바뀐 곳을 구하고 작은 영역은 PNG를 우선합니다. 움직임이 이어지면 [Mac](macOS/Motion.swift)은 지원되는 HEVC 또는 H.264, [Windows](Windows/Motion.cs)는 WebView2와 [WebCodecs](Web/Motion.js)를 통한 H.264를 시도합니다. 압축기나 수신 측 [디코더](Web/Display.js)가 지원하지 않으면 이미지로 돌아갑니다. 변경이 멎으면 원래 해상도를 복구하고 전송량 한도 안에서 무손실 영역을 보냅니다. Windows의 영상 처리 스크립트는 Mac의 Chromium에서 합성 데이터로 시험했습니다. 실제 Windows 그래픽 드라이버와 WebView2 공유 메모리 전달은 실기 확인이 필요합니다.

## 정식 배포

1. 앱 버전과 Mac 빌드 번호를 올리고 [배포 채널](Core/UpdateChannel.txt)과 버전을 확인합니다. 새 버전의 컴퓨터 목록 화면을 준비한 뒤 `python3 Tests/ReadmeArt.py`로 소개 이미지를 만들고 새 화면과 안내 링크를 확인합니다.
2. Mac은 [아카이브 생성 코드](macOS/Archive.py)로 임시 Xcode 프로젝트를 만들고, 권한을 가진 팀에서 Developer ID Application 서명과 공증을 마친 후 공증 티켓을 확인합니다. [Finder 설치 창](macOS/DiskImage.py)은 서명된 앱과 응용 프로그램 링크를 배치합니다. 자동 업데이트용 ZIP은 최상위에 `Remote Rium.app`을 담습니다.
3. Windows용 [테스트 서명 도구](Windows/Sign.py)는 프로젝트 바깥의 사용자별 키체인과 암호화된 키 저장소를 사용합니다. 지정한 Jsign 파일의 해시를 확인합니다. 기존 릴리스용 키가 없으면 중지합니다. 별도 포크에서 테스트 인증서를 처음 만들 때만 입력과 출력 경로 뒤에 `--initialize-test-identity`를 붙입니다. 공개 배포용 신뢰 인증서가 준비되면 인증서 정책과 [검증 코드](Tests/VerifySignature.java)를 함께 갱신해야 합니다.
4. 승인된 릴리스 Mac에서 `swift SignUpdate.swift check`로 키를 확인합니다. 서명한 `Remote Rium.app`, `Remote Rium.dmg`, `Remote Rium macOS.zip`, `Remote Rium.exe`가 있는 폴더를 [Release.py](Release.py)에 전달합니다. `JAVA_HOME`에 Java 경로, `JSIGN`에 확인한 Jsign 7.7 JAR 경로를 지정하세요. `--windows-certificate`에는 별도로 확인한 인증서의 공개 SHA-256 지문을 씁니다. `DMGPY`는 ds-store, mac-alias가 준비된 Python 실행 파일입니다. 기본값은 python3입니다.
5. 생성한 파일 다섯 개를 같은 `vX.Y.Z` 태그의 GitHub 릴리스 초안에 올립니다. `RemoteRium-macOS.dmg`, `RemoteRium-macOS.zip`, `RemoteRium-Windows-x64.exe`, `RemoteRium-Update.json`, `SHA256SUMS.txt` 이름을 유지하세요. 최신 정식 릴리스로 공개한 뒤 다운로드 링크와 실제 바이트를 다시 확인합니다. [GitHub 릴리스 링크 규칙](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases)을 따릅니다.

포크에서 자체 업데이트를 제공하려면 별도 저장소와 서명 키를 사용하세요. 포크의 작업 사본에서 `Core/UpdateChannel.txt`를 따로 보관한 후 파일이 없는 상태에서 `swift SignUpdate.swift init OWNER/REPOSITORY`를 한 번 실행합니다. 이 명령은 새 채널용 개인키를 이 Mac의 키체인에 저장합니다. 공개키를 포함한 새 채널을 두 앱에 빌드하고 서명하세요. 원본 프로젝트의 개인키는 제공되지 않습니다.
