# Remote Rium 0.8.26 키 입력 대응표

입력 코드 163개에 대해 공통 입력 상태와 두 운영체제의 이벤트 생성 코드를 검사했다. 보낼 수 있는 키는 앱의 키 표와 Windows 라우팅 코드로, 받을 수 있는 키는 합성 이벤트를 주입 직전까지 만들어 판정했다. 실제 키보드나 상대 컴퓨터에서 어떤 기능이 실행됐다는 뜻은 아니다.

| 접속하는 쪽 | 제어받는 쪽 | 대응 코드 수 | 범위 |
|---|---|---:|---|
| Mac | Mac | 123 / 123 | 좌우 보조키와 Fn, F1–F20, 숫자 패드, 미디어 키 등 |
| Mac | Windows | 122 / 123 | Fn 단독은 별도 코드가 없다. Fn과 방향키·Backspace·Enter 조합은 탐색·편집 키로 변환한다. |
| Windows | Mac | 126 / 144 | 기존 122개와 특정 브라우저에서만 변환하는 전용 키 4개를 포함한다. 아래에서 Mac 받기가 —로 표시된 F21–F24, Print Screen 등은 대응 코드가 없다. |
| Windows | Windows | 144 / 144 | 고유 키 이름 기준이다. 좌우 키 및 숫자 패드 Enter를 구분한다. |

