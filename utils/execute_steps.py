from steps.step import FrameworkStep, Step
from utils.dependency_dispatcher import (
    DependencyDispatcher,
    DependencyResolutionMode,
    DependencyType,
)


def find_step_by_name(steps, name):
    for step in steps:
        if step.name.lower() == name.lower():
            return step
    raise ValueError(f'Cannot find step named "{name}"')


def execute_steps(
    services,
    steps,
    step_whitelist,
    step_blacklist,
    dependency_resolution_mode,
    allow_unsatisfied_push_dependencies,
    list_steps,
    list_packages,
    pause,
):
    is_testing = Step._testing is not None

    # Filter steps by command line args
    Step._logger.log("Filtering steps")
    if step_whitelist and step_blacklist:
        raise ValueError("Cannot pass both whitelist and blacklist")
    if step_whitelist:
        for step in steps:
            step.set_enabled(False)
        for step_name in step_whitelist:
            find_step_by_name(steps, step_name).set_enabled(True)
    if step_blacklist:
        for step_name in step_blacklist:
            find_step_by_name(steps, step_name).set_enabled(False)
    if is_testing:
        for step in steps:
            if step.is_enabled() and not step.is_method_overriden(Step.test):
                step.set_enabled(False)

    # Add framework step
    if not is_testing:
        steps.insert(0, FrameworkStep())

    # Allow the steps to query paths
    if not is_testing:
        Step._paths.mark_steps_initialized()

    # Handle cross-step dependencies
    if not is_testing:
        Step._logger.log("Handling steps dependencies")
        dependencies = DependencyDispatcher(dependency_resolution_mode, allow_unsatisfied_push_dependencies, services.get_logger())
        for step in steps:
            dependencies.register_handlers(step)
        dependencies.resolve_dependencies(steps)

    # List steps
    if list_steps:
        for step in steps:
            if step.is_enabled():
                print(step.name)
        return 0

    # List packages
    if list_packages:
        with dependencies.enable_external_dependency_pulling():
            packages = dependencies.query_installed_packages()
        packages = "\n".join(packages)
        print(packages)
        return 0

    # Execute the step
    if is_testing:
        method = Step.test
        header = "Testing steps"
        Step._file_writer.freeze()
    else:
        method = Step.perform
        header = "Executing steps"
    with Step._logger.indent(header):
        result = 0
        for step in steps:
            if not step.is_enabled() or not step.is_method_overriden(method):
                continue
            if pause:
                input()
            Step._logger.log(f"Executing step: {step.name}", short_message=f"{step.name}Step")
            with Step._logger.indent():
                getattr(step, method.__name__)()

            if is_testing and Step._testing.has_failures():
                result = 1

        return result
