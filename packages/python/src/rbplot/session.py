"""A long-lived rbplot MCP server (``rbplot mcp``) spoken to over JSON-RPC on stdio."""

from __future__ import annotations

import base64
import json
import os
import queue
import subprocess
import threading
from typing import Any, Dict, List, Mapping, Optional, Sequence, Union

from ._command import INSTALL_HINT, RbplotError, RbplotNotFound, command, spec_json

__all__ = ["Session"]

PROTOCOL_VERSION = "2025-03-26"
_EOF = object()


class Session:
    """One ``rbplot mcp`` process for many calls; start-up cost is paid once.

    >>> with Session() as s:
    ...     svg = s.render({"schema": "rbplot.spec.v1", "series": [{"type": "bar", "x": ["a"], "y": [1]}]})
    ...     report = s.lint(vega_lite=my_vega_lite_spec)

    Figures rendered in a session keep an id (``last_figure_id``) so ``refine`` can edit them
    without resending data.
    """

    def __init__(self, cmd: Union[str, Sequence[str], None] = None, *, timeout: Optional[float] = 120,
                 cwd: Optional[str] = None):
        self.timeout = timeout
        self.last_figure_id: Optional[str] = None
        self.server_info: Dict[str, Any] = {}
        self._next_id = 0
        self._lines: "queue.Queue[Any]" = queue.Queue()
        self._stderr: List[str] = []
        argv = command(cmd) + ["mcp"]
        env = dict(os.environ)
        env.setdefault("LANG", "C.UTF-8")
        try:
            self._proc = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                          stderr=subprocess.PIPE, cwd=cwd, env=env)
        except FileNotFoundError as exc:
            raise RbplotNotFound(f"{argv[0]!r} could not be started ({exc.strerror}). " + INSTALL_HINT) from None
        threading.Thread(target=self._read_stdout, daemon=True).start()
        threading.Thread(target=self._read_stderr, daemon=True).start()
        try:
            result = self._request("initialize", {
                "protocolVersion": PROTOCOL_VERSION,
                "capabilities": {},
                "clientInfo": {"name": "rbplot-python", "version": "0.7.0"},
            })
        except Exception:
            self.close()
            raise
        self.server_info = result.get("serverInfo", {})
        self._notify("notifications/initialized")

    # -- lifecycle -----------------------------------------------------------------------
    def __enter__(self) -> "Session":
        return self

    def __exit__(self, *exc: Any) -> None:
        self.close()

    def close(self) -> None:
        proc = getattr(self, "_proc", None)
        if proc is None or proc.poll() is not None:
            return
        try:
            proc.stdin.close()
            proc.wait(timeout=5)
        except Exception:
            proc.kill()
            proc.wait()

    @property
    def version(self) -> str:
        return str(self.server_info.get("version", ""))

    # -- tools ---------------------------------------------------------------------------
    def tools(self) -> List[Dict[str, Any]]:
        """The tool definitions the server offers (name, description, input schema)."""
        return self._request("tools/list", {}).get("tools", [])

    def call(self, tool: str, arguments: Optional[Mapping[str, Any]] = None) -> Dict[str, Any]:
        """Calls an MCP tool and returns its JSON result (plus ``image_base64`` for PNG output)."""
        args = json.loads(spec_json(dict(arguments or {})))
        result = self._request("tools/call", {"name": tool, "arguments": args})
        data: Dict[str, Any] = {}
        image = None
        for item in result.get("content", []):
            if item.get("type") == "text":
                try:
                    data = json.loads(item.get("text", ""))
                except ValueError:
                    data = {"text": item.get("text", "")}
            elif item.get("type") == "image":
                image = item.get("data")
        if result.get("isError"):
            raise RbplotError(str(data.get("error", "rbplot tool error")), data.get("diagnostics"))
        if image is not None:
            data["image_base64"] = image
        return data

    def render(self, spec: Union[Mapping[str, Any], str, None] = None, format: str = "svg", *,
               vega_lite: Optional[Mapping[str, Any]] = None, scale: float = 1, auto_fix: bool = False
               ) -> Union[str, bytes]:
        """Renders a Chart Spec v1 (or a Vega-Lite spec): str for svg/html/terminal, bytes for png/pdf."""
        args: Dict[str, Any] = {"format": _mcp_format(format), "scale": scale, "auto_fix": auto_fix,
                                "include_audit": False, "include_description": False}
        args.update(_spec_args(spec, vega_lite))
        data = self.call("rbplot_render", args)
        self.last_figure_id = data.get("figure_id")
        return _output(data, args["format"])

    def refine(self, ops: Sequence[Mapping[str, Any]], figure_id: Optional[str] = None, format: str = "svg",
               *, scale: float = 1) -> Union[str, bytes]:
        """Edits a session figure (JSON Patch or named ops such as ``{"op": "set_theme", "theme": "dark"}``)."""
        fid = figure_id or self.last_figure_id
        if not fid:
            raise RbplotError("refine needs a figure_id (render something first)")
        data = self.call("rbplot_refine", {"figure_id": fid, "ops": list(ops), "format": _mcp_format(format),
                                           "scale": scale, "auto_fix": False})
        return _output(data, _mcp_format(format))

    def lint(self, spec: Union[Mapping[str, Any], str, None] = None, *, vega_lite: Optional[Mapping[str, Any]] = None,
             fix: bool = True) -> Dict[str, Any]:
        """The Critic report for a Chart Spec or a Vega-Lite spec (detected from ``$schema`` or ``mark``)."""
        return self.call("rbplot_lint", {**_spec_args(spec, vega_lite), "fix": fix})

    def verify(self, spec: Union[Mapping[str, Any], str, None] = None, *, figure_id: Optional[str] = None
               ) -> Dict[str, Any]:
        """The verification manifest: data accounting, scale and geometry checks."""
        args = {"figure_id": figure_id} if figure_id else {"spec": _as_dict(spec)}
        return self.call("rbplot_verify", args)

    def recommend(self, rows: Any, intent: str = "auto", *, measure: Optional[str] = None,
                  dimension: Optional[str] = None, time: Optional[str] = None, x: Optional[str] = None,
                  format: str = "none") -> Dict[str, Any]:
        """Ranked chart types for the data and intent, with reasons and the best candidate's spec."""
        args: Dict[str, Any] = {"data": _rows(rows), "intent": intent, "format": format}
        for key, value in (("measure", measure), ("dimension", dimension), ("time", time), ("x", x)):
            if value is not None:
                args[key] = value
        return self.call("rbplot_recommend_chart", args)

    def describe(self, spec: Union[Mapping[str, Any], str, None] = None, *, figure_id: Optional[str] = None
                 ) -> Dict[str, Any]:
        """Deterministic statistical summary and alt text."""
        args = {"figure_id": figure_id} if figure_id else {"spec": _as_dict(spec)}
        return self.call("rbplot_describe", args)

    def schema(self) -> Dict[str, Any]:
        """The Chart Spec v1 JSON Schema with plot types, themes and colormaps."""
        return self.call("rbplot_spec_schema")

    # -- JSON-RPC --------------------------------------------------------------------------
    def _send(self, payload: Mapping[str, Any]) -> None:
        if self._proc.poll() is not None:
            raise RbplotError("rbplot mcp has exited" + self._stderr_tail())
        line = json.dumps(payload, ensure_ascii=False, allow_nan=False) + "\n"
        try:
            self._proc.stdin.write(line.encode("utf-8"))
            self._proc.stdin.flush()
        except (BrokenPipeError, OSError):
            raise RbplotError("rbplot mcp closed its input" + self._stderr_tail()) from None

    def _notify(self, method: str, params: Optional[Mapping[str, Any]] = None) -> None:
        self._send({"jsonrpc": "2.0", "method": method, "params": dict(params or {})})

    def _request(self, method: str, params: Mapping[str, Any]) -> Dict[str, Any]:
        self._next_id += 1
        rid = self._next_id
        self._send({"jsonrpc": "2.0", "id": rid, "method": method, "params": dict(params)})
        while True:
            try:
                msg = self._lines.get(timeout=self.timeout)
            except queue.Empty:
                raise RbplotError(f"rbplot mcp did not answer {method} within {self.timeout} s") from None
            if msg is _EOF:
                raise RbplotError("rbplot mcp exited before answering" + self._stderr_tail())
            if not isinstance(msg, dict) or msg.get("id") != rid:
                continue  # notifications and stray replies
            if "error" in msg:
                err = msg["error"] or {}
                raise RbplotError(f"{method}: {err.get('message', 'JSON-RPC error')}")
            return msg.get("result") or {}

    def _read_stdout(self) -> None:
        for raw in self._proc.stdout:
            text = raw.decode("utf-8", "replace").strip()
            if not text:
                continue
            try:
                self._lines.put(json.loads(text))
            except ValueError:
                self._stderr.append(text)
        self._lines.put(_EOF)

    def _read_stderr(self) -> None:
        for raw in self._proc.stderr:
            self._stderr.append(raw.decode("utf-8", "replace").rstrip())
            del self._stderr[:-50]

    def _stderr_tail(self) -> str:
        tail = "\n".join(self._stderr[-10:]).strip()
        return f": {tail}" if tail else ""


