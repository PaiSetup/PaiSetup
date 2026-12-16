import re
import traceback
from enum import Enum


class TestStatus(Enum):
    Passed = "PASSED"
    Failed = "FAILED"
    Skipped = "SKIPPED"


class TestSkipped(Exception):
    pass


class TestCaseResult:
    def __init__(self, full_name):
        self.full_name = full_name
        self.status = TestStatus.Passed
        self.messages = []  # failures and skip reasons, printed in the summary
        self.report_sections = []  # longer content, e.g. tracebacks and logs, written to a report file on failure


class TestRunner:
    """
    Runs test cases defined by Step.test() and collects their results. Each case is logged as a separate operation,
    so it gets indented logs and its own entry in the flamegraph, like steps do in a normal run. A summary is logged
    when the service is finalized.

    A case fails when its function raises (e.g. a plain assert, which stops the case) or when one of the soft checks
    (expect(), expect_eq()) fails, which records the failure and lets the case continue.
    """

    def __init__(self, logger, name_filter):
        self._logger = logger
        self._name_filter = name_filter.lower() if name_filter else None
        self._current = None
        self._results = []

    def run(self, step, name, func, *args, **kwargs):
        """
        Runs func(*args, **kwargs) as a test case named name of the given step, unless it's filtered out by
        --test_filter. Returns True if the case passed or was skipped.

        The name must be in PascalCase. Keep it short and prefer nouns over verbs, e.g. RestartAfterReplug.
        """
        if not re.fullmatch(r"[A-Z][a-zA-Z0-9]*", name):
            raise ValueError(f'Test case name "{name}" of step {step.name} is not in PascalCase')
        full_name = f"{step.name}/{name}"
        if self._name_filter is not None and self._name_filter not in full_name.lower():
            return True

        self._current = TestCaseResult(full_name)
        self._logger.log(f"Test: {name}", short_message=name)
        with self._logger.indent():
            try:
                func(*args, **kwargs)
            except TestSkipped as e:
                self._current.status = TestStatus.Skipped
                self._current.messages.append(str(e))
            except Exception as e:
                self._current.status = TestStatus.Failed
                self._current.messages.append(f"{type(e).__name__}: {e}")
                self._current.report_sections.append(traceback.format_exc())

            result = self._current
            self._current = None
            self._results.append(result)
            self._log_result(result)
        return result.status != TestStatus.Failed

    def expect(self, condition, message):
        if not condition:
            self._current.status = TestStatus.Failed
            self._current.messages.append(message)
            self._logger.log(f"Check failed: {message}")
        return condition

    def expect_eq(self, actual, expected, message):
        return self.expect(actual == expected, f"{message}: expected {expected!r}, got {actual!r}")

    def skip(self, reason):
        raise TestSkipped(reason)

    def attach_report(self, title, content):
        """
        Attaches content (e.g. logs of an external program) to the current case. It's written to a report file only
        if the case fails.
        """
        self._current.report_sections.append(f"========== {title}\n{content}")

    def _log_result(self, result):
        details = f" ({'; '.join(result.messages)})" if result.messages else ""
        if result.status == TestStatus.Failed:
            report_name = "test_" + re.sub(r"[^a-zA-Z0-9]+", "_", result.full_name).strip("_")
            report = "\n\n".join(result.messages + result.report_sections)
            self._logger.push_warning_with_report(f"Test {result.full_name} failed{details}.", report_name, report)
        else:
            self._logger.log(f"{result.status.value}{details}")

    def finalize(self):
        with self._logger.indent("Test summary"):
            for result in self._results:
                self._logger.log(f"{result.status.value.ljust(7)} {result.full_name}")
            counts = {status: sum(1 for r in self._results if r.status == status) for status in TestStatus}
            self._logger.log(", ".join(f"{count} {status.value.lower()}" for status, count in counts.items()))

    def has_failures(self):
        return any(r.status == TestStatus.Failed for r in self._results)
