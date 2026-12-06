# /// script
# dependencies = ["PyGObject"]
# ///

# Adapted from aster-void/nix-meltype's check-component.py (Unlicense).
# Test registration through the packaged XML, including the daemon's <exec>.
# The IBus and GLib typelibs are provided by the system.
import time

import gi

gi.require_version("IBus", "1.0")
from gi.repository import GLib, IBus

IBus.init()
bus = IBus.Bus()
assert bus.is_connected(), "Could not connect to ibus-daemon"

context = bus.create_input_context("meltype-component-check")
context.set_capabilities(IBus.Capabilite.PREEDIT_TEXT | IBus.Capabilite.FOCUS)
preedit = []
context.connect("update-preedit-text", lambda _context, text, *_: preedit.append(text.get_text()))
context.focus_in()
assert bus.set_global_engine("meltype"), "IBus failed to start Meltype"

for key in "ka":
    context.process_key_event(ord(key), 0, 0)

main = GLib.MainContext.default()
deadline = time.monotonic() + 5
while "か" not in preedit and time.monotonic() < deadline:
    main.iteration(False)
    time.sleep(0.01)

assert bus.get_global_engine().get_name() == "meltype"
assert "か" in preedit, f"No kana preedit received: {preedit!r}"
