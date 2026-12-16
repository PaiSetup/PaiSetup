#!/usr/bin/env python3

import argparse
import sys
from pathlib import Path

from steps.step import Step
from utils.argparser_utils import EnumAction, PathAction, SetupModeAction
from utils.dependency_dispatcher import DependencyResolutionMode
from utils.execute_steps import execute_steps
from utils.os_function import OperatingSystem
from utils.services.services import Services
from utils.services.setup_flags import SetupFlags
from utils.setup_mode import SetupMode

# Prepare common paths
pai_setup_dir = Path(__file__).parent

# Gather all available setup modes
setup_modes = SetupMode.find_setup_modes()

# Parse command-line arguments
# fmt: off
arg_parser = argparse.ArgumentParser(description="Setup computer environment.", allow_abbrev=False)
arg_parser.add_argument("-m", "--mode", default=SetupMode.retrieve_last_mode(pai_setup_dir, setup_modes), action=SetupModeAction, setup_modes=setup_modes, help="Setup mode - chooses packages to install")
arg_parser.add_argument("-k", "--skip_packages", action="store_true", help="Skip package installation.")
query_group = arg_parser.add_argument_group("querying", "Print some information and exit without running any steps.")
query_group.add_argument("-l", "--list_steps", action="store_true", help="show setup steps to be run and exit")
query_group.add_argument("-p", "--list_packages", action="store_true", help="show packages to be installed and exit")
test_group = arg_parser.add_argument_group("testing", "Run automated tests of steps instead of setting up the machine. Options not related to step selection are ignored.")
test_group.add_argument("-t", "--test", action="store_true", help="Run tests of enabled steps without performing them. With --list_steps, list only steps which have tests.")
test_group.add_argument("--test_filter", metavar="TEXT", help="Run only test cases whose name contains this text (case insensitive). Names have \"Step/CaseName\" format.")
strict_group = arg_parser.add_argument_group("strictness", "Skip optimizations to be more resilient at the cost of longer execution.")
strict_group.add_argument("-f", "--strict_full", action="store_true", help="Enable all --strict_* options.")
strict_group.add_argument("--strict_download", action="store_true", help="Skip downloading optimizations. Fetch git repositories and download files even if they are already present.")
strict_group.add_argument("--strict_build", action="store_true", help="Skip compilation optimizations. Build binaries even if they are already present.")
strict_group.add_argument("--strict_install", action="store_true", help="Skip package installation optimizations. Try to install packages even if they are already installed.")
strict_group.add_argument("--strict_config", action="store_true", help="Skip configuration optimizations. Apply settings and generate content even if they are already present.")
if OperatingSystem.current().is_windows():
    strict_group.add_argument("--strict_explorer", action="store_true", help="Restart Windows Explorer.")
debug_group = arg_parser.add_argument_group("debug", "Developer options. Use with caution, they can break the setup process.")
debug_group.add_argument("-s", "--step_whitelist", nargs="+", metavar="STEP", help="Limit executed steps by names. Note that other steps may be implicitly enabled due to dependencies. Mutually exclusive with --step-blacklist.")
debug_group.add_argument("-e", "--step_blacklist", nargs="+", metavar="STEP", help="Exclude steps from execution. Note that other steps may be implicitly enabled due to dependencies. Mutually exclusive with --step-whitelist.")
debug_group.add_argument("-a", "--pause", action="store_true", help="Enable pause mode. Execution will stop and wait for user input before every Step.perform(). Press Enter to proceed.")
debug_group.add_argument("-d", "--dependency_resolution_mode", type=DependencyResolutionMode, default=DependencyResolutionMode.pull_and_push, action=EnumAction, help="Decide which dependency types are used for implicit dependency resolution.")
debug_group.add_argument("-u", "--allow_unsatisfied_push_dependencies", action="store_true", help="Only print warnings when there are not matching handlers for a push dependency. This should be used only for debug purposes")
args = arg_parser.parse_args()
if args.test and args.list_packages:
    arg_parser.error("--test cannot be combined with --list_packages")
if args.test_filter and not args.test:
    arg_parser.error("--test_filter requires --test")
if not args.test:
    args.mode.save_last_mode(pai_setup_dir)
# fmt: on

flags = SetupFlags(
    install_packages=not args.skip_packages,
    strict_download=args.strict_download or args.strict_full,
    strict_build=args.strict_build or args.strict_full,
    strict_install=args.strict_install or args.strict_full,
    strict_config=args.strict_config or args.strict_full,
    strict_explorer=getattr(args, "strict_explorer", False) or args.strict_full,
)

enable_logger = not (args.list_steps or args.list_packages)
enable_perf_analyzer = not (args.list_steps or args.list_packages)
with Services(pai_setup_dir, flags, enable_perf_analyzer, enable_logger, args.test, args.test_filter) as services:
    services.assign_to(Step)

    Step._logger.log("Initializing steps")
    steps = args.mode.get_steps()

    exit_code = execute_steps(
        services,
        steps,
        args.step_whitelist,
        args.step_blacklist,
        args.dependency_resolution_mode,
        args.allow_unsatisfied_push_dependencies,
        args.list_steps,
        args.list_packages,
        args.pause,
    )

sys.exit(exit_code)
