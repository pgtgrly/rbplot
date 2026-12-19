"""Finding and running the rbplot command-line tool."""

from __future__ import annotations

import json
import os
import shlex
import shutil
import subprocess
import tempfile
from typing import Any, List, Mapping, Optional, Sequence, Union

__all__ = ["RbplotError", "RbplotNotFound", "command", "run", "spec_json"]

INSTALL_HINT = (
    "rbplot needs Ruby (3.1 or later) and the rbplot gem: install Ruby, then run "
    "`gem install rbplot`. To use a checkout instead, set RBPLOT_CMD, for example "
    "RBPLOT_CMD=\"ruby -I/path/to/rbplot/lib /path/to/rbplot/exe/rbplot\"."
)


class RbplotError(RuntimeError):
    """rbplot rejected a request. ``diagnostics`` lists spec problems when there are any."""

    def __init__(self, message: str, diagnostics: Optional[List[Any]] = None):
        super().__init__(message)
        self.diagnostics = diagnostics or []


class RbplotNotFound(RbplotError):
    """The rbplot command (or Ruby) is not installed or not on PATH."""


def command(cmd: Union[str, Sequence[str], None] = None) -> List[str]:
    """The argv prefix that runs rbplot: ``cmd``, else $RBPLOT_CMD, else ``rbplot`` on PATH."""
    if cmd is None:
        cmd = os.environ.get("RBPLOT_CMD")
    if cmd:
        argv = shlex.split(cmd) if isinstance(cmd, str) else list(cmd)
        if not argv:
            raise RbplotNotFound("RBPLOT_CMD is empty. " + INSTALL_HINT)
        if shutil.which(argv[0]) is None and not os.path.exists(argv[0]):
            raise RbplotNotFound(f"{argv[0]!r} was not found. " + INSTALL_HINT)
        return argv
    found = shutil.which("rbplot")
    if found is None:
        raise RbplotNotFound("The rbplot command was not found on PATH. " + INSTALL_HINT)
    return [found]


def spec_json(spec: Union[Mapping[str, Any], str, bytes]) -> str:
    """A spec as JSON text (dicts are serialised; strings and bytes are passed through)."""
    if isinstance(spec, bytes):
        return spec.decode("utf-8")
    if isinstance(spec, str):
        return spec
    if isinstance(spec, Mapping):
        return json.dumps(spec, ensure_ascii=False, allow_nan=False, default=_json_default)
    raise TypeError(f"spec must be a dict or JSON text, not {type(spec).__name__}")


def _json_default(value: Any) -> Any:
    iso = getattr(value, "isoformat", None)
    if callable(iso):
        return iso()
    item = getattr(value, "item", None)  # numpy scalars
    if callable(item):
        return item()
    tolist = getattr(value, "tolist", None)  # numpy arrays
    if callable(tolist):
        return tolist()
    raise TypeError(f"{type(value).__name__} is not JSON serialisable")


def run(args: Sequence[str], *, stdin: Optional[str] = None, cmd: Union[str, Sequence[str], None] = None,
        timeout: Optional[float] = 120) -> subprocess.CompletedProcess:
    argv = command(cmd) + list(args)
    env = dict(os.environ)
    env.setdefault("LANG", "C.UTF-8")
    try:
        proc = subprocess.run(argv, input=stdin.encode("utf-8") if stdin is not None else None,
                              capture_output=True, timeout=timeout, env=env)
    except FileNotFoundError as exc:
        raise RbplotNotFound(f"{argv[0]!r} could not be started ({exc.strerror}). " + INSTALL_HINT) from None
    except subprocess.TimeoutExpired:
        raise RbplotError(f"rbplot {' '.join(args[:1])} did not finish within {timeout} s") from None
    if proc.returncode != 0:
        message = proc.stderr.decode("utf-8", "replace").strip() or proc.stdout.decode("utf-8", "replace").strip()
        lines = message.splitlines()
        diagnostics = [line.strip()[2:] for line in lines if line.startswith("  - ")]
        head = lines[0] if lines else f"rbplot exited with status {proc.returncode}"
        if head.startswith("Error: "):
            head = head[len("Error: "):]
        raise RbplotError(head, diagnostics)
    return proc


def render_file(spec: Union[Mapping[str, Any], str, bytes], suffix: str, *, fix: bool = False,
                cmd: Union[str, Sequence[str], None] = None, timeout: Optional[float] = 120) -> bytes:
    """Runs ``rbplot render - -o <tmp><suffix>`` and returns the file's bytes."""
    with tempfile.TemporaryDirectory(prefix="rbplot-") as tmp:
        out = os.path.join(tmp, "chart" + suffix)
        args = ["render", "-", "-o", out] + (["--fix"] if fix else [])
        run(args, stdin=spec_json(spec), cmd=cmd, timeout=timeout)
        with open(out, "rb") as fh:
            return fh.read()
