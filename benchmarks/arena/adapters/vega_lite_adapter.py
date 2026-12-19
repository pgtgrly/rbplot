# arena-requires: vl_convert
"""Arena adapter for Vega-Lite (rendered offline with vl-convert): default settings.

    python benchmarks/arena/adapters/vega_lite_adapter.py tasks.json out/vega_lite
"""
import json, os, sys, time

import vl_convert as vlc


def axis(title):
    return {"title": title} if title else {"title": None}


def spec(t):
    k = t["kind"]
    s = {"$schema": "https://vega.github.io/schema/vega-lite/v5.json", "title": t["title"]}
    x_title, y_title = t.get("xlabel") or None, t.get("ylabel") or None
    if k in ("bar", "barh"):
        rows = [{"k": a, "v": b} for a, b in zip(t["x"], t["y"])]
        cat = {"field": "k", "type": "nominal", "sort": None, **axis(x_title if k == "bar" else y_title)}
        val = {"field": "v", "type": "quantitative", **axis(y_title if k == "bar" else x_title)}
        s.update(data={"values": rows}, mark="bar",
                 encoding={"x": cat, "y": val} if k == "bar" else {"y": cat, "x": val})
    elif k in ("line", "area"):
        xtype = "quantitative" if t.get("x_is_seconds") else "temporal"
        rows = [{"x": a, "y": b} for a, b in zip(t["x"], t["y"])]
        s.update(data={"values": rows}, mark="line" if k == "line" else "area",
                 encoding={"x": {"field": "x", "type": xtype, **axis(x_title)},
                           "y": {"field": "y", "type": "quantitative", **axis(y_title)}})
    elif k == "multi_line":
        rows = [{"x": x, "y": y, "s": name} for name, ys in t["series"].items() for x, y in zip(t["x"], ys)]
        s.update(data={"values": rows}, mark="line",
                 encoding={"x": {"field": "x", "type": "temporal", **axis(x_title)},
                           "y": {"field": "y", "type": "quantitative", **axis(y_title)},
                           "color": {"field": "s", "type": "nominal", "title": None}})
    elif k in ("scatter", "scatter_log"):
        rows = [{"x": a, "y": b} for a, b in zip(t["x"], t["y"])]
        sc = {"type": "log"} if k == "scatter_log" else {}
        s.update(data={"values": rows}, mark="point",
                 encoding={"x": {"field": "x", "type": "quantitative", "scale": sc, **axis(x_title)},
                           "y": {"field": "y", "type": "quantitative", "scale": sc, **axis(y_title)}})
    elif k == "hist":
        s.update(data={"values": [{"v": v} for v in t["values"]]}, mark="bar",
                 encoding={"x": {"field": "v", "bin": True, "type": "quantitative", **axis(x_title)},
                           "y": {"aggregate": "count", "type": "quantitative", **axis(y_title)}})
    elif k in ("stacked_bar", "grouped_bar"):
        rows = [{"c": c, "v": v, "s": name} for name, vals in t["series"].items() for c, v in zip(t["categories"], vals)]
        enc = {"x": {"field": "c", "type": "nominal", "sort": None, **axis(x_title)},
               "y": {"field": "v", "type": "quantitative", **axis(y_title)},
               "color": {"field": "s", "type": "nominal", "title": None}}
        if k == "grouped_bar":
            enc["xOffset"] = {"field": "s"}
        s.update(data={"values": rows}, mark="bar", encoding=enc)
    elif k == "pie":
        rows = [{"k": a, "v": b} for a, b in zip(t["labels"], t["values"])]
        s.update(data={"values": rows}, mark="arc",
                 encoding={"theta": {"field": "v", "type": "quantitative"},
                           "color": {"field": "k", "type": "nominal", "title": None}})
    elif k == "heatmap":
        rows = [{"x": xl, "y": yl, "z": t["z"][i][j]} for i, yl in enumerate(t["ylabels"]) for j, xl in enumerate(t["xlabels"])]
        s.update(data={"values": rows}, mark="rect",
                 encoding={"x": {"field": "x", "type": "ordinal", "sort": None, **axis(x_title)},
                           "y": {"field": "y", "type": "ordinal", "sort": None, **axis(y_title)},
                           "color": {"field": "z", "type": "quantitative"}})
    elif k == "boxplot":
        rows = [{"g": lab, "v": v} for lab, vals in zip(t["labels"], t["groups"]) for v in vals]
        s.update(data={"values": rows}, mark="boxplot",
                 encoding={"x": {"field": "g", "type": "nominal", "sort": None, **axis(x_title)},
                           "y": {"field": "v", "type": "quantitative", **axis(y_title)}})
    else:
        raise ValueError(k)
    return s


def main(tasks_path, out):
    os.makedirs(out, exist_ok=True)
    tasks = json.load(open(tasks_path, encoding="utf-8"))["tasks"]
    meta = {}
    for t in tasks:
        sp = spec(t)
        runs = []
        for _ in range(3):
            t0 = time.perf_counter()
            svg = vlc.vegalite_to_svg(sp)
            runs.append((time.perf_counter() - t0, svg))
        open(os.path.join(out, t["id"] + ".svg"), "w").write(runs[0][1])
        open(os.path.join(out, t["id"] + ".png"), "wb").write(vlc.vegalite_to_png(sp))
        json.dump(sp, open(os.path.join(out, t["id"] + ".vl.json"), "w"))
        meta[t["id"]] = {"render_ms": round(sorted(r[0] for r in runs)[1] * 1000, 1),
                         "deterministic": len({r[1] for r in runs}) == 1}
    json.dump({"library": "vega-lite (vl-convert)", "version": getattr(vlc, "__version__", "?"), "tasks": meta},
              open(os.path.join(out, "meta.json"), "w"), indent=2)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
