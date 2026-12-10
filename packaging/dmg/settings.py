# dmgbuild 配置：定义 DMG 窗口外观与图标布局
# 用法：dmgbuild -s packaging/dmg/settings.py -D app=<bardesk.app 路径> -D bg=<background.png> <输出 .dmg>

import os

app = defines.get("app", "build/bardesk.app")
background = defines.get("bg", "packaging/dmg/background.png")
version = defines.get("version", "0.1.0")

format = "UDZO"
files = [os.path.abspath(app)]
symlinks = {"Applications": "/Applications"}
background = os.path.abspath(background)

# 这是挂载后的卷图标；外层 .dmg 文件的 Finder 图标属于另一套元数据。
icon = os.path.abspath(os.path.join(app, "Contents", "Resources", "AppIcon.icns"))
icon_size = 128
text_size = 14

window_rect = ((400, 200), (660, 400))
icon_locations = {
    "bardesk.app": (165, 205),
    "Applications": (495, 205),
}
