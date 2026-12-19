"""Building Chart Spec v1 documents from Python data (pandas is optional and imported lazily)."""

from __future__ import annotations

import datetime as _dt
import math
from typing import Any, Dict, List, Mapping, Optional, Sequence

__all__ = ["from_pandas", "from_rows", "records", "MARKS"]

# Marks the Chart Spec's data/mark/encode mode accepts.
MARKS = ("line", "area", "bar", "barh", "scatter", "hist", "kde", "boxplot", "violin", "regplot", "pie")


def _cell(value: Any) -> Any:
    """A JSON-friendly cell: NaN/NaT become None, dates ISO 8601 text, numpy scalars Python numbers."""
    if value is None:
        return None
    if isinstance(value, float):
        return None if math.isnan(value) or math.isinf(value) else value
    if isinstance(value, (bool, int, str)):
        return value
    if isinstance(value, (_dt.datetime, _dt.date)):
        return value.isoformat()
    iso = getattr(value, "isoformat", None)  # pandas Timestamp, numpy datetime via pandas
    if callable(iso):
        try:
            text = iso()
        except ValueError:  # NaT
            return None
        return None if text == "NaT" else text
    item = getattr(value, "item", None)  # numpy scalars
    if callable(item):
        return _cell(item())
    if value != value:  # pandas NA-like
        return None
    return str(value)


def records(df: Any, columns: Optional[Sequence[str]] = None) -> List[Dict[str, Any]]:
    """Rows of a DataFrame (or anything with ``to_dict("records")``) as JSON-friendly dicts."""
    if columns is not None:
        df = df[list(columns)]
    rows = df.to_dict("records")
    return [{str(k): _cell(v) for k, v in row.items()} for row in rows]


def from_rows(rows: Sequence[Mapping[str, Any]], kind: str = "line", *, x: Optional[str] = None,
              y: Optional[str] = None, hue: Optional[str] = None, title: Optional[str] = None,
              subtitle: Optional[str] = None, caption: Optional[str] = None, theme: Optional[str] = None,
              width: Optional[int] = None, height: Optional[int] = None, **mark_opts: Any) -> Dict[str, Any]:
    """A Chart Spec v1 (data/mark/encode) for a list of row dicts."""
    if kind not in MARKS:
        raise ValueError(f"kind must be one of {', '.join(MARKS)}")
    encode: Dict[str, Any] = {}
    if x is not None:
        encode["x"] = str(x)
    if y is not None:
        encode["y"] = str(y)
    if hue is not None:
        encode["color"] = str(hue)
    if not encode:
        raise ValueError("pass x= and/or y= column names")
    spec: Dict[str, Any] = {
        "schema": "rbplot.spec.v1",
        "data": [{str(k): _cell(v) for k, v in row.items()} for row in rows],
        "mark": kind,
        "encode": encode,
    }
    for key, value in (("title", title), ("subtitle", subtitle), ("caption", caption), ("theme", theme),
                       ("width", width), ("height", height)):
        if value is not None:
            spec[key] = value
    if mark_opts:
        spec["mark_opts"] = mark_opts
    return spec


def from_pandas(df: Any, kind: str = "line", *, x: Optional[str] = None, y: Optional[str] = None,
                hue: Optional[str] = None, index: bool = True, **opts: Any) -> Dict[str, Any]:
    """A Chart Spec v1 for a pandas DataFrame (or Series).

    ``x`` defaults to the index when it is named or ``index=True`` and x is not given; only the
    columns the chart uses are sent. Timestamps become ISO 8601 text, NaN becomes null.
    """
    if hasattr(df, "to_frame") and not hasattr(df, "columns"):  # a Series
        df = df.to_frame()
        if y is None:
            y = str(df.columns[0])
    if x is None and index:
        x = str(df.index.name or "index")
        df = df.reset_index()
    used = [c for c in (x, y, hue) if c is not None]
    missing = [c for c in used if c not in [str(col) for col in df.columns]]
    if missing:
        raise KeyError(f"columns not in the DataFrame: {', '.join(missing)}")
    df = df.rename(columns=str)
    return from_rows(records(df, used), kind, x=x, y=y, hue=hue, **opts)
