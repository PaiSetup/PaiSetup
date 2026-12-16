import json
import os
import shlex
import shutil
import tempfile
import time
from pathlib import Path

from utils.command import *


class AwesomeLuaError(Exception):
    pass


class AwesomeTestSession:
    """
    Runs AwesomeWM with the PaiSetup config nested in Xephyr, so the real session of the user is not affected. It uses
    a free display and a private D-Bus session, so awesome-client talks to the nested instance. The config is loaded
    by harness.lua, which provides the T API used by the methods of this class.

    Xephyr has a single output, which is turned into a RandR monitor named "A" in the leftmost slot. Other screens are
    fake screens created by the harness, named by the tests. Screens occupy slots of the monitor size placed left to
    right, so slot 1 is the first one right of "A".
    """

    def __init__(self, step, state_file_content=None):
        self._tests = step._testing
        self._logger = step._logger
        self._home = step._paths.home()
        self._tests_dir = Path(__file__).parent
        self._config_dir = self._tests_dir.parent / "config"
        self._monitor_size = (1920, 1080)
        self._xephyr_title = "PaiSetupTests"  # Matched by a rule of the PaiSetup config, which puts Xephyr on the draw tag
        self._fake_screens = {"B": 1, "C": 2}  # Name to slot
        self._stub_services = [  # Services running commands which are slow or have side effects, not needed by tests
            "services.packages",
            "services.multimedia_sync",
            "services.plex",
            "services.spieven",
            "services.repos",
            "services.disk_usage",
            "services.system_usage",
            "services.trash",
            "services.audio_switch",
            "services.rpi_led",
        ]
        self._state_file_content = state_file_content
        self._dir = None
        self._display = None
        self._dbus_pid = None
        self._xephyr = None
        self._awesome = None
        self._windows = []

    # ------------------------------------------------------------------------------------------------- Lifecycle
    def __enter__(self):
        if "DISPLAY" not in os.environ:
            self._tests.skip("Xephyr needs a host X display")
        for program in ["Xephyr", "xrandr", "awesome", "awesome-client", "dbus-daemon", "alacritty"]:
            if shutil.which(program) is None:
                self._tests.skip(f"{program} is not installed")

        try:
            self._start()
        except BaseException:
            self._stop()
            raise
        return self

    def __exit__(self, exc_type, exc_value, traceback):
        try:
            errors = self.harness_errors()
            if exc_type is None and errors:
                raise AssertionError(f"Lua errors occurred: {errors}")
        finally:
            self._attach_logs()
            self._stop()

    def _start(self):
        self._dir = Path(tempfile.mkdtemp(prefix="pai_awesome_test_"))
        self._display = self._find_free_display()
        self._logger.log(f"Starting Xephyr on {self._display}")

        output = run_command("dbus-daemon --session --fork --print-address=1 --print-pid=1", stdout=Stdout.return_back()).stdout
        dbus_address, dbus_pid = output.split()
        self._dbus_pid = int(dbus_pid)

        self._env = dict(os.environ)
        self._env.update(
            {
                "DISPLAY": self._display,
                "DBUS_SESSION_BUS_ADDRESS": dbus_address,
                "WM": "awesome",
                "PAI_TEST_DIR": str(self._dir),
                "PAI_TEST_CONFIG_DIR": str(self._config_dir),
            }
        )

        # Xephyr is a client of the host display, so it gets the original environment
        monitor_width, monitor_height = self._monitor_size
        width = monitor_width * (1 + max(self._fake_screens.values(), default=0))
        # Title makes the PaiSetup config of the user's session put the window out of the way, on the draw tag
        self._xephyr = run_command(
            f'Xephyr {self._display} -title "{self._xephyr_title}" -no-host-grab -br -ac -noreset -screen {width}x{monitor_height}',
            background=True,
        )
        self.wait_until(self._is_xephyr_ready, "Xephyr to start")
        self.set_xephyr_monitor()
        xresources = self._home / ".config/PaiSetup/awesome/Xresources"
        if xresources.is_file():
            run_command(f"xrdb {xresources}", env=self._env)

        if self._state_file_content is not None:
            self.state_file.write_text(self._state_file_content)

        self._write_params()
        self._logger.log("Starting AwesomeWM")
        with open(self._dir / "awesome.log", "w") as log_file:
            command = f"awesome -c {self._tests_dir / 'harness.lua'}"
            self._awesome = run_command(
                command, background=True, stdout=Stdout.print_to_file(log_file), stderr=Stdout.print_to_file(log_file), env=self._env
            )
        self.wait_until(lambda: self._startup_count() == 1, "AwesomeWM to start")

    def _stop(self):
        # Terminated rather than killed, so Xephyr removes its lock file and socket
        for command in [self._awesome] + self._windows + [self._xephyr]:
            if command is not None:
                command.terminate()
        if self._dbus_pid is not None:
            os.kill(self._dbus_pid, 9)
        if self._display is not None:
            self.state_file.unlink(missing_ok=True)
        if self._dir is not None:
            shutil.rmtree(self._dir)

    def _find_free_display(self):
        # A display is taken if its lock file names a running process. Lock files of dead processes are stale, X servers
        # replace them.
        for number in range(20, 100):
            try:
                pid = int(Path(f"/tmp/.X{number}-lock").read_text().strip())
            except FileNotFoundError:
                return f":{number}"
            if not Path(f"/proc/{pid}").exists():
                return f":{number}"
        raise RuntimeError("No free X display found")

    def _is_xephyr_ready(self):
        try:
            run_command("xrandr --listmonitors", env=self._env)
            return True
        except CommandError:
            return False

    def _write_params(self, fake_screens=None):
        if fake_screens is not None:
            self._fake_screens = fake_screens
        params = {
            "fake_screens": [self._get_screen_geometry(name, slot) for name, slot in self._fake_screens.items()],
            "stub_services": self._stub_services,
        }
        (self._dir / "params.json").write_text(json.dumps(params))

    def _get_screen_geometry(self, name, slot):
        width, height = self._monitor_size
        return {"name": name, "x": slot * width, "y": 0, "width": width, "height": height}

    def _attach_logs(self):
        if self._dir is None:
            return
        for name in ["harness.log", "awesome.log"]:
            path = self._dir / name
            if path.is_file():
                self._tests.attach_report(name, path.read_text())

    # ------------------------------------------------------------------------------------------------- Utilities
    def wait_until(self, predicate, description, timeout=10):
        deadline = time.monotonic() + timeout
        while not predicate():
            if time.monotonic() > deadline:
                raise TimeoutError(f"Timed out waiting for {description}")
            time.sleep(0.05)

    def _read_harness_log(self):
        path = self._dir / "harness.log"
        return path.read_text().splitlines() if path.is_file() else []

    def _startup_count(self):
        return self._read_harness_log().count("STARTUP")

    def harness_errors(self):
        if self._dir is None:
            return []
        return [line for line in self._read_harness_log() if line.startswith("ERROR")]

    def lua(self, code):
        """
        Runs Lua code in the nested AwesomeWM and returns its result decoded from JSON. The code may use the T API of
        harness.lua and has to "return" its result.
        """
        wrapped = f"return T.call(function() {code} end)"
        output = run_command(f"awesome-client {shlex.quote(wrapped)}", stdout=Stdout.return_back(), env=self._env).stdout
        # awesome-client prints a returned string as: string "..."
        output = output.strip()
        if not (output.startswith('string "') and output.endswith('"')):
            raise AwesomeLuaError(f"Unexpected awesome-client output: {output}")
        result = json.loads(output[len('string "') : -1])
        if not result["ok"]:
            raise AwesomeLuaError(result.get("result"))
        return result.get("result")

    def xrandr(self, args):
        run_command(f"xrandr {args}", env=self._env)

    @property
    def state_file(self):
        return Path(f"/tmp/awesomewm-screen-state{self._display}.json")

    def take_loaded_state_file(self):
        """
        Returns content of the ScreenState file from the last restart, as seen by the harness before AwesomeWM loaded
        and deleted it, or None if there was no file.
        """
        path = self._dir / "loaded_screen_state.json"
        if not path.is_file():
            return None
        content = json.loads(path.read_text())
        path.unlink()
        return content

    # ------------------------------------------------------------------------------------------------- AwesomeWM control
    def restart(self, fake_screens=None):
        """
        Restarts AwesomeWM. Optionally changes fake screens present at startup, which simulates connecting or
        disconnecting monitors during the restart.
        """
        self._write_params(fake_screens)
        count = self._startup_count()
        # Delayed, so awesome-client gets a reply before AwesomeWM goes down
        self.lua("require('gears').timer.delayed_call(awesome.restart)")
        self.wait_until(lambda: self._startup_count() == count + 1, "AwesomeWM to restart")

    def quit(self):
        self.lua("require('gears').timer.delayed_call(awesome.quit)")
        self.wait_until(lambda: self._awesome._process.poll() is not None, "AwesomeWM to quit")

    def screens(self):
        return {s["name"]: s for s in self.lua("return T.screens()")}

    def selected_tags(self):
        return {name: s.get("selected_tag") for name, s in self.screens().items()}

    def clients(self):
        """Returns clients, except of the home panel ones, keyed by class."""
        return {c["class"]: c for c in self.lua("return T.clients()") if not c["is_home_panel"]}

    def home_panel_clients(self):
        return [c for c in self.lua("return T.clients()") if c["is_home_panel"]]

    def open_window(self, window_class):
        command = f"alacritty --class {window_class},{window_class} -e sleep infinity"
        self._windows.append(run_command(command, background=True, env=self._env))
        self.wait_until(lambda: window_class in self.clients(), f"window {window_class} to open")

    def open_test_xephyr(self):
        # Xephyr like the one of this session, nested in it, to check how the config of the user's session handles it
        display = self._find_free_display()
        command = f'Xephyr {display} -title "{self._xephyr_title}" -no-host-grab -br -ac -noreset -screen 640x480'
        self._windows.append(run_command(command, background=True, env=self._env))
        self.wait_until(lambda: "Xephyr" in self.clients(), "nested Xephyr to open")

    def set_xephyr_monitor(self):
        # Turns the output of Xephyr into RandR monitor A in slot 0
        width, height = self._monitor_size
        self.xrandr(f"--setmonitor A {width}/500x{height}/300+0+0 default")

    def add_screen(self, name, slot):
        g = self._get_screen_geometry(name, slot)
        self.lua(f"T.add_screen({json.dumps(name)}, {g['x']}, {g['y']}, {g['width']}, {g['height']})")

    def remove_screens(self, *names):
        """Removes screens in a single main loop iteration, like when multiple monitors are disconnected at once."""
        self.lua(" ".join(f"T.remove_screen({json.dumps(name)})" for name in names))

    def place(self, window_class, screen_name, tag_indices):
        self.lua(f"T.place({json.dumps(window_class)}, {json.dumps(screen_name)}, {{{', '.join(map(str, tag_indices))}}})")

    def select_tag(self, screen_name, index):
        self.lua(f"T.select_tag({json.dumps(screen_name)}, {index})")


