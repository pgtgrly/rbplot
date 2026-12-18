import { Controller } from "@hotwired/stimulus"

// Connects rbplot interactive charts to Turbo.
//
// Drag across an interactive chart to zoom; the chart dispatches `rbplot:brush`
// with the selected data range. This controller adds that range to a URL as
// `xmin` / `xmax` query params and reloads a Turbo Frame (or the page) with it.
//
//   <div data-controller="rbplot-brush"
//        data-rbplot-brush-frame-value="orders_table"
//        data-rbplot-brush-url-value="<%= orders_path %>">
//     <%= rbplot_interactive_chart { |fig, ax| ax.plot(@dates, @counts) } %>
//   </div>
//
// In the controller, read params[:xmin] / params[:xmax]. Date axes send Unix
// epoch seconds: Time.zone.at(params[:xmin].to_f).
export default class extends Controller {
  static values = { frame: String, url: String }

  connect() {
    this.onBrush = this.onBrush.bind(this)
    this.element.addEventListener("rbplot:brush", this.onBrush)
  }

  disconnect() {
    this.element.removeEventListener("rbplot:brush", this.onBrush)
  }

  onBrush(event) {
    const [xmin, xmax] = event.detail.xlim || []
    if (xmin === undefined || xmax === undefined) return

    const url = new URL(this.urlValue || window.location.href, window.location.origin)
    url.searchParams.set("xmin", xmin)
    url.searchParams.set("xmax", xmax)

    if (this.frameValue) {
      const frame = document.getElementById(this.frameValue)
      if (frame) {
        frame.src = url.toString()
        return
      }
    }
    if (window.Turbo) {
      window.Turbo.visit(url.toString())
    } else {
      window.location.assign(url.toString())
    }
  }
}