def _mcp_format(fmt: str) -> str:
    fmt = fmt.lower()
    fmt = {"txt": "terminal", "text": "terminal"}.get(fmt, fmt)
    if fmt not in ("svg", "png", "pdf", "html", "terminal"):
        raise ValueError("format must be svg, png, pdf, html or terminal")
    return fmt


def _output(data: Mapping[str, Any], fmt: str) -> Union[str, bytes]:
    if fmt == "png":
        return base64.b64decode(data["image_base64"])
    if fmt == "pdf":
        return base64.b64decode(data["pdf_base64"])
    return str(data[{"svg": "svg", "html": "html", "terminal": "terminal"}[fmt]])


def _as_dict(spec: Union[Mapping[str, Any], str, bytes, None]) -> Dict[str, Any]:
    if spec is None:
        raise TypeError("a spec is required")
    if isinstance(spec, (str, bytes)):
        return json.loads(spec)
    return json.loads(spec_json(spec))


def is_vega_lite(spec: Mapping[str, Any]) -> bool:
    schema = str(spec.get("$schema", ""))
    if "vega-lite" in schema:
        return True
    if "schema" in spec or "series" in spec or "axes" in spec:
        return False
    return "layer" in spec or ("mark" in spec and "encoding" in spec)


def _spec_args(spec: Union[Mapping[str, Any], str, None], vega_lite: Optional[Mapping[str, Any]]) -> Dict[str, Any]:
    if vega_lite is not None:
        return {"vega_lite": _as_dict(vega_lite)}
    body = _as_dict(spec)
    return {"vega_lite": body} if is_vega_lite(body) else {"spec": body}


def _rows(rows: Any) -> Any:
    to_dict = getattr(rows, "to_dict", None)
    if callable(to_dict) and hasattr(rows, "columns"):  # pandas DataFrame
        from .convert import records

        return records(rows)
    return json.loads(spec_json({"rows": rows}))["rows"]
