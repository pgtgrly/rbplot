/*
 * rbplot-native: C versions of rbplot's hot loops.
 *
 * Every function repeats the arithmetic of the Ruby code it replaces, in the same order,
 * so results are bit-for-bit identical (compiled with -ffp-contract=off; Ruby's Float
 * operations are plain IEEE double operations and Float#round/#floor are C round/floor).
 * Functions return nil when given data they do not handle, and rbplot falls back to Ruby.
 */
#include <ruby.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#define SUBPIXEL 4

static VALUE mRbplot, mNative, cCanvas;
static ID id_mono, id_shape, id_square;

/* ------------------------------------------------------------------ helpers */

/* Numeric value of an Array element; returns 0 for anything that is not a Float or Integer. */
static int num_value(VALUE v, double *out) {
  if (RB_FLOAT_TYPE_P(v)) { *out = RFLOAT_VALUE(v); return 1; }
  if (RB_INTEGER_TYPE_P(v)) { *out = NUM2DBL(v); return 1; }
  return 0;
}

static double *doubles_of(VALUE ary, long n, int allow_nil_as_zero) {
  double *out = ALLOC_N(double, n > 0 ? n : 1);
  for (long i = 0; i < n; i++) {
    VALUE v = rb_ary_entry(ary, i);
    if (allow_nil_as_zero && NIL_P(v)) { out[i] = 0.0; continue; }
    if (!num_value(v, &out[i])) { xfree(out); return NULL; }
  }
  return out;
}

/* ------------------------------------------------------------------ LTTB */

/* Mirrors Data.keep_extremum!: the extreme index e (in LTTB bucket b, -1 if none) replaces
 * that bucket's pick unless the pick is the other extreme; then it is appended. */
static long keep_extremum(long *chosen, long len, long e, long b, long other) {
  if (e < 0 || b < 0) return len;
  for (long k = 0; k < len; k++) if (chosen[k] == e) return len;
  if (chosen[b + 1] == other) chosen[len++] = e;
  else chosen[b + 1] = e;
  return len;
}

static int cmp_long(const void *a, const void *b) {
  long x = *(const long *)a, y = *(const long *)b;
  return (x > y) - (x < y);
}

static VALUE native_lttb(VALUE self, VALUE xs, VALUE ys, VALUE vlimit) {
  Check_Type(xs, T_ARRAY);
  Check_Type(ys, T_ARRAY);
  long n = RARRAY_LEN(xs);
  long limit = NUM2LONG(vlimit);
  if (limit < 3) limit = 3;
  if (n <= limit) return rb_ary_new_from_args(2, xs, ys);
  if (RARRAY_LEN(ys) < n) return Qnil;

  double *x = doubles_of(xs, n, 0);
  if (!x) return Qnil;
  double *y = doubles_of(ys, n, 0);
  if (!y) { xfree(x); return Qnil; }

  /* First minimum and first maximum finite y (as Data.finite_extrema_indices). */
  long gmin = -1, gmax = -1;
  for (long i = 0; i < n; i++) {
    if (!isfinite(y[i])) continue;
    if (gmin < 0 || y[i] < y[gmin]) gmin = i;
    if (gmax < 0 || y[i] > y[gmax]) gmax = i;
  }
  long bmin = -1, bmax = -1;
  long *chosen = ALLOC_N(long, limit + 2);
  chosen[0] = 0;
  chosen[limit - 1] = n - 1;

  double bucket = (double)(n - 2) / (double)(limit - 2);
  long prev = 0;
  for (long i = 0; i < limit - 2; i++) {
    long next_start = (long)floor((double)(i + 1) * bucket) + 1;
    long next_end = (long)floor((double)(i + 2) * bucket) + 1;
    if (next_end > n) next_end = n;
    double ax_ = 0.0, ay_ = 0.0;
    long count = 0;
    for (long k = next_start; k < next_end; k++) {
      if (isfinite(x[k]) && isfinite(y[k])) { ax_ += x[k]; ay_ += y[k]; count++; }
    }
    double avg_x, avg_y;
    if (count > 0) {
      avg_x = ax_ / (double)count;
      avg_y = ay_ / (double)count;
    } else {
      avg_x = next_start < n ? x[next_start] : 0.0;
      avg_y = next_start < n ? y[next_start] : 0.0;
    }
    long cur_start = (long)floor((double)i * bucket) + 1;
    long cur_end = (long)floor((double)(i + 1) * bucket) + 1;
    if (cur_end > n - 1) cur_end = n - 1;
    if (gmin >= cur_start && gmin < cur_end) bmin = i;
    if (gmax >= cur_start && gmax < cur_end) bmax = i;
    double ax = x[prev], ay = y[prev];
    double max_area = -1.0;
    long best = cur_start;
    for (long j = cur_start; j < cur_end; j++) {
      double bx = x[j], by = y[j];
      if (isfinite(bx) && isfinite(by)) {
        double area = fabs((ax - avg_x) * (by - ay) - (ax - bx) * (avg_y - ay));
        if (area > max_area) { max_area = area; best = j; }
      }
    }
    chosen[i + 1] = best;
    prev = best;
  }
  long len = limit;
  len = keep_extremum(chosen, len, gmin, bmin, gmax);
  len = keep_extremum(chosen, len, gmax, bmax, gmin);
  if (len > limit) qsort(chosen, len, sizeof(long), cmp_long);

  VALUE ox = rb_ary_new_capa(len);
  VALUE oy = rb_ary_new_capa(len);
  for (long k = 0; k < len; k++) {
    rb_ary_push(ox, rb_ary_entry(xs, chosen[k]));
    rb_ary_push(oy, rb_ary_entry(ys, chosen[k]));
  }
  xfree(chosen);
  xfree(x);
  xfree(y);
  return rb_ary_new_from_args(2, ox, oy);
}

/* ------------------------------------------------------------------ M4 min/max */

