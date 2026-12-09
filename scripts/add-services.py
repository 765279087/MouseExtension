import plistlib
import sys

path = sys.argv[1]
with open(path, 'rb') as handle:
    info = plistlib.load(handle)
info['NSServices'] = [
    {
        'NSMenuItem': {'default': 'MouseExtension/' + title},
        'NSMessage': 'runService',
        'NSPortName': 'MouseExtension',
        'NSUserData': action,
        'NSSendTypes': ['public.file-url'],
        'NSSendFileTypes': ['public.item'],
    }
    for title, action in [
        ('在终端中打开', 'openOtty'), ('复制当前路径', 'copyPath'),
        ('新建 TXT 文件', 'createTXT'), ('新建 Markdown 文件', 'createMD'),
    ]
]
with open(path, 'wb') as handle:
    plistlib.dump(info, handle, sort_keys=False)
