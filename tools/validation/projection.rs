//! CPU audit rasterizer. No renderer, textures, lights, or main-runtime batching.
//! Inputs are raw evaluated mesh loops and triangles from mesh_stream.py.
//! Camera coordinates are right, down and distance along the view direction.

use std::slice;
const SEE_THROUGH: u32 = 1 << 31;

#[derive(Clone, Copy, Default)]
struct V {
    x: f64,
    y: f64,
    z: f64,
}

impl V {
    #[inline]
    fn intersect(self, b: V, near: f64) -> V {
        let t = (near - self.z) / (b.z - self.z);
        V {
            x: self.x + t * (b.x - self.x),
            y: self.y + t * (b.y - self.y),
            z: near,
        }
    }
}

struct Target<'a> {
    w: usize,
    h: usize,
    f: f64,
    cx: f64,
    cy: f64,
    near: f64,
    far: f64,
    parallel: bool,
    shadow: bool,
    depth: &'a mut [f32],
    front: &'a mut [f32],
    material: &'a mut [u32],
    owner: &'a mut [u32],
}

impl Target<'_> {
    #[inline]
    fn screen(&self, v: V) -> V {
        // Samples use pixel centres (i+0.5,j+0.5). Shift the projected vertices instead.
        let k = if self.parallel { self.f } else { self.f / v.z };
        V {
            x: self.cx - 0.5 + v.x * k,
            y: self.cy - 0.5 + v.y * k,
            z: if self.parallel { v.z } else { 1. / v.z },
        }
    }

    #[inline]
    fn draw(&mut self, a: V, b: V, c: V, slot: u32, id: u32) {
        let a = self.screen(a);
        let b = self.screen(b);
        let c = self.screen(c);
        let xmin = a.x.min(b.x).min(c.x).ceil().max(0.) as i32;
        let xmax = a.x.max(b.x).max(c.x).floor().min(self.w as f64 - 1.) as i32;
        if xmin > xmax {
            return;
        }
        let ymin = a.y.min(b.y).min(c.y).ceil().max(0.) as i32;
        let ymax = a.y.max(b.y).max(c.y).floor().min(self.h as f64 - 1.) as i32;
        if ymin > ymax {
            return;
        }
        let bx = b.x - a.x;
        let by = b.y - a.y;
        let cx = c.x - a.x;
        let cy = c.y - a.y;
        let det = bx * cy - by * cx;
        if det.abs() < 1e-15 {
            return;
        }
        let dux = cy / det;
        let duy = -cx / det;
        let dvx = -by / det;
        let dvy = bx / det;
        let uz = b.z - a.z;
        let vz = c.z - a.z;
        let transparent = (slot & SEE_THROUGH) != 0;
        let left = xmin as f64 - a.x;
        for y in ymin..=ymax {
            let yy = y as f64 - a.y;
            let mut u = left * dux + yy * duy;
            let mut v = left * dvx + yy * dvy;
            let start = self.w * y as usize;
            for x in xmin..=xmax {
                if u >= -1e-10 && v >= -1e-10 && u + v <= 1.0000000001 {
                    let sample = a.z + u * uz + v * vz;
                    let z = if self.parallel { sample } else { 1. / sample };
                    let index = start + x as usize;
                    if z <= self.far && z > 0. {
                        let depth = z as f32;
                        if !transparent && depth < self.depth[index] {
                            self.depth[index] = depth;
                        }
                        if !self.shadow && depth < self.front[index] {
                            self.front[index] = depth;
                            self.material[index] = slot & (!SEE_THROUGH);
                            self.owner[index] = id;
                        }
                    }
                }
                u += dux;
                v += dvx;
            }
        }
    }

    #[inline]
    fn triangle(&mut self, a: V, b: V, c: V, slot: u32, id: u32) {
        let min_z = a.z.min(b.z).min(c.z);
        let max_z = a.z.max(b.z).max(c.z);
        if max_z < self.near || min_z > self.far {
            return;
        }
        if min_z >= self.near {
            self.draw(a, b, c, slot, id);
            return;
        }
        // Clip triangles crossing the camera plane. Skipping them breaks
        // hallway walls, stairs and large foundation slabs near the observer.
        let mut points = [V::default(); 4];
        let mut n = 0;
        let mut last = c;
        for current in [a, b, c] {
            if (last.z >= self.near) != (current.z >= self.near) {
                points[n] = last.intersect(current, self.near);
                n += 1;
            }
            if current.z >= self.near {
                points[n] = current;
                n += 1
            }
            last = current;
        }
        if n >= 3 {
            self.draw(points[0], points[1], points[2], slot, id)
        }
        if n == 4 {
            self.draw(points[0], points[2], points[3], slot, id)
        }
    }
}