static VALUE native_minmax(VALUE self, VALUE xs, VALUE ys, VALUE vbuckets) {
  Check_Type(xs, T_ARRAY);
  Check_Type(ys, T_ARRAY);
  long n = RARRAY_LEN(xs);
  long buckets = NUM2LONG(vbuckets);
  if (buckets < 1 || n <= buckets * 4) return rb_ary_new_from_args(2, xs, ys);
  if (RARRAY_LEN(ys) < n) return Qnil;

  /* y values: finite numbers count, anything else is skipped (as in Ruby). */
  double *y = ALLOC_N(double, n);
  char *ok = ALLOC_N(char, n);
  for (long i = 0; i < n; i++) {
    double v;
    ok[i] = num_value(rb_ary_entry(ys, i), &v) && isfinite(v);
    y[i] = ok[i] ? v : NAN;
  }
  double size = (double)n / (double)buckets;
  VALUE ox = rb_ary_new_capa(buckets * 4);
  VALUE oy = rb_ary_new_capa(buckets * 4);
  for (long b = 0; b < buckets; b++) {
    long lo = (long)floor((double)b * size);
    long hi = (long)floor((double)(b + 1) * size);
    if (hi > n) hi = n;
    hi -= 1;
    if (hi < lo) continue;
    long mn = lo, mx = lo;
    for (long i = lo; i <= hi; i++) {
      if (!ok[i]) continue;
      if (!ok[mn] || y[i] < y[mn]) mn = i;
      if (!ok[mx] || y[i] > y[mx]) mx = i;
    }
    long idx[4] = {lo, hi, mn, mx};
    /* uniq + sort of four indices */
    for (int a = 1; a < 4; a++) {
      long v = idx[a];
      int k = a - 1;
      while (k >= 0 && idx[k] > v) { idx[k + 1] = idx[k]; k--; }
      idx[k + 1] = v;
    }
    for (int a = 0; a < 4; a++) {
      if (a > 0 && idx[a] == idx[a - 1]) continue;
      rb_ary_push(ox, rb_ary_entry(xs, idx[a]));
      rb_ary_push(oy, rb_ary_entry(ys, idx[a]));
    }
  }
  xfree(y);
  xfree(ok);
  return rb_ary_new_from_args(2, ox, oy);
}

/* ------------------------------------------------------------------ raster canvas */

typedef struct {
  int count, reach;
  int *dx, *dy;
  double *cov;
  /* log kernel for one alpha */
  double log_alpha;
  int has_log;
  double *logv;
  long *off;
} kernel_t;

#define KCACHE_RQ 1024

typedef struct {
  long w, h;
  int mono;
  unsigned char mono_rgb[3];
  double *acc;              /* mono: sum of log(1 - a) */
  double *r, *g, *b, *a;    /* colour: premultiplied */
  kernel_t *cache[2][KCACHE_RQ][SUBPIXEL][SUBPIXEL];
} canvas_t;

static void kernel_free(kernel_t *k) {
  if (!k) return;
  xfree(k->dx); xfree(k->dy); xfree(k->cov);
  if (k->logv) xfree(k->logv);
  if (k->off) xfree(k->off);
  xfree(k);
}

static void canvas_free(void *p) {
  canvas_t *c = p;
  if (c->acc) xfree(c->acc);
  if (c->r) { xfree(c->r); xfree(c->g); xfree(c->b); xfree(c->a); }
  for (int s = 0; s < 2; s++)
    for (int q = 0; q < KCACHE_RQ; q++)
      for (int fx = 0; fx < SUBPIXEL; fx++)
        for (int fy = 0; fy < SUBPIXEL; fy++) kernel_free(c->cache[s][q][fx][fy]);
  xfree(c);
}

static size_t canvas_memsize(const void *p) {
  const canvas_t *c = p;
  return sizeof(canvas_t) + (size_t)(c->w * c->h) * sizeof(double) * (c->mono ? 1 : 4);
}

static const rb_data_type_t canvas_type = {
  "Rbplot::Native::Canvas", {0, canvas_free, canvas_memsize,}, 0, 0, RUBY_TYPED_FREE_IMMEDIATELY
};

static VALUE canvas_alloc(VALUE klass) {
  canvas_t *c;
  VALUE obj = TypedData_Make_Struct(klass, canvas_t, &canvas_type, c);
  return obj;
}

static canvas_t *get_canvas(VALUE self) {
  canvas_t *c;
  TypedData_Get_Struct(self, canvas_t, &canvas_type, c);
  return c;
}

/* Canvas.new(width, height, mono: nil) */
static VALUE canvas_init(int argc, VALUE *argv, VALUE self) {
  VALUE vw, vh, opts;
  rb_scan_args(argc, argv, "2:", &vw, &vh, &opts);
  canvas_t *c = get_canvas(self);
  long w = NUM2LONG(rb_funcall(vw, rb_intern("to_i"), 0));
  long h = NUM2LONG(rb_funcall(vh, rb_intern("to_i"), 0));
  c->w = w < 1 ? 1 : w;
  c->h = h < 1 ? 1 : h;
  VALUE mono = NIL_P(opts) ? Qnil : rb_hash_lookup(opts, ID2SYM(id_mono));
  long n = c->w * c->h;
  if (!NIL_P(mono)) {
    c->mono = 1;
    for (int i = 0; i < 3; i++) c->mono_rgb[i] = (unsigned char)NUM2INT(rb_ary_entry(mono, i));
    c->acc = ZALLOC_N(double, n);
  } else {
    c->r = ZALLOC_N(double, n);
    c->g = ZALLOC_N(double, n);
    c->b = ZALLOC_N(double, n);
    c->a = ZALLOC_N(double, n);
  }
  rb_iv_set(self, "@mono", mono);
  return self;
}

static VALUE canvas_width(VALUE self) { return LONG2NUM(get_canvas(self)->w); }
static VALUE canvas_height(VALUE self) { return LONG2NUM(get_canvas(self)->h); }

/* Same cells, in the same order, as Raster::Canvas#build_kernel. */
static kernel_t *build_kernel(int square, long rq, int fx, int fy) {
  double radius = (double)rq / SUBPIXEL;
  if (radius < 0.5) radius = 0.5;
  double cx = (fx + 0.5) / SUBPIXEL;
  double cy = (fy + 0.5) / SUBPIXEL;
  int reach = (int)ceil(radius) + 1;
  static const double samples[4] = {0.125, 0.375, 0.625, 0.875};
  double r2 = radius * radius;
  int side = 2 * reach + 1;
  kernel_t *k = ZALLOC(kernel_t);
  k->dx = ALLOC_N(int, side * side);
  k->dy = ALLOC_N(int, side * side);
  k->cov = ALLOC_N(double, side * side);
  k->reach = reach;
  for (int dy = -reach; dy <= reach; dy++) {
    for (int dx = -reach; dx <= reach; dx++) {
      int hits = 0;
      for (int a = 0; a < 4; a++) {
        double py = ((double)dy + samples[a]) - cy;
        for (int b = 0; b < 4; b++) {
          double px = ((double)dx + samples[b]) - cx;
          int inside = square ? (fabs(px) <= radius && fabs(py) <= radius) : (px * px + py * py <= r2);
          if (inside) hits++;
        }
      }
      if (hits > 0) {
        k->dx[k->count] = dx;
        k->dy[k->count] = dy;
        k->cov[k->count] = hits / 16.0;
        k->count++;
      }
    }
  }
  if (k->count == 0) k->reach = 0;
  return k;
}

