"""Draw the self-contained GitHub cover, badges and download buttons from the app's own art."""
import base64
from pathlib import Path
import plistlib
from xml.sax.saxutils import escape

root = Path(__file__).resolve().parents[1]
version = plistlib.loads((root / "macOS/Info.plist").read_bytes())["CFBundleShortVersionString"]
blue = "#006ad8"
light = "#ffffff"
ink = "#1d1d1f"
font = "-apple-system, BlinkMacSystemFont, Segoe UI, Apple SD Gothic Neo, Malgun Gothic, sans-serif"


def picture(name, width, height, title, body):
    text = f"""<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{width}" height="{height}" viewBox="0 0 {width} {height}" role="img">
<title>{escape(title)}</title>
<g font-family="{font}">{body}</g>
</svg>
"""
    (root / "Tests" / ("Readme-" + name + ".svg")).write_text(text, encoding="utf-8")


art = base64.b64encode((root / f"Tests/devices-{version}.png").read_bytes()).decode("ascii")
picture("cover", 1600, 590, "Remote Rium · Tailscale로 연결된 컴퓨터를 한곳에서", f"""
<defs>
 <linearGradient id="wash" x2="1" y2=".65">
  <stop stop-color="#f5faff"/><stop offset="1" stop-color="#dcecff"/>
 </linearGradient>
 <linearGradient id="mark" x2=".45" y2="1">
  <stop stop-color="#5ac9ff"/><stop offset=".55" stop-color="#158afd"/><stop offset="1" stop-color="#0752ce"/>
 </linearGradient>
 <filter id="shadow" x="-20%" y="-20%" width="140%" height="150%">
  <feDropShadow dx="0" dy="10" stdDeviation="16" flood-color="#153e74" flood-opacity=".15"/>
 </filter>
</defs>
<rect width="1600" height="590" rx="34" fill="url(#wash)"/>
<g transform="translate(87,108)">
 <rect width="98" height="98" rx="24" fill="url(#mark)"/>
 <rect x="14" y="21" width="54" height="40" rx="7" stroke="white" stroke-width="4" fill="#ffffff" fill-opacity=".18"/>
 <rect x="30" y="36" width="56" height="44" rx="8" fill="white"/>
 <path d="M48 68l20-20m-18 0h18v18" fill="none" stroke="{blue}" stroke-width="5.7" stroke-linejoin="round" stroke-linecap="round"/>
</g>
<text x="81" y="324" font-size="92" font-weight="710" letter-spacing="-4.4" fill="{ink}">Remote Rium</text>
<text x="86" y="394" font-size="32" font-weight="480" letter-spacing="-.9" fill="#445368">Tailscale로 연결된 컴퓨터를 한곳에서</text>
<text x="88" y="477" font-size="23" font-weight="570" fill="{blue}">macOS　·　Windows　·　모바일 웹</text>
<rect x="798" y="43" width="730" height="504" rx="20" fill="white" filter="url(#shadow)"/>
<image x="808" y="51" width="710" height="488" preserveAspectRatio="xMidYMid meet" xlink:href="data:image/png;base64,{art}"/>
<rect x="798" y="43" width="730" height="504" rx="20" fill="none" stroke="#14294b" stroke-opacity=".12"/>
""")

def badge(name, width, label, fill):
    picture(name, width, 28, label, f"""
<rect x=".5" y=".5" width="{width-1}" height="27" rx="7" fill="#f1f4f8" stroke="#dbe0e7"/>
<text x="{width/2}" y="18.5" text-anchor="middle" fill="{fill}" font-weight="600" font-size="12.5">{label}</text>""")


badge("version", 119, "Version  v" + version, blue)
badge("platforms", 222, "macOS 13+   /   Windows 11 x64", ink)
badge("license", 102, "License  MIT", ink)


def download(name, title, detail, bg, fg):
    picture(name, 290, 68, title + " · " + detail, f"""
<rect x=".6" y=".6" width="288.8" height="66.8" rx="13" fill="{bg}" stroke="#a5b3c3" stroke-opacity=".5"/>
<g fill="none" stroke="{fg}" stroke-width="2.3" stroke-linejoin="round" stroke-linecap="round">
<path d="M33 22v17m-7-7 7 7 7-7M22 40v5h22v-5"/>
</g>
<text fill="{fg}" x="62" y="30" font-size="17.2" font-weight="680" letter-spacing="-.55">{title}</text>
<text fill="{fg}" x="62" y="50" font-size="12.5" opacity=".84" font-weight="500">{detail}</text>""")


download("mac", "macOS 다운로드", "Apple Silicon + Intel  ·  DMG", blue, light)
download("windows", "Windows 다운로드", "Windows 11 x64  ·  EXE", "#eaf3ff", blue)
picture("home", 260, 52, "콘텐츠리움 홈페이지 바로가기", f"""
<rect width="260" height="52" rx="12" fill="#eef4fb"/>
<text x="25" y="32" font-size="18.5" font-weight="700" fill="{ink}" letter-spacing="-.7">Contentrium<tspan fill="{blue}">.</tspan></text>
<text x="151" y="31" font-size="13" fill="{blue}" font-weight="550">홈페이지</text>
<path d="M222 32l12-12m-11 0h11v11" fill="none" stroke="{blue}" stroke-linecap="round" stroke-width="2"/>""")