/// # Safety
/// The Python entry point owns and validates every aligned, C-contiguous array.
/// Object rows are (byte offset, loop_count, tri_count, material_base, slot_count, owner_id).
/// Matrices are 3x4 row-major f64 from local space to the audit camera.
#[no_mangle]
pub unsafe extern "C" fn project(
    input: *const u8,
    nbytes: usize,
    objects: *const u64,
    transforms: *const f64,
    count: usize,
    materials: *const u32,
    n_materials: usize,
    settings: *const f64,
    depth: *mut f32,
    front: *mut f32,
    material: *mut u32,
    owner: *mut u32,
) -> i32 {
    let p = slice::from_raw_parts(settings, 9);
    let w = p[0] as usize;
    let h = p[1] as usize;
    if w == 0 || h == 0 || w > 16384 || h > 16384 || p[2] <= 0. || p[5] <= 0. || p[6] <= p[5] {
        return 1;
    }
    let shadow = p[8] != 0.;
    let full = if shadow { 0 } else { w * h };
    let mut out = Target {
        w,
        h,
        f: p[2],
        cx: p[3],
        cy: p[4],
        near: p[5],
        far: p[6],
        parallel: p[7] != 0.,
        shadow,
        depth: slice::from_raw_parts_mut(depth, w * h),
        front: slice::from_raw_parts_mut(front, full),
        material: slice::from_raw_parts_mut(material, full),
        owner: slice::from_raw_parts_mut(owner, full),
    };
    let rows = slice::from_raw_parts(objects, count * 6);
    let matrix = slice::from_raw_parts(transforms, count * 12);
    let slots = slice::from_raw_parts(materials, n_materials);
    let mut cache = Vec::new();
    for i in 0..count {
        let row = &rows[i * 6..][..6];
        let off = row[0] as usize;
        let v = row[1] as usize;
        let t = row[2] as usize;
        let base = row[3] as usize;
        let n = row[4] as usize;
        let id = row[5] as u32;
        if v > nbytes / 48
            || t > nbytes / 16
            || off > nbytes
            || off % 4 != 0
            || nbytes - off < v * 48 + t * 16
            || base > n_materials
            || n > n_materials - base
        {
            return 2;
        }
        let transform = &matrix[i * 12..][..12];
        let vertex = slice::from_raw_parts(input.add(off).cast::<f32>(), v * 12);
        let tri = slice::from_raw_parts(input.add(off + v * 48).cast::<u32>(), t * 4);
        cache.clear();
        cache.reserve(v);
        for point in vertex.chunks_exact(12) {
            let x = point[0] as f64;
            let y = point[1] as f64;
            let z = point[2] as f64;
            cache.push(V {
                x: transform[0] * x + transform[1] * y + transform[2] * z + transform[3],
                y: transform[4] * x + transform[5] * y + transform[6] * z + transform[7],
                z: transform[8] * x + transform[9] * y + transform[10] * z + transform[11],
            });
        }
        for face in tri.chunks_exact(4) {
            let a = face[0] as usize;
            let b = face[1] as usize;
            let c = face[2] as usize;
            let index = face[3] as usize;
            if a >= v || b >= v || c >= v || index >= n {
                return 3;
            }
            let slot = slots[base + index];
            if shadow && slot & SEE_THROUGH != 0 {
                continue;
            }
            out.triangle(cache[a], cache[b], cache[c], slot, id);
        }
    }
    0
}
