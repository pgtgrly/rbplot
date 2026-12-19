"""Python client for rbplot's chart engine.

rbplot draws charts in Ruby. This package sends it Chart Spec v1 documents (plain dicts) through
the ``rbplot`` command line tool and its MCP server, so nothing is reimplemented in Python:

>>> import rbplot
>>> spec = {"schema": "rbplot.spec.v1", "title": "Signups",
...         "series": [{"type": "bar", "x": ["Mon", "Tue"], "y": [12, 18]}]}
>>> svg = rbplot.render(spec)                    # str
>>> png = rbplot.render(spec, format="png")      # bytes
>>> rbplot.lint(vega_lite_spec)["score"]         # the Critic's report, Vega-Lite or Chart Spec

Set ``RBPLOT_CMD`` to choose the command (default: ``rbplot`` on PATH).
"""

from __future__ import annotations

import json
from typing import Any, Dict, Mapping, Optional, Union

from ._command import RbplotError, RbplotNotFound, render_file, run
from .convert import from_pandas, from_rows
from .session import Session

__all__ = [
    "RbplotError",
    "RbplotNotFound",
    "Session",
    "from_pandas",
    "from_rows",
    "lint",
    "recommend",
    "render",
    "schema",
    "verify",
    "version",
]

__version__ = "1.0.0"

_SUFFIX = {"svg": ".svg", "png": ".png", "pdf": ".pdf", "html": ".html", "terminal": ".txt", "txt": ".txt"}
_BINARY = {"png", "pdf"}


def render(spec: Union[Mapping[str, Any], str, bytes], format: str = "svg", *, fix: bool = False,
           timeout: Optional[float] = 120) -> Union[str, bytes]:
    """Renders a Chart Spec v1 with ``rbplot render``: str for svg/html/terminal, bytes for png/pdf.

    ``fix=True`` runs rbplot's visual auto-fix first. Invalid specs raise RbplotError with
    ``diagnostics`` (one line per problem, with a suggested fix).
    """
    fmt = format.lower()
    if fmt not in _SUFFIX:
        raise ValueError("format must be svg, png, pdf, html or terminal")
    data = render_file(spec, _SUFFIX[fmt], fix=fix, timeout=timeout)
    return data if fmt in _BINARY else data.decode("utf-8")


def lint(spec: Union[Mapping[str, Any], str, None] = None, *, vega_lite: Optional[Mapping[str, Any]] = None,
         fix: bool = True) -> Dict[str, Any]:
    """The Critic's report (score, diagnostics, corrected spec) for a Chart Spec or Vega-Lite spec."""
    with Session() as s:
        return s.lint(spec, vega_lite=vega_lite, fix=fix)


def verify(spec: Union[Mapping[str, Any], str]) -> Dict[str, Any]:
    """The verification manifest for a Chart Spec (every value accounted for, scales, geometry)."""
    with Session() as s:
        return s.verify(spec)


def recommend(rows: Any, intent: str = "auto", **roles: Any) -> Dict[str, Any]:
    """Ranked chart types for rows (list of dicts, dict of lists, or a DataFrame) and an intent
    (auto, trend, comparison, distribution, relationship, composition, ...)."""
    with Session() as s:
        return s.recommend(rows, intent, **roles)


def schema() -> Dict[str, Any]:
    """The Chart Spec v1 JSON Schema (``rbplot schema``)."""
    return json.loads(run(["schema"]).stdout.decode("utf-8"))


def version() -> str:
    """The rbplot gem version behind the command."""
    return run(["version"]).stdout.decode("utf-8").strip().split()[-1]

