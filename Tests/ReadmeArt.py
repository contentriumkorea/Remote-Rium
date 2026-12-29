"""Draw the self-contained GitHub cover, badges and download buttons from the app's own art."""
import base64
from pathlib import Path
import plistlib
from xml.sax.saxutils import escape

root = Path(__file__).resolve().parents[1]
version = plistlib.loads((root / "macOS/Info.plist").read_bytes())["CFBundleShortVersionString"]
violet = "#c7a6ff"
light = "#f6f5fe"
ink = "#1b1229"
font = "-apple-system, BlinkMacSystemFont, Segoe UI, Apple SD Gothic Neo, Malgun Gothic, sans-serif"


def picture(name, width, height, title, body):
    text = f"""<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{width}" height="{height}" viewBox="0 0 {width} {height}" role="img">
<title>{escape(title)}</title>
<g font-family="{font}">{body}</g>
</svg>
"""
    (root / "Tests" / ("Readme-" + name + ".svg")).write_text(text, encoding="utf-8")


art = base64.b64encode((root / "Web/Connection.jpg").read_bytes()).decode("ascii")
picture("cover", 1600, 526, "Remote Rium · Tailscale로 연결된 내 컴퓨터를 한곳에서", f"""
<defs>
 <linearGradient id="fade"><stop stop-color="#101016"/><stop offset=".29" stop-color="#101016"/>
 <stop offset=".49" stop-color="#101016" stop-opacity="0"/></linearGradient>
 <clipPath id="edge"><rect width="1600" height="526" rx="30"/></clipPath>
</defs>
<g clip-path="url(#edge)">
<rect width="1600" height="526" fill="#000"/>
<image x="348" y="-32" width="1230" height="587" preserveAspectRatio="xMidYMid meet" xlink:href="data:image/jpeg;base64,{art}"/>
<rect width="1600" height="526" fill="url(#fade)"/>
<g fill="{light}">
<text x="84" y="122" font-size="31" font-weight="700" letter-spacing="-1.2">Contentrium<tspan fill="{violet}">.</tspan></text>
<text x="79" y="259" font-size="94" font-weight="720" letter-spacing="-5.4">Remote <tspan fill="{violet}">Rium</tspan></text>
<text x="84" y="325" font-size="32" font-weight="450" letter-spacing="-1.3" fill="#c8d3d3">Tailscale로 연결된 내 컴퓨터를 한곳에서</text>
<circle cx="94" cy="417" r="6" fill="{violet}"/>
<text x="113" y="425" fill="{violet}" font-size="23" font-weight="560">macOS　 /　 Windows</text>
</g></g>""")


def badge(name, width, label, fill):
    picture(name, width, 28, label, f"""
<rect x=".5" y=".5" width="{width-1}" height="27" rx="7" fill="#1c1b26" stroke="#464155"/>
<text x="{width/2}" y="18.5" text-anchor="middle" fill="{fill}" font-weight="600" font-size="12.5">{label}</text>""")


badge("version", 119, "Release  v" + version, violet)
badge("platforms", 222, "macOS 13+   /   Windows 11 x64", light)
badge("license", 102, "License  MIT", light)


def download(name, title, detail, bg, fg):
    picture(name, 290, 68, title + " · " + detail, f"""
<rect x=".6" y=".6" width="288.8" height="66.8" rx="13" fill="{bg}" stroke="#a589cb" stroke-opacity=".5"/>
<g fill="none" stroke="{fg}" stroke-width="2.3" stroke-linejoin="round" stroke-linecap="round">
<path d="M33 22v17m-7-7 7 7 7-7M22 40v5h22v-5"/>
</g>
<text fill="{fg}" x="62" y="30" font-size="17.2" font-weight="680" letter-spacing="-.55">{title}</text>
<text fill="{fg}" x="62" y="50" font-size="12.5" opacity=".84" font-weight="500">{detail}</text>""")


download("mac", "macOS 다운로드", "Apple Silicon + Intel  ·  ZIP", violet, ink)
download("windows", "Windows 다운로드", "Windows 11 x64  ·  EXE", "#232233", light)
picture("home", 260, 52, "콘텐츠리움 홈페이지 바로가기", f"""
<rect width="260" height="52" rx="12" fill="#201d2c"/>
<text x="25" y="32" font-size="18.5" font-weight="700" fill="{light}" letter-spacing="-.7">Contentrium<tspan fill="{violet}">.</tspan></text>
<text x="151" y="31" font-size="13" fill="{violet}" font-weight="550">홈페이지</text>
<path d="M222 32l12-12m-11 0h11v11" fill="none" stroke="{violet}" stroke-linecap="round" stroke-width="2"/>""")
