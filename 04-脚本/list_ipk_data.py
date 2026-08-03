import tarfile
from pathlib import Path

import sys

ipk = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(r".\mwan3-ipk\mwan3_2.10.13-1_all.ipk")
out = ipk.with_suffix("").with_name(ipk.stem + "-data.tar.gz")
with tarfile.open(ipk, "r:*") as outer:
    for member in outer.getmembers():
        if member.name.endswith("data.tar.gz"):
            data = outer.extractfile(member).read()
            out.write_bytes(data)
            print(f"wrote {out}")
            with tarfile.open(out, "r:gz") as inner:
                for item in inner.getmembers():
                    print(item.name, item.size)
