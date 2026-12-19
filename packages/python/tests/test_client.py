"""Tests against a real rbplot command (set RBPLOT_CMD to use a checkout)."""

from __future__ import annotations

import datetime as dt
import json
import math
import os
import shutil
import sys

import pytest

import rbplot
from rbplot.session import is_vega_lite

HAVE_RBPLOT = bool(os.environ.get("RBPLOT_CMD") or shutil.which("rbplot"))
needs_rbplot = pytest.mark.skipif(not HAVE_RBPLOT, reason="rbplot command not available (set RBPLOT_CMD)")

BAR = {
    "schema": "rbplot.spec.v1",
    "title": "Orders by city",
    "series": [{"type": "bar", "x": ["Lagos", "Lima", "Osaka", "Berlin"], "y": [120, 95, 140, 80]}],
}

VEGA_LITE = {
    "$schema": "https://vega.github.io/schema/vega-lite/v5.json",
    "data": {"values": [{"city": "Nairobi", "rides": 30}, {"city": "Quito", "rides": 12}, {"city": "Hanoi", "rides": 25}]},
    "mark": "bar",
    "encoding": {"x": {"field": "city", "type": "nominal"}, "y": {"field": "rides", "type": "quantitative"}},
}


@needs_rbplot
def test_render_formats():
    svg = rbplot.render(BAR)
    assert isinstance(svg, str) and svg.lstrip().startswith("<") and "</svg>" in svg
    assert "Orders by city" in svg
    png = rbplot.render(BAR, format="png")
    assert isinstance(png, bytes) and png.startswith(b"\x89PNG")
    pdf = rbplot.render(json.dumps(BAR), format="pdf")
    assert pdf.startswith(b"%PDF")
    html = rbplot.render(BAR, format="html")
    assert "<svg" in html
    assert isinstance(rbplot.render(BAR, format="terminal"), str)


@needs_rbplot
def test_unicode_survives_the_round_trip():
    spec = dict(BAR, title="Ventes à São Paulo — 東京 €")
    assert "Ventes à São Paulo — 東京 €" in rbplot.render(spec)


@needs_rbplot
def test_invalid_spec_raises_with_diagnostics():
    with pytest.raises(rbplot.RbplotError) as err:
        rbplot.render({"schema": "rbplot.spec.v1", "series": [{"type": "bar", "x": ["a"], "y": [1], "bogus": 1}]})
    assert "bogus" in str(err.value) or any("bogus" in d for d in err.value.diagnostics)
    assert err.value.diagnostics
    with pytest.raises(ValueError):
        rbplot.render(BAR, format="gif")


@needs_rbplot
def test_lint_vega_lite_and_chart_spec():
    report = rbplot.lint(VEGA_LITE)
    assert "score" in report and "diagnostics" in report
    assert report.get("corrected_vega_lite") is None or isinstance(report["corrected_vega_lite"], dict)
    report2 = rbplot.lint(BAR, fix=False)
    assert isinstance(report2["score"], (int, float))


@needs_rbplot
def test_verify_and_recommend():
    manifest = rbplot.verify(BAR)
    assert manifest["passed"] is True
    rows = [{"month": f"2026-{m:02d}-01", "revenue": 100 + 7 * m} for m in range(1, 13)]
    rec = rbplot.recommend(rows, intent="trend")
    assert rec["candidates"], rec
    assert rec["spec"]["schema"] == "rbplot.spec.v1"
    # The recommended spec renders.
    assert "</svg>" in rbplot.render(rec["spec"])


@needs_rbplot
def test_session_reuses_one_process():
    with rbplot.Session() as s:
        assert s.version
        names = {t["name"] for t in s.tools()}
        assert {"rbplot_render", "rbplot_lint", "rbplot_verify", "rbplot_recommend_chart"} <= names
        pid = s._proc.pid
        for city in ("Accra", "Bogotá", "Chennai"):
            svg = s.render(dict(BAR, title=city))
            assert city in svg
        assert s._proc.pid == pid
        fid = s.last_figure_id
        assert fid
        dark = s.refine([{"op": "set_theme", "theme": "dark"}])
        assert "</svg>" in dark
        png = s.render(BAR, format="png", scale=2)
        assert png.startswith(b"\x89PNG")
        assert s.render(vega_lite=VEGA_LITE).count("<svg") >= 1
        assert "alt_text" in json.dumps(s.describe(BAR))
        with pytest.raises(rbplot.RbplotError):
            s.call("rbplot_render", {"spec": {"series": "nope"}})
        # The session is still usable after a tool error.
        assert "</svg>" in s.render(BAR)
    assert s._proc.poll() is not None


