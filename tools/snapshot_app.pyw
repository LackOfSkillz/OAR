"""Outrider snapshot: one click saves a character snapshot into Downloads.

    pythonw tools/snapshot_app.pyw        (the "Outrider Snapshot" desktop shortcut)

Gary, 2026-12-13: "a button I can click and it will save a character snapshot
in my downloads folder". The snapshot is the Markdown character report
(tools/char_report.lua): the full character record plus the Review page's
what-to-fix list, as Outrider saved them in game.

It only reads: WTF\\...\\SavedVariables\\Outrider.lua (WoW writes that file at
/reload and logout, so a snapshot shows the character as of the last one) and
writes one file into the Downloads folder. It never touches the game.

Snapshot holds the logic (tested without a screen in
companion/tests/test_snapshot_app.py); App is the Tk window.
"""

import json
import os
import queue
import subprocess
import sys
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NO_WINDOW = 0x08000000 if os.name == "nt" else 0


def downloads_dir():
    """The Windows Downloads folder (wherever Gary moved it), else ~/Downloads."""
    if os.name == "nt":
        try:
            import ctypes
            from ctypes import wintypes

            class GUID(ctypes.Structure):
                _fields_ = [("Data1", wintypes.DWORD), ("Data2", wintypes.WORD),
                            ("Data3", wintypes.WORD), ("Data4", ctypes.c_ubyte * 8)]

            # FOLDERID_Downloads {374DE290-123F-4565-9164-39C4925E467B}
            fid = GUID(0x374DE290, 0x123F, 0x4565, (ctypes.c_ubyte * 8)(0x91, 0x64, 0x39, 0xC4, 0x92, 0x5E, 0x46, 0x7B))
            out = ctypes.c_wchar_p()
            if ctypes.windll.shell32.SHGetKnownFolderPath(ctypes.byref(fid), 0, None, ctypes.byref(out)) == 0:
                path = out.value
                ctypes.windll.ole32.CoTaskMemFree(out)
                if path and os.path.isdir(path):
                    return path
        except Exception:
            pass
    return os.path.join(os.path.expanduser("~"), "Downloads")


def age(seconds):
    seconds = max(0, int(seconds))
    if seconds < 90:
        return "just now"
    if seconds < 5400:
        return "%d min ago" % round(seconds / 60)
    if seconds < 172800:
        return "%d hours ago" % round(seconds / 3600)
    return "%d days ago" % round(seconds / 86400)


class Snapshot:
    def __init__(self, root=ROOT, run=None, out_dir=None, now=time.time):
        self.root = root
        self.run = run or self._run
        self.out_dir = out_dir or downloads_dir()
        self.now = now

    # ------------------------------------------------------------ paths
    def config(self):
        try:
            with open(os.path.join(self.root, "tools", "local.json"), encoding="utf-8-sig") as fh:
                return json.load(fh)
        except (OSError, ValueError):
            return {}

    def saved_file(self):
        cfg = self.config()
        acct = cfg.get("wtfAccountDir")
        if not acct and cfg.get("wowRoot"):
            base = os.path.join(cfg["wowRoot"], cfg.get("flavor") or "_forever_", "WTF", "Account")
            try:
                dirs = [os.path.join(base, d) for d in os.listdir(base)
                        if d != "SavedVariables" and os.path.isdir(os.path.join(base, d))]
                acct = max(dirs, key=os.path.getmtime) if dirs else None
            except OSError:
                acct = None
        path = os.path.join(acct, "SavedVariables", "Outrider.lua") if acct else None
        return path if path and os.path.isfile(path) else None

    def saved_note(self):
        path = self.saved_file()
        if not path:
            return "No Outrider save yet: log in with Outrider, then /reload or log out."
        return "Saved by WoW %s. For the newest, type /reload in game (or log out) first." % age(self.now() - os.path.getmtime(path))

    # ------------------------------------------------------------ work
    def _run(self, args):
        cmd = [sys.executable, os.path.join(self.root, "tools", "lua.py")] + args
        p = subprocess.run(cmd, cwd=self.root, capture_output=True, text=True, creationflags=NO_WINDOW)
        return p.returncode, p.stdout + p.stderr

    def characters(self):
        """[(key, label)] newest record first; characters with no record last."""
        path = self.saved_file()
        if not path:
            raise RuntimeError(self.saved_note())
        code, text = self.run(["tools/char_report.lua", path, "--list"])
        if code != 0:
            raise RuntimeError(text.strip() or "could not read the save")
        rows = []
        for line in text.splitlines():
            parts = line.split("\t")
            if len(parts) == 4:
                key, level, cls, at = parts
                label = "%s  (level %s %s, record %s)" % (key, level, cls.title(), at)
                rows.append((at if at != "no record" else "", key, label))
        rows.sort(key=lambda r: r[0], reverse=True)
        return [(key, label) for _, key, label in rows]

    def save(self, key):
        """Write the snapshot for one character; returns the file's full path."""
        path = self.saved_file()
        if not path:
            raise RuntimeError(self.saved_note())
        os.makedirs(self.out_dir, exist_ok=True)
        quests = os.path.join(self.root, "private", "Outrider_Data_Quests", "Data.lua")
        # the full key as the name filter: only this character
        code, text = self.run(["tools/char_report.lua", path, self.out_dir,
                               quests if os.path.isfile(quests) else "", key, "stamp"])
        written = [l[len("wrote "):].split("  (")[0].strip() for l in text.splitlines() if l.startswith("wrote ")]
        if code != 0 or not written:
            raise RuntimeError(text.strip() or "no snapshot written")
        return os.path.normpath(written[0])