class AwesomeTests:
    # Layout used by most tests: windows on different screens and tags, including multiple tags at once
    LAYOUT = {
        "T1": ("B", [2]),
        "T2": ("B", [5, 6]),
        "T3": ("C", [3]),
        "T4": ("A", [4]),
        "T5": ("B", [2]),
    }
    LAYOUT_SELECTED_TAGS = {"A": 4, "B": 7, "C": 8}
    LAYOUT_ON_B = {"T1": ("B", [2]), "T2": ("B", [5, 6]), "T5": ("B", [2])}

    def __init__(self, step):
        self._step = step
        self._tests = step._testing

    def run(self):
        # fmt: off
        cases = [
            ("Replug",                                        self._test_unplug_and_replug),
            ("RepeatedReplug",                                self._test_repeated_unplug_and_replug),
            ("TagChangeAfterUnplug",                          self._test_moved_to_tag_after_unplug),
            ("TagToggleAfterUnplug",                          self._test_toggled_tag_after_unplug),
            ("ScreenChangeAfterUnplug",                       self._test_moved_to_screen_after_unplug),
            ("DifferentMonitorInPlaceOfUnplugged",            self._test_different_monitor),
            ("TwoMonitorsUnpluggedAtOnce",                    self._test_two_monitors_unplugged_at_once),
            ("ParkedWindowOnMonitorUnpluggedLater",           self._test_window_parked_on_unplugged_monitor),
            ("HomeTagOnUnpluggedMonitor",                     self._test_home_tag_selected),
            ("HomePanelAndStickyWindows",                     self._test_home_panel_and_sticky_windows),
            ("WindowOpenedWhileUnplugged",                    self._test_window_opened_while_unplugged),
            ("FloatingWindow",                                self._test_floating_window),
            ("RandrMonitorReplug",                            self._test_randr_monitor),
            ("RestartAfterReplug",                            self._test_restart_after_replug),
            ("MonitorBackAfterRestartWhileUnplugged",         self._test_restart_while_unplugged_monitor_back),
            ("MonitorStillMissingAfterRestartWhileUnplugged", self._test_restart_while_unplugged_monitor_missing),
            ("RestartWithNoSelectedTag",                      self._test_restart_with_no_selected_tag),
            ("RestartAfterWaitingWindowClosed",               self._test_restart_after_waiting_window_closed),
            ("CorruptStateFile",                              self._test_corrupt_state_file),
            ("NoStateFileAfterQuit",                          self._test_quit),
            ("TestXephyrPlacement",                           self._test_test_xephyr_rule),
        ]
        # fmt: on
        for name, func in cases:
            self._tests.run(self._step, name, func)

    # ------------------------------------------------------------------------------------------------- Helpers
    def _session(self, state_file_content=None):
        return AwesomeTestSession(self._step, state_file_content)

    def _open_layout(self, s):
        for window_class, (screen_name, tag_indices) in self.LAYOUT.items():
            s.open_window(window_class)
            s.place(window_class, screen_name, tag_indices)
        for screen_name, index in self.LAYOUT_SELECTED_TAGS.items():
            s.select_tag(screen_name, index)

    def _expect_placements(self, s, expected, context):
        clients = s.clients()
        for window_class, placement in expected.items():
            c = clients.get(window_class)
            actual = (c["screen"], c["tags"]) if c else None
            self._tests.expect_eq(actual, placement, f"{context}: placement of {window_class}")

    def _expect_saved(self, s, expected, context):
        clients = s.clients()
        for window_class, placement in expected.items():
            saved = clients[window_class].get("saved_placement")
            actual = (saved["output"], saved["tag_indices"]) if saved else None
            self._tests.expect_eq(actual, placement, f"{context}: saved placement of {window_class}")

    def _expect_layout(self, s, context):
        self._expect_placements(s, self.LAYOUT, context)
        self._expect_saved(s, {window_class: None for window_class in self.LAYOUT}, context)
        self._tests.expect_eq(s.selected_tags(), self.LAYOUT_SELECTED_TAGS, f"{context}: selected tags")

    # ------------------------------------------------------------------------------------------------- Unplugging
    def _test_unplug_and_replug(self):
        with self._session() as s:
            self._open_layout(s)
            s.remove_screens("B")
            self._tests.expect("B" not in s.screens(), "B is removed")
            self._expect_saved(s, {**self.LAYOUT_ON_B, "T3": None, "T4": None}, "After unplug")
            s.add_screen("B", 1)
            self._expect_layout(s, "After replug")

    def _test_repeated_unplug_and_replug(self):
        with self._session() as s:
            self._open_layout(s)
            for i in range(5):
                s.remove_screens("B")
                s.add_screen("B", 1)
                self._expect_layout(s, f"Replug {i + 1}")

    def _test_moved_after_unplug(self, move_code):
        with self._session() as s:
            self._open_layout(s)
            s.remove_screens("B")
            s.lua(move_code)
            moved = s.clients()["T1"]
            self._tests.expect(moved.get("saved_placement") is None, "Saved placement is cleared after the move")
            s.add_screen("B", 1)
            self._expect_placements(s, {"T1": (moved["screen"], moved["tags"])}, "After replug")
            self._expect_placements(s, {"T2": ("B", [5, 6]), "T5": ("B", [2])}, "After replug")

    def _test_moved_to_tag_after_unplug(self):
        self._test_moved_after_unplug('local c = T.client("T1") c:move_to_tag(c.screen.tags[6])')

    def _test_toggled_tag_after_unplug(self):
        self._test_moved_after_unplug('local c = T.client("T1") c:toggle_tag(c.screen.tags[7])')

    def _test_moved_to_screen_after_unplug(self):
        move_code = 'local c = T.client("T1") c:move_to_screen(c.screen == T.screen("A") and T.screen("C") or T.screen("A"))'
        self._test_moved_after_unplug(move_code)

    def _test_different_monitor(self):
        with self._session() as s:
            self._open_layout(s)
            s.remove_screens("B")
            s.add_screen("D", 1)
            self._expect_saved(s, self.LAYOUT_ON_B, "After connecting D")
            self._tests.expect(all(c["screen"] != "D" for c in s.clients().values()), "No window is moved to D")
            s.remove_screens("D")
            s.add_screen("B", 1)
            self._expect_layout(s, "After replugging B")

    def _test_two_monitors_unplugged_at_once(self):
        with self._session() as s:
            self._open_layout(s)
            s.remove_screens("B", "C")
            self._expect_saved(s, {**self.LAYOUT_ON_B, "T3": ("C", [3])}, "After unplug")
            s.add_screen("C", 2)
            self._expect_placements(s, {"T3": ("C", [3])}, "After replugging C")
            self._expect_saved(s, self.LAYOUT_ON_B, "After replugging C")
            s.add_screen("B", 1)
            self._expect_layout(s, "After replugging B")

    def _test_window_parked_on_unplugged_monitor(self):
        with self._session() as s:
            self._open_layout(s)
            # AwesomeWM moves windows of a removed screen to the screen under their position. Float T1 near the right
            # edge of B, so it's moved to C.
            s.lua('local c = T.client("T1") c.floating = true c:geometry({ x = 3600, y = 300, width = 200, height = 200 })')
            s.remove_screens("B")
            assert s.clients()["T1"]["screen"] == "C", "T1 is expected to be parked on C"
            s.remove_screens("C")
            self._expect_saved(s, {"T1": ("B", [2])}, "After unplugging C")
            s.add_screen("C", 2)
            self._expect_saved(s, {"T1": ("B", [2])}, "After replugging C")
            s.add_screen("B", 1)
            self._expect_placements(s, {"T1": ("B", [2])}, "After replugging B")

    def _test_home_tag_selected(self):
        with self._session() as s:
            self._open_layout(s)
            s.select_tag("B", 9)
            s.remove_screens("B")
            s.add_screen("B", 1)
            self._tests.expect_eq(s.selected_tags()["B"], 9, "Selected tag of B")
            self._tests.expect(s.lua('return T.client("T1").screen.selected_tag.is_home') is True, "Home tag is selected")

    def _test_home_panel_and_sticky_windows(self):
        with self._session() as s:
            self._open_layout(s)
            s.place("T4", "B", [3])
            s.lua('T.client("T4").sticky = true')
            s.wait_until(lambda: len(s.home_panel_clients()) == 3, "home panel clients of all screens")
            s.remove_screens("B")
            s.wait_until(lambda: len(s.home_panel_clients()) == 2, "home panel client of B to be killed")
            self._tests.expect(all(c.get("saved_placement") is None for c in s.home_panel_clients()), "Home panel clients are not saved")
            self._expect_saved(s, {"T4": None}, "After unplug")
            sticky = s.clients()["T4"]
            s.add_screen("B", 1)
            s.wait_until(lambda: len(s.home_panel_clients()) == 3, "home panel client of B to be launched again")
            self._expect_placements(s, {"T4": (sticky["screen"], sticky["tags"])}, "After replug")

    def _test_window_opened_while_unplugged(self):
        with self._session() as s:
            self._open_layout(s)
            s.remove_screens("B")
            s.open_window("T6")
            opened = s.clients()["T6"]
            s.add_screen("B", 1)
            self._expect_placements(s, {"T6": (opened["screen"], opened["tags"])}, "After replug")
            self._expect_saved(s, {"T6": None}, "After replug")

    def _test_floating_window(self):
        with self._session() as s:
            self._open_layout(s)
            s.lua('local c = T.client("T1") c.floating = true c:geometry({ x = 2300, y = 200, width = 400, height = 300 })')
            s.remove_screens("B")
            s.add_screen("B", 1)
            self._expect_placements(s, {"T1": ("B", [2])}, "After replug")
            g = s.clients()["T1"]["geometry"]
            b = s.screens()["B"]["geometry"]
            inside = b["x"] <= g["x"] and g["x"] + g["width"] <= b["x"] + b["width"]
            self._tests.expect(inside, f"T1 is inside B after replug, geometry: {g}")

    def _test_randr_monitor(self):
        with self._session() as s:
            self._open_layout(s)
            # Without monitor A, Xephyr reports its output as a monitor named "default"
            s.xrandr("--delmonitor A")
            s.wait_until(lambda: "A" not in s.screens(), "A to be removed")
            self._expect_saved(s, {"T4": ("A", [4])}, "After unplug")
            s.set_xephyr_monitor()
            s.wait_until(lambda: "A" in s.screens(), "A to be added")
            self._expect_layout(s, "After replug")

    # ------------------------------------------------------------------------------------------------- Restarting
    def _test_restart_after_replug(self):
        with self._session() as s:
            self._open_layout(s)
            # Replugging B makes its tags last in the list of all tags, unlike after the restart. AwesomeWM's own
            # restoring by _NET_WM_DESKTOP would move the windows to wrong screens.
            s.remove_screens("B")
            s.add_screen("B", 1)
            s.restart()
            self._expect_layout(s, "After restart")

            state = s.take_loaded_state_file()
            self._tests.expect(state is not None, "State file named after the display was loaded")
            self._tests.expect_eq(len(state["clients"]) if state else None, len(self.LAYOUT), "Number of clients in the state file")
            self._tests.expect(not s.state_file.exists(), "State file is deleted after loading")

    def _test_restart_while_unplugged_monitor_back(self):
        with self._session() as s:
            self._open_layout(s)
            s.remove_screens("B")
            s.restart()
            self._expect_layout(s, "After restart")

    def _test_restart_while_unplugged_monitor_missing(self):
        with self._session() as s:
            self._open_layout(s)
            s.remove_screens("B")
            s.restart(fake_screens={"C": 2})
            self._expect_saved(s, self.LAYOUT_ON_B, "After restart")
            s.add_screen("B", 1)
            self._expect_layout(s, "After replug")

    def _test_restart_with_no_selected_tag(self):
        with self._session() as s:
            self._open_layout(s)
            s.lua('T.select_no_tag("C")')
            s.restart()
            selected = s.selected_tags()
            self._tests.expect_eq((selected["A"], selected["B"]), (4, 7), "Selected tags of A and B")
            self._expect_placements(s, self.LAYOUT, "After restart")

    def _test_restart_after_waiting_window_closed(self):
        with self._session() as s:
            self._open_layout(s)
            s.remove_screens("B")
            s.lua('T.client("T5"):kill()')
            s.wait_until(lambda: "T5" not in s.clients(), "T5 to close")
            s.restart()
            self._expect_placements(s, {"T1": ("B", [2]), "T2": ("B", [5, 6])}, "After restart")

    def _test_corrupt_state_file(self):
        with self._session(state_file_content='{"selected_tags": {"B": 3}, "clients": [ {broken') as s:
            self._tests.expect(not s.state_file.exists(), "Corrupt state file is deleted")
            self._tests.expect_eq(s.selected_tags(), {"A": 1, "B": 1, "C": 1}, "Selected tags")

    def _test_quit(self):
        with self._session() as s:
            self._open_layout(s)
            s.remove_screens("B")
            s.quit()
            self._tests.expect(not s.state_file.exists(), "No state file after quitting")

    # ------------------------------------------------------------------------------------------------- Rules
    def _test_test_xephyr_rule(self):
        with self._session() as s:
            s.open_window("T1")
            s.place("T1", "A", [1])
            s.select_tag("A", 1)
            s.lua('client.focus = T.client("T1")')
            s.open_test_xephyr()
            xephyr = s.clients()["Xephyr"]
            self._tests.expect_eq(xephyr["tags"], [7], "Tags of Xephyr")
            self._tests.expect_eq(s.selected_tags()["A"], 1, "Selected tag of A")
            self._tests.expect_eq(s.lua("return client.focus and client.focus.class"), "T1", "Focused window")
