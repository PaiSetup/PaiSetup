from steps.ssh import SshStep
from utils.setup_mode import SetupMode

from .activate_windows import ActivateWindowsStep
from .bash import BashStep
from .claude import ClaudeStep
from .dush import DushStep
from .explorer import ExplorerStep
from .extensions import ExtensionsStep
from .folders import FoldersStep
from .games import GamesStep
from .git import GitStep
from .hw_tools import HwToolsStep
from .icons.icons import IconsStep
from .multimedia_tools import MultimediaToolsStep
from .notes import NotesStep
from .packages.packages import PackagesStep
from .pai_setup_cmd import PaiSetupCmdStep
from .power import PowerStep
from .privacy import PrivacyStep
from .programming_common import ProgrammingCommonStep
from .programming_cpp import ProgrammingCppStep
from .startup import StartupStep
from .time.time import TimeStep
from .uninstall_bloat import UninstallBloatStep
from .virtualbox import VirtualBoxStep
from .vscode import VscodeStep


class WindowsSetupMode(SetupMode):
    def get_name(self):
        return "windows"

    def get_steps(self):
        # TODO-WINDOWS check for admin

        return [
            PackagesStep(is_main_machine=True),
            ActivateWindowsStep(),
            VscodeStep(use_vscodium=True),
            ExplorerStep(),
            ExtensionsStep(),
            HwToolsStep(gaming=True),
            IconsStep(),
            PowerStep(),
            PrivacyStep(),
            TimeStep(),
            StartupStep(),
            UninstallBloatStep(),
            FoldersStep(root_folder="D:\\"),
            PaiSetupCmdStep(),
            BashStep(),
            DushStep(),
            NotesStep(use_private_notes=True),
            GamesStep(),
            GitStep(),
            SshStep(),
            # VirtualBoxStep(), # TODO-WINDOWS broken package
            MultimediaToolsStep(),
            ProgrammingCommonStep(),
            ProgrammingCppStep(False),
            ClaudeStep(use_pai_skills=True),
        ]


SETUP_MODES = [WindowsSetupMode]
