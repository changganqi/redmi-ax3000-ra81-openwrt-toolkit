import gzip
import re
from pathlib import Path

files = [
    Path(r".\mwan3-ipk\Packages.routing.gz"),
    Path(r".\mwan3-ipk\Packages.luci.gz"),
    Path(r".\mwan3-ipk\Packages.packages.gz"),
    Path(r".\mwan3-ipk\Packages.base.gz"),
]

targets = {
    "mwan3",
    "luci-app-mwan3",
    "luci-i18n-mwan3-zh-cn",
    "luci-i18n-mwan3-en",
    "ip-full",
    "iptables-mod-conntrack-extra",
    "iptables-mod-ipopt",
    "ipset",
    "resolveip",
    "libuci-lua",
    "liblua",
    "lua",
    "libbpf0",
    "libelf1",
    "zlib",
}

for file in files:
    print(f"--- {file}")
    if not file.exists():
        print("MISSING")
        continue
    text = gzip.open(file, "rt", encoding="utf-8", errors="replace").read()
    for stanza in re.split(r"\n\n+", text):
        match = re.search(r"^Package: (.+)$", stanza, re.M)
        if not match or match.group(1) not in targets:
            continue
        for line in stanza.splitlines():
            if re.match(
                r"^(Package|Version|Depends|Architecture|Filename|Size|Description):",
                line,
            ):
                print(line)
        print()
