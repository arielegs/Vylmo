"""Bundle all linked third-party libraries without editing Homebrew installations."""
import os, pathlib, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
P = pathlib.Path
app = P(sys.argv[1])
exe = app / "Contents/MacOS/PlayerApp"
dest = app / "Contents/Frameworks"
dest.mkdir(exist_ok=True)
def run(*args):
    return subprocess.check_output(args, text=True).strip()
def dependencies(binary):
    lines = run("otool","-L",binary).splitlines()[1:]
    return [line.strip().split(" (compatibility")[0] for line in lines]
def system(name):
    return name.startswith(("/usr/lib/","/System/Library/"))
def resolve(path, parent):
    if path.startswith("@loader_path/"):
        return (parent.parent / path.split("/",1)[1]).resolve(strict=True)
    if path.startswith("@rpath/"):
        for base in (parent.parent, P(os.environ["BREW_ROOT"])/"lib"):
            candidate = base / path.split("/",1)[1]
            if candidate.exists():
                return candidate.resolve()
    if not path.startswith("/"):
        raise ValueError(f"Unknown link {parent} -> {path}")
    return P(path).resolve(strict=True)

sources={exe:exe}
pending=[exe]
edits={}
while pending:
    target=pending.pop()
    source=sources[target]
    changes=[]
    if target!=exe:
        changes += ["-id","@rpath/"+target.name]
    for path in dependencies(source):
        if system(path):
            continue
        src=resolve(path,source)
        if src==source:
            continue
        local=dest/src.name
        if local in sources and sources[local]!=src:
            raise ValueError(f"Library name collision: {src}")
        if local not in sources:
            sources[local]=src
            pending.append(local)
        prefix="@executable_path/../Frameworks/" if target==exe else "@loader_path/"
        changes += ["-change",path,prefix+local.name]
    edits[target]=changes

def relocate(target):
    if target!=exe:
        shutil.copyfile(sources[target],target)
        target.chmod(0o755)
    if edits[target]:
        run("install_name_tool",*edits[target],target)
    for dep in dependencies(target):
        if system(dep) or dep=="@rpath/"+target.name:
            continue
        expected="@executable_path/../Frameworks/" if target==exe else "@loader_path/"
        if not dep.startswith(expected) or dest/P(dep).name not in sources:
            raise ValueError(f"Unbundled library {dep}")
    if target!=exe:
        run("codesign","--force","-s","-",target)

with ThreadPoolExecutor(6) as pool:
    list(pool.map(relocate,sources))
print(f"{len(sources)-1} libraries bundled")

# Record the exact local packages, plus notices shipped in their Homebrew kegs.
notices = app / "Contents/Resources/ThirdParty"
notices.mkdir(exist_ok=True)
inventory = []
for binary, source in sorted(sources.items()):
    if binary == exe:
        continue
    keg = next((p for p in source.parents if (p/"INSTALL_RECEIPT.json").is_file()),None)
    if not keg:
        inventory.append(f"{binary.name}\tunknown")
        continue
    name = keg.parent.name
    inventory.append(f"{binary.name}\t{name}\t{keg.name}")
    folder = notices/name
    if not folder.exists():
        folder.mkdir()
        for item in keg.iterdir():
            if item.is_file() and item.name.lower().startswith(("copying","copyright","license","licence","notice","authors","lgpl","gpl")):
                shutil.copyfile(item,folder/item.name)
(notices/"Components.txt").write_text("Vylmo local build. Bundled libraries and Homebrew package versions.\n"+ "\n".join(inventory)+"\n")
