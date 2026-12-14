#!/bin/python

import json
import os
import sys

from utils.command import *

spieven_bin = "spieven"


class SpievenMessage:
    def __init__(self, title, description=""):
        self.title = title.strip()
        self.description = description.strip()
        self.short_description = self.description.split("\n")[0]

    @staticmethod
    def console_log(messages):
        lines = "\n".join((msg.short_description or msg.title for msg in messages))
        print(lines)

    @staticmethod
    def console_log_json(messages):
        array = [
            {
                "title": msg.title,
                "description": msg.description,
                "summary": msg.short_description or msg.title,
            }
            for msg in messages
        ]
        print(json.dumps(array, indent=4))


def query_task_names():
    task_names = None
    errors = []
    try:
        task_names = os.environ["PAI_SETUP_SPIEVEN_TASKS"]
        task_names = task_names.split(",")
    except KeyError:
        errors.append(SpievenMessage("Spieven error", "Could not find a list of spieven tasks. PAI_SETUP_SPIEVEN_TASKS env is missing."))
    return task_names, errors


def query_spieven_state(task_names):
    task_names_str = ",".join(task_names)
    # TODO sometimes Spieven hangs with multi-xorg VT switching. Install a debug version in the system and debug why
    command = f"{spieven_bin} list --tags PaiSetup --names {task_names_str} --unique-names --status=all --format=json"
    output = None
    errors = []
    try:
        output = run_command(command, stdout=Stdout.return_back(), stderr=Stdout.ignore())
    except CommandError as e:
        errors.append(SpievenMessage("Spieven error", "Could not query spieven tasks"))

    if not errors:
        try:
            output = json.loads(output.stdout)
        except:
            errors.append(SpievenMessage("Spieven error", "Could not parse spieven output"))

    return output, errors


def find_task(spieven_state, task_name):
    for task in spieven_state:
        if task["FriendlyName"] == task_name:
            return task
    return None


def validate_tasks(spieven_state, task_names):
    errors = []

    for task_name in task_names:
        task = find_task(spieven_state, task_name)
        if task is None:
            errors.append(SpievenMessage(f"Spieven {task_name} isn't running"))
            continue

        tags = task["Tags"]
        is_periodic_check = "PaiSetupPeriodicCheck" in tags
        is_periodic_action = "PaiSetupPeriodicAction" in tags
        is_daemon = "PaiSetupDaemon" in tags

        if task["IsDeactivated"]:
            reason = task["DeactivationReason"]
            w = "daemon" if is_daemon else "task"
            errors.append(SpievenMessage(f"Spieven {w} {task_name} is deactivated", f"Reason: {reason}"))
            continue

        if is_periodic_check:
            exit_value = task["LastExitValue"]
            if exit_value != 0:
                stdout = task["LastStdout"]
                errors.append(SpievenMessage(f"{task_name} failed", stdout))
        elif is_periodic_action:
            pass
        elif is_daemon:
            if task["RunCount"] > 100:
                errors.append(
                    SpievenMessage(
                        f"{task_name} ran over 100 times",
                        "This is not strictly an error, but it's suspicious. Isn't it early exiting?",
                    )
                )
        else:
            errors.append(SpievenMessage(f"{task_name} has unknown task type"))

    return errors


# Prints current warnings. Pass "json" to print them as a JSON array (used by AwesomeWM).
task_names, errors = query_task_names()
if not errors:
    spieven_state, errors = query_spieven_state(task_names)
if not errors:
    errors = validate_tasks(spieven_state, task_names)

if len(sys.argv) > 1 and sys.argv[1] == "json":
    SpievenMessage.console_log_json(errors)
else:
    SpievenMessage.console_log(errors)
