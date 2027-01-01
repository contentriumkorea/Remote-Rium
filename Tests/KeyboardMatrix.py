"""Compare native input adapters using synthetic key codes only. No desktop input."""
import plistlib
from pathlib import Path
import subprocess
import sys
from collections import Counter


def probe(program):
    data = subprocess.check_output([*program, "--key-map"], text=True, timeout=15)
    result = {}
    for row in data.splitlines():
        index, name, source, target = row.split("\t")
        assert (source in "01" and target in "01" and len(source) == len(target) == 1)
        assert int(index) not in result and name.isalnum()
        result[int(index)] = name, source + target
    return result


def main():
    if len(sys.argv) not in (3, 4) or not __debug__:
        raise SystemExit("Use python3 Tests/KeyboardMatrix.py SWIFT DOTNET_DLL [--markdown]")
    mac = probe([sys.argv[1]])
    pc = probe(["dotnet", sys.argv[2]])
    assert mac.keys() == pc.keys() and len(mac) == 163
    rows = {}
    for index in sorted(mac):
        name, flags = mac[index]
        assert pc[index][0] == name and name not in rows
        rows[name] = flags + pc[index][1]
    # Mac source, Mac destination, Windows source, Windows destination.
    assert Counter(rows.values()) == {
        "1111": 120, "1100": 1, "1101": 2, "0011": 18,
        "0000": 15, "0001": 1, "0111": 6,
    }
    for key in ("Control", "Meta", "Shift", "Alt"):
        assert all(rows[key + side] == "1111" for side in ("Left", "Right"))
    assert all(rows["Numpad" + str(k)] == "1111" for k in range(10))
    assert all(rows["F" + str(k)] == ("1111" if k <= 20 else "0011") for k in range(1, 25))
    assert rows["CapsLock"] == rows["Lang1"] == rows["Lang2"] == "1111"
    assert rows["Fn"] == "1100" and rows["Help"] == rows["NumpadClear"] == "0111"
    assert not any(s == "1" and t == "0" for value in rows.values() for s, t in (value[:2], value[2:]))
    combinations = [(0, 1), (0, 3), (2, 1), (2, 3)]
    pairs = [sum(v[start] == v[end] == "1" for v in rows.values()) for start, end in combinations]
    browser = ("BrowserBack","BrowserForward","BrowserRefresh","BrowserStop")
    assert all(rows[key]=="0111" for key in browser)
    assert pairs == [123, 122, 126, 144]
    if len(sys.argv) == 3:
        print("OK 163 key identities, Mac to Mac 123, Mac to Windows 122, Windows to Mac 126, Windows to Windows 144")
        return
    if sys.argv[3] != "--markdown":
        raise SystemExit("Unknown option")
    version = plistlib.loads((Path(__file__).resolve().parents[1] / "macOS/Info.plist").read_bytes())["CFBundleShortVersionString"]
    print("# Remote Rium " + version + """ 키 입력 대응표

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
|---|:---:|:---:|:---:|:---:|""")
    for code in sorted(rows, key=lambda name: (name.rstrip("0123456789"), int(name[len(name.rstrip("0123456789")):] or 0))):
        print("| " + code + " | " + " | ".join("△" if code in browser and i == 1 else "●" if bit == "1" else "—" for i,bit in enumerate(rows[code])) + " |")


if __name__ == "__main__":
    main()