/* stamp(cx, cy, radius, rgb, alpha, shape: :disc) */
static VALUE canvas_stamp(int argc, VALUE *argv, VALUE self) {
  VALUE vcx, vcy, vrad, vrgb, valpha, opts;
  rb_scan_args(argc, argv, "5:", &vcx, &vcy, &vrad, &vrgb, &valpha, &opts);
  canvas_t *c = get_canvas(self);
  double cx = NUM2DBL(vcx), cy = NUM2DBL(vcy);
  if (!isfinite(cx) || !isfinite(cy)) return Qnil;
  double radius = NUM2DBL(vrad), alpha = NUM2DBL(valpha);
  int square = 0;
  if (!NIL_P(opts)) {
    VALUE shape = rb_hash_lookup(opts, ID2SYM(id_shape));
    square = shape == ID2SYM(id_square);
  }
  double fix = floor(cx), fiy = floor(cy);
  long ix = (long)fix, iy = (long)fiy;
  int fx = (int)floor((cx - fix) * SUBPIXEL);
  int fy = (int)floor((cy - fiy) * SUBPIXEL);
  long rq = (long)round(radius * SUBPIXEL);
  kernel_t *k;
  int cached = rq >= 0 && rq < KCACHE_RQ && fx >= 0 && fx < SUBPIXEL && fy >= 0 && fy < SUBPIXEL;
  if (cached) {
    k = c->cache[square][rq][fx][fy];
    if (!k) k = c->cache[square][rq][fx][fy] = build_kernel(square, rq, fx, fy);
  } else {
    k = build_kernel(square, rq, fx, fy);
  }
  long w = c->w, h = c->h;
  int reach = k->reach;
  int inside = ix - reach >= 0 && iy - reach >= 0 && ix + reach < w && iy + reach < h;

  if (c->mono) {
    if (!k->has_log || k->log_alpha != alpha) {
      if (!k->logv) { k->logv = ALLOC_N(double, k->count > 0 ? k->count : 1); k->off = ALLOC_N(long, k->count > 0 ? k->count : 1); }
      for (int i = 0; i < k->count; i++) {
        double av = alpha * k->cov[i];
        k->logv[i] = log(1.0 - (av < 0.999999 ? av : 0.999999));
        k->off[i] = (long)k->dy[i] * w + k->dx[i];
      }
      k->log_alpha = alpha;
      k->has_log = 1;
    }
    long base = iy * w + ix;
    double *acc = c->acc;
    if (inside) {
      for (int i = 0; i < k->count; i++) acc[base + k->off[i]] += k->logv[i];
    } else {
      for (int i = 0; i < k->count; i++) {
        long x = ix + k->dx[i], y = iy + k->dy[i];
        if (x < 0 || y < 0 || x >= w || y >= h) continue;
        acc[base + k->off[i]] += k->logv[i];
      }
    }
  } else {
    double sr = NUM2DBL(rb_ary_entry(vrgb, 0)) / 255.0;
    double sg = NUM2DBL(rb_ary_entry(vrgb, 1)) / 255.0;
    double sb = NUM2DBL(rb_ary_entry(vrgb, 2)) / 255.0;
    for (int i = 0; i < k->count; i++) {
      long x = ix + k->dx[i], y = iy + k->dy[i];
      if (x < 0 || y < 0 || x >= w || y >= h) continue;
      double a = alpha * k->cov[i];
      long p = y * w + x;
      double keep = 1.0 - a;
      c->r[p] = sr * a + c->r[p] * keep;
      c->g[p] = sg * a + c->g[p] * keep;
      c->b[p] = sb * a + c->b[p] * keep;
      c->a[p] = a + c->a[p] * keep;
    }
  }
  if (!cached) kernel_free(k);
  return Qnil;
}

static inline unsigned char clamp255(double v) {
  double r = round(v);
  if (r < 0) return 0;
  if (r > 255) return 255;
  return (unsigned char)r;
}

/* Straight (non-premultiplied) RGBA bytes, as Raster::Canvas#to_rgba. */
static VALUE canvas_to_rgba(VALUE self) {
  canvas_t *c = get_canvas(self);
  long n = c->w * c->h;
  VALUE str = rb_str_new(NULL, n * 4);
  unsigned char *out = (unsigned char *)RSTRING_PTR(str);
  memset(out, 0, n * 4);
  if (c->mono) {
    for (long i = 0; i < n; i++) {
      double l = c->acc[i];
      if (l > -0.002) continue;
      out[4 * i] = c->mono_rgb[0];
      out[4 * i + 1] = c->mono_rgb[1];
      out[4 * i + 2] = c->mono_rgb[2];
      out[4 * i + 3] = clamp255((1.0 - exp(l)) * 255.0);
    }
  } else {
    for (long i = 0; i < n; i++) {
      double a = c->a[i];
      if (!(a > 1e-6)) continue;
      out[4 * i] = clamp255(c->r[i] / a * 255.0);
      out[4 * i + 1] = clamp255(c->g[i] / a * 255.0);
      out[4 * i + 2] = clamp255(c->b[i] / a * 255.0);
      out[4 * i + 3] = clamp255(a * 255.0);
    }
  }
  return str;
}

/* ------------------------------------------------------------------ datashade */

/*
 * datashade_counts(xs, ys, line, w, h, s, [box_x, box_y, box_w, box_h], [tx_min, tx_span, ty_min, ty_span])
 * Returns a binary String of native uint32 counts (w * h), or nil for unsupported data.
 */
