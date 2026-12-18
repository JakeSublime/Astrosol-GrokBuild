"""Headless check: confirm Blender's writable folders stay inside art/_dump."""
import os
import sys

import bpy

DUMP = os.path.normcase(os.path.abspath(os.path.dirname(__file__)))


def _under_dump(path: str) -> bool:
    if not path:
        return False
    return os.path.normcase(os.path.abspath(path)).startswith(DUMP)


def main() -> None:
    print("BLENDER_VERSION", ".".join(str(n) for n in bpy.app.version))
    resources = [
        ("config", bpy.utils.user_resource("CONFIG")),
        ("scripts", bpy.utils.user_resource("SCRIPTS")),
        ("datafiles", bpy.utils.user_resource("DATAFILES")),
        ("extensions", bpy.utils.user_resource("EXTENSIONS")),
    ]
    leaked = []
    for name, path in resources:
        print(f"USER_{name.upper()}", path)
        if not _under_dump(path):
            leaked.append(f"{name}={path}")
    temp = os.environ.get("TEMP", "")
    tmp = os.environ.get("TMP", "")
    print("TEMP", temp)
    print("TMP", tmp)
    if not _under_dump(temp):
        leaked.append(f"TEMP={temp}")
    if not _under_dump(tmp):
        leaked.append(f"TMP={tmp}")
    marker = os.path.join(DUMP, "blender_check_ok.txt")
    if leaked:
        print("BLENDER_CHECK_LEAK", "; ".join(leaked))
        sys.exit(2)
    with open(marker, "w", encoding="utf-8") as handle:
        handle.write("ok\n")
    print("BLENDER_CHECK_OK", marker)


if __name__ == "__main__":
    main()