@needs_rbplot
def test_from_rows_spec_renders():
    rows = [{"day": "2026-06-0%d" % d, "temp": 20 + d, "city": c} for d in range(1, 6) for c in ("Cairo", "Oslo")]
    spec = rbplot.from_rows(rows, "line", x="day", y="temp", hue="city", title="Daily highs")
    assert spec["encode"] == {"x": "day", "y": "temp", "color": "city"}
    svg = rbplot.render(spec)
    assert "Daily highs" in svg and "Cairo" in svg


def test_from_rows_cleans_values():
    rows = [{"t": dt.datetime(2026, 1, 2, 3, 4), "v": float("nan")}, {"t": dt.date(2026, 1, 3), "v": 1.5}]
    spec = rbplot.from_rows(rows, "scatter", x="t", y="v")
    assert spec["data"] == [{"t": "2026-01-02T03:04:00", "v": None}, {"t": "2026-01-03", "v": 1.5}]
    json.dumps(spec, allow_nan=False)
    with pytest.raises(ValueError):
        rbplot.from_rows(rows, "sunburst", x="t", y="v")
    with pytest.raises(ValueError):
        rbplot.from_rows(rows, "line")


def test_vega_lite_detection():
    assert is_vega_lite(VEGA_LITE)
    assert is_vega_lite({"mark": "line", "encoding": {}})
    assert not is_vega_lite(BAR)
    assert not is_vega_lite({"schema": "rbplot.spec.v1", "data": [], "mark": "line", "encode": {}})


def test_pandas_is_not_imported_at_module_import():
    import subprocess

    code = "import sys, rbplot; print('pandas' in sys.modules)"
    out = subprocess.run([sys.executable, "-c", code], capture_output=True, text=True, check=True)
    assert out.stdout.strip() == "False"


def test_from_pandas():
    pd = pytest.importorskip("pandas")
    df = pd.DataFrame({
        "date": pd.date_range("2026-01-01", periods=4, freq="D"),
        "sales": [10.0, math.nan, 12.5, 14.0],
        "region": ["Mumbai", "Mumbai", "Mexico City", "Mexico City"],
        "unused": [1, 2, 3, 4],
    })
    spec = rbplot.from_pandas(df, "line", x="date", y="sales", hue="region", title="Sales")
    assert spec["data"][0] == {"date": "2026-01-01T00:00:00", "sales": 10.0, "region": "Mumbai"}
    assert spec["data"][1]["sales"] is None
    assert "unused" not in spec["data"][0]
    s = pd.Series([3, 1, 2], index=pd.Index(["x", "y", "z"], name="letter"), name="count")
    bar = rbplot.from_pandas(s, "bar")
    assert bar["encode"] == {"x": "letter", "y": "count"}
    assert bar["data"][1] == {"letter": "y", "count": 1}
    with pytest.raises(KeyError):
        rbplot.from_pandas(df, "line", x="nope", y="sales")
    if HAVE_RBPLOT:
        assert "Sales" in rbplot.render(spec)
        rec = rbplot.recommend(df[["date", "sales"]], intent="trend")
        assert rec["candidates"]


def test_missing_command_is_a_clear_error(monkeypatch):
    monkeypatch.setenv("RBPLOT_CMD", "/nonexistent/rbplot-binary")
    with pytest.raises(rbplot.RbplotNotFound) as err:
        rbplot.render(BAR)
    assert "gem install rbplot" in str(err.value)
    with pytest.raises(rbplot.RbplotNotFound):
        rbplot.Session()
    monkeypatch.delenv("RBPLOT_CMD")
    monkeypatch.setenv("PATH", "")
    with pytest.raises(rbplot.RbplotNotFound):
        rbplot.version()