static VALUE native_datashade_counts(VALUE self, VALUE xs, VALUE ys, VALUE line, VALUE vw, VALUE vh,
                                     VALUE vs, VALUE vbox, VALUE vlin) {
  Check_Type(xs, T_ARRAY);
  Check_Type(ys, T_ARRAY);
  long n = RARRAY_LEN(xs);
  if (RARRAY_LEN(ys) < n) return Qnil;
  long w = NUM2LONG(vw), h = NUM2LONG(vh);
  double s = NUM2DBL(vs);
  double bx = NUM2DBL(rb_ary_entry(vbox, 0)), by = NUM2DBL(rb_ary_entry(vbox, 1));
  double bw = NUM2DBL(rb_ary_entry(vbox, 2)), bh = NUM2DBL(rb_ary_entry(vbox, 3));
  double txmin = NUM2DBL(rb_ary_entry(vlin, 0)), txspan = NUM2DBL(rb_ary_entry(vlin, 1));
  double tymin = NUM2DBL(rb_ary_entry(vlin, 2)), tyspan = NUM2DBL(rb_ary_entry(vlin, 3));

  /* Scale::Linear#transform is val.to_f (nil.to_f is 0.0); valid_value? is finite?. */
  double *x = doubles_of(xs, n, 1);
  if (!x) return Qnil;
  double *y = doubles_of(ys, n, 1);
  if (!y) { xfree(x); return Qnil; }

  VALUE str = rb_str_new(NULL, w * h * (long)sizeof(uint32_t));
  uint32_t *counts = (uint32_t *)RSTRING_PTR(str);
  memset(counts, 0, w * h * sizeof(uint32_t));
  int is_line = RTEST(line);
  int have_prev = 0;
  double pxp = 0, pyp = 0;
  for (long i = 0; i < n; i++) {
    int valid = isfinite(x[i]) && isfinite(y[i]);
    double px = 0, py = 0;
    if (valid) {
      double nx = (x[i] - txmin) / txspan;
      double ny = (y[i] - tymin) / tyspan;
      double sx_ = bx + nx * bw;
      double sy_ = by + bh - ny * bh;
      px = (sx_ - bx) * s;
      py = (sy_ - by) * s;
    }
    if (!is_line) {
      if (!valid) continue;
      double fcx = floor(px), fcy = floor(py);
      if (fcx >= 0 && fcy >= 0 && fcx < (double)w && fcy < (double)h) counts[(long)fcy * w + (long)fcx]++;
      continue;
    }
    if (valid && have_prev) {
      /* Same DDA as Datashade#rasterize_segment. */
      double dx = px - pxp, dy = py - pyp;
      double m = fabs(dx) > fabs(dy) ? fabs(dx) : fabs(dy);
      double steps = ceil(m);
      if (steps == 0) steps = 1;
      if (steps <= 20000) {
        double stx = dx / steps, sty = dy / steps;
        double cxp = pxp, cyp = pyp;
        long last = 0;
        int has_last = 0;
        long total = (long)steps + 1;
        for (long k = 0; k < total; k++) {
          double fcx = floor(cxp), fcy = floor(cyp);
          if (fcx >= 0 && fcy >= 0 && fcx < (double)w && fcy < (double)h) {
            long idx = (long)fcy * w + (long)fcx;
            if (!(has_last && idx == last)) {
              counts[idx]++;
              last = idx;
              has_last = 1;
            }
          }
          cxp += stx;
          cyp += sty;
        }
      }
    }
    have_prev = valid;
    pxp = px;
    pyp = py;
  }
  xfree(x);
  xfree(y);
  return str;
}

static VALUE native_datashade_spread(VALUE self, VALUE packed, VALUE vw, VALUE vh, VALUE vr) {
  long w = NUM2LONG(vw), h = NUM2LONG(vh), r = NUM2LONG(vr);
  const uint32_t *src = (const uint32_t *)RSTRING_PTR(packed);
  VALUE out = rb_str_dup(packed);
  rb_str_modify(out);
  uint32_t *dst = (uint32_t *)RSTRING_PTR(out);
  for (long yy = 0; yy < h; yy++) {
    for (long xx = 0; xx < w; xx++) {
      uint32_t c = src[yy * w + xx];
      if (c == 0) continue;
      for (long y2 = yy - r; y2 <= yy + r; y2++) {
        if (y2 < 0 || y2 >= h) continue;
        for (long x2 = xx - r; x2 <= xx + r; x2++) {
          if (x2 < 0 || x2 >= w || (x2 == xx && y2 == yy)) continue;
          if (dst[y2 * w + x2] < c) dst[y2 * w + x2] = c;
        }
      }
    }
  }
  return out;
}

static VALUE native_datashade_max(VALUE self, VALUE packed) {
  long n = RSTRING_LEN(packed) / (long)sizeof(uint32_t);
  const uint32_t *c = (const uint32_t *)RSTRING_PTR(packed);
  uint32_t m = 0;
  for (long i = 0; i < n; i++) if (c[i] > m) m = c[i];
  return ULONG2NUM(m);
}

static int cmp_u32(const void *a, const void *b) {
  uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b;
  return (x > y) - (x < y);
}

/* datashade_shade(counts, how, lut) -> RGBA String. how: "linear", "log" or "eq_hist". */
static VALUE native_datashade_shade(VALUE self, VALUE packed, VALUE vhow, VALUE lut) {
  long n = RSTRING_LEN(packed) / (long)sizeof(uint32_t);
  const uint32_t *c = (const uint32_t *)RSTRING_PTR(packed);
  const unsigned char *l = (const unsigned char *)RSTRING_PTR(lut);
  if (RSTRING_LEN(lut) < 1024) rb_raise(rb_eArgError, "lut must be 256 RGBA entries");
  const char *how = StringValueCStr(vhow);
  uint32_t mx = 0;
  for (long i = 0; i < n; i++) if (c[i] > mx) mx = c[i];
  double max = (double)mx;
  VALUE str = rb_str_new(NULL, n * 4);
  unsigned char *out = (unsigned char *)RSTRING_PTR(str);
  memset(out, 0, n * 4);
  int mode = strcmp(how, "linear") == 0 ? 0 : strcmp(how, "log") == 0 ? 1 : 2;

  uint32_t *uniq = NULL;
  long *last = NULL;
  long nuniq = 0;
  double denom = 1.0;
  if (mode == 2) {
    /* Ruby: ranks[c] = last index of c in the sorted non-zero counts; n = max(len - 1, 1). */
    long nz = 0;
    for (long i = 0; i < n; i++) if (c[i]) nz++;
    uint32_t *sorted = ALLOC_N(uint32_t, nz > 0 ? nz : 1);
    long k = 0;
    for (long i = 0; i < n; i++) if (c[i]) sorted[k++] = c[i];
    qsort(sorted, nz, sizeof(uint32_t), cmp_u32);
    uniq = ALLOC_N(uint32_t, nz > 0 ? nz : 1);
    last = ALLOC_N(long, nz > 0 ? nz : 1);
    for (long i = 0; i < nz; i++) {
      if (nuniq > 0 && uniq[nuniq - 1] == sorted[i]) last[nuniq - 1] = i;
      else { uniq[nuniq] = sorted[i]; last[nuniq] = i; nuniq++; }
    }
    xfree(sorted);
    denom = (double)(nz - 1 > 1 ? nz - 1 : 1);
  }
  double logmax = log(1.0 + max);
  for (long i = 0; i < n; i++) {
    uint32_t v = c[i];
    if (!v) continue;
    double norm;
    if (mode == 0) norm = (double)v / max;
    else if (mode == 1) norm = log(1.0 + (double)v) / logmax;
    else {
      long lo = 0, hi = nuniq - 1, rank = 0;
      while (lo <= hi) {
        long mid = (lo + hi) / 2;
        if (uniq[mid] == v) { rank = last[mid]; break; }
        if (uniq[mid] < v) lo = mid + 1; else hi = mid - 1;
      }
      norm = (double)rank / denom;
    }
    unsigned char j = clamp255(norm * 255);
    memcpy(out + 4 * i, l + 4 * j, 4);
  }
  if (uniq) { xfree(uniq); xfree(last); }
  return str;
}