class App:   # pragma: no cover - needs a screen; the logic is in Snapshot
    def __init__(self, snap):
        import tkinter as tk
        self.snap, self.tk = snap, tk
        self.keys = []
        root = self.root = tk.Tk()
        root.title("Outrider snapshot")
        root.geometry("560x220")
        root.configure(bg="#0f1116")
        style = {"bg": "#0f1116", "fg": "#e8eaef", "anchor": "w", "justify": "left"}
        tk.Label(root, text="Save a character snapshot into Downloads", font=("Segoe UI", 12, "bold"),
                 bg="#0f1116", fg="#d4a84a", anchor="w").pack(fill="x", padx=12, pady=(12, 2))
        tk.Label(root, text="Pick a character, then Save. The file holds the record and the Review's list.",
                 **style).pack(fill="x", padx=12)
        self.choice = tk.StringVar(value="Reading your characters...")
        self.menu = tk.OptionMenu(root, self.choice, "Reading your characters...")
        self.menu.configure(bg="#161a22", fg="#e8eaef", activebackground="#232836", highlightthickness=0, anchor="w")
        self.menu.pack(fill="x", padx=12, pady=8)
        bar = tk.Frame(root, bg="#0f1116")
        bar.pack(fill="x", padx=12)
        self.save_btn = tk.Button(bar, text="Save snapshot", command=self.save, bg="#d4a84a", fg="#1c1405",
                                  font=("Segoe UI", 10, "bold"), state="disabled", padx=12)
        self.save_btn.pack(side="left")
        tk.Button(bar, text="Open Downloads", command=self.open_folder, bg="#161a22", fg="#e8eaef").pack(side="left", padx=8)
        tk.Button(bar, text="Refresh", command=self.load, bg="#161a22", fg="#e8eaef").pack(side="left")
        self.status = tk.Label(root, text=snap.saved_note(), wraplength=530, **style)
        self.status.pack(fill="x", padx=12, pady=(10, 4))
        self.last = None
        # worker threads never touch Tk: they put work here, the window runs it (Tk is single-threaded)
        self.inbox = queue.Queue()
        root.bind("<Escape>", lambda e: root.destroy())
        root.after(100, self.pump)
        self.load()

    def later(self, fn):
        self.inbox.put(fn)

    def pump(self):
        try:
            while True:
                self.inbox.get_nowait()()
        except queue.Empty:
            pass
        self.root.after(100, self.pump)

    def load(self):
        self.save_btn.configure(state="disabled")
        self.status.configure(text="Reading your characters...")

        def work():
            try:
                chars = self.snap.characters()
                self.later(lambda: self.fill(chars))
            except Exception as e:
                msg = str(e)
                self.later(lambda: self.status.configure(text=msg))
        threading.Thread(target=work, daemon=True).start()

    def fill(self, chars):
        menu = self.menu["menu"]
        menu.delete(0, "end")
        self.keys = chars
        for key, label in chars:
            menu.add_command(label=label, command=lambda l=label: self.choice.set(l))
        if chars:
            self.choice.set(chars[0][1])
            self.save_btn.configure(state="normal")
        self.status.configure(text=self.snap.saved_note())

    def save(self):
        label = self.choice.get()
        key = next((k for k, l in self.keys if l == label), None)
        if not key:
            return
        self.save_btn.configure(state="disabled")
        self.status.configure(text="Saving %s..." % key)

        def work():
            try:
                path = self.snap.save(key)
                self.last = path
                self.later(lambda: self.status.configure(text="Saved to Downloads: %s" % os.path.basename(path)))
            except Exception as e:
                msg = str(e)
                self.later(lambda: self.status.configure(text="Not saved: %s" % msg))
            self.later(lambda: self.save_btn.configure(state="normal"))
        threading.Thread(target=work, daemon=True).start()

    def open_folder(self):
        if os.name != "nt":
            return
        if self.last and os.path.isfile(self.last):
            subprocess.Popen(["explorer", "/select,", self.last])
        else:
            os.startfile(self.snap.out_dir)

    def run(self):
        self.root.mainloop()


def main():   # pragma: no cover
    App(Snapshot()).run()


if __name__ == "__main__":
    main()
