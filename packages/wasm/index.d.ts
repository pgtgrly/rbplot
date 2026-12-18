export type Format = "svg" | "html" | "webgl" | "png" | "pdf" | "spec" | "audit" | "describe";

export interface RenderOptions {
  /** Output format (default "svg"). */
  format?: Format;
  /** PNG pixel scale, 1 to 4 (default 1). */
  scale?: number;
  /** Theme name, e.g. "dark" or "publication"; overrides the spec's theme. */
  theme?: string;
}

export interface Renderer {
  render(spec: object | string, options?: RenderOptions & { format?: "png" | "pdf" }): Uint8Array | string;
  render(spec: object | string, options?: RenderOptions): string | Uint8Array;
  validate(spec: object | string): { valid: boolean; errors: string[] };
  readonly version: string;
}

export interface CreateOptions {
  /** Path (Node) or URL (browser) of ruby+stdlib.wasm. */
  wasm?: string;
  /** Path (Node) or URL (browser) of the rbplot.rb bundle. */
  bundle?: string;
}

export const VERSION: string;
export function createRenderer(options?: CreateOptions): Promise<Renderer>;
export function renderSpec(spec: object | string, options?: RenderOptions): Promise<string | Uint8Array>;