/* ------------------------------------------------------------------ KDE */

/* kde_sums(values, grid, h): for each grid point the sum of exp(-u^2/2) with |u| < 6. */
static VALUE native_kde_sums(VALUE self, VALUE vals, VALUE grid, VALUE vh) {
  Check_Type(vals, T_ARRAY);
  Check_Type(grid, T_ARRAY);
  long n = RARRAY_LEN(vals), m = RARRAY_LEN(grid);
  double h = NUM2DBL(vh);
  double *v = doubles_of(vals, n, 0);
  if (!v) rb_raise(rb_eTypeError, "kde_sums needs numeric values");
  VALUE out = rb_ary_new_capa(m);
  for (long g = 0; g < m; g++) {
    double xg = NUM2DBL(rb_ary_entry(grid, g));
    double sum = 0.0;
    for (long i = 0; i < n; i++) {
      double u = (xg - v[i]) / h;
      if (fabs(u) < 6.0) sum += exp(-0.5 * u * u);
    }
    rb_ary_push(out, DBL2NUM(sum));
  }
  xfree(v);
  return out;
}

/* ------------------------------------------------------------------ force layout */

/* force_layout(pos, edges, k, iterations) -> new pos (Fruchterman-Reingold, as NetworkSeries). */
static VALUE native_force_layout(VALUE self, VALUE vpos, VALUE vedges, VALUE vk, VALUE viters) {
  Check_Type(vpos, T_ARRAY);
  Check_Type(vedges, T_ARRAY);
  long n = RARRAY_LEN(vpos), ne = RARRAY_LEN(vedges);
  double k = NUM2DBL(vk);
  long iters = NUM2LONG(viters);
  double *px = ALLOC_N(double, n > 0 ? n : 1), *py = ALLOC_N(double, n > 0 ? n : 1);
  double *dx_ = ALLOC_N(double, n > 0 ? n : 1), *dy_ = ALLOC_N(double, n > 0 ? n : 1);
  long *ea = ALLOC_N(long, ne > 0 ? ne : 1), *eb = ALLOC_N(long, ne > 0 ? ne : 1);
  for (long i = 0; i < n; i++) {
    VALUE p = rb_ary_entry(vpos, i);
    px[i] = NUM2DBL(rb_ary_entry(p, 0));
    py[i] = NUM2DBL(rb_ary_entry(p, 1));
  }
  for (long e = 0; e < ne; e++) {
    VALUE p = rb_ary_entry(vedges, e);
    ea[e] = NUM2LONG(rb_ary_entry(p, 0));
    eb[e] = NUM2LONG(rb_ary_entry(p, 1));
  }
  double temp = 0.1;
  for (long it = 0; it < iters; it++) {
    for (long i = 0; i < n; i++) { dx_[i] = 0.0; dy_[i] = 0.0; }
    for (long i = 0; i < n; i++) {
      double xi = px[i], yi = py[i];
      for (long j = i + 1; j < n; j++) {
        double dx = xi - px[j];
        double dy = yi - py[j];
        double d2 = dx * dx + dy * dy + 1e-9;
        double f = k * k / d2;
        dx_[i] += dx * f;
        dy_[i] += dy * f;
        dx_[j] -= dx * f;
        dy_[j] -= dy * f;
      }
    }
    for (long e = 0; e < ne; e++) {
      long i = ea[e], j = eb[e];
      double dx = px[i] - px[j];
      double dy = py[i] - py[j];
      double d = sqrt(dx * dx + dy * dy) + 1e-9;
      double f = d / k;
      dx_[i] -= dx * f;
      dy_[i] -= dy * f;
      dx_[j] += dx * f;
      dy_[j] += dy * f;
    }
    for (long i = 0; i < n; i++) {
      dx_[i] += (0.5 - px[i]) * 0.05;
      dy_[i] += (0.5 - py[i]) * 0.05;
      double d = sqrt(dx_[i] * dx_[i] + dy_[i] * dy_[i]) + 1e-9;
      double step = (temp < d ? temp : d) / d;
      px[i] += dx_[i] * step;
      py[i] += dy_[i] * step;
    }
    temp *= 0.985;
  }
  VALUE out = rb_ary_new_capa(n);
  for (long i = 0; i < n; i++) rb_ary_push(out, rb_ary_new_from_args(2, DBL2NUM(px[i]), DBL2NUM(py[i])));
  xfree(px); xfree(py); xfree(dx_); xfree(dy_); xfree(ea); xfree(eb);
  return out;
}

/* ------------------------------------------------------------------ Ruby-exact sums */

/* Array#sum over Floats (or a block returning Floats): Kahan-Babuska summation as in array.c. */
typedef struct { double f, c; } ksum_t;
static inline void ksum_add(ksum_t *k, double x) {
  if (isnan(k->f)) return;
  if (isnan(x)) { k->f = x; return; }
  if (isinf(x)) { k->f = (isinf(k->f) && signbit(x) != signbit(k->f)) ? NAN : x; return; }
  if (isinf(k->f)) return;
  double t = k->f + x;
  if (fabs(k->f) >= fabs(x)) k->c += ((k->f - t) + x); else k->c += ((x - t) + k->f);
  k->f = t;
}
static inline double ksum_value(ksum_t *k) { return k->f + k->c; }

/* Sum of a homogeneous column: exact for Integers (as Ruby), compensated for Floats. */
static double column_sum(const double *v, long n, int ints) {
  if (ints) {
    long long s = 0;
    for (long i = 0; i < n; i++) s += (long long)v[i];
    return (double)s;
  }
  ksum_t k = {0.0, 0.0};
  for (long i = 0; i < n; i++) ksum_add(&k, v[i]);
  return ksum_value(&k);
}

