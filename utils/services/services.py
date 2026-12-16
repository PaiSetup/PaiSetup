from utils.services.env import EnvManager
from utils.services.file_writer import FileWriter
from utils.services.logger import Logger
from utils.services.paths import Paths
from utils.services.perf_analyzer import PerfAnalyzer
from utils.services.testing import TestRunner


class Services:
    def __init__(self, pai_setup_dir, flags, enable_perf_analyzer, enable_logger, enable_testing, test_filter):
        self._pai_setup_dir = pai_setup_dir
        self._flags = flags
        self._enable_perf_analyzer = enable_perf_analyzer
        self._enable_logger = enable_logger
        self._enable_testing = enable_testing
        self._test_filter = test_filter

    def __enter__(self, *args, **kwargs):
        self._env = EnvManager()
        home = self._env.get("HOME")
        self._paths = Paths(home, self._pai_setup_dir)
        self._file_writer = FileWriter(home)
        self._perf_analyzer = PerfAnalyzer(self._pai_setup_dir, self._enable_perf_analyzer)
        self._logger = Logger(self._pai_setup_dir, self._perf_analyzer, self._enable_logger)
        self._testing = TestRunner(self._logger, self._test_filter) if self._enable_testing else None
        return self

    def __exit__(self, *args, **kwargs):
        """
        Service objects may require to be finalized to perform some cleanup operations or print
        their results.
        """
        self._env.finalize()
        self._paths.finalize()
        self._file_writer.finalize()
        if self._testing is not None:
            self._testing.finalize()  # Logs the summary, so it has to be before the logger
        self._logger.finalize()
        self._perf_analyzer.finalize()  # Has to be last

    def assign_to(self, target):
        target._env = self._env
        target._paths = self._paths
        target._flags = self._flags
        target._file_writer = self._file_writer
        target._perf_analyzer = self._perf_analyzer
        target._logger = self._logger
        target._testing = self._testing

    def get_logger(self):
        return self._logger
