"""PDF(또는 악보 이미지) → MusicXML(.mxl) 변환기.

Audiveris(오픈소스 악보 인식 엔진)를 호출해서 결과 .mxl 파일만 꺼내 줍니다.
만들어진 .mxl 은 countin-player.html 의 "악보 파일" 에서 바로 열 수 있습니다.

사용법:
    python pdf2musicxml.py 악보.pdf                 # 악보.pdf 옆에 악보.mxl 생성
    python pdf2musicxml.py a.pdf b.pdf -o 결과폴더   # 여러 개 / 출력 폴더 지정
    python pdf2musicxml.py 악보폴더                  # 폴더 안의 PDF·이미지 전부
    (Windows) pdf2musicxml.bat 위로 PDF 를 끌어다 놓아도 됩니다.

Audiveris 위치는 자동으로 찾고, 못 찾으면 환경변수 AUDIVERIS 에 Audiveris.exe 경로를 지정하세요.
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

INPUT_EXTS = {".pdf", ".png", ".jpg", ".jpeg", ".tif", ".tiff", ".bmp"}


def find_audiveris():
    env = os.environ.get("AUDIVERIS")
    candidates = [Path(env)] if env else []
    for base in (os.environ.get("LOCALAPPDATA"), os.environ.get("ProgramFiles"), os.environ.get("ProgramFiles(x86)")):
        if base:
            candidates += [Path(base) / "Programs" / "Audiveris" / "Audiveris" / "Audiveris.exe",
                           Path(base) / "Audiveris" / "Audiveris.exe"]
    candidates += [Path("/Applications/Audiveris.app/Contents/MacOS/Audiveris"), Path("/opt/audiveris/bin/Audiveris")]
    for c in candidates:
        if c.is_file():
            return c
    found = shutil.which("Audiveris") or shutil.which("audiveris")
    return Path(found) if found else None


def collect_inputs(paths):
    files = []
    for p in map(Path, paths):
        if p.is_dir():
            files += sorted(f for f in p.iterdir() if f.suffix.lower() in INPUT_EXTS)
        elif p.is_file() and p.suffix.lower() in INPUT_EXTS:
            files.append(p)
        else:
            print(f"  건너뜀: {p} (없는 파일이거나 지원하지 않는 형식)")
    return files


def convert(audiveris, src, out_dir, keep_work):
    """src 하나를 변환. 만들어진 .mxl 경로 목록을 돌려줌 (악장이 여러 개면 여러 파일)."""
    work = Path(tempfile.mkdtemp(prefix="omr-"))
    try:
        cmd = [str(audiveris), "-batch", "-export", "-output", str(work), "--", str(src.resolve())]
        proc = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
        made = sorted(work.rglob("*.mxl"))
        results = []
        for m in made:
            dest = out_dir / m.name
            if dest.exists():
                dest.unlink()
            shutil.move(str(m), str(dest))
            results.append(dest)
        if not results:
            log = (proc.stdout or "") + (proc.stderr or "")
            tail = "\n".join(l for l in log.splitlines() if "WARN" in l or "ERROR" in l or "Exception" in l)[-1500:]
            print("    인식 결과가 없습니다. (스캔 품질이 낮거나 악보가 아닐 수 있음)")
            if tail:
                print("    --- Audiveris 메시지 ---\n    " + tail.replace("\n", "\n    "))
        if keep_work:
            keep = out_dir / f"{src.stem}.audiveris"
            shutil.copytree(work, keep, dirs_exist_ok=True)
            print(f"    작업 파일(.omr, 로그) 보관: {keep}")
        return results
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main():
    for s in (sys.stdout, sys.stderr):
        try:
            s.reconfigure(errors="replace")
        except Exception:
            pass
    ap = argparse.ArgumentParser(description="PDF/악보 이미지 → MusicXML(.mxl) 변환 (Audiveris 사용)")
    ap.add_argument("inputs", nargs="+", help="PDF·이미지 파일 또는 폴더")
    ap.add_argument("-o", "--output", help="결과 폴더 (기본: 원본 파일과 같은 폴더)")
    ap.add_argument("--keep", action="store_true", help="Audiveris 작업 파일(.omr, 로그)도 남기기 — Audiveris 에서 직접 고칠 때")
    args = ap.parse_intermixed_args()

    audiveris = find_audiveris()
    if not audiveris:
        print("Audiveris 를 찾지 못했습니다.\n"
              "  https://github.com/Audiveris/audiveris/releases 에서 설치하거나,\n"
              "  환경변수 AUDIVERIS 에 Audiveris.exe 경로를 지정하세요.")
        return 2

    files = collect_inputs(args.inputs)
    if not files:
        print("변환할 PDF/이미지 파일이 없습니다.")
        return 1

    ok, fail = [], []
    for i, src in enumerate(files, 1):
        out_dir = Path(args.output) if args.output else src.parent
        out_dir.mkdir(parents=True, exist_ok=True)
        print(f"[{i}/{len(files)}] {src.name} 인식 중... (페이지당 수십 초 걸릴 수 있어요)")
        t = time.time()
        made = convert(audiveris, src, out_dir, args.keep)
        if made:
            ok += made
            for m in made:
                print(f"    완료 → {m}  ({time.time() - t:.0f}초)")
        else:
            fail.append(src)

    print(f"\n성공 {len(ok)}개 / 실패 {len(fail)}개")
    if ok:
        print("countin-player 의 '악보 파일 → 파일 선택' 에서 .mxl 을 열면 됩니다.")
        print("인식이 틀린 부분은 MuseScore 등에서 .mxl 을 열어 고칠 수 있어요.")
    return 0 if not fail else 1


if __name__ == "__main__":
    sys.exit(main())