#define EXACT_INT_LIMIT 9007199254740992.0 /* 2^53 */

/* Column type: 1 = all Integers (fixnum, |v| < 2^53), 0 = all Floats; -1 = mixed/other.
 * Non-Numeric entries (nil, strings) are skipped by the caller's filter. */
static int column_kind(VALUE ary, long n) {
  int kind = -2;
  for (long i = 0; i < n; i++) {
    VALUE v = rb_ary_entry(ary, i);
    int k;
    if (RB_FLOAT_TYPE_P(v)) k = 0;
    else if (FIXNUM_P(v)) {
      if (fabs((double)FIX2LONG(v)) >= EXACT_INT_LIMIT) return -1;
      k = 1;
    } else if (rb_obj_is_kind_of(v, rb_cNumeric)) return -1;
    else continue;
    if (kind == -2) kind = k; else if (kind != k) return -1;
  }
  return kind == -2 ? 0 : kind;
}

/* k-th smallest of v[0..n) (rearranges v so v[k] holds it, smaller values before and
 * larger after): introselect-style quickselect with a three-way partition, so runs of
 * equal values stay linear. */
static double select_kth(double *v, long n, long k) {
  long lo = 0, hi = n - 1;
  while (hi > lo) {
    long m = lo + (hi - lo) / 2;
    double a = v[lo], b = v[m], c = v[hi];
    double pivot = (a < b) ? ((b < c) ? b : (a < c ? c : a)) : ((a < c) ? a : (b < c ? c : b));
    long lt = lo, gt = hi, i = lo;
    while (i <= gt) {
      if (v[i] < pivot) { double t = v[lt]; v[lt] = v[i]; v[i] = t; lt++; i++; }
      else if (v[i] > pivot) { double t = v[gt]; v[gt] = v[i]; v[i] = t; gt--; }
      else i++;
    }
    if (k < lt) hi = lt - 1;
    else if (k > gt) lo = gt + 1;
    else return v[k];
  }
  return v[k];
}

static VALUE num_obj(double v, int ints) { return ints ? LL2NUM((long long)v) : DBL2NUM(v); }

/*
 * xy_summary(xs, ys) -> Hash of the statistics Agent::Describe computes for a series
 * (pairs where both values are finite numbers), or nil for data it does not handle.
 */
static VALUE native_xy_summary(VALUE self, VALUE xs, VALUE ys) {
  Check_Type(xs, T_ARRAY);
  Check_Type(ys, T_ARRAY);
  long n0 = RARRAY_LEN(xs) < RARRAY_LEN(ys) ? RARRAY_LEN(xs) : RARRAY_LEN(ys);
  /* zip pads xs beyond ys with nil, which the filter drops, so n0 is enough. */
  int xi = column_kind(xs, n0), yi = column_kind(ys, n0);
  if (xi < 0 || yi < 0) return Qnil;

  double *x = ALLOC_N(double, n0 > 0 ? n0 : 1), *y = ALLOC_N(double, n0 > 0 ? n0 : 1);
  long *idx = ALLOC_N(long, n0 > 0 ? n0 : 1);
  long n = 0;
  for (long i = 0; i < n0; i++) {
    double a, b;
    if (!num_value(rb_ary_entry(xs, i), &a) || !num_value(rb_ary_entry(ys, i), &b)) continue;
    if (!isfinite(a) || !isfinite(b)) continue;
    x[n] = a; y[n] = b; idx[n] = i; n++;
  }
  VALUE h = rb_hash_new();
  rb_hash_aset(h, ID2SYM(rb_intern("count")), LONG2NUM(n));
  if (n == 0) { xfree(x); xfree(y); xfree(idx); return h; }

  long peak = 0, trough = 0, xmin = 0, xmax = 0;
  for (long i = 1; i < n; i++) {
    if (y[i] > y[peak]) peak = i;
    if (y[i] < y[trough]) trough = i;
    if (x[i] < x[xmin]) xmin = i;
    if (x[i] > x[xmax]) xmax = i;
  }
  double dn = (double)n;
  double mean = column_sum(y, n, yi) / dn;
  ksum_t kv = {0.0, 0.0};
  for (long i = 0; i < n; i++) ksum_add(&kv, pow(y[i] - mean, 2.0));
  double var = ksum_value(&kv) / dn;

  /* Median by selection (O(n)) instead of a full sort: the same values sorted[mid - 1]
   * and sorted[mid] would hold. min and max are y[trough] and y[peak]. */
  double *sorted = ALLOC_N(double, n);
  memcpy(sorted, y, n * sizeof(double));
  long mid = n / 2;
  double hi_mid = select_kth(sorted, n, mid);
  VALUE median;
  if (n % 2 == 1) median = num_obj(hi_mid, yi);
  else {
    /* sorted[mid - 1] is the largest value left of the selected position. */
    double lo_mid = sorted[0];
    for (long i = 1; i < mid; i++) if (sorted[i] > lo_mid) lo_mid = sorted[i];
    if (yi) median = DBL2NUM((double)((long long)lo_mid + (long long)hi_mid) / 2.0);
    else median = DBL2NUM((lo_mid + hi_mid) / 2.0);
  }

  double mx = column_sum(x, n, xi) / dn, my = mean;
  ksum_t kxx = {0.0, 0.0}, kyy = {0.0, 0.0}, kxy = {0.0, 0.0};
  for (long i = 0; i < n; i++) {
    ksum_add(&kxx, pow(x[i] - mx, 2.0));
    ksum_add(&kyy, pow(y[i] - my, 2.0));
    ksum_add(&kxy, (x[i] - mx) * (y[i] - my));
  }
  long outliers = 0;
  double std = sqrt(var);
  if (n >= 5 && !(std < 1e-9)) {
    for (long i = 0; i < n; i++) if ((fabs(y[i] - mean) / std) > 2.5) outliers++;
  }

#define SET(k, v) rb_hash_aset(h, ID2SYM(rb_intern(k)), (v))
  SET("first_index", LONG2NUM(idx[0]));
  SET("last_index", LONG2NUM(idx[n - 1]));
  SET("peak_index", LONG2NUM(idx[peak]));
  SET("trough_index", LONG2NUM(idx[trough]));
  SET("x_min", num_obj(x[xmin], xi));
  SET("x_max", num_obj(x[xmax], xi));
  SET("min", num_obj(y[trough], yi));
  SET("max", num_obj(y[peak], yi));
  SET("median", median);
  SET("mean", DBL2NUM(mean));
  SET("var", DBL2NUM(var));
  SET("mx", DBL2NUM(mx));
  SET("my", DBL2NUM(my));
  SET("sxx", DBL2NUM(ksum_value(&kxx)));
  SET("syy", DBL2NUM(ksum_value(&kyy)));
  SET("sxy", DBL2NUM(ksum_value(&kxy)));
  SET("outliers", LONG2NUM(outliers));
#undef SET
  xfree(sorted); xfree(x); xfree(y); xfree(idx);
  return h;
}

