# frozen_string_literal: true

require_relative "../version"

module Rbplot
  module MCP
    # Official MCP Apps Extension (SEP-1865, 2026-01-26) interactive viewer resource (`ui://rbplot/viewer`).
    # Served with `mimeType: "text/html;profile=mcp-app"` so Claude, ChatGPT, VS Code Copilot, Cursor,
    # and Goose render live, interactive, bidirectional Rbplot charts directly inside the chat thread.
    module AppView
      RESOURCE_URI = "ui://rbplot/viewer"
      MIME_TYPE = "text/html;profile=mcp-app"

      module_function

      def html
        <<~HTML
          <!DOCTYPE html>
          <html lang="en">
          <head>
            <meta charset="utf-8" />
            <meta name="viewport" content="width=device-width, initial-scale=1" />
            <title>Rbplot Interactive MCP App Viewer</title>
            <style>
              :root {
                --bg: #ffffff; --card: #faf9f7; --border: #e4e4e7; --text: #18181b;
                --muted: #64748b; --accent: #0f766e; --ok: #059669; --warn: #d97706;
              }
              @media (prefers-color-scheme: dark) {
                :root {
                  --bg: #0c0f15; --card: #131822; --border: #252c3c; --text: #f1f5f9;
                  --muted: #94a3b8; --accent: #2dd4bf; --ok: #34d399; --warn: #fbbf24;
                }
              }
              body.dark {
                --bg: #0c0f15; --card: #131822; --border: #252c3c; --text: #f1f5f9;
                --muted: #94a3b8; --accent: #2dd4bf; --ok: #34d399; --warn: #fbbf24;
              }
              * { box-sizing: border-box; }
              body { margin: 0; padding: 12px; background: var(--bg); color: var(--text); font-family: -apple-system, BlinkMacSystemFont, "Inter", "Segoe UI", sans-serif; }
              .shell { border: 1px solid var(--border); border-radius: 12px; background: var(--card); overflow: hidden; }
              .bar { display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; padding: 8px 12px; border-bottom: 1px solid var(--border); font-size: 12px; }
              .brand { display: flex; align-items: center; gap: 8px; font-weight: 600; }
              .badge { display: inline-flex; align-items: center; gap: 4px; padding: 2px 8px; border-radius: 999px; font-size: 11px; font-weight: 600; font-variant-numeric: tabular-nums; border: 1px solid var(--border); }
              .badge.pass { color: var(--ok); border-color: var(--ok); }
              .badge.warn { color: var(--warn); border-color: var(--warn); }
              .actions { display: flex; gap: 6px; flex-wrap: wrap; }
              button { padding: 4px 9px; border-radius: 6px; border: 1px solid var(--border); background: var(--bg); color: var(--text); font-size: 11.5px; cursor: pointer; font-family: inherit; }
              button:hover { border-color: var(--accent); color: var(--accent); }
              button:disabled { opacity: 0.45; cursor: default; }
              .stage { padding: 10px; display: flex; justify-content: center; align-items: center; min-height: 220px; }
              .stage svg { width: 100%; max-width: 820px; height: auto; display: block; }
              .insight { padding: 8px 12px; border-top: 1px solid var(--border); font-size: 12px; color: var(--muted); line-height: 1.45; }
              .empty { color: var(--muted); font-size: 13px; padding: 36px 16px; text-align: center; }
            </style>
          </head>
          <body>
            <div class="shell">
              <div class="bar">
                <div class="brand">
                  <span>rbplot v#{Rbplot::VERSION}</span>
                  <span id="rp-fid" class="badge" style="display:none;"></span>
                  <span id="rp-audit" class="badge" style="display:none;"></span>
                </div>
                <div class="actions">
                  <button type="button" id="btn-theme" disabled>Toggle Theme</button>
                  <button type="button" id="btn-insights" disabled>Annotate Insights</button>
                  <button type="button" id="btn-fix" disabled>Auto-Fix</button>
                  <button type="button" id="btn-svg" disabled>Download SVG</button>
                </div>
              </div>
              <div id="rp-stage" class="stage"><div class="empty">Waiting for rbplot tool result via MCP Apps host...</div></div>
              <div id="rp-insight" class="insight" style="display:none;"></div>
            </div>
            <script>
            (function(){
              var state = { figureId: null, theme: "impeccable", svg: null };
              var reqId = 1;
              var pending = {};
              var stage = document.getElementById("rp-stage");
              var fidBadge = document.getElementById("rp-fid");
              var auditBadge = document.getElementById("rp-audit");
              var insightEl = document.getElementById("rp-insight");
              var btnTheme = document.getElementById("btn-theme");
              var btnInsights = document.getElementById("btn-insights");
              var btnFix = document.getElementById("btn-fix");
              var btnSvg = document.getElementById("btn-svg");

              function rpcRequest(method, params) {
                return new Promise(function(resolve, reject){
                  var id = reqId++;
                  pending[id] = { resolve: resolve, reject: reject };
                  window.parent.postMessage({ jsonrpc: "2.0", id: id, method: method, params: params || {} }, "*");
                });
              }

              function rpcNotify(method, params) {
                window.parent.postMessage({ jsonrpc: "2.0", method: method, params: params || {} }, "*");
              }

              function renderPayload(data) {
                if (!data) return;
                if (data.figure_id) {
                  state.figureId = data.figure_id;
                  fidBadge.textContent = data.figure_id;
                  fidBadge.style.display = "inline-flex";
                }
                if (data.resolved_spec && data.resolved_spec.theme) {
                  state.theme = data.resolved_spec.theme;
                  document.body.classList.toggle("dark", state.theme === "dark");
                }
                if (data.svg) {
                  state.svg = data.svg;
                  stage.innerHTML = data.svg;
                }
                if (data.audit) {
                  auditBadge.textContent = (data.audit.grade || "A") + " · " + data.audit.score + "/100";
                  auditBadge.className = "badge " + (data.audit.passed ? "pass" : "warn");
                  auditBadge.style.display = "inline-flex";
                }
                if (data.description && data.description.alt_text) {
                  insightEl.textContent = data.description.alt_text;
                  insightEl.style.display = "block";
                }
                var ready = Boolean(state.figureId);
                btnTheme.disabled = !ready;
                btnInsights.disabled = !ready;
                btnFix.disabled = !ready;
                btnSvg.disabled = !state.svg;
              }

              function extractResult(params) {
                if (!params) return null;
                if (params.structuredContent) return params.structuredContent;
                if (Array.isArray(params.content)) {
                  for (var i = 0; i < params.content.length; i++) {
                    if (params.content[i].type === "text") {
                      try { return JSON.parse(params.content[i].text); } catch (_e) {}
                    }
                  }
                }
                return params;
              }

              function callRefine(ops) {
                if (!state.figureId) return;
                rpcRequest("tools/call", {
                  name: "rbplot_refine",
                  arguments: { figure_id: state.figureId, ops: ops, format: "svg" }
                }).then(function(res){
                  renderPayload(extractResult(res));
                }).catch(function(){});
              }

              btnTheme.addEventListener("click", function(){
                var nextTheme = state.theme === "dark" ? "impeccable" : "dark";
                callRefine([{ op: "set_theme", theme: nextTheme }]);
              });
              btnInsights.addEventListener("click", function(){
                callRefine([{ op: "annotate_insights", max_per_axes: 2 }]);
              });
              btnFix.addEventListener("click", function(){
                callRefine([{ op: "auto_fix" }]);
              });
              btnSvg.addEventListener("click", function(){
                if (!state.svg) return;
                var blob = new Blob([state.svg], { type: "image/svg+xml;charset=utf-8" });
                var url = URL.createObjectURL(blob);
                var a = document.createElement("a");
                a.href = url; a.download = (state.figureId || "rbplot") + ".svg"; a.click();
                setTimeout(function(){ URL.revokeObjectURL(url); }, 1000);
              });

              window.addEventListener("message", function(ev){
                var msg = ev.data;
                if (!msg || msg.jsonrpc !== "2.0") return;
                if (msg.id && pending[msg.id]) {
                  var p = pending[msg.id];
                  delete pending[msg.id];
                  if (msg.error) p.reject(msg.error); else p.resolve(msg.result);
                  return;
                }
                if (msg.method === "ui/notifications/tool-result") {
                  renderPayload(extractResult(msg.params));
                }
              });

              rpcRequest("ui/initialize", {
                protocolVersion: "2026-01-26",
                appInfo: { name: "rbplot-viewer", version: "#{Rbplot::VERSION}" },
                appCapabilities: { availableDisplayModes: ["inline", "fullscreen"] }
              }).then(function(){
                rpcNotify("ui/notifications/initialized", {});
              }).catch(function(){});
            })();
            </script>
          </body>
          </html>
        HTML
      end
    end
  end
end
