// Shared by the Node and browser entry points: boots rbplot inside a ruby.wasm VM and
// renders Chart Spec v1 JSON. The VM is created once per renderer and reused.

const FORMATS = ["svg", "html", "webgl", "png", "pdf", "spec", "audit", "describe"];

let seq = 0;

export function makeRenderer(vm, version) {
  const call = (ruby, args) => {
    const key = `__rbplot_${++seq}`;
    globalThis[key] = JSON.stringify(args);
    try {
      return vm.eval(`__rp_args = JSON.parse(JS.global[:${key}].to_s)\n${ruby}`).toString();
    } finally {
      delete globalThis[key];
    }
  };
  const decode = (b64) => {
    if (typeof Buffer !== "undefined") return new Uint8Array(Buffer.from(b64, "base64"));
    const bin = atob(b64), out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  };

  /**
   * Renders a chart spec (object or JSON string).
   * format: "svg" (default), "html" (interactive SVG widget), "webgl", "png", "pdf",
   * "spec" (normalized spec JSON), "audit" (critique JSON) or "describe" (summary JSON).
   * png and pdf return a Uint8Array; the rest return strings.
   */
  function render(spec, { format = "svg", scale = 1, theme } = {}) {
    if (!FORMATS.includes(format)) throw new Error(`format must be one of ${FORMATS.join(", ")}`);
    const json = typeof spec === "string" ? spec : JSON.stringify(spec);
    const out = call(`
      __rp_fig = Rbplot.from_spec(__rp_args["spec"])
      __rp_fig.theme = Rbplot::Theme.resolve(__rp_args["theme"].to_sym) if __rp_args["theme"]
      case __rp_args["format"]
      when "svg" then __rp_fig.to_svg
      when "html" then __rp_fig.to_interactive_html
      when "webgl" then __rp_fig.to_webgl_html
      when "png" then [__rp_fig.to_png(scale: __rp_args["scale"].to_f)].pack("m0")
      when "pdf" then [__rp_fig.to_pdf].pack("m0")
      when "spec" then JSON.generate(__rp_fig.to_spec)
      when "audit" then __rp_fig.critique.to_json
      when "describe" then JSON.generate(__rp_fig.describe.to_h)
      end
    `, { spec: json, format, scale, theme: theme || null });
    return format === "png" || format === "pdf" ? decode(out) : out;
  }

  /** Validates a spec without rendering: { valid, errors }. */
  function validate(spec) {
    const json = typeof spec === "string" ? spec : JSON.stringify(spec);
    return JSON.parse(call(`
      begin
        Rbplot.from_spec(__rp_args["spec"])
        JSON.generate({ valid: true, errors: [] })
      rescue Rbplot::SpecError, JSON::ParserError => e
        JSON.generate({ valid: false, errors: e.respond_to?(:errors) ? e.errors.map(&:to_s) : [e.message] })
      end
    `, { spec: json }));
  }

  return { render, validate, version, vm };
}

export const RUBY_PRELUDE = 'require "js"; require "json"; require "date"';