/* finite_minmax(values) -> [min, max] of finite Floats/Integers (objects), [nil, nil], or
 * nil for other Numeric types. */
static VALUE native_finite_minmax(VALUE self, VALUE ary) {
  if (!RB_TYPE_P(ary, T_ARRAY)) return Qnil;
  long n = RARRAY_LEN(ary);
  VALUE lo = Qnil, hi = Qnil;
  double vlo = 0, vhi = 0;
  for (long i = 0; i < n; i++) {
    VALUE e = rb_ary_entry(ary, i);
    double v;
    if (RB_FLOAT_TYPE_P(e)) v = RFLOAT_VALUE(e);
    else if (FIXNUM_P(e)) {
      v = (double)FIX2LONG(e);
      if (fabs(v) >= EXACT_INT_LIMIT) return Qnil;
    } else if (rb_obj_is_kind_of(e, rb_cNumeric)) return Qnil;
    else continue;
    if (!isfinite(v)) continue;
    if (NIL_P(lo) || v < vlo) { lo = e; vlo = v; }
    if (NIL_P(hi) || v > vhi) { hi = e; vhi = v; }
  }
  return rb_ary_new_from_args(2, lo, hi);
}

/* ------------------------------------------------------------------ density (big scatter) */

/*
 * density_bin(xs, ys, cvals_or_nil, w, h, [x0, kx, y0, ky, xlog, ylog])
 *   -> [counts (uint32 String), csum (double String) | nil, ccount (uint32 String) | nil], or nil
 * Same arithmetic as Density.bin.
 */
static VALUE native_density_bin(VALUE self, VALUE xs, VALUE ys, VALUE cvals, VALUE vw, VALUE vh, VALUE vp) {
  Check_Type(xs, T_ARRAY);
  Check_Type(ys, T_ARRAY);
  Check_Type(vp, T_ARRAY);
  long n = RARRAY_LEN(xs) < RARRAY_LEN(ys) ? RARRAY_LEN(xs) : RARRAY_LEN(ys);
  long w = NUM2LONG(vw), h = NUM2LONG(vh);
  double x0 = NUM2DBL(rb_ary_entry(vp, 0)), kx = NUM2DBL(rb_ary_entry(vp, 1));
  double y0 = NUM2DBL(rb_ary_entry(vp, 2)), ky = NUM2DBL(rb_ary_entry(vp, 3));
  double xl = NUM2DBL(rb_ary_entry(vp, 4)), yl = NUM2DBL(rb_ary_entry(vp, 5));
  int has_c = !NIL_P(cvals);
  if (has_c) Check_Type(cvals, T_ARRAY);
  /* Check every value first: Ruby gives up (and goes generic) on any non-number. */
  for (long i = 0; i < n; i++) {
    double d;
    if (!num_value(RARRAY_AREF(xs, i), &d) || !num_value(RARRAY_AREF(ys, i), &d)) return Qnil;
  }
  VALUE vcounts = rb_str_new(NULL, w * h * (long)sizeof(uint32_t));
  uint32_t *counts = (uint32_t *)RSTRING_PTR(vcounts);
  memset(counts, 0, w * h * sizeof(uint32_t));
  VALUE vcsum = Qnil, vccount = Qnil;
  double *csum = NULL;
  uint32_t *ccount = NULL;
  if (has_c) {
    vcsum = rb_str_new(NULL, w * h * (long)sizeof(double));
    csum = (double *)RSTRING_PTR(vcsum);
    for (long k = 0; k < w * h; k++) csum[k] = 0.0;
    vccount = rb_str_new(NULL, w * h * (long)sizeof(uint32_t));
    ccount = (uint32_t *)RSTRING_PTR(vccount);
    memset(ccount, 0, w * h * sizeof(uint32_t));
  }
  double wf = (double)w, hf = (double)h;
  long nc = has_c ? RARRAY_LEN(cvals) : 0;
  for (long i = 0; i < n; i++) {
    double x, y;
    num_value(RARRAY_AREF(xs, i), &x);
    num_value(RARRAY_AREF(ys, i), &y);
    if (xl != 0.0) x = x > 0 ? log(x) / xl : NAN;
    if (yl != 0.0) y = y > 0 ? log(y) / yl : NAN;
    double px = (x - x0) * kx;
    if (!(px >= 0.0 && px <= wf)) continue;
    double py = (y0 - y) * ky;
    if (!(py >= 0.0 && py <= hf)) continue;
    long ix = (long)px, iy = (long)py;
    if (ix > w - 1) ix = w - 1;
    if (iy > h - 1) iy = h - 1;
    long k = iy * w + ix;
    counts[k]++;
    if (has_c && i < nc) {
      VALUE c = RARRAY_AREF(cvals, i);
      if (RB_FLOAT_TYPE_P(c) && isfinite(RFLOAT_VALUE(c))) {
        csum[k] += RFLOAT_VALUE(c);
        ccount[k]++;
      }
    }
  }
  return rb_ary_new_from_args(3, vcounts, vcsum, vccount);
}

/* density_box(packed, w, h, r, is_float) -> packed: Density.box_sum on uint32 or double cells. */
#define BOX_PASSES(T)                                                              \
  do {                                                                             \
    const T *g = (const T *)RSTRING_PTR(packed);                                   \
    T *tmp = ALLOC_N(T, w * h > 0 ? w * h : 1);                                    \
    T *out = (T *)RSTRING_PTR(vout);                                               \
    for (long y = 0; y < h; y++) {                                                 \
      long row = y * w;                                                            \
      T sum = 0;                                                                   \
      long lim = r < w - 1 ? r : w - 1;                                            \
      for (long x = 0; x <= lim; x++) sum += g[row + x];                           \
      for (long x = 0; x < w; x++) {                                               \
        tmp[row + x] = sum;                                                        \
        long add = x + r + 1, sub = x - r;                                         \
        if (add < w) sum += g[row + add];                                          \
        if (sub >= 0) sum -= g[row + sub];                                         \
      }                                                                            \
    }                                                                              \
    for (long x = 0; x < w; x++) {                                                 \
      T sum = 0;                                                                   \
      long lim = r < h - 1 ? r : h - 1;                                            \
      for (long y = 0; y <= lim; y++) sum += tmp[y * w + x];                       \
      for (long y = 0; y < h; y++) {                                               \
        out[y * w + x] = sum;                                                      \
        long add = y + r + 1, sub = y - r;                                         \
        if (add < h) sum += tmp[add * w + x];                                      \
        if (sub >= 0) sum -= tmp[sub * w + x];                                     \
      }                                                                            \
    }                                                                              \
    xfree(tmp);                                                                    \
  } while (0)