- **●**는 경로가 있는 코드이고 **—**는 해당 경로가 없는 코드다. 보내기는 운영체제가 앱에 넘길 수 있는 입력의 변환표, 받기는 앱이 만들어 낸 누름·해제 이벤트를 뜻한다.
- **△**는 원격 Mac의 Safari·Chrome·Edge·Firefox에서만 동작하는 단독 키다. 모의 브라우저 식별자를 넣어 해당 단축키 쌍을 검사했다. 실제 브라우저에서 방문 기록을 이동하거나 페이지를 새로고침하지 않았다.
- 이 표는 물리 키를 기준으로 한다. 한영 옵션을 켜면 단독 오른쪽 Option·Alt나 F18을 짧게 눌렀을 때 한국어 전환을 별도로 처리한다. Lang1과 Lang2 등은 키보드 배열과 입력기에 따라 실제 의미가 달라진다.
- 표에 있는 Copy, Paste, Undo 같은 전용 키와 일반적인 Ctrl 또는 Command 조합은 별개다. 예를 들어 Ctrl + C는 Control과 KeyC를 함께 보내는 방식이다.
- 운영체제가 보호하는 화면과 단축키, 기기 전용 Fn, 제조사 프로그램이 처리하는 입력은 예외가 있다. [사용법](../README.md)과 [실기 확인 범위](../BUILD.md#검증-범위)를 참고한다.
- [검사 코드](KeyboardMatrix.py)와 [Swift](Interop.swift)·[.NET](Validate.cs) 시험을 [전체 검사](run-core.sh)에서 실행한다. 실제 입력기에 신호를 보내거나 다른 앱의 키 입력을 읽지 않는다.

| 물리 키 이름 | Mac 보내기 | Mac 받기 | Windows 보내기 | Windows 받기 |
|---|:---:|:---:|:---:|:---:|
| Again | — | — | — | — |
| AltLeft | ● | ● | ● | ● |
| AltRight | ● | ● | ● | ● |
| ArrowDown | ● | ● | ● | ● |
| ArrowLeft | ● | ● | ● | ● |
| ArrowRight | ● | ● | ● | ● |
| ArrowUp | ● | ● | ● | ● |
| AudioVolumeDown | ● | ● | ● | ● |
| AudioVolumeMute | ● | ● | ● | ● |
| AudioVolumeUp | ● | ● | ● | ● |
| Backquote | ● | ● | ● | ● |
| Backslash | ● | ● | ● | ● |
| Backspace | ● | ● | ● | ● |
| BracketLeft | ● | ● | ● | ● |
| BracketRight | ● | ● | ● | ● |
| BrowserBack | — | △ | ● | ● |
| BrowserFavorites | — | — | ● | ● |
| BrowserForward | — | △ | ● | ● |
| BrowserHome | — | — | ● | ● |
| BrowserRefresh | — | △ | ● | ● |
| BrowserSearch | — | — | ● | ● |
| BrowserStop | — | △ | ● | ● |
| CapsLock | ● | ● | ● | ● |
| Comma | ● | ● | ● | ● |
| ContextMenu | ● | ● | ● | ● |
| ControlLeft | ● | ● | ● | ● |
| ControlRight | ● | ● | ● | ● |
| Convert | — | — | ● | ● |
| Copy | — | — | — | — |
| Cut | — | — | — | — |
| Delete | ● | ● | ● | ● |
| Digit0 | ● | ● | ● | ● |
| Digit1 | ● | ● | ● | ● |
| Digit2 | ● | ● | ● | ● |
| Digit3 | ● | ● | ● | ● |
| Digit4 | ● | ● | ● | ● |
| Digit5 | ● | ● | ● | ● |
| Digit6 | ● | ● | ● | ● |
| Digit7 | ● | ● | ● | ● |
| Digit8 | ● | ● | ● | ● |
| Digit9 | ● | ● | ● | ● |
| Eject | — | — | — | — |
| End | ● | ● | ● | ● |
| Enter | ● | ● | ● | ● |
| Equal | ● | ● | ● | ● |
| Escape | ● | ● | ● | ● |
| F1 | ● | ● | ● | ● |
| F2 | ● | ● | ● | ● |
| F3 | ● | ● | ● | ● |
| F4 | ● | ● | ● | ● |
| F5 | ● | ● | ● | ● |
| F6 | ● | ● | ● | ● |
| F7 | ● | ● | ● | ● |
| F8 | ● | ● | ● | ● |
| F9 | ● | ● | ● | ● |
| F10 | ● | ● | ● | ● |
| F11 | ● | ● | ● | ● |
| F12 | ● | ● | ● | ● |
| F13 | ● | ● | ● | ● |
| F14 | ● | ● | ● | ● |
| F15 | ● | ● | ● | ● |
| F16 | ● | ● | ● | ● |
| F17 | ● | ● | ● | ● |
| F18 | ● | ● | ● | ● |
| F19 | ● | ● | ● | ● |
| F20 | ● | ● | ● | ● |
| F21 | — | — | ● | ● |
| F22 | — | — | ● | ● |
| F23 | — | — | ● | ● |
| F24 | — | — | ● | ● |
| Find | — | — | — | — |
| Fn | ● | ● | — | — |
| Help | — | ● | ● | ● |
| Home | ● | ● | ● | ● |
| Insert | ● | ● | ● | ● |
| IntlBackslash | ● | ● | ● | ● |
| IntlRo | ● | ● | — | ● |
| IntlYen | ● | ● | — | ● |
| KanaMode | — | — | — | ● |
| KeyA | ● | ● | ● | ● |
| KeyB | ● | ● | ● | ● |
| KeyC | ● | ● | ● | ● |
| KeyD | ● | ● | ● | ● |
| KeyE | ● | ● | ● | ● |
| KeyF | ● | ● | ● | ● |
| KeyG | ● | ● | ● | ● |
| KeyH | ● | ● | ● | ● |
| KeyI | ● | ● | ● | ● |
| KeyJ | ● | ● | ● | ● |
| KeyK | ● | ● | ● | ● |
| KeyL | ● | ● | ● | ● |
| KeyM | ● | ● | ● | ● |
| KeyN | ● | ● | ● | ● |
| KeyO | ● | ● | ● | ● |
| KeyP | ● | ● | ● | ● |
| KeyQ | ● | ● | ● | ● |
| KeyR | ● | ● | ● | ● |
| KeyS | ● | ● | ● | ● |
| KeyT | ● | ● | ● | ● |
| KeyU | ● | ● | ● | ● |
| KeyV | ● | ● | ● | ● |
| KeyW | ● | ● | ● | ● |
| KeyX | ● | ● | ● | ● |
| KeyY | ● | ● | ● | ● |
| KeyZ | ● | ● | ● | ● |
| Lang1 | ● | ● | ● | ● |
| Lang2 | ● | ● | ● | ● |
| Lang3 | — | — | — | — |
| Lang4 | — | — | — | — |
| Lang5 | — | — | — | — |
| LaunchApp1 | — | — | ● | ● |
| LaunchApp2 | — | — | ● | ● |
| LaunchMail | — | — | ● | ● |
| MediaPlayPause | ● | ● | ● | ● |
| MediaSelect | — | — | ● | ● |
| MediaStop | — | — | ● | ● |
| MediaTrackNext | ● | ● | ● | ● |
| MediaTrackPrevious | ● | ● | ● | ● |
| MetaLeft | ● | ● | ● | ● |
| MetaRight | ● | ● | ● | ● |
| Minus | ● | ● | ● | ● |
| NonConvert | — | — | ● | ● |
| NumLock | ● | ● | ● | ● |
| Numpad0 | ● | ● | ● | ● |
| Numpad1 | ● | ● | ● | ● |
| Numpad2 | ● | ● | ● | ● |
| Numpad3 | ● | ● | ● | ● |
| Numpad4 | ● | ● | ● | ● |
| Numpad5 | ● | ● | ● | ● |
| Numpad6 | ● | ● | ● | ● |
| Numpad7 | ● | ● | ● | ● |
| Numpad8 | ● | ● | ● | ● |
| Numpad9 | ● | ● | ● | ● |
| NumpadAdd | ● | ● | ● | ● |
| NumpadClear | — | ● | ● | ● |
| NumpadComma | ● | ● | ● | ● |
| NumpadDecimal | ● | ● | ● | ● |
| NumpadDivide | ● | ● | ● | ● |
| NumpadEnter | ● | ● | ● | ● |
| NumpadEqual | ● | ● | ● | ● |
| NumpadMultiply | ● | ● | ● | ● |
| NumpadParenLeft | — | — | — | — |
| NumpadParenRight | — | — | — | — |
| NumpadSubtract | ● | ● | ● | ● |
| Open | — | — | — | — |
| PageDown | ● | ● | ● | ● |
| PageUp | ● | ● | ● | ● |
| Paste | — | — | — | — |
| Pause | — | — | ● | ● |
| Period | ● | ● | ● | ● |
| Power | — | — | — | — |
| PrintScreen | — | — | ● | ● |
| Props | — | — | — | — |
| Quote | ● | ● | ● | ● |
| ScrollLock | — | — | ● | ● |
| Select | — | — | ● | ● |
| Semicolon | ● | ● | ● | ● |
| ShiftLeft | ● | ● | ● | ● |
| ShiftRight | ● | ● | ● | ● |
| Slash | ● | ● | ● | ● |
| Space | ● | ● | ● | ● |
| Tab | ● | ● | ● | ● |
| Undo | — | — | — | — |
