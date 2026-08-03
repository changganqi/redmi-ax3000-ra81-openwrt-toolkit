import tarfile
from pathlib import Path

ipk = Path(r".\mwan3-ipk\mwan3_2.10.13-1_all.ipk")
print(f"file={ipk}")
print(f"size={ipk.stat().st_size}")

with tarfile.open(ipk, "r:*") as outer:
    for member in outer.getmembers():
        print("member=", member.name, member.size)
        if member.name.endswith("control.tar.gz"):
            control = outer.extractfile(member).read()
            tmp = Path(r".\mwan3-ipk\control.tar.gz")
            tmp.write_bytes(control)
            with tarfile.open(tmp, "r:gz") as inner:
                for inner_member in inner.getmembers():
                    print(" control_member=", inner_member.name, inner_member.size)
                    if inner_member.name.endswith("control"):
                        text = inner.extractfile(inner_member).read().decode(
                            "utf-8", "replace"
                        )
                        print(text)