static VALUE native_density_box(VALUE self, VALUE packed, VALUE vw, VALUE vh, VALUE vr, VALUE is_float) {
  long w = NUM2LONG(vw), h = NUM2LONG(vh), r = NUM2LONG(vr);
  if (r <= 0) return packed;
  long cell = RTEST(is_float) ? (long)sizeof(double) : (long)sizeof(uint32_t);
  if (RSTRING_LEN(packed) < w * h * cell) rb_raise(rb_eArgError, "grid too small");
  VALUE vout = rb_str_new(NULL, w * h * cell);
  if (RTEST(is_float)) BOX_PASSES(double);
  else BOX_PASSES(uint32_t);
  return vout;
}

/*
 * density_shade(counts, lut, how, stack_alpha, csum | nil, ccount | nil, clut | nil, vmin, span)
 *   -> [rgba String, max count]. Same as Density.shade.
 */
static VALUE native_density_shade(VALUE self, VALUE packed, VALUE lut, VALUE vhow, VALUE vstack, VALUE vcsum,
                                  VALUE vccount, VALUE clut, VALUE vvmin, VALUE vspan) {
  long n = RSTRING_LEN(packed) / (long)sizeof(uint32_t);
  const uint32_t *c = (const uint32_t *)RSTRING_PTR(packed);
  if (RSTRING_LEN(lut) < 1024) rb_raise(rb_eArgError, "lut must be 256 RGBA entries");
  const unsigned char *l = (const unsigned char *)RSTRING_PTR(lut);
  int stack = strcmp(StringValueCStr(vhow), "stack") == 0;
  double keep = 1.0 - NUM2DBL(vstack);
  int has_c = !NIL_P(clut);
  const double *csum = has_c ? (const double *)RSTRING_PTR(vcsum) : NULL;
  const uint32_t *ccount = has_c ? (const uint32_t *)RSTRING_PTR(vccount) : NULL;
  const unsigned char *cl = has_c ? (const unsigned char *)RSTRING_PTR(clut) : NULL;
  if (has_c && RSTRING_LEN(clut) < 768) rb_raise(rb_eArgError, "clut must be 256 RGB entries");
  double vmin = NUM2DBL(vvmin), span = NUM2DBL(vspan);
  uint32_t mx = 0;
  for (long i = 0; i < n; i++) if (c[i] > mx) mx = c[i];
  VALUE str = rb_str_new(NULL, n * 4);
  unsigned char *out = (unsigned char *)RSTRING_PTR(str);
  memset(out, 0, n * 4);
  if (mx == 0) return rb_ary_new_from_args(2, str, INT2FIX(0));
  double logmax = log(1.0 + (double)mx);
  for (long i = 0; i < n; i++) {
    uint32_t v = c[i];
    if (!v) continue;
    double lv = stack ? 1.0 - pow(keep, (double)v) : log(1.0 + (double)v) / logmax;
    unsigned char jd = clamp255(lv * 255);
    if (has_c) {
      unsigned char jc = 0;
      if (ccount[i] > 0) {
        double t = (csum[i] / (double)ccount[i] - vmin) / span;
        if (t < 0.0) t = 0.0;
        if (t > 1.0) t = 1.0;
        jc = clamp255(t * 255);
      }
      memcpy(out + 4 * i, cl + 3 * jc, 3);
      out[4 * i + 3] = l[4 * jd + 3];
    } else {
      memcpy(out + 4 * i, l + 4 * jd, 4);
    }
  }
  return rb_ary_new_from_args(2, str, ULONG2NUM(mx));
}

/* all_float?(ary) -> true when every element is a Float (Array#all?(Float) without the
 * per-element method dispatch). */
static VALUE native_all_float(VALUE self, VALUE ary) {
  if (!RB_TYPE_P(ary, T_ARRAY)) return Qfalse;
  long n = RARRAY_LEN(ary);
  const VALUE *p = RARRAY_CONST_PTR(ary);
  for (long i = 0; i < n; i++) if (!RB_FLOAT_TYPE_P(p[i])) return Qfalse;
  return Qtrue;
}

void Init_rbplot_native(void) {
  id_mono = rb_intern("mono");
  id_shape = rb_intern("shape");
  id_square = rb_intern("square");
  mRbplot = rb_define_module("Rbplot");
  mNative = rb_define_module_under(mRbplot, "Native");
  rb_define_module_function(mNative, "lttb", native_lttb, 3);
  rb_define_module_function(mNative, "minmax", native_minmax, 3);
  rb_define_module_function(mNative, "datashade_counts", native_datashade_counts, 8);
  rb_define_module_function(mNative, "datashade_spread", native_datashade_spread, 4);
  rb_define_module_function(mNative, "datashade_max", native_datashade_max, 1);
  rb_define_module_function(mNative, "datashade_shade", native_datashade_shade, 3);
  rb_define_module_function(mNative, "kde_sums", native_kde_sums, 3);
  rb_define_module_function(mNative, "force_layout", native_force_layout, 4);
  rb_define_module_function(mNative, "xy_summary", native_xy_summary, 2);
  rb_define_module_function(mNative, "finite_minmax", native_finite_minmax, 1);
  rb_define_module_function(mNative, "density_bin", native_density_bin, 6);
  rb_define_module_function(mNative, "all_float?", native_all_float, 1);
  rb_define_module_function(mNative, "density_box", native_density_box, 5);
  rb_define_module_function(mNative, "density_shade", native_density_shade, 9);

  cCanvas = rb_define_class_under(mNative, "Canvas", rb_cObject);
  rb_define_alloc_func(cCanvas, canvas_alloc);
  rb_define_method(cCanvas, "initialize", canvas_init, -1);
  rb_define_method(cCanvas, "width", canvas_width, 0);
  rb_define_method(cCanvas, "height", canvas_height, 0);
  rb_define_method(cCanvas, "stamp", canvas_stamp, -1);
  rb_define_method(cCanvas, "to_rgba", canvas_to_rgba, 0);
}
